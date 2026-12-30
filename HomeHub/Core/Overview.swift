import Foundation

// MARK: Pakketjes uit Home Assistant

struct Parcel: Identifiable, Equatable, Sendable {
    let id, carrier: String
    var title: String
    let status: String
    let isDelivered, needsPickup: Bool
    let from, to, deliveredAt: Date?
    var link: URL?
    var pickupPoint: String?
    /// De code die je bij het afhaalpunt laat zien, als de bezorger die doorgeeft.
    var pickupCode: String?
    /// De naam van de afzender, als jij het pakket een eigen naam hebt gegeven.
    var original: String?

    /// Leest de lijst "parcels" van alle bezorgdiensten. Een pakket dat twee diensten melden, telt één keer.
    static func all(in states: [HAState], now: Date = Date(), history: Bool = false) -> [Parcel] {
        var found: [String: Parcel] = [:]
        for state in states where state.domain == "sensor" && !state.entity_id.contains("uitgaande") && !state.entity_id.contains("outgoing") {
            guard case .array(let list)? = state.attributes["parcels"] else { continue }
            for item in list {
                func date(_ key: String) -> Date? { item[key]?.text.flatMap(Format.date) }
                var delivered = false, pickup = false
                if case .bool(let b)? = item["delivered"] { delivered = b }
                if case .bool(let b)? = item["pickup"] { pickup = b }
                let name = [item["contents"], item["sender"]].compactMap { $0?.text }.first { !$0.isEmpty }
                let id = item["barcode"]?.text ?? "\(state.entity_id)-\(found.count)"
                let parcel = Parcel(id: id, carrier: item["carrier"]?.text ?? "Pakket", title: name ?? "Pakket", status: label(item["status"]?.text ?? "", raw: item["raw_status"]?.text),
                                    isDelivered: delivered, needsPickup: pickup, from: date("planned_from"), to: date("planned_to"), deliveredAt: date("delivered_at"),
                                    link: item["url"]?.text.flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil }, pickupPoint: item["pickup_point"]?.text ?? item["pickup_point"]?["name"]?.text, pickupCode: Self.code(in: item))
                if let old = found[id], old.isDelivered || !delivered { continue }
                found[id] = parcel
            }
        }
        // Bezorgde pakketten zijn alleen vandaag nog interessant.
        return found.values.filter { history || !$0.isDelivered || ($0.deliveredAt.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false) }
            .sorted { ($0.isDelivered ? 1 : 0, $0.from ?? .distantFuture, $0.id) < ($1.isDelivered ? 1 : 0, $1.from ?? .distantFuture, $1.id) }
    }

    private static func code(in value: JSONValue, _ depth: Int = 0) -> String? {
        guard depth < 5 else { return nil }
        if case .array(let list) = value { return list.lazy.compactMap { code(in: $0, depth + 1) }.first }
        guard case .object(let all) = value else { return nil }
        for (key, v) in all where key.lowercased().replacingOccurrences(of: "_", with: "").range(of: "(pickup|collect|afhaal|locker)(code|pin)", options: .regularExpression) != nil {
            if let text = v.text, (3...24).contains(text.count) { return text }
        }
        return all.values.lazy.compactMap { code(in: $0, depth + 1) }.first
    }
    private static func label(_ status: String, raw: String?) -> String {
        if raw?.contains("NOT_HOME") == true { return "Niet thuis, nieuwe poging" }
        switch status {
        case "registered": return "Aangemeld"
        case "in_transit", "transit", "sorting": return "Onderweg"
        case "out_for_delivery": return "Bezorger is onderweg"
        case "ready_for_pickup", "available_for_pickup": return "Klaar om op te halen"
        case "delivered": return "Bezorgd"
        case "problem": return "Er is iets mis"
        case "returned", "returning": return "Gaat terug"
        default: return status.isEmpty ? "Onbekend" : status.replacingOccurrences(of: "_", with: " ").capitalizedFirst
        }
    }

    /// Bijvoorbeeld "Morgen 10:00–18:00".
    func when(now: Date = Date(), calendar: Calendar = .current) -> String {
        if isDelivered { return deliveredAt.map { "Bezorgd om \(Self.time($0, calendar))" } ?? "Bezorgd" }
        guard let from else { return status }
        let day = Format.day(from, now: now, calendar: calendar)
        guard let to, to > from else { return "\(day) \(Self.time(from, calendar))" }
        return "\(day) \(Self.time(from, calendar))–\(Self.time(to, calendar))"
    }
    private static func time(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

extension Format {
    private static let months = ["januari", "februari", "maart", "april", "mei", "juni", "juli", "augustus", "september", "oktober", "november", "december"]
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "Vandaag"
        case 1: return "Morgen"
        case -1: return "Gisteren"
        default:
            let c = calendar.dateComponents([.day, .month, .year], from: date)
            let text = "\(c.day ?? 0) \(months[max(0, min(11, (c.month ?? 1) - 1))])"
            return c.year == calendar.component(.year, from: now) ? text : "\(text) \(c.year ?? 0)"
        }
    }
    /// "2026-12-18" → "december 2026".
    static func month(_ iso: String) -> String {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        return p.count > 1 && (1...12).contains(p[1]) ? "\(months[p[1] - 1]) \(p[0])" : "Zonder datum"
    }
}

