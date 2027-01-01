import Foundation

// MARK: Laatst bekende gegevens

/// Bewaart de laatste gegevens op het toestel, zodat de app ook zonder verbinding iets laat zien.
enum Remembered {
    nonisolated(unsafe) static var folder: URL = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory).appendingPathComponent("onthouden")
    private static let queue = DispatchQueue(label: "onthouden")
    nonisolated(unsafe) private static var last: [String: Date] = [:]
    private static func file(_ name: String) -> URL { folder.appendingPathComponent(name + ".json") }

    /// Schrijft hooguit eens per minuut, want sommige gegevens verversen elke paar seconden.
    static func save(_ name: String, _ data: Data, every seconds: TimeInterval = 60) {
        queue.async {
            if let old = last[name], Date().timeIntervalSince(old) < seconds { return }
            last[name] = Date()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #if os(iOS)
            try? data.write(to: file(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try? data.write(to: file(name), options: .atomic)
            #endif
        }
    }
    static func load<T: Decodable>(_ name: String, as type: T.Type = T.self) -> (value: T, date: Date)? {
        guard let data = try? Data(contentsOf: file(name)), let value = try? JSONDecoder().decode(T.self, from: data) else { return nil }
        let date = (try? FileManager.default.attributesOfItem(atPath: file(name).path)[.modificationDate]) as? Date
        return (value, date ?? .distantPast)
    }
    static func forget() { queue.sync { last = [:]; try? FileManager.default.removeItem(at: folder) } }
}

// MARK: Home Assistant: kamers, verloop, lijsten en AI

struct HARoom: Identifiable, Equatable, Sendable {
    let id, name: String
    let entities: [String]
    func lights(_ states: [HAState]) -> [HAState] { pick(states) { $0.isLamp } }
    func scenes(_ states: [HAState]) -> [HAState] { pick(states) { $0.domain == "scene" } }
    func climate(_ states: [HAState]) -> [HAState] { pick(states) { s in s.domain == "sensor" && ["temperature", "humidity"].contains(s.attributes["device_class"]?.text ?? "") && Double(s.state) != nil } }
    func others(_ states: [HAState]) -> [HAState] { pick(states) { $0.domain == "cover" || $0.isSocket } }
    private func pick(_ states: [HAState], _ test: (HAState) -> Bool) -> [HAState] {
        let ids = Set(entities)
        return states.filter { ids.contains($0.id) && test($0) }.sorted { $0.shortName.localizedCaseInsensitiveCompare($1.shortName) == .orderedAscending }
    }
}
struct StatPoint: Equatable, Identifiable, Sendable {
    let date: Date
    let value: Double
    var id: Date { date }
}
struct TodoItem: Decodable, Identifiable, Equatable, Sendable {
    let uid: String?
    let summary: String
    let status: String?
    var id: String { uid ?? summary }
    var isDone: Bool { status == "completed" }
}
struct HAReply: Equatable, Sendable { let text: String; let conversation: String? }
struct Forecast: Decodable, Equatable, Sendable {
    let datetime: String
    let condition: String?
    let temperature, templow, precipitation, precipitation_probability: Double?
}

extension HomeAssistant {
    private struct AreaRow: Decodable { let area_id, name: String }
    private struct DeviceRow: Decodable { let id: String; let area_id: String? }
    private struct EntityRow: Decodable { let entity_id: String; let area_id, device_id, hidden_by, disabled_by, entity_category: String? }

    func rooms() async throws -> [HARoom] {
        let areas: [AreaRow] = try await socket(["type": .string("config/area_registry/list")])
        let devices: [DeviceRow] = try await socket(["type": .string("config/device_registry/list")])
        let entities: [EntityRow] = try await socket(["type": .string("config/entity_registry/list")])
        let places = Dictionary(devices.map { ($0.id, $0.area_id) }, uniquingKeysWith: { a, _ in a })
        let visible = entities.filter { $0.hidden_by == nil && $0.disabled_by == nil && $0.entity_category == nil }
        return areas.map { a in HARoom(id: a.area_id, name: a.name, entities: visible.filter { e in (e.area_id ?? e.device_id.flatMap { places[$0] ?? nil }) == a.area_id }.map(\.entity_id)) }
            .filter { !$0.entities.isEmpty }.sorted { $0.name < $1.name }
    }

    /// Het verloop van een meter. `kind` is "mean" voor een gemiddelde of "change" voor wat erbij kwam.
    func statistics(_ ids: [String], since: Date, period: String, kind: String) async throws -> [String: [StatPoint]] {
        let reply: JSONValue = try await socket(["type": .string("recorder/statistics_during_period"), "start_time": .string(ISO8601DateFormatter().string(from: since)),
                                                 "statistic_ids": .array(ids.map { .string($0) }), "period": .string(period), "types": .array([.string(kind)])], timeout: 45)
        return Self.points(reply, kind)
    }
    static func points(_ reply: JSONValue, _ kind: String) -> [String: [StatPoint]] {
        guard case .object(let all) = reply else { return [:] }
        return all.mapValues { list in
            guard case .array(let rows) = list else { return [] }
            return rows.compactMap { row in
                guard case .number(let ms)? = row["start"], case .number(let v)? = row[kind] else { return nil }
                return StatPoint(date: Date(timeIntervalSince1970: ms / 1000), value: v)
            }
        }
    }

    /// Roept iets aan dat een antwoord teruggeeft.
    func ask(_ domain: String, _ service: String, _ data: [String: JSONValue], timeout: TimeInterval = 60) async throws -> JSONValue {
        let reply: JSONValue = try HTTP.decode(name, try await call("/services/\(domain)/\(service)?return_response", body: data, post: true, timeout: timeout))
        return reply["service_response"] ?? .null
    }
    func items(_ list: String) async throws -> [TodoItem] {
        let reply = try await ask("todo", "get_items", ["entity_id": .string(list)])
        return try HTTP.decode(name, try JSONEncoder().encode(reply[list]?["items"] ?? .array([])))
    }
    func forecast(_ weather: String) async throws -> [Forecast] {
        let reply = try await ask("weather", "get_forecasts", ["entity_id": .string(weather), "type": .string("daily")])
        return try HTTP.decode(name, try JSONEncoder().encode(reply[weather]?["forecast"] ?? .array([])))
    }
    /// Stelt een vraag aan de assistent die je in Home Assistant hebt gekoppeld.
    func converse(_ text: String, agent: String?, conversation: String?) async throws -> HAReply {
        var body: [String: JSONValue] = ["text": .string(text), "language": .string("nl")]
        if let agent { body["agent_id"] = .string(agent) }
        if let conversation { body["conversation_id"] = .string(conversation) }
        let reply: JSONValue = try HTTP.decode(name, try await call("/conversation/process", body: body, post: true, timeout: 90))
        let words = reply["response"]?["speech"]?["plain"]?["speech"]?.text ?? ""
        return HAReply(text: words.isEmpty ? "Ik kreeg geen antwoord." : words, conversation: reply["conversation_id"]?.text)
    }
    /// Laat de gekoppelde AI een tekst maken, bijvoorbeeld uitleg of een antwoord uit documenten.
    func generate(_ instructions: String, entity: String) async throws -> String {
        let reply = try await ask("ai_task", "generate_data", ["task_name": .string("HomeHub"), "entity_id": .string(entity), "instructions": .string(instructions)], timeout: 120)
        guard let text = reply["data"]?.text, !text.isEmpty else { throw ServiceError.unreadable("De AI") }
        return text
    }

    /// Laat de AI een foto bekijken. De foto gaat naar je eigen Home Assistant en wordt daarna meteen weggehaald.
    func look(_ jpeg: Data, _ instructions: String, entity: String) async throws -> String { try await look([jpeg], instructions, entity: entity) }
    /// Meer foto's in één vraag, bijvoorbeeld de beelden uit een filmpje.
    func look(_ pictures: [Data], _ instructions: String, entity: String) async throws -> String {
        let folder = "media-source://media_source/local/homehub", stamp = UUID().uuidString.prefix(8)
        var sent: [String] = []
        func clean() async { for p in sent { try? await drop(p) } }
        do {
            for (i, jpeg) in pictures.enumerated() {
                let file = "kijk-\(stamp)-\(i).jpg", mark = "homehub-\(UUID().uuidString)"
                var body = Data("--\(mark)\r\nContent-Disposition: form-data; name=\"media_content_id\"\r\n\r\n\(folder)\r\n--\(mark)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(file)\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8)
                body.append(jpeg); body.append(Data("\r\n--\(mark)--\r\n".utf8))
                _ = try await HTTP.send(name, base, "/api/media_source/local_source/upload", method: "POST", headers: ["Authorization": "Bearer \(token)"], body: body, type: "multipart/form-data; boundary=\(mark)", timeout: 60)
                sent.append("\(folder)/\(file)")
            }
            let files = JSONValue.array(sent.map { .object(["media_content_id": .string($0), "media_content_type": .string("image/jpeg")]) })
            let reply = try await ask("ai_task", "generate_data", ["task_name": .string("HomeHub"), "entity_id": .string(entity), "instructions": .string(instructions), "attachments": files], timeout: 150)
            await clean()
            guard let text = reply["data"]?.text, !text.isEmpty else { throw ServiceError.unreadable("De AI") }
            return text
        } catch { await clean(); throw error }
    }
    private func drop(_ media: String) async throws { let _: JSONValue = try await socket(["type": .string("media_source/local_source/remove"), "media_content_id": .string(media)]) }

    // MARK: Foto's van de deurbel

    static let bellFolder = "media-source://media_source/local/homehub/bel"
    func bellPhotos() async throws -> [BellPhoto] {
        let reply: JSONValue = try await socket(["type": .string("media_source/browse_media"), "media_content_id": .string(Self.bellFolder)])
        guard case .array(let list)? = reply["children"] else { return [] }
        return list.compactMap { row in row["title"]?.text.flatMap(BellPhoto.init) }.sorted { $0.date > $1.date }
    }
    func picture(_ photo: BellPhoto) async throws -> Data {
        let reply: JSONValue = try await socket(["type": .string("media_source/resolve_media"), "media_content_id": .string("\(Self.bellFolder)/\(photo.file)")])
        guard let link = reply["url"]?.text, link.hasPrefix("/"), let split = link.firstIndex(of: "?") else { throw ServiceError.unreadable(name) }
        let query = link[link.index(after: split)...].split(separator: "&").map { p -> (String, String) in
            let kv = p.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            return (kv[0], kv.count > 1 ? kv[1] : "")
        }
        return try await HTTP.send(name, base, String(link[..<split]), query: query, timeout: 25)
    }
    func remove(_ photo: BellPhoto) async throws {
        let _: JSONValue = try await socket(["type": .string("media_source/local_source/remove"), "media_content_id": .string("\(Self.bellFolder)/\(photo.file)")])
    }

    /// Hoe de deur openging. Home Assistant weet of de app of een opdracht via WhatsApp dat deed.
    func openings(_ button: String, days: Double = 7, now: Date = Date()) async throws -> [DoorOpening] {
        let iso = ISO8601DateFormatter()
        let rows: [JSONValue] = try HTTP.decode(name, try await call("/logbook/\(HTTP.encode(iso.string(from: now.addingTimeInterval(-days * 86400))))?entity=\(HTTP.encode(button))&end_time=\(HTTP.encode(iso.string(from: now.addingTimeInterval(60))))", timeout: 40))
        return rows.compactMap(DoorOpening.init)
    }
}

struct BellPhoto: Identifiable, Equatable, Hashable, Sendable {
    let file: String
    let date: Date
    var id: String { file }
    /// De naam bevat het tijdstip, zoals "2026-12-30_13-39-24.jpg".
    init?(_ file: String) { self.init(file, calendar: .current) }
    init?(_ file: String, calendar: Calendar) {
        let n = file.split(whereSeparator: { "-_.".contains($0) }).prefix(6).compactMap { Int($0) }
        guard n.count == 6, let date = calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4], second: n[5])) else { return nil }
        self.file = file
        self.date = date
    }
}
struct DoorOpening: Equatable, Sendable {
    let date: Date
    let way: String
    init(date: Date, way: String) { self.date = date; self.way = way }
    init?(_ row: JSONValue) {
        guard let date = row["when"]?.text.flatMap(Format.date) else { return nil }
        let source = [row["context_entity_id"], row["context_name"], row["context_event_type"]].compactMap { $0?.text }.joined(separator: " ").lowercased()
        self.date = date
        way = source.contains("whatsapp") ? "via WhatsApp" : row["context_user_id"]?.text != nil ? "via de app" : "via Home Assistant"
    }
}

