import SwiftUI
import WebKit

struct WebTarget: Identifiable {
    let title: String
    let url: URL
    var id: String { url.absoluteString }
}

/// Iets dat via de Unraid-webinterface loopt, omdat de API het niet kan.
enum GUITask: Hashable, Identifiable {
    case page(String), terminal, console(container: String, shell: String), reboot, shutdown

    var id: Self { self }
    var title: String {
        switch self {
        case .page: return "Unraid"
        case .terminal: return "Terminal"
        case .console(let container, _): return container
        case .reboot: return "Herstarten"
        case .shutdown: return "Uitschakelen"
        }
    }
    var startPath: String { if case .page(let path) = self { return path } else { return "/Main" } }
    var script: String? {
        switch self {
        case .page: return nil
        case .terminal: return GUIScript.terminal()
        case .console(let container, let shell): return GUIScript.console(container: container, shell: shell)
        case .reboot: return GUIScript.power("reboot")
        case .shutdown: return GUIScript.power("shutdown")
        }
    }
    var isTerminal: Bool { if case .console = self { return true } else { return self == .terminal } }
    var isPower: Bool { self == .reboot || self == .shutdown }
}

@MainActor @Observable
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate {
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var pendingScript: String?
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var error: String?
    private(set) var isWaitingForLogin = false

    /// Pagina die na het inloggen moet openen, als de site naar een andere pagina doorstuurde.
    @ObservationIgnored private var wantedPath: String?

    init(homeAssistant: HomeAssistant? = nil) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        if let homeAssistant { HomeAssistantLogin(homeAssistant).install(in: config.userContentController) }
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    func open(_ url: URL, thenRun script: String? = nil, afterLogin path: String? = nil) {
        pendingScript = script
        wantedPath = path
        error = nil
        webView.load(URLRequest(url: url))
    }

    func reload() { error = nil; if webView.url == nil { return }; webView.reload() }
    func sendKey(_ sequence: String) { webView.evaluateJavaScript(GUIScript.key(sequence), completionHandler: nil) }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { isLoading = true; error = nil }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        canGoBack = webView.canGoBack
        if let path = wantedPath {
            // Unraid stuurt je na het inloggen naar de startpagina; ga dan alsnog naar de gekozen pagina.
            if webView.url?.path == path { wantedPath = nil; isWaitingForLogin = false; return }
            webView.evaluateJavaScript(GUIScript.isLoggedIn) { [weak self] result, _ in
                guard let self else { return }
                if (result as? Bool) == true, let base = self.webView.url, let url = URL(string: path, relativeTo: base)?.absoluteURL {
                    self.wantedPath = nil
                    self.isWaitingForLogin = false
                    self.webView.load(URLRequest(url: url))
                } else { self.isWaitingForLogin = true }
            }
            return
        }
        guard pendingScript != nil else { return }
        webView.evaluateJavaScript(GUIScript.isLoggedIn) { [weak self] result, _ in
            guard let self else { return }
            if (result as? Bool) == true, let script = self.pendingScript {
                // Eerst wissen, zodat een actie nooit twee keer wordt uitgevoerd.
                self.pendingScript = nil
                self.isWaitingForLogin = false
                self.webView.evaluateJavaScript(script, completionHandler: nil)
            } else {
                self.isWaitingForLogin = self.pendingScript != nil
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ failure: Error) {
        isLoading = false
        let code = (failure as NSError).code
        // -999: afgebroken door een nieuwe pagina. 102: download of doorverwijzing.
        if code == NSURLErrorCancelled || code == 102 { return }
        error = failure.localizedDescription
    }

    // Links die een nieuw venster willen, openen we in hetzelfde scherm.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, url.scheme?.hasPrefix("http") == true { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if !present(alert) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Annuleer", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        if !present(alert) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Annuleer", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in completionHandler(alert?.textFields?.first?.text) })
        if !present(alert) { completionHandler(nil) }
    }

    private func present(_ alert: UIAlertController) -> Bool {
        guard var top = webView.window?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        guard !top.isBeingDismissed, !(top is UIAlertController) else { return false }
        top.present(alert, animated: true)
        return true
    }
}

/// Logt de webpagina van Home Assistant in met het token van de app, zoals de officiële app dat ook doet.
private final class HomeAssistantLogin: NSObject, WKScriptMessageHandler {
    private let client: HomeAssistant
    init(_ client: HomeAssistant) { self.client = client }

    func install(in controller: WKUserContentController) {
        for name in ["getExternalAuth", "revokeExternalAuth", "externalBus"] { controller.add(self, name: name) }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Geef het token alleen aan de hoofdpagina van Home Assistant zelf.
        let origin = message.frameInfo.securityOrigin
        let port = client.base.port ?? (client.base.scheme == "https" ? 443 : 80)
        guard message.frameInfo.isMainFrame, origin.host == client.base.host, origin.protocol == client.base.scheme,
              (origin.port == 0 ? (origin.protocol == "https" ? 443 : 80) : origin.port) == port else { return }
        switch message.name {
        case "getExternalAuth":
            reply(message, "window.externalAuthSetToken(true, {access_token: \(GUIScript.literal(client.token)), expires_in: 1800})")
        case "revokeExternalAuth": reply(message, "window.externalAuthRevokeToken(true)")
        case "externalBus":
            guard let body = message.body as? [String: Any], let id = body["id"] as? Int, body["type"] as? String == "config/get" else { return }
            reply(message, "window.externalBus({id: \(id), type: 'result', success: true, result: {hasSettingsScreen: false, hasSidebar: false}})")
        default: break
        }
    }
    private func reply(_ message: WKScriptMessage, _ script: String) { message.webView?.evaluateJavaScript(script + "; true", completionHandler: nil) }
}

