import SceneKit
import SwiftUI
import UIKit
import simd

struct OLOrbitalGlobe: View {
    let tracks: [OLGlobeTrack]
    let selectedID: String?
    let date: Date
    var options = OLGlobeOptions()
    var camera = OLGlobeCameraAction()
    var onSelect: (String) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if options.showStars {
                OLGlobeStarfield()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }

            if options.showAtmosphere {
                OLGlobeAmbientGlow()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }

            OLGlobeSceneBridge(
                tracks: tracks,
                selectedID: selectedID,
                date: date,
                options: options,
                camera: camera,
                enableMotion: !reduceMotion && scenePhase == .active,
                onSelect: onSelect
            )
        }
        .ignoresSafeArea(.keyboard)
        .clipped()
    }
}

private struct OLGlobeSceneBridge: UIViewRepresentable {
    let tracks: [OLGlobeTrack]
    let selectedID: String?
    let date: Date
    let options: OLGlobeOptions
    let camera: OLGlobeCameraAction
    let enableMotion: Bool
    let onSelect: (String) -> Void

    func makeUIView(context: Context) -> OLGlobeViewport {
        let view = OLGlobeViewport(frame: .zero, options: nil)
        context.coordinator.install(on: view)
        return view
    }

    func updateUIView(_ view: OLGlobeViewport, context: Context) {
        context.coordinator.render(
            tracks: tracks,
            selectedID: selectedID,
            date: date,
            options: options,
            action: camera,
            enableMotion: enableMotion,
            onSelect: onSelect
        )
    }

    func makeCoordinator() -> OLGlobeSurfaceController {
        OLGlobeSurfaceController()
    }

    static func dismantleUIView(_ view: OLGlobeViewport, coordinator: OLGlobeSurfaceController) {
        coordinator.detach()
    }
}

private struct OLGlobeAmbientGlow: View {
    var body: some View {
        GeometryReader { geometry in
            let radius = min(geometry.size.width, geometry.size.height) * 0.47
            RadialGradient(
                colors: [Color(red: 0.16, green: 0.37, blue: 0.56).opacity(0.33), .clear],
                center: .center,
                startRadius: radius * 0.45,
                endRadius: radius
            )
        }
    }
}

private struct OLGlobeStarfield: View {
    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            for star in OLGlobeStar.chart {
                let center = CGPoint(x: star.x * size.width, y: star.y * size.height)
                let bounds = CGRect(x: center.x - star.radius, y: center.y - star.radius, width: star.radius * 2, height: star.radius * 2)
                context.fill(Path(ellipseIn: bounds), with: .color(star.color))
            }
        }
    }
}

private struct OLGlobeStar {
    let x: CGFloat
    let y: CGFloat
    let radius: CGFloat
    let color: Color

    static let chart = makeChart()

    private static func makeChart() -> [Self] {
        var seed: UInt64 = 838_080_743
        return (0..<120).map { index in
            let x = sample(&seed)
            let y = sample(&seed)
            let opacity = 0.14 + sample(&seed) * 0.39
            let size: CGFloat = index.isMultiple(of: 13) ? 0.88 : 0.28 + sample(&seed) * 0.37
            let temperature = sample(&seed)
            return Self(
                x: x, y: y, radius: size,
                color: Color(red: 0.58 + temperature * 0.24, green: 0.73 + temperature * 0.13, blue: 0.92).opacity(opacity)
            )
        }
    }

    private static func sample(_ seed: inout UInt64) -> CGFloat {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat((seed >> 32) & 0xffff) / 65_535
    }
}

extension OLGlobeTrack {
    init(object: ZenithObject, color: Color, date: Date, sampleDate: Date? = nil) {
        let position = ZenithOrbit.state(for: object, at: date).earthFixedPosition
        let geometryDate = sampleDate ?? object.elements.epoch
        let path = ZenithOrbit.samples(for: object, at: geometryDate).map { sample in
            OLGlobePoint(x: sample.x, y: sample.y, z: sample.z)
        }
        self.init(
            id: object.id, name: object.name, color: color, path: path,
            position: OLGlobePoint(x: position.x, y: position.y, z: position.z),
            pathRotation: Float(ZenithEarth.siderealAngle(at: geometryDate) - ZenithEarth.siderealAngle(at: date))
        )
    }
}
