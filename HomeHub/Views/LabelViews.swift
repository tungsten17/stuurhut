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
                    NavigationLink {
                        PaperlessShareView(pdf: pdf) {
                            dismiss()
                            Task { try? await Task.sleep(for: .milliseconds(700)); store.alert = AppAlert(title: "Verstuurd", message: "Paperless verwerkt \(pdf.title) nu.") }
                        }
                    } label: { choice("Toevoegen aan Paperless", "doc.badge.plus") }
                        .buttonStyle(.bordered)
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

private struct PaperlessShareView: View {
    let pdf: SharedPDF
    let onDone: () -> Void
    @Environment(ServicesStore.self) private var services
    var body: some View {
        if services.secrets[.paperless] == nil {
            ConnectPrompt(service: .paperless, text: "Daarna kun je deze pdf versturen.")
        } else {
            SendDocumentView(draft: Draft(data: pdf.data, filename: pdf.filename, mime: "application/pdf", pages: nil, title: pdf.title)) { _, _ in onDone() }
                .navigationBarBackButtonHidden()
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