// MARK: Back-ups

struct Backup: Identifiable, Equatable, Sendable {
    let name: String
    let date: Date?
    let succeeded: Bool
    var id: String { name }
    /// Back-ups lopen wekelijks, dus na acht dagen klopt er iets niet.
    func isFine(now: Date = Date()) -> Bool { succeeded && (date.map { now.timeIntervalSince($0) < 8 * 86400 } ?? false) }

    static func homeAssistant(_ states: [HAState]) -> Backup? {
        guard let last = states.first(where: { $0.entity_id == "sensor.backup_last_successful_automatic_backup" }) else { return nil }
        let date = Format.date(last.state)
        return Backup(name: "Home Assistant", date: date, succeeded: date != nil)
    }
    /// De laatste melding van Unraid over een back-up.
    static func server(_ notifications: [ServerNotification]) -> Backup? {
        let about = notifications.filter { "\($0.title) \($0.subject)".range(of: "back-?_? ?up", options: [.regularExpression, .caseInsensitive]) != nil }
        let dated = about.compactMap { n in n.timestamp.flatMap(Format.date).map { (n, $0) } }
        guard let (last, date) = dated.max(by: { $0.1 < $1.1 }) else { return nil }
        let bad = "\(last.subject) \(last.description)".range(of: "mislukt|fout|niet gelukt|failed|error", options: [.regularExpression, .caseInsensitive]) != nil
        return Backup(name: "Server", date: date, succeeded: !bad && last.importance == "INFO")
    }
    /// De laatste regels van een back-uplogboek, zoals "2026-12-27 03:17:58 klaar zonder fouten".
    static func log(_ content: String, calendar: Calendar = .current) -> Backup? {
        for line in content.split(separator: "\n").suffix(5).reversed() {
            let text = line.lowercased()
            let good = ["klaar zonder fouten", "completed successfully", "finished successfully", "back-up gelukt"].contains { text.contains($0) }
            let bad = ["klaar met fouten", "mislukt", "fout:"].contains { text.contains($0) }
            guard good || bad else { continue }
            let n = line.prefix(19).split(whereSeparator: { "-: /T".contains($0) }).compactMap { Int($0) }
            guard n.count >= 5 else { return nil }
            return Backup(name: "Server", date: calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4])), succeeded: good)
        }
        return nil
    }
}

// MARK: Indeling van het startscherm

struct StartLayout: Codable, Equatable, Sendable {
    enum Part: String, Codable, CaseIterable, Sendable {
        case quick, travel, samen, actions, today, reminders, attention, watching, parcels, backups, documents, apps, downloads
        var title: String {
            switch self {
            case .quick: return "Snelle bediening"
            case .today: return "Vandaag"
            case .samen: return "In huis"
            case .travel: return "Vertrekken"
            case .reminders: return "Herinneringen"
            case .actions: return "Snelknoppen"
            case .attention: return "Aandacht nodig"
            case .watching: return "Verder kijken"
            case .parcels: return "Pakketjes"
            case .backups: return "Back-ups"
            case .documents: return "Nieuwe documenten"
            case .apps: return "Apps"
            case .downloads: return "Downloads"
            }
        }
    }
    var parts = Part.allCases
    var hidden: Set<Part> = []
    var favorites: [String] = []
    var hiddenApps: Set<String> = []

