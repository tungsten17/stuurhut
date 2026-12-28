import SwiftUI

struct DockerView: View {
    private enum Filter: String, CaseIterable { case all = "Alle", running = "Actief", stopped = "Gestopt" }
    @Environment(ServerStore.self) private var store
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var web: WebTarget?
    @State private var stopping: Container?
    @State private var confirmUpdateAll = false
    @State private var isChecking = false

    private var shown: [Container] {
        store.containers.filter { c in
            (filter == .all || (filter == .running) == c.isRunning)
                && (search.isEmpty || c.name.localizedCaseInsensitiveContains(search) || c.image.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = store.containersError {
                    Section { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                }
                Section {
                    Picker("Filter", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if !store.updatable.isEmpty {
                    Section {
                        Button { confirmUpdateAll = true } label: {
                            RowLabel(store.updatable.count == 1 ? "1 update installeren" : "\(store.updatable.count) updates installeren",
                                     systemImage: "arrow.down")
                        }
                    }
                }
                Section {
                    ForEach(shown) { row($0) }
                } footer: {
                    Text("\(store.containers.filter(\.isRunning).count) van \(store.containers.count) actief")
                }
            }
            .overlay {
                if store.containers.isEmpty && store.containersError == nil { ProgressView() }
                else if shown.isEmpty && !store.containers.isEmpty {
                    ContentUnavailableView("Geen containers gevonden", systemImage: "shippingbox")
                }
            }
            .navigationTitle("Docker")
            .navigationDestination(for: String.self) { ContainerView(name: $0) }
            .searchable(text: $search, prompt: "Zoek een container")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if isChecking { ProgressView() } else {
                        Button {
                            isChecking = true
                            Task { await store.checkForUpdates(); isChecking = false }
                        } label: { Label("Controleer op updates", systemImage: "arrow.triangle.2.circlepath") }
                    }
                }
            }
            .refreshable { await store.loadContainers(); await store.loadContainerExtras() }
            .navigationDestination(item: $web) { WebScreen(target: $0) }
            .stopConfirmation($stopping, store: store)
            .confirmationDialog("Alle updates installeren?", isPresented: $confirmUpdateAll, titleVisibility: .visible) {
                Button("Installeer updates") { Task { await store.updateAll() } }
            } message: {
                Text("Deze containers zijn even niet bereikbaar: \(store.updatable.map(\.name).joined(separator: ", ")).")
            }
            .task { await poll(every: 8) { await store.loadContainers() } }
            .task { await store.followStats() }
        }
    }

    private func row(_ c: Container) -> some View {
        NavigationLink(value: c.name) {
            HStack(spacing: 12) {
                ContainerIcon(container: c, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.name).font(.body.weight(.medium)).lineLimit(1)
                    HStack(spacing: 8) {
                        StateBadge(text: c.stateLabel, color: c.color)
                        if store.hasUpdate(c) { Text("Update").font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor) }
                        if c.isRunning, let s = store.stats[c.dockerID] {
                            Text("\(Format.percent(s.cpuPercent)) · \(s.memory)").font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
                if store.busy.contains(c.name) { ProgressView() }
                else if c.isRunning, let url = store.webURL(for: c) {
                    Button { web = WebTarget(title: c.name, url: url) } label: {
                        Image(systemName: "arrow.up.forward").font(.footnote.weight(.bold)).foregroundStyle(Color.accentColor)
                            .frame(width: 32, height: 32).background(Color.accentColor.opacity(0.13), in: Circle()).frame(width: 40, height: 40)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Open \(c.name)")
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if c.isRunning {
                Button("Stop") { stopping = c }.tint(.red)
                Button("Herstart") { Task { await store.perform(.restart, on: c) } }.tint(.orange)
            } else if c.isPaused {
                Button("Hervat") { Task { await store.perform(.unpause, on: c) } }.tint(.green)
            } else {
                Button("Start") { Task { await store.perform(.start, on: c) } }.tint(.green)
            }
        }
    }
}

extension Container {
    var color: Color { isPaused ? .orange : isRunning ? (isUnhealthy ? .red : .green) : .gray }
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
    @State private var confirmRemove = false
    @State private var editLink = false
    @State private var link = ""
    @State private var details: ContainerDetailsReply.Details?

    var body: some View {
        Group {
            if let c = store.container(named: name) { content(c) }
            else { ContentUnavailableView("Container niet gevonden", systemImage: "shippingbox") }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $web) { WebScreen(target: $0) }
        .navigationDestination(item: $gui) { GUIScreen(task: $0) }
        .stopConfirmation($stopping, store: store)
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
                        Text(c.status).font(.caption).foregroundStyle(.secondary)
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
                Button(role: .destructive) { confirmRemove = true } label: { RowLabel("Verwijder container", systemImage: "trash.fill", isDestructive: true) }.tint(.red)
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
        .confirmationDialog("\(c.name) verwijderen?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Verwijder container", role: .destructive) { Task { if await store.remove(c, withImage: false) { dismiss() } } }
            Button("Verwijder container en image", role: .destructive) { Task { if await store.remove(c, withImage: true) { dismiss() } } }
        } message: {
            Text("Dit kun je niet ongedaan maken. Je mappen in appdata blijven staan, maar gegevens die alleen in de container staan gaan verloren.")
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
