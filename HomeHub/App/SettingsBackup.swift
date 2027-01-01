import AppIntents
import CommonCrypto
import CryptoKit
import SwiftUI

/// Alle instellingen, sleutels en wachtwoorden in één versleuteld bestand op je eigen server.
/// Zonder je wachtwoord kan niemand het lezen, ook de server niet.
@MainActor @Observable
final class SettingsBackup {
    enum Problem: LocalizedError {
        case password, unreadable, noFile, tooShort, keychain, noServer, nothingThere, locked
        var errorDescription: String? {
            switch self {
            case .password: return "Dit wachtwoord past niet bij de reservekopie."
            case .unreadable: return "Dit is geen reservekopie van HomeHub."
            case .noFile: return "Het bestand is niet te openen."
            case .noServer: return "De server is niet bereikbaar."
            case .nothingThere: return "Op de server staat nog geen reservekopie."
            case .locked: return "Kies eerst in HomeHub bij Beheer, Reservekopie een wachtwoord. En ontgrendel je iPhone."
            case .tooShort: return "Kies een wachtwoord van minstens 8 tekens."
            case .keychain: return "Het wachtwoord kon niet veilig worden bewaard op dit apparaat."
            }
        }
    }
    private struct File: Codable { let version, rounds: Int; let salt, box: Data; let updated: Date; let device: String }
    private struct Content: Codable { var settings: [String: Data]; var secrets: [String: String]; var known: [String]? }

    nonisolated static let filename = "HomeHub reservekopie.homehub"
    private static let passwordAccount = "backupPassword", oldKey = "backupBookmark", onKey = "backupServer", sentKey = "backupSent", stampKey = "backupStamp", hashKey = "backupHash"
    /// Wat alleen bij dit apparaat hoort, gaat niet mee.
    private static let settings = ["server", "customLinks", "qbittorrentUser", "calibreUser", "homeAssistant", "sitesWithLogin", "haDashboard", "startLayout", "documentGrouping", "documentGrid", "hiddenCameras",
                                   "showUnraidMenu", "unraidPages", Theme.presetKey, Theme.ownKey, Theme.modeKey, MenuLayout.key, QuickControls.key, "ownerName", "bellCamera", AppLock.extraKey,
                                   "energyPrice", "allOffKeep", "announceSpeaker", OwnParcels.key, OwnParcels.postcodeKey, PinnedPapers.favoritesKey, Wish.key, "dockerGroups", "letterName", "letterAddress", "letterPlace", "parcelArchive", "expiryDismissed", Regular.key, "ahList", "tvApps"]
        + added
    /// Wat er sinds 5.3 bij kwam. Een oudere kopie kent deze niet; dan blijft staan wat je nu hebt.
    private static let added = ["faceIDLock", "alarmsOnlyUrgent", "reminderPlace", "remoteTarget", "recentSearches", "doorSeen", "movieNight", ParcelNotes.key, LookAlike.keptKey, PinnedPapers.offlineKey, "neverSaveLogin"] + NewSettings.keys
    private static let rounds = 400_000

    private(set) var lastSaved = UserDefaults.standard.object(forKey: stampKey) as? Date
    private(set) var isOn = UserDefaults.standard.bool(forKey: onKey)
    /// Tijdstip van de laatste kopie die is verstuurd. De server meldt later dat hij binnen is.
    private(set) var sent = UserDefaults.standard.integer(forKey: sentKey)
    private(set) var isBusy = false
    var error: String?
    @ObservationIgnored var onRestore: () -> Void = {}
    /// Hoe het bestand bij de server komt en terug. Dat regelt de app, want die kent de verbinding.
    @ObservationIgnored var upload: (Data, Int) async throws -> Void = { _, _ in throw Problem.noServer }
    @ObservationIgnored var download: () async throws -> Data = { throw Problem.noServer }

    // MARK: Aanzetten

