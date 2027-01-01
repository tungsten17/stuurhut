import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// De apps op de server die een eigen scherm hebben.
enum Service: String, CaseIterable, Identifiable, Sendable {
    case seerr, qbittorrent, jellyfin, sonarr, radarr, prowlarr, bazarr, calibre, bindery, paperless, mealie, audiobookshelf, homeAssistant, scrutiny, labels

    var id: String { rawValue }
    var title: String {
        switch self {
        case .seerr: return "Seerr"
        case .qbittorrent: return "qBittorrent"
        case .paperless: return "Paperless"
        case .homeAssistant: return "Home Assistant"
        case .labels: return "Labels"
        case .jellyfin: return "Jellyfin"
        case .sonarr: return "Sonarr"
        case .radarr: return "Radarr"
        case .prowlarr: return "Prowlarr"
        case .bazarr: return "Bazarr"
        case .scrutiny: return "Scrutiny"
        case .calibre: return "Calibre-Web"
        case .bindery: return "Bindery"
        case .mealie: return "Mealie"
        case .audiobookshelf: return "Audiobookshelf"
        }
    }
    /// Werkt zonder sleutel, dus koppelen hoeft niet.
    var isOpen: Bool { self == .labels || self == .scrutiny }

    /// Herkent de container aan image of naam.
    func matches(_ c: Container) -> Bool {
        let image = c.image.lowercased(), name = c.name.lowercased()
        switch self {
        case .seerr: return image.contains("seerr") || name.contains("seerr")
        case .qbittorrent: return image.contains("qbittorrent") || name.contains("qbittorrent")
        case .paperless: return image.contains("paperless-ngx") || name == "paperless-ngx"
        case .labels: return name.contains("labelprint") || image.contains("labelprint")
        case .homeAssistant: return false
        case .calibre: return image.contains("calibre-web") || name.contains("calibre-web")
        case .jellyfin, .sonarr, .radarr, .prowlarr, .bazarr, .scrutiny, .bindery, .mealie, .audiobookshelf:
            // Alleen de app zelf, dus niet een hulpje met de naam erin zoals "sonarr-exporter".
            let repository = image.split(separator: "/").last.map(String.init) ?? image
            return name == rawValue || repository.split(whereSeparator: { ":@".contains($0) }).first.map(String.init) == rawValue
        }
    }
}

enum ServiceError: LocalizedError, Equatable {
    case unreachable(String), unauthorized(String), http(String, Int, String?), unreadable(String), uncertain(String), tooMany(String)

    var errorDescription: String? {
        switch self {
        case .unreachable(let s): return "\(s) is niet bereikbaar."
        case .unauthorized(let s): return "\(s) weigert de toegang. Controleer de sleutel of het wachtwoord."
        case .http(let s, let code, let message): return "\(s): \(message ?? "foutcode \(code)")"
        case .tooMany(let s): return "\(s) heeft te veel mislukte pogingen gezien en blokkeert het inloggen even. Wacht twee minuten en controleer eerst je gebruikersnaam en wachtwoord."
        case .unreadable(let s): return "\(s) gaf een onverwacht antwoord."
        case .uncertain(let s): return "De verbinding met \(s) viel weg. Controleer of de actie is gelukt voordat je het opnieuw probeert."
        }
    }
}

#if !canImport(FoundationNetworking)
/// Na een geweigerde login stuurt iOS het verzoek uit zichzelf nog eens. Dat telt op de server als extra foute poging,
/// dus we breken het af en onthouden dat de login geweigerd is.
private final class LoginGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var refused = false
    var wasRefused: Bool { lock.lock(); defer { lock.unlock() }; return refused }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(challenge.protectionSpace.authenticationMethod) else {
            return completionHandler(.performDefaultHandling, nil)
        }
        lock.lock(); refused = true; lock.unlock()
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}
#endif

enum HTTP {
    private static let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    static func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
    static func form(_ fields: [(String, String)]) -> String { fields.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&") }

    static func url(_ base: URL, _ path: String, _ query: [(String, String)] = []) -> URL? {
        var text = base.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text + path + (query.isEmpty ? "" : "?" + form(query)))
    }

