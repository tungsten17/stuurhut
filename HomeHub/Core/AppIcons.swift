import Foundation

/// Welk icoon hoort bij een container? Volgorde: eigen koppeling, dan het Docker-label, dan een SF Symbol.
enum AppIcons {
    static let label = "net.unraid.docker.icon"
    private static let base = "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/"

    /// Containernaam of imagenaam → bestand bij dashboard-icons.
    private static let known: [String: String] = [
        "bazarr": "bazarr", "homepage": "homepage", "jellyfin": "jellyfin", "prowlarr": "prowlarr", "radarr": "radarr",
        "scrutiny": "scrutiny", "seerr": "seerr", "sonarr": "sonarr", "flaresolverr": "flaresolverr", "ntfy": "ntfy", "gluetun": "gluetun",
        "calibre-web-automated": "calibre-web", "calibre-web": "calibre-web", "bindery": "bindery",
        "wa-notify": "whatsapp", "wa-qr": "whatsapp", "whatsapp-mcp": "whatsapp",
    ]
    /// Eigen containers zonder logo.
    private static let symbols = ["labelprint": "printer.fill", "turing-monitor": "display"]

    /// De naam van de container gaat voor; anders telt de image, zodat een hernoemde container zijn icoon houdt.
    private static func keys(_ c: Container) -> [String] {
        let file = c.image.lowercased().split(separator: "/").last.map(String.init) ?? ""
        return [c.name.lowercased(), file.split(whereSeparator: { $0 == ":" || $0 == "@" }).first.map(String.init) ?? ""]
    }

    static func urls(for c: Container, apiURL: String?) -> [URL] {
        // Een eigen container met een vast symbool heeft geen logo om op te halen.
        let own = keys(c).lazy.compactMap { known[$0] }.first.map { base + $0 + ".png" }
        let labels = [apiURL, c.labels?[label]?.text].compactMap { $0 }
        var seen = Set<String>()
        return ([own].compactMap { $0 } + labels).filter { seen.insert($0).inserted }.compactMap { text in
            guard let url = URL(string: text), url.scheme?.hasPrefix("http") == true, url.pathExtension.lowercased() != "svg" else { return nil }
            return url
        }
    }
    static func symbol(for c: Container) -> String { keys(c).lazy.compactMap { symbols[$0] }.first ?? "shippingbox.fill" }
}
