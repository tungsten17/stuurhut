import Foundation

/// Gegevens van het hulpscript op de server (`server/homehub-hulp.sh`), gelezen via de Unraid-API.
struct ServerExtra: Decodable, Equatable, Sendable {
    static let path = "/var/log/homehub.json", topic = "homehub-opdracht"
    struct Folders: Decodable, Equatable, Sendable { let op: Double?; let lijst: [Folder]? }
    struct Folder: Decodable, Equatable, Identifiable, Sendable {
        let pad: String
        let bytes: Double
        var id: String { pad }
        var name: String { pad.split(separator: "/").last.map(String.init) ?? pad }
        /// 1 voor een gedeelde map, 2 voor een map daarin.
        var depth: Int { pad.split(separator: "/").count - 2 }
    }
    struct App: Decodable, Equatable, Sendable { let sjabloon, beeld: String?; let versies: [Version] }
    struct Version: Decodable, Equatable, Identifiable, Sendable {
        let digest, versie: String
        let sinds: Double
        var id: String { digest }
        var title: String { versie.isEmpty || versie == "latest" ? "Versie \(digest.suffix(64).prefix(8))" : "Versie \(versie)" }
    }
    struct Speed: Decodable, Equatable, Identifiable, Sendable { let op, down, up: Double; let ping: Double?; var id: Double { op }; var date: Date { Date(timeIntervalSince1970: op) } }
    struct Stuck: Decodable, Equatable, Identifiable, Sendable { let app: String; let id: Int; let titel, reden: String; let sinds: Double }
    struct Outage: Decodable, Equatable, Identifiable, Sendable { let van, tot: Double; var id: Double { van } }
    struct Copy: Decodable, Equatable, Sendable { let bezig, gelukt: Bool?; let gestart, klaar: Double? }
    struct Trouble: Decodable, Equatable, Identifiable, Sendable { let id, titel: String; let tekst, kort, url: String?; let mijn: Bool?; var link: URL? { url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } } }
    let op: Double
    let mappen: Folders?
    let apps: [String: App]?
    let snelheid: [Speed]?
    let vast: [Stuck]?
    let uitval: [Outage]?
    let backup: Copy?
    var storing: [Trouble]? = nil
    /// Nummer van de laatste reservekopie van de app die binnenkwam, en wanneer die naar Google Drive ging.
    var kopie: Double? = nil
    var kopieDrive: Double? = nil
    /// Waar de webapp voor jullie samen draait. De sleutel is alleen te lezen met je Unraid-sleutel.
    struct Shared: Decodable, Equatable, Sendable { let poort: Int; let sleutel: String; let titel: String? }
    var samen: Shared? = nil
    /// Het zelfherstel van apps staat uit.
    var herstelUit: Bool? = nil

    var date: Date { Date(timeIntervalSince1970: op) }
    static func parse(_ text: String) -> ServerExtra? { try? JSONDecoder().decode(ServerExtra.self, from: Data(text.utf8)) }

    /// De gedeelde mappen, of de mappen in één ervan, grootste eerst.
    func folders(in parent: String?) -> [Folder] {
        (mappen?.lijst ?? []).filter { f in parent.map { f.pad.hasPrefix($0 + "/") && f.depth == 2 } ?? (f.depth == 1) }.sorted { $0.bytes > $1.bytes }
    }
}

