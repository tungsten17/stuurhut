import Foundation

// MARK: Sonarr en Radarr

/// Een aflevering of film op de agenda.
struct Release: Identifiable, Equatable, Sendable {
    let id, title, detail: String
    let date: Date
    let isDownloaded: Bool
    let isTV: Bool
}

/// Een download die bij Sonarr of Radarr hoort.
struct QueueItem: Decodable, Identifiable, Equatable, Sendable {
    struct Message: Decodable, Equatable, Sendable { let title: String?; let messages: [String]? }
    struct Parent: Decodable, Equatable, Sendable { let title: String? }
    struct Episode: Decodable, Equatable, Sendable { let title: String?; let seasonNumber, episodeNumber: Int? }
    let id: Int
    let title, status, trackedDownloadStatus, errorMessage: String?
    let statusMessages: [Message]?
    let series, movie: Parent?
    let episode: Episode?

    var hasProblem: Bool { ["warning", "error"].contains(trackedDownloadStatus ?? "") || ["warning", "failed"].contains(status ?? "") }
    var name: String {
        if let movie = movie?.title { return movie }
        guard let series = series?.title else { return title ?? "Onbekend" }
        guard let code = episode.flatMap({ Arr.code($0.seasonNumber, $0.episodeNumber) }) else { return series }
        return "\(series) \(code)"
    }
    var reason: String {
        if let text = errorMessage, !text.isEmpty { return text }
        let all = (statusMessages ?? []).flatMap { $0.messages?.isEmpty == false ? $0.messages! : [$0.title ?? ""] }.filter { !$0.isEmpty }
        return all.first ?? "De download loopt niet goed."
    }
}
struct HealthNote: Decodable, Equatable, Sendable { let type, message: String? }

struct Arr: Sendable {
    let service: Service
    let base: URL
    let key: String
    init(_ service: Service, base: URL, key: String) { self.service = service; self.base = base; self.key = key }

    private struct Paged<T: Decodable>: Decodable { let records: [T] }
    private struct EpisodeRow: Decodable {
        struct Series: Decodable { let title: String? }
        let id: Int
        let title, airDateUtc: String?
        let seasonNumber, episodeNumber: Int?
        let hasFile: Bool?
        let series: Series?
    }
    private struct MovieRow: Decodable {
        let id: Int
        let title, inCinemas, digitalRelease, physicalRelease: String?
        let hasFile: Bool?
    }

    static func code(_ season: Int?, _ episode: Int?) -> String? {
        guard let season, let episode else { return nil }
        return String(format: "S%02dE%02d", season, episode)
    }

    private func call(_ path: String, query: [(String, String)] = [], method: String = "GET") async throws -> Data {
        try await HTTP.send(service.title, base, "/api/v3" + path, query: query, method: method, headers: ["X-Api-Key": key], timeout: 30)
    }
    func check() async throws { _ = try await call("/system/status") }

    func calendar(from start: Date, to end: Date) async throws -> [Release] {
        let iso = ISO8601DateFormatter()
        let query = [("start", iso.string(from: start)), ("end", iso.string(from: end)), ("includeSeries", "true")]
        let data = try await call("/calendar", query: query)
        if service == .sonarr {
            let rows: [EpisodeRow] = try HTTP.decode(service.title, data)
            return rows.compactMap { row in
                guard let date = row.airDateUtc.flatMap(Format.date) else { return nil }
                let detail = [Self.code(row.seasonNumber, row.episodeNumber), row.title].compactMap { $0 }.joined(separator: " · ")
                return Release(id: "tv-\(row.id)", title: row.series?.title ?? "Onbekend", detail: detail, date: date, isDownloaded: row.hasFile ?? false, isTV: true)
            }
        }
        let rows: [MovieRow] = try HTTP.decode(service.title, data)
        return rows.compactMap { row in
            let dates = [("Online", row.digitalRelease), ("Op schijf", row.physicalRelease), ("In de bioscoop", row.inCinemas)]
            let hit = dates.compactMap { label, text in text.flatMap(Format.date).map { (label, $0) } }.first { $0.1 >= start && $0.1 <= end }
            guard let hit else { return nil }
            return Release(id: "film-\(row.id)", title: row.title ?? "Onbekend", detail: hit.0, date: hit.1, isDownloaded: row.hasFile ?? false, isTV: false)
        }
    }

