import Foundation

enum ZenithUnits {
    static let secondsPerDay = 86_400.0
    static let metersPerKilometer = 1_000.0
    static let kilometersPerNauticalMile = 1.852
    static let secondsPerHour = 3_600.0
    static let twoPi = 2 * Double.pi

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    static func degrees(_ radians: Double) -> Double { radians * 180 / .pi }
    static func degreesWrapped(_ degrees: Double) -> Double { wrap(degrees, modulus: 360) }
    static func radiansWrapped(_ radians: Double) -> Double { wrap(radians, modulus: twoPi) }
    static func signedDegrees(_ degrees: Double) -> Double { degreesWrapped(degrees + 180) - 180 }
    static func signedRadians(_ radians: Double) -> Double { radiansWrapped(radians + .pi) - .pi }
    static func minutes(_ seconds: Double) -> Double { seconds / 60 }
    static func hours(_ seconds: Double) -> Double { seconds / secondsPerHour }
    static func meters(_ kilometers: Double) -> Double { kilometers * metersPerKilometer }
    static func kilometers(_ meters: Double) -> Double { meters / metersPerKilometer }
    static func kilometersPerHour(_ kilometersPerSecond: Double) -> Double { kilometersPerSecond * secondsPerHour }
    static func revolutionsPerDay(_ period: Double) -> Double { secondsPerDay / period }

    static func wrap(_ value: Double, modulus: Double) -> Double {
        let remainder = value.truncatingRemainder(dividingBy: modulus)
        return remainder < 0 ? remainder + modulus : remainder
    }

    static func limit(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }

    static func interpolate(_ start: Double, _ end: Double, fraction: Double) -> Double {
        start + (end - start) * fraction
    }

    static func inverseCosine(_ value: Double) -> Double { acos(limit(value, to: -1...1)) }
    static func inverseSine(_ value: Double) -> Double { asin(limit(value, to: -1...1)) }
    static func square(_ value: Double) -> Double { value * value }
}

struct ZenithVector: Codable, Hashable, Sendable {
    let x: Double
    let y: Double
    let z: Double

    static let zero = Self(x: 0, y: 0, z: 0)
    static let xAxis = Self(x: 1, y: 0, z: 0)
    static let yAxis = Self(x: 0, y: 1, z: 0)
    static let zAxis = Self(x: 0, y: 0, z: 1)

    var magnitudeSquared: Double { x * x + y * y + z * z }
    var magnitude: Double { sqrt(magnitudeSquared) }
    var horizontalMagnitude: Double { hypot(x, y) }
    var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }

    static func + (lhs: Self, rhs: Self) -> Self { Self(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z) }
    static func - (lhs: Self, rhs: Self) -> Self { Self(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z) }
    static prefix func - (vector: Self) -> Self { vector.scaled(by: -1) }
    static func * (lhs: Self, rhs: Double) -> Self { lhs.scaled(by: rhs) }
    static func / (lhs: Self, rhs: Double) -> Self { lhs.scaled(by: 1 / rhs) }

    func scaled(by factor: Double) -> Self { Self(x: x * factor, y: y * factor, z: z * factor) }
    func dot(_ other: Self) -> Double { x * other.x + y * other.y + z * other.z }

    func cross(_ other: Self) -> Self {
        Self(x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x)
    }

    func normalized() -> Self {
        let length = magnitude
        return length > 0 ? self / length : .zero
    }

    func distanceSquared(to other: Self) -> Double { (self - other).magnitudeSquared }
    func distance(to other: Self) -> Double { sqrt(distanceSquared(to: other)) }

    func angle(to other: Self) -> Double {
        atan2(cross(other).magnitude, dot(other))
    }

    func rotatedAroundZ(by radians: Double) -> Self {
        let cosine = cos(radians)
        let sine = sin(radians)
        return Self(x: cosine * x - sine * y, y: sine * x + cosine * y, z: z)
    }

    func projected(onto direction: Self) -> Self {
        let unit = direction.normalized()
        return unit * dot(unit)
    }

    func rejected(from direction: Self) -> Self { self - projected(onto: direction) }

    func linearlyInterpolated(to other: Self, fraction: Double) -> Self {
        self + (other - self) * fraction
    }
}