    static func send(_ service: String, _ base: URL, _ path: String, query: [(String, String)] = [],
                     method: String = "GET", headers: [String: String] = [:], body: Data? = nil, type: String? = nil,
                     timeout: TimeInterval = 20, accept: Set<Int> = []) async throws -> Data {
        try await exchange(service, base, path, query: query, method: method, headers: headers, body: body, type: type, timeout: timeout, accept: accept).0
    }

    static func exchange(_ service: String, _ base: URL, _ path: String, query: [(String, String)] = [],
                         method: String = "GET", headers: [String: String] = [:], body: Data? = nil, type: String? = nil,
                         timeout: TimeInterval = 20, accept: Set<Int> = []) async throws -> (Data, HTTPURLResponse) {
        guard let url = url(base, path, query) else { throw ServiceError.unreachable(service) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.httpBody = body
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        if let type { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        let data: Data, response: URLResponse
        do {
            #if canImport(FoundationNetworking)
            (data, response) = try await Net.session.data(for: request)
            #else
            let login = LoginGuard()
            do { (data, response) = try await Net.session.data(for: request, delegate: login) }
            catch { if login.wasRefused { throw ServiceError.unauthorized(service) }; throw error }
            #endif
        }
        catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            let neverSent: Set<URLError.Code> = [.cannotConnectToHost, .cannotFindHost, .notConnectedToInternet]
            throw method == "GET" || neverSent.contains(error.code) ? ServiceError.unreachable(service) : ServiceError.uncertain(service)
        }
        guard let http = response as? HTTPURLResponse else { throw ServiceError.unreadable(service) }
        let code = http.statusCode
        if accept.contains(code) { return (data, http) }
        switch code {
        case 200..<300: return (data, http)
        case 401, 403: throw ServiceError.unauthorized(service)
        case 429: throw ServiceError.tooMany(service)
        default:
            let json = try? JSONDecoder().decode(JSONValue.self, from: data)
            throw ServiceError.http(service, code, json?["message"]?.text ?? json?["error"]?.text ?? json?["detail"]?.text)
        }
    }

    static func decode<T: Decodable>(_ service: String, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw ServiceError.unreadable(service) }
    }

    static func json(_ value: [String: JSONValue]) -> Data { (try? JSONEncoder().encode(value)) ?? Data() }

    /// Kiest het eerste adres dat antwoordt, met voorrang voor wat vooraan staat (thuis).
    static func firstReachable(_ urls: [URL], _ test: @escaping @Sendable (URL) async -> Bool) async -> URL? {
        await withTaskGroup(of: URL?.self) { group -> URL? in
            for (index, url) in urls.enumerated() {
                group.addTask {
                    if index > 0 { try? await Task.sleep(nanoseconds: UInt64(index) * 700_000_000) }
                    if Task.isCancelled { return nil }
                    return await test(url) ? url : nil
                }
            }
            for await result in group { if let result { group.cancelAll(); return result } }
            return nil
        }
    }
}

// MARK: qBittorrent

struct Torrent: Decodable, Identifiable, Equatable, Sendable {
    let hash, name, state: String
    let size, progress, dlspeed, upspeed, eta, ratio: Double
    let category: String?
    var id: String { hash }

    var isStopped: Bool { state.hasPrefix("stopped") || state.hasPrefix("paused") }
    var isDone: Bool { progress >= 1 }
    var hasProblem: Bool { state == "error" || state == "missingFiles" }
    var isDownloading: Bool { !isDone && !isStopped && !hasProblem }
    var stateLabel: String {
        switch state {
        case "error": return "Fout"
        case "missingFiles": return "Bestanden ontbreken"
        case "moving": return "Verplaatsen"
        case "metaDL", "forcedMetaDL": return "Gegevens ophalen"
        case "stalledDL": return "Wacht op bronnen"
        case "queuedDL", "queuedUP": return "In de wachtrij"
        case _ where state.hasPrefix("checking"): return "Controleren"
        case _ where isStopped: return isDone ? "Klaar" : "Gestopt"
        default: return isDone ? "Delen" : "Downloaden"
        }
    }
    var timeLeft: String? {
        guard isDownloading, eta > 0, eta < 8_640_000 else { return nil }
        let m = Int(eta / 60)
        if m < 1 { return "nog minder dan 1 min" }
        return m >= 1440 ? "nog \(m / 1440) d \(m % 1440 / 60) u" : m >= 60 ? "nog \(m / 60) u \(m % 60) min" : "nog \(m) min"
    }
}
struct TransferInfo: Decodable, Equatable, Sendable {
    let dl_info_speed, up_info_speed: Double
    let connection_status: String
}

