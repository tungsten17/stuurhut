import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Live CPU- en geheugengebruik per container, via de websocket van de API.
enum StatsStream {
    private struct Frame: Decodable {
        struct Payload: Decodable { let data: Body? }
        struct Body: Decodable { let dockerContainerStats: ContainerStats }
        let type: String
    }
    private struct DataFrame: Decodable { let payload: Frame.Payload }

    enum Message: Equatable { case ready, ping, stats(ContainerStats), ended, other }

    static func parse(_ data: Data) -> Message {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data) else { return .other }
        switch frame.type {
        case "connection_ack": return .ready
        case "ping": return .ping
        case "complete", "error": return .ended
        case "next":
            if let stats = (try? JSONDecoder().decode(DataFrame.self, from: data))?.payload.data?.dockerContainerStats {
                return .stats(stats)
            }
            return .other
        default: return .other
        }
    }

    static func socketURL(_ base: URL) -> URL? {
        var parts = URLComponents(url: base.appendingPathComponent("graphql"), resolvingAgainstBaseURL: false)
        parts?.scheme = base.scheme == "https" ? "wss" : "ws"
        return parts?.url
    }

    static func updates(base: URL, apiKey: String) -> AsyncStream<ContainerStats> {
        AsyncStream { continuation in
            guard let url = socketURL(base) else { continuation.finish(); return }
            let session = URLSession(configuration: .ephemeral)
            let socket = session.webSocketTask(with: url, protocols: ["graphql-transport-ws"])
            let work = Task {
                socket.resume()
                do {
                    try await send(["type": .string("connection_init"), "payload": .object(["x-api-key": .string(apiKey)])], socket)
                    loop: while !Task.isCancelled {
                        let data: Data
                        switch try await socket.receive() {
                        case .data(let d): data = d
                        case .string(let s): data = Data(s.utf8)
                        @unknown default: continue
                        }
                        switch parse(data) {
                        case .ready:
                            try await send(["id": .string("stats"), "type": .string("subscribe"),
                                            "payload": .object(["query": .string(Q.containerStats)])], socket)
                        case .ping: try await send(["type": .string("pong")], socket)
                        case .stats(let stats): continuation.yield(stats)
                        case .ended: break loop
                        case .other: continue
                        }
                    }
                } catch {}
                continuation.finish()
            }
            continuation.onTermination = { _ in
                work.cancel()
                socket.cancel(with: .goingAway, reason: nil)
                session.invalidateAndCancel()
            }
        }
    }

    private static func send(_ message: [String: JSONValue], _ socket: URLSessionWebSocketTask) async throws {
        let data = try JSONEncoder().encode(message)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
}
