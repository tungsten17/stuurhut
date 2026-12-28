import CryptoKit
import SwiftUI

// MARK: Iconen van containers

/// Haalt iconen op en bewaart ze in het geheugen en op de iPhone, zodat ze ook zonder internet verschijnen.
actor IconCache {
    static let shared = IconCache()
    private let memory = NSCache<NSURL, UIImage>()
    private var running: [URL: Task<UIImage?, Never>] = [:]
    private let folder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("iconen")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    func first(of urls: [URL]) async -> UIImage? {
        for url in urls { if let image = await image(url) { return image } }
        return nil
    }

    private func image(_ url: URL) async -> UIImage? {
        if let hit = memory.object(forKey: url as NSURL) { return hit }
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name)
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            memory.setObject(image, forKey: url as NSURL)
            return image
        }
        if let task = running[url] { return await task.value }
        // Rechtstreeks via internet, dus niet via de Tailscale-verbinding met de server.
        let task = Task<UIImage?, Never> {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
                  let full = UIImage(data: data) else { return nil }
            let image = await full.byPreparingThumbnail(ofSize: Self.fit(full.size, 256)) ?? full
            try? image.pngData()?.write(to: file, options: .atomic)
            return image
        }
        running[url] = task
        let image = await task.value
        running[url] = nil
        if let image { memory.setObject(image, forKey: url as NSURL) }
        return image
    }
    private static func fit(_ size: CGSize, _ limit: CGFloat) -> CGSize {
        let scale = min(1, limit / max(size.width, size.height, 1))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

struct ContainerIcon: View {
    let container: Container
    var size: CGFloat = 40
    @Environment(ServerStore.self) private var store
    @State private var image: UIImage?

    private var urls: [URL] { AppIcons.urls(for: container, apiURL: store.extras[container.apiID]?.iconUrl) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)
        ZStack {
            if let image {
                shape.fill(Color("IconTile"))
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit().padding(size * 0.15)
            } else {
                shape.fill(Color(red: 0, green: 0.43, blue: 0.46).gradient)
                Image(systemName: AppIcons.symbol(for: container)).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
        .task(id: urls) { if let found = await IconCache.shared.first(of: urls) { image = found } }
        .accessibilityHidden(true)
    }
}

// MARK: Rijen zoals in de iOS-instellingen

struct RowLabel: View {
    let title: String
    let icon: String
    var isDestructive = false
    var opensPage = false
    init(_ title: String, systemImage: String, isDestructive: Bool = false, opensPage: Bool = false) {
        self.title = title
        icon = systemImage
        self.isDestructive = isDestructive
        self.opensPage = opensPage
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background((isDestructive ? Color.red : Self.color(icon)).gradient, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .accessibilityHidden(true)
            Text(title).foregroundStyle(isDestructive ? Color.red : Color.primary)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            if opensPage {
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel)).accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    /// Vaste kleur per soort onderwerp, zodat je een rij snel terugvindt.
    static func color(_ icon: String) -> Color {
        let name = icon.split(separator: ".").first.map(String.init) ?? icon
        switch name {
        case "gearshape", "gear", "wrench", "terminal", "cpu", "cable", "tag", "slider", "text", "list", "menubar", "power": return .gray
        case "internaldrive", "externaldrive", "folder", "network", "globe", "puzzlepiece", "display", "link", "square", "magnifyingglass": return .blue
        case "stethoscope", "bell", "thermometer", "arrow", "exclamationmark": return icon.contains("up") || icon.contains("triangle") || icon.contains("down") ? .orange : .red
        case "lock", "key", "checkmark", "bolt", "battery": return .green
        case "wand", "paintbrush", "theatermasks", "waveform", "play": return .purple
        case "doc", "calendar", "clock", "printer": return .indigo
        case "person", "lightbulb": return .orange
        default: return .accentColor
        }
    }
}

extension View {
    /// Vlak met ronde hoeken, gelijk voor alle kaarten.
    func card(_ radius: CGFloat = 22) -> some View {
        background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Ronde actieknop met tekst eronder, zoals bij een contact op de iPhone.
struct ActionTile: View {
    let title: String
    let icon: String
    var color = Color.accentColor
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(height: 24)
                Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 66)
            .card(18)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}
struct PressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(isEnabled ? 1 : 0.4)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}
