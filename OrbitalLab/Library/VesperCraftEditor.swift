import SwiftUI

enum VesperOrbitEntry: String, CaseIterable, Identifiable {
    case apsides = "Perigee and apogee"
    case elements = "Kepler elements"

    var id: Self { self }
}

struct VesperCraftDraft {
    var name: String
    var epoch: Date
    var mode: VesperOrbitEntry = .apsides
    var perigee: String
    var apogee: String
    var axis: String
    var eccentricity: String
    var inclination: String
    var node: String
    var argument: String
    var anomaly: String

    init(name: String, elements: ZenithElements) {
        self.name = name
        epoch = elements.epoch
        perigee = VesperFormat.ungrouped(elements.perigeeAltitude, digits: 2)
        apogee = VesperFormat.ungrouped(elements.apogeeAltitude, digits: 2)
        axis = VesperFormat.ungrouped(elements.semiMajorAxis, digits: 6)
        eccentricity = VesperFormat.ungrouped(elements.eccentricity, digits: 8)
        inclination = VesperFormat.ungrouped(elements.inclination, digits: 6)
        node = VesperFormat.ungrouped(elements.ascendingNode, digits: 6)
        argument = VesperFormat.ungrouped(elements.periapsisArgument, digits: 6)
        anomaly = VesperFormat.ungrouped(elements.meanAnomaly, digits: 6)
    }

    func trimmedName() -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func angles() -> (inclination: Double, node: Double, argument: Double, anomaly: Double)? {
        guard let inc = VesperFormat.decimal(inclination), (0...180).contains(inc),
              let raan = angle(node), let aop = angle(argument), let m = angle(anomaly) else { return nil }
        return (inc, raan, aop, m)
    }

    private func angle(_ text: String) -> Double? {
        guard let value = VesperFormat.decimal(text), (-360...360).contains(value) else { return nil }
        return ZenithUnits.degreesWrapped(value)
    }

    private func shape() -> (axis: Double, eccentricity: Double)? {
        switch mode {
        case .apsides:
            guard let low = VesperFormat.decimal(perigee), let high = VesperFormat.decimal(apogee),
                  low >= 160, high >= low, high <= 400_000 else { return nil }
            let result = ZenithElements.apsides(perigee: low, apogee: high, inclination: 0, ascendingNode: 0, periapsisArgument: 0, meanAnomaly: 0, epoch: epoch)
            return (result.semiMajorAxis, result.eccentricity)
        case .elements:
            guard let radius = VesperFormat.decimal(axis), (ZenithEarth.meanRadius + 160...406_400).contains(radius),
                  let e = VesperFormat.decimal(eccentricity), (0..<0.99).contains(e) else { return nil }
            let low = radius * (1 - e) - ZenithEarth.meanRadius
            let high = radius * (1 + e) - ZenithEarth.meanRadius
            guard low >= 160 - 0.000001, high <= 400_000 + 0.000001 else { return nil }
            return (radius, e)
        }
    }

    func build() -> ZenithElements? {
        guard let shape = shape(), let angles = angles() else { return nil }
        let value = ZenithElements(
            epoch: epoch, semiMajorAxis: shape.axis, eccentricity: shape.eccentricity,
            inclination: angles.inclination, ascendingNode: angles.node,
            periapsisArgument: angles.argument, meanAnomaly: angles.anomaly
        )
        return value.isValid ? value : nil
    }

    mutating func use(_ target: VesperOrbitEntry) {
        if let shape = shape() {
            axis = VesperFormat.ungrouped(shape.axis, digits: 6)
            eccentricity = VesperFormat.ungrouped(shape.eccentricity, digits: 8)
            perigee = VesperFormat.ungrouped(shape.axis * (1 - shape.eccentricity) - ZenithEarth.meanRadius, digits: 2)
            apogee = VesperFormat.ungrouped(shape.axis * (1 + shape.eccentricity) - ZenithEarth.meanRadius, digits: 2)
        }
        mode = target
    }

