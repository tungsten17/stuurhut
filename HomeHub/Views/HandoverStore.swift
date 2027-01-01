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

/// Toont een melding boven alles wat openstaat. Een gewone melding van het hoofdscherm blijft onzichtbaar achter een open venster.
@MainActor enum AlertBox {
    static func show(_ item: AppAlert, closed: @escaping () -> Void) {
        Task {
            for _ in 0..<16 {
                if let top = top(), !top.isBeingDismissed, !top.isBeingPresented, !(top is UIAlertController) {
                    let box = UIAlertController(title: item.title, message: item.message, preferredStyle: .alert)
                    box.addAction(UIAlertAction(title: "OK", style: .default) { _ in closed() })
                    top.present(box, animated: true); return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            closed()
        }
    }
    private static func top() -> UIViewController? {
        var v = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        while let next = v?.presentedViewController, !next.isBeingDismissed { v = next }
        return v
    }
}
