import SwiftUI

/// Kaart met een kop, voor het startscherm.
struct Panel<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) { PanelTitle(title); Spacer(); trailing.font(.system(size: 15)) }
            content.frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }
}

// MARK: Pakketjes en back-ups

struct ParcelsPanel: View {
    let parcels: [Parcel]
    let open: () -> Void
    var body: some View {
        if !parcels.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) { PanelTitle("Onderweg"); Spacer(); Button("Alle pakketten", action: open).font(.system(size: 15)) }
                CardSection { ForEach(parcels.prefix(4)) { p in Button(action: open) { ParcelRow(parcel: p) } } }
            }
        }
    }
}
struct ParcelRow: View {
    let parcel: Parcel
    var body: some View {
        HStack(spacing: 13) {
            TileIcon(icon: parcel.isDelivered ? "checkmark" : parcel.needsPickup ? "storefront" : "shippingbox", color: parcel.isDelivered ? Color(red: 0.09, green: 0.5, blue: 0.35) : nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(parcel.title).font(.body.weight(.semibold)).lineLimit(1)
                Text(parcel.when()).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                if parcel.from != nil && !parcel.isDelivered { Text(parcel.status).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1) }
                if let place = parcel.pickupPoint, !parcel.isDelivered { Text(place).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1) }
            }
            Spacer(minLength: 6)
            Text(parcel.carrier).font(.system(size: 14)).foregroundStyle(Theme.muted)
        }
        .contentShape(Rectangle())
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
                    Divider()
                    BackupNow()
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
    private(set) var states: [HAState] = []
    /// Onderweg of vandaag bezorgd.
    private(set) var parcels: [Parcel] = []
    private(set) var parcelGroups: [ParcelGroup] = []
    private(set) var agenda: [AgendaItem] = []
    private(set) var backups: [Backup] = []
    private(set) var rings: [DoorLog.Ring] = []
    private(set) var doorMoments: [DoorLog.Moment] = []
    private(set) var forecast: [Forecast] = []
    private(set) var rooms: [HARoom] = []
    /// Zolang er geen verbinding is, zie je de laatst bekende stand van dit moment.
    private(set) var rememberedAt: Date?
    @ObservationIgnored private var pictures: [String: UIImage] = [:]
    @ObservationIgnored private var lastCleaning = Date.distantPast

    init() {
        if let old = Remembered.load("huis", as: [HAState].self) { show(old.value); rememberedAt = old.date }
    }

    func loadHome(_ services: ServicesStore) async {
        guard let fresh = try? await services.homeAssistant?.states(), !Task.isCancelled else { return }
        rememberedAt = nil
        show(fresh)
        // De naam voor de begroeting komt de eerste keer uit Home Assistant.
        let known = UserDefaults.standard.string(forKey: "ownerName")
        if let known, known.range(of: "['’`´]s$", options: .regularExpression) != nil { UserDefaults.standard.set(OwnerWord.clean(known), forKey: "ownerName") }
        if known == nil, let person = fresh.first(where: { $0.domain == "person" }) {
            UserDefaults.standard.set(OwnerWord.clean(person.name), forKey: "ownerName")
        }
    }
    private func show(_ fresh: [HAState]) {
        states = fresh
        let notes = ParcelNotes.read(UserDefaults.standard.string(forKey: ParcelNotes.key) ?? "")
        let all = notes.apply(Parcel.all(in: fresh, history: true)), now = notes.apply(Parcel.all(in: fresh)), groups = ParcelGroup.groups(all)
        if now != parcels { parcels = now }
        if groups != parcelGroups { parcelGroups = groups }
        let old = ParcelArchive.load(), merged = PastParcel.merge(old, all)
        if merged.count != old.count { ParcelArchive.save(merged) }
    }

    /// Een eigen naam of verbergen werkt meteen door, ook op de tablet en in de meldingen.
    func change(_ notes: ParcelNotes, _ services: ServicesStore) {
        UserDefaults.standard.set(notes.text, forKey: ParcelNotes.key)
        show(states)
        guard states.contains(where: { $0.id == "input_text.homehub_verborgen_pakketten" }) else { return }
        Task { try? await services.homeAssistant?.service("input_text", "set_value", data: ["entity_id": .string("input_text.homehub_verborgen_pakketten"), "value": .string(notes.codes)]) }
    }

    // MARK: Voordeur

    func loadDoor(_ services: ServicesStore) async {
        guard let client = services.homeAssistant, let bell = HomePick.bell(states) else { return }
        let bells = (try? await client.moments(bell.id)) ?? []
        var unlocked: [Date] = [], ways: [DoorOpening] = []
        if let opened = HomePick.opened(states) { unlocked = (try? await client.moments(opened.id)) ?? [] }
        if let button = HomePick.doorButton(states) { ways = (try? await client.openings(button.id)) ?? [] }
        let photos = (try? await client.bellPhotos()) ?? []
        if Task.isCancelled { return }
        rings = DoorLog.rings(bells, unlocked: unlocked, photos: photos)
        doorMoments = DoorLog.moments(rings, unlocked: unlocked, ways: ways)
        // Foto's blijven zeven dagen staan.
        if Date().timeIntervalSince(lastCleaning) > 3600 {
            lastCleaning = Date()
            for old in photos where Date().timeIntervalSince(old.date) > 7 * 86400 { try? await client.remove(old) }
        }
    }
    func picture(_ photo: BellPhoto, _ services: ServicesStore) async -> UIImage? {
        if let hit = pictures[photo.id] { return hit }
        guard let data = try? await services.homeAssistant?.picture(photo), let image = UIImage(data: data) else { return nil }
        if pictures.count > 40 { pictures = [:] }
        pictures[photo.id] = image
        return image
    }
    func loadForecast(_ services: ServicesStore) async {
        guard let weather = states.first(where: { $0.id == "weather.forecast_thuis" }) ?? HomePick.weather(states), let list = try? await services.homeAssistant?.forecast(weather.id), !Task.isCancelled else { return }
        forecast = list
    }
    func loadRooms(_ services: ServicesStore) async { if let list = try? await services.homeAssistant?.rooms(), !Task.isCancelled { rooms = list } }
    func loadAgenda(_ services: ServicesStore) async { if let list = try? await services.homeAssistant?.agenda(), !Task.isCancelled { agenda = list } }

    func loadBackups(_ store: ServerStore, _ services: ServicesStore) async {
        var found: [Backup] = []
        if let list = try? await services.homeAssistant?.states() {
            if let backup = Backup.homeAssistant(list) { found.append(backup) }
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
    @Environment(\.hasSidebar) private var isWide
    @State private var documents: [PaperlessDocument] = []
    @State private var catalog = PaperlessCatalog()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !documents.isEmpty {
                HStack(alignment: .firstTextBaseline) { PanelTitle("Nieuwe documenten"); Spacer(); Button("Alle documenten", action: open).font(.system(size: 15)) }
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
                .scrollClipDisabled(!isWide)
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
        .pageTitle("Start aanpassen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gereed") { dismiss() } } }
    }
}

