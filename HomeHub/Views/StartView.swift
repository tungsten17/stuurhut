import SwiftUI

struct StartView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(Connector.self) private var connector
    @Environment(HomeStatus.self) private var status
    @Environment(\.hasSidebar) private var isWide
    @State private var web: WebTarget?
    @State private var gui: GUITask?
    @State private var torrents: [Torrent] = []
    @State private var showLabels = false
    @State private var showStorage = false
    @State private var showEnergy = false
    @State private var showSearch = false
    @State private var editsLayout = false
    @AppStorage("startLayout") private var layoutText = ""
    @AppStorage("ownerName") private var owner = ""
    private var layout: StartLayout { StartLayout.load(layoutText) }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let word = hour < 6 ? "Goedenacht" : hour < 12 ? "Goedemorgen" : hour < 18 ? "Goedemiddag" : "Goedenavond"
        return owner.isEmpty ? word : "\(word) \(owner)"
    }
    private var problems: Bool { store.containers.contains { $0.isUnhealthy || ($0.autoStart && !$0.isRunning && !$0.isPaused) } || (store.array.map { ($0.disks + $0.caches).contains { $0.isPresent && !$0.isHealthy } } ?? false) }
    private var subtitle: String {
        store.address == nil ? store.connectionText : "\(store.connectionText), \(problems ? "er is iets dat aandacht vraagt" : "server draait goed")"
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                MainPage(tab: .start, title: greeting, subtitle: subtitle, status: store.address == nil || problems ? Theme.warm : Theme.good, strong: true, overlap: 74) {
                    HeaderButton("Zoek overal", "magnifyingglass") { showSearch = true }
                    HeaderButton("Meldingen", "bell", hasNews: (store.unread?.total ?? 0) > 0) { router.tab = .messages }
                    Menu {
                        Menu("Je dag", systemImage: "sun.max") { ForEach(Extra.day) { e in Button(e.title, systemImage: e.icon) { router.extra = e } } }
                        Menu("Je huis", systemImage: "house") { ForEach(Extra.home) { e in Button(e.title, systemImage: e.icon) { router.extra = e } } }
                        Menu("Eten", systemImage: "fork.knife") { ForEach(Extra.food) { e in Button(e.title, systemImage: e.icon) { router.extra = e } } }
                        Menu("Samen", systemImage: "person.2") { ForEach(Extra.together) { e in Button(e.title, systemImage: e.icon) { router.extra = e } } }
                        Menu("Voor jezelf", systemImage: "person") { ForEach(Extra.mine) { e in Button(e.title, systemImage: e.icon) { router.extra = e } } }
                        Menu("Films en series", systemImage: "popcorn") { ForEach(Extra.watch) { e in Button(e.title, systemImage: e.icon) { router.extra = e } } }
                        Divider()
                        Button("Start aanpassen", systemImage: "slider.horizontal.3") { editsLayout = true }
                        Button("Ververs", systemImage: "arrow.clockwise") { Task { await refresh() } }
                    } label: { HeaderIcon(icon: "ellipsis") }.accessibilityLabel("Meer")
                } top: {
                    if !isWide { StatCards(row: .server) }
                } content: {
                    StatCards(row: isWide ? .all : .house, openStorage: { showStorage = true }, openEnergy: { showEnergy = true })
                    ConnectionBanner()
                    MissedRing()
                    MorningPanel()
                    if isWide {
                        let parts = layout.visible
                        HStack(alignment: .top, spacing: 22) {
                            VStack(alignment: .leading, spacing: 24) { ForEach(parts.enumerated().filter { $0.offset % 2 == 0 }.map(\.element), id: \.self) { panel($0) } }.frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 24) { ForEach(parts.enumerated().filter { $0.offset % 2 == 1 }.map(\.element), id: \.self) { panel($0) } }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else { ForEach(layout.visible, id: \.self) { panel($0) } }
                }
                #if DEBUG
                .task { if ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] == "startapps" { try? await Task.sleep(for: .seconds(5)); scroll.scrollTo("apps", anchor: .top) } }
                #endif
            }
            .sheet(isPresented: $editsLayout) {
                NavigationStack { LayoutEditor(layout: Binding(get: { layout }, set: { layoutText = $0.text })) }.lockable()
            }
            .navigationDestination(isPresented: $showSearch) { SearchScreen() }
            .navigationDestination(isPresented: $showStorage) { StorageView() }
            .navigationDestination(isPresented: $showEnergy) { EnergyView() }
            .navigationDestination(isPresented: $showLabels) { LabelsView() }
            .navigationDestination(item: $web) { WebScreen(target: $0) }
            .navigationDestination(item: $gui) { GUIScreen(task: $0) }
            .onChange(of: router.wantsSearch, initial: true) { _, wants in if wants { router.wantsSearch = false; showSearch = true } }
            .refreshable { await refresh() }
            #if DEBUG
            .onAppear { if ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] == "tabweb" { web = WebTarget(title: "sonarr", url: URL(string: "http://127.0.0.1:8989")!) } }
            #endif
            .task(id: services.homeAssistantURL) { await poll(every: 300) { await status.loadBackups(store, services); await status.loadAgenda(services) } }
            .task(id: services.homeAssistantURL) { await poll(every: 10) { await status.loadHome(services) } }
            .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { await poll(every: 90) { await status.loadDoor(services) } }
            .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { await poll(every: 1800) { await status.loadForecast(services) } }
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

    @ViewBuilder private func panel(_ part: StartLayout.Part) -> some View {
        switch part {
        case .quick: QuickPanel()
        case .today: TodayPanel()
        case .travel: TravelPanel()
        case .samen: SamenPanel()
        case .reminders: RemindersPanel()
        case .actions: actions
        case .attention: attention
        case .watching: WatchingPanel()
        case .parcels: ParcelsPanel(parcels: status.parcels) { router.tab = .parcels }
        case .backups: BackupsPanel(backups: status.backups)
        case .documents: RecentDocumentsPanel { router.tab = .documents }
        case .apps: apps.id("apps")
        case .downloads: downloads
        }
    }

    private func refresh() async {
        await connector.reconnect()
        await store.loadSystem()
        await store.loadMetrics()
        await store.loadArray()
        await store.loadContainers()
        await store.loadContainerExtras()
        await status.loadHome(services)
        await status.loadBackups(store, services)
        await status.loadAgenda(services)
    }

    private var actions: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9) {
            ControlTile(title: "Scannen", icon: "doc.viewfinder") { router.tab = .documents; router.wantsScan = true }
            ControlTile(title: "Label", icon: "printer") { showLabels = true }
            if services.isConfigured(.homeAssistant) {
                ControlTile(title: "Camera's", icon: "video") { router.tab = .cameras }
                ControlTile(title: "Kamers", icon: "sofa") { router.extra = .rooms }
                ControlTile(title: "Alles uit", icon: "power") { router.extra = .allOff }
                ControlTile(title: "Vraag je huis", icon: "bubble.left.and.text.bubble.right") { router.extra = .ask }
                ControlTile(title: "Boodschap", icon: "cart") { router.extra = .shopping }
                ControlTile(title: "Tv", icon: "appletvremote.gen4") { router.extra = .remote }
                ControlTile(title: "Muziek", icon: "music.note") { router.extra = .music }
                ControlTile(title: "Sferen", icon: "paintpalette") { router.extra = .moods }
                ControlTile(title: "Rooster", icon: "calendar") { router.extra = .roster }
                ControlTile(title: "Vertrekken", icon: "tram") { router.extra = .travel }
                ControlTile(title: "Herinner me", icon: "checklist") { router.extra = .reminders }
                ControlTile(title: "Eten", icon: "fork.knife") { router.extra = .kitchen }
                ControlTile(title: "112", icon: "light.beacon.max") { router.extra = .alarms }
            }
            ControlTile(title: "Terminal", icon: "terminal") { gui = .terminal }
        }
    }

    @ViewBuilder private var attention: some View {
        let stopped = store.containers.filter { $0.autoStart && !$0.isRunning && !$0.isPaused }
        let unhealthy = store.containers.filter(\.isUnhealthy)
        let disks = store.array.map { ($0.disks + $0.caches).filter { $0.isPresent && !$0.isHealthy } } ?? []
        let unread = store.unread.map { $0.warning + $0.alert } ?? 0
        if !store.updatable.isEmpty || !stopped.isEmpty || !unhealthy.isEmpty || !disks.isEmpty || unread > 0 {
            VStack(alignment: .leading, spacing: 10) {
                PanelTitle("Aandacht nodig")
                VStack(spacing: 0) {
                    ForEach(disks) { disk in row("Schijf \(disk.name ?? "") heeft een probleem", "externaldrive.badge.exclamationmark", .red) { router.tab = .manage } }
                    ForEach(unhealthy) { c in row("\(c.name) werkt niet goed", "exclamationmark.triangle", .red) { router.tab = .docker } }
                    ForEach(stopped) { c in row("\(c.name) is gestopt", "stop.circle", .orange) { router.tab = .docker } }
                    if unread > 0 { row(unread == 1 ? "1 waarschuwing van Unraid" : "\(unread) waarschuwingen van Unraid", "bell", .orange) { router.tab = .manage } }
                    if !store.updatable.isEmpty {
                        row(store.updatable.count == 1 ? "Update voor \(store.updatable[0].name)" : "\(store.updatable.count) container-updates", "arrow.down.circle", Theme.barBlue) { router.tab = .docker }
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
                    PanelTitle("Downloads")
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
                PanelTitle("Apps")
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

/// Vierkante knop, ook gebruikt voor lampen en scènes.
struct ControlTile: View {
    let title: String
    let icon: String
    var isOn = false
    var isBusy = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).symbolVariant(isOn ? .fill : .none).font(.system(size: 21, weight: .medium)).frame(height: 26).opacity(isBusy ? 0 : 1).overlay { if isBusy { ProgressView().tint(isOn ? .white : nil) } }
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            }
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .padding(.horizontal, 5).frame(maxWidth: .infinity).frame(height: 90)
            .background { if isOn { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.accent) } else { Color.clear.card(22) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// De vier kaarten met grote cijfers bovenaan Start.
struct StatCards: View {
    enum Row { case server, house, all }
    let row: Row
    var openStorage: () -> Void = {}
    var openEnergy: () -> Void = {}
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: row == .all ? 4 : 2), spacing: 10) {
            if row != .house {
                card("Processor", store.metrics?.cpu.map { percent($0.percentTotal) }, "", detail: store.processorTemperature.map { "\(Int($0.current.value.rounded())) \($0.current.unit == "FAHRENHEIT" ? "°F" : "°C")" }, fraction: (store.metrics?.cpu?.percentTotal ?? 0) / 100, color: load(store.metrics?.cpu?.percentTotal))
                card("Geheugen", store.metrics?.memory.map { percent($0.percentTotal) }, "", detail: nil, fraction: (store.metrics?.memory?.percentTotal ?? 0) / 100, color: load(store.metrics?.memory?.percentTotal))
            }
            if row != .server {
                let size = store.array?.capacity.kilobytes, free = size.map { Format.kilobytes($0.free.value).split(separator: " ").map(String.init) } ?? []
                let used = size.flatMap { $0.total.value > 0 ? $0.used.value / $0.total.value : nil } ?? 0
                Button(action: openStorage) { card("Vrije opslag", free.first, free.count > 1 ? free[1] : "", detail: nil, fraction: used, color: used > 0.92 ? .red : used > 0.8 ? Theme.warm : Theme.good) }.buttonStyle(PressStyle())
                if let watts = HomePick.watts(HomePick.power(status.states)) {
                    Button(action: openEnergy) { card(watts < 0 ? "Teruglevering" : "Stroom nu", abs(watts).formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "nl_NL"))), "watt", detail: nil, fraction: min(abs(watts) / 3500, 1), color: watts < 0 ? Theme.good : Theme.warm) }.buttonStyle(PressStyle())
                } else {
                    card("Downloadsnelheid", store.metrics?.uplink.map { Format.bytes($0.rxSec).split(separator: " ").first.map(String.init) ?? "0" }, store.metrics?.uplink.map { (Format.bytes($0.rxSec).split(separator: " ").last.map(String.init) ?? "B") + "/s" } ?? "", detail: nil, fraction: min((store.metrics?.uplink?.rxSec ?? 0) / 60_000_000, 1), color: Theme.warm)
                }
            }
        }
    }
    private func percent(_ v: Double) -> String { "\(Int(v.rounded()))%" }
    private func load(_ v: Double?) -> Color { (v ?? 0) > 92 ? .red : (v ?? 0) > 80 ? Theme.warm : Theme.barBlue }

    private func card(_ title: String, _ value: String?, _ unit: String, detail: String?, fraction: Double, color: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous), onHeader = row == .server
        return VStack(alignment: .leading, spacing: 9) {
            HStack { Text(title); Spacer(minLength: 0); if let detail { Text(detail).monospacedDigit() } }.font(.system(size: 14)).foregroundStyle(onHeader ? Color(uiColor: Theme.hex("C8D6FF")) : Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value ?? "–").font(.system(size: 32, weight: .semibold)).tracking(-1).monospacedDigit().contentTransition(.numericText()).animation(.snappy, value: value)
                if !unit.isEmpty { Text(unit).font(.system(size: 17, weight: .semibold)) }
            }
            .lineLimit(1).minimumScaleFactor(0.6).frame(height: 34)
            ThinBar(fraction: fraction, color: color)
        }
        .padding(.horizontal, 16).padding(.vertical, 15)
        .background { if onHeader { shape.fill(Color(uiColor: Theme.hex("050A1C")).opacity(0.42)).overlay { shape.strokeBorder(.white.opacity(0.16)) } } else { Color.clear.card() } }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Snelle bediening

