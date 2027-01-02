import SwiftUI

/// Sleutels en verbindingen voor Seerr, qBittorrent, Paperless en Home Assistant.
@MainActor @Observable
final class ServicesStore {
    private(set) var secrets: [Service: String] = [:]
    private(set) var qbittorrentUser: String
    private(set) var calibreUser: String
    private(set) var homeAssistantAddresses: [String]
    /// Het adres van Home Assistant dat nu werkt.
    private(set) var homeAssistantURL: URL?
    private(set) var homeAssistantUnreachable = false

    /// Bewaarde logins voor webpagina's, per site.
    private(set) var logins: [String: SiteLogin] = [:]
    /// Logins die de site weigerde. Die probeert de app niet nog eens tot je ze aanpast.
    @ObservationIgnored private var rejected: Set<String> = []

    @ObservationIgnored private var torrentClient: QBittorrent?
    @ObservationIgnored private var resolveCount = 0
    private static let userKey = "qbittorrentUser", calibreKey = "calibreUser", haKey = "homeAssistant", loginsKey = "sitesWithLogin"

    init() {
        qbittorrentUser = "admin"; calibreUser = ""; homeAssistantAddresses = []
        reloadSaved()
    }
    /// Leest alles opnieuw uit het geheugen van dit apparaat, ook na het terugzetten van een reservekopie.
    func reloadSaved() {
        let defaults = UserDefaults.standard
        torrentClient = nil
        rejected = []
        logins = [:]
        qbittorrentUser = defaults.string(forKey: Self.userKey) ?? "admin"
        calibreUser = defaults.string(forKey: Self.calibreKey) ?? ""
        homeAssistantAddresses = defaults.stringArray(forKey: Self.haKey) ?? []
        for service in Service.allCases { secrets[service] = Keychain.read("service.\(service.rawValue)") }
        for site in defaults.stringArray(forKey: Self.loginsKey) ?? [] {
            if let text = Keychain.read("login.\(site)"), let login = try? JSONDecoder().decode(SiteLogin.self, from: Data(text.utf8)) { logins[site] = login }
        }
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["HOMEHUB_DEMO"] != nil {
            for service in [Service.seerr, .paperless, .jellyfin, .sonarr, .radarr, .prowlarr, .bazarr, .calibre, .bindery, .mealie, .audiobookshelf] { secrets[service] = "geheim" }
            calibreUser = "martijn"
            if env["HOMEHUB_SCREEN"] == "bookswrong" { secrets[.calibre] = "fout" }
            logins = [SiteLogin.unraid: SiteLogin(user: "root", password: "geheim"), "sonarr": SiteLogin(user: "martijn", password: "geheim"), "prowlarr": SiteLogin(user: "martijn", password: "verkeerd")]
            if let url = env["HOMEHUB_HA"], let token = env["HOMEHUB_HA_TOKEN"] {
                homeAssistantAddresses = [url]
                secrets[.homeAssistant] = token
            }
        }
        #endif
    }

    // MARK: Verbindingen

    func baseURL(_ service: Service, _ server: ServerStore) -> URL? {
        if service == .homeAssistant { return homeAssistantURL }
        guard let container = server.containers.first(where: { service.matches($0) && $0.isRunning }) ?? server.containers.first(where: service.matches),
              let url = server.webURL(for: container), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.query = nil
        parts.fragment = nil
        if parts.path == "/" { parts.path = "" }
        return parts.url
    }

