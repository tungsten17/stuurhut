import SwiftUI

struct DashboardView: View {
    @Environment(ServerStore.self) private var store
    @State private var web: WebTarget?
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ConnectionBanner()
                    header
                    LazyVGrid(columns: columns, spacing: 12) {
                        cpuTile
                        memoryTile
                        storageTile
                        networkTile
                    }
                    apps
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(store.config.name)
            .refreshable { await refresh() }
            .fullScreenCover(item: $web) { WebScreen(target: $0) }
            .task { await poll(every: 3) { await store.loadMetrics() } }
            .task {
                await poll(every: 20) {
                    await store.loadTemperatures()
                    await store.loadArray()
                    await store.loadContainers()
                }
            }
        }
    }

    private func refresh() async {
        await store.reconnect()
        await store.loadSystem()
        await store.loadMetrics()
        await store.loadArray()
        await store.loadContainers()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                if let address = store.address {
                    switch ServerConfig.kind(of: address) {
                    case .lan: StateBadge(text: "Verbonden via thuisnetwerk", color: .green)
                    case .tailscale: StateBadge(text: "Verbonden via Tailscale", color: .green)
                    case .internet: StateBadge(text: "Verbonden via internet", color: .orange)
                    }
                } else {
                    StateBadge(text: store.connectionError == nil ? "Verbinden…" : "Niet verbonden", color: .gray)
                }
            }
            if let system = store.system {
                Text(["Unraid \(system.versions?.core?.unraid ?? "")", Format.uptime(since: system.os?.uptime).map { "\($0) aan" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var cpuTile: some View {
        Tile(title: "Processor", icon: "cpu", value: store.metrics?.cpu.map { Format.percent($0.percentTotal) },
             detail: store.processorTemperature.map { "\(Int($0.current.value.rounded())) \($0.current.unit == "FAHRENHEIT" ? "°F" : "°C")" }) {
            Sparkline(values: store.cpuHistory).frame(height: 22)
        }
    }

    private var memoryTile: some View {
        let memory = store.metrics?.memory
        return Tile(title: "Geheugen", icon: "memorychip", value: memory.map { Format.percent($0.percentTotal) },
                    detail: memory.map { "\(Format.bytes($0.available.value)) vrij" }) {
            UsageBar(fraction: (memory?.percentTotal ?? 0) / 100).frame(height: 22)
        }
    }

    private var storageTile: some View {
        let size = store.array?.capacity.kilobytes
        let fraction = size.map { $0.total.value > 0 ? $0.used.value / $0.total.value : 0 }
        return Tile(title: "Array", icon: "internaldrive", value: fraction.map { Format.percent($0 * 100) },
                    detail: size.map { "\(Format.kilobytes($0.free.value)) vrij" }) {
            UsageBar(fraction: fraction ?? 0).frame(height: 22)
        }
    }

    private var networkTile: some View {
        let net = store.metrics?.uplink
        return Tile(title: "Netwerk", icon: "arrow.down.arrow.up", value: net.map { "\(Format.bytes($0.rxSec))/s" },
                    detail: "ontvangen") {
            Label(net.map { "\(Format.bytes($0.txSec))/s verzonden" } ?? " ", systemImage: "arrow.up")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(height: 22)
        }
    }

    @ViewBuilder private var apps: some View {
        if !store.webApps.isEmpty {
            Text("Apps openen").font(.title3.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 16) {
                ForEach(store.webApps) { c in
                    Button {
                        if let url = store.webURL(for: c) { web = WebTarget(title: c.name, url: url) }
                    } label: {
                        VStack(spacing: 6) {
                            ContainerIcon(name: c.name, url: store.extras[c.apiID]?.iconUrl, size: 52)
                            Text(c.name).font(.caption).lineLimit(1).foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct Tile<Footer: View>: View {
    let title: String
    let icon: String
    let value: String?
    let detail: String?
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.subheadline).foregroundStyle(.secondary)
            Text(value ?? "–").font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            footer
            Text(detail ?? " ").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct Sparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { geo in
            Path { path in
                guard values.count > 1 else { return }
                let step = geo.size.width / CGFloat(values.count - 1)
                for (i, value) in values.enumerated() {
                    let point = CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(min(max(value, 0), 100) / 100)))
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
