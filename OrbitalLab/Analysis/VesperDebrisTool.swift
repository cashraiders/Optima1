import SwiftUI

enum VesperDebrisMode: String, CaseIterable, Identifiable, Sendable {
    case one = "Catalog object"
    case sweep = "Catalog scan"
    case exercise = "Synthetic impact"

    var id: Self { self }

    var actionTitle: String {
        switch self {
        case .one: "Simulate encounter"
        case .sweep: "Scan nearby debris"
        case .exercise: "Simulate impact"
        }
    }
}

struct VesperDebrisParameters {
    var threshold = "10"
    var primaryMass = "450"
    var fragmentMass = "2"
    var primaryRadius = "3"
    var fragmentRadius = "0.2"

    private func value(_ raw: String, from bounds: ClosedRange<Double>) -> Double? {
        guard let result = VesperFormat.decimal(raw), bounds.contains(result) else { return nil }
        return result
    }

    func parse() -> VesperDebrisPhysics? {
        guard let alert = value(threshold, from: 0.001...10_000),
              let mass = value(primaryMass, from: 0.001...1_000_000),
              let debrisMass = value(fragmentMass, from: 0.001...1_000_000),
              let radius = value(primaryRadius, from: 0.001...1000),
              let debrisRadius = value(fragmentRadius, from: 0.001...1000) else { return nil }
        return VesperDebrisPhysics(threshold: alert, primaryMass: mass, fragmentMass: debrisMass, primaryRadius: radius, fragmentRadius: debrisRadius)
    }
}

struct VesperDebrisPhysics: Sendable {
    let threshold: Double
    let primaryMass: Double
    let fragmentMass: Double
    let primaryRadius: Double
    let fragmentRadius: Double

    func energy(_ result: ZenithCollision) -> Double? {
        result.energy(firstMass: primaryMass, secondMass: fragmentMass).map(ZenithImpact.megajoules)
    }

    func contact(_ result: ZenithCollision) -> Bool {
        result.overlaps(firstRadiusMeters: primaryRadius, secondRadiusMeters: fragmentRadius)
    }

    func title(_ result: ZenithCollision) -> String {
        if contact(result) { return "Modeled contact" }
        return result.withinThreshold ? "Inside alert distance" : "Outside alert distance"
    }

    func tint(_ result: ZenithCollision) -> Color {
        if contact(result) { return LumenColor.rose }
        return result.withinThreshold ? LumenColor.amber : LumenColor.mint
    }
}

struct VesperDebrisRequest: Sendable {
    let object: ZenithObject
    let targets: [ZenithObject]
    let date: Date
    let duration: TimeInterval
    let physics: VesperDebrisPhysics

    func calculate() -> [ZenithCollision] {
        var results: [ZenithCollision] = []
        for candidate in targets {
            if Task.isCancelled { return [] }
            results.append(ZenithForecast.collision(object, candidate, from: date, duration: duration, threshold: physics.threshold))
        }
        return results.sorted { $0.approach.distance < $1.approach.distance }
    }

    func target(_ result: ZenithCollision) -> ZenithObject? {
        targets.first { $0.id == result.targetID }
    }

    func report(_ results: [ZenithCollision], units: VesperUnits) -> String {
        let header = ["Debris encounter · \(object.name)", "From \(VesperFormat.timestamp(date)) · \(VesperFormat.duration(duration))",
                      "Alert distance \(units.distance(physics.threshold, digits: 3))"]
        return (header + results.map { item in
            "\(item.targetName) · \(VesperFormat.timestamp(item.approach.date)) · \(units.physicalKeyDistance(item.approach.distance)) · \(physics.title(item))"
        }).joined(separator: "\n")
    }

    static func syntheticFragment(for object: ZenithObject, from date: Date, duration: TimeInterval) -> ZenithObject? {
        let collisionTime = date.addingTimeInterval(min(1800, duration * 0.5))
        let craft = ZenithOrbit.state(for: object, at: collisionTime)
        let tangent = craft.position.normalized().cross(craft.velocity).normalized()
        let newVelocity = craft.velocity * cos(.pi / 7) + tangent * (craft.speed * sin(.pi / 7))
        let state = ZenithCartesianState(position: craft.position, velocity: newVelocity)
        guard let elements = ZenithManeuvers.elements(from: state, at: collisionTime) else { return nil }
        return ZenithObject(id: "debris-exercise-\(object.id)", name: "Simulated fragment", category: .debris,
                            elements: elements, source: "Synthetic impact exercise", catalogNumber: nil)
    }
}

