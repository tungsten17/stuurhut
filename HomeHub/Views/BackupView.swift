import SwiftUI
import UniformTypeIdentifiers

/// Kiest bestanden en geeft de app een eigen kopie. Direct openen werkt niet bij een zelf geïnstalleerde app.
struct FilePicker: UIViewControllerRepresentable {
    let types: [UTType]
    var several = false
    let done: ([URL]) -> Void
    func makeCoordinator() -> Handler { Handler(done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = several
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Handler: NSObject, UIDocumentPickerDelegate {
        let done: ([URL]) -> Void
        init(_ done: @escaping ([URL]) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
    }
}

struct BackupView: View {
    @Environment(SettingsBackup.self) private var backup
    @Environment(ServerStore.self) private var store
    @State private var password = ""
    @State private var again = ""
    @State private var opening = ""
    @State private var picks = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var failure: String?
    @State private var confirmOff = false
    @State private var shared: Shared?
    private var drive: Date? { UserDefaults.standard.object(forKey: SettingsBackup.driveKey) as? Date }
    private struct Shared: Identifiable { let url: URL; var id: URL { url } }
    private var hasArrived: Bool { Int(store.extra?.kopie ?? 0) >= backup.sent && backup.sent > 0 }

    var body: some View {
        Form {
            if backup.isOn {
                if let problem = backup.error {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Je reservekopie loopt achter", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Theme.warm)
                            Text(problem)
                            Text("Je instellingen in de app zijn veilig. Zodra de server weer bereikbaar is, werkt de app de kopie bij.").foregroundStyle(Theme.muted)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    if let date = backup.lastSaved { LabeledContent("Laatst bijgewerkt", value: date.dayAndClock) }
                    LabeledContent("Op je server") { StateBadge(text: hasArrived ? "Ontvangen" : "Onderweg", color: hasArrived ? .green : .orange) }
                    if hasArrived, let drive = store.extra?.kopieDrive { LabeledContent("In Google Drive", value: Date(timeIntervalSince1970: drive).dayAndClock) }
                    Button(backup.isBusy ? "Bezig…" : "Werk nu bij") { Task { await backup.push(force: true); if backup.error == nil { await follow() } } }.disabled(backup.isBusy || isWorking)
                } footer: {
                    Text("Verander je iets, dan werkt de app de kopie bij zodra je hem sluit. De server haalt hem binnen twee minuten op en stuurt hem versleuteld door naar Google Drive. De laatste twintig versies blijven bewaard.")
                }
                Section {
                    NavigationLink { DriveHelpView() } label: { RowLabel("Automatisch in iCloud Drive", systemImage: "icloud", value: drive.map { Format.day($0) } ?? "Uit") }
                } footer: { Text(drive.map { Date().timeIntervalSince($0) > 7 * 86400 ? "Al een week geen kopie naar iCloud Drive. Kijk in Opdrachten of de automatisering nog aanstaat." : "Laatst meegegeven op \($0.dayAndClock.lowercased())." } ?? "Eén keer instellen, daarna gaat het vanzelf. Ook je wachtwoorden en sleutels gaan mee, versleuteld.") }
                Section {
                    Button("Bewaar een los bestand", systemImage: "square.and.arrow.up") { run { shared = Shared(url: try await backup.export()) } }.disabled(isWorking)
                } footer: { Text("Kies daarna bijvoorbeeld \"Bewaar in Bestanden\". Het heeft hetzelfde wachtwoord.") }
            } else {
                Section {
                    SecureField("Kies een wachtwoord", text: $password).textContentType(.newPassword)
                    SecureField("Herhaal het wachtwoord", text: $again).textContentType(.newPassword)
                    Button("Bewaar op mijn server") { run { try await backup.create(password: password); password = ""; again = ""; message = "De reservekopie is verstuurd. Binnen twee minuten staat hij op je server."; Task { await follow() } } }.disabled(password.count < 8 || password != again || isWorking)
                } header: { Text("Nieuwe reservekopie") } footer: {
                    Text(!again.isEmpty && password != again ? "De wachtwoorden zijn niet gelijk." : "Minstens 8 tekens. Je hoeft geen map te kiezen: de app zet de kopie zelf op je server, en die stuurt hem mee naar Google Drive. Bewaar dit wachtwoord goed, want zonder is de kopie niet te openen.")
                }
            }
            Section {
                SecureField("Wachtwoord van de reservekopie", text: $opening)
                Button("Haal terug van mijn server") { run { try await backup.restoreFromServer(password: opening); opening = ""; message = "Alles staat weer op dit apparaat." } }.disabled(opening.isEmpty || isWorking || !store.isConfigured)
                Button("Kies een los bestand") { failure = nil; message = nil; picks = true }.disabled(opening.isEmpty || isWorking)
            } header: { Text("Terugzetten") } footer: { Text("Voor je iPad, of na het opnieuw installeren van de app. De instellingen op dit apparaat worden vervangen.") }
            if let failure { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(Theme.good) }
            if isWorking || backup.isBusy { HStack { Text("Bezig…"); Spacer(); ProgressView() } }
            if backup.isOn { Button("Zet de reservekopie uit", role: .destructive) { confirmOff = true } }
            Section { Text("In de kopie staan je adressen, sleutels, wachtwoorden en indeling. Tailscale log je per apparaat één keer in.").font(.subheadline).foregroundStyle(.secondary) }
        }
        .pageTitle("Reservekopie")
        .sheet(isPresented: $picks) { FilePicker(types: [.data, .item]) { urls in if let url = urls.first { run { try await backup.restore(file: url, password: opening); opening = ""; message = "Alles staat weer op dit apparaat." } } }.ignoresSafeArea() }
        .sheet(item: $shared) { ShareSheet(urls: [$0.url]).presentationDetents([.medium, .large]) }
        .task { await store.loadExtra() }
        .confirmationDialog("Reservekopie uitzetten?", isPresented: $confirmOff, titleVisibility: .visible) { Button("Zet uit", role: .destructive) { backup.turnOff() } } message: { Text("De kopie op je server blijft staan, maar wordt niet meer bijgewerkt.") }
    }
    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        failure = nil; message = nil; isWorking = true
        Task { do { try await work() } catch { failure = error.localizedDescription }; isWorking = false }
    }
    /// Wacht tot de server meldt dat de kopie binnen is.
    private func follow() async { for _ in 0..<20 { if hasArrived { return }; try? await Task.sleep(for: .seconds(10)); await store.loadExtra() } }
}

/// Opdrachten mag wel in iCloud Drive schrijven, een zelf geïnstalleerde app niet. Daarom gaat het via een automatisering.
struct DriveHelpView: View {
    @Environment(\.openURL) private var openURL
    private let steps = ["Open Opdrachten en tik onderaan op Automatisering. Tik op het plusje.", "Kies App. Kies HomeHub en vink Is gesloten aan. Zet hem op Voer direct uit, en tik op Volgende.", "Kies Nieuwe lege automatisering. Zoek de actie Maak reservekopie van HomeHub en voeg hem toe.", "Zoek daaronder de actie Bewaar bestand en voeg hem toe.", "Klap Bewaar bestand open. Zet Vraag waar te bewaren uit, kies een map in iCloud Drive en zet Overschrijf als bestand bestaat aan.", "Tik op Gereed. Sluit HomeHub een keer en kijk in Bestanden of het bestand er staat."]
    var body: some View {
        List {
            Section { ForEach(Array(steps.enumerated()), id: \.offset) { i, s in HStack(alignment: .top, spacing: 13) { Text("\(i + 1)").font(.headline).foregroundStyle(.white).frame(width: 30, height: 30).background(Theme.accent, in: Circle()); Text(s) } }; Button("Open Opdrachten", systemImage: "arrow.up.forward.app") { openURL(URL(string: "shortcuts://")!) } } header: { Text("Eén keer instellen") } footer: { Text("Elke keer dat je HomeHub sluit, staat de nieuwste kopie in iCloud Drive. Een knop kan in Opdrachten net iets anders heten.") }
            Section("Nieuwe iPhone?") { Text("Installeer HomeHub, kies op het eerste scherm Ik heb een reservekopie en pak het bestand uit iCloud Drive. Met je wachtwoord staat alles terug: adressen, sleutels, wachtwoorden en indeling. Alleen Tailscale log je opnieuw in."); Text("De app zelf zit niet in iCloud, want hij komt niet uit de App Store. Bewaar dus ook het installatiebestand.").foregroundStyle(Theme.muted) }
        }
        .pageTitle("Kopie in iCloud Drive").navigationBarTitleDisplayMode(.inline)
    }
}
/// Op een nieuwe iPhone: bestand kiezen, wachtwoord invullen, klaar.
struct RestoreView: View {
    @Environment(SettingsBackup.self) private var backup
    @State private var file: URL?
    @State private var password = ""
    @State private var picks = false
    @State private var error: String?
    @State private var isBusy = false
    var body: some View {
        Form {
            Section { Button { picks = true } label: { HStack { Label(file == nil ? "Kies het bestand" : "Bestand gekozen", systemImage: file == nil ? "icloud.and.arrow.down" : "checkmark.circle.fill"); Spacer() } } } header: { Text("Stap 1") } footer: { Text("Het heet HomeHub reservekopie en staat in iCloud Drive, in de map die je koos.") }
            Section { SecureField("Wachtwoord van de reservekopie", text: $password); Button { run() } label: { HStack { Text("Zet alles terug").fontWeight(.semibold); Spacer(); if isBusy { ProgressView() } } }.disabled(file == nil || password.isEmpty || isBusy) } header: { Text("Stap 2") } footer: { Text("Dit is het wachtwoord dat je zelf koos bij de reservekopie. Zonder dit wachtwoord kan niemand het bestand openen.") }
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
        }
        .pageTitle("Reservekopie terugzetten").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $picks) { FilePicker(types: [.data, .item]) { file = $0.first; error = nil }.ignoresSafeArea() }
    }
    private func run() { guard let file else { return }; isBusy = true; error = nil; Task { defer { isBusy = false }; do { try await backup.restore(file: file, password: password) } catch { self.error = error.localizedDescription } } }
}
