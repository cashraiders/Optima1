import SwiftUI

struct ContentView: View {
    @AppStorage("Vesper.OnboardingComplete") private var hasOnboarded = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var workspace = VesperWorkspace()
    @State private var catalog = ApogeeCatalog()
    @State private var isStarting = true
    @State private var showIntroduction = false

    var body: some View {
        Group {
            if isStarting {
                VesperSplash()
                    .transition(.opacity)
            } else if !hasOnboarded {
                VesperIntroduction(onFinish: completeIntroduction)
                    .transition(.opacity)
            } else {
                mainContent
                    .transition(.opacity)
            }
        }
        .lumenPage()
        .tint(LumenColor.cyan)
        .task { await start() }
        .onChange(of: scenePhase) { _, phase in updateConnection(phase) }
        .fullScreenCover(isPresented: $showIntroduction) {
            VesperIntroduction(onFinish: dismissIntroduction)
                .preferredColorScheme(.dark)
        }
        .alert("Orbital Lab", isPresented: noticeVisible) {
            Button("OK", role: .cancel, action: workspace.dismissBanner)
        } message: {
            Text(workspace.banner ?? "")
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            Group {
                switch workspace.tab {
                case .explore:
                    VesperExplorer(workspace: workspace, catalog: catalog)
                case .catalog:
                    VesperCatalogView(workspace: workspace, catalog: catalog)
                case .lab:
                    VesperLab(workspace: workspace, catalog: catalog)
                case .settings:
                    VesperPreferences(workspace: workspace, catalog: catalog, showIntroduction: presentIntroduction)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VesperTabBar(selected: workspace.tab, onSelect: selectTab)
        }
    }

    private var noticeVisible: Binding<Bool> {
        Binding(get: { workspace.banner != nil }, set: { if !$0 { workspace.dismissBanner() } })
    }

    private func start() async {
        if scenePhase == .active { catalog.start() }
        do {
            try await Task.sleep(for: .milliseconds(reduceMotion ? 350 : 1050))
        } catch {
            return
        }
        withAnimation(.easeOut(duration: 0.3)) { isStarting = false }
    }

    private func updateConnection(_ phase: ScenePhase) {
        switch phase {
        case .active: catalog.start()
        case .background: catalog.stop()
        default: break
        }
    }

    private func completeIntroduction() {
        withAnimation(.easeInOut(duration: 0.25)) { hasOnboarded = true }
    }

    private func presentIntroduction() { showIntroduction = true }
    private func dismissIntroduction() { showIntroduction = false }
    private func selectTab(_ tab: VesperTab) { workspace.tab = tab }
}

struct VesperTabBar: View {
    let selected: VesperTab
    let onSelect: (VesperTab) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(VesperTab.allCases) { tab in
                button(for: tab)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .background {
            LumenColor.background
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { LumenDivider() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab bar")
    }

    private func button(for tab: VesperTab) -> some View {
        let active = selected == tab
        return Button {
            onSelect(tab)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 18, weight: active ? .semibold : .regular))
                    .frame(width: 49, height: 28)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 9).fill(LumenColor.cyan.opacity(0.12))
                        }
                    }
                Text(tab.rawValue)
                    .font(LumenType.label(11))
            }
            .foregroundStyle(active ? LumenColor.cyan : LumenColor.secondary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(LumenPress())
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
