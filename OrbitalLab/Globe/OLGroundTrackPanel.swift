import SwiftUI

struct OLGroundTrackPanel: View {
    let object: ZenithObject
    let date: Date
    let observer: VesperObserver
    var units: VesperUnits = .metric
    var onObserverChange: ((VesperObserver) -> Void)? = nil

    @Environment(\.scenePhase) private var scenePhase

    @State private var viewingSpan: OLGroundTrackSpan = .one
    @State private var viewingMask: OLGroundElevationMask = .low
    @State private var layers = OLGroundMapLayers()
    @State private var fraction = 0.0
    @State private var isPlaying = false
    @State private var pickedObserver: VesperObserver?
    @State private var pinMode = false
    @State private var trackData: OLGroundTrackData?

    var body: some View {
        let request = OLGroundTrackRequest(object: object, at: date, span: viewingSpan, observer: activeObserver, elevation: viewingMask)
        let currentData = trackData.flatMap { $0.request.isSameFlight(as: request) ? $0 : nil }
        let mapTime = fraction == 0 ? date : request.date(at: fraction)
        let state = ZenithOrbit.state(for: object, at: mapTime)
        let look = state.look(from: activeObserver.location)

        VStack(alignment: .leading, spacing: 13) {
            header()
            OLGroundTrackCanvas(
                data: currentData, state: state, observer: activeObserver, elevation: viewingMask, layers: layers,
                pinMode: pinMode, onTap: { point, size in tapMap(at: point, in: size, displays: currentData) }
            )
            legends()
            timeline(state: state, seconds: request.duration)
            observerControls()
            readout(state: state, look: look)
            if let data = currentData, data.request == request {
                passSummary(data.pass(after: state.date), at: state.date, request: request)
            }
        }
        .padding(14)
        .lumenPanel(radius: 19)
        .task(id: request) { await load(request) }
        .task(id: isPlaying) { await playTimeline() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { pausePlayback() }
        }
        .onChange(of: observer) { _, _ in pickedObserver = nil }
        .onChange(of: object.id) { _, _ in resetTimeline() }
    }

    private var activeObserver: VesperObserver {
        pickedObserver ?? observer
    }

    private func header() -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ground track")
                    .font(LumenType.heading(18))
                    .foregroundStyle(LumenColor.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(object.name)
                    .font(LumenType.body(12))
                    .foregroundStyle(LumenColor.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            spanMenu()
            layersMenu()
        }
    }

    private func spanMenu() -> some View {
        Menu {
            ForEach(OLGroundTrackSpan.allCases) { span in
                Button {
                    setSpan(span)
                } label: {
                    if span == viewingSpan {
                        Label(span.title, systemImage: "checkmark")
                    } else {
                        Text(span.title)
                    }
                }
            }
        } label: {
            OLGroundControlChip(title: viewingSpan.title, icon: "clock", showsChevron: true)
        }
        .accessibilityLabel("Track duration")
        .accessibilityValue(viewingSpan.title)
    }

    private func layersMenu() -> some View {
        Menu {
            Toggle("Coordinate grid", isOn: $layers.grid)
            Toggle("Past trajectory", isOn: $layers.pastTrack)
            Toggle("Visibility footprint", isOn: $layers.coverage)
            Toggle("Observer-visible track", isOn: $layers.visibleTrack)
            Toggle("Night shading", isOn: $layers.darkness)
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(LumenColor.cyan)
                .frame(width: 40, height: 36)
                .background(LumenColor.elevated, in: RoundedRectangle(cornerRadius: 9))
        }
        .accessibilityLabel("Map layers")
    }

