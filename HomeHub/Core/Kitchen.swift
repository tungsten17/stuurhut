import Foundation

/// Recepten en weekmenu uit Mealie.
struct Mealie: Sendable {
    let base: URL
    let key: String
    private let name = "Mealie"
    init(base: URL, key: String) { self.base = base; self.key = key }

    struct Recipe: Decodable, Identifiable, Equatable, Hashable, Sendable {
        let id, slug, name: String
        let image, totalTime, description: String?
        var orgURL: String? = nil
        let recipeServings: Double?
        var recipeCategory: [Named]? = nil
        var course: Course { Course.find(recipeCategory) ?? .other }
        var detail: String { [totalTime, recipeServings.flatMap { $0 > 0 ? "\(Int($0)) personen" : nil }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
    }
    struct Named: Decodable, Equatable, Hashable, Sendable { let name: String? }
    /// Het soort gerecht. De server kiest hem bij een nieuw recept, en jij kunt hem veranderen.
    enum Course: String, CaseIterable, Identifiable, Sendable {
        case starter = "Voorgerecht", main = "Hoofdgerecht", dessert = "Nagerecht", other = "Overig"
        var id: Self { self }
        static func find(_ list: [Named]?) -> Course? { (list ?? []).lazy.compactMap { $0.name.flatMap(Course.init(rawValue:)) }.first }
    }
    struct Ingredient: Decodable, Equatable, Sendable {
        let display, note, originalText, title: String?
        let quantity: Double?
        let food: Named?
        var text: String { [display, originalText, note].compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? food?.name ?? "" }
        /// Waar je in de winkel op zoekt: het product zonder hoeveelheid en bereiding.
        var product: String { if let f = food?.name, !f.isEmpty { return f }; return Mealie.product(text) }
    }
    struct Step: Decodable, Equatable, Sendable { let title: String?; let text: String }
    struct Full: Decodable, Equatable, Sendable {
        let id, slug, name: String
        let description, orgURL, totalTime: String?
        let recipeServings: Double?
        let recipeIngredient: [Ingredient]?
        let recipeInstructions: [Step]?
        var image: JSONValue? = nil
        var recipeCategory: [Named]? = nil
        var course: Course? { Course.find(recipeCategory) }
        /// Mealie zet "no image" neer als het ophalen van de foto mislukte.
        var hasPicture: Bool { Mealie.isPicture(image?.label) }
    }
    struct Meal: Decodable, Identifiable, Equatable, Sendable {
        let id: Int
        let date: String
        let entryType, title: String?
        let recipe: Recipe?
        var name: String { recipe?.name ?? title ?? "Eten" }
    }
    private struct Page<T: Decodable>: Decodable { let items: [T] }

    private func call(_ path: String, query: [(String, String)] = [], method: String = "GET", body: [String: JSONValue]? = nil, timeout: TimeInterval = 25) async throws -> Data {
        try await HTTP.send(name, base, "/api" + path, query: query, method: method, headers: ["Authorization": "Bearer \(key)"], body: body.map(HTTP.json), type: body == nil ? nil : "application/json", timeout: timeout)
    }
    func check() async throws { _ = try await call("/users/self") }
    func recipes(_ search: String = "") async throws -> [Recipe] {
        var query = [("page", "1"), ("perPage", "100"), ("orderBy", search.isEmpty ? "created_at" : "name"), ("orderDirection", search.isEmpty ? "desc" : "asc")]
        if !search.isEmpty { query.append(("search", search)) }
        let page: Page<Recipe> = try HTTP.decode(name, try await call("/recipes", query: query))
        return page.items
    }
    func recipe(_ slug: String) async throws -> Full { try HTTP.decode(name, try await call("/recipes/\(HTTP.encode(slug))")) }
    /// Haalt een recept van een website. Geeft de naam in het adres terug.
    func add(_ link: String) async throws -> String { try HTTP.decode(name, try await call("/recipes/create/url", method: "POST", body: ["url": .string(link)], timeout: 90)) }
    /// Bewaart wat je in het controlescherm aanpaste. Ingrediënten gaan alleen mee als ze veranderd zijn. Geeft het nieuwe adres terug, want dat volgt de naam.
    @discardableResult func save(_ slug: String, _ draft: RecipeDraft, before: RecipeDraft? = nil) async throws -> String {
        var body: [String: JSONValue] = [:]
        // Alleen een andere naam gaat mee. Mealie weigert een naam die al bij een ander recept hoort.
        if draft.name != before?.name { body["name"] = .string(draft.name) }
        if draft.time != before?.time { body["totalTime"] = .string(draft.time) }
        if draft.servings != before?.servings, let n = Double(draft.servings.filter(\.isNumber)) { body["recipeServings"] = .number(n) }
        if !draft.link.isEmpty, draft.link != before?.link { body["orgURL"] = .string(draft.link) }
        if draft.ingredients != before?.ingredients { body["recipeIngredient"] = .array(draft.ingredients.map { .object(["note": .string($0), "quantity": .number(0)]) }) }
        if draft.steps != before?.steps { body["recipeInstructions"] = .array(draft.steps.map { .object(["text": .string($0)]) }) }
        let full: Full = try HTTP.decode(name, try await call("/recipes/\(HTTP.encode(slug))", method: "PATCH", body: body))
        return full.slug
    }
    /// Maakt een nieuw recept uit tekst of een foto.
    func create(_ draft: RecipeDraft, picture: Data? = nil) async throws -> String {
        let made: String = try HTTP.decode(name, try await call("/recipes", method: "POST", body: ["name": .string(draft.name)]))
        do {
            var start = RecipeDraft(); start.name = draft.name
            let slug = try await save(made, draft, before: start)
            if let picture { _ = await addPicture(slug, picture) }
            return slug
        } catch { try? await remove(made); throw error }
    }
    func remove(_ slug: String) async throws { _ = try await call("/recipes/\(HTTP.encode(slug))", method: "DELETE") }
    func setPicture(_ slug: String, _ jpeg: Data) async throws {
        let mark = "homehub-\(UUID().uuidString)"
        var body = Data("--\(mark)\r\nContent-Disposition: form-data; name=\"extension\"\r\n\r\njpg\r\n--\(mark)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"recept.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8)
        body.append(jpeg); body.append(Data("\r\n--\(mark)--\r\n".utf8))
        _ = try await HTTP.send(name, base, "/api/recipes/\(HTTP.encode(slug))/image", method: "PUT", headers: ["Authorization": "Bearer \(key)"], body: body, type: "multipart/form-data; boundary=\(mark)", timeout: 60)
    }
    /// Staat dit adres al in je recepten?
    func known(_ link: String) async -> Recipe? {
        func plain(_ t: String) -> String { t.lowercased().replacingOccurrences(of: "^https?://(www\\.)?|[?#].*$|/$", with: "", options: .regularExpression) }
        let list = (try? await recipes()) ?? []
        return list.first { ($0.orgURL.map(plain) ?? "") == plain(link) }
    }
    func menu(from: Date, days: Int, calendar: Calendar = .current) async throws -> [Meal] {
        let to = calendar.date(byAdding: .day, value: days - 1, to: from) ?? from
        let page: Page<Meal> = try HTTP.decode(name, try await call("/households/mealplans", query: [("start_date", Self.day(from)), ("end_date", Self.day(to)), ("page", "1"), ("perPage", "100")]))
        return page.items.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
    func plan(_ date: Date, recipe: String?, title: String = "") async throws {
        var body: [String: JSONValue] = ["date": .string(Self.day(date)), "entryType": .string("dinner"), "title": .string(title), "text": .string("")]
        if let recipe { body["recipeId"] = .string(recipe) }
        _ = try await call("/households/mealplans", method: "POST", body: body)
    }
    func unplan(_ id: Int) async throws { _ = try await call("/households/mealplans/\(id)", method: "DELETE") }
    static func isPicture(_ t: String?) -> Bool { guard let t = t?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }; return !t.isEmpty && t != "no image" && t != "none" }
    /// Zet de foto erbij en probeert het nog eens als het misgaat.
    func addPicture(_ slug: String, _ jpeg: Data) async -> Bool {
        for wait in [0, 1, 3] { if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000) }; if (try? await setPicture(slug, jpeg)) != nil { return true } }
        return false
    }
    func picture(_ id: String) -> URL? { HTTP.url(base, "/api/media/recipes/\(id)/images/min-original.webp") }
    static func day(_ date: Date, calendar: Calendar = .current) -> String { let c = calendar.dateComponents([.year, .month, .day], from: date); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }

