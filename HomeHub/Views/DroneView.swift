import CoreLocation
import MapKit
import SwiftUI

/// Vraagt één keer waar je bent. De plek blijft op de iPhone; alleen een afgeronde plek gaat naar de weerdienst.
@MainActor
final class WhereAmI: NSObject, @preconcurrency CLLocationManagerDelegate {
    enum Problem: LocalizedError { case refused, unknown; var errorDescription: String? { self == .refused ? "HomeHub mag je plek niet zien. Zet Locatie aan bij HomeHub in de Instellingen, of typ hieronder een plaats." : "Je plek is nu niet te vinden. Typ hieronder een plaats." } }
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation, Error>?
    func find() async throws -> CLLocation {
        if ProcessInfo.processInfo.environment["HOMEHUB_DEMO"] != nil { return CLLocation(latitude: 52.33, longitude: 4.80) }
        return try await withCheckedThrowingContinuation { c in
            waiting?.resume(throwing: CancellationError()); waiting = c
            manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .denied, .restricted: finish(.failure(Problem.refused))
            default: manager.requestLocation()
            }
        }
    }
    private func finish(_ r: Result<CLLocation, Error>) { let c = waiting; waiting = nil; c?.resume(with: r) }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        guard waiting != nil else { return }
        switch m.authorizationStatus { case .notDetermined: break; case .denied, .restricted: finish(.failure(Problem.refused)); default: m.requestLocation() }
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations all: [CLLocation]) { if let l = all.last { finish(.success(l)) } }
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) { finish(.failure(Problem.unknown)) }
}

/// De zones per land, bewaard op de iPhone. Zo werken ze op vakantie ook zonder internet.
enum DroneZones {
    struct Loaded: Codable, Sendable { let code: String; let date: Date; let list: [Drone.Zone] }
    private static var folder: URL {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("drone", isDirectory: true)
        if !FileManager.default.fileExists(atPath: u.path) { try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v) }
        return u
    }
    private static func file(_ land: DroneLand, _ box: DroneLand.Box?) -> URL { folder.appendingPathComponent(land.isWhole ? "\(land.code).plist" : "\(land.code)-\(box?.key ?? "").plist") }
    private static func age(_ u: URL) -> Double? { ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } }
    /// Welke landen staan al op de iPhone, en van wanneer?
    static func saved() -> [String: Date] { Dictionary(uniqueKeysWithValues: DroneLand.all.filter(\.isWhole).compactMap { l in age(file(l, nil)).map { (l.code, Date().addingTimeInterval(-$0)) } }) }
    static func remove(_ land: DroneLand) { try? FileManager.default.removeItem(at: file(land, nil)) }

    static func load(_ land: DroneLand, _ box: DroneLand.Box?, fresh: Bool = false) async -> Loaded? {
        guard land.hasZones, land.isWhole || box != nil else { return nil }
        let file = file(land, box)
        // Een heel land eens per week, een omgeving elke dag: daar staan ook tijdelijke verboden in.
        if fresh || (age(file) ?? .infinity) > (land.isWhole ? 7 : 1) * 86400, let data = await download(land, box) {
            return await Task.detached(priority: .userInitiated) {
                let list = data.flatMap { land.zones($0) }
                // Een omgeving zonder zones bestaat. Een heel land zonder zones is een kapot bestand.
                if list.isEmpty, land.isWhole { return read(file) }
                let new = Loaded(code: land.code, date: Date(), list: list.enumerated().map { i, z in Drone.Zone(id: "\(i)", name: z.name, message: z.message, shapes: z.shapes, limit: z.limit, rule: z.rule, floor: z.floor, sea: z.sea) })
                let coder = PropertyListEncoder(); coder.outputFormat = .binary
                if let d = try? coder.encode(new) { try? d.write(to: file, options: .atomic) }
                return new
            }.value
        }
        return await Task.detached(priority: .userInitiated) { read(file) }.value
    }
    private static func read(_ file: URL) -> Loaded? { (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(Loaded.self, from: $0) } }
    private static func download(_ land: DroneLand, _ box: DroneLand.Box?) async -> [Data]? {
        func get(_ u: URL) async -> Data? { guard let (d, r) = try? await Net.direct.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }; return d }
        switch land.source {
        case .file(let s): return await URL(string: s).asyncMap(get).map { [$0] }
        case .page(let s, _):
            guard let u = URL(string: s), let page = await get(u), let link = land.link(in: String(decoding: page, as: UTF8.self)), let d = await get(link) else { return nil }
            return [d]
        case .area:
            var all: [Data] = []
            // Mist er een deel, dan telt het niet. Half weten is hier erger dan niet weten.
            for u in box.map(land.questions) ?? [] { guard let d = await get(u), (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["features"] != nil else { return nil }; all.append(d) }
            return all.isEmpty ? nil : all
        case .link: return nil
        }
    }
}
private extension Optional where Wrapped == URL {
    func asyncMap(_ f: (URL) async -> Data?) async -> Data? { if let self { return await f(self) }; return nil }
}