/// Zet een container terug naar een eerdere versie, met het formulier van Unraid zelf.
enum VersionPlan {
    static func isSafe(_ image: String) -> Bool { image.range(of: "^[a-z0-9][A-Za-z0-9._/:-]*(@sha256:[a-f0-9]{64})?$", options: .regularExpression) != nil }
    static func page(_ template: String) -> String? {
        guard template.range(of: "^/boot/config/plugins/dockerMan/templates-user/[^/]+\\.xml$", options: .regularExpression) != nil, !template.contains("..") else { return nil }
        return "/Docker/UpdateContainer?xmlTemplate=edit:" + (template.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? template)
    }
    /// Past alleen de versie aan; de rest van het formulier is al ingevuld door Unraid.
    static func script(_ image: String) -> String? {
        guard isSafe(image) else { return nil }
        return """
        (function(){
          var tries = 0;
          (function go(){
            var f = document.querySelector('#canvas form'), r = f && f.querySelector('[name=contRepository]');
            if (!r || !r.value || typeof prepareConfig !== 'function') { if (++tries < 40) return void setTimeout(go, 250); window.homehubResult = 'fout'; return; }
            r.value = \(GUIScript.literal(image));
            if (f.requestSubmit) f.requestSubmit(); else f.querySelector('[type=submit]').click();
          })();
        })(); true
        """
    }
}
extension Container {
    /// Staat vast op een oudere versie en krijgt daarom geen updates.
    var isPinned: Bool { image.contains("@sha256:") }
}

/// Schat wanneer de opslag vol is.
enum StorageForecast {
    /// `points` zijn percentages per dag. Geeft nil als er te weinig gegevens zijn of als het gebruik niet groeit.
    static func full(_ points: [StatPoint], now: Date = Date()) -> Date? {
        guard points.count >= 5, let first = points.map(\.date).min(), let last = points.map(\.date).max(), last.timeIntervalSince(first) > 4 * 86400 else { return nil }
        let xs = points.map { $0.date.timeIntervalSince(first) / 86400 }, ys = points.map(\.value), n = Double(points.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let spread = zip(xs, xs).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - mx) }
        let slope = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / max(spread, 0.0001)
        guard slope > 0.02 else { return nil }
        let level = my + slope * (now.timeIntervalSince(first) / 86400 - mx), days = (100 - level) / slope
        return days > 0 && days < 1500 ? now.addingTimeInterval(days * 86400) : nil
    }
    static func text(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "Voorlopig is er genoeg ruimte." }
        let days = Int(date.timeIntervalSince(now) / 86400)
        return days < 45 ? "In dit tempo is de opslag over ongeveer \(max(days, 1)) dagen vol." : days < 700 ? "In dit tempo is de opslag over ongeveer \(days / 30) maanden vol." : "In dit tempo is de opslag over ongeveer \(days / 365) jaar vol."
    }
}

/// Groepen in Docker.
enum AppGroup: String, CaseIterable, Sendable {
    case media = "Media", documents = "Documenten", home = "Huis en meldingen", system = "Server"
    static func of(_ c: Container) -> AppGroup {
        let n = (c.name + " " + c.image).lowercased()
        func has(_ words: String...) -> Bool { words.contains(where: n.contains) }
        if has("sonarr", "radarr", "prowlarr", "jellyfin", "plex", "seerr", "bazarr", "qbittorrent", "calibre", "bindery", "flaresolverr", "lidarr", "readarr", "sabnzbd", "amule", "gluetun", "tautulli", "immich") { return .media }
        if has("paperless", "labelprint", "stirling", "nextcloud", "redis", "gotenberg", "tika") { return .documents }
        if has("homeassistant", "home-assistant", "ntfy", "whatsapp", "wa-", "mqtt", "mosquitto", "zigbee", "node-red") { return .home }
        return .system
    }
}

