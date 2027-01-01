import SwiftUI

struct HAPage: Identifiable, Hashable {
    let title, icon, path: String
    var id: String { path }

    static let all: [HAPage] = [
        HAPage(title: "Alle instellingen", icon: "gearshape", path: "/config/dashboard"),
        HAPage(title: "Apparaten", icon: "lightbulb", path: "/config/devices/dashboard"),
        HAPage(title: "Entiteiten", icon: "list.bullet.rectangle", path: "/config/entities"),
        HAPage(title: "Integratie toevoegen", icon: "puzzlepiece.extension", path: "/config/integrations/dashboard"),
        HAPage(title: "Automatisering maken", icon: "wand.and.stars", path: "/config/automation/dashboard"),
        HAPage(title: "Helpers", icon: "slider.horizontal.below.rectangle", path: "/config/helpers"),
        HAPage(title: "Ruimtes en zones", icon: "square.split.bottomrightquarter", path: "/config/areas/dashboard"),
        HAPage(title: "Personen", icon: "person.2", path: "/config/person"),
        HAPage(title: "Spraakassistenten", icon: "waveform", path: "/config/voice-assistants/assistants"),
        HAPage(title: "Back-ups", icon: "externaldrive.badge.timemachine", path: "/config/backup"),
        HAPage(title: "Netwerk", icon: "network", path: "/config/network"),
        HAPage(title: "Opslag", icon: "internaldrive", path: "/config/storage"),
        HAPage(title: "Hardware", icon: "cpu", path: "/config/hardware"),
    ]
}

