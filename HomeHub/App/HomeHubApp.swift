import Network
import SwiftUI

@main
struct HomeHubApp: App {
    @State private var store: ServerStore
    @State private var services: ServicesStore
    @State private var tailscale: EmbeddedTailscale
    @State private var connector: Connector
    @State private var router = Router()
    @State private var lock = AppLock()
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
                if lock.isLocked { LockView() }
            }
            .onOpenURL { router.receive($0, store) }
            .sheet(item: $router.shared) { SharedPDFView(pdf: $0).lockable() }
            .environment(store)
            .environment(services)
            .environment(router)
            .environment(tailscale)
            .environment(connector)
            .environment(lock)
            .tint(Color.accentColor)
            .onChange(of: phase) { _, new in
                switch new {
                case .background: lock.lockIfEnabled()
                case .active: Task { await connector.reconnect() }
                default: break
                }
            }
            .task { await services.resolveHomeAssistant() }
            .task { await followNetwork() }
            .onChange(of: store.trouble) { Task { await connector.recover() } }
        }
    }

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

/// Opent één scherm rechtstreeks. Alleen gebruikt door de schermtest in GitHub Actions.
private struct PreviewScreen: View {
    let name: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(EmbeddedTailscale.self) private var tailscale
    @Environment(AppLock.self) private var lock

    /// Doet alsof iOS een gedeelde pdf in de Inbox van de app heeft gezet.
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
        case "documents", "upload": NavigationStack { DocumentsView() }.task { await store.loadContainers() }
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
        case "dashboard": RootView().onAppear { router.tab = .dashboard }.task { await services.resolveHomeAssistant() }
        case "camera": NavigationStack { CameraScreen(camera: HAState(entity_id: "camera.fiets", state: "idle", attributes: ["friendly_name": .string("Fietscamera")])) }.task { await services.resolveHomeAssistant() }
        case "cameras": NavigationStack { CamerasView() }.task { await services.resolveHomeAssistant() }
        case "zoekoveral", "zoeklamp": NavigationStack { GlobalResults(search: name == "zoeklamp" ? "li" : "da") }.task { await store.loadContainers() }.task { await services.resolveHomeAssistant() }
        case "panels": NavigationStack { ScrollView { VStack(spacing: 24) { ParcelsPanel(parcels: [Parcel(id: "1", carrier: "DHL", title: "Megekko B.V.", status: "Niet thuis, nieuwe poging", isDelivered: false, needsPickup: false, from: Date().addingTimeInterval(43200), to: Date().addingTimeInterval(64800), deliveredAt: nil), Parcel(id: "2", carrier: "PostNL", title: "AE sending", status: "Aangemeld", isDelivered: false, needsPickup: false, from: nil, to: nil, deliveredAt: nil), Parcel(id: "3", carrier: "Dragonfly", title: "Kabel", status: "Bezorgd", isDelivered: true, needsPickup: false, from: nil, to: nil, deliveredAt: Date())]); BackupsPanel(backups: [Backup(name: "Server", date: Date().addingTimeInterval(-86400), succeeded: true), Backup(name: "Home Assistant", date: Date().addingTimeInterval(-864000), succeeded: true)]) }.padding() }.background(Color(.systemGroupedBackground)) }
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
