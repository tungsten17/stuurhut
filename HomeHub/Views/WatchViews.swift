import SwiftUI

// MARK: Agenda van Sonarr en Radarr

struct AgendaView: View {
    private struct Problem: Identifiable { let service: Service; let item: QueueItem; var id: String { "\(service.rawValue)-\(item.id)" } }
    private struct Day: Identifiable { let date: Date; let items: [Release]; var id: Date { date } }
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var releases: [Release] = []
    @State private var problems: [Problem] = []
    @State private var notes: [String] = []
    @State private var errors: [String] = []
    @State private var hasLoaded = false
    @State private var replacing: Problem?

    private var connected: [Service] { [.sonarr, .radarr].filter { services.secrets[$0] != nil } }
    private var addresses: String { connected.map { services.baseURL($0, store)?.absoluteString ?? "" }.joined(separator: "|") }
    private var days: [Day] {
        Dictionary(grouping: releases) { Calendar.current.startOfDay(for: $0.date) }
            .map { Day(date: $0.key, items: $0.value.sorted { $0.date < $1.date }) }.sorted { $0.date < $1.date }
    }

    var body: some View {
        if connected.isEmpty {
            ConnectPrompt(service: .sonarr, text: "Dan zie je welke afleveringen eraan komen. Films komen uit Radarr, dat je bij Beheer → Gekoppelde apps koppelt.")
        } else if !connected.contains(where: { services.baseURL($0, store) != nil }) {
            ServiceUnavailable(service: connected[0]).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else { list }
    }

    private var list: some View {
        List {
            ForEach(errors, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.subheadline) }
            if !problems.isEmpty {
                Section("Vastgelopen downloads") {
                    ForEach(problems) { p in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(p.item.name).font(.body.weight(.medium))
                            Text(p.item.reason).font(.subheadline).foregroundStyle(.secondary)
                            Button("Zoek andere versie") { replacing = p }.font(.subheadline.weight(.semibold)).buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            ForEach(days) { day in
                Section(title(day.date)) {
                    ForEach(day.items) { item in
                        HStack(spacing: 12) {
                            Image(systemName: item.isTV ? "tv" : "film").foregroundStyle(Color.accentColor).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.body.weight(.medium))
                                Text(item.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            if item.isDownloaded { Label("Binnen", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
                            else if item.isTV { Text(item.date.formatted(date: .omitted, time: .shortened)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                        }
                    }
                }
            }
            if !notes.isEmpty {
                Section("Meldingen") { ForEach(notes, id: \.self) { Label($0, systemImage: "info.circle").font(.subheadline) } }
            }
        }
        .overlay {
            if !hasLoaded { ProgressView() }
            else if releases.isEmpty && problems.isEmpty && errors.isEmpty && notes.isEmpty {
                ContentUnavailableView("Niets op de agenda", systemImage: "calendar", description: Text("Er komt de komende twee weken niets uit van wat je volgt."))
            }
        }
        .refreshable { await load() }
        .task(id: addresses) { await load() }
        .confirmationDialog("Andere versie zoeken?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
                            titleVisibility: .visible, presenting: replacing) { p in
            Button("Verwijder en zoek opnieuw", role: .destructive) { Task { await replace(p) } }
        } message: { p in Text("De huidige download van \(p.item.name) wordt verwijderd. \(p.service.title) kiest deze versie niet nog eens.") }
    }

    private func title(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Vandaag" }
        if calendar.isDateInTomorrow(day) { return "Morgen" }
        if calendar.isDateInYesterday(day) { return "Gisteren" }
        return day.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).weekday(.wide).day().month(.wide))
    }

    private func load() async {
        let today = Calendar.current.startOfDay(for: Date())
        let from = today.addingTimeInterval(-2 * 86400), to = today.addingTimeInterval(15 * 86400)
        var found: [Release] = [], stuck: [Problem] = [], health: [String] = [], failed: [String] = []
        for service in connected {
            guard let client = services.arr(service, store) else { continue }
            do {
                found += try await client.calendar(from: from, to: to)
                stuck += try await client.problems().map { Problem(service: service, item: $0) }
                health += ((try? await client.health()) ?? []).compactMap { $0.message.map { "\(service.title): \($0)" } }
            } catch is CancellationError { return } catch { failed.append(error.localizedDescription) }
        }
        if Task.isCancelled { return }
        releases = found
        problems = stuck
        notes = health
        errors = failed
        hasLoaded = true
    }

    private func replace(_ p: Problem) async {
        guard let client = services.arr(p.service, store) else { return }
        do { try await client.replace(p.item.id) } catch { store.show(p.item.name, error) }
        await load()
    }
}

// MARK: Jellyfin

struct JellyfinView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var playing: [JellyfinSession] = []
    @State private var latest: [JellyfinItem] = []
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var web: WebTarget?

    private var site: String { store.containers.first(where: Service.jellyfin.matches)?.name ?? "jellyfin" }

    var body: some View {
        if services.secrets[.jellyfin] == nil {
            ConnectPrompt(service: .jellyfin, text: "Dan zie je wie er kijkt en wat er nieuw is.")
        } else if services.baseURL(.jellyfin, store) == nil {
            ServiceUnavailable(service: .jellyfin).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Nu aan het kijken").font(.title3.weight(.semibold))
                        if playing.isEmpty { Text(hasLoaded ? "Er speelt nu niets." : "Laden…").foregroundStyle(.secondary) }
                        ForEach(playing) { session($0) }
                    }
                    if !latest.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Nieuw toegevoegd").font(.title3.weight(.semibold))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], alignment: .leading, spacing: 18) {
                                ForEach(latest) { item in
                                    Button { if let url = services.jellyfin(store)?.page(item) { web = WebTarget(title: site, url: url) } } label: { card(item) }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    HStack(spacing: 12) {
                        Button { if let url = services.baseURL(.jellyfin, store) { web = WebTarget(title: site, url: url) } } label: { Label("Open Jellyfin", systemImage: "play.tv") }
                        Button { act { try await $0.scan() } } label: { Label("Zoek nieuwe bestanden", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .buttonStyle(.bordered).font(.subheadline)
                }
                .padding().frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(.systemGroupedBackground))
            .refreshable { await load(all: true) }
            .navigationDestination(item: $web) { WebScreen(target: $0) }
            .task(id: services.baseURL(.jellyfin, store)) {
                await load(all: true)
                await poll(every: 6) { await load(all: false) }
            }
        }
    }

    private func session(_ s: JellyfinSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.NowPlayingItem?.title ?? "").font(.body.weight(.semibold))
                    if let sub = s.NowPlayingItem?.subtitle, !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.secondary) }
                    Text([s.UserName, s.DeviceName].compactMap { $0 }.joined(separator: " op ")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if s.SupportsMediaControl == true {
                    let paused = s.PlayState?.IsPaused == true
                    Button { act { try await $0.control(s.id, "PlayPause") } } label: { Image(systemName: paused ? "play.fill" : "pause.fill").frame(width: 44, height: 44) }
                        .accessibilityLabel(paused ? "Speel af" : "Pauzeer")
                    Button { act { try await $0.control(s.id, "Stop") } } label: { Image(systemName: "stop.fill").frame(width: 44, height: 44) }.accessibilityLabel("Stop")
                }
            }
            if let progress = s.progress { UsageBarPlain(fraction: progress) }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func card(_ item: JellyfinItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay { Poster(url: services.jellyfin(store)?.poster(item), title: item.title) }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(item.title).font(.caption.weight(.medium)).lineLimit(2)
            if !item.subtitle.isEmpty { Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }

    private func act(_ work: @escaping @Sendable (Jellyfin) async throws -> Void) {
        guard let client = services.jellyfin(store) else { return }
        Task {
            do { try await work(client) } catch { store.show("Jellyfin", error) }
            try? await Task.sleep(for: .milliseconds(700))
            await load(all: false)
        }
    }

    private func load(all: Bool) async {
        guard let client = services.jellyfin(store) else { return }
        do {
            playing = try await client.playing()
            if all { latest = try await client.latest() }
            error = nil
            hasLoaded = true
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

// MARK: Prowlarr

struct IndexersView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var items: [Indexer] = []
    @State private var paused: Set<Int> = []
    @State private var broken: Set<Int> = []
    @State private var tested = false
    @State private var isTesting = false
    @State private var notes: [String] = []
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var web: WebTarget?

    var body: some View {
        Group {
            if services.secrets[.prowlarr] == nil { ConnectPrompt(service: .prowlarr, text: "Dan zie je of de websites waar je downloads vandaan komen nog werken.") }
            else if services.baseURL(.prowlarr, store) == nil { ServiceUnavailable(service: .prowlarr) }
            else { list }
        }
        .navigationTitle("Zoekbronnen")
        .navigationDestination(item: $web) { WebScreen(target: $0) }
    }

    private var list: some View {
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
            Section {
                ForEach(items) { item in
                    HStack {
                        Text(item.name ?? "Onbekend")
                        Spacer()
                        if !item.enable { StateBadge(text: "Uit", color: .gray) }
                        else if broken.contains(item.id) { StateBadge(text: "Werkt niet", color: .red) }
                        else if paused.contains(item.id) { StateBadge(text: "Tijdelijk overgeslagen", color: .orange) }
                        else { StateBadge(text: tested ? "Werkt" : "Aan", color: .green) }
                    }
                }
                if hasLoaded && items.isEmpty { Text("Je hebt nog geen zoekbronnen.").foregroundStyle(.secondary) }
            }
            Section {
                Button { Task { await test() } } label: {
                    HStack { Label(isTesting ? "Testen…" : "Test alle zoekbronnen", systemImage: "checkmark.seal"); Spacer(); if isTesting { ProgressView() } }
                }
                .disabled(isTesting || items.isEmpty)
                Button {
                    if let url = services.baseURL(.prowlarr, store) { web = WebTarget(title: store.containers.first(where: Service.prowlarr.matches)?.name ?? "prowlarr", url: url) }
                } label: { Label("Zoekbron toevoegen of aanpassen", systemImage: "plus") }
            }
            if !notes.isEmpty { Section("Meldingen") { ForEach(notes, id: \.self) { Text($0).font(.subheadline) } } }
        }
        .overlay { if !hasLoaded && error == nil { ProgressView() } }
        .refreshable { await load() }
        .task(id: services.baseURL(.prowlarr, store)) { await load() }
    }

    private func load() async {
        guard let client = services.prowlarr(store) else { return }
        do {
            items = try await client.indexers()
            paused = (try? await client.paused()) ?? []
            notes = ((try? await client.health()) ?? []).compactMap(\.message)
            error = nil
            hasLoaded = true
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func test() async {
        guard let client = services.prowlarr(store) else { return }
        isTesting = true
        defer { isTesting = false }
        do { broken = try await client.testAll(); tested = true } catch { store.show("Zoekbronnen", error) }
        await load()
    }
}

// MARK: Scrutiny

struct DriveHealthView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var drives: [DriveHealth] = []
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var web: WebTarget?

    var body: some View {
        Group {
            if services.baseURL(.scrutiny, store) == nil { ServiceUnavailable(service: .scrutiny) } else { list }
        }
        .navigationTitle("Schijfgezondheid")
        .navigationDestination(item: $web) { WebScreen(target: $0) }
    }

    private var list: some View {
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
            ForEach(drives) { d in
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(d.model.isEmpty ? d.name : d.model).font(.body.weight(.semibold))
                            Spacer()
                            StateBadge(text: d.isHealthy ? "Gezond" : "Let op", color: d.isHealthy ? .green : .red)
                        }
                        Text([d.name, Format.bytes(d.capacity)].joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                        if !d.isHealthy { Text("Deze schijf meldt problemen. Zorg voor een goede back-up en bekijk de details.").font(.subheadline) }
                    }
                    if let t = d.temperature { LabeledContent("Temperatuur", value: "\(t) °C") }
                    if let age = d.age { LabeledContent("Leeftijd", value: age) }
                    if let checked = d.checked { LabeledContent("Laatste controle", value: checked.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "nl_NL")))) }
                }
            }
            if hasLoaded {
                Button {
                    if let url = services.baseURL(.scrutiny, store) { web = WebTarget(title: store.containers.first(where: Service.scrutiny.matches)?.name ?? "scrutiny", url: url) }
                } label: { Label("Alle details", systemImage: "chart.xyaxis.line") }
            }
        }
        .overlay { if !hasLoaded && error == nil { ProgressView() } }
        .refreshable { await load() }
        .task(id: services.baseURL(.scrutiny, store)) { await load() }
    }

    private func load() async {
        guard let url = services.baseURL(.scrutiny, store) else { return }
        do { drives = try await Scrutiny(base: url).drives(); error = nil; hasLoaded = true }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
