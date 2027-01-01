import AppIntents
import AVFoundation
import PDFKit
import PhotosUI
import SwiftUI
import UserNotifications
import Vision

// MARK: Delen

/// Verschijnt vanzelf in de app Opdrachten. Daarmee komt HomeHub in het deelmenu van Safari en andere apps.
struct SaveRecipeIntent: AppIntent {
    static let title: LocalizedStringResource = "Bewaar recept in HomeHub"
    static let description = IntentDescription("Haalt een recept van een website en laat het je eerst nakijken.")
    static let openAppWhenRun = true
    @Parameter(title: "Link") var link: URL
    static var parameterSummary: some ParameterSummary { Summary("Bewaar recept van \(\.$link)") }
    @MainActor func perform() async throws -> some IntentResult { Shortcuts.shared.pending = RecipeLink.url(link.absoluteString); return .result() }
}
/// Voor apps die een tekst met een link delen, zoals Albert Heijn en Picnic.
struct SaveRecipeTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Recept uit een app"
    static let description = IntentDescription("Vist de link uit gedeelde tekst en laat je het recept eerst nakijken. Staat er geen link in, dan leest HomeHub de tekst zelf.")
    static let openAppWhenRun = true
    @Parameter(title: "Tekst") var text: String
    static var parameterSummary: some ParameterSummary { Summary("Recept uit \(\.$text)") }
    @MainActor func perform() async throws -> some IntentResult { Shortcuts.shared.recipeText = text; Shortcuts.shared.pending = URL(string: "homehub://recepttekst"); return .result() }
}
struct GoodnightIntent: AppIntent {
    static let title: LocalizedStringResource = "Welterusten"
    static let description = IntentDescription("Opent het scherm Welterusten in HomeHub.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { Shortcuts.shared.pending = URL(string: "homehub://welterusten"); return .result() }
}
struct HomeHubShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] { AppShortcut(intent: GoodnightIntent(), phrases: ["Welterusten met \(.applicationName)"], shortTitle: "Welterusten", systemImageName: "moon.stars") }
}
enum RecipeLink {
    static func url(_ link: String) -> URL? { URL(string: "homehub://recept?url=" + HTTP.encode(link)) }
    /// Haalt de link uit `homehub://recept?url=…`. Alleen gewone webadressen.
    static func read(_ url: URL) -> String? {
        guard let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value, let web = URL(string: text), ["http", "https"].contains(web.scheme?.lowercased() ?? ""), web.host != nil else { return nil }
        return web.absoluteString
    }
}
/// Een recept dat binnenkomt: een link, of een foto of pdf.
struct IncomingRecipe: Identifiable, Equatable { let id = UUID(); var link: String?; var pdf: Data?; var text: String? }

