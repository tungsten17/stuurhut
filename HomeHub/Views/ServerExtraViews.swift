import Charts
import SwiftUI

// MARK: Grafieken

struct ChartsView: View {
    private enum Span: String, CaseIterable { case day = "Dag", week = "Week", month = "Maand"
        var seconds: Double { self == .day ? 86400 : self == .week ? 7 * 86400 : 30 * 86400 }
        var period: String { self == .day ? "5minute" : self == .week ? "hour" : "day" }
    }
    private struct Line: Identifiable { let title, unit: String; let color: Color; let points: [StatPoint]; var id: String { title } }
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var span = Span.day
    @State private var lines: [Line] = []
    @State private var isLoading = true
    @State private var error: String?

    private var sources: [(String, String, String, Color)] {
        func find(_ end: String) -> String? { status.states.first { $0.domain == "sensor" && $0.entity_id.contains("unraid") && $0.entity_id.hasSuffix(end) }?.id }
        return [("Processor", find("_cpu_usage"), "%", Theme.barBlue), ("Geheugen", find("_ram_usage"), "%", Theme.good), ("Temperatuur", find("_temperature_average") ?? find("_cpu_temperature"), "°", Theme.warm)]
            .compactMap { t, id, u, c in id.map { (t, $0, u, c) } }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Periode", selection: $span) { ForEach(Span.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                if let error { Label(error, systemImage: "exclamationmark.triangle") }
                ForEach(lines) { chart($0) }
                if lines.isEmpty { if isLoading { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) } else if error == nil { ContentUnavailableView("Nog geen gegevens", systemImage: "chart.xyaxis.line", description: Text("Hiervoor is de Unraid-koppeling in Home Assistant nodig.")) } }
            }
            .padding(18)
        }
        .pageTitle("Grafieken")
        .task(id: "\(span.rawValue)\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { await load() }
    }
    private func chart(_ line: Line) -> some View {
        let values = line.points.map(\.value), top = values.max() ?? 0, mean = values.reduce(0, +) / Double(max(values.count, 1))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { PanelTitle(line.title); Spacer(); Text("gemiddeld \(Int(mean.rounded()))\(line.unit), hoogste \(Int(top.rounded()))\(line.unit)").font(.system(size: 14)).foregroundStyle(Theme.muted) }
            Chart(line.points) { p in
                AreaMark(x: .value("Tijd", p.date), y: .value(line.title, p.value)).foregroundStyle(LinearGradient(colors: [line.color.opacity(0.35), line.color.opacity(0.02)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone)
                LineMark(x: .value("Tijd", p.date), y: .value(line.title, p.value)).foregroundStyle(line.color).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: 0...max(100, top)).chartYAxis { AxisMarks(values: [0, 50, 100]) }.frame(height: 150)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: span == .day ? .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits) : .dateTime.day().month(.abbreviated)) } }
            .environment(\.locale, Locale(identifier: "nl_NL"))
        }
        .padding(16).card().accessibilityElement(children: .combine)
    }
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if status.states.isEmpty { await status.loadHome(services) }
        let sources = sources
        guard let client = services.homeAssistant, !sources.isEmpty else { return }
        do {
            let found = try await client.statistics(sources.map(\.1), since: Date().addingTimeInterval(-span.seconds), period: span.period, kind: "mean")
            if Task.isCancelled { return }
            lines = sources.compactMap { t, id, u, c in found[id].flatMap { $0.isEmpty ? nil : Line(title: t, unit: u, color: c, points: $0) } }
            error = nil
        } catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

// MARK: Ruimte

struct FoldersView: View {
    var parent: String?
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var full: Date?
    @State private var knows = false
    @State private var asked = false