    func error() -> String? {
        if !(1...48).contains(trimmedName().count) { return "Enter a spacecraft name of 1 to 48 characters." }
        if shape() == nil {
            return mode == .apsides
                ? "Enter a perigee of at least 160 km and an apogee between perigee and 400,000 km."
                : "Use an eccentricity from 0 to 0.99 and an orbit between 160 and 400,000 km in altitude."
        }
        if angles() == nil { return "Inclination must be between 0° and 180°. Other angles accept −360° to 360°." }
        if build() == nil { return "Enter a valid bound orbit above Earth’s surface." }
        return nil
    }

    func object(id: String?) -> ZenithObject? {
        guard error() == nil, let elements = build() else { return nil }
        return .virtual(name: trimmedName(), elements: elements, id: id ?? UUID().uuidString)
    }
}

struct VesperCraftEditor: View {
    let workspace: VesperWorkspace
    let object: ZenithObject?
    @State private var draft: VesperCraftDraft
    @State private var attemptedSave = false
    @Environment(\.dismiss) private var dismiss

    init(workspace: VesperWorkspace, object: ZenithObject? = nil) {
        self.workspace = workspace
        self.object = object
        let elements = object?.elements ?? ZenithPreset.low.elements(at: workspace.date)
        _draft = State(initialValue: VesperCraftDraft(name: object?.name ?? "", elements: elements))
    }

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: object == nil ? "New spacecraft" : "Edit spacecraft", closeTitle: "Cancel")
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    identitySection
                    shapeSection
                    planeSection
                    epochSection
                    summary
                    if attemptedSave, let error = draft.error() { alert(error) }
                    LumenButton(title: "Save spacecraft", icon: "checkmark", action: save)
                }
                .padding(17)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
    }

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: 9) {
            VesperInput(title: "Spacecraft name", text: $draft.name, placeholder: "e.g. Horizon Explorer")
            Menu {
                ForEach(ZenithPreset.allCases) { entry in
                    Button(entry.rawValue) { use(entry) }
                }
            } label: {
                HStack {
                    Label("Load orbit preset", systemImage: "slider.horizontal.3")
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }
                .font(LumenType.label(14))
                .foregroundStyle(LumenColor.cyan)
                .padding(.horizontal, 12)
                .frame(minHeight: 42)
                .lumenPanel(radius: 11)
            }
        }
    }

    private var shapeSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenSectionHeading(title: "Orbit shape")
            Picker("Input mode", selection: modeBinding) {
                ForEach(VesperOrbitEntry.allCases) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented)
            if draft.mode == .apsides {
                HStack(alignment: .top, spacing: 8) {
                    number("Perigee altitude", $draft.perigee, symbol: "km")
                    number("Apogee altitude", $draft.apogee, symbol: "km")
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    number("Semi-major axis", $draft.axis, symbol: "km")
                    number("Eccentricity", $draft.eccentricity)
                }
            }
        }
    }

    private var planeSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenSectionHeading(title: "Orbital plane and phase")
            HStack(alignment: .top, spacing: 8) {
                number("Inclination", $draft.inclination, symbol: "°")
                number("Ascending node", $draft.node, symbol: "°")
            }
            HStack(alignment: .top, spacing: 8) {
                number("Periapsis argument", $draft.argument, symbol: "°")
                number("Mean anomaly", $draft.anomaly, symbol: "°")
            }
        }
    }

    private var epochSection: some View {
        DatePicker("Epoch (UTC)", selection: $draft.epoch, displayedComponents: [.date, .hourAndMinute])
            .environment(\.timeZone, VesperFormat.utc)
            .font(LumenType.label(13))
            .padding(12)
            .lumenPanel(radius: 11)
    }

    @ViewBuilder
    private var summary: some View {
        if let elements = draft.build() {
            VesperDataTable(entries: summaryValues(elements))
        }
    }

    private var modeBinding: Binding<VesperOrbitEntry> {
        Binding(get: { draft.mode }, set: { draft.use($0) })
    }

    private func number(_ title: String, _ value: Binding<String>, symbol: String? = nil) -> some View {
        VesperInput(title: title, text: value, keyboard: .numbersAndPunctuation, symbol: symbol)
    }

    private func summaryValues(_ elements: ZenithElements) -> [VesperDatum] {
        let units = workspace.display.units
        return [
            .init(label: "Orbital period", value: VesperFormat.minutes(elements.period)),
            .init(label: "Perigee speed", value: units.speed(ZenithOrbit.speed(atRadius: elements.perigeeRadius, semiMajorAxis: elements.semiMajorAxis))),
            .init(label: "Apogee speed", value: units.speed(ZenithOrbit.speed(atRadius: elements.apogeeRadius, semiMajorAxis: elements.semiMajorAxis)))
        ]
    }

    private func alert(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(LumenType.body(13))
            .foregroundStyle(LumenColor.rose)
    }

    private func use(_ preset: ZenithPreset) {
        let existing = draft.trimmedName()
        let mode = draft.mode
        draft = VesperCraftDraft(name: existing.isEmpty ? preset.rawValue : existing, elements: preset.elements(at: draft.epoch))
        draft.use(mode)
    }

    private func save() {
        attemptedSave = true
        guard let result = draft.object(id: object?.id) else { return }
        workspace.addObject(result)
        dismiss()
    }
}

