import CoreLocation
import SwiftUI

/// Het reisdagboek. iOS meldt zelf waar je een tijdje was; de app volgt je dus niet stap voor stap.
@MainActor @Observable
final class Diary: NSObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = Diary()
    static let key = "diaryOn"
    private(set) var isOn = UserDefaults.standard.bool(forKey: key)
    private(set) var isRefused = false
    private(set) var waiting: [Samen.Spot] = []
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("reisdagboek.json")

    private override init() { super.init(); if let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode([Samen.Spot].self, from: data) { waiting = list } }

    /// Ook nodig als iOS de app op de achtergrond start omdat je ergens bent aangekomen.
    func resume() { if isOn { listen() } }
    func turn(_ on: Bool) {
        isOn = on; UserDefaults.standard.set(on, forKey: Self.key)
        if on { listen(); manager?.requestAlwaysAuthorization() } else { manager?.stopMonitoringVisits(); manager = nil }
    }
    private func listen() {
        if manager == nil { manager = CLLocationManager(); manager?.delegate = self }
        manager?.startMonitoringVisits()
    }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        isRefused = [.denied, .restricted].contains(m.authorizationStatus)
        if isOn, m.authorizationStatus == .authorizedWhenInUse { m.requestAlwaysAuthorization() }
    }
    func locationManager(_ m: CLLocationManager, didVisit visit: CLVisit) {
        guard isOn, visit.horizontalAccuracy < 500 else { return }
        let came = visit.arrivalDate == .distantPast ? Date() : visit.arrivalDate
        let spot = Samen.Spot(op: (came.timeIntervalSince1970 * 1000).rounded(), tot: visit.departureDate == .distantFuture ? nil : (visit.departureDate.timeIntervalSince1970 * 1000).rounded(), lat: visit.coordinate.latitude, lon: visit.coordinate.longitude, naam: nil)
        waiting.removeAll { $0.op == spot.op }; waiting.append(spot); keep()
        Task { await name(spot) }
    }
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}

    private func name(_ spot: Samen.Spot) async {
        guard let place = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: spot.lat, longitude: spot.lon)).first, let i = waiting.firstIndex(where: { $0.op == spot.op }) else { return }
        waiting[i].naam = [place.areasOfInterest?.first ?? place.thoroughfare, place.locality].compactMap { $0 }.joined(separator: ", "); keep()
    }
    private func keep() { try? JSONEncoder().encode(waiting).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    /// Naar je server zodra die bereikbaar is. Wat verstuurd is, blijft niet op de iPhone staan.
    func send(_ client: Samen?) async {
        guard let client, !waiting.isEmpty else { return }
        for spot in waiting where (spot.naam ?? "").isEmpty { await name(spot) }
        // Waar je nu nog bent, krijgt pas later een eindtijd en blijft tot dan staan.
        let ready = waiting
        guard (try? await client.write(ready)) != nil else { return }
        waiting.removeAll { w in ready.contains(w) && w.tot != nil }; keep()
    }
    func erase(_ client: Samen?) async throws { waiting = []; keep(); guard let client else { throw ServiceError.unreachable("De server") }; try await client.eraseDiary() }
}
