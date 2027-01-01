import Foundation

// MARK: Systeem

struct SystemReply: Decodable, Sendable { let info: SystemInfo }
struct SystemInfo: Decodable, Sendable {
    struct OS: Decodable, Sendable { let distro, release, kernel, hostname, uptime: String? }
    struct CPU: Decodable, Sendable { let brand: String?; let cores, threads: Int? }
    struct Versions: Decodable, Sendable {
        struct Core: Decodable, Sendable { let unraid, api: String? }
        let core: Core?
    }
    let os: OS?
    let cpu: CPU?
    let versions: Versions?
}

struct MetricsReply: Decodable, Sendable { let metrics: Metrics }
struct Metrics: Decodable, Sendable {
    struct CPU: Decodable, Sendable {
        struct Load: Decodable, Sendable { let percentTotal: Double }
        let percentTotal: Double
        let cpus: [Load]
    }
    struct Memory: Decodable, Sendable { let total, used, available: BigNumber; let percentTotal: Double }
    struct Network: Decodable, Sendable { let name: String; let operstate: String?; let rxSec, txSec: Double }
    let cpu: CPU?
    let memory: Memory?
    let network: [Network]

    /// De echte netwerkpoort, niet de virtuele poorten van containers.
    var uplink: Network? {
        for prefix in ["br0", "bond0", "eth0"] {
            if let match = network.first(where: { $0.name == prefix }) { return match }
        }
        return network.first { $0.operstate == "up" && !$0.name.hasPrefix("veth") && !$0.name.hasPrefix("docker") }
    }
}

struct TemperatureReply: Decodable, Sendable {
    struct Wrapper: Decodable, Sendable { let temperature: Readings? }
    struct Readings: Decodable, Sendable { let sensors: [Sensor] }
    let metrics: Wrapper
}
struct Sensor: Decodable, Identifiable, Sendable {
    struct Reading: Decodable, Sendable { let value: Double; let unit: String; let status: String }
    let id, name, type: String
    let current: Reading

    /// Unraid meldt spanning en vermogen ook als temperatuur; die vallen hiermee weg.
    var isPlausible: Bool {
        let key = id.lowercased()
        if key.contains("power") || key.contains(":in0") || key.contains(":in1") || key.contains("fan") { return false }
        return current.value > 5 && current.value < 150
    }
    var isProcessor: Bool {
        let key = id.lowercased()
        return ["k10temp", "coretemp", "zenpower", "cpu"].contains { key.contains($0) }
    }
}

// MARK: Docker

struct DockerReply<T: Decodable & Sendable>: Decodable, Sendable { let docker: T }
struct ContainerList: Decodable, Sendable { let containers: [Container] }

struct Container: Codable, Identifiable, Equatable, Sendable {
    struct Port: Codable, Equatable, Hashable, Sendable {
        let ip: String?
        let privatePort, publicPort: Int?
        let type: String
    }
    struct HostConfig: Codable, Equatable, Sendable { let networkMode: String }

    /// API-ID. Verandert na een update, gebruik daarom `name` om een container te onthouden.
    let apiID: String
    let names: [String]
    let image: String
    let state: String
    let status: String
    let autoStart: Bool
    let autoStartOrder: Int?
    let autoStartWait: Int?
    let labels: JSONValue?
    let hostConfig: HostConfig?
    let ports: [Port]

    enum CodingKeys: String, CodingKey {
        case apiID = "id"
        case names, image, state, status, autoStart, autoStartOrder, autoStartWait, labels, hostConfig, ports
    }

    var name: String {
        let first = names.first ?? "?"
        return first.hasPrefix("/") ? String(first.dropFirst()) : first
    }
    var id: String { name }
    var dockerID: String { apiID.split(separator: ":").last.map(String.init) ?? apiID }
    var isRunning: Bool { state == "RUNNING" }
    var isPaused: Bool { state == "PAUSED" }
    /// Het schermpje in de serverkast mag gewoon uit staan. Dat is geen probleem.
    var mayRest: Bool { name.lowercased().contains("turing") }
    var isUnhealthy: Bool { status.contains("(unhealthy)") }
    var stateLabel: String { isPaused ? "Gepauzeerd" : isRunning ? (isUnhealthy ? "Ongezond" : "Actief") : "Gestopt" }
}

struct ContainerExtrasList: Decodable, Sendable { let containers: [ContainerExtras] }
struct ContainerExtras: Decodable, Sendable {
    let id: String
    let iconUrl, webUiUrl, shell: String?
}

struct PluginsReply: Decodable, Sendable { let installedUnraidPlugins: [String] }

struct UpdateStatusList: Decodable, Sendable {
    struct Item: Decodable, Sendable { let name, updateStatus: String }
    let containerUpdateStatuses: [Item]
}

struct ContainerLogs: Decodable, Sendable {
    struct Lines: Decodable, Sendable { let lines: [Line] }
    struct Line: Decodable, Sendable { let timestamp, message: String }
    let logs: Lines
}

extension Container {
    /// "Up 39 hours (healthy)" wordt "Draait 39 uur".
    var statusText: String {
        let units = ["second": ("seconde", "seconden"), "minute": ("minuut", "minuten"), "hour": ("uur", "uur"), "day": ("dag", "dagen"), "week": ("week", "weken"), "month": ("maand", "maanden"), "year": ("jaar", "jaar")]
        let plain = status.replacingOccurrences(of: "\\s*\\([^)]*\\)", with: "", options: .regularExpression)
        let words = plain.replacingOccurrences(of: "Less than a", with: "1").replacingOccurrences(of: "About an", with: "1").replacingOccurrences(of: "About a", with: "1").split(separator: " ").map(String.init)
        guard words.count >= 3, let n = Int(words[1]), let unit = units[words[2].hasSuffix("s") ? String(words[2].dropLast()) : words[2]] else { return status == "Created" ? "Nog niet gestart" : status }
        let time = "\(n) \(n == 1 ? unit.0 : unit.1)"
        return words[0] == "Up" ? "Draait \(time)" : "\(time) geleden gestopt"
    }
}

