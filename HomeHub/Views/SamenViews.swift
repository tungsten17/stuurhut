import SwiftUI

private let nl = Locale(identifier: "nl_NL")

/// Laadt de stand van Samen, of legt uit waarom er niets te zien is.
struct SamenScreen<Content: View>: View {
    let title: String
    @ViewBuilder let content: (Samen.State) -> Content
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    private var shared: Together { .shared }
    var body: some View {
        List { if let state = shared.state { content(state) } }
            .overlay {
                if shared.state == nil {
                    if let error = shared.error { ContentUnavailableView("Laden lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) }
                    else if store.hasLoadedExtra, services.samen(store) == nil { ContentUnavailableView("Nog niet gevonden", systemImage: "server.rack", description: Text("De app Samen op je server geeft geen antwoord. Kijk bij Docker of samen aan staat.")) }
                    else { ProgressView() }
                }
            }
            .pageTitle(title)
            .refreshable { await store.loadExtra(); await shared.load(services, store) }
            .task(id: store.address) { if store.extra?.samen == nil { await store.loadExtra() }; await poll(every: 20) { await shared.load(services, store) } }
    }
}

// MARK: Klusjes

struct ChoreRow: View {
    let chore: Samen.Chore
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var isBusy = false
    @State private var done = 0
    var body: some View {
        HStack(spacing: 13) {
            Text(chore.icoon).font(.system(size: 24)).frame(width: 44, height: 44).background(Theme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 15, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(chore.naam).font(.body.weight(.semibold)).lineLimit(2)
                Text(detail).font(.system(size: 14)).foregroundStyle(chore.nu && chore.telaat > 0 ? Theme.warm : Theme.muted)
            }
            Spacer(minLength: 4)
            if chore.nu {
                Button { run("klaar") } label: { if isBusy { ProgressView() } else { Text("Gedaan").fontWeight(.semibold) } }.buttonStyle(.borderedProminent).tint(Theme.accent).buttonBorderShape(.capsule).disabled(isBusy)
            }
        }
        .contextMenu {
            Button("Ik heb het gedaan", systemImage: "checkmark") { run("klaar") }
            Button("De ander deed het", systemImage: "person.2") { run("klaar", ["wie": .string("a")]) }
            if chore.nu { Button("Morgen", systemImage: "arrow.turn.up.right") { run("morgen") } }
        }
        .sensoryFeedback(.success, trigger: done)
    }
    private var detail: String {
        if chore.nu { return chore.telaat == 0 ? "Vandaag" : chore.telaat == 1 ? "Sinds gisteren" : "Al \(chore.telaat) dagen te laat" }
        return Samen.day(chore.op).map { d in (2...6).contains(Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day ?? 0) ? d.formatted(Date.FormatStyle(locale: nl).weekday(.wide)).capitalizedFirst : Format.day(d) } ?? chore.rhythm
    }
    private func run(_ action: String, _ extra: [String: JSONValue] = [:]) {
        isBusy = true
        Task { defer { isBusy = false }; if await Together.shared.act(action, extra.merging(["klus": .string(chore.id)]) { a, _ in a }, services, store), action == "klaar" { done += 1 } }
    }
}
struct ChoresView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var editing: ChoreDraft?
    var body: some View {
        SamenScreen(title: "Klusjes") { s in
            let open = s.open, later = s.klusjes.filter { !$0.nu }.sorted { $0.op < $1.op }
            Section(open.isEmpty ? "Vandaag" : "Te doen") {
                if open.isEmpty { Label("Niets te doen. Het huis is tevreden.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                ForEach(open) { ChoreRow(chore: $0) }
            }
            if !later.isEmpty { Section("Straks") { ForEach(later) { ChoreRow(chore: $0) } } }
            ScoreSection(state: s)
            Section { ForEach(s.klusjes) { k in Button { editing = ChoreDraft(k) } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text(k.naam); Text(k.rhythm).font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer(); Image(systemName: "pencil").foregroundStyle(Theme.muted) } }.foregroundStyle(Color.primary) }; Button("Nieuw klusje", systemImage: "plus") { editing = ChoreDraft() } } header: { Text("Wanneer") } footer: { Text("Je krijgt op de dag zelf een melding met de knoppen Gedaan en Morgen.") }
            if !s.gedaan.isEmpty { Section("Laatst gedaan") { ForEach(s.gedaan.prefix(8)) { g in HStack { VStack(alignment: .leading, spacing: 2) { Text(g.naam); Text("\(s.who(g.wie)), \(Format.day(g.date).lowercased()) \(g.date.clock)").font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer() }.swipeActions { Button("Toch niet", role: .destructive) { Task { await Together.shared.act("ongedaan", ["id": .string(g.id)], services, store) } } } } } }
        }
        .sheet(item: $editing) { d in NavigationStack { ChoreEditor(draft: d) }.lockable() }
    }
}
struct ChoreDraft: Identifiable, Equatable {
    var id = UUID().uuidString, key: String?, name = "", icon = "🧹", kind = "elke", days: Set<Int> = [6], every = 7, hour = 10, points = 1
    init() {}
    init(_ k: Samen.Chore) { id = k.id; key = k.id; name = k.naam; icon = k.icoon; kind = k.soort; days = Set(k.dagen ?? [6]); every = k.elke ?? 7; hour = k.uur ?? 10; points = k.punten ?? 1 }
}
private struct ChoreEditor: View {
    @State var draft: ChoreDraft
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var asks = false
    private let names = ["Ma", "Di", "Wo", "Do", "Vr", "Za", "Zo"]
    var body: some View {
        Form {
            Section { TextField("Naam", text: $draft.name); HStack { Text("Plaatje"); Spacer(); TextField("🧹", text: $draft.icon).multilineTextAlignment(.trailing).frame(width: 80) } }
            Section("Wanneer") {
                Picker("Soort", selection: $draft.kind) { Text("Vaste dagen").tag("dagen"); Text("Elk weekend").tag("weekend"); Text("Op een vrije dag").tag("vrij"); Text("Om de zoveel dagen").tag("elke") }
                if draft.kind == "dagen" { HStack(spacing: 6) { ForEach(1...7, id: \.self) { d in Button(names[d - 1]) { if draft.days.remove(d) == nil { draft.days.insert(d) } }.font(.system(size: 14, weight: .semibold)).foregroundStyle(draft.days.contains(d) ? Color.white : Color.primary).frame(maxWidth: .infinity, minHeight: 40).background(draft.days.contains(d) ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.08)), in: Circle()) } }.buttonStyle(.plain) }
                if ["elke", "vrij"].contains(draft.kind) { Stepper("Elke \(draft.every) dagen", value: $draft.every, in: 1...120) }
                Stepper("Melding om \(draft.hour):00", value: $draft.hour, in: 7...22)
                Stepper("\(draft.points) punten", value: $draft.points, in: 1...10)
            }
            if draft.key != nil { Section { Button("Verwijder dit klusje", role: .destructive) { asks = true } } }
        }
        .pageTitle(draft.key == nil ? "Nieuw klusje" : "Klusje").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { save() }.disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || (draft.kind == "dagen" && draft.days.isEmpty)) }
        }
        .confirmationDialog("\(draft.name) verwijderen?", isPresented: $asks, titleVisibility: .visible) { Button("Verwijder", role: .destructive) { Task { if await Together.shared.act("klusweg", ["id": .string(draft.key ?? "")], services, store) { dismiss() } } } }
    }
    private func save() {
        var data: [String: JSONValue] = ["naam": .string(draft.name), "icoon": .string(draft.icon), "soort": .string(draft.kind), "dagen": .array(draft.days.sorted().map { .number(Double($0)) }), "elke": .number(Double(draft.every)), "uur": .number(Double(draft.hour)), "punten": .number(Double(draft.points))]
        if let key = draft.key { data["id"] = .string(key) }
        Task { if await Together.shared.act("klus", data, services, store) { dismiss() } }
    }
}

