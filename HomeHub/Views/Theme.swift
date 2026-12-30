import SwiftUI

/// De kleuren van de app. Kies in Beheer een thema of een eigen kleur.
@Observable
final class Theme: @unchecked Sendable {
    enum Preset: String, CaseIterable, Identifiable {
        case blue, midnight, purple, emerald, orange, own
        var id: String { rawValue }
        var title: String {
            switch self {
            case .blue: return "Diepblauw"
            case .midnight: return "Middernacht"
            case .purple: return "Paars"
            case .emerald: return "Smaragd"
            case .orange: return "Oranje"
            case .own: return "Eigen kleur"
            }
        }
    }
    enum Mode: String, CaseIterable, Identifiable {
        case dark = "Donker", light = "Licht", automatic = "Automatisch"
        var id: String { rawValue }
        var scheme: ColorScheme? { self == .dark ? .dark : self == .light ? .light : nil }
    }
    static let shared = Theme()
    static let presetKey = "themePreset", ownKey = "themeOwn", modeKey = "themeMode"

    var preset: Preset { didSet { UserDefaults.standard.set(preset.rawValue, forKey: Self.presetKey) } }
    var own: String { didSet { UserDefaults.standard.set(own, forKey: Self.ownKey) } }
    var mode: Mode { didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) } }

    private init() {
        let d = UserDefaults.standard
        preset = Preset(rawValue: d.string(forKey: Self.presetKey) ?? "") ?? .blue
        own = d.string(forKey: Self.ownKey) ?? "#2F6BFF"
        mode = Mode(rawValue: d.string(forKey: Self.modeKey) ?? "") ?? .dark
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let text = env["HOMEHUB_THEME"], let p = Preset(rawValue: text) { preset = p }
        if env["HOMEHUB_LIGHT"] != nil { mode = .light }
        #endif
    }
    /// Na het terugzetten van een reservekopie.
    func reload() {
        let d = UserDefaults.standard
        preset = Preset(rawValue: d.string(forKey: Self.presetKey) ?? "") ?? .blue
        own = d.string(forKey: Self.ownKey) ?? "#2F6BFF"
        mode = Mode(rawValue: d.string(forKey: Self.modeKey) ?? "") ?? .dark
    }

    // MARK: Kleuren

    private struct Palette { let accent, middle, end, page, card, raised, bar, link: UIColor }
    static func hex(_ text: String) -> UIColor {
        let v = UInt32(text.replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0x2F6BFF
        return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    private static func palette(_ preset: Preset, _ own: String) -> Palette {
        switch preset {
        case .blue: return Palette(accent: hex("2F6BFF"), middle: hex("1230A8"), end: hex("0A1650"), page: hex("050A1C"), card: hex("0F1838"), raised: hex("1A2A66"), bar: hex("182452"), link: hex("8DB6FF"))
        case .midnight: return Palette(accent: hex("3D6BE0"), middle: hex("16234F"), end: hex("070C1E"), page: hex("000207"), card: hex("0B1022"), raised: hex("16204A"), bar: hex("111936"), link: hex("9DB9FF"))
        case .purple: return derived(hex("7A4DFF"))
        case .emerald: return derived(hex("0B8F6C"))
        case .orange: return derived(hex("D9541E"))
        case .own: return derived(hex(own))
        }
    }
    /// Maakt bij één kleur alle tinten, met dezelfde verhoudingen als Diepblauw.
    private static func derived(_ color: UIColor) -> Palette {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let strength = min(s * 1.25, 1)
        func tint(_ s: CGFloat, _ b: CGFloat) -> UIColor { UIColor(hue: h, saturation: s * strength, brightness: b, alpha: 1) }
        // Witte tekst moet op de kleur leesbaar blijven.
        let accent = UIColor(hue: h, saturation: s, brightness: min(b, h > 0.08 && h < 0.5 ? 0.62 : 0.95), alpha: 1)
        return Palette(accent: accent, middle: tint(0.88, 0.52), end: tint(0.86, 0.28), page: tint(0.80, 0.10), card: tint(0.70, 0.20), raised: tint(0.72, 0.38), bar: tint(0.68, 0.30), link: tint(0.42, 1))
    }
    private static var now: Palette { palette(shared.preset, shared.own) }
    private static func adaptive(_ dark: UIColor, _ light: UIColor) -> Color { Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light }) }

    static var accent: Color { Color(uiColor: now.accent) }
    static var tint: Color { let p = now; return adaptive(p.link, p.accent) }
    static var page: Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let p = now
        p.accent.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return adaptive(p.page, UIColor(hue: h, saturation: 0.05 * min(s * 1.25, 1), brightness: 0.97, alpha: 1))
    }
    static var card: Color { adaptive(now.card, .white) }
    static var raised: Color { let p = now; return adaptive(p.raised, p.link.withAlphaComponent(0.28)) }
    static var bar: Color { Color(uiColor: now.bar) }
    static var line: Color { adaptive(UIColor.white.withAlphaComponent(0.1), UIColor.black.withAlphaComponent(0.06)) }
    static var muted: Color { adaptive(hex("B4C2EA"), hex("55617F")) }
    static var barBlue: Color { let p = now; return adaptive(shared.preset == .blue || shared.preset == .midnight ? hex("6FA8FF") : p.link, p.accent) }
    static let good = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? hex("5BE8A8") : hex("14895A") })
    static let warm = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? hex("FFC15E") : hex("B86A00") })

    static func header(strong: Bool = false) -> LinearGradient {
        let p = now
        let start = strong ? p.accent : mix(p.accent, p.middle, 0.25)
        return LinearGradient(stops: [.init(color: Color(uiColor: start), location: 0), .init(color: Color(uiColor: p.middle), location: 0.5), .init(color: Color(uiColor: p.end), location: 1)],
                              startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.75, y: 1))
    }
    static var menu: LinearGradient {
        let p = now
        return LinearGradient(colors: [Color(uiColor: mix(p.middle, p.raised, 0.4)), Color(uiColor: mix(p.end, p.raised, 0.2)), Color(uiColor: p.card)], startPoint: .topLeading, endPoint: .bottom)
    }
    private static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1); b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
    static func sample(_ preset: Preset, _ own: String) -> [Color] { let p = palette(preset, own); return [Color(uiColor: p.accent), Color(uiColor: p.middle), Color(uiColor: p.end)] }
}