struct DroneView: View {
    @Environment(\.openURL) private var openURL
    @State private var spot: CLLocationCoordinate2D?
    @State private var name = ""
    @State private var hours: [Drone.Hour] = []
    @State private var zones: DroneZones.Loaded?
    @State private var zonesFailed = false
    @State private var land = DroneLand.find("NL")
    /// Zonder internet weet de app niet in welk land je bent. Dan telt het laatste land.
    @State private var isGuess = false
    @State private var ground: Double?
    @AppStorage("droneLand") private var lastLand = "NL"
    @State private var error: String?
    @State private var typed = ""
    @State private var isBusy = false
    @State private var open: Date?
    @State private var finder = WhereAmI()

    private var now: Drone.Hour? { hours.last { $0.date <= Date() } ?? hours.first }
    private var hits: [Drone.Zone] { guard let spot, let zones else { return [] }; return zones.list.filter { $0.counts(Date()) && $0.reaches(ground: ground) && $0.contains(lat: spot.latitude, lon: spot.longitude) }.sorted { ($0.rule.rawValue, -$0.limit) > ($1.rule.rawValue, -$1.limit) } }

    var body: some View {
        MainPage(tab: .drone, title: "Drone-weer", subtitle: name.isEmpty ? Drone.name : "\(Drone.name) in \(name)") {
            HeaderButton("Ververs", "location") { Task { await locate() } }
        } top: {
            if let h = now { score(h) }
        } content: {
            VStack(alignment: .leading, spacing: 24) {
                if let error { Label(error, systemImage: "location.slash").padding(16).frame(maxWidth: .infinity, alignment: .leading).card() }
                if isBusy, hours.isEmpty { ProgressView("Weer en zones ophalen…").frame(maxWidth: .infinity).padding(.top, 30) }
                if spot != nil { place }
                if let h = now { facts(h) }
                if !hours.isEmpty { timeline }
                CardSection("Ergens anders vliegen?") {
                    HStack { TextField("Typ een plaats", text: $typed).submitLabel(.search).onSubmit { Task { await search() } }; Button("Kijk") { Task { await search() } }.disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty) }
                    Button("Waar ik nu ben", systemImage: "location") { Task { await locate() } }
                }
                NavigationLink { DroneTravelView() } label: { HStack(spacing: 14) { Image(systemName: "suitcase").font(.system(size: 20)).foregroundStyle(Theme.tint).frame(width: 28); VStack(alignment: .leading, spacing: 2) { Text("Op vakantie met de drone").fontWeight(.medium); Text("Kaarten van \(DroneLand.all.count) landen in Europa").font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer(minLength: 0); Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted) }.padding(16).card().contentShape(Rectangle()) }.buttonStyle(.plain)
                CardSection("Voor je opstijgt") { ForEach(Drone.rules, id: \.self) { r in Label { Text(r) } icon: { Image(systemName: "checkmark.circle").foregroundStyle(Theme.tint) } } }
                Text("Weer van Open-Meteo, magnetische storm van NOAA. Je plek wordt afgerond op ongeveer een kilometer verstuurd. Het advies rekent met de grenzen van DJI: wind tot \(Drone.speed(Drone.maxWind)), tussen -10 en 40 graden, zo'n \(Drone.minutes) minuten per accu. Kijk altijd zelf naar de lucht.").font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .refreshable { await reload() }
        .task { if spot == nil { await locate() } }
        .task { await poll(every: 900) { if spot != nil { await reload() } } }
    }

    private func color(_ v: Drone.Verdict) -> Color { v == .good ? Theme.good : v == .careful ? Theme.warm : .red }
    /// Het oordeel van nu: weer en plek samen. Een verboden zone wint het altijd van mooi weer.
    private func score(_ h: Drone.Hour) -> some View {
        let place = Drone.place(hits), blocked = place == .forbidden || place == .permission, verdict = blocked ? Drone.Verdict.no : place == .careful ? max(h.verdict, .careful) : h.verdict
        return HStack(spacing: 18) {
            ZStack {
                Circle().fill(color(verdict).opacity(0.95))
                if blocked { Image(systemName: "nosign").font(.system(size: 38, weight: .bold)) } else { VStack(spacing: -4) { Text("\(h.score)").font(.system(size: 44, weight: .bold)).monospacedDigit(); Text("van 10").font(.system(size: 12, weight: .semibold)) } }
            }
            .foregroundStyle(.white).frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 4) {
                Text(place == .forbidden ? "Hier niet vliegen" : blocked ? "Eerst toestemming" : verdict.title).font(.system(size: 24, weight: .bold))
                Text(place == .forbidden ? "Je staat in een verboden zone." : blocked ? "Hier mag je alleen met toestemming vliegen." : h.reasons.first ?? (place == .careful ? "Het weer is goed, maar hier gelden voorwaarden." : "Rustig weer en goed zicht.")).font(.system(size: 15)).opacity(0.9)
                if let w = Drone.window(hours), !blocked, h.verdict != .good { Text("Beter: \(Format.day(w.from).lowercased()) van \(w.from.clock) tot \(w.to.clock).").font(.system(size: 15, weight: .semibold)) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var place: some View {
        let result = Drone.place(hits)
        CardSection(land.map { $0.code == "NL" ? "Mag het hier?" : "Mag het hier? \($0.name)" } ?? "Mag het hier?") {
            if let land, land.hasZones {
                if zones == nil {
                    Label(zonesFailed ? "De zones van \(land.name) zijn nu niet op te halen. Kijk zelf op de kaart voor je vliegt." : "Zones ophalen…", systemImage: "map")
                } else {
                    switch result {
                    case .forbidden: Label("Verboden zone. Hier mag je niet vliegen.", systemImage: "nosign").foregroundStyle(.red).fontWeight(.semibold)
                    case .permission: Label("Hier mag je alleen vliegen met toestemming.", systemImage: "hand.raised.fill").foregroundStyle(.red).fontWeight(.semibold)
                    case .low(let m): Label(land.code == "NL" ? "Laagvliegroute. Je mag hier niet hoger dan \(m) meter." : "Je mag hier niet hoger dan \(m) meter.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm).fontWeight(.semibold)
                    case .careful: Label("Hier gelden voorwaarden.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm).fontWeight(.semibold)
                    case .free: Label("Je staat niet in een zone uit het bestand van de overheid.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                    }
                    ForEach(hits.prefix(5)) { z in VStack(alignment: .leading, spacing: 2) { Text(z.name).fontWeight(.medium); if land.code != "NL" { Text(z.sign).font(.system(size: 14)) }; if !z.message.isEmpty { Text(z.message).font(.system(size: 14)).foregroundStyle(Theme.muted) } } }
                    if hits.count > 5 { Text("En nog \(hits.count - 5) andere zones.").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                }
                if isGuess { Label("Geen internet, dus de app gaat uit van \(land.name). Klopt dat niet, vertrouw dit dan niet.", systemImage: "wifi.slash").foregroundStyle(Theme.warm) }
            } else if let land {
                Label("\(land.name) deelt zijn zones niet met andere apps. Kijk op de officiële kaart voor je vliegt.", systemImage: "map").foregroundStyle(Theme.warm).fontWeight(.semibold)
            } else {
                Label("Van dit land heeft de app geen zones. Zoek de regels op voor je vertrekt: in sommige landen mag je een drone niet eens meenemen.", systemImage: "globe").foregroundStyle(Theme.warm).fontWeight(.semibold)
            }
            if let note = land?.note { Text(note).font(.system(size: 15)) }
            if let spot {
                Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 9000, longitudinalMeters: 9000)), interactionModes: [.pan, .zoom]) {
                    ForEach(nearby) { z in
                        ForEach(Array(z.shapes.enumerated()), id: \.offset) { _, s in
                            switch s {
                            case .circle(let a, let o, let r): MapCircle(center: CLLocationCoordinate2D(latitude: a, longitude: o), radius: r).foregroundStyle(paint(z).opacity(0.28)).stroke(paint(z), lineWidth: 1.5)
                            case .polygon(let p): MapPolygon(coordinates: Self.line(p)).foregroundStyle(paint(z).opacity(0.28)).stroke(paint(z), lineWidth: 1.5)
                            case .area(let l): MapPolygon(Self.shape(l)).foregroundStyle(paint(z).opacity(0.28)).stroke(paint(z), lineWidth: 1.5)
                            }
                        }
                    }
                    Marker("Hier", systemImage: "paperplane.fill", coordinate: spot).tint(Theme.accent)
                }
                .id("\(spot.latitude) \(spot.longitude)").frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if let map = land.flatMap({ URL(string: $0.map) }) { Button("Open de officiële kaart", systemImage: "safari") { openURL(map) } }
            if land?.code != "NL" { Button("Regels en kaarten per land", systemImage: "globe.europe.africa") { openURL(DroneLand.overview) } }
            Text("\(zones.map { "Zones van de overheid, opgehaald \(Format.day($0.date).lowercased()). Rood is verboden of alleen met toestemming, oranje heeft voorwaarden. " } ?? "")Tijdelijke verboden, zoals bij een evenement, kunnen ontbreken, en zones over de grens staan er niet bij. De officiële kaart gaat altijd voor.").font(.footnote).foregroundStyle(Theme.muted)
        }
    }
    private func paint(_ z: Drone.Zone) -> Color { z.limit == 0 && z.rule != .careful ? .red : .orange }
    private static func line(_ p: [[Double]]) -> [CLLocationCoordinate2D] { p.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) } }
    private static func shape(_ rings: [[[Double]]]) -> MKPolygon {
        let all = rings.map { r in let c = line(r); return MKPolygon(coordinates: c, count: c.count) }
        return MKPolygon(points: all[0].points(), count: all[0].pointCount, interiorPolygons: Array(all.dropFirst()))
    }
    /// Alleen zones in de buurt, anders tekent de kaart er honderden.
    private var nearby: [Drone.Zone] {
        guard let spot, let zones else { return [] }
        let all = zones.list.filter { $0.counts(Date()) && $0.reaches(ground: ground) && $0.near(lat: spot.latitude, lon: spot.longitude, meters: zones.list.count > 400 ? 9_000 : 20_000) }
        return Array(all.sorted { ($0.rule.rawValue, $0.shapes.count) > ($1.rule.rawValue, $1.shapes.count) }.prefix(250))
    }
    private func facts(_ h: Drone.Hour) -> some View {
        let f = Format.self
        return VStack(alignment: .leading, spacing: 12) {
            PanelTitle("Nu")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                fact("wind", "Wind", Drone.speed(h.wind), "kracht \(Drone.force(h.wind)) uit het \(Drone.compass(h.from))")
                fact("tornado", "Windstoten", Drone.speed(h.gusts), "\(f.percent(h.gusts / Drone.maxWind * 100)) van wat hij aankan", h.gusts > Drone.careful)
                fact("arrow.up", "Op 80 meter", Drone.speed(h.high), "hoger waait het harder", h.high > Drone.maxWind)
                fact("cloud.rain", "Regen", "\(h.chance)%", h.rain > 0 ? "\(h.rain.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "nl_NL")))) mm dit uur" : "droog", h.rain >= 0.1 || h.chance >= 40)
                fact("thermometer.medium", "Temperatuur", "\(Int(h.temp.rounded()))°", h.temp < 5 ? "accu gaat korter mee" : "prima voor de accu", h.temp < 5)
                fact("eye", "Zicht", h.sight.map { $0 >= 20000 ? "20+ km" : "\(Int(($0 / 1000).rounded())) km" } ?? "onbekend", "je moet hem blijven zien", (h.sight ?? 9999) < 3000)
                fact("sun.horizon", "Licht", h.isDay ? "Licht" : "Donker", h.isDay ? "geen lampje nodig" : "groen knipperlicht verplicht", !h.isDay)
                fact("location.north.line", "Gps", h.kp.map { $0 >= 5 ? "Storing" : "Rustig" } ?? "onbekend", h.kp.map { "magnetische storm \(Int($0.rounded())) van 9" } ?? "geen gegevens", (h.kp ?? 0) >= 5)
            }
            if h.reasons.count > 1 { CardSection("Waar je op let") { ForEach(Array(h.found.enumerated()), id: \.offset) { _, x in Label { Text(x.1) } icon: { Image(systemName: x.0 == .no ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").foregroundStyle(color(x.0)) } } } }
        }
    }
    private func fact(_ icon: String, _ title: String, _ value: String, _ detail: String, _ warns: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.system(size: 24, weight: .bold)).monospacedDigit().foregroundStyle(warns ? Theme.warm : .primary).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading).padding(14).card().accessibilityElement(children: .combine)
    }
    private var timeline: some View {
        let coming = Array(hours.filter { $0.date.addingTimeInterval(3600) > Date() }.prefix(48))
        return CardSection("De komende twee dagen") {
            ForEach(coming) { h in
                if h.date == coming.first?.date || Calendar.current.component(.hour, from: h.date) == 0 { Text(Format.day(h.date)).font(.headline).padding(.top, 4) }
                Button { withAnimation(.snappy) { open = open == h.date ? nil : h.date } } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Text(h.date.clock).monospacedDigit().frame(width: 50, alignment: .leading)
                            Text("\(h.score)").font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(.white).frame(width: 34, height: 26).background(color(h.verdict), in: Capsule())
                            Text(h.verdict == .good ? "Prima" : h.verdict == .careful ? "Opletten" : "Niet").lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: h.isDay ? "sun.max" : "moon").foregroundStyle(Theme.muted)
                            Text(Drone.speed(h.gusts)).monospacedDigit().foregroundStyle(Theme.muted)
                        }
                        if open == h.date { Text(h.reasons.isEmpty ? "Niets op aan te merken." : h.reasons.joined(separator: ". ") + ".").font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func locate() async {
        isBusy = true; defer { isBusy = false }
        do { let l = try await finder.find(); error = nil; await go(l.coordinate, nil) } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func search() async {
        let text = typed.trimmingCharacters(in: .whitespaces); guard !text.isEmpty else { return }
        isBusy = true; defer { isBusy = false }
        guard let p = try? await CLGeocoder().geocodeAddressString(text).first, let c = p.location?.coordinate else { error = "\(text) is niet gevonden."; return }
        error = nil; typed = ""; await go(c, p.locality ?? p.name, p.isoCountryCode)
    }
    private func go(_ c: CLLocationCoordinate2D, _ title: String?, _ country: String? = nil) async {
        spot = c; name = title ?? ""; ground = nil
        var code = country
        if title == nil || code == nil, let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first { if title == nil { name = p.locality ?? "" }; code = p.isoCountryCode }
        isGuess = code == nil
        let new = DroneLand.find(code ?? lastLand); if let new, !isGuess { lastLand = new.code }
        land = new; zones = nil; zonesFailed = false
        await reload()
    }
    private func reload() async {
        guard let spot else { return }
        let here = land, box = DroneLand.Box(lat: spot.latitude, lon: spot.longitude)
        isBusy = true; defer { isBusy = false }
        let known = zones
        async let storm = try? Net.direct.data(from: Drone.magnetic)
        async let weather = try? Net.direct.data(from: Drone.weather(lat: spot.latitude, lon: spot.longitude))
        async let fresh = known == nil ? Self.load(here, box) : known
        let kp = Drone.storms(await storm?.0 ?? Data())
        if let data = await weather?.0 { ground = Drone.ground(data); let new = Drone.hours(data, kp: kp); if !new.isEmpty { hours = new; if error == "Het weer is nu niet op te halen." { error = nil } } } else if hours.isEmpty { error = "Het weer is nu niet op te halen." }
        let got = await fresh
        // Ondertussen ergens anders gaan kijken? Dan is dit antwoord niet meer van hier.
        guard here == land, box == self.spot.map({ DroneLand.Box(lat: $0.latitude, lon: $0.longitude) }) else { return }
        zones = got; zonesFailed = got == nil
    }
    private static func load(_ land: DroneLand?, _ box: DroneLand.Box) async -> DroneZones.Loaded? { if let land { return await DroneZones.load(land, box) }; return nil }
}

/// Alle landen, en welke kaarten je meeneemt op vakantie.
struct DroneTravelView: View {
    @Environment(\.openURL) private var openURL
    @State private var saved: [String: Date] = [:]
    @State private var busy: Set<String> = []
    @State private var failed: Set<String> = []

    var body: some View {
        List {
            Section { rows(DroneLand.all.filter(\.isWhole)) } header: { Text("Mee te nemen") } footer: { Text("Haal de kaart thuis op, dan werkt hij op vakantie ook zonder internet. Met internet ververst hij zichzelf elke week.") }
            Section { rows(DroneLand.all.filter { $0.source == .area }) } header: { Text("Per omgeving") } footer: { Text("Deze kaarten zijn te groot om helemaal mee te nemen. Zoek op de pagina Drone de plaats waar je heen gaat. Die omgeving blijft op je iPhone staan.") }
            Section { rows(DroneLand.all.filter { !$0.hasZones }) } header: { Text("Alleen de officiële kaart") } footer: { Text("Deze landen delen hun zones niet met andere apps, of hun bestand is niet te bereiken. Tik om de kaart van het land te openen.") }
            Section("Goed om te weten") {
                Text("Je registratie van de RDW geldt in de hele Europese Unie, en in Noorwegen, IJsland, Zwitserland en Liechtenstein.")
                Text("Vraag je verzekeraar of je drone ook in het buitenland is verzekerd.")
                Button("Regels en kaarten per land", systemImage: "safari") { openURL(DroneLand.overview) }
            }
        }
        .navigationTitle("Drone op vakantie").navigationBarTitleDisplayMode(.inline)
        .task { saved = DroneZones.saved() }
    }
    private func rows(_ lands: [DroneLand]) -> some View {
        ForEach(lands) { l in
            Button { if l.isWhole { Task { await take(l) } } else if let u = URL(string: l.map) { openURL(u) } } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.name).foregroundStyle(Color.primary)
                        if failed.contains(l.code) { Text("Ophalen is niet gelukt. Probeer het later nog eens.").font(.footnote).foregroundStyle(.red) }
                        else if let d = saved[l.code] { Text("Op je iPhone, \(Format.day(d).lowercased())").font(.footnote).foregroundStyle(Theme.muted) }
                    }
                    Spacer(minLength: 0)
                    if busy.contains(l.code) { ProgressView() } else { Image(systemName: l.isWhole ? (saved[l.code] == nil ? "arrow.down.circle" : "checkmark.circle.fill") : "safari").foregroundStyle(saved[l.code] == nil ? Theme.tint : Theme.good) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(busy.contains(l.code))
            .accessibilityHint(l.isWhole ? "Haalt de kaart op" : "Opent de officiële kaart")
            .swipeActions { if saved[l.code] != nil { Button("Verwijder", role: .destructive) { DroneZones.remove(l); saved = DroneZones.saved() } } }
        }
    }
    private func take(_ l: DroneLand) async {
        busy.insert(l.code); failed.remove(l.code); defer { busy.remove(l.code) }
        let start = Date(), got = await DroneZones.load(l, nil, fresh: true)
        if got.map({ $0.date < start }) ?? true { failed.insert(l.code) }
        saved = DroneZones.saved()
    }
}