extension Mealie {
    /// Kijkt of de foto er echt is. Wat Mealie zegt, klopt niet altijd.
    func showsPicture(_ id: String) async -> Bool { guard let url = picture(id) else { return false }; var r = URLRequest(url: url); r.timeoutInterval = 15; r.cachePolicy = .reloadIgnoringLocalCacheData; guard let (data, answer) = try? await Net.session.data(for: r) else { return false }; return (answer as? HTTPURLResponse)?.statusCode == 200 && data.count > 500 }
}
/// Zoekt de foto bij een recept. Dat doet de iPhone zelf, want Mealie geeft het op bij trage websites.
enum PictureFinder {
    static func page(_ link: String) async -> String? {
        guard let url = URL(string: link) else { return nil }
        for _ in 0..<2 {
            var r = URLRequest(url: url); r.timeoutInterval = 25; r.setValue("nl-NL,nl;q=0.9", forHTTPHeaderField: "Accept-Language"); r.setValue("text/html", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await Net.direct.data(for: r) else { continue }
            return (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 ? String(decoding: data, as: UTF8.self) : nil
        }
        return nil
    }
    /// Probeert de foto's van de pagina een voor een en neemt de eerste die groot genoeg is.
    static func find(_ link: String, html: String? = nil) async -> Data? {
        var source = html
        if source == nil { source = await page(link) }
        guard let source else { return nil }
        var spare: UIImage?
        for address in RecipePage.pictures(source, link: link).prefix(8) {
            guard let url = URL(string: address) else { continue }
            var r = URLRequest(url: url); r.timeoutInterval = 30; r.setValue("image/*", forHTTPHeaderField: "Accept"); r.setValue(link, forHTTPHeaderField: "Referer")
            guard let (data, _) = try? await Net.direct.data(for: r), let image = UIImage(data: data) else { continue }
            let short = min(image.size.width, image.size.height) * image.scale
            if short >= 280 { return image.fitted(1400).jpegData(compressionQuality: 0.85) }
            if short >= 120, spare == nil { spare = image }
        }
        return spare?.fitted(1400).jpegData(compressionQuality: 0.85)
    }
    /// Recepten van eerder zonder foto krijgen er alsnog een. Elk recept één keer, en een paar per keer.
    @MainActor static func repair(_ list: [Mealie.Recipe], _ client: Mealie) async -> Bool {
        let key = "recept-foto-geprobeerd"; var tried = Set(UserDefaults.standard.stringArray(forKey: key) ?? []), isNew = false
        for r in list.filter({ !Mealie.isPicture($0.image) && !tried.contains($0.slug) }).prefix(4) {
            guard !Task.isCancelled else { break }
            tried.insert(r.slug); UserDefaults.standard.set(Array(tried), forKey: key)
            guard let link = r.orgURL, !link.isEmpty, let data = await find(link) else { continue }
            if await client.addPicture(r.slug, data) { isNew = true }
        }
        return isNew
    }
}

/// Haalt het recept op, laat je het nakijken en bewaart het in Mealie.
struct RecipeImportView: View {
    let incoming: IncomingRecipe
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @Environment(\.dismiss) private var dismiss
    @State private var step = "Recept ophalen…"
    @State private var error: String?
    @State private var slug: String?
    @State private var before: RecipeDraft?
    @State private var draft: RecipeDraft?
    @State private var picture: Data?
    @State private var recipeID: String?
    @State private var known: Mealie.Recipe?
    @State private var isSaving = false
    @State private var pasted = ""
    /// Bij een document met meer recepten: welke, waar we zijn en wat er al is bewaard.
    @State private var parts: [RecipeBook.Part] = []
    @State private var at = 0
    @State private var pages: [String] = []
    @State private var saved = 0
    @State private var ahead: [Int: Task<RecipeDraft?, Never>] = [:]
    var body: some View {
        NavigationStack {
            Group {
                if let known {
                    ContentUnavailableView { Label("Dit recept heb je al", systemImage: "book") } description: { Text(known.name) } actions: { Button("Toch nog eens ophalen") { self.known = nil; Task { await fetch(again: true) } } }
                } else if draft != nil {
                    RecipeForm(draft: Binding(get: { draft ?? RecipeDraft() }, set: { draft = $0 }), picture: $picture, recipeID: recipeID).id(at)
                } else if let error {
                    Form {
                        Section { Label(error, systemImage: "exclamationmark.triangle") }
                        Section { TextField("Plak hier de tekst van het recept", text: $pasted, axis: .vertical).lineLimit(5...14); Button("Maak hier een recept van") { Task { await read(pasted, link: incoming.link ?? "") } }.disabled(pasted.count < 30) } footer: { Text("Werkt ook met de tekst onder een video of bericht.") }
                    }
                } else { VStack(spacing: 14) { ProgressView(); Text(step).foregroundStyle(Theme.muted) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .pageTitle(!parts.isEmpty ? "Recept \(at + 1) van \(parts.count)" : draft == nil ? "Recept" : "Klopt dit?").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(!parts.isEmpty ? "Stop" : slug == nil ? "Annuleer" : "Gooi weg") { if parts.isEmpty { cancel() } else { finish() } }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) { if draft != nil { if isSaving { ProgressView() } else { Button("Bewaar") { save() }.disabled(draft?.name.trimmingCharacters(in: .whitespaces).isEmpty ?? true) } } }
                if !parts.isEmpty { ToolbarItem(placement: .bottomBar) { Button(at + 1 < parts.count ? "Sla over, naar \(parts[at + 1].name)" : "Sla over en sluit") { next() }.lineLimit(1).disabled(isSaving) } }
            }
        }
        .interactiveDismissDisabled(draft != nil || !parts.isEmpty)
        .onDisappear { ahead.values.forEach { $0.cancel() } }
        .task { if store.containers.isEmpty { await store.loadContainers() }; if services.homeAssistant == nil { await services.resolveHomeAssistant() }; if status.states.isEmpty { await status.loadHome(services) }; await fetch() }
    }
    private func fetch(again: Bool = false) async {
        guard let mealie = services.mealie(store) else { error = "Koppel eerst Mealie bij Beheer, Gekoppelde apps."; return }
        if let pdf = incoming.pdf {
            step = "Pagina's lezen…"
            let read = await PageReader.pages(pdf)
            let all = read.joined(separator: "\n")
            guard all.count > 30 else { error = "Ik kan hier geen recept in lezen."; return }
            if await sort(read, pdf) { return }
            picture = await PageReader.photo(pdf, 1...max(read.count, 1))
            await self.read(all, link: ""); return
        }
        if let text = incoming.text, incoming.link == nil {
            guard text.count > 60 else { error = "In wat je deelde staat geen link en geen recept."; return }
            if await sort([text], nil) { return }
            await read(text, link: ""); return
        }
        guard let link = incoming.link else { return }
        if !again, let hit = await mealie.known(link) { known = hit; return }
        do {
            let made = try await mealie.add(link), full = try await mealie.recipe(made)
            slug = full.slug; recipeID = full.id
            let d = RecipeDraft(full); before = d
            if await !mealie.showsPicture(full.id) { step = "Foto zoeken…"; recipeID = nil; picture = await PictureFinder.find(link) }
            draft = await dutch(d)
        } catch is CancellationError {} catch {
            // Soms klaagt Mealie over een trage foto, terwijl het recept er al staat. Dan gebruiken we dat, anders krijg je het dubbel.
            if let hit = await mealie.known(link), let full = try? await mealie.recipe(hit.slug), !(full.recipeIngredient ?? []).isEmpty {
                slug = full.slug; recipeID = full.id
                let d = RecipeDraft(full); before = d
                if await !mealie.showsPicture(full.id) { step = "Foto zoeken…"; recipeID = nil; picture = await PictureFinder.find(link) }
                draft = await dutch(d); return
            }
            // Mealie kan de pagina niet lezen. Dan proberen we het met de tekst van de pagina.
            step = "Mealie kan het niet lezen, ik probeer het zelf…"
            if let page = await PictureFinder.page(link) {
                if let hit = RecipePage.read(page, link: link) { picture = await PictureFinder.find(link, html: page); draft = await dutch(hit.draft); return }
                picture = await PictureFinder.find(link, html: page)
                let html = page.replacingOccurrences(of: "(?is)<(script|style|noscript|svg)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
                let text = Feed.plain(html.replacingOccurrences(of: "<(br|/p|/li|/div|/h[1-6])[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])).replacingOccurrences(of: "[ \\t]*\\n\\s*", with: "\n", options: .regularExpression)
                if text.count > 200 { await read(text, link: link); return }
            }
            self.error = "Op deze pagina staat geen recept dat ik kan lezen."
        }
    }
    /// Een buitenlands recept wordt meteen Nederlands. Lukt dat niet, dan krijg je het zoals het is.
    private func dutch(_ d: RecipeDraft) async -> RecipeDraft {
        guard !RecipePage.isDutch(d), let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { return d }
        step = "Vertalen naar het Nederlands…"
        guard let answer = try? await home.generate(RecipePage.translate(d), entity: brain.id), var new = RecipeDraft.parse(answer) else { return d }
        new.link = d.link; if new.servings.isEmpty { new.servings = d.servings }; if new.time.isEmpty { new.time = d.time }
        return new
    }
    private func read(_ text: String, link: String) async {
        guard let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { error = "Er is geen AI-dienst gevonden in Home Assistant."; return }
        error = nil; step = "Het recept uitzoeken…"
        do {
            guard var d = RecipeDraft.parse(try await home.generate(RecipeDraft.question(text), entity: brain.id)) else { error = "Hier staat geen recept in."; return }
            d.link = link; draft = d
        } catch { self.error = error.localizedDescription }
    }
    // MARK: Meer recepten in één document

    /// Zoekt uit welke recepten erin staan. Is het er maar een, dan gaat het de gewone weg.
    private func sort(_ read: [String], _ pdf: Data?) async -> Bool {
        guard read.reduce(0, { $0 + $1.count }) > 900, let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { return false }
        var lists: [[RecipeBook.Part]] = []
        let chunks = RecipeBook.chunks(read.count)
        for (n, range) in chunks.enumerated() {
            step = chunks.count > 1 ? "Recepten zoeken, deel \(n + 1) van \(chunks.count)…" : "Kijken welke recepten erin staan…"
            guard let answer = try? await home.generate(RecipeBook.question(read, range), entity: brain.id) else { continue }
            lists.append(RecipeBook.parse(answer, count: read.count))
        }
        let found = RecipeBook.merge(lists)
        guard found.count > 1 else { return false }
        pages = read; parts = found
        await open(0)
        return true
    }
    /// Eentje vooruit werken, dan staat het volgende recept al klaar als je dit hebt nagekeken.
    private func prepare(_ n: Int) -> Task<RecipeDraft?, Never>? {
        guard parts.indices.contains(n), let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { return nil }
        if let busy = ahead[n] { return busy }
        let question = RecipeBook.question(parts[n], pages), id = brain.id
        let task = Task<RecipeDraft?, Never> {
            for _ in 0..<2 { if Task.isCancelled { return nil }; if let answer = try? await home.generate(question, entity: id), let d = RecipeDraft.parse(answer) { return d } }
            return nil
        }
        ahead[n] = task
        return task
    }
    private func open(_ n: Int) async {
        at = n; draft = nil; slug = nil; before = nil; recipeID = nil; picture = nil; error = nil; pasted = ""
        step = "\(parts[n].name) uitzoeken…"
        let made = await prepare(n)?.value
        guard at == n else { return }
        if let pdf = incoming.pdf { picture = await PageReader.photo(pdf, parts[n].from...parts[n].to) }
        guard at == n else { return }
        if let made { draft = made } else { error = "\(parts[n].name) kon ik niet lezen. Sla het over, of plak de tekst hieronder." }
        _ = prepare(n + 1)
    }
    private func next() { if at + 1 < parts.count { let n = at + 1; Task { await open(n) } } else { finish() } }
    private func finish() {
        dismiss()
        if saved > 0 { Toast.shared.show(saved == 1 ? "1 recept bewaard" : "\(saved) recepten bewaard", "fork.knife") }
    }

    private func save() {
        guard let mealie = services.mealie(store), let draft else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let clean = RecipeDraft(name: draft.name, servings: draft.servings, time: draft.time, link: draft.link, ingredients: draft.ingredients.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, steps: draft.steps.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
                let new: String
                if let slug { new = clean != before ? try await mealie.save(slug, clean, before: before) : slug }
                else if !clean.link.isEmpty, let hit = await mealie.known(clean.link) { new = try await mealie.save(hit.slug, clean) }
                else { new = try await mealie.create(clean) }
                let isComplete: Bool
                if let picture { isComplete = await mealie.addPicture(new, picture) } else { isComplete = true }
                Together.shared.pushSoon(); saved += 1
                if parts.isEmpty { dismiss() } else { next() }
                if !isComplete { store.alert = AppAlert(title: "Foto niet bewaard", message: "Het recept staat erin, maar de foto wilde niet mee. Open het recept en tik op de camera om het nog eens te proberen.") }
            } catch { store.show("Recept", error) }
        }
    }
    private func cancel() {
        // Mealie had het al opgeslagen om het te kunnen tonen.
        if let slug, let mealie = services.mealie(store) { Task { try? await mealie.remove(slug) } }
        dismiss()
    }
}
/// Naam, foto, ingrediënten en stappen aanpassen.
struct RecipeForm: View {
    @Binding var draft: RecipeDraft
    @Binding var picture: Data?
    var recipeID: String?
    @State private var item: PhotosPickerItem?
    var body: some View {
        Form {
            Section {
                Group { if let picture, let image = UIImage(data: picture) { Image(uiImage: image).resizable().scaledToFill() } else if let recipeID { RecipePicture(id: recipeID) } else { ZStack { Theme.accent.opacity(0.16); Image(systemName: "fork.knife").font(.title).foregroundStyle(Theme.muted) } } }
                    .frame(height: 180).frame(maxWidth: .infinity).clipped().listRowInsets(EdgeInsets())
                PhotosPicker(selection: $item, matching: .images) { Label(picture == nil && recipeID == nil ? "Geen foto gevonden. Kies er een" : "Andere foto", systemImage: "photo") }
                TextField("Naam", text: $draft.name, axis: .vertical).font(.headline)
                HStack { Text("Personen"); Spacer(); TextField("4", text: $draft.servings).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 80) }
                HStack { Text("Tijd"); Spacer(); TextField("30 minuten", text: $draft.time).multilineTextAlignment(.trailing) }
            }
            Section("Ingrediënten") { rows(\.ingredients); Button("Voeg toe", systemImage: "plus") { draft.ingredients.append("") } }
            Section("Zo maak je het") { rows(\.steps); Button("Voeg een stap toe", systemImage: "plus") { draft.steps.append("") } }
        }
        .onChange(of: item) { _, new in Task { if let data = try? await new?.loadTransferable(type: Data.self), let image = UIImage(data: data)?.fitted(1400) { picture = image.jpegData(compressionQuality: 0.85) } } }
    }
    private func rows(_ path: WritableKeyPath<RecipeDraft, [String]>) -> some View {
        ForEach(draft[keyPath: path].indices, id: \.self) { i in TextField("", text: Binding(get: { draft[keyPath: path].indices.contains(i) ? draft[keyPath: path][i] : "" }, set: { if draft[keyPath: path].indices.contains(i) { draft[keyPath: path][i] = $0 } }), axis: .vertical) }
            .onDelete { draft[keyPath: path].remove(atOffsets: $0) }
    }
}
/// Een bestaand recept aanpassen.
struct RecipeEditView: View {
    let recipe: Mealie.Full
    let done: (String) -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RecipeDraft
    @State private var picture: Data?
    @State private var isBusy = false
    init(recipe: Mealie.Full, done: @escaping (String) -> Void) { self.recipe = recipe; self.done = done; _draft = State(initialValue: RecipeDraft(recipe)) }
    var body: some View {
        RecipeForm(draft: $draft, picture: $picture, recipeID: recipe.id)
            .pageTitle("Recept aanpassen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { if isBusy { ProgressView() } else { Button("Bewaar") { isBusy = true; Task { defer { isBusy = false }; do { guard let mealie = services.mealie(store) else { throw ServiceError.unreachable("Mealie") }; let slug = try await mealie.save(recipe.slug, draft, before: RecipeDraft(recipe)); if let picture { try await mealie.setPicture(slug, picture) }; done(slug); dismiss() } catch { store.show("Recept", error) } } } } }
            }
    }
}
/// Leest de tekst uit een pdf of foto, op de iPhone zelf.
enum PageReader {
    /// De tekst per pagina. Staat er geen tekst in, zoals bij een foto of scan, dan leest de iPhone het beeld.
    static func pages(_ pdf: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(data: pdf) else { return [] }
            return (0..<min(doc.pageCount, 200)).map { n in
                autoreleasepool {
                    guard let page = doc.page(at: n) else { return "" }
                    let text = page.string ?? ""
                    guard text.trimmingCharacters(in: .whitespacesAndNewlines).count < 40, n < 80, let cg = render(page).cgImage else { return text }
                    let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.recognitionLanguages = ["nl-NL", "en-US"]
                    try? VNImageRequestHandler(cgImage: cg).perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                }
            }
        }.value
    }
    /// De grootste foto op deze pagina's. Zit er geen losse foto in, dan de eerste pagina zelf.
    static func photo(_ pdf: Data, _ range: ClosedRange<Int>) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(data: pdf) else { return nil }
            var best: UIImage?, size: CGFloat = 0
            for n in range.prefix(8) {
                guard let page = doc.page(at: n - 1), let inner = page.pageRef?.dictionary else { continue }
                for data in images(inner) {
                    guard let image = UIImage(data: data) else { continue }
                    let short = min(image.size.width, image.size.height), long = max(image.size.width, image.size.height)
                    // Lange smalle plaatjes zijn versiering.
                    if short >= 280, long / short < 3, short * long > size { best = image; size = short * long }
                }
            }
            if let best { return best.fitted(1400).jpegData(compressionQuality: 0.85) }
            return doc.page(at: range.lowerBound - 1).flatMap { render($0).fitted(1400).jpegData(compressionQuality: 0.85) }
        }.value
    }
    private static func render(_ page: PDFPage) -> UIImage { let box = page.bounds(for: .mediaBox), scale = 1800 / max(box.width, box.height, 1); return page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox) }
    private static func images(_ owner: CGPDFDictionaryRef, _ depth: Int = 0) -> [Data] {
        var resources: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?, found: [Data] = []
        guard depth < 3, CGPDFDictionaryGetDictionary(owner, "Resources", &resources), let resources, CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return [] }
        CGPDFDictionaryApplyBlock(objects, { _, value, _ in
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(value, .stream, &stream), let stream, let inner = CGPDFStreamGetDictionary(stream) else { return true }
            var kind: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(inner, "Subtype", &kind), let kind else { return true }
            if strcmp(kind, "Form") == 0 { found += images(inner, depth + 1) }
            else if strcmp(kind, "Image") == 0 { var format = CGPDFDataFormat.raw; if let data = CGPDFStreamCopyData(stream, &format), format != .raw { found.append(data as Data) } }
            return true
        }, nil)
        return found
    }
}

