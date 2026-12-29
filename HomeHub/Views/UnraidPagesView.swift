import SwiftUI

/// Alle onderdelen van de Unraid-webinterface, rechtstreeks te openen.
struct UnraidPagesView: View {
    struct Page: Identifiable { let title, icon, path: String; var id: String { path } }
    struct PageGroup: Identifiable { let title: String; let pages: [Page]; var id: String { title } }
    static var all: [Page] { groups.flatMap(\.pages) }
    private static let groups: [PageGroup] = [
        PageGroup(title: "Beheren", pages: [
            Page(title: "Apps installeren", icon: "square.and.arrow.down", path: "/Apps"),
            Page(title: "Container toevoegen of aanpassen", icon: "shippingbox", path: "/Docker"),
            Page(title: "VM toevoegen of aanpassen", icon: "display", path: "/VMs"),
            Page(title: "Gedeelde mappen", icon: "folder", path: "/Shares"),
            Page(title: "Schijven en array", icon: "internaldrive", path: "/Main"),
            Page(title: "Gebruikers", icon: "person.2", path: "/Users"),
            Page(title: "Plugins", icon: "puzzlepiece.extension", path: "/Plugins"),
        ]),
        PageGroup(title: "Systeem", pages: [
            Page(title: "Alle instellingen", icon: "gearshape", path: "/Settings"),
            Page(title: "Netwerk", icon: "network", path: "/Settings/NetworkSettings"),
            Page(title: "Beheertoegang", icon: "lock", path: "/Settings/ManagementAccess"),
            Page(title: "Docker", icon: "shippingbox", path: "/Settings/DockerSettings"),
            Page(title: "VM Manager", icon: "display", path: "/Settings/VMSettings"),
            Page(title: "Schijven", icon: "externaldrive", path: "/Settings/DiskSettings"),
            Page(title: "Mappen, algemeen", icon: "folder.badge.gearshape", path: "/Settings/ShareSettings"),
            Page(title: "CPU toewijzen", icon: "cpu", path: "/Settings/CPUset"),
            Page(title: "Energie", icon: "bolt", path: "/Settings/PowerMode"),
            Page(title: "UPS", icon: "battery.100.bolt", path: "/Settings/UPSsettings"),
            Page(title: "Datum en tijd", icon: "clock", path: "/Settings/DateTime"),
            Page(title: "Servernaam", icon: "tag", path: "/Settings/Identification"),
        ]),
        PageGroup(title: "Netwerkdiensten", pages: [
            Page(title: "Tailscale", icon: "lock.shield", path: "/Settings/Tailscale"),
            Page(title: "VPN", icon: "lock.shield", path: "/Settings/VPNmanager"),
            Page(title: "SMB", icon: "folder.badge.person.crop", path: "/Settings/SMB"),
            Page(title: "NFS", icon: "folder.badge.person.crop", path: "/Settings/NFS"),
            Page(title: "FTP", icon: "arrow.up.arrow.down", path: "/Settings/FTP"),
            Page(title: "Syslog-server", icon: "doc.text", path: "/Settings/SyslogSettings"),
        ]),
        PageGroup(title: "Voorkeuren", pages: [
            Page(title: "Meldingen", icon: "bell", path: "/Settings/Notifications"),
            Page(title: "Planning", icon: "calendar", path: "/Settings/Scheduler"),
            Page(title: "Weergave", icon: "paintbrush", path: "/Settings/DisplaySettings"),
        ]),
        PageGroup(title: "Hulpmiddelen", pages: [
            Page(title: "Appdata-back-up", icon: "externaldrive.badge.timemachine", path: "/Settings/AB.Main"),
            Page(title: "Automatisch bijwerken", icon: "arrow.triangle.2.circlepath", path: "/Settings/AutoUpdateApps"),
            Page(title: "Unraid bijwerken", icon: "arrow.up.circle", path: "/Tools/Update"),
            Page(title: "Processen", icon: "list.bullet.rectangle", path: "/Tools/Processes"),
            Page(title: "Systeemapparaten", icon: "cable.connector", path: "/Tools/SysDevs"),
            Page(title: "Diagnose", icon: "stethoscope", path: "/Tools/Diagnostics"),
            Page(title: "Alle hulpmiddelen", icon: "wrench.and.screwdriver", path: "/Tools"),
        ]),
    ]
    @State var search = ""
    @State private var gui: Opened?
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @AppStorage("unraidPages") private var saved = ""
    @State private var scanner: WebController?

    private struct Opened: Hashable { let title, path: String }
    /// Pagina's die Unraid zelf nog meer toont, zoals die van plugins.
    private var others: [UnraidPage] {
        let known = Set(Self.all.map(\.path))
        return UnraidPage.parse(saved).filter { !known.contains($0.path) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        List {
            ForEach(Self.groups) { group in
                let pages = group.pages.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
                if !pages.isEmpty {
                    Section(group.title) {
                        ForEach(pages) { page in
                            Button { gui = Opened(title: page.title, path: page.path) } label: { RowLabel(page.title, systemImage: page.icon, opensPage: true) }
                        }
                    }
                }
            }
            if services.logins[SiteLogin.unraid] == nil {
                Section {
                    NavigationLink { LoginEditor(site: SiteLogin.unraid, title: "Unraid") } label: { RowLabel("Automatisch inloggen", systemImage: "key") }
                } footer: { Text("Stel dit één keer in. Daarna openen alle pagina's direct en verschijnen hier ook de instellingen van je plugins.") }
            } else if !others.isEmpty {
                Section("Overig en plugins") {
                    ForEach(others) { page in
                        Button { gui = Opened(title: page.title, path: page.path) } label: { RowLabel(page.title, systemImage: "puzzlepiece.extension", opensPage: true) }
                    }
                }
            }
        }
        .background { if let scanner { WebContainer(controller: scanner).frame(width: 390, height: 700).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true) } }
        .pageTitle("Unraid-instellingen")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek een instelling")
        .navigationDestination(item: $gui) { GUIScreen(task: .page($0.path), title: $0.title) }
        .task(id: services.logins[SiteLogin.unraid]) { await scan() }
    }

    /// Logt op de achtergrond in, haalt de lijst op en maakt zo ook de pagina's direct klaar voor gebruik.
    private func scan() async {
        guard services.usableLogin(SiteLogin.unraid) != nil, let base = store.address ?? store.config.urls.first else { return }
        let web = WebController()
        web.prepare(SiteLogin.unraid, services)
        scanner = web
        defer { scanner = nil }
        let settings = await web.pages(at: "/Settings", base: base)
        guard !settings.isEmpty else { return }
        let tools = await web.pages(at: "/Tools", base: base)
        var seen = Set<String>()
        let all = (settings + tools).filter { seen.insert($0.path).inserted }
        if let data = try? JSONEncoder().encode(all) { saved = String(decoding: data, as: UTF8.self) }
    }
}
