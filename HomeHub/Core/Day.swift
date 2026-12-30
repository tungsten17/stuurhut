import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: Rooster per maand

enum Shift: String, CaseIterable, Sendable {
    case balie = "Balie", phone = "Telefoon", serviceNow = "ServiceNow", watch = "Wacht", other = "Werk"
    /// "ICT SK | ICT_TelefoonThuis" wordt Telefoon.
    static func of(_ title: String) -> Shift {
        let t = title.lowercased()
        if t.contains("wacht") || t.contains("piket") { return .watch }
        if t.contains("telefoon") { return .phone }
        if t.contains("servicenow") { return .serviceNow }
        return t.contains("balie") ? .balie : .other
    }
    /// Maakt van "Thuis | ICT_Balie" gewoon "Thuiswerk: Balie". Andere afspraken blijven zoals ze zijn.
    static func plain(_ title: String) -> String { title.contains(" | ") && title.range(of: "ICT_|Balie", options: .regularExpression) != nil ? "\(isHome(title) ? "Thuiswerk" : "Kantoor"): \(of(title).rawValue)" : title }
    static func isHome(_ title: String) -> Bool { title.lowercased().contains("thuis") }
}
struct WorkDay: Identifiable, Equatable, Sendable {
    let title: String
    let start, end: Date
    var id: Date { start }
    var shift: Shift { Shift.of(title) }
    var isHome: Bool { Shift.isHome(title) }
    var isLong: Bool { end.timeIntervalSince(start) > 9 * 3600 }
}
struct RosterMonth: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case work(WorkDay), free, unknown }
    struct Day: Identifiable, Equatable, Sendable { let date: Date; let kind: Kind; var id: Date { date } }
    let first: Date
    /// Lege plekken voor de eerste dag, met maandag vooraan.
    let blanks: Int
    let days: [Day]
    /// `published` is de laatste dag die op het rooster staat. Wat daarna komt is nog niet bekend, en dus niet vanzelf vrij.
    init(_ month: Date, _ work: [WorkDay], published: Date?, calendar: Calendar = .current) {
        first = calendar.dateInterval(of: .month, for: month)?.start ?? month
        blanks = (calendar.component(.weekday, from: first) + 5) % 7
        let start = first
        days = (calendar.range(of: .day, in: .month, for: month) ?? 1..<2).compactMap { n in
            guard let date = calendar.date(byAdding: .day, value: n - 1, to: start) else { return nil }
            if let hit = work.first(where: { calendar.isDate($0.start, inSameDayAs: date) }) { return Day(date: date, kind: .work(hit)) }
            return Day(date: date, kind: published.map { date <= $0 } ?? false ? .free : .unknown)
        }
    }
    func count(_ test: (WorkDay) -> Bool) -> Int { days.filter { if case .work(let w) = $0.kind { return test(w) } else { return false } }.count }
}
extension HomePick {
    static func roster(_ states: [HAState]) -> HAState? { states.first { $0.id == "calendar.rooster" } ?? states.first { $0.domain == "calendar" && ["rooster", "roster", "dienst"].contains(where: $0.entity_id.contains) } }
}
extension HomeAssistant {
    private struct WorkRow: Decodable {
        struct Moment: Decodable { let dateTime: String? }
        let summary: String?
        let start, end: Moment?
    }
    func work(_ calendar: String, from: Date, to: Date) async throws -> [WorkDay] {
        let iso = ISO8601DateFormatter()
        let rows: [WorkRow] = try HTTP.decode(name, try await call("/calendars/\(HTTP.encode(calendar))?start=\(HTTP.encode(iso.string(from: from)))&end=\(HTTP.encode(iso.string(from: to)))"))
        return rows.compactMap { r in
            guard let start = r.start?.dateTime.flatMap(Format.date), let end = r.end?.dateTime.flatMap(Format.date) else { return nil }
            return WorkDay(title: r.summary ?? "", start: start, end: end)
        }
        .sorted { $0.start < $1.start }
    }
}

