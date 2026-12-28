import SwiftUI

/// Kaart met een kop, voor het startscherm.
struct Panel<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(title).font(.title3.weight(.semibold)); Spacer(); trailing.font(.subheadline) }
            content.frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }
}

// MARK: Pakketjes en back-ups

struct ParcelsPanel: View {
    let parcels: [Parcel]
    var body: some View {
        if !parcels.isEmpty {
            Panel(title: "Pakketjes") {} content: {
                VStack(spacing: 0) {
                    ForEach(parcels) { p in
                        HStack(spacing: 14) {
                            Image(systemName: p.isDelivered ? "checkmark" : p.needsPickup ? "storefront" : "shippingbox.fill")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 36, height: 36)
                                .background((p.isDelivered ? Color.green : .orange).gradient, in: Circle()).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.body.weight(.medium)).lineLimit(1)
                                Text(p.from == nil || p.isDelivered ? p.when() : "\(p.when()) · \(p.status)").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 6)
                            Text(p.carrier).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(14)
                        if p.id != parcels.last?.id { Divider().padding(.leading, 64) }
                    }
                }
            }
        }
    }
}

struct BackupsPanel: View {
    let backups: [Backup]
    var body: some View {
        if !backups.isEmpty {
            Panel(title: "Back-ups") {} content: {
                VStack(spacing: 0) {
                    ForEach(backups) { b in
                        HStack(spacing: 12) {
                            Image(systemName: b.isFine() ? "checkmark.shield.fill" : "exclamationmark.shield.fill").font(.title3).foregroundStyle(b.isFine() ? Color.green : .orange).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.name).font(.body.weight(.medium))
                                Text(text(b)).font(.subheadline).foregroundStyle(b.isFine() ? Color.secondary : .orange)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .accessibilityElement(children: .combine)
                        if b.id != backups.last?.id { Divider().padding(.leading, 54) }
                    }
                }
            }
        }
    }
    private func text(_ b: Backup) -> String {
        guard let date = b.date else { return "Nog geen geslaagde back-up" }
        let when = "\(Format.day(date)) \(date.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))"
        return !b.succeeded ? "Mislukt · \(when)" : b.isFine() ? when : "\(when) · te lang geleden"
    }
}

/// Haalt op wat Home Assistant en Unraid weten over pakketjes en back-ups.
@MainActor @Observable
final class HomeStatus {
    private(set) var parcels: [Parcel] = []
    private(set) var backups: [Backup] = []

    func load(_ store: ServerStore, _ services: ServicesStore) async {
        var found: [Backup] = []
        if let states = try? await services.homeAssistant?.states() {
            parcels = Parcel.all(in: states)
            if let backup = Backup.homeAssistant(states) { found.append(backup) }
        } else { found += backups.filter { $0.name == "Home Assistant" } }
        if let server = await server(store) { found.insert(server, at: 0) }
        if !Task.isCancelled { backups = found }
    }

    /// Eerst het logboek, want dat is het nauwkeurigst. Na een herstart is dat leeg en gelden de meldingen.
    private func server(_ store: ServerStore) async -> Backup? {
        var all: [Backup] = []
        if let reply: LogFilesReply = try? await store.fetch(Q.logFiles) {
            for file in reply.logFiles where file.name.range(of: "back-?_?up", options: [.regularExpression, .caseInsensitive]) != nil && file.size > 0 {
                if let log: LogFileReply = try? await store.fetch(Q.logFile, ["path": .string(file.path), "lines": .number(20)]), let backup = Backup.log(log.logFile.content) { all.append(backup) }
            }
        }
        for type in ["UNREAD", "ARCHIVE"] {
            let filter: [String: JSONValue] = ["type": .string(type), "offset": .number(0), "limit": .number(100)]
            if let reply: NotificationsReply = try? await store.fetch(Q.notifications, ["filter": .object(filter)]), let backup = Backup.server(reply.notifications.list) { all.append(backup) }
        }
        return all.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }
}

