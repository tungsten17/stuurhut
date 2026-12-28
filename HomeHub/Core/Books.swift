import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// MARK: Bibliotheek (Calibre-Web via OPDS)

struct BookFile: Identifiable, Hashable, Sendable {
    let format, path: String
    let size: Double?
    var id: String { format }
}
struct Book: Identifiable, Hashable, Sendable {
    var id = "", title = "", summary = "", series = "", seriesIndex = "", published = "", cover = ""
    var authors: [String] = []
    var files: [BookFile] = []

    var author: String { authors.joined(separator: ", ") }
    var year: String { published.hasPrefix("0") ? "" : String(published.prefix(4)) }
    /// Het nummer in Calibre-Web, nodig om de lezer te openen.
    var number: Int? { cover.split(separator: "/").last.flatMap { Int($0.prefix { $0.isNumber }) } }
    /// Formaten die de meeste apparaten kunnen openen staan voorop.
    var sortedFiles: [BookFile] {
        let order = ["EPUB", "PDF", "AZW3", "MOBI"]
        return files.sorted { (order.firstIndex(of: $0.format) ?? 9, $0.format) < (order.firstIndex(of: $1.format) ?? 9, $1.format) }
    }
    func filename(_ file: BookFile) -> String {
        let name = [title, authors.first ?? ""].filter { !$0.isEmpty }.joined(separator: " - ")
        let clean = name.replacingOccurrences(of: "[/\\\\:*?\"<>|\\p{Cntrl}]", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return "\(clean.isEmpty ? "Boek" : String(clean.prefix(120))).\(file.format.lowercased())"
    }
}
struct BookPage: Sendable { var books: [Book] = []; var next: String? }

/// Leest een boekenlijst in het OPDS-formaat.
final class OPDSParser: NSObject, XMLParserDelegate {
    private var page = BookPage()
    private var book: Book?
    private var inAuthor = false
    private var text = ""

    static func parse(_ data: Data) -> BookPage? {
        let reader = OPDSParser(), parser = XMLParser(data: data)
        parser.delegate = reader
        return parser.parse() ? reader.page : nil
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        switch name {
        case "entry": book = Book()
        case "author": inAuthor = true
        case "link":
            guard let href = a["href"], let rel = a["rel"] else { return }
            if book == nil { if rel == "next" { page.next = href } }
            else if rel == "http://opds-spec.org/image" { book?.cover = href }
            else if rel.hasPrefix("http://opds-spec.org/acquisition") {
                let parts = href.split(separator: "/")
                book?.files.append(BookFile(format: (a["title"].flatMap { $0.isEmpty ? nil : $0 } ?? parts.last.map(String.init) ?? "").uppercased(), path: href, size: a["length"].flatMap(Double.init)))
            }
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        switch name {
        case "entry":
            // Mappen en letters hebben geen bestanden en geen kaft; die slaan we over.
            if let book, !(book.files.isEmpty && book.cover.isEmpty) { page.books.append(book) }
            book = nil
        case "author": inAuthor = false
        case "name": if inAuthor, book != nil, !value.isEmpty { book?.authors.append(value) }
        case "title": book?.title = value
        case "id": book?.id = value
        case "summary": book?.summary = value
        case "published": book?.published = value
        case "calibre:series": book?.series = value
        case "calibre:series_index": book?.seriesIndex = value.replacingOccurrences(of: "\\.0+$", with: "", options: .regularExpression)
        default: break
        }
    }
}

struct CalibreWeb: Sendable {
    let base: URL
    let user, password: String
    private let name = "Calibre-Web"
    init(base: URL, user: String, password: String) { self.base = base; self.user = user; self.password = password }

    static let all = "/opds/books/letter/00", recent = "/opds/new"

