import SwiftUI

private enum CinderManeuverMode: String, CaseIterable, Identifiable {
    case transfer = "Transfer"
    case impulse = "Impulse"
    case vectors = "State vectors"

    var id: Self { self }

    var explanation: String {
        switch self {
        case .transfer: "Plan two burns to reach a circular orbit in the same plane."
        case .impulse: "Apply a velocity change and inspect the resulting orbit."
        case .vectors: "Read the spacecraft's three-dimensional position and velocity."
        }
    }
}

private enum CinderNumericField: Hashable {
    case altitude
    case radial
    case alongTrack
    case crossTrack
}

private enum CinderCoordinateFrame: String, CaseIterable, Identifiable {
    case inertial = "Inertial"
    case rotating = "Earth-fixed"

    var id: Self { self }

    var explanation: String {
        switch self {
        case .inertial: "The axes are fixed in space. Z points north."
        case .rotating: "The axes rotate with Earth. X crosses the equator at the Greenwich meridian."
        }
    }

    func position(in state: ZenithState) -> ZenithVector {
        self == .inertial ? state.position : state.earthFixedPosition
    }

    func velocity(in state: ZenithState) -> ZenithVector {
        self == .inertial ? state.velocity : state.earthFixedVelocity
    }
}

private enum CinderManeuverOutput {
    case transfer(ZenithHohmannPlan)
    case impulse(ZenithManeuverResult)

    var destination: ZenithObject {
        switch self {
        case .transfer(let plan): plan.destination
        case .impulse(let result): result.adjusted
        }
    }

    var time: Date {
        switch self {
        case .transfer(let plan): plan.arrival
        case .impulse(let result): result.departure
        }
    }

    func scenario(units: VesperUnits) -> VesperScenario {
        switch self {
        case .transfer(let plan):
            VesperScenario(name: "\(plan.original.name) transfer", objects: [plan.original, plan.transfer, plan.destination],
                           date: plan.departure,
                           notes: "Circular destination at \(units.distance(plan.destinationAltitude)). Δv \(formatImpulse(plan.totalDeltaV)) over \(VesperFormat.duration(plan.duration)).")
        case .impulse(let result):
            VesperScenario(name: "\(result.original.name) burn", objects: [result.original, result.adjusted],
                           date: result.departure, notes: "An impulse of \(formatImpulse(result.impulse.magnitude)) was applied.")
        }
    }

    private func formatImpulse(_ value: Double) -> String {
        "\(VesperFormat.number(value, digits: 1)) m/s"
    }
}

