import SwiftUI

struct DockerView: View {
    private enum Filter: Hashable { case all, running, stopped, updates }
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var search = ""
    @State private var isSearching = false
    @State private var filter = Filter.all
    @State private var web: WebTarget?
    @State private var stopping: Container?
    @State private var confirmUpdateAll = false
    @State private var isChecking = false
    @State private var path = NavigationPath()
    @AppStorage("dockerGroups") private var isGrouped = true

    private var shown: [Container] {
        store.containers.filter { c in
            let fits: Bool
            switch filter {
            case .all: fits = true
            case .running: fits = c.isRunning
            case .stopped: fits = !c.isRunning
            case .updates: fits = store.hasUpdate(c)
            }
            return fits && (search.isEmpty || Match.hit(search, [c.name, c.image]))
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            let running = store.containers.filter(\.isRunning).count, stopped = store.containers.count - running
            MainPage(tab: .docker, title: "Docker", subtitle: store.containers.isEmpty ? store.connectionText : "\(running) actief, \(stopped) gestopt") {
                HeaderButton("Zoek een container", isSearching ? "xmark" : "magnifyingglass") { withAnimation(.snappy) { isSearching.toggle(); search = "" } }
                HeaderButton("Appwinkel", "bag") { router.tab = .shop }
                Menu {
                    Button("Controleer op updates", systemImage: "arrow.triangle.2.circlepath") { isChecking = true; Task { await store.checkForUpdates(); isChecking = false } }.disabled(isChecking)
                    Button("'s Nachts bijwerken", systemImage: "moon") { router.extra = .nightly }
                    Button("Grafieken", systemImage: "chart.xyaxis.line") { router.extra = .charts }
                    Toggle("In groepen", systemImage: "rectangle.3.group", isOn: $isGrouped)
                } label: { HeaderIcon(icon: "ellipsis") }.accessibilityLabel("Meer")
            } top: {
                ChoiceBar(choices: [(Filter.all, "Alles"), (.running, "Actief"), (.stopped, "Gestopt"), (.updates, store.updatable.isEmpty ? "Updates" : "Updates \(store.updatable.count)")], selection: $filter)
            } content: {
                if isSearching { SearchField(prompt: "Zoek een container", text: $search, focusesDirectly: true) }
                if let error = store.containersError { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                if isChecking { HStack(spacing: 12) { ProgressView(); Text("Controleren op updates…").foregroundStyle(Theme.muted) } }
                if let report = store.updateReport { UpdateReportCard(report: report) } else if !store.updatable.isEmpty { updates }
                if shown.isEmpty && !store.containers.isEmpty { ContentUnavailableView(filter == .updates ? "Alles is bijgewerkt" : "Geen containers gevonden", systemImage: "square.grid.2x2") }
                if store.containers.isEmpty && store.containersError == nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
                if isGrouped && search.isEmpty && filter == .all {
                    ForEach(AppGroup.allCases, id: \.self) { g in
                        let list = shown.filter { AppGroup.of($0) == g }
                        if !list.isEmpty { VStack(alignment: .leading, spacing: 10) { PanelTitle(g.rawValue); grid(list) } }
                    }
                } else { grid(shown) }
            }
            .navigationDestination(for: String.self) { ContainerView(name: $0) }
            .refreshable { await store.loadContainers(); await store.loadContainerExtras() }
            .navigationDestination(item: $web) { WebScreen(target: $0) }
            .stopConfirmation($stopping, store: store)
            .confirmationDialog("Alle updates installeren?", isPresented: $confirmUpdateAll, titleVisibility: .visible) {
                Button("Alles bijwerken") { Task { await store.updateAll() } }
            } message: {
                Text("Deze containers zijn even niet bereikbaar: \(store.updatable.map(\.name).joined(separator: ", ")).")
            }
            .task { await poll(every: 8) { await store.loadContainers() } }
            .task { await store.followStats() }
        }
    }

    private func grid(_ list: [Container]) -> some View { LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 10)], spacing: 10) { ForEach(list) { tile($0) } } }
    private var updates: some View {
        let names = store.updatable.map(\.name)
        return HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 2) {
                Text(names.count == 1 ? "1 update klaar" : "\(names.count) updates klaar").font(.body.weight(.semibold))
                Text(names.count < 3 ? names.joined(separator: " en ") : "\(names[0]), \(names[1]) en \(names.count - 2) meer").font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button("Alles bijwerken") { confirmUpdateAll = true }.buttonStyle(PillButton())
        }
        .padding(.leading, 17).padding([.vertical, .trailing], 13).card(highlighted: true)
    }

    private func tile(_ c: Container) -> some View {
        let isBusy = store.busy.contains(c.name)
        return NavigationLink(value: c.name) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    ContainerIcon(container: c, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        HStack(spacing: 6) {
                            Circle().fill(store.hasUpdate(c) && c.isRunning && !c.isUnhealthy ? Theme.warm : c.color).frame(width: 7, height: 7)
                            Text(store.hasUpdate(c) && c.isRunning && !c.isUnhealthy ? "Update" : c.stateLabel).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 10)
                if isBusy { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Bezig…").font(.system(size: 13)).foregroundStyle(Theme.muted) }.frame(height: 32) }
                else if c.isRunning {
                    let s = store.stats[c.dockerID]
                    VStack(spacing: 7) {
                        HStack { Text(s.map { "\($0.cpuPercent.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "nl_NL"))))%" } ?? "–"); Spacer(); Text(s?.memory ?? "–") }
                            .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                        ThinBar(fraction: min((s?.memPercent ?? 0) / 100 * 4, 1), color: Theme.barBlue)
                    }
                } else {
                    Button { Task { await store.perform(c.isPaused ? .unpause : .start, on: c) } } label: {
                        Text(c.isPaused ? "Hervatten" : "Starten").font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 36).background(Theme.accent.opacity(0.3), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 128, maxHeight: 128, alignment: .leading).card().contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            if c.isRunning, let url = store.webURL(for: c) { Button("Open", systemImage: "arrow.up.forward.app") { web = WebTarget(title: c.name, url: url) } }
            if c.isRunning {
                Button("Herstart", systemImage: "arrow.clockwise") { Task { await store.perform(.restart, on: c) } }
                if store.hasUpdate(c) { Button("Installeer update", systemImage: "arrow.down.circle") { Task { await store.perform(.update, on: c) } } }
                Button("Stop", systemImage: "stop", role: .destructive) { stopping = c }
            }
        }
    }
}

/// Laat per container zien of het bijwerken gelukt is.
struct UpdateReportCard: View {
    let report: ServerStore.UpdateReport
    @Environment(ServerStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(!report.isFinished ? "Bijwerken…" : report.failures == 0 ? "Alles is bijgewerkt" : report.failures == 1 ? "1 update is niet gelukt" : "\(report.failures) updates zijn niet gelukt").font(.body.weight(.semibold))
                Spacer()
                if report.isFinished { Button { withAnimation { store.clearReport() } } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 32, height: 32) }.buttonStyle(.plain).accessibilityLabel("Sluit verslag") }
            }
            ForEach(report.items) { item in
                HStack(alignment: .top, spacing: 11) {
                    Group {
                        switch item.state {
                        case .waiting: Image(systemName: "clock").foregroundStyle(Theme.muted)
                        case .busy: ProgressView().controlSize(.small)
                        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm)
                        }
                    }
                    .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                        if case .failed(let why) = item.state { Text(why).font(.footnote).foregroundStyle(Theme.muted) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16).card(highlighted: true)
    }
}