// MARK: Vertrekken

struct Departure: Identifiable, Equatable, Sendable {
    let line, goal: String
    let isTrain: Bool
    let time, planned: Date
    var platform: String?
    var note: String?
    var id: String { "\(line)\(goal)\(planned.timeIntervalSince1970)" }
    var delay: Int { max(0, Int((time.timeIntervalSince(planned) / 60).rounded())) }
    func minutes(_ now: Date) -> Int { Int((time.timeIntervalSince(now) / 60).rounded(.down)) }

    /// Bussen en trams per lijn, met wat er nog komt.
    static func lines(_ states: [HAState], now: Date = Date()) -> [(title: String, stop: String, all: [Departure])] {
        var found: [String: (String, String, [Departure])] = [:]
        for s in states where s.domain == "sensor" {
            guard let line = s.attributes["line_number"].flatMap(word), let time = s.attributes["expected_departure"]?.text.flatMap(Format.date) ?? Format.date(s.state), time > now.addingTimeInterval(-30) else { continue }
            let goal = s.attributes["destination"]?.text ?? "", stop = s.attributes["stop_name"]?.text ?? ""
            let d = Departure(line: "Bus \(line)", goal: goal, isTrain: false, time: time, planned: s.attributes["scheduled_departure"]?.text.flatMap(Format.date) ?? time)
            let key = "\(line)|\(goal)|\(stop)"
            var row = found[key] ?? ("Bus \(line) naar \(goal)", stop, [])
            if !row.2.contains(d) { row.2.append(d) }
            found[key] = row
        }
        return found.sorted { $0.key < $1.key }.map { ($0.value.0, $0.value.1.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? "", $0.value.2.sorted { $0.time < $1.time }) }
    }
    private static func word(_ v: JSONValue) -> String? { if case .number(let n) = v { return "\(Int(n))" } else { return v.text.flatMap { $0.isEmpty ? nil : $0 } } }

    /// De trein van je woon-werkroute.
    static func train(_ states: [HAState], now: Date = Date(), calendar: Calendar = .current) -> [Departure] {
        guard let s = states.first(where: { $0.attributes["departure_time_planned"]?.text != nil }), s.isAvailable else { return [] }
        func at(_ key: String) -> Date? {
            guard let p = s.attributes[key]?.text?.split(separator: ":").compactMap({ Int($0) }), p.count >= 2, let d = calendar.date(bySettingHour: p[0], minute: p[1], second: 0, of: now) else { return nil }
            return d < now.addingTimeInterval(-6 * 3600) ? d.addingTimeInterval(86400) : d
        }
        var goal = ""
        if case .array(let r)? = s.attributes["route"] { goal = r.last?.text ?? "" }
        var all: [Departure] = []
        if let planned = at("departure_time_planned") {
            var note: String?
            switch s.attributes["status"]?.text?.lowercased() { case "cancelled", "canceled": note = "Rijdt niet"; case "disruption", "maintenance": note = "Let op, er is iets aan de hand"; default: break }
            all.append(Departure(line: "Trein", goal: goal, isTrain: true, time: at("departure_time_actual") ?? planned, planned: planned, platform: s.attributes["departure_platform_actual"]?.text ?? s.attributes["departure_platform_planned"]?.text, note: note))
        }
        if let next = at("next") { all.append(Departure(line: "Trein", goal: goal, isTrain: true, time: next, planned: next)) }
        return all.filter { $0.time > now.addingTimeInterval(-60) }
    }
}

// MARK: Regen op het moment dat je gaat

