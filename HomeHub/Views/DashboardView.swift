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
        view.backgroundColor = .systemBackground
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
    @Environment(Router.self) private var router

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            if let controller = model.controller {
                WebContainer(controller: controller).ignoresSafeArea(edges: .top)
                    // Houdt de klok leesbaar als je door het dashboard schuift.
                    .overlay(alignment: .top) { Color.clear.frame(height: 0).background(model.top ?? Color(.systemBackground), ignoresSafeAreaEdges: .top) }
                    .overlay { WebStatus(controller: controller) { model.open() } }
            } else if services.homeAssistantUnreachable {
                ContentUnavailableView {
                    Label("Home Assistant is niet bereikbaar", systemImage: "wifi.exclamationmark")
                } actions: { Button("Opnieuw verbinden") { Task { await connector.reconnect() } }.buttonStyle(.borderedProminent) }
            } else { ProgressView() }
        }
        .task(id: services.homeAssistantURL) { await model.start(services) }
        .task(id: router.tab) {
            guard router.tab == .dashboard else { return }
            await poll(every: 2) { await model.readColors() }
        }
    }
}

/// De menubalk onderin. Past niet alles, dan schuif je hem opzij.
struct TabStrip: View {
    let dashboard: DashboardModel
    @Environment(Router.self) private var router
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services

    private struct Item: Identifiable { let tab: AppTab; let title, icon: String; var badge = 0; var id: AppTab { tab } }
    private var items: [Item] {
        var all = [Item(tab: .start, title: "Start", icon: "gauge.with.dots.needle.50percent"),
                   Item(tab: .docker, title: "Docker", icon: "shippingbox.fill", badge: store.updatable.count),
                   Item(tab: .media, title: "Media", icon: "play.rectangle.on.rectangle.fill"),
                   Item(tab: .home, title: "Thuis", icon: "house.fill")]
        if services.isConfigured(.homeAssistant) { all.append(Item(tab: .dashboard, title: "Dashboard", icon: "square.grid.2x2.fill")) }
        all.append(Item(tab: .manage, title: "Beheer", icon: "slider.horizontal.3", badge: store.unread?.total ?? 0))
        return all
    }

    var body: some View {
        let all = items
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(all) { item in
                        // Net iets meer dan vijf in beeld, zodat je ziet dat er nog een knop volgt.
                        button(item).containerRelativeFrame(.horizontal) { width, _ in width / (all.count > 5 ? 5.35 : CGFloat(all.count)) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: router.tab, initial: true) { _, tab in withAnimation(.snappy) { scroll.scrollTo(tab) } }
        }
        .frame(height: 60)
        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
        .clipShape(Capsule())
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.08)) }
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .background((router.tab == .dashboard ? dashboard.bottom : nil) ?? Color(.systemGroupedBackground), ignoresSafeAreaEdges: .bottom)
    }

    @ViewBuilder private func button(_ item: Item) -> some View {
        if item.tab == .dashboard {
            plain(item).contextMenu {
                Button { router.tab = .dashboard; dashboard.open() } label: { Label("Ververs", systemImage: "arrow.clockwise") }
                Picker("Dashboard", selection: Binding(get: { dashboard.current }, set: { dashboard.choose($0) })) {
                    ForEach(dashboard.list) { Text($0.title ?? $0.url_path).tag($0.url_path) }
                }
            }
        } else { plain(item) }
    }
    private func plain(_ item: Item) -> some View {
        let isActive = router.tab == item.tab
        return Button {
            if isActive { router.restart(item.tab) } else { router.tab = item.tab }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.icon).font(.system(size: 20, weight: .medium)).frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if item.badge > 0 {
                            Text("\(min(item.badge, 99))").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17).background(.red, in: Capsule()).offset(x: 13, y: -5)
                        }
                    }
                Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if isActive { Capsule().fill(Color.accentColor.opacity(0.13)).padding(4) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.badge > 0 ? "\(item.title), \(item.badge)" : item.title)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}