    /// Voegt onderdelen uit een nieuwere versie toe en vergeet wat niet meer bestaat.
    static func load(_ text: String) -> StartLayout {
        struct Raw: Decodable { let parts, hidden, favorites, hiddenApps: [String]? }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: Data(text.utf8)) else { return StartLayout() }
        var layout = StartLayout()
        let known = (raw.parts ?? []).compactMap(Part.init(rawValue:))
        // Deze onderdelen zijn later toegevoegd en horen bovenaan, ook als je al een eigen indeling had.
        let first = known.isEmpty ? [] : [Part.quick, .travel, .samen, .today, .reminders].filter { !known.contains($0) }
        layout.parts = first + known + Part.allCases.filter { !known.contains($0) && !first.contains($0) }
        layout.hidden = Set((raw.hidden ?? []).compactMap(Part.init(rawValue:)))
        layout.favorites = raw.favorites ?? []
        layout.hiddenApps = Set(raw.hiddenApps ?? [])
        return layout
    }
    var text: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    var visible: [Part] { parts.filter { !hidden.contains($0) } }

    func arrange<T>(_ apps: [T], name: (T) -> String) -> [T] {
        let shown = apps.filter { !hiddenApps.contains(name($0)) }
        let first = favorites.compactMap { f in shown.first { name($0) == f } }
        return first + shown.filter { !favorites.contains(name($0)) }
    }
    mutating func toggleFavorite(_ app: String) {
        if let i = favorites.firstIndex(of: app) { favorites.remove(at: i) } else { favorites.append(app); hiddenApps.remove(app) }
    }
    mutating func toggleHidden(_ app: String) {
        if hiddenApps.remove(app) == nil { hiddenApps.insert(app); favorites.removeAll { $0 == app } }
    }
}

// MARK: Opruimen

/// Een film of serie die ruimte inneemt.
struct StoredMedia: Identifiable, Equatable, Sendable {
    let number: Int
    let title: String
    let isTV: Bool
    let size: Double
    let added, watched: Date?
    var id: String { "\(isTV ? "tv" : "film")-\(number)" }
}
struct WatchHistory: Equatable, Sendable {
    var films: [String: Date] = [:]
    var series: [String: Date] = [:]
}

// MARK: Pakketten per groep

struct ParcelGroup: Identifiable, Equatable, Sendable {
    let title: String
    let parcels: [Parcel]
    var id: String { title }
    static func groups(_ all: [Parcel], now: Date = Date()) -> [ParcelGroup] {
        func today(_ d: Date?) -> Bool { d.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false }
        let open = all.filter { !$0.isDelivered }, ready = open.filter { $0.needsPickup || $0.status == "Klaar om op te halen" }
        let ids = Set(ready.map(\.id)), rest = open.filter { !ids.contains($0.id) }
        let done = all.filter(\.isDelivered).sorted { ($0.deliveredAt ?? .distantPast) > ($1.deliveredAt ?? .distantPast) }
        return [ParcelGroup(title: "Klaar om op te halen", parcels: ready), ParcelGroup(title: "Vandaag", parcels: rest.filter { today($0.from) }),
                ParcelGroup(title: "Onderweg", parcels: rest.filter { !today($0.from) }), ParcelGroup(title: "Bezorgd", parcels: Array(done.prefix(20)))].filter { !$0.parcels.isEmpty }
    }
}

// MARK: Snelle bediening, stroom, deurbel en camera's

