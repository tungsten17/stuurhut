import Foundation

// MARK: Afstandsbediening en muziek

extension HomePick {
    static func appleTV(_ states: [HAState]) -> HAState? { states.first { $0.domain == "media_player" && $0.entity_id.contains("apple_tv") } }
    static func appleRemote(_ states: [HAState]) -> HAState? { states.first { $0.domain == "remote" && $0.entity_id.contains("apple_tv") } }
    static func tvRemote(_ states: [HAState]) -> HAState? { states.first { $0.domain == "remote" && !$0.entity_id.contains("apple_tv") && ($0.entity_id.contains("tv") || $0.entity_id.contains("samsung")) } }
    /// De tv zelf, dus niet de Apple TV en niet dezelfde tv die nog eens via AirPlay of Cast verschijnt.
    static func television(_ states: [HAState]) -> HAState? {
        let all = states.filter { $0.domain == "media_player" && $0.entity_id.contains("tv") && !$0.entity_id.contains("apple_tv") }
        return all.first { sources($0).contains { $0.uppercased().hasPrefix("HDMI") } } ?? all.first
    }
    static func soundbar(_ states: [HAState]) -> HAState? { states.filter { $0.domain == "media_player" && ["bar", "soundbar", "sonos_arc", "sonos_beam"].contains(where: $0.entity_id.contains) }.min { $0.entity_id.count < $1.entity_id.count } }
    static func spotify(_ states: [HAState]) -> HAState? { states.first { $0.domain == "media_player" && $0.entity_id.contains("spotify") } }
    static func sources(_ s: HAState?) -> [String] { if case .array(let l)? = s?.attributes["source_list"] { return l.compactMap(\.text) } else { return [] } }
    /// De bekende kijkapps vooraan, in een vaste volgorde.
    static func watchApps(_ s: HAState?) -> [String] {
        let all = sources(s), first = ["Netflix", "NLZIET", "NPO Start", "NPO", "Videoland", "Prime Video", "Disney+", "HBO Max", "YouTube", "CANAL+", "Jellyfin", "Infuse", "Spotify"]
        return first.filter(all.contains)
    }
    static func does(_ s: HAState?, _ feature: Int) -> Bool { Int(s?.number("supported_features") ?? 0) & feature != 0 }
}

// MARK: Sferen van Hue