// MARK: Achtergrond, glas en kaarten

/// Paginakleur met bovenaan een zachte gloed.
struct PageBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack(alignment: .top) {
            Theme.page
            LinearGradient(colors: [Theme.accent.opacity(scheme == .dark ? 0.38 : 0.16), .clear], startPoint: .top, endPoint: .bottom).frame(height: 260)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Titel plus de achtergrond van de app, voor alle schermen.
    func pageTitle(_ title: String) -> some View {
        navigationTitle(title).scrollContentBackground(.hidden).background { PageBackground() }
    }
    /// Glas van iOS 26, of het matglas van oudere versies.
    @ViewBuilder func glass<S: InsettableShape>(_ shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(tint.map { Glass.regular.tint($0).interactive() } ?? Glass.regular.interactive(), in: shape)
        } else {
            background(tint ?? .clear, in: shape).background(.ultraThinMaterial, in: shape).overlay { shape.strokeBorder(.white.opacity(0.2)) }
        }
    }
    func card(_ radius: CGFloat = 24, highlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(highlighted ? Theme.raised : Theme.card, in: shape).overlay { shape.strokeBorder(Theme.line) }
    }
}

/// Lijsten en formulieren in de kleuren van de app.
struct List<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    init<Data: RandomAccessCollection, Row: View>(_ data: Data, @ViewBuilder row: @escaping (Data.Element) -> Row) where Data.Element: Identifiable, Content == ForEach<Data, Data.Element.ID, Row> {
        content = ForEach(data) { row($0) }
    }
    var body: some View { SwiftUI.List { content.listRowBackground(Theme.card) }.scrollContentBackground(.hidden) }
}
struct Form<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { SwiftUI.Form { content.listRowBackground(Theme.card) }.scrollContentBackground(.hidden) }
}

