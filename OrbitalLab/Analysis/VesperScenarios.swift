import SwiftUI

struct VesperScenarioDraft {
    var id: String?
    var name: String
    var date: Date
    var notes: String
    var objects: [ZenithObject]

    init(existing: VesperScenario?, tracked: [ZenithObject], date: Date) {
        id = existing?.id
        name = existing?.name ?? ""
        self.date = existing?.date ?? date
        notes = existing?.notes ?? ""
        objects = existing?.objects ?? tracked
    }

    func has(_ object: ZenithObject) -> Bool { objects.contains { $0.id == object.id } }

    mutating func move(_ object: ZenithObject, offset: Int) {
        guard let index = objects.firstIndex(where: { $0.id == object.id }),
              objects.indices.contains(index + offset) else { return }
        objects.swapAt(index, index + offset)
    }

    mutating func remove(_ object: ZenithObject) {
        objects.removeAll { $0.id == object.id }
    }

    mutating func add(_ object: ZenithObject) {
        guard !has(object), objects.count < VesperWorkspace.maxTracks else { return }
        objects.append(object)
    }

    func cleanName() -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    func cleanNotes() -> String { notes.trimmingCharacters(in: .whitespacesAndNewlines) }

    func validation() -> String? {
        if !(1...60).contains(cleanName().count) { return "Enter a name of 1 to 60 characters." }
        if objects.isEmpty { return "Add at least one object to this scenario." }
        if notes.count > 1200 { return "Keep notes at 1,200 characters or fewer." }
        return nil
    }

    func build() -> VesperScenario? {
        guard validation() == nil else { return nil }
        return VesperScenario(id: id ?? UUID().uuidString, name: cleanName(), objects: objects, date: date, notes: cleanNotes())
    }
}

