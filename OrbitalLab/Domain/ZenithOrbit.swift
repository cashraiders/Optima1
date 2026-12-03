import Foundation

struct ZenithCartesianState: Hashable, Sendable {
    let position: ZenithVector
    let velocity: ZenithVector

    var radius: Double { position.magnitude }
    var speed: Double { velocity.magnitude }
    var angularMomentum: ZenithVector { position.cross(velocity) }

    func relative(to reference: Self) -> Self {
        Self(position: position - reference.position, velocity: velocity - reference.velocity)
    }

    func energy() -> Double { speed * speed / 2 - ZenithEarth.gravitationalParameter / radius }
    func radialSpeed() -> Double { velocity.dot(position.normalized()) }
    func tangentialSpeed() -> Double { angularMomentum.magnitude / radius }
    func flightPathAngle() -> Double { ZenithUnits.degrees(atan2(radialSpeed(), tangentialSpeed())) }
    func acceleration() -> ZenithVector { ZenithEarth.pointGravity(at: position) }
}

struct ZenithState: Hashable, Sendable {
    let date: Date
    let position: ZenithVector
    let velocity: ZenithVector
    let earthFixedPosition: ZenithVector
    let earthFixedVelocity: ZenithVector
    let location: ZenithLocation

    var altitude: Double { location.altitude }
    var speed: Double { velocity.magnitude }
    var radius: Double { position.magnitude }
    var cartesian: ZenithCartesianState { ZenithCartesianState(position: position, velocity: velocity) }

    func look(from observer: ZenithLocation) -> ZenithHorizon {
        ZenithEarth.horizonBasis(at: observer).look(
            at: earthFixedPosition - ZenithEarth.observerPosition(at: observer), moving: earthFixedVelocity
        )
    }
}

struct ZenithMetrics: Hashable, Sendable {
    let period: Double
    let altitude: Double
    let speed: Double
    let perigee: Double
    let apogee: Double
    let perigeeSpeed: Double
    let apogeeSpeed: Double
    let inclination: Double
    let eccentricity: Double
    let ascendingNode: Double
    let periapsisArgument: Double
    let revolutionsPerDay: Double
    let specificEnergy: Double
    let angularMomentum: Double
    let groundCoverageRadius: Double
    let groundCoverageArea: Double
    let radialSpeed: Double
    let flightPathAngle: Double

    func speedRange() -> ClosedRange<Double> { min(apogeeSpeed, perigeeSpeed)...max(apogeeSpeed, perigeeSpeed) }
    func altitudeRange() -> ClosedRange<Double> { min(perigee, apogee)...max(perigee, apogee) }

    func delta(from previous: Self) -> ZenithMetricDelta {
        ZenithMetricDelta(
            period: period - previous.period, altitude: altitude - previous.altitude, speed: speed - previous.speed,
            perigee: perigee - previous.perigee, apogee: apogee - previous.apogee,
            inclination: inclination - previous.inclination, eccentricity: eccentricity - previous.eccentricity,
            specificEnergy: specificEnergy - previous.specificEnergy
        )
    }
}

struct ZenithMetricDelta: Hashable, Sendable {
    let period: Double
    let altitude: Double
    let speed: Double
    let perigee: Double
    let apogee: Double
    let inclination: Double
    let eccentricity: Double
    let specificEnergy: Double
}

struct ZenithTrackPoint: Identifiable, Hashable, Sendable {
    let date: Date
    let location: ZenithLocation

    var id: Date { date }

    func crossesDateLine(to other: Self) -> Bool { abs(location.longitude - other.location.longitude) > 180 }

    func groundSpeed(to other: Self) -> Double {
        let elapsed = abs(other.date.timeIntervalSince(date))
        return elapsed > 0 ? location.surfaceDistance(to: other.location) / elapsed : 0
    }
}

struct ZenithOrbitBasis: Sendable {
    let alongPeriapsis: ZenithVector
    let alongQuadrature: ZenithVector

    var normal: ZenithVector { alongPeriapsis.cross(alongQuadrature) }

    init(elements: ZenithElements) {
        let inclination = ZenithUnits.radians(elements.inclination)
        let node = ZenithUnits.radians(elements.ascendingNode)
        let argument = ZenithUnits.radians(elements.periapsisArgument)
        let ascending = ZenithVector(x: cos(node), y: sin(node), z: 0)
        let perpendicular = ZenithVector(x: -sin(node) * cos(inclination),
                                         y: cos(node) * cos(inclination), z: sin(inclination))
        alongPeriapsis = ascending * cos(argument) + perpendicular * sin(argument)
        alongQuadrature = perpendicular * cos(argument) - ascending * sin(argument)
    }

    func orient(planeX: Double, planeY: Double) -> ZenithVector {
        alongPeriapsis * planeX + alongQuadrature * planeY
    }

    func inclination(to other: Self) -> Double {
        ZenithUnits.degrees(normal.angle(to: other.normal))
    }
}

struct ZenithPropagator: Sendable {
    let elements: ZenithElements
    let basis: ZenithOrbitBasis
    let meanMotion: Double
    let period: Double
    let eccentricityFactor: Double
    let epochAnomaly: Double

