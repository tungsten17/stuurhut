import SwiftUI

/// De catalogus met alle Unraid-apps. De app bewaart een compacte kopie en ververst die één keer per dag.
@MainActor @Observable
final class ShopStore {
    static let shared = ShopStore()
    private(set) var apps: [ShopApp] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private static let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("appwinkel.json")

    func load(force: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let file = Self.file
        if apps.isEmpty { apps = await Task.detached { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([ShopApp].self, from: $0) } ?? [] }.value }
        let age = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } ?? .infinity
        guard force || apps.isEmpty || age > 86400 else { return }
        do {
            var request = URLRequest(url: ShopFeed.url)
            #if DEBUG
            if let test = ProcessInfo.processInfo.environment["HOMEHUB_FEED"], let url = URL(string: test) { request = URLRequest(url: url) }
            #endif
            request.timeoutInterval = 60
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let fresh = try await Task.detached {
                let list = try ShopFeed.parse(data)
                try? JSONEncoder().encode(list).write(to: file, options: .atomic)
                return list
            }.value
            if !fresh.isEmpty { apps = fresh }
            error = nil
        } catch is CancellationError {} catch { if apps.isEmpty { self.error = "De lijst met apps kon niet worden opgehaald. Hiervoor is internet nodig." } }
    }
}

struct ShopIcon: View {
    let url: String
    var isPlugin = false
    var size: CGFloat = 48
    @State private var image: UIImage?
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        ZStack {
            if let image { shape.fill(Color("IconTile")); Image(uiImage: image).resizable().interpolation(.high).scaledToFit().padding(size * 0.13) }
            else { shape.fill(Theme.accent.opacity(0.3)); Image(systemName: isPlugin ? "puzzlepiece.extension" : "shippingbox").font(.system(size: size * 0.42, weight: .medium)) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
        .task(id: url) { if let u = URL(string: url), let found = await IconCache.shared.first(of: [u]) { image = found } }
    }
}

struct ShopView: View {
    private enum Part: Hashable { case shop, installed }
    @Environment(ServerStore.self) private var store
    @State private var shop = ShopStore.shared
    @State private var part = Part.shop
    @State private var category = ShopCategory.all
    @State private var search = ""
    @State private var found: [ShopApp] = []
    @State private var limit = 40
    @State private var removing: Container?
    @State private var job: ServerJob?
    @State private var removingPlugin: String?

    var body: some View {
        NavigationStack {
            MainPage(tab: .shop, title: "Appwinkel", subtitle: part == .shop ? (shop.apps.isEmpty ? "Apps voor je Unraid-server" : "\(shop.apps.count.formatted(.number.locale(Locale(identifier: "nl_NL")))) apps en plugins") : "\(store.containers.count) apps, \(store.plugins.count) plugins") {
                HeaderButton("Ververs", "arrow.clockwise") { Task { await shop.load(force: true); await store.loadPlugins() } }
            } top: {
                ChoiceBar(choices: [(Part.shop, "Ontdekken"), (.installed, "Geïnstalleerd")], selection: $part)
            } content: {
                SearchField(prompt: part == .shop ? "Zoek een app of plugin" : "Zoek in geïnstalleerd", text: $search)
                if part == .shop { discover } else { installed }
            }
            .navigationDestination(for: String.self) { id in if let app = shop.apps.first(where: { $0.id == id }) { ShopAppView(app: app) } }
            .navigationDestination(item: $job) { ServerJobView(job: $0) }
            .sheet(item: $removing) { c in NavigationStack { RemoveView(container: c) }.lockable() }
            .confirmationDialog("Plugin verwijderen?", isPresented: Binding(get: { removingPlugin != nil }, set: { if !$0 { removingPlugin = nil } }), titleVisibility: .visible, presenting: removingPlugin) { file in
                Button("Verwijder", role: .destructive) { Task { try? await Task.sleep(for: .milliseconds(400)); job = .removePlugin(file) } }
            } message: { Text("\(Self.title($0)) wordt van je server verwijderd. Je kunt hem later opnieuw installeren.") }
            .task { await shop.load() }
            .task { await store.loadPlugins(); if store.containers.isEmpty { await store.loadContainers() } }
            .task(id: "\(search)|\(category.rawValue)|\(shop.apps.count)") {
                if !search.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
                if Task.isCancelled { return }
                let apps = shop.apps, text = search, group = category
                let list = await Task.detached { ShopFeed.search(apps, text, group) }.value
                if !Task.isCancelled { found = list; limit = 40 }
            }
        }
    }

