import SwiftUI

// MARK: Onderdelen

extension AppTab {
    var title: String {
        switch self {
        case .start: return "Start"
        case .docker: return "Docker"
        case .media: return "Media"
        case .documents: return "Documenten"
        case .home: return "Home Assistant"
        case .dashboard: return "Dashboard"
        case .parcels: return "Pakketten"
        case .cameras: return "Camera's"
        case .shop: return "Appwinkel"
        case .messages: return "Meldingen"
        case .manage: return "Beheer"
        case .samen: return "Samen"
        case .games: return "Games"
        case .drone: return "Drone-weer"
        case .food: return "Recepten"
        }
    }
    var shortTitle: String { self == .home ? "Thuis" : title }
    var icon: String {
        switch self {
        case .start: return "house"
        case .docker: return "square.grid.2x2"
        case .media: return "play.rectangle"
        case .documents: return "folder"
        case .home: return "homekit"
        case .dashboard: return "gauge.with.dots.needle.50percent"
        case .parcels: return "shippingbox"
        case .cameras: return "video"
        case .shop: return "bag"
        case .messages: return "bell"
        case .manage: return "slider.horizontal.3"
        case .samen: return "person.2"
        case .games: return "gamecontroller"
        case .drone: return "paperplane"
        case .food: return "fork.knife"
        }
    }
    var needsHome: Bool { [.dashboard, .cameras, .parcels, .messages].contains(self) }
}

/// Welke knoppen in de menubalk staan, en in welke volgorde. De rest staat alleen in het zijmenu.
struct MenuLayout: Equatable {
    static let key = "menuLayout", limit = 5
    var bar: [AppTab] = [.start, .docker, .documents, .dashboard, .cameras]
    var side: [AppTab] = [.media, .food, .samen, .games, .home, .parcels, .drone, .shop, .messages, .manage]
    init() {}
    init(_ text: String) {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false).map { $0.split(separator: ",").compactMap { AppTab(rawValue: String($0)) } }
        guard parts.count == 2, !parts[0].isEmpty else { return }
        bar = Array(parts[0].prefix(Self.limit))
        side = parts[1].filter { !bar.contains($0) }
        // Nieuwe onderdelen komen bovenaan, zodat je ze ziet.
        side = AppTab.allCases.filter { !bar.contains($0) && !side.contains($0) } + side
    }
    var text: String { bar.map(\.rawValue).joined(separator: ",") + "|" + side.map(\.rawValue).joined(separator: ",") }
    /// Volgorde in het zijmenu.
    var all: [AppTab] {
        self == MenuLayout() ? [.start, .food, .samen, .games, .docker, .media, .documents, .home, .dashboard, .parcels, .cameras, .drone, .shop, .messages, .manage] : bar + side
    }
}

@MainActor
private func newsCount(_ tab: AppTab, _ store: ServerStore, _ status: HomeStatus) -> Int {
    switch tab {
    case .docker: return store.updatable.count
    case .parcels: return status.parcels.filter { !$0.isDelivered }.count
    case .messages: return store.unread?.total ?? 0
    case .games: return Together.shared.state?.aanzet?.count ?? 0
    default: return 0
    }
}

// MARK: Menubalk

struct FloatingBar: View {
    let dashboard: DashboardModel
    static let height: CGFloat = 78
    @Environment(Router.self) private var router
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @AppStorage(MenuLayout.key) private var layoutText = ""
    @Namespace private var pill

    var body: some View {
        let items = MenuLayout(layoutText).bar
        // Staat het open onderdeel niet in de balk, dan is er geen actieve knop.
        HStack(spacing: 0) {
            ForEach(items) { tab in
                let isActive = tab == router.tab
                button(tab, isActive)
                if tab != items.last { Spacer(minLength: 0) }
            }
        }
        .padding(7).frame(maxWidth: 420).frame(height: 66)
        .glass(Capsule(), tint: Theme.bar.opacity(0.72))
        .overlay { Capsule().strokeBorder(.white.opacity(0.18)) }
        .shadow(color: .black.opacity(0.28), radius: 16, y: 6)
        .padding(.horizontal, 14)
        .animation(.snappy(duration: 0.28), value: router.tab)
        .sensoryFeedback(.selection, trigger: router.tab)
    }

