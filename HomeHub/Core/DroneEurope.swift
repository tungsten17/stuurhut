import Foundation

/// De dronezones van Europa. Elk land maakt zijn eigen kaart. Waar het land zijn zones openbaar deelt,
/// haalt de iPhone ze daar rechtstreeks op. Waar dat niet mag of kan, staat er alleen de officiële kaart.
struct DroneLand: Identifiable, Equatable, Sendable {
    enum Source: Equatable, Sendable {
        /// Eén bestand met het hele land.
        case file(String)
        /// Het adres van het bestand staat op een pagina.
        case page(String, pattern: String)
        /// Te groot voor één bestand. De iPhone vraagt alleen de omgeving op.
        case area
        case link
    }
    let code, name, map: String
    let source: Source
    var note: String?
    var id: String { code }
    var hasZones: Bool { source != .link }
    /// Past het hele land op de iPhone?
    var isWhole: Bool { switch source { case .file, .page: true; default: false } }

    static let all: [DroneLand] = [
        .init(code: "NL", name: "Nederland", map: "https://map.godrone.nl/", source: .page("https://www.government.nl/documents/question-and-answer/aviation/where-can-i-fly-a-drone", pattern: "https://www\\.nieuwsienw\\.nl/api/documents/downloadfile\\?[^\"'\\\\< ]+")),
        .init(code: "BE", name: "België", map: "https://map.droneguide.be/", source: .area),
        .init(code: "BG", name: "Bulgarije", map: "https://uas.caa.bg/", source: .link),
        .init(code: "CY", name: "Cyprus", map: "https://drones.gov.cy/", source: .file("https://drones.gov.cy/wp-content/uploads/2025/05/CYP_GeoZones_06_05_25.json")),
        .init(code: "DK", name: "Denemarken", map: "https://droneluftrum.dk/", source: .file("https://trafikstyrelsen.maps.arcgis.com/sharing/rest/content/items/980697acd04d4a9bb1fd34bbefab924a/data")),
        .init(code: "DE", name: "Duitsland", map: "https://maptool-dipul.dfs.de/", source: .area, note: "In Duitsland is een verzekering voor je drone verplicht."),
        .init(code: "EE", name: "Estland", map: "https://utm.eans.ee/avm/", source: .file("https://utm.eans.ee/avm/utm/uas.geojson")),
        .init(code: "FI", name: "Finland", map: "https://flyk.com/map", source: .file("https://eservices.traficom.fi/Ilmatilasovellus/api/uas-reservations/json?lang=fi")),
        .init(code: "FR", name: "Frankrijk", map: "https://www.geoportail.gouv.fr/donnees/restrictions-uas-categorie-ouverte-et-aeromodelisme", source: .area, note: "In Frankrijk mag je in de bebouwde kom niet boven de openbare weg vliegen."),
        .init(code: "GR", name: "Griekenland", map: "https://dagr.hasp.gov.gr/", source: .link),
        .init(code: "HU", name: "Hongarije", map: "https://app.mydronespace.hu/", source: .link),
        .init(code: "IE", name: "Ierland", map: "https://www.iaa.ie/general-aviation/drones", source: .link),
        .init(code: "IS", name: "IJsland", map: "https://island.is/s/samgongustofa", source: .file("https://gis.natt.is/geoserver/wfs?service=WFS&version=2.0.0&request=GetFeature&typeNames=samgongustofa:dronemap_ice_json&outputFormat=application/json")),
        .init(code: "IT", name: "Italië", map: "https://www.d-flight.it/web-app/", source: .link),
        .init(code: "HR", name: "Kroatië", map: "https://amc.crocontrol.hr/", source: .link),
        .init(code: "LV", name: "Letland", map: "https://drz.lv/", source: .file("https://drz.lv/api/v1/export-history/UASZoneVersion")),
        .init(code: "LT", name: "Litouwen", map: "https://utm.ans.lt/avm/", source: .link),
        .init(code: "LU", name: "Luxemburg", map: "https://map.geoportail.lu/theme/main", source: .link),
        .init(code: "MT", name: "Malta", map: "https://tmcad.idronect.com/map", source: .link),
        .init(code: "NO", name: "Noorwegen", map: "https://dronesoner.no/", source: .page("https://dronesoner.no/", pattern: "Downloads/NOR_ED269_compliant_geozones_[^\"'\\\\< ]+\\.json")),
        .init(code: "AT", name: "Oostenrijk", map: "https://utm.dronespace.at/avm/", source: .file("https://utm.dronespace.at/avm/utm/uas.geojson")),
        .init(code: "PL", name: "Polen", map: "https://dronemap.pansa.pl/", source: .link),
        .init(code: "PT", name: "Portugal", map: "https://dnt.anac.pt/", source: .link),
        .init(code: "RO", name: "Roemenië", map: "https://flightplan.romatsa.ro/init/drones", source: .link),
        .init(code: "SI", name: "Slovenië", map: "https://www.caa.si/", source: .link),
        .init(code: "SK", name: "Slowakije", map: "https://gis.lps.sk/", source: .link),
        .init(code: "ES", name: "Spanje", map: "https://drones.enaire.es/", source: .area, note: "In Spanje moet je in en om bebouwing extra opletten. De officiële kaart zegt of je vooraf moet melden."),
        .init(code: "CZ", name: "Tsjechië", map: "https://dronemap.gov.cz/", source: .link),
        .init(code: "GB", name: "Verenigd Koninkrijk", map: "https://dronesafetymap.com/", source: .link, note: "Het Verenigd Koninkrijk heeft eigen regels en een eigen registratie. Die uit Nederland telt daar niet."),
        .init(code: "SE", name: "Zweden", map: "https://dronechart.lfv.se/", source: .file("https://dronechart.lfv.se/data/uas_zones_ED318.json")),
        .init(code: "CH", name: "Zwitserland en Liechtenstein", map: "https://map.geo.admin.ch/", source: .file("https://data.geo.admin.ch/ch.bazl.einschraenkungen-drohnen/einschraenkungen-drohnen/einschraenkungen-drohnen_4326.json")),
    ]
    /// Landcodes die op de kaart van een ander land staan.
    private static let same = ["LI": "CH", "MC": "FR", "SM": "IT", "VA": "IT", "RE": "FR", "GP": "FR", "MQ": "FR", "GF": "FR", "YT": "FR", "SJ": "NO", "AX": "FI"]
    static func find(_ code: String?) -> DroneLand? { guard let c = code?.uppercased() else { return nil }; let k = same[c] ?? c; return all.first { $0.code == k } }
    /// Overzicht van alle landen, bij de Europese luchtvaartdienst.
    static let overview = URL(string: "https://www.easa.europa.eu/en/domains/drones-air-mobility/operating-drone/geographical-zones")!