    @ViewBuilder private var discover: some View {
        ChoiceBar(choices: ShopCategory.allCases.map { ($0, $0.rawValue) }, selection: $category, onHeader: false)
        if let error = shop.error { ContentUnavailableView { Label("Geen lijst", systemImage: "wifi.exclamationmark") } description: { Text(error) } actions: { Button("Probeer opnieuw") { Task { await shop.load(force: true) } }.buttonStyle(PillButton()) } }
        else if shop.apps.isEmpty { VStack(spacing: 12) { ProgressView(); Text("Lijst met apps ophalen…").foregroundStyle(Theme.muted) }.frame(maxWidth: .infinity).padding(.top, 50) }
        else if found.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 10)], spacing: 10) {
            ForEach(found.prefix(limit)) { app in
                NavigationLink(value: app.id) {
                    HStack(spacing: 13) {
                        ShopIcon(url: app.icon, isPlugin: app.isPlugin)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) { Text(app.name).font(.body.weight(.semibold)).lineLimit(1); if app.isOfficial { Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(Theme.barBlue).accessibilityLabel("Officieel") } }
                            Text(app.summary.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        if isInstalled(app) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good).accessibilityLabel("Geïnstalleerd") }
                    }
                    .padding(14).frame(maxWidth: .infinity, minHeight: 88, alignment: .leading).card().contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
            }
            if found.count > limit { ProgressView().frame(maxWidth: .infinity).padding().onAppear { limit += 40 } }
        }
    }

    @ViewBuilder private var installed: some View {
        let apps = store.containers.filter { search.isEmpty || Match.hit(search, [$0.name, $0.image]) }, plugins = store.plugins.filter { search.isEmpty || Match.hit(search, [$0, Self.title($0)]) }
        if !apps.isEmpty {
            CardSection("Apps") {
                ForEach(apps) { c in
                    HStack(spacing: 13) {
                        ContainerIcon(container: c, size: 40)
                        VStack(alignment: .leading, spacing: 2) { Text(c.name).font(.body.weight(.semibold)); StateBadge(text: c.stateLabel, color: c.color) }
                        Spacer()
                        remove("Verwijder \(c.name)") { removing = c }
                    }
                }
            }
        }
        if !plugins.isEmpty {
            CardSection("Plugins") {
                ForEach(plugins, id: \.self) { file in
                    HStack(spacing: 13) {
                        ShopIcon(url: shop.apps.first { $0.isPlugin && $0.pluginFile == file }?.icon ?? "", isPlugin: true, size: 40)
                        Text(title(file)).font(.body.weight(.semibold))
                        Spacer()
                        remove("Verwijder \(title(file))") { removingPlugin = file }
                    }
                }
            }
        }
        if apps.isEmpty && plugins.isEmpty { ContentUnavailableView("Niets gevonden", systemImage: "bag") }
    }
    private func remove(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "trash").font(.system(size: 16, weight: .medium)).foregroundStyle(.red).frame(width: 42, height: 42).background(.red.opacity(0.13), in: Circle()) }.buttonStyle(.plain).accessibilityLabel(label)
    }
    private func title(_ file: String) -> String { shop.apps.first { $0.isPlugin && $0.pluginFile == file }?.name ?? Self.title(file) }
    static func title(_ file: String) -> String { file.replacingOccurrences(of: ".plg", with: "").replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "-", with: " ").capitalizedFirst }
    private func isInstalled(_ app: ShopApp) -> Bool { app.isPlugin ? store.plugins.contains(app.pluginFile) : store.containers.contains { ShopApp.plainImage($0.image) == app.image } }
}

