import SwiftUI

struct MoreView: View {
    @Environment(ServerStore.self) private var store
    @State private var gui: GUITask?
    @State private var power: GUITask?

    var body: some View {
        NavigationStack {
            List {
                Section("Unraid") {
                    NavigationLink { StorageView() } label: { Label("Opslag", systemImage: "internaldrive") }
                    NavigationLink { DriveHealthView() } label: { Label("Schijfgezondheid", systemImage: "stethoscope") }
                    NavigationLink { VMsView() } label: { Label("Virtuele machines", systemImage: "display") }
                    NavigationLink { NotificationsView() } label: {
                        Label("Meldingen", systemImage: "bell").badge(store.unread?.total ?? 0)
                    }
                    NavigationLink { LogListView() } label: { Label("Logboeken", systemImage: "doc.text") }
                    NavigationLink { SensorsView() } label: { Label("Temperaturen", systemImage: "thermometer.medium") }
                }
                Section {
                    NavigationLink { UnraidPagesView() } label: { Label("Alle Unraid-instellingen", systemImage: "gearshape.2") }
                    Button { gui = .terminal } label: { Label("Terminal", systemImage: "terminal") }
                } footer: {
                    Text("Deze onderdelen vragen je Unraid-wachtwoord. Stel automatisch inloggen in, dan vult de app het voor je in.")
                }
                Section("Documenten") {
                    NavigationLink { DocumentsView() } label: { Label("Paperless", systemImage: "doc.on.doc") }
                    NavigationLink { LabelsView() } label: { Label("Label printen", systemImage: "printer") }
                }
                Section("Downloads") {
                    NavigationLink { IndexersView() } label: { Label("Zoekbronnen", systemImage: "magnifyingglass") }
                }
                Section("Server") {
                    Button { power = .reboot } label: { Label("Herstart server", systemImage: "arrow.clockwise") }
                    Button(role: .destructive) { power = .shutdown } label: { Label("Schakel server uit", systemImage: "power") }.tint(.red)
                }
                Section {
                    NavigationLink { ServicesView() } label: { Label("Gekoppelde apps", systemImage: "link") }
                    NavigationLink { LoginsView() } label: { Label("Automatisch inloggen", systemImage: "key") }
                    if EmbeddedTailscale.isAvailable { NavigationLink { TailscaleView() } label: { Label("Tailscale", systemImage: "lock.shield") } }
                    NavigationLink { SetupView(isFirstRun: false) } label: { Label("Instellingen", systemImage: "gearshape") }
                }
            }
            .navigationTitle("Beheer")
            .navigationDestination(item: $gui) { GUIScreen(task: $0) }
            .confirmationDialog(power == .reboot ? "Server herstarten?" : "Server uitschakelen?",
                                isPresented: Binding(get: { power != nil }, set: { if !$0 { power = nil } }),
                                titleVisibility: .visible, presenting: power) { task in
                Button(task == .reboot ? "Herstart" : "Schakel uit", role: .destructive) {
                    // Eerst de vraag laten sluiten, dan pas het volgende scherm openen.
                    Task { try? await Task.sleep(for: .milliseconds(400)); gui = task }
                }
            } message: { task in
                Text(task == .reboot ? "Alle containers en VM's gaan tijdelijk offline."
                     : "Alles gaat offline. Aanzetten kan niet met deze app, dus daarvoor moet je bij de server zijn.")
            }
        }
    }
}

struct NotificationsView: View {
    @Environment(ServerStore.self) private var store
    @State private var showArchive = false
    @State private var items: [ServerNotification] = []
    @State private var error: String?
    @State private var isLoading = true
    @State private var confirmArchiveAll = false

    var body: some View {
        List {
            Section {
                Picker("Soort", selection: $showArchive) {
                    Text("Nieuw").tag(false)
                    Text("Archief").tag(true)
                }
                .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle") }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: icon(item)).foregroundStyle(color(item))
                        Text(item.subject.isEmpty ? item.title : item.subject).font(.body.weight(.medium))
                    }
                    if !item.description.isEmpty { Text(item.description).font(.subheadline).foregroundStyle(.secondary) }
                    if let time = item.formattedTimestamp ?? item.timestamp { Text(time).font(.caption).foregroundStyle(.secondary) }
                }
                .swipeActions {
                    if showArchive {
                        Button("Verwijder", role: .destructive) {
                            act(Q.deleteNotification, ["id": .string(item.id), "type": .string("ARCHIVE")])
                        }
                    } else {
                        Button("Archiveer") { act(Q.archiveNotification, ["id": .string(item.id)]) }.tint(.accentColor)
                    }
                }
            }
        }
        .overlay {
            if isLoading && items.isEmpty { ProgressView() }
            else if items.isEmpty && error == nil {
                ContentUnavailableView(showArchive ? "Archief is leeg" : "Geen nieuwe meldingen", systemImage: "bell")
            }
        }
        .navigationTitle("Meldingen")
        .toolbar {
            if !showArchive && !items.isEmpty { Button("Archiveer alles") { confirmArchiveAll = true } }
        }
        .confirmationDialog("Alle meldingen archiveren?", isPresented: $confirmArchiveAll, titleVisibility: .visible) {
            Button("Archiveer alles") { act(Q.archiveAll, [:]) }
        }
        .refreshable { await load() }
        .task(id: showArchive) { items = []; await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let filter: [String: JSONValue] = ["type": .string(showArchive ? "ARCHIVE" : "UNREAD"), "offset": .number(0), "limit": .number(100)]
        do {
            let reply: NotificationsReply = try await store.fetch(Q.notifications, ["filter": .object(filter)])
            items = reply.notifications.list
            error = nil
        } catch let e as APIError { error = e.localizedDescription } catch {}
    }

    private func act(_ query: String, _ variables: [String: JSONValue]) {
        Task {
            do { let _: Ignored = try await store.fetch(query, variables) } catch { store.show("Meldingen", error) }
            await load()
            await store.loadUnread()
        }
    }

    private func icon(_ n: ServerNotification) -> String {
        n.importance == "ALERT" ? "exclamationmark.octagon.fill" : n.importance == "WARNING" ? "exclamationmark.triangle.fill" : "info.circle.fill"
    }
    private func color(_ n: ServerNotification) -> Color {
        n.importance == "ALERT" ? .red : n.importance == "WARNING" ? .orange : .accentColor
    }
}

struct SensorsView: View {
    @Environment(ServerStore.self) private var store
    var body: some View {
        List(store.sensors) { sensor in
            LabeledContent(sensor.name) {
                Text("\(Int(sensor.current.value.rounded())) \(sensor.current.unit == "FAHRENHEIT" ? "°F" : "°C")")
                    .foregroundStyle(sensor.current.status == "NORMAL" ? Color.secondary : Color.orange).monospacedDigit()
            }
        }
        .overlay { if store.sensors.isEmpty { ContentUnavailableView("Geen sensoren gevonden", systemImage: "thermometer.medium") } }
        .navigationTitle("Temperaturen")
        .task { await poll(every: 10) { await store.loadTemperatures() } }
    }
}