struct HomeAssistantView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @State private var config: HAConfig?
    @State private var states: [HAState] = []
    @State private var issues: [HAIssue] = []
    @State private var error: String?
    @State private var working: String?
    @State private var page: HAPage?
    @State private var confirmRestart = false

    private var updates: [HAState] { states.filter { $0.domain == "update" && $0.isOn } }

    var body: some View {
        NavigationStack {
            MainPage(tab: .home, title: "Home Assistant", subtitle: services.homeAssistantUnreachable ? "Niet bereikbaar" : config.map { "Verbonden, versie \($0.version)" } ?? "Verbinden…",
                     status: services.homeAssistantUnreachable ? Theme.warm : config == nil ? .gray : Theme.good) {
                HeaderButton("Open Home Assistant", "arrow.up.forward.app") { page = HAPage(title: "Home Assistant", icon: "house", path: "/lovelace") }
            } content: {
                if !services.isConfigured(.homeAssistant) {
                    ConnectPrompt(service: .homeAssistant, text: "Dan beheer je hier updates, automatiseringen, integraties en alle instellingen.").frame(minHeight: 360)
                } else { sections }
            }
            .refreshable { await services.resolveHomeAssistant(); await load() }
            .confirmationDialog("Home Assistant herstarten?", isPresented: $confirmRestart, titleVisibility: .visible) {
                Button("Herstart", role: .destructive) { restart() }
            } message: { Text("De app controleert eerst je configuratie. Automatiseringen werken even niet.") }
            .navigationDestination(item: $page) { HAWebScreen(page: $0) }
            .task(id: services.homeAssistantURL) { await poll(every: 15) { await load() } }
            .task { if services.homeAssistantURL == nil { await services.resolveHomeAssistant() } }
        }
    }

    @ViewBuilder private var sections: some View {
        if services.homeAssistantUnreachable {
            CardSection { Button { Task { await services.resolveHomeAssistant() } } label: { RowLabel("Opnieuw verbinden", systemImage: "arrow.clockwise") } }
        } else {
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
            CardSection {
                NavigationLink { HAUpdatesView() } label: { RowLabel("Updates", systemImage: "arrow.down.circle", value: updates.isEmpty ? nil : "\(updates.count)") }
                Button { page = HAPage(title: "Reparaties", icon: "wrench", path: "/config/repairs") } label: { RowLabel("Reparaties", systemImage: "wrench.and.screwdriver", value: issues.isEmpty ? nil : "\(issues.count)") }
            }
        }
        CardSection("Je huis") {
            ForEach(Extra.home.shown) { e in ExtraRow(extra: e, value: e == .broken ? { let n = HomePick.broken(states).count; return n > 0 ? "\(n)" : nil }() : nil) }
            if let holiday = states.first(where: { $0.id == "input_boolean.homehub_vakantie" }) {
                Toggle(isOn: Binding(get: { holiday.isOn }, set: { on in Task { do { try await services.homeAssistant?.service("input_boolean", on ? "turn_on" : "turn_off", entity: holiday.id); await load() } catch { store.show("Vakantiestand", error) } } })) { RowLabel("Vakantiestand", systemImage: "beach.umbrella").environment(\.isInCard, false) }
            }
        }
        if states.first(where: { $0.id == "input_boolean.homehub_vakantie" })?.isOn == true { Text("De vakantiestand staat aan: 's avonds gaan er af en toe lampen aan en uit, tot 23:25.").font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 6) }
        CardSection("Je dag") { ForEach(Extra.day.shown) { ExtraRow(extra: $0) } }
        CardSection("Eten") { ForEach(Extra.food.shown) { ExtraRow(extra: $0) } }
        CardSection("Samen") { ForEach(Extra.together.shown) { ExtraRow(extra: $0) } }
        CardSection("Voor jezelf") { ForEach(Extra.mine.shown) { ExtraRow(extra: $0) } }
        CardSection("Bedienen") {
            Button { router.tab = .cameras } label: { RowLabel("Camera's", systemImage: "video") }
            NavigationLink { HAEntitiesView(kind: .automations) } label: { RowLabel("Automatiseringen", systemImage: "wand.and.stars") }
            NavigationLink { HAEntitiesView(kind: .scripts) } label: { RowLabel("Scripts", systemImage: "play.square.stack") }
            NavigationLink { HAEntitiesView(kind: .scenes) } label: { RowLabel("Scènes", systemImage: "theatermasks") }
        }
        CardSection("Systeem") {
            NavigationLink { HAIntegrationsView() } label: { RowLabel("Integraties", systemImage: "puzzlepiece.extension") }
            NavigationLink { HAAddonsView() } label: { RowLabel("Apps (add-ons)", systemImage: "square.stack.3d.up") }
            NavigationLink { HALogView() } label: { RowLabel("Logboek", systemImage: "text.alignleft") }
            action("Maak back-up", "externaldrive.badge.plus", "backup") { client in
                try await client.createBackup()
                store.alert = AppAlert(title: "Back-up", message: "De back-up is gestart. Je vindt hem straks bij Back-ups.")
            }
            action("Controleer configuratie", "checkmark.seal", "check") { client in
                let result = try await client.checkConfig()
                store.alert = AppAlert(title: "Configuratie", message: result.result == "valid" ? "Alles is in orde." : result.errors ?? "Er zit een fout in de configuratie.")
            }
            action("Herlaad configuratie", "arrow.triangle.2.circlepath", "reload") { try await $0.service("homeassistant", "reload_all", timeout: 90) }
            Button(role: .destructive) { confirmRestart = true } label: { RowLabel("Herstart Home Assistant", systemImage: "arrow.clockwise", isDestructive: true) }.disabled(working != nil)
        }
        CardSection("Instellingen") {
            ForEach(HAPage.all) { p in Button { page = p } label: { RowLabel(p.title, systemImage: p.icon) } }
        }
    }

    private func action(_ title: String, _ icon: String, _ id: String, _ work: @escaping @MainActor (HomeAssistant) async throws -> Void) -> some View {
        Button {
            guard let client = services.homeAssistant else { return }
            working = id
            Task {
                do { try await work(client) } catch { store.show(title, error) }
                working = nil
            }
        } label: {
            RowLabel(title, systemImage: icon).environment(\.isInCard, false).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .trailing) { if working == id { ProgressView() } }
        }
        .disabled(working != nil)
    }

    private func restart() {
        guard let client = services.homeAssistant else { return }
        working = "restart"
        Task {
            defer { working = nil }
            do {
                let check = try await client.checkConfig()
                guard check.result == "valid" else {
                    store.alert = AppAlert(title: "Niet herstart", message: check.errors ?? "Er zit een fout in de configuratie.")
                    return
                }
                try await client.service("homeassistant", "restart")
            } catch let e as ServiceError where e == .uncertain("Home Assistant") {
                // Bij een herstart valt de verbinding weg; dat hoort zo.
            } catch { store.show("Herstarten lukt niet", error); return }
            config = nil
            store.alert = AppAlert(title: "Home Assistant", message: "De herstart is begonnen. Dit duurt meestal een paar minuten.")
        }
    }

    private func load() async {
        guard let client = services.homeAssistant else { return }
        do {
            config = try await client.config()
            states = try await client.states()
            error = nil
            issues = (try? await client.issues()) ?? issues
        } catch is CancellationError {} catch { self.error = error.localizedDescription; config = nil }
    }
}

