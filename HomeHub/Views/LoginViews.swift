import SwiftUI

extension WebController {
    /// Zet de bewaarde login van deze site klaar.
    func prepare(_ site: String, _ services: ServicesStore) {
        login = services.usableLogin(site)
        onRejected = { services.reject(site) }
    }
}

extension View {
    func loginSheet(_ isOpen: Binding<Bool>, site: String, title: String, controller: WebController) -> some View {
        sheet(isPresented: isOpen) {
            NavigationStack { LoginEditor(site: site, title: title, showsClose: true) { controller.use($0) } }.lockable()
        }
    }
}

/// Vraagt na zelf inloggen of de app het voortaan mag doen.
private struct OffersLogin: ViewModifier {
    @Bindable var controller: WebController
    let site, title: String
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    private static let neverKey = "neverSaveLogin"
    private var never: [String] { UserDefaults.standard.stringArray(forKey: Self.neverKey) ?? [] }
    /// Alleen voor je eigen apps en Unraid.
    private var isOwn: Bool { site == SiteLogin.unraid || store.webApps.contains { $0.name == site } }
    private var isOpen: Bool { controller.offer.map { $0 != services.logins[site] && isOwn && !never.contains(site) } ?? false }
    func body(content: Content) -> some View {
        content.alert(services.logins[site] == nil ? "Gebruikersnaam en wachtwoord bewaren?" : "Wachtwoord bijwerken?", isPresented: Binding(get: { isOpen }, set: { if !$0 { controller.offer = nil } }), presenting: controller.offer) { login in
            Button(services.logins[site] == nil ? "Bewaar" : "Werk bij") {
                if services.saveLogin(login, for: site) { controller.login = login } else { store.show("Bewaren", SaveFailed()) }
            }
            Button("Niet nu", role: .cancel) {}
            Button("Nooit voor \(title)") { UserDefaults.standard.set(never + [site], forKey: Self.neverKey) }
        } message: { _ in Text("HomeHub logt dan voortaan vanzelf in bij \(title). Het wachtwoord staat veilig in de sleutelhanger van je iPhone.") }
    }
    private struct SaveFailed: LocalizedError { var errorDescription: String? { "Bewaren in de sleutelhanger lukte niet." } }
}
extension View { func offersLogin(_ controller: WebController, site: String, title: String) -> some View { modifier(OffersLogin(controller: controller, site: site, title: title)) } }

/// Verschijnt boven een webpagina die om een login vraagt.
struct LoginBanner: View {
    let controller: WebController
    var note: String?
    let edit: () -> Void
    var body: some View {
        if controller.loginState != .none {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(controller.loginState == .rejected ? "Automatisch inloggen lukte niet." : note ?? "Voortaan automatisch inloggen?")
                    .font(.subheadline)
                Spacer(minLength: 0)
                Button(controller.loginState == .rejected ? "Pas aan" : "Stel in", action: edit).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Theme.accent.opacity(0.14))
        }
    }
}

/// Gebruikersnaam en wachtwoord van één webpagina.
struct LoginEditor: View {
    let site: String
    let title: String
    var showsClose = false
    var onSave: (SiteLogin?) -> Void = { _ in }
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var user = ""
    @State private var password = ""
    @State private var error: String?
    @State private var loaded = false

    private var saved: SiteLogin? { services.logins[site] }

    var body: some View {
        Form {
            Section {
                TextField("Gebruikersnaam", text: $user).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField(saved == nil ? "Wachtwoord" : "Wachtwoord (leeg = houden)", text: $password).textContentType(.password)
            } footer: {
                Text("Gebruik dezelfde gegevens als waarmee je op de pagina van \(title) inlogt. De app bewaart ze in de sleutelhanger van deze iPhone en vult ze alleen op die pagina in.")
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if saved != nil {
                Button("Zet automatisch inloggen uit", role: .destructive) { store(nil) }
            }
        }
        .pageTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsClose { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Bewaar") { store(SiteLogin(user: user.trimmingCharacters(in: .whitespaces), password: password.isEmpty ? saved?.password ?? "" : password)) }
                    .disabled(password.isEmpty && saved == nil)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            user = saved?.user ?? (site == SiteLogin.unraid ? "root" : "")
        }
    }

    private func store(_ login: SiteLogin?) {
        guard services.saveLogin(login, for: site) else { error = "Bewaren in de sleutelhanger lukte niet."; return }
        onSave(login)
        dismiss()
    }
}

/// Alle webpagina's waarvoor je automatisch inloggen kunt instellen.
struct LoginsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    var body: some View {
        List {
            Section { row(SiteLogin.unraid, "Unraid") } footer: { Text("Voor de Unraid-instellingen, de terminal en aan en uit.") }
            Section("Containers") {
                ForEach(store.webApps) { row($0.name, $0.name) }
            }
        }
        .pageTitle("Automatisch inloggen")
        .task { if store.containers.isEmpty { await store.loadContainers() } }
    }
    private func row(_ site: String, _ title: String) -> some View {
        NavigationLink { LoginEditor(site: site, title: title) } label: {
            LabeledContent(title, value: services.logins[site] == nil ? "Uit" : "Aan")
        }
    }
}