    /// Paden uit de lijst zijn volledig vanaf de server en mogen niet naar een ander adres wijzen.
    func load(_ path: String, timeout: TimeInterval = 30) async throws -> Data {
        guard let url = URL(string: path, relativeTo: base)?.absoluteURL, SiteLogin.isSameSite(url, base), let root = URL(string: LoginScript.origin(base)) else { throw ServiceError.unreadable(name) }
        let full = url.absoluteString, prefix = full.range(of: "://").flatMap { full.range(of: "/", range: $0.upperBound..<full.endIndex) }
        let token = Data("\(user):\(password)".utf8).base64EncodedString()
        return try await HTTP.send(name, root, prefix.map { String(full[$0.lowerBound...]) } ?? "/", headers: ["Authorization": "Basic \(token)"], timeout: timeout)
    }
    func page(_ path: String) async throws -> BookPage {
        guard let page = OPDSParser.parse(try await load(path)) else { throw ServiceError.unreadable(name) }
        return page
    }
    func search(_ text: String) async throws -> BookPage { try await page("/opds/search?" + HTTP.form([("query", text)])) }
    func reader(_ book: Book, _ file: BookFile) -> URL? { book.number.flatMap { HTTP.url(base, "/read/\($0)/\(file.format.lowercased())") } }
}

// MARK: Boeken ophalen (Bindery)

struct FoundBook: Decodable, Identifiable, Equatable, Sendable {
    struct Author: Decodable, Equatable, Sendable { let foreignAuthorId, authorName: String? }
    let foreignBookId: String
    let title: String
    let imageUrl, releaseDate, language, description: String?
    let author: Author?
    let libraryBookId: Int?
    var id: String { foreignBookId }
    var detail: String {
        let year = releaseDate.map { String($0.prefix(4)) }.flatMap { $0.hasPrefix("0") ? nil : $0 }
        return [author?.authorName, year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
struct BookDownload: Decodable, Identifiable, Equatable, Sendable {
    struct Ref: Decodable, Equatable, Sendable { let title, authorName: String? }
    let id: Int
    let title, status, errorMessage, percentage, timeLeft: String?
    let book: Ref?
    var name: String { book?.title ?? title ?? "Onbekend" }
    var isDone: Bool { status == "imported" }
    var hasFailed: Bool { ["failed", "importFailed", "importBlocked"].contains(status ?? "") }
    var fraction: Double? { percentage.flatMap { Double($0.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) }.map { $0 / 100 } }
    var label: String {
        switch status {
        case "grabbed": return "In de wachtrij"
        case "downloading": return "Downloaden"
        case "completed", "importPending", "importing": return "Verwerken"
        case "imported": return "Binnen"
        case "failed": return "Downloaden mislukt"
        case "importFailed", "importBlocked": return "Verwerken mislukt"
        case "importExternal", "importHeld": return "Wacht op verwerking"
        default: return "Bezig"
        }
    }
}

struct Bindery: Sendable {
    let base: URL
    let key: String
    private let name = "Bindery"
    init(base: URL, key: String) { self.base = base; self.key = key }
    private struct Queue: Decodable { let items: [BookDownload]? }
    private struct Setting: Decodable { let key: String; let value: String? }
    static let ingest = "cwa.ingest_path"

    private func call(_ path: String, query: [(String, String)] = [], method: String = "GET", body: [String: JSONValue]? = nil, timeout: TimeInterval = 45, accept: Set<Int> = []) async throws -> Data {
        try await HTTP.send(name, base, "/api/v1" + path, query: query, method: method, headers: ["X-Api-Key": key],
                            body: body.map(HTTP.json), type: body == nil ? nil : "application/json", timeout: timeout, accept: accept)
    }
    func check() async throws { _ = try await call("/system/status") }
    func search(_ text: String) async throws -> [FoundBook] {
        let list: [FoundBook] = try HTTP.decode(name, try await call("/search/book", query: [("term", text)]))
        var seen = Set<String>()
        return list.filter { !$0.foreignBookId.isEmpty && seen.insert($0.foreignBookId).inserted }
    }
    // Ophalen gaat in drie stappen: het boek bekend maken, de zoekopdracht starten en kijken wat die oplevert.

    private struct Added: Decodable { let id, existingBookId: Int? }
    private struct Bulk: Decodable { struct Item: Decodable { let ok: Bool?; let error, code, runId, searchSkipped: String? }; let results: [String: Item] }
    private struct Run: Decodable { let state, outcome: String? }

    /// Geeft het nummer van het boek in Bindery, of niets als eerst de schrijver bekend moet zijn.
    func register(_ book: FoundBook, author: String?) async throws -> Int? {
        if let id = book.libraryBookId { return id }
        let writer = (author ?? "").isEmpty ? book.author?.authorName ?? "" : author ?? ""
        func post(_ path: String, _ body: [String: JSONValue], accept: Set<Int>) async throws -> (Int?, Data) {
            let (data, response) = try await HTTP.exchange(name, base, "/api/v1" + path, method: "POST", headers: ["X-Api-Key": key], body: HTTP.json(body),
                                                           type: "application/json", timeout: 120, accept: accept)
            let reply = try? JSONDecoder().decode(Added.self, from: data)
            return (response.statusCode == 409 ? reply?.existingBookId : response.statusCode < 300 ? reply?.id : nil, data)
        }
        // Een ontbrekende schrijver of een informatiebron die niet antwoordt, vangen we op met de tweede manier.
        let first = try await post("/author/book", [
            "foreignBookId": .string(book.foreignBookId), "foreignAuthorId": .string(book.author?.foreignAuthorId ?? ""),
            "authorName": .string(writer), "searchOnAdd": .bool(false), "mediaType": .string("ebook"),
        ], accept: [404, 409, 422, 502, 503, 504])
        if let id = first.0 { return id }
        guard !writer.isEmpty else { return nil }
        let second = try await post("/author/book/manual", ["title": .string(book.title), "authorName": .string(writer), "mediaType": .string("ebook"), "searchOnAdd": .bool(false)], accept: [409])
        guard let id = second.0 else { throw ServiceError.unreadable(name) }
        return id
    }

    /// Start het zoeken. Geeft niets terug als je het boek al hebt.
    func startSearch(_ id: Int) async throws -> String? {
        func bulk(_ action: String) async throws -> Bulk.Item? {
            let reply: Bulk = try HTTP.decode(name, try await call("/book/bulk", method: "POST", body: ["ids": .array([.number(Double(id))]), "action": .string(action)]))
            return reply.results[String(id)]
        }
        if let run = try await bulk("monitor")?.runId { return run }
        let item = try await bulk("search")
        if let run = item?.runId { return run }
        if item?.searchSkipped == "no_format_needed" { return nil }
        throw ServiceError.http(name, 200, item?.error ?? "zoeken kon niet starten")
    }

    enum Outcome: Equatable, Sendable { case found, underway, nothing, failed(String), stillSearching }
    func outcome(of run: String, patience: TimeInterval = 120) async throws -> Outcome {
        let end = Date().addingTimeInterval(patience)
        while Date() < end {
            let state: Run = try HTTP.decode(name, try await call("/search/runs/\(HTTP.encode(run))"))
            if state.state == "finished" { return Self.outcome(state.outcome ?? "") }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        return .stillSearching
    }
    static func outcome(_ text: String) -> Outcome {
        switch text {
        case "grabbed": return .found
        case "download in flight", "claimed by another grab": return .underway
        case "no results", "nothing approved", "only torrents with 0 seeders": return .nothing
        case "auto-grab disabled": return .failed("Automatisch ophalen staat uit in Bindery")
        case "send to downloader failed", "download client lookup failed": return .failed("qBittorrent nam de download niet aan")
        default: return .failed("Zoeken lukte niet")
        }
    }

    /// Raadt de schrijver uit de andere resultaten: zelfde opvallende woorden in de titel, en de naam die het vaakst voorkomt.
    static func likelyAuthor(of book: FoundBook, among others: [FoundBook]) -> String? {
        if let name = book.author?.authorName, !name.isEmpty { return name }
        func words(_ title: String) -> Set<String> {
            let common: Set<String> = ["complete", "compleet", "verhalen", "verzamelde", "verzameld", "stories", "collection", "boeken", "books", "series", "volume", "edition", "trilogie", "trilogy", "omnibus", "kronieken", "chronicles", "avonturen", "adventures"]
            return Set(title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 4 }).subtracting(common)
        }
        let mine = words(book.title)
        let names = others.filter { !words($0.title).isDisjoint(with: mine) }.compactMap { $0.author?.authorName }.filter { !$0.isEmpty }
        return Dictionary(grouping: names) { $0 }.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
    }
    /// Kaften staan als "/api/v1/images?url=…" in de zoekresultaten.
    func image(_ path: String) async throws -> Data {
        guard path.hasPrefix("/"), !path.hasPrefix("//") else { throw ServiceError.unreadable(name) }
        return try await HTTP.send(name, base, path, headers: ["X-Api-Key": key], timeout: 30)
    }
    func queue() async throws -> [BookDownload] {
        let queue: Queue = try HTTP.decode(name, try await call("/queue"))
        return queue.items ?? []
    }
    func remove(_ id: Int) async throws { _ = try await call("/queue/\(id)", query: [("deleteFiles", "true")], method: "DELETE") }

    /// De map waar Bindery een boek neerlegt voor Calibre-Web. Leeg betekent: niet gekoppeld.
    func ingestPath() async throws -> String {
        let all: [Setting] = try HTTP.decode(name, try await call("/setting"))
        return all.first { $0.key == Self.ingest }?.value ?? ""
    }
    func setIngestPath(_ path: String) async throws { _ = try await call("/setting/\(Self.ingest)", method: "PUT", body: ["value": .string(path)]) }

    /// Zoekt hoe Bindery de invoermap van Calibre-Web zelf ziet, aan de hand van de mappen van beide containers.
    static func ingestPath(library: [(from: String, to: String)], bindery: [(from: String, to: String)]) -> String? {
        guard let inbox = library.first(where: { $0.to == "/cwa-book-ingest" })?.from else { return nil }
        let fits = bindery.filter { inbox == $0.from || inbox.hasPrefix($0.from.hasSuffix("/") ? $0.from : $0.from + "/") }
        guard let best = fits.max(by: { $0.from.count < $1.from.count }) else { return nil }
        let rest = inbox.dropFirst(best.from.count).drop { $0 == "/" }
        let to = best.to.hasSuffix("/") ? String(best.to.dropLast()) : best.to
        return rest.isEmpty ? to : to + "/" + rest
    }
}
