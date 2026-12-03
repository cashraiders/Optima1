import Foundation

struct ZenithLocalFrame: Sendable {
    let radial: ZenithVector
    let alongTrack: ZenithVector
    let crossTrack: ZenithVector

    init(state: ZenithCartesianState) {
        radial = state.position.normalized()
        crossTrack = state.angularMomentum.normalized()
        alongTrack = crossTrack.cross(radial).normalized()
    }

    func inertialVector(for impulse: ZenithImpulse) -> ZenithVector {
        let total = radial * impulse.radial + alongTrack * impulse.alongTrack + crossTrack * impulse.crossTrack
        return total / ZenithUnits.metersPerKilometer
    }

    func components(of vector: ZenithVector) -> ZenithImpulse {
        ZenithImpulse(radial: ZenithUnits.meters(vector.dot(radial)),
                      alongTrack: ZenithUnits.meters(vector.dot(alongTrack)),
                      crossTrack: ZenithUnits.meters(vector.dot(crossTrack)))
    }
}

struct ZenithImpulse: Codable, Hashable, Sendable {
    let radial: Double
    let alongTrack: Double
    let crossTrack: Double

    var magnitude: Double { hypot(hypot(radial, alongTrack), crossTrack) }
    var isFinite: Bool { radial.isFinite && alongTrack.isFinite && crossTrack.isFinite }

    func scaled(by fraction: Double) -> Self {
        Self(radial: radial * fraction, alongTrack: alongTrack * fraction, crossTrack: crossTrack * fraction)
    }

    func applied(to state: ZenithCartesianState) -> ZenithCartesianState {
        ZenithCartesianState(position: state.position, velocity: state.velocity + ZenithLocalFrame(state: state).inertialVector(for: self))
    }
}

struct ZenithManeuverResult: Hashable, Sendable {
    let departure: Date
    let impulse: ZenithImpulse
    let original: ZenithObject
    let adjusted: ZenithObject

    func altitudeChange() -> (perigee: Double, apogee: Double) {
        (adjusted.elements.perigeeAltitude - original.elements.perigeeAltitude,
         adjusted.elements.apogeeAltitude - original.elements.apogeeAltitude)
    }

    func periodChange() -> Double { adjusted.elements.period - original.elements.period }
}

struct ZenithHohmannPlan: Hashable, Sendable {
    let original: ZenithObject
    let departure: Date
    let arrival: Date
    let transfer: ZenithObject
    let destination: ZenithObject
    let departureImpulse: ZenithImpulse
    let arrivalImpulse: ZenithImpulse

    var duration: TimeInterval { arrival.timeIntervalSince(departure) }
    var totalDeltaV: Double { departureImpulse.magnitude + arrivalImpulse.magnitude }
    var departureAltitude: Double { ZenithOrbit.state(for: original, at: departure).radius - ZenithEarth.meanRadius }
    var destinationAltitude: Double { destination.elements.perigeeAltitude }
    var isRaising: Bool { destinationAltitude > departureAltitude }

    func spacecraft(at date: Date) -> ZenithObject {
        if date < departure { return original }
        if date < arrival { return transfer }
        return destination
    }

    func state(at date: Date) -> ZenithState { ZenithOrbit.state(for: spacecraft(at: date), at: date) }

    func arc(count: Int = 121) -> [ZenithTrackPoint] {
        ZenithOrbit.groundTrack(for: transfer, from: departure, duration: duration, count: count)
    }

    func idealTargetPhase() -> Double {
        ZenithUnits.signedDegrees(180 - ZenithUnits.degrees(destination.elements.meanMotion * duration))
    }
}

enum ZenithManeuvers {
    static func simulate(_ impulse: ZenithImpulse, for object: ZenithObject, at departure: Date) -> ZenithManeuverResult? {
        guard impulse.isFinite else { return nil }
        let baseline = ZenithOrbit.state(for: object, at: departure)
        let adjustedState = impulse.applied(to: baseline.cartesian)
        guard let elements = elements(from: adjustedState, at: departure) else { return nil }
        let adjusted = ZenithObject.virtual(name: "\(object.name) · After burn", elements: elements)
        return ZenithManeuverResult(departure: departure, impulse: impulse, original: object, adjusted: adjusted)
    }