struct VesperScenarios: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var editing: VesperScenario?
    @State private var create = false
    @State private var removal: VesperScenario?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            LumenButton(title: "New scenario", icon: "plus", action: add)
            if workspace.scenarios.isEmpty {
                LumenEmpty(icon: "rectangle.stack", title: "No saved scenarios", message: "A scenario keeps the object elements, track order, and simulation time together.")
            } else {
                LumenSectionHeading(title: "Saved scenarios")
                ForEach(workspace.scenarios, content: row)
            }
            VesperScenarioTemplateChoices(workspace: workspace)
        }
        .sheet(isPresented: $create) { scenarioEditor(nil) }
        .sheet(item: $editing) { scenarioEditor($0) }
        .confirmationDialog("Delete scenario?", isPresented: removalPrompt, titleVisibility: .visible, presenting: removal) { item in
            Button("Delete \(item.name)", role: .destructive) { delete(item) }
            Button("Cancel", role: .cancel, action: cancelDelete)
        } message: { item in
            Text("The saved scenario \(item.name) will be removed.")
        }
    }

    private var removalPrompt: Binding<Bool> {
        Binding(get: { removal != nil }, set: { if !$0 { cancelDelete() } })
    }

    private func row(_ scenario: VesperScenario) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LumenTileIcon(icon: "rectangle.stack", size: 36)
                VStack(alignment: .leading, spacing: 5) {
                    Text(scenario.name).font(LumenType.heading(18)).foregroundStyle(LumenColor.primary)
                    Text(metadata(scenario)).font(LumenType.mono(10)).foregroundStyle(LumenColor.secondary)
                }
                Spacer()
                context(scenario)
            }
            if !scenario.notes.isEmpty {
                Text(scenario.notes)
                    .font(LumenType.body(13))
                    .foregroundStyle(LumenColor.secondary)
                    .lineLimit(4)
            }
            LumenButton(title: "Open on globe", icon: "globe.americas", primary: false) { open(scenario) }
        }
        .padding(11)
        .lumenPanel(radius: 14)
    }

    private func context(_ scenario: VesperScenario) -> some View {
        Menu {
            Button("Edit", systemImage: "pencil") { edit(scenario) }
            Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(scenario) }
            ShareLink(item: report(scenario)) { Label("Share summary", systemImage: "square.and.arrow.up") }
            Button("Delete", systemImage: "trash", role: .destructive) { askDelete(scenario) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(LumenColor.cyan)
                .frame(width: 42, height: 42)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for \(scenario.name)")
    }

    private func metadata(_ scenario: VesperScenario) -> String {
        let count = scenario.objects.count
        return "\(count) \(count == 1 ? "object" : "objects") · \(VesperFormat.timestamp(scenario.date))"
    }

    private func report(_ scenario: VesperScenario) -> String {
        let names = scenario.objects.map { "\($0.name) · \($0.category.vesperTitle)" }
        return ([scenario.name, metadata(scenario), scenario.notes] + names).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func scenarioEditor(_ item: VesperScenario?) -> some View {
        VesperScenarioEditor(workspace: workspace, inventory: workspace.allObjects(catalog.objects),
                             tracked: workspace.tracked(in: catalog.objects), existing: item)
            .lumenSheet()
    }

    private func add() { create = true }
    private func edit(_ scenario: VesperScenario) { editing = scenario }
    private func open(_ scenario: VesperScenario) { workspace.openScenario(scenario) }
    private func cancelDelete() { removal = nil }
    private func askDelete(_ scenario: VesperScenario) { removal = scenario }
    private func delete(_ scenario: VesperScenario) { workspace.removeScenario(scenario.id) }

    private func duplicate(_ item: VesperScenario) {
        var scenario = item
        scenario.id = UUID().uuidString
        scenario.name = String(scenario.name.prefix(53)) + " (copy)"
        workspace.saveScenario(scenario)
    }
}

struct VesperScenarioEditor: View {
    let workspace: VesperWorkspace
    let inventory: [ZenithObject]
    @State private var draft: VesperScenarioDraft
    @State private var addObjects = false
    @State private var triedSave = false
    @Environment(\.dismiss) private var dismiss

    init(workspace: VesperWorkspace, inventory: [ZenithObject], tracked: [ZenithObject], existing: VesperScenario?) {
        self.workspace = workspace
        self.inventory = inventory
        _draft = State(initialValue: VesperScenarioDraft(existing: existing, tracked: tracked, date: workspace.referenceDate))
    }

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: draft.id == nil ? "New scenario" : "Edit scenario", closeTitle: "Cancel")
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    VesperInput(title: "Scenario name", text: $draft.name, placeholder: "e.g. Two polar tracks")
                    datePicker
                    objectSection
                    notes
                    if triedSave, let error = draft.validation() {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(LumenType.body(13))
                            .foregroundStyle(LumenColor.rose)
                    }
                    LumenButton(title: "Save scenario", icon: "checkmark", action: save)
                }
                .padding(17)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $addObjects) {
            VesperObjectPicker(title: "Add to scenario", objects: available(), onSelect: add)
                .lumenSheet()
        }
    }

    private var datePicker: some View {
        DatePicker("Simulation date (UTC)", selection: $draft.date)
            .environment(\.timeZone, VesperFormat.utc)
            .font(LumenType.label(13))
            .padding(10)
            .lumenPanel(radius: 12)
    }

    private var objectSection: some View {
        VStack(spacing: 7) {
            HStack {
                LumenSectionHeading(title: "Objects")
                Text("\(draft.objects.count)/\(VesperWorkspace.maxTracks)")
                    .font(LumenType.mono())
                    .foregroundStyle(LumenColor.secondary)
            }
            ForEach(Array(draft.objects.enumerated()), id: \.element.id) { index, object in
                selectedRow(index, object: object)
            }
            LumenButton(title: "Add object", icon: "plus", primary: false, action: choose)
                .disabled(available().isEmpty || draft.objects.count >= VesperWorkspace.maxTracks)
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            LumenSectionHeading(title: "Notes")
            TextEditor(text: $draft.notes)
                .font(LumenType.body(14))
                .scrollContentBackground(.hidden)
                .padding(5)
                .frame(minHeight: 84)
                .lumenPanel(radius: 11)
                .accessibilityLabel("Scenario notes")
        }
    }

    private func available() -> [ZenithObject] { inventory.filter { !draft.has($0) } }

    private func selectedRow(_ index: Int, object: ZenithObject) -> some View {
        HStack {
            LumenTileIcon(icon: object.category.vesperIcon, color: LumenColor.track(index), size: 32)
            Text(object.name).font(LumenType.label(14)).foregroundStyle(LumenColor.primary).lineLimit(1)
            Spacer()
            Menu {
                if index > 0 {
                    Button("Move up", systemImage: "arrow.up") { move(object, by: -1) }
                }
                if index < draft.objects.count - 1 {
                    Button("Move down", systemImage: "arrow.down") { move(object, by: 1) }
                }
                Button("Remove", systemImage: "minus.circle", role: .destructive) { remove(object) }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(LumenColor.cyan)
                    .frame(width: 42, height: 42)
            }
            .accessibilityLabel("Reorder or remove \(object.name)")
        }
        .padding(.leading, 9)
        .lumenPanel(radius: 11)
    }

    private func choose() { addObjects = true }
    private func remove(_ item: ZenithObject) { draft.remove(item) }
    private func move(_ item: ZenithObject, by delta: Int) { draft.move(item, offset: delta) }

    private func add(_ object: ZenithObject) {
        draft.add(object)
        addObjects = false
    }

    private func save() {
        triedSave = true
        guard let result = draft.build() else { return }
        if workspace.saveScenario(result) { dismiss() }
    }
}
