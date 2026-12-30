import PDFKit
import SwiftUI

/// Haalt documenten op om te delen of te printen, en ruimt de tijdelijke bestanden daarna op.
@MainActor @Observable
final class DocumentFiles {
    struct Batch: Identifiable { let id = UUID(); let urls: [URL] }
    var sharing: Batch?
    private(set) var isBusy = false
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("documenten")

    func share(_ list: [PaperlessDocument], _ client: Paperless?, _ store: ServerStore) async {
        if let urls = await fetch(list, client, store) { sharing = Batch(urls: urls) }
    }
    /// Opent het printvenster van iOS, voor elke AirPrint-printer.
    func print(_ list: [PaperlessDocument], _ client: Paperless?, _ store: ServerStore) async {
        guard let urls = await fetch(list, client, store) else { return }
        let printable = urls.filter(UIPrintInteractionController.canPrint)
        let panel = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = list.count == 1 ? list[0].title : "\(list.count) documenten"
        panel.printInfo = info
        if printable.isEmpty, let text = urls.first.flatMap({ try? String(contentsOf: $0, encoding: .utf8) }) {
            panel.printingItems = nil
            panel.printFormatter = UISimpleTextPrintFormatter(text: text)
        } else {
            panel.printFormatter = nil
            panel.printingItems = printable
        }
        panel.present(animated: true) { _, _, _ in Self.clean() }
    }
    /// Eén zipbestand met alle documenten.
    func zip(_ list: [PaperlessDocument], name: String, _ client: Paperless?, _ store: ServerStore) async {
        guard let client, !list.isEmpty, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        Self.clean()
        do {
            let data = try await client.zip(list.map(\.id))
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let url = Self.folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-") + ".zip")
            try data.write(to: url)
            sharing = Batch(urls: [url])
        } catch { store.show("Exporteren", error) }
    }
    static func clean() { try? FileManager.default.removeItem(at: folder) }

    private func fetch(_ list: [PaperlessDocument], _ client: Paperless?, _ store: ServerStore) async -> [URL]? {
        guard let client, !list.isEmpty, !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        Self.clean()
        do {
            var urls: [URL] = []
            for d in list {
                let data = try await client.preview(d.id)
                // Een eigen map per document, want titels kunnen hetzelfde zijn.
                let place = Self.folder.appendingPathComponent(String(d.id))
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                let url = place.appendingPathComponent(d.filename(data.starts(with: Data("%PDF".utf8)) ? "pdf" : "txt"))
                try data.write(to: url)
                urls.append(url)
            }
            return urls
        } catch {
            store.show(list.count == 1 ? list[0].title : "Documenten ophalen", error)
            return nil
        }
    }
}

extension View {
    func documentSheets(_ files: DocumentFiles) -> some View {
        sheet(item: Binding(get: { files.sharing }, set: { files.sharing = $0 }), onDismiss: DocumentFiles.clean) {
            ShareSheet(urls: $0.urls).presentationDetents([.medium, .large])
        }
    }
}

struct DocumentThumbnail: View {
    let id: Int
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    private static let cache = NSCache<NSNumber, UIImage>()

    var body: some View {
        ZStack {
            Color(.tertiarySystemFill)
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "doc.text").foregroundStyle(.secondary) }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5) }
        .accessibilityHidden(true)
        .task(id: id) {
            if let hit = Self.cache.object(forKey: NSNumber(value: id)) { image = hit; return }
            guard let data = try? await services.paperless(store)?.thumbnail(id), let full = UIImage(data: data) else { return }
            let scale = min(1, 480 / max(full.size.width, 1))
            let small = await full.byPreparingThumbnail(ofSize: CGSize(width: full.size.width * scale, height: full.size.height * scale)) ?? full
            Self.cache.setObject(small, forKey: NSNumber(value: id))
            image = small
        }
    }
}