    var body: some View {
        let list = store.extra?.folders(in: parent) ?? [], top = list.first?.bytes ?? 1
        List {
            if parent == nil, let size = store.array?.capacity.kilobytes, size.total.value > 0 {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(Format.kilobytes(size.free.value)) vrij").font(.system(size: 34, weight: .semibold)).tracking(-1)
                        UsageBar(fraction: size.used.value / size.total.value)
                        Text("\(Format.kilobytes(size.used.value)) van \(Format.kilobytes(size.total.value)) gebruikt").foregroundStyle(Theme.muted)
                        if knows { Text(StorageForecast.text(full)).foregroundStyle(Theme.muted) }
                    }
                    .padding(.vertical, 6)
                }
            }
            if !list.isEmpty {
                Section {
                    ForEach(list) { f in
                        if parent == nil && !(store.extra?.folders(in: f.pad) ?? []).isEmpty { NavigationLink { FoldersView(parent: f.pad) } label: { row(f, top) } } else { row(f, top) }
                    }
                } header: { Text(parent == nil ? "Mappen" : "Hierin") } footer: { if parent == nil, let at = store.extra?.mappen?.op { Text("Gemeten \(Date(timeIntervalSince1970: at).dayAndClock.lowercased()). Mappen kleiner dan 1 MB staan er niet bij.") } }
            }
            if parent == nil && store.extra != nil {
                Button(asked ? "Aangevraagd, over een paar minuten klaar" : "Meet opnieuw") { asked = true; Task { do { try await store.order(.mappen) } catch { asked = false; store.show("Meten", error) } } }.disabled(asked)
            }
        }
        .overlay { if list.isEmpty { MissingExtra(isLoading: !store.hasLoadedExtra) } }
        .pageTitle(parent?.split(separator: "/").last.map(String.init) ?? "Ruimte per map")
        .refreshable { await store.loadExtra() }
        .task {
            await store.loadExtra()
            guard parent == nil else { return }
            if store.array == nil { await store.loadArray() }
            if status.states.isEmpty { await status.loadHome(services) }
            guard let id = status.states.first(where: { $0.entity_id.contains("unraid") && $0.entity_id.hasSuffix("_array_usage") })?.id, let points = try? await services.homeAssistant?.statistics([id], since: Date().addingTimeInterval(-45 * 86400), period: "day", kind: "mean")[id] else { return }
            full = StorageForecast.full(points); knows = points.count >= 5
        }
    }
    private func row(_ f: ServerExtra.Folder, _ top: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(f.name).lineLimit(1); Spacer(); Text(Format.bytes(f.bytes)).foregroundStyle(Theme.muted).monospacedDigit() }
            ThinBar(fraction: f.bytes / top, color: Theme.barBlue)
        }
        .padding(.vertical, 4)
    }
}
struct MissingExtra: View {
    let isLoading: Bool
    var body: some View {
        if isLoading { ProgressView() } else { ContentUnavailableView("Geen gegevens van de server", systemImage: "externaldrive.badge.questionmark", description: Text("Het hulpscript van HomeHub heeft nog niets klaargezet. Trek omlaag om opnieuw te kijken.")) }
    }
}

// MARK: Internet

