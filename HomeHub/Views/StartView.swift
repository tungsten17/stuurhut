import SwiftUI

struct StartView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(Connector.self) private var connector
    @State private var web: WebTarget?
    @State private var gui: GUITask?
    @State private var showScanner = false
    @State private var showLabels = false
    @State private var torrents: [Torrent] = []
    @State private var status = HomeStatus()
    @State private var search = ""
    @State private var showDocuments = false
    @State private var showCameras = false
    @State private var editsLayout = false
    @AppStorage("startLayout") private var layoutText = ""
    private var layout: StartLayout { StartLayout.load(layoutText) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ConnectionBanner()
                    BridgePanel()
                    ForEach(layout.visible, id: \.self) { part in
                        switch part {
                        case .actions: actions
                        case .attention: attention
                        case .parcels: ParcelsPanel(parcels: status.parcels)
                        case .backups: BackupsPanel(backups: status.backups)
                        case .documents: RecentDocumentsPanel { showDocuments = true }
                        case .apps: apps.id("apps")
                        case .downloads: downloads
                        }
                    }
                }
                .padding()
            }
            #if DEBUG
            .task { if ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] == "startapps" { try? await Task.sleep(for: .seconds(5)); scroll.scrollTo("apps", anchor: .top) } }
            #endif
            }
            .background(Color(.systemGroupedBackground))
            .overlay { if !search.trimmingCharacters(in: .whitespaces).isEmpty { GlobalResults(search: search) } }
            .navigationTitle(store.config.name)
            .searchable(text: $search, prompt: "Zoek overal")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { editsLayout = true } label: { Label("Start aanpassen", systemImage: "slider.horizontal.3") } } }
            .sheet(isPresented: $editsLayout) {
                NavigationStack { LayoutEditor(layout: Binding(get: { layout }, set: { layoutText = $0.text })) }.lockable()
            }
            .navigationDestination(isPresented: $showDocuments) { DocumentsView() }
            .navigationDestination(isPresented: $showCameras) { CamerasView() }
            .task(id: services.homeAssistantURL) { await poll(every: 300) { await status.load(store, services) } }
            .refreshable { await refresh() }
            #if DEBUG
            .onAppear { if ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] == "tabweb" { web = WebTarget(title: "sonarr", url: URL(string: "http://127.0.0.1:8989")!) } }
            #endif
            .navigationDestination(item: $web) { WebScreen(target: $0) }
            .navigationDestination(item: $gui) { GUIScreen(task: $0) }
            .sheet(isPresented: $showScanner) { NavigationStack { DocumentsView(startsScanning: true, showsClose: true) }.lockable() }
            .navigationDestination(isPresented: $showLabels) { LabelsView() }
            .task { await poll(every: 3) { await store.loadMetrics() } }
            .task {
                await poll(every: 20) {
                    await store.loadTemperatures()
                    await store.loadArray()
                    await store.loadContainers()
                }
            }
            .task(id: services.baseURL(.qbittorrent, store)) {
                guard let client = services.qbittorrent(store) else { torrents = []; return }
                await poll(every: 6) { if let list = try? await client.torrents() { torrents = list } }
            }
        }
    }

    private func refresh() async {
        await connector.reconnect()
        await store.loadSystem()
        await store.loadMetrics()
        await store.loadArray()
        await store.loadContainers()
        await store.loadContainerExtras()
        await status.load(store, services)
    }

    private var actions: some View {
        HStack(alignment: .top, spacing: 10) {
            QuickAction(title: "Scannen", icon: "doc.viewfinder", color: .indigo) { showScanner = true }
            QuickAction(title: "Label", icon: "printer.fill", color: .orange) { showLabels = true }
            QuickAction(title: "Archief", icon: "doc.on.doc.fill", color: .blue) { showDocuments = true }
            if services.isConfigured(.homeAssistant) { QuickAction(title: "Camera's", icon: "video.fill", color: .green) { showCameras = true } }
            QuickAction(title: "Terminal", icon: "terminal.fill", color: .gray) { gui = .terminal }
        }
    }

    @ViewBuilder private var attention: some View {
        let stopped = store.containers.filter { $0.autoStart && !$0.isRunning && !$0.isPaused }
        let unhealthy = store.containers.filter(\.isUnhealthy)
        let disks = store.array.map { ($0.disks + $0.caches).filter { $0.isPresent && !$0.isHealthy } } ?? []
        let unread = store.unread.map { $0.warning + $0.alert } ?? 0
        if !store.updatable.isEmpty || !stopped.isEmpty || !unhealthy.isEmpty || !disks.isEmpty || unread > 0 {
            VStack(alignment: .leading, spacing: 10) {
                Text("Aandacht nodig").font(.title3.weight(.semibold))
                VStack(spacing: 0) {
                    ForEach(disks) { disk in row("Schijf \(disk.name ?? "") heeft een probleem", "externaldrive.badge.exclamationmark", .red) { router.tab = .manage } }
                    ForEach(unhealthy) { c in row("\(c.name) werkt niet goed", "exclamationmark.triangle", .red) { router.tab = .docker } }
                    ForEach(stopped) { c in row("\(c.name) is gestopt", "stop.circle", .orange) { router.tab = .docker } }
                    if unread > 0 { row(unread == 1 ? "1 waarschuwing van Unraid" : "\(unread) waarschuwingen van Unraid", "bell", .orange) { router.tab = .manage } }
                    if !store.updatable.isEmpty {
                        row(store.updatable.count == 1 ? "Update voor \(store.updatable[0].name)" : "\(store.updatable.count) container-updates", "arrow.down.circle", .accentColor) { router.tab = .docker }
                    }
                }
                .card()
            }
        }
    }

    private func row(_ text: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 24)
                Text(text).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var downloads: some View {
        let active = torrents.filter(\.isDownloading)
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Downloads").font(.title3.weight(.semibold))
                    Spacer()
                    Button("Alles") { router.mediaSection = .downloads; router.tab = .media }.font(.subheadline)
                }
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(active.prefix(3)) { TorrentRow(torrent: $0) }
                }
                .padding(14)
                .card()
            }
        }
    }

    @ViewBuilder private var apps: some View {
        if !store.webApps.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Apps").font(.title3.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 18) {
                    ForEach(layout.arrange(store.webApps, name: \.name)) { c in
                        Button {
                            if let url = store.webURL(for: c) { web = WebTarget(title: c.name, url: url) }
                        } label: {
                            VStack(spacing: 6) {
                                ContainerIcon(container: c, size: 62)
                                Text(c.name).font(.caption).lineLimit(1).foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PressStyle())
                        .contextMenu {
                            Button { var l = layout; l.toggleFavorite(c.name); layoutText = l.text } label: {
                                layout.favorites.contains(c.name) ? Label("Verwijder uit favorieten", systemImage: "star.slash") : Label("Maak favoriet", systemImage: "star")
                            }
                            Button { var l = layout; l.toggleHidden(c.name); layoutText = l.text } label: { Label("Verberg op Start", systemImage: "eye.slash") }
                            if let url = store.webURL(for: c) {
                                Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
                                Button { UIPasteboard.general.string = url.absoluteString } label: { Label("Kopieer adres", systemImage: "doc.on.doc") }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct QuickAction: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(color.gradient, in: Circle())
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .card(20)
        }
        .buttonStyle(PressStyle())
    }
}

/// Het instrumentenpaneel van de server.
struct BridgePanel: View {
    @Environment(ServerStore.self) private var store
    private let ink = Color(red: 0.93, green: 0.97, blue: 0.96)

    var body: some View {
        let metrics = store.metrics
        let size = store.array?.capacity.kilobytes
        let used = size.flatMap { $0.total.value > 0 ? $0.used.value / $0.total.value : nil }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Label(connection.0, systemImage: connection.1).font(.subheadline.weight(.medium))
                Spacer()
                if let up = Format.uptime(since: store.system?.os?.uptime) { Text("\(up) aan").font(.caption).opacity(0.75) }
            }
            HStack(spacing: 14) {
                Gauge(title: "Processor", fraction: metrics?.cpu.map { $0.percentTotal / 100 })
                Gauge(title: "Geheugen", fraction: metrics?.memory.map { $0.percentTotal / 100 })
                Gauge(title: "Array", fraction: used)
            }
            HStack {
                fact("thermometer.medium", store.processorTemperature.map { "\(Int($0.current.value.rounded())) \($0.current.unit == "FAHRENHEIT" ? "°F" : "°C")" })
                Spacer()
                fact("arrow.down", metrics?.uplink.map { "\(Format.bytes($0.rxSec))/s" })
                Spacer()
                fact("arrow.up", metrics?.uplink.map { "\(Format.bytes($0.txSec))/s" })
                Spacer()
                fact("internaldrive", size.map { "\(Format.kilobytes($0.free.value)) vrij" })
            }
            .font(.caption)
        }
        .foregroundStyle(ink)
        .padding(18)
        .background {
            MeshGradient(width: 3, height: 3,
                         points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                         colors: [Color(red: 0.02, green: 0.30, blue: 0.36), Color(red: 0.02, green: 0.24, blue: 0.32), Color(red: 0.05, green: 0.17, blue: 0.33),
                                  Color(red: 0.02, green: 0.25, blue: 0.28), Color(red: 0.03, green: 0.34, blue: 0.38), Color(red: 0.05, green: 0.20, blue: 0.34),
                                  Color(red: 0.02, green: 0.15, blue: 0.20), Color(red: 0.02, green: 0.19, blue: 0.24), Color(red: 0.04, green: 0.13, blue: 0.25)])
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .environment(\.colorScheme, .dark)
    }

    private var connection: (String, String) {
        guard let address = store.address else { return (store.connectionError == nil ? "Verbinden…" : "Niet verbonden", "wifi.slash") }
        switch ServerConfig.kind(of: address) {
        case .lan: return ("Thuisnetwerk", "house.fill")
        case .tailscale: return ("Tailscale", "lock.shield.fill")
        case .internet: return ("Internet", "globe")
        }
    }

    private func fact(_ icon: String, _ text: String?) -> some View {
        HStack(spacing: 4) { Image(systemName: icon).opacity(0.7); Text(text ?? "–").monospacedDigit().lineLimit(1).minimumScaleFactor(0.7) }
    }
}

private struct Gauge: View {
    let title: String
    let fraction: Double?
    private var color: Color {
        guard let f = fraction else { return .clear }
        return f > 0.92 ? Color(red: 1, green: 0.45, blue: 0.4) : f > 0.8 ? Color(red: 0.98, green: 0.66, blue: 0.25) : Color(red: 0.42, green: 0.87, blue: 0.85)
    }
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Color.white.opacity(0.15), style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * min(max(fraction ?? 0, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(135))
                    .animation(.easeOut(duration: 0.6), value: fraction)
                Text(fraction.map { Format.percent($0 * 100) } ?? "–").font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.6)
                    .contentTransition(.numericText()).animation(.snappy, value: fraction)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(4)
            Text(title).font(.caption).opacity(0.85)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(fraction.map { Format.percent($0 * 100) } ?? "onbekend")
    }
}
