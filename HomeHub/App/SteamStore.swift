import SwiftUI

/// Aanbiedingen van Steam, je verlanglijst en wat bij je past.
@MainActor @Observable
final class SteamStore {
    static let shared = SteamStore()
    nonisolated static let account = "steamKey", profileKey = "steamProfile", genresKey = "steamGenres"
    private(set) var deals: [SteamGame] = []
    private(set) var wishes: [SteamGame] = []
    private(set) var fits: [SteamGame] = []
    private(set) var note: String?
    private(set) var error: String?
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    var key: String? { Keychain.read(Self.account) }
    @ObservationIgnored private var genres: [Int: [String]] = [:]

    private func get(_ base: String, _ path: String, _ query: [(String, String)] = []) async throws -> Data {
        guard let url = URL(string: base) else { throw ServiceError.unreachable("Steam") }
        return try await HTTP.send("Steam", url, path, query: query, timeout: 25)
    }
    private func game(_ id: Int) async -> SteamGame? {
        guard let data = try? await get(Steam.store, "/api/appdetails", [("appids", "\(id)"), ("cc", "nl"), ("l", "dutch")]), let g = Steam.details(data, id) else { return nil }
        genres[id] = g.genres; return g
    }
    func search(_ text: String) async -> [SteamGame] {
        guard let data = try? await get(Steam.store, "/search/results/", [("term", text), ("specials", "1"), ("infinite", "1"), ("count", "40"), ("cc", "nl"), ("l", "dutch")]) else { return [] }
        return Steam.search(data)
    }
    /// Zoekt het nummer bij je profielnaam en controleert de sleutel.
    func connect(_ profile: String, _ key: String) async throws {
        let p = Steam.profile(profile)
        var id = p.id
        if id == nil, let name = p.name {
            let data = try await get(Steam.api, "/ISteamUser/ResolveVanityURL/v1/", [("key", key), ("vanityurl", name)])
            id = (try? JSONDecoder().decode(JSONValue.self, from: data))?["response"]?["steamid"]?.text
        }
        guard let id else { throw ServiceError.http("Steam", 0, "Dit profiel is niet gevonden. Plak de link van je profielpagina.") }
        _ = try await get(Steam.api, "/IPlayerService/GetOwnedGames/v1/", [("key", key), ("steamid", id)])
        Keychain.write(key, account: Self.account)
        UserDefaults.standard.set(id, forKey: Self.profileKey)
        hasLoaded = false
    }
    func disconnect() { Keychain.write(nil, account: Self.account); UserDefaults.standard.removeObject(forKey: Self.profileKey); wishes = []; fits = []; note = nil }

    func load(_ services: ServicesStore, _ store: ServerStore) async {
        guard !isLoading else { return }
        isLoading = true; defer { isLoading = false }
        genres = Box.read(UserDefaults.standard.string(forKey: Self.genresKey) ?? "", [Int: [String]]())
        do {
            deals = Steam.featured(try await get(Steam.store, "/api/featuredcategories", [("cc", "nl"), ("l", "dutch")])); error = nil
            if let data = try? await get(Steam.store, "/search/results/", [("specials", "1"), ("infinite", "1"), ("count", "50"), ("filter", "topsellers"), ("cc", "nl"), ("l", "dutch")]) { let have = Set(deals.map(\.id)); deals += Steam.search(data).filter { !have.contains($0.id) } }
        } catch is CancellationError { return } catch { self.error = error.localizedDescription }
        hasLoaded = true
        guard let id = UserDefaults.standard.string(forKey: Self.profileKey), let key else { return }
        // Verlanglijst. Eerst wat we al weten, de prijzen komen in één keer.
        if let data = try? await get(Steam.api, "/IWishlistService/GetWishlist/v1/", [("steamid", id)]) {
            let ids = Steam.wishlist(data)
            note = ids.isEmpty ? "Je verlanglijst is leeg of staat niet op openbaar. Dat zet je in Steam bij Profiel bewerken, Privacyinstellingen, Speldetails." : nil
            var list: [SteamGame] = []
            for id in ids.prefix(40) { if Task.isCancelled { return }; if let g = await game(id) { list.append(g) } }
            wishes = list
            if !list.isEmpty { _ = try? await services.samen(store)?.act("steam", ["wens": .array(ids.prefix(200).map { i in .object(["id": .number(Double(i)), "naam": .string(list.first { $0.id == i }?.name ?? "")]) })]) }
        }
        guard let data = try? await get(Steam.api, "/IPlayerService/GetOwnedGames/v1/", [("key", key), ("steamid", id), ("include_appinfo", "1"), ("include_played_free_games", "1")]) else { return }
        let owned = Steam.owned(data)
        // Alleen de twaalf spellen die je het meest speelde tellen, dat zegt genoeg.
        for g in owned.prefix(12) where genres[g.id] == nil { if Task.isCancelled { return }; _ = await game(g.id) }
        var known: [SteamGame] = []
        for g in deals.prefix(45) { if Task.isCancelled { return }; if genres[g.id] == nil { _ = await game(g.id) }; var c = g; c.genres = genres[g.id] ?? []; known.append(c) }
        fits = Steam.fitting(known, Steam.taste(owned, genres), owned: Set(owned.map(\.id)))
        if genres.count > 400 { genres = [:] }
        UserDefaults.standard.set(Box.text(genres), forKey: Self.genresKey)
    }
}