struct ShopAppView: View {
    let app: ShopApp
    @Environment(ServerStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var isInstalling = false
    @State private var confirmPlugin = false
    @State private var job: ServerJob?
    private var isInstalled: Bool { app.isPlugin ? store.plugins.contains(app.pluginFile) : store.containers.contains { ShopApp.plainImage($0.image) == app.image } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    ShopIcon(url: app.icon, isPlugin: app.isPlugin, size: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.name).font(.system(size: 26, weight: .bold)).tracking(-0.5)
                        Text(app.author).foregroundStyle(Theme.muted)
                        if app.downloads > 0 { Text("\(app.downloads.formatted(.number.notation(.compactName).locale(Locale(identifier: "nl_NL")))) keer gedownload").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                    }
                }
                if isInstalled { Label("Staat al op je server", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                if app.isBeta { Label("Dit is een testversie", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
                if !(isInstalled && app.isPlugin) {
                    Button { if app.isPlugin { confirmPlugin = true } else { isInstalling = true } } label: { Text(isInstalled ? "Installeer nog een keer" : "Installeer").frame(maxWidth: .infinity) }.buttonStyle(PillButton())
                }
                if !app.requires.isEmpty { VStack(alignment: .leading, spacing: 6) { Text("Let op").font(.body.weight(.semibold)); Text(app.requires) }.frame(maxWidth: .infinity, alignment: .leading).padding(16).card(highlighted: true) }
                VStack(alignment: .leading, spacing: 10) { PanelTitle("Uitleg"); Text(app.summary).textSelection(.enabled) }
                Text("De uitleg komt van de maker en is meestal in het Engels.").font(.footnote).foregroundStyle(Theme.muted)
                CardSection {
                    if let url = URL(string: app.project), url.scheme != nil { Button { openURL(url) } label: { RowLabel("Website", systemImage: "globe") } }
                    if let url = URL(string: app.support), url.scheme != nil { Button { openURL(url) } label: { RowLabel("Hulp en vragen", systemImage: "person.2") } }
                    LabeledContent(app.isPlugin ? "Bestand" : "Image", value: app.isPlugin ? app.pluginFile : app.repository).font(.system(size: 14))
                }
            }
            .frame(maxWidth: 720).frame(maxWidth: .infinity).padding(18)
        }
        .pageTitle("").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isInstalling) { InstallForm(app: app) }
        .navigationDestination(item: $job) { ServerJobView(job: $0) }
        .confirmationDialog("\(app.name) installeren?", isPresented: $confirmPlugin, titleVisibility: .visible) {
            Button("Installeer plugin") { Task { try? await Task.sleep(for: .milliseconds(400)); job = .installPlugin(name: app.name, url: app.repository) } }
        } message: { Text("Een plugin krijgt volledige toegang tot je server. Installeer alleen plugins van makers die je vertrouwt.") }
    }
}

/// Eén scherm met alles wat je kunt instellen, al ingevuld.
struct InstallForm: View {
    let app: ShopApp
    @Environment(ServerStore.self) private var store
    @State private var plan: InstallPlan?
    @State private var showsAdvanced = false
    @State private var size: Double?
    @State private var job: ServerJob?
    @State private var confirmSpace = false

    private var free: Double? { store.array.map { $0.capacity.kilobytes.free.value * 1024 } }

