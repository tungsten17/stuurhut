import Foundation

/// Luisterboeken uit Audiobookshelf.
struct AudioShelf: Sendable {
    let base: URL
    let key: String
    private let name = "Audiobookshelf"
    init(base: URL, key: String) { self.base = base; self.key = key }
    var headers: [String: String] { ["Authorization": "Bearer \(key)"] }

    struct Library: Decodable, Equatable, Identifiable, Sendable { let id, name: String; let mediaType: String? }
    struct Book: Equatable, Identifiable, Hashable, Sendable {
        let id, title, author: String
        let seconds: Double
        var series: String?
        /// Hoe ver je bent, van 0 tot 1.
        var progress: Double = 0
        var isFinished = false
        var length: String { AudioShelf.length(seconds) }
    }
    struct Chapter: Decodable, Equatable, Sendable { let start, end: Double; let title: String }
    struct Track: Decodable, Equatable, Sendable { let startOffset, duration: Double; let contentUrl: String; let mimeType: String? }
    struct Session: Decodable, Equatable, Sendable {
        let id: String
        let currentTime, duration: Double?
        let displayTitle, displayAuthor: String?
        let chapters: [Chapter]?
        let audioTracks: [Track]?
        /// In welk bestand een tijdstip valt.
        func track(at time: Double) -> Int { (audioTracks ?? []).lastIndex { $0.startOffset <= time + 0.01 } ?? 0 }
        func chapter(at time: Double) -> Int? { (chapters ?? []).lastIndex { $0.start <= time + 0.01 } }
    }

    private func call(_ path: String, query: [(String, String)] = [], body: [String: JSONValue]? = nil, timeout: TimeInterval = 20) async throws -> Data {
        try await HTTP.send(name, base, path, query: query, method: body == nil ? "GET" : "POST", headers: headers, body: body.map(HTTP.json), type: body == nil ? nil : "application/json", timeout: timeout)
    }
    /// Is er al een account gemaakt? Zonder account kan de app er niet in.
    static func isReady(_ base: URL) async -> Bool? {
        guard let data = try? await HTTP.send("Audiobookshelf", base, "/status"), let json = try? JSONDecoder().decode(JSONValue.self, from: data), case .bool(let b)? = json["isInit"] else { return nil }
        return b
    }
    func check() async throws { _ = try await call("/api/me") }
    func libraries() async throws -> [Library] {
        struct Reply: Decodable { let libraries: [Library] }
        let r: Reply = try HTTP.decode(name, try await call("/api/libraries")); return r.libraries.filter { $0.mediaType != "podcast" }
    }
    func books() async throws -> [Book] {
        let done = Self.progress(try await call("/api/me"))
        var all: [Book] = []
        for l in try await libraries() { all += Self.books(try await call("/api/libraries/\(l.id)/items", query: [("sort", "media.metadata.title"), ("limit", "0"), ("minified", "1")], timeout: 40), done) }
        return all
    }
    static func books(_ data: Data, _ done: [String: (Double, Bool)] = [:]) -> [Book] {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data), case .array(let rows)? = json["results"] else { return [] }
        return rows.compactMap { r in
            guard let id = r["id"]?.text, let m = r["media"], let meta = m["metadata"], let title = meta["title"]?.text else { return nil }
            var author = meta["authorName"]?.text ?? ""
            if author.isEmpty, case .array(let l)? = meta["authors"] { author = l.compactMap { $0["name"]?.text }.joined(separator: ", ") }
            let p = done[id]
            return Book(id: id, title: title, author: author, seconds: m["duration"]?.double ?? 0, series: meta["seriesName"]?.text.flatMap { $0.isEmpty ? nil : $0 }, progress: p?.0 ?? 0, isFinished: p?.1 ?? false)
        }
    }
    static func progress(_ data: Data) -> [String: (Double, Bool)] {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data), case .array(let rows)? = json["mediaProgress"] else { return [:] }
        return Dictionary(rows.compactMap { r in r["libraryItemId"]?.text.map { ($0, (r["progress"]?.double ?? 0, r["isFinished"] == .bool(true))) } }) { a, _ in a }
    }
    func cover(_ id: String) -> URL? { HTTP.url(base, "/api/items/\(id)/cover", [("width", "400")]) }
    func play(_ id: String) async throws -> Session {
        try HTTP.decode(name, try await call("/api/items/\(id)/play", body: ["deviceInfo": .object(["clientName": .string("HomeHub"), "deviceId": .string("homehub")]), "supportedMimeTypes": .array(["audio/mpeg", "audio/mp4", "audio/aac", "audio/flac", "audio/x-m4a"].map { .string($0) }), "mediaPlayer": .string("AVPlayer"), "forceDirectPlay": .bool(true)], timeout: 40))
    }
    func sync(_ session: String, at time: Double, listened: Double, of duration: Double, close: Bool = false) async throws {
        _ = try await call("/api/session/\(session)/\(close ? "close" : "sync")", body: ["currentTime": .number(time), "timeListened": .number(listened), "duration": .number(duration)])
    }
    static func length(_ s: Double) -> String { let m = Int(s / 60); return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) uur" : "\(m / 60) uur \(m % 60) min" }
    static func clock(_ s: Double) -> String { let n = max(Int(s), 0); return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60) }
}
