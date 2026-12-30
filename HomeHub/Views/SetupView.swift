import SwiftUI

struct SetupView: View {
    let isFirstRun: Bool
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(EmbeddedTailscale.self) private var tailscale
    @Environment(AppLock.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var home = ""
    @State private var away = ""
    @State private var key = ""
    @State private var isTesting = false
    @State private var error: String?
    @State private var confirmForget = false
    @State private var loaded = false
    @AppStorage(AppLock.extraKey) private var extra = true

    private var config: ServerConfig {
        ServerConfig(name: name.isEmpty ? "Mijn server" : name, addresses: [home, away].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }
    private var exposesKey: Bool { config.urls.contains { $0.scheme == "http" && ServerConfig.kind(of: $0) == .internet } }

    var body: some View {
        Form {
            Section {
                TextField("Naam", text: $name)
                address("Thuisadres, zoals 192.168.1.10", $home)
                address("Tailscale-adres, zoals 100.64.0.1", $away)
            } header: { Text("Server") } footer: {
                Text(exposesKey ? "Let op: dit internetadres is onversleuteld. Anderen kunnen je sleutel onderscheppen. Gebruik https of Tailscale."
                     : "Vul minstens één adres in. De app gebruikt het adres dat bereikbaar is.")
                    .foregroundStyle(exposesKey ? Color.red : Color.secondary)
            }
            Section {
                SecureField(isFirstRun ? "API-sleutel" : "Nieuwe API-sleutel (leeg = houden)", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: { Text("Toegang") } footer: {
                Text("Maak de sleutel in Unraid bij Settings → Management Access → API Keys, met de rol ADMIN. De sleutel blijft op deze iPhone, in de sleutelhanger.")
            }
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack { Text(isTesting ? "Verbinding testen…" : isFirstRun ? "Verbind" : "Test en bewaar"); Spacer(); if isTesting { ProgressView() } }
                }
                .disabled(isTesting || config.urls.isEmpty || (isFirstRun && key.isEmpty))
            }
            if isFirstRun {
                Section { NavigationLink { BackupView() } label: { RowLabel("Zet een los bestand terug", systemImage: "lock.doc") } } footer: { Text("Heb je zelf een los bestand bewaard? Dan staat alles zo weer klaar. Staat je kopie op de server? Vul dan eerst hierboven het adres en de sleutel in, en kies daarna in Beheer voor Reservekopie van de app.") }
            }
            if !isFirstRun {
                Section {
                    Toggle("Vergrendel met Face ID", isOn: Binding(get: { lock.isEnabled }, set: { on in Task { await lock.setEnabled(on) } }))
                    Toggle("Extra controle", isOn: Binding(get: { extra }, set: { on in Task { if on { extra = true } else if await lock.confirm("Zet de extra controle uit") { extra = false } } }))
                } header: { Text("Face ID") } footer: {
                    Text("De extra controle vraagt Face ID voordat je de voordeur opent, een app verwijdert of documenten exporteert.")
                }
                Section {
                    Button("Wis servergegevens", role: .destructive) { confirmForget = true }
                } footer: {
                    Text("Unraid \(store.system?.versions?.core?.unraid ?? "–") · API \(store.system?.versions?.core?.api ?? "–")")
                }
            }
        }
        .pageTitle(isFirstRun ? "Verbind je server" : "Server en beveiliging")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = isFirstRun ? "" : store.config.name
            let saved = store.config.addresses
            away = saved.first { ServerConfig.normalize($0).map { ServerConfig.kind(of: $0) == .tailscale } ?? false } ?? (saved.count > 1 ? saved[1] : "")
            home = saved.first { $0 != away } ?? ""
        }
        .confirmationDialog("Servergegevens wissen?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Wis gegevens", role: .destructive) { services.disconnectAll(); store.forget(); Task { await tailscale.forget() } }
        } message: { Text("Alle adressen, sleutels en gekoppelde apps verdwijnen van deze iPhone. Op je server verandert niets.") }
    }

    private func address(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
    }

    private func save() async {
        isTesting = true
        error = nil
        defer { isTesting = false }
        do {
            try await store.save(config, key: key)
            key = ""
            if !isFirstRun { dismiss() }
        } catch { self.error = error.localizedDescription }
    }
}
