import SwiftUI

// MARK: Favorieten en offline

/// Documenten bovenaan, en documenten die ook zonder internet te openen zijn.
@MainActor @Observable
final class PinnedPapers {
    static let shared = PinnedPapers()
    static let favoritesKey = "favoriteDocuments", offlineKey = "offlineDocuments"
    private(set) var favorites: [Int]
    private(set) var offline: [PaperlessDocument]
    private static let folder: URL = {
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("offline")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()
    private static var list: URL { folder.appendingPathComponent("lijst.json") }

    private init() {
        favorites = (UserDefaults.standard.string(forKey: Self.favoritesKey) ?? "").split(separator: ",").compactMap { Int($0) }
        offline = (try? Data(contentsOf: Self.list)).flatMap { try? JSONDecoder().decode([PaperlessDocument].self, from: $0) } ?? []
    }
    func reload() { favorites = (UserDefaults.standard.string(forKey: Self.favoritesKey) ?? "").split(separator: ",").compactMap { Int($0) } }
    func toggle(_ id: Int) {
        withAnimation { if let i = favorites.firstIndex(of: id) { favorites.remove(at: i) } else { favorites.append(id) } }
        UserDefaults.standard.set(favorites.map(String.init).joined(separator: ","), forKey: Self.favoritesKey)
    }
    func isOffline(_ id: Int) -> Bool { offline.contains { $0.id == id } }
    func keep(_ d: PaperlessDocument, _ client: Paperless?) async throws {
        guard let client else { throw ServiceError.unreachable("Paperless") }
        let data = try await client.preview(d.id)
        try data.write(to: Self.file(d.id), options: [.atomic, .completeFileProtection])
        offline.removeAll { $0.id == d.id }
        offline.append(d)
        try save()
    }
    func drop(_ id: Int) { offline.removeAll { $0.id == id }; try? FileManager.default.removeItem(at: Self.file(id)); try? save() }
    static func data(_ id: Int) -> Data? { try? Data(contentsOf: file(id)) }
    private static func file(_ id: Int) -> URL { folder.appendingPathComponent("\(id).bin") }
    /// Na het terugzetten van een reservekopie: haalt de documenten op die op je vorige toestel stonden.
    func fetchMissing(_ library: DocumentLibrary, _ client: Paperless?) async {
        let wanted = (UserDefaults.standard.string(forKey: Self.offlineKey) ?? "").split(separator: ",").compactMap { Int($0) }
        var missed: [Int] = []
        for d in library.documents where wanted.contains(d.id) && !isOffline(d.id) { do { try await keep(d, client) } catch { missed.append(d.id) } }
        // Wat nu niet lukte, blijft op de lijst voor de volgende keer.
        if !missed.isEmpty { UserDefaults.standard.set((offline.map(\.id) + missed).map(String.init).joined(separator: ","), forKey: Self.offlineKey) }
    }
    private func save() throws { UserDefaults.standard.set(offline.map { String($0.id) }.joined(separator: ","), forKey: Self.offlineKey); try JSONEncoder().encode(offline).write(to: Self.list, options: [.atomic, .completeFileProtection]) }
}

struct OfflineView: View {
    @Environment(AppLock.self) private var lock
    @State private var pinned = PinnedPapers.shared
    @State private var isOpen = false
    var body: some View {
        Group {
            if isOpen {
                List {
                    ForEach(pinned.offline) { d in
                        NavigationLink { OfflineDocument(document: d) } label: { VStack(alignment: .leading, spacing: 3) { Text(d.title).fontWeight(.semibold); Text(DocumentsView.date(d.day) ?? "").font(.subheadline).foregroundStyle(Theme.muted) } }
                            .swipeActions { Button("Verwijder", role: .destructive) { pinned.drop(d.id) } }
                    }
                }
                .overlay { if pinned.offline.isEmpty { ContentUnavailableView("Nog niets bewaard", systemImage: "arrow.down.circle", description: Text("Open een document en kies in het menu Bewaar op dit toestel.")) } }
            } else {
                ContentUnavailableView { Label("Vergrendeld", systemImage: "lock.fill") } description: { Text("Deze documenten staan versleuteld op je toestel.") } actions: { Button("Ontgrendel") { Task { isOpen = await lock.confirm("Open je bewaarde documenten") } }.buttonStyle(PillButton()) }
            }
        }
        .pageTitle("Op dit toestel")
        .task { if !isOpen { isOpen = await lock.confirm("Open je bewaarde documenten") } }
        .onChange(of: lock.isLocked) { _, locked in if locked { isOpen = false } }
    }
}
private struct OfflineDocument: View {
    let document: PaperlessDocument
    @State private var data: Data?
    var body: some View {
        Group {
            if let data { if data.starts(with: Data("%PDF".utf8)) { PDFPreview(data: data) } else if let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFit() } else { ScrollView { Text(String(decoding: data, as: UTF8.self)).padding() } } } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).pageTitle(document.title).navigationBarTitleDisplayMode(.inline)
        .onAppear { data = PinnedPapers.data(document.id) }
    }
}