enum QuickControls {
    static let key = "quickControls"
    static func load(_ text: String, _ states: [HAState]) -> [String] { text.isEmpty ? HomePick.quick(states) : text.split(separator: ",").map(String.init).filter { $0 != "-" } }
    static func save(_ ids: [String]) -> String { ids.isEmpty ? "-" : ids.joined(separator: ",") }
}

struct QuickPanel: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage(QuickControls.key) private var text = ""
    @State private var isEditing = false
    @State private var replacing: Replaced?
    @State private var lamp: HAState?
    @State private var undo: Undo?
    private struct Undo: Equatable { let id: String; let text: String; let service: String }
    @State private var busy: Set<String> = []
    private struct Replaced: Identifiable { let id: String }

    private var ids: [String] { QuickControls.load(text, status.states) }
    var body: some View {
        if services.isConfigured(.homeAssistant) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) { PanelTitle("Snelle bediening"); Spacer(); Button("Aanpassen") { isEditing = true }.font(.system(size: 15)) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 9)], spacing: 9) {
                    ForEach(ids, id: \.self) { id in
                        let state = status.states.first { $0.id == id }
                        ControlTile(title: state?.shortName ?? id, icon: state?.symbol ?? "questionmark", isOn: state?.isActive ?? false, isBusy: busy.contains(id)) { if let state { press(state) } }
                            .opacity(state?.isAvailable == false ? 0.5 : 1)
                            .contextMenu {
                                if let state, state.isLamp || state.domain == "light", state.canDim { Button("Dimmen en kleur", systemImage: "slider.horizontal.3") { lamp = state } }
                                Button("Vervang", systemImage: "arrow.triangle.2.circlepath") { replacing = Replaced(id: id) }
                                Button("Pas volgorde aan", systemImage: "arrow.up.arrow.down") { isEditing = true }
                                Button("Verwijder", systemImage: "trash", role: .destructive) { withAnimation { text = QuickControls.save(ids.filter { $0 != id }) } }
                            }
                    }
                }
                if ids.isEmpty { Text("Kies bij Aanpassen welke lampen en scènes je hier wilt.").font(.subheadline).foregroundStyle(Theme.muted) }
                if let undo { UndoBar(text: undo.text) { revert(undo) } }
            }
            .sheet(isPresented: $isEditing) { NavigationStack { QuickEditor() }.lockable() }
            .sheet(item: $lamp) { LampSheet(id: $0.id).presentationDetents([.medium, .large]).lockable() }
            .sheet(item: $replacing) { old in NavigationStack { QuickPicker(taken: ids) { new in text = QuickControls.save(ids.map { $0 == old.id ? new : $0 }) } }.lockable() }
            .sensoryFeedback(.impact(weight: .light), trigger: busy.count) { $1 > $0 }
        }
    }
    private func press(_ s: HAState) {
        guard let client = services.homeAssistant, busy.insert(s.id).inserted else { return }
        Task {
            defer { busy.remove(s.id) }
            do {
                try await client.service(s.domain, s.pressService, entity: s.id)
                try? await Task.sleep(for: .milliseconds(500))
                await status.loadHome(services)
                // Een scène of script is niet terug te draaien, een lamp wel.
                if ["light", "switch", "input_boolean", "fan"].contains(s.domain) {
                    let mine = Undo(id: s.id, text: "\(s.shortName) is \(s.isOn ? "uit" : "aan")", service: s.isOn ? "turn_on" : "turn_off")
                    withAnimation { undo = mine }
                    Task { try? await Task.sleep(for: .seconds(6)); if undo == mine { withAnimation { undo = nil } } }
                }
            } catch { store.show(s.shortName, error) }
        }
    }
    private func revert(_ u: Undo) {
        withAnimation { undo = nil }
        guard let client = services.homeAssistant, let domain = u.id.split(separator: ".").first.map(String.init) else { return }
        Task { do { try await client.service(domain, u.service, entity: u.id); try? await Task.sleep(for: .milliseconds(500)); await status.loadHome(services) } catch { store.show("Terugzetten", error) } }
    }
}
extension HAState {
    var isActive: Bool { ["light", "switch", "input_boolean", "fan", "media_player", "cover"].contains(domain) && ["on", "playing", "open"].contains(state) }
    var pressService: String {
        switch domain {
        case "scene", "script": return "turn_on"
        case "media_player": return "media_play_pause"
        default: return "toggle"
        }
    }
}

