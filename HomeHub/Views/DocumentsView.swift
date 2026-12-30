import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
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

/// Alle documenten en mappen, gedeeld door de schermen van Documenten.
@MainActor @Observable
final class DocumentLibrary {
    static let shared = DocumentLibrary()
    private(set) var documents: [PaperlessDocument] = []
    var catalog = PaperlessCatalog()
    private(set) var hasLoaded = false
    private(set) var expiryField: Int?
    var error: String?
    private struct Kept: Codable { let documents: [PaperlessDocument]; let catalog: PaperlessCatalog }
    private init() { if let old = Remembered.load("documenten", as: Kept.self) { documents = old.value.documents; catalog = old.value.catalog; hasLoaded = true } }
    /// De laatste verplaatsing, om ongedaan te maken.
    private(set) var lastMove: Move?
    struct Move: Equatable { let id = UUID(); let text: String; let before: [Int: Int?] }

    var unsorted: [PaperlessDocument] { documents.filter { $0.storage_path == nil } }
    var expiring: [PaperlessDocument] { documents.filter { $0.expiry(expiryField) != nil }.sorted { ($0.expiry(expiryField) ?? "") < ($1.expiry(expiryField) ?? "") } }
    func documents(in folder: Int?) -> [PaperlessDocument] { documents.filter { $0.storage_path == folder } }
    func folderName(_ id: Int?) -> String { catalog.name(.storage_paths, id) ?? "Nog indelen" }

    func load(_ client: Paperless?) async {
        guard let client else { return }
        do {
            let found = try await client.allDocuments()
            if Task.isCancelled { return }
            documents = found
            error = nil
            if let fresh = try? await client.catalog() { catalog = fresh }
            if let data = try? JSONEncoder().encode(Kept(documents: documents, catalog: catalog)) { Remembered.save("documenten", data) }
            if expiryField == nil { expiryField = try? await client.expiryField() }
            hasLoaded = true
            await Reminders.schedule(expiring.compactMap { d in d.expiry(expiryField).map { (d.id, d.title, $0) } })
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    func move(_ ids: [Int], to folder: Int?, _ client: Paperless?, _ store: ServerStore) async {
        let list = documents.filter { ids.contains($0.id) && $0.storage_path != folder }
        guard !list.isEmpty, let client else { return }
        let before = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.storage_path) })
        set(list.map(\.id), folder)
        do {
            try await client.move(list.map(\.id), to: folder)
            withAnimation { lastMove = Move(text: "\(list.count == 1 ? list[0].title : "\(list.count) documenten") staat nu in \(folderName(folder))".replacingOccurrences(of: "documenten staat", with: "documenten staan"), before: before) }
        } catch { restore(before); store.show("Verplaatsen lukt niet", error) }
    }
    func undo(_ client: Paperless?, _ store: ServerStore) async {
        guard let move = lastMove, let client else { return }
        withAnimation { lastMove = nil }
        do {
            for (folder, items) in Dictionary(grouping: move.before, by: \.value) { try await client.move(items.map(\.key), to: folder) }
            restore(move.before)
        } catch { store.show("Terugzetten lukt niet", error); await load(client) }
    }
    func forgetMove() { withAnimation { lastMove = nil } }
    private func set(_ ids: [Int], _ folder: Int?) { withAnimation(.snappy) { for i in documents.indices where ids.contains(documents[i].id) { documents[i].storage_path = folder } } }
    private func restore(_ before: [Int: Int?]) { withAnimation(.snappy) { for i in documents.indices { if let old = before[documents[i].id] { documents[i].storage_path = old } } } }
}

/// Tekst die je sleept van een document naar een map.
enum DragText {
    private static let start = "homehub-documenten:"
    static func make(_ ids: [Int]) -> String { start + ids.map(String.init).joined(separator: ",") }
    static func read(_ items: [String]) -> [Int] { items.filter { $0.hasPrefix(start) }.flatMap { $0.dropFirst(start.count).split(separator: ",").compactMap { Int($0) } } }
}

/// Icoon en kleur die bij de naam van een map passen.
enum FolderLook {
    static func of(_ name: String) -> (icon: String, color: Color) {
        let n = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains(where: n.contains) }
        func color(_ hex: String) -> Color { Color(uiColor: Theme.hex(hex)) }
        if has("factu", "bon", "kassa", "aankoop") { return ("eurosign", color("17805A")) }
        if has("werk", "sollici", "loon", "salaris") { return ("briefcase", color("6B4BE0")) }
        if has("bank", "belasting", "geld", "financ") { return ("building.columns", color("0F7F86")) }
        if has("woon", "wonen", "huis", "huur", "hypo") { return ("house", color("A5690A")) }
        if has("verzeker", "klacht", "polis") { return ("shield", color("A83A68")) }
        if has("zorg", "medisch", "gezond") { return ("cross.case", color("C2413B")) }
        if has("garantie", "handleiding") { return ("checkmark.seal", color("3D7A1F")) }
        if has("energie", "stroom", "gas") { return ("bolt", color("B0760B")) }
        if has("auto", "vervoer", "reis") { return ("car", color("2C6FA8")) }
        if has("overheid", "gemeente", "identi", "paspoort") { return ("person.text.rectangle", color("4A5A9C")) }
        if has("school", "studie", "opleid") { return ("graduationcap", color("8A4FBF")) }
        if has("post", "overig", "divers") { return ("envelope", color("2F6BFF")) }
        return ("folder", color("3558C4"))
    }
}