struct VesperTransferTool: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog

    @State private var mode = CinderManeuverMode.transfer
    @State private var coordinateFrame = CinderCoordinateFrame.inertial
    @State private var selectedID: String?
    @State private var departure = Date.now
    @State private var altitude = "750"
    @State private var radial = "0"
    @State private var alongTrack = "120"
    @State private var crossTrack = "0"
    @State private var output: CinderManeuverOutput?
    @State private var scenarioSaved = false
    @State private var showPicker = false
    @State private var error: String?
    @State private var loaded = false
    @FocusState private var editingNumber: CinderNumericField?

    private var available: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var units: VesperUnits { workspace.display.units }

    private var craft: ZenithObject? {
        available.first { $0.id == selectedID } ?? workspace.selected(in: catalog.objects) ?? available.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            modeSelector
            if let craft {
                objectControls(craft)
                switch mode {
                case .transfer:
                    transferControls
                case .impulse:
                    impulseControls
                case .vectors:
                    vectorResults(for: craft)
                }
                if let error { errorCard(error) }
                if let output { results(output) }
            } else {
                LumenEmpty(icon: "satellite", title: "Choose a spacecraft", message: "Load an object from the catalog to plan a maneuver.")
            }
        }
        .onAppear(perform: loadDefaults)
        .onChange(of: mode, discardOutput)
        .onChange(of: departure, discardOutput)
        .onChange(of: altitude, discardOutput)
        .onChange(of: radial, discardOutput)
        .onChange(of: alongTrack, discardOutput)
        .onChange(of: crossTrack, discardOutput)
        .sheet(isPresented: $showPicker) {
            VesperObjectPicker(title: "Choose spacecraft", objects: available, selected: craft?.id, onSelect: choose)
                .lumenSheet()
        }
    }

    private var modeSelector: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("Maneuver calculator mode", selection: $mode) {
                ForEach(CinderManeuverMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(mode.explanation)
                .font(LumenType.body(14))
                .foregroundStyle(LumenColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func objectControls(_ object: ZenithObject) -> some View {
        VStack(spacing: 10) {
            Button(action: pickObject) {
                HStack(spacing: 10) {
                    LumenTileIcon(icon: object.category.symbol, color: LumenColor.forCategory(object.category))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Spacecraft")
                            .font(LumenType.mono(10))
                            .foregroundStyle(LumenColor.secondary)
                        Text(object.name)
                            .font(LumenType.label())
                            .foregroundStyle(LumenColor.primary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(LumenColor.cyan)
                }
            }
            .buttonStyle(LumenPress())
            .accessibilityHint("Opens the spacecraft list")
            LumenDivider()
            DatePicker(mode == .vectors ? "State time" : "Departure", selection: $departure, displayedComponents: [.date, .hourAndMinute])
                .font(LumenType.label(14))
                .foregroundStyle(LumenColor.primary)
                .environment(\.timeZone, VesperFormat.utc)
                .tint(LumenColor.cyan)
            Button(action: setCurrentTime) {
                Label("Use globe time", systemImage: "clock.arrow.circlepath")
                    .font(LumenType.label(13))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            }
            .buttonStyle(LumenPress())
        }
        .padding(13)
        .lumenPanel(radius: 16)
    }

    private var transferControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            numericEntry("Destination altitude", unit: "km", text: $altitude, field: .altitude)
            altitudePresets
            LumenButton(title: "Calculate transfer", icon: "arrow.triangle.swap", action: calculate)
        }
        .padding(13)
        .lumenPanel(radius: 16)
    }

    private var altitudePresets: some View {
        Menu {
            Button("500 km · Low Earth") { setAltitude(500) }
            Button("20,200 km · Navigation") { setAltitude(20_200) }
            Button("35,793 km · Geostationary altitude") { setAltitude(35_793) }
        } label: {
            Label("Altitude presets", systemImage: "slider.horizontal.3")
                .font(LumenType.label(13))
                .foregroundStyle(LumenColor.cyan)
                .frame(minHeight: 36)
        }
        .accessibilityHint("Fills in a destination altitude")
    }

    private var impulseControls: some View {
        VStack(alignment: .leading, spacing: 11) {
            numericEntry("Radial", unit: "m/s", text: $radial, field: .radial)
            numericEntry("Along track", unit: "m/s", text: $alongTrack, field: .alongTrack)
            numericEntry("Cross track", unit: "m/s", text: $crossTrack, field: .crossTrack)
            Button(action: fillCircularization) {
                Label("Use circularization burn", systemImage: "circle.dotted.circle")
                    .font(LumenType.label(13))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(minHeight: 35)
            }
            .buttonStyle(LumenPress())
            LumenButton(title: "Calculate new orbit", icon: "flame", action: calculate)
        }
        .padding(13)
        .lumenPanel(radius: 16)
    }

    private func numericEntry(_ title: String, unit: String, text: Binding<String>, field: CinderNumericField) -> some View {
        HStack {
            Text(title)
                .font(LumenType.label(14))
                .foregroundStyle(LumenColor.primary)
            Spacer()
            TextField(title, text: text, prompt: Text("0"))
                .font(LumenType.number(17))
                .foregroundStyle(LumenColor.primary)
                .multilineTextAlignment(.trailing)
                .keyboardType(field == .altitude ? .decimalPad : .numbersAndPunctuation)
                .focused($editingNumber, equals: field)
                .frame(minWidth: 50, maxWidth: 100)
                .accessibilityLabel("\(title), \(unit)")
            Text(unit)
                .font(LumenType.mono(10))
                .foregroundStyle(LumenColor.secondary)
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 46)
        .lumenPanel(radius: 10, fill: LumenColor.elevated)
    }

    @ViewBuilder
    private func results(_ result: CinderManeuverOutput) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            switch result {
            case .transfer(let plan):
                transferResults(plan)
            case .impulse(let maneuver):
                impulseResults(maneuver)
            }
            resultActions(result)
        }
    }

    private func transferResults(_ plan: ZenithHohmannPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            LumenSectionHeading(title: transferTitle(plan))
            CinderTransferDiagram(plan: plan)
            VStack(spacing: 0) {
                valueRow("Departure altitude", value: units.distance(plan.departureAltitude))
                valueRow("Destination altitude", value: units.distance(plan.destinationAltitude))
                valueRow("Departure burn", value: impulseLabel(plan.departureImpulse.magnitude))
                valueRow("Arrival burn", value: impulseLabel(plan.arrivalImpulse.magnitude))
                valueRow("Total Δv", value: impulseLabel(plan.totalDeltaV), highlighted: true)
                valueRow("Transfer time", value: VesperFormat.duration(plan.duration))
                valueRow("Arrives", value: VesperFormat.timestamp(plan.arrival), last: true)
            }
            .lumenPanel(radius: 14)
        }
    }

    private func transferTitle(_ plan: ZenithHohmannPlan) -> String {
        if abs(plan.destinationAltitude - plan.departureAltitude) < 0.01 { return "Maintain altitude" }
        return plan.isRaising ? "Raise orbit" : "Lower orbit"
    }

    private func impulseResults(_ result: ZenithManeuverResult) -> some View {
        let changes = result.altitudeChange()
        return VStack(alignment: .leading, spacing: 10) {
            LumenSectionHeading(title: "After the burn")
            VStack(spacing: 0) {
                valueRow("Total Δv", value: impulseLabel(result.impulse.magnitude), highlighted: true)
                valueRow("New perigee", value: units.distance(result.adjusted.elements.perigeeAltitude))
                valueRow("Perigee change", value: signedDistance(changes.perigee))
                valueRow("New apogee", value: units.distance(result.adjusted.elements.apogeeAltitude))
                valueRow("Apogee change", value: signedDistance(changes.apogee))
                valueRow("Period", value: VesperFormat.minutes(result.adjusted.elements.period))
                valueRow("Period change", value: signedMinutes(result.periodChange()), last: true)
            }
            .lumenPanel(radius: 14)
        }
    }

    private func resultActions(_ result: CinderManeuverOutput) -> some View {
        VStack(spacing: 8) {
            LumenButton(title: "Show destination on globe", icon: "globe.americas") { showDestination(result) }
            if scenarioSaved {
                Label("Scenario saved", systemImage: "checkmark.circle")
                    .font(LumenType.label(14))
                    .foregroundStyle(LumenColor.mint)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .lumenPanel(radius: 12)
            } else {
                LumenButton(title: "Save as scenario", icon: "square.and.arrow.down", primary: false) { save(result) }
            }
        }
    }

    private func vectorResults(for object: ZenithObject) -> some View {
        let state = ZenithOrbit.state(for: object, at: departure)
        let position = coordinateFrame.position(in: state)
        let velocity = coordinateFrame.velocity(in: state)
        return VStack(alignment: .leading, spacing: 12) {
            Picker("Coordinate frame", selection: $coordinateFrame) {
                ForEach(CinderCoordinateFrame.allCases) { frame in
                    Text(frame.rawValue).tag(frame)
                }
            }
            .pickerStyle(.segmented)
            Text(coordinateFrame.explanation)
                .font(LumenType.body(14))
                .foregroundStyle(LumenColor.secondary)
            vectorPanel(title: "Position", vector: position, formatter: positionComponent)
            vectorPanel(title: "Velocity", vector: velocity, formatter: velocityComponent)
            ShareLink(item: stateExport(for: object, state: state)) {
                Label("Share state vector", systemImage: "square.and.arrow.up")
                    .font(LumenType.label())
                    .foregroundStyle(LumenColor.cyan)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .lumenPanel(radius: 12)
            }
            .buttonStyle(LumenPress())
        }
    }

    private func vectorPanel(title: String, vector: ZenithVector, formatter: (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(LumenType.heading(18)).foregroundStyle(LumenColor.primary)
                .padding(12)
            LumenDivider()
            valueRow("X", value: formatter(vector.x))
            valueRow("Y", value: formatter(vector.y))
            valueRow("Z", value: formatter(vector.z), last: true)
        }
        .lumenPanel(radius: 14)
    }

    private func valueRow(_ title: String, value: String, highlighted: Bool = false, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(LumenType.label(14)).foregroundStyle(LumenColor.secondary)
                Spacer()
                Text(value).font(LumenType.mono(12)).foregroundStyle(highlighted ? LumenColor.cyan : LumenColor.primary)
                    .multilineTextAlignment(.trailing)
            }
            .padding(12)
            if !last { LumenDivider() }
        }
        .accessibilityElement(children: .combine)
    }

    private func errorCard(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(LumenType.body(14))
            .foregroundStyle(LumenColor.amber)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .lumenPanel(radius: 11)
            .accessibilityAddTraits(.updatesFrequently)
    }

    private func loadDefaults() {
        guard !loaded else { return }
        departure = workspace.referenceDate
        selectedID = craft?.id
        loaded = true
    }

    private func pickObject() {
        editingNumber = nil
        showPicker = true
    }

    private func choose(_ object: ZenithObject) {
        selectedID = object.id
        showPicker = false
        discardOutput()
    }

    private func setCurrentTime() {
        editingNumber = nil
        departure = workspace.referenceDate
    }

    private func setAltitude(_ kilometers: Double) {
        altitude = VesperFormat.ungrouped(kilometers)
    }

    private func discardOutput() {
        error = nil
        output = nil
        scenarioSaved = false
    }

    private func fillCircularization() {
        guard let craft else { return }
        let impulse = ZenithManeuvers.circularizationImpulse(for: craft, at: departure)
        radial = VesperFormat.ungrouped(impulse.radial, digits: 2)
        alongTrack = VesperFormat.ungrouped(impulse.alongTrack, digits: 2)
        crossTrack = VesperFormat.ungrouped(impulse.crossTrack, digits: 2)
    }

    private func calculate() {
        editingNumber = nil
        discardOutput()
        guard let craft else { return }
        switch mode {
        case .transfer: calculateTransfer(for: craft)
        case .impulse: calculateImpulse(for: craft)
        case .vectors: break
        }
    }

    private func calculateTransfer(for object: ZenithObject) {
        guard let target = VesperFormat.decimal(altitude), (160...150_000).contains(target) else {
            error = "Enter a destination altitude from 160 to 150,000 km."
            return
        }
        guard let plan = ZenithManeuvers.hohmann(from: object, toAltitude: target, at: departure) else {
            error = "This departure and altitude do not produce a bound transfer orbit."
            return
        }
        withAnimation(.easeInOut(duration: 0.24)) {
            output = .transfer(plan)
        }
    }

    private func calculateImpulse(for object: ZenithObject) {
        guard let radial = VesperFormat.decimal(radial),
              let alongTrack = VesperFormat.decimal(alongTrack),
              let crossTrack = VesperFormat.decimal(crossTrack),
              max(abs(radial), abs(alongTrack), abs(crossTrack)) <= 20_000 else {
            error = "Enter a velocity change from −20,000 to 20,000 m/s for each direction."
            return
        }
        let impulse = ZenithImpulse(radial: radial, alongTrack: alongTrack, crossTrack: crossTrack)
        guard let maneuver = ZenithManeuvers.simulate(impulse, for: object, at: departure) else {
            error = "This burn would escape Earth or intersect its surface. Try a smaller velocity change."
            return
        }
        withAnimation(.easeInOut(duration: 0.24)) {
            output = .impulse(maneuver)
        }
    }

    private func showDestination(_ result: CinderManeuverOutput) {
        guard workspace.isTracked(result.destination.id) || workspace.canAddTrack else {
            workspace.banner = "Your globe is full. Remove a track to show the destination."
            return
        }
        workspace.addObject(result.destination)
        workspace.setDate(result.time)
        workspace.showOnGlobe(result.destination.id)
    }

    private func save(_ result: CinderManeuverOutput) {
        let scenario = result.scenario(units: units)
        workspace.saveScenario(scenario)
        scenarioSaved = workspace.scenarios.contains { $0.id == scenario.id }
    }

    private func positionComponent(_ value: Double) -> String { units.distance(value, digits: 3) }
    private func velocityComponent(_ value: Double) -> String { units.speed(value, digits: 4) }
    private func impulseLabel(_ value: Double) -> String { "\(VesperFormat.number(value, digits: 1)) m/s" }
    private func signedDistance(_ value: Double) -> String { (value > 0 ? "+" : "") + units.distance(value, digits: 2) }
    private func signedMinutes(_ value: Double) -> String { (value > 0 ? "+" : "") + VesperFormat.minutes(value) }

    private func stateExport(for object: ZenithObject, state: ZenithState) -> String {
        let position = coordinateFrame.position(in: state)
        let velocity = coordinateFrame.velocity(in: state)
        return [
            object.name, VesperFormat.fullDate(state.date), coordinateFrame.rawValue,
            "Position (km)  \(exportComponents(position, digits: 6))",
            "Velocity (km/s)  \(exportComponents(velocity, digits: 8))"
        ].joined(separator: "\n")
    }

    private func exportComponents(_ vector: ZenithVector, digits: Int) -> String {
        [vector.x, vector.y, vector.z].map { VesperFormat.ungrouped($0, digits: digits) }.joined(separator: ", ")
    }
}

