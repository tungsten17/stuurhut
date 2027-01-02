import SwiftUI

extension Date {
    /// Bijvoorbeeld 13:39.
    var clock: String { formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
    var dayAndClock: String { "\(Format.day(self)) \(clock)" }
}

extension PicnicDelivery {
    /// Bijvoorbeeld "Morgen tussen 18:00 en 19:00".
    var text: String { to.map { "\(Format.day(from)) tussen \(from.clock) en \($0.clock)" } ?? "\(Format.day(from)) rond \(from.clock)" }
}

/// Alle schermen die je vanaf elke plek kunt openen.
enum Extra: String, Identifiable, CaseIterable {
    case rooms, allOff, shopping, announce, ask, broken, power, door, folders, charts, speed, nightly, status, askPapers, subtitles
    case remote, music, moods, roster, travel, reminders, kitchen, offers, alarms, pick, sets, year
    case samen, chores, counting, stock, journey, report, week, modes, goodnight, selfRun, habits, box, steam, paper, chill, subscriptions, memory, pets, wake, tycoon, diary, fridge, install, useUp, receipts, stockScan, barcodes, list
    var id: Self { self }
    var title: String {
        switch self {
        case .rooms: return "Kamers"
        case .allOff: return "Alles uit"
        case .shopping: return "Boodschappen"
        case .announce: return "Omroepen"
        case .ask: return "Vraag het je huis"
        case .broken: return "Wat doet het niet"
        case .power: return "Stroomverbruik"
        case .door: return "Wie was er aan de deur"
        case .folders: return "Ruimte per map"
        case .charts: return "Grafieken"
        case .speed: return "Internetsnelheid"
        case .nightly: return "'s Nachts bijwerken"
        case .status: return "Welke koppelingen werken"
        case .askPapers: return "Vraag je documenten"
        case .subtitles: return "Ondertitels"
        case .remote: return "Afstandsbediening"
        case .music: return "Muziek"
        case .moods: return "Sferen"
        case .roster: return "Rooster"
        case .travel: return "Vertrekken"
        case .reminders: return "Herinneringen"
        case .kitchen: return "Eten"
        case .offers: return "Aanbiedingen"
        case .alarms: return "112-meldingen"
        case .pick: return "Wat zullen we kijken?"
        case .sets: return "Filmverzamelingen"
        case .samen: return "Samen"
        case .chores: return "Klusjes"
        case .counting: return "Aftellen"
        case .stock: return "Voorraadkast"
        case .journey: return "Wandelen naar Japan"
        case .report: return "Dagverslag"
        case .week: return "Je week"
        case .modes: return "Standen"
        case .goodnight: return "Welterusten"
        case .selfRun: return "Wat het huis zelf doet"
        case .habits: return "Gewoontes"
        case .box: return "Zelfbouwkastje"
        case .steam: return "Steam"
        case .paper: return "Ochtendblad"
        case .chill: return "Afkoellijst"
        case .subscriptions: return "Abonnementen"
        case .memory: return "Waar ligt het?"
        case .pets: return "Kattenpaspoort"
        case .wake: return "Wekker"
        case .tycoon: return "HomeHub Tycoon"
        case .diary: return "Reisdagboek"
        case .fridge: return "Wat ligt er nog?"
        case .install: return "Deze installatie"
        case .year: return "Je jaar in cijfers"
        case .useUp: return "Koken met wat op moet"
        case .receipts: return "Kassabonnen"
        case .stockScan: return "Kast scannen met een foto"
        case .barcodes: return "Streepjescodes scannen"
        case .list: return "Ons lijstje"
        }
    }
    var icon: String {
        switch self {
        case .rooms: return "sofa"
        case .allOff: return "power"
        case .shopping: return "cart"
        case .announce: return "megaphone"
        case .ask: return "bubble.left.and.text.bubble.right"
        case .broken: return "exclamationmark.triangle"
        case .power: return "bolt"
        case .door: return "door.left.hand.open"
        case .folders: return "internaldrive"
        case .charts: return "chart.xyaxis.line"
        case .speed: return "speedometer"
        case .nightly: return "moon"
        case .status: return "checkmark.seal"
        case .askPapers: return "text.magnifyingglass"
        case .subtitles: return "captions.bubble"
        case .remote: return "appletvremote.gen4"
        case .music: return "music.note"
        case .moods: return "paintpalette"
        case .roster: return "calendar"
        case .travel: return "tram"
        case .reminders: return "checklist"
        case .kitchen: return "fork.knife"
        case .offers: return "tag"
        case .alarms: return "light.beacon.max"
        case .pick: return "dice"
        case .sets: return "rectangle.stack"
        case .samen: return "person.2"
        case .chores: return "sparkles"
        case .counting: return "calendar.badge.clock"
        case .stock: return "cabinet"
        case .journey: return "figure.walk"
        case .report: return "text.book.closed"
        case .week: return "calendar.day.timeline.left"
        case .modes: return "scope"
        case .goodnight: return "moon.stars"
        case .selfRun: return "wand.and.stars"
        case .habits: return "repeat"
        case .box: return "hammer"
        case .steam: return "gamecontroller"
        case .paper: return "newspaper"
        case .chill: return "snowflake"
        case .subscriptions: return "creditcard"
        case .memory: return "questionmark.folder"
        case .pets: return "cat"
        case .wake: return "alarm"
        case .tycoon: return "building.2"
        case .diary: return "map"
        case .fridge: return "refrigerator"
        case .install: return "checkmark.shield"
        case .year: return "chart.bar"
        case .useUp: return "leaf"
        case .receipts: return "doc.text.viewfinder"
        case .stockScan: return "camera.viewfinder"
        case .barcodes: return "barcode.viewfinder"
        case .list: return "checklist.checked"
        }
    }
    static let home: [Extra] = [.rooms, .moods, .modes, .goodnight, .allOff, .remote, .music, .ask, .announce, .power, .door, .selfRun, .habits, .report, .broken, .box]
    static let day: [Extra] = [.paper, .week, .roster, .wake, .travel, .reminders, .alarms]
    static let food: [Extra] = [.kitchen, .fridge, .useUp, .stock, .barcodes, .stockScan, .shopping, .receipts, .offers]
    static let together: [Extra] = [.samen, .list, .chores, .counting, .journey]
    static let mine: [Extra] = [.memory, .pets, .chill, .subscriptions, .steam, .tycoon, .diary]
    static var all: [Extra] { day + food + together + mine + home + watch + server }
    static let watch: [Extra] = [.pick, .sets, .year]
    static let server: [Extra] = [.charts, .folders, .speed, .nightly, .status, .install]
}

struct ExtraSheet: View {
    let extra: Extra
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ExtraScreen(extra: extra).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
        }
        .tint(Theme.tint).toggleStyle(SwitchToggleStyle(tint: Theme.accent))
    }
}
struct ExtraScreen: View {
    let extra: Extra
    var body: some View { page.onAppear { PageUse.shared.count(extra) } }
    @ViewBuilder private var page: some View {
        switch extra {
        case .rooms: RoomsView()
        case .allOff: AllOffView()
        case .shopping: ShoppingView()
        case .announce: AnnounceView()
        case .ask: AskHouseView()
        case .broken: BrokenView()
        case .power: EnergyView()
        case .door: DoorLogView()
        case .folders: FoldersView()
        case .charts: ChartsView()
        case .speed: SpeedView()
        case .nightly: NightlyView()
        case .status: StatusView()
        case .askPapers: AskPapersView()
        case .subtitles: SubtitlesView()
        case .remote: RemoteView()
        case .music: MusicView()
        case .moods: MoodsView()
        case .roster: RosterView()
        case .travel: TravelView()
        case .reminders: RemindersView()
        case .kitchen: KitchenView()
        case .offers: OffersView()
        case .alarms: AlarmsView()
        case .pick: WatchPickView()
        case .sets: SetsView()
        case .samen: SamenView()
        case .chores: ChoresView()
        case .counting: CountdownView()
        case .stock: StockView()
        case .journey: JourneyView()
        case .report: ReportView()
        case .week: WeekView()
        case .modes: ModeView()
        case .goodnight: GoodnightView()
        case .selfRun: SelfRunView()
        case .habits: HabitsView()
        case .box: BoxView()
        case .steam: SteamView()
        case .paper: PaperView()
        case .chill: ChillView()
        case .subscriptions: SubscriptionsView()
        case .memory: MemoryView()
        case .pets: PetsView()
        case .wake: WakeView()
        case .tycoon: TycoonView()
        case .diary: DiaryView()
        case .fridge: FridgeView()
        case .install: InstallView()
        case .year: YearView()
        case .useUp: UseUpView()
        case .receipts: ReceiptsView()
        case .stockScan: StockScanView()
        case .barcodes: BarcodesView()
        case .list: OurListView()
        }
    }
}
/// Een rij die een extra scherm opent.
struct ExtraRow: View {
    let extra: Extra
    var value: String?
    var body: some View { NavigationLink { ExtraScreen(extra: extra) } label: { RowLabel(extra.title, systemImage: extra.icon, value: value) } }
}