// MARK: Wedstrijd en Japan

struct ScoreSection: View {
    let state: Samen.State
    var body: some View {
        let now = state.wedstrijd.deze, a = now.m.punten, b = now.a.punten, all = max(a + b, 1)
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) { score(state.who("m"), a); Spacer(); Text("deze week").font(.system(size: 14)).foregroundStyle(Theme.muted); Spacer(); score(state.who("a"), b) }
                GeometryReader { g in HStack(spacing: 3) { Capsule().fill(Theme.accent).frame(width: max(g.size.width * Double(a) / Double(all) - 2, 6)); Capsule().fill(Theme.warm) } }.frame(height: 10).accessibilityHidden(true)
                Text(state.wedstrijd.kiezer.map { "\(state.who($0)) won vorige week en kiest de film." } ?? "Vorige week was het gelijk. Het rad beslist over de film.").font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 6)
        } header: { Text("\(state.who("m")) tegen \(state.who("a"))") } footer: { Text("Klusjes geven punten, en elke 2.000 stappen is er ook één.") }
    }
    private func score(_ name: String, _ n: Int) -> some View { VStack(spacing: 0) { Text("\(n)").font(.system(size: 34, weight: .bold)).monospacedDigit(); Text(name).font(.system(size: 14)) } }
}
struct JourneyView: View {
    @AppStorage(Steps.key) private var shares = false
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    var body: some View {
        SamenScreen(title: "Wandelen naar Japan") { s in
            let r = s.reis
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(Int(r.km.rounded()).formatted(.number.locale(nl))) km").font(.system(size: 40, weight: .bold)).monospacedDigit()
                    Text("van \(Int(r.totaal).formatted(.number.locale(nl))) km, \(r.laatst == "Thuis" ? "net de deur uit" : "laatst gezien in \(r.laatst)")").foregroundStyle(Theme.muted)
                    ThinBar(fraction: r.totaal > 0 ? r.km / r.totaal : 0, color: Theme.accent)
                    if let next = r.volgende { Text("Nog \(next.km.formatted(.number.locale(nl))) km tot \(next.naam).").font(.body.weight(.semibold)) }
                }
                .padding(.vertical, 6)
            } footer: { Text("Jullie stappen tellen samen. Zwemmen naar de overkant rekenen we gewoon als lopen.") }
            Section { Toggle("Tel mijn stappen mee", isOn: $shares) } footer: { Text(Steps.isRefused ? "De app mag je stappen niet zien. Zet Beweging en fitness aan bij HomeHub in de Instellingen van je iPhone." : "De stappenteller van je iPhone, van de laatste zeven dagen. De aantallen gaan alleen naar je eigen server.") }
            ScoreSection(state: s)
            Section("De route") {
                ForEach(r.route) { stop in
                    HStack(spacing: 13) { Image(systemName: r.km >= stop.km ? "checkmark.circle.fill" : "circle").foregroundStyle(r.km >= stop.km ? Theme.good : Theme.muted); Text(stop.naam).fontWeight(r.volgende?.naam == stop.naam ? .semibold : .regular); Spacer(); Text("\(Int(stop.km).formatted(.number.locale(nl))) km").foregroundStyle(Theme.muted).monospacedDigit() }
                }
            }
        }
        .onChange(of: shares) { _, on in if on { Task { _ = await Steps.week(); Together.shared.pushSoon(); await Together.shared.load(services, store) } } }
    }
}

// MARK: Aftellen

