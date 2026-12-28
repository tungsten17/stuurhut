import LocalAuthentication
import SwiftUI

@MainActor @Observable
final class AppLock {
    private static let key = "faceIDLock"
    private(set) var isEnabled = UserDefaults.standard.bool(forKey: AppLock.key)
    private(set) var isLocked = UserDefaults.standard.bool(forKey: AppLock.key)
    private var isAsking = false

    func lockIfEnabled() { if isEnabled { isLocked = true } }
    #if DEBUG
    func lockForTest() { isLocked = true }
    #endif

    func unlock() async {
        guard isLocked, !isAsking else { return }
        if await authenticate("Ontgrendel Stuurhut") { isLocked = false }
    }

    func setEnabled(_ on: Bool) async {
        guard await authenticate(on ? "Zet de vergrendeling aan" : "Zet de vergrendeling uit") else { return }
        isEnabled = on
        UserDefaults.standard.set(on, forKey: Self.key)
    }

    private func authenticate(_ reason: String) async -> Bool {
        isAsking = true
        defer { isAsking = false }
        let context = LAContext()
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

struct LockView: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Stuurhut is vergrendeld").font(.title3.weight(.semibold))
            Button("Ontgrendel") { Task { await lock.unlock() } }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .task(id: phase) { if phase == .active { await lock.unlock() } }
    }
}

extension View {
    /// Schermen die over de app heen liggen, moeten zelf ook op slot.
    func lockable() -> some View { modifier(Lockable()) }
}

private struct Lockable: ViewModifier {
    @Environment(AppLock.self) private var lock
    func body(content: Content) -> some View {
        content.overlay { if lock.isLocked { LockView().ignoresSafeArea() } }
    }
}
