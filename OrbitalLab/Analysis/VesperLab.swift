import SwiftUI

enum VesperTool: String, CaseIterable, Identifiable {
    case scenarios = "Scenarios"
    case compare = "Compare orbits"
    case passes = "Pass forecast"
    case encounter = "Close approaches"
    case debris = "Debris simulator"
    case ground = "Ground track"
    case maneuvers = "Maneuver planner"

    var id: Self { self }

    var icon: String {
        switch self {
        case .scenarios: "rectangle.stack"
        case .compare: "arrow.left.arrow.right"
        case .passes: "antenna.radiowaves.left.and.right"
        case .encounter: "scope"
        case .debris: "sparkles"
        case .ground: "map"
        case .maneuvers: "paperplane"
        }
    }

    var tint: Color {
        switch self {
        case .scenarios: LumenColor.cyan
        case .compare: LumenColor.lavender
        case .passes: LumenColor.mint
        case .encounter: LumenColor.blue
        case .debris: LumenColor.amber
        case .ground: LumenColor.mint
        case .maneuvers: LumenColor.lavender
        }
    }

    var summary: String {
        switch self {
        case .scenarios: "Save and replay a set of orbits."
        case .compare: "See how two objects move at the same time."
        case .passes: "Find when an object clears your horizon."
        case .encounter: "Estimate the smallest separation between objects."
        case .debris: "Model a debris encounter and estimate impact energy."
        case .ground: "Trace an orbit across Earth’s surface."
        case .maneuvers: "Estimate burns and plan a transfer between orbits."
        }
    }

    static let experiments: [Self] = [.compare, .passes, .encounter, .debris, .ground, .maneuvers]
}

struct VesperLab: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var createCraft = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let selection = workspace.labSelection {
                    toolScreen(selection)
                        .id(selection)
                } else {
                    home
                }
            }
            .padding(.horizontal, 17)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .lumenPage()
        .sheet(isPresented: $createCraft) { VesperCraftEditor(workspace: workspace).lumenSheet() }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 17) {
            LumenPageTitle(title: "Orbit lab", subtitle: "Build spacecraft and test orbital scenarios.")
            scenarioHero
            LumenSectionHeading(title: "Experiments")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                ForEach(VesperTool.experiments, content: toolCard)
            }
        }
    }

    private var scenarioHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Scenario workspace").font(LumenType.heading(22))
                        .foregroundStyle(LumenColor.primary)
                    Text("Save a set of orbits at a specific time and return to it later.")
                        .font(LumenType.body(14))
                        .foregroundStyle(LumenColor.secondary)
                }
                Spacer()
                Image(systemName: "rectangle.3.group.fill")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(LumenColor.cyan.opacity(0.55))
                    .padding(.trailing, 6)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 7) {
                LumenButton(title: "Scenarios", icon: "rectangle.stack", action: openScenarios)
                LumenButton(title: "New craft", icon: "plus", primary: false, action: openEditor)
            }
        }
        .padding(15)
        .lumenPanel(outline: LumenColor.cyan.opacity(0.23))
    }

    private func toolCard(_ tool: VesperTool) -> some View {
        Button {
            open(tool)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    LumenTileIcon(icon: tool.icon, color: tool.tint, size: 39)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(LumenColor.muted)
                        .accessibilityHidden(true)
                }
                Text(tool.rawValue)
                    .font(LumenType.heading(16))
                    .foregroundStyle(LumenColor.primary)
                Text(tool.summary)
                    .font(LumenType.body(12))
                    .foregroundStyle(LumenColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 106, alignment: .topLeading)
            .padding(12)
            .contentShape(Rectangle())
            .lumenPanel(radius: 15)
        }
        .buttonStyle(LumenPress())
    }

    private func toolScreen(_ selection: VesperTool) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            Button(action: goBack) {
                Label("Orbit lab", systemImage: "chevron.left")
                    .font(LumenType.label(13))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(minHeight: 33)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            LumenPageTitle(title: selection.rawValue, subtitle: selection.summary)
            destination(selection)
        }
    }

    @ViewBuilder
    private func destination(_ selection: VesperTool) -> some View {
        switch selection {
        case .scenarios:
            VesperScenarios(workspace: workspace, catalog: catalog)
        case .compare:
            VesperComparison(workspace: workspace, catalog: catalog)
        case .passes:
            VesperPassTool(workspace: workspace, catalog: catalog)
        case .encounter:
            VesperApproachTool(workspace: workspace, catalog: catalog)
        case .debris:
            VesperDebrisTool(workspace: workspace, catalog: catalog)
        case .ground:
            VesperGroundTool(workspace: workspace, catalog: catalog)
        case .maneuvers:
            VesperTransferTool(workspace: workspace, catalog: catalog)
        }
    }

    private func open(_ selection: VesperTool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { workspace.openTool(selection) }
    }

    private func goBack() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { workspace.labSelection = nil }
    }

    private func openScenarios() { open(.scenarios) }
    private func openEditor() { createCraft = true }
}

