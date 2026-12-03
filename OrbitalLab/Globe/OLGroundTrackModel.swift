import Foundation
import CoreGraphics

enum OLGroundTrackSpan: Double, CaseIterable, Identifiable, Sendable {
    case half = 0.5
    case one = 1
    case two = 2
    case four = 4

    var id: Self { self }

    var title: String {
        switch self {
        case .half: "½ orbit"
        case .one: "1 orbit"
        case .two: "2 orbits"
        case .four: "4 orbits"
        }
    }

    func seconds(for object: ZenithObject) -> TimeInterval {
        object.elements.period * rawValue
    }

    func sampleCount() -> Int {
        max(120, Int(rawValue * 168) + 1)
    }
}

enum OLGroundElevationMask: Double, CaseIterable, Identifiable, Sendable {
    case horizon = 0
    case low = 10
    case clear = 25
    case overhead = 45

    var id: Self { self }
    var title: String { "\(Int(rawValue))° minimum" }
}

struct OLGroundMapLayers: Equatable, Sendable {
    var grid = true
    var pastTrack = true
    var coverage = true
    var darkness = false
    var visibleTrack = true
}

struct OLGroundTrackRequest: Hashable, Sendable {
    let object: ZenithObject
    let start: Date
    let span: OLGroundTrackSpan
    let observer: VesperObserver
    let elevation: OLGroundElevationMask

    var duration: TimeInterval { span.seconds(for: object) }

    init(object: ZenithObject, at date: Date, span: OLGroundTrackSpan, observer: VesperObserver, elevation: OLGroundElevationMask) {
        let interval = date.timeIntervalSinceReferenceDate
        self.start = Date(timeIntervalSinceReferenceDate: floor(interval / 10) * 10)
        self.object = object
        self.span = span
        self.observer = observer
        self.elevation = elevation
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(object)
        hasher.combine(start)
        hasher.combine(span)
        hasher.combine(observer.name)
        hasher.combine(observer.latitude)
        hasher.combine(observer.longitude)
        hasher.combine(observer.elevation)
        hasher.combine(elevation)
    }

    func date(at fraction: Double) -> Date {
        start.addingTimeInterval(duration * ZenithUnits.limit(fraction, to: 0...1))
    }

    func fraction(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return ZenithUnits.limit(date.timeIntervalSince(start) / duration, to: 0...1)
    }

    func isSameFlight(as other: Self) -> Bool {
        object == other.object && span == other.span && observer == other.observer && elevation == other.elevation
    }
}

struct OLGroundTrackData: Sendable {
    let request: OLGroundTrackRequest
    let future: [ZenithTrackPoint]
    let past: [ZenithTrackPoint]
    let visible: [[ZenithTrackPoint]]
    let passes: [ZenithPass]

    init(request: OLGroundTrackRequest) {
        self.request = request
        future = ZenithOrbit.groundTrack(for: request.object, from: request.start, duration: request.duration, count: request.span.sampleCount())
        let previousPeriod = request.object.elements.period
        past = ZenithOrbit.groundTrack(
            for: request.object, from: request.start.addingTimeInterval(-previousPeriod),
            duration: previousPeriod, count: 168
        )
        passes = ZenithForecast.passes(
            for: request.object, observer: request.observer.location, from: request.start,
            duration: request.duration, minimumElevation: request.elevation.rawValue
        )
        visible = passes.map { pass in
            let count = max(3, min(120, Int(ceil(pass.duration / max(1, previousPeriod / 240))) + 1))
            return ZenithOrbit.groundTrack(for: request.object, from: pass.rise, duration: pass.duration, count: count)
        }
    }

    func pass(after date: Date) -> ZenithPass? {
        passes.first { $0.set >= date }
    }

    func closestFutureSample(to mapPoint: CGPoint, in size: CGSize, within distance: CGFloat = 22) -> ZenithTrackPoint? {
        let projection = OLGroundMapProjection(size: size)
        let nearby = future.map { sample in
            (sample, projection.distance(from: mapPoint, to: projection.point(for: sample.location)))
        }
        guard let closest = nearby.min(by: { $0.1 < $1.1 }), closest.1 <= distance else { return nil }
        return closest.0
    }
}

struct OLGroundMapProjection {
    let size: CGSize

    var bounds: CGRect { CGRect(origin: .zero, size: size) }

    func point(for location: ZenithLocation) -> CGPoint {
        point(latitude: location.latitude, longitude: location.longitude)
    }

    func point(latitude: Double, longitude: Double) -> CGPoint {
        CGPoint(x: (longitude + 180) / 360 * size.width, y: (90 - latitude) / 180 * size.height)
    }

    func latitude(at y: CGFloat) -> Double {
        guard size.height > 0 else { return 0 }
        return 90 - ZenithUnits.limit(Double(y / size.height), to: 0...1) * 180
    }