enum HomePick {
    static let quickDomains: Set<String> = ["light", "switch", "scene", "script", "cover", "input_boolean", "fan", "media_player"]
    /// Eerste keuze zolang je zelf niets instelt: een paar scripts en lampen.
    static func quick(_ states: [HAState]) -> [String] {
        func first(_ domain: String, _ n: Int) -> [String] { states.filter { $0.domain == domain && $0.isAvailable }.map(\.id).sorted().prefix(n).map { $0 } }
        return first("light", 2) + first("script", 1)
    }
    /// Het verbruik van het hele huis.
    static func power(_ states: [HAState]) -> HAState? {
        let all = states.filter { $0.domain == "sensor" && $0.attributes["device_class"]?.text == "power" && Double($0.state) != nil }
        let words = ["p1_meter", "slimme_meter", "smart_meter", "dsmr"]
        return all.filter { s in words.contains { s.entity_id.contains($0) } && !s.entity_id.contains("fase") && !s.entity_id.contains("phase") }.min { $0.entity_id.count < $1.entity_id.count }
    }
    static func watts(_ state: HAState?) -> Double? { state.flatMap { s in Double(s.state).map { s.attributes["unit_of_measurement"]?.text == "kW" ? $0 * 1000 : $0 } } }

    static func doorButton(_ states: [HAState]) -> HAState? {
        states.first { $0.domain == "button" && ["open_deur", "open_door", "deur_open", "unlock", "ontgrendel"].contains(where: $0.entity_id.contains) } ?? states.first { $0.domain == "lock" }
    }
    static func bell(_ states: [HAState]) -> HAState? { states.first { $0.domain == "event" && ($0.entity_id.hasSuffix("_ding") || $0.attributes["device_class"]?.text == "doorbell") } }
    static func opened(_ states: [HAState]) -> HAState? { states.first { $0.domain == "event" && ["ontgrendel", "unlock"].contains(where: $0.entity_id.contains) } }

    /// Echte camera's. Een tablet geeft zijn eigen scherm of voorkant door en hoort er niet bij.
    static func cameras(_ states: [HAState]) -> [HAState] {
        states.filter { c in c.domain == "camera" && !["tab_m", "_tablet", "lenovo_t", "galaxy_tab", "fully_kiosk", "fire_hd"].contains(where: c.entity_id.contains) }
            .sorted { $0.shortName.localizedCaseInsensitiveCompare($1.shortName) == .orderedAscending }
    }
    static func bellCamera(_ cameras: [HAState], chosen: String) -> HAState? {
        cameras.first { $0.id == chosen } ?? cameras.first { c in ["fiets", "voordeur", "deurbel", "doorbell", "front"].contains(where: c.entity_id.contains) } ?? cameras.first
    }
    enum Direction: String, CaseIterable, Sendable { case left, right, up, down }
    /// De knoppen waarmee deze camera draait, als hij dat kan.
    static func motors(_ camera: HAState, _ states: [HAState]) -> [Direction: String] {
        let ids = Set(states.lazy.filter { $0.domain == "button" }.map(\.id))
        var slug = String(camera.entity_id.dropFirst("camera.".count))
        while !slug.isEmpty {
            let found = Direction.allCases.reduce(into: [Direction: String]()) { r, d in let id = "button.\(slug)_move_\(d.rawValue)"; if ids.contains(id) { r[d] = id } }
            if !found.isEmpty { return found }
            guard let cut = slug.lastIndex(of: "_") else { break }
            slug = String(slug[..<cut])
        }
        return [:]
    }
}
extension HAState {
    /// Zonder technische toevoeging, zoals "HD Stream (Direct)".
    var shortName: String {
        let clean = name.replacingOccurrences(of: "(?i)\\s*(hd|sd)?\\s*stream\\s*(\\(direct\\))?|\\s*live-weergave", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? name : clean
    }
}

// MARK: Agenda van vandaag

struct AgendaItem: Identifiable, Equatable, Sendable {
    let title: String
    let start: Date?
    let end: Date?
    let place: String?
    var id: String { "\(title)|\(start?.timeIntervalSince1970 ?? 0)" }
    var isAllDay: Bool { start == nil }
}

// MARK: Eerdere meldingen

struct PastMessage: Identifiable, Equatable, Sendable {
    let date: Date
    let title, text, kind, link: String
    var id: String { "\(date.timeIntervalSince1970)|\(title)" }
    static let separator: Character = "¦"
    static func parse(_ rows: [JSONValue]) -> [PastMessage] {
        rows.compactMap { row in
            guard let when = row["when"]?.text.flatMap(Format.date), let message = row["message"]?.text else { return nil }
            let p = message.split(separator: separator, omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard p.count == 3 else { return nil }
            return PastMessage(date: when, title: row["name"]?.text ?? "HomeHub", text: p[1], kind: p[0], link: p[2])
        }
        .sorted { $0.date > $1.date }
    }
}

// MARK: Aflopende contracten

struct ExpiryHint: Equatable, Sendable { let day: String; let line: String }
enum Expiry {
    private static let words = ["verloopt", "vervalt", "einddatum", "eindigt", "geldig tot", "geldig t/m", "garantie tot", "loopt af", "looptijd tot", "opzeggen voor", "opzegtermijn", "expires", "valid until", "expiry", "contractduur tot", "tot en met"]
    private static let months = ["jan", "feb", "maa", "apr", "mei", "jun", "jul", "aug", "sep", "okt", "nov", "dec"]

