import SwiftUI
import WebKit

/// De webpagina van een container. De naam bepaalt ook welke bewaarde login erbij hoort.
struct WebTarget: Identifiable, Hashable {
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
final class WebController: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    enum LoginState { case none, needed, rejected }
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var pendingScript: String?
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var error: String?
    private(set) var isWaitingForLogin = false
    /// De opdracht die na het inloggen moest starten, is verstuurd.
    private(set) var hasRunScript = false
    /// Staat er een inlogformulier in beeld, en is automatisch inloggen al geprobeerd?
    private(set) var loginState = LoginState.none

    /// Zelf ingetypt en gelukt: de app vraagt of hij dit moet bewaren.
    var offer: SiteLogin?
    @ObservationIgnored private var typed: (login: SiteLogin, at: Date)?
    @ObservationIgnored private var checker: Task<Void, Never>?
    @ObservationIgnored var login: SiteLogin?
    @ObservationIgnored var onRejected: (() -> Void)?
    /// Verberg de eigen kop en menubalk van Unraid.
    @ObservationIgnored var hidesChrome = false { didSet { applyChrome() } }
    @ObservationIgnored private var site: URL?
    @ObservationIgnored private var didSendLogin = false
    /// Pagina die na automatisch inloggen alsnog open moet, zoals een boek.
    @ObservationIgnored private var returnTo: URL?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var downloads: [ObjectIdentifier: URL] = [:]

    /// Pagina die na het inloggen moet openen, als de site naar een andere pagina doorstuurde.
    @ObservationIgnored private var wantedPath: String?

    init(homeAssistant: HomeAssistant? = nil) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        if let homeAssistant { HomeAssistantLogin(homeAssistant).install(in: config.userContentController) }
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
        super.init()
        if homeAssistant == nil {
            let watch = LoginWatch { [weak self] user, password, origin in self?.noticed(user, password, origin) }
            webView.configuration.userContentController.add(watch, name: "homehubLogin")
            webView.configuration.userContentController.addUserScript(WKUserScript(source: LoginScript.watch, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    /// Voor de spellen: het hele scherm, niet omlaag te trekken, en de pagina mag vragen om terug te gaan.
    func fillsScreen(_ back: @escaping () -> Void) {
        let scroll = webView.scrollView; scroll.bounces = false; scroll.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.configuration.userContentController.add(BackCall(back), name: "homehub")
    }

    func open(_ url: URL, thenRun script: String? = nil, afterLogin path: String? = nil) {
        pendingScript = script
        wantedPath = path
        error = nil
        site = url
        didSendLogin = false
        returnTo = script == nil && path == nil && url.path.count > 1 ? url : nil
        webView.load(URLRequest(url: url))
    }

    // MARK: Bewaren na zelf inloggen

    /// Alleen op de eigen pagina van deze app; het wachtwoord blijft in het geheugen tot je kiest.
    private func noticed(_ user: String, _ password: String, _ origin: String) {
        guard let site, origin == LoginScript.origin(site), !password.isEmpty else { return }
        let new = SiteLogin(user: user.trimmingCharacters(in: .whitespaces), password: password)
        guard new != login else { return }
        typed = (new, Date())
        checker?.cancel()
        checker = Task { [weak self] in
            // Twee keer achter elkaar geen wachtwoordveld meer: dan is het gelukt.
            var good = 0
            for _ in 0..<20 {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                guard !self.webView.isLoading, SiteLogin.isSameSite(self.webView.url, self.site) else { good = 0; continue }
                good = (await self.run(LoginScript.asksPassword) as? Bool) == false ? good + 1 : 0
                if good >= 2 { self.offer = self.typed?.login; self.typed = nil; return }
            }
            self?.typed = nil
        }
    }

    // MARK: Automatisch inloggen

    func use(_ login: SiteLogin?) {
        self.login = login
        didSendLogin = false
        watchLogin()
    }

    /// Kijkt na het laden of er een inlogformulier verschijnt. Vult hooguit één keer per bezoek iets in,
    /// want Unraid blokkeert je na drie foute pogingen.
    private func watchLogin() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            for _ in 0..<40 {
                guard let self, let site = self.site, SiteLogin.isSameSite(self.webView.url, site) else { return }
                let answer = await self.run(LoginScript.run(self.didSendLogin ? nil : self.login, on: site)) as? String
                guard !Task.isCancelled else { return }
                var pause = 0.5
                switch answer {
                case "sent":
                    self.didSendLogin = true
                    self.loginState = .none
                    pause = 6
                case "form":
                    if self.didSendLogin, self.loginState != .rejected { self.onRejected?() }
                    self.loginState = self.didSendLogin ? .rejected : .needed
                    pause = 2
                default:
                    self.loginState = .none
                    if self.didSendLogin, let target = self.returnTo {
                        self.returnTo = nil
                        if self.webView.url?.absoluteString != target.absoluteString { self.webView.load(URLRequest(url: target)); return }
                    }
                }
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { return }
            }
        }
    }

    func run(_ script: String) async -> Any? {
        await withCheckedContinuation { done in webView.evaluateJavaScript(script) { result, _ in done.resume(returning: result) } }
    }

    private func applyChrome() { webView.evaluateJavaScript(GUIScript.chrome(hidden: hidesChrome), completionHandler: nil) }

    /// Leest welke pagina's Unraid zelf bij Settings of Tools toont.
    func pages(at path: String, base: URL) async -> [UnraidPage] {
        guard let url = URL(string: path, relativeTo: base)?.absoluteURL else { return [] }
        open(url, afterLogin: path)
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(600))
            if Task.isCancelled || loginState == .rejected { return [] }
            guard webView.url?.path == path, !webView.isLoading else { continue }
            let found = UnraidPage.parse(await run(GUIScript.pages) as? String ?? "")
            if !found.isEmpty { return found }
        }
        return []
    }

    func reload() { error = nil; if webView.url == nil { return }; webView.reload() }
    func paste(_ text: String) { webView.evaluateJavaScript(GUIScript.paste(text), completionHandler: nil) }
    func sendKey(_ sequence: String) { webView.evaluateJavaScript(GUIScript.key(sequence), completionHandler: nil) }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { isLoading = true; error = nil }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { if hidesChrome { applyChrome() } }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        // Teruggaan naar het inlogscherm heeft geen zin.
        let previous = webView.backForwardList.backItem?.url.path.lowercased() ?? ""
        canGoBack = webView.canGoBack && !previous.contains("/login")
        if hidesChrome { applyChrome() }
        watchLogin()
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
                self.hasRunScript = true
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

    // Bestanden die de pagina aanbiedt, zoals een back-up, gaan naar het deelmenu.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let header = (navigationResponse.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        return !navigationResponse.canShowMIMEType || header.lowercased().hasPrefix("attachment") ? .download : .allow
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self; isLoading = false }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self; isLoading = false }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(suggestedFilename.replacingOccurrences(of: "/", with: "-"))
        downloads[ObjectIdentifier(download)] = file
        return file
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = webView
        sheet.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        _ = present(sheet)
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

    private func present(_ alert: UIViewController) -> Bool {
        guard var top = webView.window?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        guard !top.isBeingDismissed, !(top is UIAlertController) else { return false }
        top.present(alert, animated: true)
        return true
    }
}