struct QuickEditor: View {
    @Environment(HomeStatus.self) private var status
    @Environment(\.dismiss) private var dismiss
    @AppStorage(QuickControls.key) private var text = ""
    @State private var isAdding = false
    private var ids: [String] { QuickControls.load(text, status.states) }
    var body: some View {
        List {
            Section {
                ForEach(ids, id: \.self) { id in
                    let s = status.states.first { $0.id == id }
                    VStack(alignment: .leading, spacing: 2) { Text(s?.shortName ?? id); Text(s?.kind ?? "").font(.caption).foregroundStyle(.secondary) }
                }
                .onMove { from, to in var l = ids; l.move(fromOffsets: from, toOffset: to); text = QuickControls.save(l) }
                .onDelete { gone in var l = ids; l.remove(atOffsets: gone); text = QuickControls.save(l) }
            } footer: { Text("Sleep om de volgorde te veranderen. Met de rode knop haal je iets weg.") }
            Button("Voeg toe", systemImage: "plus") { isAdding = true }
        }
        .environment(\.editMode, .constant(.active))
        .pageTitle("Snelle bediening").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gereed") { dismiss() } } }
        .sheet(isPresented: $isAdding) { NavigationStack { QuickPicker(taken: ids) { text = QuickControls.save(ids + [$0]) } } }
    }
}

