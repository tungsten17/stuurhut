import Foundation

enum Format {
    static func bytes(_ value: Double) -> String {
        let units = ["B", "kB", "MB", "GB", "TB", "PB"]
        var v = max(value, 0), i = 0
        while v >= 1000, i < units.count - 1 { v /= 1000; i += 1 }
        let digits = i == 0 || v >= 100 ? 0 : 1
        return String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: ",") + " " + units[i]
    }
    static func kilobytes(_ value: Double) -> String { bytes(value * 1024) }
    static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

    static func date(_ iso: String) -> Date? {
        // Sommige apps sturen zes of zeven cijfers achter de komma; dat leest iOS niet.
        let iso = iso.replacingOccurrences(of: "(\\.\\d{3})\\d+", with: "$1", options: .regularExpression)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
    static func uptime(since iso: String?, now: Date = Date()) -> String? {
        guard let iso, let start = date(iso) else { return nil }
        let minutes = Int(now.timeIntervalSince(start) / 60)
        guard minutes >= 0 else { return nil }
        let d = minutes / 1440, h = minutes % 1440 / 60, m = minutes % 60
        if d > 0 { return d == 1 ? "1 dag, \(h) uur" : "\(d) dagen, \(h) uur" }
        return h > 0 ? "\(h) uur, \(m) min" : "\(m) min"
    }
    /// Verwijdert kleurcodes en andere stuurtekens uit logregels.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r", with: "")
    }
}

struct ServerConfig: Codable, Equatable, Sendable {
    var name: String
    var addresses: [String]

    var urls: [URL] { addresses.compactMap(Self.normalize) }

    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") { text = "http://" + text }
        guard var parts = URLComponents(string: text), let host = parts.host, !host.isEmpty else { return nil }
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    /// Waar zit dit adres? Voor de aanduiding in beeld en de waarschuwing bij onversleuteld verkeer.
    enum Kind { case lan, tailscale, internet }
    static func kind(of url: URL) -> Kind {
        let host = (url.host ?? "").lowercased()
        if host.hasSuffix(".ts.net") { return .tailscale }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan") || !host.contains(".") { return .lan }
        let p = host.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4 else { return .internet }
        if p[0] == 100, (64...127).contains(p[1]) { return .tailscale }
        if p[0] == 10 || p[0] == 127 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && (16...31).contains(p[1])) { return .lan }
        return .internet
    }
}

/// Bepaalt welk adres hoort bij de webpagina van een container.
enum WebLink {
    static let webUILabel = "net.unraid.docker.webui"
    private static let notWeb: Set<Int> = [22, 53, 1883, 3306, 5432, 6379, 27017]

    static func url(for container: Container, all: [Container], apiURL: String?, custom: String?, server: URL) -> URL? {
        guard let host = server.host else { return nil }
        if let custom = custom?.trimmingCharacters(in: .whitespaces), !custom.isEmpty {
            if let port = Int(custom) { return URL(string: "http://\(host):\(port)") }
            return URL(string: custom.contains("://") ? custom : "http://" + custom)
        }
        let mode = container.hostConfig?.networkMode ?? "bridge"
        let ownAddress = ["br", "eth", "bond", "macvlan", "ipvlan"].contains { mode.hasPrefix($0) } && mode != "bridge"
        if ownAddress, let apiURL, let url = URL(string: apiURL) { return url }

        // Deelt deze container het netwerk van een andere (zoals een VPN)? Dan staan de poorten daar.
        var ports = container.ports
        if mode.hasPrefix("container:") {
            let id = String(mode.dropFirst("container:".count))
            ports = all.first { $0.dockerID == id || $0.name == id }?.ports ?? []
        }
        if let template = container.labels?[webUILabel]?.text, !template.isEmpty,
           let url = resolve(template, host: host, ports: ports) { return url }
        if let apiURL, var parts = URLComponents(string: apiURL), let old = parts.host {
            if URL(string: "http://\(old)").map({ ServerConfig.kind(of: $0) != .internet }) ?? false { parts.host = host }
            return parts.url
        }
        // Poorten van een VPN-container horen meestal bij de apps erachter, niet bij de VPN zelf.
        let isShared = all.contains { ["container:\(container.dockerID)", "container:\(container.name)"].contains($0.hostConfig?.networkMode ?? "") }
        if isShared { return nil }
        let port = ports.filter { $0.type == "TCP" }.compactMap(\.publicPort).filter { !notWeb.contains($0) }.min()
        return port.flatMap { URL(string: "http://\(host):\($0)") }
    }