struct QBittorrent: Sendable {
    let base: URL
    let user: String
    let secret: String
    private let login = Login()
    private let name = "qBittorrent"

    private actor Login {
        private(set) var cookie: String?
        func store(_ value: String?) { cookie = value }
    }

    init(base: URL, user: String, secret: String) {
        self.base = base
        self.user = user
        self.secret = secret
    }

    private var usesKey: Bool { secret.hasPrefix("qbt_") }

    private func call(_ path: String, query: [(String, String)] = [], form: [(String, String)]? = nil) async throws -> Data {
        func once() async throws -> Data {
            var headers: [String: String] = [:]
            if usesKey { headers["Authorization"] = "Bearer \(secret)" }
            else if let cookie = await login.cookie { headers["Cookie"] = cookie }
            return try await HTTP.send(name, base, "/api/v2" + path, query: query, method: form == nil ? "GET" : "POST", headers: headers,
                                body: form.map { Data(HTTP.form($0).utf8) }, type: form == nil ? nil : "application/x-www-form-urlencoded")
        }
        do { return try await once() }
        catch ServiceError.unauthorized(_) where !usesKey && !secret.isEmpty {
            let (reply, response) = try await HTTP.exchange(name, base, "/api/v2/auth/login", method: "POST",
                                                            body: Data(HTTP.form([("username", user), ("password", secret)]).utf8),
                                                            type: "application/x-www-form-urlencoded")
            if String(decoding: reply, as: UTF8.self).hasPrefix("Fails") { throw ServiceError.unauthorized(name) }
            await login.store(response.value(forHTTPHeaderField: "Set-Cookie")?.split(separator: ";").first.map(String.init))
            return try await once()
        }
    }

    func torrents() async throws -> [Torrent] {
        try HTTP.decode(name, try await call("/torrents/info", query: [("sort", "added_on"), ("reverse", "true")]))
    }
    func transfer() async throws -> TransferInfo { try HTTP.decode(name, try await call("/transfer/info")) }
    func isSlow() async throws -> Bool { String(decoding: try await call("/transfer/speedLimitsMode"), as: UTF8.self).hasPrefix("1") }
    func toggleSlow() async throws { _ = try await call("/transfer/toggleSpeedLimitsMode", form: []) }
    func start(_ hashes: [String]) async throws { _ = try await call("/torrents/start", form: [("hashes", hashes.joined(separator: "|"))]) }
    func stop(_ hashes: [String]) async throws { _ = try await call("/torrents/stop", form: [("hashes", hashes.joined(separator: "|"))]) }
    func recheck(_ hash: String) async throws { _ = try await call("/torrents/recheck", form: [("hashes", hash)]) }
    func delete(_ hash: String, withFiles: Bool) async throws {
        _ = try await call("/torrents/delete", form: [("hashes", hash), ("deleteFiles", withFiles ? "true" : "false")])
    }
    func add(_ link: String, category: String) async throws {
        var fields = [("urls", link)]
        if !category.isEmpty { fields.append(("category", category)) }
        let reply = String(decoding: try await call("/torrents/add", form: fields), as: UTF8.self)
        if reply.hasPrefix("Fails") { throw ServiceError.http(name, 200, "deze link werkt niet") }
    }
    func categories() async throws -> [String] {
        let all: [String: JSONValue] = try HTTP.decode(name, try await call("/torrents/categories"))
        return all.keys.sorted()
    }
}

// MARK: Seerr