    func problems() async throws -> [QueueItem] {
        let query = [("pageSize", "200"), ("includeSeries", "true"), ("includeEpisode", "true"), ("includeMovie", "true")]
        let page: Paged<QueueItem> = try HTTP.decode(service.title, try await call("/queue", query: query))
        return page.records.filter(\.hasProblem)
    }
    /// Verwijdert de download, blokkeert deze versie en laat de app zelf een andere zoeken.
    func replace(_ id: Int) async throws {
        _ = try await call("/queue/\(id)", query: [("removeFromClient", "true"), ("blocklist", "true"), ("skipRedownload", "false")], method: "DELETE")
    }
    private struct StoredRow: Decodable {
        struct Stats: Decodable { let sizeOnDisk: Double? }
        let id: Int
        let title, added: String?
        let sizeOnDisk: Double?
        let statistics: Stats?
        let tmdbId, tvdbId: Int?
    }
    /// Alles wat ruimte inneemt, grootste eerst, met de laatste keer dat iemand het keek.
    func stored(_ history: WatchHistory) async throws -> [StoredMedia] {
        let isTV = service == .sonarr
        let rows: [StoredRow] = try HTTP.decode(service.title, try await call(isTV ? "/series" : "/movie"))
        return rows.compactMap { row in
            let size = row.sizeOnDisk ?? row.statistics?.sizeOnDisk ?? 0
            guard size > 0 else { return nil }
            let watched = isTV ? row.tvdbId.flatMap { history.series[String($0)] } : row.tmdbId.flatMap { history.films[String($0)] }
            return StoredMedia(number: row.id, title: row.title ?? "Onbekend", isTV: isTV, size: size, added: row.added.flatMap(Format.date), watched: watched)
        }
        .sorted { $0.size > $1.size }
    }
    private struct SeenRow: Decodable { let added: String?; let tags: [Int]?; let hasFile: Bool? }
    private struct TagRow: Decodable { let id: Int; let label: String? }
    /// Films die zijn opgeruimd nadat ze bekeken waren. Jellyfin kent die niet meer.
    func seen(from: Date, to: Date) async throws -> Int {
        let tags: [TagRow] = try HTTP.decode(service.title, try await call("/tag"))
        guard let tag = tags.first(where: { $0.label == "bekeken" })?.id else { return 0 }
        let rows: [SeenRow] = try HTTP.decode(service.title, try await call("/movie"))
        return rows.filter { r in r.hasFile != true && (r.tags ?? []).contains(tag) && (r.added.flatMap(Format.date).map { $0 >= from && $0 < to } ?? false) }.count
    }
    func deleteStored(_ id: Int) async throws {
        _ = try await call(service == .sonarr ? "/series/\(id)" : "/movie/\(id)", query: [("deleteFiles", "true")], method: "DELETE")
    }
    func health() async throws -> [HealthNote] {
        let notes: [HealthNote] = try HTTP.decode(service.title, try await call("/health"))
        return notes.filter { $0.type != "ok" }
    }
}

// MARK: Prowlarr

struct Indexer: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let name: String?
    let enable: Bool
    let `protocol`: String?
}
struct Prowlarr: Sendable {
    let base: URL
    let key: String
    init(base: URL, key: String) { self.base = base; self.key = key }
    private struct Status: Decodable { let indexerId: Int?; let disabledTill: String? }
    private struct TestResult: Decodable { let id: Int; let isValid: Bool? }

    private func call(_ path: String, method: String = "GET", timeout: TimeInterval = 30, accept: Set<Int> = []) async throws -> Data {
        try await HTTP.send("Prowlarr", base, "/api/v1" + path, method: method, headers: ["X-Api-Key": key], timeout: timeout, accept: accept)
    }
    func check() async throws { _ = try await call("/system/status") }
    func indexers() async throws -> [Indexer] {
        let list: [Indexer] = try HTTP.decode("Prowlarr", try await call("/indexer"))
        return list.sorted { ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending }
    }
    /// Zoekbronnen die Prowlarr tijdelijk overslaat na fouten.
    func paused(now: Date = Date()) async throws -> Set<Int> {
        let list: [Status] = try HTTP.decode("Prowlarr", try await call("/indexerstatus"))
        return Set(list.filter { ($0.disabledTill.flatMap(Format.date) ?? .distantPast) > now }.compactMap(\.indexerId))
    }
    /// Geeft de zoekbronnen terug die niet werken. Prowlarr antwoordt dan met foutcode 400, maar wel met de lijst.
    func testAll() async throws -> Set<Int> {
        let list: [TestResult] = try HTTP.decode("Prowlarr", try await call("/indexer/testall", method: "POST", timeout: 120, accept: [400]))
        return Set(list.filter { $0.isValid == false }.map(\.id))
    }
    func health() async throws -> [HealthNote] {
        let notes: [HealthNote] = try HTTP.decode("Prowlarr", try await call("/health"))
        return notes.filter { $0.type != "ok" }
    }
}