// MARK: Beginscherm

struct DocumentsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @Environment(AppLock.self) private var lock
    @State private var library = DocumentLibrary.shared
    @State private var uploads = UploadQueue.shared
    @State private var files = DocumentFiles()
    @State private var label: Int?
    @State private var search = ""
    @State private var isSearching = false
    @State private var results: [PaperlessDocument]?
    @State private var isScanning = false
    @State private var isImporting = false
    @State private var isPickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var draft: Draft?
    @State private var place: Place?
    @State private var newFolder = false
    @State private var folderName = ""

    @State private var pinned = PinnedPapers.shared
    enum Place: Hashable { case folder(Int), unsorted, all, expiry, mail, duplicates, tax, offline, ask }
    private var client: Paperless? { services.paperless(store) }
    private func fits(_ d: PaperlessDocument) -> Bool { label == nil || d.tags?.contains(label!) ?? false }

    var body: some View {
        let count = library.documents.count, folders = library.catalog.folders
        MainPage(tab: .documents, title: "Documenten", subtitle: library.hasLoaded ? "\(count) documenten in \(folders.count) mappen" : "") {
            if services.secrets[.paperless] != nil {
                HeaderButton("Zoek in documenten", isSearching ? "xmark" : "magnifyingglass") { withAnimation(.snappy) { isSearching.toggle(); search = ""; results = nil } }
                Menu {
                    Button("Aflopende contracten", systemImage: "calendar.badge.clock") { place = .expiry }
                    Button("Vraag je documenten", systemImage: "text.magnifyingglass") { place = .ask }
                    Button("Op dit toestel", systemImage: "arrow.down.circle") { place = .offline }
                    Button("Belastingmap", systemImage: "eurosign.circle") { place = .tax }
                    Button("Dubbele documenten", systemImage: "square.on.square") { place = .duplicates }
                    Button("Alle documenten", systemImage: "doc.on.doc") { place = .all }
                    Button("Nieuwe map", systemImage: "folder.badge.plus") { folderName = ""; newFolder = true }
                    Section("Exporteer als zip") {
                        Button("Alles", systemImage: "square.and.arrow.up") { export(library.documents, "Alle documenten") }
                        ForEach(folders) { f in Button(f.name) { export(library.documents(in: f.id), f.name) } }
                    }
                } label: { HeaderIcon(icon: "ellipsis") }.accessibilityLabel("Meer")
            }
        } top: {
            if services.secrets[.paperless] != nil {
                HStack(spacing: 9) {
                    pill("Scan", "doc.viewfinder") { scan() }
                    Menu {
                        Button("Bestand kiezen", systemImage: "folder") { isImporting = true }
                        Button("Foto's kiezen", systemImage: "photo.on.rectangle") { isPickingPhotos = true }
                    } label: { pillLabel("Upload", "square.and.arrow.up") }
                    pill("E-mail", "envelope") { place = .mail }
                }
            }
        } content: {
            if services.secrets[.paperless] == nil {
                ConnectPrompt(service: .paperless, text: "Dan kun je documenten scannen, versturen en terugzoeken.").frame(minHeight: 340)
            } else if client == nil && !library.hasLoaded {
                ServiceUnavailable(service: .paperless).frame(maxWidth: .infinity, minHeight: 340)
                if !pinned.offline.isEmpty { CardSection { Button { place = .offline } label: { RowLabel("Documenten op dit toestel", systemImage: "arrow.down.circle", value: "\(pinned.offline.count)") } } }
            } else {
                if client == nil { Label("Geen verbinding. Je ziet de laatst bekende lijst.", systemImage: "wifi.slash").font(.subheadline).foregroundStyle(Theme.muted) }
                content
            }
        }
        .overlay { if files.isBusy { ProgressView("Documenten ophalen…").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous)) } }
        .moveToast()
        .refreshable { await library.load(client) }
        .task(id: services.baseURL(.paperless, store)) { await library.load(client) }
        .task(id: search) { await find() }
        .onChange(of: router.wantsScan, initial: true) { _, wants in if wants, services.secrets[.paperless] != nil { router.wantsScan = false; scan() } }
        .onChange(of: router.wantsExpiry, initial: true) { _, wants in if wants { router.wantsExpiry = false; place = .expiry } }
        .navigationDestination(item: $place) { place in
            switch place {
            case .folder(let id): FolderView(folder: id, title: library.folderName(id))
            case .unsorted: SortView()
            case .all: FolderView(folder: nil, title: "Alle documenten")
            case .expiry: ExpiryView()
            case .mail: MailView()
            case .duplicates: DuplicatesView()
            case .tax: TaxView()
            case .offline: OfflineView()
            case .ask: AskPapersView()
            }
        }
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
            case .success(let urls): Task { await uploads.add(files: urls, client); await library.load(client) }
            case .failure(let failure): library.error = "Bestand openen lukt niet: \(failure.localizedDescription)"
            }
        }
        #if DEBUG
        .task {
            switch ProcessInfo.processInfo.environment["HOMEHUB_SCREEN"] {
            case "upload": try? await Task.sleep(for: .seconds(3)); await uploads.add(files: [Self.testFile("Factuur internet"), Self.testFile("Dubbel")], client); await library.load(client)
            case "indelen": try? await Task.sleep(for: .seconds(4)); place = .unsorted
            case "map": try? await Task.sleep(for: .seconds(4)); place = .folder(4)
            default: break
            }
        }
        #endif
        .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, items in if !items.isEmpty { Task { await read(items) } } }
        // Geen venster maar een gewoon scherm: een venster opent niet als de fotokiezer of scanner nog aan het sluiten is.
        .navigationDestination(item: $draft) { item in
            SendDocumentView(draft: item) { title, job in Task { await uploads.follow(title, job, client); await library.load(client) } }.navigationBarBackButtonHidden()
        }
        .documentSheets(files)
        .alert("Nieuwe map", isPresented: $newFolder) {
            TextField("Naam", text: $folderName)
            Button("Maak map") { let name = folderName; Task { await makeFolder(name) } }
            Button("Annuleer", role: .cancel) {}
        }
    }

    @ViewBuilder private var content: some View {
        if isSearching { SearchField(prompt: "Zoek op titel of inhoud", text: $search, focusesDirectly: true) }
        UploadsPanel(queue: uploads) { await library.load(client) }
        if let error = library.error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline) }
        if !search.isEmpty {
            if let results {
                if results.isEmpty { ContentUnavailableView.search(text: search) } else { DocumentRows(list: results, selection: .constant([]), isSelecting: false) }
            } else { ProgressView().frame(maxWidth: .infinity).padding() }
        } else if !library.hasLoaded && library.error == nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) } else {
            let unsorted = library.unsorted
            if !unsorted.isEmpty { notice("\(unsorted.count) nog indelen", "De app doet een voorstel") { place = .unsorted } }
            if let soon = library.expiring.first(where: { ($0.expiry(library.expiryField) ?? "") >= Self.today }), let day = soon.expiry(library.expiryField), day <= Self.day(in: 60) {
                notice(soon.title, "Verloopt op \(Self.date(day) ?? day)") { place = .expiry }
            }
            let stars = pinned.favorites.compactMap { id in library.documents.first { $0.id == id } }
            if !stars.isEmpty { PanelTitle("Favorieten"); DocumentRows(list: stars, selection: .constant([]), isSelecting: false) }
            HStack {
                PanelTitle("Mappen")
                Spacer()
                if !library.catalog.tags.isEmpty {
                    Menu {
                        Picker("Label", selection: $label) { Text("Alle labels").tag(Int?.none); ForEach(library.catalog.tags) { Text($0.name).tag(Int?.some($0.id)) } }
                    } label: { Text("Label: \(library.catalog.name(.tags, label)?.lowercased() ?? "alle")").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 15).frame(height: 40).background(Color.primary.opacity(0.1), in: Capsule()) }.tint(.primary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 10)], spacing: 10) {
                ForEach(library.catalog.folders) { f in FolderTile(folder: f, count: library.documents(in: f.id).filter(fits).count) { place = .folder(f.id) } }
            }
            let latest = library.documents.filter(fits).prefix(label == nil ? 8 : 100)
            if !latest.isEmpty {
                HStack(alignment: .firstTextBaseline) { PanelTitle(label == nil ? "Nieuwste" : library.catalog.name(.tags, label) ?? "Label"); Spacer(); Button("Alle documenten") { place = .all }.font(.system(size: 15)) }
                DocumentRows(list: Array(latest), selection: .constant([]), isSelecting: false)
                Text("Houd een document vast en sleep het naar een map.").font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }
    private func notice(_ title: String, _ text: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)).lineLimit(1); Text(text).font(.system(size: 14)).foregroundStyle(Theme.muted) }
            Spacer(minLength: 0)
            Button("Bekijk", action: action).buttonStyle(PillButton())
        }
        .padding(.leading, 17).padding([.vertical, .trailing], 13).card(highlighted: true)
    }
    private func pill(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View { Button(action: action) { pillLabel(title, icon) }.buttonStyle(.plain) }
    private func pillLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(height: 50).background(.white.opacity(0.1), in: Capsule()).glass(Capsule())
    }

    static var today: String { day(in: 0) }
    static func day(in days: Int) -> String { (Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()).formatted(.iso8601.year().month().day()) }

    private func find() async {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { results = nil; return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, let client else { return }
        do { let found = try await client.allDocuments(search: text); if !Task.isCancelled { results = found } } catch is CancellationError {} catch { library.error = error.localizedDescription; results = [] }
    }
    private func export(_ list: [PaperlessDocument], _ name: String) {
        Task { if await lock.confirm("Exporteer documenten") { await files.zip(list, name: name, client, store) } }
    }
    private func makeFolder(_ name: String) async {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let client else { return }
        do { _ = try await client.createFolder(title); await library.load(client) } catch { store.show("Nieuwe map", error) }
    }

    /// Zet foto's of scans om naar één pdf en vraagt daarna om een titel.
    private func prepare(_ images: [UIImage], name: String) {
        let title = "\(name) \(Date().formatted(.iso8601.year().month().day()))"
        draft = Draft(data: Self.pdf(images), filename: title + ".pdf", mime: "application/pdf", pages: images.count, title: title)
    }
    private func read(_ items: [PhotosPickerItem]) async {
        var images: [UIImage] = []
        for item in items { if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image) } }
        photos = []
        if images.isEmpty { library.error = "Deze foto's konden niet worden geopend." } else { prepare(images, name: "Foto") }
    }
    private func scan() {
        if VNDocumentCameraViewController.isSupported { isScanning = true } else { library.error = "Dit apparaat kan geen documenten scannen." }
    }

    static func date(_ iso: String) -> String? {
        let p = iso.split(separator: "-")
        return p.count == 3 ? "\(p[2])-\(p[1])-\(p[0])" : nil
    }
    #if DEBUG
    static func testFile(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".pdf")
        try? UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { $0.beginPage() }.write(to: url)
        return url
    }
    #endif
    /// Maakt één pdf in A4-breedte, met de foto's als jpeg zodat het bestand klein blijft.
    nonisolated static func pdf(_ images: [UIImage]) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for image in images {
                let page = CGRect(x: 0, y: 0, width: 595, height: 595 * image.size.height / max(image.size.width, 1))
                context.beginPage(withBounds: page, pageInfo: [:])
                (image.jpegData(compressionQuality: 0.7).flatMap(UIImage.init(data:)) ?? image).draw(in: page)
            }
        }
    }
}

