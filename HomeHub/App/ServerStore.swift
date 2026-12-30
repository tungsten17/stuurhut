import SwiftUI

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

enum ContainerAction: String {
    case start, stop, restart, pause, unpause, update

    var query: String {
        switch self {
        case .start: return Q.startContainer
        case .stop: return Q.stopContainer
        case .restart: return Q.restartContainer
        case .pause: return Q.pauseContainer
        case .unpause: return Q.unpauseContainer
        case .update: return Q.updateContainer
        }
    }
}

enum VMAction {
    case start, stop, pause, resume, reboot, forceStop, reset
    var query: String {
        switch self {
        case .start: return Q.startVM
        case .stop: return Q.stopVM
        case .pause: return Q.pauseVM
        case .resume: return Q.resumeVM
        case .reboot: return Q.rebootVM
        case .forceStop: return Q.forceStopVM
        case .reset: return Q.resetVM
        }
    }
}

/// De actuele toestand van de server, gedeeld door alle schermen.
@MainActor @Observable
final class ServerStore {
    // Instellingen
    private(set) var config: ServerConfig
    private(set) var hasKey: Bool
    private(set) var customLinks: [String: String]
    var isConfigured: Bool { hasKey && !config.urls.isEmpty }

    // Verbinding
    private(set) var address: URL?
    private(set) var connectionError: String?
    var alert: AppAlert?
    /// Telt mislukte verzoeken, zodat de app op zoek gaat naar een betere weg.
    private(set) var trouble = 0
    /// Zolang de app verbinding zoekt, is een mislukt verzoek geen nieuws.
    var isConnecting = false
    @ObservationIgnored private var lastContact = Date.distantPast

    // Gegevens
    private(set) var system: SystemInfo?
    private(set) var metrics: Metrics?
    private(set) var cpuHistory: [Double] = []
    private(set) var sensors: [Sensor] = []
    private(set) var containers: [Container] = []
    private(set) var containersError: String?
    private(set) var extras: [String: ContainerExtras] = [:]
    private(set) var updates: [String: String] = [:]
    private(set) var stats: [String: ContainerStats] = [:]
    private(set) var vms: [VirtualMachine] = []
    private(set) var vmsError: String?
    private(set) var array: StorageArray?
    private(set) var arrayError: String?
    private(set) var shares: [Share] = []
    private(set) var unread: NotificationCountReply.Counts?
    private(set) var plugins: [String] = []
    private(set) var updateReport: UpdateReport?
    /// Gegevens van het hulpscript op de server.
    private(set) var extra: ServerExtra?
    private(set) var hasLoadedExtra = false
    /// Van wanneer de containers zijn, zolang er geen verbinding is.
    private(set) var rememberedAt: Date?
    /// Namen van containers en ID's van VM's waar nu een actie op loopt.
    private(set) var busy: Set<String> = []

    @ObservationIgnored private var client: UnraidClient

    private static let configKey = "server", linksKey = "customLinks", keyAccount = "apiKey"

    init() {
        config = ServerConfig(name: "Mijn server", addresses: [])
        hasKey = false
        customLinks = [:]
        client = UnraidClient(addresses: [], apiKey: "")
        reloadSaved()
        if hasKey, let old = Remembered.load("containers", as: [Container].self) { containers = old.value; rememberedAt = old.date }
    }
    /// Leest alles opnieuw uit het geheugen van dit apparaat, ook na het terugzetten van een reservekopie.
    func reloadSaved() {
        let defaults = UserDefaults.standard
        let saved = defaults.data(forKey: Self.configKey).flatMap { try? JSONDecoder().decode(ServerConfig.self, from: $0) }
        let key = Keychain.read(Self.keyAccount) ?? ""
        config = saved ?? ServerConfig(name: "Mijn server", addresses: [])
        hasKey = !key.isEmpty
        customLinks = defaults.dictionary(forKey: Self.linksKey) as? [String: String] ?? [:]
        client = UnraidClient(addresses: config.urls, apiKey: key)
        #if DEBUG
        if let demo = ProcessInfo.processInfo.environment["HOMEHUB_DEMO"] {
            self.config = ServerConfig(name: "Testserver", addresses: [demo])
            hasKey = true
            client = UnraidClient(addresses: self.config.urls, apiKey: "geheim")
        }
        #endif
    }

    // MARK: Instellingen

