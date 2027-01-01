import SwiftUI

struct ServicesView: View {
    @Environment(ServicesStore.self) private var services
    var body: some View {
        List(Service.allCases.filter { !$0.isOpen }) { service in
            NavigationLink { ServiceSetupView(service: service) } label: {
                LabeledContent(service.title, value: services.isConfigured(service) ? "Gekoppeld" : service == .qbittorrent ? "Zonder wachtwoord" : "Niet gekoppeld")
            }
        }
        .pageTitle("Gekoppelde apps")
    }
}

/// Uitnodiging om een app te koppelen, op de plek waar je hem nodig hebt.
struct ConnectPrompt: View {
    let service: Service
    let text: String
    @State private var isOpen = false
    var body: some View {
        ContentUnavailableView {
            Label("Koppel \(service.title)", systemImage: "link")
        } description: { Text(text) } actions: {
            Button("Koppel \(service.title)") { isOpen = true }.buttonStyle(.borderedProminent).tint(Theme.accent)
        }
        .sheet(isPresented: $isOpen) { NavigationStack { ServiceSetupView(service: service, showsClose: true) }.lockable() }
    }
}

struct ServiceSetupView: View {
    let service: Service
    var showsClose = false
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var secret = ""
    @State private var user = ""
    @State private var home = ""
    @State private var away = ""
    @State private var error: String?
    @State private var isTesting = false
    @State private var loaded = false

    private var instructions: String {
        switch service {
        case .seerr: return "Open Seerr en ga naar Instellingen → Algemeen. Kopieer daar de API-sleutel."
        case .qbittorrent: return "Heeft je qBittorrent geen wachtwoord? Laat dit dan leeg. Gebruik anders je inloggegevens van qBittorrent. Een API-sleutel uit de WebUI-instellingen (begint met qbt_) werkt ook; de gebruikersnaam doet er dan niet toe."
        case .paperless: return "Open Paperless, klik rechtsboven op je naam en kies Mijn profiel. Kopieer daar de API-token."
        case .homeAssistant: return "Open Home Assistant, klik linksonder op je naam en kies Beveiliging. Maak onderaan een token met lange levensduur. Gebruik een beheerdersaccount."
        case .bazarr: return "Open Bazarr en ga naar Settings → General. Kopieer daar de API Key bij Security."
        case .sonarr, .radarr, .prowlarr: return "Open \(service.title) en ga naar Settings → General. Kopieer daar de API Key."
        case .jellyfin: return "Open Jellyfin en ga naar Beheer → Dashboard → API-sleutels. Maak daar een nieuwe sleutel met de naam HomeHub."
        case .calibre: return "Gebruik je gewone login van Calibre-Web. De app logt hiermee ook in op de lezer."
        case .bindery: return "Open Bindery en ga naar Instellingen → Algemeen. Kopieer daar de API-sleutel."
        case .mealie: return "Open Mealie in de browser en log in. Tik op je naam en kies API-tokens. Maak een token met de naam HomeHub en plak het hier."
        case .audiobookshelf: return "Open Audiobookshelf in de browser. De eerste keer maak je daar een account. Ga daarna naar Settings → Users → API Keys, maak een sleutel met de naam HomeHub en plak hem hier."
        case .labels, .scrutiny: return ""
        }
    }
    private var secretLabel: String {
        let base = service == .qbittorrent ? "Wachtwoord of API-sleutel" : service == .calibre ? "Wachtwoord" : [.seerr, .jellyfin, .sonarr, .radarr, .prowlarr, .bazarr, .bindery, .audiobookshelf].contains(service) ? "API-sleutel" : "Token"
        return services.secrets[service] == nil ? base : "\(base) (leeg = houden)"
    }
    private var canSave: Bool {
        !isTesting && (!secret.isEmpty || services.secrets[service] != nil || service == .qbittorrent) && (service != .homeAssistant || !(home + away).isEmpty)
    }

    var body: some View {
        Form {
            if service == .homeAssistant {
                Section {
                    field("Thuisadres, zoals 192.168.1.20:8123", $home)
                    field("Adres voor buitenshuis (mag leeg)", $away)
                } header: { Text("Adres") } footer: { Text("Zonder poort gebruikt de app 8123.") }
            }
            Section {
                if service == .qbittorrent || service == .calibre { field("Gebruikersnaam", $user) }
                SecureField(secretLabel, text: $secret).textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: { Text("Toegang") } footer: { Text(instructions + " De app bewaart dit in de sleutelhanger van deze iPhone.") }
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
            Section {
                Button { Task { await save() } } label: {
                    HStack { Text(isTesting ? "Verbinding testen…" : "Koppel"); Spacer(); if isTesting { ProgressView() } }
                }
                .disabled(!canSave)
                if services.isConfigured(service) {
                    Button("Ontkoppel", role: .destructive) { services.disconnect(service); dismiss() }
                }
            }
        }
        .pageTitle(service.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if showsClose { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } } }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            user = service == .calibre ? services.calibreUser : services.qbittorrentUser
            home = services.homeAssistantAddresses.first ?? ""
            away = services.homeAssistantAddresses.dropFirst().first ?? ""
        }
    }

    private func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(service == .homeAssistant ? .URL : .default)
    }

    private func withPort(_ text: String) -> String? {
        guard let url = ServerConfig.normalize(text) else { return nil }
        // Alleen een kaal adres krijgt de standaardpoort; https en eigen poorten blijven zoals ingevuld.
        if url.port == nil, url.scheme == "http" { return url.absoluteString + ":8123" }
        return url.absoluteString
    }

    private func save() async {
        isTesting = true
        error = nil
        defer { isTesting = false }
        do {
            try await services.connect(service, secret: secret, user: user, addresses: [home, away].compactMap(withPort), server: store)
            secret = ""
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Vertelt waarom een gekoppelde app niet laadt, in plaats van eindeloos te draaien.
struct ServiceUnavailable: View {
    let service: Service
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Connector.self) private var connector

    var body: some View {
        if service == .homeAssistant {
            if services.homeAssistantUnreachable {
                notice("Home Assistant is niet bereikbaar", "Buitenshuis werkt dit alleen via een adres dat je bij Gekoppelde apps hebt ingevuld.") { await connector.reconnect() }
            } else { ProgressView() }
        } else if let error = store.connectionError ?? store.containersError {
            notice("Geen verbinding met de server", error) { await retry() }
        } else if !store.containers.isEmpty {
            notice("\(service.title) niet gevonden", "De app zoekt de container op je server. Staat die er wel, vul dan bij de container een webadres in.") { await retry() }
        } else {
            ProgressView().task { await store.loadContainers() }
        }
    }

    private func retry() async {
        await connector.reconnect()
        await store.loadContainers()
    }
    private func notice(_ title: String, _ text: String, _ work: @escaping () async -> Void) -> some View {
        ContentUnavailableView { Label(title, systemImage: "wifi.exclamationmark") } description: { Text(text) } actions: {
            Button("Probeer opnieuw") { Task { await work() } }
        }
    }
}
