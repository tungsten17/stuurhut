import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Een document dat klaarstaat om naar Paperless te gaan.
struct Draft: Identifiable, Hashable {
    static func == (a: Draft, b: Draft) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    let id = UUID()
    let data: Data
    let filename: String
    let mime: String
    let pages: Int?
    var title: String
}

/// Je archief: gesorteerd op maand, afzender of soort, met filters en acties.
struct DocumentsView: View {
    var startsScanning = false
    var showsClose = false
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @AppStorage("documentGrouping") private var groupingName = DocumentGrouping.month.rawValue
    @AppStorage("documentGrid") private var isGrid = false
    @State private var documents: [PaperlessDocument] = []
    @State private var catalog = PaperlessCatalog()
    @State private var filters: [PaperlessKind: Int] = [:]
    @State private var search = ""
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var isScanning = false
    @State private var isImporting = false
    @State private var isPickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var draft: Draft?
    @State private var didStart = false
    @State private var uploads = UploadQueue.shared
    @State private var editing: PaperlessDocument?
    @State private var deleting: [PaperlessDocument] = []
    @State private var selection: Set<Int> = []
    @State private var isSelecting = false
    @State private var files = DocumentFiles()

    private var grouping: DocumentGrouping { DocumentGrouping(rawValue: groupingName) ?? .month }
    private var shown: [PaperlessDocument] {
        documents.filter { d in
            filters.allSatisfy { kind, id in
                switch kind {
                case .correspondents: return d.correspondent == id
                case .document_types: return d.document_type == id
                case .tags: return d.tags?.contains(id) ?? false
                }
            }
        }
    }
    private var chosen: [PaperlessDocument] { documents.filter { selection.contains($0.id) } }

    var body: some View {
        Group {
            if services.secrets[.paperless] == nil {
                ConnectPrompt(service: .paperless, text: "Dan kun je documenten scannen, versturen en terugzoeken.")
            } else if services.baseURL(.paperless, store) == nil {
                ServiceUnavailable(service: .paperless).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { archive }
        }
        .navigationTitle(isSelecting ? (selection.isEmpty ? "Kies documenten" : "\(selection.count) gekozen") : "Documenten")
        .toolbar { if showsClose { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } } }
        .onAppear {
            guard startsScanning, !didStart, services.secrets[.paperless] != nil else { return }
            didStart = true
            scan()
        }
    }