struct SpeedView: View {
    @Environment(ServerStore.self) private var store
    @State private var asked = false
    private var list: [ServerExtra.Speed] { store.extra?.snelheid ?? [] }
    var body: some View {
        List {
            if let now = list.first {
                Section {
                    HStack(alignment: .top) { number("Download", now.down); Spacer(); number("Upload", now.up); Spacer(); VStack(alignment: .leading, spacing: 4) { Text("Reactie").foregroundStyle(Theme.muted); Text("\(Int(now.ping ?? 0)) ms").font(.title2.weight(.semibold)) } }.padding(.vertical, 6)
                } footer: { Text("Gemeten door je server, \(now.date.dayAndClock.lowercased()). Dit is je internet thuis, niet de wifi van je iPhone.") }
            }
            if list.count > 1 {
                Section("Verloop") {
                    Chart {
                        ForEach(list) { p in LineMark(x: .value("Tijd", p.date), y: .value("Mbit", p.down), series: .value("Soort", "Download")).foregroundStyle(Theme.barBlue) }
                        ForEach(list) { p in LineMark(x: .value("Tijd", p.date), y: .value("Mbit", p.up), series: .value("Soort", "Upload")).foregroundStyle(Theme.good) }
                    }
                    .frame(height: 180).padding(.vertical, 8).environment(\.locale, Locale(identifier: "nl_NL"))
                    HStack(spacing: 16) { StateBadge(text: "Download", color: Theme.barBlue); StateBadge(text: "Upload", color: Theme.good) }
                }
            }
            if let out = store.extra?.uitval, !out.isEmpty {
                Section("Storingen") { ForEach(out.prefix(15)) { o in LabeledContent(Date(timeIntervalSince1970: o.van).dayAndClock, value: "\(max(Int((o.tot - o.van) / 60), 1)) minuten") } }
            }
            if store.extra != nil {
                Button(asked ? "Wordt gemeten, over een paar minuten klaar" : "Meet nu") { asked = true; Task { do { try await store.order(.snelheid) } catch { asked = false; store.show("Meten", error) } } }.disabled(asked)
            }
        }
        .overlay { if store.extra == nil { MissingExtra(isLoading: !store.hasLoadedExtra) } }
        .pageTitle("Internetsnelheid")
        .refreshable { await store.loadExtra() }
        .task { await poll(every: 20) { await store.loadExtra() } }
        .onChange(of: list.first?.op) { old, _ in if old != nil { asked = false } }
    }
    private func number(_ title: String, _ v: Double) -> some View { VStack(alignment: .leading, spacing: 4) { Text(title).foregroundStyle(Theme.muted); Text("\(Int(v.rounded()))").font(.title2.weight(.semibold)).monospacedDigit() + Text(" Mbit/s").font(.subheadline) } }
}

// MARK: 's Nachts bijwerken

