import UIKit
import simd

struct OLGlobeCameraPose {
    static let defaultLatitude = OLGlobeCoordinate.radians(18)
    static let defaultLongitude = OLGlobeCoordinate.radians(-19)
    static let verticalFieldOfView = 36.0

    var latitude = Self.defaultLatitude
    var longitude = Self.defaultLongitude
    var distance: Float = 4.8
    var frameRadius: Float = 1

    var position: SIMD3<Float> {
        OLGlobeCoordinate.scenePoint(latitude: latitude, longitude: longitude, radius: distance)
    }

    var zoomBounds: ClosedRange<Float> {
        1.45...max(10, frameRadius * 7.5)
    }

    mutating func reset(frameRadius: Float, aspect: CGFloat) {
        latitude = Self.defaultLatitude
        longitude = Self.defaultLongitude
        self.frameRadius = frameRadius
        distance = Self.fittedDistance(for: frameRadius, aspect: aspect)
    }

    mutating func resize(from oldAspect: CGFloat, to newAspect: CGFloat) {
        let oldFit = Self.fittedDistance(for: frameRadius, aspect: oldAspect)
        let newFit = Self.fittedDistance(for: frameRadius, aspect: newAspect)
        zoom(to: distance * newFit / oldFit)
    }

    mutating func setFrameRadius(_ radius: Float) {
        frameRadius = radius
        zoom(to: distance)
    }

    mutating func focus(on point: SIMD3<Float>, aspect: CGFloat) {
        latitude = constrainLatitude(OLGlobeCoordinate.latitude(of: point))
        longitude += OLGlobeCoordinate.wrapped(OLGlobeCoordinate.longitude(of: point) - longitude)
        zoom(to: Self.fittedDistance(for: max(simd_length(point), 1), aspect: aspect))
    }

    mutating func translate(x: CGFloat, y: CGFloat) {
        let scale: Float = max(0.005, min(0.013, 0.007 + (distance - 3) * 0.001))
        longitude = OLGlobeCoordinate.wrapped(longitude - Float(x) * scale)
        latitude = constrainLatitude(latitude + Float(y) * scale)
    }

    mutating func rotate(by displacement: Float) {
        longitude = OLGlobeCoordinate.wrapped(longitude + displacement)
    }

    mutating func zoom(by multiplier: Float) {
        zoom(to: distance * multiplier)
    }

    mutating func zoom(to requestedDistance: Float) {
        distance = OLGlobeCoordinate.clamp(requestedDistance, min: zoomBounds.lowerBound, max: zoomBounds.upperBound)
    }

    private func constrainLatitude(_ value: Float) -> Float {
        let limit = OLGlobeCoordinate.radians(88)
        return OLGlobeCoordinate.clamp(value, min: -limit, max: limit)
    }

    static func fittedDistance(for radius: Float, aspect: CGFloat) -> Float {
        let halfVerticalField = OLGlobeCoordinate.radians(Float(verticalFieldOfView) * 0.5)
        let halfHorizontalField = atan(tan(halfVerticalField) * Float(max(0.35, aspect)))
        let limitingField = min(halfVerticalField, halfHorizontalField)
        return max(1.6, radius * 1.19 / sin(limitingField))
    }
}