/// Een map waar je documenten op kunt laten vallen.
private struct FolderTile: View {
    let folder: PaperlessItem
    let count: Int
    let open: () -> Void
    @State private var isTarget = false
    var body: some View {
        let look = FolderLook.of(folder.name)
        Button(action: open) {
            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    Image(systemName: look.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).frame(width: 42, height: 42).background(look.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Spacer()
                    Text("\(count)").font(.system(size: 24, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                Text(folder.name).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.85)
            }
            .padding(15).frame(maxWidth: .infinity, alignment: .leading).frame(height: 134).card(highlighted: isTarget)
            .overlay { if isTarget { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.barBlue, lineWidth: 2.5) } }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(folder.name), \(count) documenten")
        .acceptsDocuments(folder.id, $isTarget)
    }
}

extension View {
    func acceptsDocuments(_ folder: Int?, _ isTarget: Binding<Bool>) -> some View { modifier(DocumentDrop(folder: folder, isTarget: isTarget)) }
    func moveToast() -> some View { modifier(MoveToast()) }
}
private struct DocumentDrop: ViewModifier {
    let folder: Int?
    @Binding var isTarget: Bool
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    func body(content: Content) -> some View {
        content.dropDestination(for: String.self) { items, _ in
            let ids = DragText.read(items)
            guard !ids.isEmpty else { return false }
            Task { await DocumentLibrary.shared.move(ids, to: folder, services.paperless(store), store) }
            return true
        } isTargeted: { on in withAnimation(.snappy(duration: 0.15)) { isTarget = on } }
        .sensoryFeedback(.selection, trigger: isTarget) { $1 }
    }
}
/// Meldt waar een document heen ging, met een knop om het terug te zetten.
private struct MoveToast: ViewModifier {
    @State private var library = DocumentLibrary.shared
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let move = library.lastMove {
                HStack(spacing: 12) {
                    Text(move.text).font(.system(size: 14, weight: .medium)).lineLimit(2)
                    Spacer(minLength: 0)
                    Button("Zet terug") { Task { await library.undo(services.paperless(store), store) } }.font(.system(size: 14, weight: .semibold))
                }
                .padding(.horizontal, 18).frame(minHeight: 54).background(.regularMaterial, in: Capsule()).overlay { Capsule().strokeBorder(Theme.line) }.shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                .padding(.horizontal, 18).padding(.bottom, 12).transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: move.id) { try? await Task.sleep(for: .seconds(7)); if !Task.isCancelled { library.forgetMove() } }
            }
        }
    }
}

