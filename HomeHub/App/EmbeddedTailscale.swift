import Network
import SafariServices
import SwiftUI
import WebKit
#if canImport(TailscaleKit)
import TailscaleKit
#endif

/// Tailscale in de app zelf, zonder de VPN van iOS. Alleen HomeHub gebruikt deze verbinding.
@MainActor @Observable
final class EmbeddedTailscale {
    enum State: Equatable { case off, starting, needsLogin(URL?), needsApproval, running, failed(String) }

    private(set) var state = State.off
    private(set) var isEnabled = UserDefaults.standard.bool(forKey: "embeddedTailscale")
    /// Gaat het verkeer nu via de ingebouwde verbinding?
    private(set) var isRouting = false

    private struct Status: Decodable { let BackendState: String; let AuthURL: String? }

    #if canImport(TailscaleKit)
    static let isAvailable = true
    @ObservationIgnored private var node: TailscaleNode?
    #else
    static let isAvailable = false
    #endif
    @ObservationIgnored private var starting: Task<Bool, Never>?

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tailscale", isDirectory: true)
    }

    func setEnabled(_ on: Bool) async {
        isEnabled = on
        UserDefaults.standard.set(on, forKey: "embeddedTailscale")
        if on { _ = await start() } else { await stop() }
    }

    func goDirect() { route(nil) }

    /// Start zo nodig en stuurt het verkeer via Tailscale. Geeft `false` als dat (nog) niet kan.
    func activate() async -> Bool {
        guard Self.isAvailable, isEnabled, await start() else { return false }
        #if canImport(TailscaleKit)
        for attempt in 0..<2 {
            if let node, let loop = try? await node.loopback(), let host = loop.ip, let port = loop.port.flatMap(UInt16.init(exactly:)),
               await Self.isAlive(host: host, port: port) {
                route(Net.Proxy(host: host, port: port, user: "tsnet", password: loop.proxyCredential))
                return true
            }
            // iOS ruimt de lokale verbinding op als de app lang op de achtergrond staat. Dan opnieuw starten.
            guard attempt == 0 else { break }
            await stop()
            guard await start() else { return false }
        }
        state = .failed("De ingebouwde verbinding reageert niet.")
        #endif
        return false
    }

    private func route(_ proxy: Net.Proxy?) {
        guard Net.proxy != proxy || isRouting != (proxy != nil) else { return }
        Net.use(proxy)
        WKWebsiteDataStore.default().proxyConfigurations = proxy.flatMap(Net.proxyConfiguration).map { [$0] } ?? []
        isRouting = proxy != nil
    }

    /// Wacht tot Tailscale draait. Is inloggen nodig, dan keert deze functie terug en volgt de app de status verder.
    @discardableResult
    private func start() async -> Bool {
        if state == .running { return true }
        if let starting { return await starting.value }
        let task = Task { await launch() }
        starting = task
        let result = await task.value
        starting = nil
        return result
    }

    private func launch() async -> Bool {
        #if canImport(TailscaleKit)
        if node == nil {
            state = .starting
            do {
                var folder = Self.folder
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try folder.setResourceValues(values)
                let config = Configuration(hostName: "homehub", path: folder.path, authKey: nil, controlURL: kDefaultControlURL, ephemeral: false)
                node = try await Task.detached { try TailscaleNode(config: config, logger: nil) }.value
            } catch {
                state = .failed("Tailscale start niet. (\(error.localizedDescription))")
                return false
            }
        }
        for _ in 0..<30 {
            await refresh()
            switch state {
            case .running: return true
            case .needsLogin(let url) where url != nil: return false
            case .needsApproval, .off, .failed: return false
            default: try? await Task.sleep(for: .milliseconds(500))
            }
        }
        return false
        #else
        state = .failed("Deze versie van de app bevat Tailscale niet.")
        return false
        #endif
    }

    func refresh() async {
        #if canImport(TailscaleKit)
        guard let node, let data = try? await node.statusJSON(), let status = try? JSONDecoder().decode(Status.self, from: data) else { return }
        let url = status.AuthURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        switch status.BackendState {
        case "Running": state = .running
        case "NeedsLogin": state = .needsLogin(url)
        case "NeedsMachineAuth": state = .needsApproval
        default: state = url == nil ? .starting : .needsLogin(url)
        }
        #endif
    }

    private func stop() async {
        route(nil)
        #if canImport(TailscaleKit)
        if let old = node { node = nil; try? await old.close() }
        #endif
        state = .off
    }

    /// Vergeet de aanmelding op deze iPhone.
    func forget() async {
        await stop()
        try? FileManager.default.removeItem(at: Self.folder)
        isEnabled = false
        UserDefaults.standard.set(false, forKey: "embeddedTailscale")
    }

    private static func isAlive(host: String, port: UInt16) async -> Bool {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        guard let url = URL(string: "http://\(host):\(port)/") else { return false }
        // Elk antwoord is goed: het gaat erom dat er nog iets luistert.
        do { _ = try await URLSession(configuration: config).data(from: url); return true }
        catch let error as URLError { return error.code != .cannotConnectToHost && error.code != .timedOut }
        catch { return true }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct TailscaleView: View {
    @Environment(EmbeddedTailscale.self) private var tailscale
    @Environment(Connector.self) private var connector
    @State private var showLogin = false
    @State private var isBusy = false
    @State private var confirmForget = false

    var body: some View {
        Form {
            Section {
                Toggle("Tailscale in HomeHub", isOn: Binding(get: { tailscale.isEnabled }, set: { on in
                    isBusy = true
                    Task { await tailscale.setEnabled(on); isBusy = false; await connector.reconnect() }
                }))
                .disabled(isBusy)
                if tailscale.isEnabled { status }
            } footer: {
                Text("Thuis verbindt HomeHub rechtstreeks. Buitenshuis start de app zelf Tailscale, zodat je de VPN van je iPhone niet hoeft aan te zetten.")
            }
            if tailscale.isEnabled {
                Section {
                    Button("Meld af op deze iPhone", role: .destructive) { confirmForget = true }
                } footer: { Text("HomeHub staat als apart apparaat in je Tailscale-overzicht. Zet daar het verlopen van de sleutel uit als je niet steeds opnieuw wilt inloggen.") }
            }
        }
        .navigationTitle("Tailscale")
        .sheet(isPresented: $showLogin) {
            if case .needsLogin(let url?) = tailscale.state { SafariView(url: url).ignoresSafeArea() }
        }
        .confirmationDialog("Afmelden bij Tailscale?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Meld af", role: .destructive) { Task { await tailscale.forget(); await connector.reconnect() } }
        } message: { Text("Verwijder daarna ook het apparaat homehub in het beheer van Tailscale.") }
        .task(id: tailscale.isEnabled) {
            guard tailscale.isEnabled else { return }
            await poll(every: 1.5) { await tailscale.refresh() }
        }
        .onChange(of: tailscale.state) { _, new in
            guard new == .running else { return }
            showLogin = false
            Task { await connector.reconnect() }
        }
    }

    @ViewBuilder private var status: some View {
        switch tailscale.state {
        case .off: StateBadge(text: "Staat klaar", color: .gray)
        case .starting, .needsLogin(nil): HStack { StateBadge(text: "Starten…", color: .orange); Spacer(); ProgressView() }
        case .needsLogin:
            StateBadge(text: "Log eenmalig in om dit apparaat toe te voegen", color: .orange)
            Button("Log in bij Tailscale") { showLogin = true }.font(.body.weight(.semibold))
        case .needsApproval: StateBadge(text: "Keur dit apparaat goed in het beheer van Tailscale", color: .orange)
        case .running: StateBadge(text: tailscale.isRouting ? "Verbonden via Tailscale" : "Aangemeld, nu niet nodig", color: .green)
        case .failed(let message): StateBadge(text: message, color: .red)
        }
    }
}