// MARK: Kamers en lampen

struct RoomsView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var lamp: HAState?
    @State private var busy: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !services.isConfigured(.homeAssistant) { ConnectPrompt(service: .homeAssistant, text: "Dan zie je hier je lampen per kamer.").frame(minHeight: 320) }
                else if status.rooms.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 80) }
                ForEach(status.rooms) { room($0) }
            }
            .padding(18)
        }
        .pageTitle("Kamers")
        .refreshable { await status.loadHome(services); await status.loadRooms(services) }
        .task(id: services.homeAssistantURL) { await status.loadHome(services); await status.loadRooms(services) }
        .task(id: services.homeAssistantURL) { await poll(every: 6) { await status.loadHome(services) } }
        .sheet(item: $lamp) { LampSheet(id: $0.id).presentationDetents([.medium, .large]).lockable() }
        .sensoryFeedback(.impact(weight: .light), trigger: busy.count) { $1 > $0 }
    }

    @ViewBuilder private func room(_ r: HARoom) -> some View {
        let lights = r.lights(status.states), scenes = r.scenes(status.states), climate = r.climate(status.states), others = r.others(status.states)
        if !(lights.isEmpty && scenes.isEmpty && climate.isEmpty && others.isEmpty) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    PanelTitle(r.name)
                    Spacer()
                    Text(climate.prefix(2).map { "\(Self.short($0))" }.joined(separator: "  ")).font(.system(size: 15)).foregroundStyle(Theme.muted).monospacedDigit()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 9)], spacing: 9) {
                    ForEach(lights + others) { s in
                        ControlTile(title: s.shortName, icon: s.symbol, isOn: s.isActive, isBusy: busy.contains(s.id)) { press(s) }
                            .opacity(s.isAvailable ? 1 : 0.45)
                            .overlay(alignment: .topTrailing) { if s.isOn && s.canDim && !busy.contains(s.id) { Text("\(Int(s.brightness.rounded()))%").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).padding(7) } }
                            .contextMenu { if s.isLamp && s.canDim { Button("Dimmen en kleur", systemImage: "slider.horizontal.3") { lamp = s } } }
                    }
                }
                if !scenes.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(scenes) { s in
                                Button { press(s) } label: { Text(Self.scene(s, r.name)).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 15).frame(height: 40).background(Theme.card, in: Capsule()).overlay { Capsule().strokeBorder(Theme.line) } }.buttonStyle(PressStyle())
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
            }
        }
    }
    private static func short(_ s: HAState) -> String { "\(Double(s.state).map { $0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "nl_NL"))) } ?? s.state)\(s.attributes["unit_of_measurement"]?.text ?? "")" }
    /// Hue zet de naam van de kamer voor elke scène; die staat al boven de rij.
    private static func scene(_ s: HAState, _ room: String) -> String {
        var name = s.name
        while name.lowercased().hasPrefix(room.lowercased() + " ") { name = String(name.dropFirst(room.count + 1)) }
        return name.capitalizedFirst
    }
    private func press(_ s: HAState) {
        guard let client = services.homeAssistant, busy.insert(s.id).inserted else { return }
        Task {
            defer { busy.remove(s.id) }
            do {
                try await client.service(s.domain, s.pressService, entity: s.id)
                try? await Task.sleep(for: .milliseconds(500))
                await status.loadHome(services)
            } catch { store.show(s.shortName, error) }
        }
    }
}