private struct CinderTransferPlot {
    let center: CGPoint
    let firstRadius: CGFloat
    let lastRadius: CGFloat
    let earthRadius: CGFloat

    init(size: CGSize, plan: ZenithHohmannPlan) {
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        let departure = CGFloat(plan.departureAltitude + ZenithEarth.meanRadius)
        let destination = CGFloat(plan.destinationAltitude + ZenithEarth.meanRadius)
        let factor = max(0, min(size.width, size.height) - 30) / (2 * max(departure, destination))
        firstRadius = departure * factor
        lastRadius = destination * factor
        earthRadius = CGFloat(ZenithEarth.meanRadius) * factor
    }

    func point(fraction: Double) -> CGPoint {
        let phase = fraction * .pi
        let ellipseX = (firstRadius - lastRadius) / 2
        let semiMajor = (firstRadius + lastRadius) / 2
        let semiMinor = sqrt(firstRadius * lastRadius)
        return CGPoint(x: center.x + ellipseX + semiMajor * cos(phase), y: center.y - semiMinor * sin(phase))
    }

    func orbit(radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    func transferArc(fraction: Double) -> Path {
        Path { path in
            path.move(to: point(fraction: 0))
            for segment in 1...64 {
                path.addLine(to: point(fraction: fraction * Double(segment) / 64))
            }
        }
    }

    func marker(at fraction: Double, radius: CGFloat) -> Path {
        let point = point(fraction: fraction)
        return Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
    }
}

private struct CinderTransferDiagram: View {
    let plan: ZenithHohmannPlan
    @State private var replayStarted: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 7) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: replayStarted == nil)) { context in
                orbitalCanvas(fraction(at: context.date))
            }
            .frame(height: 184)
            .accessibilityLabel("Transfer diagram. A half ellipse connects the departure radius and destination orbit.")
            legend
        }
        .padding(12)
        .lumenPanel(radius: 16)
        .task(id: replayStarted) {
            guard let replayStarted else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, self.replayStarted == replayStarted else { return }
            self.replayStarted = nil
        }
        .onChange(of: plan, replay)
        .onAppear(perform: replay)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            legendMark("Departure", color: LumenColor.secondary)
            legendMark("Transfer", color: LumenColor.cyan)
            legendMark("Destination", color: LumenColor.mint)
            if !reduceMotion {
                Spacer(minLength: 0)
                Button(action: replay) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LumenColor.cyan)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(LumenPress())
                .accessibilityLabel("Replay transfer diagram")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func legendMark(_ text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text).font(LumenType.label(11)).foregroundStyle(LumenColor.secondary)
        }
    }

    private func orbitalCanvas(_ fraction: Double) -> some View {
        Canvas { context, size in
            let plot = CinderTransferPlot(size: size, plan: plan)
            drawOrbits(plot, in: context)
            drawTransfer(plot, fraction: fraction, in: context)
        }
    }

    private func drawOrbits(_ plot: CinderTransferPlot, in context: GraphicsContext) {
        let dashed = StrokeStyle(lineWidth: 1, dash: [3, 3])
        context.fill(plot.orbit(radius: plot.earthRadius), with: .color(LumenColor.elevated))
        context.stroke(plot.orbit(radius: plot.earthRadius), with: .color(LumenColor.blue.opacity(0.55)), lineWidth: 1)
        context.stroke(plot.orbit(radius: plot.firstRadius), with: .color(LumenColor.secondary.opacity(0.65)), style: dashed)
        context.stroke(plot.orbit(radius: plot.lastRadius), with: .color(LumenColor.mint.opacity(0.72)), style: dashed)
    }

    private func drawTransfer(_ plot: CinderTransferPlot, fraction: Double, in context: GraphicsContext) {
        context.stroke(plot.transferArc(fraction: 1), with: .color(LumenColor.cyan.opacity(0.23)), lineWidth: 2)
        context.stroke(plot.transferArc(fraction: fraction), with: .color(LumenColor.cyan), lineWidth: 2)
        context.fill(plot.marker(at: 0, radius: 3.5), with: .color(LumenColor.secondary))
        context.fill(plot.marker(at: 1, radius: 3.5), with: .color(LumenColor.mint))
        context.fill(plot.marker(at: fraction, radius: 5), with: .color(LumenColor.cyan))
    }

    private func fraction(at date: Date) -> Double {
        guard let replayStarted else { return 1 }
        let time = ZenithUnits.limit(date.timeIntervalSince(replayStarted) / 2.8, to: 0...1)
        guard time < 1 else { return 1 }
        let initial = plan.isRaising ? 0 : Double.pi
        let eccentricity = plan.transfer.elements.eccentricity
        let final = ZenithOrbit.eccentricAnomaly(meanAnomaly: initial + Double.pi * time, eccentricity: eccentricity)
        return ZenithUnits.radiansWrapped(final - initial) / Double.pi
    }

    private func replay() {
        guard !reduceMotion else { return }
        replayStarted = .now
    }
}