    /// Het vak rond je plek. Afgerond op ongeveer vijf kilometer: je precieze plek gaat nergens heen.
    struct Box: Equatable, Sendable {
        let lat, lon: Double
        init(lat: Double, lon: Double) { self.lat = (lat * 20).rounded() / 20; self.lon = (lon * 20).rounded() / 20 }
        var west: Double { lon - 0.13 }; var east: Double { lon + 0.13 }; var south: Double { lat - 0.09 }; var north: Double { lat + 0.09 }
        var text: String { [west, south, east, north].map { String(format: "%.3f", $0) }.joined(separator: ",") }
        var key: String { String(format: "%.2f_%.2f", lat, lon) }
    }
    private static let german = ["bahnanlagen", "behoerden", "binnenwasserstrassen", "bundesautobahnen", "bundesstrassen", "diplomatische_vertretungen", "ffh-gebiete", "flugbeschraenkungsgebiete", "flughaefen", "flugplaetze", "freibaeder", "industrieanlagen", "internationale_organisationen", "justizvollzugsanstalten", "kontrollzonen", "kraftwerke", "krankenhaeuser", "labore", "militaerische_anlagen", "nationalparks", "naturschutzgebiete", "polizei", "schifffahrtsanlagen", "seewasserstrassen", "sicherheitsbehoerden", "stromleitungen", "temporaere_betriebseinschraenkungen", "umspannwerke", "vogelschutzgebiete", "windkraftanlagen", "wohngrundstuecke"]
    /// De vragen voor een land dat te groot is voor één bestand.
    func questions(_ box: Box) -> [URL] {
        func url(_ base: String, _ items: [(String, String)]) -> URL { var c = URLComponents(string: base)!; c.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }; return c.url! }
        let wfs = [("service", "WFS"), ("version", "2.0.0"), ("request", "GetFeature"), ("outputFormat", "application/json"), ("srsName", "EPSG:4326")]
        switch code {
        case "BE": return [url("https://map.droneguide.be/ows", wfs + [("typeNames", "unifly:geo_zone_fast"), ("propertyName", "geom,name,description,lower_limit_altitude_meter_agl,type_code,restriction"), ("CQL_FILTER", "BBOX(geom,\(box.text),'CRS:84') AND type_code<>'TIME_ZONE'")])]
        case "DE": return [url("https://uas-betrieb.de/geoservices/dipul/wfs", wfs + [("typeNames", Self.german.map { "(dipul:\($0))" }.joined()), ("bbox", box.text + ",urn:ogc:def:crs:OGC:1.3:CRS84"), ("count", "5000")])]
        case "FR": return [url("https://data.geopf.fr/wfs/ows", wfs + [("typeNames", "TRANSPORTS.DRONES.RESTRICTIONS:carte_restriction_drones_lf"), ("bbox", box.text + ",CRS:84"), ("count", "5000")])]
        case "ES": return ["0", "2"].map { url("https://servais.enaire.es/insignia/rest/services/NSF_SRV/SRV_UAS_ZG_V0/MapServer/\($0)/query", [("f", "geojson"), ("where", "1=1"), ("geometry", box.text), ("geometryType", "esriGeometryEnvelope"), ("inSR", "4326"), ("outSR", "4326"), ("outFields", "identifier,name,type,message,lower,uom,lowerReference"), ("geometryPrecision", "5"), ("maxAllowableOffset", "0.00005")]) }
        default: return []
        }
    }
    /// Zoekt het adres van het bestand op de pagina van het land.
    func link(in html: String) -> URL? {
        guard case .page(let base, let pattern) = source, let r = html.range(of: pattern, options: .regularExpression) else { return nil }
        return URL(string: html[r].replacingOccurrences(of: "&amp;", with: "&"), relativeTo: URL(string: base))?.absoluteURL
    }

    // MARK: Lezen

    /// Leest de zones van elk land. De bestanden lijken op elkaar, maar geen twee zijn gelijk.
    func zones(_ data: Data, now: Date = Date()) -> [Drone.Zone] {
        if code == "NL" { return Drone.zones(data).list }
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let rows = (root as? [Any]) ?? ((root as? [String: Any])?["features"] as? [Any]) ?? []
        return rows.enumerated().compactMap { i, row in (row as? [String: Any]).flatMap { zone($0, i, now) } }
    }
    private typealias Box_ = [String: Any]
    private static func number(_ v: Any?) -> Double? { if let n = v as? NSNumber { return n.doubleValue }; if let d = v as? Double { return d }; if let i = v as? Int { return Double(i) }; return (v as? String).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } }
    /// Tekst kan los staan, of per taal. Engels gaat voor.
    private static func text(_ v: Any?) -> String? {
        if let s = v as? String {
            if s.hasPrefix("{"), let d = s.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return (o["nl"] ?? o["en"] ?? o.values.first) as? String }
            return s
        }
        guard let l = v as? [[String: Any]] else { return nil }
        let pick = l.first { (($0["lang"] ?? $0["language"]) as? String)?.hasPrefix("en") == true } ?? l.first
        return (pick?["text"] ?? pick?["message"]) as? String
    }
    /// Haalt opmaak weg en houdt het kort.
    static func clean(_ s: String?) -> String {
        guard let s else { return "" }
        var t = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\"")] { t = t.replacingOccurrences(of: a, with: b) }
        t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return t.count > 260 ? String(t.prefix(260)).trimmingCharacters(in: .whitespaces) + "…" : t
    }
    private static let close = ["NATURSCHUTZGEBIET": "Natuurgebied. Vliegen mag alleen met toestemming of volgens de regels van het gebied.", "NATIONALPARK": "Nationaal park. Vliegen mag alleen met toestemming of volgens de regels van het park.", "FFH-GEBIET": "Beschermde natuur. Er gelden voorwaarden.", "VOGELSCHUTZGEBIET": "Beschermd vogelgebied. Er gelden voorwaarden.", "WOHNGRUNDSTUECK": "Woonwijk. Boven iemands huis of tuin heb je toestemming van de bewoners nodig.", "FREIBAD": "Zwembad of strandbad. Niet vliegen als het open is.", "BAHNANLAGE": "Spoorlijn. Houd afstand.", "BUNDESAUTOBAHN": "Snelweg. Houd afstand.", "BUNDESSTRASSE": "Grote weg. Houd afstand.", "BINNENWASSERSTRASSE": "Vaarweg. Houd afstand.", "SEEWASSERSTRASSE": "Vaarweg. Houd afstand.", "SCHIFFFAHRTSANLAGE": "Sluis of haven. Houd afstand."]

    private func zone(_ f: Box_, _ index: Int, _ now: Date) -> Drone.Zone? {
        let n = Self.number, p = (f["properties"] as? Box_) ?? f
        // Waar geldt het, en vanaf welke hoogte?
        var parts: [Box_] = []
        if let s = p["geometry"] as? String, let d = s.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) { parts = (o as? [Box_]) ?? (o as? Box_).map { [$0] } ?? [] }
        else if let l = f["geometry"] as? [Box_] { parts = l } else if let o = f["geometry"] as? Box_ { parts = [o] }
        var shapes: [Drone.Zone.Shape] = [], floor = Double.infinity, sea = false
        for g in parts {
            let layer = (g["layer"] as? Box_) ?? g, shape = (g["horizontalProjection"] as? Box_) ?? g
            let unit = ((layer["uom"] ?? layer["uomDimensions"] ?? p["uom"]) as? String)?.uppercased() ?? "M"
            var raw: Double = 0
            if let m = n(p["lower_limit_altitude_meter_agl"]) { raw = m } else if let m = n(p["lower_limit_m_agl"]) { raw = m }
            else if let low = n(layer["lower"]) ?? n(layer["lowerLimit"]) ?? n(p["lower"]) { raw = unit.hasPrefix("F") ? low * 0.3048 : low }
            let ref = (layer["lowerReference"] ?? layer["lowerVerticalReference"] ?? p["lowerReference"]) as? String
            let new = Self.shapes(shape, radius: Self.radius(p["Bufferzone"]))
            guard !new.isEmpty else { continue }
            shapes += new; if raw < floor { floor = raw; sea = ref?.uppercased().hasPrefix("A") == true && ref?.uppercased() != "AGL" }
        }
        guard !shapes.isEmpty, sea || floor <= 120 else { return nil }
        // Voorbij is voorbij.
        if let times = p["applicability"] as? [Box_], !times.isEmpty, times.allSatisfy({ t in (t["endDateTime"] as? String).flatMap(Self.date).map { $0 < now } ?? false }) { return nil }

        var name = Self.clean(Self.text(p["name"]) ?? p["title"] as? String), message = "", limit = 0
        var rule: Drone.Zone.Rule
        switch ((p["restriction"] as? String) ?? (p["type"] as? String) ?? "").uppercased() {
        case "PROHIBITED": rule = .forbidden
        case "CONDITIONAL", "NO_RESTRICTION": rule = .careful
        default: rule = .permission
        }
        let extra = p["extendedProperties"] as? Box_
        message = Self.clean(Self.text(extra?["localizedMessages"]) ?? extra?["messageEng"] as? String ?? Self.text(p["message"]) ?? extra?["exceptionPermit"] as? String)
        switch code {
        case "FR":
            let t = p["limite"] as? String ?? ""; name = "Zone van de Franse luchtvaartdienst"; message = Self.clean(p["remarque"] as? String)
            if let r = t.range(of: "[0-9]+ ?m", options: .regularExpression), let m = Int(t[r].filter(\.isNumber)), m > 0 { limit = m } else { rule = .forbidden }
        case "DE":
            let kind = (p["type_code"] as? String ?? "").uppercased(); name = Self.clean((p["generated_name_DE"] ?? p["name"]) as? String)
            if let t = Self.close[kind] { rule = .careful; message = t } else { rule = .permission; message = Self.clean(p["legal_ref"] as? String) }
        case "BE":
            guard p["restriction"] is String else { return nil }
            message = Self.clean(Self.text(p["description"]))
            if ["NOTAM", "TEMPORARY-NO-FLY-ZONE"].contains(p["type_code"] as? String ?? "") { rule = .careful; message = "Tijdelijk verbod. Kijk op de officiële kaart of het nu geldt. \(message)".trimmingCharacters(in: .whitespaces) }
        case "DK":
            if "\(p["Farve"] ?? "")" == "5" { rule = .careful }; message = Self.clean((p["Kommentar"] as? String) ?? (p["typeId"] as? String).flatMap { Double($0) == nil ? $0 : nil })
        default: break
        }
        if name.isEmpty { name = "Zone \((p["identifier"] as? String) ?? "\(index + 1)")" }
        return Drone.Zone(id: "\(code)\(index)", name: name, message: message, shapes: shapes, limit: limit, rule: limit > 0 ? .forbidden : rule, floor: floor, sea: sea)
    }
    private static func date(_ s: String) -> Date? {
        guard s.count >= 10 else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))?.addingTimeInterval(86400)
    }
    /// "3 km", "300 m" of "1000": de Deense kaart schrijft het steeds anders.
    static func radius(_ v: Any?) -> Double {
        guard let s = v as? String else { return 0 }
        guard let r = s.range(of: "[0-9]+", options: .regularExpression), let n = Double(s[r]) else { return 0 }
        return s.contains("km") || n < 20 ? n * 1000 : n
    }
    private static func shapes(_ g: Box_, radius: Double) -> [Drone.Zone.Shape] {
        func point(_ v: Any) -> [Double]? { guard let l = v as? [Any], l.count >= 2, let x = number(l[0]), let y = number(l[1]), abs(x) <= 180, abs(y) <= 90 else { return nil }; return [x, y] }
        /// Punten die geen tien meter verschil maken, gaan weg. Dat scheelt de iPhone veel werk.
        func ring(_ v: Any) -> [[Double]]? {
            guard let l = v as? [Any] else { return nil }
            let all = l.compactMap(point); guard all.count > 2 else { return nil }
            var out: [[Double]] = [all[0]]
            for p in all.dropFirst() { let q = out[out.count - 1]; if abs(p[0] - q[0]) > 0.0001 || abs(p[1] - q[1]) > 0.00007 { out.append(p) } }
            return out.count > 2 ? out : all
        }
        func area(_ v: Any) -> Drone.Zone.Shape? { guard let l = v as? [Any] else { return nil }; let r = l.compactMap(ring); return r.isEmpty ? nil : r.count == 1 ? .polygon(r[0]) : .area(r) }
        switch g["type"] as? String {
        case "Polygon": return g["coordinates"].flatMap(area).map { [$0] } ?? []
        case "MultiPolygon": return (g["coordinates"] as? [Any])?.compactMap(area) ?? []
        case "GeometryCollection": return (g["geometries"] as? [Box_])?.flatMap { shapes($0, radius: radius) } ?? []
        case "Circle": if let c = g["center"].flatMap(point), let r = number(g["radius"]), r > 0 { return [.circle(lat: c[1], lon: c[0], radius: r)] }
        case "Point":
            let r = number((g["extent"] as? Box_)?["radius"]) ?? radius
            if r > 0, let c = g["coordinates"].flatMap(point) { return [.circle(lat: c[1], lon: c[0], radius: r)] }
        default: break
        }
        return []
    }
}
