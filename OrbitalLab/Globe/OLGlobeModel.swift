import SwiftUI
import SceneKit
import simd

struct OLGlobePoint: Hashable {
    let x: Double
    let y: Double
    let z: Double

    var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }

    var scenePosition: SIMD3<Float> {
        let radius = OLGlobeCoordinate.earthRadiusKilometers
        return SIMD3(Float(x / radius), Float(z / radius), Float(-y / radius))
    }

    init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

struct OLGlobeTrack: Identifiable {
    let id: String
    let name: String
    let color: Color
    let path: [OLGlobePoint]
    let position: OLGlobePoint?
    var pathRotation: Float = 0

    var visiblePosition: SIMD3<Float>? {
        guard let position, position.isFinite else { return nil }
        let vector = position.scenePosition
        return simd_length(vector) >= 0.9999 ? vector : nil
    }

    var frameRadius: Float {
        let radii = path.lazy.filter(\.isFinite).map { simd_length($0.scenePosition) }
        return max(1, radii.max() ?? 0, visiblePosition.map { simd_length($0) } ?? 0)
    }
}

struct OLGlobeOptions: Equatable {
    var showGrid = true
    var showLabels = true
    var showAtmosphere = true
    var autoRotate = false
    var showDayNight = false
    var showStars = true
}

struct OLGlobeCameraAction: Equatable {
    enum Command: Equatable {
        case reset
        case zoomIn
        case zoomOut
        case focusSelection
    }

    let id = UUID()
    let command: Command?

    init(_ command: Command? = nil) {
        self.command = command
    }
}

enum OLGlobeCoordinate {
    static let earthRadiusKilometers = 6_378.137
    static let fullTurn = Float.pi * 2

    static func scenePoint(latitude: Float, longitude: Float, radius: Float = 1) -> SIMD3<Float> {
        let horizontal = cos(latitude) * radius
        return SIMD3(horizontal * cos(longitude), sin(latitude) * radius, -horizontal * sin(longitude))
    }

    static func latitude(of point: SIMD3<Float>) -> Float {
        let radius = simd_length(point)
        return radius > 0 ? asin(clamp(point.y / radius, min: -1, max: 1)) : 0
    }

    static func longitude(of point: SIMD3<Float>) -> Float {
        atan2(-point.z, point.x)
    }

    static func radians(_ degrees: Float) -> Float {
        degrees * .pi / 180
    }

    static func degrees(_ radians: Float) -> Float {
        radians * 180 / .pi
    }

    static func wrapped(_ angle: Float) -> Float {
        let value = (angle + .pi).truncatingRemainder(dividingBy: fullTurn)
        return (value < 0 ? value + fullTurn : value) - .pi
    }

    static func clamp<T: Comparable>(_ value: T, min lower: T, max upper: T) -> T {
        min(max(lower, value), upper)
    }

    static func scn(_ point: SIMD3<Float>) -> SCNVector3 {
        SCNVector3(point.x, point.y, point.z)
    }

    static func coordinatesLabel(for point: SIMD3<Float>) -> String {
        let latitude = degrees(latitude(of: point))
        let longitude = degrees(longitude(of: point))
        return String(format: "%.1f° %@, %.1f° %@", abs(latitude), latitude >= 0 ? "N" : "S", abs(longitude), longitude >= 0 ? "E" : "W")
    }

    static func sunPosition(at date: Date) -> SIMD3<Float> {
        let days = date.timeIntervalSince1970 / 86_400 - 10_957.5
        let anomaly = (357.529 + 0.98560028 * days) * Double.pi / 180
        let longitude = (280.459 + 0.98564736 * days + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * Double.pi / 180
        let obliquity = (23.439 - 0.00000036 * days) * Double.pi / 180
        let rightAscension = atan2(cos(obliquity) * sin(longitude), cos(longitude))
        let declination = asin(sin(obliquity) * sin(longitude))
        let sidereal = (280.46061837 + 360.98564736629 * days).truncatingRemainder(dividingBy: 360) * Double.pi / 180
        return scenePoint(latitude: Float(declination), longitude: wrapped(Float(rightAscension - sidereal)), radius: 12)
    }
}