// MARK: Lijst met documenten

/// Rijen met documenten. Je kunt ze openen, kiezen en naar een map slepen.
struct DocumentRows: View {
    let list: [PaperlessDocument]
    @Binding var selection: Set<Int>
    let isSelecting: Bool
    var isGrid = false
    @State private var library = DocumentLibrary.shared
    @State private var files = DocumentFiles()
    @State private var editing: PaperlessDocument?
    @State private var deleting: PaperlessDocument?
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    private var client: Paperless? { services.paperless(store) }

    var body: some View {
        Group {
            if isGrid {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], alignment: .leading, spacing: 18) {
                    ForEach(list) { d in item(d) {
                        VStack(alignment: .leading, spacing: 6) {
                            Color.clear.aspectRatio(0.72, contentMode: .fit).overlay { DocumentThumbnail(id: d.id) }.overlay(alignment: .topTrailing) { if isSelecting { mark(d).padding(6) } }
                            Text(d.title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                            Text(details(d)).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    } }
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(list) { d in
                        item(d) {
                            HStack(spacing: 14) {
                                DocumentThumbnail(id: d.id).frame(width: 46, height: 62)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(d.title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(details(d)).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1)
                                    if let tags = d.tags, !tags.isEmpty { DocumentTags(ids: tags, catalog: library.catalog) }
                                }
                                Spacer(minLength: 0)
                                if isSelecting { mark(d) } else { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel)) }
                            }
                            .padding(13).contentShape(Rectangle())
                        }
                        if d.id != list.last?.id { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 73) }
                    }
                }
                .card()
            }
        }
        .sheet(item: $editing) { d in NavigationStack { EditDocumentView(document: d, catalog: $library.catalog) { await library.load(client) } }.lockable() }
        .documentSheets(files)
        .confirmationDialog("\(deleting?.title ?? "") verwijderen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { d in
            Button("Verwijder", role: .destructive) { Task { do { try await client?.delete(d.id) } catch { store.show(d.title, error) }; await library.load(client) } }
        } message: { _ in Text("Je vindt het nog een tijdje terug in de prullenbak van Paperless.") }
    }
    private func mark(_ d: PaperlessDocument) -> some View {
        let isOn = selection.contains(d.id)
        return Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isOn ? Theme.tint : Color.secondary).accessibilityLabel(isOn ? "Gekozen" : "Niet gekozen")
    }
    private func details(_ d: PaperlessDocument) -> String { [library.catalog.name(.correspondents, d.correspondent), DocumentsView.date(d.day)].compactMap { $0 }.joined(separator: " · ") }

    @ViewBuilder private func item<C: View>(_ d: PaperlessDocument, @ViewBuilder _ content: () -> C) -> some View {
        let dragged = selection.contains(d.id) ? Array(selection) : [d.id]
        Group {
            if isSelecting { Button { if selection.remove(d.id) == nil { selection.insert(d.id) } } label: { content() } }
            else {
                NavigationLink { DocumentView(document: d, catalog: $library.catalog) { await library.load(client) } } label: { content() }
                    .contextMenu {
                        Menu("Verplaats naar", systemImage: "folder") { ForEach(library.catalog.folders) { f in Button(f.name) { Task { await library.move([d.id], to: f.id, client, store) } }.disabled(f.id == d.storage_path) } }
                        Button(PinnedPapers.shared.favorites.contains(d.id) ? "Haal uit favorieten" : "Maak favoriet", systemImage: PinnedPapers.shared.favorites.contains(d.id) ? "star.slash" : "star") { PinnedPapers.shared.toggle(d.id) }
                        Button("Deel", systemImage: "square.and.arrow.up") { Task { await files.share([d], client, store) } }
                        Button("Print", systemImage: "printer") { Task { await files.print([d], client, store) } }
                        Button("Pas aan", systemImage: "pencil") { editing = d }
                        Button("Verwijder", systemImage: "trash", role: .destructive) { deleting = d }
                    }
            }
        }
        .buttonStyle(.plain)
        .draggable(DragText.make(dragged)) {
            HStack(spacing: 10) { Image(systemName: dragged.count > 1 ? "doc.on.doc.fill" : "doc.fill"); Text(dragged.count > 1 ? "\(dragged.count) documenten" : d.title).font(.system(size: 15, weight: .semibold)).lineLimit(1) }
                .foregroundStyle(Color(uiColor: Theme.hex("0A1650"))).padding(.horizontal, 16).frame(height: 52).frame(maxWidth: 260).background(Color(uiColor: Theme.hex("F3F6FF")), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// Mappen naast elkaar, om documenten naartoe te slepen.
private struct FolderStrip: View {
    let current: Int?
    let choose: (Int) -> Void
    @State private var library = DocumentLibrary.shared
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { ForEach(library.catalog.folders.filter { $0.id != current }) { f in Chip(folder: f) { choose(f.id) } } }.padding(.horizontal, 18).padding(.vertical, 10)
        }
    }
    private struct Chip: View {
        let folder: PaperlessItem
        let action: () -> Void
        @State private var isTarget = false
        var body: some View {
            let look = FolderLook.of(folder.name)
            Button(action: action) {
                HStack(spacing: 8) { Image(systemName: look.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(look.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous)); Text(folder.name).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                    .padding(.leading, 8).padding(.trailing, 14).frame(height: 46).background(isTarget ? Theme.raised : Theme.card, in: Capsule()).overlay { Capsule().strokeBorder(isTarget ? Theme.barBlue : Theme.line, lineWidth: isTarget ? 2.5 : 1) }.scaleEffect(isTarget ? 1.06 : 1)
            }
            .buttonStyle(.plain).acceptsDocuments(folder.id, $isTarget)
        }
    }
}

/// De inhoud van één map, of alles.
struct FolderView: View {
    /// Leeg betekent: alle documenten.
    let folder: Int?
    let title: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(AppLock.self) private var lock
    @AppStorage("documentGrouping") private var groupingName = DocumentGrouping.month.rawValue
    @AppStorage("documentGrid") private var isGrid = false
    @State private var library = DocumentLibrary.shared
    @State private var filters: [PaperlessKind: Int] = [:]
    @State private var search = ""
    @State private var selection: Set<Int> = []
    @State private var isSelecting = false
    @State private var files = DocumentFiles()
    @State private var confirmDelete = false

    private var client: Paperless? { services.paperless(store) }
    private var grouping: DocumentGrouping { DocumentGrouping(rawValue: groupingName) ?? .month }
    private var shown: [PaperlessDocument] {
        (folder == nil ? library.documents : library.documents(in: folder)).filter { d in
            (search.isEmpty || Match.hit(search, [d.title, library.catalog.name(.correspondents, d.correspondent)])) && filters.allSatisfy { kind, id in
                switch kind {
                case .correspondents: return d.correspondent == id
                case .document_types: return d.document_type == id
                case .tags: return d.tags?.contains(id) ?? false
                case .storage_paths: return d.storage_path == id
                }
            }
        }
    }
    private var chosen: [PaperlessDocument] { library.documents.filter { selection.contains($0.id) } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                filterBar
                ForEach(grouping.groups(shown, library.catalog)) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) { PanelTitle(group.title); Spacer(); Text("\(group.documents.count)").font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit() }
                        DocumentRows(list: group.documents, selection: $selection, isSelecting: isSelecting, isGrid: isGrid)
                    }
                    .padding(.top, 8)
                }
                if library.hasLoaded && shown.isEmpty { ContentUnavailableView("Geen documenten", systemImage: "folder", description: Text(search.isEmpty && filters.isEmpty ? "Sleep documenten hierheen vanuit een andere map." : "")) }
            }
            .padding(.horizontal, 18).padding(.bottom)
        }
        .overlay { if files.isBusy { ProgressView("Documenten ophalen…").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous)) } }
        .safeAreaInset(edge: .top, spacing: 0) { FolderStrip(current: folder) { id in if isSelecting && !selection.isEmpty { move(id) } else { isSelecting = true } } }
        .safeAreaInset(edge: .bottom) { if isSelecting { selectionBar } }
        .moveToast()
        .pageTitle(isSelecting ? (selection.isEmpty ? "Kies documenten" : "\(selection.count) gekozen") : title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek in \(title.lowercased())")
        .refreshable { await library.load(client) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting { Button("Gereed") { isSelecting = false; selection = [] } }
                else {
                    Menu {
                        Button("Kies meerdere", systemImage: "checkmark.circle") { isSelecting = true }
                        Button("Exporteer als zip", systemImage: "square.and.arrow.up") { let list = shown; Task { if await lock.confirm("Exporteer documenten") { await files.zip(list, name: title, client, store) } } }.disabled(shown.isEmpty)
                        Picker("Sorteer op", selection: $groupingName) { ForEach(DocumentGrouping.allCases, id: \.rawValue) { Text($0.rawValue) } }
                        Picker("Weergave", selection: $isGrid) { Label("Lijst", systemImage: "list.bullet").tag(false); Label("Voorbeelden", systemImage: "square.grid.2x2").tag(true) }
                    } label: { Label("Meer", systemImage: "ellipsis.circle") }
                }
            }
        }
        .documentSheets(files)
        .confirmationDialog(selection.count == 1 ? "Document verwijderen?" : "\(selection.count) documenten verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            let list = chosen
            Button("Verwijder", role: .destructive) { Task { await delete(list) } }
        } message: { Text("Je vindt ze nog een tijdje terug in de prullenbak van Paperless.") }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PaperlessKind.filters, id: \.self) { kind in
                    let active = library.catalog.name(kind, filters[kind])
                    Menu {
                        if active != nil { Button("Alles tonen", systemImage: "xmark") { filters[kind] = nil } }
                        ForEach(library.catalog[kind]) { item in
                            Button { filters[kind] = item.id } label: { if filters[kind] == item.id { Label(item.name, systemImage: "checkmark") } else { Text(item.name) } }
                        }
                    } label: {
                        HStack(spacing: 5) { Text(active ?? kind.title).lineLimit(1); Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(active == nil ? Color.primary : Color.white)
                            .padding(.horizontal, 15).frame(minHeight: 40).background(active == nil ? Color.primary.opacity(0.1) : Theme.accent, in: Capsule())
                    }
                }
                if !filters.isEmpty { Button("Wis") { filters = [:] }.font(.subheadline) }
            }
        }
        .scrollClipDisabled()
    }
    private var selectionBar: some View {
        HStack(spacing: 10) {
            Menu { ForEach(library.catalog.folders.filter { $0.id != folder }) { f in Button(f.name) { move(f.id) } } } label: {
                VStack(spacing: 7) { Image(systemName: "folder.fill").font(.system(size: 20, weight: .semibold)).frame(height: 24); Text("Verplaats").font(.caption.weight(.medium)) }.frame(maxWidth: .infinity, minHeight: 66).card(18)
            }
            ActionTile(title: "Deel", icon: "square.and.arrow.up") { let list = chosen; Task { await files.share(list, client, store) } }
            ActionTile(title: "Print", icon: "printer.fill") { let list = chosen; Task { await files.print(list, client, store) } }
            ActionTile(title: "Verwijder", icon: "trash.fill", color: .red) { confirmDelete = true }
        }
        .disabled(selection.isEmpty || files.isBusy).opacity(selection.isEmpty ? 0.5 : 1)
        .padding(.horizontal).padding(.vertical, 10).background(.bar)
    }
    private func move(_ id: Int) {
        let ids = Array(selection)
        selection = []
        isSelecting = false
        Task { await library.move(ids, to: id, client, store) }
    }
    private func delete(_ list: [PaperlessDocument]) async {
        guard let client else { return }
        do { for d in list { try await client.delete(d.id) } } catch { store.show("Verwijderen", error) }
        isSelecting = false
        selection = []
        await library.load(client)
    }
}

