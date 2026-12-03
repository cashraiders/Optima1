import SwiftUI

struct VesperApproachRequest: Sendable {
    let first: ZenithObject
    let second: ZenithObject
    let date: Date
    let span: VesperForecastSpan

    func calculate() -> [ZenithApproach] {
        let events = ZenithForecast.approaches(first, second, from: date, duration: span.seconds)
        if events.isEmpty { return [ZenithForecast.approach(first, second, from: date, duration: span.seconds)] }
        return Array(events.prefix(16))
    }

    func title() -> String { "\(first.name) and \(second.name)" }

    func report(_ events: [ZenithApproach], units: VesperUnits) -> String {
        let headers = [title(), "Closest approaches · \(span.label) from \(VesperFormat.timestamp(date))"]
        let rows = events.map {
            "\(VesperFormat.timestamp($0.date)) · \(units.physicalKeyDistance($0.distance)) · relative speed \(units.speed($0.relativeSpeed))"
        }
        return (headers + rows).joined(separator: "\n")
    }
}

struct VesperApproachTool: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var selection = VesperPairSelection()
    @State private var start = VesperForecastStart.globe
    @State private var span = VesperForecastSpan.day
    @State private var request: VesperApproachRequest?
    @State private var events: [ZenithApproach] = []
    @State private var selectionID: String?
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()

    private var inventory: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var preferred: ZenithObject? { workspace.selected(in: catalog.objects) }
    private var first: ZenithObject? { selection.first(in: inventory, preferred: preferred) }
    private var second: ZenithObject? { selection.second(in: inventory, excluding: first) }
    private var featured: ZenithApproach? { events.first { $0.id == selectionID } ?? events.first }
    private var units: VesperUnits { workspace.display.units }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VesperPairPicker(objects: inventory, preferred: preferred, selection: $selection)
            VesperForecastOptions(span: $span, start: $start)
            LumenButton(title: job == nil ? "Find close approaches" : "Calculating…", icon: "scope", action: calculate)
                .disabled(first == nil || second == nil || job != nil)
            resultCards
            VesperExperimentNote(text: "Distances are center to center. Updated elements can substantially change the time and distance of an encounter.")
        }
        .onChange(of: first) { _, _ in reset() }
        .onChange(of: second) { _, _ in reset() }
        .onChange(of: span) { _, _ in reset() }
        .onChange(of: start) { _, _ in reset() }
        .onDisappear(perform: reset)
    }

    @ViewBuilder
    private var resultCards: some View {
        if let request, let featured {
            VesperApproachCard(
                title: featured == events.first ? "Closest approach" : "Selected approach",
                event: featured, units: units, onShow: show
            )
            if events.count > 1 {
                LumenSectionHeading(title: "Other encounter times")
                VStack(spacing: 0) {
                    ForEach(events, content: eventRow)
                }
                .lumenPanel(radius: 13)
            }
            ShareLink(item: request.report(events, units: units)) {
                Label("Share encounter report", systemImage: "square.and.arrow.up")
                    .font(LumenType.label(14))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(maxWidth: .infinity, minHeight: 43)
                    .lumenPanel(radius: 12)
            }
        }
    }

    private func eventRow(_ event: ZenithApproach) -> some View {
        Button {
            selectionID = event.id
        } label: {
            HStack {
                Text(VesperFormat.timestamp(event.date)).font(LumenType.mono(10))
                Spacer()
                Text(units.physicalKeyDistance(event.distance)).font(LumenType.label(13))
                if event.id == featured?.id { Image(systemName: "checkmark").font(.system(size: 10)) }
            }
            .foregroundStyle(event.id == featured?.id ? LumenColor.cyan : LumenColor.secondary)
            .padding(.horizontal, 11)
            .frame(minHeight: 43)
            .contentShape(Rectangle())
        }
        .buttonStyle(LumenPress())
        .accessibilityAddTraits(event.id == featured?.id ? .isSelected : [])
    }

    private func calculate() {
        guard let first, let second else { return }
        reset()
        let value = VesperApproachRequest(first: first, second: second, date: start.date(in: workspace), span: span)
        let token = generation
        request = value
        job = Task {
            let calculation = Task.detached(priority: .userInitiated) { value.calculate() }
            let result = await withTaskCancellationHandler(operation: { await calculation.value }, onCancel: { calculation.cancel() })
            guard !Task.isCancelled, generation == token else { return }
            events = result
            job = nil
        }
    }

    private func show() {
        guard let request, let featured else { return }
        workspace.showEncounter(first: request.first, second: request.second, at: featured.date)
    }

    private func reset() {
        job?.cancel()
        job = nil
        generation = UUID()
        request = nil
        events = []
        selectionID = nil
    }
}

struct VesperApproachCard: View {
    let title: String
    let event: ZenithApproach
    let units: VesperUnits
    let onShow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(LumenType.heading(18)).foregroundStyle(LumenColor.primary)
                    Text(VesperFormat.timestamp(event.date))
                        .font(LumenType.mono(11))
                        .foregroundStyle(LumenColor.secondary)
                }
                Spacer()
                LumenTileIcon(icon: "scope")
            }
            Text(units.physicalKeyDistance(event.distance))
                .font(LumenType.number(28))
                .foregroundStyle(LumenColor.cyan)
                .accessibilityLabel("Separation \(units.physicalKeyDistance(event.distance))")
            VesperDataTable(entries: rows())
            LumenButton(title: "View encounter on globe", icon: "globe.americas", primary: false, action: onShow)
        }
        .padding(13)
        .lumenPanel(outline: LumenColor.cyan.opacity(0.21))
    }

    private func rows() -> [VesperDatum] {
        [
            .init(label: "Relative speed", value: units.speed(event.relativeSpeed, digits: 3)),
            .init(label: "Midpoint altitude", value: units.distance(event.altitude)),
            .init(label: "Separation rate", value: units.speed(event.separationRate, digits: 3))
        ]
    }
}