struct ThinBar: View {
    let fraction: Double
    var color: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.13))
                Capsule().fill(color).opacity(fraction > 0 ? 1 : 0).frame(width: max(geo.size.width * min(max(fraction, 0), 1), 7))
            }
        }
        .frame(height: 7).accessibilityHidden(true).animation(.easeOut(duration: 0.5), value: fraction)
    }
}

/// Knop met tekst in de kleur van het thema.
struct PillButton: ButtonStyle {
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 17).frame(minHeight: 44).background(color ?? Theme.accent, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.45)
    }
}

// MARK: Hoofdpagina's

/// Ronde glazen knop in de kop.
struct HeaderButton: View {
    let title: String
    let icon: String
    var hasNews = false
    let action: () -> Void
    init(_ title: String, _ icon: String, hasNews: Bool = false, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.hasNews = hasNews; self.action = action }
    var body: some View { Button(action: action) { HeaderIcon(icon: icon, hasNews: hasNews) }.buttonStyle(.plain).accessibilityLabel(hasNews ? "\(title), nieuw" : title) }
}
struct HeaderIcon: View {
    let icon: String
    var hasNews = false
    var body: some View {
        Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(.white).frame(width: 46, height: 46)
            .background(.white.opacity(0.1), in: Circle()).glass(Circle())
            .overlay(alignment: .topTrailing) { if hasNews { Circle().fill(Color(uiColor: Theme.hex("FFC15E"))).frame(width: 10, height: 10).offset(x: -9, y: 9) } }
            .contentShape(Circle())
    }
}

/// Laat een gewone knop eruitzien als een knop in de kop.
struct HeaderLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.icon.font(.system(size: 18, weight: .medium)).foregroundStyle(.white).frame(width: 46, height: 46).background(.white.opacity(0.1), in: Circle()).glass(Circle()).contentShape(Circle()) }
}

/// Opbouw van elk onderdeel: verloopkop met titel, daaronder de inhoud.
struct MainPage<Buttons: View, Top: View, Content: View>: View {
    let tab: AppTab
    let title: String
    var subtitle = ""
    /// Kleur van het bolletje voor de ondertitel.
    var status: Color?
    var strong = false
    /// Hoeveel van de eerste inhoud nog over de kop heen valt.
    var overlap: CGFloat = 0
    @Environment(\.hasSidebar) private var isWide
    @ViewBuilder let buttons: Buttons
    @ViewBuilder let top: Top
    @ViewBuilder let content: Content
    @State private var isScrolled = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 10) { MenuButton(); Spacer(); buttons }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.system(size: 33, weight: .bold)).tracking(-0.7).lineLimit(2).minimumScaleFactor(0.75).accessibilityAddTraits(.isHeader)
                        if !subtitle.isEmpty {
                            HStack(spacing: 8) {
                                if let status { Circle().fill(status).frame(width: 8, height: 8) }
                                Text(subtitle).font(.system(size: 15)).opacity(0.88)
                            }
                        }
                    }
                    top
                }
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, overlap > 0 ? overlap : 22)
                .background {
                    // Loopt ver naar boven door, zodat er geen rand ontstaat als je de pagina omlaag trekt.
                    ZStack(alignment: .bottom) {
                        Theme.header(strong: strong).padding(.top, -70)
                        Theme.sample(Theme.shared.preset, Theme.shared.own)[0].opacity(strong ? 1 : 0).frame(height: 0)
                    }
                    .clipShape(HeaderShape())
                }
                VStack(alignment: .leading, spacing: 22) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.top, (overlap > 0 ? (isWide ? 22 : 10) : 18) - overlap).padding(.bottom, 24)
            }
        }
        .background(alignment: .top) { Theme.page.ignoresSafeArea() }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 60 } action: { _, new in isScrolled = new }
        // Houdt de klok leesbaar als je door de pagina schuift.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(isScrolled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.clear), ignoresSafeAreaEdges: .top).animation(.easeOut(duration: 0.2), value: isScrolled) }
        .toolbar(.hidden, for: .navigationBar)
        .rootPage(tab)
    }
}
extension MainPage where Top == EmptyView {
    init(tab: AppTab, title: String, subtitle: String = "", status: Color? = nil, @ViewBuilder buttons: () -> Buttons, @ViewBuilder content: () -> Content) {
        self.init(tab: tab, title: title, subtitle: subtitle, status: status, buttons: buttons, top: { EmptyView() }, content: content)
    }
}
/// Ronde onderhoeken, en naar boven toe open.
private struct HeaderShape: Shape {
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous).path(in: CGRect(x: rect.minX, y: rect.minY - 1200, width: rect.width, height: rect.height + 1200))
    }
}

