import Network
import SwiftUI
import UserNotifications

@main
struct HomeHubApp: App {
    @State private var store: ServerStore
    @State private var services: ServicesStore
    @State private var tailscale: EmbeddedTailscale
    @State private var connector: Connector
    @State private var router = Router()
    @State private var lock = AppLock()
    @State private var status = HomeStatus()
    @State private var backup = SettingsBackup()
    @State private var shortcuts = Shortcuts.shared
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    init() {
        let store = ServerStore(), services = ServicesStore(), tailscale = EmbeddedTailscale()
        _store = State(initialValue: store)
        _services = State(initialValue: services)
        _tailscale = State(initialValue: tailscale)
        _connector = State(initialValue: Connector(store: store, services: services, tailscale: tailscale))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                #if DEBUG
                let screen = ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] ?? ""
                #else
                let screen = ""
                #endif
                if !screen.isEmpty {
                    PreviewScreen(name: screen)
                } else if store.isConfigured {
                    RootView()
                } else {
                    NavigationStack { SetupView(isFirstRun: true) }
                }
                ToastView()
                if lock.isLocked { LockView() }
            }
            .onChange(of: store.alert?.id) { _, id in if id != nil, let item = store.alert { AlertBox.show(item) { if store.alert?.id == item.id { store.alert = nil } } } }
            .onChange(of: shortcuts.failed) { _, on in if on { shortcuts.failed = false; store.alert = AppAlert(title: "Pdf delen", message: "De pdf kwam niet over. Deel hem nog eens, of bewaar hem in Bestanden en open hem daar met HomeHub.") } }
            .onOpenURL { url in if url.scheme == "homehub" { router.handle(url) } else { router.receive(url, store) } }
            .onChange(of: shortcuts.pending, initial: true) { _, url in if let url { shortcuts.pending = nil; router.handle(url) } }
            .sheet(item: $router.recipe) { RecipeImportView(incoming: $0).lockable() }
            .sheet(item: $router.shared) { SharedPDFView(pdf: $0).lockable() }
            .environment(store)
            .environment(services)
            .environment(router)
            .environment(tailscale)
            .environment(connector)
            .environment(lock)
            .environment(status)
            .environment(backup)
            .tint(Theme.tint).toggleStyle(SwitchToggleStyle(tint: Theme.accent))
            .preferredColorScheme(Theme.shared.mode.scheme)
            .onChange(of: phase) { _, new in
                switch new {
                case .background: lock.lockIfEnabled(); Task { await backup.push() }
                case .active: Task { await connector.reconnect(); await backup.pull(); await tidy() }
                default: break
                }
            }
            .task {
                backup.onRestore = { [store, services, connector, lock] in
                    lock.reload(); store.reloadSaved(); services.reloadSaved(); PinnedPapers.shared.reload(); PageUse.shared.reload()
                    Task { await connector.reconnect(); await services.resolveHomeAssistant(); await store.loadContainers() }
                }
                backup.upload = { [store] data, id in try await store.sendCopy(data, id) }
                backup.download = { [store] in try await store.readCopy() }
                SettingsBackup.refreshKeychain()
                await services.resolveHomeAssistant()
            }
            .task { await followNetwork() }
            .onChange(of: store.trouble) { Task { await connector.recover() } }
        }
    }

    /// Kleine dingen die de app bij het openen bijwerkt, hooguit eens per kwartier.
    private func tidy() async {
        guard ProcessInfo.processInfo.environment["HOMEHUB_DEMO"] == nil, Date().timeIntervalSince(Self.lastTidy) > 900 else { return }
        Self.lastTidy = Date()
        if store.extra?.samen == nil { await store.loadExtra() }
        await Outbox.shared.flush(services, store)
        await Diary.shared.send(services.samen(store))
        if WakeStore.plan.isOn || !WakeStore.once.isEmpty { _ = await Wake.plan(services) }
    }
    @MainActor private static var lastTidy = Date.distantPast

    /// Kom je thuis of ga je weg, dan zoekt de app direct het juiste adres.
    private func followNetwork() async {
        let changes = AsyncStream<String>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                guard path.status == .satisfied else { continuation.yield(""); return }
                let gateways = path.usesInterfaceType(.wifi) ? path.gateways.map { "\($0)" }.sorted().joined() : ""
                continuation.yield("\(path.usesInterfaceType(.wifi)) \(path.usesInterfaceType(.cellular)) \(path.usesInterfaceType(.other)) \(gateways)")
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "netwerk"))
        }
        // iOS meldt mobiel netwerk vaak opnieuw zonder dat er iets verandert. Alleen een echte wissel telt.
        var last = ""
        for await network in changes {
            defer { last = network }
            if network.isEmpty || network == last { continue }
            // Wifi en VPN hebben even nodig om op te starten.
            try? await Task.sleep(for: .milliseconds(800))
            await connector.reconnect()
        }
    }
}

