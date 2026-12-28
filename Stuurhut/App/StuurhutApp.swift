import SwiftUI

@main
struct StuurhutApp: App {
    @State private var store = ServerStore()
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack {
                #if DEBUG
                let screen = ProcessInfo.processInfo.environment["STUURHUT_SCREEN"] ?? ""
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
            .environment(lock)
            .tint(Color.accentColor)
            .onChange(of: phase) { _, new in
                switch new {
                case .background: lock.lockIfEnabled()
                case .active: Task { await store.reconnect() }
                default: break
                }
            }
        }
    }
}

/// Opent één scherm rechtstreeks. Alleen gebruikt door de schermtest in GitHub Actions.
private struct PreviewScreen: View {
    let name: String
    @Environment(ServerStore.self) private var store
    @Environment(AppLock.self) private var lock
    var body: some View {
        switch name {
        case "docker": DockerView().task { await store.loadContainerExtras() }
        case "container": NavigationStack { ContainerView(name: "gluetun") }.task { await store.loadContainerExtras() }
        case "log": NavigationStack { LogScreen(source: .container(name: "sonarr")) }.task { await store.loadContainers() }
        case "vms": VMsView()
        case "storage": StorageView()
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