/// Kiest steeds de beste weg naar huis: eerst rechtstreeks, anders via de ingebouwde Tailscale.
@MainActor @Observable
final class Connector {
    @ObservationIgnored private let store: ServerStore
    @ObservationIgnored private let services: ServicesStore
    @ObservationIgnored private let tailscale: EmbeddedTailscale
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var lastTry = Date.distantPast

    init(store: ServerStore, services: ServicesStore, tailscale: EmbeddedTailscale) {
        self.store = store
        self.services = services
        self.tailscale = tailscale
    }

    func reconnect() async {
        if let running { return await running.value }
        let task = Task { await connect() }
        running = task
        await task.value
        running = nil
    }

    /// Voor als een verzoek onderweg mislukt; probeert het hooguit eens per 10 seconden.
    func recover() async {
        guard Date().timeIntervalSince(lastTry) > 10 else { return }
        await reconnect()
    }

    /// Verandert de weg pas als vaststaat dat een andere beter is. Lopende verzoeken merken dus niets van het zoeken.
    private func connect() async {
        lastTry = Date()
        guard store.isConfigured else { return }
        store.isConnecting = true
        let isConnected = await findWay()
        store.isConnecting = false
        if !isConnected { store.lost() }
        await services.resolveHomeAssistant()
    }

    private func findWay() async -> Bool {
        if await store.isReachableDirectly() {
            tailscale.goDirect()
            if await store.reconnect() { return true }
        }
        if tailscale.isRouting, await store.reconnect() { return true }
        guard await tailscale.activate() else { return await store.reconnect() }
        // De eerste verbinding via Tailscale kan even duren.
        for _ in 0..<4 {
            if await store.reconnect() { return true }
            try? await Task.sleep(for: .seconds(1))
        }
        return false
    }
}