struct HAUpdatesView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var updates: [HAState] = []
    @State private var hasLoaded = false
    @State private var asked: HAState?
    @State private var started: Set<String> = []

    var body: some View {
        List(updates) { item in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.attributes["title"]?.text ?? item.name).font(.body.weight(.medium))
                    Text("\(item.attributes["installed_version"]?.text ?? "?") → \(item.attributes["latest_version"]?.text ?? "?")").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if item.isInstalling || started.contains(item.id) { ProgressView() }
                else if item.canInstall { Button("Installeer") { asked = item }.buttonStyle(.bordered) }
            }
        }
        .overlay {
            if !hasLoaded { ServiceUnavailable(service: .homeAssistant) } else if updates.isEmpty { ContentUnavailableView("Alles is bijgewerkt", systemImage: "checkmark.circle") }
        }
        .pageTitle("Updates")
        .confirmationDialog("Update installeren?", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), titleVisibility: .visible, presenting: asked) { item in
            Button("Installeer") { install(item) }
        } message: { item in Text("\(item.attributes["title"]?.text ?? item.name) is mogelijk even niet beschikbaar. Maak bij een grote update eerst een back-up.") }
        .refreshable { await load() }
        .task { await poll(every: 8) { await load() } }
    }

    private func load() async {
        guard let states = try? await services.homeAssistant?.states() else { return }
        updates = states.filter { $0.domain == "update" && $0.isOn }.sorted { $0.name < $1.name }
        hasLoaded = true
    }
    private func install(_ item: HAState) {
        guard let client = services.homeAssistant else { return }
        started.insert(item.id)
        Task {
            do { try await client.service("update", "install", entity: item.id, timeout: 900) }
            catch let e as ServiceError where e == .uncertain("Home Assistant") {
                store.alert = AppAlert(title: item.name, message: "De verbinding viel weg. De update kan nog bezig zijn.")
            } catch { store.show(item.name, error) }
            started.remove(item.id)
            await load()
        }
    }
}

struct HAEntitiesView: View {
    enum Kind { case automations, scripts, scenes
        var domain: String { self == .automations ? "automation" : self == .scripts ? "script" : "scene" }
        var title: String { self == .automations ? "Automatiseringen" : self == .scripts ? "Scripts" : "Scènes" }
    }
    let kind: Kind
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var items: [HAState] = []
    @State private var hasLoaded = false
    @State private var search = ""
    @State private var ran: String?

