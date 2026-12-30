import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Willekeurige JSON, voor variabelen en voor vrije velden zoals labels.
enum JSONValue: Codable, Hashable, Sendable {
    case string(String), number(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v):
            if v == v.rounded(), abs(v) < 1e15 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var text: String? {
        if case .string(let s) = self { return s }
        return nil
    }
    var double: Double? { if case .number(let d) = self { return d }; return text.flatMap { Double($0) } }
    /// Een getal of tekst, als tekst.
    var label: String? { if case .number(let d) = self { return d == d.rounded() ? "\(Int(d))" : "\(d)" }; return text }
}

/// De API stuurt grote getallen soms als tekst en soms als getal.
struct BigNumber: Decodable, Equatable, Sendable {
    let value: Double
    init(_ value: Double) { self.value = value }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { value = d; return }
        let s = try c.decode(String.self)
        guard let d = Double(s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Geen getal: \(s)")
        }
        value = d
    }
}

enum APIError: LocalizedError, Equatable {
    case notConfigured
    case unreachable
    case unauthorized
    case forbidden(String)
    case server(String)
    case http(Int)
    case stillRunning
    case connectionLost
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Vul eerst een adres en API-sleutel in."
        case .unreachable: return "Geen verbinding met de server. Zit je op je thuisnetwerk, of staat Tailscale aan?"
        case .unauthorized: return "De API-sleutel is ongeldig of verlopen."
        case .forbidden(let m): return "De API-sleutel heeft hier geen rechten voor. (\(m))"
        case .server(let m): return m
        case .http(let code): return "De server gaf foutcode \(code)."
        case .stillRunning: return "De server is nog bezig. Kijk over een paar minuten of het gelukt is."
        case .connectionLost: return "De verbinding viel weg. Controleer eerst of de actie is uitgevoerd voordat je het opnieuw probeert."
        case .unreadable(let m): return "Onverwacht antwoord van de server. (\(m))"
        }
    }
}

struct Operation: Sendable {
    let query: String
    var variables: [String: JSONValue] = [:]
    var timeout: TimeInterval = 20
    var isMutation: Bool { query.hasPrefix("mutation") }
}

private struct GraphQLFailure: Decodable {
    struct Extensions: Decodable { let code: String? }
    let message: String?
    let extensions: Extensions?
}
private struct GraphQLErrors: Decodable { let errors: [GraphQLFailure]? }
private struct GraphQLData<T: Decodable>: Decodable { let data: T }

/// Praat met de Unraid-API en kiest zelf het adres dat nu bereikbaar is.
actor UnraidClient {
    nonisolated let addresses: [URL]
    nonisolated let apiKey: String
    private var active: URL?
    /// Telt op zodra er een werkend adres is gevonden.
    private var stamp = 0

    init(addresses: [URL], apiKey: String) {
        self.addresses = addresses
        self.apiKey = apiKey
    }

    func currentAddress() -> URL? { active }

    /// Zoekt een bereikbaar adres. De API-sleutel gaat hierbij niet mee.
    @discardableResult
    func resolve(force: Bool = false) async throws -> URL {
        if !force, let active { return active }
        guard !addresses.isEmpty else { throw APIError.notConfigured }
        // Het eerste adres (thuis) krijgt voorrang als beide werken.
        let before = stamp
        if let found = await HTTP.firstReachable(addresses, { await Self.probe($0, Net.session, 6) }) {
            active = found
            stamp += 1
            return found
        }
        // Een ander verzoek vond intussen wel een adres: gooi dat niet weg.
        if stamp != before, let active { return active }
        active = nil
        throw APIError.unreachable
    }

    /// Is de server bereikbaar zonder de ingebouwde Tailscale?
    func isReachableDirectly() async -> Bool { await HTTP.firstReachable(addresses) { await Self.probe($0, Net.direct, 3) } != nil }

    private static func probe(_ base: URL, _ session: URLSession, _ timeout: TimeInterval) async -> Bool {
        var request = makeRequest(base, timeout: timeout)
        request.httpBody = Data(#"{"query":"{ online }"}"#.utf8)
        guard let (data, _) = try? await session.data(for: request) else { return false }
        // Zonder sleutel antwoordt Unraid met een GraphQL-fout. Dat is genoeg als herkenning.
        guard let reply = try? JSONDecoder().decode(JSONValue.self, from: data) else { return false }
        return reply["errors"] != nil || reply["data"] != nil
    }

    private static func makeRequest(_ base: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent("graphql"))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    func run<T: Decodable>(_ operation: Operation, as type: T.Type = T.self) async throws -> T {
        let base = try await resolve()
        do {
            return try await send(operation, to: base)
        } catch let error as URLError where error.code != .cancelled {
            if active == base { active = nil }
            // Een actie nooit blind herhalen: hij kan al zijn uitgevoerd.
            if operation.isMutation {
                if error.code == .timedOut { throw APIError.stillRunning }
                if [.cannotConnectToHost, .cannotFindHost, .notConnectedToInternet].contains(error.code) {
                    throw APIError.unreachable
                }
                throw APIError.connectionLost
            }
            let next = try await resolve(force: true)
            do { return try await send(operation, to: next) }
            catch let error as URLError where error.code != .cancelled { active = nil; throw APIError.unreachable }
        }
    }

    private func send<T: Decodable>(_ operation: Operation, to base: URL) async throws -> T {
        var request = Self.makeRequest(base, timeout: operation.timeout)
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        let body: [String: JSONValue] = ["query": .string(operation.query), "variables": .object(operation.variables)]
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await Net.session.data(for: request)
        return try Self.decode(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func decode<T: Decodable>(_ data: Data, status: Int) throws -> T {
        let decoder = JSONDecoder()
        let failures = (try? decoder.decode(GraphQLErrors.self, from: data))?.errors ?? []
        if let failure = failures.first {
            let message = failure.message ?? "Onbekende fout"
            switch failure.extensions?.code {
            case "UNAUTHENTICATED": throw APIError.unauthorized
            case "FORBIDDEN": throw APIError.forbidden(message)
            default: throw APIError.server(message)
            }
        }
        switch status {
        case 200..<300: break
        case 401: throw APIError.unauthorized
        case 403: throw APIError.forbidden("403")
        case 504: throw APIError.stillRunning
        default: throw APIError.http(status)
        }
        do { return try decoder.decode(GraphQLData<T>.self, from: data).data }
        catch { throw APIError.unreadable(String(describing: error).prefix(160).description) }
    }
}
