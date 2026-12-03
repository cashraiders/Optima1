import SwiftUI

struct VesperSplash: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            LumenColor.background.ignoresSafeArea()
            RadialGradient(colors: [LumenColor.cyan.opacity(0.09), .clear], center: .center, startRadius: 0, endRadius: 265)
                .ignoresSafeArea()
            VStack(spacing: 24) {
                TimelineView(.animation(paused: reduceMotion)) { context in
                    VesperOrbitArtwork(kind: .explore, phase: reduceMotion ? 0.27 : phase(at: context.date), compact: true)
                        .frame(width: 136, height: 136)
                }
                VStack(spacing: 9) {
                    Text("Orbital Lab")
                        .font(LumenType.display(32))
                        .tracking(-0.7)
                        .foregroundStyle(LumenColor.primary)
                    Text("Initializing workspace")
                        .font(LumenType.mono(11))
                        .foregroundStyle(LumenColor.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func phase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
    }
}

enum VesperIntroPage: Int, CaseIterable, Identifiable {
    case explore
    case design
    case forecast

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .explore: "See Earth in orbit."
        case .design: "Design your own orbit."
        case .forecast: "Look ahead in time."
        }
    }

    var description: String {
        switch self {
        case .explore: "Follow real satellites over a 3D Earth and move through time to see where they go."
        case .design: "Build a virtual spacecraft, tune its orbital elements, and save a scenario to run again."
        case .forecast: "Predict a pass from a ground station or estimate how closely two objects will approach."
        }
    }

    var label: String {
        switch self {
        case .explore: "3D globe"
        case .design: "Orbit designer"
        case .forecast: "Pass forecasting"
        }
    }

    var color: Color {
        switch self {
        case .explore: LumenColor.cyan
        case .design: LumenColor.lavender
        case .forecast: LumenColor.mint
        }
    }
}

struct VesperIntroduction: View {
    let onFinish: () -> Void
    @State private var page = VesperIntroPage.explore