    @ViewBuilder private func button(_ tab: AppTab, _ isActive: Bool) -> some View {
        let count = newsCount(tab, store, status)
        let label = Button { router.press(tab) } label: {
            HStack(spacing: 8) {
                Image(systemName: tab.icon).symbolVariant(isActive ? .fill : .none).font(.system(size: 20, weight: .medium))
                    .overlay(alignment: .topTrailing) { if count > 0 && !isActive { Circle().fill(Color(uiColor: Theme.hex("FFC15E"))).frame(width: 9, height: 9).offset(x: 5, y: -4) } }
                if isActive { Text(tab.shortTitle).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, isActive ? 17 : 0).frame(minWidth: 52, minHeight: 52)
            .background { if isActive { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "pil", in: pill) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(tab.title), \(count)" : tab.title).accessibilityAddTraits(isActive ? .isSelected : [])
        if tab == .dashboard { label.contextMenu { DashboardChoices(model: dashboard) } } else { label }
    }
}

struct DashboardChoices: View {
    let model: DashboardModel
    @Environment(Router.self) private var router
    var body: some View {
        Button("Ververs", systemImage: "arrow.clockwise") { router.tab = .dashboard; model.open() }
        Picker("Dashboard", selection: Binding(get: { model.current }, set: { model.choose($0); router.tab = .dashboard })) { ForEach(model.list) { Text($0.title ?? $0.url_path).tag($0.url_path) } }
    }
}

// MARK: Zijmenu

struct SideMenu: View {
    let dashboard: DashboardModel
    var isPermanent = false
    @Environment(Router.self) private var router
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @AppStorage(MenuLayout.key) private var layoutText = ""
    private let shape = UnevenRoundedRectangle(bottomTrailingRadius: 36, topTrailingRadius: 36, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(store.config.name).font(.system(size: 26, weight: .bold)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 8) {
                    Circle().fill(store.address == nil ? Theme.warm : Theme.good).frame(width: 8, height: 8)
                    Text(store.connectionText).font(.system(size: 15)).opacity(0.88)
                }
            }
            .padding(.horizontal, 17).padding(.top, 18)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(MenuLayout(layoutText).all.filter { (!$0.needsHome || services.isConfigured(.homeAssistant)) && !PageUse.shared.isHidden($0) }) { tab in
                        if tab == .dashboard { row(tab).contextMenu { DashboardChoices(model: dashboard) } } else { row(tab) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Button { close(); router.sheet = .menu } label: {
                Text("Volgorde aanpassen").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50).glass(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.bottom, 12)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxHeight: .infinity)
        .background { Group { if isPermanent { Theme.menu } else { Theme.menu.clipShape(shape).overlay { shape.stroke(.white.opacity(0.18)) } } }.ignoresSafeArea() }
        .accessibilityAddTraits(isPermanent ? [] : .isModal)
    }

    private func row(_ tab: AppTab) -> some View {
        let isActive = tab == router.tab, count = newsCount(tab, store, status)
        return Button { router.press(tab); close() } label: {
            HStack(spacing: 15) {
                Image(systemName: tab.icon).font(.system(size: 18, weight: .medium)).frame(width: 26)
                Text(tab.title).font(.system(size: 17, weight: isActive ? .semibold : .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 {
                    Text("\(min(count, 99))").font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(Color(uiColor: Theme.hex("2A1B00")))
                        .padding(.horizontal, 7).frame(minWidth: 24, minHeight: 24).background(Color(uiColor: Theme.hex("FFC15E")), in: Capsule())
                }
            }
            .padding(.horizontal, 17).frame(height: 52)
            .background { if isActive { Capsule().fill(Theme.accent) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isActive ? .isSelected : [])
    }
    private func close() { if !isPermanent { router.isMenuOpen = false } }
}

/// Schuift het menu van links over de pagina, met de knop of door vanaf de rand te vegen.
struct MenuDrawer: View {
    let dashboard: DashboardModel
    @Environment(Router.self) private var router
    @GestureState private var drag: CGFloat = 0
    private let width: CGFloat = 308

    var body: some View {
        let isOpen = router.isMenuOpen
        let shown = min(max(isOpen ? width + min(drag, 0) : max(drag, 0) * 1.15, 0), width)
        ZStack(alignment: .leading) {
            if shown > 0 {
                Color.black.opacity(0.62 * shown / width).ignoresSafeArea().onTapGesture { router.isMenuOpen = false }.accessibilityLabel("Sluit menu").accessibilityAddTraits(.isButton)
            }
            if shown > 0 { SideMenu(dashboard: dashboard).frame(width: width).offset(x: shown - width) }
            if !isOpen && router.roots.contains(router.tab) {
                Color.clear.frame(width: 16).contentShape(Rectangle()).accessibilityHidden(true)
                    .gesture(slide)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .simultaneousGesture(isOpen ? slide : nil)
        .animation(.snappy(duration: 0.3), value: isOpen)
        .animation(drag == 0 ? .snappy(duration: 0.25) : nil, value: drag)
        .accessibilityAction(.escape) { router.isMenuOpen = false }
    }
    private var slide: some Gesture {
        DragGesture(minimumDistance: 8).updating($drag) { value, state, _ in if abs(value.translation.width) > abs(value.translation.height) || state != 0 { state = value.translation.width } }
            .onEnded { value in
                let end = value.predictedEndTranslation.width
                if router.isMenuOpen { if end < -90 { router.isMenuOpen = false } } else if end > 90 { router.isMenuOpen = true }
            }
    }
}

struct MenuEditor: View {
    @AppStorage(MenuLayout.key) private var text = ""
    @Environment(\.dismiss) private var dismiss
    private var layout: MenuLayout { MenuLayout(text) }
    private func change(_ edit: (inout MenuLayout) -> Void) { var l = layout; edit(&l); withAnimation { text = l.text } }

    var body: some View {
        List {
            Section {
                ForEach(layout.bar) { tab in
                    row(tab, "minus.circle.fill", .red, "Haal \(tab.title) uit de menubalk", isOff: layout.bar.count < 2) { change { l in l.bar.removeAll { $0 == tab }; l.side.insert(tab, at: 0) } }
                }
                .onMove { from, to in change { $0.bar.move(fromOffsets: from, toOffset: to) } }
            } header: { Text("In de menubalk") } footer: { Text("Kies er hooguit vijf. Sleep aan de streepjes om de volgorde te veranderen.") }
            Section {
                ForEach(layout.side) { tab in
                    row(tab, "plus.circle.fill", .green, "Zet \(tab.title) in de menubalk", isOff: layout.bar.count >= MenuLayout.limit) { change { l in l.side.removeAll { $0 == tab }; l.bar.append(tab) } }
                }
                .onMove { from, to in change { $0.side.move(fromOffsets: from, toOffset: to) } }
            } header: { Text("Alleen in het zijmenu") } footer: { Text(layout.bar.count >= MenuLayout.limit ? "De menubalk is vol. Haal er eerst een weg om een andere toe te voegen." : "") }
            Button("Zet alles terug") { withAnimation { text = "" } }
        }
        .environment(\.editMode, .constant(.active))
        .pageTitle("Menu aanpassen").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gereed") { dismiss() } } }
    }
    private func row(_ tab: AppTab, _ icon: String, _ color: Color, _ label: String, isOff: Bool, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: action) { Image(systemName: icon).font(.title3).foregroundStyle(isOff ? Color.gray : color) }.buttonStyle(.borderless).disabled(isOff).accessibilityLabel(label)
            RowLabel(tab.title, systemImage: tab.icon)
        }
    }
}

struct ThemeView: View {
    @State private var theme = Theme.shared
    var body: some View {
        List {
            Section("Thema") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 16) {
                    ForEach(Theme.Preset.allCases) { preset in
                        let isOn = theme.preset == preset
                        Button { withAnimation { theme.preset = preset } } label: {
                            VStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: Theme.sample(preset, theme.own), startPoint: .top, endPoint: .bottom)).frame(height: 78)
                                    .overlay { if isOn { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white) } }
                                    .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(isOn ? Color.primary : Theme.line, lineWidth: isOn ? 2 : 1) }
                                Text(preset.title).font(.subheadline.weight(isOn ? .semibold : .regular)).foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
                if theme.preset == .own {
                    ColorPicker("Kies je kleur", selection: Binding(get: { Color(uiColor: Theme.hex(theme.own)) }, set: { theme.own = $0.hexText }), supportsOpacity: false)
                }
            }
            Section("Weergave") {
                Picker("Weergave", selection: $theme.mode) { ForEach(Theme.Mode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline).labelsHidden()
            }
            Section {
                OwnerName()
            } header: { Text("Begroeting") } footer: { Text("Deze naam staat boven aan Start.") }
        }
        .pageTitle("Kleuren en weergave")
    }
}
private struct OwnerName: View {
    @AppStorage("ownerName") private var name = ""
    var body: some View { TextField("Je naam", text: $name).textContentType(.givenName) }
}
extension Color {
    var hexText: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func part(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(r), part(g), part(b))
    }
}

// MARK: Pagina's in leven houden

/// Houdt elk geopend onderdeel in het geheugen, zodat je terugkomt waar je was. Alleen het zichtbare onderdeel werkt door.
struct PageHost: UIViewControllerRepresentable {
    let tab: AppTab
    let restarts: [AppTab: Int]
    let bottom: CGFloat
    let page: (AppTab) -> AnyView

    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ host: Host, context: Context) {
        host.show(tab, count: restarts[tab, default: 0], bottom: bottom, page: page)
    }

    final class Host: UIViewController {
        private var pages: [AppTab: UIHostingController<AnyView>] = [:]
        private var counts: [AppTab: Int] = [:]
        private var current: AppTab?
        override func viewDidLoad() { super.viewDidLoad(); view.backgroundColor = .clear }

        func show(_ tab: AppTab, count: Int, bottom: CGFloat, page: (AppTab) -> AnyView) {
            // Opnieuw tikken op een knop begint dat onderdeel opnieuw.
            if counts[tab] != count, let old = pages.removeValue(forKey: tab) { if current == tab { detach(old); current = nil } }
            counts[tab] = count
            let next: UIHostingController<AnyView>
            if let known = pages[tab] { next = known; known.rootView = page(tab) } else {
                next = UIHostingController(rootView: page(tab))
                next.view.backgroundColor = .clear
                pages[tab] = next
            }
            if next.additionalSafeAreaInsets.bottom != bottom { next.additionalSafeAreaInsets.bottom = bottom }
            guard current != tab else { return }
            if let current, let old = pages[current] { detach(old) }
            current = tab
            addChild(next)
            next.view.frame = view.bounds
            next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(next.view)
            next.didMove(toParent: self)
        }
        private func detach(_ old: UIViewController) { old.willMove(toParent: nil); old.view.removeFromSuperview(); old.removeFromParent() }
    }
}
