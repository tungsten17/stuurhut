import SwiftUI

struct VMsView: View {
    private struct Risky: Identifiable {
        let vm: VirtualMachine
        let action: VMAction
        let title, message, button: String
        var id: String { vm.id + title }
    }
    @Environment(ServerStore.self) private var store
    @State private var risky: Risky?

    var body: some View {
        NavigationStack {
            List {
                if let error = store.vmsError { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                ForEach(store.vms) { vm in
                    Section { rows(vm) }.disabled(store.busy.contains(vm.id))
                }
            }
            .overlay {
                if store.vms.isEmpty && store.vmsError == nil {
                    ContentUnavailableView("Geen virtuele machines", systemImage: "display")
                }
            }
            .navigationTitle("VM's")
            .refreshable { await store.loadVMs() }
            .task { await poll(every: 8) { await store.loadVMs() } }
            .confirmationDialog(risky?.title ?? "", isPresented: Binding(get: { risky != nil }, set: { if !$0 { risky = nil } }),
                                titleVisibility: .visible, presenting: risky) { r in
                Button(r.button, role: .destructive) { Task { await store.perform(r.action, on: r.vm) } }
            } message: { Text($0.message) }
        }
    }

    @ViewBuilder private func rows(_ vm: VirtualMachine) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.title).font(.headline)
                StateBadge(text: vm.stateLabel, color: vm.isRunning ? .green : vm.isPaused ? .orange : .gray)
            }
            Spacer()
            if store.busy.contains(vm.id) { ProgressView() }
        }
        if vm.isRunning {
            Button {
                risky = Risky(vm: vm, action: .reboot, title: "\(vm.title) herstarten?", message: "De VM is even niet bereikbaar.", button: "Herstart")
            } label: { Label("Herstart", systemImage: "arrow.clockwise") }
            Button { Task { await store.perform(.pause, on: vm) } } label: { Label("Pauzeer", systemImage: "pause") }
            Button(role: .destructive) {
                risky = Risky(vm: vm, action: .stop, title: "\(vm.title) afsluiten?", message: "De VM krijgt het verzoek om netjes af te sluiten.", button: "Sluit af")
            } label: { Label("Sluit af", systemImage: "stop.fill") }.tint(.red)
            Menu {
                Button("Forceer uitschakelen", role: .destructive) {
                    risky = Risky(vm: vm, action: .forceStop, title: "\(vm.title) geforceerd uitschakelen?",
                                  message: "Dit is als de stekker eruit trekken. Niet-opgeslagen gegevens gaan verloren.", button: "Schakel uit")
                }
                Button("Harde reset", role: .destructive) {
                    risky = Risky(vm: vm, action: .reset, title: "\(vm.title) hard resetten?",
                                  message: "De VM start direct opnieuw, zonder netjes af te sluiten. Niet-opgeslagen gegevens gaan verloren.", button: "Reset")
                }
            } label: { Label("Als de VM vastzit", systemImage: "exclamationmark.triangle") }
        } else if vm.isPaused {
            Button { Task { await store.perform(.resume, on: vm) } } label: { Label("Hervat", systemImage: "play.fill") }
        } else {
            Button { Task { await store.perform(.start, on: vm) } } label: { Label("Start", systemImage: "play.fill") }
        }
    }
}
