import SwiftUI

struct StorageView: View {
    @Environment(ServerStore.self) private var store
    @State private var confirmStop = false
    @State private var confirmParity = false

    var body: some View {
        NavigationStack {
            List {
                if let error = store.arrayError { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                if let array = store.array { content(array) }
            }
            .overlay { if store.array == nil && store.arrayError == nil { ProgressView() } }
            .navigationTitle("Opslag")
            .refreshable { await store.loadArray(); await store.loadShares() }
            .task { await poll(every: 10) { await store.loadArray() } }
            .task { await store.loadShares() }
            .confirmationDialog("Array stoppen?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop array", role: .destructive) { Task { await store.runArray(Q.stopArray) } }
            } message: { Text("Alle containers, VM's en gedeelde mappen gaan offline.") }
            .confirmationDialog("Pariteitscontrole starten?", isPresented: $confirmParity, titleVisibility: .visible) {
                Button("Alleen controleren") { Task { await store.runArray(Q.startParity, ["correct": .bool(false)]) } }
                Button("Controleren en fouten herstellen") { Task { await store.runArray(Q.startParity, ["correct": .bool(true)]) } }
            } message: { Text("Dit kan uren duren en maakt de schijven trager.") }
        }
    }

    @ViewBuilder private func content(_ array: StorageArray) -> some View {
        let busy = store.busy.contains("array")
        Section("Array") {
            HStack {
                StateBadge(text: array.stateLabel, color: array.isStarted ? .green : .gray)
                Spacer()
                if busy { ProgressView() }
            }
            if array.isStarted {
                Button("Stop array", role: .destructive) { confirmStop = true }.disabled(busy)
            } else {
                Button("Start array") { Task { await store.runArray(Q.startArray) } }.disabled(busy)
            }
        }
        if array.hasParity {
            Section("Pariteit") {
                let p = array.parityCheckStatus
                if p.running == true || p.paused == true {
                    LabeledContent(p.paused == true ? "Gepauzeerd" : "Controle loopt", value: "\(p.progress ?? 0)%")
                    UsageBarPlain(fraction: Double(p.progress ?? 0) / 100)
                    if p.paused == true { Button("Hervat") { Task { await store.runArray(Q.resumeParity) } } }
                    else { Button("Pauzeer") { Task { await store.runArray(Q.pauseParity) } } }
                    Button("Stop controle", role: .destructive) { Task { await store.runArray(Q.cancelParity) } }
                } else {
                    if let errors = p.errors { LabeledContent("Fouten bij laatste controle", value: "\(errors)") }
                    Button("Start controle") { confirmParity = true }.disabled(busy || !array.isStarted)
                }
            }
        }
        disks("Pariteitsschijven", array.parities)
        disks("Dataschijven", array.disks)
        disks("Pools", array.caches)
        disks("Opstartschijf", array.boot.map { [$0] } ?? [])
        if !store.shares.isEmpty {
            Section("Gedeelde mappen") {
                ForEach(store.shares) { share in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(share.name ?? "Naamloos")
                        let text = [share.free.map { "\(Format.kilobytes($0.value)) vrij" }, share.comment].compactMap { $0 }.filter { !$0.isEmpty }
                        if !text.isEmpty { Text(text.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func disks(_ title: String, _ list: [Disk]) -> some View {
        let present = list.filter(\.isPresent)
        if !present.isEmpty {
            Section(title) {
                ForEach(present) { disk in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(disk.name ?? disk.device ?? "Schijf").font(.body.weight(.medium))
                            Spacer()
                            if let temp = disk.temp, temp > 0 { Text("\(temp)°").foregroundStyle(temp >= 60 ? .orange : .secondary).monospacedDigit() }
                            StateBadge(text: disk.isHealthy ? "Goed" : "Let op", color: disk.isHealthy ? .green : .red)
                        }
                        if let fraction = disk.fraction {
                            UsageBar(fraction: fraction)
                            Text("\(Format.kilobytes(disk.fsUsed?.value ?? 0)) van \(Format.kilobytes(disk.fsSize?.value ?? 0)) gebruikt")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if let size = disk.size?.value, size > 0 {
                            Text(Format.kilobytes(size)).font(.caption).foregroundStyle(.secondary)
                        }
                        if let errors = disk.numErrors?.value, errors > 0 {
                            Label("\(Int(errors)) leesfouten", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

/// Voortgang, zonder waarschuwingskleuren.
struct UsageBarPlain: View {
    let fraction: Double
    var body: some View { ProgressView(value: min(max(fraction, 0), 1)) }
}
