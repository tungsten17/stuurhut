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

/// Het bestand met verboden zones van de overheid, bewaard op de iPhone en één keer per week ververst.
enum DroneZones {
    struct Loaded: Sendable { let version: String; let list: [Drone.Zone] }
    private static var file: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("dronezones.json") }
    static func load() async -> Loaded? {
        let file = file, age = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } ?? .infinity
        if age > 7 * 86400, let (page, _) = try? await Net.direct.data(from: Drone.page), let link = Drone.file(String(decoding: page, as: UTF8.self)), let (data, _) = try? await Net.direct.data(from: link), data.count > 100_000 { try? data.write(to: file, options: .atomic) }
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: file) else { return nil }
            let z = Drone.zones(data); return z.list.isEmpty ? nil : Loaded(version: z.version, list: z.list)
        }.value
    }
}

struct DroneView: View {
    @Environment(\.openURL) private var openURL
    @State private var spot: CLLocationCoordinate2D?
    @State private var name = ""
    @State private var hours: [Drone.Hour] = []
    @State private var zones: DroneZones.Loaded?
    @State private var zonesFailed = false
    @State private var error: String?
    @State private var typed = ""
    @State private var isBusy = false
    @State private var open: Date?
    @State private var finder = WhereAmI()

    private var now: Drone.Hour? { hours.last { $0.date <= Date() } ?? hours.first }
    private var hits: [Drone.Zone] { guard let spot, let zones else { return [] }; return zones.list.filter { $0.counts(Date()) && $0.contains(lat: spot.latitude, lon: spot.longitude) } }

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
        let place = Drone.place(hits), blocked = place == .forbidden, verdict = blocked ? Drone.Verdict.no : h.verdict
        return HStack(spacing: 18) {
            ZStack {
                Circle().fill(color(verdict).opacity(0.95))
                if blocked { Image(systemName: "nosign").font(.system(size: 38, weight: .bold)) } else { VStack(spacing: -4) { Text("\(h.score)").font(.system(size: 44, weight: .bold)).monospacedDigit(); Text("van 10").font(.system(size: 12, weight: .semibold)) } }
            }
            .foregroundStyle(.white).frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 4) {
                Text(blocked ? "Hier niet vliegen" : verdict.title).font(.system(size: 24, weight: .bold))
                Text(blocked ? "Je staat in een verboden zone." : h.reasons.first ?? "Rustig weer en goed zicht.").font(.system(size: 15)).opacity(0.9)
                if let w = Drone.window(hours), !blocked, h.verdict != .good { Text("Beter: \(Format.day(w.from).lowercased()) van \(w.from.clock) tot \(w.to.clock).").font(.system(size: 15, weight: .semibold)) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var place: some View {
        let result = Drone.place(hits)
        CardSection("Mag het hier?") {
            if zones == nil {
                Label(zonesFailed ? "De zones zijn nu niet op te halen. Kijk zelf op de kaart voor je vliegt." : "Zones ophalen…", systemImage: "map")
            } else {
                switch result {
                case .forbidden: Label("Verboden zone. Hier mag je niet vliegen.", systemImage: "nosign").foregroundStyle(.red).fontWeight(.semibold)
                case .low(let m): Label("Laagvliegroute. Je mag hier niet hoger dan \(m) meter.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm).fontWeight(.semibold)
                case .free: Label("Je staat niet in een zone uit het bestand van de overheid.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                }
                ForEach(hits.prefix(4)) { z in VStack(alignment: .leading, spacing: 2) { Text(z.name).fontWeight(.medium); Text(z.message).font(.system(size: 14)).foregroundStyle(Theme.muted) } }
            }
            if let spot {
                Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 9000, longitudinalMeters: 9000)), interactionModes: [.pan, .zoom]) {
                    ForEach(nearby) { z in
                        ForEach(Array(z.shapes.enumerated()), id: \.offset) { _, s in
                            switch s {
                            case .circle(let a, let o, let r): MapCircle(center: CLLocationCoordinate2D(latitude: a, longitude: o), radius: r).foregroundStyle((z.limit == 0 ? Color.red : .orange).opacity(0.28)).stroke(z.limit == 0 ? .red : .orange, lineWidth: 1.5)
                            case .polygon(let p): MapPolygon(coordinates: p.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }).foregroundStyle((z.limit == 0 ? Color.red : .orange).opacity(0.28)).stroke(z.limit == 0 ? .red : .orange, lineWidth: 1.5)
                            }
                        }
                    }
                    Marker("Hier", systemImage: "paperplane.fill", coordinate: spot).tint(Theme.accent)
                }
                .id("\(spot.latitude) \(spot.longitude)").frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Button("Open de officiële kaart", systemImage: "safari") { openURL(Drone.map) }
            Text("\(zones.map { "Zones van de overheid, versie \(Samen.day($0.version).map { Format.day($0) } ?? $0.version)." } ?? "") Tijdelijke verboden, zoals bij een evenement, staan er niet in. De officiële kaart gaat altijd voor.").font(.footnote).foregroundStyle(Theme.muted)
        }
    }
    /// Alleen zones in de buurt, anders tekent de kaart er honderden.
    private var nearby: [Drone.Zone] {
        guard let spot, let zones else { return [] }
        return zones.list.filter { z in
            guard z.counts(Date()) else { return false }
            return z.shapes.contains { s in
                switch s {
                case .circle(let a, let o, let r): return Drone.meters(spot.latitude, spot.longitude, a, o) < r + 20_000
                case .polygon(let p): return z.contains(lat: spot.latitude, lon: spot.longitude) || p.contains { Drone.meters(spot.latitude, spot.longitude, $0[1], $0[0]) < 20_000 }
                }
            }
        }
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
        error = nil; typed = ""; await go(c, p.locality ?? p.name)
    }
    private func go(_ c: CLLocationCoordinate2D, _ title: String?) async {
        spot = c; name = title ?? ""
        if title == nil { name = (try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first?.locality) ?? "" }
        await reload()
    }
    private func reload() async {
        guard let spot else { return }
        isBusy = true; defer { isBusy = false }
        let known = zones
        async let storm = try? Net.direct.data(from: Drone.magnetic)
        async let weather = try? Net.direct.data(from: Drone.weather(lat: spot.latitude, lon: spot.longitude))
        async let fresh = known == nil ? DroneZones.load() : known
        let kp = Drone.storms(await storm?.0 ?? Data())
        if let data = await weather?.0 { let new = Drone.hours(data, kp: kp); if !new.isEmpty { hours = new; if error == "Het weer is nu niet op te halen." { error = nil } } } else if hours.isEmpty { error = "Het weer is nu niet op te halen." }
        zones = await fresh; zonesFailed = zones == nil
    }
}