// MARK: Jellyfin

struct JellyfinItem: Decodable, Identifiable, Equatable, Hashable, Sendable {
    let Id: String
    let Name, SeriesName, SeriesId, `Type`: String?
    let ProductionYear, IndexNumber, ParentIndexNumber: Int?
    let RunTimeTicks: Double?
    var id: String { Id }
    var title: String { SeriesName ?? Name ?? "Onbekend" }
    var subtitle: String {
        if SeriesName != nil { return [Arr.code(ParentIndexNumber, IndexNumber), Name].compactMap { $0 }.joined(separator: " · ") }
        return ProductionYear.map(String.init) ?? ""
    }
}
struct JellyfinSession: Decodable, Identifiable, Equatable, Sendable {
    struct State: Decodable, Equatable, Sendable { let PositionTicks: Double?; let IsPaused: Bool?; let PlayMethod: String? }
    let Id: String
    let UserName, Client, DeviceName: String?
    let NowPlayingItem: JellyfinItem?
    let PlayState: State?
    let SupportsMediaControl: Bool?
    var id: String { Id }
    var progress: Double? {
        guard let total = NowPlayingItem?.RunTimeTicks, total > 0, let now = PlayState?.PositionTicks else { return nil }
        return min(max(now / total, 0), 1)
    }
}
struct Jellyfin: Sendable {
    let base: URL
    let key: String
    init(base: URL, key: String) { self.base = base; self.key = key }
    private struct User: Decodable { let Id: String }

    func call(_ path: String, query: [(String, String)] = [], method: String = "GET") async throws -> Data {
        try await HTTP.send("Jellyfin", base, path, query: query, method: method, headers: ["Authorization": "MediaBrowser Token=\"\(key)\""], timeout: 30)
    }
    func check() async throws { _ = try await call("/System/Info") }
    func playing() async throws -> [JellyfinSession] {
        let list: [JellyfinSession] = try HTTP.decode("Jellyfin", try await call("/Sessions", query: [("activeWithinSeconds", "960")]))
        return list.filter { $0.NowPlayingItem != nil }
    }
    func latest() async throws -> [JellyfinItem] {
        // Een API-sleutel hoort niet bij een gebruiker, dus kiezen we de eerste.
        let users: [User] = try HTTP.decode("Jellyfin", try await call("/Users"))
        guard let user = users.first else { return [] }
        return try HTTP.decode("Jellyfin", try await call("/Items/Latest", query: [("userId", user.Id), ("limit", "24")]))
    }
    private struct Played: Decodable {
        struct Row: Decodable { struct Data: Decodable { let LastPlayedDate: String? }; let Id: String; let SeriesId: String?; let ProviderIds: [String: String?]?; let UserData: Data? }
        let Items: [Row]
    }
    /// Wanneer iemand in huis een film of serie voor het laatst keek. Telt alle gebruikers mee.
    func history() async throws -> WatchHistory {
        let users: [User] = try HTTP.decode("Jellyfin", try await call("/Users"))
        var result = WatchHistory()
        func rows(_ user: String, _ type: String, played: Bool) async throws -> [Played.Row] {
            var query = [("userId", user), ("recursive", "true"), ("includeItemTypes", type), ("fields", "ProviderIds"), ("enableImages", "false")]
            if played { query.append(("isPlayed", "true")) }
            let reply: Played = try HTTP.decode("Jellyfin", try await call("/Items", query: query))
            return reply.Items
        }
        func note(_ date: Date?, _ key: String?, _ list: inout [String: Date]) {
            if let date, let key, !key.isEmpty { list[key] = max(list[key] ?? .distantPast, date) }
        }
        for user in users {
            for film in try await rows(user.Id, "Movie", played: true) { note(film.UserData?.LastPlayedDate.flatMap(Format.date), film.ProviderIds?["Tmdb"] ?? nil, &result.films) }
            let series = Dictionary(try await rows(user.Id, "Series", played: false).map { ($0.Id, $0.ProviderIds?["Tvdb"] ?? nil) }, uniquingKeysWith: { a, _ in a })
            for part in try await rows(user.Id, "Episode", played: true) { note(part.UserData?.LastPlayedDate.flatMap(Format.date), part.SeriesId.flatMap { series[$0] ?? nil }, &result.series) }
        }
        return result
    }
    func control(_ session: String, _ command: String) async throws { _ = try await call("/Sessions/\(session)/Playing/\(command)", method: "POST") }
    func scan() async throws { _ = try await call("/Library/Refresh", method: "POST") }
    func poster(_ item: JellyfinItem) -> URL? { HTTP.url(base, "/Items/\(item.SeriesId ?? item.Id)/Images/Primary", [("fillWidth", "300"), ("quality", "85")]) }
    func page(_ item: JellyfinItem) -> URL? { HTTP.url(base, "/web/#/details", [("id", item.Id)]) }
}

