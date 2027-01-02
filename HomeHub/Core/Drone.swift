import Foundation

/// Kun je nu vliegen? Rekent met de grenzen van de DJI Neo 2, volgens DJI zelf.
enum Drone {
    static let name = "DJI Neo 2"
    /// Maximale wind volgens DJI, in meter per seconde (windkracht 5).
    static let maxWind = 10.7
    static let careful = 8.0
    static let cold = -10.0, hot = 40.0
    static let minutes = 19

    enum Verdict: Int, Comparable, Sendable {
        case good, careful, no
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        var title: String { switch self { case .good: "Ja, prima"; case .careful: "Kan, maar let op"; case .no: "Nee, liever niet" } }
    }
    struct Hour: Equatable, Identifiable, Sendable {
        let date: Date
        /// Wind op 10 en 80 meter, en de stoten, in meter per seconde.
        let wind, high, gusts, temp, rain: Double
        let chance: Int, code: Int, from: Int
        /// Zicht in meters.
        let sight: Double?
        let isDay: Bool
        var kp: Double?
        var id: Date { date }
        var found: [(Verdict, String)] {
            var all: [(Verdict, String)] = []
            func add(_ v: Verdict, _ t: String) { all.append((v, t)) }
            if code >= 95 { add(.no, "Onweer") }
            if gusts > Drone.maxWind { add(.no, "Windstoten van \(Drone.speed(gusts)), meer dan de Neo 2 aankan") }
            else if wind > Drone.maxWind { add(.no, "Te veel wind") }
            else if gusts > Drone.careful { add(.careful, "Windstoten van \(Drone.speed(gusts))") }
            if high > Drone.maxWind, gusts <= Drone.maxWind { add(.careful, "Hoger waait het te hard, blijf laag") }
            if rain >= 0.1 { add(.no, code >= 71 && code <= 86 && !(80...82).contains(code) ? "Sneeuw" : "Regen. De Neo 2 kan daar niet tegen") }
            else if chance >= 40 { add(.careful, "\(chance)% kans op regen") }
            if code == 45 || code == 48 { add(.no, "Mist. Je moet hem kunnen blijven zien") }
            else if let sight, sight < 1000 { add(.no, "Te weinig zicht") }
            else if let sight, sight < 3000 { add(.careful, "Matig zicht") }
            if temp < Drone.cold || temp > Drone.hot { add(.no, temp < 0 ? "Te koud" : "Te warm") }
            else if temp < 5 { add(.careful, temp <= 1 ? "Rond het vriespunt: kans op ijs en een kortere accu" : "Koud, dus de accu gaat korter mee") }
            if !isDay { add(.careful, "Donker. Dan is een groen knipperlicht verplicht") }
            if let kp, kp >= 7 { add(.no, "Zware magnetische storm, de gps kan uitvallen") } else if let kp, kp >= 5 { add(.careful, "Magnetische storm, de gps kan afwijken") }
            return all.sorted { $0.0 > $1.0 }
        }
        /// Een cijfer van 1 tot 10. Zolang er iets verboden of gevaarlijk is, blijft het een onvoldoende.
        var score: Int {
            let all: [(Verdict, String)] = found
            let warnings = Double(all.filter { $0.0 == .careful }.count), stops = Double(all.filter { $0.0 == .no }.count)
            var raw: Double = 10.4
            raw -= gusts / Drone.maxWind * 3.5
            raw -= Double(chance) / 50
            raw -= warnings * 0.8
            raw -= stops * 2
            let n = Int(raw.rounded())
            switch verdict { case .good: return min(max(n, 7), 10); case .careful: return min(max(n, 4), 6); case .no: return min(max(n - 3, 1), 3) }
        }
        var verdict: Verdict { found.map(\.0).max() ?? .good }
        var reasons: [String] { found.map(\.1) }
    }
    static func speed(_ ms: Double) -> String { "\(Int((ms * 3.6).rounded())) km/u" }
    /// Windkracht volgens Beaufort.
    static func force(_ ms: Double) -> Int { [0.3, 1.6, 3.4, 5.5, 8, 10.8, 13.9, 17.2, 20.8, 24.5, 28.5, 32.7].firstIndex { ms < $0 } ?? 12 }
    static func compass(_ degrees: Int) -> String { ["noord", "noordoost", "oost", "zuidoost", "zuid", "zuidwest", "west", "noordwest"][(Int((Double(degrees) / 45).rounded()) % 8 + 8) % 8] }

    static func weather(lat: Double, lon: Double) -> URL {
        // Op twee cijfers afgerond, ongeveer een kilometer. Precies genoeg voor het weer.
        URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(String(format: "%.2f", lat))&longitude=\(String(format: "%.2f", lon))&hourly=temperature_2m,precipitation,precipitation_probability,weather_code,visibility,wind_speed_10m,wind_speed_80m,wind_gusts_10m,wind_direction_10m,is_day&wind_speed_unit=ms&timeformat=unixtime&timezone=auto&forecast_days=3")!
    }
    static let magnetic = URL(string: "https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json")!

