import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct HAState: Decodable, Identifiable, Equatable, Sendable {
    let entity_id, state: String
    let attributes: [String: JSONValue]
    var last_changed: String? = nil
    var id: String { entity_id }
    var domain: String { String(entity_id.prefix { $0 != "." }) }
    var name: String { attributes["friendly_name"]?.text?.trimmingCharacters(in: .whitespaces) ?? entity_id }
    var isOn: Bool { state == "on" }
    var isAvailable: Bool { state != "unavailable" }
    /// Een update is bezig als dit `true` is, of een percentage.
    var isInstalling: Bool {
        if case .bool(let b)? = attributes["in_progress"] { return b }
        if case .number? = attributes["in_progress"] { return true }
        return false
    }
    var canInstall: Bool {
        if case .number(let n)? = attributes["supported_features"] { return Int(n) & 1 == 1 }
        return false
    }
}
struct HAConfig: Decodable, Sendable { let version: String; let location_name: String?; let state: String? }
struct HAConfigCheck: Decodable, Sendable { let result: String; let errors: String? }
struct HAEntry: Decodable, Identifiable, Sendable {
    let entry_id, domain, title, state: String
    let reason, disabled_by: String?
    var id: String { entry_id }
    var hasProblem: Bool { ["setup_error", "setup_retry", "migration_error", "failed_unload"].contains(state) }
    var stateLabel: String {
        if disabled_by != nil { return "Uitgeschakeld" }
        switch state {
        case "loaded": return "Actief"
        case "setup_retry": return "Probeert opnieuw"
        case "setup_error", "migration_error", "failed_unload": return "Fout"
        case "setup_in_progress": return "Start op"
        default: return "Niet geladen"
        }
    }
}
struct HAIssue: Decodable, Identifiable, Sendable {
    let issue_id, domain: String
    let severity: String?
    let ignored: Bool?
    var id: String { domain + issue_id }
}
struct HALogEntry: Decodable, Identifiable, Sendable {
    let name, level: String
    let message: [String]
    let timestamp: Double
    let count: Int
    var id: String { "\(name)\(timestamp)\(message.first ?? "")" }
}
struct HADashboard: Decodable, Identifiable, Equatable, Sendable {
    let url_path: String
    let title: String?
    var id: String { url_path }

    /// Kiest zelf een dashboard zolang jij dat niet doet: liefst een dat voor de telefoon is gemaakt.
    static func preferred(_ list: [HADashboard]) -> String {
        let own = list.filter { $0.url_path != "map" }
        let phone = own.first { d in ["ios", "iphone", "mobiel", "mobile", "telefoon", "phone"].contains { (d.url_path + " " + (d.title ?? "")).lowercased().contains($0) } }
        return (phone ?? own.first)?.url_path ?? "lovelace"
    }
    /// Haalt de kopbalk van Home Assistant weg. Die zit diep in de pagina en verschijnt soms opnieuw, dus blijft dit controleren.
    static let fullScreen = """
    (function(){
      function inside(e, name){ return e && e.shadowRoot ? e.shadowRoot.querySelector(name) : null; }
      function apply(){
        var main = inside(document.querySelector('home-assistant'), 'home-assistant-main');
        var panel = main && main.shadowRoot && main.shadowRoot.querySelector('ha-panel-lovelace');
        var root = inside(panel, 'hui-root');
        if (!root || !root.shadowRoot || root.shadowRoot.getElementById('homehub-stijl')) return;
        var s = document.createElement('style'); s.id = 'homehub-stijl';
        s.textContent = '.header{display:none!important}hui-view-container,#view{padding-top:var(--safe-area-inset-top,env(safe-area-inset-top,0px))!important}';
        root.shadowRoot.appendChild(s);
      }
      apply(); setInterval(apply, 250);
    })();
    """
}
struct HAAddon: Decodable, Identifiable, Sendable {
    let slug, name: String
    let state: String?
    let version: String?
    let update_available: Bool?
    var id: String { slug }
    var isRunning: Bool { state == "started" }
}

struct HomeAssistant: Sendable {
    let base: URL
    let token: String
    let name = "Home Assistant"

    init(base: URL, token: String) { self.base = base; self.token = token }

    /// Herkent Home Assistant zonder het token mee te sturen.
    static func probe(_ url: URL) async -> Bool {
        guard let data = try? await HTTP.send("Home Assistant", url, "/manifest.json", timeout: 4) else { return false }
        return String(decoding: data, as: UTF8.self).contains("Home Assistant")
    }

