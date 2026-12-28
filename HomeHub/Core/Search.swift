import Foundation

/// Bepaalt of iets bij de zoektekst past. Elk woord moet ergens voorkomen; hoofdletters en accenten tellen niet mee.
enum Match {
    static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nl")) }
    static func hit(_ search: String, _ fields: [String?]) -> Bool {
        let words = fold(search).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return false }
        let all = fold(fields.compactMap { $0 }.joined(separator: " "))
        return words.allSatisfy { all.contains($0) }
    }
    /// Treffers, met de namen die met de zoektekst beginnen vooraan.
    static func filter<T>(_ items: [T], _ search: String, name: (T) -> String, more: (T) -> [String?] = { _ in [] }) -> [T] {
        let start = fold(search).trimmingCharacters(in: .whitespaces)
        func rank(_ item: T) -> Int { let n = fold(name(item)); return n.hasPrefix(start) ? 0 : n.contains(start) ? 1 : 2 }
        return items.filter { hit(search, [name($0)] + more($0)) }.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

extension HAState {
    static let switchable: Set<String> = ["light", "switch", "input_boolean", "fan"]
    static let runnable: Set<String> = ["automation", "script", "scene"]
    /// Ring geeft als stilstaand beeld de laatste opname, niet wat er nu te zien is.
    var showsRecording: Bool { domain == "camera" && attributes["last_video_id"] != nil }
    var canSwitch: Bool { Self.switchable.contains(domain) && isAvailable && state != "unknown" }

    var kind: String {
        let names = ["light": "Lamp", "switch": "Schakelaar", "input_boolean": "Schakelaar", "fan": "Ventilator", "sensor": "Sensor", "binary_sensor": "Sensor", "climate": "Klimaat",
                     "cover": "Zonwering of deur", "lock": "Slot", "media_player": "Mediaspeler", "camera": "Camera", "person": "Persoon", "device_tracker": "Locatie", "button": "Knop", "update": "Update",
                     "automation": "Automatisering", "script": "Script", "scene": "Scène", "vacuum": "Stofzuiger", "alarm_control_panel": "Alarm", "weather": "Weer", "calendar": "Agenda", "number": "Waarde", "select": "Keuze"]
        return names[domain] ?? domain.replacingOccurrences(of: "_", with: " ").capitalized
    }
    var symbol: String {
        let names = ["light": "lightbulb", "switch": "switch.2", "input_boolean": "switch.2", "fan": "fan", "climate": "thermometer.medium", "lock": "lock", "media_player": "play.rectangle", "camera": "video",
                     "person": "person", "device_tracker": "location", "automation": "wand.and.stars", "script": "play.square", "scene": "paintbrush", "update": "arrow.up.circle", "weather": "cloud.sun", "calendar": "calendar"]
        return names[domain] ?? "gauge.with.dots.needle.33percent"
    }
    var stateText: String {
        switch state {
        case "on": return "Aan"
        case "off": return "Uit"
        case "unavailable": return "Niet bereikbaar"
        case "unknown": return "Onbekend"
        case "home": return "Thuis"
        case "not_home": return "Weg"
        case "open": return "Open"
        case "closed": return "Dicht"
        case "locked": return "Op slot"
        case "unlocked": return "Van slot"
        case "playing": return "Speelt af"
        case "paused": return "Gepauzeerd"
        case "idle", "standby": return "Rust"
        default:
            if ["button", "scene", "event"].contains(domain) { return "" }
            return [state, attributes["unit_of_measurement"]?.text].compactMap { $0 }.joined(separator: " ")
        }
    }
}

extension Jellyfin {
    private struct Found: Decodable { let Items: [JellyfinItem] }
    private struct Person: Decodable { let Id: String }
    /// Zoekt in de eigen films en series.
    func search(_ text: String) async throws -> [JellyfinItem] {
        let headers = ["Authorization": "MediaBrowser Token=\"\(key)\""]
        let users: [Person] = try HTTP.decode("Jellyfin", try await HTTP.send("Jellyfin", base, "/Users", headers: headers))
        guard let user = users.first else { return [] }
        let query = [("userId", user.Id), ("searchTerm", text), ("recursive", "true"), ("includeItemTypes", "Movie,Series"), ("limit", "30")]
        let reply: Found = try HTTP.decode("Jellyfin", try await HTTP.send("Jellyfin", base, "/Items", query: query, headers: headers))
        return reply.Items
    }
}
