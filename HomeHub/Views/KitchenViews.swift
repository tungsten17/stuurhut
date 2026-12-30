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

struct KitchenView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @State private var shows = "menu"
    @State private var meals: [Mealie.Meal] = []
    @State private var recipes: [Mealie.Recipe] = []
    @State private var search = ""
    @State private var link = ""
    @State private var isAdding = false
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
                    Section { Picker("Toon", selection: $shows) { Text("Weekmenu").tag("menu"); Text("Recepten").tag("alles") }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
                    if shows == "menu" { menu } else { book }
                }
                .overlay { if let error, meals.isEmpty, recipes.isEmpty { ContentUnavailableView("Mealie werkt niet", systemImage: "exclamationmark.triangle", description: Text(error)) } }
                .refreshable { await load() }
            }
        }
        .pageTitle("Eten")
        .toolbar { if services.secrets[.mealie] != nil { ToolbarItem(placement: .primaryAction) { Button("Recept toevoegen", systemImage: "plus") { link = UIPasteboard.general.hasURLs ? UIPasteboard.general.url?.absoluteString ?? "" : ""; isAdding = true } } } }
        .alert("Recept van een website", isPresented: $isAdding) { TextField("https://…", text: $link).textInputAutocapitalization(.never).keyboardType(.URL); Button("Haal op") { add() }; Button("Annuleer", role: .cancel) {} } message: { Text("Plak het adres van de pagina. Mealie haalt het recept op.") }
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
                Button(mine.isEmpty ? "Kies wat je eet" : "Nog iets", systemImage: "plus") { planning = Day(date: day) }
            }
        }
    }
    @ViewBuilder private var book: some View {
        let shown = recipes.filter { search.isEmpty || Match.hit(search, [$0.name, $0.description ?? ""]) }
        Section { TextField("Zoek een recept", text: $search) }
        if search.isEmpty { Section { ExtraRow(extra: .fridge); NavigationLink { ShareHelpView() } label: { RowLabel("Delen vanuit Safari", systemImage: "square.and.arrow.up") } } }
        Section { ForEach(shown) { r in NavigationLink { RecipeView(slug: r.slug, title: r.name) } label: { row(r) } }; if isBusy { HStack { Text("Recept ophalen…"); Spacer(); ProgressView() } } } footer: { if hasLoaded && recipes.isEmpty { Text("Nog geen recepten. Tik op het plusje en plak het adres van een recept, bijvoorbeeld van Allerhande of Leuke Recepten.") } }
    }
    private func row(_ r: Mealie.Recipe) -> some View {
        HStack(spacing: 13) {
            RecipePicture(id: r.id, has: r.image != nil).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func add() {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("http") else { return }
        shows = "alles"; router.recipe = IncomingRecipe(link: text)
    }
}
struct RecipePicture: View {
    let id: String
    var has = true
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    var body: some View { AsyncImage(url: has ? services.mealie(store)?.picture(id) : nil) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { ZStack { Theme.accent.opacity(0.16); Image(systemName: "fork.knife").foregroundStyle(Theme.muted) } } } }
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
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            if let r = recipe {
                VStack(alignment: .leading, spacing: 22) {
                    RecipePicture(id: r.id).frame(height: 220).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.name).font(.title2.weight(.bold))
                        Text([r.totalTime, r.recipeServings.flatMap { $0 > 0 ? "\(Int($0)) personen" : nil }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(Theme.muted)
                        if let text = r.description, !text.isEmpty { Text(text) }
                    }
                    if !(r.recipeInstructions ?? []).isEmpty { Button { cooks = true } label: { Label("Begin met koken", systemImage: "frying.pan") }.buttonStyle(PillButton()) }
                    let list = (r.recipeIngredient ?? []).filter { !$0.text.isEmpty }
                    if !list.isEmpty {
                        CardSection("Ingrediënten") { ForEach(Array(list.enumerated()), id: \.offset) { Text($0.element.text) } }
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
                .fullScreenCover(isPresented: $cooks) { CookView(recipe: RecipeDraft(r)) }
                .toolbar { ToolbarItem(placement: .primaryAction) { Menu { Button("Pas aan", systemImage: "pencil") { edits = true }; Button("Verwijder", systemImage: "trash", role: .destructive) { asks = true } } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Meer") } }
                .confirmationDialog("\(r.name) verwijderen?", isPresented: $asks, titleVisibility: .visible) { Button("Verwijder", role: .destructive) { Task { do { try await services.mealie(store)?.remove(r.slug); dismiss() } catch { store.show(r.name, error) } } } } message: { Text("Het recept gaat uit Mealie. Dit kan niet terug.") }
            } else if let error { ContentUnavailableView("Laden lukt niet", systemImage: "exclamationmark.triangle", description: Text(error)) } else { ProgressView().padding(.top, 100) }
        }
        .pageTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }
    private func load() async { do { recipe = try await services.mealie(store)?.recipe(newSlug ?? slug) } catch is CancellationError {} catch { self.error = error.localizedDescription } }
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