struct DocumentTags: View {
    let ids: [Int]
    let catalog: PaperlessCatalog
    var body: some View {
        HStack(spacing: 6) {
            ForEach(catalog.tags.filter { ids.contains($0.id) }.prefix(3)) { tag in
                HStack(spacing: 4) {
                    Circle().fill(Color(hex: tag.color) ?? Theme.accent).frame(width: 7, height: 7)
                    Text(tag.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if ids.count > 3 { Text("+\(ids.count - 3)").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
extension Color {
    init?(hex: String?) {
        guard let hex, let value = UInt32(hex.replacingOccurrences(of: "#", with: ""), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// Eén document lezen, delen, printen en aanpassen.
struct DocumentView: View {
    @State var document: PaperlessDocument
    @Binding var catalog: PaperlessCatalog
    let onChange: () async -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var error: String?
    @State private var isEditing = false
    @State private var confirmDelete = false
    @State private var asLabel = false
    @State private var editsExpiry = false
    @State private var cancels = false
    @State private var pinned = PinnedPapers.shared
    @State private var files = DocumentFiles()

    private var isPDF: Bool { data?.starts(with: Data("%PDF".utf8)) ?? false }

    var body: some View {
        VStack(spacing: 0) {
            info
            Group {
                if let data, isPDF { PDFPreview(data: data) }
                else if let data { ScrollView { Text(String(decoding: data, as: UTF8.self)).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() } }
                else if let error { ContentUnavailableView("Openen lukt niet", systemImage: "exclamationmark.triangle", description: Text(error)) }
                else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                ActionTile(title: "Deel", icon: "square.and.arrow.up") { Task { await files.share([document], services.paperless(store), store) } }
                ActionTile(title: "Print", icon: "printer.fill") { Task { await files.print([document], services.paperless(store), store) } }
                ActionTile(title: "Pas aan", icon: "pencil") { isEditing = true }
            }
            .disabled(files.isBusy)
            .padding(.horizontal).padding(.vertical, 10).background(.bar)
        }
        .pageTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Menu("Verplaats naar", systemImage: "folder") {
                    ForEach(catalog.folders) { f in Button(f.name) { Task { await DocumentLibrary.shared.move([document.id], to: f.id, services.paperless(store), store); await reload() } }.disabled(f.id == document.storage_path) }
                }
                Button("Verloopt op…", systemImage: "calendar.badge.clock") { editsExpiry = true }
                Button("Opzegbrief", systemImage: "envelope.open") { cancels = true }
                Button(pinned.favorites.contains(document.id) ? "Haal uit favorieten" : "Maak favoriet", systemImage: pinned.favorites.contains(document.id) ? "star.slash" : "star") { pinned.toggle(document.id) }
                if pinned.isOffline(document.id) { Button("Haal van dit toestel", systemImage: "trash.slash") { pinned.drop(document.id) } }
                else { Button("Bewaar op dit toestel", systemImage: "arrow.down.circle") { Task { do { try await pinned.keep(document, services.paperless(store)) } catch { store.show("Bewaren", error) } } } }
                if isPDF { Button("Print als label", systemImage: "tag") { asLabel = true } }
                Button("Verwijder", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: { Label("Meer", systemImage: "ellipsis.circle") }
        }
        .task(id: services.baseURL(.paperless, store)) {
            guard data == nil, let client = services.paperless(store) else { return }
            do { data = try await client.preview(document.id) } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
        .documentSheets(files)
        .sheet(isPresented: $isEditing) {
            NavigationStack { EditDocumentView(document: document, catalog: $catalog) { await reload(); await onChange() } }.lockable()
        }
        .sheet(isPresented: $editsExpiry, onDismiss: { Task { await reload() } }) { NavigationStack { ExpiryEditor(document: document) }.lockable() }
        .sheet(isPresented: $cancels) { NavigationStack { CancelLetterView(document: document) }.lockable() }
        .navigationDestination(isPresented: $asLabel) { if let data { LabelPrintView(pdf: data) { asLabel = false } } }
        .confirmationDialog("\(document.title) verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Verwijder", role: .destructive) {
                Task {
                    do { try await services.paperless(store)?.delete(document.id); dismiss(); await onChange() } catch { store.show(document.title, error) }
                }
            }
        } message: { Text("Je vindt het nog een tijdje terug in de prullenbak van Paperless.") }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 6) {
            let facts = [catalog.name(.storage_paths, document.storage_path), catalog.name(.correspondents, document.correspondent), catalog.name(.document_types, document.document_type), DocumentsView.date(document.day),
                         document.page_count.map { $0 == 1 ? "1 pagina" : "\($0) pagina's" }].compactMap { $0 }
            Text(facts.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            if let tags = document.tags, !tags.isEmpty { DocumentTags(ids: tags, catalog: catalog) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal).padding(.vertical, 10)
    }

    private func reload() async {
        if let fresh = try? await services.paperless(store)?.allDocuments().first(where: { $0.id == document.id }) { document = fresh }
    }
}

struct EditDocumentView: View {
    @State var document: PaperlessDocument
    @Binding var catalog: PaperlessCatalog
    let onSaved: () async -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var isSaving = false
    @State private var error: String?
    @State private var creating: PaperlessKind?
    @State private var newName = ""
    @State private var loaded = false

    /// Paperless bewaart alleen een dag, zonder tijd of tijdzone.
    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        Form {
            Section("Titel") { TextField("Titel", text: $document.title, axis: .vertical) }
            Section {
                picker(.correspondents, $document.correspondent)
                picker(.document_types, $document.document_type)
                picker(.storage_paths, $document.storage_path)
                DatePicker("Datum", selection: $date, displayedComponents: .date)
            }
            Section("Labels") {
                ForEach(catalog.tags) { tag in
                    let isOn = document.tags?.contains(tag.id) ?? false
                    Button {
                        if isOn { document.tags?.removeAll { $0 == tag.id } } else { document.tags = (document.tags ?? []) + [tag.id] }
                    } label: {
                        HStack {
                            Circle().fill(Color(hex: tag.color) ?? Theme.accent).frame(width: 10, height: 10)
                            Text(tag.name).foregroundStyle(Color.primary)
                            Spacer()
                            if isOn { Image(systemName: "checkmark").fontWeight(.semibold) }
                        }
                    }
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                Button("Nieuw label", systemImage: "plus") { newName = ""; creating = .tags }
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
        }
        .pageTitle("Pas aan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() }.disabled(isSaving) }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving { ProgressView() } else { Button("Bewaar") { Task { await save() } }.disabled(document.title.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
        .alert(creating.map { $0 == .correspondents ? "Nieuwe afzender" : $0 == .document_types ? "Nieuwe soort" : $0 == .storage_paths ? "Nieuwe map" : "Nieuw label" } ?? "", isPresented: Binding(get: { creating != nil }, set: { if !$0 { creating = nil } }), presenting: creating) { kind in
            TextField("Naam", text: $newName)
            Button("Voeg toe") { let name = newName; Task { await create(kind, name) } }
            Button("Annuleer", role: .cancel) {}
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            date = Self.format.date(from: document.day) ?? Date()
        }
    }

    private func picker(_ kind: PaperlessKind, _ value: Binding<Int?>) -> some View {
        LabeledContent(kind.title) {
            Menu {
                Button("Nieuw…", systemImage: "plus") { newName = ""; creating = kind }
                Picker(kind.title, selection: value) {
                    Text("Geen").tag(Int?.none)
                    ForEach(catalog[kind]) { Text($0.name).tag(Int?.some($0.id)) }
                }
            } label: { Text(catalog.name(kind, value.wrappedValue) ?? "Geen").lineLimit(1) }
        }
    }
    private func create(_ kind: PaperlessKind, _ name: String) async {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let client = services.paperless(store) else { return }
        do {
            let item = kind == .storage_paths ? try await client.createFolder(title) : try await client.create(kind, title)
            catalog[kind] = (catalog[kind] + [item]).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            switch kind {
            case .correspondents: document.correspondent = item.id
            case .document_types: document.document_type = item.id
            case .tags: document.tags = (document.tags ?? []) + [item.id]
            case .storage_paths: document.storage_path = item.id
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    private func save() async {
        guard let client = services.paperless(store) else { return }
        isSaving = true
        defer { isSaving = false }
        document.created = Self.format.string(from: date)
        do { try await client.update(document); await onSaved(); dismiss() } catch { self.error = error.localizedDescription }
    }
}