// MARK: Dubbele documenten

struct DuplicatesView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var library = DocumentLibrary.shared
    @State private var groups: [DuplicateGroup] = []
    @State private var isReading = true
    @State private var isBusy = false
    @State private var confirmAll = false
    @State private var alike: [LookAlike] = []
    @State private var texts: [Int: String] = [:]
    @AppStorage(LookAlike.keptKey) private var keptText = ""
    private var client: Paperless? { services.paperless(store) }
    private var extra: [Int] { groups.flatMap { $0.documents.dropFirst().map(\.id) } }
    var body: some View {
        List {
            if isReading { HStack(spacing: 12) { ProgressView(); Text("Alle documenten vergelijken…").foregroundStyle(Theme.muted) } }
            if !groups.isEmpty {
                Section {
                    Button(extra.count == 1 ? "Ruim 1 dubbel document op" : "Ruim alle \(extra.count) dubbele op") { confirmAll = true }.disabled(isBusy)
                } footer: { Text("Van elk document blijft het oudste staan. De rest gaat naar de prullenbak van Paperless, waar je het nog een tijdje terugvindt.") }
                ForEach(groups) { g in
                    Section {
                        ForEach(g.documents) { d in
                            NavigationLink { DocumentView(document: d, catalog: $library.catalog) {} } label: {
                                HStack(spacing: 12) {
                                    DocumentThumbnail(id: d.id).frame(width: 40, height: 54)
                                    VStack(alignment: .leading, spacing: 3) { Text(d.title).fontWeight(.medium).lineLimit(2); Text([DocumentsView.date(String((d.added ?? "").prefix(10))).map { "Toegevoegd \($0)" }, library.catalog.name(.storage_paths, d.storage_path)].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.muted) }
                                    if d.id == g.documents[0].id { Spacer(); StateBadge(text: "Blijft", color: Theme.good) }
                                }
                            }
                            .swipeActions { Button("Verwijder", role: .destructive) { Task { await remove([d.id]) } } }
                        }
                    }
                }
            }
            if !alike.isEmpty {
                Section {
                    ForEach(alike) { pair in
                        NavigationLink { CompareView(pair: pair, texts: texts, catalog: $library.catalog) { keep(pair) } remove: { id in Task { await remove([id]) } } } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pair.first.title).fontWeight(.medium).lineLimit(1)
                                if pair.second.title != pair.first.title { Text(pair.second.title).fontWeight(.medium).lineLimit(1) }
                                Text("\(Int((pair.score * 100).rounded()))% hetzelfde").font(.footnote).foregroundStyle(Theme.muted)
                            }
                        }
                        .swipeActions { Button("Beide houden") { keep(pair) }.tint(Theme.accent) }
                    }
                } header: { Text("Lijkt op elkaar") } footer: { Text("Deze zijn niet precies gelijk. Bekijk ze naast elkaar en kies zelf. De app gooit hier nooit iets uit zichzelf weg.") }
            }
        }
        .overlay { if !isReading && groups.isEmpty && alike.isEmpty { ContentUnavailableView("Geen dubbele documenten", systemImage: "doc.on.doc") } }
        .pageTitle("Dubbele documenten").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("\(extra.count) documenten naar de prullenbak?", isPresented: $confirmAll, titleVisibility: .visible) { Button("Ruim op", role: .destructive) { let ids = extra; Task { await remove(ids) } } }
        .task(id: services.baseURL(.paperless, store)) { await read() }
    }
    private func read() async {
        guard let client else { return }
        if !library.hasLoaded { await library.load(client) }
        if let found = try? await client.contents() {
            let all = library.documents, kept = Set(keptText.split(separator: ",").map(String.init))
            texts = found
            (groups, alike) = await Task.detached { (Duplicates.find(all, found), Duplicates.alike(all, found, kept: kept)) }.value
        }
        if !Task.isCancelled { isReading = false }
    }
    private func keep(_ pair: LookAlike) {
        keptText = (keptText.split(separator: ",").map(String.init) + [pair.id]).suffix(500).joined(separator: ",")
        withAnimation { alike.removeAll { $0.id == pair.id } }
    }
    private func remove(_ ids: [Int]) async {
        guard let client else { return }
        isBusy = true
        defer { isBusy = false }
        do { for id in ids { try await client.delete(id) } } catch { store.show("Opruimen", error) }
        await library.load(client)
        await read()
    }
}

