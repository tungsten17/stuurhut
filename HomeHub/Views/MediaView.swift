import SwiftUI

struct MediaView: View {
    @Environment(\.hasSidebar) private var isWide
    @Environment(Router.self) private var router
    var body: some View {
        @Bindable var router = router
        NavigationStack {
            Group {
                switch router.mediaSection {
                case .discover: DiscoverView()
                case .agenda: AgendaView()
                case .watch: JellyfinView()
                case .books: BooksView()
                case .downloads: DownloadsView()
                case .requests: RequestsView()
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                SectionBar(selection: $router.mediaSection)
            }
            .navigationTitle("Media").scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar).toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarLeading) { if !isWide { Button("Menu", systemImage: "line.3.horizontal.decrease") { router.isMenuOpen = true } } } }
            .background { PageBackground() }
            .rootPage(.media)
            .navigationDestination(for: Book.self) { BookDetailView(book: $0) }
            .navigationDestination(for: MediaItem.self) { MediaDetailView(id: $0.tmdbID, isTV: $0.isTV, title: $0.displayTitle) }
        }
    }
}

/// Onderdelen van Media. Schuif opzij, zodat namen nooit worden afgekapt.
private struct SectionBar: View {
    @Binding var selection: MediaSection
    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MediaSection.allCases, id: \.self) { section in
                        let isOn = section == selection
                        Button { selection = section } label: {
                            Text(section.rawValue).font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isOn ? Color(uiColor: Theme.hex("0A1650")) : .white)
                                .padding(.horizontal, 16).frame(height: 40)
                                .background(isOn ? Color(uiColor: Theme.hex("F3F6FF")) : .white.opacity(0.14), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .id(section)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 18)
            }
            .background { UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous).fill(Theme.header()).padding(.top, -400).clipped().ignoresSafeArea(edges: .top) }
            .onChange(of: selection, initial: true) { _, new in withAnimation { scroll.scrollTo(new, anchor: .center) } }
        }
    }
}

// MARK: Ontdekken

private struct Shelf: Identifiable { let title: String; let items: [MediaItem]; var id: String { title } }

struct DiscoverView: View {
    @Environment(Router.self) private var router
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var shelves: [Shelf] = []
    @State private var results: [MediaItem] = []
    @State var search = ""
    @State private var kind = Kind.all
    @State private var books: [Book] = []
    @State private var error: String?
    @State private var isLoading = true
    enum Kind: String, CaseIterable { case all = "Alles", films = "Films", series = "Series", books = "Boeken" }
    private var hasBooks: Bool { services.secrets[.calibre] != nil || services.secrets[.bindery] != nil }
    private var shown: [MediaItem] { results.filter { kind == .all || (kind == .series) == $0.isTV } }