/// Dimmen, warmer of kouder licht, en kleuren.
struct LampSheet: View {
    let id: String
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var level = 0.0
    @State private var warmth = 0.5
    @State private var hue = 0.0
    @State private var isTouching = false
    private var lamp: HAState? { status.states.first { $0.id == id } }
    private var coldest: Double { lamp?.number("max_color_temp_kelvin") ?? 6500 }
    private var warmest: Double { lamp?.number("min_color_temp_kelvin") ?? 2200 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let lamp {
                        Toggle(lamp.isOn ? "Aan" : "Uit", isOn: Binding(get: { lamp.isOn }, set: { on in send(on ? "turn_on" : "turn_off", [:]) })).font(.title3.weight(.semibold))
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { Text("Helderheid"); Spacer(); Text("\(Int(level.rounded()))%").foregroundStyle(Theme.muted).monospacedDigit() }
                            Slider(value: $level, in: 1...100) { touching in isTouching = touching; if !touching { send("turn_on", ["brightness_pct": .number(level.rounded())]) } }.tint(Theme.warm)
                        }
                        if lamp.canWarm {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Warm of koel licht")
                                gradient([Color(uiColor: Theme.hex("FFB45E")), Color(uiColor: Theme.hex("FFF3E0")), Color(uiColor: Theme.hex("CFE3FF"))], $warmth) { send("turn_on", ["color_temp_kelvin": .number((warmest + (coldest - warmest) * warmth).rounded())]) }
                            }
                        }
                        if lamp.canColor {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Kleur")
                                gradient(stride(from: 0.0, through: 1.0, by: 0.125).map { Color(hue: $0, saturation: 0.85, brightness: 1) }, $hue) { send("turn_on", ["hs_color": .array([.number((hue * 360).rounded()), .number(90)])]) }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .pageTitle(lamp?.shortName ?? "Lamp").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gereed") { dismiss() } } }
        }
        .onAppear(perform: read)
        .onChange(of: lamp) { if !isTouching { read() } }
    }
    private func read() {
        guard let lamp else { return }
        level = lamp.isOn ? max(lamp.brightness, 1) : max(level, 1)
        if let k = lamp.number("color_temp_kelvin") { warmth = min(max((k - warmest) / max(coldest - warmest, 1), 0), 1) }
        if case .array(let hs)? = lamp.attributes["hs_color"], case .number(let h)? = hs.first { hue = h / 360 }
    }
    private func gradient(_ colors: [Color], _ value: Binding<Double>, _ done: @escaping () -> Void) -> some View {
        GeometryReader { geo in
            let width = geo.size.width - 40
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                Circle().fill(.white).shadow(radius: 3).overlay { Circle().strokeBorder(.black.opacity(0.15)) }.frame(width: 36, height: 36).offset(x: 2 + width * value.wrappedValue)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { isTouching = true; value.wrappedValue = min(max(($0.location.x - 20) / width, 0), 1) }.onEnded { _ in isTouching = false; done() })
        }
        .frame(height: 40)
        .accessibilityElement().accessibilityValue("\(Int(value.wrappedValue * 100))%").accessibilityAdjustableAction { d in value.wrappedValue = min(max(value.wrappedValue + (d == .increment ? 0.1 : -0.1), 0), 1); done() }
    }
    private func send(_ service: String, _ data: [String: JSONValue]) {
        guard let client = services.homeAssistant else { return }
        Task {
            do { try await client.service("light", service, data: data.merging(["entity_id": .string(id)]) { a, _ in a }); try? await Task.sleep(for: .milliseconds(600)); await status.loadHome(services) }
            catch { store.show(lamp?.shortName ?? "Lamp", error) }
        }
    }
}