struct QuickPicker: View {
    let taken: [String]
    let choose: (String) -> Void
    @Environment(HomeStatus.self) private var status
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    private var groups: [(String, [HAState])] {
        let all = status.states.filter { HomePick.quickDomains.contains($0.domain) && !taken.contains($0.id) && !$0.entity_id.contains("homehub_") && (search.isEmpty || Match.hit(search, [$0.name, $0.entity_id, $0.kind])) }
        return Dictionary(grouping: all, by: \.kind).map { ($0.key, $0.value.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) }.sorted { rank($0.1[0]) < rank($1.1[0]) }
    }
    private func rank(_ s: HAState) -> Int { ["light", "scene", "script", "switch", "input_boolean", "cover", "media_player", "fan"].firstIndex(of: s.domain) ?? 9 }
    var body: some View {
        List {
            ForEach(groups, id: \.0) { kind, list in
                Section(kind) { ForEach(list) { s in Button { choose(s.id); dismiss() } label: { RowLabel(s.name, systemImage: s.symbol) }.tint(.primary) } }
            }
        }
        .overlay { if groups.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek een lamp, scène of script")
        .pageTitle("Kies").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
    }
}

// MARK: Vandaag en stroom

struct TodayPanel: View {
    @Environment(HomeStatus.self) private var status
    @Environment(Router.self) private var router
    private var coming: [Parcel] { status.parcels.filter { !$0.isDelivered && ($0.from.map { Calendar.current.isDateInToday($0) } ?? false) } }
    var body: some View {
        let duo = HomePick.duolingo(status.states), picnic = PicnicDelivery.next(status.states)
        if !status.agenda.isEmpty || !coming.isEmpty || duo != nil || picnic != nil {
            CardSection("Vandaag") {
                ForEach(status.agenda) { item in
                    line(item.isAllDay ? "sun.max" : "calendar", item.title, [time(item), item.place].compactMap { $0 }.joined(separator: " · "))
                }
                ForEach(coming) { p in Button { router.tab = .parcels } label: { line("shippingbox", "Pakket van \(p.title)", p.when().replacingOccurrences(of: "Vandaag ", with: "")) } }
                if let picnic { Button { router.extra = .shopping } label: { line("cart", "Picnic komt", picnic.text + (picnic.isExact ? "" : ", nog zonder vaste tijd")) } }
                if let duo { line(duo.today > 0 ? "flame.fill" : "flame", "Duolingo: \(duo.streak) dagen", duo.today > 0 ? "Vandaag geoefend, \(duo.today) XP" : "Vandaag nog niet geoefend") }
            }
        }
    }
    private func time(_ item: AgendaItem) -> String {
        guard let start = item.start else { return "Hele dag" }
        let f = Date.FormatStyle(locale: Locale(identifier: "nl_NL")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        return start.formatted(f) + (item.end.map { "–" + $0.formatted(f) } ?? "")
    }
    private func line(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 13) {
            TileIcon(icon: icon)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)).lineLimit(2); Text(detail).font(.system(size: 14)).foregroundStyle(Theme.muted) }
        }
    }
}
struct TileIcon: View {
    let icon: String
    var color: Color?
    var body: some View {
        Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(color == nil ? Color.primary : .white).frame(width: 44, height: 44)
            .background(color ?? Theme.accent.opacity(0.28), in: RoundedRectangle(cornerRadius: 15, style: .continuous)).accessibilityHidden(true)
    }
}

