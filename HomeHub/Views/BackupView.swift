import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @Environment(SettingsBackup.self) private var backup
    @State private var password = ""
    @State private var again = ""
    @State private var opening = ""
    private enum Pick: Identifiable { case new, repair, restore; var id: Self { self } }
    @State private var pick = Pick.new
    @State private var isPicking = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var failure: String?
    @State private var confirmOff = false

    var body: some View {
        Form {
            if backup.isOn {
                if let problem = backup.error {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Je reservekopie wordt niet bijgewerkt", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(Theme.warm)
                            Text(problem)
                            Text("Je instellingen in de app zijn veilig. Alleen de kopie in iCloud loopt achter. Kies de map één keer opnieuw, dan gaat het weer vanzelf.").foregroundStyle(Theme.muted)
                        }
                        .padding(.vertical, 4)
                        Button("Kies de map opnieuw") { choose(.repair) }.disabled(isWorking)
                        Button("Probeer het nog eens") { Task { await backup.push(force: true) } }.disabled(backup.isBusy)
                    }
                }
                Section {
                    LabeledContent("Status") { StateBadge(text: backup.error == nil ? "Werkt" : "Loopt achter", color: backup.error == nil ? .green : .orange) }
                    if let date = backup.lastSaved { LabeledContent("Laatst bijgewerkt", value: "\(Format.day(date)) \(date.formatted(date: .omitted, time: .shortened))") }
                    Button(backup.isBusy ? "Bezig…" : "Werk nu bij") { Task { await backup.push(force: true) } }.disabled(backup.isBusy)
                    Button("Zet uit", role: .destructive) { confirmOff = true }
                } footer: {
                    Text("Verander je iets in de app, dan werkt HomeHub het bestand bij zodra je de app sluit. Je iPad neemt de verandering over als je HomeHub daar opent.")
                }
            } else {
                Section {
                    SecureField("Kies een wachtwoord", text: $password).textContentType(.newPassword)
                    SecureField("Herhaal het wachtwoord", text: $again).textContentType(.newPassword)
                    Button("Kies een map en maak de kopie") { choose(.new) }.disabled(password.count < 8 || password != again || isWorking)
                } header: { Text("Nieuwe reservekopie") } footer: {
                    Text(!again.isEmpty && password != again ? "De wachtwoorden zijn niet gelijk." : "Minstens 8 tekens. Kies daarna in iCloud Drive een map, bijvoorbeeld een nieuwe map HomeHub. De app zet het bestand er zelf in. Bewaar dit wachtwoord goed: zonder is de kopie niet te openen.")
                }
                Section {
                    SecureField("Wachtwoord van de reservekopie", text: $opening)
                    Button("Kies de map met de kopie") { choose(.restore) }.disabled(opening.isEmpty || isWorking)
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
        .fileImporter(isPresented: $isPicking, allowedContentTypes: pick == .restore ? [.folder, .data, .item] : [.folder]) { result in
            let what = pick
            Task {
                isWorking = true
                defer { isWorking = false }
                do {
                    let url = try result.get()
                    switch what {
                    case .new: try await backup.create(in: url, password: password); message = "De reservekopie staat in de map die je koos."; password = ""; again = ""
                    case .repair: try await backup.repair(url); message = "De reservekopie is weer bijgewerkt."
                    case .restore: try await backup.restore(url, password: opening); message = "Alles staat weer op dit apparaat."; opening = ""
                    }
                    failure = nil
                } catch { failure = error.localizedDescription; message = nil }
            }
        }
        .confirmationDialog("Reservekopie uitzetten?", isPresented: $confirmOff, titleVisibility: .visible) { Button("Zet uit", role: .destructive) { backup.turnOff() } } message: { Text("Het bestand in iCloud Drive blijft staan, maar wordt niet meer bijgewerkt.") }
    }
    private func choose(_ new: Pick) { pick = new; failure = nil; message = nil; isPicking = true }
}