struct AllOffView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    /// Wat jij hebt uitgevinkt, blijft ook de volgende keer aan.
    @AppStorage("allOffKeep") private var keepText = ""
    @State private var isBusy = false
    @State private var done = 0
    private var keep: Set<String> { Set(keepText.split(separator: ",").map(String.init)) }

    var body: some View {
        let list = HomePick.allOff(status.states), chosen = list.filter { !keep.contains($0.id) }
        List {
            if done > 0 && list.isEmpty { Label("Alles is uit", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good).font(.title3.weight(.semibold)) }
            if !list.isEmpty {
                Section {
                    ForEach(list) { s in
                        Toggle(isOn: Binding(get: { !keep.contains(s.id) }, set: { on in keepText = (on ? keep.subtracting([s.id]) : keep.union([s.id])).sorted().joined(separator: ",") })) { RowLabel(s.shortName, systemImage: s.symbol) }
                    }
                } header: { Text("Staat nu aan") } footer: { Text("Zet het schuifje uit bij wat aan moet blijven. De app onthoudt dat. De tv, je server en andere apparaten doen nooit mee.") }
                Section {
                    Button { Task { await turnOff(chosen) } } label: { HStack { Text(chosen.count == 1 ? "Zet 1 uit" : "Zet \(chosen.count) uit").fontWeight(.semibold); Spacer(); if isBusy { ProgressView() } } }.disabled(chosen.isEmpty || isBusy)
                }
            }
        }
        .overlay { if list.isEmpty && done == 0 { ContentUnavailableView("Alles is al uit", systemImage: "lightbulb.slash", description: Text("Er branden geen lampen en de kerstboom is uit.")) } }
        .pageTitle("Alles uit")
        .sensoryFeedback(.success, trigger: done)
        .task(id: services.homeAssistantURL) { await poll(every: 5) { if !isBusy { await status.loadHome(services) } } }
    }
    private func turnOff(_ list: [HAState]) async {
        guard let client = services.homeAssistant else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            for (domain, items) in Dictionary(grouping: list, by: \.domain) { try await client.service(domain, "turn_off", data: ["entity_id": .array(items.map { .string($0.id) })]) }
            try? await Task.sleep(for: .seconds(1))
            await status.loadHome(services)
            done += 1
        } catch { store.show("Alles uit", error) }
    }
}