/// De ondertitels die nog ontbreken, volgens Bazarr.
struct Bazarr: Sendable {
    let base: URL
    let key: String
    init(base: URL, key: String) { self.base = base; self.key = key }
    struct Missing: Identifiable, Equatable, Sendable { let id, title, detail: String; let isTV: Bool; let number: Int }
    private struct Page<T: Decodable>: Decodable { let data: [T] }
    private struct Language: Decodable { let name: String? }
    private struct Movie: Decodable { let title: String?; let radarrId: Int; let missing_subtitles: [Language]? }
    private struct Episode: Decodable { let seriesTitle, episode_number, episodeTitle: String?; let sonarrSeriesId, sonarrEpisodeId: Int; let missing_subtitles: [Language]? }
    private func call(_ path: String, _ query: [(String, String)] = [], method: String = "GET", timeout: TimeInterval = 30) async throws -> Data {
        try await HTTP.send("Bazarr", base, "/api" + path, query: query, method: method, headers: ["X-API-KEY": key], timeout: timeout)
    }
    func check() async throws { _ = try await call("/system/status") }
    func missing() async throws -> [Missing] {
        let films: Page<Movie> = try HTTP.decode("Bazarr", try await call("/movies/wanted", [("start", "0"), ("length", "100")]))
        let parts: Page<Episode> = try HTTP.decode("Bazarr", try await call("/episodes/wanted", [("start", "0"), ("length", "200")]))
        func words(_ l: [Language]?) -> String { (l ?? []).compactMap(\.name).map { ["Dutch": "Nederlands", "English": "Engels", "Spanish": "Spaans", "German": "Duits", "French": "Frans"][$0] ?? $0 }.joined(separator: ", ") }
        return films.data.map { Missing(id: "film-\($0.radarrId)", title: $0.title ?? "Film", detail: words($0.missing_subtitles), isTV: false, number: $0.radarrId) }
            + parts.data.map { Missing(id: "tv-\($0.sonarrEpisodeId)", title: $0.seriesTitle ?? "Serie", detail: [$0.episode_number, words($0.missing_subtitles)].compactMap { $0 }.joined(separator: " · "), isTV: true, number: $0.sonarrSeriesId) }
    }
    /// Zoekt opnieuw voor één film of serie. Dat kan een paar minuten duren.
    func search(_ m: Missing) async throws {
        _ = try await call(m.isTV ? "/series" : "/movies", [(m.isTV ? "seriesid" : "radarrid", String(m.number)), ("action", "search-missing")], method: "PATCH", timeout: 300)
    }
}

extension Jellyfin {
    private struct UserRow: Decodable { let Id: String }
    private struct Resume: Decodable { let Items: [ResumeItem] }
    struct ResumeItem: Decodable, Identifiable, Equatable, Sendable {
        struct Played: Decodable, Equatable, Sendable { let PlayedPercentage: Double? }
        let Id: String
        let Name, SeriesName, SeriesId: String?
        let IndexNumber, ParentIndexNumber: Int?
        let UserData: Played?
        var id: String { Id }
        var title: String { SeriesName ?? Name ?? "Onbekend" }
        var detail: String { SeriesName == nil ? "Film" : [Arr.code(ParentIndexNumber, IndexNumber), Name].compactMap { $0 }.joined(separator: " · ") }
        var fraction: Double { (UserData?.PlayedPercentage ?? 0) / 100 }
    }
    /// Waar iemand in huis gebleven was.
    func resume() async throws -> [ResumeItem] {
        let users: [UserRow] = try HTTP.decode("Jellyfin", try await call("/Users"))
        guard let user = users.first else { return [] }
        let reply: Resume = try HTTP.decode("Jellyfin", try await call("/UserItems/Resume", query: [("userId", user.Id), ("limit", "10"), ("mediaTypes", "Video")]))
        return reply.Items
    }
    func picture(_ item: ResumeItem) -> URL? { HTTP.url(base, "/Items/\(item.SeriesId ?? item.Id)/Images/Primary", [("fillWidth", "300"), ("quality", "85")]) }
    func page(_ item: ResumeItem) -> URL? { HTTP.url(base, "/web/#/details", [("id", item.Id)]) }
}

/// Een opdracht voor het hulpscript. Alleen vaste woorden, de rest negeert de server.
enum ServerOrder: String, Sendable { case backup, snelheid, mappen, versies
    case heal = "herstel-aan", noHeal = "herstel-uit"
    func send(_ ntfy: URL) async throws { _ = try await HTTP.send("De server", ntfy, "/" + ServerExtra.topic, method: "POST", body: Data(rawValue.utf8), type: "text/plain", timeout: 15) }
}