    func seerr(_ server: ServerStore) -> Seerr? {
        guard let key = secrets[.seerr], let url = baseURL(.seerr, server) else { return nil }
        return Seerr(base: url, key: key)
    }
    func paperless(_ server: ServerStore) -> Paperless? {
        guard let token = secrets[.paperless], let url = baseURL(.paperless, server) else { return nil }
        return Paperless(base: url, token: token)
    }
    func qbittorrent(_ server: ServerStore) -> QBittorrent? {
        guard let url = baseURL(.qbittorrent, server) else { return nil }
        let secret = secrets[.qbittorrent] ?? "" // Leeg: qBittorrent staat open zonder wachtwoord.
        // Hergebruik de sessie, anders logt de app bij elke verversing opnieuw in.
        if let client = torrentClient, client.base == url, client.secret == secret, client.user == qbittorrentUser { return client }
        let client = QBittorrent(base: url, user: qbittorrentUser, secret: secret)
        torrentClient = client
        return client
    }
    /// Sonarr of Radarr.
    func arr(_ service: Service, _ server: ServerStore) -> Arr? {
        guard let key = secrets[service], let url = baseURL(service, server) else { return nil }
        return Arr(service, base: url, key: key)
    }
    func bazarr(_ server: ServerStore) -> Bazarr? {
        guard let key = secrets[.bazarr], let url = baseURL(.bazarr, server) else { return nil }
        return Bazarr(base: url, key: key)
    }
    func prowlarr(_ server: ServerStore) -> Prowlarr? {
        guard let key = secrets[.prowlarr], let url = baseURL(.prowlarr, server) else { return nil }
        return Prowlarr(base: url, key: key)
    }
    func jellyfin(_ server: ServerStore) -> Jellyfin? {
        guard let key = secrets[.jellyfin], let url = baseURL(.jellyfin, server) else { return nil }
        return Jellyfin(base: url, key: key)
    }
    func calibre(_ server: ServerStore) -> CalibreWeb? {
        guard let password = secrets[.calibre], let url = baseURL(.calibre, server) else { return nil }
        return CalibreWeb(base: url, user: calibreUser, password: password)
    }
    func bindery(_ server: ServerStore) -> Bindery? {
        guard let key = secrets[.bindery], let url = baseURL(.bindery, server) else { return nil }
        return Bindery(base: url, key: key)
    }
    func mealie(_ server: ServerStore) -> Mealie? {
        guard let key = secrets[.mealie], let url = baseURL(.mealie, server) else { return nil }
        return Mealie(base: url, key: key)
    }
    func audioShelf(_ server: ServerStore) -> AudioShelf? {
        guard let key = secrets[.audiobookshelf], let url = baseURL(.audiobookshelf, server) else { return nil }
        return AudioShelf(base: url, key: key)
    }
    var homeAssistant: HomeAssistant? {
        guard let url = homeAssistantURL, let token = secrets[.homeAssistant] else { return nil }
        return HomeAssistant(base: url, token: token)
    }

    func isConfigured(_ service: Service) -> Bool {
        service.isOpen || (secrets[service] != nil && (service != .homeAssistant || !homeAssistantAddresses.isEmpty))
    }

    func resolveHomeAssistant() async {
        let urls = homeAssistantAddresses.compactMap(ServerConfig.normalize)
        guard !urls.isEmpty else { homeAssistantURL = nil; return }
        resolveCount += 1
        let mine = resolveCount
        var found = await HTTP.firstReachable(urls) { await HomeAssistant.probe($0) }
        // Eén gemist antwoord hoeft niet te betekenen dat hij weg is.
        if found == nil {
            try? await Task.sleep(for: .seconds(1))
            found = await HTTP.firstReachable(urls) { await HomeAssistant.probe($0) }
        }
        guard mine == resolveCount else { return }
        homeAssistantURL = found
        homeAssistantUnreachable = found == nil
    }

    // MARK: Bewaren