struct CountdownView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var adds = false
    @State private var title = ""
    @State private var icon = "🎉"
    @State private var date = Date().addingTimeInterval(30 * 86400)
    var body: some View {
        SamenScreen(title: "Aftellen") { s in
            Section {
                if s.aftellen.isEmpty { Text("Nog niets om naar uit te kijken. Daar valt iets aan te doen.").foregroundStyle(Theme.muted) }
                ForEach(s.aftellen) { c in
                    HStack(spacing: 14) { Text(c.icoon).font(.system(size: 28)); VStack(alignment: .leading, spacing: 2) { Text(c.titel).font(.body.weight(.semibold)); Text(Samen.day(c.op)?.formatted(Date.FormatStyle(locale: nl).weekday(.wide).day().month(.wide)) ?? "").font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer(); VStack(spacing: 0) { Text("\(c.nog)").font(.system(size: 28, weight: .bold)).monospacedDigit(); Text(c.nog == 1 ? "dag" : "dagen").font(.system(size: 13)).foregroundStyle(Theme.muted) } }
                        .swipeActions { Button("Verwijder", role: .destructive) { Task { await Together.shared.act("aftelweg", ["id": .string(c.id)], services, store) } } }
                }
            } footer: { Text("Dit staat ook op Start, op de tablet en in de webapp.") }
        }
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Voeg toe", systemImage: "plus") { adds = true } } }
        .sheet(isPresented: $adds) {
            NavigationStack {
                Form { TextField("Waar kijk je naar uit?", text: $title); HStack { Text("Plaatje"); Spacer(); TextField("🎉", text: $icon).multilineTextAlignment(.trailing).frame(width: 80) }; DatePicker("Datum", selection: $date, in: Date()..., displayedComponents: .date).environment(\.locale, nl) }
                    .pageTitle("Aftellen naar").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { adds = false } }; ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { Task { if await Together.shared.act("aftellen", ["titel": .string(title), "icoon": .string(icon), "op": .string(Samen.text(date))], services, store) { adds = false; title = "" } } }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty) } }
            }
            .lockable()
        }
    }
}

// MARK: Voorraadkast

struct StockView: View {
    @AppStorage(GroupHeader.key) private var closed = ""
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @State private var search = ""
    @State private var draft: StockDraft?
    var body: some View {
        SamenScreen(title: "Voorraadkast") { s in
            let shown = s.voorraad.filter { search.isEmpty || Match.hit(search, [$0.naam, $0.plek ?? "", $0.merk ?? ""]) }, soon = shown.filter { ($0.days() ?? 99) <= 3 }
            Section {
                NavigationLink { BarcodesView() } label: { Label("Scan streepjescodes", systemImage: "barcode.viewfinder").fontWeight(.semibold) }
                NavigationLink { StockScanView() } label: { Label("Scan de kast met een foto of filmpje", systemImage: "camera.viewfinder") }
                Button("Vul zelf in", systemImage: "square.and.pencil") { draft = StockDraft() }
            } footer: { if s.voorraad.isEmpty { Text("Scan alles achter elkaar. Tik daarna op een product om er een datum bij te zetten, dan krijg je om vier uur een seintje als het op moet.") } }
            if let cart = s.picnicbesteld, search.isEmpty { Section { NavigationLink { PicnicStockView(cart: cart) } label: { HStack(spacing: 13) { TileIcon(icon: "cart"); VStack(alignment: .leading, spacing: 2) { Text("Picnic-bestelling").font(.body.weight(.semibold)); Text("\(cart.items.count) dingen. Bezorgd? Zet ze in de voorraad.").font(.system(size: 14)).foregroundStyle(Theme.muted) } } } } }
            if let list = s.onbekend, !list.isEmpty, search.isEmpty {
                Section("Nog een naam geven") {
                    ForEach(list) { u in
                        Button { draft = StockDraft(u) } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text(u.code).monospacedDigit(); Text(Place.clean(u.plek)).font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer(); if u.aantal > 1 { Text("\(u.aantal)×").monospacedDigit().foregroundStyle(Theme.muted) }; Image(systemName: "pencil").foregroundStyle(Theme.tint) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                            .swipeActions { Button("Weg", role: .destructive) { Task { await Together.shared.act("onbekendweg", ["id": .string(u.id)], services, store) } } }
                    }
                }
            }
            if !soon.isEmpty { Section("Moet op") { ForEach(soon) { row($0, showsPlace: true) }; NavigationLink { UseUpView() } label: { Label("Bedenk er een gerecht mee", systemImage: "wand.and.stars") } } }
            ForEach(Dictionary(grouping: shown) { Place.clean($0.plek) }.sorted { (Place.all.firstIndex(of: $0.key) ?? 99, $0.key) < (Place.all.firstIndex(of: $1.key) ?? 99, $1.key) }, id: \.key) { place, items in
                Section {
                    GroupHeader(id: "voorraad." + place, title: place, icon: Place.icon(place), color: Place.color(place), count: items.reduce(0) { $0 + $1.aantal })
                    if GroupHeader.isOpen("voorraad." + place, closed) || !search.isEmpty { ForEach(items) { row($0) } }
                }
            }
        }
        .searchable(text: $search, prompt: "Heb ik nog…")
        .sheet(item: $draft) { d in NavigationStack { StockEditor(draft: d) }.lockable() }
    }
    private func row(_ v: Samen.Stock, showsPlace: Bool = false) -> some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 2) { Text(v.naam).lineLimit(2); if let t = v.expiry() { Text(t).font(.system(size: 14)).foregroundStyle((v.days() ?? 9) <= 1 ? Theme.warm : Theme.muted) }; if showsPlace { HStack(spacing: 5) { Image(systemName: Place.icon(Place.clean(v.plek))); Text(Place.clean(v.plek)) }.font(.system(size: 14)).foregroundStyle(Theme.muted) } }
            Spacer(minLength: 4)
            if v.aantal > 1 { Text("\(v.aantal)×").monospacedDigit().foregroundStyle(Theme.muted) }
            Button { use(v, false) } label: { Text("Op").fontWeight(.semibold) }.buttonStyle(.bordered).buttonBorderShape(.capsule).accessibilityLabel("Eén \(v.naam) op")
        }
        .contentShape(Rectangle()).onTapGesture { draft = StockDraft(v) }
        .swipeActions { Button("Alles op", role: .destructive) { use(v, true) } }
        .contextMenu {
            if let list = HomePick.shoppingList(status.states) { Button("Zet in Picnic", systemImage: "cart.badge.plus") { Task { do { try await services.homeAssistant?.service("todo", "add_item", data: ["entity_id": .string(list.id), "item": .string(v.naam)]); store.alert = AppAlert(title: "In je wagen", message: v.naam) } catch { store.show("Picnic", error) } } } }
            Button("Pas aan", systemImage: "pencil") { draft = StockDraft(v) }
        }
    }
    private func use(_ v: Samen.Stock, _ all: Bool) { Task { await Together.shared.act("voorraadaf", ["id": .string(v.id), "alles": .bool(all)], services, store) } }
}
struct StockDraft: Identifiable, Equatable {
    var id = UUID().uuidString, key: String?, name = "", brand = "", code = "", place = Place.usual, count = 1, hasDate = true, date = Date().addingTimeInterval(7 * 86400)
    var unknown: String?
    init() {}
    init(_ u: Samen.Unknown) { code = u.code; place = Place.clean(u.plek); count = u.aantal; unknown = u.id; hasDate = false }
    init(_ v: Samen.Stock) { id = v.id; key = v.id; name = v.naam; brand = v.merk ?? ""; code = v.code ?? ""; place = Place.clean(v.plek); count = v.aantal; hasDate = v.houdbaar != nil; if let d = v.houdbaar.flatMap({ Samen.day($0) }) { date = d } }
}
struct StockEditor: View {
    @State var draft: StockDraft
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Section { TextField("Wat is het?", text: $draft.name); Stepper("Aantal: \(draft.count)", value: $draft.count, in: 1...99) } footer: { if !draft.code.isEmpty && draft.name.isEmpty { Text("Deze code is onbekend. Vul de naam één keer in, dan onthoudt de app hem.") } }
            Section { Picker("Plek", selection: $draft.place) { ForEach(Place.all, id: \.self) { Text($0) } }; Toggle("Heeft een datum", isOn: $draft.hasDate); if draft.hasDate { DatePicker("Houdbaar tot", selection: $draft.date, displayedComponents: .date).environment(\.locale, nl) } }
        }
        .pageTitle(draft.key == nil ? "In de kast" : "Aanpassen").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { save() }.disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty) }
        }
    }
    private func save() {
        var data: [String: JSONValue] = ["naam": .string(draft.name), "merk": .string(draft.brand), "code": .string(draft.code), "plek": .string(draft.place), "aantal": .number(Double(draft.count))]
        if draft.hasDate { data["houdbaar"] = .string(Samen.text(draft.date)) }
        if let id = draft.unknown { data["onbekend"] = .string(id) }
        if let key = draft.key { data["id"] = .string(key) }
        Task { if await Together.shared.act("voorraadbij", data, services, store) { dismiss() } }
    }
}
// MARK: Dagverslag en week

