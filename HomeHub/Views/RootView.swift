import SwiftUI

struct RootView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @State private var dashboard = DashboardModel()
    @State private var hasDashboard = false
    @State private var hasKeyboard = false
    private var shown: AppTab { router.tab == .dashboard ? router.behind : router.tab }

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            ZStack {
                TabView(selection: Binding(get: { shown }, set: { router.tab = $0 })) {
                    StartView().part(.start, router)
                    DockerView().part(.docker, router)
                    MediaView().part(.media, router)
                    HomeAssistantView().part(.home, router)
                    MoreView().part(.manage, router)
                }
                .accessibilityHidden(router.tab == .dashboard)
                if hasDashboard {
                    DashboardView(model: dashboard).opacity(router.tab == .dashboard ? 1 : 0).allowsHitTesting(router.tab == .dashboard).accessibilityHidden(router.tab != .dashboard)
                }
            }
            if !hasKeyboard && !router.hidesBar { TabStrip(dashboard: dashboard) }
        }
        .preferredColorScheme(router.tab == .dashboard ? dashboard.isDark.map { $0 ? .dark : .light } : nil)
        .onChange(of: router.tab, initial: true) { _, tab in if tab == .dashboard { hasDashboard = true } }
        .onChange(of: router.restarts[.dashboard]) { dashboard.open() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in hasKeyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in hasKeyboard = false }
        .alert(item: $store.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .task {
            await store.loadSystem()
            await store.loadContainers()
            await store.loadContainerExtras()
        }
        .task { await poll(every: 60) { await store.loadUnread() } }
    }
}

private extension View {
    /// Een onderdeel van de app. De balk van iOS is verborgen, omdat die niet kan schuiven.
    func part(_ tab: AppTab, _ router: Router) -> some View {
        id(router.restarts[tab, default: 0]).toolbar(.hidden, for: .tabBar).tag(tab)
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
    var color: Color { fraction > 0.92 ? .red : fraction > 0.8 ? .orange : .accentColor }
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