    var body: some View {
        if services.secrets[.seerr] == nil {
            ConnectPrompt(service: .seerr, text: "Dan kun je hier films en series zoeken, aanbevelingen bekijken en ze aanvragen.")
        } else if services.baseURL(.seerr, store) == nil {
            ServiceUnavailable(service: .seerr).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                if let error {
                    ContentUnavailableView { Label("Seerr werkt niet", systemImage: "exclamationmark.triangle") } description: { Text(error) } actions: {
                        Button("Probeer opnieuw") { Task { await load() } }
                    }
                } else if !search.isEmpty {
                    VStack(alignment: .leading, spacing: 26) {
                        Picker("Soort", selection: $kind) {
                            ForEach(Kind.allCases.filter { $0 != .books || hasBooks }, id: \.self) { Text($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        if kind != .books {
                            MediaBlock(title: kind == .all ? "Films en series" : kind.rawValue) {
                                if shown.isEmpty { Text(isLoading ? "Zoeken…" : "Niets gevonden.").foregroundStyle(.secondary) }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 18) {
                                    // Bij Alles blijven de boeken zo zonder lang scrollen in beeld.
                                    ForEach(kind == .all && hasBooks ? Array(shown.prefix(6)) : shown) { item in NavigationLink(value: item) { PosterCard(item: item) }.buttonStyle(.plain) }
                                }
                                if kind == .all, hasBooks, shown.count > 6 {
                                    HStack {
                                        Button("Alle films") { kind = .films }
                                        Button("Alle series") { kind = .series }
                                    }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule).font(.subheadline)
                                }
                            }
                        }
                        // Blijft bestaan bij het wisselen, zodat een lopende aanvraag zichtbaar blijft.
                        if hasBooks {
                            BookResults(search: search, isCompact: kind == .all)
                                .frame(maxHeight: kind == .all || kind == .books ? nil : 0).clipped()
                                .opacity(kind == .all || kind == .books ? 1 : 0)
                                .accessibilityHidden(kind == .films || kind == .series)
                        }
                    }
                    .padding()
                } else {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        ForEach(shelves) { shelf in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(shelf.title).font(.title3.weight(.semibold)).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(alignment: .top, spacing: 12) {
                                        ForEach(shelf.items) { item in NavigationLink(value: item) { PosterCard(item: item).frame(width: 118) }.buttonStyle(.plain) }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }
                        if !books.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Nieuw in je boeken").font(.title3.weight(.semibold)).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(alignment: .top, spacing: 14) { ForEach(books) { BookCard(book: $0).frame(width: 112) } }.padding(.horizontal)
                                }
                                .scrollClipDisabled()
                            }
                        }
                    }
                    .padding(.vertical)
                }
            }
            .overlay { if isLoading && search.isEmpty && shelves.isEmpty && error == nil { ProgressView() } }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: hasBooks ? "Zoek films, series en boeken" : "Zoek een film of serie")
            .refreshable { await load() }
            .task(id: services.baseURL(.calibre, store)) { books = Array(((try? await services.calibre(store)?.page(CalibreWeb.recent).books) ?? []).prefix(20)) }
            .task(id: services.baseURL(.seerr, store)) { if shelves.isEmpty { await load() } }
            .task(id: search) { await find() }
            .onChange(of: router.discoverSearch, initial: true) { _, text in if let text { search = text; router.discoverSearch = nil } }
        }
    }

    private func load() async {
        guard let client = services.seerr(store) else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            // De eerste rij controleert meteen de verbinding; de rest mag ontbreken.
            let trending = try await client.list("/discover/trending")
            async let films = try? client.list("/discover/movies")
            async let series = try? client.list("/discover/tv")
            async let soon = try? client.list("/discover/movies/upcoming")
            async let personal = recommended(client)
            var all: [Shelf] = []
            if let personal = await personal { all.append(personal) }
            all.append(Shelf(title: "Nu populair", items: trending))
            all.append(Shelf(title: "Films", items: await films ?? []))
            all.append(Shelf(title: "Series", items: await series ?? []))
            all.append(Shelf(title: "Binnenkort", items: await soon ?? []))
            shelves = all.filter { !$0.items.isEmpty }
            error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    /// Aanbevelingen op basis van je laatste aanvraag.
    private func recommended(_ client: Seerr) async -> Shelf? {
        guard let last = try? await client.requests().first(where: { $0.media?.tmdbId != nil }), let id = last.media?.tmdbId,
              let items = try? await client.recommendations(id, tv: last.isTV), !items.isEmpty,
              let details = try? await client.details(id, tv: last.isTV) else { return nil }
        return Shelf(title: "Omdat je \(details.displayTitle) aanvroeg", items: items)
    }

    private func find() async {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let client = services.seerr(store) else { results = []; return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let found = try await client.search(text)
            if !Task.isCancelled { results = found; error = nil }
        } catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

struct Poster: View {
    let url: URL?
    let title: String
    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else {
                ZStack {
                    Theme.accent.opacity(0.14)
                    Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(6)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .aspectRatio(2 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct PosterCard: View {
    let item: MediaItem
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Poster(url: item.poster, title: item.displayTitle)
                .overlay(alignment: .topTrailing) {
                    if let status = item.mediaInfo?.status, let label = MediaStatus.label(status) {
                        Image(systemName: status == 5 ? "checkmark.circle.fill" : status == 4 ? "circle.lefthalf.filled" : "clock.fill")
                            .foregroundStyle(.white, status >= 4 ? Color.green : Color.orange).font(.title3).padding(6).accessibilityLabel(label)
                    }
                }
            Text(item.displayTitle).font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
            Text([item.isTV ? "Serie" : "Film", item.year].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

struct MediaDetailView: View {
    let id: Int
    let isTV: Bool
    let title: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var details: MediaDetails?
    @State private var similar: [MediaItem] = []
    @State private var error: String?
    @State private var chosen: Set<Int> = []
    @State private var isSending = false
    @State private var confirm = false

    /// Seizoenen die nog niet zijn aangevraagd of aanwezig zijn.
    private var openSeasons: [MediaDetails.Season] {
        let taken = Set((details?.mediaInfo?.seasons ?? []).filter { (2...5).contains($0.status ?? 1) }.map(\.seasonNumber))
        return (details?.seasons ?? []).filter { $0.seasonNumber > 0 && !taken.contains($0.seasonNumber) }
    }
    private var canRequest: Bool {
        guard let details else { return false }
        if isTV { return !openSeasons.isEmpty }
        return !(2...5).contains(details.mediaInfo?.status ?? 1)
    }

    var body: some View {
        ScrollView {
            if let details { content(details) }
            else if let error { ContentUnavailableView("Laden lukt niet", systemImage: "exclamationmark.triangle", description: Text(error)) }
            else { ProgressView().padding(.top, 120) }
        }
        .pageTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: services.baseURL(.seerr, store)) { await load() }
    }

    @ViewBuilder private func content(_ d: MediaDetails) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            AsyncImage(url: MediaImage.url(d.backdropPath, width: "w780")) { $0.resizable().scaledToFill() } placeholder: { Theme.accent.opacity(0.14) }
                .frame(height: 200).frame(maxWidth: .infinity).clipped()
            HStack(alignment: .top, spacing: 16) {
                Poster(url: MediaImage.url(d.posterPath, width: "w342"), title: d.displayTitle).frame(width: 110)
                VStack(alignment: .leading, spacing: 6) {
                    Text(d.displayTitle).font(.title2.weight(.bold))
                    Text(facts(d)).font(.subheadline).foregroundStyle(.secondary)
                    if let vote = d.voteAverage, vote > 0 {
                        Label(String(format: "%.1f", vote).replacingOccurrences(of: ".", with: ","), systemImage: "star.fill").font(.subheadline).foregroundStyle(.orange)
                    }
                    if let label = MediaStatus.label(d.mediaInfo?.status) {
                        StateBadge(text: label, color: (d.mediaInfo?.status ?? 0) >= 4 ? .green : .orange)
                    }
                }
            }
            .padding(.horizontal)
            if canRequest { requestBox.padding(.horizontal) }
            if let text = d.overview, !text.isEmpty { Text(text).padding(.horizontal) }
            if !similar.isEmpty {
                Text("Aanbevolen").font(.title3.weight(.semibold)).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(similar) { item in NavigationLink(value: item) { PosterCard(item: item).frame(width: 118) }.buttonStyle(.plain) }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .padding(.bottom, 24)
    }

    @ViewBuilder private var requestBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isTV {
                Text("Kies seizoenen").font(.headline)
                ForEach(openSeasons) { season in
                    Toggle(isOn: Binding(get: { chosen.contains(season.seasonNumber) },
                                         set: { if $0 { chosen.insert(season.seasonNumber) } else { chosen.remove(season.seasonNumber) } })) {
                        VStack(alignment: .leading) {
                            Text("Seizoen \(season.seasonNumber)")
                            if let count = season.episodeCount { Text(count == 1 ? "1 aflevering" : "\(count) afleveringen").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            Button { confirm = true } label: {
                Group { if isSending { ProgressView() } else { Label("Vraag aan", systemImage: "plus") } }.frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent)
            .disabled(isSending || (isTV && chosen.isEmpty))
        }
        .confirmationDialog("\(title) aanvragen?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Vraag aan") { Task { await send() } }
        } message: { Text("Seerr kan de download direct starten.") }
    }

    private func facts(_ d: MediaDetails) -> String {
        var parts = [String((d.releaseDate ?? d.firstAirDate ?? "").prefix(4))]
        if let minutes = d.runtime, minutes > 0 { parts.append("\(minutes) min") }
        parts.append((d.genres ?? []).prefix(2).map(\.name).joined(separator: ", "))
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load() async {
        guard let client = services.seerr(store) else { return }
        do {
            let loaded = try await client.details(id, tv: isTV)
            details = loaded
            error = nil
            if isTV && chosen.isEmpty, let latest = openSeasons.last { chosen = [latest.seasonNumber] }
            if similar.isEmpty { similar = (try? await client.recommendations(id, tv: isTV)) ?? [] }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func send() async {
        guard let client = services.seerr(store) else { return }
        isSending = true
        defer { isSending = false }
        do { try await client.request(id, tv: isTV, seasons: Array(chosen)) } catch { store.show(title, error) }
        chosen = []
        await load()
    }
}

// MARK: Downloads

struct TorrentRow: View {
    let torrent: Torrent
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(torrent.name).font(.subheadline.weight(.medium)).lineLimit(2)
            ProgressView(value: min(max(torrent.progress, 0), 1)).tint(torrent.hasProblem ? .red : torrent.isDone ? .green : torrent.isStopped ? .gray : Theme.barBlue)
            HStack {
                Text(torrent.stateLabel).foregroundStyle(torrent.hasProblem ? .red : .secondary)
                Spacer()
                if torrent.isDownloading { Text([Optional("\(Format.bytes(torrent.dlspeed))/s"), torrent.timeLeft].compactMap { $0 }.joined(separator: " · ")) }
                else if torrent.isDone && torrent.upspeed > 0 { Text("↑ \(Format.bytes(torrent.upspeed))/s") }
                Text(torrent.isDone ? Format.bytes(torrent.size) : Format.percent(floor(torrent.progress * 100)))
            }
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

private struct DownloadsView: View {
    private enum Filter: String, CaseIterable { case all = "Alle", active = "Bezig", done = "Klaar", stopped = "Gestopt" }
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var list: [Torrent] = []
    @State private var info: TransferInfo?
    @State private var isSlow = false
    @State private var needsLogin = false
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var filter = Filter.all
    @State private var deleting: Torrent?
    @State private var showAdd = false

    private var shown: [Torrent] {
        switch filter {
        case .all: return list
        case .active: return list.filter(\.isDownloading)
        case .done: return list.filter(\.isDone)
        case .stopped: return list.filter { $0.isStopped && !$0.isDone }
        }
    }

    var body: some View {
        if needsLogin {
            ConnectPrompt(service: .qbittorrent, text: "qBittorrent vraagt om een wachtwoord. Vul het in om je downloads te zien.")
                .onChange(of: services.secrets[.qbittorrent]) { _, _ in needsLogin = false }
        } else if services.baseURL(.qbittorrent, store) == nil {
            ServiceUnavailable(service: .qbittorrent).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                if let info {
                    Section {
                        HStack {
                            speed("arrow.down", info.dl_info_speed)
                            Spacer()
                            speed("arrow.up", info.up_info_speed)
                            Spacer()
                            if info.connection_status == "disconnected" { StateBadge(text: "Geen verbinding", color: .red) }
                            else { StateBadge(text: "Verbonden", color: info.connection_status == "firewalled" ? .orange : .green) }
                        }
                        Toggle("Beperk snelheid", isOn: Binding(get: { isSlow }, set: { _ in act { try await $0.toggleSlow() } }))
                    }
                }
                Section {
                    Picker("Toon", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
                    ForEach(shown) { torrent in
                        TorrentRow(torrent: torrent)
                            .contextMenu { menu(torrent) }
                            .swipeActions(allowsFullSwipe: false) {
                                Button("Verwijder", role: .destructive) { deleting = torrent }.tint(.red)
                                if torrent.isStopped { Button("Start") { act { try await $0.start([torrent.hash]) } }.tint(.green) }
                                else { Button("Stop") { act { try await $0.stop([torrent.hash]) } }.tint(.orange) }
                            }
                    }
                    if hasLoaded && shown.isEmpty && error == nil { Text("Geen downloads").foregroundStyle(.secondary) }
                }
            }
            .overlay { if !hasLoaded && error == nil { ProgressView() } }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button { act { try await $0.start(["all"]) } } label: { Label("Start alles", systemImage: "play") }
                        Button { act { try await $0.stop(["all"]) } } label: { Label("Stop alles", systemImage: "stop") }
                    } label: { Label("Meer", systemImage: "ellipsis.circle") }
                    Button { showAdd = true } label: { Label("Voeg toe", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $showAdd) { NavigationStack { AddTorrentView { await load() } }.lockable() }
            .confirmationDialog("Download verwijderen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { t in
                Button("Verwijder uit de lijst") { act { try await $0.delete(t.hash, withFiles: false) } }
                Button("Verwijder met bestanden", role: .destructive) { act { try await $0.delete(t.hash, withFiles: true) } }
            } message: { t in Text("\(t.name)\n\nVerwijder je ook de bestanden, dan kun je dat niet ongedaan maken.") }
            .refreshable { await load() }
            .task(id: services.baseURL(.qbittorrent, store)) { await poll(every: 3) { await load() } }
        }
    }

    @ViewBuilder private func menu(_ t: Torrent) -> some View {
        if t.isStopped { Button { act { try await $0.start([t.hash]) } } label: { Label("Start", systemImage: "play") } }
        else { Button { act { try await $0.stop([t.hash]) } } label: { Label("Stop", systemImage: "stop") } }
        Button { act { try await $0.recheck(t.hash) } } label: { Label("Controleer bestanden", systemImage: "checkmark.shield") }
        Button(role: .destructive) { deleting = t } label: { Label("Verwijder", systemImage: "trash") }
    }

    private func speed(_ icon: String, _ value: Double) -> some View {
        Label("\(Format.bytes(value))/s", systemImage: icon).font(.headline).monospacedDigit()
    }

    private func load() async {
        guard let client = services.qbittorrent(store) else { return }
        do {
            let torrents = try await client.torrents()
            info = try await client.transfer()
            isSlow = try await client.isSlow()
            list = torrents
            hasLoaded = true
            error = nil
        } catch is CancellationError {}
        catch let e as ServiceError where e == .unauthorized("qBittorrent") { needsLogin = true }
        catch { self.error = error.localizedDescription }
    }

    private func act(_ work: @escaping (QBittorrent) async throws -> Void) {
        guard let client = services.qbittorrent(store) else { return }
        Task {
            do { try await work(client) } catch { store.show("qBittorrent", error) }
            try? await Task.sleep(for: .milliseconds(400))
            await load()
        }
    }
}

private struct AddTorrentView: View {
    let onAdd: () async -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var category = ""
    @State private var categories: [String] = []
    @State private var error: String?
    @State private var isAdding = false

    var body: some View {
        Form {
            Section {
                TextField("Magneetlink of webadres", text: $link, axis: .vertical).lineLimit(2...6).textInputAutocapitalization(.never).autocorrectionDisabled()
                PasteButton(payloadType: String.self) { link = $0.first ?? link }
            }
            if !categories.isEmpty {
                Picker("Categorie", selection: $category) {
                    Text("Geen").tag("")
                    ForEach(categories, id: \.self) { Text($0) }
                }
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
        }
        .pageTitle("Download toevoegen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Voeg toe") { Task { await add() } }.disabled(isAdding || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .task { categories = (try? await services.qbittorrent(store)?.categories()) ?? [] }
    }

    private func add() async {
        guard let client = services.qbittorrent(store) else { return }
        isAdding = true
        defer { isAdding = false }
        do {
            try await client.add(link.trimmingCharacters(in: .whitespacesAndNewlines), category: category)
            await onAdd()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: Aanvragen

private struct RequestsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var list: [MediaRequest] = []
    @State private var details: [Int: MediaDetails] = [:]
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var deleting: MediaRequest?

    var body: some View {
        if services.secrets[.seerr] == nil {
            ConnectPrompt(service: .seerr, text: "Dan zie je hier de aanvragen voor films en series.")
        } else if services.baseURL(.seerr, store) == nil {
            ServiceUnavailable(service: .seerr).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                ForEach(list) { r in row(r) }
            }
            .overlay {
                if !hasLoaded && error == nil { ProgressView() }
                else if hasLoaded && list.isEmpty { ContentUnavailableView("Nog geen aanvragen", systemImage: "tray") }
            }
            .confirmationDialog("Aanvraag verwijderen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { r in
                Button("Verwijder aanvraag", role: .destructive) { act { try await $0.deleteRequest(r.id) } }
            } message: { _ in Text("Bestanden die al zijn gedownload blijven staan.") }
            .refreshable { await load() }
            .task(id: services.baseURL(.seerr, store)) { await load() }
        }
    }

    private func row(_ r: MediaRequest) -> some View {
        let d = details[r.id]
        return VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                if let tmdb = r.media?.tmdbId { MediaDetailView(id: tmdb, isTV: r.isTV, title: d?.displayTitle ?? "Details") }
            } label: {
                HStack(spacing: 12) {
                    Poster(url: MediaImage.url(d?.posterPath, width: "w185"), title: "").frame(width: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(d?.displayTitle ?? (r.isTV ? "Serie" : "Film")).font(.body.weight(.medium)).lineLimit(2)
                        StateBadge(text: r.statusLabel, color: r.status == 1 ? .orange : r.status >= 3 ? .red : r.media?.status == 5 ? .green : Theme.barBlue)
                        if let user = r.requestedBy?.displayName { Text("Door \(user)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            if r.status == 1 {
                HStack {
                    Button("Keur goed") { act { try await $0.decide(r.id, approve: true) } }.buttonStyle(.borderedProminent).tint(Theme.accent)
                    Button("Wijs af") { act { try await $0.decide(r.id, approve: false) } }.buttonStyle(.bordered)
                }
            }
        }
        .swipeActions(allowsFullSwipe: false) { Button("Verwijder", role: .destructive) { deleting = r }.tint(.red) }
    }

    private func load() async {
        guard let client = services.seerr(store) else { return }
        do {
            let requests = try await client.requests()
            list = requests
            hasLoaded = true
            error = nil
            for r in requests where details[r.id] == nil {
                guard let id = r.media?.tmdbId, !Task.isCancelled else { continue }
                if let d = try? await client.details(id, tv: r.isTV) { details[r.id] = d }
            }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func act(_ work: @escaping (Seerr) async throws -> Void) {
        guard let client = services.seerr(store) else { return }
        Task {
            do { try await work(client) } catch { store.show("Seerr", error) }
            await load()
        }
    }
}