// MARK: Overal zoeken

/// Alles wat de app één keer ophaalt en daarna zelf doorzoekt.
@MainActor @Observable
final class SearchIndex {
    var states: [HAState] = []
    var entries: [HAEntry] = []
    var addons: [HAAddon] = []
    var torrents: [Torrent] = []
    var notifications: [ServerNotification] = []
    var logs: [LogFile] = []
    private(set) var isLoading = false

    func load(_ store: ServerStore, _ services: ServicesStore) async {
        isLoading = true
        defer { isLoading = false }
        async let s: Void = loadStates(services)
        async let e: Void = loadEntries(services)
        async let a: Void = loadAddons(services)
        async let t: Void = loadTorrents(store, services)
        async let n: Void = loadNotifications(store)
        async let l: Void = loadLogs(store)
        async let v: Void = store.loadVMs()
        async let r: Void = store.loadArray()
        async let h: Void = store.loadShares()
        _ = await (s, e, a, t, n, l, v, r, h)
    }
    func loadStates(_ services: ServicesStore) async { if let list = try? await services.homeAssistant?.states() { states = list } }
    private func loadEntries(_ services: ServicesStore) async { if let list = try? await services.homeAssistant?.entries() { entries = list } }
    private func loadAddons(_ services: ServicesStore) async { if let list = try? await services.homeAssistant?.addons() { addons = list } }
    private func loadTorrents(_ store: ServerStore, _ services: ServicesStore) async { if let list = try? await services.qbittorrent(store)?.torrents() { torrents = list } }
    private func loadNotifications(_ store: ServerStore) async {
        let filter: [String: JSONValue] = ["type": .string("UNREAD"), "offset": .number(0), "limit": .number(100)]
        if let reply: NotificationsReply = try? await store.fetch(Q.notifications, ["filter": .object(filter)]) { notifications = reply.notifications.list }
    }
    private func loadLogs(_ store: ServerStore) async {
        if let reply: LogFilesReply = try? await store.fetch(Q.logFiles) { logs = reply.logFiles }
    }
}

