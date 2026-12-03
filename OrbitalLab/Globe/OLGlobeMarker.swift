import SceneKit
import SwiftUI
import UIKit

@MainActor
final class OLGlobeOrbitNode {
    private let container = SCNNode()
    private let line = SCNNode()
    private let marker = SCNNode()
    private let badge = SCNNode()
    private let reticle = SCNNode()
    private let bead = SCNNode()
    private let accessory = SCNNode()

    private var previousPath: [OLGlobePoint]?
    private var previousColor: Color?
    private var previousSelection: Bool?
    private var badgeName: String?
    private var badgeColor: Color?

    init(id: String, into root: SCNNode) {
        container.name = id
        root.addChildNode(container)
        prepareLine()
        prepareMarker()
    }

    var markerPosition: SIMD3<Float>? {
        marker.isHidden ? nil : marker.simdWorldPosition
    }

    func detach() {
        container.removeFromParentNode()
    }

    func apply(track: OLGlobeTrack, selected: Bool, showLabels: Bool) {
        let color = UIColor(track.color)
        line.eulerAngles.y = track.pathRotation
        let selectionChanged = selected != previousSelection
        let colorChanged = track.color != previousColor

        if track.path != previousPath || selectionChanged {
            line.geometry = OLGlobeMesh.orbit(track: track, selected: selected)
            updateLine(color: color, selected: selected)
        } else if colorChanged {
            updateLine(color: color, selected: selected)
        }

        if colorChanged || selectionChanged {
            updateMarker(color: color, selected: selected)
        }

        if selected, showLabels, badgeName != track.name || badgeColor != track.color {
            updateBadge(name: track.name, color: color)
            badgeName = track.name
            badgeColor = track.color
        }
        moveMarker(to: track.visiblePosition)
        badge.isHidden = !showLabels || !selected

        previousPath = track.path
        previousColor = track.color
        previousSelection = selected
    }

    func resize(forCameraDistance distance: Float) {
        let scale = OLGlobeCoordinate.clamp(distance / 4.15, min: 0.48, max: 18)
        marker.simdScale = SIMD3<Float>(repeating: scale)
    }

    private func prepareLine() {
        line.categoryBitMask = OLGlobeWorld.pickableCategory
        container.addChildNode(line)
    }

    private func prepareMarker() {
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        accessory.constraints = [billboard]
        marker.isHidden = true
        marker.categoryBitMask = OLGlobeWorld.pickableCategory
        bead.categoryBitMask = OLGlobeWorld.pickableCategory
        reticle.categoryBitMask = OLGlobeWorld.pickableCategory
        reticle.renderingOrder = 4
        badge.renderingOrder = 5
        badge.categoryBitMask = OLGlobeWorld.pickableCategory
        bead.renderingOrder = 3
        bead.geometry = SCNSphere(radius: 0.021)
        marker.addChildNode(bead)
        accessory.addChildNode(reticle)
        accessory.addChildNode(badge)
        marker.addChildNode(accessory)
        container.addChildNode(marker)
    }

    private func updateLine(color: UIColor, selected: Bool) {
        let material = OLGlobeWorld.flatMaterial(color.withAlphaComponent(selected ? 0.94 : 0.56))
        material.isDoubleSided = true
        line.geometry?.firstMaterial = material
        line.renderingOrder = selected ? 2 : 1
    }

    private func updateMarker(color: UIColor, selected: Bool) {
        bead.geometry = SCNSphere(radius: selected ? 0.024 : 0.019)
        bead.geometry?.firstMaterial = OLGlobeWorld.flatMaterial(selected ? color.mixedWithWhite(amount: 0.46) : color)
        let outer = SCNPlane(width: selected ? 0.178 : 0.102, height: selected ? 0.178 : 0.102)
        outer.firstMaterial = Self.overlayMaterial(OLGlobeBadgeCanvas.reticle(color: color, selected: selected))
        reticle.geometry = outer
    }

