import Foundation

// MARK: Catalogus van Unraid-apps

/// Eén instelling van een container: een poort, map of waarde.
struct ShopField: Codable, Equatable, Identifiable, Sendable {
    var name, target, standard, mode, info, type, display, required, mask, value: String
    var id: String { "\(type)|\(target)|\(name)" }
    var isPort: Bool { type == "Port" }
    var isPath: Bool { type == "Path" }
    var isRequired: Bool { required == "true" }
    var isSecret: Bool { mask == "true" }
    /// Zoals Unraid zelf: "always" is belangrijk, "advanced" is voor gevorderden.
    var isAdvanced: Bool { display.hasPrefix("advanced") && !(isRequired && value.isEmpty) }
    var isHidden: Bool { display.hasSuffix("-hide") || display == "hide" }
    var title: String { name.isEmpty ? target : name }

    enum Keys: String, CodingKey { case attributes = "@attributes", value }
    struct Attributes: Decodable { let Name, Target, Default, Mode, Description, `Type`, Display, Required, Mask: LooseText? }

    init(name: String, target: String, standard: String = "", mode: String = "", info: String = "", type: String, display: String = "always", required: String = "false", mask: String = "false", value: String) {
        self.name = name; self.target = target; self.standard = standard; self.mode = mode; self.info = info; self.type = type
        self.display = display; self.required = required; self.mask = mask; self.value = value
    }
    /// Leest de vorm uit de catalogus.
    init?(raw: Raw) {
        guard let a = raw.attributes, let type = a.Type?.text, !type.isEmpty else { return nil }
        let standard = a.Default?.text ?? "", value = raw.value?.text ?? ""
        // Een keuzelijst staat als "a|b|c" in de standaardwaarde; de eerste is dan de keuze.
        let first = value.isEmpty ? (standard.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? "") : value
        self.init(name: a.Name?.text ?? "", target: a.Target?.text ?? "", standard: standard, mode: a.Mode?.text ?? "", info: a.Description?.text ?? "", type: type,
                  display: a.Display?.text ?? "always", required: a.Required?.text ?? "false", mask: a.Mask?.text ?? "false", value: first)
    }
    struct Raw: Decodable {
        let attributes: Attributes?
        let value: LooseText?
        enum CodingKeys: String, CodingKey { case attributes = "@attributes", value }
    }
    var choices: [String] { type == "Variable" && standard.contains("|") ? standard.split(separator: "|").map(String.init) : [] }
}

/// Tekst die in de catalogus soms een getal, lijst of leeg object is.
struct LooseText: Decodable, Sendable {
    let text: String
    init(from decoder: Decoder) throws {
        guard let c = try? decoder.singleValueContainer() else { text = ""; return }
        if let s = try? c.decode(String.self) { text = s } else if let i = try? c.decode(Int.self) { text = String(i) }
        else if let d = try? c.decode(Double.self) { text = String(d) } else if let b = try? c.decode(Bool.self) { text = b ? "true" : "false" }
        else if let list = try? c.decode([LooseText].self) { text = list.first?.text ?? "" } else { text = "" }
    }
}

struct ShopApp: Codable, Equatable, Identifiable, Sendable {
    let name, repository, overview, icon, author: String
    let categories: [String]
    let downloads: Int
    let isPlugin, isOfficial, isBeta: Bool
    let network, webUI, extra, post, shell, privileged, registry, support, project, templateURL, requires: String
    let fields: [ShopField]