struct RainPoint: Equatable, Identifiable, Sendable { let date: Date; let amount: Double; var id: Date { date } }
enum Rain {
    /// Buienradar geeft per vijf minuten een regel als "087|14:35".
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> [RainPoint] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let p = line.split(separator: "|"), t = p.last?.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? []
            guard p.count == 2, let v = Double(p[0]), t.count == 2, var d = calendar.date(bySettingHour: t[0], minute: t[1], second: 0, of: now) else { return nil }
            if d < now.addingTimeInterval(-12 * 3600) { d.addTimeInterval(86400) } else if d > now.addingTimeInterval(12 * 3600) { d.addTimeInterval(-86400) }
            return RainPoint(date: d, amount: v < 77 ? 0 : pow(10, (v - 109) / 32))
        }
    }
    static func word(_ mm: Double) -> String { mm < 0.1 ? "Droog" : mm < 1 ? "Lichte regen" : mm < 4 ? "Regen" : "Zware regen" }
    /// Het weer in de tien minuten rond een vertrek.
    static func at(_ date: Date, _ points: [RainPoint]) -> Double? {
        let near = points.filter { abs($0.date.timeIntervalSince(date)) <= 360 }
        return near.map(\.amount).max()
    }
    static func text(_ points: [RainPoint], now: Date = Date()) -> String {
        let ahead = points.filter { $0.date > now.addingTimeInterval(-240) }
        guard !ahead.isEmpty else { return "" }
        if let first = ahead.first, first.amount >= 0.1 {
            guard let dry = ahead.first(where: { $0.amount < 0.1 }) else { return "Het blijft de komende tijd regenen." }
            return "Het regent, droog rond \(clock(dry.date))."
        }
        guard let wet = ahead.first(where: { $0.amount >= 0.1 }) else { return "Het blijft de komende twee uur droog." }
        return "Nu droog, regen vanaf \(clock(wet.date))."
    }
    private static func clock(_ d: Date) -> String { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) }
    /// De plek van je huis, grof afgerond op ongeveer een kilometer.
    static func load(_ home: HAState?) async throws -> [RainPoint] {
        guard let lat = home?.number("latitude"), let lon = home?.number("longitude"), let base = URL(string: "https://gpsgadget.buienradar.nl") else { return [] }
        let data = try await HTTP.send("Buienradar", base, "/data/raintext", query: [("lat", String(format: "%.2f", lat)), ("lon", String(format: "%.2f", lon))])
        return parse(String(decoding: data, as: UTF8.self))
    }
}

// MARK: 112

struct Alarm: Identifiable, Equatable, Sendable {
    let id: Int
    let service, text, place: String
    let isUrgent: Bool
    let date: Date
    let distance: Double?
    let link: URL?
    static func all(_ states: [HAState]) -> [Alarm] {
        guard let s = states.first(where: { $0.attributes["meldingen"] != nil && $0.entity_id.contains("112") }), case .array(let rows)? = s.attributes["meldingen"] else { return [] }
        return rows.compactMap { r in
            guard case .number(let id)? = r["id"], let date = r["tijd"]?.text.flatMap(Format.date) else { return nil }
            var urgent = false, km: Double?
            if case .bool(let b)? = r["spoed"] { urgent = b }
            if case .number(let n)? = r["afstand_km"] { km = n }
            return Alarm(id: Int(id), service: r["dienst"]?.text ?? "", text: r["tekst"]?.text ?? "", place: [r["straat"]?.text, r["plaats"]?.text].compactMap { $0 }.joined(separator: ", "), isUrgent: urgent, date: date, distance: km, link: r["url"]?.text.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil })
        }
        .sorted { $0.date > $1.date }
    }
    var title: String { ["ambulance": "Ambulance", "brandweer": "Brandweer", "politie": "Politie"][service.lowercased()] ?? (service.isEmpty ? "Melding" : service.capitalizedFirst) }
    var icon: String { switch service.lowercased() { case "ambulance": return "cross.case"; case "brandweer": return "flame"; case "politie": return "shield"; default: return "light.beacon.max" } }
    static func national(_ states: [HAState]) -> HAState? { states.first { $0.domain == "binary_sensor" && $0.entity_id.contains("nl_alert") } }
}

