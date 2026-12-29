import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Network)
import Network
#endif

/// Eén plek die bepaalt hoe de app met het netwerk praat: rechtstreeks, of via de ingebouwde Tailscale.
enum Net {
    struct Proxy: Equatable, Sendable { let host: String; let port: UInt16; let user, password: String }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current: Proxy?
    nonisolated(unsafe) private static var cached: URLSession?

    static var proxy: Proxy? { lock.lock(); defer { lock.unlock() }; return current }

    static func use(_ proxy: Proxy?) {
        lock.lock()
        defer { lock.unlock() }
        guard proxy != current else { return }
        current = proxy
        cached?.finishTasksAndInvalidate()
        cached = nil
    }

    /// Gedeelde sessie, zonder cookies of cache op schijf.
    static var session: URLSession {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        let new = URLSession(configuration: configuration(current))
        cached = new
        return new
    }

    /// Altijd rechtstreeks, om te kijken of je thuis bent zonder de lopende verbinding te verstoren.
    static let direct = URLSession(configuration: configuration(nil))

    static func newSession() -> URLSession { URLSession(configuration: configuration(proxy)) }

    private static func configuration(_ proxy: Proxy?) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 1800
        config.httpCookieStorage = nil
        #if canImport(Network)
        if let proxy, let setup = proxyConfiguration(proxy) { config.proxyConfigurations = [setup] }
        #endif
        return config
    }

    #if canImport(Network)
    static func proxyConfiguration(_ proxy: Proxy) -> ProxyConfiguration? {
        guard let port = NWEndpoint.Port(rawValue: proxy.port) else { return nil }
        var setup = ProxyConfiguration(socksv5Proxy: .hostPort(host: NWEndpoint.Host(proxy.host), port: port))
        setup.applyCredential(username: proxy.user, password: proxy.password)
        return setup
    }
    #endif
}