struct ReportView: View {
    var body: some View {
        SamenScreen(title: "Dagverslag") { s in
            Section { Text(s.verslagtekst ?? "Vandaag nog niets gedaan. De butler zit in de keuken.").font(.system(size: 18)).padding(.vertical, 6) } header: { Text("Vandaag") } footer: { Text("Om tien uur 's avonds krijg je dit als melding. Uitzetten kan bij Wat het huis zelf doet.") }
            if !s.verslag.isEmpty { Section("Wat ik deed") { ForEach(s.verslag) { d in HStack(alignment: .firstTextBaseline, spacing: 13) { Text(d.date.clock).monospacedDigit().foregroundStyle(Theme.muted); Text(d.tekst.capitalizedFirst) } } } }
        }
    }
}
struct WeekView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @State private var work: [WorkDay] = []
    @State private var meals: [Mealie.Meal] = []
    @State private var events: [AgendaItem] = []
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.startOfDay(for: Date())) } }
    var body: some View {
        SamenScreen(title: "Je week") { s in
            ForEach(days, id: \.self) { day in
                let rows = lines(day, s)
                Section(Calendar.current.isDateInToday(day) || Calendar.current.isDateInTomorrow(day) ? Format.day(day) : day.formatted(Date.FormatStyle(locale: nl).weekday(.wide).day().month(.wide)).capitalizedFirst) {
                    if rows.isEmpty { Text("Niets. Koester het.").foregroundStyle(Theme.muted) }
                    ForEach(rows, id: \.1) { icon, text in Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(Theme.tint) } }
                }
            }
        }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") {
            if status.states.isEmpty { await status.loadHome(services) }
            guard let last = days.last, let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return }
            if let home = services.homeAssistant {
                if let r = HomePick.roster(status.states), let list = try? await home.work(r.id, from: days[0], to: end) { work = list }
                if let list = try? await home.agenda(now: days[0], days: 7) { events = list }
            }
            if let list = try? await services.mealie(store)?.menu(from: days[0], days: 7) { meals = list }
        }
    }
    private func lines(_ day: Date, _ s: Samen.State) -> [(String, String)] {
        let c = Calendar.current, key = Samen.text(day)
        var all: [(String, String)] = work.filter { c.isDate($0.start, inSameDayAs: day) }.map { ($0.isHome ? "house" : "building.2", "\($0.start.clock) tot \($0.end.clock), \($0.shift.rawValue) \($0.isHome ? "thuis" : "op kantoor")") }
        let shifts = Set(work.map(\.start))
        all += events.filter { e in e.start.map { c.isDate($0, inSameDayAs: day) && !shifts.contains($0) } ?? false }.map { ("calendar", "\($0.start?.clock ?? "") \($0.title)") }
        all += status.parcels.filter { !$0.isDelivered && ($0.from.map { c.isDate($0, inSameDayAs: day) } ?? false) }.map { ("shippingbox", "Pakket van \($0.title)") }
        all += s.klusjes.filter { $0.op == key || ($0.nu && c.isDateInToday(day)) }.map { ("sparkles", $0.naam) }
        all += s.aftellen.filter { $0.op == key }.map { ("gift", $0.titel) }
        all += meals.filter { $0.date.hasPrefix(key) }.map { ("fork.knife", $0.name) }
        var seen = Set<String>(); return all.filter { seen.insert($0.1).inserted }
    }
}

// MARK: Webapp

