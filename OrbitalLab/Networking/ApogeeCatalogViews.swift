import SwiftUI

struct ApogeeCatalogLookup: View {
    let catalog: ApogeeCatalog
    let onUse: (ZenithObject) -> Void
    @State private var number = ""
    @State private var result: ZenithObject?
    @State private var failure: String?
    @State private var search: Task<Void, Never>?
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: "Find by NORAD ID")
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    subtitle
                    textField
                    examples
                    searchButton
                    feedback
                    if let result { objectCard(result) }
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .onChange(of: number) { _, _ in clearPreviousSearch() }
        .onDisappear(perform: cancelSearch)
        .lumenPage()
    }

    private var subtitle: some View {
        Text("Find public orbital elements for any object by its catalog number.")
            .font(LumenType.body())
            .foregroundStyle(LumenColor.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var textField: some View {
        HStack(spacing: 11) {
            Image(systemName: "number")
                .foregroundStyle(LumenColor.cyan)
                .accessibilityHidden(true)
            TextField("NORAD catalog number", text: $number)
                .font(LumenType.mono(15))
                .foregroundStyle(LumenColor.primary)
                .keyboardType(.numberPad)
                .focused($typing)
                .submitLabel(.search)
                .onSubmit(find)
            if !number.isEmpty {
                Button(action: reset) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(LumenColor.muted)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear catalog number")
            }
        }
        .padding(.leading, 13)
        .frame(minHeight: 49)
        .lumenPanel(radius: 13)
    }

    private var examples: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) { exampleButtons }
            VStack(alignment: .leading, spacing: 7) { exampleButtons }
        }
    }

    private var exampleButtons: some View {
        ForEach(ApogeeNoradIdentifier.examples, id: \.self) { example in
            Button {
                chooseExample(example)
            } label: {
                Text(ApogeeNoradIdentifier.searchableExample(example))
                    .font(LumenType.mono(11))
                    .foregroundStyle(LumenColor.cyan)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 36)
                    .lumenPanel(radius: 12)
            }
            .buttonStyle(LumenPress())
        }
    }

    private var searchButton: some View {
        LumenButton(title: search == nil ? "Find object" : "Looking up orbit…", icon: "magnifyingglass", action: find)
            .disabled(search != nil || ApogeeNoradIdentifier.parse(number) == nil)
    }

    @ViewBuilder
    private var feedback: some View {
        if search != nil {
            ProgressView("Checking CelesTrak")
                .font(LumenType.body(13))
                .tint(LumenColor.cyan)
                .foregroundStyle(LumenColor.secondary)
        } else if let failure {
            Label(failure, systemImage: "exclamationmark.circle")
                .font(LumenType.body(13))
                .foregroundStyle(LumenColor.amber)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func objectCard(_ object: ZenithObject) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 11) {
                LumenTileIcon(icon: object.category.vesperIcon, color: LumenColor.forCategory(object.category), size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(object.name)
                        .font(LumenType.heading())
                        .foregroundStyle(LumenColor.primary)
                    Text(summary(object))
                        .font(LumenType.mono(10))
                        .foregroundStyle(LumenColor.secondary)
                }
                Spacer(minLength: 0)
            }
            Text("Elements epoch \(VesperFormat.fullDate(object.elements.epoch))")
                .font(LumenType.body(13))
                .foregroundStyle(LumenColor.secondary)
            LumenButton(title: catalog.hasObject(object.id) ? "View on globe" : "Add to catalog and globe", icon: "globe.americas", action: { use(object) })
        }
        .padding(13)
        .lumenPanel(radius: 15)
    }

    private func summary(_ object: ZenithObject) -> String {
        [object.catalogNumber.map(ApogeeNoradIdentifier.searchableExample), object.category.vesperTitle, object.source]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func find() {
        guard search == nil, let identifier = ApogeeNoradIdentifier.parse(number) else { return }
        typing = false
        result = nil
        failure = nil
        search = Task { await locate(identifier) }
    }

    private func locate(_ identifier: Int) async {
        do {
            let found = try await catalog.lookup(identifier)
            guard !Task.isCancelled else { return }
            result = found
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
        search = nil
    }

    private func use(_ object: ZenithObject) {
        do {
            try catalog.remember(object)
            dismiss()
            onUse(object)
        } catch {
            failure = "Orbital Lab could not save this object on your device."
        }
    }

    private func chooseExample(_ number: Int) {
        self.number = String(number)
        typing = false
    }

    private func reset() {
        number = ""
        typing = true
    }

    private func clearPreviousSearch() {
        cancelSearch()
        result = nil
        failure = nil
    }

    private func cancelSearch() {
        search?.cancel()
        search = nil
    }
}

struct ApogeeCatalogDiagnostics: View {
    let catalog: ApogeeCatalog

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: "Catalog diagnostics")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    connection
                    groups
                    documentation
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            .refreshable { await catalog.refresh() }
        }
        .lumenPage()
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                LumenPill(title: catalog.status.title, color: catalog.status.isOnline ? LumenColor.mint : LumenColor.cyan, icon: "dot.radiowaves.left.and.right")
                Spacer(minLength: 2)
                Text(catalog.quality.title)
                    .font(LumenType.mono(10))
                    .foregroundStyle(LumenColor.secondary)
            }
            Text(catalog.status.detail)
                .font(LumenType.body(13))
                .foregroundStyle(LumenColor.secondary)
            if let lastCheck = catalog.lastCheckAt {
                line("Last checked", VesperFormat.timestamp(lastCheck))
            }
            if let error = catalog.lastError {
                Text(error)
                    .font(LumenType.body(13))
                    .foregroundStyle(LumenColor.amber)
            }
            LumenButton(title: catalog.isRefreshing ? "Checking catalog…" : "Check for updates", icon: "arrow.clockwise", primary: false, action: refresh)
                .disabled(catalog.isRefreshing)
        }
        .padding(13)
        .lumenPanel(radius: 15)
    }

    private var groups: some View {
        VStack(alignment: .leading, spacing: 8) {
            LumenSectionHeading(title: "Source groups")
            ForEach(catalog.feedReports, content: groupCard)
            if !catalog.addedObjects.isEmpty {
                line("Looked up on this device", "\(catalog.addedObjects.count)")
                    .padding(13)
                    .lumenPanel(radius: 15)
            }
        }
    }

    private var documentation: some View {
        VStack(alignment: .leading, spacing: 8) {
            sourceLink("CelesTrak catalog", address: "https://celestrak.org/NORAD/elements/")
            sourceLink("Understanding orbital elements", address: "https://celestrak.org/NORAD/documentation/gp-data-formats.php")
            ShareLink(item: report()) {
                trailingLink("Share catalog diagnostics", icon: "square.and.arrow.up")
            }
            .buttonStyle(LumenPress())
        }
    }

    private func groupCard(_ report: ApogeeFeedReport) -> some View {
        let quality = report.quality(at: .now)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                LumenTileIcon(icon: report.symbol, color: LumenColor.cyan, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.name).font(LumenType.label()).foregroundStyle(LumenColor.primary)
                    Text("\(report.provider) · \(report.recordCount) objects")
                        .font(LumenType.mono(10))
                        .foregroundStyle(LumenColor.secondary)
                }
                Spacer(minLength: 0)
                LumenPill(title: quality == .current ? "Recent" : "Archive", color: quality == .current ? LumenColor.mint : LumenColor.amber)
            }
            if let retrieval = report.retrieval {
                line("Retrieved", VesperFormat.timestamp(retrieval))
            }
            if let lastEpoch = report.lastEpoch {
                line("Newest elements", VesperFormat.timestamp(lastEpoch))
            }
            if let firstEpoch = report.firstEpoch, firstEpoch != report.lastEpoch {
                line("Oldest elements", VesperFormat.timestamp(firstEpoch))
            }
        }
        .padding(12)
        .lumenPanel(radius: 15)
    }

    private func line(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(LumenType.body(12)).foregroundStyle(LumenColor.secondary)
            Spacer(minLength: 5)
            Text(value).font(LumenType.mono(10)).foregroundStyle(LumenColor.primary).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func sourceLink(_ title: String, address: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) { trailingLink(title, icon: "arrow.up.right") }
                .buttonStyle(LumenPress())
        }
    }

    private func trailingLink(_ title: String, icon: String) -> some View {
        HStack {
            Text(title).font(LumenType.label(13))
            Spacer()
            Image(systemName: icon).font(.system(size: 13))
        }
        .foregroundStyle(LumenColor.cyan)
        .padding(.horizontal, 13)
        .frame(minHeight: 44)
        .lumenPanel(radius: 13)
    }

    private func report() -> String {
        (["Orbital Lab catalog diagnostics", catalog.status.title, catalog.quality.title]
            + catalog.feedReports.map { $0.exportedLine(at: .now) })
            .joined(separator: "\n")
    }

    private func refresh() {
        Task { await catalog.refresh() }
    }
}