// MARK: Scrutiny

struct DriveHealth: Identifiable, Equatable, Sendable {
    let id, name, model: String
    let capacity: Double
    let status: Int
    let temperature, hours: Int?
    let checked: Date?
    var isHealthy: Bool { status == 0 }
    /// Uren dat de schijf heeft gedraaid, leesbaar gemaakt.
    var age: String? {
        guard let hours else { return nil }
        if hours < 24 * 60 { return "\(hours / 24) dagen gebruikt" }
        let months = hours / 730
        if months < 24 { return "\(months) maanden gebruikt" }
        return String(format: "%.1f jaar gebruikt", Double(hours) / 8766).replacingOccurrences(of: ".", with: ",")
    }
}
struct Scrutiny: Sendable {
    let base: URL
    init(base: URL) { self.base = base }
    private struct Reply: Decodable {
        struct Body: Decodable { let summary: [String: Entry] }
        struct Entry: Decodable { let device: Device; let smart: Smart? }
        struct Device: Decodable { let device_name, model_name: String?; let capacity: Double?; let device_status: Int?; let archived: Bool? }
        struct Smart: Decodable { let temp, power_on_hours: Int?; let collector_date: String? }
        let data: Body
    }
    func drives() async throws -> [DriveHealth] { try Self.parse(try await HTTP.send("Scrutiny", base, "/api/summary")) }
    static func parse(_ data: Data) throws -> [DriveHealth] {
        let reply: Reply = try HTTP.decode("Scrutiny", data)
        return reply.data.summary.filter { $0.value.device.archived != true }.map { id, e in
            DriveHealth(id: id, name: e.device.device_name ?? "Schijf", model: e.device.model_name ?? "", capacity: e.device.capacity ?? 0,
                        status: e.device.device_status ?? 0, temperature: e.smart?.temp.flatMap { $0 > 0 ? $0 : nil }, hours: e.smart?.power_on_hours,
                        checked: e.smart?.collector_date.flatMap(Format.date))
        }
        .sorted { $0.name < $1.name }
    }
}

// MARK: Labelprinter

struct LabelPrinter: Sendable {
    let base: URL
    init(base: URL) { self.base = base }
    private struct Reply: Decodable { let labels: Int? }
    private let name = "Labelprinter"

    /// Eén label als afbeelding, plus het totale aantal labels in deze pdf.
    func preview(_ pdf: Data, label: Int) async throws -> (image: Data, count: Int) {
        let (data, response) = try await HTTP.exchange(name, base, "/preview", query: [("label", String(label))], method: "POST", body: pdf, type: "application/pdf", timeout: 60)
        return (data, response.value(forHTTPHeaderField: "X-Labels").flatMap(Int.init) ?? 1)
    }
    func print(_ pdf: Data) async throws -> Int {
        let reply: Reply = try HTTP.decode(name, try await HTTP.send(name, base, "/print", method: "POST", body: pdf, type: "application/pdf", timeout: 180))
        return reply.labels ?? 1
    }
}