// MARK: Belastingmap

struct TaxView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(AppLock.self) private var lock
    @State private var library = DocumentLibrary.shared
    @State private var files = DocumentFiles()
    @State private var year = Calendar.current.component(.year, from: Date()) - 1
    @State private var chosen: Set<Int> = []
    private var list: [PaperlessDocument] { TaxYear.list(library.documents, year) }
    var body: some View {
        let likely = list.filter { TaxYear.isLikely($0, library.catalog) }, rest = list.filter { !TaxYear.isLikely($0, library.catalog) }
        List {
            Section {
                Picker("Jaar", selection: $year) { ForEach(TaxYear.years(library.documents), id: \.self) { Text(String($0)).tag($0) } }
                Button { Task { await export() } } label: { HStack { Text(chosen.count == 1 ? "Maak zip met 1 document" : "Maak zip met \(chosen.count) documenten").fontWeight(.semibold); Spacer(); if files.isBusy { ProgressView() } } }.disabled(chosen.isEmpty || files.isBusy)
            } footer: { Text("De app heeft aangevinkt wat op belastingpapieren lijkt. Loop het zelf even na.") }
            rows("Lijkt op belasting", likely)
            rows("Andere documenten uit \(String(year))", rest)
        }
        .overlay { if library.hasLoaded && list.isEmpty { ContentUnavailableView("Geen documenten uit \(String(year))", systemImage: "folder") } }
        .pageTitle("Belastingmap").navigationBarTitleDisplayMode(.inline)
        .documentSheets(files)
        .task(id: services.baseURL(.paperless, store)) { if !library.hasLoaded { await library.load(services.paperless(store)) }; if !TaxYear.years(library.documents).contains(year), let first = TaxYear.years(library.documents).first { year = first }; pick() }
        .onChange(of: year) { pick() }
    }
    private func pick() { chosen = Set(list.filter { TaxYear.isLikely($0, library.catalog) }.map(\.id)) }
    @ViewBuilder private func rows(_ title: String, _ docs: [PaperlessDocument]) -> some View {
        if !docs.isEmpty {
            Section(title) {
                ForEach(docs) { d in
                    Toggle(isOn: Binding(get: { chosen.contains(d.id) }, set: { on in if on { chosen.insert(d.id) } else { chosen.remove(d.id) } })) {
                        VStack(alignment: .leading, spacing: 2) { Text(d.title).lineLimit(2); Text([library.catalog.name(.correspondents, d.correspondent), DocumentsView.date(d.day)].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.muted) }
                    }
                }
            }
        }
    }
    private func export() async {
        let docs = list.filter { chosen.contains($0.id) }
        if await lock.confirm("Exporteer je belastingmap") { await files.zip(docs, name: "Belasting \(year)", services.paperless(store), store) }
    }
}

// MARK: Opzegbrief

