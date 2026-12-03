import SwiftUI

private enum VesperExplorerSheet: String, Identifiable {
    case time, details, display

    var id: Self { self }
}

struct VesperExplorer: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var camera = OLGlobeCameraAction()
    @State private var sheet: VesperExplorerSheet?

    private var tracked: [ZenithObject] { workspace.tracked(in: catalog.objects) }
    private var selected: ZenithObject? { workspace.selected(in: catalog.objects) }
    private var units: VesperUnits { workspace.display.units }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                masthead
                introduction
                hero
                VesperTimeline(workspace: workspace, setTime: openTime)
                if let selected {
                    focus(selected)
                }
                tracks
            }
            .padding(.horizontal, 17)
            .padding(.top, 9)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .lumenPage()
        .task { await runClock() }
        .sheet(item: $sheet, content: sheetContent)
    }

    private var masthead: some View {
        HStack(spacing: 9) {
            Image(systemName: "circle.hexagongrid")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(LumenColor.cyan)
                .frame(width: 35, height: 35)
                .background(LumenColor.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            Text("Orbital Lab")
                .font(LumenType.heading(17))
                .foregroundStyle(LumenColor.primary)
            Spacer()
            Button(action: openFeed) {
                LumenPill(title: catalog.status.title, color: catalog.status.isOnline ? LumenColor.mint : LumenColor.cyan, icon: "dot.radiowaves.left.and.right")
                    .frame(minHeight: 42)
            }
            .buttonStyle(LumenPress())
            .accessibilityHint("Opens catalog connection settings")
        }
    }

    private var introduction: some View {
        LumenPageTitle(title: "Orbit explorer", subtitle: "Track satellites around a 3D Earth.")
    }

    private var hero: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 25)
                .fill(LinearGradient(colors: [LumenColor.panel, LumenColor.background], startPoint: .top, endPoint: .bottom))
            globe
            VStack {
                heroTop
                Spacer()
                heroBottom
            }
            .padding(13)
            RoundedRectangle(cornerRadius: 25)
                .strokeBorder(LumenColor.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .frame(height: 328)
        .clipShape(RoundedRectangle(cornerRadius: 25))
    }

    private var globe: some View {
        OLOrbitalGlobe(
            tracks: makeTracks(),
            selectedID: selected?.id,
            date: workspace.date,
            options: globeOptions(),
            camera: camera,
            onSelect: workspace.select
        )
        .accessibilityLabel("Interactive 3D globe")
    }

    private var heroTop: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(LumenColor.cyan).frame(width: 5, height: 5)
                    Text("EARTH VIEW")
                        .font(LumenType.mono(10))
                        .tracking(1)
                        .foregroundStyle(LumenColor.primary)
                }
                Text("WGS 84")
                    .font(LumenType.mono(9))
                    .tracking(0.7)
                    .foregroundStyle(LumenColor.muted)
            }
            .padding(9)
            .background(LumenColor.background.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
            .allowsHitTesting(false)
            Spacer()
            VStack(spacing: 6) {
                LumenIconButton(icon: "slider.horizontal.3", title: "Globe display", size: 36, action: openDisplay)
                LumenIconButton(icon: "plus", title: "Zoom in", size: 36, action: zoomIn)
                LumenIconButton(icon: "minus", title: "Zoom out", size: 36, action: zoomOut)
            }
        }
    }

    private var heroBottom: some View {
        HStack(alignment: .bottom) {
            if let selected {
                LumenPill(title: selected.name, color: LumenColor.cyan, icon: selected.category.vesperIcon)
                    .lineLimit(1)
                    .allowsHitTesting(false)
            } else {
                Text("Drag to rotate · Pinch to zoom")
                    .font(LumenType.mono(9))
                    .foregroundStyle(LumenColor.secondary)
                    .allowsHitTesting(false)
            }
            Spacer()
            if selected != nil {
                LumenIconButton(icon: "location.viewfinder", title: "Focus on selected object", size: 36, action: focusGlobe)
            }
            LumenIconButton(icon: "viewfinder", title: "Reset globe camera", size: 36, action: resetCamera)
        }
    }

    private var tracks: some View {
        VStack(spacing: 9) {
            LumenSectionHeading(title: "On your globe", actionTitle: "Add object", action: openCatalog)
            if tracked.isEmpty {
                LumenEmpty(icon: "satellite", title: "Your globe is empty", message: "Choose an object to see its orbit.", actionTitle: "Browse catalog", action: openCatalog)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(tracked.enumerated()), id: \.element.id) { index, object in
                        if index > 0 { LumenDivider().padding(.leading, 57) }
                        trackRow(object, color: LumenColor.track(index))
                    }
                }
                .lumenPanel(radius: 16)
            }
        }
    }

    private func trackRow(_ object: ZenithObject, color: Color) -> some View {
        HStack(spacing: 9) {
            Button {
                workspace.select(object.id)
            } label: {
                HStack(spacing: 10) {
                    LumenTileIcon(icon: object.category.vesperIcon, color: color, size: 35)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(object.name)
                            .font(LumenType.label(14))
                            .foregroundStyle(LumenColor.primary)
                            .lineLimit(1)
                        Text(object.category.vesperTitle)
                            .font(LumenType.mono(10))
                            .foregroundStyle(LumenColor.secondary)
                    }
                    Spacer()
                    if selected?.id == object.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(LumenColor.cyan)
                    }
                }
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            .accessibilityAddTraits(selected?.id == object.id ? .isSelected : [])
            Button {
                workspace.removeTrack(object.id)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(LumenColor.muted)
                    .frame(width: 39, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            .accessibilityLabel("Remove \(object.name)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 5)
    }

    private func focus(_ object: ZenithObject) -> some View {
        let metrics = ZenithOrbit.metrics(for: object, at: workspace.date)
        return VStack(alignment: .leading, spacing: 10) {
            LumenSectionHeading(title: object.name, actionTitle: "Details", action: openDetails)
            VesperMetricStrip(values: [
                .init(label: "Altitude", value: VesperFormat.number(units.distanceValue(metrics.altitude)), unit: units.distanceSymbol, icon: "arrow.up.forward"),
                .init(label: "Speed", value: VesperFormat.number(units.speedValue(metrics.speed), digits: 2), unit: units.speedSymbol, icon: "speedometer"),
                .init(label: "Period", value: VesperFormat.number(metrics.period / 60, digits: 1), unit: "min", icon: "clock")
            ])
        }
    }

    private func makeTracks() -> [OLGlobeTrack] {
        tracked.enumerated().map { index, object in
            OLGlobeTrack(object: object, color: LumenColor.track(index), date: workspace.date)
        }
    }

    private func globeOptions() -> OLGlobeOptions {
        var options = OLGlobeOptions()
        options.showGrid = workspace.display.grid
        options.showLabels = workspace.display.labels
        options.showAtmosphere = workspace.display.atmosphere
        options.autoRotate = workspace.display.rotation
        return options
    }

    private func openCatalog() { workspace.tab = .catalog }
    private func openFeed() { workspace.tab = .settings }
    private func openTime() { sheet = .time }
    private func openDetails() { sheet = .details }
    private func openDisplay() { sheet = .display }
    private func zoomIn() { camera = OLGlobeCameraAction(.zoomIn) }
    private func zoomOut() { camera = OLGlobeCameraAction(.zoomOut) }
    private func resetCamera() { camera = OLGlobeCameraAction(.reset) }
    private func focusGlobe() { camera = OLGlobeCameraAction(.focusSelection) }

    @ViewBuilder
    private func sheetContent(_ value: VesperExplorerSheet) -> some View {
        switch value {
        case .time:
            VesperTimeSheet(workspace: workspace)
                .lumenSheet()
        case .details:
            if let selected {
                VesperObjectSheet(object: selected, workspace: workspace)
                    .lumenSheet()
            }
        case .display:
            VStack(spacing: 15) {
                LumenSheetHeader(title: "Globe display")
                VesperDisplayGroup(workspace: workspace)
                    .padding(.horizontal, 17)
                Spacer()
            }
            .presentationDetents([.medium, .large])
            .lumenSheet()
        }
    }

    private func runClock() async {
        let clock = ContinuousClock()
        var previous = clock.now
        while !Task.isCancelled {
            let duration: Duration = workspace.isPlaying ? .milliseconds(125) : .seconds(1)
            do { try await Task.sleep(for: duration) } catch { return }
            let current = clock.now
            let elapsed = (current - previous).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            previous = current
            workspace.updateClock(at: .now, delta: min(seconds, 1))
        }
    }
}

struct VesperMetric: Identifiable {
    let label: String
    let value: String
    let unit: String
    let icon: String
    var id: String { label }
}

struct VesperMetricStrip: View {
    let values: [VesperMetric]

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            ForEach(values) { value in
                tile(value)
            }
        }
    }

    private func tile(_ item: VesperMetric) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(item.label).font(LumenType.label(11))
            } icon: {
                Image(systemName: item.icon).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(LumenColor.cyan)
            }
            .foregroundStyle(LumenColor.secondary)
            Text(item.value)
                .font(LumenType.number(20))
                .foregroundStyle(LumenColor.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.57)
            if !item.unit.isEmpty {
                Text(item.unit).font(LumenType.mono(10)).foregroundStyle(LumenColor.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 11)
        .padding(.horizontal, 10)
        .lumenPanel(radius: 14)
        .accessibilityElement(children: .combine)
    }
}