    var body: some View {
        List {
            if plan != nil {
                let p = Binding(get: { plan! }, set: { plan = $0 })
                let conflicts = p.wrappedValue.conflicts(store.containers)
                let nameTaken = store.containers.contains { $0.name.lowercased() == p.wrappedValue.name.lowercased() }
                Section {
                    check(!nameTaken && p.wrappedValue.hasValidName, nameTaken ? "Deze naam bestaat al" : p.wrappedValue.hasValidName ? "De naam is vrij" : "Gebruik alleen letters, cijfers, punten en streepjes")
                    if p.wrappedValue.fields.contains(where: \.isPort) {
                        check(conflicts.isEmpty, conflicts.isEmpty ? "Alle poorten zijn vrij" : conflicts.map { "Poort \($0.field.value) is al in gebruik door \($0.by)" }.joined(separator: "\n"))
                        if !conflicts.isEmpty { Button("Kies vrije poorten") { withAnimation { plan?.freePorts(store.containers) } } }
                    }
                    if let free {
                        let needed = (size ?? 0) * 3
                        check(free > needed + 5_000_000_000, size.map { "Downloadt ongeveer \(Format.bytes($0)), er is \(Format.bytes(free)) vrij" } ?? "Er is \(Format.bytes(free)) vrij")
                    }
                } header: { Text("Controle vooraf") }
                Section("Naam") { TextField("Naam", text: p.name).textInputAutocapitalization(.never).autocorrectionDisabled() }
                let basic = p.wrappedValue.fields.indices.filter { !app.fields[$0].isAdvanced && !app.fields[$0].isHidden }, more = p.wrappedValue.fields.indices.filter { app.fields[$0].isAdvanced && !app.fields[$0].isHidden }
                if !basic.isEmpty { Section("Instellingen") { ForEach(basic, id: \.self) { field(p.fields[$0]) } } }
                if !more.isEmpty {
                    Section {
                        Toggle("Toon extra instellingen", isOn: $showsAdvanced.animation())
                        if showsAdvanced { ForEach(more, id: \.self) { field(p.fields[$0]) } }
                    } footer: { Text("Deze staan goed voor de meeste mensen.") }
                }
                if !["bridge", "host", "none"].contains(app.network) { Section { Label("Deze app vraagt om het netwerk \(app.network). Bestaat dat niet op je server, dan start hij zonder netwerk.", systemImage: "network").font(.subheadline) } }
                if app.privileged == "true" { Section { Label("Deze app krijgt uitgebreide toegang tot je server.", systemImage: "exclamationmark.shield").font(.subheadline).foregroundStyle(Theme.warm) } }
                Section {
                    Button { start(p.wrappedValue) } label: { Text("Installeer").font(.body.weight(.semibold)).frame(maxWidth: .infinity) }
                        .disabled(nameTaken || !p.wrappedValue.hasValidName || !conflicts.isEmpty || !p.wrappedValue.missing.isEmpty)
                } footer: { if !p.wrappedValue.missing.isEmpty { Text("Vul nog in: \(p.wrappedValue.missing.map(\.title).joined(separator: ", ")).") } }
            }
        }
        .pageTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $job) { ServerJobView(job: $0) }
        .confirmationDialog("Er is weinig ruimte", isPresented: $confirmSpace, titleVisibility: .visible) {
            Button("Installeer toch") { Task { try? await Task.sleep(for: .milliseconds(400)); if let plan { job = .install(name: plan.name, script: plan.script) } } }
        } message: { Text("De installatie kan mislukken of je server vol laten lopen.") }
        .task {
            if store.containers.isEmpty { await store.loadContainers() }
            if store.array == nil { await store.loadArray() }
            if plan == nil { plan = InstallPlan(app, containers: store.containers) }
            size = await Self.downloadSize(app.repository)
        }
    }

    private func start(_ p: InstallPlan) {
        if let free, free < (size ?? 0) * 3 + 5_000_000_000 { confirmSpace = true } else { job = .install(name: p.name, script: p.script) }
    }
    private func check(_ isFine: Bool, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: isFine ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(isFine ? Theme.good : Theme.warm) }
    }
    @ViewBuilder private func field(_ f: Binding<ShopField>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(f.wrappedValue.title).font(.subheadline.weight(.medium)); if f.wrappedValue.isRequired { Text("verplicht").font(.caption).foregroundStyle(Theme.muted) } }
            if !f.wrappedValue.choices.isEmpty {
                Picker(f.wrappedValue.title, selection: f.value) { ForEach(f.wrappedValue.choices, id: \.self) { Text($0.isEmpty ? "Leeg" : $0).tag($0) } }.labelsHidden()
            } else if f.wrappedValue.isSecret { SecureField("Vul in", text: f.value) }
            else {
                TextField(f.wrappedValue.isPort ? "Poort" : f.wrappedValue.isPath ? "/mnt/user/…" : "Leeg", text: f.value).keyboardType(f.wrappedValue.isPort ? .numberPad : .default).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if !f.wrappedValue.info.isEmpty { Text(f.wrappedValue.info.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)).font(.caption).foregroundStyle(Theme.muted).lineLimit(4) }
        }
        .padding(.vertical, 2)
    }

    /// Hoe groot de download is, volgens Docker Hub. Andere bronnen vertellen dat niet.
    private static func downloadSize(_ image: String) async -> Double? {
        struct Reply: Decodable { let full_size: Double? }
        let plain = ShopApp.plainImage(image), parts = plain.split(separator: "/")
        guard parts.count <= 2, !(parts.first?.contains(".") ?? true) else { return nil }
        let last = image.split(separator: "/").last ?? "", tag = last.contains(":") ? String(last.split(separator: ":").last ?? "latest") : "latest"
        guard let url = URL(string: "https://hub.docker.com/v2/repositories/\(parts.count == 1 ? "library/" : "")\(plain)/tags/\(tag)"), let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.full_size
    }
}