/// Uitleg om HomeHub in het deelmenu te krijgen.
struct ShareHelpView: View {
    @Environment(\.openURL) private var openURL
    private let steps = ["Staat HomeHub niet in het deelmenu? Dan kan het ook zo. Open de app Opdrachten en tik op het plusje.", "Zoek bij acties naar HomeHub en kies Recept uit een app.", "Tik op Tekst en kies Invoer van opdracht.", "Tik op het pijltje naast de naam, kies Naam wijzigen en noem hem Recept uit app.", "Tik onderaan op het rondje met de i en zet Toon in deelpaneel aan.", "Klaar. In Albert Heijn, Jumbo of Picnic: Deel, Recept uit app."]
    var body: some View {
        List {
            Section("Zo deel je") { Label("Tik in een andere app op Deel en kies HomeHub.", systemImage: "square.and.arrow.up"); Label("Een link of recept opent meteen het scherm Recept toevoegen.", systemImage: "fork.knife"); Label("Bij een pdf kies je: recept, label printen of Paperless.", systemImage: "doc"); Text("Zie je HomeHub niet? Veeg in het deelmenu de rij met apps naar links, tik op Meer en zet HomeHub aan.").foregroundStyle(Theme.muted) }
            Section { ForEach(Array(steps.enumerated()), id: \.offset) { i, s in HStack(alignment: .top, spacing: 13) { Text("\(i + 1)").font(.headline).foregroundStyle(.white).frame(width: 30, height: 30).background(Theme.accent, in: Circle()); Text(s) } }; Button("Open Opdrachten", systemImage: "arrow.up.forward.app") { openURL(URL(string: "shortcuts://create-shortcut")!) } } header: { Text("Eén keer instellen") } footer: { Text("Heb je al een opdracht voor Safari, laat die dan staan: die blijft gewoon werken. Voor Safari kies je de actie Bewaar recept in HomeHub, met Link in plaats van Tekst. Een foto of pdf van een recept deel je rechtstreeks: kies HomeHub en daarna Recept.") }
        }
        .pageTitle("Recepten delen")
    }
}