    func call(_ path: String, body: [String: JSONValue]? = nil, post: Bool = false, timeout: TimeInterval = 20) async throws -> Data {
        try await HTTP.send(name, base, "/api" + path, method: post ? "POST" : "GET", headers: ["Authorization": "Bearer \(token)"],
                            body: post ? HTTP.json(body ?? [:]) : nil, type: post ? "application/json" : nil, timeout: timeout)
    }
    func config() async throws -> HAConfig { try HTTP.decode(name, try await call("/config")) }
    func states() async throws -> [HAState] {
        let data = try await call("/states"), list: [HAState] = try HTTP.decode(name, data)
        Remembered.save("huis", data)
        return list
    }
    /// Het nieuwste beeld van een camera, als afbeelding.
    func snapshot(_ camera: String) async throws -> Data { try await call("/camera_proxy/\(HTTP.encode(camera))", timeout: 15) }
    func state(_ entity: String) async throws -> HAState { try HTTP.decode(name, try await call("/states/\(HTTP.encode(entity))")) }
    func service(_ domain: String, _ service: String, data: [String: JSONValue]) async throws { _ = try await call("/services/\(domain)/\(service)", body: data, post: true, timeout: 30) }

    private struct CalendarRow: Decodable { let entity_id: String }
    private struct EventRow: Decodable {
        struct Moment: Decodable { let date, dateTime: String? }
        let summary, location: String?
        let start, end: Moment?
    }
    /// Alles wat vandaag in je agenda's staat. Bezorgagenda's en schema's van apparaten blijven weg.
    func agenda(now: Date = Date(), days: Int = 1, calendar: Calendar = .current) async throws -> [AgendaItem] {
        let rows: [CalendarRow] = try HTTP.decode(name, try await call("/calendars"))
        let from = calendar.startOfDay(for: now), to = calendar.date(byAdding: .day, value: days, to: from) ?? now, iso = ISO8601DateFormatter()
        let range = "?start=\(HTTP.encode(iso.string(from: from)))&end=\(HTTP.encode(iso.string(from: to)))"
        var found: [AgendaItem] = []
        for row in rows where !["bezorging", "deliver", "schedule"].contains(where: row.entity_id.contains) {
            guard let data = try? await call("/calendars/\(HTTP.encode(row.entity_id))\(range)"), let events = try? JSONDecoder().decode([EventRow].self, from: data) else { continue }
            for e in events {
                let item = AgendaItem(title: e.summary.map(Shift.plain) ?? "Afspraak", start: e.start?.dateTime.flatMap(Format.date), end: e.end?.dateTime.flatMap(Format.date), place: e.location.flatMap { $0.isEmpty ? nil : $0 })
                // Dezelfde afspraak staat soms in meerdere agenda's.
                if !found.contains(where: { $0.id == item.id }), item.end.map({ $0 > now }) ?? true { found.append(item) }
            }
        }
        return found.sorted { ($0.start ?? .distantPast, $0.title) < ($1.start ?? .distantPast, $1.title) }
    }

    static let messageScript = "script.homehub_melding"
    func messages(days: Double = 10, now: Date = Date()) async throws -> [PastMessage] {
        let from = ISO8601DateFormatter().string(from: now.addingTimeInterval(-days * 86400)), to = ISO8601DateFormatter().string(from: now.addingTimeInterval(60))
        let rows: [JSONValue] = try HTTP.decode(name, try await call("/logbook/\(HTTP.encode(from))?entity=\(Self.messageScript)&end_time=\(HTTP.encode(to))", timeout: 40))
        return PastMessage.parse(rows)
    }
    /// Tijdstippen waarop iets gebeurde, zoals aanbellen. Nieuwste eerst.
    func moments(_ entity: String, days: Double = 7, now: Date = Date()) async throws -> [Date] {
        let from = ISO8601DateFormatter().string(from: now.addingTimeInterval(-days * 86400))
        let lists: [[JSONValue]] = try HTTP.decode(name, try await call("/history/period/\(HTTP.encode(from))?filter_entity_id=\(HTTP.encode(entity))&no_attributes&end_time=\(HTTP.encode(ISO8601DateFormatter().string(from: now)))", timeout: 40))
        let start = now.addingTimeInterval(-days * 86400)
        return Array(Set((lists.first ?? []).compactMap { $0["state"]?.text.flatMap(Format.date) }.filter { $0 >= start })).sorted(by: >)
    }