    static func hours(_ data: Data, kp: [(Date, Double)] = []) -> [Hour] {
        guard let h = (try? JSONDecoder().decode(JSONValue.self, from: data))?["hourly"], case .array(let times)? = h["time"] else { return [] }
        func row(_ key: String) -> [Double?] { guard case .array(let l)? = h[key] else { return [] }; return l.map(\.double) }
        let t = row("temperature_2m"), r = row("precipitation"), p = row("precipitation_probability"), c = row("weather_code"), v = row("visibility"), w = row("wind_speed_10m"), hi = row("wind_speed_80m"), g = row("wind_gusts_10m"), d = row("wind_direction_10m"), day = row("is_day")
        func at(_ l: [Double?], _ i: Int) -> Double? { l.indices.contains(i) ? l[i] : nil }
        return times.enumerated().compactMap { i, x in
            guard let s = x.double, let wind = at(w, i), let gusts = at(g, i), let temp = at(t, i) else { return nil }
            let date = Date(timeIntervalSince1970: s)
            return Hour(date: date, wind: wind, high: at(hi, i) ?? wind, gusts: gusts, temp: temp, rain: at(r, i) ?? 0, chance: Int(at(p, i) ?? 0), code: Int(at(c, i) ?? 0), from: Int(at(d, i) ?? 0), sight: at(v, i), isDay: (at(day, i) ?? 1) > 0, kp: kp.last { $0.0 <= date }?.1)
        }
    }
    static func storms(_ data: Data) -> [(Date, Double)] {
        guard case .array(let rows)? = try? JSONDecoder().decode(JSONValue.self, from: data) else { return [] }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        return rows.compactMap { r in
            guard let text = r["time_tag"]?.text, let kp = r["kp"]?.double ?? r["kp"]?.text.flatMap(Double.init) else { return nil }
            f.dateFormat = text.contains("T") ? "yyyy-MM-dd'T'HH:mm:ss" : "yyyy-MM-dd HH:mm:ss"
            return f.date(from: String(text.prefix(19))).map { ($0, kp) }
        }.sorted { $0.0 < $1.0 }
    }
    /// De eerste aaneengesloten tijd waarin het goed is, vanaf nu.
    static func window(_ hours: [Hour], now: Date = Date()) -> (from: Date, to: Date)? {
        let list = hours.filter { $0.date.addingTimeInterval(3600) > now }
        guard let i = list.firstIndex(where: { $0.verdict == .good }) else { return nil }
        let run = list[i...].prefix { $0.verdict == .good }
        return (max(list[i].date, now), (run.last ?? list[i]).date.addingTimeInterval(3600))
    }

    // MARK: Zones

