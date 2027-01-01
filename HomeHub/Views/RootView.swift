import SwiftUI

struct RootView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(EmbeddedTailscale.self) private var tailscale
    @Environment(Connector.self) private var connector
    @Environment(AppLock.self) private var lock
    @Environment(HomeStatus.self) private var status
    @Environment(SettingsBackup.self) private var backup
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.scenePhase) private var phase
    @State private var dashboard = DashboardModel()
    @State private var hasKeyboard = false
    private var theme: Theme { Theme.shared }

    var body: some View {
        @Bindable var store = store
        @Bindable var router = router
        let isWide = size == .regular, showsBar = !isWide && !hasKeyboard && !router.hidesBar
        HStack(spacing: 0) {
            if isWide && !router.hidesBar { SideMenu(dashboard: dashboard, isPermanent: true).frame(width: 272) }
            PageHost(tab: router.tab, restarts: router.restarts, bottom: showsBar ? 66 : 0) { page($0, isWide) }
                .ignoresSafeArea()
                .overlay(alignment: .bottom) { if showsBar { FloatingBar(dashboard: dashboard).padding(.bottom, -8) } }
        }
        .background { Theme.page.ignoresSafeArea() }
        .overlay { if !isWide { MenuDrawer(dashboard: dashboard) } }
        .preferredColorScheme((router.tab == .dashboard ? dashboard.isDark.map { $0 ? .dark : .light } : nil) ?? theme.mode.scheme)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in hasKeyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in hasKeyboard = false }
        .alert(item: $store.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .onChange(of: router.tab, initial: true) { _, t in PageUse.shared.count(t) }
        .sheet(item: $router.sheet) { _ in NavigationStack { MenuEditor() }.lockable() }
        .sheet(item: $router.extra) { ExtraSheet(extra: $0).lockable() }
        .fullScreenCover(isPresented: $router.showsDoorbell) { NavigationStack { DoorbellView() }.lockable() }
        .task {
            await store.loadSystem()
            await store.loadContainers()
            await store.loadContainerExtras()
        }
        .task { await poll(every: 60) { await store.loadUnread() } }
        .task { await poll(every: 120) { await store.loadExtra() } }
        .task(id: services.homeAssistantURL) { await poll(every: 60) { await status.loadHome(services) } }
    }

    /// Elke pagina krijgt zelf mee wat hij nodig heeft, want hij staat los van dit scherm in het geheugen.
    private func page(_ tab: AppTab, _ isWide: Bool) -> AnyView {
        AnyView(
            Group {
                switch tab {
                case .start: StartView()
                case .docker: DockerView()
                case .media: MediaView()
                case .documents: NavigationStack { DocumentsView() }
                case .home: HomeAssistantView()
                case .dashboard: DashboardView(model: dashboard)
                case .parcels: ParcelsView()
                case .cameras: NavigationStack { CamerasView() }
                case .shop: ShopView()
                case .messages: MessagesView()
                case .manage: MoreView()
                case .samen: SamenTab()
                case .games: GamesView()
                case .drone: NavigationStack { DroneView() }
                }
            }
            .environment(store).environment(services).environment(router).environment(tailscale).environment(connector).environment(lock).environment(status).environment(backup)
            .environment(\.scenePhase, phase).environment(\.hasSidebar, isWide)
            .tint(Theme.tint).toggleStyle(SwitchToggleStyle(tint: Theme.accent))
        )
    }
}

/// Herhaalt iets zolang het scherm open is.
@MainActor
func poll(every seconds: Double, _ work: @MainActor () async -> Void) async {
    while !Task.isCancelled {
        await work()
        try? await Task.sleep(for: .seconds(seconds))
    }
}

struct ConnectionBanner: View {
    @Environment(ServerStore.self) private var store
    @Environment(Connector.self) private var connector
    var body: some View {
        if let message = store.connectionError {
            VStack(alignment: .leading, spacing: 10) {
                Label(message, systemImage: "wifi.exclamationmark").font(.subheadline)
                if let date = store.rememberedAt { Text("Je ziet de laatst bekende gegevens van \(Format.day(date).lowercased()) \(date.clock).").font(.subheadline) }
                Button("Opnieuw verbinden") { Task { await connector.reconnect() } }.font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// Lopende actie of status, altijd met tekst en niet alleen met kleur.
struct StateBadge: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct UsageBar: View {
    let fraction: Double
    var color: Color { fraction > 0.92 ? .red : fraction > 0.8 ? .orange : Theme.barBlue }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(color).frame(width: max(geo.size.width * min(max(fraction, 0), 1), 4))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Gebruik")
        .accessibilityValue(Format.percent(fraction * 100))
    }
}