/// Een instellingenpagina van Home Assistant.
struct HAWebScreen: View {
    let page: HAPage
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var controller: WebController?

    var body: some View {
        NavigationStack {
            Group {
                if let controller {
                    WebContainer(controller: controller).ignoresSafeArea(edges: .bottom)
                        .overlay { WebStatus(controller: controller) { open(controller) } }
                } else { ContentUnavailableView("Home Assistant is niet bereikbaar", systemImage: "wifi.exclamationmark") }
            }
            .navigationTitle(page.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Sluit") { dismiss() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { controller?.webView.goBack() } label: { Label("Terug", systemImage: "chevron.left") }
                    Button { controller?.reload() } label: { Label("Ververs", systemImage: "arrow.clockwise") }
                }
            }
        }
        .lockable()
        .onAppear {
            guard controller == nil, let client = services.homeAssistant else { return }
            let new = WebController(homeAssistant: client)
            controller = new
            open(new)
        }
    }

    private func open(_ controller: WebController) {
        guard let base = services.homeAssistantURL, let url = HTTP.url(base, page.path, [("external_auth", "1")]) else { return }
        controller.open(url)
    }
}

private struct WebContainer: UIViewRepresentable {
    let controller: WebController
    func makeUIView(context: Context) -> WKWebView { controller.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// De webpagina van een container.
struct WebScreen: View {
    let target: WebTarget
    @State private var controller = WebController()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            WebContainer(controller: controller)
                .ignoresSafeArea(edges: .bottom)
                .overlay { WebStatus(controller: controller) { controller.open(target.url) } }
                .navigationTitle(target.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Sluit") { dismiss() } }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { controller.webView.goBack() } label: { Label("Terug", systemImage: "chevron.left") }.disabled(!controller.canGoBack)
                        Menu {
                            Button { controller.reload() } label: { Label("Ververs", systemImage: "arrow.clockwise") }
                            Button { openURL(controller.webView.url ?? target.url) } label: { Label("Open in Safari", systemImage: "safari") }
                        } label: { Label("Meer", systemImage: "ellipsis.circle") }
                    }
                }
        }
        .lockable()
        .onAppear { if controller.webView.url == nil { controller.open(target.url) } }
    }
}

/// De Unraid-webinterface, terminal en aan/uit.
struct GUIScreen: View {
    let task: GUITask
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var controller = WebController()
    @State private var started = false

    private let keys: [(String, String)] = [
        ("esc", "\u{1B}"), ("tab", "\t"), ("ctrl C", "\u{03}"), ("ctrl D", "\u{04}"), ("ctrl Z", "\u{1A}"),
        ("←", "\u{1B}[D"), ("↑", "\u{1B}[A"), ("↓", "\u{1B}[B"), ("→", "\u{1B}[C"),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isWaitingForLogin {
                    Text(task.isPower ? "Log in. Daarna wordt de actie direct uitgevoerd." : "Log in om verder te gaan.")
                        .font(.subheadline).padding(10).frame(maxWidth: .infinity).background(Color.accentColor.opacity(0.15))
                }
                WebContainer(controller: controller)
                    .overlay { WebStatus(controller: controller, retry: task.isPower ? nil : { open() }) }
                if task.isTerminal && !controller.isWaitingForLogin {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(keys, id: \.0) { key in
                                Button(key.0) { controller.sendKey(key.1) }
                                    .font(.system(.callout, design: .monospaced)).buttonStyle(.bordered)
                            }
                        }
                        .padding(8)
                    }
                    .background(.bar)
                }
            }
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Sluit") { dismiss() } }
                // Geen verversknop bij aan/uit: dat zou de opdracht opnieuw versturen.
                if !task.isPower {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if !task.isTerminal {
                            Button { controller.webView.goBack() } label: { Label("Terug", systemImage: "chevron.left") }.disabled(!controller.canGoBack)
                        }
                        Button { task.isTerminal ? open() : controller.reload() } label: { Label("Ververs", systemImage: "arrow.clockwise") }
                    }
                }
            }
        }
        .lockable()
        .onAppear {
            guard !started else { return }
            started = true
            open()
        }
    }

    private func open() {
        guard let base = store.address ?? store.config.urls.first, let url = URL(string: task.startPath, relativeTo: base)?.absoluteURL else { return }
        var path: String?
        if case .page(let page) = task { path = page }
        controller.open(url, thenRun: task.script, afterLogin: path)
    }
}

private struct WebStatus: View {
    let controller: WebController
    let retry: (() -> Void)?
    var body: some View {
        if let error = controller.error {
            ContentUnavailableView {
                Label("Pagina niet bereikbaar", systemImage: "wifi.exclamationmark")
            } description: { Text(error) } actions: {
                if let retry { Button("Probeer opnieuw", action: retry).buttonStyle(.borderedProminent) }
            }
            .background(Color(.systemBackground))
        } else if controller.isLoading {
            ProgressView()
        }
    }
}
