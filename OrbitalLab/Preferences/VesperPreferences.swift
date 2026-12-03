import StoreKit
import SwiftUI

struct VesperPreferences: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    let showIntroduction: () -> Void
    @State private var showObserver = false
    @State private var showModel = false
    @State private var showPrivacy = false
    @State private var showDiagnostics = false
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                LumenPageTitle(title: "Settings", subtitle: "Configure your globe, observer, and data feed.")
                displaySection
                observerSection
                catalogSection
                helpSection
                footer
            }
            .padding(.horizontal, 17)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .lumenPage()
        .sheet(isPresented: $showObserver) {
            VesperObserverEditor(observer: workspace.observer, onSave: workspace.setObserver).lumenSheet()
        }
        .sheet(isPresented: $showModel) {
            VesperHelpSheet(topic: .model).lumenSheet()
        }
        .sheet(isPresented: $showDiagnostics) {
            ApogeeCatalogDiagnostics(catalog: catalog).lumenSheet()
        }
        .sheet(isPresented: $showPrivacy) {
            VesperHelpSheet(topic: .privacy, privacyURL: policyURL()).lumenSheet()
        }
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenSectionHeading(title: "Display")
            VesperDisplayGroup(workspace: workspace, showsUnits: true)
        }
    }

    private var observerSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenSectionHeading(title: "Ground observer")
            VesperSettingButton(
                icon: "location", title: workspace.observer.name,
                subtitle: workspace.observer.coordinates, onTap: editObserver
            )
            .lumenPanel(radius: 15)
        }
    }

    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenSectionHeading(title: "Catalog feed")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    LumenPill(title: catalog.status.title, color: statusColor(), icon: "dot.radiowaves.left.and.right")
                    Spacer()
                    Text("\(VesperFormat.number(Double(catalog.objects.count))) objects")
                        .font(LumenType.mono(10))
                        .foregroundStyle(LumenColor.secondary)
                }
                Text(catalog.status.detail)
                    .font(LumenType.body(13))
                    .foregroundStyle(LumenColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let date = catalog.updatedAt {
                    Text("Catalog updated \(VesperFormat.timestamp(date))")
                        .font(LumenType.mono(10))
                        .foregroundStyle(LumenColor.muted)
                }
                if let lastCheck = catalog.lastCheckAt {
                    Text("Last checked \(VesperFormat.timestamp(lastCheck))")
                        .font(LumenType.mono(10))
                        .foregroundStyle(LumenColor.muted)
                }
                LumenButton(
                    title: catalog.isRefreshing ? "Checking catalog…" : "Check for updates",
                    icon: "arrow.clockwise", primary: false, action: check
                )
                .disabled(catalog.isRefreshing)
                LumenButton(title: "Feed details", icon: "list.bullet", primary: false, action: diagnostics)
            }
            .padding(13)
            .lumenPanel(radius: 15)
        }
    }

    private var helpSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            LumenSectionHeading(title: "Orbital Lab")
            VStack(spacing: 0) {
                VesperSettingButton(icon: "star", title: "Rate App", onTap: rate)
                LumenDivider().padding(.leading, 57)
                VesperSettingButton(icon: "sparkle.magnifyingglass", title: "Show introduction", onTap: showIntroduction)
                LumenDivider().padding(.leading, 57)
                VesperSettingButton(icon: "book.closed", title: "Model and data sources", onTap: model)
                LumenDivider().padding(.leading, 57)
                VesperSettingButton(icon: "hand.raised", title: "Privacy", onTap: privacy)
            }
            .lumenPanel(radius: 15)
        }
    }

    private var footer: some View {
        Text("Orbital Lab \(version())")
            .font(LumenType.mono(11))
            .foregroundStyle(LumenColor.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
    }

    private func policyURL() -> URL? {
        guard catalog.status == .live || catalog.status == .hosted else { return nil }
        return catalog.privacyURL
    }

    private func statusColor() -> Color { catalog.status.isOnline ? LumenColor.mint : LumenColor.cyan }
    private func version() -> String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    private func check() { Task { await catalog.refresh() } }
    private func rate() { requestReview() }
    private func editObserver() { showObserver = true }
    private func model() { showModel = true }
    private func privacy() { showPrivacy = true }
    private func diagnostics() { showDiagnostics = true }
}

struct VesperDisplayGroup: View {
    let workspace: VesperWorkspace
    var showsUnits = false

