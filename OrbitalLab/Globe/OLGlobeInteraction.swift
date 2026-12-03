import SceneKit
import UIKit
import simd

@MainActor
final class OLGlobeViewport: SCNView {
    var onLayout: ((CGSize) -> Void)?
    var onWindowChange: ((Bool) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?(bounds.size)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?(window != nil)
    }
}

@MainActor
final class OLGlobeSurfaceController: NSObject, UIGestureRecognizerDelegate {
    private let world = OLGlobeWorld()
    private weak var surface: OLGlobeViewport?
    private var orbitNodes: [String: OLGlobeOrbitNode] = [:]
    private var tracks: [OLGlobeTrack] = []
    private var selectedID: String?
    private var cameraActionID: UUID?
    private var pose = OLGlobeCameraPose()
    private var aspect: CGFloat = 1
    private var initialFrameEstablished = false
    private var enableMotion = true
    private var autoRotate = false
    private var displayed = false
    private var displayLink: CADisplayLink?
    private var timeOfLastFrame: CFTimeInterval = 0
    private var resumeRotationAt: CFTimeInterval = 0
    private var activeRecognizers = Set<ObjectIdentifier>()
    private var onSelect: (String) -> Void = { _ in }

    func install(on view: OLGlobeViewport) {
        surface = view
        view.scene = world.scene
        view.pointOfView = world.cameraNode
        view.backgroundColor = .clear
        view.isOpaque = false
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.onLayout = { [weak self] in self?.resize(to: $0) }
        view.onWindowChange = { [weak self] in self?.setDisplayed($0) }
        configureGestures(on: view)
        configureAccessibility(on: view)
        applyCamera(animated: false)
    }

    func detach() {
        stopRotation()
        surface?.onLayout = nil
        surface?.onWindowChange = nil
        surface?.scene = nil
        surface = nil
    }

    func render(
        tracks: [OLGlobeTrack],
        selectedID: String?,
        date: Date,
        options: OLGlobeOptions,
        action: OLGlobeCameraAction,
        enableMotion: Bool,
        onSelect: @escaping (String) -> Void
    ) {
        let selectionChanged = self.selectedID != selectedID
        let oldRadius = pose.frameRadius
        self.tracks = tracks
        self.selectedID = selectedID
        self.onSelect = onSelect
        self.enableMotion = enableMotion
        autoRotate = options.autoRotate

        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        world.apply(options, date: date)
        reconcileNodes(tracks: tracks, options: options)
        SCNTransaction.commit()

        let radius = currentFrameRadius()
        pose.setFrameRadius(radius)
        if !initialFrameEstablished {
            initialFrameEstablished = true
            resetCamera(animated: false)
        } else if selectionChanged, needsNewFraming(oldRadius: oldRadius, radius: radius) {
            resetCamera(animated: enableMotion)
        } else {
            resizeMarkers()
        }

        if cameraActionID != action.id {
            cameraActionID = action.id
            if let command = action.command { run(command) }
        }

        updateAccessibility()
        updateRotation()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        let view = gestureRecognizer.view
        return view === otherGestureRecognizer.view && (gestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIPinchGestureRecognizer)
    }

    private func setDisplayed(_ value: Bool) {
        displayed = value
        updateRotation()
    }

    private func resize(to size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let newAspect = size.width / size.height
        guard abs(newAspect - aspect) > 0.002 else { return }
        let previous = aspect
        aspect = newAspect
        pose.resize(from: previous, to: newAspect)
        applyCamera(animated: false)
    }

    private func currentFrameRadius() -> Float {
        if let selected = selectedTrack() { return min(selected.frameRadius, 150) }
        return min(tracks.map(\.frameRadius).max() ?? 1, 150)
    }

    private func needsNewFraming(oldRadius: Float, radius: Float) -> Bool {
        radius > oldRadius * 1.36 || radius < oldRadius * 0.72
    }

    private func selectedTrack() -> OLGlobeTrack? {
        tracks.first { $0.id == selectedID }
    }