struct RecentDocumentsPanel: View {
    let open: () -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var documents: [PaperlessDocument] = []
    @State private var catalog = PaperlessCatalog()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !documents.isEmpty {
                HStack { Text("Nieuwe documenten").font(.title3.weight(.semibold)); Spacer(); Button("Alles", action: open).font(.subheadline) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(documents) { d in
                            NavigationLink { DocumentView(document: d, catalog: $catalog) { await load() } } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    DocumentThumbnail(id: d.id).frame(width: 104, height: 140)
                                    Text(d.title).font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                                }
                                .frame(width: 104, alignment: .leading)
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .task(id: services.baseURL(.paperless, store)) { await load() }
    }
    private func load() async {
        guard let client = services.paperless(store) else { return }
        if let list = try? await client.documents() { documents = Array(list.prefix(8)) }
        if let fresh = try? await client.catalog() { catalog = fresh }
    }
}

// MARK: Start aanpassen

struct LayoutEditor: View {
    @Binding var layout: StartLayout
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(layout.parts, id: \.self) { part in
                    Toggle(part.title, isOn: Binding(get: { !layout.hidden.contains(part) }, set: { on in if on { layout.hidden.remove(part) } else { layout.hidden.insert(part) } }))
                }
                .onMove { layout.parts.move(fromOffsets: $0, toOffset: $1) }
            } header: { Text("Onderdelen") } footer: { Text("Sleep om de volgorde te veranderen.") }
            if !layout.favorites.isEmpty {
                Section("Favorieten") {
                    ForEach(layout.favorites, id: \.self) { Text($0) }
                        .onMove { layout.favorites.move(fromOffsets: $0, toOffset: $1) }
                }
            }
            Section {
                ForEach(store.webApps) { c in
                    HStack(spacing: 12) {
                        ContainerIcon(container: c, size: 32)
                        Text(c.name).foregroundStyle(layout.hiddenApps.contains(c.name) ? .secondary : .primary)
                        Spacer()
                        let isFavorite = layout.favorites.contains(c.name), isHidden = layout.hiddenApps.contains(c.name)
                        Button { layout.toggleFavorite(c.name) } label: { Image(systemName: isFavorite ? "star.fill" : "star").foregroundStyle(isFavorite ? Color.yellow : .secondary).frame(width: 40, height: 40) }
                            .accessibilityLabel(isFavorite ? "Verwijder uit favorieten" : "Maak favoriet")
                        Button { layout.toggleHidden(c.name) } label: { Image(systemName: isHidden ? "eye.slash" : "eye").foregroundStyle(isHidden ? Color.orange : .secondary).frame(width: 40, height: 40) }
                            .accessibilityLabel(isHidden ? "Toon op Start" : "Verberg op Start")
                    }
                    .buttonStyle(.borderless)
                }
            } header: { Text("Apps") } footer: { Text("Een ster zet een app vooraan. Het oog verbergt hem op Start; bij Docker blijft hij staan.") }
            Button("Zet alles terug") { layout = StartLayout() }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Start aanpassen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gereed") { dismiss() } } }
    }
}

// MARK: Overal zoeken

struct GlobalResults: View {
    let search: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @AppStorage("unraidPages") private var saved = ""
    @State private var documents: [PaperlessDocument] = []
    @State private var catalog = PaperlessCatalog()
    @State private var media: [MediaItem] = []
    @State private var books: [Book] = []
    @State private var isSearching = false

    private var text: String { search.trimmingCharacters(in: .whitespaces) }
    private var containers: [Container] { store.containers.filter { $0.name.localizedCaseInsensitiveContains(text) } }
    private var pages: [(title: String, icon: String, path: String)] {
        let own = UnraidPagesView.all.map { (title: $0.title, icon: $0.icon, path: $0.path) }
        let known = Set(own.map(\.path))
        let more = UnraidPage.parse(saved).filter { !known.contains($0.path) }.map { (title: $0.title, icon: "puzzlepiece.extension", path: $0.path) }
        return Array((own + more).filter { $0.title.localizedCaseInsensitiveContains(text) }.prefix(6))
    }
    private var homePages: [HAPage] { services.isConfigured(.homeAssistant) ? Array(HAPage.all.filter { $0.title.localizedCaseInsensitiveContains(text) }.prefix(4)) : [] }
    private var isEmpty: Bool { documents.isEmpty && media.isEmpty && books.isEmpty && containers.isEmpty && pages.isEmpty && homePages.isEmpty }