/// Eén groep resultaten. Toont eerst een paar treffers en op verzoek alles.
private struct ResultSection<Item: Identifiable, Row: View>: View {
    let title: String
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row
    @State private var showsAll = false
    var body: some View {
        if !items.isEmpty {
            Section {
                ForEach(Array(items.prefix(showsAll ? 200 : 5))) { row($0) }
                if items.count > 5 {
                    Button(showsAll ? "Toon minder" : "Toon alle \(min(items.count, 200))") { showsAll.toggle() }.font(.subheadline.weight(.medium))
                }
            } header: { Text(title) }
        }
    }
}

/// Elke pagina, elk spel en elk onderdeel van Media, met andere woorden waarop je het ook vindt.
@MainActor struct OwnPage: Identifiable {
    enum Kind { case extra(Extra), tab(AppTab), media(MediaSection), game(Game) }
    let kind: Kind
    var id: String { title + icon }
    var title: String { switch kind { case .extra(let e): e.title; case .tab(let t): t.title; case .media(let m): "Media: \(m.rawValue)"; case .game(let g): "Spel: \(g.title)" } }
    var icon: String { switch kind { case .extra(let e): e.icon; case .tab(let t): t.icon; case .media: "play.rectangle"; case .game: "gamecontroller" } }
    var words: String { switch kind { case .extra(let e): e.words; case .tab(let t): t.words; case .media(let m): m == .audio ? "audiobookshelf luisterboek luisteren" : m == .books ? "calibre lezen ebook" : m == .watch ? "films series kijken" : m == .downloads ? "torrent qbittorrent" : "films series"; case .game(let g): g.words + " spelen spelletje game" } }
    static let all: [OwnPage] = Set(Extra.allCases).sorted { $0.title < $1.title }.map { OwnPage(kind: .extra($0)) } + AppTab.allCases.filter { ![.samen, .documents, .cameras, .shop, .parcels, .messages, .food].contains($0) }.map { OwnPage(kind: .tab($0)) } + MediaSection.allCases.map { OwnPage(kind: .media($0)) } + Game.allCases.map { OwnPage(kind: .game($0)) }
    func open(_ router: Router) {
        switch kind {
        case .extra(.samen): router.tab = .samen
        case .extra(let e): router.extra = e
        case .tab(let t): router.tab = t
        case .media(let m): router.mediaSection = m; router.tab = .media
        case .game(let g): router.game = g.rawValue; router.tab = .games
        }
    }
}
private struct AudioSection: View {
    let search: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var books: [AudioShelf.Book] = []
    var body: some View {
        ResultSection(title: "Audioboeken", items: Match.filter(books, search, name: { $0.title }, more: { [$0.author, $0.series] })) { b in
            Button { let services = services, store = store; Task { await AudioPlayer.shared.start(b) { services.audioShelf(store) } } } label: { HStack(spacing: 12) { AudioCover(book: b).frame(width: 46); VStack(alignment: .leading, spacing: 2) { Text(b.title).lineLimit(2); Text([b.author, b.length].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }; Spacer(); if AudioPlayer.shared.book?.id == b.id { Image(systemName: "waveform").foregroundStyle(Theme.tint) } } }.tint(.primary)
        }
        .task(id: services.baseURL(.audiobookshelf, store)) { if let list = try? await services.audioShelf(store)?.books() { books = list } }
    }
}

/// Zoekt in alles tegelijk, gegroepeerd per soort.
struct GlobalResults: View {
    let search: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @AppStorage("unraidPages") private var saved = ""
    @State private var index = SearchIndex()
    @State private var documents: [PaperlessDocument] = []
    @State private var catalog = PaperlessCatalog()
    @State private var media: [MediaItem] = []
    @State private var library: [JellyfinItem] = []
    @State private var books: [Book] = []
    @State private var isSearching = false
    @State private var ran: String?