struct MediaInfo: Decodable, Equatable, Hashable, Sendable {
    struct Season: Decodable, Equatable, Hashable, Sendable { let seasonNumber: Int; let status: Int? }
    let status: Int?
    let tmdbId: Int?
    let mediaType: String?
    let seasons: [Season]?
}
struct MediaItem: Decodable, Identifiable, Equatable, Hashable, Sendable {
    let tmdbID: Int
    let mediaType: String?
    let title, name, releaseDate, firstAirDate, posterPath, overview: String?
    let voteAverage: Double?
    let mediaInfo: MediaInfo?
    enum CodingKeys: String, CodingKey {
        case tmdbID = "id"
        case mediaType, title, name, releaseDate, firstAirDate, posterPath, overview, voteAverage, mediaInfo
    }
    var isTV: Bool { mediaType == "tv" || (mediaType == nil && title == nil) }
    var id: String { "\(isTV ? "tv" : "movie")-\(tmdbID)" }
    var displayTitle: String { title ?? name ?? "Onbekend" }
    var year: String { String((releaseDate ?? firstAirDate ?? "").prefix(4)) }
    var poster: URL? { MediaImage.url(posterPath, width: "w342") }
}
enum MediaImage {
    static func url(_ path: String?, width: String) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(width)\(path)")
    }
}
enum MediaStatus {
    static func label(_ status: Int?) -> String? {
        switch status {
        case 2: return "In afwachting"
        case 3: return "Aangevraagd"
        case 4: return "Deels beschikbaar"
        case 5: return "Beschikbaar"
        default: return nil
        }
    }
}
struct MediaDetails: Decodable, Sendable {
    struct Genre: Decodable, Sendable { let name: String }
    struct Season: Decodable, Identifiable, Sendable {
        let seasonNumber: Int
        let episodeCount: Int?
        let name: String?
        var id: Int { seasonNumber }
    }
    let id: Int
    let title, name, overview, tagline, posterPath, backdropPath, releaseDate, firstAirDate: String?
    let runtime: Int?
    let voteAverage: Double?
    let genres: [Genre]?
    let seasons: [Season]?
    let mediaInfo: MediaInfo?
    struct Video: Decodable, Sendable { let key, name, type, site: String? }
    var relatedVideos: [Video]? = nil
    var trailer: URL? {
        let all = (relatedVideos ?? []).filter { $0.site == "YouTube" && $0.key?.range(of: "^[A-Za-z0-9_-]{6,20}$", options: .regularExpression) != nil }
        return (all.first { $0.type == "Trailer" } ?? all.first { $0.type == "Teaser" }).flatMap { URL(string: "https://www.youtube.com/watch?v=\($0.key ?? "")") }
    }
    var displayTitle: String { title ?? name ?? "Onbekend" }
}
struct MediaRequest: Decodable, Identifiable, Sendable {
    struct User: Decodable, Sendable { let displayName: String? }
    let id, status: Int
    let type: String?
    let media: MediaInfo?
    let requestedBy: User?
    let createdAt: String?
    var isTV: Bool { (type ?? media?.mediaType) == "tv" }
    var statusLabel: String {
        if status == 1 { return "Wacht op goedkeuring" }
        if status == 3 { return "Afgewezen" }
        if status == 4 { return "Mislukt" }
        return MediaStatus.label(media?.status) ?? "Goedgekeurd"
    }
}
private struct Skippable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
struct MediaPage<T: Decodable>: Decodable {
    let results: [T]
    enum CodingKeys: String, CodingKey { case results }
    init(from decoder: Decoder) throws {
        // Eén afwijkend resultaat mag niet de hele lijst laten mislukken.
        results = try decoder.container(keyedBy: CodingKeys.self).decode([Skippable<T>].self, forKey: .results).compactMap(\.value)
    }
}

struct Seerr: Sendable {
    let base: URL
    let key: String
    private let name = "Seerr"

    init(base: URL, key: String) { self.base = base; self.key = key }