// MARK: Uitvoeren op de server

enum ServerJob: Hashable, Identifiable {
    case install(name: String, script: String), installPlugin(name: String, url: String), removePlugin(String), deleteFolder(String), version(name: String, page: String, image: String)
    var id: Self { self }
    var title: String {
        switch self {
        case .install(let name, _), .installPlugin(let name, _): return "\(name) installeren"
        case .removePlugin: return "Plugin verwijderen"
        case .deleteFolder: return "Gegevens wissen"
        case .version(let name, _, _): return "\(name) wisselen van versie"
        }
    }
    var startPath: String {
        switch self {
        case .deleteFolder: return "/Shares/Browse?dir=/mnt/user/appdata"
        case .version(_, let page, _): return page
        default: return "/Docker"
        }
    }
    var script: String? {
        switch self {
        case .install(_, let script): return script
        case .installPlugin(_, let url): return ShopScript.plugin("install", url)
        case .removePlugin(let file): return ShopScript.plugin("remove", file)
        case .deleteFolder(let path): return ShopScript.deleteFolder(path)
        case .version(_, _, let image): return VersionPlan.script(image)
        }
    }
}

/// Voert iets uit via de webinterface van Unraid en controleert daarna zelf of het echt gelukt is.
struct ServerJobView: View {
    let job: ServerJob
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var controller = WebController()
    @State private var result: Result?
    @State private var started = false
    @State private var editLogin = false
    @State private var showsPage = false
    private enum Result: Equatable { case done(String), failed(String) }