    func checkConfig() async throws -> HAConfigCheck { try HTTP.decode(name, try await call("/config/core/check_config", post: true, timeout: 90)) }
    func reload(entry id: String) async throws { _ = try await call("/config/config_entries/entry/\(HTTP.encode(id))/reload", post: true, timeout: 60) }
    func service(_ domain: String, _ service: String, entity: String? = nil, timeout: TimeInterval = 30) async throws {
        _ = try await call("/services/\(domain)/\(service)", body: entity.map { ["entity_id": .string($0)] }, post: true, timeout: timeout)
    }

    func entries() async throws -> [HAEntry] { try await socket(["type": .string("config_entries/get")]) }
    func dashboards() async throws -> [HADashboard] { try await socket(["type": .string("lovelace/dashboards/list")]) }
    func issues() async throws -> [HAIssue] {
        struct Reply: Decodable { let issues: [HAIssue] }
        let reply: Reply = try await socket(["type": .string("repairs/list_issues")])
        return reply.issues.filter { $0.ignored != true }
    }
    func log() async throws -> [HALogEntry] { try await socket(["type": .string("system_log/list")]) }
    func createBackup() async throws {
        let _: JSONValue = try await socket(["type": .string("backup/generate_with_automatic_settings")])
    }
    func addons() async throws -> [HAAddon] {
        struct Reply: Decodable { let addons: [HAAddon] }
        let reply: Reply = try await supervisor("/addons", "get")
        return reply.addons.sorted { $0.name < $1.name }
    }
    func addon(_ slug: String, _ action: String) async throws {
        let _: JSONValue = try await supervisor("/addons/\(slug)/\(action)", "post")
    }
    private func supervisor<T: Decodable>(_ endpoint: String, _ method: String) async throws -> T {
        try await socket(["type": .string("supervisor/api"), "endpoint": .string(endpoint), "method": .string(method), "timeout": .number(60)], timeout: 70)
    }

    // MARK: Websocket

    private struct Header: Decodable {
        struct Failure: Decodable { let code: String?; let message: String? }
        let type: String
        let id: Int?
        let success: Bool?
        let error: Failure?
    }

    /// Stuurt één opdracht en wacht op het antwoord.
    func socket<T: Decodable>(_ command: [String: JSONValue], timeout: TimeInterval = 25) async throws -> T {
        let label = name
        guard let http = HTTP.url(base, "/api/websocket"), var parts = URLComponents(url: http, resolvingAgainstBaseURL: false) else { throw ServiceError.unreachable(label) }
        parts.scheme = base.scheme == "https" ? "wss" : "ws"
        guard let url = parts.url else { throw ServiceError.unreachable(label) }
        let task = Net.session.webSocketTask(with: url)
        task.maximumMessageSize = 32 * 1024 * 1024
        task.resume()
        // Sluit de verbinding als het te lang duurt; `receive` stopt dan met een fout.
        let guardTask = Task { try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000)); task.cancel(with: .goingAway, reason: nil) }
        defer { guardTask.cancel(); task.cancel(with: .normalClosure, reason: nil) }
        var wasSent = false
        do {
            while true {
                let data: Data
                switch try await task.receive() {
                case .data(let d): data = d
                case .string(let s): data = Data(s.utf8)
                @unknown default: continue
                }
                let header = try JSONDecoder().decode(Header.self, from: data)
                switch header.type {
                case "auth_required": try await Self.send(["type": .string("auth"), "access_token": .string(token)], task)
                case "auth_invalid": throw ServiceError.unauthorized(label)
                case "auth_ok":
                    var message = command
                    message["id"] = .number(1)
                    try await Self.send(message, task)
                    wasSent = true
                case "result" where header.id == 1:
                    guard header.success == true else {
                        let text = header.error?.message.flatMap { $0.isEmpty ? nil : $0 } ?? header.error?.code
                        throw header.error?.code == "unauthorized" ? ServiceError.unauthorized(label) : ServiceError.http(label, 0, text)
                    }
                    return try HTTP.decode(label, try Self.fillMissingResult(data)) as T
                default: continue
                }
            }
        } catch let error as ServiceError { throw error }
        catch { throw wasSent ? ServiceError.uncertain(label) : ServiceError.unreachable(label) }
    }

    private static func fillMissingResult(_ data: Data) throws -> Data {
        guard case .object(let object) = try JSONDecoder().decode(JSONValue.self, from: data) else { return data }
        return try JSONEncoder().encode(object["result"] ?? .null)
    }
    private static func send(_ message: [String: JSONValue], _ task: URLSessionWebSocketTask) async throws {
        try await task.send(.string(String(decoding: try JSONEncoder().encode(message), as: UTF8.self)))
    }
}
