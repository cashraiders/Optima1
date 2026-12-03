import SwiftUI

enum VesperLibraryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case stations = "Stations"
    case satellites = "Satellites"
    case debris = "Debris"
    case virtual = "Virtual"
    case saved = "Favorites"

    var id: Self { self }

    var icon: String? {
        self == .saved ? "star" : nil
    }

    func includes(_ object: ZenithObject, favorites: Set<String>) -> Bool {
        switch self {
        case .all: true
        case .stations: object.category == .station
        case .satellites: object.category == .satellite
        case .debris: object.category == .debris
        case .virtual: object.category == .custom
        case .saved: favorites.contains(object.id)
        }
    }

    var emptyMessage: String {
        switch self {
        case .saved: "Star objects in the catalog to find them here later."
        case .virtual: "Create a virtual spacecraft to test your own orbital elements."
        default: "Try a different search or choose another category."
        }
    }
}

enum VesperLibraryOrder: String, CaseIterable, Identifiable {
    case recommended = "Featured"
    case name = "Name"
    case number = "Catalog number"
    case altitude = "Orbit size"
    case newest = "Newest elements"

    var id: Self { self }

    func compare(_ lhs: ZenithObject, _ rhs: ZenithObject) -> Bool {
        switch self {
        case .recommended: return false
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        case .number:
            return (lhs.catalogNumber ?? .max) < (rhs.catalogNumber ?? .max)
        case .altitude:
            return lhs.elements.semiMajorAxis < rhs.elements.semiMajorAxis
        case .newest:
            return lhs.elements.epoch > rhs.elements.epoch
        }
    }
}

struct VesperLibraryQuery {
    var text = ""
    var filter: VesperLibraryFilter = .all
    var order: VesperLibraryOrder = .recommended
    var limit = 35

    func results(in inventory: [ZenithObject], favorites: Set<String>) -> [ZenithObject] {
        let filtered = inventory.filter { object in
            filter.includes(object, favorites: favorites) && object.matching(text)
        }
        if order == .recommended { return filtered }
        return filtered.sorted(by: order.compare)
    }

}

