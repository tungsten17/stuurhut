import SwiftUI

@main
struct StuurhutApp: App {
    @State private var store = ServerStore()
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack {
                if store.isConfigured {
                    RootView()
                } else {
                    NavigationStack { SetupView(isFirstRun: true) }
                }
                if lock.isLocked { LockView() }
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