// MARK: Post en verzonden pakketten

struct Letter: Identifiable, Equatable, Hashable, Sendable {
    let id, title: String
    let day: String
    let isUnread: Bool
    static func all(_ states: [HAState]) -> [Letter] {
        states.filter { $0.domain == "image" && $0.entity_id.contains("postnl") && $0.entity_id.contains("brief") && $0.isAvailable }.map { s in
            var unread = false
            if case .bool(let b)? = s.attributes["unread"] { unread = b }
            return Letter(id: s.id, title: s.attributes["title"]?.text ?? s.name, day: s.attributes["date"]?.text ?? String(s.state.prefix(10)), isUnread: unread)
        }
        .sorted { ($0.day, $0.id) > ($1.day, $1.id) }
    }
}
extension HomeAssistant { func image(_ entity: String) async throws -> Data { try await call("/image_proxy/\(HTTP.encode(entity))", timeout: 25) } }

struct Sent: Identifiable, Equatable, Sendable {
    let id, carrier, receiver, status: String
    let isReturn, isDelivered: Bool
    let deliveredAt: Date?
    let link: URL?
    /// Pakketten die je zelf hebt verstuurd of teruggestuurd.
    static func all(_ states: [HAState]) -> [Sent] {
        var found: [String: Sent] = [:]
        for s in states where s.domain == "sensor" && (s.entity_id.contains("uitgaande") || s.entity_id.contains("outgoing")) {
            guard case .array(let list)? = s.attributes["parcels"] else { continue }
            for p in list {
                guard let id = p["barcode"]?.text else { continue }
                let raw = p["raw_status"]?.text ?? "", status = p["status"]?.text ?? "", to = p["receiver"]?.text ?? "Onbekend"
                var done = false
                if case .bool(let b)? = p["delivered"] { done = b }
                let isReturn = (raw + status).lowercased().contains("return") || to.lowercased().contains("retour")
                let label = done ? "Aangekomen" : ["registered": "Aangemeld, nog niet ingeleverd", "in_transit": "Onderweg", "returning": "Onderweg terug", "returned": "Terug bij de winkel", "out_for_delivery": "Wordt vandaag bezorgd", "ready_for_pickup": "Ligt klaar", "problem": "Er is iets mis"][status] ?? "Onderweg"
                if found[id]?.isDelivered == true { continue }
                found[id] = Sent(id: id, carrier: p["carrier"]?.text ?? "", receiver: clean(to), status: label, isReturn: isReturn, isDelivered: done, deliveredAt: p["delivered_at"]?.text.flatMap(Format.date), link: p["url"]?.text.flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil })
            }
        }
        return found.values.sorted { ($0.isDelivered ? 1 : 0, $0.receiver, $0.id) < ($1.isDelivered ? 1 : 0, $1.receiver, $1.id) }
    }
    /// "zooplus.nl Retouren - Katoen Natie Building 46" wordt "zooplus.nl".
    static func clean(_ name: String) -> String {
        let short = name.replacingOccurrences(of: "(?i)\\s*(retour(en|afdeling)?|returns?)\\b.*$", with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " -,"))
        return (short.isEmpty ? name : short).capitalizedFirst
    }
}

// MARK: Boodschappen

struct Offer: Identifiable, Equatable, Hashable, Decodable, Sendable {
    let title: String
    let store, deal_text, category, url, image, size, match: String?
    let price_now, price_was: Double?
    var id: String { "\(title)|\(url ?? "")" }
    var link: URL? { url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }
    /// "2 voor 12.00 · 2 voor 12.00" wordt "2 voor 12,00".
    var deal: String? { deal_text.map { ($0.components(separatedBy: " · ").first ?? $0).replacingOccurrences(of: "(\\d)\\.(\\d{2})\\b", with: "$1,$2", options: .regularExpression) } }
    var price: String {
        [price_now.map(Self.euro), price_was.map { "was \(Self.euro($0))" }].compactMap { $0 }.joined(separator: ", ")
    }
    static func euro(_ v: Double) -> String { "€ " + String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }

