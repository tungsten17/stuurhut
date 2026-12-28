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
    /// Voegt het boek toe en laat Bindery het meteen zoeken. Staat het er al, dan is dat ook goed.
    func add(_ book: FoundBook) async throws {
        _ = try await call("/author/book", method: "POST", body: [
            "foreignBookId": .string(book.foreignBookId), "foreignAuthorId": .string(book.author?.foreignAuthorId ?? ""),
            "authorName": .string(book.author?.authorName ?? ""), "searchOnAdd": .bool(true), "mediaType": .string("ebook"),
        ], timeout: 120, accept: [409])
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