    init(elements: ZenithElements) {
        let resolved = elements.isValid ? elements : elements.normalized()
        self.elements = resolved
        basis = ZenithOrbitBasis(elements: resolved)
        period = resolved.period
        meanMotion = ZenithUnits.twoPi / period
        eccentricityFactor = resolved.eccentricityFactor
        epochAnomaly = ZenithUnits.radians(resolved.meanAnomaly)
    }

    func meanAnomaly(at date: Date) -> Double {
        let time = date.timeIntervalSince(elements.epoch)
        let phase = time.isFinite ? time.truncatingRemainder(dividingBy: period) : 0
        return ZenithUnits.radiansWrapped(epochAnomaly + phase * meanMotion)
    }

    func eccentricAnomaly(at date: Date) -> Double {
        ZenithOrbit.eccentricAnomaly(meanAnomaly: meanAnomaly(at: date), eccentricity: elements.eccentricity)
    }

    func cartesian(at date: Date) -> ZenithCartesianState {
        cartesian(eccentricAnomaly: eccentricAnomaly(at: date))
    }

    func cartesian(eccentricAnomaly: Double) -> ZenithCartesianState {
        let axis = elements.semiMajorAxis
        let eccentricity = elements.eccentricity
        let sine = sin(eccentricAnomaly)
        let cosine = cos(eccentricAnomaly)
        let rate = axis * meanMotion / (1 - eccentricity * cosine)
        let position = basis.orient(planeX: axis * (cosine - eccentricity), planeY: axis * eccentricityFactor * sine)
        let velocity = basis.orient(planeX: -rate * sine, planeY: rate * eccentricityFactor * cosine)
        return ZenithCartesianState(position: position, velocity: velocity)
    }

    func position(eccentricAnomaly: Double) -> ZenithVector {
        let axis = elements.semiMajorAxis
        return basis.orient(planeX: axis * (cos(eccentricAnomaly) - elements.eccentricity),
                            planeY: axis * eccentricityFactor * sin(eccentricAnomaly))
    }

    func position(at date: Date) -> ZenithVector { position(eccentricAnomaly: eccentricAnomaly(at: date)) }

    func state(at date: Date) -> ZenithState {
        let state = cartesian(at: date)
        let fixed = ZenithEarth.fixedPosition(state.position, at: date)
        return ZenithState(date: date, position: state.position, velocity: state.velocity,
                           earthFixedPosition: fixed,
                           earthFixedVelocity: ZenithEarth.fixedVelocity(state.velocity, position: state.position, at: date),
                           location: ZenithEarth.geodeticLocation(at: fixed))
    }

    func nextTime(atTrueAnomaly target: Double, after date: Date) -> Date {
        let targetEccentric = ZenithOrbit.eccentricAnomaly(trueAnomaly: target, eccentricity: elements.eccentricity)
        let targetMean = ZenithOrbit.meanAnomaly(eccentricAnomaly: targetEccentric, eccentricity: elements.eccentricity)
        let phase = ZenithUnits.radiansWrapped(targetMean - meanAnomaly(at: date))
        return date.addingTimeInterval(phase / meanMotion)
    }
}

enum ZenithOrbit {
    static func state(for object: ZenithObject, at date: Date) -> ZenithState {
        ZenithPropagator(elements: object.elements).state(at: date)
    }

    static func samples(for object: ZenithObject, at date: Date, count: Int = 120) -> [ZenithVector] {
        let propagator = ZenithPropagator(elements: object.elements)
        let first = propagator.eccentricAnomaly(at: date)
        let rotation = -ZenithEarth.siderealAngle(at: date)
        let count = max(3, min(count, 2_000))
        return (0..<count).map { index in
            propagator.position(eccentricAnomaly: first + ZenithUnits.twoPi * Double(index) / Double(count))
                .rotatedAroundZ(by: rotation)
        }
    }

    static func groundTrack(for object: ZenithObject, from date: Date, duration: TimeInterval? = nil,
                            count: Int = 120) -> [ZenithTrackPoint] {
        let propagator = ZenithPropagator(elements: object.elements)
        let count = max(2, min(count, 2_000))
        let duration = duration.flatMap { $0.isFinite ? max(0, $0) : nil } ?? object.elements.period
        return (0..<count).map { index in
            let time = date.addingTimeInterval(duration * Double(index) / Double(count - 1))
            let fixed = ZenithEarth.fixedPosition(propagator.position(at: time), at: time)
            return ZenithTrackPoint(date: time, location: ZenithEarth.geodeticLocation(at: fixed))
        }
    }

    static func splitGroundTrack(_ points: [ZenithTrackPoint]) -> [[ZenithTrackPoint]] {
        guard let first = points.first else { return [] }
        var segments = [[first]]
        var previous = first
        for point in points.dropFirst() {
            if previous.crossesDateLine(to: point) { segments.append([]) }
            segments[segments.count - 1].append(point)
            previous = point
        }
        return segments
    }

