import PhotosUI
import SwiftUI

// MARK: Aanbiedingen en vaste producten

/// Wat je bij Albert Heijn wilt meenemen. Staat alleen in de app.
enum AHList {
    static let key = "ahList"
    static func load(_ text: String) -> [String] { (try? JSONDecoder().decode([String].self, from: Data(text.utf8))) ?? [] }
    static func save(_ list: [String]) -> String { (try? JSONEncoder().encode(list)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
}
struct OfferRow: View {
    let offer: Offer
    @AppStorage(AHList.key) private var text = ""
    @Environment(\.openURL) private var openURL
    var body: some View {
        let list = AHList.load(text), isOn = list.contains(offer.title)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(offer.title).font(.body.weight(.semibold)).lineLimit(2)
                HStack(spacing: 7) {
                    if let deal = offer.deal, !deal.isEmpty { Text(deal).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3).background(Color(uiColor: Theme.hex("C75000")), in: Capsule()) }
                    if !offer.price.isEmpty { Text(offer.price).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Button { text = AHList.save(isOn ? list.filter { $0 != offer.title } : list + [offer.title]) } label: { Image(systemName: isOn ? "checkmark.circle.fill" : "plus.circle").font(.title2).foregroundStyle(isOn ? Theme.good : Theme.tint).frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel(isOn ? "Haal van je lijst" : "Zet op je lijst voor Albert Heijn")
        }
        .contentShape(Rectangle())
        .contextMenu { if let link = offer.link { Button("Bekijk bij Albert Heijn", systemImage: "safari") { openURL(link) } } }
    }
}
struct OffersView: View {
    @Environment(HomeStatus.self) private var status
    @AppStorage(AHList.key) private var text = ""
    @State private var all: [Offer] = []
    @State private var search = ""
    @State private var error: String?
    var body: some View {
        let list = AHList.load(text), mine = Offer.matched(status.states, "boodschappenlijst") + Offer.matched(status.states, "vaste_zoektermen")
        let hits = all.filter { search.isEmpty || Match.hit(search, [$0.title, $0.category ?? ""]) }
        List {
            if !list.isEmpty && search.isEmpty {
                Section("Meenemen bij Albert Heijn") {
                    ForEach(list, id: \.self) { t in Button { withAnimation { text = AHList.save(list.filter { $0 != t }) } } label: { HStack(spacing: 13) { Image(systemName: "circle").font(.title2).foregroundStyle(Theme.muted); Text(t); Spacer(minLength: 0) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Vink af") }
                }
            }
            if search.isEmpty && !mine.isEmpty { Section { ForEach(mine) { OfferRow(offer: $0) } } header: { Text("Past bij jou") } footer: { Text("De app kijkt naar je winkelwagen en je vaste producten. Die woorden pas je aan in Home Assistant, bij Aanbiedingen in het menu.") } }
            ForEach(Dictionary(grouping: hits) { $0.category ?? "Overig" }.sorted { $0.key < $1.key }, id: \.key) { group, items in Section(group) { ForEach(items) { OfferRow(offer: $0) } } }
        }
        .overlay { if all.isEmpty { if let error { ContentUnavailableView("Laden lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) } else if mine.isEmpty { ProgressView() } } }
        .searchable(text: $search, prompt: "Zoek een aanbieding")
        .pageTitle("Aanbiedingen")
        .refreshable { await load() }
        .task { await load() }
    }
    private func load() async { do { all = try await Offer.all(); error = nil } catch is CancellationError {} catch { self.error = error.localizedDescription } }
}
struct RegularsView: View {
    @AppStorage(Regular.key) private var text = ""
    @State private var new = ""
    var body: some View {
        let list = Regular.load(text)
        List {
            Section { HStack { TextField("Bijvoorbeeld halfvolle melk", text: $new).onSubmit(add); Button(action: add) { Image(systemName: "plus.circle.fill").font(.title2) }.buttonStyle(.borderless).disabled(new.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel("Voeg toe") } } footer: { Text("De app leert deze lijst zelf van wat er in je Picnic-wagen staat. Met de ster zet je iets vooraan.") }
            Section {
                ForEach(list) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text(r.name); if r.count > 1 { Text("\(r.count) keer in je wagen").font(.system(size: 14)).foregroundStyle(Theme.muted) } }
                        Spacer()
                        Button { text = Regular.save(Regular.learn(list.map { var c = $0; if c.id == r.id { c.isPinned.toggle() }; return c }, [])) } label: { Image(systemName: r.isPinned ? "star.fill" : "star").foregroundStyle(r.isPinned ? Color.yellow : Theme.muted).frame(width: 44, height: 40) }.buttonStyle(.borderless).accessibilityLabel(r.isPinned ? "Niet meer vooraan" : "Zet vooraan")
                    }
                }
                .onDelete { gone in var l = list; l.remove(atOffsets: gone); text = Regular.save(l) }
            }
        }
        .pageTitle("Vaste producten")
    }
    private func add() {
        let name = new.trimmingCharacters(in: .whitespaces), list = Regular.load(text)
        guard !name.isEmpty, !list.contains(where: { $0.name == name }) else { return }
        text = Regular.save(Regular.learn([Regular(name: name.capitalizedFirst, count: 1, last: Date(), isPinned: true)] + list, [])); new = ""
    }
}

// MARK: Recepten en weekmenu

/// Recepten als eigen onderdeel in het menu, dus ook onderin te zetten.
struct FoodTab: View {
    var body: some View { NavigationStack { KitchenView(title: "Recepten").toolbar { ToolbarItem(placement: .topBarLeading) { PlainMenuButton() } }.rootPage(.food) } }
}
struct KitchenView: View {
    @AppStorage(GroupHeader.key) private var closed = ""
    var title = "Eten"
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @State private var shows = "alles"
    @State private var meals: [Mealie.Meal] = []
    @State private var recipes: [Mealie.Recipe] = []
    @State private var search = ""
    @State private var isAdding = false
    @State private var importing: IncomingRecipe?
    @State private var next: IncomingRecipe?
    @State private var isBusy = false
    @State private var hasLoaded = false
    @State private var error: String?
    @State private var planning: Day?
    private struct Day: Identifiable { let date: Date; var id: Date { date } }
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.startOfDay(for: Date())) } }

    var body: some View {
        Group {
            if services.secrets[.mealie] == nil { ConnectPrompt(service: .mealie, text: "Mealie staat klaar op je server. Koppel hem, dan staan hier je recepten en je weekmenu.") }
            else {
                List {
                    Section { Picker("Toon", selection: $shows) { Text("Recepten").tag("alles"); Text("Weekmenu").tag("menu") }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
                    if shows == "menu" { menu } else { book }
                }
                .overlay { if let error, meals.isEmpty, recipes.isEmpty { ContentUnavailableView("Mealie werkt niet", systemImage: "exclamationmark.triangle", description: Text(error)) } }
                .refreshable { await load() }
            }
        }
        .pageTitle(title)
        .toolbar { if services.secrets[.mealie] != nil { ToolbarItem(placement: .primaryAction) { Button("Recept toevoegen", systemImage: "plus") { isAdding = true } } } }
        // Het importscherm hoort bij deze pagina zelf. Anders zou het pas komen nadat je Eten sluit.
        .sheet(isPresented: $isAdding, onDismiss: { if let n = next { next = nil; shows = "alles"; importing = n } }) { AddRecipeView { next = $0; isAdding = false }.presentationDetents([.medium, .large]).lockable() }
        .sheet(item: $importing, onDismiss: { Task { await load() } }) { RecipeImportView(incoming: $0).lockable() }
        .onChange(of: router.recipe) { old, new in if old != nil && new == nil { Task { await load() } } }
        .sheet(item: $planning) { d in NavigationStack { MealPicker(date: d.date, recipes: recipes) { await load() } }.lockable() }
        .task(id: services.baseURL(.mealie, store)) { if store.containers.isEmpty { await store.loadContainers() }; await load() }
    }
    @ViewBuilder private var menu: some View {
        ForEach(days, id: \.self) { day in
            let mine = meals.filter { $0.date.hasPrefix(Mealie.day(day)) }
            Section(Calendar.current.isDateInToday(day) || Calendar.current.isDateInTomorrow(day) ? Format.day(day) : day.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).weekday(.wide).day().month(.wide)).capitalizedFirst) {
                ForEach(mine) { m in
                    Group { if let r = m.recipe { NavigationLink { RecipeView(slug: r.slug, title: r.name) } label: { row(r) } } else { Label(m.name, systemImage: "fork.knife") } }
                        .swipeActions { Button("Verwijder", role: .destructive) { Task { do { try await services.mealie(store)?.unplan(m.id); await load() } catch { store.show(m.name, error) } } } }
                }
                if Calendar.current.isDateInToday(day), mine.isEmpty { ExtraRow(extra: .useUp) }
                Button(mine.isEmpty ? "Kies wat je eet" : "Nog iets", systemImage: "plus") { planning = Day(date: day) }
            }
        }
    }
    @ViewBuilder private var book: some View {
        let shown = recipes.filter { search.isEmpty || Match.hit(search, [$0.name, $0.description ?? ""]) }
        Section { TextField("Zoek een recept", text: $search) }
        if search.isEmpty { Section { ExtraRow(extra: .stock); ExtraRow(extra: .barcodes); ExtraRow(extra: .fridge); ExtraRow(extra: .useUp); NavigationLink { ShareHelpView() } label: { RowLabel("Delen vanuit andere apps", systemImage: "square.and.arrow.up") } } }
        ForEach(Mealie.Course.allCases) { course in
            let items = shown.filter { $0.course == course }, key = "recept." + course.rawValue
            if !items.isEmpty {
                Section {
                    GroupHeader(id: key, title: course.rawValue, icon: course.icon, color: course.color, count: items.count)
                    if GroupHeader.isOpen(key, closed) || !search.isEmpty { ForEach(items) { r in NavigationLink { RecipeView(slug: r.slug, title: r.name) } label: { row(r) } } }
                }
            }
        }
        Section { if isBusy { HStack { Text("Recept ophalen…"); Spacer(); ProgressView() } } } footer: { if hasLoaded && recipes.isEmpty { Text("Nog geen recepten. Tik op het plusje en plak het adres van een recept, bijvoorbeeld van Allerhande of Leuke Recepten.") } }
    }
    private func row(_ r: Mealie.Recipe) -> some View {
        HStack(spacing: 13) {
            RecipePicture(id: r.id, has: Mealie.isPicture(r.image)).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) { Text(r.name).font(.body.weight(.semibold)).lineLimit(2); if !r.detail.isEmpty { Text(r.detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } }
        }
    }
    private func load() async {
        guard let client = services.mealie(store) else { return }
        do {
            async let plan = client.menu(from: days[0], days: 7)
            async let all = client.recipes()
            (meals, recipes) = try await (plan, all)
            error = nil; hasLoaded = true
            if await PictureFinder.repair(recipes, client), let new = try? await client.recipes() { recipes = new }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
/// Een link plakken of typen. De app vist zelf de link uit een bericht.
struct AddRecipeView: View {
    let done: (IncomingRecipe) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Plak of typ een link", text: $text, axis: .vertical).lineLimit(1...5).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    PasteButton(payloadType: String.self) { all in let t = all.joined(separator: " "); Task { @MainActor in text = t; if LinkFinder.first(t) != nil { go() } } }.labelStyle(.titleAndIcon).buttonBorderShape(.capsule)
                    Button { go() } label: { Text(LinkFinder.first(text) == nil && text.count > 60 ? "Lees deze tekst als recept" : "Haal het recept op").fontWeight(.semibold) }.disabled(LinkFinder.first(full) == nil && text.count < 60)
                } footer: { Text(LinkFinder.first(text).flatMap { $0 == text.trimmingCharacters(in: .whitespacesAndNewlines) ? nil : "Ik gebruik alleen de link: \($0)" } ?? "Er mag gewoon tekst omheen staan, de app vist de link eruit. Geen link? Plak dan de tekst van het recept.") }
            }
            .pageTitle("Recept toevoegen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
        }
    }
    /// "allerhande.nl/…" zonder https mag ook.
    private var full: String { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); return !t.contains(" ") && t.contains(".") && !t.lowercased().hasPrefix("http") ? "https://" + t : t }
    private func go() { if let link = LinkFinder.first(full) { done(IncomingRecipe(link: link)) } else if text.count >= 60 { done(IncomingRecipe(text: text)) } }
}
struct RecipePicture: View {
    let id: String
    var has = true
    /// Verandert na een nieuwe foto, zodat je niet de oude blijft zien.
    var version = 0
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    var body: some View { AsyncImage(url: has ? services.mealie(store)?.picture(id).flatMap { version == 0 ? $0 : URL(string: $0.absoluteString + "?v=\(version)") } : nil) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { ZStack { Theme.accent.opacity(0.16); Image(systemName: "fork.knife").foregroundStyle(Theme.muted) } } } }
}
private struct MealPicker: View {
    let date: Date
    let recipes: [Mealie.Recipe]
    let done: () async -> Void
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isBusy = false
    var body: some View {
        List {
            Section { TextField("Zoek, of typ zelf iets zoals pizza", text: $text); if !text.trimmingCharacters(in: .whitespaces).isEmpty { Button("Zet \"\(text)\" op het menu") { plan(nil, text) } } }
            Section("Je recepten") { ForEach(recipes.filter { text.isEmpty || Match.hit(text, [$0.name]) }) { r in Button { plan(r.id, "") } label: { Text(r.name).foregroundStyle(Color.primary) } }; if recipes.isEmpty { Text("Je hebt nog geen recepten.").foregroundStyle(Theme.muted) } }
        }
        .disabled(isBusy)
        .pageTitle(Format.day(date)).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
    }
    private func plan(_ recipe: String?, _ title: String) {
        isBusy = true
        Task { defer { isBusy = false }; do { try await services.mealie(store)?.plan(date, recipe: recipe, title: title); await done(); dismiss() } catch { store.show("Weekmenu", error) } }
    }
}
struct RecipeView: View {
    let slug, title: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @Environment(\.openURL) private var openURL
    @State private var recipe: Mealie.Full?
    @State private var error: String?
    @State private var orders = false
    @State private var cooks = false
    @State private var edits = false
    @State private var asks = false
    @State private var newSlug: String?
    @State private var people: Int?
    @State private var photo: PhotosPickerItem?
    @State private var picks = false
    @State private var camera = false
    @State private var version = 0
    @State private var busy: String?
    @Environment(\.dismiss) private var dismiss
    private var base: Int { max(Int(recipe?.recipeServings ?? 0), 0) }
    /// Zonder bekend aantal rekent de app met één keer het recept.
    private var factor: Double { guard let people else { return 1 }; return base > 0 ? Double(people) / Double(base) : Double(people) }
    private func put(_ course: Mealie.Course, _ r: Mealie.Full) async {
        guard let client = services.samen(store) else { store.alert = AppAlert(title: "Recept", message: "De server is nu niet bereikbaar."); return }
        do { try await client.course(r.slug, course); await load() } catch { store.show(r.name, error) }
    }
    private func scaled(_ r: Mealie.Full) -> RecipeDraft { var d = RecipeDraft(r); d.ingredients = d.ingredients.map { Portion.scale($0, factor) }; if let people, base > 0 { d.servings = "\(people)" }; return d }
    var body: some View {
        ScrollView {
            if let r = recipe {
                VStack(alignment: .leading, spacing: 22) {
                    RecipePicture(id: r.id, version: version).frame(height: 220).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Menu { if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Maak een foto", systemImage: "camera") { camera = true } }; Button("Kies een foto", systemImage: "photo") { picks = true } } label: { Image(systemName: "camera.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 46, height: 46).background(.black.opacity(0.55), in: Circle()) }.accessibilityLabel("Andere foto").padding(12)
                        }
                    if let busy { HStack(spacing: 10) { ProgressView(); Text(busy).foregroundStyle(Theme.muted) } }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.name).font(.title2.weight(.bold))
                        Text([r.totalTime, r.recipeServings.flatMap { $0 > 0 ? "\(Int($0)) personen" : nil }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(Theme.muted)
                        if let text = r.description, !text.isEmpty { Text(text) }
                    }
                    Menu {
                        ForEach(Mealie.Course.allCases) { c in Button(c.rawValue, systemImage: c.icon) { Task { await put(c, r) } } }
                    } label: {
                        let c = r.course ?? .other
                        HStack(spacing: 8) { Image(systemName: c.icon); Text(c.rawValue).fontWeight(.semibold); Image(systemName: "chevron.up.chevron.down").font(.footnote) }.foregroundStyle(.white).padding(.horizontal, 15).frame(minHeight: 44).background(c.color, in: Capsule())
                    }
                    .accessibilityLabel("Soort gerecht")
                    if !(r.recipeInstructions ?? []).isEmpty { Button { cooks = true } label: { Label("Begin met koken", systemImage: "frying.pan") }.buttonStyle(PillButton()) }
                    let list = (r.recipeIngredient ?? []).filter { !$0.text.isEmpty }
                    if !list.isEmpty {
                        CardSection("Ingrediënten") {
                            HStack(spacing: 14) {
                                Text(base > 0 ? "\(people ?? base) \((people ?? base) == 1 ? "persoon" : "personen")" : "\(people ?? 1) keer het recept").fontWeight(.semibold).monospacedDigit()
                                Spacer()
                                Button { people = max((people ?? max(base, 1)) - 1, 1) } label: { Image(systemName: "minus.circle.fill").font(.system(size: 32)) }.disabled((people ?? max(base, 1)) <= 1).accessibilityLabel("Minder")
                                Button { people = min((people ?? max(base, 1)) + 1, 30) } label: { Image(systemName: "plus.circle.fill").font(.system(size: 32)) }.accessibilityLabel("Meer")
                            }
                            .foregroundStyle(Theme.tint).buttonStyle(.plain).sensoryFeedback(.selection, trigger: people)
                            ForEach(Array(list.enumerated()), id: \.offset) { Text(Portion.scale($0.element.text, factor)) }
                        }
                        if HomePick.shoppingList(status.states) != nil { Button { orders = true } label: { Label("Zet in Picnic", systemImage: "cart.badge.plus") }.buttonStyle(PillButton()) }
                    }
                    if let steps = r.recipeInstructions, !steps.isEmpty {
                        CardSection("Zo maak je het") { ForEach(Array(steps.enumerated()), id: \.offset) { i, s in HStack(alignment: .top, spacing: 13) { Text("\(i + 1)").font(.headline).foregroundStyle(.white).frame(width: 32, height: 32).background(Theme.accent, in: Circle()); Text(s.text) } } }
                    }
                    if let site = r.orgURL.flatMap(URL.init(string:)) { Button("Bekijk op de website", systemImage: "safari") { openURL(site) } }
                }
                .padding(18)
                .sheet(isPresented: $orders) { NavigationStack { OrderView(items: list(r)) }.lockable() }
                .sheet(isPresented: $edits) { NavigationStack { RecipeEditView(recipe: r) { slug in newSlug = slug; Task { await load() } } }.lockable() }
                .fullScreenCover(isPresented: $cooks) { CookView(recipe: scaled(r)) }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { Button("Bewerk", systemImage: "pencil") { edits = true } }
                    ToolbarItem(placement: .primaryAction) { Menu { Button("Vertaal naar Nederlands", systemImage: "character.bubble") { Task { await translate(r) } }; Button("Verwijder", systemImage: "trash", role: .destructive) { asks = true } } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Meer") }
                }
                .photosPicker(isPresented: $picks, selection: $photo, matching: .images)
                .onChange(of: photo) { _, new in Task { if let data = try? await new?.loadTransferable(type: Data.self), let image = UIImage(data: data) { await put(image, r) }; photo = nil } }
                .fullScreenCover(isPresented: $camera) { CameraPicker { new in camera = false; if let new { Task { await put(new, r) } } }.ignoresSafeArea() }
                .confirmationDialog("\(r.name) verwijderen?", isPresented: $asks, titleVisibility: .visible) { Button("Verwijder", role: .destructive) { Task { do { try await services.mealie(store)?.remove(r.slug); dismiss() } catch { store.show(r.name, error) } } } } message: { Text("Het recept gaat uit Mealie. Dit kan niet terug.") }
            } else if let error { ContentUnavailableView("Laden lukt niet", systemImage: "exclamationmark.triangle", description: Text(error)) } else { ProgressView().padding(.top, 100) }
        }
        .pageTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }
    private func load() async { do { recipe = try await services.mealie(store)?.recipe(newSlug ?? slug) } catch is CancellationError {} catch { self.error = error.localizedDescription } }
    private func put(_ image: UIImage, _ r: Mealie.Full) async {
        guard let client = services.mealie(store), let data = image.fitted(1600).jpegData(compressionQuality: 0.85) else { return }
        busy = "Foto bewaren…"; defer { busy = nil }
        do { try await client.setPicture(r.slug, data); version = Int(Date().timeIntervalSince1970) } catch { store.show("Foto", error) }
    }
    private func translate(_ r: Mealie.Full) async {
        if status.states.isEmpty { await status.loadHome(services) }
        guard let client = services.mealie(store), let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { store.alert = AppAlert(title: "Vertalen", message: "Er is geen AI-dienst gevonden in Home Assistant."); return }
        busy = "Vertalen…"; defer { busy = nil }
        do {
            let old = RecipeDraft(r)
            guard var new = RecipeDraft.parse(try await home.generate(RecipePage.translate(old), entity: brain.id)) else { store.alert = AppAlert(title: "Vertalen", message: "Dat lukte niet. Probeer het nog eens."); return }
            new.link = old.link; if new.servings.isEmpty { new.servings = old.servings }
            newSlug = try await client.save(r.slug, new, before: old); await load()
        } catch { store.show("Vertalen", error) }
    }
    private func list(_ r: Mealie.Full) -> [String] { var seen: Set<String> = []; return (r.recipeIngredient ?? []).map(\.product).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted } }
}
/// Zet de ingrediënten één voor één in de winkelwagen. Wat je al in huis hebt vink je uit.
struct OrderView: View {
    let items: [String]
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var off: Set<String> = []
    @State private var state: [String: Bool] = [:]
    @State private var isBusy = false
    @State private var isDone = false
    var body: some View {
        List {
            Section {
                ForEach(items, id: \.self) { i in
                    Button { if !off.insert(i).inserted { off.remove(i) } } label: {
                        HStack { Image(systemName: off.contains(i) ? "circle" : "checkmark.circle.fill").font(.title2).foregroundStyle(off.contains(i) ? Theme.muted : Theme.tint); Text(i.capitalizedFirst).foregroundStyle(Color.primary); Spacer(); if let ok = state[i] { Text(ok ? "In je wagen" : "Niet gevonden").font(.subheadline).foregroundStyle(ok ? Theme.good : Theme.warm) } }
                    }
                }
            } footer: { Text("Haal het vinkje weg bij wat je al in huis hebt. Picnic kiest het eerste product dat past, dus kijk je wagen daarna even na.") }
            Section { Button { order() } label: { HStack { Text(isDone ? "Klaar" : "Zet \(items.count - off.count) in je winkelwagen").fontWeight(.semibold); Spacer(); if isBusy { ProgressView() } } }.disabled(isBusy || (off.count == items.count && !isDone)) }
        }
        .disabled(isBusy)
        .pageTitle("Naar Picnic").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
        .onAppear { off = Set(items.filter(Mealie.isBasic)) }
        .sensoryFeedback(.success, trigger: isDone) { $1 }
    }
    private func order() {
        if isDone { dismiss(); return }
        guard let client = services.homeAssistant, let list = HomePick.shoppingList(status.states) else { return }
        isBusy = true
        Task {
            for i in items where !off.contains(i) && state[i] != true { do { try await client.service("todo", "add_item", data: ["entity_id": .string(list.id), "item": .string(i)]); state[i] = true } catch { state[i] = false } }
            isBusy = false; isDone = !state.values.contains(false)
            await status.loadHome(services)
        }
    }
}
