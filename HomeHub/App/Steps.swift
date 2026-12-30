import CoreMotion
import Foundation

/// Je stappen van de laatste zeven dagen, uit de stappenteller van de iPhone zelf.
@MainActor
enum Steps {
    static let key = "shareSteps"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }
    static var isRefused: Bool { [.denied, .restricted].contains(CMPedometer.authorizationStatus()) }
    private static let meter = CMPedometer()

    static func week() async -> [String: Int]? {
        guard isAvailable, !isRefused else { return nil }
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        var all: [String: Int] = [:]
        for n in 0..<7 {
            guard let from = calendar.date(byAdding: .day, value: -n, to: today), let to = calendar.date(byAdding: .day, value: 1, to: from) else { continue }
            if let steps = await count(from, min(to, Date())) { all[Samen.text(from)] = steps }
        }
        return all.isEmpty ? nil : all
    }
    nonisolated private static func count(_ from: Date, _ to: Date) async -> Int? {
        let meter = await meter
        return await withCheckedContinuation { done in meter.queryPedometerData(from: from, to: to) { data, _ in done.resume(returning: data?.numberOfSteps.intValue) } }
    }
}
