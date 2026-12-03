import SwiftUI

struct VesperPassRequest: Equatable, Sendable {
    let object: ZenithObject
    let observer: VesperObserver
    let date: Date
    let span: VesperForecastSpan
    let elevation: Double

    func calculate() -> [ZenithPass] {
        ZenithForecast.passes(for: object, observer: observer.location, from: date, duration: span.seconds, minimumElevation: elevation)
    }

    func title() -> String { "\(object.name) · \(observer.name)" }

    func summary(_ passes: [ZenithPass], units: VesperUnits) -> String {
        let info = [title(), "From \(VesperFormat.timestamp(date)) · \(span.label)", "Elevation mask \(VesperFormat.degrees(elevation, digits: 0))"]
        return (info + passes.map { pass in
            "\(VesperFormat.timestamp(pass.rise)) to \(VesperFormat.timestamp(pass.set)) · peak \(VesperFormat.degrees(pass.maximumElevation)) · range \(units.distance(pass.minimumRange))"
        }).joined(separator: "\n")
    }
}

struct VesperPassTool: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var objectID: String?
    @State private var span = VesperForecastSpan.day
    @State private var start = VesperForecastStart.now
    @State private var mask = 10.0
    @State private var editObserver = false
    @State private var request: VesperPassRequest?
    @State private var results: [ZenithPass]?
    @State private var generation = UUID()
    @State private var job: Task<Void, Never>?
    @State private var expanded: ZenithPass.ID?

    private var inventory: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var object: ZenithObject? {
        inventory.first { $0.id == objectID } ?? workspace.selected(in: catalog.objects) ?? inventory.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VesperObjectSelector(title: "Object", objects: inventory, object: object, onSelect: setObject)
            observerButton
            VesperForecastOptions(span: $span, start: $start)
            elevationMask
            LumenButton(title: job == nil ? "Predict passes" : "Calculating…", icon: "antenna.radiowaves.left.and.right", action: predict)
                .disabled(job != nil || object == nil)
            forecastResults
            VesperExperimentNote(text: "Passes are geometric. A satellite can be above the horizon while it is in Earth’s shadow or too faint to see.")
        }
        .sheet(isPresented: $editObserver) {
            VesperObserverEditor(observer: workspace.observer, onSave: saveObserver).lumenSheet()
        }
        .onChange(of: span) { _, _ in invalidate() }
        .onChange(of: start) { _, _ in invalidate() }
        .onChange(of: mask) { _, _ in invalidate() }
        .onChange(of: object) { _, _ in invalidate() }
        .onDisappear(perform: invalidate)
    }

    private var observerButton: some View {
        VesperSettingButton(icon: "location", title: workspace.observer.name, subtitle: workspace.observer.coordinates, onTap: openObserver)
            .lumenPanel(radius: 13)
    }

    private var elevationMask: some View {
        VStack(spacing: 7) {
            HStack {
                Text("Minimum elevation").font(LumenType.label(13))
                Spacer()
                Text(VesperFormat.degrees(mask, digits: 0)).font(LumenType.mono())
            }
            .foregroundStyle(LumenColor.secondary)
            Slider(value: $mask, in: 0...60, step: 5)
                .accessibilityLabel("Minimum pass elevation")
        }
        .padding(12)
        .lumenPanel(radius: 13)
    }

    @ViewBuilder
    private var forecastResults: some View {
        if let results, let request {
            if results.isEmpty {
                LumenEmpty(icon: "antenna.radiowaves.left.and.right.slash", title: "No passes in this window",
                           message: "Try a longer window, a lower elevation mask, or a different object.")
            } else {
                resultHeader(results.count, request: request)
                ForEach(results, content: passRow)
                ShareLink(item: request.summary(results, units: workspace.display.units)) {
                    Label("Share pass forecast", systemImage: "square.and.arrow.up")
                        .font(LumenType.label(14))
                        .foregroundStyle(LumenColor.cyan)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .lumenPanel(radius: 12)
                }
            }
        }
    }

    private func resultHeader(_ count: Int, request: VesperPassRequest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LumenSectionHeading(title: count == 1 ? "1 pass" : "\(count) passes")
            Text("From \(VesperFormat.timestamp(request.date))")
                .font(LumenType.mono(10))
                .foregroundStyle(LumenColor.muted)
        }
    }

    private func passRow(_ pass: ZenithPass) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                toggle(pass)
            } label: {
                HStack(spacing: 9) {
                    LumenTileIcon(icon: "arrow.up.right", color: LumenColor.mint, size: 36)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(VesperFormat.day(pass.rise))
                            .font(LumenType.label(14))
                            .foregroundStyle(LumenColor.primary)
                        Text("\(VesperFormat.shortClock(pass.rise))–\(VesperFormat.shortClock(pass.set)) UTC")
                            .font(LumenType.mono())
                            .foregroundStyle(LumenColor.secondary)
                    }
                    Spacer()
                    Text(VesperFormat.degrees(pass.maximumElevation))
                        .font(LumenType.number(16))
                        .foregroundStyle(LumenColor.mint)
                    Image(systemName: expanded == pass.id ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10))
                        .foregroundStyle(LumenColor.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            if expanded == pass.id { passDetails(pass) }
        }
        .padding(10)
        .lumenPanel(radius: 13)
    }

    private func passDetails(_ pass: ZenithPass) -> some View {
        VStack(spacing: 7) {
            VesperDataTable(entries: [
                .init(label: pass.beganBeforeWindow ? "In progress at start" : "Rise azimuth", value: VesperFormat.degrees(pass.riseAzimuth)),
                .init(label: "Peak time", value: VesperFormat.timestamp(pass.peak)),
                .init(label: "Peak azimuth", value: VesperFormat.degrees(pass.peakAzimuth)),
                .init(label: pass.endsAfterWindow ? "Still above mask at end" : "Set azimuth", value: VesperFormat.degrees(pass.setAzimuth)),
                .init(label: "Nearest range", value: workspace.display.units.distance(pass.minimumRange)),
                .init(label: "Time in window", value: VesperFormat.duration(pass.duration))
            ])
            LumenButton(title: "View peak on globe", icon: "globe.americas", primary: false) {
                show(pass)
            }
        }
    }

    private func toggle(_ pass: ZenithPass) { expanded = expanded == pass.id ? nil : pass.id }

    private func show(_ pass: ZenithPass) {
        guard let object = request?.object, workspace.track(object.id) else { return }
        workspace.setDate(pass.peak)
        workspace.tab = .explore
    }

    private func setObject(_ value: ZenithObject) {
        objectID = value.id
        invalidate()
    }

    private func openObserver() { editObserver = true }

    private func saveObserver(_ value: VesperObserver) {
        workspace.setObserver(value)
        invalidate()
    }

    private func predict() {
        guard let object else { return }
        invalidate()
        let input = VesperPassRequest(object: object, observer: workspace.observer, date: start.date(in: workspace), span: span, elevation: mask)
        let token = generation
        request = input
        job = Task {
            let work = Task.detached(priority: .userInitiated) { input.calculate() }
            let output = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
            guard !Task.isCancelled, generation == token else { return }
            results = output
            job = nil
        }
    }

    private func invalidate() {
        job?.cancel()
        job = nil
        generation = UUID()
        request = nil
        results = nil
        expanded = nil
    }
}