    static func hohmann(from object: ZenithObject, toAltitude altitude: Double, at departure: Date) -> ZenithHohmannPlan? {
        guard object.elements.isValid, altitude.isFinite, (0...150_000).contains(altitude) else { return nil }
        let initialState = ZenithOrbit.state(for: object, at: departure).cartesian
        let targetRadius = ZenithEarth.meanRadius + altitude
        let initialRadius = initialState.radius
        let transferAxis = (initialRadius + targetRadius) / 2
        let localFrame = ZenithLocalFrame(state: initialState)
        let injectionVelocity = localFrame.alongTrack * ZenithOrbit.speed(atRadius: initialRadius, semiMajorAxis: transferAxis)
        let injection = ZenithCartesianState(position: initialState.position, velocity: injectionVelocity)
        guard let transferElements = elements(from: injection, at: departure) else { return nil }
        let transfer = ZenithObject.virtual(name: "\(object.name) · Transfer arc", elements: transferElements)
        let arrival = departure.addingTimeInterval(transferElements.period / 2)
        let arrivalState = ZenithOrbit.state(for: transfer, at: arrival).cartesian
        let arrivalFrame = ZenithLocalFrame(state: arrivalState)
        let circularized = ZenithCartesianState(
            position: arrivalState.position,
            velocity: arrivalFrame.alongTrack * ZenithOrbit.circularSpeed(atRadius: arrivalState.radius)
        )
        guard let destinationElements = elements(from: circularized, at: arrival) else { return nil }
        let destination = ZenithObject.virtual(name: "\(object.name) · Destination", elements: destinationElements)
        return ZenithHohmannPlan(
            original: object, departure: departure, arrival: arrival, transfer: transfer, destination: destination,
            departureImpulse: localFrame.components(of: injectionVelocity - initialState.velocity),
            arrivalImpulse: arrivalFrame.components(of: circularized.velocity - arrivalState.velocity)
        )
    }

    static func circularizationImpulse(for object: ZenithObject, at date: Date) -> ZenithImpulse {
        let state = ZenithOrbit.state(for: object, at: date).cartesian
        let frame = ZenithLocalFrame(state: state)
        let desired = frame.alongTrack * ZenithOrbit.circularSpeed(atRadius: state.radius)
        return frame.components(of: desired - state.velocity)
    }

    static func planeChangeCost(speed: Double, angle: Double) -> Double {
        let rotation = abs(ZenithUnits.signedDegrees(angle))
        return ZenithUnits.meters(2 * max(0, speed) * sin(ZenithUnits.radians(rotation) / 2))
    }

    static func elements(from state: ZenithCartesianState, at date: Date) -> ZenithElements? {
        guard state.position.isFinite, state.velocity.isFinite, state.radius > 0, state.energy() < 0 else { return nil }
        let momentum = state.angularMomentum
        guard momentum.magnitude > 1e-8 else { return nil }
        let normal = momentum.normalized()
        let eccentricVector = state.velocity.cross(momentum) / ZenithEarth.gravitationalParameter - state.position.normalized()
        let eccentricity = eccentricVector.magnitude
        guard eccentricity < 1 else { return nil }
        let ascending = ZenithVector.zAxis.cross(normal)
        let reference = ascending.magnitude > 1e-10 ? ascending.normalized() : .xAxis
        let isEccentric = eccentricity > 1e-12
        let periapsis = isEccentric ? eccentricVector.normalized() : reference
        let trueAnomaly = orientedAngle(from: periapsis, to: state.position.normalized(), around: normal)
        let eccentricAnomaly = ZenithOrbit.eccentricAnomaly(trueAnomaly: trueAnomaly, eccentricity: eccentricity)
        let meanAnomaly = ZenithOrbit.meanAnomaly(eccentricAnomaly: eccentricAnomaly, eccentricity: eccentricity)
        let inclination = atan2(normal.horizontalMagnitude, normal.z)
        let axis = -ZenithEarth.gravitationalParameter / (2 * state.energy())
        let elements = ZenithElements(
            epoch: date, semiMajorAxis: axis, eccentricity: isEccentric ? eccentricity : 0,
            inclination: ZenithUnits.degrees(inclination),
            ascendingNode: wrappedDegrees(atan2(reference.y, reference.x)),
            periapsisArgument: wrappedDegrees(orientedAngle(from: reference, to: periapsis, around: normal)),
            meanAnomaly: wrappedDegrees(meanAnomaly)
        )
        return elements.isValid ? elements : nil
    }

    private static func orientedAngle(from first: ZenithVector, to second: ZenithVector, around normal: ZenithVector) -> Double {
        atan2(normal.dot(first.cross(second)), first.dot(second))
    }

    private static func wrappedDegrees(_ angle: Double) -> Double {
        ZenithUnits.degreesWrapped(ZenithUnits.degrees(angle))
    }
}