struct VesperDebrisTool: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var objectID: String?
    @State private var targetID: String?
    @State private var selectedID: String?
    @State private var mode = VesperDebrisMode.one
    @State private var span = VesperForecastSpan.sixHours
    @State private var start = VesperForecastStart.globe
    @State private var parameters = VesperDebrisParameters()
    @State private var showPhysics = false
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var error: String?
    @State private var request: VesperDebrisRequest?
    @State private var results: [ZenithCollision] = []

    private var inventory: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var craft: ZenithObject? {
        inventory.first { $0.id == objectID } ?? workspace.selected(in: catalog.objects) ?? inventory.first
    }
    private var debris: [ZenithObject] { inventory.filter { $0.category == .debris && $0.id != craft?.id } }
    private var target: ZenithObject? { debris.first { $0.id == targetID } ?? debris.first }
    private var featured: ZenithCollision? { results.first { $0.id == selectedID } ?? results.first }
    private var units: VesperUnits { workspace.display.units }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            modePicker
            VesperObjectSelector(title: "Spacecraft", objects: inventory, object: craft, onSelect: chooseCraft)
            modeContent
            VesperForecastOptions(span: $span, start: $start, maxSpan: .twoDays)
            physicsInputs
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(LumenType.body(13)).foregroundStyle(LumenColor.rose)
            }
            LumenButton(title: job == nil ? mode.actionTitle : "Simulating…", icon: "sparkles", action: run)
                .disabled(job != nil || craft == nil || (mode == .one && target == nil) || (mode == .sweep && debris.isEmpty))
            resultView
            VesperExperimentNote(text: "Contact uses the entered body radii. The alert distance is a separate screen for close approaches. Catalog element uncertainty and collision probability are outside this model.")
        }
        .onChange(of: mode) { _, _ in clear() }
        .onChange(of: span) { _, _ in clear() }
        .onChange(of: start) { _, _ in clear() }
        .onChange(of: craft) { _, _ in clear() }
        .onChange(of: target) { _, _ in clear() }
        .onChange(of: parameters.threshold) { _, _ in clear() }
        .onChange(of: parameters.primaryMass) { _, _ in clear() }
        .onChange(of: parameters.fragmentMass) { _, _ in clear() }
        .onChange(of: parameters.primaryRadius) { _, _ in clear() }
        .onChange(of: parameters.fragmentRadius) { _, _ in clear() }
        .onDisappear(perform: clear)
    }

    private var modePicker: some View {
        Picker("Experiment mode", selection: $mode) {
            ForEach(VesperDebrisMode.allCases) { item in Text(item.rawValue).tag(item) }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var modeContent: some View {
        switch mode {
        case .one:
            VesperObjectSelector(title: "Debris object", objects: debris, object: target, empty: "No debris in catalog", tint: LumenColor.amber, onSelect: chooseTarget)
        case .sweep:
            VesperExperimentNote(title: "Scan set", text: "Search the \(min(debris.count, 32)) debris orbits that best match this spacecraft’s altitude range.")
        case .exercise:
            VesperExperimentNote(title: "Synthetic impact", text: "The simulator creates a fragment whose orbit intersects your spacecraft’s path within the chosen time window.")
        }
    }

    private var physicsInputs: some View {
        VStack(alignment: .leading, spacing: 8) {
            VesperInput(title: "Alert distance", text: $parameters.threshold, keyboard: .decimalPad, symbol: "km")
            DisclosureGroup("Mass and size", isExpanded: $showPhysics) {
                VStack(spacing: 9) {
                    HStack {
                        VesperInput(title: "Spacecraft mass", text: $parameters.primaryMass, keyboard: .decimalPad, symbol: "kg")
                        VesperInput(title: "Fragment mass", text: $parameters.fragmentMass, keyboard: .decimalPad, symbol: "kg")
                    }
                    HStack {
                        VesperInput(title: "Spacecraft radius", text: $parameters.primaryRadius, keyboard: .decimalPad, symbol: "m")
                        VesperInput(title: "Fragment radius", text: $parameters.fragmentRadius, keyboard: .decimalPad, symbol: "m")
                    }
                }
                .padding(.top, 8)
            }
            .font(LumenType.label(13))
            .foregroundStyle(LumenColor.primary)
            .padding(10)
            .lumenPanel(radius: 12)
        }
    }

    @ViewBuilder
    private var resultView: some View {
        if let request, let featured {
            resultCard(featured, physics: request.physics)
            if results.count > 1 {
                LumenSectionHeading(title: "Scan results")
                VStack(spacing: 0) {
                    ForEach(results, content: resultRow)
                }
                .lumenPanel(radius: 13)
            }
            ShareLink(item: request.report(results, units: units)) {
                Label("Share simulation report", systemImage: "square.and.arrow.up")
                    .font(LumenType.label(14))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .lumenPanel(radius: 12)
            }
        }
    }

    private func resultRow(_ item: ZenithCollision) -> some View {
        Button {
            selectedID = item.id
        } label: {
            HStack {
                Text(item.targetName).font(LumenType.label(13)).lineLimit(1)
                Spacer()
                Text(units.physicalKeyDistance(item.approach.distance)).font(LumenType.mono(10))
                if item.id == featured?.id { Image(systemName: "checkmark").font(.system(size: 10)) }
            }
            .foregroundStyle(item.id == featured?.id ? LumenColor.cyan : LumenColor.secondary)
            .padding(.horizontal, 11)
            .frame(minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(LumenPress())
    }

    private func resultCard(_ result: ZenithCollision, physics: VesperDebrisPhysics) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenPill(title: physics.title(result), color: physics.tint(result), icon: "scope")
            VesperApproachCard(title: result.targetName, event: result.approach, units: units) { show(result) }
            if let energy = physics.energy(result) {
                VesperDataTable(entries: [
                    .init(label: "Relative kinetic energy", value: "\(VesperFormat.number(energy, digits: 3)) MJ"),
                    .init(label: "Contact radius", value: "\(VesperFormat.number(physics.primaryRadius + physics.fragmentRadius, digits: 2)) m")
                ])
            }
        }
    }

    private func chooseCraft(_ object: ZenithObject) { objectID = object.id }
    private func chooseTarget(_ object: ZenithObject) { targetID = object.id }

    private func rankedDebris(for object: ZenithObject) -> [ZenithObject] {
        let selected = object.elements
        return Array(debris.sorted { lhs, rhs in
            proximity(lhs.elements, to: selected) < proximity(rhs.elements, to: selected)
        }.prefix(32))
    }

    private func proximity(_ other: ZenithElements, to selected: ZenithElements) -> Double {
        max(0, max(other.perigeeRadius, selected.perigeeRadius) - min(other.apogeeRadius, selected.apogeeRadius))
            + 0.05 * abs(other.semiMajorAxis - selected.semiMajorAxis)
    }

    private func targets(for object: ZenithObject, from date: Date) -> [ZenithObject] {
        switch mode {
        case .one: target.map { [$0] } ?? []
        case .sweep: rankedDebris(for: object)
        case .exercise: VesperDebrisRequest.syntheticFragment(for: object, from: date, duration: span.seconds).map { [$0] } ?? []
        }
    }

    private func run() {
        guard let craft else { return }
        clear()
        guard let physics = parameters.parse() else {
            error = "Enter positive values. Alert distance supports 0.001–10,000 km. Body radius supports 0.001–1,000 m."
            return
        }
        let date = start.date(in: workspace)
        let candidates = targets(for: craft, from: date)
        guard !candidates.isEmpty else {
            error = "The selected orbit could not supply an encounter target. Choose another spacecraft or experiment mode."
            return
        }
        let input = VesperDebrisRequest(object: craft, targets: candidates, date: date, duration: span.seconds, physics: physics)
        request = input
        let token = generation
        job = Task {
            let work = Task.detached(priority: .userInitiated) { input.calculate() }
            let output = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
            guard !Task.isCancelled, generation == token else { return }
            results = output
            job = nil
        }
    }

    private func show(_ result: ZenithCollision) {
        guard let request, let target = request.target(result) else { return }
        if mode == .exercise {
            workspace.openScenario(VesperScenario(name: "Synthetic impact", objects: [request.object, target], date: result.approach.date))
        } else {
            workspace.showEncounter(first: request.object, second: target, at: result.approach.date)
        }
    }

    private func clear() {
        job?.cancel()
        job = nil
        generation = UUID()
        results = []
        request = nil
        selectedID = nil
        error = nil
    }
}
