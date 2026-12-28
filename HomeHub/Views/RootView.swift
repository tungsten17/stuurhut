import SwiftUI

struct RootView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var store = store
        @Bindable var router = router
        TabView(selection: $router.tab) {
            StartView().tabItem { Label("Start", systemImage: "gauge.with.dots.needle.50percent") }.tag(AppTab.start)
            DockerView().tabItem { Label("Docker", systemImage: "shippingbox") }.badge(store.updatable.count).tag(AppTab.docker)
            MediaView().tabItem { Label("Media", systemImage: "play.rectangle.on.rectangle") }.tag(AppTab.media)
            HomeAssistantView().tabItem { Label("Thuis", systemImage: "house") }.tag(AppTab.home)
            MoreView().tabItem { Label("Beheer", systemImage: "slider.horizontal.3") }.badge(store.unread?.total ?? 0).tag(AppTab.manage)
        }
        .alert(item: $store.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .task {
            await store.loadSystem()
            await store.loadContainers()
            await store.loadContainerExtras()
        }
        .task { await poll(every: 60) { await store.loadUnread() } }
    }
}

/// Herhaalt iets zolang het scherm open is.
@MainActor
func poll(every seconds: Double, _ work: @MainActor () async -> Void) async {
    while !Task.isCancelled {
        await work()
        try? await Task.sleep(for: .seconds(seconds))
    }
}

struct ConnectionBanner: View {
    @Environment(ServerStore.self) private var store
    @Environment(Connector.self) private var connector
    var body: some View {
        if let message = store.connectionError {
            VStack(alignment: .leading, spacing: 10) {
                Label(message, systemImage: "wifi.exclamationmark").font(.subheadline)
                Button("Opnieuw verbinden") { Task { await connector.reconnect() } }.font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// Lopende actie of status, altijd met tekst en niet alleen met kleur.
struct StateBadge: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct UsageBar: View {
    let fraction: Double
    var color: Color { fraction > 0.92 ? .red : fraction > 0.8 ? .orange : .accentColor }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(color).frame(width: max(geo.size.width * min(max(fraction, 0), 1), 4))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Gebruik")
        .accessibilityValue(Format.percent(fraction * 100))
    }
}

struct ContainerIcon: View {
    let name: String
    let url: String?
    var size: CGFloat = 36
    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.accentColor.opacity(0.14))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
        .accessibilityHidden(true)
    }
}
