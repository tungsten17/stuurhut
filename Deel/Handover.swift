import UIKit

/// De plek waar de deelknop een pdf neerlegt en de app hem oppakt. Een gedeelde map kan niet, want daar is een eigen Apple-account voor nodig.
enum Handover {
    private static let name = UIPasteboard.Name("nl.homehub.gedeeld"), type = "nl.homehub.pdf"
    static func put(_ data: Data) {
        UIPasteboard(name: name, create: true)?.setData(data, forPasteboardType: type)
        // Ziet de app het eigen vakje niet, dan is er nog het klembord. Dat verloopt na twee minuten en blijft op deze iPhone.
        UIPasteboard.general.setItems([[type: data]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
    }
    static func take() -> Data? {
        let own = UIPasteboard(name: name, create: false)
        defer { UIPasteboard.remove(withName: name); if UIPasteboard.general.contains(pasteboardTypes: [type]) { UIPasteboard.general.items = [] } }
        if let data = own?.data(forPasteboardType: type) { return data }
        return UIPasteboard.general.contains(pasteboardTypes: [type]) ? UIPasteboard.general.data(forPasteboardType: type) : nil
    }
}