    var body: some View {
        VStack(spacing: 0) {
            toggle("Coordinate grid", icon: "grid", key: \.grid)
            LumenDivider().padding(.leading, 56)
            toggle("Object labels", icon: "tag", key: \.labels)
            LumenDivider().padding(.leading, 56)
            toggle("Atmospheric glow", icon: "circle.dotted", key: \.atmosphere)
            LumenDivider().padding(.leading, 56)
            toggle("Auto-rotate globe", icon: "arrow.clockwise", key: \.rotation)
            if showsUnits {
                LumenDivider().padding(.leading, 56)
                units
            }
        }
        .lumenPanel(radius: 15)
    }

    private var units: some View {
        HStack(spacing: 10) {
            LumenTileIcon(icon: "ruler", size: 33)
            Text("Units").font(LumenType.label(14)).foregroundStyle(LumenColor.primary)
            Spacer()
            Picker("Units", selection: bind(\.units)) {
                ForEach(VesperUnits.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.menu)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 51)
    }

    private func bind<Value>(_ key: WritableKeyPath<VesperDisplay, Value>) -> Binding<Value> {
        Binding(get: { workspace.displayBinding(key) }, set: { workspace.setDisplay(key, to: $0) })
    }

    private func toggle(_ title: String, icon: String, key: WritableKeyPath<VesperDisplay, Bool>) -> some View {
        Toggle(isOn: bind(key)) {
            HStack(spacing: 10) {
                LumenTileIcon(icon: icon, size: 33)
                Text(title).font(LumenType.label(14)).foregroundStyle(LumenColor.primary)
            }
        }
        .tint(LumenColor.cyan.opacity(0.73))
        .padding(.horizontal, 12)
        .frame(minHeight: 51)
    }
}

struct VesperSettingButton: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                LumenTileIcon(icon: icon, size: 33)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(LumenType.label(14)).foregroundStyle(LumenColor.primary)
                    if let subtitle {
                        Text(subtitle).font(LumenType.mono(10)).foregroundStyle(LumenColor.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LumenColor.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 53)
            .contentShape(Rectangle())
        }
        .buttonStyle(LumenPress())
    }
}

enum VesperHelpTopic {
    case model
    case privacy

    var title: String {
        switch self {
        case .model: "Model and data sources"
        case .privacy: "Privacy"
        }
    }

    var blocks: [(String, String)] {
        switch self {
        case .model:
            [
                ("Orbital elements", "The catalog includes public general perturbations data from CelesTrak. Each object has an epoch that tells you when its elements describe the orbit."),
                ("Propagation", "Orbital Lab uses a two-body Kepler model for exploratory calculations. Atmospheric drag, Earth’s uneven gravity field and spacecraft maneuvers can shift an orbit away from the predicted path."),
                ("Passes and encounters", "A pass begins when an object crosses your chosen elevation mask. Encounter distances and collision experiments are simulated estimates. Use current specialized tracking data for operational decisions."),
                ("Earth imagery", "Land geometry uses public domain Natural Earth data. The textured globe is assembled from that coastline dataset.")
            ]
        case .privacy:
            [
                ("Local workspace", "Your observer, virtual spacecraft, favorites, and scenarios are stored on this iPhone. The app needs no account and does not request access to your location."),
                ("Data connections", "The app contacts its catalog host and CelesTrak for public orbital elements. The coordinates and scenarios you enter are not included in these requests."),
                ("Sharing", "When you share a report, iOS gives you control of where it goes.")
            ]
        }
    }
}

struct VesperHelpSheet: View {
    let topic: VesperHelpTopic
    var privacyURL: URL? = nil

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: topic.title)
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(topic.blocks, id: \.0, content: block)
                    if topic == .model {
                        citation("CelesTrak", systemImage: "satellite", address: "https://celestrak.org/")
                        citation("Natural Earth", systemImage: "globe.americas", address: "https://www.naturalearthdata.com/")
                    }
                    if let privacyURL, topic == .privacy {
                        citation("Privacy policy online", systemImage: "hand.raised", address: privacyURL.absoluteString)
                    }
                }
                .padding(17)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func block(_ section: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(section.0).font(LumenType.heading(17)).foregroundStyle(LumenColor.primary)
            Text(section.1).font(LumenType.body(14)).foregroundStyle(LumenColor.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .lumenPanel(radius: 14)
    }

    @ViewBuilder
    private func citation(_ title: String, systemImage: String, address: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                HStack {
                    Label(title, systemImage: systemImage)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
                .font(LumenType.label(14))
                .foregroundStyle(LumenColor.cyan)
                .padding(14)
                .lumenPanel(radius: 14)
            }
        }
    }
}