    /// Maakt een nieuwe reservekopie op de server. Het wachtwoord gaat in de sleutelhanger, voor het automatisch bijwerken.
    func create(password: String) async throws {
        guard password.count >= 8 else { throw Problem.tooShort }
        isBusy = true
        defer { isBusy = false }
        let content = Self.collect()
        try await deliver(try await Self.seal(content, password))
        guard Keychain.write(password, account: Self.passwordAccount) else { throw Problem.keychain }
        turnOn()
        remember(Self.hash(content), Date())
        error = nil
    }
    /// Een los bestand om zelf te bewaren, met hetzelfde wachtwoord als je kopie op de server.
    func export(password: String? = nil) async throws -> URL {
        guard let password = password ?? Keychain.read(Self.passwordAccount), password.count >= 8 else { throw Problem.tooShort }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Self.filename)
        try await Self.seal(Self.collect(), password).write(to: url, options: .atomic)
        return url
    }
    static let driveKey = "backupDrive"
    /// De versleutelde kopie voor de app Opdrachten, die hem in iCloud Drive zet. Werkt zodra je een wachtwoord hebt gekozen.
    static func copyForShortcuts() async throws -> Data {
        guard let password = Keychain.read(passwordAccount) else { throw Problem.locked }
        let content = collect()
        guard content.secrets["apiKey"] != nil else { throw Problem.locked }
        let data = try await seal(content, password)
        UserDefaults.standard.set(Date(), forKey: driveKey)
        return data
    }
    /// Schrijft alle sleutels één keer opnieuw weg, zodat ze meegaan als je overstapt op een nieuwe iPhone.
    static func refreshKeychain() {
        let key = "keychainMoves"
        guard !UserDefaults.standard.bool(forKey: key), let api = Keychain.read("apiKey") else { return }
        let all = collect().secrets
        for (account, value) in all where account != SteamStore.account { Keychain.write(value, account: account) }
        if let password = Keychain.read(passwordAccount) { Keychain.write(password, account: passwordAccount) }
        if Keychain.read("apiKey") == api { UserDefaults.standard.set(true, forKey: key) }
    }
    func restore(file url: URL, password: String) async throws {
        guard let data = try? Data(contentsOf: url) else { throw Problem.noFile }
        try await restore(data, password)
    }
    func restoreFromServer(password: String) async throws {
        try await restore(try await download(), password)
        turnOn()
    }
    private func restore(_ data: Data, _ password: String) async throws {
        isBusy = true
        defer { isBusy = false }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw Problem.unreadable }
        let content = try await Self.open(file, password)
        guard Keychain.write(password, account: Self.passwordAccount) else { throw Problem.keychain }
        apply(content, file.updated)
        error = nil
    }
    private func turnOn() {
        UserDefaults.standard.set(true, forKey: Self.onKey)
        UserDefaults.standard.removeObject(forKey: Self.oldKey)
        isOn = true
    }
    func turnOff() {
        UserDefaults.standard.removeObject(forKey: Self.onKey)
        UserDefaults.standard.removeObject(forKey: Self.oldKey)
        Keychain.write(nil, account: Self.passwordAccount)
        isOn = false
        error = nil
    }
    private func deliver(_ data: Data) async throws {
        let id = Int(Date().timeIntervalSince1970)
        try await upload(data, id)
        sent = id
        UserDefaults.standard.set(id, forKey: Self.sentKey)
    }

    // MARK: Automatisch bijwerken

    /// Haalt nieuwere instellingen op die een ander apparaat heeft bewaard.
    func pull() async {
        guard isOn, !isBusy, let password = Keychain.read(Self.passwordAccount) else { return }
        // Zonder verbinding is er niets mis met je kopie; dan probeert de app het later weer.
        guard let data = try? await download(), let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        guard !isBusy, file.updated > (lastSaved ?? .distantPast).addingTimeInterval(1), Self.hash(Self.collect()) == UserDefaults.standard.string(forKey: Self.hashKey) else { return }
        isBusy = true
        defer { isBusy = false }
        do { apply(try await Self.open(file, password), file.updated); error = nil } catch { self.error = error.localizedDescription }
    }
    /// Bewaart als er iets veranderd is.
    func push(force: Bool = false) async {
        guard isOn, !isBusy, let password = Keychain.read(Self.passwordAccount) else { return }
        let content = Self.collect(), hash = Self.hash(content)
        // Is het toestel net vergrendeld, dan is de sleutelhanger dicht. Bewaar dan nooit een lege kopie.
        guard content.secrets["apiKey"] != nil else { return }
        guard force || hash != UserDefaults.standard.string(forKey: Self.hashKey) else { return }
        isBusy = true
        // Geeft de app even tijd als je hem net sluit.
        let time = UIApplication.shared.beginBackgroundTask()
        defer { isBusy = false; UIApplication.shared.endBackgroundTask(time) }
        do {
            try await deliver(try await Self.seal(content, password))
            remember(hash, Date())
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func remember(_ hash: String, _ date: Date) {
        lastSaved = date
        UserDefaults.standard.set(date, forKey: Self.stampKey)
        UserDefaults.standard.set(hash, forKey: Self.hashKey)
    }

    // MARK: Inhoud

    private static func collect() -> Content {
        let d = UserDefaults.standard
        var content = Content(settings: [:], secrets: [:], known: settings)
        for key in settings { if let value = d.object(forKey: key), let data = try? PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0) { content.settings[key] = data } }
        var accounts = ["apiKey", SteamStore.account] + Service.allCases.map { "service.\($0.rawValue)" }
        accounts += (d.stringArray(forKey: "sitesWithLogin") ?? []).map { "login.\($0)" }
        for account in accounts { if let value = Keychain.read(account) { content.secrets[account] = value } }
        return content
    }
    private static func hash(_ content: Content) -> String {
        var all = SHA256()
        for (key, value) in content.settings.sorted(by: { $0.key < $1.key }) { all.update(data: Data(key.utf8)); all.update(data: value) }
        for (key, value) in content.secrets.sorted(by: { $0.key < $1.key }) { all.update(data: Data("\(key)=\(value)".utf8)) }
        return all.finalize().map { String(format: "%02x", $0) }.joined()
    }
    private func apply(_ content: Content, _ date: Date) {
        let d = UserDefaults.standard
        for site in d.stringArray(forKey: "sitesWithLogin") ?? [] where content.secrets["login.\(site)"] == nil { Keychain.write(nil, account: "login.\(site)") }
        for key in Self.settings {
            if let data = content.settings[key], let value = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any])?.first { d.set(value, forKey: key) } else if content.known?.contains(key) ?? !Self.added.contains(key) { d.removeObject(forKey: key) }
        }
        for account in ["apiKey"] + Service.allCases.map({ "service.\($0.rawValue)" }) where content.secrets[account] == nil { Keychain.write(nil, account: account) }
        for (account, value) in content.secrets { Keychain.write(value, account: account) }
        remember(Self.hash(Self.collect()), date)
        Theme.shared.reload()
        onRestore()
    }

    // MARK: Versleutelen

    nonisolated private static func key(_ password: String, _ salt: Data, _ rounds: Int) throws -> SymmetricKey {
        var bytes = [UInt8](repeating: 0, count: 32)
        let salted = [UInt8](salt)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, salted, salted.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &bytes, bytes.count)
        guard status == kCCSuccess else { throw Problem.unreadable }
        return SymmetricKey(data: bytes)
    }
    private static func seal(_ content: Content, _ password: String) async throws -> Data {
        let device = UIDevice.current.name
        return try await Task.detached {
            let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
            let secret = try key(password, salt, rounds)
            guard let box = try AES.GCM.seal(try JSONEncoder().encode(content), using: secret).combined else { throw Problem.unreadable }
            return try JSONEncoder().encode(File(version: 1, rounds: rounds, salt: salt, box: box, updated: Date(), device: device))
        }.value
    }
    private static func open(_ file: File, _ password: String) async throws -> Content {
        try await Task.detached {
            guard file.version == 1, (1...5_000_000).contains(file.rounds) else { throw Problem.unreadable }
            let secret = try key(password, file.salt, file.rounds)
            guard let box = try? AES.GCM.SealedBox(combined: file.box), let data = try? AES.GCM.open(box, using: secret) else { throw Problem.password }
            return try JSONDecoder().decode(Content.self, from: data)
        }.value
    }
}

/// Voor een automatisering in Opdrachten: geeft de versleutelde reservekopie, die Opdrachten in iCloud Drive bewaart.
struct BackupIntent: AppIntent {
    static let title: LocalizedStringResource = "Maak reservekopie van HomeHub"
    static let description = IntentDescription("Geeft één versleuteld bestand met al je instellingen, sleutels en wachtwoorden. Zet daarna de actie Bewaar bestand.")
    static let openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        .result(value: IntentFile(data: try await SettingsBackup.copyForShortcuts(), filename: SettingsBackup.filename, type: .data))
    }
}