    private static let units = "gram|gr|g|kilo|kg|ml|milliliter|cl|dl|deciliter|liter|l|el|eetlepels?|tl|theelepels?|stuks?|teentjes?|tenen|teen|snuf(je)?s?|blik(je)?s?|zak(je)?s?|pak(je)?s?|bos(je)?s?|takjes?|plak(ken|jes?)?|plak|handvol|scheut(je)?|flinke|potjes?|pot|kopjes?|cups?|tbsp|tsp|oz|bakjes?|bak|kuipjes?|krop(pen)?|stengels?|blaadjes|cm"
    private static let extra = "grote|groot|kleine|klein|verse|vers|fijngesneden|gesneden|gehakte|gehakt(?= )|gesnipperde?|geraspte?|geperste?|halve|rijpe|middelgrote|biologische|optioneel|naar smaak|ongeveer|ca\\.?"
    static func product(_ line: String) -> String {
        var t = " " + line.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression).split(separator: ",").first.map(String.init).map { $0 + " " }.unsafelyOr(line)
        for pattern in ["[0-9]+([.,/][0-9]+)?|[½¼¾⅓⅔⅛]|(?<=\\s)-(?=\\s)", "(?<=\\s)(\(units))\\.?(?=\\s)", "(?<=\\s)(\(extra))(?=\\s)"] {
            t = t.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        let clean = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " .-–"))
        return clean.isEmpty ? line : clean
    }
    /// Dingen die bijna iedereen in huis heeft.
    static func isBasic(_ product: String) -> Bool { ["zout", "peper", "water", "olijfolie", "olie", "zout en peper", "peper en zout", "suiker", "zwarte peper", "zonnebloemolie"].contains(product.lowercased()) }
}
private extension Optional where Wrapped == String { func unsafelyOr(_ other: String) -> String { self ?? other + " " } }
