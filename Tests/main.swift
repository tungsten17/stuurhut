// Test van de app-kern zonder Xcode: swiftc Stuurhut/Core/*.swift Tests/main.swift -o test && ./test
import Foundation

setvbuf(stdout, nil, _IONBF, 0)
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1 }; print(ok ? "ok  " : "FOUT", what) }

func box(_ name: String, id: String, label: String?, mode: String = "bridge", ports: [(Int, Int)] = [], auto: Bool = false, order: Int? = nil, wait: Int? = nil) -> Container {
    let p = ports.map { "{\"ip\":\"0.0.0.0\",\"privatePort\":\($0.0),\"publicPort\":\($0.1),\"type\":\"TCP\"}" }.joined(separator: ",")
    let l = label.map { "{\"net.unraid.docker.webui\":\"\($0)\"}" } ?? "{}"
    let json = """
    {"id":"srv:\(id)","names":["/\(name)"],"image":"x","state":"RUNNING","status":"Up","autoStart":\(auto),"autoStartOrder":\(order.map(String.init) ?? "null"),"autoStartWait":\(wait.map(String.init) ?? "null"),"labels":\(l),"hostConfig":{"networkMode":"\(mode)"},"ports":[\(p)]}
    """
    return try! JSONDecoder().decode(Container.self, from: Data(json.utf8))
}
let lan = URL(string: "http://192.168.1.10")!, ts = URL(string: "http://100.64.0.1")!
let gluetun = box("gluetun", id: "abc", label: nil, ports: [(8080, 8080)], auto: true, order: 1)
let qbit = box("qbittorrent", id: "def", label: "http://[IP]:[PORT:8080]", mode: "container:abc", auto: true, order: 2, wait: 5)
let scrutiny = box("scrutiny", id: "ghi", label: "http://[IP]:[PORT:8080]", ports: [(8080, 8082)])
let labelprint = box("labelprint", id: "jkl", label: nil, ports: [(9180, 9180)])
let redis = box("Redis", id: "mno", label: nil, ports: [(6379, 6379)])
let all = [redis, scrutiny, qbit, gluetun, labelprint]
func link(_ c: Container, _ s: URL = lan, api: String? = nil, custom: String? = nil) -> String? {
    WebLink.url(for: c, all: all, apiURL: api, custom: custom, server: s)?.absoluteString
}
check(link(scrutiny) == "http://192.168.1.10:8082", "poort van buiten wordt gebruikt")
check(link(qbit, ts) == "http://100.64.0.1:8080", "container achter VPN via Tailscale")
check(link(labelprint) == "http://192.168.1.10:9180", "zonder label: eerste poort")
check(link(gluetun) == nil, "VPN-container krijgt geen webknop")
check(link(redis) == nil, "database krijgt geen webknop")
check(link(redis, api: "http://192.168.1.10:81/x", custom: nil) == "http://192.168.1.10:81/x", "adres van de API")
check(link(labelprint, ts, api: "http://192.168.1.10:9180/ui") == "http://100.64.0.1:9180/ui", "API-adres verhuist mee naar Tailscale")
check(link(redis, api: "https://app.example.com/") == "https://app.example.com/", "domein blijft staan")
check(link(redis, custom: "8001") == "http://192.168.1.10:8001", "eigen poort")