struct MenuButton: View {
    @Environment(Router.self) private var router
    @Environment(\.hasSidebar) private var hasSidebar
    var body: some View { if !hasSidebar { HeaderButton("Menu", "line.3.horizontal.decrease") { router.isMenuOpen = true } } }
}
extension EnvironmentValues {
    /// Op een iPad staat het menu altijd links in beeld.
    @Entry var hasSidebar = false
    @Entry var isInCard = false
    /// Of het zoekveld van een onderdeel in beeld is.
    @Entry var showsTopSearch = false
}
extension View {
    /// Op het beginscherm van een onderdeel kun je het zijmenu opentrekken.
    func rootPage(_ tab: AppTab) -> some View { modifier(RootPage(tab: tab)) }
}
private struct RootPage: ViewModifier {
    let tab: AppTab
    @Environment(Router.self) private var router
    func body(content: Content) -> some View {
        content.onAppear { router.roots.insert(tab) }.onDisappear { router.roots.remove(tab) }
    }
}

/// Groep rijen op een kaart, met scheidingslijnen.
struct CardSection<Content: View>: View {
    let title: String?
    var footer: String?
    let content: Content
    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.footer = footer; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { PanelTitle(title) }
            VStack(spacing: 0) {
                Group(subviews: content) { parts in
                    ForEach(parts) { part in
                        part.frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).padding(.horizontal, 15).padding(.vertical, 10)
                        if part.id != parts.last?.id { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 59) }
                    }
                }
            }
            .buttonStyle(.plain).environment(\.isInCard, true).card()
            if let footer { Text(footer).font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 6) }
        }
    }
}
struct PanelTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).font(.system(size: 20, weight: .semibold)).tracking(-0.3).accessibilityAddTraits(.isHeader) }
}

/// Zoekveld in de pagina zelf.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var focusesDirectly = false
    @FocusState private var isFocused: Bool
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            TextField(prompt, text: $text).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search).focused($isFocused)
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }.buttonStyle(.plain).accessibilityLabel("Wis zoektekst") }
        }
        .padding(.horizontal, 16).frame(height: 48).card()
        .onAppear { if focusesDirectly { isFocused = true } }
    }
}

extension View {
    /// Zoekveld dat bovenaan blijft staan. Dat van iOS komt onderin en valt dan achter de menubalk.
    func topSearch(_ text: Binding<String>, _ prompt: String) -> some View { modifier(TopSearch(text: text, prompt: prompt)) }
}
private struct TopSearch: ViewModifier {
    @Binding var text: String
    let prompt: String
    @Environment(\.showsTopSearch) private var isShown
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) { if isShown || !text.isEmpty { SearchField(prompt: prompt, text: $text, focusesDirectly: isShown).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4) } }
            .onChange(of: isShown) { _, shown in if !shown { text = "" } }
    }
}

/// Rij keuzes naast elkaar, zoals Alles, Actief en Gestopt.
struct ChoiceBar<Value: Hashable>: View {
    let choices: [(Value, String)]
    @Binding var selection: Value
    var onHeader = true
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(choices, id: \.0) { value, title in
                    let isOn = value == selection
                    Button { withAnimation(.snappy) { selection = value } } label: {
                        Text(title).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 16).frame(height: 40)
                            .foregroundStyle(isOn ? (onHeader ? Color(uiColor: Theme.hex("0A1650")) : .white) : onHeader ? .white : .primary)
                            .background(isOn ? (onHeader ? AnyShapeStyle(Color(uiColor: Theme.hex("F3F6FF"))) : AnyShapeStyle(Theme.accent)) : AnyShapeStyle(onHeader ? Color.white.opacity(0.14) : Theme.card), in: Capsule())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
    }
}