/// Wat het huis nu gebruikt, en welke apparaten dat zijn.
struct EnergyView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    private var devices: [(HAState, Double)] {
        status.states.filter { $0.domain == "sensor" && $0.attributes["device_class"]?.text == "power" && !$0.entity_id.contains("p1_meter") }
            .compactMap { s in HomePick.watts(s).map { (s, $0) } }.filter { $0.1 >= 1 }.sorted { $0.1 > $1.1 }
    }
    var body: some View {
        let total = HomePick.watts(HomePick.power(status.states)) ?? 0
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Het hele huis").foregroundStyle(Theme.muted)
                    Text("\(Int(total.rounded())) watt").font(.system(size: 40, weight: .semibold)).tracking(-1).monospacedDigit().contentTransition(.numericText()).animation(.snappy, value: total)
                }
                .padding(.vertical, 6)
            }
            PowerDays()
            if !devices.isEmpty {
                Section("Apparaten die nu stroom gebruiken") {
                    ForEach(devices, id: \.0.id) { s, watts in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { Text(s.name).lineLimit(1); Spacer(); Text("\(Int(watts.rounded())) watt").foregroundStyle(Theme.muted).monospacedDigit() }
                            ThinBar(fraction: watts / max(total, devices.first?.1 ?? 1), color: Theme.warm)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            if let meter = HomePick.power(status.states) {
                NavigationLink { HAWebScreen(page: HAPage(title: "Verloop", icon: "chart.xyaxis.line", path: "/history?entity_id=\(meter.entity_id)")) } label: { RowLabel("Bekijk het verloop", systemImage: "waveform.path.ecg") }
            }
        }
        .pageTitle("Stroomverbruik")
        .task { await poll(every: 5) { await status.loadHome(services) } }
    }
}