/// Films kiezen, uitjes en spelletjes. Hetzelfde scherm dat je partner op haar iPhone ziet.
struct SamenWebView: View {
    var place: String?
    var game: String?
    var title = "Samen"
    @Environment(Router.self) private var router
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var target: WebTarget?
    @State private var error: String?
    var body: some View {
        Group {
            if let target { if place == "spelen" { GameScreen(target: target) } else { WebScreen(target: target) } }
            else if let error { ContentUnavailableView("Openen lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .navigationTitle(title)
        .keepsAwake(place == "spelen")
        // Een spel krijgt het hele scherm.
        .onAppear { if place == "spelen" { router.hidesBar = true } }.onDisappear { if place == "spelen" { router.hidesBar = false } }
        .task(id: store.address) {
            guard target == nil else { return }
            if store.extra?.samen == nil { await store.loadExtra() }
            guard let client = services.samen(store) else { error = "De app Samen op je server geeft geen antwoord."; return }
            do { target = WebTarget(title: title, url: try await client.page(place, game: game)) } catch { self.error = error.localizedDescription }
        }
    }
}
/// Een spel vult het hele scherm, zonder balk van de app. De weg terug staat in het spel zelf.
private struct GameScreen: View {
    let target: WebTarget
    @Environment(\.dismiss) private var dismiss
    @State private var controller = WebController()
    /// Heeft de pagina zelf geen terugknop, zoals bij een storing, dan zet de app er een neer.
    @State private var needsBack = false
    var body: some View {
        ZStack(alignment: .topLeading) {
            WebContainer(controller: controller).ignoresSafeArea(.container)
                .overlay { WebStatus(controller: controller) { controller.open(target.url) } }
            if needsBack || controller.error != nil {
                Button("Terug naar HomeHub", systemImage: "chevron.left") { dismiss() }.labelStyle(.iconOnly).font(.system(size: 18, weight: .semibold)).frame(width: 46, height: 46).background(.regularMaterial, in: Circle()).padding(.leading, 12).padding(.top, 4)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard controller.webView.url == nil else { return }
            controller.fillsScreen { dismiss() }
            controller.open(target.url)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                let has = await controller.run("!!document.querySelector('.terug')") as? Bool ?? false
                if needsBack == has { needsBack = !has }
            }
        }
    }
}
extension View {
    /// Het scherm gaat niet uit zolang dit in beeld is, bijvoorbeeld tijdens een spel.
    func keepsAwake(_ on: Bool = true) -> some View {
        onAppear { if on { UIApplication.shared.isIdleTimerDisabled = true } }.onDisappear { if on { UIApplication.shared.isIdleTimerDisabled = false } }
    }
}

/// Samen als eigen onderdeel in het zijmenu.
struct SamenTab: View {
    var body: some View {
        NavigationStack { SamenView().toolbar { ToolbarItem(placement: .topBarLeading) { PlainMenuButton() } }.rootPage(.samen) }
    }
}
/// De menuknop voor pagina's zonder gekleurde kop.
struct PlainMenuButton: View {
    @Environment(Router.self) private var router
    @Environment(\.hasSidebar) private var hasSidebar
    var body: some View { if !hasSidebar { Button("Menu", systemImage: "line.3.horizontal.decrease") { router.isMenuOpen = true } } }
}

// MARK: Spellen

/// Alle spellen die je met z'n tweeën of met visite kunt doen.
enum Game: String, CaseIterable, Identifiable {
    case golf, keer, pesten, wieben, bke, prijzen, muziek, film, kent, zee, woord, yahtzee, schets, dertig, galg, moord, rad
    var id: Self { self }
    var title: String {
        switch self {
        case .golf: "Golflengte"; case .keer: "Kruis en kleur"; case .pesten: "Pesten"; case .wieben: "Wie ben ik?"; case .bke: "Boter, kaas en eieren"; case .prijzen: "Prijzenkast"
        case .muziek: "Muziekquiz"; case .film: "Filmquiz"; case .kent: "Wie kent wie"; case .zee: "Zeeslag"; case .woord: "Woordduel"; case .yahtzee: "Yahtzee"
        case .schets: "Teken en raad"; case .dertig: "30 seconden"; case .galg: "Galgje"; case .moord: "Moordspel"; case .rad: "Rad van fortuin"
        }
    }
    var emoji: String {
        switch self { case .golf: "📡"; case .keer: "🖍️"; case .pesten: "🃏"; case .wieben: "🤔"; case .bke: "⭕"; case .prijzen: "🏆"; case .muziek: "🎵"; case .film: "🎬"; case .kent: "💞"; case .zee: "🚢"; case .woord: "🔤"; case .yahtzee: "🎲"; case .schets: "✏️"; case .dertig: "⏱️"; case .galg: "🐈"; case .moord: "🔎"; case .rad: "🎡" }
    }
    var detail: String {
        switch self {
        case .golf: "Zit je op één lijn?"; case .keer: "Gooi, kies en kruis aan"; case .pesten: "Zeven kleeft, acht wacht"; case .wieben: "De ander weet het wel"; case .bke: "Ook gemeen"; case .prijzen: "Punten, medailles en bonnen"
        case .muziek: "Spotify op de JBL Bar"; case .film: "Over jullie eigen films"; case .kent: "Raad wat de ander kiest"; case .zee: "Zink de vloot"; case .woord: "Vijf letters, zes keer"; case .yahtzee: "Drie keer gooien"
        case .schets: "Kunst, of zoiets"; case .dertig: "Ook met visite"; case .galg: "Met een kat"; case .moord: "Met z'n allen"; case .rad: "Laat het lot kiezen"
        }
    }
    /// Andere woorden waarmee je het spel kunt zoeken.
    var words: String {
        switch self {
        case .golf: "wavelength radio wijzer hint"; case .keer: "keer op keer dobbelstenen kleuren"; case .pesten: "kaarten kaartspel joker"; case .wieben: "personage raden voorhoofd"; case .bke: "drie op een rij tic tac toe"; case .prijzen: "medailles beker punten uitdagingen waardebonnen stand"
        case .muziek: "liedjes raden hitster spotify quiz"; case .film: "films raden quiz"; case .kent: "vragen over elkaar koppel"; case .zee: "schepen boten"; case .woord: "lingo wordle letters"; case .yahtzee: "dobbelen dobbelstenen"
        case .schets: "pictionary tekenen"; case .dertig: "30 seconds thirty woorden omschrijven"; case .galg: "hangman letters kat"; case .moord: "murder mystery detective dader"; case .rad: "draaien kiezen loten fortuin"
        }
    }
}
struct GamesView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var path: [Samen.Play] = []
    private var games: [Samen.Play] { let own = Together.shared.state?.spellen ?? []; return own.isEmpty ? Game.allCases.map { Samen.Play(id: $0.rawValue, naam: $0.title, emoji: $0.emoji, detail: $0.detail) } : own }
    private var turns: [String] { Together.shared.state?.aanzet ?? [] }
    private func prizeTile(_ g: Samen.Play) -> some View {
        let s = Together.shared.state, points = s?.prijzen?.punten
        return HStack(spacing: 15) {
            Text(g.emoji ?? "🏆").font(.system(size: 42)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(g.naam).font(.title3.weight(.bold))
                Text(points.map { "\(s?.who("m") ?? "Jij") \(Int($0["m"] ?? 0)) - \(Int($0["a"] ?? 0)) \(s?.who("a") ?? "De ander")" } ?? g.detail ?? "").font(.system(size: 15, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.body.weight(.bold))
        }
        .foregroundStyle(Color(uiColor: Theme.hex("1C2340"))).padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: .infinity)
        .background(Color(uiColor: Theme.hex("FFC861")), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    var body: some View {
        NavigationStack(path: $path) {
            MainPage(tab: .games, title: "Games", subtitle: turns.isEmpty ? "Waar hebben jullie zin in?" : turns.count == 1 ? "Je bent aan zet bij 1 spel" : "Je bent aan zet bij \(turns.count) spellen") {
                HeaderButton("Ververs", "arrow.clockwise") { Task { await Together.shared.load(services, store) } }
            } content: {
                if let error = Together.shared.error, Together.shared.state == nil { ContentUnavailableView("Laden lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) }
                // De prijzenkast is geen spel, dus die staat breed bovenaan.
                if let prizes = games.first(where: { $0.id == Game.prijzen.rawValue }) { Button { path = [prizes] } label: { prizeTile(prizes) }.buttonStyle(PressStyle()).accessibilityElement(children: .combine) }
                let rest = games.filter { $0.id != Game.prijzen.rawValue }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(rest.filter { turns.contains($0.id) } + rest.filter { !turns.contains($0.id) }) { g in
                        let isOn = turns.contains(g.id)
                        Button { path = [g] } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .top) { Text(g.emoji ?? "🎲").font(.system(size: 36)).accessibilityHidden(true); Spacer(); if isOn { Circle().fill(Theme.warm).frame(width: 12, height: 12).accessibilityHidden(true) } }
                                Text(g.naam).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                Text(isOn ? "Jij bent aan zet" : g.detail ?? "").font(.system(size: 14, weight: isOn ? .semibold : .regular)).foregroundStyle(isOn ? Theme.warm : Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(15).card()
                        }
                        .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
                    }
                }
                CardSection("In je eentje") { ExtraRow(extra: .tycoon); ExtraRow(extra: .steam) }
            }
            .navigationDestination(for: Samen.Play.self) { SamenWebView(place: "spelen", game: $0.id, title: $0.naam) }
        }
        .task(id: store.address) { if store.extra?.samen == nil { await store.loadExtra() }; await poll(every: 20) { await Together.shared.load(services, store) } }
        .onChange(of: router.game, initial: true) { _, g in if let g { router.game = nil; path = games.first { $0.id == g }.map { [$0] } ?? [] } }
    }
}

// MARK: Ons lijstje

/// De gezamenlijke taken. Wat je hier afvinkt, ziet de ander meteen.
struct TaskRow: View {
    let task: Samen.Task
    let state: Samen.State
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var taps = 0
    var body: some View {
        Button { taps += 1; Task { await Together.shared.act("taakaf", ["id": .string(task.id), "af": .bool(!task.isDone)], services, store) } } label: {
            HStack(spacing: 13) {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(task.isDone ? Theme.good : Theme.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.tekst).strikethrough(task.isDone).foregroundStyle(task.isDone ? Theme.muted : Color.primary).multilineTextAlignment(.leading)
                    if !detail.isEmpty { Text(detail).font(.system(size: 14)).foregroundStyle(isLate ? Theme.warm : Theme.muted) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).sensoryFeedback(.success, trigger: taps)
        .accessibilityValue(task.isDone ? "Gedaan" : "Nog te doen")
    }
    private var isLate: Bool { !task.isDone && !(task.op ?? "").isEmpty && (task.op ?? "") <= state.vandaag }
    private var detail: String {
        var parts: [String] = []
        if let w = task.voor, !w.isEmpty { parts.append("Voor \(state.who(w))") }
        if let day = task.op.flatMap({ Samen.day($0) }) { parts.append(Format.day(day)) }
        return parts.joined(separator: ", ")
    }
}
struct OurListView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var edit: Draft?
    private struct Draft: Identifiable { var id = UUID().uuidString; var key: String?; var text = "", who = "", hasDate = false, date = Date() }
    var body: some View {
        SamenScreen(title: "Ons lijstje") { s in
            Section {
                if s.todo.isEmpty { Label("Alles is gedaan. Verdacht rustig.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                ForEach(s.todo) { t in TaskRow(task: t, state: s).swipeActions { remove(t); Button("Pas aan") { edit = draft(t) }.tint(Theme.accent) }.contextMenu { Button("Pas aan", systemImage: "pencil") { edit = draft(t) }; remove(t) } }
                Button("Zet iets op de lijst", systemImage: "plus") { edit = Draft() }
            } footer: { Text("Dit staat ook op Start en op de site van \(s.who("a")).") }
            let done = (s.taken ?? []).filter(\.isDone)
            if !done.isEmpty { Section("Net gedaan") { ForEach(done) { TaskRow(task: $0, state: s) } } }
        }
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Voeg toe", systemImage: "plus") { edit = Draft() } } }
        .sheet(item: $edit) { d in NavigationStack { TaskEditor(key: d.key, text: d.text, who: d.who, hasDate: d.hasDate, date: d.date) }.presentationDetents([.medium, .large]).lockable() }
    }
    private func draft(_ t: Samen.Task) -> Draft { let day = t.op.flatMap { Samen.day($0) }; return Draft(key: t.id, text: t.tekst, who: t.voor ?? "", hasDate: day != nil, date: day ?? Date()) }
    private func remove(_ t: Samen.Task) -> some View { Button("Verwijder", systemImage: "trash", role: .destructive) { Task { await Together.shared.act("taakweg", ["id": .string(t.id)], services, store) } } }
}
private struct TaskEditor: View {
    let key: String?
    @State var text: String
    @State var who: String
    @State var hasDate: Bool
    @State var date: Date
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var types: Bool
    var body: some View {
        Form {
            TextField("Wat moet er gebeuren?", text: $text, axis: .vertical).focused($types)
            Picker("Voor", selection: $who) { Text("Wie eerst is").tag(""); Text(Together.shared.state?.who("m") ?? "Jij").tag("m"); Text(Together.shared.state?.who("a") ?? "De ander").tag("a") }
            Toggle("Op een dag", isOn: $hasDate)
            if hasDate { DatePicker("Dag", selection: $date, displayedComponents: .date).environment(\.locale, nl) }
        }
        .pageTitle(key == nil ? "Op de lijst" : "Aanpassen").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { save() }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty) }
        }
        .onAppear { if key == nil { types = true } }
    }
    private func save() {
        var data: [String: JSONValue] = ["tekst": .string(text), "voor": .string(who), "op": .string(hasDate ? Samen.text(date) : "")]
        if let key { data["id"] = .string(key) }
        Task { if await Together.shared.act("taak", data, services, store) { dismiss() } }
    }
}

/// Alles voor jullie samen, met de uitleg voor de iPhone van je partner.
struct SamenView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var pin = ""
    @State private var saved = false
    var body: some View {
        SamenScreen(title: "Samen") { s in
            if !s.todo.isEmpty { Section("Ons lijstje") { ForEach(s.todo.prefix(4)) { TaskRow(task: $0, state: s) }; NavigationLink { OurListView() } label: { Text(s.todo.count > 4 ? "Alle \(s.todo.count)" : "Hele lijst") } } }
            Section {
                web("vandaag", "Vandaag en briefjes", "note.text")
                web("huis", "Huis en voordeur", "house")
                web("films", "Films kiezen", "hand.draw")
                web("eten", "Eten: recepten en Picnic", "fork.knife")
                web("uitjes", "Uitjes en Verras ons", "map")
                Button { router.extra = nil; router.tab = .games } label: { RowLabel("Games", systemImage: "gamecontroller", value: (s.aanzet?.count ?? 0) > 0 ? "Jij bent" : nil) }
            }
            Section { ForEach(s.todo.isEmpty ? [Extra.list, .chores, .counting, .journey, .stock, .pets] : [.chores, .counting, .journey, .stock, .pets]) { ExtraRow(extra: $0) } }
            ScoreSection(state: s)
            DoorPhones(state: s)
            Section {
                HStack { SecureField(s.pin?.ingesteld == true ? "Nieuwe pincode (8 tot 12 cijfers)" : "Kies een pincode (8 tot 12 cijfers)", text: $pin).keyboardType(.numberPad); Button("Bewaar") { Task { if await Together.shared.act("pin", ["pin": .string(pin)], services, store) { pin = ""; saved = true } } }.disabled(!(8...12).contains(pin.count) || !pin.allSatisfy(\.isNumber)) }
                NavigationLink { ExtraPasswordView() } label: { RowLabel("Extra wachtwoord", systemImage: "key", value: s.extra == true ? "Aan" : "Uit") }
                if let link = s.adres.flatMap(URL.init(string:)) ?? services.samen(store)?.base { ShareLink(item: link) { Label("Stuur het adres", systemImage: "square.and.arrow.up") } }
            } header: { Text("Voor \(s.who("a"))") } footer: {
                Text((saved ? "De pincode is bewaard. \(s.who("a")) moet opnieuw inloggen. " : "") + (s.adres == nil ? "Op haar iPhone: open het adres in Safari, vul de pincode in, tik op Deel en kies Zet op beginscherm. Dit adres werkt thuis op de wifi." : "Op haar iPhone: open het adres in Safari, vul de pincode in, tik op Deel en kies Zet op beginscherm. Het werkt overal, ook buiten de deur. Tailscale is niet nodig."))
            }
        }
        .sensoryFeedback(.success, trigger: saved)
    }
    private func web(_ place: String, _ title: String, _ icon: String) -> some View { NavigationLink { SamenWebView(place: place, title: title) } label: { RowLabel(title, systemImage: icon) } }
}
/// De telefoons die de voordeur mogen openen. Goedkeuren kan alleen met Face ID.
private struct DoorPhones: View {
    let state: Samen.State
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(AppLock.self) private var lock
    @State private var asked: Samen.Door.Phone?
    var body: some View {
        let phones = state.deur?.telefoons ?? []
        if !phones.isEmpty {
            Section {
                ForEach(phones) { p in
                    HStack(spacing: 13) {
                        TileIcon(icon: p.isApproved ? "iphone.gen3" : "iphone.gen3.badge.exclamationmark", color: p.isApproved ? nil : Theme.warm)
                        VStack(alignment: .leading, spacing: 2) { Text("Telefoon van \(state.who(p.van ?? "a"))").font(.body.weight(.semibold)); Text(p.isApproved ? "Mag de voordeur openen" : "Wacht op jou. Code \(p.code ?? "onbekend")").font(.system(size: 14)).foregroundStyle(p.isApproved ? Theme.muted : Theme.warm) }
                        Spacer(minLength: 4)
                        if !p.isApproved { Button("Keur goed") { asked = p }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Theme.accent) }
                    }
                    .swipeActions { Button("Haal weg", role: .destructive) { act(p, ["weg": .bool(true)]) } }
                    .contextMenu { Button("Haal weg", systemImage: "trash", role: .destructive) { act(p, ["weg": .bool(true)]) } }
                }
                if let last = state.deur?.geopend?.first { Text("Laatst geopend via de site: \(Date(timeIntervalSince1970: last.op / 1000).dayAndClock.lowercased()), door \(state.who(last.w ?? "a")).").font(.system(size: 14)).foregroundStyle(Theme.muted) }
            } header: { Text("Voordeur op de site") } footer: { Text("Vergelijk de code eerst met de code op die telefoon. Weghalen kan altijd: veeg naar links.") }
            .confirmationDialog("Staat code \(asked?.code ?? "") op de telefoon van \(state.who(asked?.van ?? "a"))?", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), titleVisibility: .visible) {
                if let p = asked { Button("Ja, keur goed") { Task { if await lock.verify("Laat deze telefoon de voordeur openen") { act(p, ["goed": .bool(true)]) } } } }
            } message: { Text("Daarna kan die telefoon je voordeur openen, steeds met Face ID.") }
        }
    }
    private func act(_ p: Samen.Door.Phone, _ data: [String: JSONValue]) { Task { await Together.shared.act("deurtelefoon", data.merging(["nr": p.nr]) { a, _ in a }, services, store) } }
}
/// Een tweede wachtwoord voor de site, bovenop de pincode.
private struct ExtraPasswordView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(AppLock.self) private var lock
    @State private var first = ""
    @State private var second = ""
    @State private var message: String?
    @State private var error: String?
    @State private var isBusy = false
    @State private var asks = false
    private var isOn: Bool { Together.shared.state?.extra == true }
    var body: some View {
        Form {
            Section {
                SecureField("Nieuw wachtwoord", text: $first).textContentType(.newPassword)
                SecureField("Nog een keer", text: $second).textContentType(.newPassword)
                Button { run(first) } label: { HStack { Text(isOn ? "Wijzig het wachtwoord" : "Zet het wachtwoord aan"); Spacer(); if isBusy { ProgressView() } } }.disabled(first.count < 12 || first != second || isBusy)
            } header: { Text(isOn ? "Het extra wachtwoord staat aan" : "Extra wachtwoord") } footer: {
                Text(!second.isEmpty && first != second ? "De wachtwoorden zijn niet gelijk." : "Minstens 12 tekens. Een korte zin werkt goed. De site vraagt hem naast de pincode, en een telefoon kan hem onthouden. Daarna moet iedereen één keer opnieuw inloggen.")
            }
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(Theme.good) }
            if isOn { Section { Button("Haal het wachtwoord weg", role: .destructive) { asks = true }.disabled(isBusy) } }
        }
        .pageTitle("Extra wachtwoord").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Extra wachtwoord weghalen?", isPresented: $asks, titleVisibility: .visible) { Button("Haal weg", role: .destructive) { run(nil) } } message: { Text("Dan is de pincode alleen genoeg om in te loggen.") }
    }
    private func run(_ new: String?) {
        guard let client = services.samen(store) else { error = "De server is nu niet bereikbaar."; return }
        error = nil; message = nil
        Task {
            guard await lock.confirm(new == nil ? "Haal het extra wachtwoord weg" : "Stel het extra wachtwoord in") else { return }
            isBusy = true; defer { isBusy = false }
            do { try await client.extraPassword(new); first = ""; second = ""; message = new == nil ? "Het wachtwoord is weg." : "Het wachtwoord staat aan."; await Together.shared.load(services, store) } catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: Start

/// Wat er vandaag in huis moet gebeuren en waar je naar uitkijkt.
struct SamenPanel: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        let s = Together.shared.state, open = s?.open ?? [], next = s?.aftellen.first, old = (s?.voorraad ?? []).filter { ($0.days() ?? 99) <= 1 }, tasks = s?.todo ?? [], waiting = (s?.deur?.telefoons ?? []).filter { !$0.isApproved }
        VStack(alignment: .leading, spacing: 10) {
            if let s, !tasks.isEmpty {
                HStack(alignment: .firstTextBaseline) { PanelTitle("Ons lijstje"); Spacer(); Button(tasks.count > 3 ? "Alle \(tasks.count)" : "Meer") { router.extra = .list }.font(.system(size: 15)) }
                CardSection { ForEach(tasks.prefix(3)) { TaskRow(task: $0, state: s) } }
            }
            if !open.isEmpty || next != nil || !old.isEmpty || !waiting.isEmpty || s?.picnicbesteld != nil {
                HStack(alignment: .firstTextBaseline) { PanelTitle("In huis"); Spacer(); Button("Meer") { router.tab = .samen }.font(.system(size: 15)) }
                CardSection {
                    if let p = waiting.first { Button { router.tab = .samen } label: { line("iphone.gen3.badge.exclamationmark", "Telefoon van \(s?.who(p.van ?? "a") ?? "de ander") wacht op jou", "Keur hem goed voor de voordeur, code \(p.code ?? "")") } }
                    ForEach(open.prefix(3)) { ChoreRow(chore: $0) }
                    if let cart = s?.picnicbesteld { Button { router.extra = .stock } label: { line("cart", "Picnic bezorgd?", "Zet \(cart.items.count) dingen in de voorraad") } }
                    if !old.isEmpty { Button { router.extra = .stock } label: { line("refrigerator", old.count == 1 ? "\(old[0].naam) moet op" : "\(old.count) dingen moeten op", old.count == 1 ? old[0].expiry() ?? "" : old.prefix(3).map(\.naam).joined(separator: ", ")) } }
                    if let next { Button { router.extra = .counting } label: { HStack(spacing: 13) { Text(next.icoon).font(.system(size: 24)).frame(width: 44, height: 44); VStack(alignment: .leading, spacing: 2) { Text(next.titel).font(.body.weight(.semibold)); Text(next.nog == 0 ? "Vandaag!" : next.nog == 1 ? "Morgen" : "Nog \(next.nog) dagen").font(.system(size: 14)).foregroundStyle(Theme.muted) } } } }
                }
            }
        }
        .task(id: store.extra?.samen) { if store.extra == nil { await store.loadExtra() }; await poll(every: 60) { await Together.shared.load(services, store) } }
    }
    private func line(_ icon: String, _ title: String, _ detail: String) -> some View { HStack(spacing: 13) { TileIcon(icon: icon); VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)); Text(detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } } }
}