/// Alles wat er bij de voordeur gebeurde.
enum DoorLog {
    struct Ring: Identifiable, Equatable, Sendable {
        let date: Date
        let opened: Date?
        var photo: BellPhoto?
        var id: Date { date }
    }
    struct Moment: Identifiable, Equatable, Sendable {
        let date: Date
        let title: String
        var photo: BellPhoto?
        var id: String { "\(title)\(date.timeIntervalSince1970)" }
    }
    /// Ring geeft bij het openen zelf ook een belsignaal. Dat is geen echte bel.
    static func rings(_ bells: [Date], unlocked: [Date], photos: [BellPhoto] = []) -> [Ring] {
        var last: Date?
        var all: [Ring] = []
        for bell in bells.sorted() {
            if unlocked.contains(where: { abs($0.timeIntervalSince(bell)) < 2 }) { continue }
            // Twee keer drukken achter elkaar telt als één bezoek.
            if let last, bell.timeIntervalSince(last) < 20 { continue }
            last = bell
            let opened = unlocked.sorted().first { $0 > bell && $0.timeIntervalSince(bell) < 300 }
            all.append(Ring(date: bell, opened: opened, photo: photos.first { abs($0.date.timeIntervalSince(bell)) < 12 }))
        }
        return all.reversed()
    }
    static func moments(_ rings: [Ring], unlocked: [Date], ways: [DoorOpening]) -> [Moment] {
        var all = rings.map { Moment(date: $0.date, title: "Aangebeld", photo: $0.photo) }
        for date in unlocked {
            let way = ways.first { abs($0.date.timeIntervalSince(date)) < 20 }?.way
            all.append(Moment(date: date, title: "Deur geopend" + (way.map { " \($0)" } ?? " met Ring of sleutel")))
        }
        return all.sorted { $0.date > $1.date }
    }
    /// De laatste keer dat er werd gebeld zonder dat de deur openging, vandaag of gisteravond.
    static func missed(_ rings: [Ring], seen: Date, now: Date = Date()) -> Ring? {
        guard let last = rings.first, last.opened == nil, last.date > seen else { return nil }
        let age = now.timeIntervalSince(last.date)
        return age > 180 && age < 14 * 3600 ? last : nil
    }
}

