import SwiftUI

/// De stand van Samen: klusjes, voorraad, aftellen en wat het huis vandaag deed.
@MainActor @Observable
final class Together {
    static let shared = Together()
    private(set) var state: Samen.State? { didSet { if let own = state?.eigenplekken { Place.own = own } } }
    private(set) var error: String?
    @ObservationIgnored private var lastPush = Date.distantPast

    func load(_ services: ServicesStore, _ store: ServerStore) async {
        guard let client = services.samen(store) else { return }
        do { let new = try await client.state(); if !Task.isCancelled { if new != state { state = new }; error = nil } }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
        await push(client, services, store)
    }
    /// Voert iets uit en toont direct de nieuwe stand. Geeft terug of het lukte.
    @discardableResult func act(_ action: String, _ data: [String: JSONValue] = [:], _ services: ServicesStore, _ store: ServerStore) async -> Bool {
        guard let client = services.samen(store) else { store.alert = AppAlert(title: "Samen", message: "De server is nu niet bereikbaar."); return false }
        do { state = try await client.act(action, data); return true } catch { store.show("Samen", error); return false }
    }

    /// Eén keer per half uur: je vrije dagen, wat er te eten is en je stappen. Zo weet de webapp dat ook.
    private func push(_ client: Samen, _ services: ServicesStore, _ store: ServerStore) async {
        guard Date().timeIntervalSince(lastPush) > 1800, ProcessInfo.processInfo.environment["HOMEHUB_DEMO"] == nil else { return }
        lastPush = Date()
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        if let home = services.homeAssistant, let list = try? await home.states(), let roster = HomePick.roster(list), let end = calendar.date(byAdding: .day, value: 35, to: today),
           let work = try? await home.work(roster.id, from: today, to: end), let last = work.last?.start {
            let busy = Set(work.map { calendar.startOfDay(for: $0.start) })
            // Na de laatste bekende dienst weten we het niet, dus dat telt niet als vrij.
            let known = (0..<35).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.filter { $0 <= last }
            _ = try? await client.act("rooster", ["vrij": .array(known.filter { !busy.contains($0) }.map { .string(Samen.text($0)) }), "bezet": .array(known.filter(busy.contains).map { .string(Samen.text($0)) })])
        }
        if let kitchen = services.mealie(store), let recipes = try? await kitchen.recipes() { _ = try? await client.act("maaltijden", ["lijst": .array(recipes.prefix(60).map { .string($0.name) })]) }
        if Steps.isOn, let days = await Steps.week() { if let new = try? await client.act("stappen", ["dagen": .object(days.mapValues { .number(Double($0)) })]) { state = new } }
    }
    func pushSoon() { lastPush = .distantPast }
}

extension ServicesStore {
    /// Het adres en de sleutel komen van je server zelf, dus hier hoef je niets in te vullen.
    func samen(_ server: ServerStore) -> Samen? { Self.samen(server) }
    static func samen(_ server: ServerStore) -> Samen? {
        guard let info = server.extra?.samen, let address = server.address ?? server.config.urls.first, var parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "http"; parts.port = info.poort; parts.path = ""; parts.query = nil; parts.user = nil; parts.password = nil
        return parts.url.map { Samen(base: $0, key: info.sleutel) }
    }
}