    private func call(_ path: String, query: [(String, String)] = [], method: String = "GET", body: [String: JSONValue]? = nil) async throws -> Data {
        try await HTTP.send(name, base, "/api/v1" + path, query: query, method: method, headers: ["X-Api-Key": key],
                            body: body.map(HTTP.json), type: body == nil ? nil : "application/json", timeout: 30)
    }
    func check() async throws { _ = try await call("/auth/me") }
    func list(_ path: String, query: [(String, String)] = []) async throws -> [MediaItem] {
        let page: MediaPage<MediaItem> = try HTTP.decode(name, try await call(path, query: query + [("page", "1"), ("language", "nl")]))
        return page.results.filter { $0.mediaType != "person" && $0.mediaType != "collection" }
    }
    func films(_ set: FilmSet) async throws -> [MediaItem] {
        switch set.source {
        case .path(let path, let extra):
            var all: [MediaItem] = []
            for page in 1...2 {
                let reply: MediaPage<MediaItem> = try HTTP.decode(name, try await call(path, query: extra.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } + [("page", "\(page)"), ("language", "nl")]))
                all += reply.results.filter { new in !all.contains { $0.id == new.id } }
                if reply.results.count < 20 { break }
            }
            return all
        case .collection(let id):
            struct Parts: Decodable { let parts: [MediaItem] }
            let reply: Parts = try HTTP.decode(name, try await call("/collection/\(id)", query: [("language", "nl")]))
            return reply.parts.sorted { ($0.releaseDate ?? "9") < ($1.releaseDate ?? "9") }
        }
    }
    func search(_ text: String) async throws -> [MediaItem] { try await list("/search", query: [("query", text)]) }
    func details(_ id: Int, tv: Bool) async throws -> MediaDetails {
        try HTTP.decode(name, try await call("/\(tv ? "tv" : "movie")/\(id)", query: [("language", "nl")]))
    }
    func recommendations(_ id: Int, tv: Bool) async throws -> [MediaItem] { try await list("/\(tv ? "tv" : "movie")/\(id)/recommendations") }
    func requests() async throws -> [MediaRequest] {
        let page: MediaPage<MediaRequest> = try HTTP.decode(name, try await call("/request", query: [("take", "25"), ("skip", "0"), ("sort", "added")]))
        return page.results
    }
    func request(_ id: Int, tv: Bool, seasons: [Int]) async throws {
        var body: [String: JSONValue] = ["mediaType": .string(tv ? "tv" : "movie"), "mediaId": .number(Double(id))]
        if tv { body["seasons"] = .array(seasons.sorted().map { .number(Double($0)) }) }
        _ = try await call("/request", method: "POST", body: body)
    }
    func decide(_ id: Int, approve: Bool) async throws { _ = try await call("/request/\(id)/\(approve ? "approve" : "decline")", method: "POST") }
    func deleteRequest(_ id: Int) async throws { _ = try await call("/request/\(id)", method: "DELETE") }
}

// MARK: Paperless

struct PaperlessDocument: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    var title: String
    var created: String?
    let added: String?
    var correspondent, document_type: Int?
    var tags: [Int]?
    /// De map waar het document in staat.
    var storage_path: Int?
    var custom_fields: [PaperlessField]?
    let mime_type, original_file_name: String?
    let page_count: Int?
    static let fieldNames = ["id", "title", "created", "added", "correspondent", "document_type", "tags", "storage_path", "custom_fields", "mime_type", "original_file_name", "page_count"]
    enum CodingKeys: String, CodingKey { case id, title, created, added, correspondent, document_type, tags, storage_path, custom_fields, mime_type, original_file_name, page_count }

    /// Alleen de datum, bijvoorbeeld "2026-12-18".
    var day: String { String((created ?? added ?? "").prefix(10)) }
    var isText: Bool { mime_type?.hasPrefix("text/") ?? false }
    func filename(_ ending: String = "pdf") -> String {
        let clean = title.replacingOccurrences(of: "[/\\\\:*?\"<>|\\p{Cntrl}]", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return "\(clean.isEmpty ? "Document \(id)" : String(clean.prefix(120))).\(ending)"
    }
}
struct PaperlessField: Codable, Hashable, Sendable { let field: Int; let value: JSONValue? }
/// Afzender, documentsoort, label of map.
struct PaperlessItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let color: String?
    let document_count: Int?
}
enum PaperlessKind: String, CaseIterable, Sendable {
    case correspondents, document_types, tags, storage_paths
    /// Waar je in de lijst op kunt filteren.
    static let filters: [PaperlessKind] = [.correspondents, .document_types, .tags]
    var title: String { self == .correspondents ? "Afzender" : self == .document_types ? "Soort" : self == .tags ? "Label" : "Map" }
}
struct PaperlessCatalog: Codable, Equatable, Sendable {
    var correspondents: [PaperlessItem] = []
    var types: [PaperlessItem] = []
    var tags: [PaperlessItem] = []
    var folders: [PaperlessItem] = []
    subscript(kind: PaperlessKind) -> [PaperlessItem] {
        get { switch kind { case .correspondents: return correspondents; case .document_types: return types; case .tags: return tags; case .storage_paths: return folders } }
        set { switch kind { case .correspondents: correspondents = newValue; case .document_types: types = newValue; case .tags: tags = newValue; case .storage_paths: folders = newValue } }
    }
    func name(_ kind: PaperlessKind, _ id: Int?) -> String? { id.flatMap { id in self[kind].first { $0.id == id }?.name } }
}
enum DocumentGrouping: String, CaseIterable, Sendable {
    case month = "Maand", correspondent = "Afzender", type = "Soort"