    /// Aanbiedingen die passen bij je lijst of je vaste zoekwoorden, zoals Home Assistant ze vond.
    static func matched(_ states: [HAState], _ end: String) -> [Offer] {
        guard let s = states.first(where: { $0.entity_id.hasPrefix("sensor.aanbiedingen") && $0.entity_id.hasSuffix(end) }), let deals = s.attributes["deals"], let data = try? JSONEncoder().encode(deals) else { return [] }
        return (try? JSONDecoder().decode([Offer].self, from: data)) ?? []
    }
    private struct Page: Decodable { let deals: [Offer] }
    /// Alle aanbiedingen van deze week bij Albert Heijn.
    static func all(store: String = "Albert Heijn") async throws -> [Offer] {
        guard let base = URL(string: "https://siebekoo.github.io") else { return [] }
        let data = try await HTTP.send("Aanbiedingen", base, "/bonusscanner/deals.json", timeout: 30)
        if let list = try? JSONDecoder().decode([Offer].self, from: data) { return list.filter { $0.store == store } }
        let page: Page = try HTTP.decode("Aanbiedingen", data)
        return page.deals.filter { $0.store == store }
    }
}

/// Producten die je vaker bestelt. De app leert ze van wat er in je winkelwagen staat.
struct Regular: Codable, Identifiable, Equatable, Sendable {
    static let key = "regularProducts"
    let name: String
    var count: Int
    var last: Date
    var isPinned = false
    var id: String { name }
    /// "Halfvolle melk 1 L (2 stuks)" wordt "Halfvolle melk 1 L".
    static func clean(_ text: String) -> String { text.replacingOccurrences(of: "\\s*\\(\\d+\\s*(stuks?|x)\\)\\s*$", with: "", options: [.regularExpression, .caseInsensitive]) }
    static func load(_ text: String) -> [Regular] { (try? JSONDecoder().decode([Regular].self, from: Data(text.utf8))) ?? [] }
    static func save(_ list: [Regular]) -> String { (try? JSONEncoder().encode(list)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    /// Telt een product hooguit één keer per drie dagen, want zo lang kan het in de wagen staan.
    static func learn(_ old: [Regular], _ cart: [String], now: Date = Date()) -> [Regular] {
        var list = old
        for name in Set(cart.map(clean)) where !name.isEmpty {
            if let i = list.firstIndex(where: { $0.name == name }) { if now.timeIntervalSince(list[i].last) > 3 * 86400 { list[i].count += 1; list[i].last = now } }
            else { list.append(Regular(name: name, count: 1, last: now)) }
        }
        return Array(list.sorted { ($0.isPinned ? 0 : 1, -$0.count, $0.name) < ($1.isPinned ? 0 : 1, -$1.count, $1.name) }.prefix(120))
    }
}

struct PicnicDelivery: Equatable, Sendable {
    let from: Date
    let to: Date?
    /// Of de bezorger zelf al een nauwkeurige tijd heeft gegeven.
    let isExact: Bool
    static func next(_ states: [HAState], now: Date = Date()) -> PicnicDelivery? {
        func at(_ word: String) -> Date? { states.first { $0.entity_id.hasPrefix("sensor.picnic") && $0.entity_id.contains(word) }.flatMap { Format.date($0.state) } }
        func open(_ d: PicnicDelivery) -> PicnicDelivery? { (d.to ?? d.from.addingTimeInterval(1800)) > now ? d : nil }
        if let exact = at("estimated_arrival") ?? at("verwachte_aankomst") { if let d = open(PicnicDelivery(from: exact, to: nil, isExact: true)) { return d } }
        if let from = at("verwacht_begin") { if let d = open(PicnicDelivery(from: from, to: at("verwacht_einde"), isExact: true)) { return d } }
        if let from = at("begin_van_het_tijdslot_van_de_volgende") { return open(PicnicDelivery(from: from, to: at("einde_van_het_tijdslot_van_de_volgende"), isExact: false)) }
        return nil
    }
}

// MARK: Herinneringen

struct Spoken: Equatable, Sendable { let title: String; let date: Date?; let hasTime: Bool }
enum ReminderText {
    private static let numbers = ["een": 1, "één": 1, "twee": 2, "drie": 3, "vier": 4, "vijf": 5, "zes": 6, "zeven": 7, "acht": 8, "negen": 9, "tien": 10, "elf": 11, "twaalf": 12]
    private static let days = ["zondag": 1, "maandag": 2, "dinsdag": 3, "woensdag": 4, "donderdag": 5, "vrijdag": 6, "zaterdag": 7]
    /// Haalt dag en tijd uit een zin als "Morgen om half tien de tandarts bellen".
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Spoken {
        var rest = " " + text.trimmingCharacters(in: .whitespacesAndNewlines) + " "
        func take(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "(?i)(?<=\\s)" + pattern + "(?=[\\s.,!?])"), let m = re.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)), let whole = Range(m.range, in: rest) else { return nil }
            let parts = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: rest).map { String(rest[$0]).lowercased() } ?? "" }
            rest.replaceSubrange(whole, with: "")
            return parts
        }
        let word = "(\\d{1,2}|" + numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
        func value(_ s: String) -> Int? { Int(s) ?? numbers[s] }
        var hour: Int?, minute = 0, isPlain = false
        var date: Date?, offset: TimeInterval?
        if let p = take("over " + word + " (minuut|minuten|uur|uren|dag|dagen|week|weken)"), let n = value(p[1]) {
            let unit = p[2]
            if unit.hasPrefix("min") { offset = Double(n) * 60 } else if unit.hasPrefix("u") { offset = Double(n) * 3600 } else { date = calendar.date(byAdding: .day, value: unit.hasPrefix("w") ? n * 7 : n, to: now) }
        } else if take("over een half uur") != nil || take("over een halfuur") != nil { offset = 1800 }
        if let offset { return Spoken(title: tidy(rest), date: now.addingTimeInterval(offset), hasTime: true) }
        if let p = take("(?:om )?(\\d{1,2})[:.](\\d{2})(?: uur)?"), let h = Int(p[1]), let m = Int(p[2]), h < 24, m < 60 { hour = h; minute = m }
        else if let p = take("(?:om )?half " + word), let h = value(p[1]) { hour = (h + 23) % 24; minute = 30; isPlain = true }
        else if let p = take("(?:om )?kwart (over|voor) " + word), let h = value(p[2]) { hour = p[1] == "over" ? h : (h + 23) % 24; minute = p[1] == "over" ? 15 : 45; isPlain = true }
        else if let p = take("om " + word + "(?: uur)?") ?? take(word + " uur"), let h = value(p[1]), h < 24 { hour = h; isPlain = h <= 12 }
        let part = take("(?:'s |in de )?(ochtends|morgens|middags|avonds|ochtend|middag|avond)")?[1]
        if take("overmorgen") != nil { date = calendar.date(byAdding: .day, value: 2, to: now) }
        else if take("vanavond") != nil { date = now; if let h = hour, h < 12 { hour = h + 12 } else if hour == nil { hour = 19 }; isPlain = false }
        else if take("vanmiddag") != nil { date = now; if let h = hour, h < 7 { hour = h + 12 } else if hour == nil { hour = 14 }; isPlain = false }
        else if take("vandaag") != nil { date = now }
        else if let p = take("morgen(ochtend|middag|avond)?") {
            date = calendar.date(byAdding: .day, value: 1, to: now)
            if hour == nil, !p[1].isEmpty { hour = ["ochtend": 9, "middag": 14, "avond": 19][p[1]] } else if let h = hour, h < 12, p[1] == "avond" || (p[1] == "middag" && h < 7) { hour = h + 12 }
            if !p[1].isEmpty { isPlain = false }
        } else if let p = take("(?:op |aanstaande |volgende |komende )*(" + days.keys.joined(separator: "|") + ")"), let goal = days[p[1]] {
            var ahead = (goal - calendar.component(.weekday, from: now) + 7) % 7
            if ahead == 0 { ahead = 7 }
            date = calendar.date(byAdding: .day, value: ahead, to: now)
        }
        if let part {
            isPlain = false
            if let h = hour { if part.contains("avond") && h < 12 { hour = h + 12 } else if part.contains("middag") && h < 7 { hour = h + 12 } }
            else { hour = part.contains("avond") ? 19 : part.contains("middag") ? 14 : 9; if date == nil { date = now } }
        }
        guard let h = hour else { return Spoken(title: tidy(rest), date: date.map { calendar.startOfDay(for: $0) }, hasTime: false) }
        let hadDay = date != nil
        guard var when = calendar.date(bySettingHour: h, minute: minute, second: 0, of: date ?? now) else { return Spoken(title: tidy(rest), date: date, hasTime: false) }
        // "Om drie uur" is overdag, niet midden in de nacht.
        if isPlain && h < 7, let later = calendar.date(byAdding: .hour, value: 12, to: when) { when = later }
        if !hadDay && when <= now {
            if isPlain, h < 12, let later = calendar.date(byAdding: .hour, value: 12, to: when), calendar.isDate(later, inSameDayAs: now), later > now { when = later } else { when = calendar.date(byAdding: .day, value: 1, to: when) ?? when }
        }
        return Spoken(title: tidy(rest), date: when, hasTime: true)
    }
    private static func tidy(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        t = t.replacingOccurrences(of: "(?i)^(herinner me er ?aan|herinner me|help me onthouden)( dat| om| aan)?( ik)?( te)? ", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+([.,!?])", with: "$1", options: .regularExpression)
        return t.capitalizedFirst
    }
}
struct HouseTask: Decodable, Identifiable, Equatable, Sendable {
    let uid: String?
    let summary: String
    let status, due: String?
    var id: String { uid ?? summary }
    var isDone: Bool { status == "completed" }
    var date: Date? { due.flatMap { d in d.count == 10 ? Self.day(d) : Format.date(d) } }
    var hasTime: Bool { (due?.count ?? 0) > 10 }
    private static func day(_ text: String) -> Date? { let p = text.split(separator: "-").compactMap { Int($0) }; return p.count == 3 ? Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil }
}
extension HomePick {
    static func reminders(_ states: [HAState]) -> HAState? { states.first { $0.id == "todo.homehub_herinneringen" } }
}
extension HomeAssistant {
    func reminders(_ list: String) async throws -> [HouseTask] {
        let reply = try await ask("todo", "get_items", ["entity_id": .string(list), "status": .array([.string("needs_action"), .string("completed")])])
        let all: [HouseTask] = try HTTP.decode(name, try JSONEncoder().encode(reply[list]?["items"] ?? .array([])))
        return all.sorted { ($0.date ?? .distantFuture, $0.summary) < ($1.date ?? .distantFuture, $1.summary) }
    }
    func addReminder(_ list: String, _ title: String, _ date: Date?, hasTime: Bool, calendar: Calendar = .current) async throws {
        var data: [String: JSONValue] = ["entity_id": .string(list), "item": .string(title)]
        if let date {
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date), day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            if hasTime { data["due_datetime"] = .string(day + String(format: " %02d:%02d:00", c.hour ?? 0, c.minute ?? 0)) } else { data["due_date"] = .string(day) }
        }
        try await service("todo", "add_item", data: data)
    }
}