struct BrokenView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    var body: some View {
        let list = HomePick.broken(status.states)
        List {
            Section {
                ForEach(list) { s in
                    HStack(spacing: 14) {
                        RowLabel(s.name, systemImage: s.symbol)
                        Spacer(minLength: 6)
                        if let since = s.last_changed.flatMap(Format.date) { Text("sinds \(Format.day(since).lowercased())").font(.subheadline).foregroundStyle(Theme.muted) }
                    }
                }
            } footer: { if !list.isEmpty { Text("Deze apparaten reageren niet. Vaak staat de lamp uit met de schakelaar, is de batterij leeg of is het wifi-bereik slecht. Na een herstart van Home Assistant klopt \"sinds\" soms niet.") } }
        }
        .overlay { if list.isEmpty { if status.states.isEmpty { ProgressView() } else { ContentUnavailableView("Alles doet het", systemImage: "checkmark.seal", description: Text("Alle lampen, camera's en sensoren reageren.")) } } }
        .pageTitle("Wat doet het niet")
        .refreshable { await status.loadHome(services) }
        .task(id: services.homeAssistantURL) { await status.loadHome(services) }
    }
}

// MARK: Boodschappen en omroepen

struct ShoppingView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var items: [TodoItem] = []
    @State private var text = ""
    @State private var isAdding = false
    @State private var hasLoaded = false
    @State private var sending: String?
    @AppStorage(Regular.key) private var regularText = ""
    @FocusState private var isFocused: Bool
    private var list: HAState? { HomePick.shoppingList(status.states) }
    private func sensor(_ end: String) -> String? { status.states.first { $0.entity_id.hasPrefix("sensor.picnic") && $0.entity_id.hasSuffix(end) }?.state }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    TextField("Bijvoorbeeld halfvolle melk", text: $text).focused($isFocused).submitLabel(.done).onSubmit { add() }
                    if isAdding { ProgressView() } else { Button { add() } label: { Image(systemName: "plus.circle.fill").font(.title2) }.buttonStyle(.borderless).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel("Zet in de winkelwagen") }
                }
            } footer: { Text("Picnic kiest het eerste product dat past. Kijk dus even of het de goede is.") }
            if !items.isEmpty {
                Section("In je winkelwagen") { ForEach(items) { Text($0.summary) } }
            } else if hasLoaded { Text("Je winkelwagen is leeg.").foregroundStyle(Theme.muted) }
            again
            Section {
                if let total = sensor("totale_waarde_winkelwagen").flatMap(Double.init), total > 0 { LabeledContent("Totaal", value: PowerUse.money(total, 1)) }
                if let next = PicnicDelivery.next(status.states) { LabeledContent("Volgende bezorging", value: next.text) }
                Button("Open Picnic om te bestellen", systemImage: "arrow.up.forward.app") { openURL(URL(string: "https://picnic.app/nl/")!) }
            } footer: { Text("Weghalen en afrekenen doe je in de Picnic-app.") }
            offers
        }
        .overlay { if list == nil && !status.states.isEmpty { ContentUnavailableView("Picnic is niet gekoppeld", systemImage: "cart", description: Text("Voeg Picnic toe in Home Assistant bij Instellingen, Apparaten en diensten.")) } }
        .pageTitle("Boodschappen")
        .refreshable { await load() }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(list?.id ?? "")") { if status.states.isEmpty { await status.loadHome(services) }; await load() }
        .sensoryFeedback(.success, trigger: items.count) { $1 > $0 }
    }
    /// Wat je vaker bestelt en nu nog niet in de wagen hebt.
    @ViewBuilder private var again: some View {
        let inCart = Set(items.map { Regular.clean($0.summary) }), list = Regular.load(regularText).filter { !inCart.contains($0.name) }
        if !list.isEmpty {
            Section {
                ForEach(list.prefix(6)) { r in
                    HStack { Text(r.name).lineLimit(2); Spacer(); if sending == r.name { ProgressView() } else { Button { order(r.name) } label: { Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 36) }.buttonStyle(.borderless).disabled(sending != nil).accessibilityLabel("Zet \(r.name) in de winkelwagen") } }
                }
            } header: { Text("Weer bestellen") }
        }
        Section { NavigationLink { RegularsView() } label: { RowLabel("Vaste producten", systemImage: "star") }; NavigationLink { KitchenView() } label: { RowLabel("Recepten en weekmenu", systemImage: "fork.knife") } }
    }
    @ViewBuilder private var offers: some View {
        let mine = (Offer.matched(status.states, "boodschappenlijst") + Offer.matched(status.states, "vaste_zoektermen")).reduce(into: [Offer]()) { r, o in if !r.contains(where: { $0.id == o.id }) { r.append(o) } }
        Section {
            ForEach(mine.prefix(6)) { OfferRow(offer: $0) }
            NavigationLink { OffersView() } label: { RowLabel("Alle aanbiedingen", systemImage: "tag") }
        } header: { Text("In de aanbieding bij Albert Heijn") } footer: { Text("Picnic geeft zijn aanbiedingen niet door aan andere apps, dus die staan er niet bij.") }
    }
    private func order(_ name: String) {
        guard let client = services.homeAssistant, let list else { return }
        sending = name
        Task { defer { sending = nil }; do { try await client.service("todo", "add_item", data: ["entity_id": .string(list.id), "item": .string(name)]); try? await Task.sleep(for: .seconds(1)); await load() } catch { store.show("\(name) toevoegen", error) } }
    }
    private func add() {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isAdding, let client = services.homeAssistant, let list else { return }
        isAdding = true
        Task {
            defer { isAdding = false; isFocused = true }
            do {
                try await client.service("todo", "add_item", data: ["entity_id": .string(list.id), "item": .string(name)])
                text = ""
                try? await Task.sleep(for: .seconds(1))
                await load()
            } catch { store.show("\(name) toevoegen", error) }
        }
    }
    private func load() async {
        guard let client = services.homeAssistant, let list else { return }
        try? await client.service("homeassistant", "update_entity", entity: list.id)
        if let found = try? await client.items(list.id), !Task.isCancelled { items = found.filter { !$0.isDone }; hasLoaded = true; regularText = Regular.save(Regular.learn(Regular.load(regularText), items.map(\.summary))) }
        await status.loadHome(services)
    }
}