/// Zoekt overal tegelijk.
struct SearchScreen: View {
    @State private var search = ""
    @State private var isActive = true
    @AppStorage("recentSearches") private var recentText = ""
    @Environment(Router.self) private var router
    private var recent: [String] { recentText.split(separator: "\n").map(String.init) }
    private func remember() {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 2 else { return }
        // Tijdens het typen komt elke tussenstap langs; alleen het langste woord blijft.
        recentText = ([text] + recent.filter { !text.lowercased().hasPrefix($0.lowercased()) && !$0.lowercased().hasPrefix(text.lowercased()) }).prefix(8).joined(separator: "\n")
    }
    var body: some View {
        Group {
            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                if !recent.isEmpty {
                    List {
                        Section {
                            ForEach(recent, id: \.self) { r in Button { search = r } label: { RowLabel(r, systemImage: "clock") }.tint(.primary) }.onDelete { gone in var l = recent; l.remove(atOffsets: gone); recentText = l.joined(separator: "\n") }
                            Button("Wis de lijst") { recentText = "" }
                        } header: { Text("Laatst gezocht") }
                        Section("Snel naar") { ForEach(Extra.day + Extra.food + Extra.together + Extra.mine + Extra.home + Extra.watch + Extra.server) { e in ExtraRow(extra: e) } }
                    }
                } else {
                ContentUnavailableView("Zoek overal", systemImage: "magnifyingglass", description: Text("Documenten, films, series, boeken, apps, lampen, instellingen en meer.")).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else { GlobalResults(search: search) }
        }
        .pageTitle("Zoeken").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, isPresented: $isActive, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek overal")
        .onSubmit(of: .search, remember).onDisappear(perform: remember)
    }
}