struct VesperCatalogView: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var query = VesperLibraryQuery()
    @State private var active: ZenithObject?
    @State private var creates = false
    @State private var showImport = false
    @State private var showLookup = false
    @FocusState private var typing: Bool

    private var inventory: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var results: [ZenithObject] { query.results(in: inventory, favorites: workspace.favoriteIDs) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                masthead
                search
                filters
                content
            }
            .padding(.horizontal, 17)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .refreshable { await catalog.refresh() }
        .lumenPage()
        .onChange(of: query.text) { _, _ in resetLimit() }
        .sheet(item: $active, content: objectSheet)
        .sheet(isPresented: $creates) {
            VesperCraftEditor(workspace: workspace).lumenSheet()
        }
        .sheet(isPresented: $showLookup) {
            ApogeeCatalogLookup(catalog: catalog, onUse: useLookup).lumenSheet()
        }
        .sheet(isPresented: $showImport) {
            VesperImportSheet(workspace: workspace).lumenSheet()
        }
    }

    private var masthead: some View {
        HStack(alignment: .top, spacing: 8) {
            LumenPageTitle(title: "Catalog", subtitle: "Find an object and bring its orbit into view.")
            Menu {
                Button("Create spacecraft", systemImage: "plus.circle", action: create)
                Button("Import TLE", systemImage: "square.and.arrow.down", action: importElements)
                Button("Look up NORAD ID", systemImage: "number", action: openLookup)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(width: 44, height: 44)
                    .lumenPanel(radius: 14)
            }
            .accessibilityLabel("Add to catalog")
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(LumenColor.cyan)
                .accessibilityHidden(true)
            TextField("Name or NORAD ID", text: $query.text)
                .font(LumenType.body())
                .foregroundStyle(LumenColor.primary)
                .autocorrectionDisabled()
                .focused($typing)
                .submitLabel(.search)
                .accessibilityLabel("Search objects")
            if !query.text.isEmpty {
                Button(action: clearSearch) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(LumenColor.muted)
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 49)
        .lumenPanel(radius: 15)
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                ForEach(VesperLibraryFilter.allCases) { filter in
                    filterButton(filter)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var content: some View {
        let found = results
        return VStack(alignment: .leading, spacing: 8) {
            resultHeader(found.count)
            if found.isEmpty {
                emptyResults
            } else {
                objectResults(found)
            }
        }
    }

    @ViewBuilder
    private var emptyResults: some View {
        if query.filter == .virtual {
            LumenEmpty(icon: "cube.transparent", title: "No objects found", message: query.filter.emptyMessage,
                       actionTitle: "Create spacecraft", action: create)
        } else {
            LumenEmpty(icon: query.filter == .saved ? "star" : "magnifyingglass",
                       title: "No objects found", message: query.filter.emptyMessage)
        }
    }

    private func objectResults(_ found: [ZenithObject]) -> some View {
        VStack(spacing: 7) {
            LazyVStack(spacing: 7) {
                ForEach(found.prefix(query.limit), content: resultRow)
            }
            if found.count > query.limit {
                LumenButton(title: "Load more objects", icon: "chevron.down", primary: false, action: increaseLimit)
                    .padding(.top, 5)
            }
        }
    }

    private func resultRow(_ object: ZenithObject) -> some View {
        VesperCatalogRow(
            object: object,
            tracked: workspace.isTracked(object.id),
            favorite: workspace.isFavorite(object.id),
            onOpen: { open(object) },
            onFavorite: { workspace.toggleFavorite(object.id) }
        )
    }

    private func filterButton(_ item: VesperLibraryFilter) -> some View {
        let selected = item == query.filter
        return Button {
            choose(item)
        } label: {
            HStack(spacing: 5) {
                if let icon = item.icon { Image(systemName: icon).font(.system(size: 11)) }
                Text(item.rawValue).font(LumenType.label(13))
            }
            .foregroundStyle(selected ? LumenColor.cyan : LumenColor.secondary)
            .padding(.horizontal, 13)
            .frame(height: 39)
            .background(selected ? LumenColor.cyan.opacity(0.11) : LumenColor.panel, in: Capsule())
            .overlay { Capsule().strokeBorder(selected ? LumenColor.cyan.opacity(0.36) : LumenColor.line) }
        }
        .buttonStyle(LumenPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func resultHeader(_ count: Int) -> some View {
        HStack {
            Text(count == 1 ? "1 object" : "\(VesperFormat.number(Double(count))) objects")
                .font(LumenType.mono())
                .foregroundStyle(LumenColor.secondary)
            Spacer()
            Menu {
                ForEach(VesperLibraryOrder.allCases) { order in
                    Button {
                        setOrder(order)
                    } label: {
                        if query.order == order { Label(order.rawValue, systemImage: "checkmark") }
                        else { Text(order.rawValue) }
                    }
                }
            } label: {
                Label(query.order.rawValue, systemImage: "arrow.up.arrow.down")
                    .font(LumenType.label(12))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(minHeight: 38)
            }
            .accessibilityLabel("Sort by \(query.order.rawValue)")
        }
    }

    private func objectSheet(_ object: ZenithObject) -> some View {
        VesperObjectSheet(object: object, workspace: workspace, onShow: {
            workspace.showOnGlobe(object.id)
            active = nil
        })
        .lumenSheet()
    }

    private func resetLimit() { query.limit = 35 }
    private func increaseLimit() { query.limit += 35 }
    private func clearSearch() { query.text = "" }
    private func choose(_ item: VesperLibraryFilter) {
        query.filter = item
        resetLimit()
    }

    private func setOrder(_ order: VesperLibraryOrder) {
        query.order = order
        resetLimit()
    }

    private func open(_ object: ZenithObject) {
        typing = false
        active = object
    }

    private func create() {
        typing = false
        creates = true
    }

    private func openLookup() {
        typing = false
        showLookup = true
    }

    private func useLookup(_ object: ZenithObject) {
        showLookup = false
        workspace.showOnGlobe(object.id)
    }

    private func importElements() {
        typing = false
        showImport = true
    }
}

struct VesperCatalogRow: View {
    let object: ZenithObject
    let tracked: Bool
    let favorite: Bool
    let onOpen: () -> Void
    let onFavorite: () -> Void

    var body: some View {
        HStack(spacing: 1) {
            Button(action: onOpen) {
                HStack(spacing: 11) {
                    LumenTileIcon(icon: object.category.vesperIcon, color: LumenColor.forCategory(object.category), size: 37)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(object.name).font(LumenType.label(15)).foregroundStyle(LumenColor.primary)
                            .lineLimit(1)
                        Text(metadata).font(LumenType.mono(10)).foregroundStyle(LumenColor.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if tracked {
                        Image(systemName: "scope")
                            .font(.system(size: 13))
                            .foregroundStyle(LumenColor.cyan)
                            .accessibilityLabel("On globe")
                    }
                }
                .padding(.leading, 11)
                .padding(.trailing, 5)
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            Button(action: onFavorite) {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.system(size: 16))
                    .foregroundStyle(favorite ? LumenColor.amber : LumenColor.muted)
                    .frame(width: 46, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LumenPress())
            .accessibilityLabel(favorite ? "Remove \(object.name) from favorites" : "Favorite \(object.name)")
        }
        .lumenPanel(radius: 15)
    }

    private var metadata: String {
        if let number = object.catalogNumber { return "\(object.category.vesperTitle) · NORAD \(number)" }
        return object.category.vesperTitle
    }
}
