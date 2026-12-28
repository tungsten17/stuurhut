import SwiftUI

/// Sleutels en verbindingen voor Seerr, qBittorrent, Paperless en Home Assistant.
@MainActor @Observable
final class ServicesStore {
    private(set) var secrets: [Service: String] = [:]
    private(set) var qbittorrentUser: String
    private(set) var homeAssistantAddresses: [String]
    /// Het adres van Home Assistant dat nu werkt.
    private(set) var homeAssistantURL: URL?
    private(set) var homeAssistantUnreachable = false

    @ObservationIgnored private var torrentClient: QBittorrent?
    @ObservationIgnored private var resolveCount = 0
    private static let userKey = "qbittorrentUser", haKey = "homeAssistant"

    init() {
        let defaults = UserDefaults.standard
        qbittorrentUser = defaults.string(forKey: Self.userKey) ?? "admin"
        homeAssistantAddresses = defaults.stringArray(forKey: Self.haKey) ?? []
        for service in Service.allCases { secrets[service] = Keychain.read("service.\(service.rawValue)") }
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["HOMEHUB_DEMO"] != nil {
            for service in [Service.seerr, .paperless] { secrets[service] = "geheim" }
            if let url = env["HOMEHUB_HA"], let token = env["HOMEHUB_HA_TOKEN"] {
                homeAssistantAddresses = [url]
                secrets[.homeAssistant] = token
            }
        }
        #endif
    }

    // MARK: Verbindingen

    func baseURL(_ service: Service, _ server: ServerStore) -> URL? {
        if service == .homeAssistant { return homeAssistantURL }
        guard let container = server.containers.first(where: { service.matches($0) && $0.isRunning }) ?? server.containers.first(where: service.matches),
              let url = server.webURL(for: container), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.query = nil
        parts.fragment = nil
        if parts.path == "/" { parts.path = "" }
        return parts.url
    }

    func seerr(_ server: ServerStore) -> Seerr? {
        guard let key = secrets[.seerr], let url = baseURL(.seerr, server) else { return nil }
        return Seerr(base: url, key: key)
    }
    func paperless(_ server: ServerStore) -> Paperless? {
        guard let token = secrets[.paperless], let url = baseURL(.paperless, server) else { return nil }
        return Paperless(base: url, token: token)
    }
    func qbittorrent(_ server: ServerStore) -> QBittorrent? {
        guard let url = baseURL(.qbittorrent, server) else { return nil }
        let secret = secrets[.qbittorrent] ?? "" // Leeg: qBittorrent staat open zonder wachtwoord.
        // Hergebruik de sessie, anders logt de app bij elke verversing opnieuw in.
        if let client = torrentClient, client.base == url, client.secret == secret, client.user == qbittorrentUser { return client }
        let client = QBittorrent(base: url, user: qbittorrentUser, secret: secret)
        torrentClient = client
        return client
    }
    var homeAssistant: HomeAssistant? {
        guard let url = homeAssistantURL, let token = secrets[.homeAssistant] else { return nil }
        return HomeAssistant(base: url, token: token)
    }

    func isConfigured(_ service: Service) -> Bool {
        service == .labels || (secrets[service] != nil && (service != .homeAssistant || !homeAssistantAddresses.isEmpty))
    }

    func resolveHomeAssistant() async {
        let urls = homeAssistantAddresses.compactMap(ServerConfig.normalize)
        guard !urls.isEmpty else { homeAssistantURL = nil; return }
        resolveCount += 1
        let mine = resolveCount
        let found = await HTTP.firstReachable(urls) { await HomeAssistant.probe($0) }
        guard mine == resolveCount else { return }
        homeAssistantURL = found
        homeAssistantUnreachable = found == nil
    }

    // MARK: Bewaren

    /// Test de gegevens eerst en bewaart ze pas als ze werken.
    func connect(_ service: Service, secret input: String, user: String, addresses: [String], server: ServerStore) async throws {
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = typed.isEmpty ? (secrets[service] ?? "") : typed
        guard !secret.isEmpty || service == .qbittorrent else { throw ServiceError.unauthorized(service.title) }
        switch service {
        case .homeAssistant:
            let urls = addresses.compactMap(ServerConfig.normalize)
            guard let url = await HTTP.firstReachable(urls, { await HomeAssistant.probe($0) }) else { throw ServiceError.unreachable(service.title) }
            _ = try await HomeAssistant(base: url, token: secret).config()
            homeAssistantAddresses = addresses
            homeAssistantURL = url
            homeAssistantUnreachable = false
            UserDefaults.standard.set(addresses, forKey: Self.haKey)
        case .seerr:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            try await Seerr(base: url, key: secret).check()
        case .paperless:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            _ = try await Paperless(base: url, token: secret).documents()
        case .qbittorrent:
            guard let url = baseURL(service, server) else { throw ServiceError.unreachable(service.title) }
            _ = try await QBittorrent(base: url, user: user, secret: secret).transfer()
            qbittorrentUser = user
            UserDefaults.standard.set(user, forKey: Self.userKey)
        case .labels: return
        }
        guard Keychain.write(secret, account: "service.\(service.rawValue)") else {
            throw APIError.server("De sleutel kon niet veilig worden bewaard op deze iPhone.")
        }
        secrets[service] = secret.isEmpty ? nil : secret
    }

    func disconnect(_ service: Service) {
        Keychain.write(nil, account: "service.\(service.rawValue)")
        secrets[service] = nil
        if service == .qbittorrent { torrentClient = nil }
        if service == .homeAssistant {
            homeAssistantAddresses = []
            homeAssistantURL = nil
            UserDefaults.standard.removeObject(forKey: Self.haKey)
        }
    }
    func disconnectAll() { Service.allCases.forEach(disconnect) }
}

enum AppTab: Hashable { case start, docker, media, home, manage }

/// Laat schermen naar een ander tabblad springen.
@MainActor @Observable
final class Router {
    var tab = AppTab.start
    var mediaSection = MediaSection.discover
}
enum MediaSection: String, CaseIterable { case discover = "Ontdek", downloads = "Downloads", requests = "Aanvragen" }