    var body: some View {
        List {
            if !containers.isEmpty {
                Section("Containers") {
                    ForEach(containers.prefix(6)) { c in
                        NavigationLink { ContainerView(name: c.name) } label: { HStack(spacing: 12) { ContainerIcon(container: c, size: 32); Text(c.name); Spacer(); StateBadge(text: c.stateLabel, color: c.color) } }
                    }
                }
            }
            if !documents.isEmpty {
                Section("Documenten") {
                    ForEach(documents) { d in
                        NavigationLink { DocumentView(document: d, catalog: $catalog) {} } label: {
                            HStack(spacing: 12) {
                                DocumentThumbnail(id: d.id).frame(width: 34, height: 46)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.title).lineLimit(2)
                                    Text([catalog.name(.correspondents, d.correspondent), DocumentsView.date(d.day)].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if !media.isEmpty {
                Section("Films en series") {
                    ForEach(media) { m in
                        NavigationLink { MediaDetailView(id: m.tmdbID, isTV: m.isTV, title: m.displayTitle) } label: {
                            line(m.displayTitle, [m.isTV ? "Serie" : "Film", m.year, MediaStatus.label(m.mediaInfo?.status) ?? ""]) { Poster(url: m.poster, title: "") }
                        }
                    }
                }
            }
            if !books.isEmpty {
                Section("Boeken in je bibliotheek") {
                    ForEach(books) { b in NavigationLink { BookDetailView(book: b) } label: { line(b.title, [b.author]) { BookCover(book: b) } } }
                }
            }
            if services.secrets[.seerr] != nil || services.secrets[.bindery] != nil {
                Section {
                    Button { router.discoverSearch = text; router.mediaSection = .discover; router.tab = .media } label: { RowLabel("Zoek \(text) in Media", systemImage: "play.rectangle.on.rectangle", opensPage: true) }
                }
            }
            if !pages.isEmpty || !homePages.isEmpty {
                Section("Instellingen") {
                    ForEach(pages, id: \.path) { p in NavigationLink { GUIScreen(task: .page(p.path), title: p.title) } label: { RowLabel(p.title, systemImage: p.icon) } }
                    ForEach(homePages) { p in NavigationLink { HAWebScreen(page: p) } label: { RowLabel("\(p.title) (Home Assistant)", systemImage: p.icon) } }
                }
            }
        }
        .overlay { if isEmpty { if isSearching { ProgressView() } else { ContentUnavailableView.search(text: text) } } }
        .task(id: text) { await find() }
    }

    private func line<Picture: View>(_ title: String, _ facts: [String], @ViewBuilder _ picture: () -> Picture) -> some View {
        HStack(spacing: 12) {
            picture().frame(width: 34, height: 51)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2)
                Text(facts.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func find() async {
        guard text.count > 1 else { documents = []; media = []; books = []; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let query = text
        async let d = services.paperless(store)?.documents(search: query)
        async let m = services.seerr(store)?.search(query)
        async let b = services.calibre(store)?.search(query).books
        let found = ((try? await d) ?? [], (try? await m) ?? [], (try? await b) ?? [])
        guard !Task.isCancelled else { return }
        documents = Array(found.0.prefix(6))
        media = Array(found.1.prefix(6))
        books = Array(found.2.prefix(6))
        isSearching = false
        if !documents.isEmpty, catalog.correspondents.isEmpty, let fresh = try? await services.paperless(store)?.catalog() { catalog = fresh }
    }
}

// MARK: Opruimhulp

struct CleanupView: View {
    private enum Age: String, CaseIterable { case all = "Alles", half = "6 maanden", year = "1 jaar", never = "Nooit" }
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var items: [StoredMedia] = []
    @State private var knowsHistory = false
    @State private var age = Age.half
    @State private var chosen: Set<String> = []
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var confirm = false
    @State private var isDeleting = false

    private var connected: [Service] { [.radarr, .sonarr].filter { services.secrets[$0] != nil } }
    private var shown: [StoredMedia] {
        items.filter { item in
            let last = item.watched ?? item.added ?? .distantPast
            switch knowsHistory ? age : .all {
            case .all: return true
            case .half: return last < Date().addingTimeInterval(-182 * 86400)
            case .year: return last < Date().addingTimeInterval(-365 * 86400)
            case .never: return item.watched == nil
            }
        }
    }
    private var selected: [StoredMedia] { shown.filter { chosen.contains($0.id) } }

    var body: some View {
        Group {
            if connected.isEmpty { ConnectPrompt(service: .radarr, text: "Dan zie je welke films en series veel ruimte innemen. Voor series koppel je Sonarr.") }
            else if !connected.contains(where: { services.baseURL($0, store) != nil }) { ServiceUnavailable(service: connected[0]) }
            else { list }
        }
        .navigationTitle("Opruimen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
            if knowsHistory {
                Section {
                    Picker("Niet bekeken in", selection: $age) { ForEach(Age.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                } header: { Text("Niet bekeken in") }
            } else if hasLoaded && services.secrets[.jellyfin] == nil {
                Text("Koppel Jellyfin om te zien wat je lang niet hebt bekeken.").font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                ForEach(shown) { item in
                    Button { if chosen.remove(item.id) == nil { chosen.insert(item.id) } } label: {
                        HStack(spacing: 14) {
                            Image(systemName: chosen.contains(item.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(chosen.contains(item.id) ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).foregroundStyle(Color.primary).lineLimit(2)
                                Text(detail(item)).font(.caption).foregroundStyle(Color.secondary)
                            }
                            Spacer()
                            Text(Format.bytes(item.size)).font(.subheadline).foregroundStyle(Color.secondary).monospacedDigit()
                        }
                    }
                    .accessibilityAddTraits(chosen.contains(item.id) ? .isSelected : [])
                }
            } footer: { if hasLoaded { Text("\(shown.count) titels, samen \(Format.bytes(shown.reduce(0) { $0 + $1.size })). Staat een download nog in qBittorrent, dan komt de ruimte pas vrij als je hem ook daar verwijdert.") } }
        }
        .overlay {
            if !hasLoaded && error == nil { ProgressView() }
            else if hasLoaded && shown.isEmpty { ContentUnavailableView("Niets om op te ruimen", systemImage: "sparkles") }
        }
        .safeAreaInset(edge: .bottom) {
            if !selected.isEmpty {
                Button(role: .destructive) { confirm = true } label: {
                    Text(isDeleting ? "Verwijderen…" : "Verwijder \(selected.count) · \(Format.bytes(selected.reduce(0) { $0 + $1.size }))").font(.body.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red).controlSize(.large).disabled(isDeleting).padding().background(.bar)
            }
        }
        .refreshable { await load() }
        .task(id: connected.map { services.baseURL($0, store)?.absoluteString ?? "" }) { await load() }
        .confirmationDialog(selected.count == 1 ? "\(selected.first?.title ?? "") verwijderen?" : "\(selected.count) titels verwijderen?", isPresented: $confirm, titleVisibility: .visible) {
            let list = selected
            Button("Verwijder van de server", role: .destructive) { Task { await delete(list) } }
        } message: { Text("De bestanden worden echt gewist: \(selected.prefix(5).map(\.title).joined(separator: ", "))\(selected.count > 5 ? " en meer" : ""). Dit kun je niet ongedaan maken, maar je kunt ze later opnieuw aanvragen.") }
    }

    private func detail(_ item: StoredMedia) -> String {
        let kind = item.isTV ? "Serie" : "Film"
        if let watched = item.watched { return "\(kind) · bekeken: \(Format.day(watched).lowercased())" }
        return knowsHistory ? "\(kind) · nooit bekeken" : "\(kind) · toegevoegd: \(item.added.map { Format.day($0).lowercased() } ?? "onbekend")"
    }
    private func load() async {
        var history = WatchHistory(), known = false
        if let client = services.jellyfin(store) {
            do { history = try await client.history(); known = true } catch is CancellationError { return } catch {}
        }
        var found: [StoredMedia] = []
        do {
            for service in connected { if let client = services.arr(service, store) { found += try await client.stored(history) } }
            items = found.sorted { $0.size > $1.size }
            knowsHistory = known
            hasLoaded = true
            error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func delete(_ list: [StoredMedia]) async {
        isDeleting = true
        defer { isDeleting = false }
        for item in list {
            do { try await services.arr(item.isTV ? .sonarr : .radarr, store)?.deleteStored(item.number); chosen.remove(item.id) } catch { store.show(item.title, error); break }
        }
        await load()
    }
}