struct NightlyView: View {
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var isSaving = false
    private static let switchID = "input_boolean.homehub_nachtupdates", lists = ["input_text.homehub_nachtapps_1", "input_text.homehub_nachtapps_2"]
    private var isOn: Bool { status.states.first { $0.id == Self.switchID }?.isOn ?? false }
    private var chosen: Set<String> { Set(Self.lists.flatMap { id in (status.states.first { $0.id == id }?.state ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }.filter { !["", "unknown", "unavailable"].contains($0) }) }

    var body: some View {
        List {
            if status.states.contains(where: { $0.id == Self.switchID }) {
                Section { Toggle("Werk 's nachts bij", isOn: Binding(get: { isOn }, set: { on in Task { await run { try await $0.service("input_boolean", on ? "turn_on" : "turn_off", entity: Self.switchID) } } })) }
                    footer: { Text("Elke nacht om 4:40 werkt je server de apps bij die je hieronder kiest, één voor één. Om 7:30 krijg je een verslag als er iets is bijgewerkt.\n\nJe server werkt nu ook al elke zondagnacht bij, na de back-up. Dat blijft zo.") }
                Section("Deze apps mogen mee") {
                    ForEach(store.containers.filter { !$0.isPinned }) { c in
                        Toggle(isOn: Binding(get: { chosen.contains(c.name) }, set: { on in save(on ? chosen.union([c.name]) : chosen.subtracting([c.name])) })) {
                            HStack(spacing: 12) { ContainerIcon(container: c, size: 32); Text(c.name) }
                        }
                    }
                }
                .disabled(isSaving)
            }
        }
        .overlay { if !status.states.contains(where: { $0.id == Self.switchID }) { if status.states.isEmpty { ProgressView() } else { ContentUnavailableView("Niet beschikbaar", systemImage: "moon", description: Text("Hiervoor zijn de HomeHub-onderdelen in Home Assistant nodig.")) } } }
        .pageTitle("'s Nachts bijwerken")
        .task(id: services.homeAssistantURL) { await status.loadHome(services); if store.containers.isEmpty { await store.loadContainers() } }
    }
    /// Een tekstvak in Home Assistant past 255 tekens, dus de lijst gaat over twee vakken.
    private func save(_ names: Set<String>) {
        var parts = ["", ""]
        for name in names.sorted() { let i = parts[0].count + name.count + 1 <= 250 ? 0 : 1; guard parts[i].count + name.count + 1 <= 250 else { store.alert = AppAlert(title: "De lijst is vol", message: "Er passen niet meer apps in."); return }; parts[i] += (parts[i].isEmpty ? "" : ",") + name }
        Task { await run { client in for (id, text) in zip(Self.lists, parts) { try await client.service("input_text", "set_value", data: ["entity_id": .string(id), "value": .string(text)]) } } }
    }
    private func run(_ work: (HomeAssistant) async throws -> Void) async {
        guard let client = services.homeAssistant else { return }
        isSaving = true
        defer { isSaving = false }
        do { try await work(client); try? await Task.sleep(for: .milliseconds(300)); await status.loadHome(services) } catch { store.show("'s Nachts bijwerken", error) }
    }
}

// MARK: Vorige versie

struct VersionsView: View {
    let name: String
    @Environment(ServerStore.self) private var store
    @State private var target: Target?
    @State private var job: ServerJob?
    private struct Target: Identifiable { let title, image: String; let isNewest: Bool; var id: String { image } }
    var body: some View {
        let app = store.extra?.apps?[name], pinned = store.container(named: name)?.isPinned ?? false
        List {
            if let app, let page = app.sjabloon.flatMap(VersionPlan.page) {
                if pinned, let newest = app.beeld {
                    Section { Button("Volg weer de nieuwste versie") { target = Target(title: "de nieuwste versie", image: newest, isNewest: true) } } footer: { Text("Deze app staat vast op een oudere versie en krijgt daarom geen updates.") }
                }
                Section {
                    ForEach(app.versies.enumerated().map { ($0.offset, $0.element) }, id: \.1.id) { i, v in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) { Text(v.title).fontWeight(.semibold); Text("Sinds \(Format.day(Date(timeIntervalSince1970: v.sinds)).lowercased())").font(.subheadline).foregroundStyle(Theme.muted) }
                            Spacer()
                            if i == 0 { StateBadge(text: "Draait nu", color: Theme.good) } else { Button("Zet terug") { target = Target(title: v.title.lowercased(), image: v.digest, isNewest: false) }.buttonStyle(.borderless) }
                        }
                    }
                } header: { Text("Versies") } footer: { Text(app.versies.count < 2 ? "Vanaf nu onthoudt je server welke versies er draaien. Na de eerstvolgende update kun je hier terug naar de vorige." : "Je gegevens blijven staan. Soms kan een oudere versie de gegevens van een nieuwere niet lezen, dus maak bij twijfel eerst een back-up.") }
            }
        }
        .overlay { if app?.sjabloon == nil { if store.extra == nil { MissingExtra(isLoading: !store.hasLoadedExtra) } else { ContentUnavailableView("Niet mogelijk voor deze app", systemImage: "clock.arrow.circlepath", description: Text("Deze app is niet via Unraid geïnstalleerd, of zijn versie is niet bekend.")) } } }
        .pageTitle("Eerdere versies").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $job) { ServerJobView(job: $0) }
        .confirmationDialog("\(name) terugzetten naar \(target?.title ?? "")?", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }), titleVisibility: .visible, presenting: target) { t in
            Button(t.isNewest ? "Volg de nieuwste" : "Zet terug") { if let page = app?.sjabloon.flatMap(VersionPlan.page) { Task { try? await Task.sleep(for: .milliseconds(400)); job = .version(name: name, page: page, image: t.image) } } }
        } message: { _ in Text("De app is even niet bereikbaar. Je hebt hiervoor je Unraid-wachtwoord nodig.") }
        .task { await store.loadExtra() }
    }
}

// MARK: Uitleg van fouten

