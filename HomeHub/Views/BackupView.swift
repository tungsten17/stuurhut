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
