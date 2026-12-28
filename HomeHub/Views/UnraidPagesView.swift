import SwiftUI

/// Alle onderdelen van de Unraid-webinterface, rechtstreeks te openen.
struct UnraidPagesView: View {
    private struct Page: Identifiable { let title, icon, path: String; var id: String { path } }
    private struct PageGroup: Identifiable { let title: String; let pages: [Page]; var id: String { title } }
    private let groups: [PageGroup] = [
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
    @State private var search = ""
    @State private var gui: GUITask?

    var body: some View {
        List {
            ForEach(groups) { group in
                let pages = group.pages.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
                if !pages.isEmpty {
                    Section(group.title) {
                        ForEach(pages) { page in
                            Button { gui = .page(page.path) } label: { Label(page.title, systemImage: page.icon).foregroundStyle(.primary) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Unraid-instellingen")
        .searchable(text: $search, prompt: "Zoek een instelling")
        .fullScreenCover(item: $gui) { GUIScreen(task: $0) }
    }
}
