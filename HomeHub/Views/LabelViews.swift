import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Een pdf die je vanuit een andere app met HomeHub deelt.
struct SharedPDF: Identifiable, Equatable {
    private(set) var id = UUID()
    let data: Data
    let filename: String
    var title: String { (filename as NSString).deletingPathExtension }

    init?(url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let raw = try? Data(contentsOf: url) else { return nil }
        if PDFDocument(data: raw) != nil { data = raw }
        else if let image = UIImage(data: raw) { data = DocumentsView.pdf([image]) } // Een foto wordt een pdf van één pagina.
        else { return nil }
        filename = url.deletingPathExtension().lastPathComponent + ".pdf"
    }

    /// Een pdf die via de deelknop binnenkomt.
    init?(data: Data, filename: String) {
        guard PDFDocument(data: data) != nil else { return nil }
        self.data = data; self.filename = filename.lowercased().hasSuffix(".pdf") ? filename : filename + ".pdf"
    }

    /// Voegt bestanden die je tegelijk deelt samen tot één pdf.
    init?(joining list: [SharedPDF]) {
        guard let first = list.first else { return nil }
        guard list.count > 1 else { self = first; return }
        let result = PDFDocument()
        for item in list {
            guard let part = PDFDocument(data: item.data) else { continue }
            for index in 0..<part.pageCount { if let page = part.page(at: index) { result.insert(page, at: result.pageCount) } }
        }
        guard let data = result.dataRepresentation() else { return nil }
        self.data = data
        filename = first.filename
    }
}

extension Router {
    /// iOS zet een gedeeld bestand als kopie klaar in de map Inbox van de app.
    func receive(_ url: URL, _ store: ServerStore) {
        guard url.isFileURL else { return }
        if let pdf = SharedPDF(url: url) { arriving.append(pdf) }
        if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        collecting?.cancel()
        collecting = Task {
            // Deel je meerdere bestanden, dan komen ze kort na elkaar binnen.
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            let pdf = SharedPDF(joining: arriving)
            arriving = []
            // Wat al openstaat eerst sluiten, anders kan het nieuwe scherm er niet bovenop.
            let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
            if root?.presentedViewController != nil {
                shared = nil
                root?.dismiss(animated: false)
                try? await Task.sleep(for: .milliseconds(600))
            }
            if let pdf { shared = pdf } else { store.alert = AppAlert(title: "Bestand openen", message: "HomeHub kan dit bestand niet openen. Deel een pdf of een foto.") }
        }
    }
}

/// De vraag na het delen: label printen of naar Paperless?
struct SharedPDFView: View {
    let pdf: SharedPDF
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PDFPreview(data: pdf.data)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Wat wil je hiermee doen?").font(.headline)
                    NavigationLink { LabelPrintView(pdf: pdf.data) { dismiss() } } label: { choice("Label printen", "printer") }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                    if services.secrets[.paperless] == nil { NavigationLink { ConnectPrompt(service: .paperless, text: "Daarna kun je deze pdf versturen.") } label: { choice("Toevoegen aan Paperless", "doc.badge.plus") }.buttonStyle(.bordered) }
                    else { Button { Outbox.shared.put(pdf, services, store); dismiss() } label: { choice("Toevoegen aan Paperless", "doc.badge.plus") }.buttonStyle(.bordered) }
                    if services.secrets[.mealie] != nil {
                        Button { let data = pdf.data; dismiss(); Task { try? await Task.sleep(for: .milliseconds(600)); router.recipe = IncomingRecipe(pdf: data) } } label: { choice("Recept", "fork.knife") }.buttonStyle(.bordered)
                    }
                }
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
            .pageTitle(pdf.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
        }
        .task { if store.containers.isEmpty { await store.loadContainers() } }
    }
    private func choice(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.body.weight(.semibold)).frame(maxWidth: .infinity)
    }
}