    /// Zoekt een datum in de toekomst vlak achter een woord als "geldig tot". Het blijft een voorstel; jij bevestigt.
    static func hint(_ content: String, today: String) -> ExpiryHint? {
        let text = content.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression), lower = text.lowercased()
        for word in words {
            var from = lower.startIndex
            while let hit = lower.range(of: word, range: from..<lower.endIndex) {
                from = hit.upperBound
                let tail = String(lower[hit.upperBound...].prefix(60))
                if let day = date(in: tail), day > today {
                    let line = String(lower[hit.lowerBound...].prefix(70))
                    return ExpiryHint(day: day, line: line.capitalizedFirst)
                }
            }
        }
        return nil
    }
    /// Leest 31-12-2027, 31/12/2027, 2027-12-31 en 31 december 2027.
    static func date(in text: String) -> String? {
        func make(_ y: Int, _ m: Int, _ d: Int) -> String? { (1...12).contains(m) && (1...31).contains(d) && (2000...2100).contains(y) ? String(format: "%04d-%02d-%02d", y, m, d) : nil }
        func groups(_ pattern: String) -> [String]? {
            guard let r = try? NSRegularExpression(pattern: pattern), let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: text).map { String(text[$0]) } }
        }
        if let g = groups("\\b(\\d{4})-(\\d{1,2})-(\\d{1,2})\\b"), g.count == 3 { return make(Int(g[0]) ?? 0, Int(g[1]) ?? 0, Int(g[2]) ?? 0) }
        if let g = groups("\\b(\\d{1,2})[-/.](\\d{1,2})[-/.](\\d{4})\\b"), g.count == 3 { return make(Int(g[2]) ?? 0, Int(g[1]) ?? 0, Int(g[0]) ?? 0) }
        if let g = groups("\\b(\\d{1,2}) ([a-z]{3})[a-z]* (\\d{4})\\b"), g.count == 3 {
            let short = g[1] == "mrt" ? "maa" : g[1] == "may" ? "mei" : g[1] == "oct" ? "okt" : g[1] == "mar" ? "maa" : g[1]
            return months.firstIndex(of: short).flatMap { make(Int(g[2]) ?? 0, $0 + 1, Int(g[0]) ?? 0) }
        }
        return nil
    }
}
extension PaperlessDocument {
    func expiry(_ field: Int?) -> String? { field.flatMap { f in custom_fields?.first { $0.field == f }?.value?.text } }
}

// MARK: Mappen

enum FolderAdvice {
    /// De map waar documenten van dezelfde afzender (of anders dezelfde soort) meestal in staan.
    static func suggest(_ d: PaperlessDocument, _ all: [PaperlessDocument]) -> Int? {
        func usual(_ same: [PaperlessDocument], atLeast: Int) -> Int? {
            let counts = Dictionary(grouping: same.compactMap(\.storage_path), by: { $0 }).mapValues(\.count), total = counts.values.reduce(0, +)
            guard let best = counts.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }), best.value >= atLeast, Double(best.value) / Double(total) > 0.5 else { return nil }
            return best.key
        }
        let others = all.filter { $0.id != d.id }
        if let c = d.correspondent, let hit = usual(others.filter { $0.correspondent == c }, atLeast: 1) { return hit }
        if let t = d.document_type, let hit = usual(others.filter { $0.document_type == t }, atLeast: 2) { return hit }
        return nil
    }
}