extension Container {
    var color: Color { isPaused ? Theme.warm : isRunning ? (isUnhealthy ? .red : Theme.good) : .gray }
}

extension View {
    func stopConfirmation(_ container: Binding<Container?>, store: ServerStore) -> some View {
        confirmationDialog("\(container.wrappedValue?.name ?? "Container") stoppen?",
                           isPresented: Binding(get: { container.wrappedValue != nil }, set: { if !$0 { container.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: container.wrappedValue) { c in
            Button("Stop", role: .destructive) { Task { await store.perform(.stop, on: c) } }
        } message: { c in
            let others = store.dependents(of: c).map(\.name)
            Text(others.isEmpty ? "De app is niet bereikbaar tot je hem weer start."
                 : "Hierdoor heeft ook \(others.joined(separator: ", ")) geen netwerk meer.")
        }
    }
}

struct ContainerView: View {
    let name: String
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var web: WebTarget?
    @State private var gui: GUITask?
    @State private var stopping: Container?
    @State private var confirmUpdate = false
    @State private var removing: Container?
    @State private var editLink = false
    @State private var link = ""
    @State private var details: ContainerDetailsReply.Details?

    var body: some View {
        Group {
            if let c = store.container(named: name) { content(c) }
            else { ContentUnavailableView("Container niet gevonden", systemImage: "shippingbox") }
        }
        .pageTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $web) { WebScreen(target: $0) }
        .navigationDestination(item: $gui) { GUIScreen(task: $0) }
        .stopConfirmation($stopping, store: store)
        .sheet(item: $removing, onDismiss: { if store.container(named: name) == nil { dismiss() } }) { c in NavigationStack { RemoveView(container: c) }.lockable() }
        .task { await poll(every: 6) { await store.loadContainers() } }
        .task { await store.followStats() }
    }

    private func content(_ c: Container) -> some View {
        let isBusy = store.busy.contains(c.name)
        return List {
            Section {
                VStack(spacing: 18) {
                    VStack(spacing: 8) {
                        ContainerIcon(container: c, size: 84).padding(.bottom, 4)
                        Text(c.name).font(.title2.weight(.bold))
                        StateBadge(text: c.stateLabel, color: c.color)
                        Text(c.statusText).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        if c.isRunning, let url = store.webURL(for: c) {
                            ActionTile(title: "Open", icon: "arrow.up.forward.app.fill") { web = WebTarget(title: c.name, url: url) }
                                .contextMenu {
                                    Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
                                    Button { UIPasteboard.general.string = url.absoluteString } label: { Label("Kopieer adres", systemImage: "doc.on.doc") }
                                }
                        }
                        if c.isRunning {
                            ActionTile(title: "Herstart", icon: "arrow.clockwise") { run(.restart, c) }
                            ActionTile(title: "Pauzeer", icon: "pause.fill") { run(.pause, c) }
                        } else if c.isPaused {
                            ActionTile(title: "Hervat", icon: "play.fill", color: .green) { run(.unpause, c) }
                        } else {
                            ActionTile(title: "Start", icon: "play.fill", color: .green) { run(.start, c) }
                        }
                        if c.isRunning || c.isPaused { ActionTile(title: "Stop", icon: "stop.fill", color: .red) { stopping = c } }
                    }
                    .disabled(isBusy)
                    .overlay { if isBusy { ProgressView().controlSize(.large) } }
                }
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            Section {
                if store.hasUpdate(c) {
                    Button { confirmUpdate = true } label: { RowLabel("Installeer update", systemImage: "arrow.down") }
                }
                NavigationLink { VersionsView(name: c.name) } label: { RowLabel("Eerdere versies", systemImage: "clock.arrow.circlepath", value: c.isPinned ? "Vastgezet" : nil) }
                Toggle(isOn: Binding(get: { c.autoStart }, set: { on in Task { await store.setAutostart(on, for: c) } })) {
                    RowLabel("Start automatisch", systemImage: "power")
                }
            }
            .disabled(isBusy)

            if c.isRunning, let s = store.stats[c.dockerID] {
                Section("Gebruik") {
                    LabeledContent("Processor", value: String(format: "%.1f%%", s.cpuPercent))
                    LabeledContent("Geheugen", value: s.memUsage)
                    LabeledContent("Netwerk in / uit", value: s.netIO)
                    LabeledContent("Schijf lezen / schrijven", value: s.blockIO)
                }
                .monospacedDigit()
            }
            Section {
                NavigationLink { LogScreen(source: .container(name: c.name)) } label: { RowLabel("Logboek", systemImage: "text.alignleft") }
                if c.isRunning {
                    Button {
                        let shell = store.extras[c.apiID]?.shell == "bash" ? "bash" : "sh"
                        gui = .console(container: c.name, shell: shell)
                    } label: { RowLabel("Opdrachtregel", systemImage: "terminal.fill", opensPage: true) }
                }
                Button { link = store.customLinks[c.name] ?? ""; editLink = true } label: { RowLabel("Webadres aanpassen", systemImage: "link") }
            }
            Section("Details") {
                detail("Image", c.image)
                if let url = store.webURL(for: c) { detail("Webadres", url.absoluteString) }
                detail("Netwerk", networkName(c))
                let ports = Set(c.ports.compactMap { p in p.publicPort.map { "\($0) → \(p.privatePort ?? 0) \(p.type.lowercased())" } }).sorted()
                if !ports.isEmpty { detail("Poorten", ports.joined(separator: "\n")) }
                ForEach(mounts, id: \.self) { detail("Map", $0) }
            }
            Section {
                Button(role: .destructive) { removing = c } label: { RowLabel("Verwijder container", systemImage: "trash.fill", isDestructive: true) }.tint(.red)
            }
            .disabled(isBusy)
        }
        .refreshable { await store.loadContainers(); await store.loadContainerExtras() }
        .task(id: c.apiID) {
            let reply: DockerReply<ContainerDetailsReply>? = try? await store.fetch(Q.containerDetails, ["id": .string(c.apiID)])
            details = reply?.docker.container
        }
        .confirmationDialog("\(c.name) bijwerken?", isPresented: $confirmUpdate, titleVisibility: .visible) {
            Button("Installeer update") { Task { await store.perform(.update, on: c) } }
        } message: {
            let others = store.dependents(of: c).map(\.name)
            Text("De container is even niet bereikbaar." + (others.isEmpty ? "" : " Controleer daarna \(others.joined(separator: ", ")), want die gebruikt dit netwerk."))
        }
        .alert("Webadres", isPresented: $editLink) {
            TextField("Poort of adres", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Bewaar") { store.setCustomLink(link, for: c.name) }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Vul een poort in, zoals 8080, of een volledig adres. Laat leeg om het automatisch te bepalen.")
        }
    }

    private var mounts: [String] {
        (details?.mounts ?? []).compactMap { m in
            guard let from = m["Source"]?.text, let to = m["Destination"]?.text, !from.isEmpty else { return nil }
            return "\(from) → \(to)"
        }
    }

    private func networkName(_ c: Container) -> String {
        guard let mode = c.hostConfig?.networkMode else { return "Onbekend" }
        guard mode.hasPrefix("container:") else { return mode }
        let id = String(mode.dropFirst("container:".count))
        return "via " + (store.containers.first { $0.dockerID == id || $0.name == id }?.name ?? "andere container")
    }

    private func run(_ action: ContainerAction, _ c: Container) { Task { await store.perform(action, on: c) } }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout).textSelection(.enabled)
        }
    }
}
