import SwiftUI

struct MoreView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(SettingsBackup.self) private var backup
    @State private var gui: GUITask?
    @State private var power: GUITask?

    var body: some View {
        NavigationStack {
            MainPage(tab: .manage, title: "Beheer", subtitle: store.config.name) { EmptyView() } content: {
                CardSection("App") {
                    NavigationLink { ThemeView() } label: { RowLabel("Kleuren en weergave", systemImage: "paintbrush") }
                    Button { router.sheet = .menu } label: { RowLabel("Menu aanpassen", systemImage: "menubar.rectangle") }
                    NavigationLink { HiddenPagesView() } label: { RowLabel("Pagina's verbergen", systemImage: "eye.slash", value: PageUse.shared.advice.isEmpty ? nil : PageUse.shared.advice.count == 1 ? "1 voorstel" : "\(PageUse.shared.advice.count) voorstellen") }
                    NavigationLink { BackupView() } label: { RowLabel("Reservekopie van de app", systemImage: "lock.doc", value: backup.isOn ? "Aan" : "Uit") }
                    NavigationLink { ServicesView() } label: { RowLabel("Gekoppelde apps", systemImage: "link") }
                    NavigationLink { LoginsView() } label: { RowLabel("Automatisch inloggen", systemImage: "key") }
                    if EmbeddedTailscale.isAvailable { NavigationLink { TailscaleView() } label: { RowLabel("Tailscale", systemImage: "lock.shield") } }
                    NavigationLink { SetupView(isFirstRun: false) } label: { RowLabel("Server en beveiliging", systemImage: "gearshape") }
                }
                CardSection("Unraid", footer: "Terminal en instellingen vragen je Unraid-wachtwoord. Stel automatisch inloggen in, dan vult de app het voor je in.") {
                    Button { router.tab = .shop } label: { RowLabel("Appwinkel", systemImage: "bag") }
                    NavigationLink { StorageView() } label: { RowLabel("Opslag", systemImage: "internaldrive") }
                    NavigationLink { DriveHealthView() } label: { RowLabel("Schijfgezondheid", systemImage: "stethoscope") }
                    NavigationLink { VMsView() } label: { RowLabel("Virtuele machines", systemImage: "display") }
                    NavigationLink { NotificationsView() } label: { RowLabel("Meldingen van Unraid", systemImage: "bell", value: (store.unread?.total).flatMap { $0 > 0 ? "\($0)" : nil }) }
                    NavigationLink { LogListView() } label: { RowLabel("Logboeken", systemImage: "doc.text") }
                    NavigationLink { SensorsView() } label: { RowLabel("Temperaturen", systemImage: "thermometer.medium") }
                    NavigationLink { UnraidPagesView() } label: { RowLabel("Alle Unraid-instellingen", systemImage: "gearshape.2") }
                    Button { gui = .terminal } label: { RowLabel("Terminal", systemImage: "terminal") }
                }
                CardSection("Hulpmiddelen") {
                    ForEach(Extra.server) { e in ExtraRow(extra: e) }
                    if services.isConfigured(.homeAssistant) { Button { router.showsDoorbell = true } label: { RowLabel("Deurbel", systemImage: "bell.and.waves.left.and.right") } }
                    NavigationLink { LabelsView() } label: { RowLabel("Label printen", systemImage: "printer") }
                    NavigationLink { CleanupView() } label: { RowLabel("Media opruimen", systemImage: "sparkles") }
                    NavigationLink { IndexersView() } label: { RowLabel("Zoekbronnen", systemImage: "magnifyingglass") }
                }
                CardSection("Server") {
                    Button { power = .reboot } label: { RowLabel("Herstart server", systemImage: "arrow.clockwise") }
                    Button(role: .destructive) { power = .shutdown } label: { RowLabel("Schakel server uit", systemImage: "power", isDestructive: true) }
                }
            }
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
                        Button("Archiveer") { act(Q.archiveNotification, ["id": .string(item.id)]) }.tint(Theme.accent)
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
        .pageTitle("Meldingen van Unraid")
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
        n.importance == "ALERT" ? .red : n.importance == "WARNING" ? .orange : Theme.barBlue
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
        .pageTitle("Temperaturen")
        .task { await poll(every: 10) { await store.loadTemperatures() } }
    }
}