struct ZenithLocation: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var altitude: Double

    var isValid: Bool {
        latitude.isFinite && (-90...90).contains(latitude) && longitude.isFinite &&
            altitude.isFinite && altitude > -ZenithEarth.polarRadius
    }

    func normalized() -> Self {
        Self(
            latitude: ZenithUnits.limit(latitude.isFinite ? latitude : 0, to: -90...90),
            longitude: ZenithUnits.signedDegrees(longitude.isFinite ? longitude : 0),
            altitude: altitude.isFinite && altitude > -ZenithEarth.polarRadius ? altitude : 0
        )
    }

    func centralAngle(to other: Self) -> Double {
        ZenithEarth.surfaceNormal(at: self).angle(to: ZenithEarth.surfaceNormal(at: other))
    }

    func surfaceDistance(to other: Self) -> Double {
        centralAngle(to: other) * ZenithEarth.meanRadius
    }

    func initialBearing(to other: Self) -> Double {
        let firstLatitude = ZenithUnits.radians(latitude)
        let secondLatitude = ZenithUnits.radians(other.latitude)
        let longitudeDelta = ZenithUnits.radians(other.longitude - longitude)
        let east = sin(longitudeDelta) * cos(secondLatitude)
        let north = cos(firstLatitude) * sin(secondLatitude) - sin(firstLatitude) * cos(secondLatitude) * cos(longitudeDelta)
        return ZenithUnits.degreesWrapped(ZenithUnits.degrees(atan2(east, north)))
    }
}

struct ZenithHorizon: Hashable, Sendable {
    let azimuth: Double
    let elevation: Double
    let range: Double
    let rangeRate: Double

    func isVisible(above mask: Double) -> Bool { elevation >= mask }
    func dopplerShift(at frequency: Double) -> Double { -frequency * rangeRate / 299_792.458 }
}

struct ZenithHorizonBasis: Sendable {
    let east: ZenithVector
    let north: ZenithVector
    let up: ZenithVector

    func horizontalComponents(of vector: ZenithVector) -> ZenithVector {
        ZenithVector(x: east.dot(vector), y: north.dot(vector), z: up.dot(vector))
    }

    func look(at relativePosition: ZenithVector, moving relativeVelocity: ZenithVector) -> ZenithHorizon {
        let local = horizontalComponents(of: relativePosition)
        let range = local.magnitude
        return ZenithHorizon(
            azimuth: ZenithUnits.degreesWrapped(ZenithUnits.degrees(atan2(local.x, local.y))),
            elevation: ZenithUnits.degrees(atan2(local.z, local.horizontalMagnitude)),
            range: range,
            rangeRate: range > 0 ? relativePosition.dot(relativeVelocity) / range : 0
        )
    }
}

enum ZenithEarth {
    static let gravitationalParameter = 398_600.4418
    static let equatorialRadius = 6_378.137
    static let meanRadius = 6_371.0088
    static let flattening = 1.0 / 298.257223563
    static let polarRadius = equatorialRadius * (1 - flattening)
    static let eccentricitySquared = flattening * (2 - flattening)
    static let siderealRotationRate = 7.2921150e-5
    static let siderealDay = ZenithUnits.twoPi / siderealRotationRate
    static let rotationVector = ZenithVector.zAxis * siderealRotationRate

    static func julianDate(at date: Date) -> Double {
        2_440_587.5 + date.timeIntervalSince1970 / ZenithUnits.secondsPerDay
    }

    static func daysSinceJ2000(at date: Date) -> Double { julianDate(at: date) - 2_451_545 }

    static func siderealAngle(at date: Date) -> Double {
        let days = daysSinceJ2000(at: date)
        let centuries = days / 36_525
        let angle = 280.46061837 + 360.98564736629 * days
            + 0.000387933 * centuries * centuries - centuries * centuries * centuries / 38_710_000
        return ZenithUnits.radians(ZenithUnits.degreesWrapped(angle))
    }

    static func fixedPosition(_ inertialPosition: ZenithVector, at date: Date) -> ZenithVector {
        inertialPosition.rotatedAroundZ(by: -siderealAngle(at: date))
    }