struct Shade: Equatable, Hashable, Sendable {
    let red, green, blue: Double
    static func xy(_ x: Double, _ y: Double) -> Shade {
        let y = max(y, 0.0001), X = x / y, Z = (1 - x - y) / y
        return norm(X * 1.656492 - 0.354851 - Z * 0.255038, -X * 0.707196 + 1.655397 + Z * 0.036152, X * 0.051713 - 0.121364 + Z * 1.011530)
    }
    static func warmth(_ mirek: Double) -> Shade {
        let t = 1_000_000 / max(mirek, 1) / 100
        func c(_ v: Double) -> Double { min(max(v, 0), 255) / 255 }
        let r = t <= 66 ? 1 : c(329.698727446 * pow(t - 60, -0.1332047592)), g = t <= 66 ? c(99.4708025861 * Foundation.log(t) - 161.1195681661) : c(288.1221695283 * pow(t - 60, -0.0755148492))
        let b = t >= 66 ? 1 : t <= 19 ? 0 : c(138.5177312231 * Foundation.log(t - 10) - 305.0447927307)
        return Shade(red: r, green: g, blue: b)
    }
    private static func norm(_ r: Double, _ g: Double, _ b: Double) -> Shade {
        let r = max(r, 0), g = max(g, 0), b = max(b, 0), top = max(r, g, b, 0.0001)
        func curve(_ v: Double) -> Double { let v = v / top; return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        return Shade(red: curve(r), green: curve(g), blue: curve(b))
    }
}
/// De kleuren van elke sfeer, uit de gegevens van de Hue-brug.
enum HueScenes {
    static func key(_ group: String, _ name: String) -> String { "\(group)|\(name)".lowercased() }
    static func parse(_ reply: JSONValue) -> [String: [Shade]] {
        guard case .array(let all)? = reply["data"]?["data"]?["full_state"] ?? reply["data"]?["full_state"] else { return [:] }
        func plain(_ id: String?) -> String? { id.map { $0.hasPrefix("redacted-") ? String($0.dropFirst(9)) : $0 } }
        func num(_ v: JSONValue?) -> Double? { if case .number(let n)? = v { return n } else { return nil } }
        var groups: [String: String] = [:]
        for item in all where ["room", "zone"].contains(item["type"]?.text ?? "") { if let id = plain(item["id"]?.text), let name = item["metadata"]?["name"]?.text { groups[id] = name } }
        var result: [String: [Shade]] = [:]
        for item in all where item["type"]?.text == "scene" {
            guard let name = item["metadata"]?["name"]?.text, let group = plain(item["group"]?["rid"]?.text).flatMap({ groups[$0] }) else { continue }
            func shade(_ v: JSONValue) -> Shade? {
                if let x = num(v["color"]?["xy"]?["x"]), let y = num(v["color"]?["xy"]?["y"]) { return .xy(x, y) }
                return num(v["color_temperature"]?["mirek"]).map(Shade.warmth)
            }
            var found: [Shade] = []
            if case .array(let l)? = item["palette"]?["color"] { found = l.compactMap(shade) }
            if case .array(let l)? = item["actions"] {
                let real = l.compactMap { a -> Shade? in if case .bool(false)? = a["action"]?["on"]?["on"] { return nil }; return a["action"].flatMap(shade) }
                if found.count < 2 && !real.isEmpty { found = real }
            }
            if found.isEmpty, case .array(let l)? = item["palette"]?["color_temperature"] { found = l.compactMap(shade) }
            var unique: [Shade] = []
            for s in found where !unique.contains(s) { unique.append(s) }
            if !unique.isEmpty { result[key(group, name)] = Array(unique.prefix(5)) }
        }
        return result
    }
    struct Group: Identifiable, Equatable, Sendable { let name: String; let isRoom: Bool; let scenes: [HAState]; var id: String { name } }
    /// Kamers eerst, daarna de zones.
    static func groups(_ states: [HAState]) -> [Group] {
        let all = states.filter { $0.domain == "scene" && $0.attributes["group_name"]?.text != nil && $0.isAvailable }
        return Dictionary(grouping: all) { $0.attributes["group_name"]?.text ?? "" }.map { name, list in
            Group(name: name, isRoom: list.first?.attributes["group_type"]?.text == "room", scenes: list.sorted { ($0.attributes["name"]?.text ?? $0.name).localizedCaseInsensitiveCompare($1.attributes["name"]?.text ?? $1.name) == .orderedAscending })
        }
        .sorted { ($0.isRoom ? 0 : 1, -$0.scenes.count, $0.name) < ($1.isRoom ? 0 : 1, -$1.scenes.count, $1.name) }
    }
}
extension HomeAssistant {
    func hueColors() async throws -> [String: [Shade]] {
        guard let hue = try await entries().first(where: { $0.domain == "hue" }) else { return [:] }
        return HueScenes.parse(try HTTP.decode(name, try await call("/diagnostics/config_entry/\(HTTP.encode(hue.entry_id))", timeout: 30)))
    }
}

// MARK: Wat zullen we kijken?

extension Jellyfin {
    struct Pick: Decodable, Identifiable, Equatable, Hashable, Sendable {
        let Id: String
        let Name, `Type`, Overview: String?
        let Genres: [String]?
        let ProductionYear: Int?
        let RunTimeTicks, CommunityRating: Double?
        var id: String { Id }
        var title: String { Name ?? "Onbekend" }
        var isSeries: Bool { `Type` == "Series" }
        var minutes: Int? { RunTimeTicks.map { Int($0 / 600_000_000) }.flatMap { $0 > 0 ? $0 : nil } }
        var detail: String { [isSeries ? "Serie" : "Film", ProductionYear.map(String.init), isSeries ? nil : minutes.map { "\($0) minuten" }, CommunityRating.map { "★ " + String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") }].compactMap { $0 }.joined(separator: " · ") }
    }
    private struct PickPage: Decodable { let Items: [Pick] }
    private struct Person: Decodable { let Id: String }
    /// Wat in huis staat en nog niemand heeft gezien.
    func unseen() async throws -> [Pick] {
        let users: [Person] = try HTTP.decode("Jellyfin", try await call("/Users"))
        guard let user = users.first else { return [] }
        let page: PickPage = try HTTP.decode("Jellyfin", try await call("/Items", query: [("userId", user.Id), ("recursive", "true"), ("includeItemTypes", "Movie,Series"), ("isPlayed", "false"), ("fields", "Genres,Overview"), ("enableImages", "false")]))
        return page.Items
    }
    func picture(_ item: Pick) -> URL? { HTTP.url(base, "/Items/\(item.Id)/Images/Primary", [("fillWidth", "400"), ("quality", "85")]) }
    func page(_ item: Pick) -> URL? { HTTP.url(base, "/web/#/details", [("id", item.Id)]) }
}
enum Mood: String, CaseIterable, Sendable {
    case any = "Maakt niet uit", laugh = "Lachen", thrill = "Spanning", touch = "Meeleven", escape = "Andere wereld", family = "Met iedereen", real = "Waargebeurd"
    /// Genres in het Engels en Nederlands, want Jellyfin gebruikt beide.
    var genres: [String] {
        switch self {
        case .any: return []
        case .laugh: return ["comedy", "komedie"]
        case .thrill: return ["thriller", "crime", "misdaad", "horror", "mystery", "mysterie", "action", "actie"]
        case .touch: return ["drama", "romance", "romantiek", "romantisch"]
        case .escape: return ["science fiction", "sci-fi", "sciencefiction", "fantasy", "fantasie", "adventure", "avontuur"]
        case .family: return ["family", "familie", "animation", "animatie", "kids", "kinderen"]
        case .real: return ["documentary", "documentaire", "history", "geschiedenis", "war", "oorlog"]
        }
    }
    /// De genrenummers van TMDB, voor suggesties buiten je eigen verzameling.
    var numbers: [Int] {
        switch self { case .any: return []; case .laugh: return [35]; case .thrill: return [53, 80]; case .touch: return [18, 10749]; case .escape: return [878, 14]; case .family: return [10751]; case .real: return [99, 36] }
    }
    func fits(_ item: Jellyfin.Pick) -> Bool { self == .any || (item.Genres ?? []).contains { g in genres.contains { g.lowercased().contains($0) } } }
}
enum WatchPick {
    /// Kiest er drie. Hogere cijfers maken iets meer kans, maar het blijft een verrassing.
    static func choose(_ all: [Jellyfin.Pick], mood: Mood, short: Bool, kind: String, random: () -> Double = { Double.random(in: 0..<1) }) -> [Jellyfin.Pick] {
        let fit = all.filter { mood.fits($0) && (!short || ($0.minutes ?? 999) <= 105) && (kind == "Alles" || (kind == "Series") == $0.isSeries) }
        return Array(fit.map { ($0, random() + ($0.CommunityRating ?? 6) / 12) }.sorted { $0.1 > $1.1 }.map(\.0).prefix(3))
    }
}

// MARK: Verzamelingen

struct FilmSet: Identifiable, Equatable, Hashable, Sendable {
    enum Source: Equatable, Hashable, Sendable { case path(String, [String: String]), collection(Int) }
    let title, icon: String
    let source: Source
    var id: String { title }
    static let all: [FilmSet] = [
        FilmSet(title: "Kerst", icon: "snowflake", source: .path("/discover/movies", ["keywords": "207317"])),
        FilmSet(title: "Nederlands", icon: "flag", source: .path("/discover/movies/language/nl", [:])),
        FilmSet(title: "Pixar", icon: "lamp.desk", source: .path("/discover/movies/studio/3", [:])),
        FilmSet(title: "Disney", icon: "sparkles", source: .path("/discover/movies/studio/2", [:])),
        FilmSet(title: "Studio Ghibli", icon: "leaf", source: .path("/discover/movies/studio/10342", [:])),
        FilmSet(title: "Marvel", icon: "bolt.shield", source: .path("/discover/movies/studio/420", [:])),
        FilmSet(title: "Harry Potter", icon: "wand.and.stars", source: .collection(1241)),
        FilmSet(title: "The Lord of the Rings", icon: "circle.circle", source: .collection(119)),
        FilmSet(title: "Star Wars", icon: "star", source: .collection(10)),
        FilmSet(title: "James Bond", icon: "scope", source: .collection(645)),
        FilmSet(title: "Familie", icon: "figure.2.and.child.holdinghands", source: .path("/discover/movies/genre/10751", [:])),
        FilmSet(title: "Documentaires", icon: "globe.europe.africa", source: .path("/discover/movies/genre/99", [:])),
        FilmSet(title: "Thrillers", icon: "eye", source: .path("/discover/movies/genre/53", [:])),
    ]
}

// MARK: Je jaar

struct YearReview: Equatable, Sendable {
    struct Line: Identifiable, Equatable, Sendable { let icon, title, detail: String; var id: String { title } }
    static func year(_ now: Date = Date(), calendar: Calendar = .current) -> Int { calendar.component(.year, from: now) }
    /// In januari is het nieuwe jaar nog leeg. Dan laat de app eerst het vorige jaar zien.
    static func first(_ now: Date = Date(), calendar: Calendar = .current) -> Int { calendar.component(.month, from: now) == 1 ? year(now, calendar: calendar) - 1 : year(now, calendar: calendar) }
    static func top<T: Hashable>(_ values: [T]) -> (T, Int)? { Dictionary(grouping: values) { $0 }.map { ($0.key, $0.value.count) }.max { $0.1 < $1.1 } }
    static func parcels(_ archive: [PastParcel], _ year: Int, calendar: Calendar = .current) -> [Line] {
        let mine = archive.filter { calendar.component(.year, from: $0.date) == year }
        guard !mine.isEmpty else { return [] }
        let shop = top(mine.map(\.title).filter { $0 != "Pakket" }), carrier = top(mine.map(\.carrier))
        var parts: [String] = []
        if let shop, shop.1 > 1 { parts.append("Vaakst van \(shop.0) (\(shop.1) keer)") }
        if let carrier { parts.append("meestal met \(carrier.0)") }
        return [Line(icon: "shippingbox", title: mine.count == 1 ? "1 pakket" : "\(mine.count) pakketten", detail: parts.joined(separator: ", ").capitalizedFirst)]
    }
    static func work(_ days: [WorkDay]) -> [Line] {
        guard !days.isEmpty else { return [] }
        let home = days.filter(\.isHome).count
        let kinds = Shift.allCases.map { k in (k, days.filter { $0.shift == k }.count) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        return [Line(icon: "briefcase", title: "\(days.count) werkdagen", detail: "\(home) thuis, \(days.count - home) op kantoor. " + kinds.map { "\($0.0.rawValue) \($0.1)" }.joined(separator: ", "))]
    }
}

// MARK: Reservekopie op de server

/// Stuurt de versleutelde kopie in stukjes naar de server. Het hulpscript plakt ze aan elkaar.
enum ServerCopy {
    static let topic = "homehub-kopie", path = "/var/log/homehub-kopie.json"
    static func parts(_ data: Data, id: Int, size: Int = 3400) -> [String]? {
        let text = data.base64EncodedString()
        let count = (text.count + size - 1) / size
        guard (1...45).contains(count) else { return nil }
        let bytes = Array(text.utf8)
        return (0..<count).map { i in "\(id) \(i + 1) \(count) " + String(decoding: bytes[(i * size)..<min((i + 1) * size, bytes.count)], as: UTF8.self) }
    }
    static func send(_ data: Data, id: Int, to ntfy: URL) async throws {
        guard let parts = parts(data, id: id) else { throw APIError.server("De reservekopie is te groot geworden.") }
        for part in parts { _ = try await HTTP.send("De server", ntfy, "/\(topic)", method: "POST", body: Data(part.utf8), type: "text/plain", timeout: 20) }
    }
}