    var body: some View {
        VStack(spacing: 0) {
            topBar
            TabView(selection: $page) {
                ForEach(VesperIntroPage.allCases) { item in
                    VesperIntroContent(page: item).tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            controls
        }
        .lumenPage()
    }

    private var topBar: some View {
        HStack {
            HStack(spacing: 7) {
                Image(systemName: "circle.hexagongrid")
                    .foregroundStyle(LumenColor.cyan)
                Text("Orbital Lab")
                    .font(LumenType.label(15))
                    .foregroundStyle(LumenColor.primary)
            }
            Spacer()
            Button("Skip", action: onFinish)
                .font(LumenType.label(14))
                .foregroundStyle(LumenColor.secondary)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 25)
    }

    private var controls: some View {
        VStack(spacing: 19) {
            HStack(spacing: 7) {
                ForEach(VesperIntroPage.allCases) { item in
                    indicator(item)
                }
            }
            LumenButton(title: page == .forecast ? "Open Orbital Lab" : "Continue", icon: "arrow.right", action: advance)
        }
        .padding(.horizontal, 25)
        .padding(.bottom, 15)
    }

    private func indicator(_ item: VesperIntroPage) -> some View {
        Button {
            move(to: item)
        } label: {
            Capsule()
                .fill(item == page ? LumenColor.cyan : LumenColor.line)
                .frame(width: item == page ? 22 : 7, height: 6)
                .frame(minWidth: 26, minHeight: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(item == page ? .isSelected : [])
    }

    private func move(to value: VesperIntroPage) {
        withAnimation(.easeInOut(duration: 0.25)) { page = value }
    }

    private func advance() {
        if let next = VesperIntroPage(rawValue: page.rawValue + 1) { move(to: next) }
        else { onFinish() }
    }
}

struct VesperIntroContent: View {
    let page: VesperIntroPage

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    VesperOrbitArtwork(kind: page, phase: 0.14 + Double(page.rawValue) * 0.14)
                        .frame(height: min(max(proxy.size.height * 0.49, 150), 330))
                        .accessibilityHidden(true)
                    copy
                }
                .frame(minHeight: proxy.size.height)
                .padding(.horizontal, 24)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var copy: some View {
        VStack(spacing: 12) {
            Text(page.title)
                .font(LumenType.display(38))
                .tracking(-1.3)
                .lineLimit(2)
                .foregroundStyle(LumenColor.primary)
                .accessibilityAddTraits(.isHeader)
            Text(page.description)
                .font(LumenType.body(17))
                .foregroundStyle(LumenColor.secondary)
                .padding(.horizontal, 8)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct VesperOrbitArtwork: View {
    let kind: VesperIntroPage
    let phase: Double
    var compact = false

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * (compact ? 0.30 : 0.29)
            drawGrid(context, center: center, radius: radius)
            if !compact { drawStars(context, size: size) }
            drawPlanet(context, center: center, radius: radius)
            drawOrbits(context, center: center, radius: radius)
        }
        .background {
            if !compact {
                RadialGradient(colors: [kind.color.opacity(0.13), .clear], center: .center, startRadius: 20, endRadius: 175)
            }
        }
        .accessibilityHidden(true)
    }

    private func rect(center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private func dot(_ context: GraphicsContext, at point: CGPoint, radius: CGFloat, color: Color) {
        context.fill(Path(ellipseIn: rect(center: point, radius: radius)), with: .color(color))
    }

    private func drawGrid(_ context: GraphicsContext, center: CGPoint, radius: CGFloat) {
        for index in 1...4 {
            let circle = Path(ellipseIn: rect(center: center, radius: radius * (1 + 0.16 * CGFloat(index))))
            context.stroke(circle, with: .color(kind.color.opacity(0.085)), style: StrokeStyle(lineWidth: 0.8, dash: index % 2 == 0 ? [2, 6] : []))
        }
        let width = radius * 1.78
        var cross = Path()
        cross.move(to: CGPoint(x: center.x - width, y: center.y))
        cross.addLine(to: CGPoint(x: center.x + width, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: center.y - width))
        cross.addLine(to: CGPoint(x: center.x, y: center.y + width))
        context.stroke(cross, with: .color(kind.color.opacity(0.15)), style: StrokeStyle(lineWidth: 0.6, dash: [3, 5]))
    }

    private func drawStars(_ context: GraphicsContext, size: CGSize) {
        for index in 0..<37 {
            let x = Double((index * 347 + 71) % 991) / 991 * size.width
            let y = Double((index * 233 + 83) % 701) / 701 * size.height
            dot(context, at: CGPoint(x: x, y: y), radius: index.isMultiple(of: 7) ? 1.25 : 0.6,
                color: Color.white.opacity(index.isMultiple(of: 7) ? 0.4 : 0.18))
        }
    }

    private func drawPlanet(_ context: GraphicsContext, center: CGPoint, radius: CGFloat) {
        let globe = Path(ellipseIn: rect(center: center, radius: radius))
        let highlight = CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.32)
        context.fill(globe, with: .radialGradient(
            Gradient(colors: [kind.color.opacity(0.25), LumenColor.panel, LumenColor.background]),
            center: highlight, startRadius: 0, endRadius: radius * 1.5
        ))
        context.stroke(globe, with: .color(kind.color.opacity(0.5)), lineWidth: 1)
        for split in [-0.58, -0.29, 0, 0.29, 0.58] {
            let lineRadius = radius * sqrt(1 - split * split)
            let lineBounds = CGRect(x: center.x - lineRadius, y: center.y + split * radius - lineRadius * 0.16, width: lineRadius * 2, height: lineRadius * 0.32)
            context.stroke(Path(ellipseIn: lineBounds), with: .color(kind.color.opacity(0.18)), lineWidth: 0.65)
        }
        for multiplier in [0.37, 0.74] {
            let lineBounds = CGRect(x: center.x - radius * multiplier, y: center.y - radius, width: radius * multiplier * 2, height: radius * 2)
            context.stroke(Path(ellipseIn: lineBounds), with: .color(kind.color.opacity(0.18)), lineWidth: 0.65)
        }
    }

    private func orbitPoint(_ angle: Double, center: CGPoint, radius: CGFloat, skew: Double, height: Double) -> CGPoint {
        let x = cos(angle) * radius
        let y = sin(angle) * radius * height
        return CGPoint(x: center.x + x * cos(skew) - y * sin(skew), y: center.y + x * sin(skew) + y * cos(skew))
    }

    private func ellipse(center: CGPoint, radius: CGFloat, skew: Double, height: Double) -> Path {
        Path { line in
            line.move(to: orbitPoint(0, center: center, radius: radius, skew: skew, height: height))
            for index in 1...96 {
                line.addLine(to: orbitPoint(Double(index) / 96 * .pi * 2, center: center, radius: radius, skew: skew, height: height))
            }
            line.closeSubpath()
        }
    }

    private func drawOrbits(_ context: GraphicsContext, center: CGPoint, radius: CGFloat) {
        let tracks: [(Double, Double, Double)] = compact ? [(1.54, -0.53, 0.43)] : [(1.55, -0.55, 0.42), (1.28, 0.69, 0.60), (1.43, 0.14, 0.27)]
        for (index, track) in tracks.enumerated() {
            let (scale, skew, height) = track
            let orbit = ellipse(center: center, radius: radius * scale, skew: skew, height: height)
            context.stroke(orbit, with: .color(kind.color.opacity(index == 0 ? 0.76 : 0.27)), style: StrokeStyle(lineWidth: index == 0 ? 1.45 : 0.7, dash: index == 2 ? [3, 5] : []))
            let marker = orbitPoint((phase + Double(index) * 0.29) * .pi * 2, center: center, radius: radius * scale, skew: skew, height: height)
            dot(context, at: marker, radius: index == 0 ? 9 : 5, color: kind.color.opacity(0.13))
            dot(context, at: marker, radius: index == 0 ? 4 : 2.5, color: kind.color)
            if index == 0 { dot(context, at: marker, radius: 1.5, color: .white) }
        }
    }
}