enum VesperForecastSpan: Int, CaseIterable, Identifiable, Sendable {
    case sixHours = 6
    case day = 24
    case twoDays = 48
    case threeDays = 72

    var id: Self { self }
    var seconds: TimeInterval { Double(rawValue) * 3600 }
    var label: String { rawValue < 24 ? "\(rawValue) hours" : (rawValue == 24 ? "24 hours" : "\(rawValue / 24) days") }
    var short: String { rawValue < 48 ? "\(rawValue)h" : "\(rawValue / 24)d" }
}

enum VesperForecastStart: String, CaseIterable, Identifiable {
    case now = "Current time"
    case globe = "Globe time"

    var id: Self { self }

    @MainActor func date(in workspace: VesperWorkspace) -> Date {
        self == .now ? .now : workspace.referenceDate
    }
}

struct VesperForecastOptions: View {
    @Binding var span: VesperForecastSpan
    @Binding var start: VesperForecastStart
    var maxSpan: VesperForecastSpan = .threeDays

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Start").font(LumenType.label(13)).foregroundStyle(LumenColor.secondary)
                Spacer()
                Picker("Start", selection: $start) {
                    ForEach(VesperForecastStart.allCases) { item in Text(item.rawValue).tag(item) }
                }
            }
            LumenDivider()
            HStack {
                Text("Window").font(LumenType.label(13)).foregroundStyle(LumenColor.secondary)
                Spacer()
                Picker("Window", selection: $span) {
                    ForEach(availableSpans()) { item in Text(item.label).tag(item) }
                }
            }
        }
        .padding(.horizontal, 12)
        .lumenPanel(radius: 13)
    }

    private func availableSpans() -> [VesperForecastSpan] {
        VesperForecastSpan.allCases.filter { $0.rawValue <= maxSpan.rawValue }
    }
}

struct VesperObjectSelector: View {
    let title: String
    let objects: [ZenithObject]
    let object: ZenithObject?
    var empty = "Choose an object"
    var tint = LumenColor.cyan
    let onSelect: (ZenithObject) -> Void
    @State private var presented = false