struct VesperImportSheet: View {
    let workspace: VesperWorkspace
    @State private var input = ""
    @State private var error: String?
    @State private var candidates: [ZenithObject] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: "Import TLE", closeTitle: "Cancel")
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text("Paste one or more two-line element sets. A name on the line above each set is optional.")
                        .font(LumenType.body(14))
                        .foregroundStyle(LumenColor.secondary)
                    editor
                    PasteButton(payloadType: String.self, onPaste: handlePaste)
                    if let error {
                        Text(error).font(LumenType.body(13)).foregroundStyle(LumenColor.rose)
                    }
                    if candidates.isEmpty {
                        LumenButton(title: "Check element sets", icon: "checkmark.magnifyingglass", action: validate)
                    } else {
                        objectPreview
                        LumenButton(title: "Import \(candidates.count) \(candidates.count == 1 ? "object" : "objects")", icon: "square.and.arrow.down", action: importObjects)
                    }
                }
                .padding(17)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
    }

    private var editor: some View {
        TextEditor(text: $input)
            .font(LumenType.mono(11))
            .foregroundStyle(LumenColor.primary)
            .scrollContentBackground(.hidden)
            .padding(7)
            .frame(minHeight: 174)
            .lumenPanel(radius: 12)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .accessibilityLabel("Two-line element sets")
            .onChange(of: input) { _, _ in resetPreview() }
    }

    private var objectPreview: some View {
        VesperDataTable(entries: candidates.map { object in
            .init(label: object.name, value: object.catalogLabel ?? VesperFormat.timestamp(object.elements.epoch))
        })
    }

    private func resetPreview() {
        error = nil
        candidates = []
    }

    private func handlePaste(_ values: [String]) {
        input = values.joined(separator: "\n")
    }

    private func validate() {
        guard input.utf8.count <= 100_000 else {
            error = "Import up to 100 KB at a time."
            return
        }
        let parsed = ZenithTLE.parse(input, category: .custom, source: "Imported TLE")
        guard !parsed.isEmpty else {
            error = "No valid element sets found. Check the two fixed-width lines and their checksums."
            return
        }
        var seen = Set<String>()
        candidates = parsed.filter { seen.insert($0.id).inserted }.prefix(24).map { item in
            var copy = item
            copy.id = "imported-\(item.id)"
            return copy
        }
        if parsed.count > 24 { error = "The first 24 unique objects are shown." }
    }

    private func importObjects() {
        for (index, object) in candidates.enumerated() {
            workspace.addObject(object, track: index == 0 && workspace.canAddTrack)
        }
        dismiss()
    }
}