// MARK: Koelkastfoto

struct FridgeView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var image: UIImage?
    @State private var step: String?
    @State private var error: String?
    @State private var seen: [String] = []
    @State private var ideas: [FridgeIdea] = []
    @State private var draft: RecipeDraft?
    @State private var orders: Order?
    private struct Order: Identifiable { let id = UUID(); let items: [String] }
    var body: some View {
        List {
            Section {
                if let image { Image(uiImage: image).resizable().scaledToFill().frame(height: 200).frame(maxWidth: .infinity).clipped().listRowInsets(EdgeInsets()) }
                if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { camera = true } label: { Label("Maak een foto", systemImage: "camera").fontWeight(.semibold) } }
                PhotosPicker(selection: $item, matching: .images) { Label("Kies een foto", systemImage: "photo") }
                if let step { HStack { Text(step); Spacer(); ProgressView() } }
                if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
            } footer: { if image == nil { Text("Doe de koelkast open, maak een foto en je krijgt drie ideeën. De foto gaat naar je AI-dienst in Home Assistant en wordt daarna gewist.") } }
            if !ideas.isEmpty {
                Section("Dit kan") {
                    ForEach(ideas) { i in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(i.name).font(.body.weight(.semibold)); Text(i.why).foregroundStyle(Theme.muted)
                            if !i.missing.isEmpty { Text("Nog nodig: \(i.missing.joined(separator: ", "))").font(.system(size: 14)) }
                            HStack { Button("Maak het recept") { write(i) }.fontWeight(.semibold).disabled(step != nil); Spacer(); if !i.missing.isEmpty, HomePick.shoppingList(status.states) != nil { Button("In Picnic") { orders = Order(items: i.missing) } } }.buttonStyle(.borderless)
                        }
                    }
                }
                Section("Ik zie") { Text(seen.joined(separator: ", ")).foregroundStyle(Theme.muted) }
            }
        }
        .pageTitle("Wat ligt er nog?")
        .task(id: services.homeAssistantURL) { if store.containers.isEmpty { await store.loadContainers() }; if status.states.isEmpty { await status.loadHome(services) } }
        .onChange(of: item) { _, new in Task { if let data = try? await new?.loadTransferable(type: Data.self), let picked = UIImage(data: data) { look(picked) } } }
        .fullScreenCover(isPresented: $camera) { CameraPicker { new in camera = false; if let new { look(new) } }.ignoresSafeArea() }
        .sheet(item: $orders) { o in NavigationStack { OrderView(items: o.items) }.lockable() }
        .sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } })) { if let draft { NavigationStack { NewRecipeView(draft: draft) }.lockable() } }
    }
    private func look(_ new: UIImage) {
        image = new; ideas = []; error = nil
        guard let home = services.homeAssistant, let brain = HomePick.thinker(status.states), let data = new.fitted(1280).jpegData(compressionQuality: 0.8) else { error = "Er is geen AI-dienst gevonden in Home Assistant."; return }
        step = "Even in je koelkast kijken…"
        Task { defer { step = nil }; do { let answer = try await home.look(data, FridgeIdea.question, entity: brain.id); if let hit = FridgeIdea.parse(answer) { seen = hit.seen; ideas = hit.ideas; share() } else { error = "Ik zie hier geen eten in. Probeer een foto van dichterbij." } } catch { self.error = error.localizedDescription } }
    }
    /// Zo staat de uitkomst ook op de site, bij Eten.
    private func share() {
        let dishes = ideas.map { JSONValue.object(["naam": .string($0.name), "waarom": .string($0.why), "mist": .array($0.missing.map { .string($0) })]) }
        Task { if store.extra?.samen == nil { await store.loadExtra() }; _ = try? await services.samen(store)?.act("koelkastuit", ["zie": .array(seen.map { .string($0) }), "gerechten": .array(dishes)]) }
    }
    private func write(_ idea: FridgeIdea) {
        guard let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { return }
        step = "Recept schrijven…"
        Task { defer { step = nil }; do { draft = RecipeDraft.parse(try await home.generate(FridgeIdea.recipe(idea.name, seen), entity: brain.id)); if draft == nil { error = "Dat werd geen recept. Probeer het nog eens." } } catch { self.error = error.localizedDescription } }
    }
}
struct NewRecipeView: View {
    @State var draft: RecipeDraft
    @State private var picture: Data?
    @State private var isBusy = false
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        RecipeForm(draft: $draft, picture: $picture)
            .pageTitle("Klopt dit?").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { if isBusy { ProgressView() } else { Button("Bewaar") { isBusy = true; Task { defer { isBusy = false }; do { guard let mealie = services.mealie(store) else { throw ServiceError.unreachable("Mealie") }; _ = try await mealie.create(draft, picture: picture); dismiss() } catch { store.show("Recept", error) } } } } }
            }
    }
}
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { done(info[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

// MARK: Kookstand

/// Groot en stap voor stap. Het scherm blijft aan, en de tablet loopt mee.
struct CookView: View {
    let recipe: RecipeDraft
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @Environment(\.dismiss) private var dismiss
    @AppStorage("announceSpeaker") private var speaker = ""
    @AppStorage("cookOnTablet") private var tablet = true
    @AppStorage("cookSpeaks") private var speaks = false
    @State private var voice = AVSpeechSynthesizer()
    @State private var asksTimer = false
    @State private var timerName = ""
    @State private var timerMinutes = 10
    @State private var step = 0
    @State private var timers: [CookClock] = []
    @State private var shows = false
    struct CookClock: Identifiable, Equatable { let id = UUID(); let name: String; let end: Date; var isDone = false }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Button("Stop") { stop() }.font(.headline); Spacer(); Text("Stap \(step + 1) van \(recipe.steps.count)").foregroundStyle(Theme.muted).monospacedDigit(); Spacer(); Button { speaks.toggle(); if speaks { say(recipe.steps.indices.contains(step) ? recipe.steps[step] : "") } else { voice.stopSpeaking(at: .immediate) } } label: { Image(systemName: speaks ? "speaker.wave.2.fill" : "speaker.slash").frame(width: 40, height: 40) }.accessibilityLabel(speaks ? "Stop met voorlezen" : "Lees de stappen voor"); Button("Nodig") { shows = true }.font(.headline) }.padding(18)
            ThinBar(fraction: Double(step + 1) / Double(max(recipe.steps.count, 1)), color: Theme.accent).padding(.horizontal, 18)
            ScrollView { Text(recipe.steps.indices.contains(step) ? recipe.steps[step] : "").font(.system(size: 30, weight: .medium)).lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading).padding(22) }.id(step)
            VStack(spacing: 12) {
                ForEach(timers) { t in
                    TimelineView(.periodic(from: .now, by: 1)) { now in
                        let left = max(0, Int(t.end.timeIntervalSince(now.date).rounded(.up)))
                        HStack { Image(systemName: left == 0 ? "bell.fill" : "timer"); Text(t.name).fontWeight(.medium).lineLimit(1); Spacer(); Text(left == 0 ? "Klaar!" : String(format: "%d:%02d", left / 60, left % 60)).font(.title3.weight(.bold)).monospacedDigit(); Button { remove(t) } label: { Image(systemName: "xmark.circle.fill").font(.title2) }.accessibilityLabel("Stop wekker") }
                            .padding(13).background(left == 0 ? AnyShapeStyle(Theme.warm.opacity(0.35)) : AnyShapeStyle(Theme.card), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                if recipe.steps.indices.contains(step), let s = CookTimer.seconds(recipe.steps[step]), !timers.contains(where: { $0.name == name(s) }) { Button { start(s) } label: { Label("Zet wekker: \(s % 3600 == 0 ? "\(s / 3600) uur" : "\(s / 60) minuten")", systemImage: "timer").frame(maxWidth: .infinity) }.buttonStyle(PillButton()) }
                Button { timerName = ""; asksTimer = true } label: { Label(timers.isEmpty ? "Eigen wekker" : "Nog een wekker", systemImage: "plus").font(.system(size: 16, weight: .semibold)) }
                HStack(spacing: 12) {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").font(.title2.weight(.bold)).frame(width: 74, height: 64).background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous)) }.disabled(step == 0).opacity(step == 0 ? 0.4 : 1).accessibilityLabel("Vorige stap")
                    Button { step + 1 < recipe.steps.count ? move(1) : stop() } label: { Text(step + 1 < recipe.steps.count ? "Volgende" : "Eet smakelijk").font(.title3.weight(.bold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 64).background(Theme.accent, in: RoundedRectangle(cornerRadius: 22, style: .continuous)) }
                }
                .buttonStyle(.plain)
            }
            .padding(18)
        }
        .background { PageBackground() }
        .sensoryFeedback(.impact, trigger: step)
        .onChange(of: step) { if speaks { say(recipe.steps.indices.contains(step) ? recipe.steps[step] : "") } }
        .sheet(isPresented: $asksTimer) { timerSheet }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; share() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; voice.stopSpeaking(at: .immediate) }
        .task { if status.states.isEmpty { await status.loadHome(services) }; await poll(every: 1) { await ring() } }
        .sheet(isPresented: $shows) {
            NavigationStack {
                List {
                    Section("Dit heb je nodig") { ForEach(recipe.ingredients, id: \.self) { Text($0) } }
                    Section { Toggle("Lees de stappen voor", isOn: $speaks); Toggle("Ook op de tablet", isOn: $tablet).onChange(of: tablet) { _, _ in share() }; Picker("Wekker op Echo", selection: $speaker) { Text("Niet").tag(""); ForEach(HomePick.speaker(status.states)) { Text($0.shortName).tag($0.id) } } } footer: { Text("De Echo zegt het als de tijd om is, zolang deze kookstand open staat. Je iPhone geeft altijd een melding.") }
                }
                .pageTitle(recipe.name).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gereed") { shows = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }
    /// Aardappels, oven, rijst: elke wekker krijgt zijn eigen naam.
    private var timerSheet: some View {
        NavigationStack {
            Form {
                Section { TextField("Waarvoor? Bijvoorbeeld rijst", text: $timerName); ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(["Oven", "Rijst", "Pasta", "Aardappels", "Groente", "Vlees", "Saus"], id: \.self) { n in Button(n) { timerName = n }.buttonStyle(.bordered).buttonBorderShape(.capsule) } } } }
                Section { Stepper("\(timerMinutes) \(timerMinutes == 1 ? "minuut" : "minuten")", value: $timerMinutes, in: 1...300); ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach([3, 5, 8, 10, 12, 15, 20, 30, 45, 60], id: \.self) { m in Button("\(m)") { timerMinutes = m }.buttonStyle(.bordered).buttonBorderShape(.capsule) } } } }
            }
            .pageTitle("Wekker").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { asksTimer = false } }; ToolbarItem(placement: .confirmationAction) { Button("Start") { let n = timerName.trimmingCharacters(in: .whitespaces); start(timerMinutes * 60, n.isEmpty ? "Wekker \(timers.count + 1)" : n); asksTimer = false } } }
        }
        .presentationDetents([.medium])
    }
    private func say(_ text: String) {
        guard !text.isEmpty else { return }
        voice.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]); try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text); u.voice = AVSpeechSynthesisVoice(language: "nl-NL"); u.rate = 0.48; voice.speak(u)
    }
    private func name(_ s: Int) -> String { "Stap \(step + 1), \(s % 3600 == 0 ? "\(s / 3600) uur" : "\(s / 60) min")" }
    private func move(_ n: Int) { step = min(max(step + n, 0), recipe.steps.count - 1); if tablet { Task { _ = try? await services.samen(store)?.act("kookstap", ["stap": .number(Double(step))]) } } }
    private func share() {
        guard let client = services.samen(store) else { return }
        Task { if tablet { _ = try? await client.act("koken", ["naam": .string(recipe.name), "stappen": .array(recipe.steps.map { .string($0) }), "nodig": .array(recipe.ingredients.map { .string($0) })]); if step > 0 { _ = try? await client.act("kookstap", ["stap": .number(Double(step))]) } } else { _ = try? await client.act("kookklaar") } }
    }
    private func stop() { if tablet { Task { _ = try? await services.samen(store)?.act("kookklaar") } }; timers.forEach(remove); dismiss() }
    private func start(_ seconds: Int, _ title: String? = nil) {
        let t = CookClock(name: title ?? name(seconds), end: Date().addingTimeInterval(Double(seconds)))
        withAnimation { timers.append(t) }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let c = UNMutableNotificationContent(); c.title = title.map { "\($0) is klaar" } ?? "De tijd is om"; c.body = title == nil ? "\(recipe.name), \(t.name.lowercased())" : recipe.name; c.sound = .default; c.interruptionLevel = .timeSensitive
            try? await center.add(UNNotificationRequest(identifier: "koken-\(t.id)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(seconds), repeats: false)))
        }
    }
    private func remove(_ t: CookClock) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["koken-\(t.id)"]); withAnimation { timers.removeAll { $0.id == t.id } } }
    private func ring() async {
        for i in timers.indices where !timers[i].isDone && timers[i].end <= Date() {
            timers[i].isDone = true
            if speaks { say("De tijd is om. \(timers[i].name).") }
            if !speaker.isEmpty { try? await services.homeAssistant?.service("notify", "send_message", data: ["entity_id": .string(speaker), "message": .string("De tijd is om. \(recipe.name), \(timers[i].name).")]) }
        }
    }
}
