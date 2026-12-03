import SwiftUI
import UIKit

struct OLGroundTrackCanvas: View {
    let data: OLGroundTrackData?
    let state: ZenithState
    let observer: VesperObserver
    let elevation: OLGroundElevationMask
    let layers: OLGroundMapLayers
    let pinMode: Bool
    let onTap: (CGPoint, CGSize) -> Void

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let renderer = OLGroundTrackPainter(context: context, size: size)
                renderer.render(data: data, state: state, observer: observer, elevation: elevation, layers: layers)
            }
            .gesture(SpatialTapGesture().onEnded { event in onTap(event.location, geometry.size) })
            .overlay(alignment: .topLeading) {
                if pinMode { pinPrompt }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(pinMode ? LumenColor.amber.opacity(0.65) : LumenColor.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 13))
        }
        .aspectRatio(2, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Satellite world map")
        .accessibilityValue("\(VesperFormat.latitude(state.location.latitude)), \(VesperFormat.longitude(state.location.longitude))")
        .accessibilityHint("Use the time slider to move along the ground track.")
    }

    private var pinPrompt: some View {
        Label("Tap to place observer", systemImage: "location")
            .font(LumenType.mono(9))
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .foregroundStyle(LumenColor.amber)
            .background(.black.opacity(0.84), in: Capsule())
            .padding(8)
            .allowsHitTesting(false)
    }
}

private struct OLGroundTrackPainter {
    private static let texture = UIImage(named: "OLGlobeEarth")

    var context: GraphicsContext
    let projection: OLGroundMapProjection

    init(context: GraphicsContext, size: CGSize) {
        self.context = context
        projection = OLGroundMapProjection(size: size)
    }

    func render(
        data: OLGroundTrackData?,
        state: ZenithState,
        observer: VesperObserver,
        elevation: OLGroundElevationMask,
        layers: OLGroundMapLayers
    ) {
        drawEarth()
        if layers.darkness { drawNight(at: state.date) }
        if layers.grid { drawGrid() }
        if let data {
            if layers.pastTrack { drawPast(data.past) }
            drawFuture(data.future)
            if layers.visibleTrack { drawVisibility(data.visible) }
        }
        if layers.coverage { drawFootprint(at: state.location, elevation: elevation.rawValue) }
        drawObserver(observer.location)
        drawSatellite(state.location)
    }

    private func drawEarth() {
        context.fill(Path(projection.bounds), with: .color(LumenColor.background))
        if let texture = Self.texture {
            context.draw(context.resolve(Image(uiImage: texture)), in: projection.bounds)
        }
    }

    private func drawNight(at date: Date) {
        let sun = OLGroundMapMath.sunLocation(at: date)
        var area = Path()
        let width = projection.size.width / 144
        for index in 0..<144 {
            let center = (CGFloat(index) + 0.5) * width
            let longitude = projection.longitude(at: center)
            guard let dark = OLGroundMapMath.darkInterval(at: longitude, relativeTo: sun) else { continue }
            let top = projection.point(latitude: dark.upperBound, longitude: longitude).y
            let bottom = projection.point(latitude: dark.lowerBound, longitude: longitude).y
            area.addRect(CGRect(x: CGFloat(index) * width, y: top, width: width + 0.15, height: bottom - top))
        }
        context.fill(area, with: .color(.black.opacity(0.47)))
        let subsolarPoint = projection.point(for: sun)
        fillCircle(at: subsolarPoint, radius: 2.8, color: LumenColor.amber.opacity(0.9))
    }

    private func drawGrid() {
        let color = LumenColor.secondary.opacity(0.18)
        for degree in stride(from: -60, through: 60, by: 30) {
            let y = projection.point(latitude: Double(degree), longitude: 0).y
            let left = CGPoint(x: 0, y: y)
            let right = CGPoint(x: projection.size.width, y: y)
            stroke([left, right], color: color, style: StrokeStyle(lineWidth: 0.6, dash: degree == 0 ? [] : [2, 4]))
        }
        for degree in stride(from: -150, through: 150, by: 30) {
            let x = projection.point(latitude: 0, longitude: Double(degree)).x
            let top = CGPoint(x: x, y: 0)
            let bottom = CGPoint(x: x, y: projection.size.height)
            stroke([top, bottom], color: color, style: StrokeStyle(lineWidth: 0.6, dash: degree == 0 ? [] : [2, 4]))
        }
    }

    private func drawPast(_ samples: [ZenithTrackPoint]) {
        drawLocations(samples.map(\.location), color: LumenColor.blue.opacity(0.51), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [2.5, 3.5]))
    }

    private func drawFuture(_ samples: [ZenithTrackPoint]) {
        let locations = samples.map(\.location)
        drawLocations(locations, color: LumenColor.background.opacity(0.79), style: StrokeStyle(lineWidth: 4.1, lineCap: .round, lineJoin: .round))
        drawLocations(locations, color: LumenColor.cyan.opacity(0.86), style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round))
        if let last = locations.last {
            filledEndpoint(at: projection.point(for: last))
        }
    }

    private func drawVisibility(_ intervals: [[ZenithTrackPoint]]) {
        for samples in intervals {
            drawLocations(samples.map(\.location), color: LumenColor.mint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawFootprint(at location: ZenithLocation, elevation: Double) {
        let boundary = OLGroundMapMath.footprint(center: location, minimumElevation: elevation)
        let style = StrokeStyle(lineWidth: 0.95, lineCap: .round, dash: [3, 3])
        drawLocations(boundary, color: LumenColor.cyan.opacity(0.62), style: style)
    }

    private func drawObserver(_ location: ZenithLocation) {
        let center = projection.point(for: location)
        for point in projection.wrappedMarkers(at: center, margin: 8) {
            fillCircle(at: point, radius: 9, color: LumenColor.amber.opacity(0.12))
            strokeCircle(at: point, radius: 5, color: LumenColor.amber.opacity(0.83), width: 1.2)
            fillCircle(at: point, radius: 2.2, color: LumenColor.amber)
        }
    }

    private func drawSatellite(_ location: ZenithLocation) {
        let center = projection.point(for: location)
        for point in projection.wrappedMarkers(at: center, margin: 10) {
            fillCircle(at: point, radius: 10, color: LumenColor.cyan.opacity(0.14))
            fillCircle(at: point, radius: 5.6, color: LumenColor.background)
            strokeCircle(at: point, radius: 5.6, color: LumenColor.cyan, width: 1.25)
            fillCircle(at: point, radius: 2.9, color: LumenColor.primary)
        }
    }

    private func filledEndpoint(at point: CGPoint) {
        strokeCircle(at: point, radius: 2.75, color: LumenColor.cyan.opacity(0.8), width: 1.2)
    }

    private func drawLocations(_ locations: [ZenithLocation], color: Color, style: StrokeStyle) {
        for segment in projection.segments(locations) {
            stroke(segment, color: color, style: style)
        }
    }

    private func stroke(_ points: [CGPoint], color: Color, style: StrokeStyle) {
        guard let first = points.first, points.count > 1 else { return }
        var path = Path()
        path.move(to: first)
        path.addLines(Array(points.dropFirst()))
        context.stroke(path, with: .color(color), style: style)
    }

    private func fillCircle(at point: CGPoint, radius: CGFloat, color: Color) {
        context.fill(circle(at: point, radius: radius), with: .color(color))
    }

    private func strokeCircle(at point: CGPoint, radius: CGFloat, color: Color, width: CGFloat) {
        context.stroke(circle(at: point, radius: radius), with: .color(color), lineWidth: width)
    }

    private func circle(at point: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
    }
}