struct ExplainButton: View {
    let app: String
    let lines: [String]
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var isOpen = false
    @State private var answer: String?
    @State private var error: String?
    var body: some View {
        Button { isOpen = true } label: { Label("Leg uit", systemImage: "sparkles") }.disabled(lines.isEmpty)
            .sheet(isPresented: $isOpen, onDismiss: { answer = nil; error = nil }) {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if let answer { Text(answer).textSelection(.enabled) } else if let error { Label(error, systemImage: "exclamationmark.triangle") } else { HStack(spacing: 12) { ProgressView(); Text("Het logboek wordt gelezen…").foregroundStyle(Theme.muted) } }
                            Text("De laatste foutregels gaan hiervoor naar je AI-dienst in Home Assistant. Sleutels en wachtwoorden haalt de app er eerst uit.").font(.footnote).foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }
                    .pageTitle("Uitleg bij \(app)").navigationBarTitleDisplayMode(.inline).toolbar { Button("Gereed") { isOpen = false } }
                }
                .presentationDetents([.medium, .large]).lockable()
                .task { await explain() }
            }
    }
    private func explain() async {
        if status.states.isEmpty { await status.loadHome(services) }
        guard let client = services.homeAssistant, let brain = HomePick.thinker(status.states) else { error = "Er is geen AI-dienst gevonden in Home Assistant."; return }
        do { answer = try await client.generate(ExplainLog.prompt(app, ExplainLog.excerpt(lines)), entity: brain.id) } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

// MARK: Back-up met één tik

struct BackupNow: View {
    @Environment(ServerStore.self) private var store
    @State private var asked: Date?
    @State private var confirm = false
    private var isBusy: Bool { store.extra?.backup?.bezig == true || (asked.map { a in Date().timeIntervalSince(a) < 300 && (store.extra?.backup?.klaar ?? 0) < a.timeIntervalSince1970 } ?? false) }
    var body: some View {
        if store.extra != nil {
            Button { confirm = true } label: {
                HStack(spacing: 10) { if isBusy { ProgressView().controlSize(.small) } else { Image(systemName: "externaldrive.badge.plus") }; Text(isBusy ? "Back-up loopt…" : "Maak nu een back-up") }.font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 46)
            }
            .buttonStyle(.plain).disabled(isBusy)
            .confirmationDialog("Nu een back-up maken?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Start de back-up") { asked = Date(); Task { do { try await store.order(.backup) } catch { asked = nil; store.show("Back-up", error) } } }
            } message: { Text("De instellingen van al je apps en je documenten gaan versleuteld naar Google Drive. Paperless is daarbij een paar minuten niet bereikbaar. Je krijgt een melding als het klaar is.") }
            .task(id: asked) { if asked != nil { await poll(every: 30) { await store.loadExtra() } } }
        }
    }
}

// MARK: Welke koppelingen werken

struct StatusView: View {
    private enum Result: Equatable { case busy, good, off, bad(String) }
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var results: [String: Result] = [:]
    private var names: [String] { ["Unraid", "Hulpscript op de server"] + Service.allCases.map(\.title) }

