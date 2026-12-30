import CommonCrypto
import CryptoKit
import SwiftUI

/// Alle instellingen, sleutels en wachtwoorden in één versleuteld bestand in iCloud Drive.
/// Zonder je wachtwoord kan niemand het lezen, ook Apple niet.
@MainActor @Observable
final class SettingsBackup {
    enum Problem: LocalizedError {
        case password, unreadable, noFile, tooShort, keychain, noFolder, notInFolder
        var errorDescription: String? {
            switch self {
            case .password: return "Dit wachtwoord past niet bij de reservekopie."
            case .unreadable: return "Dit is geen reservekopie van HomeHub."
            case .noFile: return "Het bestand is niet te openen."
            case .noFolder: return "Je iPhone geeft HomeHub geen toegang meer tot de map met je reservekopie."
            case .notInFolder: return "In deze map staat geen reservekopie van HomeHub."
            case .tooShort: return "Kies een wachtwoord van minstens 8 tekens."
            case .keychain: return "Het wachtwoord kon niet veilig worden bewaard op dit apparaat."
            }
        }
    }
    private struct File: Codable { let version, rounds: Int; let salt, box: Data; let updated: Date; let device: String }
    private struct Content: Codable { var settings: [String: Data]; var secrets: [String: String] }

    nonisolated static let filename = "HomeHub reservekopie.homehub"
    private static let passwordAccount = "backupPassword", bookmarkKey = "backupBookmark", stampKey = "backupStamp", hashKey = "backupHash"
    /// Wat alleen bij dit apparaat hoort, gaat niet mee.
    private static let settings = ["server", "customLinks", "qbittorrentUser", "calibreUser", "homeAssistant", "sitesWithLogin", "haDashboard", "startLayout", "documentGrouping", "documentGrid", "hiddenCameras",
                                   "showUnraidMenu", "unraidPages", Theme.presetKey, Theme.ownKey, Theme.modeKey, MenuLayout.key, QuickControls.key, "ownerName", "bellCamera", AppLock.extraKey,
                                   "energyPrice", "allOffKeep", "announceSpeaker", OwnParcels.key, OwnParcels.postcodeKey, PinnedPapers.favoritesKey, Wish.key, "dockerGroups", "letterName", "letterAddress", "letterPlace", "parcelArchive", "expiryDismissed"]
    private static let rounds = 400_000

    private(set) var lastSaved = UserDefaults.standard.object(forKey: stampKey) as? Date
    private(set) var isOn = UserDefaults.standard.data(forKey: bookmarkKey) != nil
    private(set) var isBusy = false
    var error: String?
    @ObservationIgnored var onRestore: () -> Void = {}

    // MARK: Aanzetten

