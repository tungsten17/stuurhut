import SwiftUI
import WebKit

/// Je Home Assistant-dashboard, schermvullend en zonder de balken van Home Assistant. Blijft geladen als je wisselt van onderdeel.
@MainActor @Observable
final class DashboardModel {
    private(set) var list: [HADashboard] = []
    private(set) var controller: WebController?
    private(set) var chosen = UserDefaults.standard.string(forKey: "haDashboard") ?? ""
    /// Kleuren van de pagina bij de klok en bij de menubalk, zodat het dashboard er zonder rand in overloopt.
    private(set) var top: Color?
    private(set) var bottom: Color?
    private(set) var isDark: Bool?
    @ObservationIgnored private var base: URL?
    var current: String { list.contains { $0.url_path == chosen } ? chosen : HADashboard.preferred(list) }

    func start(_ services: ServicesStore) async {
        guard let client = services.homeAssistant else { return }
        if controller != nil && base == client.base { return }
        base = client.base
        if let found = try? await client.dashboards() { list = found }
        guard base == client.base else { return }
        let web = WebController(homeAssistant: client)
        let view = web.webView
        view.configuration.userContentController.addUserScript(WKUserScript(source: HADashboard.fullScreen, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.isOpaque = false
        view.backgroundColor = .clear
        controller = web
        open()
    }
    func open() {
        guard let base, let url = HTTP.url(base, "/" + current, [("external_auth", "1")]) else { return }
        controller?.open(url)
    }
    /// Kijkt welke kleur de rand van de pagina heeft.
    func readColors() async {
        guard let view = controller?.webView, controller?.isLoading == false, view.bounds.height > 100 else { return }
        let setup = WKSnapshotConfiguration()
        setup.snapshotWidth = 100
        guard let picture = try? await view.takeSnapshot(configuration: setup).cgImage, let high = Self.color(picture, atTop: true), let low = Self.color(picture, atTop: false) else { return }
        top = Color(uiColor: high)
        bottom = Color(uiColor: low)
        var white: CGFloat = 0
        high.getWhite(&white, alpha: nil)
        isDark = white < 0.5
    }
    private static func color(_ picture: CGImage, atTop: Bool) -> UIColor? {
        let width = max(picture.width / 60, 1), height = max(picture.height / 60, 1)
        guard let part = picture.cropping(to: CGRect(x: 0, y: atTop ? 0 : picture.height - height, width: width, height: height)) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let isDrawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard isDrawn, pixel[3] > 200 else { return nil }
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
    func choose(_ path: String) {
        chosen = path
        UserDefaults.standard.set(path, forKey: "haDashboard")
        open()
    }
}

struct DashboardView: View {
    let model: DashboardModel
    @Environment(ServicesStore.self) private var services
    @Environment(Connector.self) private var connector

    var body: some View {
        ZStack {
            (model.bottom ?? Theme.page).ignoresSafeArea()
            if !services.isConfigured(.homeAssistant) {
                ConnectPrompt(service: .homeAssistant, text: "Dan zie je hier je dashboard.")
            } else if let controller = model.controller {
                WebContainer(controller: controller).ignoresSafeArea(edges: .top)
                    // Houdt de klok leesbaar als je door het dashboard schuift.
                    .overlay(alignment: .top) { Color.clear.frame(height: 0).background(model.top ?? Theme.page, ignoresSafeAreaEdges: .top) }
                    .overlay { WebStatus(controller: controller) { model.open() } }
            } else if services.homeAssistantUnreachable {
                ContentUnavailableView {
                    Label("Home Assistant is niet bereikbaar", systemImage: "wifi.exclamationmark")
                } actions: { Button("Opnieuw verbinden") { Task { await connector.reconnect() } }.buttonStyle(.borderedProminent).tint(Theme.accent) }
            } else { ProgressView() }
        }
        .task(id: services.homeAssistantURL) { await model.start(services) }
        .task { await poll(every: 2) { await model.readColors() } }
        .rootPage(.dashboard)
    }
}
