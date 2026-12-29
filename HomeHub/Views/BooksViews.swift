import SwiftUI

struct BooksView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var recent: [Book] = []
    @State private var books: [Book] = []
    @State private var next: String?
    @State private var queue: [BookDownload] = []
    @State var search = ""
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var isLoadingMore = false
    @State private var needsLink = false
    @State private var linkBindery = false
    @State private var removing: BookDownload?

    private var hasBindery: Bool { services.secrets[.bindery] != nil }

    var body: some View {
        if services.secrets[.calibre] == nil {
            ConnectPrompt(service: .calibre, text: "Dan zie je hier je boeken met kaft, en kun je ze lezen en delen.")
        } else if services.baseURL(.calibre, store) == nil {
            ServiceUnavailable(service: .calibre).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if search.trimmingCharacters(in: .whitespaces).isEmpty { library } else { BookResults(search: search) }
                }
                .padding().frame(maxWidth: .infinity, alignment: .leading)
            }
            .background { PageBackground() }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek een boek of schrijver")
            .refreshable { await load(); await loadQueue() }
            .task(id: services.baseURL(.calibre, store)) { await load() }
            .task(id: services.baseURL(.bindery, store)) {
                await checkLink()
                await poll(every: 10) { await loadQueue() }
            }
            .sheet(isPresented: $linkBindery) { NavigationStack { ServiceSetupView(service: .bindery, showsClose: true) }.lockable() }
            .confirmationDialog("Download verwijderen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { item in
                Button("Verwijder", role: .destructive) { Task { await remove(item) } }
            } message: { Text("\($0.name) wordt gestopt en het gedownloade bestand verdwijnt.") }
        }
    }

    // MARK: Bibliotheek

    @ViewBuilder private var library: some View {
        if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
        if needsLink { linkCard }
        if !queue.isEmpty {
            MediaBlock(title: "Onderweg") {
                VStack(spacing: 14) { ForEach(queue) { download($0) } }.padding(14).card()
            }
        }
        if !hasLoaded && error == nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
        if hasLoaded && books.isEmpty {
            ContentUnavailableView {
                Label("Nog geen boeken", systemImage: "books.vertical")
            } description: {
                Text(hasBindery ? "Zoek een boek om het op te halen, of zet zelf een boek in Calibre-Web." : "Koppel Bindery om hier boeken te zoeken en op te halen, of zet zelf een boek in Calibre-Web.")
            } actions: { if !hasBindery { Button("Koppel Bindery") { linkBindery = true }.buttonStyle(.borderedProminent).tint(Theme.accent) } }
        }
        // Bij een kleine bibliotheek zou deze rij alleen maar herhalen wat eronder staat.
        if !recent.isEmpty {
            MediaBlock(title: "Nieuw toegevoegd") {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) { ForEach(recent.prefix(20)) { BookCard(book: $0).frame(width: 112) } }
                }
                .scrollClipDisabled()
            }
        }
        if !books.isEmpty {
            MediaBlock(title: "Alle boeken") {
                BookGrid(books: books)
                if next != nil { ProgressView().frame(maxWidth: .infinity).onAppear { Task { await loadMore() } } }
            }
        }
    }

    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Opgehaalde boeken komen nog niet in je bibliotheek").font(.headline)
            Text("Bindery weet nog niet waar Calibre-Web nieuwe boeken verwacht. HomeHub kan dat voor je instellen.").font(.subheadline).foregroundStyle(.secondary)
            Button("Stel in") { Task { await link() } }.buttonStyle(.borderedProminent).tint(Theme.accent)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
    }

    private func download(_ item: BookDownload) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.subheadline.weight(.medium)).lineLimit(2)
                    if let author = item.book?.authorName { Text(author).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { removing = item } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 36, height: 36) }
                    .accessibilityLabel("Verwijder download")
            }
            if let fraction = item.fraction, !item.hasFailed { UsageBarPlain(fraction: fraction) }
            Text([item.label, item.hasFailed ? item.errorMessage : item.timeLeft].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(item.hasFailed ? Color.red : Color.secondary)
        }
    }

    // MARK: Laden

    private func load() async {
        guard let client = services.calibre(store) else { return }
        do {
            let page = try await client.page(CalibreWeb.all)
            books = page.books
            next = page.next
            recent = books.count > 12 || page.next != nil ? ((try? await client.page(CalibreWeb.recent).books) ?? []) : []
            error = nil
            hasLoaded = true
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func loadMore() async {
        guard let path = next, !isLoadingMore, let client = services.calibre(store) else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard let page = try? await client.page(path) else { next = nil; return }
        let known = Set(books.map(\.id))
        let fresh = page.books.filter { !known.contains($0.id) }
        books += fresh
        next = fresh.isEmpty ? nil : page.next
    }
    private func loadQueue() async {
        guard let client = services.bindery(store), let all = try? await client.queue() else { return }
        let finished = queue.contains { old in all.first { $0.id == old.id }?.isDone ?? true }
        queue = all.filter { !$0.isDone }
        if finished { await load() }
    }
    private func remove(_ item: BookDownload) async {
        do { try await services.bindery(store)?.remove(item.id) } catch { store.show(item.name, error) }
        await loadQueue()
    }

    // MARK: Bindery aan de bibliotheek koppelen

    private func checkLink() async {
        guard let client = services.bindery(store), let path = try? await client.ingestPath() else { needsLink = false; return }
        needsLink = path.isEmpty
    }
    private func link() async {
        func folders(_ service: Service) async throws -> [(from: String, to: String)] {
            guard let id = store.containers.first(where: service.matches)?.apiID else { return [] }
            let reply: DockerReply<ContainerDetailsReply> = try await store.fetch(Q.containerDetails, ["id": .string(id)])
            return (reply.docker.container?.mounts ?? []).compactMap { m in
                guard let from = m["Source"]?.text, let to = m["Destination"]?.text else { return nil }
                return (from, to)
            }
        }
        do {
            guard let client = services.bindery(store),
                  let path = Bindery.ingestPath(library: try await folders(.calibre), bindery: try await folders(.bindery)) else {
                store.alert = AppAlert(title: "Koppelen lukt niet", message: "Bindery kan niet bij de invoermap van Calibre-Web. Geef beide containers toegang tot dezelfde map.")
                return
            }
            try await client.setIngestPath(path)
            needsLink = false
        } catch { store.show("Koppelen", error) }
    }
}

/// Zoekt boeken in je bibliotheek en via Bindery. Wordt gebruikt bij Boeken en bij Ontdek.
struct BookResults: View {
    let search: String
    /// Laat een kop weg als er niets in je eigen bibliotheek staat, voor als er ook films en series in beeld zijn.
    var isCompact = false
    /// Alleen boeken om op te halen, zonder koppen. Voor de lijst van Zoek overal.
    var onlineOnly = false
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var results: [Book] = []
    @State private var found: [FoundBook] = []
    @State private var findError: String?
    @State private var isSearching = false
    @State private var linkBindery = false
    /// Wat er met een gevraagd boek gebeurt, per zoekresultaat.
    @State private var progress: [String: Progress] = [:]
    @State private var askAuthor: FoundBook?
    @State private var authorName = ""
    private enum Progress: Equatable { case searching, done(String), retry(String) }
    private var hasBindery: Bool { services.secrets[.bindery] != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
        if !onlineOnly, !isCompact || !results.isEmpty { MediaBlock(title: isCompact ? "Boeken in je bibliotheek" : "In je bibliotheek") {
            if results.isEmpty { Text(isSearching ? "Zoeken…" : "Niet gevonden in je bibliotheek.").foregroundStyle(.secondary) } else { BookGrid(books: results) }
        } }
        MediaBlock(title: onlineOnly ? "" : isCompact ? "Boeken om op te halen" : "Boek ophalen") {
            if !hasBindery {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Koppel Bindery om nieuwe boeken te zoeken en op te halen.").foregroundStyle(.secondary)
                    Button("Koppel Bindery") { linkBindery = true }.buttonStyle(.bordered)
                }
            } else if let findError {
                Label(findError, systemImage: "exclamationmark.triangle").font(.subheadline)
            } else if found.isEmpty {
                Text(isSearching ? "Zoeken…" : "Geen boeken gevonden.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(found) { item in
                        row(item)
                        if item.id != found.last?.id { Divider().padding(.leading, 78) }
                    }
                }
                .modifier(CardUnless(plain: onlineOnly))
            }
        }
        }
        .task(id: search) { await find() }
            #if DEBUG
            .task { if ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] == "booksearch" { try? await Task.sleep(for: .seconds(3)); for item in found { Task { await add(item) } } } }
            #endif
            .alert("Wie is de schrijver?", isPresented: Binding(get: { askAuthor != nil }, set: { if !$0 { askAuthor = nil } }), presenting: askAuthor) { item in
                TextField("Naam van de schrijver", text: $authorName)
                Button("Haal op") { let name = authorName; Task { await add(item, author: name) } }
                Button("Annuleer", role: .cancel) {}
            } message: { Text("Bij \($0.title) staat geen schrijver. Met de naam erbij kan Bindery het boek zoeken.") }
        .sheet(isPresented: $linkBindery) { NavigationStack { ServiceSetupView(service: .bindery, showsClose: true) }.lockable() }
    }

    private func row(_ item: FoundBook) -> some View {
        HStack(spacing: 14) {
            FoundCover(book: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if !item.detail.isEmpty { Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                switch progress[item.id] {
                case .searching: Text("Zoeken naar een download…").font(.caption).foregroundStyle(.secondary)
                case .done(let text): Label(text, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                case .retry(let text): Text(text).font(.caption).foregroundStyle(.orange)
                case nil: EmptyView()
                }
            }
            Spacer(minLength: 4)
            switch progress[item.id] {
            case .searching: ProgressView()
            case .done: EmptyView()
            case .retry, nil:
                Button(progress[item.id] == nil ? "Haal op" : "Opnieuw") { Task { await add(item) } }
                    .font(.subheadline.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        }
        .padding(14)
    }

    private func find() async {
        let text = search.trimmingCharacters(in: .whitespaces)
        results = []; found = []; findError = nil
        guard text.count > 1 else { isSearching = false; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        async let mine = onlineOnly ? nil : services.calibre(store)?.search(text).books
        async let online = services.bindery(store)?.search(text)
        let own = (try? await mine) ?? []
        guard !Task.isCancelled else { return }
        results = own
        do {
            let list = try await online ?? []
            guard !Task.isCancelled else { return }
            found = list
        } catch is CancellationError { return } catch { findError = error.localizedDescription }
        isSearching = false
    }
    /// Regelt alles zelf. Alleen als de schrijver nergens te vinden is, vraagt de app erom.
    private func add(_ item: FoundBook, author: String? = nil) async {
        guard let client = services.bindery(store), progress[item.id] != .searching else { return }
        progress[item.id] = .searching
        do {
            guard let id = try await client.register(item, author: author ?? Bindery.likelyAuthor(of: item, among: found)) else {
                progress[item.id] = nil
                authorName = ""
                askAuthor = item
                return
            }
            guard let run = try await client.startSearch(id) else { progress[item.id] = .done("Heb je al"); return }
            switch try await client.outcome(of: run) {
            case .found: progress[item.id] = .done("Wordt opgehaald")
            case .underway: progress[item.id] = .done("Al onderweg")
            case .stillSearching: progress[item.id] = .done("Bindery zoekt nog verder")
            case .nothing: progress[item.id] = .retry("Geen download gevonden")
            case .failed(let reason): progress[item.id] = .retry(reason)
            }
        } catch {
            progress[item.id] = .retry("Dit lukte niet")
            store.show(item.title, error)
        }
    }
}

private struct CardUnless: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View { if plain { content } else { content.card() } }
}

struct MediaBlock<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { if !title.isEmpty { Text(title).font(.title3.weight(.semibold)) }; content }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct BookGrid: View {
    let books: [Book]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], alignment: .leading, spacing: 20) { ForEach(books) { BookCard(book: $0) } }
    }
}
struct BookCard: View {
    let book: Book
    var body: some View {
        NavigationLink(value: book) {
            VStack(alignment: .leading, spacing: 6) {
                BookCover(book: book)
                Text(book.title).font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(book.author).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .buttonStyle(PressStyle())
    }
}

/// Kaft van een boek dat je kunt ophalen. Bindery geeft die door, met de sleutel.
private struct FoundCover: View {
    let book: FoundBook
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Theme.accent.opacity(0.14)
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "book.closed.fill").foregroundStyle(Theme.accent.opacity(0.6)) }
        }
        .frame(width: 50, height: 75).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)).accessibilityHidden(true)
        .task(id: book.id) {
            guard image == nil, let path = book.imageUrl, !path.isEmpty else { return }
            if path.hasPrefix("http") { image = await IconCache.shared.first(of: [URL(string: path)].compactMap { $0 }) }
            else if let data = try? await services.bindery(store)?.image(path) { image = UIImage(data: data) }
        }
    }
}