    func longitude(at x: CGFloat) -> Double {
        guard size.width > 0 else { return 0 }
        return ZenithUnits.limit(Double(x / size.width), to: 0...1) * 360 - 180
    }

    func location(at point: CGPoint) -> ZenithLocation {
        ZenithLocation(latitude: latitude(at: point.y), longitude: longitude(at: point.x), altitude: 0)
    }

    func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
        let horizontal = abs(first.x - second.x)
        return hypot(min(horizontal, max(0, size.width - horizontal)), first.y - second.y)
    }

    func wrappedMarkers(at point: CGPoint, margin: CGFloat) -> [CGPoint] {
        var markers = [point]
        if point.x < margin { markers.append(CGPoint(x: point.x + size.width, y: point.y)) }
        if size.width - point.x < margin { markers.append(CGPoint(x: point.x - size.width, y: point.y)) }
        return markers
    }

    func segments(_ samples: [ZenithLocation]) -> [[CGPoint]] {
        guard let first = samples.first else { return [] }
        var paths = [[point(for: first)]]
        var previous = first
        for location in samples.dropFirst() {
            if let seam = crossing(from: previous, to: location) {
                paths[paths.count - 1].append(seam.exit)
                paths.append([seam.entry])
            }
            paths[paths.count - 1].append(point(for: location))
            previous = location
        }
        return paths
    }

    private func crossing(from first: ZenithLocation, to next: ZenithLocation) -> (exit: CGPoint, entry: CGPoint)? {
        let difference = next.longitude - first.longitude
        guard abs(difference) > 180 else { return nil }
        let edge: Double = difference < 0 ? 180 : -180
        let continuous = next.longitude + (difference < 0 ? 360 : -360)
        let fraction = abs(continuous - first.longitude) > 1e-9 ? (edge - first.longitude) / (continuous - first.longitude) : 0.5
        let latitude = ZenithUnits.interpolate(first.latitude, next.latitude, fraction: fraction)
        return (point(latitude: latitude, longitude: edge), point(latitude: latitude, longitude: -edge))
    }
}

enum OLGroundMapMath {
    static func footprint(center: ZenithLocation, minimumElevation: Double) -> [ZenithLocation] {
        let angularRadius = ZenithEarth.footprintAngle(altitude: center.altitude, minimumElevation: minimumElevation)
        guard angularRadius > 0 else { return [] }
        return (0...144).map { index in
            destination(from: center, angularRadius: angularRadius, bearing: Double(index) / 144 * ZenithUnits.twoPi)
        }
    }

    static func destination(from origin: ZenithLocation, angularRadius: Double, bearing: Double) -> ZenithLocation {
        let latitude = ZenithUnits.radians(origin.latitude)
        let longitude = ZenithUnits.radians(origin.longitude)
        let projectedLatitude = ZenithUnits.inverseSine(
            sin(latitude) * cos(angularRadius) + cos(latitude) * sin(angularRadius) * cos(bearing)
        )
        let projectedLongitude = longitude + atan2(
            sin(bearing) * sin(angularRadius) * cos(latitude),
            cos(angularRadius) - sin(latitude) * sin(projectedLatitude)
        )
        return ZenithLocation(
            latitude: ZenithUnits.degrees(projectedLatitude),
            longitude: ZenithUnits.signedDegrees(ZenithUnits.degrees(projectedLongitude)), altitude: 0
        )
    }

    static func darkInterval(at longitude: Double, relativeTo sun: ZenithLocation) -> ClosedRange<Double>? {
        let declination = ZenithUnits.radians(sun.latitude)
        let hourAngle = ZenithUnits.radians(longitude - sun.longitude)
        let slope = sin(declination)
        let intercept = cos(declination) * cos(hourAngle)
        if abs(slope) < 0.0001 {
            return intercept < 0 ? (-90...90) : nil
        }
        let boundary = ZenithUnits.degrees(atan(-intercept / slope))
        return slope > 0 ? (-90...boundary) : (boundary...90)
    }

    static func sunLocation(at date: Date) -> ZenithLocation {
        let point = OLGlobeCoordinate.sunPosition(at: date)
        return ZenithLocation(
            latitude: Double(OLGlobeCoordinate.degrees(OLGlobeCoordinate.latitude(of: point))),
            longitude: Double(OLGlobeCoordinate.degrees(OLGlobeCoordinate.longitude(of: point))),
            altitude: 0
        )
    }

    static func compassPoint(azimuth: Double) -> String {
        let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((ZenithUnits.degreesWrapped(azimuth) / 45).rounded()) % directions.count
        return directions[index]
    }

    static func observer(at point: CGPoint, in size: CGSize) -> VesperObserver {
        let coordinate = OLGroundMapProjection(size: size).location(at: point)
        return VesperObserver(name: "Map pin", latitude: coordinate.latitude, longitude: coordinate.longitude, elevation: 0)
    }
}