/// Geeft door wat je zelf in een inlogformulier typt, alleen van de hoofdpagina.
private final class BackCall: NSObject, WKScriptMessageHandler {
    private let back: () -> Void
    init(_ back: @escaping () -> Void) { self.back = back }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { if message.frameInfo.isMainFrame, message.body as? String == "terug" { back() } }
}
private final class LoginWatch: NSObject, WKScriptMessageHandler {
    private let found: (String, String, String) -> Void
    init(_ found: @escaping (String, String, String) -> Void) { self.found = found }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: String], let user = body["user"], let password = body["password"], password.count < 500 else { return }
        let o = message.frameInfo.securityOrigin, standard = o.protocol == "https" ? 443 : 80
        found(user, password, "\(o.protocol)://\(o.host)" + (o.port == 0 || o.port == standard ? "" : ":\(o.port)"))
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
    @State private var controller: WebController?

    var body: some View {
        Group {
            if let controller {
                WebContainer(controller: controller)
                    .overlay { WebStatus(controller: controller) { open(controller) } }
                    .toolbar { WebToolbar(controller: controller) { Button { controller.reload() } label: { Label("Ververs", systemImage: "arrow.clockwise") } } }
            } else { ContentUnavailableView("Home Assistant is niet bereikbaar", systemImage: "wifi.exclamationmark") }
        }
        .pageTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard controller == nil, let client = services.homeAssistant else { return }
            let new = WebController(homeAssistant: client)
            controller = new
            open(new)
        }
    }

    private func open(_ controller: WebController) {
        guard let base = services.homeAssistantURL, let parts = URLComponents(string: page.path),
              let url = HTTP.url(base, parts.path, (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") } + [("external_auth", "1")]) else { return }
        controller.open(url)
    }
}

struct WebContainer: UIViewRepresentable {
    let controller: WebController
    func makeUIView(context: Context) -> WKWebView { controller.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Terug binnen de pagina en een menu, gelijk voor alle webpagina's.
private struct WebToolbar<Items: View>: ToolbarContent {
    let controller: WebController
    var showsBack = true
    @ViewBuilder let items: Items
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if controller.canGoBack && showsBack {
                Button { controller.webView.goBack() } label: { Label("Vorige pagina", systemImage: "arrow.uturn.backward") }
            }
            Menu { items } label: { Label("Meer", systemImage: "ellipsis.circle") }
        }
    }
}

/// De webpagina van een container, als gewoon scherm in de app.
struct WebScreen: View {
    let target: WebTarget
    @Environment(ServicesStore.self) private var services
    @Environment(\.openURL) private var openURL
    @State private var controller = WebController()
    @State private var editLogin = false

    var body: some View {
        VStack(spacing: 0) {
            LoginBanner(controller: controller) { editLogin = true }
            WebContainer(controller: controller)
                .overlay { WebStatus(controller: controller) { controller.open(target.url) } }
        }
        .pageTitle(target.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            WebToolbar(controller: controller) {
                Button { controller.reload() } label: { Label("Ververs", systemImage: "arrow.clockwise") }
                Button { editLogin = true } label: { Label("Automatisch inloggen", systemImage: "key") }
                Button { openURL(controller.webView.url ?? target.url) } label: { Label("Open in Safari", systemImage: "safari") }
            }
        }
        .loginSheet($editLogin, site: target.title, title: target.title, controller: controller)
        .offersLogin(controller, site: target.title, title: target.title)
        .onAppear {
            guard controller.webView.url == nil else { return }
            controller.prepare(target.title, services)
            controller.open(target.url)
        }
    }
}

/// De Unraid-webinterface, terminal en aan/uit.
struct GUIScreen: View {
    let task: GUITask
    var title: String?
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ServicesStore.self) private var services
    @State private var controller = WebController()
    @State private var started = false
    @State private var editLogin = false
    @AppStorage("showUnraidMenu") private var showMenu = false

    private let keys: [(String, String)] = [
        ("esc", "\u{1B}"), ("tab", "\t"), ("ctrl C", "\u{03}"), ("ctrl D", "\u{04}"), ("ctrl Z", "\u{1A}"),
        ("←", "\u{1B}[D"), ("↑", "\u{1B}[A"), ("↓", "\u{1B}[B"), ("→", "\u{1B}[C"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            LoginBanner(controller: controller, note: task.isPower ? "Log in. Daarna wordt de actie direct uitgevoerd." : nil) { editLogin = true }
            WebContainer(controller: controller)
                .overlay { WebStatus(controller: controller, retry: task.isPower ? nil : { open() }) }
            if task.isTerminal && !controller.isWaitingForLogin {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // De plakknop van iOS zelf: die mag bij het klembord zonder steeds toestemming te vragen.
                        PasteButton(payloadType: String.self) { texts in
                            let text = texts.joined(separator: "\n")
                            Task { @MainActor in controller.paste(text) }
                        }
                        .labelStyle(.titleAndIcon).buttonBorderShape(.capsule)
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
        .pageTitle(title ?? task.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if task.isTerminal { router.hidesBar = true } }
        .onDisappear { if task.isTerminal { router.hidesBar = false } }
        .toolbar {
            WebToolbar(controller: controller, showsBack: !task.isPower && !task.isTerminal) {
                // Geen verversknop bij aan/uit: dat zou de opdracht opnieuw versturen.
                if !task.isPower {
                    Button { task.isTerminal ? open() : controller.reload() } label: { Label("Ververs", systemImage: "arrow.clockwise") }
                }
                Button { editLogin = true } label: { Label("Automatisch inloggen", systemImage: "key") }
                if case .page = task {
                    Toggle(isOn: $showMenu) { Label("Toon menu van Unraid", systemImage: "menubar.rectangle") }
                }
            }
        }
        .loginSheet($editLogin, site: SiteLogin.unraid, title: "Unraid", controller: controller)
        .offersLogin(controller, site: SiteLogin.unraid, title: "Unraid")
        .onChange(of: showMenu) { _, show in controller.hidesChrome = !show }
        .onAppear {
            guard !started else { return }
            started = true
            controller.prepare(SiteLogin.unraid, services)
            controller.hidesChrome = !showMenu
            // Terugvegen zou een herstart opnieuw kunnen versturen.
            if task.isPower { controller.webView.allowsBackForwardNavigationGestures = false }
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

struct WebStatus: View {
    let controller: WebController
    let retry: (() -> Void)?
    var body: some View {
        if let error = controller.error {
            ContentUnavailableView {
                Label("Pagina niet bereikbaar", systemImage: "wifi.exclamationmark")
            } description: { Text(error) } actions: {
                if let retry { Button("Probeer opnieuw", action: retry).buttonStyle(.borderedProminent).tint(Theme.accent) }
            }
            .background { Theme.page }
        } else if controller.isLoading {
            ProgressView()
        }
    }
}