    static func inertialPosition(_ fixedPosition: ZenithVector, at date: Date) -> ZenithVector {
        fixedPosition.rotatedAroundZ(by: siderealAngle(at: date))
    }

    static func fixedVelocity(_ inertialVelocity: ZenithVector, position: ZenithVector, at date: Date) -> ZenithVector {
        fixedPosition(inertialVelocity - rotationVector.cross(position), at: date)
    }

    static func primeVerticalRadius(atLatitude radians: Double) -> Double {
        equatorialRadius / sqrt(1 - eccentricitySquared * ZenithUnits.square(sin(radians)))
    }

    static func observerPosition(at location: ZenithLocation) -> ZenithVector {
        let latitude = ZenithUnits.radians(location.latitude)
        let longitude = ZenithUnits.radians(location.longitude)
        let curvature = primeVerticalRadius(atLatitude: latitude)
        let horizontal = (curvature + location.altitude) * cos(latitude)
        return ZenithVector(
            x: horizontal * cos(longitude),
            y: horizontal * sin(longitude),
            z: (curvature * (1 - eccentricitySquared) + location.altitude) * sin(latitude)
        )
    }

    static func geodeticLocation(at position: ZenithVector) -> ZenithLocation {
        let horizontal = position.horizontalMagnitude
        if horizontal < 1e-8 {
            return ZenithLocation(
                latitude: position.z < 0 ? -90 : 90,
                longitude: 0,
                altitude: abs(position.z) - polarRadius
            )
        }
        let longitude = ZenithUnits.degrees(atan2(position.y, position.x))
        var latitude = atan2(position.z, horizontal * (1 - eccentricitySquared))
        for _ in 0..<6 {
            let curvature = primeVerticalRadius(atLatitude: latitude)
            let corrected = atan2(position.z + eccentricitySquared * curvature * sin(latitude), horizontal)
            if abs(corrected - latitude) < 1e-13 { break }
            latitude = corrected
        }
        let altitude = horizontal * cos(latitude) + position.z * sin(latitude)
            - equatorialRadius * sqrt(1 - eccentricitySquared * ZenithUnits.square(sin(latitude)))
        return ZenithLocation(latitude: ZenithUnits.degrees(latitude), longitude: longitude, altitude: altitude)
    }

    static func surfaceNormal(at location: ZenithLocation) -> ZenithVector {
        let latitude = ZenithUnits.radians(location.latitude)
        let longitude = ZenithUnits.radians(location.longitude)
        return ZenithVector(x: cos(latitude) * cos(longitude), y: cos(latitude) * sin(longitude), z: sin(latitude))
    }

    static func horizonBasis(at location: ZenithLocation) -> ZenithHorizonBasis {
        let longitude = ZenithUnits.radians(location.longitude)
        let up = surfaceNormal(at: location)
        let east = ZenithVector(x: -sin(longitude), y: cos(longitude), z: 0)
        return ZenithHorizonBasis(east: east, north: up.cross(east), up: up)
    }

    static func surfaceGravity(at radius: Double) -> Double { gravitationalParameter / (radius * radius) }

    static func pointGravity(at position: ZenithVector) -> ZenithVector {
        let radius = position.magnitude
        return radius > 0 ? position * (-surfaceGravity(at: radius) / radius) : .zero
    }

    static func horizonDistance(altitude: Double) -> Double {
        sqrt(max(0, altitude * (2 * meanRadius + altitude)))
    }

    static func footprintAngle(altitude: Double, minimumElevation: Double = 0) -> Double {
        let elevation = ZenithUnits.radians(ZenithUnits.limit(minimumElevation, to: 0...90))
        return max(0, ZenithUnits.inverseCosine(meanRadius / (meanRadius + max(0, altitude)) * cos(elevation)) - elevation)
    }

    static func footprintRadius(altitude: Double, minimumElevation: Double = 0) -> Double {
        meanRadius * footprintAngle(altitude: altitude, minimumElevation: minimumElevation)
    }

    static func footprintArea(altitude: Double, minimumElevation: Double = 0) -> Double {
        let angle = footprintAngle(altitude: altitude, minimumElevation: minimumElevation)
        return 2 * .pi * meanRadius * meanRadius * (1 - cos(angle))
    }
}