    var body: some View {
        List {
            Section {
                ForEach(names, id: \.self) { n in
                    let r = results[n] ?? .busy
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(n)
                            Spacer()
                            switch r {
                            case .busy: ProgressView().controlSize(.small)
                            case .good: StateBadge(text: "Werkt", color: .green)
                            case .off: StateBadge(text: "Niet gekoppeld", color: .gray)
                            case .bad: StateBadge(text: "Werkt niet", color: .red)
                            }
                        }
                        if case .bad(let why) = r { Text(why).font(.footnote).foregroundStyle(Theme.muted) }
                    }
                }
            } footer: { Text("Trek omlaag om opnieuw te controleren. Een sleutel aanpassen doe je bij Gekoppelde apps.") }
            NavigationLink { ServicesView() } label: { RowLabel("Gekoppelde apps", systemImage: "link") }
        }
        .pageTitle("Koppelingen")
        .refreshable { await check() }
        .task { await check() }
    }
    private func check() async {
        results = [:]
        await store.loadContainers()
        results["Unraid"] = store.containersError.map { .bad($0) } ?? .good
        await store.loadExtra()
        results["Hulpscript op de server"] = store.extra.map { Date().timeIntervalSince($0.date) < 1200 ? .good : .bad("De laatste gegevens zijn van \($0.date.dayAndClock.lowercased()).") } ?? .bad("Er zijn geen gegevens gevonden.")
        await withTaskGroup(of: Void.self) { group in for s in Service.allCases { group.addTask { await one(s) } } }
    }
    private func one(_ s: Service) async {
        guard services.isConfigured(s) || s == .qbittorrent else { results[s.title] = .off; return }
        if s != .homeAssistant && services.baseURL(s, store) == nil { results[s.title] = .bad("De app draait niet of is niet gevonden op je server."); return }
        do {
            switch s {
            case .homeAssistant: guard let c = services.homeAssistant else { throw ServiceError.unreachable(s.title) }; _ = try await c.config()
            case .seerr: try await services.seerr(store)?.check()
            case .qbittorrent: _ = try await services.qbittorrent(store)?.transfer()
            case .paperless: _ = try await services.paperless(store)?.mailAccounts()
            case .jellyfin: try await services.jellyfin(store)?.check()
            case .sonarr, .radarr: try await services.arr(s, store)?.check()
            case .prowlarr: try await services.prowlarr(store)?.check()
            case .bazarr: try await services.bazarr(store)?.check()
            case .calibre: _ = try await services.calibre(store)?.page(CalibreWeb.all)
            case .bindery: try await services.bindery(store)?.check()
            case .mealie: try await services.mealie(store)?.check()
            case .audiobookshelf: try await services.audioShelf(store)?.check()
            case .scrutiny: if let url = services.baseURL(s, store) { _ = try await Scrutiny(base: url).drives() }
            case .labels: if let url = services.baseURL(s, store) { _ = try await HTTP.send(s.title, url, "/", timeout: 10) }
            }
            results[s.title] = .good
        } catch { results[s.title] = .bad(error.localizedDescription) }
    }
}

// MARK: Ondertitels

struct SubtitlesView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var list: [Bazarr.Missing] = []
    @State private var hasLoaded = false
    @State private var error: String?
    @State private var searching: Set<String> = []
    var body: some View {
        Group {
            if services.secrets[.bazarr] == nil { ConnectPrompt(service: .bazarr, text: "Dan zie je welke ondertitels ontbreken en kun je opnieuw laten zoeken.") }
            else if services.baseURL(.bazarr, store) == nil { ServiceUnavailable(service: .bazarr) }
            else {
                List {
                    if let error { Label(error, systemImage: "exclamationmark.triangle") }
                    if !list.isEmpty {
                        Section {
                            ForEach(list) { m in
                                HStack(spacing: 12) {
                                    Image(systemName: m.isTV ? "tv" : "film").foregroundStyle(Theme.tint).frame(width: 26)
                                    VStack(alignment: .leading, spacing: 2) { Text(m.title).fontWeight(.medium); Text(m.detail).font(.subheadline).foregroundStyle(Theme.muted) }
                                    Spacer()
                                    if searching.contains(m.id) { ProgressView() } else { Button("Zoek") { Task { await search(m) } }.buttonStyle(.borderless) }
                                }
                            }
                        } header: { Text("Ontbreekt nog") } footer: { Text("Bij een serie zoekt Bazarr naar alle ontbrekende ondertitels van die serie. Dat kan een paar minuten duren.") }
                    }
                }
                .overlay { if hasLoaded && list.isEmpty && error == nil { ContentUnavailableView("Alle ondertitels zijn er", systemImage: "captions.bubble") } else if !hasLoaded && error == nil { ProgressView() } }
                .refreshable { await load() }
            }
        }
        .pageTitle("Ondertitels")
        .task(id: services.baseURL(.bazarr, store)) { if store.containers.isEmpty { await store.loadContainers() }; await load() }
    }
    private func load() async {
        guard let client = services.bazarr(store) else { return }
        do { list = try await client.missing(); error = nil; hasLoaded = true } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func search(_ m: Bazarr.Missing) async {
        guard let client = services.bazarr(store) else { return }
        searching.insert(m.id)
        defer { searching.remove(m.id) }
        do { try await client.search(m) } catch let e as ServiceError where e == .uncertain("Bazarr") { store.alert = AppAlert(title: "Bazarr zoekt nog", message: "Het duurt langer dan verwacht. Kijk straks nog eens.") } catch { store.show(m.title, error) }
        await load()
    }
}