    private var archive: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14, pinnedViews: []) {
                if !isSelecting && search.isEmpty { addButtons }
                UploadsPanel(queue: uploads) { await load() }
                if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
                filterBar
                ForEach(grouping.groups(shown, catalog)) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(group.title).font(.title3.weight(.semibold))
                            Spacer()
                            Text("\(group.documents.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        if isGrid { grid(group.documents) } else { rows(group.documents) }
                    }
                    .padding(.top, 8)
                }
                if hasLoaded && shown.isEmpty { ContentUnavailableView("Geen documenten gevonden", systemImage: "doc.text.magnifyingglass") }
            }
            .padding(.horizontal).padding(.bottom)
        }
        .background(Color(.systemGroupedBackground))
        .overlay { if !hasLoaded && error == nil { ProgressView() } else if files.isBusy { ProgressView("Document ophalen…").padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) } }
        .searchable(text: $search, prompt: "Zoek op titel of inhoud")
        .refreshable { await load() }
        .task(id: "\(search)|\(services.baseURL(.paperless, store)?.absoluteString ?? "")") {
            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { await load() }
        }
        .toolbar { tools }
        .safeAreaInset(edge: .bottom) { if isSelecting { selectionBar } }
        .fullScreenCover(isPresented: $isScanning) {
            Scanner { images in
                isScanning = false
                guard let images, !images.isEmpty else { return }
                prepare(images, name: "Scan")
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf, .image, .plainText], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await uploads.add(files: urls, services.paperless(store)); await load() }
            case .failure(let failure): error = "Bestand openen lukt niet: \(failure.localizedDescription)"
            }
        }
        #if DEBUG
        .task { if ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] == "upload" { try? await Task.sleep(for: .seconds(3)); await uploads.add(files: [Self.testFile("Factuur internet"), Self.testFile("Dubbel")], services.paperless(store)); await load() } }
        #endif
        .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, items in if !items.isEmpty { Task { await read(items) } } }
        // Geen venster maar een gewoon scherm: een venster opent niet als de fotokiezer of scanner nog aan het sluiten is.
        .navigationDestination(item: $draft) { item in
            SendDocumentView(draft: item) { title, job in Task { await uploads.follow(title, job, services.paperless(store)); await load() } }.navigationBarBackButtonHidden()
        }
        .sheet(item: $editing) { item in NavigationStack { EditDocumentView(document: item, catalog: $catalog) { await load() } }.lockable() }
        .documentSheets(files)
        .confirmationDialog(deleting.count == 1 ? "\(deleting[0].title) verwijderen?" : "\(deleting.count) documenten verwijderen?",
                            isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }), titleVisibility: .visible) {
            let list = deleting
            Button("Verwijder", role: .destructive) { Task { await delete(list) } }
        } message: { Text("Je vindt ze nog een tijdje terug in de prullenbak van Paperless.") }
    }

    private var addButtons: some View {
        HStack(spacing: 10) {
            ActionTile(title: "Scan", icon: "doc.viewfinder", color: .indigo) { scan() }
            ActionTile(title: "Foto's", icon: "photo.on.rectangle", color: .orange) { isPickingPhotos = true }
            ActionTile(title: "Bestand", icon: "folder.fill", color: .blue) { isImporting = true }
        }
        .padding(.top, 6)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PaperlessKind.allCases, id: \.self) { kind in
                    let active = catalog.name(kind, filters[kind])
                    Menu {
                        if active != nil { Button("Alles tonen", systemImage: "xmark") { filters[kind] = nil } }
                        ForEach(catalog[kind]) { item in
                            Button { filters[kind] = item.id } label: {
                                if filters[kind] == item.id { Label(item.name, systemImage: "checkmark") } else { Text(item.name) }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(active ?? kind.title).lineLimit(1)
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                        }
                        .font(.subheadline.weight(active == nil ? .regular : .semibold))
                        .foregroundStyle(active == nil ? Color.primary : Color.white)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(active == nil ? Color(.secondarySystemGroupedBackground) : Color.accentColor, in: Capsule())
                    }
                }
                if !filters.isEmpty { Button("Wis") { filters = [:] }.font(.subheadline) }
            }
        }
        .scrollClipDisabled()
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if isSelecting { Button("Gereed") { isSelecting = false; selection = [] } }
            else {
                Menu {
                    Picker("Sorteer op", selection: $groupingName) { ForEach(DocumentGrouping.allCases, id: \.rawValue) { Text($0.rawValue) } }
                    Picker("Weergave", selection: $isGrid) {
                        Label("Lijst", systemImage: "list.bullet").tag(false)
                        Label("Voorbeelden", systemImage: "square.grid.2x2").tag(true)
                    }
                    Button("Kies meerdere", systemImage: "checkmark.circle") { isSelecting = true }
                } label: { Label("Sorteren en weergave", systemImage: "line.3.horizontal.decrease") }
            }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 10) {
            ActionTile(title: "Deel", icon: "square.and.arrow.up") { let list = chosen; Task { await files.share(list, services.paperless(store), store) } }
            ActionTile(title: "Print", icon: "printer.fill") { let list = chosen; Task { await files.print(list, services.paperless(store), store) } }
            ActionTile(title: "Verwijder", icon: "trash.fill", color: .red) { deleting = chosen }
        }
        .disabled(selection.isEmpty || files.isBusy)
        .padding(.horizontal).padding(.vertical, 10).background(.bar)
    }

    // MARK: Documenten

    private func rows(_ list: [PaperlessDocument]) -> some View {
        VStack(spacing: 0) {
            ForEach(list) { d in
                item(d) {
                    HStack(spacing: 14) {
                        DocumentThumbnail(id: d.id).frame(width: 46, height: 62)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(d.title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                            Text(details(d)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            if let tags = d.tags, !tags.isEmpty { DocumentTags(ids: tags, catalog: catalog) }
                        }
                        Spacer(minLength: 0)
                        if isSelecting { mark(d) } else { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel)) }
                    }
                    .padding(12).contentShape(Rectangle())
                }
                if d.id != list.last?.id { Divider().padding(.leading, 72) }
            }
        }
        .card()
    }
    private func grid(_ list: [PaperlessDocument]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], alignment: .leading, spacing: 18) {
            ForEach(list) { d in
                item(d) {
                    VStack(alignment: .leading, spacing: 6) {
                        Color.clear.aspectRatio(0.72, contentMode: .fit).overlay { DocumentThumbnail(id: d.id) }
                            .overlay(alignment: .topTrailing) { if isSelecting { mark(d).padding(6) } }
                        Text(d.title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                        Text(details(d)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
    private func mark(_ d: PaperlessDocument) -> some View {
        let isOn = selection.contains(d.id)
        return Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .accessibilityLabel(isOn ? "Gekozen" : "Niet gekozen")
    }
    /// Wat al in de kop staat, herhalen we niet.
    private func details(_ d: PaperlessDocument) -> String {
        let sender = grouping == .correspondent ? catalog.name(.document_types, d.document_type) : catalog.name(.correspondents, d.correspondent)
        return [sender, Self.date(d.day)].compactMap { $0 }.joined(separator: " · ")
    }
    static func date(_ iso: String) -> String? {
        let p = iso.split(separator: "-")
        return p.count == 3 ? "\(p[2])-\(p[1])-\(p[0])" : nil
    }

    @ViewBuilder private func item<Content: View>(_ d: PaperlessDocument, @ViewBuilder _ content: () -> Content) -> some View {
        if isSelecting {
            Button { if selection.remove(d.id) == nil { selection.insert(d.id) } } label: { content() }.buttonStyle(.plain)
        } else {
            NavigationLink { DocumentView(document: d, catalog: $catalog) { await load() } } label: { content() }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Deel", systemImage: "square.and.arrow.up") { Task { await files.share([d], services.paperless(store), store) } }
                    Button("Print", systemImage: "printer") { Task { await files.print([d], services.paperless(store), store) } }
                    Button("Pas aan", systemImage: "pencil") { editing = d }
                    Button("Verwijder", systemImage: "trash", role: .destructive) { deleting = [d] }
                }
        }
    }

    private func delete(_ list: [PaperlessDocument]) async {
        guard let client = services.paperless(store) else { return }
        do { for d in list { try await client.delete(d.id) } } catch { store.show("Verwijderen", error) }
        isSelecting = false
        selection = []
        await load()
    }

    /// Zet foto's of scans om naar één pdf en vraagt daarna om een titel.
    private func prepare(_ images: [UIImage], name: String) {
        let title = "\(name) \(Date().formatted(.iso8601.year().month().day()))"
        let data = Self.pdf(images)
        draft = Draft(data: data, filename: title + ".pdf", mime: "application/pdf", pages: images.count, title: title)
    }
    private func read(_ items: [PhotosPickerItem]) async {
        var images: [UIImage] = []
        for item in items { if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image) } }
        photos = []
        if images.isEmpty { error = "Deze foto's konden niet worden geopend." } else { prepare(images, name: "Foto") }
    }

    private func scan() {
        if VNDocumentCameraViewController.isSupported { isScanning = true }
        else { error = "Dit apparaat kan geen documenten scannen." }
    }

    /// Maakt één pdf in A4-breedte, met de foto's als jpeg zodat het bestand klein blijft.
    #if DEBUG
    static func testFile(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".pdf")
        try? UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { $0.beginPage() }.write(to: url)
        return url
    }
    #endif
    nonisolated static func pdf(_ images: [UIImage]) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for image in images {
                let page = CGRect(x: 0, y: 0, width: 595, height: 595 * image.size.height / max(image.size.width, 1))
                context.beginPage(withBounds: page, pageInfo: [:])
                (image.jpegData(compressionQuality: 0.7).flatMap(UIImage.init(data:)) ?? image).draw(in: page)
            }
        }
    }

    private func load() async {
        guard let client = services.paperless(store) else { return }
        do {
            let found = try await client.allDocuments(search: search.trimmingCharacters(in: .whitespaces))
            if Task.isCancelled { return }
            documents = found
            hasLoaded = true
            error = nil
            if let fresh = try? await client.catalog() { catalog = fresh }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

/// Bestanden die naar Paperless gaan. Blijft bestaan als je naar een ander scherm gaat.
@MainActor @Observable
final class UploadQueue {
    enum State: Equatable { case sending, processing, done, busy, failed(String) }
    struct Item: Identifiable { let id = UUID(); let title: String; var state: State; var draft: Draft? }
    static let shared = UploadQueue()
    private(set) var items: [Item] = []

    func add(files: [URL], _ client: Paperless?) async {
        for url in files {
            let title = url.deletingPathExtension().lastPathComponent
            guard let draft = await Task.detached(operation: { Self.read(url) }).value else {
                items.insert(Item(title: title, state: .failed("Dit bestand kan niet worden geopend"), draft: nil), at: 0)
                continue
            }
            let item = Item(title: title, state: .sending, draft: draft)
            items.insert(item, at: 0)
            await send(item.id, client)
        }
    }
    func retry(_ id: UUID, _ client: Paperless?) async { await send(id, client) }
    func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    /// Volgt een document dat al is verstuurd.
    func follow(_ title: String, _ job: String?, _ client: Paperless?) async {
        let item = Item(title: title, state: .processing, draft: nil)
        items.insert(item, at: 0)
        await wait(item.id, job, client)
    }

    private func send(_ id: UUID, _ client: Paperless?) async {
        guard let draft = items.first(where: { $0.id == id })?.draft else { return }
        guard let client else { set(id, .failed("Paperless is niet bereikbaar")); return }
        set(id, .sending)
        do {
            let job = try await client.upload(draft.data, filename: draft.filename, title: draft.title, mime: draft.mime)
            set(id, .processing)
            await wait(id, job, client)
        } catch { set(id, .failed(error.localizedDescription)) }
    }
    private func wait(_ id: UUID, _ job: String?, _ client: Paperless?) async {
        guard let job, let client else { set(id, .busy); return }
        switch try? await client.result(of: job) {
        case .added: set(id, .done)
        case .refused(let reason): set(id, .failed(reason))
        case .stillBusy, nil: set(id, .busy)
        }
    }
    private func set(_ id: UUID, _ state: State) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].state = state } }

    /// Leest ook bestanden uit iCloud die nog niet op de iPhone staan.
    nonisolated private static func read(_ url: URL) -> Draft? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var data: Data?, problem: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &problem) { data = try? Data(contentsOf: $0) }
        guard var data, !data.isEmpty else { return nil }
        let type = UTType(filenameExtension: url.pathExtension)
        var name = url.lastPathComponent, mime = type?.preferredMIMEType ?? "application/pdf"
        // Paperless leest geen HEIC, dus zulke foto's worden een pdf.
        if type?.conforms(to: .image) == true, type != .jpeg, type != .png {
            guard let image = UIImage(data: data) else { return nil }
            data = DocumentsView.pdf([image])
            name = url.deletingPathExtension().lastPathComponent + ".pdf"
            mime = "application/pdf"
        }
        return Draft(data: data, filename: name, mime: mime, pages: nil, title: url.deletingPathExtension().lastPathComponent)
    }
}