    static func metrics(for object: ZenithObject, at date: Date) -> ZenithMetrics {
        let propagator = ZenithPropagator(elements: object.elements)
        let elements = propagator.elements
        let state = propagator.state(at: date)
        return ZenithMetrics(
            period: elements.period, altitude: state.altitude, speed: state.speed,
            perigee: elements.perigeeAltitude, apogee: elements.apogeeAltitude,
            perigeeSpeed: speed(atRadius: elements.perigeeRadius, semiMajorAxis: elements.semiMajorAxis),
            apogeeSpeed: speed(atRadius: elements.apogeeRadius, semiMajorAxis: elements.semiMajorAxis),
            inclination: elements.inclination, eccentricity: elements.eccentricity, ascendingNode: elements.ascendingNode,
            periapsisArgument: elements.periapsisArgument, revolutionsPerDay: elements.revolutionsPerDay,
            specificEnergy: elements.specificEnergy, angularMomentum: elements.specificAngularMomentum,
            groundCoverageRadius: ZenithEarth.footprintRadius(altitude: state.altitude),
            groundCoverageArea: ZenithEarth.footprintArea(altitude: state.altitude),
            radialSpeed: state.cartesian.radialSpeed(), flightPathAngle: state.cartesian.flightPathAngle()
        )
    }

    static func period(semiMajorAxis: Double) -> Double {
        ZenithUnits.twoPi * semiMajorAxis * sqrt(semiMajorAxis / ZenithEarth.gravitationalParameter)
    }

    static func semiMajorAxis(revolutionsPerDay: Double) -> Double {
        semiMajorAxis(period: ZenithUnits.secondsPerDay / revolutionsPerDay)
    }

    static func semiMajorAxis(period: Double) -> Double {
        cbrt(ZenithEarth.gravitationalParameter * ZenithUnits.square(period / ZenithUnits.twoPi))
    }

    static func speed(atRadius radius: Double, semiMajorAxis: Double) -> Double {
        sqrt(max(0, ZenithEarth.gravitationalParameter * (2 / radius - 1 / semiMajorAxis)))
    }

    static func circularSpeed(atRadius radius: Double) -> Double { sqrt(ZenithEarth.gravitationalParameter / radius) }
    static func escapeSpeed(atRadius radius: Double) -> Double { sqrt(2) * circularSpeed(atRadius: radius) }

    static func eccentricAnomaly(meanAnomaly: Double, eccentricity: Double) -> Double {
        let target = ZenithUnits.radiansWrapped(meanAnomaly)
        guard eccentricity > 0, target > 0 else { return target }
        var low = 0.0
        var high = ZenithUnits.twoPi
        var estimate = eccentricity < 0.8 ? target : .pi
        for _ in 0..<30 {
            let residual = self.meanAnomaly(eccentricAnomaly: estimate, eccentricity: eccentricity) - target
            if abs(residual) < 1e-12 { break }
            if residual < 0 { low = estimate } else { high = estimate }
            let derivative = 1 - eccentricity * cos(estimate)
            let candidate = estimate - residual / derivative
            estimate = (low..<high).contains(candidate) ? candidate : (low + high) / 2
        }
        return estimate
    }

    static func eccentricAnomaly(trueAnomaly: Double, eccentricity: Double) -> Double {
        let half = trueAnomaly / 2
        return ZenithUnits.radiansWrapped(2 * atan2(sqrt(1 - eccentricity) * sin(half), sqrt(1 + eccentricity) * cos(half)))
    }

    static func trueAnomaly(eccentricAnomaly: Double, eccentricity: Double) -> Double {
        let half = eccentricAnomaly / 2
        return ZenithUnits.radiansWrapped(2 * atan2(sqrt(1 + eccentricity) * sin(half), sqrt(1 - eccentricity) * cos(half)))
    }

    static func meanAnomaly(eccentricAnomaly: Double, eccentricity: Double) -> Double {
        eccentricAnomaly - eccentricity * sin(eccentricAnomaly)
    }

    static func planeSeparation(between first: ZenithObject, and second: ZenithObject) -> Double {
        ZenithOrbitBasis(elements: first.elements).inclination(to: ZenithOrbitBasis(elements: second.elements))
    }

    static func nextPerigee(for object: ZenithObject, after date: Date) -> Date {
        ZenithPropagator(elements: object.elements).nextTime(atTrueAnomaly: 0, after: date)
    }

    static func nextApogee(for object: ZenithObject, after date: Date) -> Date {
        ZenithPropagator(elements: object.elements).nextTime(atTrueAnomaly: .pi, after: date)
    }

    static func nextAscendingNode(for object: ZenithObject, after date: Date) -> Date {
        ZenithPropagator(elements: object.elements).nextTime(
            atTrueAnomaly: -ZenithUnits.radians(object.elements.periapsisArgument), after: date
        )
    }

    static func nextDescendingNode(for object: ZenithObject, after date: Date) -> Date {
        ZenithPropagator(elements: object.elements).nextTime(
            atTrueAnomaly: .pi - ZenithUnits.radians(object.elements.periapsisArgument), after: date
        )
    }
}