    private struct UnraidLink: Identifiable { let title, icon, path: String; var id: String { path } }
    private enum Place: String, CaseIterable, Identifiable {
        case storage = "Opslag", health = "Schijfgezondheid", machines = "Virtuele machines", notifications = "Meldingen van Unraid", logs = "Logboeken", temperatures = "Temperaturen", terminal = "Terminal",
             documents = "Documenten", labels = "Label printen", cleanup = "Opruimen", indexers = "Zoekbronnen", apps = "Gekoppelde apps", logins = "Automatisch inloggen",
             automations = "Automatiseringen", scripts = "Scripts", scenes = "Scènes", integrations = "Integraties", updates = "Home Assistant-updates", cameras = "Camera's",
             shop = "Appwinkel", parcels = "Pakketten", messages = "Meldingen", theme = "Kleuren en weergave", copy = "Reservekopie van de app", expiry = "Aflopende contracten", mail = "E-mail naar Paperless",
             server = "Server en beveiliging", tailscale = "Tailscale", hide = "Pagina's verbergen", menu = "Menu aanpassen", sharing = "Recepten delen vanuit andere apps", tax = "Belastingmap", duplicates = "Dubbele documenten", parcelAdd = "Pakket toevoegen", parcelArchive = "Bezorgde pakketten", unraid = "Alle Unraid-instellingen", doorbell = "Deurbel", cleanPower = "Server herstarten of uitschakelen"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .storage: return "internaldrive"
            case .health: return "stethoscope"
            case .machines: return "display"
            case .notifications: return "bell"
            case .logs: return "doc.text"
            case .temperatures: return "thermometer.medium"
            case .terminal: return "terminal"
            case .documents: return "doc.on.doc"
            case .labels: return "printer"
            case .cleanup: return "sparkles"
            case .indexers: return "magnifyingglass"
            case .apps: return "link"
            case .logins: return "key"
            case .automations, .scripts: return "wand.and.stars"
            case .scenes: return "paintbrush"
            case .integrations: return "puzzlepiece.extension"
            case .updates: return "arrow.up.circle"
            case .cameras: return "video"
            case .shop: return "bag"
            case .parcels: return "shippingbox"
            case .messages: return "bell"
            case .theme: return "paintbrush"
            case .copy: return "lock.doc"
            case .expiry: return "calendar"
            case .mail: return "envelope"
            case .server: return "gearshape"
            case .tailscale: return "lock.shield"
            case .hide: return "eye.slash"
            case .menu: return "menubar.rectangle"
            case .sharing: return "square.and.arrow.up"
            case .tax: return "percent"
            case .duplicates: return "doc.on.doc"
            case .parcelAdd: return "plus"
            case .parcelArchive: return "archivebox"
            case .unraid: return "gearshape.2"
            case .doorbell: return "bell.and.waves.left.and.right"
            case .cleanPower: return "power"
            }
        }
        /// Andere woorden waarop je dit ook vindt.
        var words: String {
            switch self {
            case .storage: return "ruimte vol schijf"
            case .health: return "smart disk kapot"
            case .machines: return "vm windows"
            case .notifications: return "waarschuwing server"
            case .logs: return "fouten log"
            case .temperatures: return "warm heet graden"
            case .terminal: return "ssh opdracht"
            case .documents: return "paperless papier scan map"
            case .labels: return "printer sticker retour"
            case .cleanup: return "verwijderen films oud"
            case .indexers: return "prowlarr torrent"
            case .apps: return "koppelen api sleutel token instellingen"
            case .logins: return "wachtwoord inloggen gebruikersnaam"
            case .automations: return "regels automatisch"
            case .scripts: return "opdracht"
            case .scenes: return "sfeer licht"
            case .integrations: return "koppeling"
            case .updates: return "bijwerken nieuwe versie"
            case .cameras: return "beeld tapo ring"
            case .shop: return "installeren docker app store"
            case .parcels: return "bezorging postnl dhl track"
            case .messages: return "push bericht"
            case .theme: return "donker licht thema kleur weergave naam begroeting"
            case .copy: return "backup icloud kopie terugzetten wachtwoord nieuwe iphone"
            case .expiry: return "opzeggen contract einde"
            case .mail: return "gmail post bijlage"
            case .server: return "face id vergrendelen slot adres sleutel api instellingen"
            case .tailscale: return "vpn buiten de deur verbinding"
            case .hide: return "opruimen pagina weghalen menu"
            case .menu: return "volgorde knoppen balk zijmenu"
            case .sharing: return "opdrachten deelmenu safari allerhande jumbo picnic"
            case .tax: return "aangifte belastingdienst"
            case .duplicates: return "dubbel"
            case .parcelAdd: return "volgcode barcode plakken"
            case .parcelArchive: return "archief oud"
            case .unraid: return "webinterface instellingen"
            case .doorbell: return "voordeur camera openen"
            case .cleanPower: return "reboot uit aan"
            }
        }
        var tab: AppTab? {
            switch self {
            case .documents: return .documents
            case .cameras: return .cameras
            case .shop: return .shop
            case .parcels: return .parcels
            case .messages: return .messages
            case .cleanPower: return .manage
            default: return nil
            }
        }
        var needsHome: Bool { [.automations, .scripts, .scenes, .integrations, .updates, .cameras, .parcels, .messages, .parcelAdd, .doorbell].contains(self) }
    }

    private var text: String { search.trimmingCharacters(in: .whitespaces) }
    private var hasHome: Bool { services.isConfigured(.homeAssistant) }
    private var hasBindery: Bool { services.secrets[.bindery] != nil && text.count > 1 }
    private var films: [MediaItem] { media.filter { !$0.isTV } }
    private var series: [MediaItem] { media.filter(\.isTV) }
    private var containers: [Container] { Match.filter(store.containers, text, name: { $0.name }, more: { [$0.image] }) }
    private var machines: [VirtualMachine] { Match.filter(store.vms, text, name: { $0.title }) }
    private var disks: [Disk] {
        guard let array = store.array else { return [] }
        let all: [Disk] = array.parities + array.disks + array.caches
        return Match.filter(all.filter(\.isPresent), text, name: { $0.name ?? "" }, more: { [$0.device] })
    }
    private var shares: [Share] { Match.filter(store.shares, text, name: { $0.name ?? "" }, more: { [$0.comment] }) }
    private var notes: [ServerNotification] { Match.filter(index.notifications, text, name: { $0.subject }, more: { [$0.title, $0.description] }) }
    private var logs: [LogFile] { Match.filter(index.logs, text, name: { $0.name }) }
    private var torrents: [Torrent] { Match.filter(index.torrents, text, name: { $0.name }) }
    private var pages: [UnraidLink] {
        let own = UnraidPagesView.all.map { UnraidLink(title: $0.title, icon: $0.icon, path: $0.path) }
        let known = Set(own.map(\.path))
        let more = UnraidPage.parse(saved).filter { !known.contains($0.path) }.map { UnraidLink(title: $0.title, icon: "puzzlepiece.extension", path: $0.path) }
        return Match.filter(own + more, text, name: { $0.title }, more: { [$0.path] })
    }
    private var places: [Place] { Match.filter(Place.allCases.filter { hasHome || !$0.needsHome }, text, name: { $0.rawValue }, more: { [$0.words] }) }
    private var ownPages: [OwnPage] { Match.filter(OwnPage.all, text, name: { $0.title }, more: { [$0.words] }) }
    private var found: [HAState] { Match.filter(index.states, text, name: { $0.name }, more: { [$0.entity_id, $0.kind] }) }
    private var entries: [HAEntry] { Match.filter(index.entries, text, name: { $0.title }, more: { [$0.domain] }) }
    private var addons: [HAAddon] { Match.filter(index.addons, text, name: { $0.name }) }
    private var homePages: [HAPage] { hasHome ? Match.filter(HAPage.all, text, name: { $0.title }) : [] }

    var body: some View {
        let states = found
        List {
            // Zoek je een pagina, dan staat die bovenaan.
            ResultSection(title: "Pagina's en spellen", items: ownPages) { p in Button { p.open(router) } label: { RowLabel(p.title, systemImage: p.icon) }.tint(.primary) }
            settings
            server
            files
            screen
            if services.secrets[.audiobookshelf] != nil { AudioSection(search: text) }
            downloads
            home(states)
            more
        }
        .overlay { if isEmpty(states) { if isSearching || index.isLoading { ProgressView() } else { ContentUnavailableView.search(text: text) } } }
        .task(id: "\(store.containers.isEmpty) \(text)") { await find() }
        .task { await index.load(store, services) }
    }

    private func isEmpty(_ states: [HAState]) -> Bool {
        let own = containers.isEmpty && machines.isEmpty && disks.isEmpty && shares.isEmpty && notes.isEmpty && logs.isEmpty && torrents.isEmpty
        let online = documents.isEmpty && media.isEmpty && library.isEmpty && books.isEmpty && !hasBindery
        let rest = ownPages.isEmpty && pages.isEmpty && places.isEmpty && states.isEmpty && entries.isEmpty && addons.isEmpty && homePages.isEmpty
        return own && online && rest
    }

    // MARK: Groepen

    private var files: some View {
        ResultSection(title: "Documenten", items: documents) { d in
            NavigationLink { DocumentView(document: d, catalog: $catalog) {} } label: {
                HStack(spacing: 12) {
                    DocumentThumbnail(id: d.id).frame(width: 34, height: 46)
                    words(d.title, [catalog.name(.correspondents, d.correspondent) ?? "", DocumentsView.date(d.day) ?? ""])
                }
            }
        }
    }

    @ViewBuilder private var screen: some View {
        ResultSection(title: "Films", items: films) { mediaRow($0) }
        ResultSection(title: "Series", items: series) { mediaRow($0) }
        ResultSection(title: "In Jellyfin", items: library) { item in
            Button { openJellyfin() } label: { line(item.title, [item.subtitle]) { Poster(url: services.jellyfin(store)?.poster(item), title: "") } }.tint(.primary)
        }
        ResultSection(title: "Boeken in je bibliotheek", items: books) { b in
            NavigationLink { BookDetailView(book: b) } label: { line(b.title, [b.author]) { BookCover(book: b) } }
        }
        if hasBindery { Section("Boeken om op te halen") { BookResults(search: text, onlineOnly: true).id(store.containers.isEmpty) } }
    }

    private var downloads: some View {
        ResultSection(title: "Downloads", items: torrents) { t in
            Button { router.mediaSection = .downloads; router.tab = .media } label: { TorrentRow(torrent: t) }.tint(.primary)
        }
    }

    @ViewBuilder private var server: some View {
        ResultSection(title: "Containers", items: containers) { c in
            NavigationLink { ContainerView(name: c.name) } label: {
                HStack(spacing: 12) { ContainerIcon(container: c, size: 32); Text(c.name); Spacer(); StateBadge(text: c.stateLabel, color: c.color) }
            }
        }
        ResultSection(title: "Virtuele machines", items: machines) { vm in
            NavigationLink { VMsView() } label: {
                HStack { RowLabel(vm.title, systemImage: "display"); Spacer(); StateBadge(text: vm.stateLabel, color: vm.isRunning ? .green : .gray) }
            }
        }
        ResultSection(title: "Schijven", items: disks) { d in
            NavigationLink { StorageView() } label: {
                HStack { RowLabel(d.name ?? "Schijf", systemImage: "internaldrive"); Spacer(); StateBadge(text: d.isHealthy ? "Goed" : "Let op", color: d.isHealthy ? .green : .red) }
            }
        }
        ResultSection(title: "Gedeelde mappen", items: shares) { s in
            NavigationLink { StorageView() } label: { RowLabel(s.name ?? "Map", systemImage: "folder") }
        }
        ResultSection(title: "Meldingen", items: notes) { n in
            NavigationLink { NotificationsView() } label: { words(n.subject.isEmpty ? n.title : n.subject, [n.description]) }
        }
        ResultSection(title: "Logboeken", items: logs) { f in
            NavigationLink { LogScreen(source: .file(f)) } label: { RowLabel(f.name, systemImage: "doc.text") }
        }
    }

    @ViewBuilder private func home(_ states: [HAState]) -> some View {
        ResultSection(title: "Automatiseringen, scripts en scènes", items: states.filter { HAState.runnable.contains($0.domain) }) { runRow($0) }
        ResultSection(title: "Apparaten en sensoren", items: states.filter { !HAState.runnable.contains($0.domain) }) { deviceRow($0) }
        ResultSection(title: "Integraties", items: entries) { e in
            NavigationLink { HAIntegrationsView() } label: { words(e.title.isEmpty ? e.domain : e.title, [e.stateLabel]) }
        }
        ResultSection(title: "Home Assistant-apps", items: addons) { a in
            NavigationLink { HAAddonsView() } label: { words(a.name, [a.isRunning ? "Actief" : "Gestopt"]) }
        }
    }

    @ViewBuilder private var settings: some View {
        ResultSection(title: "Onderdelen van de app", items: places) { p in
            if let tab = p.tab { Button { router.tab = tab } label: { RowLabel(p.rawValue, systemImage: p.icon) } }
            else { NavigationLink { destination(p) } label: { RowLabel(p.rawValue, systemImage: p.icon) } }
        }
    }
    @ViewBuilder private var more: some View {
        ResultSection(title: "Unraid-instellingen", items: pages) { p in
            NavigationLink { GUIScreen(task: .page(p.path), title: p.title) } label: { RowLabel(p.title, systemImage: p.icon) }
        }
        ResultSection(title: "Home Assistant-instellingen", items: homePages) { p in
            NavigationLink { HAWebScreen(page: p) } label: { RowLabel(p.title, systemImage: p.icon) }
        }
    }

    @ViewBuilder private func destination(_ place: Place) -> some View {
        switch place {
        case .storage: StorageView()
        case .health: DriveHealthView()
        case .machines: VMsView()
        case .notifications: NotificationsView()
        case .logs: LogListView()
        case .temperatures: SensorsView()
        case .terminal: GUIScreen(task: .terminal)
        case .labels: LabelsView()
        case .cleanup: CleanupView()
        case .indexers: IndexersView()
        case .apps: ServicesView()
        case .logins: LoginsView()
        case .automations: HAEntitiesView(kind: .automations)
        case .scripts: HAEntitiesView(kind: .scripts)
        case .scenes: HAEntitiesView(kind: .scenes)
        case .integrations: HAIntegrationsView()
        case .updates: HAUpdatesView()
        case .theme: ThemeView()
        case .copy: BackupView()
        case .expiry: ExpiryView()
        case .mail: MailView()
        case .server: SetupView(isFirstRun: false)
        case .tailscale: TailscaleView()
        case .hide: HiddenPagesView()
        case .menu: MenuEditor()
        case .sharing: ShareHelpView()
        case .tax: TaxView()
        case .duplicates: DuplicatesView()
        case .parcelAdd: AddParcelView()
        case .parcelArchive: ParcelArchiveView()
        case .unraid: UnraidPagesView()
        case .doorbell: DoorbellView()
        case .documents, .cameras, .shop, .parcels, .messages, .cleanPower: EmptyView()
        }
    }

    // MARK: Rijen

    private func mediaRow(_ m: MediaItem) -> some View {
        NavigationLink { MediaDetailView(id: m.tmdbID, isTV: m.isTV, title: m.displayTitle) } label: {
            line(m.displayTitle, [m.year, MediaStatus.label(m.mediaInfo?.status) ?? ""]) { Poster(url: m.poster, title: "") }
        }
    }
    /// De pagina met het verloop van dit apparaat.
    private func history(_ s: HAState) -> HAPage { HAPage(title: s.name, icon: s.symbol, path: "/history?entity_id=\(s.entity_id)") }

    private func deviceRow(_ s: HAState) -> some View {
        HStack(spacing: 12) {
            NavigationLink { if s.domain == "camera" { CameraScreen(camera: s) } else { HAWebScreen(page: history(s)) } } label: { words(s.name, [s.kind, s.stateText]) }
            if s.canSwitch {
                Toggle(s.name, isOn: Binding(get: { s.isOn }, set: { on in call(s, on ? "turn_on" : "turn_off") })).labelsHidden()
            }
        }
    }
    private func runRow(_ s: HAState) -> some View {
        HStack {
            words(s.name, [s.kind, s.domain == "automation" ? s.stateText : ""])
            Spacer()
            Button { ran = s.id; call(s, s.domain == "automation" ? "trigger" : "turn_on") } label: { Image(systemName: ran == s.id ? "checkmark" : "play.fill").frame(width: 36, height: 36) }
                .buttonStyle(.borderless).accessibilityLabel("Voer \(s.name) uit").disabled(!s.isAvailable)
        }
    }
    private func words(_ title: String, _ facts: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).lineLimit(2)
            let detail = facts.filter { !$0.isEmpty }.joined(separator: " · ")
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
    }
    private func line<Picture: View>(_ title: String, _ facts: [String], @ViewBuilder _ picture: () -> Picture) -> some View {
        HStack(spacing: 12) { picture().frame(width: 34, height: 51); words(title, facts) }
    }

    // MARK: Acties

    private func openJellyfin() {
        router.mediaSection = .watch
        router.tab = .media
    }
    private func call(_ s: HAState, _ service: String) {
        guard let client = services.homeAssistant else { return }
        Task {
            do { try await client.service(s.domain, service, entity: s.id) } catch { ran = nil; store.show(s.name, error) }
            try? await Task.sleep(for: .milliseconds(600))
            await index.loadStates(services)
            if ran == s.id { ran = nil }
        }
    }

    private func find() async {
        guard text.count > 1 else { documents = []; media = []; library = []; books = []; isSearching = false; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let query = text
        async let d = services.paperless(store)?.documents(search: query)
        async let m = services.seerr(store)?.search(query)
        async let j = services.jellyfin(store)?.search(query)
        async let b = services.calibre(store)?.search(query).books
        let first = ((try? await d) ?? [], (try? await m) ?? [])
        let second = ((try? await j) ?? [], (try? await b) ?? [])
        guard !Task.isCancelled else { return }
        documents = first.0
        media = first.1
        library = second.0
        books = second.1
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
        .pageTitle("Opruimen")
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
                            Image(systemName: chosen.contains(item.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(chosen.contains(item.id) ? Theme.accent : Color.secondary)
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
