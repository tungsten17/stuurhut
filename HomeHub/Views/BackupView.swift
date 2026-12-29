import SwiftUI
import UniformTypeIdentifiers

/// Het versleutelde bestand, voor het opslagvenster van iOS.
struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupView: View {
    @Environment(SettingsBackup.self) private var backup
    @State private var password = ""
    @State private var again = ""
    @State private var opening = ""
    @State private var file: BackupFile?
    @State private var isSaving = false
    @State private var isPicking = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var failure: String?
    @State private var confirmOff = false

    var body: some View {
        Form {
            if backup.isOn {
                Section {
                    LabeledContent("Status") { StateBadge(text: backup.error == nil ? "Staat aan" : "Let op", color: backup.error == nil ? .green : .orange) }
                    if let date = backup.lastSaved { LabeledContent("Laatst bijgewerkt", value: "\(Format.day(date)) \(date.formatted(date: .omitted, time: .shortened))") }
                    Button(backup.isBusy ? "Bezig…" : "Werk nu bij") { Task { await backup.push(force: true) } }.disabled(backup.isBusy)
                    Button("Zet uit", role: .destructive) { confirmOff = true }
                } footer: {
                    Text(backup.error ?? "Verander je iets in de app, dan werkt HomeHub het bestand bij zodra je de app sluit. Je iPad neemt de verandering over als je HomeHub daar opent.")
                }
            } else {
                Section {
                    SecureField("Kies een wachtwoord", text: $password).textContentType(.newPassword)
                    SecureField("Herhaal het wachtwoord", text: $again).textContentType(.newPassword)
                    Button("Maak reservekopie") { Task { await create() } }.disabled(password.count < 8 || password != again || isWorking)
                } header: { Text("Nieuwe reservekopie") } footer: {
                    Text(!again.isEmpty && password != again ? "De wachtwoorden zijn niet gelijk." : "Minstens 8 tekens. Kies daarna een map in iCloud Drive. Bewaar dit wachtwoord goed: zonder is het bestand niet te openen.")
                }
                Section {
                    SecureField("Wachtwoord van de reservekopie", text: $opening)
                    Button("Kies het bestand") { isPicking = true }.disabled(opening.isEmpty || isWorking)
                } header: { Text("Bestaande reservekopie") } footer: {
                    Text("Voor je iPad, of na het opnieuw installeren van de app. De instellingen op dit apparaat worden vervangen.")
                }
            }
            if let failure { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
            if isWorking || backup.isBusy { HStack { Text("Bezig…"); Spacer(); ProgressView() } }
            Section { Text("In het bestand staan je adressen, sleutels, wachtwoorden en indeling. Tailscale log je per apparaat één keer in.").font(.subheadline).foregroundStyle(.secondary) }
        }
        .pageTitle("Reservekopie in iCloud")
        .fileExporter(isPresented: $isSaving, document: file, contentType: .data, defaultFilename: "HomeHub reservekopie.homehub") { result in
            do { try backup.attach(try result.get()); message = "De reservekopie staat in de map die je koos."; password = ""; again = "" } catch { failure = error.localizedDescription }
            file = nil
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.data, .item]) { result in
            Task {
                isWorking = true
                defer { isWorking = false }
                do { try await backup.restore(try result.get(), password: opening); message = "Alles staat weer op dit apparaat."; failure = nil; opening = "" } catch { failure = error.localizedDescription; message = nil }
            }
        }
        .confirmationDialog("Reservekopie uitzetten?", isPresented: $confirmOff, titleVisibility: .visible) { Button("Zet uit", role: .destructive) { backup.turnOff() } } message: { Text("Het bestand in iCloud Drive blijft staan, maar wordt niet meer bijgewerkt.") }
    }
    private func create() async {
        isWorking = true
        defer { isWorking = false }
        do { file = BackupFile(data: try await backup.create(password: password)); failure = nil; isSaving = true } catch { failure = error.localizedDescription }
    }
}