struct VesperTimeline: View {
    let workspace: VesperWorkspace
    let setTime: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            header
            controls
        }
        .padding(11)
        .lumenPanel(radius: 17)
    }

    private var header: some View {
        HStack {
            Button(action: setTime) {
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 13, weight: .medium))
                    Text(VesperFormat.clock(workspace.date))
                        .font(LumenType.number(16))
                        .lineLimit(1)
                    Text("UTC").font(LumenType.mono(9)).foregroundStyle(LumenColor.muted)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(LumenColor.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            .accessibilityLabel("Set date and time")
            Spacer()
            Button(action: live) {
                LumenPill(title: workspace.isLive ? "LIVE" : "GO LIVE", color: workspace.isLive ? LumenColor.mint : LumenColor.cyan, icon: "circle.fill")
            }
            .buttonStyle(LumenPress())
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            playbackButton("gobackward.15", accessibility: "Back 15 minutes", action: rewind)
            playbackButton(workspace.isPlaying ? "pause.fill" : "play.fill", accessibility: workspace.isPlaying ? "Pause playback" : "Play timeline", action: workspace.togglePlayback)
            playbackButton("goforward.15", accessibility: "Forward 15 minutes", action: advance)
            Spacer(minLength: 4)
            Menu {
                ForEach(VesperTimelineRate.allCases) { rate in
                    Button {
                        choose(rate)
                    } label: {
                        if workspace.rate == rate { Label(rate.title, systemImage: "checkmark") }
                        else { Text(rate.title) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(workspace.rate.title).font(LumenType.mono(12))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(LumenColor.cyan)
                .padding(.horizontal, 10)
                .frame(minHeight: 39)
                .background(LumenColor.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Playback speed, \(workspace.rate.title)")
        }
    }

    private func playbackButton(_ icon: String, accessibility: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(LumenColor.cyan)
                .frame(minWidth: 43, minHeight: 39)
                .background(LumenColor.elevated, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(LumenPress())
        .accessibilityLabel(accessibility)
    }

    private func live() { workspace.goLive() }
    private func rewind() { workspace.jump(-900) }
    private func advance() { workspace.jump(900) }
    private func choose(_ rate: VesperTimelineRate) { workspace.rate = rate }
}

struct VesperTimeSheet: View {
    let workspace: VesperWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Date
    @State private var anchor = Date.now
    @State private var offset: Double = 0

    init(workspace: VesperWorkspace) {
        self.workspace = workspace
        _chosen = State(initialValue: workspace.date)
        _offset = State(initialValue: min(86_400, max(-86_400, workspace.date.timeIntervalSinceNow)))
    }

    var body: some View {
        VStack(spacing: 16) {
            LumenSheetHeader(title: "Timeline", closeTitle: "Cancel")
            VStack(alignment: .leading, spacing: 17) {
                Text("UTC date and time").font(LumenType.label()).foregroundStyle(LumenColor.secondary)
                DatePicker("Simulation date and time", selection: $chosen, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .environment(\.timeZone, VesperFormat.utc)
                LumenDivider()
                HStack {
                    Text("Quick scrub").font(LumenType.label())
                    Spacer()
                    Text(VesperFormat.elapsed(offset)).font(LumenType.mono())
                }
                .foregroundStyle(LumenColor.secondary)
                Slider(value: $offset, in: -86_400...86_400, step: 60)
                    .accessibilityLabel("Offset from current time")
                    .onChange(of: offset) { _, value in scrub(value) }
                HStack {
                    Text("−24 hours")
                    Spacer()
                    Text("+24 hours")
                }
                .font(LumenType.mono(10))
                .foregroundStyle(LumenColor.muted)
            }
            .padding(16)
            .lumenPanel()
            LumenButton(title: "Set simulation time", icon: "clock", action: apply)
            Spacer()
        }
        .padding(.horizontal, 17)
        .presentationDetents([.medium, .large])
    }

    private func scrub(_ delta: TimeInterval) { chosen = anchor.addingTimeInterval(delta) }

    private func apply() {
        workspace.setDate(chosen)
        dismiss()
    }
}