/// Documenten zonder map, met een voorstel per document.
struct SortView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var library = DocumentLibrary.shared
    private var client: Paperless? { services.paperless(store) }

    var body: some View {
        let list = library.unsorted, advice = Dictionary(uniqueKeysWithValues: list.compactMap { d in FolderAdvice.suggest(d, library.documents).map { (d.id, $0) } })
        List {
            Section {
                if advice.count > 1 { Button("Volg alle \(advice.count) voorstellen", systemImage: "checkmark.circle") { Task { for (folder, items) in Dictionary(grouping: advice, by: \.value) { await library.move(items.map(\.key), to: folder, client, store) } } } }
            } footer: { Text("De app kijkt waar documenten van dezelfde afzender staan. Van elke keuze leert Paperless, zodat nieuwe post steeds vaker vanzelf goed staat.") }
            Section {
                ForEach(list) { d in
                    VStack(alignment: .leading, spacing: 12) {
                        NavigationLink { DocumentView(document: d, catalog: $library.catalog) { await library.load(client) } } label: {
                            HStack(spacing: 14) {
                                DocumentThumbnail(id: d.id).frame(width: 46, height: 62)
                                VStack(alignment: .leading, spacing: 4) { Text(d.title).font(.body.weight(.semibold)).lineLimit(2); Text([library.catalog.name(.correspondents, d.correspondent), DocumentsView.date(d.day)].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                            }
                        }
                        HStack(spacing: 10) {
                            if let folder = advice[d.id] { Button("Zet in \(library.folderName(folder))") { Task { await library.move([d.id], to: folder, client, store) } }.buttonStyle(PillButton()) }
                            Menu(advice[d.id] == nil ? "Kies een map" : "Andere map") { ForEach(library.catalog.folders) { f in Button(f.name) { Task { await library.move([d.id], to: f.id, client, store) } } } }
                                .font(.system(size: 15, weight: .semibold)).padding(.horizontal, 16).frame(minHeight: 44).background(Color.primary.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .overlay { if list.isEmpty { ContentUnavailableView("Alles staat in een map", systemImage: "checkmark.circle") } }
        .moveToast()
        .pageTitle("Nog indelen").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Aflopende contracten

/// Herinneringen van iOS zelf, 30 en 7 dagen van tevoren.
enum Reminders {
    private static let format: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()
    static func day(_ text: String) -> Date? { format.date(from: text) }
    static func text(_ date: Date) -> String { format.string(from: date) }
    static func ask() async { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
    static func schedule(_ list: [(id: Int, title: String, day: String)]) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("verloopt-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for item in list {
            guard let end = day(item.day) else { continue }
            for days in [30, 7] {
                guard let date = Calendar.current.date(byAdding: .day, value: -days, to: end), let when = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: date), when > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = days == 7 ? "Verloopt over een week, op \(DocumentsView.date(item.day) ?? item.day)." : "Verloopt over 30 dagen, op \(DocumentsView.date(item.day) ?? item.day)."
                content.sound = .default
                content.userInfo = ["link": "homehub://contracten"]
                try? await center.add(UNNotificationRequest(identifier: "verloopt-\(item.id)-\(days)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)))
            }
        }
    }
}

struct ExpiryView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @AppStorage("expiryDismissed") private var dismissedText = ""
    @State private var library = DocumentLibrary.shared
    @State private var hints: [Int: ExpiryHint] = [:]
    @State private var isReading = true
    @State private var editing: PaperlessDocument?
    @State private var cancelling: PaperlessDocument?
    private var client: Paperless? { services.paperless(store) }
    private var dismissed: Set<Int> { Set(dismissedText.split(separator: ",").compactMap { Int($0) }) }

    var body: some View {
        let offers = library.documents.filter { hints[$0.id] != nil && $0.expiry(library.expiryField) == nil && !dismissed.contains($0.id) }
        List {
            if !offers.isEmpty {
                Section {
                    ForEach(offers) { d in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(d.title).font(.body.weight(.semibold))
                            Text("Gevonden: \"\(hints[d.id]?.line ?? "")…\"").font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(3)
                            HStack(spacing: 10) {
                                Button("Verloopt \(DocumentsView.date(hints[d.id]?.day ?? "") ?? "")") { let day = hints[d.id]?.day; Task { await set(d, day) } }.buttonStyle(PillButton())
                                Button("Klopt niet") { dismissedText = (dismissed.union([d.id])).map(String.init).joined(separator: ",") }.font(.system(size: 15, weight: .semibold))
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 6)
                    }
                } header: { Text("Klopt dit?") } footer: { Text("De app las deze datum in het document. Bevestig je hem, dan krijg je 30 en 7 dagen van tevoren een herinnering.") }
            }
            if !library.expiring.isEmpty {
                Section("Loopt af") {
                    ForEach(library.expiring) { d in
                        let day = d.expiry(library.expiryField) ?? ""
                        Button { editing = d } label: {
                            HStack { VStack(alignment: .leading, spacing: 2) { Text(d.title).font(.body.weight(.semibold)); Text(left(day)).font(.system(size: 14)).foregroundStyle(day < DocumentsView.day(in: 31) ? Theme.warm : Theme.muted) }; Spacer(); Text(DocumentsView.date(day) ?? "").foregroundStyle(Theme.muted).monospacedDigit() }
                        }
                        .tint(.primary)
                        .swipeActions { Button("Opzegbrief") { cancelling = d }.tint(Theme.accent) }
                        .contextMenu { Button("Maak een opzegbrief", systemImage: "envelope.open") { cancelling = d } }
                    }
                }
            }
            if isReading { HStack(spacing: 12) { ProgressView(); Text("Documenten nalezen op datums…").foregroundStyle(Theme.muted) } }
        }
        .overlay { if !isReading && offers.isEmpty && library.expiring.isEmpty { ContentUnavailableView("Niets dat afloopt", systemImage: "calendar.badge.checkmark", description: Text("Open een document en kies Verloopt op om zelf een datum te zetten.")) } }
        .pageTitle("Aflopende contracten").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { d in NavigationStack { ExpiryEditor(document: d) }.lockable() }
        .sheet(item: $cancelling) { d in NavigationStack { CancelLetterView(document: d) }.lockable() }
        .task(id: services.baseURL(.paperless, store)) {
            // Na een tik op een melding is de verbinding er soms nog niet; dan begint dit opnieuw zodra die er is.
            guard let client else { return }
            if !library.hasLoaded { await library.load(client) }
            if let texts = try? await client.contents() {
                let today = DocumentsView.today
                hints = await Task.detached { texts.compactMapValues { Expiry.hint($0, today: today) } }.value
            }
            isReading = false
        }
    }
    private func left(_ day: String) -> String {
        guard let end = Reminders.day(day) else { return "" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: end).day ?? 0
        return days < 0 ? "Verlopen" : days == 0 ? "Verloopt vandaag" : days == 1 ? "Nog 1 dag" : days < 60 ? "Nog \(days) dagen" : "Nog \(days / 30) maanden"
    }
    private func set(_ d: PaperlessDocument, _ day: String?) async {
        guard let client else { return }
        await Reminders.ask()
        do { try await client.setExpiry(day, field: try await client.expiryField(), on: d); await library.load(client) } catch { store.show(d.title, error) }
    }
}

struct ExpiryEditor: View {
    let document: PaperlessDocument
    @State private var date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var library = DocumentLibrary.shared
    @State private var isSaving = false
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Section { DatePicker("Verloopt op", selection: $date, displayedComponents: .date).datePickerStyle(.graphical) } footer: { Text("Je krijgt 30 en 7 dagen van tevoren een herinnering op deze iPhone.") }
            if document.expiry(library.expiryField) != nil { Button("Haal de datum weg", role: .destructive) { Task { await save(nil) } } }
        }
        .pageTitle(document.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { Task { await save(Reminders.text(date)) } }.disabled(isSaving) }
        }
        .onAppear { if let old = document.expiry(library.expiryField).flatMap(Reminders.day) { date = old } }
    }
    private func save(_ day: String?) async {
        guard let client = services.paperless(store) else { return }
        isSaving = true
        defer { isSaving = false }
        await Reminders.ask()
        do { try await client.setExpiry(day, field: try await client.expiryField(), on: document); await library.load(client); dismiss() } catch { store.show(document.title, error) }
    }
}

// MARK: E-mail

struct MailView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.openURL) private var openURL
    @State private var accounts: [Paperless.MailAccount]?
    @State private var address = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var failure: String?
    @State private var confirmOff = false
    private var client: Paperless? { services.paperless(store) }

    var body: some View {
        Form {
            if let account = accounts?.first {
                Section {
                    LabeledContent("Gekoppeld", value: account.username ?? account.name ?? "E-mail")
                    Button(isWorking ? "Ophalen…" : "Nu ophalen") { Task { await fetch(account.id) } }.disabled(isWorking)
                    Button("Ontkoppel e-mail", role: .destructive) { confirmOff = true }
                } footer: { Text("Zet een mail met een bijlage in de map Paperless. Elke 2 uur haalt Paperless de bijlagen op. De mail gaat daarna naar de map Paperless klaar.") }
            } else if accounts != nil {
                Section("Voorbereiding, één keer") {
                    Text("1. Maak in de app Mail bij iCloud twee mappen: **Paperless** en **Paperless klaar**.")
                    VStack(alignment: .leading, spacing: 8) { Text("2. Maak bij Apple een app-wachtwoord. Je gewone wachtwoord werkt hier niet."); Button("Open account.apple.com") { openURL(URL(string: "https://account.apple.com/account/manage")!) }.buttonStyle(.borderless) }
                    Text("3. Vul hieronder je iCloud-adres en dat app-wachtwoord in.")
                }
                Section {
                    TextField("E-mailadres", text: $address, prompt: Text(verbatim: "naam\u{200B}@icloud.com")).keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("App-wachtwoord", text: $password)
                    Button(isWorking ? "Verbinding testen…" : "Koppel") { Task { await connect() } }.disabled(isWorking || address.isEmpty || password.isEmpty)
                } footer: { Text("Het wachtwoord gaat alleen naar Paperless op je eigen server. De app bewaart het niet.") }
            } else if failure == nil { ProgressView() }
            if let failure { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
        }
        .pageTitle("E-mail naar Paperless").navigationBarTitleDisplayMode(.inline)
        .task(id: services.baseURL(.paperless, store)) { await load() }
        .confirmationDialog("E-mail ontkoppelen?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Ontkoppel", role: .destructive) { if let id = accounts?.first?.id { Task { do { try await client?.disconnectMail(id); message = nil } catch { failure = error.localizedDescription }; await load() } } }
        } message: { Text("Je mail en je documenten blijven staan.") }
    }
    private func load() async {
        do { accounts = try await client?.mailAccounts() } catch is CancellationError {} catch { failure = error.localizedDescription }
    }
    private func connect() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await client?.connectMail(address.trimmingCharacters(in: .whitespaces), password: password.trimmingCharacters(in: .whitespaces))
            password = ""; failure = nil; message = "Gekoppeld. Zet een mail in de map Paperless en tik op Nu ophalen om het te proberen."
            await load()
        } catch { failure = "Koppelen lukt niet. Controleer het adres en het app-wachtwoord. (\(error.localizedDescription))"; message = nil }
    }
    private func fetch(_ id: Int) async {
        isWorking = true
        defer { isWorking = false }
        do { try await client?.fetchMail(id); failure = nil; message = "Paperless haalt je mail op. Nieuwe documenten verschijnen binnen een paar minuten." } catch { failure = error.localizedDescription; message = nil }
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

struct UploadsPanel: View {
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
        .pageTitle("Naar Paperless")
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

struct Scanner: UIViewControllerRepresentable {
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