/// Documenten die naar Paperless gaan. Lukt het niet meteen, dan bewaart de app ze en probeert het later weer.
@MainActor @Observable
final class Outbox {
    static let shared = Outbox()
    private struct Item: Codable { let title, filename: String; let data: Data }
    private let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("naar-paperless")
    @ObservationIgnored private var isBusy = false
    func put(_ pdf: SharedPDF, _ services: ServicesStore, _ store: ServerStore) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let item = Item(title: pdf.title, filename: pdf.filename, data: pdf.data)
        guard let data = try? PropertyListEncoder().encode(item), (try? data.write(to: folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000)).plist"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { store.alert = AppAlert(title: "Paperless", message: "Het bestand kon niet worden bewaard op je iPhone."); return }
        Toast.shared.show("Naar Paperless: \(pdf.title)", "arrow.up.doc")
        Task { await flush(services, store) }
    }
    func flush(_ services: ServicesStore, _ store: ServerStore) async {
        guard !isBusy else { return }
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { return }
        isBusy = true
        // Ga je meteen terug naar de andere app, dan krijgt het versturen nog even tijd.
        let time = UIApplication.shared.beginBackgroundTask()
        defer { isBusy = false; UIApplication.shared.endBackgroundTask(time) }
        if store.containers.isEmpty { await store.loadContainers() }
        guard let client = services.paperless(store) else { Toast.shared.show("Paperless is niet bereikbaar. Ik probeer het later weer.", "clock"); return }
        for file in files {
            guard let data = try? Data(contentsOf: file), let item = try? PropertyListDecoder().decode(Item.self, from: data) else { try? FileManager.default.removeItem(at: file); continue }
            do {
                let job = try await client.upload(item.data, filename: item.filename, title: item.title, mime: "application/pdf")
                try? FileManager.default.removeItem(at: file)
                if let job, case .refused(let why) = try? await client.result(of: job, patience: 60) { store.alert = AppAlert(title: item.title, message: why) } else { Toast.shared.show("\(item.title) staat in Paperless", "checkmark.circle.fill") }
            } catch ServiceError.http(_, let code, let why) where (400..<500).contains(code) && code != 408 {
                try? FileManager.default.removeItem(at: file)
                store.alert = AppAlert(title: item.title, message: why ?? "Paperless neemt dit bestand niet aan.")
            } catch { Toast.shared.show("Nog niet verstuurd. Ik probeer het later weer.", "clock"); return }
        }
    }
}
/// Een korte melding die vanzelf weer weggaat.
@MainActor @Observable
final class Toast {
    static let shared = Toast()
    private(set) var text: String?
    private(set) var icon = "checkmark.circle.fill"
    @ObservationIgnored private var hide: Task<Void, Never>?
    func show(_ new: String, _ symbol: String) {
        withAnimation(.snappy) { text = new; icon = symbol }
        UIAccessibility.post(notification: .announcement, argument: new)
        hide?.cancel(); hide = Task { try? await Task.sleep(for: .seconds(3.5)); if !Task.isCancelled { withAnimation(.snappy) { text = nil } } }
    }
}
struct ToastView: View {
    var body: some View {
        if let text = Toast.shared.text {
            Label(text, systemImage: Toast.shared.icon).font(.system(size: 15, weight: .semibold)).lineLimit(2).padding(.horizontal, 18).padding(.vertical, 13)
                .background(.regularMaterial, in: Capsule()).overlay { Capsule().strokeBorder(Theme.line) }.shadow(color: .black.opacity(0.2), radius: 12, y: 4)
                .padding(.horizontal, 20).padding(.top, 8).frame(maxHeight: .infinity, alignment: .top).transition(.move(edge: .top).combined(with: .opacity)).allowsHitTesting(false)
        }
    }
}

