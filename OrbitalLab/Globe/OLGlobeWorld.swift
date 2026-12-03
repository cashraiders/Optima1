import SceneKit
import UIKit
import simd

@MainActor
final class OLGlobeWorld {
    static let pickableCategory = 1 << 2
    static let terrainCategory = 1 << 3

    let scene = SCNScene()
    let cameraNode = SCNNode()
    let tracksRoot = SCNNode()

    private let grid = SCNNode()
    private let atmosphere = SCNNode()
    private let ambientLight = SCNNode()
    private let keyLight = SCNNode()
    private let fillLight = SCNNode()
    private let decorativeGuides = SCNNode()
    private var lastLightingDate: Date?
    private var dayNightEnabled = false

    init() {
        installCamera()
        installTerrain()
        installLighting()
        installGuideRings()
        scene.rootNode.addChildNode(tracksRoot)
    }

    func apply(_ options: OLGlobeOptions, date: Date) {
        grid.isHidden = !options.showGrid
        decorativeGuides.isHidden = !options.showGrid
        atmosphere.isHidden = !options.showAtmosphere
        updateLighting(date: date, dayNight: options.showDayNight)
    }

    func placeCamera(_ pose: OLGlobeCameraPose) {
        cameraNode.simdPosition = pose.position
        cameraNode.look(at: SCNVector3Zero)
        cameraNode.camera?.zNear = Double(max(0.004, (pose.distance - 1) / 160))
        cameraNode.camera?.zFar = Double(max(40, pose.zoomBounds.upperBound * 2 + pose.frameRadius))
    }

    private func installCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = OLGlobeCameraPose.verticalFieldOfView
        camera.projectionDirection = .vertical
        camera.wantsHDR = false
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
    }

    private func installTerrain() {
        let globe = SCNNode(geometry: OLGlobeMesh.sphere(radius: 1))
        globe.categoryBitMask = Self.terrainCategory
        globe.geometry?.firstMaterial = makeEarthMaterial()
        scene.rootNode.addChildNode(globe)
        installGrid()
        installAtmosphere()
    }

    private func installGrid() {
        let minor = SCNNode(geometry: OLGlobeMesh.makeGrid(radius: 1.002, primary: false))
        let major = SCNNode(geometry: OLGlobeMesh.makeGrid(radius: 1.003, primary: true))
        minor.geometry?.firstMaterial = Self.flatMaterial(UIColor(red: 0.34, green: 0.56, blue: 0.71, alpha: 0.29), writesDepth: false)
        major.geometry?.firstMaterial = Self.flatMaterial(UIColor(red: 0.45, green: 0.69, blue: 0.84, alpha: 0.37), writesDepth: false)
        minor.renderingOrder = 2
        major.renderingOrder = 2
        grid.addChildNode(minor)
        grid.addChildNode(major)
        scene.rootNode.addChildNode(grid)
    }

    private func installAtmosphere() {
        let shell = SCNSphere(radius: 1.018)
        shell.segmentCount = 90
        shell.firstMaterial = makeAtmosphereMaterial()
        atmosphere.geometry = shell
        atmosphere.renderingOrder = 1
        scene.rootNode.addChildNode(atmosphere)
    }

    private func installGuideRings() {
        let first = SCNNode(geometry: OLGlobeMesh.guide(at: 15, radius: 1.29, depth: 0))
        first.geometry?.firstMaterial = Self.flatMaterial(UIColor(red: 0.35, green: 0.62, blue: 0.77, alpha: 0.17), writesDepth: false)
        let second = SCNNode(geometry: OLGlobeMesh.guide(at: -24, radius: 1.44, depth: 0.035))
        second.geometry?.firstMaterial = Self.flatMaterial(UIColor(red: 0.40, green: 0.67, blue: 0.85, alpha: 0.12), writesDepth: false)
        decorativeGuides.addChildNode(first)
        decorativeGuides.addChildNode(second)
        scene.rootNode.addChildNode(decorativeGuides)
    }

    private func installLighting() {
        configure(ambientLight, type: .ambient, intensity: 570, color: UIColor(red: 0.54, green: 0.69, blue: 0.83, alpha: 1))
        configure(keyLight, type: .directional, intensity: 1240, color: UIColor(red: 0.88, green: 0.96, blue: 1, alpha: 1))
        configure(fillLight, type: .directional, intensity: 250, color: UIColor(red: 0.43, green: 0.66, blue: 1, alpha: 1))
        aim(keyLight, from: SIMD3<Float>(4.0, 6.5, 6.8))
        aim(fillLight, from: SIMD3<Float>(5, -3, -7))
    }

    private func configure(_ node: SCNNode, type: SCNLight.LightType, intensity: CGFloat, color: UIColor) {
        let light = SCNLight()
        light.type = type
        light.intensity = intensity
        light.color = color
        node.light = light
        scene.rootNode.addChildNode(node)
    }

    private func aim(_ node: SCNNode, from position: SIMD3<Float>) {
        node.simdPosition = position
        node.look(at: SCNVector3Zero)
    }

    private func updateLighting(date: Date, dayNight: Bool) {
        let modeChanged = dayNight != dayNightEnabled
        let elapsed = lastLightingDate.map { abs(date.timeIntervalSince($0)) } ?? .infinity
        guard modeChanged || (dayNight && elapsed > 45) else { return }

        dayNightEnabled = dayNight
        lastLightingDate = date
        ambientLight.light?.intensity = dayNight ? 260 : 570
        keyLight.light?.intensity = dayNight ? 1480 : 1240
        fillLight.light?.intensity = dayNight ? 0 : 250
        aim(keyLight, from: dayNight ? OLGlobeCoordinate.sunPosition(at: date) : SIMD3<Float>(4.0, 6.5, 6.8))
    }

    private func makeEarthMaterial() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = UIImage(named: "OLGlobeEarth") ?? UIColor(red: 0.07, green: 0.16, blue: 0.25, alpha: 1)
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .clamp
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 8
        material.specular.contents = UIColor(red: 0.08, green: 0.10, blue: 0.15, alpha: 1)
        material.shininess = 25
        material.emission.contents = UIColor(red: 0.012, green: 0.022, blue: 0.034, alpha: 1)
        return material
    }

    private func makeAtmosphereMaterial() -> SCNMaterial {
        let material = Self.flatMaterial(UIColor(red: 0.22, green: 0.43, blue: 0.68, alpha: 0.53), writesDepth: false)
        material.cullMode = .front
        material.shaderModifiers = [.fragment: """
            #pragma transparent
            #pragma body
            float facing = clamp(abs(dot(normalize(_surface.normal), normalize(-_surface.position))), 0.0, 1.0);
            float limb = pow(1.0 - facing, 3.9);
            _output.color.a = limb * 0.58;
            """]
        return material
    }

    static func flatMaterial(_ color: UIColor, writesDepth: Bool = true) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        material.writesToDepthBuffer = writesDepth
        material.blendMode = .alpha
        return material
    }
}