struct ContainerDetailsReply: Decodable, Sendable {
    struct Details: Decodable, Sendable { let command: String; let created: Int; let mounts: [JSONValue]? }
    let container: Details?
}

struct ContainerStats: Decodable, Equatable, Sendable {
    let id: String
    let cpuPercent: Double
    let memUsage: String
    let memPercent: Double
    let netIO, blockIO: String

    /// De eerste regel van de stream kan een stuurteken voor de ID hebben, dus alleen het eind telt.
    var dockerID: String { String(id.suffix(64)) }
    var memory: String { memUsage.components(separatedBy: " / ").first ?? memUsage }
}

/// Resultaat dat we niet nodig hebben.
struct Ignored: Decodable, Sendable { init(from decoder: Decoder) throws {} }

enum AutostartPlan {
    /// Unraid vervangt bij elke wijziging de hele lijst. Daarom sturen we alles mee, in de bestaande volgorde.
    static func entries(_ containers: [Container], changing name: String, to enabled: Bool) -> JSONValue {
        let ordered = containers.enumerated().sorted {
            let a = $0.element.autoStartOrder ?? Int.max, b = $1.element.autoStartOrder ?? Int.max
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
        return .array(ordered.map { c in
            var entry: [String: JSONValue] = [
                "id": .string(c.apiID),
                "autoStart": .bool(c.name == name ? enabled : c.autoStart),
            ]
            if let wait = c.autoStartWait { entry["wait"] = .number(Double(wait)) }
            return .object(entry)
        })
    }
}

// MARK: VM's

struct VMReply: Decodable, Sendable {
    struct List: Decodable, Sendable { let domains: [VirtualMachine]? }
    let vms: List
}
struct VirtualMachine: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String?
    let state: String
    var title: String { name ?? "Naamloos" }
    var isRunning: Bool { state == "RUNNING" || state == "IDLE" }
    var isPaused: Bool { state == "PAUSED" || state == "PMSUSPENDED" }
    var stateLabel: String {
        if isRunning { return "Actief" }
        if isPaused { return "Gepauzeerd" }
        return state == "CRASHED" ? "Vastgelopen" : state == "SHUTDOWN" ? "Sluit af" : "Uit"
    }
}

// MARK: Opslag

struct ArrayReply: Decodable, Sendable { let array: StorageArray }
struct StorageArray: Decodable, Sendable {
    struct Capacity: Decodable, Sendable {
        struct Size: Decodable, Sendable { let free, used, total: BigNumber }
        let kilobytes: Size
    }
    struct Parity: Decodable, Sendable {
        let status: String
        let progress: Int?
        let speed: String?
        let errors: Int?
        let running, paused: Bool?
    }
    let state: String
    let capacity: Capacity
    let parityCheckStatus: Parity
    let boot: Disk?
    let parities, disks, caches: [Disk]

    var isStarted: Bool { state == "STARTED" }
    var stateLabel: String { isStarted ? "Gestart" : state == "STOPPED" ? "Gestopt" : state.replacingOccurrences(of: "_", with: " ").capitalized }
    var hasParity: Bool { parities.contains { ($0.size?.value ?? 0) > 0 } }
}
struct Disk: Decodable, Identifiable, Sendable {
    let id: String
    let name, device: String?
    let size: BigNumber?
    let status: String?
    let temp: Int?
    let numErrors, fsSize, fsFree, fsUsed: BigNumber?
    var isHealthy: Bool { status == nil || status == "DISK_OK" }
    var isPresent: Bool { status != "DISK_NP" }
    var fraction: Double? {
        guard let used = fsUsed?.value, let total = fsSize?.value, total > 0 else { return nil }
        return min(max(used / total, 0), 1)
    }
}
struct SharesReply: Decodable, Sendable { let shares: [Share] }
struct Share: Decodable, Identifiable, Sendable {
    let id: String
    let name, comment: String?
    let free, used: BigNumber?
}

// MARK: Meldingen en logs

struct NotificationCountReply: Decodable, Sendable {
    struct Wrapper: Decodable, Sendable { let overview: Overview }
    struct Overview: Decodable, Sendable { let unread: Counts }
    struct Counts: Decodable, Sendable { let info, warning, alert, total: Int }
    let notifications: Wrapper
}
struct NotificationsReply: Decodable, Sendable {
    struct Wrapper: Decodable, Sendable { let list: [ServerNotification] }
    let notifications: Wrapper
}
struct ServerNotification: Decodable, Identifiable, Sendable {
    let id, title, subject, description, importance: String
    let timestamp, formattedTimestamp: String?
}
struct LogFilesReply: Decodable, Sendable { let logFiles: [LogFile] }
struct LogFile: Decodable, Identifiable, Hashable, Sendable {
    let name, path: String
    let size: Int
    let modifiedAt: String
    var id: String { path }
}
struct LogFileReply: Decodable, Sendable {
    struct Content: Decodable, Sendable { let content: String; let totalLines: Int }
    let logFile: Content
}