/// Toont hoe de labels eruit komen te zien en print ze.
struct LabelPrintView: View {
    let pdf: Data
    let onDone: () -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var images: [Int: UIImage] = [:]
    @State private var count = 1
    @State private var page = 1
    @State private var error: String?
    @State private var printError: String?
    @State private var isPrinting = false
    @State private var printed: Int?

    private var printer: LabelPrinter? { services.baseURL(.labels, store).map(LabelPrinter.init) }

    var body: some View {
        Group {
            if let printed {
                ContentUnavailableView {
                    Label(printed == 1 ? "Je label is geprint" : "Je \(printed) labels zijn geprint", systemImage: "checkmark.circle")
                } actions: { Button("Klaar", action: onDone).buttonStyle(.borderedProminent).tint(Theme.accent) }
            } else if printer == nil {
                ServiceUnavailable(service: .labels)
            } else if let error {
                ContentUnavailableView { Label("Label maken lukt niet", systemImage: "exclamationmark.triangle") } description: { Text(error) } actions: {
                    Button("Probeer opnieuw") { Task { await load(1) } }
                }
            } else {
                preview
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageTitle("Label printen")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: printer?.base) { await load(1) }
    }

    private var preview: some View {
        VStack(spacing: 12) {
            TabView(selection: $page) {
                ForEach(1...max(count, 1), id: \.self) { n in
                    Group {
                        if let image = images[n] {
                            Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                                .background(.white).clipShape(RoundedRectangle(cornerRadius: 8)).shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                                .accessibilityLabel("Voorbeeld van label \(n)")
                        } else { ProgressView("Label maken…") }
                    }
                    .padding(24)
                    .task { await load(n) }
                    .tag(n)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if count > 1 { Text("Label \(page) van \(count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            if let printError { Label(printError, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.red).padding(.horizontal) }
            Button { Task { await print() } } label: {
                HStack(spacing: 8) {
                    if isPrinting { ProgressView().tint(.white) }
                    Text(isPrinting ? "Printen…" : count == 1 ? "Print label" : "Print \(count) labels").font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large)
            .disabled(isPrinting || images[1] == nil)
            .padding(.horizontal).padding(.bottom, 12)
        }
        .background { PageBackground() }
    }

    private func load(_ n: Int) async {
        guard images[n] == nil, let printer else { return }
        do {
            let reply = try await printer.preview(pdf, label: n)
            images[n] = UIImage(data: reply.image)
            count = reply.count
            error = images[n] == nil ? "De labelprinter gaf geen afbeelding terug." : nil
        } catch is CancellationError {} catch { if n == 1 { self.error = error.localizedDescription } }
    }

    private func print() async {
        guard let printer, !isPrinting else { return }
        isPrinting = true
        printError = nil
        defer { isPrinting = false }
        do { printed = try await printer.print(pdf) } catch { printError = error.localizedDescription }
    }
}

/// Labels printen zonder een andere app: kies zelf een pdf.
struct LabelsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var pdf: SharedPDF?
    @State private var isPicking = false

    var body: some View {
        Group {
            if let pdf { LabelPrintView(pdf: pdf.data) { dismiss() }.id(pdf.id) }
            else {
                ContentUnavailableView {
                    Label("Kies een pdf", systemImage: "printer")
                } description: { Text("Of deel een pdf vanuit een andere app en kies HomeHub.") } actions: {
                    Button("Kies pdf") { isPicking = true }.buttonStyle(.borderedProminent).tint(Theme.accent)
                }
            }
        }
        .pageTitle("Label printen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if pdf != nil { Button("Andere pdf") { isPicking = true } } }
        .sheet(isPresented: $isPicking) {
            FilePicker(types: [.pdf]) { urls in
                guard let url = urls.first else { return }
                if let chosen = SharedPDF(url: url) { pdf = chosen }
                else { store.alert = AppAlert(title: "Label printen", message: "HomeHub kan dit bestand niet als pdf lezen.") }
            }
            .ignoresSafeArea()
        }
    }
}