struct CancelLetterView: View {
    let document: PaperlessDocument
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("letterName") private var name = ""
    @AppStorage("letterAddress") private var address = ""
    @AppStorage("letterPlace") private var place = ""
    @State private var library = DocumentLibrary.shared
    @State private var letter = CancelLetter()
    @State private var text = ""
    @State private var showsText = false
    @State private var sharing: DocumentFiles.Batch?
    var body: some View {
        Form {
            if showsText {
                Section { TextEditor(text: $text).frame(minHeight: 420).font(.callout) } header: { Text("Je brief") } footer: { Text("Pas gerust aan. Kijk zelf na of de opzegtermijn klopt.") }
                Button("Deel als pdf", systemImage: "square.and.arrow.up") { share() }
                Button("Kopieer de tekst", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                Button("Terug naar de gegevens") { withAnimation { showsText = false } }
            } else {
                Section("Aan") { TextField("Bedrijf", text: $letter.company); TextField("Welk contract", text: $letter.contract); TextField("Klant- of contractnummer", text: $letter.number); TextField("Einddatum (mag leeg)", text: $letter.end) }
                Section { TextField("Je naam", text: $name).textContentType(.name); TextField("Straat en huisnummer", text: $address).textContentType(.fullStreetAddress); TextField("Postcode en plaats", text: $place) } header: { Text("Van") } footer: { Text("De app onthoudt dit op je toestel voor de volgende keer.") }
                Button("Maak de brief") { make() }.disabled(letter.company.trimmingCharacters(in: .whitespaces).isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .pageTitle("Opzegbrief").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
        .sheet(item: $sharing) { ShareSheet(urls: $0.urls).presentationDetents([.medium, .large]) }
        .onAppear {
            guard letter.company.isEmpty else { return }
            letter.company = library.catalog.name(.correspondents, document.correspondent) ?? ""
            letter.contract = document.title
            letter.end = document.expiry(library.expiryField).flatMap(DocumentsView.date) ?? ""
        }
    }
    private func make() {
        letter.name = name; letter.address = address; letter.place = place
        text = letter.text(today: Date().formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).day().month(.wide).year()))
        withAnimation { showsText = true }
    }
    private func share() {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842), body = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 11.5), .foregroundColor: UIColor.black, .paragraphStyle: { let p = NSMutableParagraphStyle(); p.lineSpacing = 3; return p }()])
        let printer = UIPrintPageRenderer()
        printer.addPrintFormatter(UISimpleTextPrintFormatter(attributedText: body), startingAtPageAt: 0)
        printer.setValue(page, forKey: "paperRect"); printer.setValue(page.insetBy(dx: 62, dy: 62), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        for i in 0..<max(printer.numberOfPages, 1) { UIGraphicsBeginPDFPage(); printer.drawPage(at: i, in: UIGraphicsGetPDFContextBounds()) }
        UIGraphicsEndPDFContext()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Opzegging \(letter.company.replacingOccurrences(of: "[/\\\\:*?\"<>|]", with: "-", options: .regularExpression)).pdf")
        do { try data.write(to: url); sharing = DocumentFiles.Batch(urls: [url]) } catch { store.show("Opzegbrief", error) }
    }
}

// MARK: Twee documenten naast elkaar

struct CompareView: View {
    let pair: LookAlike
    let texts: [Int: String]
    @Binding var catalog: PaperlessCatalog
    let keep: () -> Void
    let remove: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var gone: PaperlessDocument?
    var body: some View {
        let diff = Duplicates.differences(texts[pair.first.id] ?? "", texts[pair.second.id] ?? "")
        List {
            Section {
                HStack(alignment: .top, spacing: 14) { side(pair.first); side(pair.second) }.padding(.vertical, 8)
            } footer: { Text("Tik op een document om het helemaal te bekijken.") }
            if !diff.onlyFirst.isEmpty || !diff.onlySecond.isEmpty {
                Section("Verschillen in de tekst") {
                    difference("Alleen links", diff.onlyFirst); difference("Alleen rechts", diff.onlySecond)
                }
            }
            Section {
                Button("Beide houden") { keep(); dismiss() }.fontWeight(.semibold)
                Button("Gooi de linker weg", role: .destructive) { gone = pair.first }
                Button("Gooi de rechter weg", role: .destructive) { gone = pair.second }
            } footer: { Text("Weggooien is naar de prullenbak van Paperless. Daar kun je het nog een tijdje terughalen.") }
        }
        .pageTitle("Vergelijken").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("'\(gone?.title ?? "")' naar de prullenbak?", isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible, presenting: gone) { d in
            Button("Naar de prullenbak", role: .destructive) { remove(d.id); dismiss() }
        }
    }
    private func side(_ d: PaperlessDocument) -> some View {
        NavigationLink { DocumentView(document: d, catalog: $catalog) {} } label: {
            VStack(alignment: .leading, spacing: 7) {
                DocumentThumbnail(id: d.id).aspectRatio(0.72, contentMode: .fit).frame(maxWidth: .infinity)
                Text(d.title).font(.subheadline.weight(.semibold)).lineLimit(3)
                Text(DocumentsView.date(d.day) ?? "").font(.footnote).foregroundStyle(Theme.muted)
                if let added = DocumentsView.date(String((d.added ?? "").prefix(10))) { Text("Toegevoegd \(added)").font(.footnote).foregroundStyle(Theme.muted) }
            }
        }
        .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .topLeading)
    }
    @ViewBuilder private func difference(_ title: String, _ words: [String]) -> some View {
        if !words.isEmpty { VStack(alignment: .leading, spacing: 4) { Text(title).font(.footnote).foregroundStyle(Theme.muted); Text(words.prefix(60).joined(separator: " ") + (words.count > 60 ? " …" : "")).font(.subheadline) } }
    }
}
