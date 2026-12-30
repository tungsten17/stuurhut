import AppIntents
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// De snoozepot: wat je versnoezelt, telt op bij Bespaard. Er gaat geen echt geld heen en weer.
enum WakeStore {
    static let lampKey = "wakeLamp", account = "wakeHouse"
    static let todayKey = "wakeSnoozesToday"
    static var saved: Saved {
        get { Box.read(UserDefaults.standard.string(forKey: Saved.key) ?? "", Saved()) }
        set { UserDefaults.standard.set(Box.text(newValue), forKey: Saved.key) }
    }
    static var plan: WakePlan { Box.read(UserDefaults.standard.string(forKey: WakePlan.key) ?? "", WakePlan()) }
    private struct House: Codable { let urls: [String]; let token: String }

    /// Je iPhone is 's ochtends nog op slot. Daarom staat de toegang tot Home Assistant apart klaar voor de wekker.
    @MainActor static func prepare(_ services: ServicesStore, on: Bool) {
        guard on, plan.light, let token = services.secrets[.homeAssistant], let data = try? JSONEncoder().encode(House(urls: services.homeAssistantAddresses, token: token)) else { Keychain.write(nil, account: account); return }
        Keychain.write(String(decoding: data, as: UTF8.self), account: account, whileLocked: true)
    }
    /// Telt één snooze en geeft terug de hoeveelste het vandaag is.
    static func countSnooze() -> Int {
        var s = saved; s.snooze(); saved = s
        let d = UserDefaults.standard, day = Samen.text(Date()), parts = (d.string(forKey: todayKey) ?? "").split(separator: "|")
        let n = parts.count == 2 && parts[0] == day ? (Int(parts[1]) ?? 0) + 1 : 1
        d.set("\(day)|\(n)", forKey: todayKey)
        return n
    }
    /// Elke snooze maakt de lamp feller. Bij de derde is het gewoon dag.
    static func brighten(_ n: Int) async {
        guard plan.light, let lamp = UserDefaults.standard.string(forKey: lampKey), !lamp.isEmpty, let text = Keychain.read(account), let house = try? JSONDecoder().decode(House.self, from: Data(text.utf8)) else { return }
        for url in house.urls.compactMap(URL.init(string:)) where await HomeAssistant.probe(url) {
            try? await HomeAssistant(base: url, token: house.token).service("light", "turn_on", data: ["entity_id": .string(lamp), "brightness_pct": .number([15, 40, 75, 100][min(n, 3)]), "transition": .number(4)])
            return
        }
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct WakeData: AlarmMetadata {}

@available(iOS 26.0, *)
struct SnoozeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        // Eerst de nieuwe wekker, dan pas de rest. Zo word je hoe dan ook weer gewekt.
        try await WakeAlarms.set(Date().addingTimeInterval(Double(WakeStore.plan.snooze) * 60), snoozed: true)
        await WakeStore.brighten(WakeStore.countSnooze())
        return .result()
    }
}
@available(iOS 26.0, *)
struct AwakeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Ik ben wakker"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await WakeStore.brighten(1); return .result() }
}

@available(iOS 26.0, *)
enum WakeAlarms {
    static func allow() async -> Bool {
        if AlarmManager.shared.authorizationState == .authorized { return true }
        return (try? await AlarmManager.shared.requestAuthorization()) == .authorized
    }
    static func set(_ date: Date, snoozed: Bool = false) async throws {
        let euro = Saved.money(WakeStore.saved.perSnooze)
        let title: LocalizedStringResource = snoozed ? "Nog een keer. Goedemorgen." : "Goedemorgen"
        let snooze = AlarmButton(text: "Snooze (\(euro))", textColor: .white, systemImageName: "zzz")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) { alert = AlarmPresentation.Alert(title: title, secondaryButton: snooze, secondaryButtonBehavior: .custom) }
        else { alert = AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Ik ben wakker", textColor: .white, systemImageName: "sun.max.fill"), secondaryButton: snooze, secondaryButtonBehavior: .custom) }
        let look = AlarmAttributes<WakeData>(presentation: AlarmPresentation(alert: alert), metadata: WakeData(), tintColor: .orange)
        _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: .alarm(schedule: .fixed(date), attributes: look, stopIntent: AwakeIntent(), secondaryIntent: SnoozeIntent()))
    }
    static func all() -> [Date] {
        ((try? AlarmManager.shared.alarms) ?? []).compactMap { a in if case .fixed(let d)? = a.schedule { return d } else { return nil } }.sorted()
    }
    static func clear() { for a in (try? AlarmManager.shared.alarms) ?? [] { try? AlarmManager.shared.cancel(id: a.id) } }
}
#endif

/// Zet de wekkers voor de komende diensten.
@MainActor
enum Wake {
    static var isAvailable: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }
    static var dates: [Date] {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return WakeAlarms.all() }
        #endif
        return []
    }
    /// Geeft een foutmelding terug, of niets als het goed ging.
    static func plan(_ services: ServicesStore, extra: Date? = nil) async -> String? {
        #if canImport(AlarmKit)
        guard #available(iOS 26.0, *) else { return "De wekker werkt vanaf iOS 26." }
        let plan = WakeStore.plan
        WakeStore.prepare(services, on: plan.isOn || extra != nil)
        if !plan.isOn && extra == nil { WakeAlarms.clear(); return nil }
        guard await WakeAlarms.allow() else { return "Geef HomeHub toegang tot wekkers in de Instellingen van je iPhone." }
        var moments: [Date] = []
        if plan.isOn {
            // Eerst het rooster ophalen, daarna pas de oude wekkers weghalen. Zonder verbinding blijven ze dus staan.
            guard let home = services.homeAssistant, let states = try? await home.states(), let roster = HomePick.roster(states), let end = Calendar.current.date(byAdding: .day, value: 14, to: Date()), let work = try? await home.work(roster.id, from: Date(), to: end) else { return "Je rooster is nu niet te lezen. De wekkers die al stonden, blijven staan." }
            moments = WakePlan.moments(work.map(\.start), before: plan.before)
        }
        if let extra { moments.append(extra) }
        // Een snooze die nog loopt, laten we met rust.
        let soon = Date().addingTimeInterval(1800)
        if WakeAlarms.all().contains(where: { $0 < soon }) && extra == nil { return nil }
        let old = WakeAlarms.all()
        do {
            if plan.isOn { WakeAlarms.clear() }
            for d in Set(moments).sorted() where plan.isOn || !old.contains(d) { try await WakeAlarms.set(d) }
            return nil
        } catch { return "De wekker zetten lukt niet: \(error.localizedDescription)" }
        #else
        return "De wekker werkt vanaf iOS 26."
        #endif
    }
}