    var body: some View {
        VStack(spacing: 0) {
            LoginBanner(controller: controller, note: "Log één keer in bij Unraid. Daarna begint het vanzelf.") { editLogin = true }
            VStack(spacing: 14) {
                switch result {
                case nil:
                    ProgressView().controlSize(.large)
                    Text(controller.isWaitingForLogin || controller.loginState != .none ? "Wachten op je login bij Unraid" : busyText).font(.title3.weight(.semibold))
                    Text("Laat dit scherm open tot het klaar is.").font(.subheadline).foregroundStyle(Theme.muted)
                case .done(let text):
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Theme.good)
                    Text(text).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    Button("Gereed") { dismiss() }.buttonStyle(PillButton())
                case .failed(let text):
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 46)).foregroundStyle(Theme.warm)
                    Text(text).font(.body.weight(.medium)).multilineTextAlignment(.center)
                }
                Button(showsPage ? "Verberg het verloop" : "Toon het verloop") { withAnimation { showsPage.toggle() } }.font(.subheadline)
            }
            .frame(maxWidth: .infinity).padding(24)
            // De pagina blijft altijd in beeld staan, want iOS pauzeert webpagina's die onzichtbaar zijn.
            WebContainer(controller: controller).overlay { WebStatus(controller: controller, retry: nil) }
                .opacity(showsPage || controller.loginState != .none || controller.isWaitingForLogin ? 1 : 0.01)
        }
        .pageTitle(job.title).navigationBarTitleDisplayMode(.inline)
        .loginSheet($editLogin, site: SiteLogin.unraid, title: "Unraid", controller: controller)
        .onAppear {
            guard !started else { return }
            started = true
            controller.prepare(SiteLogin.unraid, services)
            controller.hidesChrome = true
            controller.webView.allowsBackForwardNavigationGestures = false
            guard let script = job.script, let base = store.address ?? store.config.urls.first, let url = URL(string: job.startPath, relativeTo: base)?.absoluteURL else { result = .failed("De server is niet bereikbaar."); return }
            controller.open(url, thenRun: script)
        }
        .task { await watch() }
        .sensoryFeedback(.success, trigger: result) { _, new in if case .done = new { return true } else { return false } }
    }

    private var busyText: String {
        switch job {
        case .install: return "Downloaden en starten…"
        case .installPlugin: return "Plugin installeren…"
        case .removePlugin: return "Plugin verwijderen…"
        case .deleteFolder: return "Gegevens wissen…"
        case .version: return "Versie ophalen en starten…"
        }
    }

    /// Kijkt steeds of het gelukt is. Alleen wat de server zelf bevestigt, telt.
    private func watch() async {
        // Wachten tot de opdracht verstuurd is; inloggen kan even duren.
        while !Task.isCancelled && result == nil && !controller.hasRunScript { try? await Task.sleep(for: .milliseconds(500)) }
        let start = Date()
        while !Task.isCancelled && result == nil {
            try? await Task.sleep(for: .seconds(2))
            let time = Date().timeIntervalSince(start)
            switch job {
            case .install(let name, _):
                let text = (await controller.run("document.body ? document.body.innerText : ''") as? String ?? "").lowercased()
                await store.loadContainers()
                if let c = store.container(named: name) {
                    if c.isRunning { result = .done("\(name) draait") } else if time > 40 { result = .failed("\(name) is geïnstalleerd, maar start niet. Kijk bij Docker in het logboek van deze app.") }
                } else if time > 5, ["the command failed", "error response from daemon", "tag invalid", "no space left"].contains(where: text.contains) { result = .failed(text.contains("no space left") ? "De ruimte voor Docker op je server is vol. Verwijder eerst een app die je niet gebruikt." : "Unraid kon de app niet installeren. Tik op Toon het verloop voor de reden.") }
                if time > 1500 { result = .failed("Het duurt erg lang. Kijk bij Docker of de app verschenen is.") }
                if result != nil { await store.loadContainerExtras() }
            case .version(let name, _, let image):
                let text = (await controller.run("document.body ? document.body.innerText : ''") as? String ?? "").lowercased()
                await store.loadContainers()
                if let c = store.container(named: name), c.image == image || (!image.contains("@") && !c.isPinned && c.image.hasPrefix(image)) {
                    if c.isRunning { result = .done("\(name) draait nu op deze versie") } else if time > 60 { result = .failed("De versie is gewisseld, maar \(name) start niet. Kijk bij Docker in het logboek van deze app.") }
                } else if await controller.run(ShopScript.result) as? String == "fout" { result = .failed("Unraid opende het formulier niet. Er is niets veranderd.") }
                else if time > 5, ["the command failed", "error response from daemon", "manifest unknown", "no space left"].contains(where: text.contains) { result = .failed("Deze versie is niet op te halen. Kijk bij Docker of \(name) nog draait.") }
                if time > 1200 { result = .failed("Het duurt erg lang. Kijk bij Docker of \(name) draait.") }
                if result != nil { try? await store.order(.versies) }
            case .installPlugin(_, let url), .removePlugin(let url):
                guard let answer = await controller.run(ShopScript.result) as? String else { if time > 900 { result = .failed("Unraid geeft geen antwoord. Kijk bij Geïnstalleerd of het gelukt is.") }; continue }
                let file = url.split(separator: "/").last.map(String.init) ?? url, wanted: Bool
                if case .removePlugin = job { wanted = false } else { wanted = true }
                await store.loadPlugins()
                if store.plugins.contains(file) == wanted && (wanted || !store.plugins.isEmpty) { result = .done(wanted ? "De plugin is geïnstalleerd" : "De plugin is verwijderd") }
                else {
                    let lines = answer.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    result = .failed("Het is niet gelukt." + (lines.last.map { "\n\($0)" } ?? ""))
                }
            case .deleteFolder(let path):
                guard time > 5 else { continue }
                let name = path.split(separator: "/").last.map(String.init) ?? path
                // Opnieuw laden toont of de map er nog staat.
                controller.reload()
                try? await Task.sleep(for: .seconds(4))
                let rows = (await controller.run("Array.from(document.querySelectorAll('table.indexer tbody tr')).map(function(r){return r.innerText}).join('\\n')") as? String ?? "")
                if !rows.isEmpty, !rows.split(whereSeparator: { "\n\t".contains($0) }).contains(where: { $0.trimmingCharacters(in: .whitespaces) == name }) { result = .done("De app en zijn gegevens zijn verwijderd") }
                else if time > 90 { result = .failed("De app is verwijderd, maar de map \(name) staat er nog. Je kunt hem wissen bij Beheer, Alle Unraid-instellingen, Gedeelde mappen, appdata.") }
            }
        }
    }
}

