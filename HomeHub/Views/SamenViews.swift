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
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @State private var search = ""
    @State private var scans = false
    @State private var draft: StockDraft?
    @State private var isLooking = false
    var body: some View {
        SamenScreen(title: "Voorraadkast") { s in
            let shown = s.voorraad.filter { search.isEmpty || Match.hit(search, [$0.naam, $0.plek ?? "", $0.merk ?? ""]) }, soon = shown.filter { ($0.days() ?? 99) <= 3 }
            Section {
                Button { scans = true } label: { Label("Scan een streepjescode", systemImage: "barcode.viewfinder").fontWeight(.semibold) }
                Button("Vul zelf in", systemImage: "square.and.pencil") { draft = StockDraft() }
                if isLooking { HStack { Text("Product opzoeken…"); Spacer(); ProgressView() } }
            } footer: { if s.voorraad.isEmpty { Text("Scan wat je in de kast zet en kies de datum. Je krijgt om vier uur een seintje als iets op moet.") } }
            if !soon.isEmpty { Section("Moet op") { ForEach(soon) { row($0) } } }
            ForEach(Dictionary(grouping: shown.filter { i in !soon.contains { $0.id == i.id } }) { $0.plek ?? "Kast" }.sorted { $0.key < $1.key }, id: \.key) { place, items in Section(place) { ForEach(items) { row($0) } } }
        }
        .searchable(text: $search, prompt: "Heb ik nog…")
        .sheet(isPresented: $scans) { StockScanner { code in scans = false; look(code) }.lockable() }
        .sheet(item: $draft) { d in NavigationStack { StockEditor(draft: d) }.lockable() }
    }
    private func row(_ v: Samen.Stock) -> some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 2) { Text(v.naam).lineLimit(2); if let t = v.expiry() { Text(t).font(.system(size: 14)).foregroundStyle((v.days() ?? 9) <= 1 ? Theme.warm : Theme.muted) } }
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
    private func look(_ code: String) {
        isLooking = true
        Task {
            defer { isLooking = false }
            let hit = try? await services.samen(store)?.product(code)
            var d = StockDraft(); d.code = code; d.name = hit?.naam ?? ""; d.brand = hit?.merk ?? ""
            if let days = hit?.dagen, days > 0 { d.date = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? d.date }
            draft = d
        }
    }
}
struct StockDraft: Identifiable, Equatable {
    var id = UUID().uuidString, key: String?, name = "", brand = "", code = "", place = "Kast", count = 1, hasDate = true, date = Date().addingTimeInterval(7 * 86400)
    init() {}
    init(_ v: Samen.Stock) { id = v.id; key = v.id; name = v.naam; brand = v.merk ?? ""; code = v.code ?? ""; place = v.plek ?? "Kast"; count = v.aantal; hasDate = v.houdbaar != nil; if let d = v.houdbaar.flatMap({ Samen.day($0) }) { date = d } }
}
private struct StockEditor: View {
    @State var draft: StockDraft
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Section { TextField("Wat is het?", text: $draft.name); Stepper("Aantal: \(draft.count)", value: $draft.count, in: 1...99) } footer: { if !draft.code.isEmpty && draft.name.isEmpty { Text("Deze code is onbekend. Vul de naam één keer in, dan onthoudt de app hem.") } }
            Section { Picker("Plek", selection: $draft.place) { ForEach(["Kast", "Koelkast", "Vriezer", "Berging"], id: \.self) { Text($0) } }; Toggle("Heeft een datum", isOn: $draft.hasDate); if draft.hasDate { DatePicker("Houdbaar tot", selection: $draft.date, displayedComponents: .date).environment(\.locale, nl) } }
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
        if let key = draft.key { data["id"] = .string(key) }
        Task { if await Together.shared.act("voorraadbij", data, services, store) { dismiss() } }
    }
}
private struct StockScanner: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var isDone = false
    var body: some View {
        NavigationStack {
            Group {
                if CodeScanner.isSupported { CodeScanner { code in let c = code.filter(\.isNumber); if !isDone, (6...14).contains(c.count) { isDone = true; found(c) } }.ignoresSafeArea(edges: .bottom) }
                else { Form { Section { TextField("Streepjescode", text: $typed).keyboardType(.numberPad); Button("Zoek op") { found(typed) }.disabled(typed.count < 6) } footer: { Text("Dit toestel kan niet scannen met de camera.") } } }
            }
            .navigationTitle("Streepjescode").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
        }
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
    var title = "Samen"
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var target: WebTarget?
    @State private var error: String?
    var body: some View {
        Group {
            if let target { WebScreen(target: target) }
            else if let error { ContentUnavailableView("Openen lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .navigationTitle(title)
        .task(id: store.address) {
            guard target == nil else { return }
            if store.extra?.samen == nil { await store.loadExtra() }
            guard let client = services.samen(store) else { error = "De app Samen op je server geeft geen antwoord."; return }
            do { let url = try await client.page(); target = WebTarget(title: title, url: place.flatMap { URL(string: url.absoluteString + "&plek=\($0)") } ?? url) } catch { self.error = error.localizedDescription }
        }
    }
}
/// Alles voor jullie samen, met de uitleg voor de iPhone van je partner.
struct SamenView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var pin = ""
    @State private var saved = false
    var body: some View {
        SamenScreen(title: "Samen") { s in
            Section {
                NavigationLink { SamenWebView(place: "films", title: "Films kiezen") } label: { RowLabel("Films kiezen", systemImage: "hand.draw") }
                NavigationLink { SamenWebView(place: "spelen", title: "Spelen") } label: { RowLabel("Moordspel en rad van fortuin", systemImage: "theatermasks") }
                NavigationLink { SamenWebView(place: "uitjes", title: "Uitjes") } label: { RowLabel("Uitjes en Verras ons", systemImage: "map") }
                ForEach([Extra.chores, .counting, .journey, .stock]) { ExtraRow(extra: $0) }
            }
            ScoreSection(state: s)
            Section {
                HStack { SecureField(s.pin?.ingesteld == true ? "Nieuwe pincode" : "Kies een pincode (4 tot 8 cijfers)", text: $pin).keyboardType(.numberPad); Button("Bewaar") { Task { if await Together.shared.act("pin", ["pin": .string(pin)], services, store) { pin = ""; saved = true } } }.disabled(!(4...8).contains(pin.count) || !pin.allSatisfy(\.isNumber)) }
                if let base = services.samen(store)?.base { ShareLink(item: base) { Label("Stuur het adres", systemImage: "square.and.arrow.up") } }
            } header: { Text("Voor \(s.who("a"))") } footer: { Text((saved ? "De pincode is bewaard. " : "") + "Op haar iPhone: open het adres in Safari, vul de pincode in, tik op Deel en kies Zet op beginscherm. Dat werkt thuis op de wifi. Buiten de deur heeft ze Tailscale nodig.") }
        }
        .sensoryFeedback(.success, trigger: saved)
    }
}

// MARK: Start

/// Wat er vandaag in huis moet gebeuren en waar je naar uitkijkt.
struct SamenPanel: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        let s = Together.shared.state, open = s?.open ?? [], next = s?.aftellen.first, old = (s?.voorraad ?? []).filter { ($0.days() ?? 99) <= 1 }
        VStack(alignment: .leading, spacing: 10) {
            if !open.isEmpty || next != nil || !old.isEmpty {
                HStack(alignment: .firstTextBaseline) { PanelTitle("In huis"); Spacer(); Button("Meer") { router.extra = .samen }.font(.system(size: 15)) }
                CardSection {
                    ForEach(open.prefix(3)) { ChoreRow(chore: $0) }
                    if !old.isEmpty { Button { router.extra = .stock } label: { line("refrigerator", old.count == 1 ? "\(old[0].naam) moet op" : "\(old.count) dingen moeten op", old.count == 1 ? old[0].expiry() ?? "" : old.prefix(3).map(\.naam).joined(separator: ", ")) } }
                    if let next { Button { router.extra = .counting } label: { HStack(spacing: 13) { Text(next.icoon).font(.system(size: 24)).frame(width: 44, height: 44); VStack(alignment: .leading, spacing: 2) { Text(next.titel).font(.body.weight(.semibold)); Text(next.nog == 0 ? "Vandaag!" : next.nog == 1 ? "Morgen" : "Nog \(next.nog) dagen").font(.system(size: 14)).foregroundStyle(Theme.muted) } } } }
                }
            }
        }
        .task(id: store.extra?.samen) { if store.extra == nil { await store.loadExtra() }; await poll(every: 60) { await Together.shared.load(services, store) } }
    }
    private func line(_ icon: String, _ title: String, _ detail: String) -> some View { HStack(spacing: 13) { TileIcon(icon: icon); VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)); Text(detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } } }
}