    private func reconcileNodes(tracks: [OLGlobeTrack], options: OLGlobeOptions) {
        let validIDs = Set(tracks.map(\.id))
        let expired = orbitNodes.keys.filter { !validIDs.contains($0) }
        for id in expired {
            orbitNodes.removeValue(forKey: id)?.detach()
        }

        for track in tracks {
            let node = orbitNodes[track.id] ?? OLGlobeOrbitNode(id: track.id, into: world.tracksRoot)
            orbitNodes[track.id] = node
            node.apply(track: track, selected: track.id == selectedID, showLabels: options.showLabels)
        }
    }

    private func run(_ command: OLGlobeCameraAction.Command) {
        pauseRotation()
        switch command {
        case .reset: resetCamera(animated: enableMotion)
        case .zoomIn: zoom(by: 0.82, animated: enableMotion)
        case .zoomOut: zoom(by: 1.22, animated: enableMotion)
        case .focusSelection: focusSelection()
        }
    }

    private func resetCamera(animated: Bool) {
        pose.reset(frameRadius: currentFrameRadius(), aspect: aspect)
        applyCamera(animated: animated)
    }

    private func focusSelection() {
        guard let point = selectedTrack()?.visiblePosition else {
            resetCamera(animated: enableMotion)
            return
        }
        pose.focus(on: point, aspect: aspect)
        applyCamera(animated: enableMotion)
    }

    private func applyCamera(animated: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.29 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        world.placeCamera(pose)
        resizeMarkers()
        SCNTransaction.commit()
    }

    private func resizeMarkers() {
        for node in orbitNodes.values {
            node.resize(forCameraDistance: pose.distance)
        }
    }

    private func zoom(by multiplier: Float, animated: Bool) {
        pose.zoom(by: multiplier)
        applyCamera(animated: animated)
    }

