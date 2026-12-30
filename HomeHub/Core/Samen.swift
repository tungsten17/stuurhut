import Foundation

/// Klusjes, voorraad, uitjes en spelletjes, gedeeld met je partner. Draait op je eigen server (`server/samen`).
struct Samen: Sendable {
    let base: URL
    let key: String
    private let name = "Samen"
    init(base: URL, key: String) { self.base = base; self.key = key }

    struct Done: Decodable, Equatable, Sendable { let wie: String; let op: Double; var date: Date { Date(timeIntervalSince1970: op / 1000) } }
    struct Chore: Decodable, Equatable, Identifiable, Sendable {
        let id, naam, icoon, soort, op: String
        let dagen: [Int]?
        let elke, uur, punten: Int?
        let nu: Bool
        let telaat: Int
        let laatst: Done?
        /// "Elke dinsdag en zaterdag", "Elk weekend", "Eén keer per week, op een vrije dag".
        var rhythm: String {
            let names = ["maandag", "dinsdag", "woensdag", "donderdag", "vrijdag", "zaterdag", "zondag"]
            switch soort {
            case "dagen":
                let list = (dagen ?? []).sorted().compactMap { (1...7).contains($0) ? names[$0 - 1] : nil }
                return list.isEmpty ? "Op vaste dagen" : "Elke " + (list.count > 1 ? list.dropLast().joined(separator: ", ") + " en " + list.last! : list[0])
            case "weekend": return "Elk weekend"
            case "vrij": return (elke ?? 7) == 7 ? "Elke week, op een vrije dag" : "Elke \(elke ?? 7) dagen, op een vrije dag"
            default: return elke == 1 ? "Elke dag" : "Elke \(elke ?? 7) dagen"
            }
        }
    }
    struct Turn: Decodable, Equatable, Identifiable, Sendable { let id, klus, naam, wie: String; let op: Double; let punten: Int?; var date: Date { Date(timeIntervalSince1970: op / 1000) } }
    struct Score: Decodable, Equatable, Sendable { let klusjes, stappen, punten: Int }
    struct Week: Decodable, Equatable, Sendable { let van: String; let m, a: Score; let winnaar: String? }
    struct Match: Decodable, Equatable, Sendable { let deze, vorige: Week; let kiezer: String? }
    struct Count: Decodable, Equatable, Identifiable, Sendable { let id, titel, icoon, op: String; let nog: Int }
    struct Stock: Decodable, Equatable, Identifiable, Sendable {
        let id, naam: String
        let code, merk, houdbaar, plek: String?
        let aantal: Int
        func days(_ now: Date = Date(), calendar: Calendar = .current) -> Int? {
            houdbaar.flatMap { Samen.day($0, calendar) }.flatMap { calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: $0).day }
        }
        func expiry(_ now: Date = Date()) -> String? { days(now).map { $0 < 0 ? ($0 == -1 ? "Gisteren over datum" : "\(-$0) dagen over datum") : $0 == 0 ? "Vandaag opmaken" : $0 == 1 ? "Morgen over datum" : $0 < 14 ? "Nog \($0) dagen goed" : "Goed tot \(Format.day(Samen.day(houdbaar ?? "") ?? now).lowercased())" } }
    }
    struct Deed: Decodable, Equatable, Identifiable, Sendable { let op: Double; let tekst: String; var id: Double { op }; var date: Date { Date(timeIntervalSince1970: op / 1000) } }
    struct Next: Decodable, Equatable, Sendable { let naam: String; let km: Int }
    struct Stop: Decodable, Equatable, Identifiable, Sendable { let naam: String; let km: Double; var id: String { naam } }
    struct Journey: Decodable, Equatable, Sendable { let km, totaal: Double; let laatst: String; let volgende: Next?; let route: [Stop] }
    struct Outing: Decodable, Equatable, Identifiable, Sendable { let id, naam: String; let geweest, link, adres, notitie: String? }
    struct Pin: Decodable, Equatable, Sendable { let ingesteld: Bool }
    struct Outcome: Decodable, Equatable, Sendable { let goed: [String] }
    struct State: Decodable, Equatable, Sendable {
        let titel, vandaag: String
        let namen: [String: String]?
        let klusjes: [Chore]
        let gedaan: [Turn]
        let wedstrijd: Match
        let aftellen: [Count]
        let uitjes: [Outing]
        let verslag: [Deed]
        let verslagtekst: String?
        let voorraad: [Stock]
        let reis: Journey
        let pin: Pin?
        let spelcode: String?
        let uitslagen: [Outcome]?
        var open: [Chore] { klusjes.filter(\.nu) }
        func who(_ w: String) -> String { namen?[w] ?? (w == "m" ? "Jij" : "De ander") }
        /// Wat deze week al gedaan is, en wat er tot en met zondag nog komt.
        func upcoming(within days: Int) -> [Chore] { let last = Samen.text(Calendar.current.date(byAdding: .day, value: days, to: Samen.day(vandaag) ?? Date()) ?? Date()); return klusjes.filter { $0.op <= last } }
    }
    struct Product: Decodable, Equatable, Sendable { let code, naam: String; let merk: String?; let dagen: Int? }
    struct Spot: Codable, Equatable, Identifiable, Sendable {
        let op: Double; var tot: Double?; let lat, lon: Double; var naam: String?
        var id: Double { op }
        var date: Date { Date(timeIntervalSince1970: op / 1000) }
        var end: Date? { tot.map { Date(timeIntervalSince1970: $0 / 1000) } }
    }

    static func day(_ text: String, _ calendar: Calendar = .current) -> Date? {
        let p = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }
    static func text(_ date: Date, _ calendar: Calendar = .current) -> String { Mealie.day(date, calendar: calendar) }

    private func call(_ path: String, query: [(String, String)] = [], body: [String: JSONValue]? = nil, timeout: TimeInterval = 20) async throws -> Data {
        try await HTTP.send(name, base, path, query: query, method: body == nil ? "GET" : "POST", headers: ["Authorization": "Bearer \(key)"], body: body.map(HTTP.json), type: body == nil ? nil : "application/json", timeout: timeout)
    }
    func state() async throws -> State { try HTTP.decode(name, try await call("/api/alles", timeout: 45)) }
    /// Doet iets en geeft de nieuwe stand terug.
    @discardableResult func act(_ action: String, _ data: [String: JSONValue] = [:]) async throws -> State {
        struct Reply: Decodable { let alles: State }
        let reply: Reply = try HTTP.decode(name, try await call("/api/doe", body: data.merging(["actie": .string(action)]) { a, _ in a }))
        return reply.alles
    }
    func product(_ code: String) async throws -> Product { try HTTP.decode(name, try await call("/api/product", query: [("code", code)])) }
    /// Een link die twee minuten werkt en de webapp opent als jou.
    func page() async throws -> URL {
        struct Reply: Decodable { let pad: String }
        let reply: Reply = try HTTP.decode(name, try await call("/api/link"))
        guard let url = URL(string: reply.pad, relativeTo: base)?.absoluteURL else { throw ServiceError.unreadable(name) }
        return url
    }
    func diary(from: Date, to: Date) async throws -> [Spot] {
        struct Reply: Decodable { let punten: [Spot] }
        let reply: Reply = try HTTP.decode(name, try await call("/api/dagboek", query: [("van", "\(Int(from.timeIntervalSince1970 * 1000))"), ("tot", "\(Int(to.timeIntervalSince1970 * 1000))")]))
        return reply.punten
    }
    func write(_ spots: [Spot]) async throws {
        _ = try await call("/api/dagboek", body: ["punten": .array(spots.map { s in
            var row: [String: JSONValue] = ["op": .number(s.op), "lat": .number(s.lat), "lon": .number(s.lon), "naam": .string(s.naam ?? "")]
            if let end = s.tot { row["tot"] = .number(end) }
            return .object(row)
        })])
    }
    func copy(_ data: Data, _ id: Int) async throws { _ = try await HTTP.send(name, base, "/api/kopie", query: [("id", "\(id)")], method: "POST", headers: ["Authorization": "Bearer \(key)"], body: data, type: "application/octet-stream", timeout: 60) }
    func eraseDiary() async throws { _ = try await call("/api/dagboek", body: ["wis": .string("alles")]) }
}