/// Kaft van een boek. De server vraagt hiervoor een login, dus een gewone afbeelding werkt niet.
struct BookCover: View {
    let book: Book
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Color.clear.aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else {
                    LinearGradient(colors: [Color(red: 0.02, green: 0.36, blue: 0.40), Color(red: 0.05, green: 0.18, blue: 0.32)], startPoint: .top, endPoint: .bottom)
                        .overlay {
                            VStack(spacing: 8) {
                                Text(book.title).font(.system(.footnote, design: .serif, weight: .semibold)).lineLimit(4)
                                Text(book.author).font(.caption2).opacity(0.75).lineLimit(2)
                            }
                            .multilineTextAlignment(.center).foregroundStyle(.white).padding(8)
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
            .accessibilityHidden(true)
            .task(id: book.id) {
                if let hit = Self.cache.object(forKey: book.id as NSString) { image = hit; return }
                guard !book.cover.isEmpty, let data = try? await services.calibre(store)?.load(book.cover), let full = UIImage(data: data) else { return }
                let scale = min(1, 700 / max(full.size.height, 1))
                let small = await full.byPreparingThumbnail(ofSize: CGSize(width: full.size.width * scale, height: full.size.height * scale)) ?? full
                Self.cache.setObject(small, forKey: book.id as NSString)
                image = small
            }
    }
}

struct BookDetailView: View {
    let book: Book
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var web: WebTarget?
    @State private var shared: SharedFile?
    @State private var isPreparing = false
    private struct SharedFile: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                BookCover(book: book).frame(width: 190).padding(.top, 8)
                VStack(spacing: 5) {
                    Text(book.title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                    if !book.author.isEmpty { Text(book.author).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    let info = [book.series.isEmpty ? "" : "\(book.series)\(book.seriesIndex.isEmpty ? "" : " deel \(book.seriesIndex)")", book.year].filter { !$0.isEmpty }
                    if !info.isEmpty { Text(info.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary) }
                }
                if let best = book.sortedFiles.first {
                    HStack(spacing: 12) {
                        if ["EPUB", "PDF"].contains(best.format), let url = services.calibre(store)?.reader(book, best) {
                            ActionTile(title: "Lees", icon: "book.fill") { web = WebTarget(title: site, url: url) }
                        }
                        if book.files.count == 1 { ActionTile(title: "Deel", icon: "square.and.arrow.up") { share(best) } }
                        else {
                            Menu { ForEach(book.sortedFiles) { file in Button(label(file)) { share(file) } } } label: { ActionTile(title: "Deel", icon: "square.and.arrow.up") {}.allowsHitTesting(false) }
                        }
                    }
                    .disabled(isPreparing)
                    .overlay { if isPreparing { ProgressView("Boek ophalen…").padding(12).background(.regularMaterial, in: Capsule()) } }
                }
                if !book.summary.isEmpty { Text(book.summary).font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(16).card() }
                if !book.files.isEmpty {
                    VStack(spacing: 12) { ForEach(book.sortedFiles) { LabeledContent($0.format, value: $0.size.map(Format.bytes) ?? "") } }.padding(16).card()
                }
            }
            .padding()
        }
        .background { PageBackground() }
        .pageTitle("").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $web) { WebScreen(target: $0) }
        .sheet(item: $shared, onDismiss: Self.clean) { ShareSheet(urls: [$0.url]).presentationDetents([.medium, .large]) }
    }

    private var site: String { store.containers.first(where: Service.calibre.matches)?.name ?? "calibre-web" }
    private func label(_ file: BookFile) -> String { [file.format, file.size.map(Format.bytes)].compactMap { $0 }.joined(separator: " · ") }
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("boeken")
    private static func clean() { try? FileManager.default.removeItem(at: folder) }

    /// Haalt het bestand op en opent het deelmenu, met Mail, WhatsApp, AirDrop en Boeken.
    private func share(_ file: BookFile) {
        guard let client = services.calibre(store), !isPreparing else { return }
        isPreparing = true
        Task {
            defer { isPreparing = false }
            do {
                let data = try await client.load(file.path, timeout: 180)
                Self.clean()
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                let url = Self.folder.appendingPathComponent(book.filename(file))
                try data.write(to: url)
                shared = SharedFile(url: url)
            } catch { store.show(book.title, error) }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: urls, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