struct AnnounceView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage("announceSpeaker") private var chosen = ""
    @State private var text = ""
    @State private var isBusy = false
    @State private var sent = 0
    private let quick = ["Het eten is klaar", "Ik ben er bijna", "Kom je naar beneden?", "We gaan zo weg"]
    var body: some View {
        let speakers = HomePick.speaker(status.states)
        Form {
            Section {
                TextField("Wat wil je omroepen?", text: $text, axis: .vertical).lineLimit(2...5)
                if speakers.count > 1 { Picker("Op", selection: Binding(get: { speakers.contains { $0.id == chosen } ? chosen : speakers[0].id }, set: { chosen = $0 })) { ForEach(speakers) { Text(Self.name($0)).tag($0.id) } } }
                Button { Task { await send(text, speakers) } } label: { HStack { Text("Omroepen").fontWeight(.semibold); Spacer(); if isBusy { ProgressView() } } }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || isBusy || speakers.isEmpty)
            } footer: { Text(speakers.isEmpty && !status.states.isEmpty ? "Er is geen Echo gevonden in Home Assistant." : "Je Echo zegt dit meteen hardop.") }
            Section("Snel") { ForEach(quick, id: \.self) { q in Button(q) { Task { await send(q, speakers) } }.disabled(isBusy || speakers.isEmpty) } }
        }
        .pageTitle("Omroepen")
        .sensoryFeedback(.success, trigger: sent)
        .task(id: services.homeAssistantURL) { if status.states.isEmpty { await status.loadHome(services) } }
    }
    private static func name(_ s: HAState) -> String { s.name.replacingOccurrences(of: "(?i)\\s*(aankondigen|announce)$", with: "", options: .regularExpression) }
    private func send(_ words: String, _ speakers: [HAState]) async {
        guard let client = services.homeAssistant, let target = speakers.first(where: { $0.id == chosen }) ?? speakers.first else { return }
        isBusy = true
        defer { isBusy = false }
        do { try await client.service("notify", "send_message", data: ["entity_id": .string(target.id), "message": .string(words)]); if words == text { text = "" }; sent += 1 } catch { store.show("Omroepen", error) }
    }
}