private struct UploadsPanel: View {
    let queue: UploadQueue
    let onDone: () async -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    var body: some View {
        if !queue.items.isEmpty {
            VStack(spacing: 0) {
                ForEach(queue.items) { item in
                    HStack(spacing: 12) {
                        Group {
                            switch item.state {
                            case .sending, .processing: ProgressView()
                            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            case .busy: Image(systemName: "clock.fill").foregroundStyle(.secondary)
                            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                        }
                        .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                            Text(text(item.state)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        if case .failed = item.state, item.draft != nil { Button("Opnieuw") { Task { await queue.retry(item.id, services.paperless(store)); await onDone() } }.font(.subheadline.weight(.semibold)) }
                        if item.state != .sending {
                            Button { queue.remove(item.id) } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Color.secondary).frame(width: 32, height: 32) }.accessibilityLabel("Verberg")
                        }
                    }
                    .padding(12)
                    if item.id != queue.items.last?.id { Divider().padding(.leading, 50) }
                }
            }
            .card()
        }
    }
    private func text(_ state: UploadQueue.State) -> String {
        switch state {
        case .sending: return "Versturen naar Paperless…"
        case .processing: return "Paperless verwerkt het document…"
        case .done: return "Toegevoegd aan Paperless"
        case .busy: return "Verstuurd, Paperless is nog bezig"
        case .failed(let reason): return reason
        }
    }
}

struct SendDocumentView: View {
    let draft: Draft
    let onSent: (String, String?) async -> Void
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
            let job = try await client.upload(draft.data, filename: draft.filename, title: title.trimmingCharacters(in: .whitespaces), mime: draft.mime)
            await onSent(title.isEmpty ? draft.filename : title, job)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct PDFPreview: UIViewRepresentable {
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