    var id: String { (isPlugin ? "p|" : "d|") + repository + "|" + name }
    /// Bestandsnaam van een plugin, bijvoorbeeld "unassigned.devices.plg".
    var pluginFile: String { repository.split(separator: "/").last.map(String.init) ?? repository }
    var image: String { Self.plainImage(repository) }
    static func plainImage(_ text: String) -> String {
        var t = text.lowercased()
        for prefix in ["docker.io/", "index.docker.io/", "library/"] where t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
        if let at = t.firstIndex(of: "@") { t = String(t[..<at]) }
        if let colon = t.lastIndex(of: ":"), !t[colon...].contains("/") { t = String(t[..<colon]) }
        return t
    }
    /// De korte uitleg, zonder opmaakcodes.
    var summary: String {
        overview.replacingOccurrences(of: "\\[/?[a-zA-Z][^\\]]*\\]|<[^>]+>|&#x?[0-9a-fA-F]+;", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[ \\t\\r]+", with: " ", options: .regularExpression).replacingOccurrences(of: "\n ", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ShopCategory: String, CaseIterable, Identifiable, Sendable {
    case all = "Alles", media = "Media", downloads = "Downloads", home = "Huis", backup = "Back-up en cloud", network = "Netwerk", security = "Beveiliging", productivity = "Productiviteit", ai = "AI", games = "Games", tools = "Hulpmiddelen", plugins = "Plugins"
    var id: String { rawValue }
    func contains(_ app: ShopApp) -> Bool {
        func has(_ prefixes: String...) -> Bool { app.categories.contains { c in prefixes.contains { c.hasPrefix($0) } } }
        switch self {
        case .all: return true
        case .media: return has("MediaApp", "MediaServer")
        case .downloads: return has("Downloaders")
        case .home: return has("HomeAutomation", "Home")
        case .backup: return has("Backup", "Cloud")
        case .network: return has("Network")
        case .security: return has("Security")
        case .productivity: return has("Productivity")
        case .ai: return has("AI")
        case .games: return has("GameServers")
        case .tools: return has("Tools", "Drivers", "Utilities") && !app.isPlugin
        case .plugins: return app.isPlugin
        }
    }
}

enum ShopFeed {
    static let url = URL(string: "https://ca.unraid.net/assets/feed/applicationFeed.json")!

    private struct Feed: Decodable { let applist: [Row] }
    private struct Row: Decodable {
        let app: ShopApp?
        enum K: String, CodingKey { case Name, Repository, Overview, Icon, Repo, Author, CategoryList, downloads, Plugin, PluginURL, Official, Beta, Blacklist, Deprecated, Network, WebUI, ExtraParams, PostArgs, Shell, Privileged, Registry, Support, Project, TemplateURL, Requires, Config }
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: K.self) else { app = nil; return }
            func text(_ k: K) -> String { (try? c.decodeIfPresent(LooseText.self, forKey: k))??.text ?? "" }
            func flag(_ k: K) -> Bool { text(k) == "true" }
            let isPlugin = flag(.Plugin), address = isPlugin ? text(.PluginURL) : text(.Repository)
            guard !text(.Name).isEmpty, !address.isEmpty, !flag(.Blacklist), !flag(.Deprecated) else { app = nil; return }
            // De catalogus bevat instellingen soms als lijst en soms als los object.
            var raw = (try? c.decodeIfPresent([ShopField.Raw].self, forKey: .Config)) ?? nil
            if raw == nil, let one = try? c.decodeIfPresent(ShopField.Raw.self, forKey: .Config) { raw = [one] }
            app = ShopApp(name: text(.Name), repository: address, overview: text(.Overview), icon: text(.Icon), author: text(.Repo).isEmpty ? text(.Author) : text(.Repo).replacingOccurrences(of: "'s Repository", with: ""),
                          categories: ((try? c.decodeIfPresent([LooseText].self, forKey: .CategoryList)) ?? nil)?.map(\.text) ?? [], downloads: Int(text(.downloads)) ?? 0,
                          isPlugin: isPlugin, isOfficial: flag(.Official), isBeta: flag(.Beta), network: text(.Network).isEmpty ? "bridge" : text(.Network), webUI: text(.WebUI), extra: text(.ExtraParams), post: text(.PostArgs),
                          shell: text(.Shell).isEmpty ? "sh" : text(.Shell), privileged: text(.Privileged), registry: text(.Registry), support: text(.Support), project: text(.Project), templateURL: text(.TemplateURL),
                          requires: text(.Requires), fields: (raw ?? []).compactMap(ShopField.init(raw:)))
        }
    }