/// Snelkoppelingen onder het app-icoon.
@MainActor @Observable
final class Shortcuts { static let shared = Shortcuts(); var pending: URL?; @ObservationIgnored var recipeText = ""; var failed = false }

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Diary.shared.resume()
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let link = response.notification.request.content.userInfo["link"] as? String
        await MainActor.run { Shortcuts.shared.pending = link.flatMap(URL.init(string:)) }
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { Shortcuts.shared.pending = URL(string: item.type) }
        let setup = UISceneConfiguration(name: nil, sessionRole: session.role)
        setup.delegateClass = SceneDelegate.self
        return setup
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Shortcuts.shared.pending = URL(string: item.type)
        completionHandler(true)
    }
}

/// Opent één scherm rechtstreeks. Alleen gebruikt door de schermtest in GitHub Actions.
private struct PreviewScreen: View {
    let name: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(EmbeddedTailscale.self) private var tailscale
    @Environment(AppLock.self) private var lock

    /// Doet alsof iOS een gedeelde pdf in de Inbox van de app heeft gezet.
    /// Een kookboekje van drie pagina's, met een plaatje bij het eerste recept.
    private static func cookbook() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            for (n, name) in ["Tomatensoep", "Appeltaart", "Pannenkoeken"].enumerated() {
                c.beginPage()
                if n == 0, let image = UIImage(named: "AppIcon") ?? UIImage(systemName: "fork.knife") { image.draw(in: CGRect(x: 60, y: 500, width: 300, height: 300)) }
                let text = name + "\n\n" + String(repeating: "Snijd de groente klein, doe alles in een grote pan en laat het rustig gaar worden. ", count: 8)
                (text as NSString).draw(in: CGRect(x: 60, y: 60, width: 470, height: 420), withAttributes: [.font: UIFont.systemFont(ofSize: 16)])
            }
        }
    }
    private static func sample() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Inbox")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Retourlabel.pdf")
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { page in
            page.beginPage()
            ("Retourlabel\nVoorbeeldstraat 1\n1234 AB Teststad" as NSString).draw(at: CGPoint(x: 60, y: 80), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 30)])
        }
        try? data.write(to: url)
        return url
    }

    var body: some View {
        switch name {
        case "media": MediaView()
        case "mediadetail": NavigationStack { MediaDetailView(id: 438631, isTV: true, title: "Dark") }.task { await store.loadContainers() }
        case "downloads": MediaView().onAppear { router.mediaSection = .downloads }
        case "requests": MediaView().onAppear { router.mediaSection = .requests }
        case "ha": HomeAssistantView().task { await services.resolveHomeAssistant() }
        case "haauto": NavigationStack { HAEntitiesView(kind: .automations) }.task { await services.resolveHomeAssistant() }
        case "haentries": NavigationStack { HAIntegrationsView() }.task { await services.resolveHomeAssistant() }
        case "haweb": HAWebProbe()
        case "tailscale": NavigationStack { TailscaleView() }.task { await tailscale.setEnabled(true) }
        case "pages": NavigationStack { UnraidPagesView() }
        case "service": NavigationStack { ServiceSetupView(service: .seerr) }
        case "docker": DockerView().task { await store.loadContainerExtras() }
        case "container": NavigationStack { ContainerView(name: "gluetun") }.task { await store.loadContainerExtras() }
        case "log": NavigationStack { LogScreen(source: .container(name: "sonarr")) }.task { await store.loadContainers() }
        case "vms": NavigationStack { VMsView() }
        case "storage": NavigationStack { StorageView() }
        case "more": MoreView()
        case "notifications": NavigationStack { NotificationsView() }
        case "settings": NavigationStack { SetupView(isFirstRun: false) }
        case "setup": NavigationStack { SetupView(isFirstRun: true) }
        case "terminal": NavigationStack { GUIScreen(task: .terminal) }
        case "agenda": MediaView().onAppear { router.mediaSection = .agenda }.task { await store.loadContainers() }
        case "jellyfin": MediaView().onAppear { router.mediaSection = .watch }.task { await store.loadContainers() }
        case "books", "bookswrong": MediaView().onAppear { router.mediaSection = .books }.task { await store.loadContainers() }
        case "alles": NavigationStack { DiscoverView(search: "hobbit").navigationDestination(for: MediaItem.self) { _ in EmptyView() } }.task { await store.loadContainers() }
        case "booksearch": NavigationStack { BooksView(search: "hobbit") }.task { await store.loadContainers() }
        case "book": NavigationStack { BookDetailView(book: Book(id: "1", title: "Max Havelaar", summary: "Een koloniaal bestuurder komt op voor de bevolking van Lebak.", series: "", published: "1860-05-14", cover: "/opds/cover/1", authors: ["Multatuli"], files: [BookFile(format: "EPUB", path: "/opds/download/1/epub/", size: 612000), BookFile(format: "PDF", path: "/opds/download/1/pdf/", size: 2400000)])) }.task { await store.loadContainers() }
        case "document": NavigationStack { DocumentView(document: try! JSONDecoder().decode(PaperlessDocument.self, from: Data(#"{"id":1,"title":"Energierekening december","created":"2026-12-18","correspondent":1,"document_type":1,"tags":[2,3],"page_count":2}"#.utf8)), catalog: .constant(PaperlessCatalog(correspondents: [PaperlessItem(id: 1, name: "Vattenfall", color: nil, document_count: 2)], types: [PaperlessItem(id: 1, name: "Factuur", color: nil, document_count: 2)], tags: [PaperlessItem(id: 2, name: "Betaald", color: "#33a02c", document_count: 1), PaperlessItem(id: 3, name: "Huis", color: "#e31a1c", document_count: 1)]))) {} }.task { await store.loadContainers() }
        case "editdocument": NavigationStack { EditDocumentView(document: try! JSONDecoder().decode(PaperlessDocument.self, from: Data(#"{"id":1,"title":"Energierekening december","created":"2026-12-18","correspondent":1,"tags":[2]}"#.utf8)), catalog: .constant(PaperlessCatalog(correspondents: [PaperlessItem(id: 1, name: "Vattenfall", color: nil, document_count: 2)], tags: [PaperlessItem(id: 2, name: "Betaald", color: "#33a02c", document_count: 1), PaperlessItem(id: 3, name: "Huis", color: "#e31a1c", document_count: 1)]))) {} }
        case "cleanup": NavigationStack { CleanupView() }.task { await store.loadContainers() }
        case "layout": NavigationStack { LayoutEditor(layout: .constant(StartLayout.load(#"{"favorites":["jellyfin","sonarr"],"hiddenApps":["bazarr"]}"#))) }.task { await store.loadContainers() }
        case "menu": RootView().onAppear { router.isMenuOpen = true }
        case "menubewerken": NavigationStack { MenuEditor() }
        case "thema": NavigationStack { ThemeView() }
        case "kopie": NavigationStack { BackupView() }
        case "deurbel": RootView().onAppear { router.handle(URL(string: "homehub://deurbel")!) }
        case "zoeken": RootView().onAppear { router.handle(URL(string: "homehub://zoeken")!) }
        case "contracten": RootView().onAppear { router.handle(URL(string: "homehub://contracten")!) }
        case "installeren": NavigationStack { InstallForm(app: ShopApp.example) }.task { await store.loadContainers() }
        case "installrun": NavigationStack { ServerJobView(job: .install(name: "UptimeKuma", script: InstallPlan(.example, containers: []).script)) }.task { await store.loadContainers() }
        case "pluginweg": NavigationStack { ServerJobView(job: .removePlugin("unassigned.devices.plg")) }
        case "verwijderen": NavigationStack { if let c = store.container(named: "sonarr") { RemoveView(container: c) } }.task { await store.loadContainers() }
        case "stroom": NavigationStack { EnergyView() }.task { await services.resolveHomeAssistant() }
        case "mail": NavigationStack { MailView() }.task { await store.loadContainers() }
        case "rootdocker", "rootdocuments", "roothome", "rootparcels", "rootcameras", "rootshop", "rootmessages", "rootmanage", "rootmedia", "indelen", "map", "upload":
            RootView().onAppear { router.tab = AppTab(rawValue: String(name.dropFirst(4))) ?? .documents }
        case "dashboard": RootView().onAppear { router.tab = .dashboard }.task { await services.resolveHomeAssistant() }
        case "extra-kamers", "extra-uit", "extra-winkel", "extra-huis", "extra-stuk", "extra-deur", "extra-mappen", "extra-grafiek", "extra-snel", "extra-nacht", "extra-status", "extra-docs", "extra-onder", "extra-omroep", "extra-stroom", "extra-tv", "extra-muziek", "extra-sfeer", "extra-rooster", "extra-reis", "extra-herinner", "extra-eten", "extra-aanbod", "extra-112", "extra-kijk", "extra-sets", "extra-jaar":
            let all: [String: Extra] = ["kamers": .rooms, "uit": .allOff, "winkel": .shopping, "huis": .ask, "stuk": .broken, "deur": .door, "mappen": .folders, "grafiek": .charts, "snel": .speed, "nacht": .nightly, "status": .status, "docs": .askPapers, "onder": .subtitles, "omroep": .announce, "stroom": .power, "tv": .remote, "muziek": .music, "sfeer": .moods, "rooster": .roster, "reis": .travel, "herinner": .reminders, "eten": .kitchen, "aanbod": .offers, "112": .alarms, "kijk": .pick, "sets": .sets, "jaar": .year]
            RootView().onAppear { router.extra = all[String(name.dropFirst(6))] }
        case "recept": NavigationStack { RecipeView(slug: "pasta-pesto", title: "Pasta pesto") }.task { await store.loadContainers() }.task { await services.resolveHomeAssistant() }
        case "filmset": NavigationStack { SetView(set: FilmSet.all[0]) }.task { await store.loadContainers() }
        case "lamp": NavigationStack { LampSheet(id: "light.woonkamer") }.task { await services.resolveHomeAssistant() }
        case "pakketbij": NavigationStack { AddParcelView() }
        case "afhalen": PickupView(parcel: Parcel(id: "3SABCD012345678", carrier: "PostNL", title: "Boeken", status: "Klaar om op te halen", isDelivered: false, needsPickup: true, from: nil, to: nil, deliveredAt: nil, link: nil, pickupPoint: "Primera, Voorbeeldstraat 1", pickupCode: "8412"))
        case "dubbel": NavigationStack { DuplicatesView() }.task { await store.loadContainers() }
        case "belasting": NavigationStack { TaxView() }.task { await store.loadContainers() }
        case "versies": NavigationStack { VersionsView(name: "sonarr") }.task { await store.loadContainers() }
        case "camera": NavigationStack { CameraScreen(camera: HAState(entity_id: "camera.woonkamer_tapo_c200_hd_stream_direct", state: "idle", attributes: ["friendly_name": .string("Tapo C200 HD Stream (Direct)")])) }.task { await services.resolveHomeAssistant() }
        case "cameras": NavigationStack { CamerasView() }.task { await services.resolveHomeAssistant() }
        case "zoekoveral", "zoeklamp": NavigationStack { GlobalResults(search: name == "zoeklamp" ? "li" : "da") }.task { await store.loadContainers() }.task { await services.resolveHomeAssistant() }
        case "indexers": NavigationStack { IndexersView() }
        case "drives": NavigationStack { DriveHealthView() }
        case "startapps": RootView()
        case "logins": NavigationStack { LoginsView() }
        case "share": RootView().onAppear { router.receive(Self.sample(), store) }
        case "sharelabel": NavigationStack { LabelPrintView(pdf: (try? Data(contentsOf: Self.sample())) ?? Data()) {} }
        case "unraidpage": NavigationStack { GUIScreen(task: .page("/Settings"), title: "Alle instellingen") }
        case "pagesfound": NavigationStack { UnraidPagesView(search: "Tur") }
        case "websonarr", "webradarr", "webprowlarr":
            let port = name == "websonarr" ? 8989 : name == "webradarr" ? 7878 : 9696
            NavigationStack { WebScreen(target: WebTarget(title: String(name.dropFirst(3)), url: URL(string: "http://127.0.0.1:\(port)")!)) }
        #if DEBUG
        case "locked": RootView().onAppear { lock.lockForTest() }
        #endif
        case "reboot": NavigationStack { GUIScreen(task: .reboot) }
        case "web": NavigationStack { WebScreen(target: WebTarget(title: "sonarr", url: store.config.urls[0])) }
        case let x where x.hasPrefix("x-"): RootView().onAppear { router.extra = Extra(rawValue: String(x.dropFirst(2))) }
        case "webspelen", "webfilms": NavigationStack { SamenWebView(place: String(name.dropFirst(3)), title: "Samen") }
        case "startsamen": RootView().onAppear { UserDefaults.standard.set(#"{"parts":["samen","quick"],"hidden":[]}"#, forKey: "startLayout") }
        case "scannen": NavigationStack { BarcodesView() }.task { await store.loadContainers(); await store.loadExtra() }
        case "games", "drone", "samentab", "recepten": RootView().onAppear { router.tab = name == "games" ? .games : name == "drone" ? .drone : name == "recepten" ? .food : .samen }
        case "audio": MediaView().onAppear { router.mediaSection = .audio }.task { await store.loadContainers() }
        case "speler": MediaView().onAppear { router.mediaSection = .audio }.task { await store.loadContainers(); if let b = try? await services.audioShelf(store)?.books().first { await AudioPlayer.shared.start(b) { services.audioShelf(store) } } }.sheet(isPresented: .constant(AudioPlayer.shared.session != nil)) { AudioPlayerView() }
        case "kat": NavigationStack { if let c = Together.shared.state?.katten?.first { CatView(id: c.id, last: c) } else { ProgressView() } }.task { await store.loadExtra(); await Together.shared.load(services, store) }
        case "picnicbestel": NavigationStack { if let c = Together.shared.state?.picnicbesteld { PicnicStockView(cart: c) } else { ProgressView() } }.task { await store.loadExtra(); await Together.shared.load(services, store) }
        case "receptbij": Color.clear.sheet(isPresented: .constant(true)) { AddRecipeView { _ in }.presentationDetents([.medium, .large]) }
        case "verbergen": NavigationStack { HiddenPagesView() }
        case "icloud": NavigationStack { DriveHelpView() }
        case "terugzetten": NavigationStack { RestoreView() }
        case "zoekdonker", "zoekdobbel": NavigationStack { GlobalResults(search: name == "zoekdonker" ? "donker" : "dobbel") }
        case "toast": RootView().task { Toast.shared.show("Naar Paperless: Energierekening december", "arrow.up.doc") }
        case "spelyahtzee": RootView().onAppear { router.game = "yahtzee"; router.tab = .games }
        case "receptenlijst": NavigationStack { ShareHelpView() }
        case "koken": CookView(recipe: RecipeDraft(name: "Pasta pesto", servings: "2", time: "25 minuten", ingredients: ["200 gram pasta", "Potje pesto"], steps: ["Breng een grote pan water met zout aan de kook.", "Kook de pasta 10 minuten."])).task { await store.loadExtra() }
        case "receptenpdf": RootView().task { try? await Task.sleep(for: .seconds(3)); router.recipe = IncomingRecipe(pdf: Self.cookbook()) }
        case "receptlink": RootView().onAppear { router.handle(URL(string: "homehub://recept?url=https%3A%2F%2Fvoorbeeld.nl%2Fpasta")!) }
        default: RootView()
        }
    }
}

private struct HAWebProbe: View {
    @Environment(ServicesStore.self) private var services
    var body: some View {
        NavigationStack { if services.homeAssistantURL != nil { HAWebScreen(page: HAPage(title: "Instellingen", icon: "gearshape", path: "/config/dashboard")) } }
            .task { await services.resolveHomeAssistant() }
    }
}