    var body: some View {
        Button(action: show) {
            HStack(spacing: 10) {
                LumenTileIcon(icon: object?.category.vesperIcon ?? "satellite", color: tint, size: 35)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(LumenType.mono(10))
                        .foregroundStyle(LumenColor.secondary)
                    Text(object?.name ?? empty)
                        .font(LumenType.label(15))
                        .foregroundStyle(LumenColor.primary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .padding(10)
            .contentShape(Rectangle())
            .lumenPanel(radius: 13)
        }
        .buttonStyle(LumenPress())
        .sheet(isPresented: $presented) {
            VesperObjectPicker(title: title, objects: objects, selected: object?.id, onSelect: select)
                .lumenSheet()
        }
    }

    private func show() { presented = true }

    private func select(_ object: ZenithObject) {
        onSelect(object)
        presented = false
    }
}

struct VesperObjectPicker: View {
    let title: String
    let objects: [ZenithObject]
    var selected: String? = nil
    let onSelect: (ZenithObject) -> Void
    @State private var query = ""
    @State private var restrictCategory = false
    @State private var filter = ZenithCategory.satellite
    @State private var limit = 50

    private var results: [ZenithObject] {
        objects.filter { (!restrictCategory || $0.category == filter) && $0.matching(query) }
    }

    var body: some View {
        VStack(spacing: 9) {
            LumenSheetHeader(title: title, closeTitle: "Cancel")
            VStack(spacing: 6) {
                TextField("Name or NORAD ID", text: $query)
                    .font(LumenType.body())
                    .autocorrectionDisabled()
                    .padding(12)
                    .lumenPanel(radius: 12)
                    .accessibilityLabel("Search objects")
                categoryFilter
            }
            .padding(.horizontal, 17)
            ScrollView {
                LazyVStack(spacing: 6) {
                    if results.isEmpty {
                        LumenEmpty(icon: "magnifyingglass", title: "No objects found", message: "Try a different name or category.")
                    }
                    ForEach(results.prefix(limit), content: objectRow)
                    if results.count > limit {
                        LumenButton(title: "Load more", icon: "chevron.down", primary: false, action: showMore)
                    }
                }
                .padding(.horizontal, 17)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
        .onChange(of: query) { _, _ in resetLimit() }
    }

    private var categoryFilter: some View {
        Menu {
            Button("All categories") { chooseCategory(nil) }
            ForEach(ZenithCategory.allCases, id: \.self) { category in
                Button(category.vesperTitle) { chooseCategory(category) }
            }
        } label: {
            HStack {
                Label(restrictCategory ? filter.vesperTitle : "All categories", systemImage: "line.3.horizontal.decrease")
                Spacer()
                Text("\(results.count) matches")
            }
            .font(LumenType.mono(11))
            .foregroundStyle(LumenColor.cyan)
            .frame(minHeight: 33)
        }
        .accessibilityLabel("Filter object categories")
    }

    private func objectRow(_ object: ZenithObject) -> some View {
        Button {
            onSelect(object)
        } label: {
            HStack(spacing: 9) {
                LumenTileIcon(icon: object.category.vesperIcon, color: LumenColor.forCategory(object.category), size: 33)
                VStack(alignment: .leading, spacing: 4) {
                    Text(object.name).font(LumenType.label(14)).foregroundStyle(LumenColor.primary)
                    Text(object.catalogLabel ?? object.category.vesperTitle)
                        .font(LumenType.mono(10)).foregroundStyle(LumenColor.secondary)
                }
                Spacer()
                if selected == object.id {
                    Image(systemName: "checkmark").foregroundStyle(LumenColor.cyan)
                }
            }
            .padding(9)
            .contentShape(Rectangle())
            .lumenPanel(radius: 12)
        }
        .buttonStyle(LumenPress())
        .accessibilityAddTraits(selected == object.id ? .isSelected : [])
    }

    private func chooseCategory(_ category: ZenithCategory?) {
        restrictCategory = category != nil
        if let category { filter = category }
        resetLimit()
    }

    private func showMore() { limit += 50 }
    private func resetLimit() { limit = 50 }
}

struct VesperPairSelection {
    var firstID: String?
    var secondID: String?

    func first(in objects: [ZenithObject], preferred: ZenithObject?) -> ZenithObject? {
        objects.first { $0.id == firstID } ?? preferred ?? objects.first
    }

    func second(in objects: [ZenithObject], excluding object: ZenithObject?) -> ZenithObject? {
        let available = objects.filter { $0.id != object?.id }
        return available.first { $0.id == secondID } ?? available.first
    }

    mutating func setFirst(_ object: ZenithObject) {
        if secondID == object.id { secondID = firstID }
        firstID = object.id
    }

    mutating func setSecond(_ object: ZenithObject) { secondID = object.id }
}

struct VesperPairPicker: View {
    let objects: [ZenithObject]
    let preferred: ZenithObject?
    @Binding var selection: VesperPairSelection

    var body: some View {
        let first = selection.first(in: objects, preferred: preferred)
        let second = selection.second(in: objects, excluding: first)
        VStack(spacing: 7) {
            VesperObjectSelector(title: "Primary object", objects: objects.filter { $0.id != second?.id }, object: first, onSelect: chooseFirst)
            VesperObjectSelector(title: "Secondary object", objects: objects.filter { $0.id != first?.id }, object: second, tint: LumenColor.lavender, onSelect: chooseSecond)
        }
    }

    private func chooseFirst(_ object: ZenithObject) { selection.setFirst(object) }
    private func chooseSecond(_ object: ZenithObject) { selection.setSecond(object) }
}

struct VesperExperimentNote: View {
    var title = "Two-body estimate"
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle")
                .font(.system(size: 14))
                .foregroundStyle(LumenColor.cyan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(LumenType.label(12)).foregroundStyle(LumenColor.primary)
                Text(text).font(LumenType.body(12)).foregroundStyle(LumenColor.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .lumenPanel(radius: 12)
    }
}

struct VesperGroundTool: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var id: String?
    @State private var date: Date?

    private var inventory: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var object: ZenithObject? {
        inventory.first { $0.id == (id ?? workspace.labObjectID) } ?? workspace.selected(in: catalog.objects) ?? inventory.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VesperObjectSelector(title: "Object", objects: inventory, object: object, onSelect: select)
            if let object {
                OLGroundTrackPanel(object: object, date: date ?? workspace.referenceDate, observer: workspace.observer, units: workspace.display.units, onObserverChange: workspace.setObserver)
            }
        }
        .onAppear(perform: captureTime)
    }

    private func captureTime() { if date == nil { date = workspace.referenceDate } }
    private func select(_ object: ZenithObject) { id = object.id }
}