    static func parse(_ data: Data) throws -> [ShopApp] {
        let feed = try JSONDecoder().decode(Feed.self, from: data)
        var seen = Set<String>()
        let apps = feed.applist.compactMap(\.app).filter { seen.insert($0.id).inserted }
        // Hulpcontainers gebruiken vaak een bekende image zoals nginx. Alleen de app die zelf zo heet, telt mee met al die downloads.
        var best: [String: ShopApp] = [:]
        func fit(_ a: ShopApp) -> Int {
            let name = a.name.lowercased().filter { $0.isLetter || $0.isNumber }, image = (a.image.split(separator: "/").last.map(String.init) ?? "").filter { $0.isLetter || $0.isNumber }
            return (name == image ? 0 : name.contains(image) || image.contains(name) ? 100 : 1000) + name.count
        }
        for a in apps where !a.isPlugin { if let old = best[a.image], fit(old) <= fit(a) { continue }; best[a.image] = a }
        func weight(_ a: ShopApp) -> Int { a.isPlugin || best[a.image]?.id == a.id ? a.downloads : a.downloads / 10000 }
        return apps.map { ($0, weight($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }
    /// Beste treffers eerst: eerst op naam, dan op uitleg; daarbinnen de populairste.
    static func search(_ apps: [ShopApp], _ text: String, _ category: ShopCategory = .all) -> [ShopApp] {
        let list = apps.filter(category.contains)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return list }
        let wanted = Match.fold(text).trimmingCharacters(in: .whitespaces), tight = wanted.filter { $0.isLetter || $0.isNumber }
        func rank(_ app: ShopApp) -> Int? {
            let name = Match.fold(app.name).filter { $0.isLetter || $0.isNumber }
            if name == tight { return 0 }
            if !tight.isEmpty, name.hasPrefix(tight) { return 1 }
            if !tight.isEmpty, name.contains(tight) { return 2 }
            return Match.hit(text, [app.name, app.author, app.overview, app.repository]) ? 3 : nil
        }
        return list.enumerated().compactMap { i, app in rank(app).map { ($0, i, app) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }
}

// MARK: Installeren

/// Wat de app nakijkt voordat er iets wordt geïnstalleerd.
struct InstallPlan: Sendable {
    var app: ShopApp
    var name: String
    var fields: [ShopField]

    init(_ app: ShopApp, containers: [Container]) {
        self.app = app
        fields = app.fields.map { f in
            var f = f
            if f.isPort || f.isPath, f.value.isEmpty { f.value = f.standard }
            return f
        }
        let taken = Set(containers.map { $0.name.lowercased() })
        var name = app.name.replacingOccurrences(of: "[^A-Za-z0-9_.-]", with: "", options: .regularExpression)
        if name.isEmpty { name = "app" }
        self.name = name
        var n = 2
        while taken.contains(self.name.lowercased()) { self.name = "\(name)-\(n)"; n += 1 }
    }

    static func usedPorts(_ containers: [Container]) -> [Int: String] {
        var used: [Int: String] = [80: "Unraid", 443: "Unraid", 445: "bestandsdeling van Unraid", 22: "SSH van Unraid"]
        for c in containers { for p in c.ports { if let port = p.publicPort { used[port] = c.name } } }
        return used
    }
    /// Poorten die al in gebruik zijn, met de naam van de app die ze gebruikt.
    func conflicts(_ containers: [Container]) -> [(field: ShopField, by: String)] {
        let used = Self.usedPorts(containers)
        var own = Set<String>()
        return fields.filter(\.isPort).compactMap { f in
            guard let port = Int(f.value) else { return nil }
            // Dezelfde poort mag wel tegelijk voor tcp en udp.
            if !own.insert("\(port)/\(f.mode)").inserted { return (f, "een andere poort hieronder") }
            guard app.network != "host", let by = used[port] else { return nil }
            return (f, by)
        }
    }
    /// Kiest voor elke bezette poort de eerstvolgende vrije.
    mutating func freePorts(_ containers: [Container]) {
        var used = Set(Self.usedPorts(containers).keys)
        for i in fields.indices where fields[i].isPort {
            guard var port = Int(fields[i].value) else { continue }
            while used.contains(port) && port < 65000 { port += 1 }
            fields[i].value = String(port)
            used.insert(port)
        }
    }
    /// Verplichte velden die nog leeg zijn.
    var missing: [ShopField] { fields.filter { $0.isRequired && $0.value.trimmingCharacters(in: .whitespaces).isEmpty } }
    var hasValidName: Bool { name.range(of: "^[A-Za-z0-9][A-Za-z0-9_.-]*$", options: .regularExpression) != nil }

    /// De velden van het formulier "container toevoegen" van Unraid.
    var form: [(String, String)] {
        var all: [(String, String)] = [
            ("contName", name), ("contRepository", app.repository), ("contRegistry", app.registry), ("contNetwork", app.network), ("contMyIP", ""), ("contMyMAC", ""),
            ("contShell", app.shell), ("contSupport", app.support), ("contProject", app.project), ("contReadMe", ""), ("contOverview", app.overview), ("contCategory", app.categories.joined(separator: " ")),
            ("contWebUI", app.webUI), ("contTemplateURL", app.templateURL), ("contIcon", app.icon), ("contExtraParams", app.extra), ("contPostArgs", app.post), ("contCPUset", ""), ("contMemory", ""),
            ("contDonateText", ""), ("contDonateLink", ""), ("contRequires", app.requires), ("TSstatedir", ""),
        ]
        if app.privileged == "true" { all.append(("contPrivileged", "on")) }
        for f in fields {
            all += [("confName[]", f.name), ("confTarget[]", f.target), ("confDefault[]", f.standard), ("confMode[]", f.mode), ("confDescription[]", f.info), ("confType[]", f.type),
                    ("confDisplay[]", f.display), ("confRequired[]", f.required), ("confMask[]", f.mask), ("confValue[]", f.value)]
        }
        return all
    }
    /// Vult het formulier van Unraid in en verstuurt het, vanaf de pagina waar je al bent ingelogd.
    var script: String {
        let pairs = form.map { "[\(GUIScript.literal($0.0)),\(GUIScript.literal($0.1))]" }.joined(separator: ",")
        return """
        (function(){
          var f = document.createElement('form'); f.method = 'POST'; f.action = '/Docker/AddContainer'; f.style.display = 'none';
          function add(k, v){ var t = document.createElement('textarea'); t.name = k; t.value = v; f.appendChild(t); }
          [\(pairs)].forEach(function(p){ add(p[0], p[1]); });
          add('csrf_token', typeof csrf_token === 'undefined' ? '' : csrf_token);
          document.body.appendChild(f); f.submit();
        })(); true
        """
    }
}

enum ShopScript {
    /// Voert een plugin-opdracht uit en zet de uitkomst klaar in `window.homehubResult`.
    static func plugin(_ action: String, _ target: String) -> String {
        run("/webGui/include/StartCommand.php", ["cmd": "plugin \(action) \(target)", "start": "2"])
    }
    /// Verwijdert de map met instellingen van een app, met de bestandsbeheerder van Unraid zelf.
    static func deleteFolder(_ path: String) -> String? {
        guard isAppFolder(path) else { return nil }
        // Unraid leest deze waarde als adres, dus die moet gecodeerd zijn.
        return run("/webGui/include/Control.php", ["mode": "file", "action": "1", "title": "Delete%20folder", "source": path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""])
    }
    /// Alleen een map direct onder appdata, nooit appdata zelf of iets daarbuiten.
    static func isAppFolder(_ path: String) -> Bool { path.range(of: "^/mnt/[a-zA-Z0-9_-]+/appdata/[a-zA-Z0-9_][a-zA-Z0-9_. -]*$", options: .regularExpression) != nil && !path.contains("..") }

    private static func run(_ path: String, _ values: [String: String]) -> String {
        let body = values.sorted { $0.key < $1.key }.map { "b.append(\(GUIScript.literal($0.key)), \(GUIScript.literal($0.value)));" }.joined()
        return """
        (function(){
          window.homehubResult = null;
          var b = new URLSearchParams(); \(body)
          b.append('csrf_token', typeof csrf_token === 'undefined' ? '' : csrf_token);
          fetch(\(GUIScript.literal(path)), {method: 'POST', body: b, credentials: 'same-origin'}).then(function(r){ return r.text().then(function(t){ window.homehubResult = (r.ok ? 'ok\\n' : 'fout\\n') + t; }); })
            .catch(function(e){ window.homehubResult = 'fout\\n' + e; });
        })(); true
        """
    }
    static let result = "window.homehubResult"
}

extension Container {
    /// De map met instellingen die alleen deze container gebruikt.
    static func ownFolders(_ mounts: [JSONValue]?, others: [[JSONValue]?]) -> [String] {
        func sources(_ list: [JSONValue]?) -> [String] { (list ?? []).compactMap { $0["Source"]?.text }.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 } }
        let used = others.flatMap(sources)
        var found: [String] = []
        for source in sources(mounts) {
            let parts = source.split(separator: "/")
            guard parts.count >= 4, parts[0] == "mnt", parts[2] == "appdata" else { continue }
            let folder = "/" + parts.prefix(4).joined(separator: "/")
            // Een andere app die in dezelfde map kijkt, houdt hem in gebruik.
            let name = "/appdata/\(parts[3])"
            if used.contains(where: { $0.hasSuffix(name) || $0.contains(name + "/") }) || found.contains(folder) || !ShopScript.isAppFolder(folder) { continue }
            found.append(folder)
        }
        return found
    }
}

extension ShopApp {
    static let example = ShopApp(name: "Uptime Kuma", repository: "louislam/uptime-kuma:1", overview: "Houdt in de gaten of je websites en diensten bereikbaar zijn.", icon: "", author: "voorbeeld", categories: ["Tools-Utilities"], downloads: 1200000, isPlugin: false, isOfficial: false, isBeta: false,
                                 network: "bridge", webUI: "http://[IP]:[PORT:8989]/", extra: "", post: "", shell: "sh", privileged: "false", registry: "", support: "", project: "", templateURL: "", requires: "",
                                 fields: [ShopField(name: "Webpagina", target: "8989", standard: "8989", mode: "tcp", info: "Poort van de webpagina", type: "Port", required: "true", value: "8989"),
                                          ShopField(name: "Gegevens", target: "/app/data", standard: "/mnt/user/appdata/uptimekuma", mode: "rw", info: "Hier bewaart de app zijn instellingen", type: "Path", required: "true", value: "/mnt/user/appdata/uptimekuma"),
                                          ShopField(name: "PUID", target: "PUID", standard: "99", type: "Variable", display: "advanced", value: "99")])
}