    private func moveMarker(to position: SIMD3<Float>?) {
        marker.isHidden = position == nil
        if let position { marker.simdPosition = position }
    }

    private func updateBadge(name: String, color: UIColor) {
        let image = OLGlobeBadgeCanvas.badge(name: name, color: color)
        let height: CGFloat = 0.158
        let width = height * image.size.width / image.size.height
        let plane = SCNPlane(width: width, height: height)
        plane.firstMaterial = Self.overlayMaterial(image)
        badge.geometry = plane
        badge.position = SCNVector3(Float(width / 2 + 0.105), 0.035, 0)
    }

    private static func overlayMaterial(_ image: UIImage) -> SCNMaterial {
        let material = OLGlobeWorld.flatMaterial(.white, writesDepth: false)
        material.diffuse.contents = image
        material.diffuse.mipFilter = .linear
        material.isDoubleSided = true
        return material
    }
}

@MainActor
private enum OLGlobeBadgeCanvas {
    static func badge(name: String, color: UIColor) -> UIImage {
        let name = String(name.prefix(24)).uppercased()
        let font = UIFont(name: "AvenirNext-DemiBold", size: 25) ?? .monospacedSystemFont(ofSize: 24, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.mixedWithWhite(amount: 0.68), .kern: 1.15]
        let value = NSAttributedString(string: name, attributes: attributes)
        let size = CGSize(width: ceil(value.size().width) + 56, height: 56)
        return image(size: size) { _ in
            let outline = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 2), cornerRadius: 17)
            UIColor(red: 0.04, green: 0.08, blue: 0.13, alpha: 0.94).setFill()
            outline.fill()
            color.withAlphaComponent(0.42).setStroke()
            outline.lineWidth = 2
            outline.stroke()
            color.setFill()
            UIBezierPath(ovalIn: CGRect(x: 15, y: 24, width: 8, height: 8)).fill()
            value.draw(at: CGPoint(x: 33, y: (size.height - value.size().height) / 2))
        }
    }

    static func reticle(color: UIColor, selected: Bool) -> UIImage {
        let size = CGSize(width: 160, height: 160)
        return image(size: size) { context in
            let center = CGPoint(x: 80, y: 80)
            glow(color: color, center: center, context: context)
            let circle = UIBezierPath(ovalIn: CGRect(x: 32, y: 32, width: 96, height: 96))
            circle.lineWidth = selected ? 3.5 : 2.6
            color.withAlphaComponent(selected ? 0.94 : 0.76).setStroke()
            circle.stroke()
            if selected { crosshairs(color: color) }
        }
    }

    private static func glow(color: UIColor, center: CGPoint, context: CGContext) {
        let ramp = [color.withAlphaComponent(0.33).cgColor, color.withAlphaComponent(0.09).cgColor, color.withAlphaComponent(0).cgColor]
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: ramp as CFArray, locations: [0, 0.52, 1]) {
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 8, endCenter: center, endRadius: 77, options: [])
        }
    }

    private static func crosshairs(color: UIColor) {
        let axis: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 80, y: 21), CGPoint(x: 80, y: 35)),
            (CGPoint(x: 80, y: 125), CGPoint(x: 80, y: 139)),
            (CGPoint(x: 21, y: 80), CGPoint(x: 35, y: 80)),
            (CGPoint(x: 125, y: 80), CGPoint(x: 139, y: 80))
        ]
        let lines = UIBezierPath()
        for (start, end) in axis {
            lines.move(to: start)
            lines.addLine(to: end)
        }
        color.withAlphaComponent(0.84).setStroke()
        lines.lineWidth = 3
        lines.lineCapStyle = .round
        lines.stroke()
    }

    private static func image(size: CGSize, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
    }
}

private extension UIColor {
    func mixedWithWhite(amount: CGFloat) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return self }
        return UIColor(
            red: red + (1 - red) * amount, green: green + (1 - green) * amount,
            blue: blue + (1 - blue) * amount, alpha: alpha
        )
    }
}