    static func resolve(_ template: String, host: String, ports: [Container.Port]) -> URL? {
        var text = template.replacingOccurrences(of: "[IP]", with: host)
        while let range = text.range(of: #"\[PORT:\d+\]"#, options: .regularExpression) {
            let inner = Int(text[range].dropFirst(6).dropLast()) ?? 0
            let outer = ports.first { $0.privatePort == inner && $0.type == "TCP" && $0.publicPort != nil }?.publicPort ?? inner
            text.replaceSubrange(range, with: String(outer))
        }
        return URL(string: text)
    }
}

/// JavaScript voor de Unraid-webinterface. Draait pas als je daar bent ingelogd.
enum GUIScript {
    static let isLoggedIn = "typeof csrf_token !== 'undefined' && csrf_token !== '' && typeof openTerminal === 'function'"

    static func literal(_ text: String) -> String {
        let data = (try? JSONEncoder().encode([text])) ?? Data("[\"\"]".utf8)
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
    static func terminal() -> String { open(tag: "ttyd", name: "", more: "", path: "/webterminal/ttyd/") }
    static func console(container: String, shell: String) -> String {
        let name = container.replacingOccurrences(of: "[ #]", with: "_", options: .regularExpression)
        return open(tag: "docker", name: name, more: shell, path: "/logterminal/\(name)/")
    }
    private static func open(tag: String, name: String, more: String, path: String) -> String {
        """
        (function(){
          var q = new URLSearchParams({tag: \(literal(tag)), name: \(literal(name)), more: \(literal(more))});
          fetch('/webGui/include/OpenTerminal.php?' + q.toString(), {credentials: 'same-origin'})
            .then(function(){ setTimeout(function(){ window.location.href = \(literal(path)); }, 400); });
        })(); true
        """
    }
    static func power(_ command: String) -> String {
        """
        (function(){
          var f = document.createElement('form');
          f.method = 'POST'; f.action = '/webGui/include/Boot.php';
          [['cmd', \(literal(command))], ['csrf_token', csrf_token]].forEach(function(p){
            var i = document.createElement('input'); i.type = 'hidden'; i.name = p[0]; i.value = p[1]; f.appendChild(i);
          });
          document.body.appendChild(f); HTMLFormElement.prototype.submit.call(f);
        })(); true
        """
    }
    /// Plakt tekst in de terminal. Er wordt nooit vanzelf op enter gedrukt: regeleinden aan het eind vallen weg,
    /// en stuurtekens gaan eruit omdat die ongezien iets anders kunnen doen dan wat je ziet.
    static func paste(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let safe = String(String.UnicodeScalarView(lines.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !($0.value < 32 || (127...159).contains($0.value)) }))
        let clean = safe.trimmingCharacters(in: .newlines)
        return """
        (function(){ var t = window.term, s = \(literal(clean)); if (!t || !s) return;
          if (typeof t.paste === 'function') t.paste(s);
          else if (typeof t.input === 'function') t.input(s.replace(/\\n/g, '\\r'), true);
          t.focus();
        })(); true
        """
    }
    static func key(_ sequence: String) -> String {
        """
        (function(){ var t = window.term; if (!t) return;
          if (typeof t.input === 'function') t.input(\(literal(sequence)), true);
          else if (t._core && t._core.coreService) t._core.coreService.triggerDataEvent(\(literal(sequence)), true);
          t.focus();
        })(); true
        """
    }
}

/// Gebruikersnaam en wachtwoord van een webpagina, om automatisch in te loggen.
struct SiteLogin: Codable, Equatable, Sendable {
    var user, password: String
    /// Naam waaronder de login van de Unraid-webinterface wordt bewaard. Containers gebruiken hun eigen naam.
    static let unraid = "unraid:webinterface"

    /// Alleen op precies hetzelfde adres mag de app een wachtwoord invullen.
    static func isSameSite(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b, let host = a.host?.lowercased(), host == b.host?.lowercased(), let scheme = a.scheme?.lowercased(), scheme == b.scheme?.lowercased() else { return false }
        let standard = scheme == "https" ? 443 : 80
        return (a.port ?? standard) == (b.port ?? standard)
    }
}