extension HAState {
    /// Een echte lamp: geen groep, geen cameralamp en geen instelling die zich als lamp voordoet.
    var isLamp: Bool { domain == "light" && attributes["entity_id"] == nil && attributes["is_hue_group"] == nil && !["floodlight", "_dnd", "_screen", "browser_mod"].contains(where: entity_id.contains) }
    var isSocket: Bool { domain == "switch" && attributes["device_class"]?.text == "outlet" }
    var canDim: Bool { modes.contains { $0 != "onoff" } }
    var canColor: Bool { modes.contains { ["hs", "xy", "rgb", "rgbw", "rgbww"].contains($0) } }
    var canWarm: Bool { modes.contains("color_temp") }
    private var modes: [String] { if case .array(let l)? = attributes["supported_color_modes"] { return l.compactMap(\.text) } else { return [] } }
    func number(_ key: String) -> Double? { if case .number(let n)? = attributes[key] { return n } else { return nil } }
    /// 0 tot 100.
    var brightness: Double { isOn ? (number("brightness") ?? 255) / 255 * 100 : 0 }
}

extension HomePick {
    /// Wat "Alles uit" uitzet: de lampen die branden, en de kerstboom. Nooit de tv, de server of iets anders.
    static func allOff(_ states: [HAState]) -> [HAState] {
        states.filter { $0.isOn && ($0.isLamp || ($0.isSocket && $0.name.lowercased().contains("kerstboom"))) }.sorted { ($0.domain, $0.shortName) < ($1.domain, $1.shortName) }
    }
    /// Apparaten die nu niet reageren. Telefoons, browsers en wekkers tellen niet mee, want die horen soms weg te zijn.
    static func broken(_ states: [HAState]) -> [HAState] {
        let kinds: Set<String> = ["light", "switch", "climate", "cover", "lock", "camera", "media_player", "fan", "binary_sensor", "calendar", "vacuum"]
        let sensors: Set<String> = ["temperature", "humidity", "battery", "power", "energy", "moisture"]
        let skip = ["iphone", "ipad", "macbook", "browser_mod", "cloud_", "unraid", "_alarm", "timer", "reminder", "herinnering"]
        return states.filter { s in
            !s.isAvailable && !skip.contains(where: s.entity_id.contains) && (kinds.contains(s.domain) || (s.domain == "sensor" && sensors.contains(s.attributes["device_class"]?.text ?? "")))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    /// De teller van de stroommeter, in kWh.
    static func meter(_ states: [HAState]) -> HAState? {
        let all = states.filter { $0.domain == "sensor" && $0.attributes["device_class"]?.text == "energy" && Double($0.state) != nil }
        return all.filter { s in ["p1_meter", "slimme_meter", "dsmr"].contains(where: s.entity_id.contains) && ["import", "verbruik", "consumption"].contains(where: s.entity_id.contains) && !["tarief", "tariff", "cost"].contains(where: s.entity_id.contains) }
            .min { $0.entity_id.count < $1.entity_id.count }
    }
    static func shoppingList(_ states: [HAState]) -> HAState? { states.first { $0.domain == "todo" && $0.entity_id.contains("picnic") } }
    static func speaker(_ states: [HAState]) -> [HAState] { states.filter { $0.domain == "notify" && ($0.entity_id.hasSuffix("_aankondigen") || $0.entity_id.hasSuffix("_announce")) } }
    static func thinker(_ states: [HAState]) -> HAState? { states.first { $0.domain == "ai_task" && !$0.entity_id.contains("evaluation") } }
    static func assistant(_ states: [HAState]) -> HAState? { states.first { $0.domain == "conversation" && $0.entity_id != "conversation.home_assistant" } ?? states.first { $0.domain == "conversation" } }
    static func weather(_ states: [HAState]) -> HAState? { states.first { $0.domain == "weather" && $0.entity_id.contains("buienradar") } ?? states.first { $0.domain == "weather" } }
    static func duolingo(_ states: [HAState]) -> (streak: Int, today: Int)? {
        func value(_ end: String) -> Int? { states.first { $0.entity_id.contains("duolingo") && $0.entity_id.hasSuffix(end) }.flatMap { Double($0.state) }.map { Int($0) } }
        // "longest_streak" en "previous_streak" eindigen op hetzelfde woord.
        let streak = states.first { $0.entity_id.hasSuffix("duolingo_streak") }.flatMap { Double($0.state) }.map { Int($0) }
        return streak.map { ($0, value("_today_xp") ?? 0) }
    }
    static func weatherText(_ state: String) -> (text: String, icon: String) {
        switch state {
        case "sunny": return ("zonnig", "sun.max")
        case "clear-night": return ("helder", "moon.stars")
        case "partlycloudy": return ("half bewolkt", "cloud.sun")
        case "cloudy": return ("bewolkt", "cloud")
        case "rainy": return ("regen", "cloud.rain")
        case "pouring": return ("veel regen", "cloud.heavyrain")
        case "snowy", "snowy-rainy": return ("sneeuw", "cloud.snow")
        case "fog": return ("mist", "cloud.fog")
        case "windy", "windy-variant": return ("wind", "wind")
        case "lightning", "lightning-rainy": return ("onweer", "cloud.bolt.rain")
        case "hail": return ("hagel", "cloud.hail")
        default: return ("wisselend", "cloud.sun")
        }
    }
}

// MARK: Stroom per dag

struct PowerUse: Equatable, Sendable {
    let days: [StatPoint]
    let today, yesterday, month: Double
    /// Rekent met de dagtotalen van Home Assistant. Die van vandaag loopt tot het laatste hele uur.
    init(_ points: [StatPoint], now: Date = Date(), calendar: Calendar = .current) {
        days = points.sorted { $0.date < $1.date }
        func total(_ test: (Date) -> Bool) -> Double { points.filter { test($0.date) }.reduce(0) { $0 + max($1.value, 0) } }
        today = total { calendar.isDate($0, inSameDayAs: now) }
        let before = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        yesterday = total { calendar.isDate($0, inSameDayAs: before) }
        month = total { calendar.isDate($0, equalTo: now, toGranularity: .month) }
    }
    static func money(_ kwh: Double, _ price: Double) -> String { "€ " + String(format: "%.2f", kwh * price).replacingOccurrences(of: ".", with: ",") }
    /// Leest een prijs zoals "0,28" of "€ 0.28".
    static func price(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }).flatMap { $0 > 0 && $0 < 5 ? $0 : nil }
    }
}

// MARK: Naam voor de begroeting

enum OwnerWord {
    /// "Martijn's Huis" wordt "Martijn".
    static func clean(_ name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        return first.replacingOccurrences(of: "['’`´]s?$", with: "", options: .regularExpression).capitalizedFirst
    }
}
