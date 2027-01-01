import UIKit
import UniformTypeIdentifiers

/// De knop HomeHub in het deelmenu. Geeft door wat je deelt en opent de app.
final class ShareViewController: UIViewController {
    private let text = UILabel()
    private let button = UIButton(configuration: .filled())
    private var hasStarted = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        text.text = "HomeHub openen…"; text.numberOfLines = 0; text.textAlignment = .center; text.font = .preferredFont(forTextStyle: .headline)
        button.setTitle("Sluit", for: .normal); button.isHidden = true
        button.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [text, button]); stack.axis = .vertical; stack.spacing = 20; stack.alignment = .center; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerYAnchor.constraint(equalTo: view.centerYAnchor), stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28), stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28)])
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        Task { await go() }
    }

    private func go() async {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? [], all = items.flatMap { $0.attachments ?? [] }
        if let pdf = all.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) }), let data = await Self.data(pdf) {
            Handover.put(data)
            open(link("gedeeld", ["naam": pdf.suggestedName ?? "Document"]), fallback: "Dat lukt niet vanzelf. Open HomeHub zelf en probeer het nog eens.")
            return
        }
        for item in all where item.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = await Self.url(item), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { recipe(["url": url.absoluteString], "recept", copy: url.absoluteString); return }
        }
        for item in all where item.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) || item.canLoadObject(ofClass: NSString.self) {
            if let t = await Self.string(item), !t.isEmpty { recipe(["t": String(t.prefix(20000))], "recepttekst", copy: t); return }
        }
        if let t = items.compactMap({ $0.attributedContentText?.string }).first(where: { !$0.isEmpty }) { recipe(["t": String(t.prefix(20000))], "recepttekst", copy: t); return }
        show("Hier kan HomeHub niets mee. Deel een link, een recept of een pdf.")
    }
    private func recipe(_ values: [String: String], _ place: String, copy: String) { open(link(place, values), fallback: "Dat lukt niet vanzelf. Ik heb het gekopieerd. Open HomeHub, ga naar Eten, tik op het plusje en dan op Plak.", copy: copy) }
    private func link(_ place: String, _ values: [String: String]) -> URL? {
        var c = URLComponents(); c.scheme = "homehub"; c.host = place
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        c.percentEncodedQuery = values.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }.joined(separator: "&")
        return c.url
    }
    /// Een deelknop mag zelf geen app openen, maar de app waar hij in draait wel.
    private func open(_ url: URL?, fallback: String, copy: String? = nil) {
        let failed = { [weak self] in if let copy { UIPasteboard.general.string = copy }; self?.show(fallback) }
        guard let url else { failed(); return }
        var next: UIResponder? = self
        while let now = next {
            if let app = now as? UIApplication {
                app.open(url, options: [:]) { ok in Task { @MainActor in if ok { try? await Task.sleep(for: .milliseconds(400)); self.finish() } else { failed() } } }
                return
            }
            next = now.next
        }
        failed()
    }
    private func show(_ message: String) { text.text = message; button.isHidden = false }
    private func finish() { extensionContext?.completeRequest(returningItems: nil) }

    private static func data(_ p: NSItemProvider) async -> Data? { await withCheckedContinuation { c in _ = p.loadDataRepresentation(forTypeIdentifier: UTType.pdf.identifier) { d, _ in c.resume(returning: d) } } }
    private static func url(_ p: NSItemProvider) async -> URL? { await withCheckedContinuation { c in _ = p.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } } }
    private static func string(_ p: NSItemProvider) async -> String? { await withCheckedContinuation { c in _ = p.loadObject(ofClass: String.self) { t, _ in c.resume(returning: t) } } }
}