if case .array(let e) = AutostartPlan.entries(all, changing: "scrutiny", to: true) {
    check(e.count == 5, "autostart stuurt de hele lijst mee")
    check(e[0]["id"]?.text == "srv:abc" && e[1]["id"]?.text == "srv:def", "autostart houdt de volgorde")
    check(e[1]["wait"] == .number(5), "autostart houdt de wachttijd")
    check(e.first { $0["id"]?.text == "srv:ghi" }?["autoStart"] == .bool(true), "autostart wijzigt de juiste")
}
check(ServerConfig.normalize("192.168.1.10/graphql")?.absoluteString == "http://192.168.1.10", "adres opschonen")
check(ServerConfig.normalize(" tower.local:8443 ")?.port == 8443, "adres met poort")
check(ServerConfig.normalize("") == nil, "leeg adres")
check(ServerConfig.kind(of: lan) == .lan && ServerConfig.kind(of: ts) == .tailscale, "soort adres")
check(ServerConfig.kind(of: URL(string: "http://8.8.8.8")!) == .internet, "internetadres")
check(Format.bytes(27_749_529_169) == "27,7 GB", "bytes")
check(Format.uptime(since: "2026-12-22T20:24:27.674Z", now: Format.date("2026-12-28T17:34:23Z")!) == "5 dagen, 21 uur", "uptime")
check(Format.plain("\u{1B}[32mhoi\u{1B}[0m\r") == "hoi", "kleurcodes weg")
check(GUIScript.literal("a'\"b</x>") == "\"a'\\\"b<\\/x>\"", "tekst veilig in JavaScript")
check(StatsStream.parse(Data(#"{"id":"stats","type":"next","payload":{"data":{"dockerContainerStats":{"id":"srv:\#u{5C}u001b[Habc","cpuPercent":0.5,"memUsage":"104MiB / 14GiB","memPercent":0.7,"netIO":"a","blockIO":"b"}}}}"#.utf8)) != .other, "statistiek lezen")
let sensor = try! JSONDecoder().decode(Sensor.self, from: Data(#"{"id":"fam15h_power-pci-00c4:power1:power1_input","name":"x","type":"CUSTOM","current":{"value":10.04,"unit":"CELSIUS","status":"NORMAL"}}"#.utf8))
check(!sensor.isPlausible, "vermogen is geen temperatuur")

func expect<T: Decodable>(_ type: T.Type, _ body: String, _ status: Int, _ error: APIError) {
    do { let _: T = try UnraidClient.decode(Data(body.utf8), status: status); check(false, "\(error)") }
    catch let e as APIError { check(e == error, "fout herkend: \(error)") } catch { check(false, "\(error)") }
}
expect(Ignored.self, #"{"errors":[{"message":"API key validation failed","extensions":{"code":"UNAUTHENTICATED"}}],"data":null}"#, 200, .unauthorized)
expect(Ignored.self, "<html>", 504, .stillRunning)

// Hele keten tegen een nagebootste server (node Tests/mock.mjs).
if let port = ProcessInfo.processInfo.environment["MOCK_PORT"] {
    let mock = URL(string: "http://127.0.0.1:\(port)")!
    let dead = URL(string: "http://127.0.0.1:1")!
    let client = UnraidClient(addresses: [dead, mock], apiKey: "geheim")
    let found = try await client.resolve()
    check(found == mock, "kiest het bereikbare adres")
    let list: DockerReply<ContainerList> = try await client.run(Operation(query: Q.containers))
    check(list.docker.containers.first?.name == "sonarr", "containerlijst")
    let _: Ignored = try await client.run(Operation(query: Q.stopContainer, variables: ["id": .string("srv:1")]))
    check(true, "container stoppen")
    do { let _: Ignored = try await client.run(Operation(query: Q.updateContainer, variables: ["id": .string("srv:1")], timeout: 1)); check(false, "trage update") }
    catch let e as APIError { check(e == .stillRunning, "trage update wordt niet herhaald") }
    let bad = UnraidClient(addresses: [mock], apiKey: "fout")
    do { let _: DockerReply<ContainerList> = try await bad.run(Operation(query: Q.containers)); check(false, "foute sleutel") }
    catch let e as APIError { check(e == .unauthorized, "foute sleutel") }
    if ProcessInfo.processInfo.environment["MOCK_WS"] != nil {
        var got = 0
        for await s in StatsStream.updates(base: mock, apiKey: "geheim") { got += 1; check(s.memory == "1MiB", "geheugen per container"); break }
        check(got > 0, "live statistieken via websocket")
    }
}
print(failed == 0 ? "Alles goed" : "\(failed) fouten")
exit(failed == 0 ? 0 : 1)