    private func legends() -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                orbitLegend()
                observerLegend()
                if layers.visibleTrack { OLGroundMapLegend(name: "Visible", color: LumenColor.mint, symbol: nil) }
                if layers.pastTrack { OLGroundMapLegend(name: "Past", color: LumenColor.blue, symbol: nil) }
            }
            HStack(spacing: 12) {
                orbitLegend()
                observerLegend()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func orbitLegend() -> OLGroundMapLegend {
        OLGroundMapLegend(name: "Ground track", color: LumenColor.cyan, symbol: "circle.circle.fill")
    }

    private func observerLegend() -> OLGroundMapLegend {
        OLGroundMapLegend(name: "Observer", color: LumenColor.amber, symbol: "smallcircle.filled.circle")
    }

    private func timeline(state: ZenithState, seconds: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                playbackButton()
                Text("\(VesperFormat.shortClock(state.date)) UTC")
                    .font(LumenType.mono(11))
                    .foregroundStyle(LumenColor.primary)
                Spacer()
                if fraction > 0 {
                    Button("Reset time", action: resetTimeline)
                        .font(LumenType.label(11))
                        .foregroundStyle(LumenColor.cyan)
                } else {
                    Text("REFERENCE TIME")
                        .font(LumenType.mono(9))
                        .foregroundStyle(LumenColor.muted)
                }
            }
            Slider(value: $fraction, in: 0...1, onEditingChanged: { editing in
                if editing { pausePlayback() }
            })
                .tint(LumenColor.cyan)
                .accessibilityLabel("Ground track time")
                .accessibilityValue(VesperFormat.timestamp(state.date))
            HStack {
                Text("START")
                Spacer()
                Text("+\(VesperFormat.duration(seconds))")
            }
            .font(LumenType.mono(9))
            .foregroundStyle(LumenColor.muted)
        }
    }

    private func observerControls() -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                observerMenu()
                Spacer(minLength: 0)
                elevationMenu()
            }
            VStack(alignment: .leading, spacing: 8) {
                observerMenu()
                elevationMenu()
            }
        }
    }

    private func observerMenu() -> some View {
        Menu {
            Button {
                pinMode.toggle()
            } label: {
                Label(pinMode ? "Cancel map selection" : "Place observer on map", systemImage: "mappin.and.ellipse")
            }
            ForEach(VesperObserver.samples) { sample in
                Button {
                    chooseObserver(sample)
                } label: {
                    if sample == activeObserver {
                        Label(sample.name, systemImage: "checkmark")
                    } else {
                        Text(sample.name)
                    }
                }
            }
        } label: {
            OLGroundControlChip(title: activeObserver.name, icon: "location", showsChevron: true, accent: LumenColor.amber)
        }
        .accessibilityLabel("Observer location")
        .accessibilityValue(activeObserver.name)
    }

    private func elevationMenu() -> some View {
        Menu {
            ForEach(OLGroundElevationMask.allCases) { mask in
                Button {
                    viewingMask = mask
                } label: {
                    if mask == viewingMask {
                        Label(mask.title, systemImage: "checkmark")
                    } else {
                        Text(mask.title)
                    }
                }
            }
        } label: {
            OLGroundControlChip(title: viewingMask.title, icon: "angle", showsChevron: true)
        }
        .accessibilityLabel("Minimum elevation")
        .accessibilityValue(viewingMask.title)
    }

    private func readout(state: ZenithState, look: ZenithHorizon) -> some View {
        let isVisible = look.isVisible(above: viewingMask.rawValue)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 3) {
                Text(VesperFormat.latitude(state.location.latitude))
                Text("·").foregroundStyle(LumenColor.muted)
                Text(VesperFormat.longitude(state.location.longitude))
                Spacer(minLength: 5)
                Label(isVisible ? "In view" : "Out of view", systemImage: isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(isVisible ? LumenColor.mint : LumenColor.muted)
            }
            .font(LumenType.mono(10))
            .foregroundStyle(LumenColor.secondary)
            HStack(alignment: .top, spacing: 8) {
                OLGroundReadoutCell(title: "ALTITUDE", value: units.distance(state.altitude))
                OLGroundReadoutCell(title: "ELEVATION", value: VesperFormat.degrees(look.elevation))
                OLGroundReadoutCell(title: "AZIMUTH", value: azimuthLabel(look.azimuth))
                OLGroundReadoutCell(title: "RANGE", value: units.distance(look.range))
            }
        }
        .padding(10)
        .background(LumenColor.background.opacity(0.57), in: RoundedRectangle(cornerRadius: 12))
    }

    private func passSummary(_ pass: ZenithPass?, at moment: Date, request: OLGroundTrackRequest) -> some View {
        Group {
            if let pass {
                Button {
                    seek(to: request.fraction(at: pass.peak))
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        Text(pass.contains(moment) ? "Show pass peak" : "Next pass peak")
                        Spacer()
                        Text("\(VesperFormat.shortClock(pass.peak)) UTC")
                        Image(systemName: "arrow.right")
                    }
                    .font(LumenType.label(11))
                    .foregroundStyle(LumenColor.mint)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Moves the map to maximum elevation.")
            } else {
                Text("No pass above \(Int(viewingMask.rawValue))° in the selected time window")
                    .font(LumenType.body(11))
                    .foregroundStyle(LumenColor.muted)
            }
        }
    }

    private func azimuthLabel(_ angle: Double) -> String {
        "\(VesperFormat.degrees(angle, digits: 0)) \(OLGroundMapMath.compassPoint(azimuth: angle))"
    }

    private func load(_ request: OLGroundTrackRequest) async {
        let work = Task.detached(priority: .userInitiated) {
            OLGroundTrackData(request: request)
        }
        let result = await work.value
        if !Task.isCancelled { trackData = result }
    }

    private func setSpan(_ span: OLGroundTrackSpan) {
        let elapsed = viewingSpan.seconds(for: object) * fraction
        viewingSpan = span
        seek(to: elapsed / span.seconds(for: object))
    }

    private func resetTimeline() {
        seek(to: 0)
    }

    private func playbackButton() -> some View {
        Button(action: togglePlayback) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(LumenColor.cyan)
                .frame(width: 32, height: 30)
                .background(LumenColor.elevated, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause ground track playback" : "Play ground track timeline")
    }

    private func togglePlayback() {
        if isPlaying {
            pausePlayback()
        } else {
            if fraction >= 1 { fraction = 0 }
            isPlaying = true
        }
    }

    private func pausePlayback() {
        isPlaying = false
    }

    private func seek(to progress: Double) {
        pausePlayback()
        fraction = ZenithUnits.limit(progress, to: 0...1)
    }

    private func playTimeline() async {
        guard isPlaying else { return }
        let clock = ContinuousClock()
        var previous = clock.now
        while isPlaying && !Task.isCancelled {
            do {
                try await clock.sleep(for: .milliseconds(80))
            } catch {
                return
            }
            let current = clock.now
            advancePlayback(by: previous.duration(to: current))
            previous = current
        }
    }

    private func advancePlayback(by elapsed: Duration) {
        let components = elapsed.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        fraction = min(1, fraction + min(seconds, 0.2) / 20)
        if fraction >= 1 { pausePlayback() }
    }

    private func chooseObserver(_ choice: VesperObserver) {
        pickedObserver = choice
        onObserverChange?(choice)
        pinMode = false
    }

    private func tapMap(at point: CGPoint, in size: CGSize, displays data: OLGroundTrackData?) {
        if pinMode {
            chooseObserver(OLGroundMapMath.observer(at: point, in: size))
        } else if let data, let sample = data.closestFutureSample(to: point, in: size) {
            seek(to: data.request.fraction(at: sample.date))
        }
    }
}

private struct OLGroundControlChip: View {
    let title: String
    let icon: String
    var showsChevron = false
    var accent = LumenColor.cyan

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .foregroundStyle(accent)
            Text(title)
                .foregroundStyle(LumenColor.primary)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(LumenColor.muted)
            }
        }
        .font(LumenType.label(11))
        .frame(minHeight: 36)
        .padding(.horizontal, 9)
        .background(LumenColor.elevated, in: RoundedRectangle(cornerRadius: 9))
        .lineLimit(1)
    }
}

private struct OLGroundMapLegend: View {
    let name: String
    let color: Color
    let symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
            } else {
                Capsule()
                    .fill(color)
                    .frame(width: 9, height: 2)
            }
            Text(name)
                .font(LumenType.body(10))
                .foregroundStyle(LumenColor.secondary)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct OLGroundReadoutCell: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(LumenType.mono(8))
                .foregroundStyle(LumenColor.muted)
            Text(value)
                .font(LumenType.label(11))
                .foregroundStyle(LumenColor.primary)
                .minimumScaleFactor(0.73)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