    /// Een gebied uit het bestand van het ministerie met de verboden zones voor de open categorie.
    struct Zone: Equatable, Identifiable, Codable, Sendable {
        let id, name, message: String
        enum Shape: Equatable, Codable, Sendable { case circle(lat: Double, lon: Double, radius: Double), polygon([[Double]]), area([[[Double]]]) }
        /// Niet vliegen, alleen met toestemming, of onder voorwaarden.
        enum Rule: Int, Codable, Sendable { case careful, permission, forbidden }
        let shapes: [Shape]
        /// Boven deze hoogte mag je niet komen. Nul is helemaal niet.
        let limit: Int
        var rule: Rule = .forbidden
        /// Vanaf deze hoogte geldt het, in meter. `sea`: gemeten vanaf de zee in plaats van de grond.
        var floor = 0.0, sea = false
        /// Geldt het voor een drone tot 120 meter, als de grond zelf op deze hoogte ligt?
        func reaches(ground: Double?) -> Bool { !sea || floor - (ground ?? floor) <= 120 }
        var sign: String { limit > 0 ? "Hier mag je niet hoger dan \(limit) meter." : rule == .forbidden ? "Hier mag je niet vliegen." : rule == .permission ? "Alleen met toestemming." : "Hier gelden voorwaarden." }
        /// Een paar zones gelden alleen op Dodenherdenking.
        func counts(_ date: Date, calendar: Calendar = .current) -> Bool { !message.contains("op 4 mei") || (calendar.component(.month, from: date) == 5 && calendar.component(.day, from: date) == 4) }
        func contains(lat: Double, lon: Double) -> Bool {
            shapes.contains { s in
                switch s {
                case .circle(let a, let o, let r): return Drone.meters(lat, lon, a, o) <= r
                case .polygon(let ring): return Self.inside(ring, lat, lon)
                case .area(let rings): return rings.reduce(false) { $0 != Self.inside($1, lat, lon) }
                }
            }
        }
        private static func inside(_ ring: [[Double]], _ lat: Double, _ lon: Double) -> Bool {
            var inside = false, j = ring.count - 1
            for i in ring.indices {
                let x: Double = ring[i][0], y: Double = ring[i][1], u: Double = ring[j][0], v: Double = ring[j][1]
                if (y > lat) != (v > lat) { let cross: Double = (u - x) * (lat - y) / (v - y) + x; if lon < cross { inside.toggle() } }
                j = i
            }
            return inside
        }
        func near(lat: Double, lon: Double, meters: Double) -> Bool {
            shapes.contains { s in
                switch s {
                case .circle(let a, let o, let r): return Drone.meters(lat, lon, a, o) < r + meters
                case .polygon(let p): return p.contains { Drone.meters(lat, lon, $0[1], $0[0]) < meters }
                case .area(let l): return l.contains { $0.contains { Drone.meters(lat, lon, $0[1], $0[0]) < meters } }
                }
            } || contains(lat: lat, lon: lon)
        }
    }
    static func meters(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let k: Double = Double.pi / 180
        let middle: Double = (a + c) / 2 * k
        let x: Double = (d - b) * k * cos(middle)
        let y: Double = (c - a) * k
        return (x * x + y * y).squareRoot() * 6_371_000
    }
    static func zones(_ data: Data) -> (version: String, list: [Zone]) {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data), case .array(let rows)? = json["features"] else { return ("", []) }
        let title = json["title"]?.text ?? "", version = title.range(of: "[0-9]{4}-[0-9]{2}-[0-9]{2}", options: .regularExpression).map { String(title[$0]) } ?? ""
        func point(_ v: JSONValue) -> [Double]? { guard case .array(let l) = v, l.count >= 2, let x = l[0].double, let y = l[1].double else { return nil }; return [x, y] }
        let list: [Zone] = rows.enumerated().compactMap { i, f in
            guard case .array(let all)? = f["geometry"] else { return nil }
            var shapes: [Zone.Shape] = []
            for g in all {
                // Zones die pas hoog beginnen, tellen niet voor een drone die tot 120 meter mag.
                if let low = g["lowerLimit"]?.double, low * (g["uomDimensions"]?.text == "FT" ? 0.3048 : 1) > 120 { continue }
                guard let h = g["horizontalProjection"] else { continue }
                if h["type"]?.text == "Circle", let c = h["center"].flatMap(point), let r = h["radius"]?.double { shapes.append(.circle(lat: c[1], lon: c[0], radius: r)) }
                else if case .array(let rings)? = h["coordinates"], case .array(let ring)? = rings.first { let p = ring.compactMap(point); if p.count > 2 { shapes.append(.polygon(p)) } }
            }
            guard !shapes.isEmpty else { return nil }
            let full = f["message"]?.text ?? "", dutch = full.components(separatedBy: " / ").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let limit = dutch.range(of: "max [0-9]+ ?m", options: .regularExpression).flatMap { Int(dutch[$0].filter(\.isNumber)) } ?? 0
            return Zone(id: "\(i)-\(f["identifier"]?.text ?? "")", name: (f["name"]?.text ?? "Zone").components(separatedBy: .newlines).first?.replacingOccurrences(of: "  ", with: " ") ?? "Zone", message: limit > 0 ? "Hier mag je niet hoger dan \(limit) meter." : dutch.contains("op 4 mei") ? dutch : dutch.contains("toestemming") ? "Verboden, tenzij je toestemming hebt van de militaire luchtverkeersleiding." : "Hier mag je niet vliegen.", shapes: shapes, limit: limit)
        }
        return (version, list)
    }
    enum Place: Equatable, Sendable { case free, careful, low(Int), permission, forbidden }
    static func place(_ hits: [Zone]) -> Place {
        let hard = hits.filter { $0.limit == 0 }
        if hard.contains(where: { $0.rule == .forbidden }) { return .forbidden }
        if hard.contains(where: { $0.rule == .permission }) { return .permission }
        return hits.map(\.limit).filter { $0 > 0 }.min().map { .low($0) } ?? (hits.isEmpty ? .free : .careful)
    }
    /// Hoogte van de grond, uit hetzelfde antwoord als het weer.
    static func ground(_ data: Data) -> Double? { (try? JSONDecoder().decode(JSONValue.self, from: data))?["elevation"]?.double }

    static let rules = ["Blijf onder de 120 meter en houd de drone zelf in het zicht.", "Niet boven mensenmassa's, en niet boven een plek waar politie, brandweer of ambulance bezig is.", "Staat de drone op jouw naam? Een drone met camera vraagt een registratie bij de RDW, met het nummer op de drone.", "Film mensen niet herkenbaar zonder dat ze het goed vinden."]
}