    var body: some View {
        List(items.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { item in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                    if let last = lastRun(item) { Text(last).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { run(item) } label: { Image(systemName: ran == item.id ? "checkmark" : "play.fill").frame(width: 36, height: 36) }
                    .buttonStyle(.borderless).accessibilityLabel("Voer \(item.name) uit")
                if kind == .automations {
                    Toggle(item.name, isOn: Binding(get: { item.isOn }, set: { on in call(on ? "turn_on" : "turn_off", item) })).labelsHidden()
                }
            }
            .disabled(!item.isAvailable)
        }
        .overlay {
            if !hasLoaded { ServiceUnavailable(service: .homeAssistant) } else if items.isEmpty { ContentUnavailableView("Geen \(kind.title.lowercased())", systemImage: "wand.and.stars") }
        }
        .pageTitle(kind.title)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek")
        .refreshable { await load() }
        .task(id: services.homeAssistantURL) { await poll(every: 10) { await load() } }
    }

    private func lastRun(_ item: HAState) -> String? {
        guard kind != .scenes, let text = item.attributes["last_triggered"]?.text, let date = Self.date(text) else { return nil }
        return "Laatst: " + date.formatted(.relative(presentation: .named).locale(Locale(identifier: "nl")))
    }
    private static func date(_ text: String) -> Date? {
        // Home Assistant geeft microseconden; die kan de datumlezer niet aan.
        Format.date(text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }
    private func load() async {
        guard let states = try? await services.homeAssistant?.states() else { return }
        items = states.filter { $0.domain == kind.domain }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        hasLoaded = true
    }
    private func run(_ item: HAState) {
        call(kind == .automations ? "trigger" : "turn_on", item)
        ran = item.id
        Task { try? await Task.sleep(for: .seconds(2)); if ran == item.id { ran = nil } }
    }
    private func call(_ service: String, _ item: HAState) {
        guard let client = services.homeAssistant else { return }
        Task {
            do { try await client.service(kind.domain, service, entity: item.id) } catch { ran = nil; store.show(item.name, error) }
            await load()
        }
    }
}

struct HAIntegrationsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var entries: [HAEntry] = []
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var search = ""
    @State private var busy: Set<String> = []

    var body: some View {
        let shown = entries.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.domain.localizedCaseInsensitiveContains(search) }
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle") }
            let problems = shown.filter(\.hasProblem)
            if !problems.isEmpty { Section("Problemen") { ForEach(problems) { row($0) } } }
            Section { ForEach(shown.filter { !$0.hasProblem }) { row($0) } }
        }
        .overlay { if !hasLoaded && error == nil { ServiceUnavailable(service: .homeAssistant) } }
        .pageTitle("Integraties")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek een integratie")
        .refreshable { await load() }
        .task(id: services.homeAssistantURL) { await load() }
    }

    private func row(_ e: HAEntry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(e.title.isEmpty ? e.domain : e.title).font(.body.weight(.medium))
                HStack { StateBadge(text: e.stateLabel, color: e.hasProblem ? .red : e.state == "loaded" ? .green : .gray); Text(e.domain).font(.caption).foregroundStyle(.secondary) }
                if let reason = e.reason, e.hasProblem { Text(reason).font(.caption).foregroundStyle(.red) }
            }
            Spacer()
            if busy.contains(e.id) { ProgressView() }
            else if e.disabled_by == nil {
                Button { reload(e) } label: { Image(systemName: "arrow.clockwise").frame(width: 36, height: 36) }.buttonStyle(.borderless).accessibilityLabel("Herlaad \(e.title)")
            }
        }
    }
    private func load() async {
        guard let client = services.homeAssistant else { return }
        do {
            entries = try await client.entries().sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            hasLoaded = true
            error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func reload(_ e: HAEntry) {
        guard let client = services.homeAssistant else { return }
        busy.insert(e.id)
        Task {
            do { try await client.reload(entry: e.id) } catch { store.show(e.title, error) }
            busy.remove(e.id)
            await load()
        }
    }
}

struct HAAddonsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var addons: [HAAddon] = []
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var busy: Set<String> = []

    var body: some View {
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle") }
            ForEach(addons) { a in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(a.name).font(.body.weight(.medium))
                        HStack {
                            StateBadge(text: a.isRunning ? "Actief" : "Gestopt", color: a.isRunning ? .green : .gray)
                            if a.update_available == true { Text("Update").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent) }
                        }
                    }
                    Spacer()
                    if busy.contains(a.id) { ProgressView() } else {
                        Menu {
                            if a.isRunning {
                                Button("Herstart") { act(a, "restart") }
                                Button("Stop", role: .destructive) { act(a, "stop") }
                            } else { Button("Start") { act(a, "start") } }
                        } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 40, height: 40) }
                        .accessibilityLabel("Acties voor \(a.name)")
                    }
                }
            }
        }
        .overlay { if !hasLoaded && error == nil { ServiceUnavailable(service: .homeAssistant) } }
        .pageTitle("Apps")
        .refreshable { await load() }
        .task(id: services.homeAssistantURL) { await load() }
    }
    private func load() async {
        guard let client = services.homeAssistant else { return }
        do { addons = try await client.addons(); hasLoaded = true; error = nil }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func act(_ a: HAAddon, _ action: String) {
        guard let client = services.homeAssistant else { return }
        busy.insert(a.id)
        Task {
            do { try await client.addon(a.slug, action) } catch { store.show(a.name, error) }
            busy.remove(a.id)
            await load()
        }
    }
}

struct HALogView: View {
    @Environment(ServicesStore.self) private var services
    @State private var entries: [HALogEntry] = []
    @State private var error: String?
    @State private var hasLoaded = false

    var body: some View {
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle") }
            ForEach(entries) { e in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        StateBadge(text: e.level == "WARNING" ? "Waarschuwing" : "Fout", color: e.level == "WARNING" ? .orange : .red)
                        Spacer()
                        Text(Date(timeIntervalSince1970: e.timestamp).formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(e.message.first ?? "").font(.subheadline).lineLimit(8).textSelection(.enabled)
                    Text(e.count > 1 ? "\(e.name) · \(e.count) keer" : e.name).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if !hasLoaded && error == nil { ServiceUnavailable(service: .homeAssistant) }
            else if hasLoaded && entries.isEmpty { ContentUnavailableView("Geen fouten of waarschuwingen", systemImage: "checkmark.circle") }
        }
        .pageTitle("Logboek")
        .refreshable { await load() }
        .task(id: services.homeAssistantURL) { await load() }
    }
    private func load() async {
        guard let client = services.homeAssistant else { return }
        do { entries = try await client.log(); hasLoaded = true; error = nil }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