    struct Group: Identifiable, Equatable, Sendable { let title: String; let documents: [PaperlessDocument]; var id: String { title } }
    func groups(_ documents: [PaperlessDocument], _ catalog: PaperlessCatalog) -> [Group] {
        let sorted = documents.sorted { ($0.day, $0.id) > ($1.day, $1.id) }
        if self == .month {
            var result: [(String, [PaperlessDocument])] = []
            for d in sorted {
                let title = Format.month(d.day).capitalizedFirst
                if result.last?.0 == title { result[result.count - 1].1.append(d) } else { result.append((title, [d])) }
            }
            return result.map { Group(title: $0.0, documents: $0.1) }
        }
        let none = self == .correspondent ? "Zonder afzender" : "Zonder soort"
        let all = Dictionary(grouping: sorted) { (self == .correspondent ? catalog.name(.correspondents, $0.correspondent) : catalog.name(.document_types, $0.document_type)) ?? none }
        return all.map { Group(title: $0.key, documents: $0.value) }.sorted { a, b in
            if (a.title == none) != (b.title == none) { return b.title == none }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }
}

struct Paperless: Sendable {
    let base: URL
    let token: String
    private let name = "Paperless"

    init(base: URL, token: String) { self.base = base; self.token = token }
    private var headers: [String: String] { ["Authorization": "Token \(token)", "Accept": "application/json"] }

    func documents(search: String = "") async throws -> [PaperlessDocument] {
        let query = search.isEmpty ? [("ordering", "-added"), ("page_size", "40")] : [("query", search), ("page_size", "40")]
        let page: MediaPage<PaperlessDocument> = try HTTP.decode(name, try await HTTP.send(name, base, "/api/documents/", query: query, headers: headers, timeout: 30))
        return page.results
    }
    private struct Page<T: Decodable>: Decodable { let next: String?; let results: [T] }

    /// Alle documenten, zonder de tekst erin zodat het snel blijft.
    func allDocuments(search: String = "") async throws -> [PaperlessDocument] {
        let fields = [("fields", PaperlessDocument.fieldNames.joined(separator: ","))]
        var found: [PaperlessDocument] = []
        for page in 1...30 {
            let query = [("page", String(page)), ("page_size", "100"), ("truncate_content", "true"), search.isEmpty ? ("ordering", "-created") : ("query", search)] + fields
            let reply: Page<PaperlessDocument> = try HTTP.decode(name, try await HTTP.send(name, base, "/api/documents/", query: query, headers: headers, timeout: 45))
            found += reply.results
            if reply.next == nil { break }
        }
        return found
    }
    func catalog() async throws -> PaperlessCatalog {
        var catalog = PaperlessCatalog()
        for kind in PaperlessKind.allCases {
            let reply: Page<PaperlessItem> = try HTTP.decode(name, try await HTTP.send(name, base, "/api/\(kind.rawValue)/", query: [("page_size", "1000"), ("ordering", "name")], headers: headers, timeout: 30))
            catalog[kind] = reply.results
        }
        return catalog
    }
    func create(_ kind: PaperlessKind, _ title: String) async throws -> PaperlessItem {
        try HTTP.decode(name, try await HTTP.send(name, base, "/api/\(kind.rawValue)/", method: "POST", headers: headers, body: HTTP.json(["name": .string(title)]), type: "application/json"))
    }
    func update(_ d: PaperlessDocument) async throws {
        let body: [String: JSONValue] = [
            "title": .string(d.title), "created": .string(d.day), "correspondent": d.correspondent.map { .number(Double($0)) } ?? .null,
            "document_type": d.document_type.map { .number(Double($0)) } ?? .null, "tags": .array((d.tags ?? []).map { .number(Double($0)) }), "storage_path": d.storage_path.map { .number(Double($0)) } ?? .null,
        ]
        _ = try await HTTP.send(name, base, "/api/documents/\(d.id)/", method: "PATCH", headers: headers, body: HTTP.json(body), type: "application/json", timeout: 45)
    }
    /// Zet documenten in een map. Paperless leert daarvan voor de volgende keer.
    func move(_ ids: [Int], to folder: Int?) async throws {
        let body: [String: JSONValue] = ["documents": .array(ids.map { .number(Double($0)) }), "method": .string("set_storage_path"), "parameters": .object(["storage_path": folder.map { .number(Double($0)) } ?? .null])]
        _ = try await HTTP.send(name, base, "/api/documents/bulk_edit/", method: "POST", headers: headers, body: HTTP.json(body), type: "application/json", timeout: 60)
    }
    /// Een map heet in Paperless een opslagpad. Nieuwe post gaat er vanzelf heen zodra Paperless het patroon kent.
    func createFolder(_ title: String) async throws -> PaperlessItem {
        let safe = title.replacingOccurrences(of: "[/\\\\{}]", with: "-", options: .regularExpression)
        let body: [String: JSONValue] = ["name": .string(title), "path": .string("\(safe)/{{ created_year }}/{{ title }}"), "matching_algorithm": .number(6), "match": .string(""), "is_insensitive": .bool(true)]
        return try HTTP.decode(name, try await HTTP.send(name, base, "/api/storage_paths/", method: "POST", headers: headers, body: HTTP.json(body), type: "application/json"))
    }
    /// Alle gekozen documenten in één zipbestand.
    func zip(_ ids: [Int]) async throws -> Data {
        let body: [String: JSONValue] = ["documents": .array(ids.map { .number(Double($0)) }), "content": .string("archive"), "compression": .string("deflated"), "follow_formatting": .bool(false)]
        return try await HTTP.send(name, base, "/api/documents/bulk_download/", method: "POST", headers: ["Authorization": "Token \(token)"], body: HTTP.json(body), type: "application/json", timeout: 300)
    }