    /// Test de gegevens en bewaart ze pas als ze werken. Een lege sleutel betekent: houd de huidige.
    func save(_ new: ServerConfig, key: String) async throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let useKey = trimmed.isEmpty ? (Keychain.read(Self.keyAccount) ?? "") : trimmed
        guard !new.urls.isEmpty, !useKey.isEmpty else { throw APIError.notConfigured }
        let candidate = UnraidClient(addresses: new.urls, apiKey: useKey)
        let reply: SystemReply = try await candidate.run(Operation(query: Q.system))
        guard Keychain.write(useKey, account: Self.keyAccount) else {
            throw APIError.server("De sleutel kon niet veilig worden bewaard op deze iPhone.")
        }
        UserDefaults.standard.set(try JSONEncoder().encode(new), forKey: Self.configKey)
        clear()
        client = candidate
        config = new
        system = reply.info
        address = await candidate.currentAddress()
        hasKey = true
    }

    func forget() {
        Keychain.write(nil, account: Self.keyAccount)
        UserDefaults.standard.removeObject(forKey: Self.configKey)
        UserDefaults.standard.removeObject(forKey: Self.linksKey)
        clear()
        customLinks = [:]
        config = ServerConfig(name: "Mijn server", addresses: [])
        client = UnraidClient(addresses: [], apiKey: "")
        hasKey = false
    }

    private func clear() {
        system = nil; metrics = nil; cpuHistory = []; sensors = []; containers = []; extras = [:]; updates = [:]
        stats = [:]; vms = []; array = nil; shares = []; unread = nil; address = nil; plugins = []; updateReport = nil
        connectionError = nil; containersError = nil; vmsError = nil; arrayError = nil; extra = nil; rememberedAt = nil
        Remembered.forget()
    }

    func setCustomLink(_ link: String, for name: String) {
        let text = link.trimmingCharacters(in: .whitespaces)
        customLinks[name] = text.isEmpty ? nil : text
        UserDefaults.standard.set(customLinks, forKey: Self.linksKey)
    }

    // MARK: Ophalen

    func fetch<T: Decodable & Sendable>(_ query: String, _ variables: [String: JSONValue] = [:], timeout: TimeInterval = 20) async throws -> T {
        let client = self.client
        do {
            let reply: T = try await client.run(Operation(query: query, variables: variables, timeout: timeout))
            address = await client.currentAddress()
            connectionError = nil
            lastContact = Date()
            return reply
        } catch let error as APIError {
            if error == .unauthorized { connectionError = error.localizedDescription }
            if error == .unreachable {
                trouble += 1
                // Eén gemist antwoord is geen storing. Pas als het aanhoudt, meldt de app het.
                if !isConnecting && Date().timeIntervalSince(lastContact) > 12 { lost(error.localizedDescription) }
            }
            throw error
        }
    }

    /// Zoekt het juiste adres via de huidige weg.
    func reconnect() async -> Bool {
        guard isConfigured, let found = try? await client.resolve(force: true) else { return false }
        address = found
        connectionError = nil
        lastContact = Date()
        return true
    }
    func isReachableDirectly() async -> Bool { await client.isReachableDirectly() }
    func lost(_ message: String? = nil) {
        address = nil
        connectionError = message ?? APIError.unreachable.localizedDescription
    }

    func loadSystem() async {
        if let reply: SystemReply = try? await fetch(Q.system) { system = reply.info }
    }

    func loadMetrics() async {
        guard let reply: MetricsReply = try? await fetch(Q.metrics) else { return }
        metrics = reply.metrics
        if let cpu = reply.metrics.cpu?.percentTotal {
            cpuHistory.append(cpu)
            if cpuHistory.count > 40 { cpuHistory.removeFirst(cpuHistory.count - 40) }
        }
    }

    func loadTemperatures() async {
        guard let reply: TemperatureReply = try? await fetch(Q.temperature) else { return }
        sensors = reply.metrics.temperature?.sensors.filter(\.isPlausible) ?? []
    }

    var processorTemperature: Sensor? { sensors.first(where: \.isProcessor) ?? sensors.max { $0.current.value < $1.current.value } }

    func loadContainers() async {
        do {
            let reply: DockerReply<ContainerList> = try await fetch(Q.containers)
            containers = reply.docker.containers.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            containersError = nil
            rememberedAt = nil
            if let data = try? JSONEncoder().encode(containers) { Remembered.save("containers", data) }
        } catch let error as APIError {
            containersError = error.localizedDescription
        } catch {}
    }

    /// Aanvullende gegevens. De app werkt ook als deze niet beschikbaar zijn.
    func loadContainerExtras() async {
        if let reply: DockerReply<ContainerExtrasList> = try? await fetch(Q.containerExtras) {
            extras = Dictionary(reply.docker.containers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        if let reply: DockerReply<UpdateStatusList> = try? await fetch(Q.containerUpdates) {
            updates = Dictionary(reply.docker.containerUpdateStatuses.map { ($0.name, $0.updateStatus) }, uniquingKeysWith: { a, _ in a })
        }
    }

    func checkForUpdates() async {
        do {
            let _: Ignored = try await fetch(Q.refreshDigests, timeout: 180)
            await loadContainerExtras()
        } catch { show("Controleren op updates lukt niet", error) }
    }

    func followStats() async {
        guard let base = try? await client.resolve() else { return }
        for await item in StatsStream.updates(base: base, apiKey: client.apiKey) { stats[item.dockerID] = item }
    }

    func loadVMs() async {
        do {
            let reply: VMReply = try await fetch(Q.vms)
            vms = (reply.vms.domains ?? []).sorted { $0.title < $1.title }
            vmsError = nil
        } catch let error as APIError {
            vmsError = error.localizedDescription
        } catch {}
    }

    func loadArray() async {
        do {
            let reply: ArrayReply = try await fetch(Q.array)
            array = reply.array
            arrayError = nil
        } catch let error as APIError {
            arrayError = error.localizedDescription
        } catch {}
    }

    func loadShares() async {
        if let reply: SharesReply = try? await fetch(Q.shares) {
            shares = reply.shares.sorted { ($0.name ?? "") < ($1.name ?? "") }
        }
    }

    /// Leest wat het hulpscript op de server klaarzet.
    func loadExtra() async {
        if let reply: LogFileReply = try? await fetch(Q.logFile, ["path": .string(ServerExtra.path), "lines": .number(5)]), let new = ServerExtra.parse(reply.logFile.content) { extra = new }
        hasLoadedExtra = true
    }
    private func ntfy() async throws -> URL {
        if containers.isEmpty { await loadContainers() }
        guard let app = containers.first(where: { $0.name.lowercased() == "ntfy" || $0.image.contains("/ntfy") }), let url = webURL(for: app) else { throw APIError.server("De server is niet bereikbaar, of de berichtendienst ntfy draait niet.") }
        return url
    }
    func sendCopy(_ data: Data, _ id: Int) async throws {
        if ServerCopy.parts(data, id: id) != nil { return try await ServerCopy.send(data, id: id, to: try await ntfy()) }
        // Te groot voor de berichtendienst, bijvoorbeeld door foto's in het kattenpaspoort.
        if extra?.samen == nil { await loadExtra() }
        guard let client = ServicesStore.samen(self) else { throw APIError.server("De server is niet bereikbaar.") }
        try await client.copy(data, id)
    }
    /// Leest de reservekopie die op de server staat. Alleen je wachtwoord maakt hem leesbaar.
    func readCopy() async throws -> Data {
        guard let reply: LogFileReply = try? await fetch(Q.logFile, ["path": .string(ServerCopy.path), "lines": .number(5)]), reply.logFile.content.contains("salt") else { throw SettingsBackup.Problem.nothingThere }
        return Data(reply.logFile.content.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
    }
    /// Geeft het hulpscript een opdracht. Dat kijkt elke twee minuten.
    func order(_ order: ServerOrder) async throws {
        try await order.send(try await ntfy())
    }

    func loadUnread() async {
        if let reply: NotificationCountReply = try? await fetch(Q.notificationCount) { unread = reply.notifications.overview.unread }
    }

    // MARK: Containers

    func container(named name: String) -> Container? { containers.first { $0.name == name } }
    func hasUpdate(_ c: Container) -> Bool { ["UPDATE_AVAILABLE", "REBUILD_READY"].contains(updates[c.name] ?? "") }
    var updatable: [Container] { containers.filter(hasUpdate) }

    /// Containers die het netwerk van deze container gebruiken en dus mee uitvallen.
    func dependents(of c: Container) -> [Container] {
        containers.filter { $0.hostConfig?.networkMode == "container:\(c.dockerID)" || $0.hostConfig?.networkMode == "container:\(c.name)" }
    }

    func webURL(for c: Container) -> URL? {
        guard let server = address ?? config.urls.first else { return nil }
        return WebLink.url(for: c, all: containers, apiURL: extras[c.apiID]?.webUiUrl, custom: customLinks[c.name], server: server)
    }

    var webApps: [Container] { containers.filter { $0.isRunning && webURL(for: $0) != nil } }

    func perform(_ action: ContainerAction, on c: Container) async {
        guard !busy.contains(c.name) else { return }
        busy.insert(c.name)
        defer { busy.remove(c.name) }
        do {
            let _: Ignored = try await fetch(action.query, ["id": .string(c.apiID)], timeout: action == .update ? 900 : 60)
        } catch { show(c.name, error) }
        await loadContainers()
        if action == .update { await loadContainerExtras() }
    }

    /// Verslag van "Alles bijwerken".
    struct UpdateReport: Equatable {
        enum State: Equatable { case waiting, busy, done, failed(String) }
        struct Item: Identifiable, Equatable { let name: String; var state = State.waiting; var id: String { name } }
        var items: [Item]
        var isFinished = false
        var failures: Int { items.filter { if case .failed = $0.state { return true } else { return false } }.count }
    }

    /// Werkt één voor één bij, zodat je precies ziet wat wel en niet lukte.
    func updateAll() async {
        guard updateReport?.isFinished ?? true else { return }
        // Een container waar andere het netwerk van gebruiken, gaat eerst.
        let list = updatable.sorted { dependents(of: $0).count > dependents(of: $1).count }
        guard !list.isEmpty else { return }
        updateReport = UpdateReport(items: list.map { .init(name: $0.name) })
        busy.formUnion(list.map(\.name))
        defer { busy.subtract(list.map(\.name)); updateReport?.isFinished = true }
        for (i, old) in list.enumerated() {
            updateReport?.items[i].state = .busy
            // Het ID verandert als een andere container is bijgewerkt.
            let wasRunning = old.isRunning
            do {
                guard let c = container(named: old.name) else { throw APIError.server("Deze container bestaat niet meer.") }
                let _: Ignored = try await fetch(Q.updateContainer, ["id": .string(c.apiID)], timeout: 900)
                await loadContainers()
                if wasRunning, let now = container(named: old.name), !now.isRunning { throw APIError.server("Bijgewerkt, maar niet opnieuw gestart.") }
                updateReport?.items[i].state = .done
            } catch { updateReport?.items[i].state = .failed(error.localizedDescription) }
            busy.remove(old.name)
        }
        await loadContainers()
        await loadContainerExtras()
    }
    func clearReport() { updateReport = nil }

    /// Bestandsnamen van de geïnstalleerde plugins. Leeg als de sleutel dit niet mag lezen.
    func loadPlugins() async { if let reply: PluginsReply = try? await fetch(Q.plugins) { plugins = reply.installedUnraidPlugins.map { $0.split(separator: "/").last.map(String.init) ?? $0 } } }

    /// Mappen met instellingen die alleen deze container gebruikt.
    func ownFolders(of c: Container) async -> [String] {
        var all: [String: [JSONValue]] = [:]
        for item in containers {
            guard let reply: DockerReply<ContainerDetailsReply> = try? await fetch(Q.containerDetails, ["id": .string(item.apiID)]), let details = reply.docker.container else { return [] }
            all[item.name] = details.mounts ?? []
        }
        return Container.ownFolders(all[c.name], others: containers.filter { $0.name != c.name }.map { all[$0.name] })
    }

    var connectionText: String {
        guard let address else { return connectionError == nil ? "Verbinden…" : "Niet verbonden" }
        switch ServerConfig.kind(of: address) {
        case .lan: return "Thuisnetwerk"
        case .tailscale: return "Tailscale"
        case .internet: return "Internet"
        }
    }

    func setAutostart(_ on: Bool, for c: Container) async {
        busy.insert(c.name)
        defer { busy.remove(c.name) }
        do {
            // Eerst verversen: Unraid vervangt de hele lijst, dus die moet actueel en compleet zijn.
            let fresh: DockerReply<ContainerList> = try await fetch(Q.containers)
            let entries = AutostartPlan.entries(fresh.docker.containers, changing: c.name, to: on)
            let _: Ignored = try await fetch(Q.autostart, ["entries": entries])
        } catch { show(c.name, error) }
        await loadContainers()
    }

    func remove(_ c: Container, withImage: Bool) async -> Bool {
        busy.insert(c.name)
        defer { busy.remove(c.name) }
        do {
            let _: Ignored = try await fetch(Q.removeContainer, ["id": .string(c.apiID), "withImage": .bool(withImage)], timeout: 120)
            await loadContainers()
            return true
        } catch {
            show(c.name, error)
            await loadContainers()
            return false
        }
    }

    // MARK: VM's, opslag en meldingen

    func perform(_ action: VMAction, on vm: VirtualMachine) async {
        guard !busy.contains(vm.id) else { return }
        busy.insert(vm.id)
        defer { busy.remove(vm.id) }
        do { let _: Ignored = try await fetch(action.query, ["id": .string(vm.id)], timeout: 60) }
        catch { show(vm.title, error) }
        await loadVMs()
    }

    func runArray(_ query: String, _ variables: [String: JSONValue] = [:]) async {
        guard !busy.contains("array") else { return }
        busy.insert("array")
        defer { busy.remove("array") }
        do { let _: Ignored = try await fetch(query, variables, timeout: 180) }
        catch { show("Opslag", error) }
        await loadArray()
    }

    func show(_ title: String, _ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        alert = AppAlert(title: title, message: error.localizedDescription)
    }
}
