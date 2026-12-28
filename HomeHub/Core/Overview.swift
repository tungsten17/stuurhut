import Foundation

// MARK: Pakketjes uit Home Assistant

struct Parcel: Identifiable, Equatable, Sendable {
    let id, carrier, title, status: String
    let isDelivered, needsPickup: Bool
    let from, to, deliveredAt: Date?

    /// Leest de lijst "parcels" van alle bezorgdiensten. Een pakket dat twee diensten melden, telt één keer.
    static func all(in states: [HAState], now: Date = Date()) -> [Parcel] {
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
                                    isDelivered: delivered, needsPickup: pickup, from: date("planned_from"), to: date("planned_to"), deliveredAt: date("delivered_at"))
                if let old = found[id], old.isDelivered || !delivered { continue }
                found[id] = parcel
            }
        }
        // Bezorgde pakketten zijn alleen vandaag nog interessant.
        return found.values.filter { !$0.isDelivered || ($0.deliveredAt.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false) }
            .sorted { ($0.isDelivered ? 1 : 0, $0.from ?? .distantFuture, $0.id) < ($1.isDelivered ? 1 : 0, $1.from ?? .distantFuture, $1.id) }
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
        case actions, attention, parcels, backups, documents, apps, downloads
        var title: String {
            switch self {
            case .actions: return "Snelknoppen"
            case .attention: return "Aandacht nodig"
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
        layout.parts = known + Part.allCases.filter { !known.contains($0) }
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