    private func configureGestures(on view: OLGlobeViewport) {
        let drag = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        drag.maximumNumberOfTouches = 2
        drag.delegate = self
        view.addGestureRecognizer(drag)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        pinch.delegate = self
        view.addGestureRecognizer(pinch)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(doubleTap)
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        captureInteraction(gesture)
        guard gesture.state == .changed, let view = surface else { return }
        let translation = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        pose.translate(x: translation.x, y: translation.y)
        applyCamera(animated: false)
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        captureInteraction(gesture)
        guard gesture.state == .changed, gesture.scale.isFinite, gesture.scale > 0 else { return }
        zoom(by: 1 / Float(gesture.scale), animated: false)
        gesture.scale = 1
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let view = surface else { return }
        let point = gesture.location(in: view)
        if let id = pickedOrbit(at: point, in: view) ?? closestMarker(at: point, in: view) {
            onSelect(id)
        }
    }

    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        if gesture.state == .ended { run(.reset) }
    }

    private func captureInteraction(_ gesture: UIGestureRecognizer) {
        let key = ObjectIdentifier(gesture)
        switch gesture.state {
        case .began: activeRecognizers.insert(key)
        case .ended, .cancelled, .failed: activeRecognizers.remove(key)
        default: break
        }
        pauseRotation()
    }

    private func pickedOrbit(at point: CGPoint, in view: OLGlobeViewport) -> String? {
        let hits = view.hitTest(point, options: [
            .searchMode: SCNHitTestSearchMode.all.rawValue,
            .ignoreHiddenNodes: true,
            .categoryBitMask: OLGlobeWorld.pickableCategory | OLGlobeWorld.terrainCategory
        ])
        for hit in hits {
            if hit.node.categoryBitMask == OLGlobeWorld.terrainCategory { return nil }
            if let id = orbitID(containing: hit.node) { return id }
        }
        return nil
    }

    private func orbitID(containing node: SCNNode) -> String? {
        var current: SCNNode? = node
        while let item = current, item !== world.tracksRoot {
            if let name = item.name, orbitNodes[name] != nil { return name }
            current = item.parent
        }
        return nil
    }

    private func closestMarker(at point: CGPoint, in view: OLGlobeViewport) -> String? {
        let camera = world.cameraNode.presentation.simdWorldPosition
        let candidate = orbitNodes.compactMap { entry -> (String, CGFloat)? in
            guard let position = entry.value.markerPosition, !isOcculted(position: position, from: camera) else { return nil }
            let projection = view.projectPoint(OLGlobeCoordinate.scn(position))
            guard (0...1).contains(projection.z) else { return nil }
            let distance = hypot(CGFloat(projection.x) - point.x, CGFloat(projection.y) - point.y)
            return distance < 29 ? (entry.key, distance) : nil
        }
        return candidate.min { $0.1 < $1.1 }?.0
    }

    private func isOcculted(position: SIMD3<Float>, from observer: SIMD3<Float>) -> Bool {
        let direction = position - observer
        let length = simd_length_squared(direction)
        guard length > 0.000001 else { return false }
        let fraction = OLGlobeCoordinate.clamp(-simd_dot(observer, direction) / length, min: 0, max: 1)
        return simd_length_squared(observer + direction * fraction) < 0.9994
    }

    private func pauseRotation() {
        resumeRotationAt = CACurrentMediaTime() + 1.6
    }

    private func updateRotation() {
        if autoRotate, displayed, enableMotion {
            startRotation()
        } else {
            stopRotation()
        }
    }

    private func startRotation() {
        guard displayLink == nil else { return }
        let callback = OLGlobeFrameCallback { [weak self] link in self?.rotateFrame(link) }
        let link = CADisplayLink(target: callback, selector: #selector(OLGlobeFrameCallback.fire(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopRotation() {
        displayLink?.invalidate()
        displayLink = nil
        timeOfLastFrame = 0
    }

    private func rotateFrame(_ link: CADisplayLink) {
        let elapsed = timeOfLastFrame > 0 ? min(0.095, link.timestamp - timeOfLastFrame) : 0
        timeOfLastFrame = link.timestamp
        guard activeRecognizers.isEmpty, link.timestamp >= resumeRotationAt, elapsed > 0 else { return }
        pose.rotate(by: Float(elapsed) * 0.045)
        applyCamera(animated: false)
    }

    private func configureAccessibility(on view: OLGlobeViewport) {
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Interactive Earth globe"
        view.accessibilityHint = "Use the actions menu to rotate, zoom, or center the selected satellite."
        view.accessibilityCustomActions = [
            globeAction("Rotate east") { $0.rotateForAccessibility(0.28) },
            globeAction("Rotate west") { $0.rotateForAccessibility(-0.28) },
            globeAction("Zoom in") { $0.run(.zoomIn) },
            globeAction("Zoom out") { $0.run(.zoomOut) },
            globeAction("Center selected orbit") { $0.run(.focusSelection) },
            globeAction("Reset view") { $0.run(.reset) }
        ]
    }

    private func globeAction(_ title: String, action: @escaping (OLGlobeSurfaceController) -> Void) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: title) { [weak self] _ in
            guard let self else { return false }
            action(self)
            return true
        }
    }

    private func rotateForAccessibility(_ angle: Float) {
        pauseRotation()
        pose.rotate(by: angle)
        applyCamera(animated: enableMotion)
        updateAccessibility()
    }

    private func updateAccessibility() {
        if let selected = selectedTrack(), let point = selected.visiblePosition {
            surface?.accessibilityValue = "\(selected.name), \(OLGlobeCoordinate.coordinatesLabel(for: point))"
        } else {
            surface?.accessibilityValue = "\(tracks.count) orbital \(tracks.count == 1 ? "track" : "tracks")"
        }
    }
}

@MainActor
private final class OLGlobeFrameCallback: NSObject {
    private let body: (CADisplayLink) -> Void

    init(_ body: @escaping (CADisplayLink) -> Void) {
        self.body = body
    }

    @objc func fire(_ displayLink: CADisplayLink) {
        body(displayLink)
    }
}