    /// Test de gegevens eerst en bewaart ze pas als ze werken.
    func connect(_ service: Service, secret input: String, user: String, addresses: [String], server: ServerStore) async throws {
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = typed.isEmpty ? (secrets[service] ?? "") : typed
        guard !secret.isEmpty || service == .qbittorrent else { throw ServiceError.unauthorized(service.title) }
        switch service {
        case .homeAssistant:
            let urls = addresses.compactMap(ServerConfig.normalize)
            guard let url = await HTTP.firstReachable(urls, { await HomeAssistant.probe($0) }) else { throw ServiceError.unreachable(service.title) }
            _ = try await HomeAssistant(base: url, token: secret).config()
            homeAssistantAddresses = addresses
            homeAssistantURL = url
            homeAssistantUnreachable = false
            UserDefaults.standard.set(addresses, forKey: Self.haKey)
        case .seerr:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Seerr(base: url, key: secret).check()
        case .paperless:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            _ = try await Paperless(base: url, token: secret).documents()
        case .qbittorrent:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            _ = try await QBittorrent(base: url, user: user, secret: secret).transfer()
            qbittorrentUser = user
            UserDefaults.standard.set(user, forKey: Self.userKey)
        case .sonarr, .radarr:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Arr(service, base: url, key: secret).check()
        case .prowlarr:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Prowlarr(base: url, key: secret).check()
        case .bazarr:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Bazarr(base: url, key: secret).check()
        case .jellyfin:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Jellyfin(base: url, key: secret).check()
        case .bindery:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Bindery(base: url, key: secret).check()
        case .mealie:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Mealie(base: url, key: secret).check()
        case .audiobookshelf:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await AudioShelf(base: url, key: secret).check()
        case .calibre:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            let name = user.trimmingCharacters(in: .whitespaces)
            _ = try await CalibreWeb(base: url, user: name, password: secret).page(CalibreWeb.all)
            calibreUser = name
            UserDefaults.standard.set(name, forKey: Self.calibreKey)
            // Dezelfde gegevens openen ook de lezer op de webpagina.
            if let site = server.containers.first(where: service.matches)?.name { _ = saveLogin(SiteLogin(user: name, password: secret), for: site) }
        case .labels, .scrutiny: return
        }
        guard Keychain.write(secret, account: "service.\(service.rawValue)") else {
            throw APIError.server("De sleutel kon niet veilig worden bewaard op deze iPhone.")
        }
        secrets[service] = secret.isEmpty ? nil : secret
    }

    func disconnect(_ service: Service) {
        Keychain.write(nil, account: "service.\(service.rawValue)")
        secrets[service] = nil
        if service == .qbittorrent { torrentClient = nil }
        if service == .homeAssistant {
            homeAssistantAddresses = []
            homeAssistantURL = nil
            UserDefaults.standard.removeObject(forKey: Self.haKey)
        }
    }
    func disconnectAll() {
        Service.allCases.forEach(disconnect)
        Array(logins.keys).forEach { _ = saveLogin(nil, for: $0) }
    }

    // MARK: Automatisch inloggen

    /// De login die de app nu mag invullen.
    func usableLogin(_ site: String) -> SiteLogin? { rejected.contains(site) ? nil : logins[site] }
    func reject(_ site: String) { rejected.insert(site) }

    func saveLogin(_ login: SiteLogin?, for site: String) -> Bool {
        let text = login.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
        guard Keychain.write(text, account: "login.\(site)") else { return false }
        logins[site] = login
        rejected.remove(site)
        UserDefaults.standard.set(logins.keys.sorted(), forKey: Self.loginsKey)
        return true
    }
}

enum AppTab: String, CaseIterable, Identifiable { case start, docker, media, documents, home, dashboard, parcels, cameras, shop, messages, manage, samen, games, drone, food; var id: Self { self } }

/// Laat schermen naar een ander onderdeel springen.
@MainActor @Observable
final class Router {
    enum Sheet: Identifiable { case menu; var id: Self { self } }
    /// Schermen die je vanaf elke plek kunt openen.
    var extra: Extra?
    var tab = AppTab.start
    private(set) var restarts: [AppTab: Int] = [:]
    var isMenuOpen = false
    var sheet: Sheet?
    /// Het deurbelscherm ligt over alles heen.
    var showsDoorbell = false
    var wantsSearch = false
    var wantsScan = false
    var wantsExpiry = false
    /// De terminal gebruikt het hele scherm.
    var hidesBar = false
    /// Onderdelen waarvan het beginscherm nu in beeld is.
    var roots = Roots()
    struct Roots {
        private var counts: [AppTab: Int] = [:]
        mutating func insert(_ tab: AppTab) { counts[tab, default: 0] += 1 }
        mutating func remove(_ tab: AppTab) { counts[tab, default: 0] -= 1 }
        func contains(_ tab: AppTab) -> Bool { counts[tab, default: 0] > 0 }
    }
    /// Nog eens tikken op een knop brengt je terug naar het begin van dat onderdeel.
    func press(_ new: AppTab) { if tab == new { restarts[new, default: 0] += 1 } else { tab = new } }

