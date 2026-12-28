import Network
import SwiftUI

@main
struct HomeHubApp: App {
    @State private var store: ServerStore
    @State private var services: ServicesStore
    @State private var tailscale: EmbeddedTailscale
    @State private var connector: Connector
    @State private var router = Router()
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var phase

    init() {
        let store = ServerStore(), services = ServicesStore(), tailscale = EmbeddedTailscale()
        _store = State(initialValue: store)
        _services = State(initialValue: services)
        _tailscale = State(initialValue: tailscale)
        _connector = State(initialValue: Connector(store: store, services: services, tailscale: tailscale))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                #if DEBUG
                let screen = ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] ?? ""
                #else
                let screen = ""
                #endif
                if !screen.isEmpty {
                    PreviewScreen(name: screen)
                } else if store.isConfigured {
                    RootView()
                } else {
                    NavigationStack { SetupView(isFirstRun: true) }
                }
                if lock.isLocked && screen != "locked" { LockView() }
            }
            .environment(store)
            .environment(services)
            .environment(router)
            .environment(tailscale)
            .environment(connector)
            .environment(lock)
            .tint(Color.accentColor)
            .onChange(of: phase) { _, new in
                switch new {
                case .background: lock.lockIfEnabled()
                case .active: Task { await connector.reconnect() }
                default: break
                }
            }
            .task { await followNetwork() }
            .onChange(of: store.connectionError) { _, error in if error != nil { Task { await connector.recover() } } }
        }
    }

    /// Kom je thuis of ga je weg, dan zoekt de app direct het juiste adres.
    private func followNetwork() async {
        let changes = AsyncStream<Void> { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in if path.status == .satisfied { continuation.yield() } }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "netwerk"))
        }
        for await _ in changes {
            // Wifi en VPN hebben even nodig om op te starten.
            try? await Task.sleep(for: .milliseconds(800))
            await connector.reconnect()
        }
    }
}

/// Opent één scherm rechtstreeks. Alleen gebruikt door de schermtest in GitHub Actions.
private struct PreviewScreen: View {
    let name: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(EmbeddedTailscale.self) private var tailscale
    @Environment(AppLock.self) private var lock
    var body: some View {
        switch name {
        case "media": MediaView()
        case "mediadetail": NavigationStack { MediaDetailView(id: 438631, isTV: true, title: "Dark") }.task { await store.loadContainers() }
        case "downloads": MediaView().onAppear { router.mediaSection = .downloads }
        case "requests": MediaView().onAppear { router.mediaSection = .requests }
        case "ha": HomeAssistantView().task { await services.resolveHomeAssistant() }
        case "haauto": NavigationStack { HAEntitiesView(kind: .automations) }.task { await services.resolveHomeAssistant() }
        case "haentries": NavigationStack { HAIntegrationsView() }.task { await services.resolveHomeAssistant() }
        case "haweb": HAWebProbe()
        case "tailscale": NavigationStack { TailscaleView() }.task { await tailscale.setEnabled(true) }
        case "documents": NavigationStack { DocumentsView() }.task { await store.loadContainers() }
        case "pages": NavigationStack { UnraidPagesView() }
        case "service": NavigationStack { ServiceSetupView(service: .seerr) }
        case "docker": DockerView().task { await store.loadContainerExtras() }
        case "container": NavigationStack { ContainerView(name: "gluetun") }.task { await store.loadContainerExtras() }
        case "log": NavigationStack { LogScreen(source: .container(name: "sonarr")) }.task { await store.loadContainers() }
        case "vms": NavigationStack { VMsView() }
        case "storage": NavigationStack { StorageView() }
        case "more": MoreView()
        case "notifications": NavigationStack { NotificationsView() }
        case "settings": NavigationStack { SetupView(isFirstRun: false) }
        case "setup": NavigationStack { SetupView(isFirstRun: true) }
        case "terminal": GUIScreen(task: .terminal)
        #if DEBUG
        case "locked": GUIScreen(task: .terminal).onAppear { lock.lockForTest() }
        #endif
        case "reboot": GUIScreen(task: .reboot)
        case "web": WebScreen(target: WebTarget(title: "sonarr", url: store.config.urls[0]))
        default: RootView()
        }
    }
}

private struct HAWebProbe: View {
    @Environment(ServicesStore.self) private var services
    var body: some View {
        Group { if services.homeAssistantURL != nil { HAWebScreen(page: HAPage(title: "Instellingen", icon: "gearshape", path: "/config/dashboard")) } }
            .task { await services.resolveHomeAssistant() }
    }
}