    /// Maakt een nieuwe reservekopie in de map die je koos. Het wachtwoord gaat in de sleutelhanger, voor het automatisch bijwerken.
    func create(in folder: URL, password: String) async throws {
        guard password.count >= 8 else { throw Problem.tooShort }
        isBusy = true
        defer { isBusy = false }
        let content = Self.collect(), data = try await Self.seal(content, password)
        try await Self.write(data, folder)
        try attach(folder)
        guard Keychain.write(password, account: Self.passwordAccount) else { throw Problem.keychain }
        remember(Self.hash(content), Date())
        error = nil
    }
    /// Kiest de map opnieuw als iOS de toegang is kwijtgeraakt. Je wachtwoord blijft hetzelfde.
    func repair(_ folder: URL) async throws {
        try attach(folder)
        error = nil
        await push(force: true)
        if let error { throw APIError.server(error) }
    }
    /// Onthoudt de map (of bij een oudere kopie het bestand), zodat de app die zelf bijwerkt.
    /// Een map is betrouwbaarder: het bestand mag vervangen worden zonder dat de toegang verloren gaat.
    func attach(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let mark = try? url.bookmarkData() else { throw Problem.noFolder }
        UserDefaults.standard.set(mark, forKey: Self.bookmarkKey)
        isOn = true
    }
    func restore(_ url: URL, password: String) async throws {
        isBusy = true
        defer { isBusy = false }
        let file = try await Self.read(url)
        let content = try await Self.open(file, password)
        try attach(url)
        guard Keychain.write(password, account: Self.passwordAccount) else { throw Problem.keychain }
        apply(content, file.updated)
    }
    func turnOff() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        Keychain.write(nil, account: Self.passwordAccount)
        isOn = false
        error = nil
    }

    // MARK: Automatisch bijwerken

    /// Haalt nieuwere instellingen op die een ander apparaat heeft bewaard.
    func pull() async {
        guard isOn, !isBusy, let password = Keychain.read(Self.passwordAccount), let url = place() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let file = try await Self.read(url)
            // Heb je hier zelf iets veranderd sinds de laatste keer, dan gaat dat straks eerst naar het bestand.
            guard file.updated > (lastSaved ?? .distantPast).addingTimeInterval(1), Self.hash(Self.collect()) == UserDefaults.standard.string(forKey: Self.hashKey) else { return }
            apply(try await Self.open(file, password), file.updated)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    /// Bewaart als er iets veranderd is.
    func push(force: Bool = false) async {
        guard isOn, !isBusy, let password = Keychain.read(Self.passwordAccount), let url = place() else { return }
        let content = Self.collect(), hash = Self.hash(content)
        // Is het toestel net vergrendeld, dan is de sleutelhanger dicht. Bewaar dan nooit een lege kopie.
        guard content.secrets["apiKey"] != nil else { return }
        guard force || hash != UserDefaults.standard.string(forKey: Self.hashKey) else { return }
        isBusy = true
        // Geeft de app even tijd als je hem net sluit.
        let time = UIApplication.shared.beginBackgroundTask()
        defer { isBusy = false; UIApplication.shared.endBackgroundTask(time) }
        do {
            let data = try await Self.seal(content, password)
            try await Self.write(data, url)
            remember(hash, Date())
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func remember(_ hash: String, _ date: Date) {
        lastSaved = date
        UserDefaults.standard.set(date, forKey: Self.stampKey)
        UserDefaults.standard.set(hash, forKey: Self.hashKey)
    }
    private func place() -> URL? {
        var isStale = false
        guard let mark = UserDefaults.standard.data(forKey: Self.bookmarkKey), let url = try? URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &isStale) else { error = Problem.noFolder.localizedDescription; return nil }
        if isStale { try? attach(url) }
        return url
    }

    // MARK: Inhoud

    private static func collect() -> Content {
        let d = UserDefaults.standard
        var content = Content(settings: [:], secrets: [:])
        for key in settings { if let value = d.object(forKey: key), let data = try? PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0) { content.settings[key] = data } }
        var accounts = ["apiKey"] + Service.allCases.map { "service.\($0.rawValue)" }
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
            if let data = content.settings[key], let value = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any])?.first { d.set(value, forKey: key) } else { d.removeObject(forKey: key) }
        }
        for account in ["apiKey"] + Service.allCases.map({ "service.\($0.rawValue)" }) where content.secrets[account] == nil { Keychain.write(nil, account: account) }
        for (account, value) in content.secrets { Keychain.write(value, account: account) }
        remember(Self.hash(Self.collect()), date)
        Theme.shared.reload()
        onRestore()
    }

    // MARK: Versleutelen en bestanden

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
    nonisolated private static func target(_ url: URL) -> URL {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true || url.hasDirectoryPath ? url.appendingPathComponent(filename) : url
    }
    private static func read(_ url: URL) async throws -> File {
        try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let url = target(url)
            var data: Data?, problem: NSError?
            // Haalt het bestand zo nodig eerst uit iCloud.
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &problem) { data = try? Data(contentsOf: $0) }
            guard let data else { throw url.lastPathComponent == filename ? Problem.notInFolder : Problem.noFile }
            guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw Problem.unreadable }
            return file
        }.value
    }
    private static func write(_ data: Data, _ url: URL) async throws {
        try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard access || FileManager.default.isWritableFile(atPath: url.path) else { throw Problem.noFolder }
            let url = target(url)
            var problem: NSError?, failure: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { do { try data.write(to: $0) } catch { failure = error } }
            if let failure = failure ?? problem { throw failure }
        }.value
    }
}