    // MARK: Aflopende contracten

    static let expiryName = "Verloopt op"
    private struct FieldDefinition: Decodable { let id: Int; let name, data_type: String }
    /// Het datumveld in Paperless; de app maakt het zo nodig aan.
    func expiryField() async throws -> Int {
        let page: Page<FieldDefinition> = try HTTP.decode(name, try await HTTP.send(name, base, "/api/custom_fields/", query: [("page_size", "200")], headers: headers))
        if let hit = page.results.first(where: { $0.name == Self.expiryName }) { return hit.id }
        let made: FieldDefinition = try HTTP.decode(name, try await HTTP.send(name, base, "/api/custom_fields/", method: "POST", headers: headers, body: HTTP.json(["name": .string(Self.expiryName), "data_type": .string("date")]), type: "application/json"))
        return made.id
    }
    func setExpiry(_ day: String?, field: Int, on d: PaperlessDocument) async throws {
        var fields = (d.custom_fields ?? []).filter { $0.field != field }
        if let day { fields.append(PaperlessField(field: field, value: .string(day))) }
        let list = fields.map { JSONValue.object(["field": .number(Double($0.field)), "value": $0.value ?? .null]) }
        _ = try await HTTP.send(name, base, "/api/documents/\(d.id)/", method: "PATCH", headers: headers, body: HTTP.json(["custom_fields": .array(list)]), type: "application/json")
    }
    private struct Content: Decodable { let id: Int; let content: String? }
    func contents() async throws -> [Int: String] {
        var all: [Int: String] = [:]
        for page in 1...10 {
            let reply: Page<Content> = try HTTP.decode(name, try await HTTP.send(name, base, "/api/documents/", query: [("page", String(page)), ("page_size", "50"), ("fields", "id,content")], headers: headers, timeout: 60))
            for row in reply.results { all[row.id] = row.content ?? "" }
            if reply.next == nil { break }
        }
        return all
    }

    // MARK: E-mail

