// Test van de app-kern zonder Xcode: swiftc HomeHub/Core/*.swift Tests/main.swift -o test && ./test
import Foundation
extension Container {
    static func sample(_ name: String, port: Int, status: String = "Up") -> Container { try! JSONDecoder().decode(Container.self, from: Data(#"{"id":"x","names":["/\#(name)"],"image":"i","state":"RUNNING","status":"\#(status)","autoStart":true,"ports":[{"publicPort":\#(port),"privatePort":1,"type":"TCP"}]}"#.utf8)) }
}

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
let body = String(decoding: Paperless.multipart(Data("PDF".utf8), filename: "a\"b.pdf", title: "Café", mime: "application/pdf", boundary: "X"), as: UTF8.self)
check(body.contains("filename=\"a_b.pdf\"") && body.hasSuffix("PDF\r\n--X--\r\n") && body.contains("Café"), "document inpakken")
let page = try! JSONDecoder().decode(MediaPage<MediaItem>.self, from: Data(#"{"results":[{"id":1,"mediaType":"movie","title":"Dune","releaseDate":"2021-09-15","mediaInfo":{"status":5}},{"id":"kapot"},{"id":2,"mediaType":"tv","name":"Dark"}]}"#.utf8))
check(page.results.map(\.id) == ["movie-1", "tv-2"] && page.results[0].year == "2021", "media lezen, kapot item overslaan")
check(HTTP.url(lan, "/s", [("query", "a b&c")])?.absoluteString == "http://192.168.1.10/s?query=a%20b%26c", "zoektekst coderen")
let slowHome = await HTTP.firstReachable([lan, ts]) { url in if url == lan { try? await Task.sleep(nanoseconds: 300_000_000) }; return true }
check(slowHome == lan, "thuis heeft voorrang")
let awayNow = await HTTP.firstReachable([lan, ts]) { $0 == ts }
check(awayNow == ts, "anders Tailscale")

// Nieuwe apps
func image(_ name: String, _ image: String) -> Container {
    try! JSONDecoder().decode(Container.self, from: Data(#"{"id":"srv:x","names":["/\#(name)"],"image":"\#(image)","state":"RUNNING","status":"Up","autoStart":false,"autoStartOrder":null,"autoStartWait":null,"labels":{},"hostConfig":{"networkMode":"bridge"},"ports":[]}"#.utf8))
}
check(Service.scrutiny.matches(image("schijven", "ghcr.io/analogj/scrutiny:master-omnibus")) && Service.sonarr.matches(image("sonarr", "x")) && !Service.sonarr.matches(image("sonarr-hulp", "ghcr.io/x/sonarr-exporter")), "nieuwe apps herkennen")
let cdn = "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/"
func icons(_ c: Container, _ api: String? = nil) -> [String] { AppIcons.urls(for: c, apiURL: api).map(\.absoluteString) }
check(icons(image("sonarr", "ghcr.io/linuxserver/sonarr:latest"), "https://x.nl/s.png") == [cdn + "sonarr.png", "https://x.nl/s.png"], "icoon: eigen koppeling, dan het label")
check(icons(image("wa-notify", "whatsapp-mcp:latest")) == [cdn + "whatsapp.png"] && icons(image("Films", "ghcr.io/linuxserver/radarr:latest")) == [cdn + "radarr.png"], "icoon van hernoemde container")
check(icons(image("flaresolverr", "x"), "https://x.nl/f.svg") == [cdn + "flaresolverr.png"] && icons(image("iets", "x"), "https://x.nl/f.svg").isEmpty, "svg wordt overgeslagen")
check(icons(image("calibre-web-automated", "x")) == [cdn + "calibre-web.png"], "icoon van Calibre-Web")
check(icons(image("labelprint", "labelprint:latest")).isEmpty && AppIcons.symbol(for: image("labelprint", "x")) == "printer.fill" && AppIcons.symbol(for: image("iets", "x")) == "shippingbox.fill", "anders een symbool")
// Startscherm
var nl = Calendar(identifier: .gregorian); nl.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
let evening = Format.date("2026-12-28T22:20:00Z")!
let parcelStates = try! JSONDecoder().decode([HAState].self, from: Data(#"""
[{"entity_id":"sensor.dhl_inkomende_pakketten","state":"1","attributes":{"parcels":[{"carrier":"DHL","barcode":"A","sender":"Megekko B.V.","contents":null,"status":"problem","raw_status":"NOT_HOME_NEW_DELIVERY","delivered":false,"planned_from":"2026-12-29T09:00:00Z","planned_to":"2026-12-29T17:00:00Z","pickup":false}]}},
{"entity_id":"sensor.postnl_inkomende_pakketten","state":"1","attributes":{"parcels":[{"carrier":"PostNL","barcode":"B","sender":"AE","status":"registered","delivered":false}]}},
{"entity_id":"sensor.amazon_inkomende_pakketten","state":"1","attributes":{"parcels":[{"carrier":"Amazon","barcode":"C","contents":"Kabel","status":"in_transit","delivered":false}]}},
{"entity_id":"sensor.dragonfly_bezorgde_pakketten","state":"1","attributes":{"parcels":[{"carrier":"Dragonfly","barcode":"C","contents":"Kabel","status":"delivered","delivered":true,"delivered_at":"2026-12-28T19:54:25.569000+00:00"},{"carrier":"X","barcode":"D","status":"delivered","delivered":true,"delivered_at":"2026-12-23T15:12:00+01:00"}]}},
{"entity_id":"sensor.dhl_uitgaande_pakketten","state":"1","attributes":{"parcels":[{"carrier":"DHL","barcode":"E","delivered":false}]}},
{"entity_id":"sensor.backup_last_successful_automatic_backup","state":"2026-12-28T20:32:01+00:00","attributes":{}}]
"""#.utf8))
let parcels = Parcel.all(in: parcelStates, now: evening)
check(parcels.map(\.id) == ["A", "B", "C"] && parcels[2].isDelivered, "pakketjes: volgorde, dubbele en oude: \(parcels.map(\.id))")
check(parcels[0].when(now: evening, calendar: nl) == "Morgen 10:00–18:00" && parcels[0].status == "Niet thuis, nieuwe poging" && parcels[1].when(now: evening, calendar: nl) == "Aangemeld" && parcels[2].when(now: evening, calendar: nl) == "Bezorgd om 20:54", "pakketjes: tijden")
let ha = Backup.homeAssistant(parcelStates)!
check(ha.isFine(now: evening) && !ha.isFine(now: evening.addingTimeInterval(9 * 86400)), "back-up van Home Assistant")
let log = Backup.log("2026/12/27 03:17:48 INFO : x: Deleted\n2026-12-27 03:17:58 klaar zonder fouten\n", calendar: nl)
check(log?.succeeded == true && log?.date == Format.date("2026-12-27T02:17:00Z"), "back-up uit logboek")
check(Backup.log("2026-12-27 03:17:58 klaar MET FOUTEN, zie x")?.succeeded == false && Backup.log("iets anders") == nil, "mislukte back-up herkennen")
let messages = try! JSONDecoder().decode([ServerNotification].self, from: Data(#"[{"id":"1","title":"Google Drive back-up","subject":"Back-up gelukt","description":"","importance":"INFO","timestamp":"2026-12-27T02:18:00Z"},{"id":"2","title":"Google Drive back-up","subject":"Back-up mislukt","description":"","importance":"WARNING","timestamp":"2026-12-20T02:18:00Z"},{"id":"3","title":"Docker","subject":"x","description":"","importance":"INFO","timestamp":"2026-12-28T02:18:00Z"}]"#.utf8))
check(Backup.server(messages)?.succeeded == true && Backup.server([messages[1]])?.succeeded == false && Backup.server([messages[2]]) == nil, "back-up uit meldingen")
var layout = StartLayout.load(#"{"parts":["apps","weg","actions"],"hidden":["downloads"],"favorites":["sonarr"],"hiddenApps":["bazarr"]}"#)
check(Array(layout.parts.prefix(7)) == [.quick, .travel, .samen, .today, .reminders, .apps, .actions] && layout.parts.count == StartLayout.Part.allCases.count && !layout.visible.contains(.downloads), "indeling: nieuwe onderdelen komen erbij")
check(layout.arrange(["bazarr", "jellyfin", "sonarr"], name: { $0 }) == ["sonarr", "jellyfin"], "indeling: favorieten en verborgen apps")
layout.toggleHidden("sonarr"); layout.toggleFavorite("bazarr")
check(StartLayout.load(layout.text) == layout && layout.favorites == ["bazarr"] && layout.hiddenApps == ["sonarr"], "indeling bewaren")
check(StartLayout.load("") == StartLayout(), "indeling: standaard")
check(Match.hit("cafe lamp", ["Lamp Café"]) && !Match.hit("lamp tuin", ["Lamp Café"]) && !Match.hit(" ", ["x"]), "zoeken op losse woorden")
check(Match.filter(["Keukenlamp", "Lamp", "Sensor"], "lamp", name: { $0 }) == ["Lamp", "Keukenlamp"], "beste treffer eerst")
let bulb = HAState(entity_id: "light.keuken", state: "on", attributes: ["friendly_name": .string("Keuken")]), warm = HAState(entity_id: "sensor.t", state: "21", attributes: ["unit_of_measurement": .string("°C")])
check(HAState(entity_id: "camera.a", state: "idle", attributes: ["last_video_id": .number(1)]).showsRecording && !bulb.showsRecording, "opname herkennen")
check(HADashboard.preferred([HADashboard(url_path: "map", title: "Kaart"), HADashboard(url_path: "tablet", title: nil), HADashboard(url_path: "home-ios", title: "Home iOS")]) == "home-ios" && HADashboard.preferred([]) == "lovelace", "dashboard kiezen")
check(bulb.canSwitch && bulb.stateText == "Aan" && warm.stateText == "21 °C" && !warm.canSwitch, "tekst bij apparaten")
// Appwinkel, met de echte catalogus als die er is.
let shopJSON = #"{"applist":[{"Name":"Uptime Kuma","Repository":"louislam/uptime-kuma:1","CategoryList":["Tools-Utilities"],"downloads":5,"Network":"bridge","Config":{"value":"3001","@attributes":{"Name":"Web","Target":"3001","Default":"3001","Mode":"tcp","Type":"Port","Display":"always","Required":"true"}}},{"Name":"Oud","Repository":"x/y","Deprecated":true},{"Name":"Los","Plugin":true,"PluginURL":"https://x/los.plg","Shell":[]}]}"#
let shop = try! ShopFeed.parse(Data(shopJSON.utf8))
check(shop.count == 2 && shop[0].fields.count == 1 && shop[0].image == "louislam/uptime-kuma" && shop[1].pluginFile == "los.plg", "catalogus lezen")
if let data = try? Data(contentsOf: URL(fileURLWithPath: "/src/feed.json")) {
    let t = Date(), all = try! ShopFeed.parse(data)
    print("     catalogus:", all.count, "apps in", String(format: "%.1f", Date().timeIntervalSince(t)), "s; zonder icoon", all.filter { $0.icon.isEmpty }.count)
    check(all.count > 4000 && ShopFeed.search(all, "uptime kuma").first?.image == "louislam/uptime-kuma" && ShopFeed.search(all, "jellyfin").first?.name.lowercased().contains("jellyfin") == true, "zoeken in de echte catalogus")
    try? JSONEncoder().encode(InstallPlan(ShopFeed.search(all, "uptime kuma")[0], containers: []).form.map { [$0.0, $0.1] }).write(to: URL(fileURLWithPath: "/src/form.json"))
}
var plan = InstallPlan(shop[0], containers: [qbit])
let blocked = Container.sample("web", port: 3001)
check(plan.name == "UptimeKuma" && plan.missing.isEmpty && plan.conflicts([blocked]).first?.by == "web", "bezette poort herkennen")
plan.freePorts([blocked]); check(plan.fields[0].value == "3002" && plan.conflicts([blocked]).isEmpty, "vrije poort kiezen")
check(plan.script.contains("/Docker/AddContainer") && plan.form.filter { $0.0 == "confValue[]" }.count == 1, "installatieformulier")
check(ShopScript.isAppFolder("/mnt/user/appdata/sonarr") && !["/mnt/user/appdata", "/mnt/user/appdata/", "/mnt/user/appdata/..", "/mnt/user/data/x", "/mnt/user/appdata/a/b", "/mnt/user/appdata/../x"].contains(where: ShopScript.isAppFolder), "alleen een eigen map onder appdata")
func mount(_ p: String) -> JSONValue { .object(["Source": .string(p)]) }
check(Container.ownFolders([mount("/mnt/user/appdata/sonarr/"), mount("/mnt/user/data")], others: [[mount("/mnt/user/appdata/radarr")]]) == ["/mnt/user/appdata/sonarr"]
      && Container.ownFolders([mount("/mnt/user/appdata/deel/x")], others: [[mount("/mnt/cache/appdata/deel")]]).isEmpty, "gedeelde map niet wissen")
check(Container.sample("a", port: 1, status: "Up 39 hours (healthy)").statusText == "Draait 39 uur" && Container.sample("a", port: 1, status: "Exited (137) 1 day ago").statusText == "1 dag geleden gestopt" && Container.sample("a", port: 1, status: "Up About an hour").statusText == "Draait 1 uur", "status in het Nederlands")
if let data = try? Data(contentsOf: URL(fileURLWithPath: "/src/feed.json")) { print("     populair:", try! ShopFeed.parse(data).prefix(25).map(\.name).joined(separator: ", ")) }
// Huis
func st(_ id: String, _ state: String, _ a: [String: JSONValue] = [:]) -> HAState { HAState(entity_id: id, state: state, attributes: a) }
let home = [st("camera.woonkamer_c200_hd_stream_direct", "idle", ["friendly_name": .string("C200 HD Stream (Direct)")]), st("camera.lenovo_tab_m10", "idle"), st("button.woonkamer_c200_move_left", "x"), st("button.voordeur_open_deur", "x"),
            st("sensor.p1_meter_vermogen_fase_1", "1", ["device_class": .string("power")]), st("sensor.p1_meter_vermogen", "146.0", ["device_class": .string("power"), "unit_of_measurement": .string("W")]), st("event.voordeur_ding", "2026-12-29T14:50:28.472+00:00"), st("sensor.stopcontact", "3", ["device_class": .string("power")])]
check(HomePick.cameras(home).map(\.shortName) == ["C200"] && HomePick.motors(home[0], home) == [.left: "button.woonkamer_c200_move_left"], "camera's zonder tablet, met draaiknoppen")
check(HomePick.watts(HomePick.power(home)) == 146 && HomePick.doorButton(home)?.id == "button.voordeur_open_deur" && HomePick.bell(home)?.id == "event.voordeur_ding", "stroom en deurbel vinden")
check(PastMessage.parse([.object(["when": .string("2026-12-29T20:07:17+00:00"), "name": .string("Test"), "message": .string("huis¦Een bericht¦homehub://start")]), .object(["when": .string("2026-12-29T20:07:17+00:00"), "message": .string("started")])]).map(\.link) == ["homehub://start"], "eerdere meldingen")
check(Expiry.hint("Deze polis is geldig  tot 31 december 2027 en", today: "2026-12-29")?.day == "2027-12-31" && Expiry.hint("Factuurdatum 01-02-2028", today: "2026-12-29") == nil && Expiry.hint("Garantie tot 01/02/2020", today: "2026-12-29") == nil && Expiry.hint("einddatum: 15-03-2027", today: "2026-12-29")?.day == "2027-03-15", "aflopende contracten herkennen")
func doc(_ id: Int, _ c: Int?, _ f: Int?, _ t: Int? = nil) -> PaperlessDocument { try! JSONDecoder().decode(PaperlessDocument.self, from: Data(#"{"id":\#(id),"title":"d","correspondent":\#(c.map(String.init) ?? "null"),"storage_path":\#(f.map(String.init) ?? "null"),"document_type":\#(t.map(String.init) ?? "null")}"#.utf8)) }
check(FolderAdvice.suggest(doc(9, 1, nil), [doc(1, 1, 5), doc(2, 1, 5), doc(3, 1, 6), doc(4, 2, 7)]) == 5 && FolderAdvice.suggest(doc(9, 3, nil), [doc(1, 1, 5)]) == nil && FolderAdvice.suggest(doc(9, 1, nil), [doc(1, 1, 5), doc(2, 1, 6)]) == nil, "map voorstellen per afzender")
let site = URL(string: "http://192.168.1.10:8989/login")
check(SiteLogin.isSameSite(site, URL(string: "http://192.168.1.10:8989")) && !SiteLogin.isSameSite(site, URL(string: "http://192.168.1.10:80")) && !SiteLogin.isSameSite(site, URL(string: "https://192.168.1.10:8989")) && !SiteLogin.isSameSite(site, URL(string: "http://192.168.1.11:8989")) && !SiteLogin.isSameSite(nil, nil) && SiteLogin.isSameSite(lan, URL(string: "http://192.168.1.10:80/x")), "wachtwoord alleen op hetzelfde adres")
check(LoginScript.origin(site!) == "http://192.168.1.10:8989" && LoginScript.origin(URL(string: "http://Tower.local:80/x")!) == "http://tower.local", "adres voor het inlogscript")
if let path = ProcessInfo.processInfo.environment["SCRIPT_OUT"] {
    let login = SiteLogin(user: "mar\"tijn", password: "ge'he\\im</script>")
    try! LoginScript.run(login, on: URL(string: "http://login.test")!).write(toFile: path + "/login.js", atomically: true, encoding: .utf8)
    try! LoginScript.run(nil, on: URL(string: "http://login.test")!).write(toFile: path + "/detect.js", atomically: true, encoding: .utf8)
    try! GUIScript.chrome(hidden: true).write(toFile: path + "/chrome.js", atomically: true, encoding: .utf8)
    try! GUIScript.paste("echo \"hoi\"\r\necho 'twee' $HOME \u{1B}[201~\u{3}\n\n").write(toFile: path + "/paste.js", atomically: true, encoding: .utf8)
    try! GUIScript.pages.write(toFile: path + "/pages.js", atomically: true, encoding: .utf8)
}
check(UnraidPage.parse(#"[{"title":"Docker","path":"/Settings/DockerSettings"},{"title":"x","path":"javascript:alert(1)"},{"title":"x","path":"//evil"}]"#).count == 1, "Unraid-pagina's lezen")
check(Service.calibre.matches(image("calibre-web-automated", "crocodilestick/calibre-web-automated:latest")) && Service.bindery.matches(image("bindery", "ghcr.io/vavallee/bindery:latest")), "boeken-apps herkennen")
let media = "/mnt/user/media"
check(Bindery.ingestPath(library: [(media + "/books/library", "/calibre-library"), (media + "/books/ingest", "/cwa-book-ingest")], bindery: [("/mnt/user/appdata/bindery", "/config"), (media, "/data")]) == "/data/books/ingest", "invoermap voor Bindery bepalen")
check(Bindery.ingestPath(library: [("/a/ingest", "/cwa-book-ingest")], bindery: [("/a/ing", "/x")]) == nil, "geen gedeelde map")
let odd = Book(title: "Wat? Een/boek: \"1\"", authors: ["A. B."])
check(odd.filename(BookFile(format: "EPUB", path: "", size: nil)) == "Wat  Een boek   1  - A. B.epub", "veilige bestandsnaam: \(odd.filename(BookFile(format: "EPUB", path: "", size: nil)))")
let drives = try! Scrutiny.parse(Data(#"{"data":{"summary":{"a":{"device":{"archived":false,"device_name":"sda","model_name":"SU630","capacity":480103981056,"device_status":0},"smart":{"collector_date":"2026-12-27T23:00:02Z","power_on_hours":4576}},"b":{"device":{"device_name":"nvme0n1","capacity":1,"device_status":2},"smart":{"temp":42}}}},"success":true}"#.utf8))
check(drives.map(\.name) == ["nvme0n1", "sda"] && !drives[0].isHealthy && drives[0].temperature == 42 && drives[1].age == "6 maanden gebruikt", "schijfgezondheid lezen")
if let text = ProcessInfo.processInfo.environment["DEMO_HOST"], ProcessInfo.processInfo.environment["DEMO_HOST"] != "" {
    func at(_ port: Int) -> URL { URL(string: "http://\(text):\(port)")! }
    let from = Date().addingTimeInterval(-3 * 86400), to = Date().addingTimeInterval(14 * 86400)
    let tv = Arr(.sonarr, base: at(8989), key: "geheim"), film = Arr(.radarr, base: at(7878), key: "geheim")
    try await tv.check()
    let episodes = try await tv.calendar(from: from, to: to), films = try await film.calendar(from: from, to: to)
    check(episodes.first?.detail.hasPrefix("S02E05") == true && films.first?.detail == "Online", "agenda van Sonarr en Radarr")
    let stuck = try await tv.problems(); check(stuck.count == 1 && stuck[0].name == "Severance S02E04" && !stuck[0].reason.isEmpty, "vastgelopen download")
    try await tv.replace(stuck[0].id); check(true, "andere versie zoeken")
    do { try await Arr(.sonarr, base: at(8989), key: "fout").check(); check(false, "Sonarr foute sleutel") } catch let e as ServiceError { check(e == .unauthorized("Sonarr"), "Sonarr foute sleutel") }
    let p = Prowlarr(base: at(9696), key: "geheim")
    let sources = try await p.indexers(), off = try await p.paused(), broken = try await p.testAll()
    check(sources.count == 3 && off == [2] && broken == [2], "zoekbronnen van Prowlarr")
    let j = Jellyfin(base: at(8096), key: "geheim")
    let watching = try await j.playing(), latest = try await j.latest()
    check(watching.count == 1 && watching[0].progress == 0.5 && latest.count > 3, "Jellyfin")
    try await j.control(watching[0].id, "PlayPause"); check(true, "Jellyfin pauzeren")
    let shelf = CalibreWeb(base: at(8083), user: "martijn", password: "geheim")
    let first = try await shelf.page(CalibreWeb.all)
    let b = first.books[0]
    check(first.books.count == 9 && b.title == "Max Havelaar & meer" && b.author == "Multatuli" && b.number == 1 && b.sortedFiles.map(\.format) == ["EPUB", "PDF"] && b.series == "Klassiekers" && b.seriesIndex == "2", "bibliotheek lezen")
    let more = try await shelf.page(first.next ?? ""); check(more.books.count == 5 && more.next == nil, "volgende pagina")
    let hits = try await shelf.search("dracula & co"); check(hits.books.isEmpty, "zoeken in bibliotheek")
    let dracula = try await shelf.search("dracula"); check(dracula.books.count == 1, "boek gevonden")
    let file = try await shelf.load(b.sortedFiles[0].path); check(String(decoding: file, as: UTF8.self) == "EPUB 1", "boek downloaden")
    do { _ = try await shelf.load("http://kwaad.test/x"); check(false, "ander adres") } catch { check(true, "wachtwoord gaat niet naar een ander adres") }
    do { _ = try await CalibreWeb(base: at(8083), user: "martijn", password: "fout").page(CalibreWeb.all); check(false, "fout") } catch let e as ServiceError { check(e == .unauthorized("Calibre-Web"), "Calibre-Web fout wachtwoord") }
    let bin = Bindery(base: at(8787), key: "geheim")
    try await bin.check()
    let offers = try await bin.search("hobbit"); check(offers.count == 5 && offers[0].detail == "J.R.R. Tolkien · 1937" && offers[1].libraryBookId == 4, "boeken zoeken in Bindery")
    let picture = try await bin.image(offers[0].imageUrl ?? ""); check(!picture.isEmpty, "kaft via Bindery")
    let plain = try await bin.register(offers[0], author: nil), known = try await bin.register(offers[1], author: nil); check(plain == 5 && known == 4, "boek bekend maken")
    let guess = Bindery.likelyAuthor(of: offers[3], among: offers); check(guess == "C.S. Lewis", "schrijver raden: \(guess ?? "-")")
    let without = try await bin.register(offers[3], author: nil), with = try await bin.register(offers[3], author: guess); check(without == nil && with == 9, "boek zonder schrijver toch ophalen")
    check(Bindery.likelyAuthor(of: offers[3], among: [offers[0], offers[3]]) == nil, "geen schrijver verzinnen")
    let run = try await bin.startSearch(4), rerun = try await bin.startSearch(9), owned = try await bin.startSearch(77); check(run == "run-4" && rerun == "run-9" && owned == nil, "zoeken starten")
    let good = try await bin.outcome(of: "run-4"), none = try await bin.outcome(of: "run-9"); check(good == .found && none == .nothing, "uitkomst van het zoeken")
    let coming = try await bin.queue(); check(coming.count == 3 && coming[0].fraction == 0.4 && coming[1].hasFailed && coming[2].isDone, "boeken onderweg")
    let before = try await bin.ingestPath(); try await bin.setIngestPath("/data/books/ingest"); let after = try await bin.ingestPath()
    check(before.isEmpty && after == "/data/books/ingest", "Bindery aan bibliotheek koppelen")
    let papers = Paperless(base: at(8000), token: "geheim")
    let archive = try await papers.allDocuments(), catalog = try await papers.catalog()
    check(archive.count == 6 && catalog.correspondents.count == 3 && catalog.tags[0].color == "#a6cee3", "documenten en indeling lezen")
    let byMonth = DocumentGrouping.month.groups(archive, catalog), bySender = DocumentGrouping.correspondent.groups(archive, catalog)
    check(byMonth.map(\.title) == ["December 2026", "November 2026", "Oktober 2025"] && byMonth[0].documents.count == 3, "documenten per maand")
    check(bySender.map(\.title) == ["Coolblue", "Vattenfall", "Zilveren Kruis", "Zonder afzender"], "documenten per afzender: \(bySender.map(\.title))")
    var paper = archive[0]; paper.title = "Nieuw"; paper.document_type = nil; paper.tags = [1, 2]
    try await papers.update(paper); let sender = try await papers.create(.correspondents, "Ziggo"); try await papers.delete(3); check(sender.id == 99, "document aanpassen en verwijderen")
    let job = try await papers.upload(Data("%PDF".utf8), filename: "a.pdf", title: "a", mime: "application/pdf"), twice = try await papers.upload(Data("%PDF".utf8), filename: "Dubbel.pdf", title: "Dubbel", mime: "application/pdf")
    let fine = try await papers.result(of: job ?? ""), refused = try await papers.result(of: twice ?? ""); check(fine == .added && refused == .refused("Dit document staat al in Paperless"), "uitkomst van het versturen")
    let plate = try await papers.thumbnail(1); check(!plate.isEmpty && paper.filename() == "Nieuw.pdf", "voorbeeldplaatje")
    let seen = try await j.history(); check(seen.films["438631"] != nil && seen.series["371980"] == Format.date("2026-11-02T20:00:00Z"), "kijkgeschiedenis")
    let bigFilms = try await film.stored(seen), bigSeries = try await tv.stored(seen)
    check(bigFilms.map(\.title) == ["Oppenheimer", "Dune"] && bigFilms[1].watched != nil && bigFilms[0].watched == nil && bigSeries.count == 1 && bigSeries[0].watched != nil, "opruimhulp")
    try await film.deleteStored(bigFilms[0].number); check(true, "film verwijderen")
    try await papers.move([4], to: 3); let moved = try await papers.allDocuments(); check(catalog.folders.count == 9 && moved.first { $0.id == 4 }?.storage_path == 3 && moved.first { $0.id == 2 }?.expiry(1) == "2027-01-20", "documenten in mappen")
    let zip = try await papers.zip([1, 2]), field = try await papers.expiryField(), texts = try await papers.contents(); check(!zip.isEmpty && field == 1 && texts[3].flatMap { Expiry.hint($0, today: "2026-12-29") }?.day == "2028-11-21", "map downloaden en garantiedatum lezen")
    let house = HomeAssistant(base: at(Int(ProcessInfo.processInfo.environment["DEMO_HA"] ?? "") ?? 8124), token: "x"), day = try await house.agenda(), past = try await house.messages(), rings = try await house.moments("event.voordeur_ding"), all = try await house.states()
    check(day.map(\.title) == ["Kantoordag", "Tandarts"] && past.count == 3 && past[0].kind == "deurbel" && rings.count == 3, "agenda, meldingen en aanbellen")
    let groups = ParcelGroup.groups(Parcel.all(in: all, history: true)); check(groups.map(\.title).contains("Klaar om op te halen") && groups.last?.title == "Bezorgd" && HomePick.cameras(all).count == 3 && HomePick.motors(all.first { $0.entity_id.contains("tapo_c200") }!, all).count == 4, "pakketten per groep: \(groups.map(\.title))")
    let rooms = try await house.rooms(); check(rooms.map(\.name) == ["Keuken", "Woonkamer"] && rooms[0].entities == ["light.keuken"], "kamers uit Home Assistant")
    let cart = try await house.items("todo.keuken_picnic_winkelwagen"), rain = try await house.forecast("weather.buienradar"); check(cart.count == 2 && rain.first?.temperature == 8.4, "winkelwagen en weer")
    let said = try await house.converse("Hoe warm is het?", agent: "a", conversation: nil), made = try await house.generate("x", entity: "ai_task.a"); check(said.text.contains("20,4") && said.conversation == "c1" && made.contains("Ziggo"), "praten met het huis en de AI")
    let weekly = try await house.statistics(["sensor.p1"], since: Date().addingTimeInterval(-5 * 86400), period: "day", kind: "change"); check((weekly["sensor.p1"]?.count ?? 0) >= 4, "dagverbruik ophalen")
    let snaps = try await house.bellPhotos(); check(snaps.count == 2 && abs(snaps[0].date.timeIntervalSinceNow + 3 * 3600) < 5, "foto's van de deurbel")
    let going = try await j.resume(); check(going.count == 2 && going[0].detail == "S02E01 · Hello, Ms. Cobel" && going[0].fraction == 0.42, "verder kijken")
    let subs = Bazarr(base: at(6767), key: "geheim"), lacking = try await subs.missing(); try await subs.search(lacking[1]); check(lacking.map(\.detail) == ["Nederlands", "2x04 · Nederlands"], "ontbrekende ondertitels")
    try await ServerOrder.snelheid.send(at(8090)); check(true, "opdracht voor de server")
    let printer = LabelPrinter(base: at(9180))
    let shown = try await printer.preview(Data("%PDF-1.4".utf8), label: 1); check(shown.count == 2 && !shown.image.isEmpty, "labelvoorbeeld")
    let printed = try await printer.print(Data("%PDF-1.4".utf8)); check(printed == 2, "label printen")
    do { _ = try await printer.print(Data("nee".utf8)); check(false, "kapotte pdf") } catch let e as ServiceError { check(e.localizedDescription == "Labelprinter: geen leesbare pdf", "kapotte pdf") }
}

// Versie 5.1
func moment(_ t: String) -> Date { Format.date("2026-12-30T\(t)Z")! }
let bells = [moment("09:26:40.115"), moment("09:28:05.714"), moment("09:28:19.244"), moment("12:39:24.789"), moment("12:39:39.662")], unlocks = [moment("09:28:05.716"), moment("09:28:19.246"), moment("12:39:39.664")]
let visits = DoorLog.rings(bells, unlocked: unlocks)
check(visits.map(\.date) == [bells[3], bells[0]] && visits[0].opened == unlocks[2], "valse bel bij het openen telt niet mee")
check(DoorLog.missed(visits, seen: .distantPast, now: moment("13:00:00")) == nil && DoorLog.missed(DoorLog.rings([bells[3]], unlocked: []), seen: .distantPast, now: moment("13:00:00"))?.date == bells[3] && DoorLog.missed(DoorLog.rings([bells[3]], unlocked: []), seen: bells[3], now: moment("13:00:00")) == nil, "gemiste bel")
var amsterdam = Calendar(identifier: .gregorian); amsterdam.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
let shot = BellPhoto("2026-12-30_13-39-25.jpg", calendar: amsterdam)
check(shot?.date == moment("12:39:25") && BellPhoto("deurbel.jpg") == nil && DoorLog.rings([bells[3]], unlocked: [], photos: [shot!])[0].photo == shot, "foto hoort bij de juiste bel")
check(DoorLog.moments(visits, unlocked: unlocks, ways: [DoorOpening(date: moment("12:39:35"), way: "via de app")]).first?.title == "Deur geopend via de app", "hoe de deur openging")
check(OwnerWord.clean("Martijn's Huis") == "Martijn" && OwnerWord.clean("Martijn’s") == "Martijn" && OwnerWord.clean("Hans") == "Hans" && OwnerWord.clean("") == "", "naam zonder 's")
let lampA = st("light.bank", "on", ["friendly_name": .string("Bank"), "supported_color_modes": .array([.string("color_temp"), .string("xy")]), "brightness": .number(127.5)])
let house51 = [lampA, st("light.alles", "on", ["entity_id": .array([])]), st("light.camera_floodlight_timed", "on"), st("light.tv_strip", "unavailable"), st("switch.x_stopcontact", "on", ["device_class": .string("outlet"), "friendly_name": .string("Kerstboom Stopcontact")]),
               st("switch.balkon", "on", ["device_class": .string("outlet"), "friendly_name": .string("Balkon stopcontact")]), st("switch.container_sonarr", "on"), st("media_player.tv", "on"), st("sensor.iphone_hart", "unavailable", ["device_class": .string("battery")]),
               st("sensor.a_duolingo_streak", "539"), st("sensor.a_duolingo_longest_streak", "600"), st("sensor.a_duolingo_today_xp", "0")]
check(HomePick.allOff(house51).map(\.id) == ["light.bank", "switch.x_stopcontact"], "alles uit: alleen lampen en de kerstboom")
check(HomePick.broken(house51).map(\.id) == ["light.tv_strip"] && lampA.brightness == 50 && lampA.canColor && lampA.canWarm && HomePick.duolingo(house51)?.streak == 539, "wat niet reageert, dimmen en Duolingo")
let use = PowerUse([StatPoint(date: moment("08:00:00"), value: 1.5), StatPoint(date: moment("08:00:00").addingTimeInterval(-86400), value: 5)], now: moment("14:00:00"))
check(use.today == 1.5 && use.yesterday == 5 && use.month == 6.5 && PowerUse.price("€ 0,28") == 0.28 && PowerUse.price("28") == nil && PowerUse.money(5, 0.28) == "€ 1,40", "stroom per dag met kosten")
let points = HomeAssistant.points(try! JSONDecoder().decode(JSONValue.self, from: Data(#"{"sensor.a":[{"start":1798412400000,"end":1,"change":4.4}]}"#.utf8)), "change")
check(points["sensor.a"]?.first == StatPoint(date: Date(timeIntervalSince1970: 1798412400), value: 4.4), "verloop lezen")
let extra = ServerExtra.parse(#"{"op":1798636562,"mappen":{"op":1,"lijst":[{"pad":"/mnt/user/media","bytes":10},{"pad":"/mnt/user/media/tv","bytes":4},{"pad":"/mnt/user/system","bytes":20}]},"apps":{"sonarr":{"sjabloon":"/boot/config/plugins/dockerMan/templates-user/my-sonarr.xml","beeld":"ghcr.io/linuxserver/sonarr:latest","versies":[{"digest":"ghcr.io/linuxserver/sonarr@sha256:d6bac2bcea29983e4588289bfcea8264639a7f2fce5d2a71af2c4283c15e9293","versie":"4.0.20","sinds":1}]}},"snelheid":[{"op":1,"down":824.1,"up":621,"ping":5}],"vast":[],"uitval":[],"backup":{}}"#)
check(extra?.folders(in: nil).map(\.name) == ["system", "media"] && extra?.folders(in: "/mnt/user/media").map(\.name) == ["tv"] && extra?.apps?["sonarr"]?.versies[0].title == "Versie 4.0.20", "gegevens van het hulpscript")
let old = extra!.apps!["sonarr"]!
check(VersionPlan.page(old.sjabloon!)?.hasSuffix("my-sonarr.xml") == true && VersionPlan.page("/boot/config/../x.xml") == nil && VersionPlan.script(old.versies[0].digest) != nil && VersionPlan.script("a b;rm") == nil, "vorige versie terugzetten")
let growth = (0..<20).map { StatPoint(date: moment("08:00:00").addingTimeInterval(Double($0 - 20) * 86400), value: 50 + Double($0)) }
let end51 = StorageForecast.full(growth, now: moment("08:00:00")); check(end51.map { abs($0.timeIntervalSince(moment("08:00:00")) / 86400 - 30) < 1 } == true && StorageForecast.full(growth.map { StatPoint(date: $0.date, value: 16) }) == nil, "schatting wanneer de opslag vol is")
check(OwnParcel.guess("3SABCD0123456789") == "PostNL" && OwnParcel.guess("JVGL0612345678901234") == "DHL" && OwnParcel.guess("1Z999AA10123456784") == "UPS" && OwnParcel.guess("INTLCMB2C000123456") == "Dragonfly" && OwnParcel(code: "3S1", name: "", carrier: "PostNL", postcode: "1234 ab").link?.absoluteString == "https://jouw.postnl.nl/track-and-trace/3S1-NL-1234AB", "bezorger raden")
let mine = [OwnParcel(code: "3S1", name: "Boek", carrier: "PostNL")]; check(OwnParcel.load(OwnParcel.save(mine)).first?.name == "Boek" && OwnParcel.load("x").isEmpty, "eigen pakketten bewaren")
let long = String(repeating: "Factuur van Ziggo over december. ", count: 6)
check(Duplicates.find([doc(1, 1, 1), doc(2, 1, 1), doc(3, 1, 1), doc(4, 1, 1)], [1: long, 2: long.uppercased() + "\n", 3: "kort", 4: "kort"]).map { $0.documents.map(\.id) } == [[1, 2]], "dubbele documenten")
var brief = CancelLetter(); check(!brief.isReady, "lege opzegbrief"); brief.company = "Ziggo"; brief.name = "M. Test"; brief.number = "12"; brief.place = "1234 AB Teststad"
check(brief.isReady && brief.text(today: "30 december 2026").contains("Teststad, 30 december 2026") && brief.text(today: "x").contains("(12)"), "opzegbrief")
check(AskPapers.terms("Ziggo, internet;\n contract.") == ["Ziggo", "internet", "contract"] && AskPapers.prompt("q", [("Titel", "2026", String(repeating: "a ", count: 9000))]).count < 4600, "vraag je documenten")
let hidden = ExplainLog.excerpt(["ok", "Error: api_key=abcdef12345 failed for jan@test.nl", "info"]); check(hidden == ["Error: api_key=*** failed for ***"], "geen sleutels naar de AI: \(hidden)")
check(AppGroup.of(Container.sample("sonarr", port: 1)) == .media && AppGroup.of(Container.sample("Redis", port: 1)) == .documents && AppGroup.of(Container.sample("ntfy", port: 1)) == .home && AppGroup.of(Container.sample("scrutiny", port: 1)) == .system, "groepen in Docker")
Remembered.folder = FileManager.default.temporaryDirectory.appendingPathComponent("onthoud-test"); Remembered.save("proef", Data("[1,2]".utf8)); Thread.sleep(forTimeInterval: 0.3)
check(Remembered.load("proef", as: [Int].self)?.value == [1, 2] && Remembered.load("niets", as: [Int].self) == nil, "laatst bekende gegevens"); Remembered.forget()
let locker = try! JSONDecoder().decode(JSONValue.self, from: Data(#"[{"barcode":"3S9","carrier":"DHL","status":"ready_for_pickup","delivered":false,"pickup":true,"raw":{"shipment":{"pickupCode":"8412"}}}]"#.utf8))
check(Parcel.all(in: [st("sensor.x_inkomende_pakketten", "1", ["parcels": locker])]).first?.pickupCode == "8412", "afhaalcode")


// 5.2
func num(_ n: Double) -> JSONValue { .number(n) }
let nlCal = Calendar.current
func on(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { nlCal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }
let wed = on(2026, 12, 30, 14, 0) // woensdag
func said(_ t: String) -> Spoken { ReminderText.parse(t, now: wed) }
let spoken: [(String, String, Date?, Bool)] = [
    ("Morgen om 9 uur de tandarts bellen", "De tandarts bellen", on(2026, 12, 31, 9), true), ("melk kopen", "Melk kopen", nil, false), ("Om half tien 's avonds de was", "De was", on(2026, 12, 30, 21, 30), true),
    ("vrijdag vuilnis buiten zetten", "Vuilnis buiten zetten", on(2027, 1, 1), false), ("over 20 minuten de oven uit", "De oven uit", wed.addingTimeInterval(1200), true), ("vanavond om 8 uur Anne bellen", "Anne bellen", on(2026, 12, 30, 20), true),
    ("Herinner me eraan om 3 uur te bellen", "Bellen", on(2026, 12, 30, 15), true), ("overmorgen 14:30 kapper", "Kapper", on(2027, 1, 1, 14, 30), true), ("morgenavond sporten", "Sporten", on(2026, 12, 31, 19), true), ("maandag kwart over tien overleg", "Overleg", on(2027, 1, 4, 10, 15), true),
    ("om 9 uur bellen", "Bellen", on(2026, 12, 30, 21), true), ("over 2 weken paspoort", "Paspoort", on(2027, 1, 13), false)]
for (t, title, date, timed) in spoken { let r = said(t); check(r.title == title && r.date == date && r.hasTime == timed, "herinnering \"\(t)\": \(r.title) \(r.date.map { "\($0)" } ?? "-") \(r.hasTime)") }
let work52 = [WorkDay(title: "Thuis | ICT_TelefoonThuis", start: on(2026, 12, 3, 8), end: on(2026, 12, 3, 16, 30)), WorkDay(title: "ICT SK | ICT_Balie", start: on(2026, 12, 31, 7, 30), end: on(2026, 12, 31, 17))]
let dec = RosterMonth(wed, work52, published: on(2026, 12, 31)), jan = RosterMonth(on(2027, 1, 5), work52, published: on(2026, 12, 31))
check(dec.blanks == 1 && dec.days.count == 31 && dec.count(\.isHome) == 1 && dec.count(\.isLong) == 1 && dec.days[0].kind == .free && jan.days[0].kind == .unknown && Shift.of("TW | Balie/VB-user Mails") == .balie, "rooster per maand")
check(Shift.plain("Thuis | ICT_TelefoonThuis") == "Thuiswerk: Telefoon" && Shift.plain("Eten met Anne | 19:00") == "Eten met Anne | 19:00", "naam van een dienst")
let wet = Rain.parse("000|14:00\r\n000|14:05\r\n109|14:10\n120|14:15\n", now: wed)
check(wet.count == 4 && abs(wet[2].amount - 1) < 0.001 && Rain.text(wet, now: wed) == "Nu droog, regen vanaf 14:10." && Rain.word(Rain.at(on(2026, 12, 30, 14, 12), wet)!) == "Regen", "regen: \(Rain.text(wet, now: wed))")
let near = Rain.parse("000|23:55\n000|00:05", now: on(2026, 12, 30, 23, 54)); check(near[1].date == on(2026, 12, 31, 0, 5), "regen rond middernacht")
let isoF = ISO8601DateFormatter()
let bus = st("sensor.lijn", "x", ["line_number": .string("8"), "destination": .string("Centrum"), "stop_name": .string("Utrecht, Dorpsweg"), "expected_departure": .string(isoF.string(from: wed.addingTimeInterval(420))), "scheduled_departure": .string(isoF.string(from: wed.addingTimeInterval(300)))])
let line = Departure.lines([bus], now: wed); check(line.count == 1 && line[0].stop == "Dorpsweg" && line[0].all[0].delay == 2 && line[0].all[0].minutes(wed) == 7, "bus met vertraging")
let trein = st("sensor.w_vertrek", "x", ["departure_time_planned": .string("14:10"), "departure_time_actual": .string("14:13"), "next": .string("14:25"), "route": .array([.string("A"), .string("Utrecht Centraal")])])
let trains = Departure.train([trein], now: wed); check(trains.count == 2 && trains[0].delay == 3 && trains[0].goal == "Utrecht Centraal", "trein")
check(Sent.clean("zooplus.nl Retouren - Katoen Natie Building 46") == "Zooplus.nl" && Sent.clean("Retour") == "Retour" && Sent.clean("H&m") == "H&m", "naam van een ontvanger: \(Sent.clean("zooplus.nl Retouren - Katoen Natie Building 46"))")
var regs = Regular.learn([], ["Komkommer (1 stuk)", "Halfvolle melk 1 L (2 stuks)"], now: wed); regs = Regular.learn(regs, ["Komkommer (1 stuk)"], now: wed.addingTimeInterval(3600)); check(regs.map(\.count) == [1, 1] && regs.contains { $0.name == "Halfvolle melk 1 L" }, "vaste producten"); regs = Regular.learn(regs, ["Komkommer (3 stuks)"], now: wed.addingTimeInterval(5 * 86400)); check(regs[0].name == "Komkommer" && regs[0].count == 2 && Regular.load(Regular.save(regs)) == regs, "vaste producten tellen")
for (a, b) in [("200 gram pasta", "pasta"), ("2 kipfilets, in blokjes", "kipfilets"), ("1 el olijfolie", "olijfolie"), ("½ rode ui (gesnipperd)", "rode ui"), ("1 blikje kokosmelk", "kokosmelk"), ("zout", "zout"), ("3 teentjes knoflook", "knoflook")] { check(Mealie.product(a) == b, "ingrediënt \(a): \(Mealie.product(a))") }
let amber = Shade.warmth(450), blue = Shade.xy(0.16, 0.05); check(amber.red > amber.blue && blue.blue > 0.9 && blue.green < 0.5, "kleuren van Hue")
let hue = try! JSONDecoder().decode(JSONValue.self, from: Data(#"{"data":{"data":{"full_state":[{"id":"redacted-g1","type":"zone","metadata":{"name":"Bureau"}},{"id":"redacted-s","type":"scene","metadata":{"name":"Rusten"},"group":{"rid":"g1"},"palette":{"color":[],"color_temperature":[{"color_temperature":{"mirek":447}}]},"actions":[]}]}}}"#.utf8))
check(HueScenes.parse(hue)[HueScenes.key("bureau", "rusten")]?.count == 1, "sferen lezen")
let block = Data((0..<9000).map { UInt8($0 % 251) }), parts52 = ServerCopy.parts(block, id: 1798647131)!
check(Data(base64Encoded: parts52.map { $0.split(separator: " ")[3] }.joined()) == block && parts52.allSatisfy { $0.utf8.count < 4096 } && ServerCopy.parts(Data(count: 200_000), id: 1) == nil, "reservekopie in \(parts52.count) stukjes")
let deal = st("sensor.aanbiedingen_vaste_zoektermen", "1", ["deals": .array([.object(["title": .string("Kaas"), "price_now": num(1.19), "price_was": num(2.39), "deal_text": .string("2 voor 12.00 · 2 voor 12.00")])])]); check(Offer.matched([deal], "vaste_zoektermen").first?.deal == "2 voor 12,00", "tekst van een aanbieding"); check(Offer.matched([deal], "vaste_zoektermen").first?.price == "€ 1,19, was € 2,39", "aanbieding")
let soon = st("sensor.picnic_begin_van_het_tijdslot_van_de_volgende_bestelling", isoF.string(from: wed.addingTimeInterval(7200))); check(PicnicDelivery.next([soon], now: wed)?.isExact == false && PicnicDelivery.next([soon], now: wed.addingTimeInterval(20000)) == nil, "Picnic")
let film52 = try! JSONDecoder().decode([Jellyfin.Pick].self, from: Data(#"[{"Id":"1","Name":"A","Type":"Movie","Genres":["Comedy"],"RunTimeTicks":54000000000},{"Id":"2","Name":"B","Type":"Series","Genres":["Drama"]},{"Id":"3","Name":"C","Type":"Movie","Genres":["Komedie"],"RunTimeTicks":90000000000}]"#.utf8))
check(WatchPick.choose(film52, mood: .laugh, short: true, kind: "Alles").map(\.Id) == ["1"] && WatchPick.choose(film52, mood: .any, short: false, kind: "Series").map(\.Id) == ["2"], "filmkeuze")
check(StartLayout.load(#"{"parts":["apps","parcels"]}"#).parts.prefix(6) == [.quick, .travel, .samen, .today, .reminders, .apps], "startindeling met nieuwe onderdelen")
if let u = URL(string: "http://127.0.0.1:9925"), ProcessInfo.processInfo.environment["DEMO_HOST"] != nil {
    let huis = HomeAssistant(base: URL(string: "http://127.0.0.1:\(ProcessInfo.processInfo.environment["DEMO_HA"] ?? "8124")")!, token: "x")
    do { let todo = try await huis.reminders("todo.homehub_herinneringen"); check(todo.count == 3 && todo[0].hasTime, "herinneringen ophalen") } catch { check(false, "herinneringen: \(error)") }
    do { let w = try await huis.work("calendar.rooster", from: Date(), to: Date()); check(w.count > 20, "rooster ophalen") } catch { check(false, "rooster: \(error)") }
    do { let c = try await huis.hueColors(); check(c["woonkamer|dampgolf"]?.count == 3, "sferen ophalen") } catch { check(false, "sferen: \(error)") }
    let m = Mealie(base: u, key: "geheim")
    let found = try await m.recipes(), plan = try await m.menu(from: Date(), days: 7), full = try await m.recipe("pasta-pesto")
    check(found.count == 3 && plan.map(\.name) == ["Pasta pesto met kip", "Pizza"] && full.recipeIngredient?.map(\.product) == ["pasta", "kipfilets", "olijfolie"], "Mealie")
}

// Tegen een echte Home Assistant en qBittorrent, als die draaien.
let env = ProcessInfo.processInfo.environment
if let url = env["HA_URL"].flatMap(URL.init(string:)), let token = env["HA_TOKEN"] {
    let ha = HomeAssistant(base: url, token: token)
    let found = await HomeAssistant.probe(url)
    check(found, "HA herkend")
    let config = try await ha.config(); check(!config.version.isEmpty, "HA versie \(config.version)")
    let states = try await ha.states(); check(!states.isEmpty, "HA \(states.count) entiteiten")
    let ok = try await ha.checkConfig(); check(ok.result == "valid", "HA configuratie geldig")
    let entries = try await ha.entries(); check(!entries.isEmpty, "HA \(entries.count) integraties")
    _ = try await ha.issues(); check(true, "HA reparaties")
    _ = try await ha.log(); check(true, "HA logboek")
    try await ha.reload(entry: entries.first { $0.domain == "sun" }!.entry_id); check(true, "HA integratie herladen")
    let auto = states.first { $0.domain == "automation" }!
    try await ha.service("automation", "turn_off", entity: auto.entity_id)
    let after = try await ha.states().first { $0.id == auto.id }!; check(!after.isOn, "HA automatisering uitzetten")
    do { _ = try await ha.addons(); check(false, "zonder Supervisor") } catch let e as ServiceError { check(true, "zonder Supervisor: \(e.localizedDescription)") }
    do { _ = try await HomeAssistant(base: url, token: "fout").entries(); check(false, "HA fout token") } catch let e as ServiceError { check(e == .unauthorized("Home Assistant"), "HA fout token") }
}
if let url = env["QBT_URL"].flatMap(URL.init(string:)), let secret = env["QBT_SECRET"] {
    let q = QBittorrent(base: url, user: "admin", secret: secret)
    _ = try await q.torrents(); check(true, "qBittorrent lijst na inloggen")
    let t = try await q.transfer(); check(t.dl_info_speed >= 0, "qBittorrent snelheid")
    let before = try await q.isSlow(); try await q.toggleSlow(); let now = try await q.isSlow(); check(before != now, "qBittorrent trage modus")
    try await q.add("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=test", category: "")
    try await Task.sleep(nanoseconds: 1_500_000_000)
    let list = try await q.torrents(); check(list.count == 1, "qBittorrent toevoegen: \(list.first?.stateLabel ?? "-")")
    if let h = list.first?.hash {
        try await q.stop([h]); try await Task.sleep(nanoseconds: 800_000_000)
        let s = try await q.torrents().first; check(s?.isStopped == true, "qBittorrent stoppen")
        try await q.start([h]); try await q.delete(h, withFiles: false); try await Task.sleep(nanoseconds: 800_000_000)
        let left = try await q.torrents(); check(left.isEmpty, "qBittorrent verwijderen")
    }
    _ = try await q.categories(); check(true, "qBittorrent categorieën")
    do { _ = try await QBittorrent(base: url, user: "admin", secret: "fout").torrents(); check(false, "qBittorrent fout wachtwoord") } catch let e as ServiceError { check(e == .unauthorized("qBittorrent"), "qBittorrent fout wachtwoord") }
}
do {
    var n = ParcelNotes()
    n.rename("3S1", " Lamp "); n.hide("3S2", "Boeken", "PostNL"); n.hide("3S2", "Boeken", "PostNL")
    func parcel(_ id: String) -> Parcel { Parcel(id: id, carrier: "PostNL", title: "Winkel", status: "Onderweg", isDelivered: false, needsPickup: false, from: nil, to: nil, deliveredAt: nil) }
    let list = n.apply([parcel("3S1"), parcel("3S2"), parcel("3S3")])
    check(list.map(\.title) == ["Lamp", "Winkel"] && list[0].original == "Winkel", "pakketten: eigen naam en verborgen")
    check(ParcelNotes.read(n.text) == n && n.codes == "3S2" && ParcelNotes.read("onzin") == ParcelNotes(), "pakketten: bewaren")
    n.rename("3S1", ""); n.show("3S2")
    check(n == ParcelNotes(), "pakketten: terugzetten")
    for i in 0..<60 { n.hide("CODE\(1000 + i)", "x", "y") }
    check(n.codes.count <= 250 && n.codes.hasPrefix("CODE1059"), "pakketten: codes passen in Home Assistant")
    let a = "Factuur van de winkel voor een nieuwe lamp met snoer en stekker, bedrag 120 euro, betaald op maandag in januari", b = a.replacingOccurrences(of: "120", with: "135")
    let same = Duplicates.score(Duplicates.words(a), Duplicates.words(b)), diff = Duplicates.differences(a, b)
    check(same > 0.8 && same < 1 && diff.onlyFirst == ["120"] && diff.onlySecond == ["135"], "documenten: lijkt op elkaar")
    check(Duplicates.score(Duplicates.words(a), Duplicates.words("Handleiding voor het schoonmaken van een vaatwasser met een filter en twee sproeiarmen onderin de machine")) < 0.3, "documenten: lijkt niet")
}
do {
    let r = RecipeDraft.parse("Hier: {\"naam\":\"Rijst\",\"personen\":4,\"tijd\":\"30 minuten\",\"ingredienten\":[\"200 gram rijst\",\"\"],\"stappen\":[\"Kook.\"]} klaar")
    check(r?.name == "Rijst" && r?.servings == "4" && r?.ingredients.count == 1 && RecipeDraft.parse("{\"naam\":\"\"}") == nil, "recept uit AI-antwoord")
    check(CookTimer.seconds("Laat 20 minuten sudderen") == 1200 && CookTimer.seconds("Bak 1 uur in de oven") == 3600 && CookTimer.seconds("3 tot 5 min bakken") == 180 && CookTimer.seconds("Snijd 2 uien") == nil, "kookwekker uit de stap")
    let ideas = FridgeIdea.parse("{\"zie\":[\"ei\"],\"gerechten\":[{\"naam\":\"Omelet\",\"waarom\":\"snel\",\"mist\":[]}]}")
    check(ideas?.ideas.first?.name == "Omelet" && ideas?.seen == ["ei"], "koelkastfoto")
    let shop = Steam.featured(Data("{\"specials\":{\"items\":[{\"id\":10,\"name\":\"Spel\",\"discount_percent\":50,\"original_price\":2000,\"final_price\":1000},{\"id\":11,\"discount_percent\":0}]}}".utf8))
    check(shop.count == 1 && SteamGame.money(shop[0].now) == "€ 10,00", "Steam aanbiedingen")
    let html = "{\"results_html\":\"<a data-ds-appid=\\\"42\\\"><span class=\\\"title\\\">Ho &amp; Ha</span><div data-price-final=\\\"499\\\" data-discount=\\\"75\\\"></div></a>\"}"
    let found = Steam.search(Data(html.utf8)); check(found.first?.name == "Ho & Ha" && found.first?.old == 1996 && found.first?.percent == 75, "Steam zoeken")
    check(Steam.profile("https://steamcommunity.com/id/jan_1/").name == "jan_1" && Steam.profile("76561198000000000").id != nil && Steam.profile("a b").name == nil, "Steam profiel")
    let taste = Steam.taste([.init(id: 1, name: "", minutes: 900), .init(id: 2, name: "", minutes: 1)], [1: ["Actie"], 2: ["Puzzel"]])
    var g1 = SteamGame(id: 5, name: "A", old: 10, now: 5, percent: 50); g1.genres = ["Actie"]; var g2 = g1; g2 = SteamGame(id: 6, name: "B", old: 10, now: 5, percent: 50); g2.genres = ["Puzzel"]
    check(Steam.fitting([g2, g1], taste, owned: []).map(\.id) == [5] && Steam.fitting([g1], taste, owned: [5]).isEmpty, "Steam past bij jou")
    let news = Feed.parse("<rss><item><title><![CDATA[Brug dicht - DUIC]]></title><link>https://a.nl/1</link><source url=\"x\">DUIC</source><pubDate>Wed, 30 Dec 2026 08:00:00 GMT</pubDate></item><item><title>Kwaad</title><link>javascript:1</link></item></rss>", source: "x")
    check(news.count == 1 && news[0].title == "Brug dicht" && news[0].source == "DUIC" && news[0].date != nil, "nieuws lezen")
    check(Feed.parse("<feed><entry><title>Hoi</title><link href=\"https://b.nl\"/><updated>2026-12-30T08:00:00Z</updated></entry></feed>", source: "B").first?.source == "B", "nieuws atom")
    check(Saved.amount("1.299,95") == 1299.95 && Saved.amount("12.50") == 12.5 && Saved.amount("1.299") == 1299 && Saved.amount("€ 20") == 20 && Saved.amount("x") == nil, "bedragen")
    var s = Saved(); s.snooze(); s.resist(99); check(s.total == 100 && Box.read(Box.text(s), Saved()) == s, "bespaard")
    let cal = Calendar.current, now = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 20))!
    check(Wanted(name: "x", price: 1, added: now.addingTimeInterval(-3 * 86400)).daysLeft(now) == 4 && Wanted(name: "x", price: 1, added: now.addingTimeInterval(-30 * 86400)).daysLeft(now) == 0, "afkoelen")
    let m = Remember.parse("Onthoud dat het paspoort in de la ligt"), m2 = Remember.parse("Het paspoort ligt in de bovenste la.")
    check(m == nil && m2?.thing == "paspoort" && m2?.place == "in de bovenste la", "geheugen lezen")
    let list = [Remember(thing: "paspoort", place: "in de la"), Remember(thing: "schroevendraaiers", place: "gangkast")]
    check(Remember.find(list, "Waar ligt mijn paspoort?").first?.thing == "paspoort" && Remember.find(list, "waar is de schroevendraaier").first?.place == "gangkast" && Remember.find(list, "waar is het").isEmpty, "geheugen zoeken")
    let tasks = HouseTask2.parse("{\"taken\":[{\"wat\":\"licht\",\"kamer\":\"Woonkamer\",\"aan\":false},{\"wat\":\"boodschappen\",\"producten\":[\"melk\"]},{\"wat\":\"herinnering\",\"tekst\":\"was\",\"tijd\":\"2027-01-01T18:00\"},{\"wat\":\"deur\"},{\"wat\":\"stand\",\"stand\":\"Sloop\"}]}")
    check(tasks.count == 3 && tasks[1] == .groceries(["melk"]), "assistent doet alleen wat mag")
    var events: [(entity: String, name: String, on: Bool, date: Date)] = []
    for d in 0..<14 { events.append(("light.a", "Lamp", true, cal.date(bySettingHour: 18, minute: 10 + d, second: 0, of: now.addingTimeInterval(Double(-d) * 86400))!)); events.append(("light.b", "Bank", true, cal.date(bySettingHour: (d * 5) % 24, minute: 0, second: 0, of: now.addingTimeInterval(Double(-d) * 86400))!)) }
    let habits = Habit.find(events, days: 14); check(habits.count == 1 && habits[0].entity == "light.a" && habits[0].time == "18:15", "gewoontes: \(habits.map(\.time))")
    var pet = Pet(); pet.name = "Mies"; pet.weights = [.init(date: now.addingTimeInterval(-60 * 86400), kilo: 5), .init(date: now, kilo: 4.2)]
    check(pet.weightAlarm()?.contains("16% lichter") == true && Pet.Care(name: "x", last: now, months: 1).daysLeft(now) == 31, "kattenpaspoort")
    var f = Tycoon.Facts(); f.kwhWeek = 28; f.kwhBefore = 35; f.running = 24; f.containers = 24; f.backupDays = 1; f.choresOnTime = 21; f.saved = 120; let t = Tycoon(f)
    check(t.buildings.count == 4 && t.medals.filter(\.isWon).map(\.id) == ["zuinig", "uptime", "bak", "sterk"] && t.level >= 3 && t.income > 200, "tycoon niveau \(t.level)")
    let wake = WakePlan.moments([cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 8))!, cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 13))!, now.addingTimeInterval(-86400)], before: 90, now: now)
    check(wake.count == 1 && cal.component(.hour, from: wake[0]) == 6 && cal.component(.minute, from: wake[0]) == 30, "wekker uit rooster")
    let prof = InstallProfile.parse(Data("rommel<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>Name</key><string>P</string><key>Entitlements</key><dict><key>application-identifier</key><string>ABC.nl.x.*</string></dict></dict></plist>meer".utf8))
    check(prof?.isWild == true && prof?.push == false && prof?.app == "nl.x.*", "installatieprofiel")
    // 5.4
    let hour = { (wind: Double, gusts: Double, rain: Double, temp: Double) in Drone.Hour(date: now, wind: wind, high: wind + 2, gusts: gusts, temp: temp, rain: rain, chance: 10, code: 1, from: 230, sight: 20000, isDay: true, kp: 2) }
    check(hour(3, 5, 0, 15).verdict == .good && hour(3, 5, 0, 15).score >= 8 && hour(5, 9, 0, 15).verdict == .careful && hour(6, 12, 0, 15).verdict == .no && hour(6, 12, 0, 15).score <= 3 && hour(2, 3, 0.4, 15).verdict == .no && hour(2, 3, 0, 2).verdict == .careful, "drone: oordeel")
    check(Drone.compass(230) == "zuidwest" && Drone.compass(359) == "noord" && Drone.force(9) == 5 && Drone.speed(10) == "36 km/u", "drone: wind in woorden")
    let zoneFile = Data(#"{"title":"UASZoneVersion 2025-12-17 09:38","features":[{"identifier":"a","name":"Veld","message":"OPEN A1/2 toegestaan tot max 30m hoogte boven de grond; A3 niet toegestaan / x","geometry":[{"lowerLimit":0,"uomDimensions":"M","horizontalProjection":{"type":"Polygon","coordinates":[[[5,52],[6,52],[6,53],[5,53],[5,52]]]}}]},{"identifier":"b","name":"Haven","message":"Vluchten verboden","geometry":[{"lowerLimit":0,"uomDimensions":"M","horizontalProjection":{"type":"Circle","center":[4,51],"radius":3000}}]},{"identifier":"c","name":"Hoog","message":"x","geometry":[{"lowerLimit":900,"uomDimensions":"M","horizontalProjection":{"type":"Circle","center":[5.5,52.5],"radius":3000}}]}]}"#.utf8)
    let zs = Drone.zones(zoneFile); check(zs.version == "2025-12-17" && zs.list.count == 2 && Drone.place(zs.list.filter { $0.contains(lat: 52.5, lon: 5.5) }) == .low(30) && Drone.place(zs.list.filter { $0.contains(lat: 51.01, lon: 4.01) }) == .forbidden && Drone.place(zs.list.filter { $0.contains(lat: 51.05, lon: 4) }) == .free, "drone: zones")
    if let real = FileManager.default.contents(atPath: "/src/zones.json") { let z = Drone.zones(real); check(z.list.count > 600 && Drone.place(z.list.filter { $0.contains(lat: 52.308, lon: 4.764) }) == .forbidden && Drone.place(z.list.filter { $0.contains(lat: 53.0, lon: 6.0) }) != .forbidden, "drone: echte zones (\(z.list.count))") }
    check(DroneLand.find("NL")!.link(in: "<a href=\"https://www.nieuwsienw.nl/api/documents/downloadfile?sectionid=1&amp;fileid=2&amp;forcedownload=true\">")?.query == "sectionid=1&fileid=2&forcedownload=true", "drone: adres van het bestand")
    // Dronezones van Europa: uit elk soort bestand een stukje, zoals het land het zelf opstuurt.
    do {
        func z(_ c: String, _ t: String) -> [Drone.Zone] { DroneLand.find(c)!.zones(Data(t.utf8), now: now) }
        let ring = "[[[10,50],[10.1,50],[10.1,50.1],[10,50.1],[10,50]]]"
        let no = z("NO", #"[{"identifier":"a","name":"Sandane","restriction":"REQ_AUTHORISATION","message":"5 km","geometry":[{"uomDimensions":"M","lowerLimit":0,"lowerVerticalReference":"AGL","horizontalProjection":{"type":"Polygon","coordinates":\#(ring)}}]},{"name":"Hoog","restriction":"PROHIBITED","geometry":[{"uomDimensions":"FT","lowerLimit":500,"lowerVerticalReference":"AGL","horizontalProjection":{"type":"Polygon","coordinates":\#(ring)}}]}]"#)
        check(no.count == 1 && no[0].rule == .permission && no[0].contains(lat: 50.05, lon: 10.05) && !no[0].contains(lat: 50.2, lon: 10.05) && Drone.place(no) == .permission, "drone: Noorwegen")
        let at = z("AT", #"{"features":[{"type":"Feature","geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"name":"I-MFG","restriction":"NO_RESTRICTION","extendedProperties":{"localizedMessages":[{"language":"de-AT","message":"Modellfluggebiet"},{"language":"en-GB","message":"Model flying area"}]},"geometry":{"uomDimensions":"M","lowerLimit":0,"horizontalProjection":{"type":"Polygon","coordinates":\#(ring)}}}}]}"#)
        check(at.count == 1 && at[0].message == "Model flying area" && Drone.place(at) == .careful, "drone: Oostenrijk")
        let se = z("SE", #"{"features":[{"geometry":{"type":"Point","coordinates":[20,63],"extent":{"subType":"Circle","radius":500},"layer":{"upper":150,"lower":0,"lowerReference":"AGL","uom":"m"}},"properties":{"name":[{"text":"Kraftverk","lang":"sv-SE"},{"text":"Power plant","lang":"en-GB"}],"type":"PROHIBITED","message":[{"text":"Access prohibited","lang":"en-GB"}]}}]}"#)
        check(se.count == 1 && se[0].name == "Power plant" && Drone.place(se) == .forbidden && se[0].contains(lat: 63.004, lon: 20) && !se[0].contains(lat: 63.006, lon: 20), "drone: Zweden")
        let dk = z("DK", #"{"features":[{"geometry":{"type":"Point","coordinates":[10,56,0]},"properties":{"typeId":"Politi","title":"Station","Farve":"4","Bufferzone":"150 m"}},{"geometry":{"type":"Point","coordinates":[10,56]},"properties":{"typeId":"Privat","title":"Veld","Farve":"5","Bufferzone":"3 km"}},{"geometry":{"type":"Point","coordinates":[10,56]},"properties":{"title":"Niets","Farve":"5","Bufferzone":null}}]}"#)
        check(dk.count == 2 && dk[0].shapes == [.circle(lat: 56, lon: 10, radius: 150)] && dk[1].shapes == [.circle(lat: 56, lon: 10, radius: 3000)] && dk[1].rule == .careful && DroneLand.radius("1000") == 1000 && DroneLand.radius("3") == 3000, "drone: Denemarken")
        let fr = z("FR", #"{"features":[{"geometry":{"type":"MultiPolygon","coordinates":[\#(ring)]},"properties":{"limite":"Hauteur maximale de vol de 50 m *","remarque":"x"}},{"geometry":{"type":"MultiPolygon","coordinates":[\#(ring)]},"properties":{"limite":"Vol interdit *"}}]}"#)
        check(fr.count == 2 && Drone.place([fr[0]]) == .low(50) && Drone.place(fr) == .forbidden, "drone: Frankrijk")
        let de = z("DE", #"{"features":[{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"type_code":"BAHNANLAGE","name":"Strecke","lower_limit_m_agl":0}},{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"type_code":"FLUGHAFEN","generated_name_DE":"KOELN/BONN","lower_limit_m_agl":0,"legal_ref":"LuftVO"}}]}"#)
        check(de.count == 2 && Drone.place([de[0]]) == .careful && Drone.place(de) == .permission && de[1].name == "KOELN/BONN", "drone: Duitsland")
        let be = z("BE", #"{"features":[{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"name":"{\"en\":\"EBAW VLL1A\"}","restriction":"REQ_AUTHORISATION","type_code":"CIV_CTR","lower_limit_altitude_meter_agl":0}},{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"name":"TMA","restriction":"REQ_AUTHORISATION","type_code":"CIV_TMA","lower_limit_altitude_meter_agl":762}},{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"name":"T","restriction":null,"type_code":"TIME_ZONE"}},{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"name":"F1","restriction":"PROHIBITED","type_code":"NOTAM","description":"{\"en\":\"Ask\",\"nl\":\"Vraag het\"}","lower_limit_altitude_meter_agl":null}}]}"#)
        check(be.count == 2 && be[0].name == "EBAW VLL1A" && be[1].rule == .careful && be[1].message.hasSuffix("geldt. Vraag het"), "drone: België")
        let es = z("ES", #"{"features":[{"geometry":{"type":"Polygon","coordinates":\#(ring)},"properties":{"identifier":"INF1","name":null,"type":"CONDITIONAL","message":"Zona <b>UAS</b><p>de&nbsp;tren","lower":0,"uom":"M","lowerReference":"AGL"}}]}"#)
        check(es.count == 1 && es[0].message == "Zona UAS de tren" && es[0].name == "Zone INF1" && es[0].rule == .careful, "drone: Spanje")
        let iS = z("IS", #"{"features":[{"geometry":{"type":"MultiPolygon","coordinates":[[[[358023.3,407947.9],[358024.1,407949.4],[358040.1,407974.2],[358023.3,407947.9]]]]},"properties":{"name":"L","restriction":"REQ_AUTHORISATION","message":"No drone flights","geometry":"{\"lowerLimit\":0,\"uomDimensions\":\"M\",\"horizontalProjection\":{\"type\":\"Polygon\",\"coordinates\":\#(ring)}}"}}]}"#)
        check(iS.count == 1 && iS[0].contains(lat: 50.05, lon: 10.05), "drone: IJsland")
        // Een gat telt niet mee, een bergtop wel, en een verlopen zone is weg.
        let ch = z("CH", #"{"features":[{"name":"Gat","restriction":"PROHIBITED","geometry":[{"uomDimensions":"M","lowerLimit":900,"lowerVerticalReference":"AMSL","horizontalProjection":{"type":"Polygon","coordinates":[[[10,50],[11,50],[11,51],[10,51],[10,50]],[[10.4,50.4],[10.6,50.4],[10.6,50.6],[10.4,50.6],[10.4,50.4]]]}}]},{"name":"Oud","restriction":"PROHIBITED","applicability":[{"endDateTime":"2020-01-01T00:00:00Z"}],"geometry":[{"lowerLimit":0,"horizontalProjection":{"type":"Polygon","coordinates":\#(ring)}}]}]}"#)
        check(ch.count == 1 && ch[0].contains(lat: 50.2, lon: 10.2) && !ch[0].contains(lat: 50.5, lon: 10.5) && ch[0].reaches(ground: 850) && !ch[0].reaches(ground: 300) && ch[0].reaches(ground: nil), "drone: Zwitserland")
        let box = DroneLand.Box(lat: 41.3874, lon: 2.1686), code = try? PropertyListDecoder().decode([Drone.Zone].self, from: PropertyListEncoder().encode(ch + se))
        check(box.text == "2.020,41.310,2.280,41.490" && code == ch + se && DroneLand.find("li")?.code == "CH" && DroneLand.find("US") == nil && Set(DroneLand.all.map(\.code)).count == DroneLand.all.count && DroneLand.all.allSatisfy { URL(string: $0.map) != nil && ($0.source == .area) == !$0.questions(box).isEmpty }, "drone: landen")
        check(DroneLand.find("NO")!.link(in: #"href="Downloads/NOR_ED269_compliant_geozones_2027-01-02.json""#)?.absoluteString == "https://dronesoner.no/Downloads/NOR_ED269_compliant_geozones_2027-01-02.json", "drone: adres Noorwegen")
        if ProcessInfo.processInfo.environment["SCRIPT_OUT"] != nil { for c in ["BE", "DE", "FR", "ES"] { for u in DroneLand.find(c)!.questions(box) { print("VRAAG", c, u.absoluteString) } } }
    }
    check(Drone.storms(Data(#"[{"time_tag":"2027-01-01T18:00:00","kp":5.33,"observed":"predicted"}]"#.utf8)).first?.1 == 5.33, "drone: magnetische storm")
    check(LinkFinder.first("Ik heb dit recept gevonden via https://www.ah.nl/allerhande/recept/R-R1/soep?x=1). Lekker!") == "https://www.ah.nl/allerhande/recept/R-R1/soep?x=1" && LinkFinder.first("geen link") == nil, "link uit tekst")
    check(LinkFinder.parcel("Je pakket 3SABCD1234567 is onderweg naar jou toe, groetjes van de bezorger") == "3SABCD1234567" && LinkFinder.parcel(" 3SABCD1234567 \n") == "3SABCD1234567", "pakketcode uit tekst")
    let pageText = #"<html><head><meta property="og:image" content="https://x.nl/a.jpg?w=1&amp;h=2"/><script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"WebPage"},{"@type":["Recipe"],"name":"Soep &amp; brood","recipeYield":["4 personen"],"totalTime":"PT1H30M","recipeIngredient":["2 uien","1 l bouillon"],"recipeInstructions":[{"@type":"HowToSection","itemListElement":[{"@type":"HowToStep","text":"Snijd de ui."}]},{"@type":"HowToStep","text":"Kook <b>zacht</b>."}]}]}</script></head>"#
    let rp = RecipePage.read(pageText, link: "https://x.nl"); check(rp?.draft.name == "Soep & brood" && rp?.draft.servings == "4" && rp?.draft.time == "1 uur 30 minuten" && rp?.draft.steps == ["Snijd de ui.", "Kook zacht."] && rp?.picture == "https://x.nl/a.jpg?w=1&h=2", "receptpagina: \(String(describing: rp?.draft))")
    let fotos = RecipePage.pictures("<html><head><meta content='//cdn.x.nl/og.jpg?a=1&amp;b=2' property='og:image'><link rel=\"image_src\" href=\"/img/klein.jpg\"><script type=\"application/ld+json\">{\"@graph\":[{\"@type\":[\"Recipe\"],\"name\":\"x\",\"image\":[{\"@type\":\"ImageObject\",\"contentUrl\":\"https://x.nl/groot.jpg\"},\"/img/twee foto.jpg\"]}]}</script></head><img src=\"/logo.png\"><img data-src='foto/drie.webp' src=\"data:image/gif;base64,xx\"><img srcset=\"/a-300.jpg 300w, /a-900.jpg 900w\"></html>", link: "https://www.x.nl/recepten/soep")
    check(fotos == ["https://x.nl/groot.jpg", "https://www.x.nl/img/twee%20foto.jpg", "https://cdn.x.nl/og.jpg?a=1&b=2", "https://www.x.nl/img/klein.jpg", "https://www.x.nl/recepten/foto/drie.webp", "https://www.x.nl/a-900.jpg"], "foto's van een pagina: \(fotos)")
    check(RecipeBook.chunks(0).isEmpty && RecipeBook.chunks(3) == [0..<3] && RecipeBook.chunks(20) == [0..<20] && RecipeBook.chunks(45) == [0..<20, 19..<39, 38..<45], "lang document in stukken")
    let boek = RecipeBook.parse("Hier: {\"recepten\":[{\"naam\":\"Soep\",\"van\":1,\"tot\":1},{\"naam\":\"Taart\",\"van\":\"2\",\"tot\":9},{\"naam\":\"\",\"van\":1},{\"naam\":\"Weg\",\"van\":7},{\"naam\":\"Brood\",\"van\":3}]}", count: 3)
    check(boek == [.init(name: "Soep", from: 1, to: 1), .init(name: "Taart", from: 2, to: 3), .init(name: "Brood", from: 3, to: 3)], "recepten in een document: \(boek)")
    check(RecipeBook.merge([boek, [.init(name: "taart!", from: 2, to: 2), .init(name: "Ijs", from: 3, to: 3)]]).map(\.name) == ["Soep", "Taart", "Brood", "Ijs"] && RecipeBook.question(boek[1], ["AAA", "BBB", "CCC"]).contains("BBB\nCCC") && !RecipeBook.question(boek[1], ["AAA", "BBB", "CCC"]).contains("AAA"), "recepten samenvoegen en knippen")
    check(!Mealie.isPicture("no image") && !Mealie.isPicture(nil) && !Mealie.isPicture("") && Mealie.isPicture("aB3x"), "recept zonder foto herkend")
    check(RecipePage.isDutch(RecipeDraft(name: "Soep", ingredients: ["2 uien en zout"], steps: ["Snijd de ui en bak met olie"])) && !RecipePage.isDutch(RecipeDraft(name: "Soup", ingredients: ["2 cups of flour and salt"], steps: ["Add the onion and cook until soft"])), "vreemde taal herkend")
    check(Portion.scale("200 g rijst", 2) == "400 g rijst" && Portion.scale("1 ui", 0.5) == "½ ui" && Portion.scale("1 1/2 el olie", 2) == "3 el olie" && Portion.scale("2-3 tenen", 2) == "4-6 tenen" && Portion.scale("zout", 2) == "zout" && Portion.scale("1½ dl melk", 2) == "3 dl melk" && Portion.scale("0,5 l water", 3) == "1½ l water" && Portion.scale("33% room", 2) == "33% room", "personen omrekenen")
    check(Mealie.Course.find([Mealie.Named(name: "Snel"), Mealie.Named(name: "Nagerecht")]) == .dessert && Mealie.Course.find(nil) == nil && Mealie.Course.find([]) == nil, "Recepten: soort gerecht")
    check(Place.clean("Kast") == "Keukenkast" && Place.clean("vriezer") == "Koelkast" && Place.clean("Berging") == "Woonkamerkastjes" && Place.clean("koelkast ") == "Koelkast" && Place.clean(nil) == "Keukenkast", "Voorraad: oude plekken gaan mee")
    Place.own = ["Vriezer"]; check(Place.clean("vriezer") == "Vriezer" && Place.all.count == 4 && Place.clean("Schuur") == "Schuur", "Voorraad: eigen plek"); Place.own = []
    check(ScanSeries.isReal("8712345678906") && !ScanSeries.isReal("8712345678905") && !ScanSeries.isReal("123") && !ScanSeries.isReal("871234567890x") && ScanSeries.isReal("96385074"), "Scannen: controlecijfer")
    var series = ScanSeries(); let t0 = Date(timeIntervalSince1970: 1000)
    check(series.appeared("a", at: t0) && !series.appeared("a", at: t0 + 5), "Scannen: in beeld houden telt één keer")
    series.left("a", at: t0 + 6); check(!series.appeared("a", at: t0 + 6.5) && series.appeared("b", at: t0 + 6.6), "Scannen: even wiebelen telt niet dubbel")
    series.left("a", at: t0 + 7); check(series.appeared("a", at: t0 + 9), "Scannen: zelfde pak later telt erbij")
    let wav = Beep.wav(Beep.hit); check(wav.count > 10000 && wav.prefix(4) == Data("RIFF".utf8) && wav.count == 44 + Int(wav[40]) + Int(wav[41]) << 8 + Int(wav[42]) << 16, "Scannen: geluid is een echte wav")
    let finds = StockFind.parse(#"Hier: {"zie":[{"naam":"halfvolle melk","aantal":2,"dagen":6},{"naam":"Halfvolle Melk"},{"naam":"pindakaas"}]}"#, place: "Koelkast"); check(finds.count == 2 && finds[0].count == 2 && finds[0].days == 6 && finds[1].days == nil, "voorraad van foto")
    check(StockFind.same("Melk", "halfvolle melk") && !StockFind.same("melk", "karnemelk"), "zelfde product")
    let bon = Receipt.parse(#"{"winkel":"Jumbo","datum":"2026-12-31","totaal":"12,50","regels":[{"naam":"brood","aantal":1,"prijs":2.5,"eten":true},{"naam":"vuilniszakken","prijs":3,"eten":false}]}"#, now: cal.date(from: DateComponents(year: 2027, month: 1, day: 2))!, calendar: cal)
    check(bon?.total == 12.5 && bon?.lines.map(\.isFood) == [true, false] && cal.component(.year, from: bon!.date) == 2026 && Receipt.months([bon!, bon!], calendar: cal).first?.total == 25, "kassabon")
    let shelf = AudioShelf.books(Data(#"{"results":[{"id":"b1","media":{"duration":36000,"metadata":{"title":"De kat","authorName":"Jan","seriesName":""}}}]}"#.utf8), AudioShelf.progress(Data(#"{"mediaProgress":[{"libraryItemId":"b1","progress":0.25,"isFinished":false}]}"#.utf8)))
    check(shelf.first?.progress == 0.25 && shelf.first?.length == "10 uur" && shelf.first?.series == nil && AudioShelf.clock(3725) == "1:02:05", "luisterboeken")
    let ses = try! JSONDecoder().decode(AudioShelf.Session.self, from: Data(#"{"id":"s","currentTime":700,"duration":1200,"displayTitle":"De kat","chapters":[{"start":0,"end":600,"title":"1"},{"start":600,"end":1200,"title":"2"}],"audioTracks":[{"startOffset":0,"duration":650,"contentUrl":"/a"},{"startOffset":650,"duration":550,"contentUrl":"/b"}]}"#.utf8))
    check(ses.track(at: 700) == 1 && ses.chapter(at: 600) == 1 && ses.track(at: 0) == 0, "luisterboek: hoofdstuk en bestand")
    check(YearReview.first(cal.date(from: DateComponents(year: 2027, month: 1, day: 5))!, calendar: cal) == 2026 && YearReview.first(cal.date(from: DateComponents(year: 2027, month: 3, day: 5))!, calendar: cal) == 2027, "jaaroverzicht in januari")
    check(Samen.Chore(id: "k", naam: "", icoon: "", soort: "dagen", op: "", dagen: [6, 2], elke: nil, uur: nil, punten: nil, nu: true, telaat: 0, laatst: nil).rhythm == "Elke dinsdag en zaterdag", "klusjes ritme")
}
do {
    let host = ProcessInfo.processInfo.environment["DEMO_HOST"] ?? "127.0.0.1", client = Samen(base: URL(string: "http://\(host):8377")!, key: "app")
    let s = try await client.state()
    check(s.klusjes.contains { $0.naam == "Planten water geven" } && s.voorraad.count == 4 && s.prijzen?.punten?["m"] != nil && s.aftellen.first?.titel == "Weekend weg" && s.reis.route.count > 5, "Samen: stand lezen")
    check(s.todo.count == 2 && s.katten?.first?.naam == "Mies" && s.katten?.first?.zorg?.first?.nog != nil && s.dierenarts?.telefoon != nil && s.deur?.telefoons?.first?.isApproved == false && s.adres?.hasPrefix("https") == true && s.picnicbesteld?.items.count == 3 && s.aanzet != nil && s.extra == false, "Samen: lijstje, katten, deur en Picnic")
    try await client.extraPassword("poes slaapt op de wol"); let locked = try await client.state(); try await client.extraPassword(nil); let free = try await client.state(); check(locked.extra == true && free.extra == false, "Samen: extra wachtwoord")
    if let cat = s.katten?.first { try await client.putCatFile(cat.id, photo: false, Data("%PDF-1.4 x".utf8), name: "Polis.pdf"); let back = try await client.catFile(cat.id, photo: false); check(back.count == 10, "Samen: polis bewaren") }
    let shelfClient = AudioShelf(base: URL(string: "http://\(host):13378")!, key: "geheim"); let heard = try await shelfClient.books(); let play = try await shelfClient.play("b1"); let ready = await AudioShelf.isReady(shelfClient.base)
    check(heard.count == 3 && heard.first { $0.id == "b1" }?.progress == 0.42 && play.chapter(at: play.currentTime ?? 0) == 1 && ready == true, "luisterboeken van de server"); try await shelfClient.sync(play.id, at: 1040, listened: 10, of: 2460)
    let after = try await client.act("klaar", ["klus": .string("kattenbak")]); check(after.gedaan.first?.klus == "kattenbak", "Samen: klusje afvinken")
    let spots = try await client.diary(from: Date(timeIntervalSinceNow: -40 * 86400), to: Date()); check(spots.count == 3, "Samen: reisdagboek")
    let page = try await client.page("spelen", game: "yahtzee"); check(page.path == "/open" && page.query?.hasPrefix("k=m.") == true && page.query?.hasSuffix("&plek=spelen&spel=yahtzee") == true, "Samen: webapp openen")
    do { _ = try await Samen(base: client.base, key: "fout").state(); check(false, "Samen: foute sleutel") } catch { check(true, "Samen: foute sleutel") }
} catch { check(false, "Samen: \(error)") }
print(failed == 0 ? "Alles goed" : "\(failed) fouten")
exit(failed == 0 ? 0 : 1)
