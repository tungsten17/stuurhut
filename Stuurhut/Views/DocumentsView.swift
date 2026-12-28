import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Een document dat klaarstaat om naar Paperless te gaan.
private struct Draft: Identifiable {
    let id = UUID()
    let data: Data
    let filename: String
    let mime: String
    let pages: Int?
    var title: String
}

struct DocumentsView: View {
    var startsScanning = false
    var showsClose = false
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var documents: [PaperlessDocument] = []
    @State private var search = ""
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var isScanning = false
    @State private var isImporting = false
    @State private var draft: Draft?
    @State private var didStart = false
    @State private var sent: String?

    var body: some View {
        Group {
            if services.secrets[.paperless] == nil {
                ConnectPrompt(service: .paperless, text: "Dan kun je documenten scannen, versturen en terugzoeken.")
            } else if services.baseURL(.paperless, store) == nil {
                ServiceUnavailable(service: .paperless).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { list }
        }
        .navigationTitle("Documenten")
        .toolbar { if showsClose { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } } }
        .onAppear {
            guard startsScanning, !didStart, services.secrets[.paperless] != nil else { return }
            didStart = true
            scan()
        }
    }

    private var list: some View {
        List {
            Section {
                Button { scan() } label: { Label("Scan document", systemImage: "doc.viewfinder").font(.body.weight(.semibold)) }
                Button { isImporting = true } label: { Label("Kies pdf of foto", systemImage: "folder") }
                if let sent { Label(sent, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(.secondary) }
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
            Section(search.isEmpty ? "Laatst toegevoegd" : "Resultaten") {
                ForEach(documents) { d in
                    NavigationLink { DocumentPreview(document: d) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.title).lineLimit(2)
                            if let created = d.created { Text(day(created)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                if hasLoaded && documents.isEmpty { Text("Geen documenten gevonden").foregroundStyle(.secondary) }
            }
        }
        .searchable(text: $search, prompt: "Zoek in je documenten")
        .refreshable { await load() }
        .task(id: "\(search)|\(services.baseURL(.paperless, store)?.absoluteString ?? "")") {
            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { await load() }
        }
        .fullScreenCover(isPresented: $isScanning) {
            Scanner { images in
                isScanning = false
                guard let images, !images.isEmpty else { return }
                let name = "Scan \(Date().formatted(.iso8601.year().month().day()))"
                let data = Self.pdf(images)
                Task { try? await Task.sleep(for: .milliseconds(500)); draft = Draft(data: data, filename: name + ".pdf", mime: "application/pdf", pages: images.count, title: name) }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf, .jpeg, .png]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let failure): store.show("Bestand openen", failure)
            }
        }
        .sheet(item: $draft) { item in
            NavigationStack { SendDocumentView(draft: item) { title in sent = "\(title) is verstuurd. Paperless verwerkt het nu."; await load() } }
        }
    }

    private func scan() {
        if VNDocumentCameraViewController.isSupported { isScanning = true }
        else { store.alert = AppAlert(title: "Scannen", message: "Dit apparaat kan geen documenten scannen.") }
    }

    private func read(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/pdf"
            draft = Draft(data: data, filename: url.lastPathComponent, mime: mime, pages: nil, title: url.deletingPathExtension().lastPathComponent)
        } catch { store.show("Bestand openen", error) }
    }

    /// Maakt één pdf in A4-breedte, met de foto's als jpeg zodat het bestand klein blijft.
    static func pdf(_ images: [UIImage]) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for image in images {
                let page = CGRect(x: 0, y: 0, width: 595, height: 595 * image.size.height / max(image.size.width, 1))
                context.beginPage(withBounds: page, pageInfo: [:])
                (image.jpegData(compressionQuality: 0.7).flatMap(UIImage.init(data:)) ?? image).draw(in: page)
            }
        }
    }

    private func day(_ text: String) -> String {
        let parts = text.prefix(10).split(separator: "-")
        return parts.count == 3 ? "\(parts[2])-\(parts[1])-\(parts[0])" : text
    }

    private func load() async {
        guard let client = services.paperless(store) else { return }
        do {
            documents = try await client.documents(search: search.trimmingCharacters(in: .whitespaces))
            hasLoaded = true
            error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

private struct SendDocumentView: View {
    let draft: Draft
    let onSent: (String) async -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("Titel", text: $title)
            } footer: {
                Text([draft.pages.map { $0 == 1 ? "1 pagina" : "\($0) pagina's" }, Format.bytes(Double(draft.data.count))].compactMap { $0 }.joined(separator: " · "))
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if draft.mime == "application/pdf" {
                PDFPreview(data: draft.data).frame(height: 380).listRowInsets(EdgeInsets())
            } else if let image = UIImage(data: draft.data) {
                Image(uiImage: image).resizable().scaledToFit().listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Naar Paperless")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() }.disabled(isSending) }
            ToolbarItem(placement: .confirmationAction) {
                if isSending { ProgressView() } else { Button("Verstuur") { Task { await send() } } }
            }
        }
        .interactiveDismissDisabled()
        .onAppear { title = draft.title }
    }

    private func send() async {
        guard let client = services.paperless(store) else { error = "Paperless is niet bereikbaar."; return }
        isSending = true
        defer { isSending = false }
        do {
            try await client.upload(draft.data, filename: draft.filename, title: title.trimmingCharacters(in: .whitespaces), mime: draft.mime)
            await onSent(title.isEmpty ? draft.filename : title)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct DocumentPreview: View {
    let document: PaperlessDocument
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var data: Data?
    @State private var file: URL?
    @State private var error: String?

    var body: some View {
        Group {
            if let data { PDFPreview(data: data).ignoresSafeArea(edges: .bottom) }
            else if let error { ContentUnavailableView("Openen lukt niet", systemImage: "exclamationmark.triangle", description: Text(error)) }
            else { ProgressView() }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let file { ShareLink(item: file) } }
        .task {
            guard data == nil, let client = services.paperless(store) else { return }
            do {
                let loaded = try await client.preview(document.id)
                data = loaded
                let name = document.title.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".pdf")
                try? loaded.write(to: url, options: .completeFileProtection)
                file = url
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
        .onDisappear { if let file { try? FileManager.default.removeItem(at: file) } }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(data: data)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}

private struct Scanner: UIViewControllerRepresentable {
    let onFinish: ([UIImage]?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onFinish) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]?) -> Void
        init(_ onFinish: @escaping ([UIImage]?) -> Void) { self.onFinish = onFinish }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onFinish(nil) }
    }
}