/// JavaScript dat een inlogformulier herkent en invult.
enum LoginScript {
    /// Geeft "none" (geen formulier), "form" (formulier gevonden) of "sent" (ingevuld en verstuurd).
    static func run(_ login: SiteLogin?, on site: URL) -> String {
        """
        (function(login, origin){
          if (location.origin !== origin) return 'none';
          var where = (location.pathname + location.hash).toLowerCase();
          if (!/\\/(login|signin|sign-in|auth)\\b/.test(where) && where !== '/') return 'none';
          var seen = function(e){ return !e.disabled && e.getClientRects().length > 0; };
          var all = function(q, root){ return Array.prototype.slice.call(root.querySelectorAll(q)).filter(seen); };
          var pw = all('input[type=password]', document);
          if (!pw.length) { var other = all('.btnManual', document)[0]; if (other) other.click(); return 'none'; }
          if (pw.length !== 1 || pw[0].autocomplete === 'new-password') return 'none';
          var box = pw[0].form || document.body;
          var names = all('input[type=text],input[type=email],input:not([type])', box);
          if (names.length > 1) return 'none';
          if (!login) return 'form';
          var set = function(e, value){
            Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(e, value);
            ['input', 'change'].forEach(function(n){ e.dispatchEvent(new Event(n, {bubbles: true})); });
          };
          if (names[0]) set(names[0], login[0]);
          set(pw[0], login[1]);
          all('input[type=checkbox]', box).forEach(function(c){ if (/remember/i.test(c.name + c.id + c.className) && !c.checked) c.click(); });
          setTimeout(function(){
            var go = all('button[type=submit],input[type=submit]', box)[0] || all('button:not([type=button])', box)[0];
            if (go) go.click(); else if (pw[0].form) pw[0].form.requestSubmit();
          }, 250);
          return 'sent';
        })(\(login.map { "[\(GUIScript.literal($0.user)), \(GUIScript.literal($0.password))]" } ?? "null"), \(GUIScript.literal(origin(site))))
        """
    }
    /// Kijkt mee als je zelf inlogt, zodat de app daarna kan vragen of hij het moet bewaren.
    static let watch = """
    (function(){
      if (window.homehubWatch) return; window.homehubWatch = true;
      var seen = function(e){ return !e.disabled && e.getClientRects().length > 0; };
      var read = function(){
        var pw = Array.prototype.slice.call(document.querySelectorAll('input[type=password]')).filter(seen);
        if (pw.length !== 1 || !pw[0].value || pw[0].autocomplete === 'new-password') return;
        var box = pw[0].form || document.body;
        var names = Array.prototype.slice.call(box.querySelectorAll('input[type=text],input[type=email],input:not([type])')).filter(seen);
        if (names.length > 1) return;
        window.webkit.messageHandlers.homehubLogin.postMessage({user: names[0] ? names[0].value : '', password: pw[0].value});
      };
      document.addEventListener('submit', read, true);
      document.addEventListener('keydown', function(e){ if (e.key === 'Enter') read(); }, true);
      document.addEventListener('click', function(e){ if (e.target.closest && e.target.closest('button,input[type=submit],[role=button]')) read(); }, true);
    })();
    """
    /// Staat er nog een wachtwoordveld in beeld? Dan is het inloggen niet gelukt.
    static let asksPassword = "Array.prototype.slice.call(document.querySelectorAll('input[type=password]')).some(function(e){ return e.getClientRects().length > 0; })"
    /// Zoals de browser het adres van een site schrijft: zonder pad en zonder standaardpoort.
    static func origin(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? "http", host = url.host?.lowercased() ?? ""
        guard let port = url.port, port != (scheme == "https" ? 443 : 80) else { return "\(scheme)://\(host)" }
        return "\(scheme)://\(host):\(port)"
    }
}

/// Een pagina uit de Unraid-webinterface.
struct UnraidPage: Codable, Equatable, Identifiable, Sendable {
    let title, path: String
    var id: String { path }

    static func parse(_ json: String) -> [UnraidPage] {
        let all = (try? JSONDecoder().decode([UnraidPage].self, from: Data(json.utf8))) ?? []
        return all.filter { $0.path.hasPrefix("/") && !$0.path.hasPrefix("//") && !$0.title.isEmpty }
    }
}

extension GUIScript {
    /// Alle tegels op de pagina's Settings en Tools, inclusief die van plugins.
    static let pages = """
    JSON.stringify(Array.prototype.map.call(document.querySelectorAll('.Panel a[href]'), function(a){
      return {path: a.getAttribute('href'), title: (a.querySelector('.PanelText') || a).textContent.trim()};
    }))
    """
    /// Haalt de kop, het menu en de voettekst van Unraid weg; de app heeft zijn eigen navigatie.
    static func chrome(hidden: Bool) -> String {
        """
        (function(){
          var id = 'homehub-stijl', old = document.getElementById(id);
          if (old) old.remove();
          if (!\(hidden)) return;
          var s = document.createElement('style'); s.id = id;
          s.textContent = '#header,#menu,#footer,.back_to_top{display:none!important}' +
            '#displaybox,.Theme--sidebar #displaybox{padding:12px 12px 32px!important;margin:0!important;max-width:none!important}' +
            'body{padding-top:0!important}';
          (document.head || document.documentElement).appendChild(s);
        })(); true
        """
    }
}