    struct MailAccount: Decodable, Identifiable, Equatable, Sendable { let id: Int; let name, username: String? }
    func mailAccounts() async throws -> [MailAccount] {
        let page: Page<MailAccount> = try HTTP.decode(name, try await HTTP.send(name, base, "/api/mail_accounts/", headers: headers))
        return page.results
    }
    func fetchMail(_ account: Int) async throws { _ = try await HTTP.send(name, base, "/api/mail_accounts/\(account)/process/", method: "POST", headers: headers, body: HTTP.json([:]), type: "application/json", timeout: 60) }
    /// Koppelt iCloud-mail: bijlagen uit de map "Paperless" gaan het archief in, de mail schuift door naar "Paperless klaar".
    func connectMail(_ address: String, password: String) async throws {
        let account: [String: JSONValue] = ["name": .string("iCloud"), "imap_server": .string("imap.mail.me.com"), "imap_port": .number(993), "imap_security": .number(2), "username": .string(address),
                                            "password": .string(password), "character_set": .string("UTF-8"), "is_token": .bool(false), "account_type": .number(1)]
        _ = try await HTTP.send(name, base, "/api/mail_accounts/test/", method: "POST", headers: headers, body: HTTP.json(account), type: "application/json", timeout: 60)
        let made: MailAccount = try HTTP.decode(name, try await HTTP.send(name, base, "/api/mail_accounts/", method: "POST", headers: headers, body: HTTP.json(account), type: "application/json"))
        let rule: [String: JSONValue] = ["name": .string("Map Paperless"), "account": .number(Double(made.id)), "enabled": .bool(true), "folder": .string("Paperless"), "maximum_age": .number(0), "attachment_type": .number(1),
                                         "consumption_scope": .number(1), "action": .number(2), "action_parameter": .string("Paperless klaar"), "assign_title_from": .number(2), "assign_correspondent_from": .number(1), "assign_owner_from_rule": .bool(true)]
        do { _ = try await HTTP.send(name, base, "/api/mail_rules/", method: "POST", headers: headers, body: HTTP.json(rule), type: "application/json") }
        catch { try? await disconnectMail(made.id); throw error }
    }
    func disconnectMail(_ account: Int) async throws { _ = try await HTTP.send(name, base, "/api/mail_accounts/\(account)/", method: "DELETE", headers: headers) }

    /// Verplaatst naar de prullenbak van Paperless.
    func delete(_ id: Int) async throws { _ = try await HTTP.send(name, base, "/api/documents/\(id)/", method: "DELETE", headers: headers) }
    func thumbnail(_ id: Int) async throws -> Data {
        try await HTTP.send(name, base, "/api/documents/\(id)/thumb/", headers: ["Authorization": "Token \(token)"], timeout: 30)
    }
    func preview(_ id: Int) async throws -> Data {
        try await HTTP.send(name, base, "/api/documents/\(id)/preview/", headers: ["Authorization": "Token \(token)"], timeout: 90)
    }
    private struct Job: Decodable { let task_id, status: String?; let result: JSONValue? }
    enum UploadResult: Equatable, Sendable { case added, stillBusy, refused(String) }

    /// Wacht tot Paperless het bestand heeft verwerkt. Dan pas weet je zeker dat het gelukt is.
    func result(of job: String, patience: TimeInterval = 180) async throws -> UploadResult {
        let end = Date().addingTimeInterval(patience)
        while Date() < end {
            let list: [Job] = try HTTP.decode(name, try await HTTP.send(name, base, "/api/tasks/", query: [("task_id", job)], headers: ["Authorization": "Token \(token)", "Accept": "application/json; version=9"]))
            if let found = list.first(where: { $0.task_id == job }) {
                if found.status == "SUCCESS" { return .added }
                if ["FAILURE", "REVOKED"].contains(found.status ?? "") {
                    let text = found.result?.text ?? ""
                    return .refused(text.localizedCaseInsensitiveContains("duplicate") ? "Dit document staat al in Paperless" : text.isEmpty ? "Paperless kon dit bestand niet verwerken" : text)
                }
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        return .stillBusy
    }

    /// Geeft het nummer van de verwerking terug.
    @discardableResult
    func upload(_ file: Data, filename: String, title: String, mime: String) async throws -> String? {
        let boundary = "homehub-\(UUID().uuidString)"
        let body = Self.multipart(file, filename: filename, title: title, mime: mime, boundary: boundary)
        let reply = try await HTTP.send(name, base, "/api/documents/post_document/", method: "POST", headers: headers,
                                        body: body, type: "multipart/form-data; boundary=\(boundary)", timeout: 180)
        return (try? JSONDecoder().decode(JSONValue.self, from: reply))?.text
    }
    static func multipart(_ file: Data, filename: String, title: String, mime: String, boundary: String) -> Data {
        func clean(_ text: String) -> String { text.replacingOccurrences(of: "[\"\r\n]", with: "_", options: .regularExpression) }
        var body = Data()
        if !title.isEmpty {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"title\"\r\n\r\n\(title)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"document\"; filename=\"\(clean(filename))\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        body.append(file)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}