// MARK: Voordeur

struct BellPicture: View {
    let photo: BellPhoto
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    var body: some View {
        Color.black.overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } else { ProgressView().tint(.white) } }.clipped()
            .task(id: photo.id) { image = await status.picture(photo, services) }
    }
}
struct BellPhotoView: View {
    let photo: BellPhoto
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    var body: some View {
        NavigationStack {
            ZStack { Color.black.ignoresSafeArea(); if let image { ZoomView(image: image, background: .black).ignoresSafeArea(edges: .bottom) } else { ProgressView().tint(.white) } }
                .navigationTitle(photo.date.dayAndClock).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { if let image { SavePhotoButton(image: image) } }
                }
                .toolbarColorScheme(.dark, for: .navigationBar).toolbarBackground(.black, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
        }
        .task { image = await status.picture(photo, services) }
    }
}
/// Zet een camerabeeld in de Foto's-app.
struct SavePhotoButton: View {
    let image: UIImage
    @State private var saver = PhotoSaver()
    var body: some View {
        Button { saver.save(image) } label: { Label("Bewaar in Foto's", systemImage: saver.isDone ? "checkmark" : "square.and.arrow.down") }
            .sensoryFeedback(.success, trigger: saver.isDone) { $1 }
            .alert("Bewaren lukt niet", isPresented: Binding(get: { saver.error != nil }, set: { if !$0 { saver.error = nil } })) { Button("OK") {} } message: { Text(saver.error ?? "") }
    }
}
@MainActor @Observable
final class PhotoSaver: NSObject {
    private(set) var isDone = false
    var error: String?
    func save(_ image: UIImage) { UIImageWriteToSavedPhotosAlbum(image, self, #selector(finished(_:error:context:)), nil) }
    @objc private func finished(_ image: UIImage, error: Error?, context: UnsafeMutableRawPointer?) {
        if error != nil { self.error = "Geef HomeHub toegang tot Foto's in de Instellingen van je iPhone." } else { isDone = true; Task { try? await Task.sleep(for: .seconds(3)); isDone = false } }
    }
}

struct DoorRows: View {
    let moments: [DoorLog.Moment]
    @State private var photo: BellPhoto?
    var body: some View {
        ForEach(moments) { m in
            Button { if let p = m.photo { photo = p } } label: {
                HStack(spacing: 13) {
                    if let p = m.photo { BellPicture(photo: p).frame(width: 74, height: 50).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
                    VStack(alignment: .leading, spacing: 2) { Text(m.title).fontWeight(.semibold); Text(m.date.dayAndClock).font(.system(size: 14)).foregroundStyle(Theme.muted).monospacedDigit() }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sheet(item: $photo) { BellPhotoView(photo: $0).lockable() }
        }
    }
}
struct DoorLogView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var hasLoaded = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !status.doorMoments.isEmpty { CardSection(footer: "Foto's van de deurbel blijven zeven dagen bewaard.") { DoorRows(moments: status.doorMoments) } }
                else if hasLoaded, status.states.isEmpty { ContentUnavailableView("Geen verbinding met Home Assistant", systemImage: "wifi.exclamationmark", description: Text("Trek het scherm omlaag om het opnieuw te proberen.")) }
                else if hasLoaded { ContentUnavailableView("Niets gebeurd", systemImage: "door.left.hand.closed", description: Text("De laatste zeven dagen heeft niemand aangebeld.")) } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
            }
            .padding(18)
        }
        .pageTitle("Voordeur")
        .refreshable { if status.states.isEmpty { await status.loadHome(services) }; await status.loadDoor(services) }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { if status.states.isEmpty { await status.loadHome(services) }; await status.loadDoor(services); hasLoaded = true }
    }
}