    /// Opent de juiste plek na een tik op een melding of op het app-icoon.
    func handle(_ url: URL) {
        isMenuOpen = false
        let place = (url.host ?? "").lowercased()
        showsDoorbell = place == "deurbel"
        switch place {
        case "deurbel": break
        case "zoeken": tab = .start; wantsSearch = true
        case "scannen": tab = .documents; wantsScan = true
        case "contracten": tab = .documents; wantsExpiry = true
        case "docker": tab = .docker
        case "downloads": mediaSection = .downloads; tab = .media
        case "kijken": mediaSection = .watch; tab = .media
        case "opslag": tab = .start; extra = .folders
        case "snelheid": tab = .start; extra = .speed
        case "kamers": tab = .start; extra = .rooms
        case "reizen": tab = .start; extra = .travel
        case "herinneringen": tab = .start; extra = .reminders
        case "112": tab = .start; extra = .alarms
        case "rooster": tab = .start; extra = .roster
        case "boodschappen": tab = .start; extra = .shopping
        case "klusjes": tab = .start; extra = .chores
        case "dagverslag": tab = .start; extra = .report
        case "week": tab = .start; extra = .week
        case "stand": tab = .start; extra = .modes
        case "allesuit": tab = .start; extra = .allOff
        case "welterusten": tab = .start; extra = .goodnight
        case "voorraad": tab = .start; extra = .stock
        case "samen": tab = .samen
        case "spelen", "games": tab = .games
        case "drone": tab = .drone
        case "recepten": tab = .food
        case "scannen": tab = .start; extra = .barcodes
        case "luisterboeken": mediaSection = .audio; tab = .media
        case "steam": tab = .start; extra = .steam
        case "ochtendblad": tab = .start; extra = .paper
        case "wekker": tab = .start; extra = .wake
        case "recept": if let link = RecipeLink.read(url) { bring(IncomingRecipe(link: link)) } else { tab = .start; extra = .kitchen }
        case "gedeeld":
            guard let data = Handover.take(), let pdf = SharedPDF(data: data, filename: Self.query(url, "naam") ?? "Document") else { Shortcuts.shared.failed = true; return }
            Task { recipe = nil; shared = nil; await Self.clear(); extra = nil; shared = pdf }
        case "recepttekst": let text = Self.query(url, "t") ?? Shortcuts.shared.recipeText; Shortcuts.shared.recipeText = ""; bring(IncomingRecipe(link: LinkFinder.first(text), text: text))
        case "media": tab = .media
        case "documenten": tab = .documents
        case "thuis": tab = .home
        case "dashboard": tab = .dashboard
        case "pakketten": tab = .parcels
        case "cameras": tab = .cameras
        case "appwinkel": tab = .shop
        case "meldingen": tab = .messages
        case "beheer": tab = .manage
        default: tab = .start
        }
    }
    private static func query(_ url: URL, _ name: String) -> String? { URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value }
    /// Openen van een spel in de pagina Games.
    var game: String?
    var mediaSection = MediaSection.discover
    /// Laat een recept zien, ook als er nog een ander scherm openstaat.
    func bring(_ new: IncomingRecipe) {
        Task {
            recipe = nil; shared = nil
            await Self.clear()
            extra = nil
            recipe = new
        }
    }
    /// Sluit wat er openstaat. Anders kan een nieuw scherm er niet bovenop.
    static func clear() async {
        let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        if root?.presentedViewController != nil { root?.dismiss(animated: false); try? await Task.sleep(for: .milliseconds(600)) }
    }
    /// Zoektekst die vanaf Start naar Ontdek meegaat.
    var discoverSearch: String?
    /// Een pdf die via het deelmenu van de iPhone binnenkwam.
    var shared: SharedPDF?
    /// Een recept dat via Opdrachten of het deelmenu binnenkwam.
    var recipe: IncomingRecipe?
    @ObservationIgnored var arriving: [SharedPDF] = []
    @ObservationIgnored var collecting: Task<Void, Never>?
}
enum MediaSection: String, CaseIterable { case discover = "Ontdek", agenda = "Agenda", downloads = "Downloads", watch = "Jellyfin", books = "Boeken", audio = "Audioboeken", requests = "Aanvragen" }