// MARK: Verwijderen

/// Vraagt of je de gegevens van de app wilt houden.
struct RemoveView: View {
    let container: Container
    @Environment(ServerStore.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var folders: [String]?
    @State private var wipes = false
    @State private var withImage = true
    @State private var isWorking = false
    @State private var job: ServerJob?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) { ContainerIcon(container: container, size: 52); VStack(alignment: .leading, spacing: 3) { Text(container.name).font(.title3.weight(.semibold)); StateBadge(text: container.stateLabel, color: container.color) } }
                let others = store.dependents(of: container).map(\.name)
                if !others.isEmpty { Label("\(others.joined(separator: ", ")) \(others.count == 1 ? "gebruikt" : "gebruiken") het netwerk van deze app en \(others.count == 1 ? "werkt" : "werken") daarna niet meer.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm) }
            }
            Section {
                Picker("Gegevens", selection: $wipes) {
                    Text("Bewaar mijn gegevens").tag(false)
                    if let folders, folders.count == 1 { Text("Wis ook mijn gegevens").tag(true) }
                }
                .pickerStyle(.inline).labelsHidden()
            } header: { Text("Wat doen we met de instellingen en gegevens?") } footer: {
                if let folders {
                    Text(folders.count == 1 ? (wipes ? "De map \(folders[0]) wordt voorgoed gewist." : "De map \(folders[0]) blijft staan. Installeer je de app later opnieuw, dan gaat hij verder waar hij was.")
                         : folders.isEmpty ? "Deze app heeft geen eigen map, of deelt die met een andere app. Daarom blijven de gegevens staan." : "Deze app gebruikt meerdere mappen. Die blijven staan: \(folders.joined(separator: ", ")).")
                } else { Text("Kijken welke map bij deze app hoort…") }
            }
            Section { Toggle("Wis ook het installatiebestand", isOn: $withImage) } footer: { Text("Dat maakt ruimte vrij. Installeer je opnieuw, dan downloadt Unraid het weer.") }
            Section {
                Button(role: .destructive) { Task { await remove() } } label: { HStack { Text(isWorking ? "Verwijderen…" : "Verwijder \(container.name)").font(.body.weight(.semibold)); Spacer(); if isWorking { ProgressView() } } }.disabled(isWorking || folders == nil)
            }
        }
        .pageTitle("App verwijderen").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() }.disabled(isWorking) } }
        .navigationDestination(item: $job) { ServerJobView(job: $0).onDisappear { dismiss() } }
        .task { folders = await store.ownFolders(of: container) }
        .interactiveDismissDisabled(isWorking)
    }
    private func remove() async {
        guard await lock.confirm("Verwijder \(container.name)") else { return }
        isWorking = true
        defer { isWorking = false }
        let folder = wipes ? folders?.first : nil
        guard await store.remove(container, withImage: withImage) else { dismiss(); return }
        if let folder { job = .deleteFolder(folder) } else { dismiss() }
    }
}
