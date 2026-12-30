import SwiftUI

private let nl = Locale(identifier: "nl_NL")

// MARK: Standen

/// Focus, gamen of een luie dag. Home Assistant houdt de stand vast en zet na afloop alles terug.
struct ModeView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var minutes = 90.0
    @State private var busy: String?
    private static let all: [(name: String, title: String, icon: String, text: String)] = [
        ("Focus", "Focus", "scope", "Je bureau helder, muziek zacht en geen meldingen."),
        ("Gamen", "Gamen", "gamecontroller.fill", "Sfeerlicht aan, downloads op pauze en na twee uur een seintje om te bewegen."),
        ("Luie dag", "Luie dag", "bed.double.fill", "Geen meldingen, geen licht en geen gordijn tot je echt wakker bent.")]
    static func current(_ states: [HAState]) -> String { states.first { $0.id == "input_select.homehub_stand" }?.state ?? "Gewoon" }
    var body: some View {
        let now = Self.current(status.states)
        List {
            if now != "Gewoon", let mode = Self.all.first(where: { $0.name == now }) {
                Section {
                    VStack(alignment: .leading, spacing: 8) { Label(mode.title, systemImage: mode.icon).font(.title2.weight(.bold)); Text(until.map { "Loopt tot \($0)" } ?? "Loopt tot je hem uitzet").foregroundStyle(Theme.muted) }.padding(.vertical, 6)
                    Button { set("Gewoon", 0) } label: { HStack { Text("Zet weer gewoon").fontWeight(.semibold); Spacer(); if busy != nil { ProgressView() } } }
                }
            }
            Section {
                ForEach(Self.all, id: \.name) { m in
                    Button { set(m.name, m.name == "Luie dag" ? 720 : Int(minutes)) } label: {
                        HStack(spacing: 13) { TileIcon(icon: m.icon, color: now == m.name ? Theme.accent : nil); VStack(alignment: .leading, spacing: 2) { Text(m.title).font(.body.weight(.semibold)); Text(m.text).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading) }; Spacer(); if busy == m.name { ProgressView() } }
                    }
                    .foregroundStyle(Color.primary)
                }
            } footer: { Text("De deurbel en een te warme server komen altijd door. Wat je miste, krijg je na afloop in één overzicht.") }
            Section { Picker("Hoe lang", selection: $minutes) { ForEach([30, 60, 90, 120, 180, 240], id: \.self) { m in Text(m < 60 ? "\(m) minuten" : m % 60 == 0 ? "\(m / 60) uur" : "\(m / 60),5 uur").tag(Double(m)) } } } footer: { Text("Geldt voor Focus en Gamen.") }
        }
        .disabled(busy != nil)
        .overlay { if !status.states.isEmpty, !status.states.contains(where: { $0.id == "input_select.homehub_stand" }) { ContentUnavailableView("Niet gevonden", systemImage: "house", description: Text("De standen staan niet in Home Assistant.")) } }
        .pageTitle("Standen")
        .task(id: services.homeAssistantURL) { await poll(every: 10) { await status.loadHome(services) } }
    }
    private var until: String? {
        guard let text = status.states.first(where: { $0.id == "input_datetime.homehub_stand_tot" })?.state else { return nil }
        let n = text.split { !$0.isNumber }.compactMap { Int($0) }
        guard n.count >= 5, let d = Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4])), d > Date() else { return nil }
        return Calendar.current.isDateInToday(d) ? d.clock : "\(Format.day(d).lowercased()) \(d.clock)"
    }
    private func set(_ name: String, _ minutes: Int) {
        guard let client = services.homeAssistant else { return }
        busy = name
        Task { defer { busy = nil }; do { try await client.service("script", "homehub_stand", data: ["stand": .string(name), "minuten": .number(Double(minutes))]); try? await Task.sleep(for: .seconds(1)); await status.loadHome(services) } catch { store.show("Standen", error) } }
    }
}

// MARK: Welterusten

struct GoodnightView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var work: [WorkDay] = []
    @State private var events: [AgendaItem] = []
    @State private var isBusy = false
    @State private var isDone = false
    private var tomorrow: Date { let c = Calendar.current; let now = Date(); return c.component(.hour, from: now) < 5 ? c.startOfDay(for: now) : c.date(byAdding: .day, value: 1, to: c.startOfDay(for: now)) ?? now }
    var body: some View {
        let on = HomePick.allOff(status.states), shift = work.first { Calendar.current.isDate($0.start, inSameDayAs: tomorrow) }
        List {
            Section("Morgen") {
                row(shift == nil ? "bed.double" : shift!.isHome ? "house" : "building.2", shift.map { "Je begint om \($0.start.clock)" } ?? "Je bent vrij", shift.map { "\($0.shift.rawValue), \($0.isHome ? "thuis" : "op kantoor")" } ?? "Of het rooster is er nog niet over uit")
                if let f = status.forecast.first(where: { f in Format.date(f.datetime).map { Calendar.current.isDate($0, inSameDayAs: tomorrow) } ?? false }) { row("cloud.sun", f.temperature.map { "Tot \(Int($0.rounded())) graden" } ?? "Het weer", (f.precipitation ?? 0) >= 0.5 ? "Er komt regen" : "Het blijft droog") }
                ForEach(events) { e in row("calendar", e.title, e.start?.clock ?? "Hele dag") }
                ForEach((Together.shared.state?.klusjes ?? []).filter { $0.op == Samen.text(tomorrow) }) { k in row("sparkles", k.naam, "Klusje") }
            }
            Section {
                Button { sleep() } label: { HStack { Spacer(); if isBusy { ProgressView().tint(.white) } else { Label(isDone ? "Slaap lekker" : "Welterusten", systemImage: isDone ? "checkmark" : "moon.stars.fill").font(.title3.weight(.bold)) }; Spacer() }.padding(.vertical, 12) }
                    .foregroundStyle(.white).listRowBackground(Theme.accent).disabled(isBusy || isDone)
            } footer: { Text(on.isEmpty ? "Het gordijn gaat dicht en de ledstrip bij je bed brandt nog zacht." : "Er staan nog \(on.count) dingen aan. Alles gaat uit, het gordijn gaat dicht en de ledstrip bij je bed brandt nog zacht.") }
            Section { NavigationLink { WakeView() } label: { RowLabel("Wekker", systemImage: "alarm") } }
        }
        .pageTitle("Welterusten")
        .sensoryFeedback(.success, trigger: isDone)
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") {
            if status.states.isEmpty { await status.loadHome(services) }
            await status.loadForecast(services)
            guard let home = services.homeAssistant, let end = Calendar.current.date(byAdding: .day, value: 1, to: tomorrow) else { return }
            if let r = HomePick.roster(status.states), let list = try? await home.work(r.id, from: tomorrow, to: end) { work = list }
            if let list = try? await home.agenda(now: tomorrow) { events = list.filter { e in !work.contains { $0.start == e.start } } }
        }
    }
    private func row(_ icon: String, _ title: String, _ detail: String) -> some View { HStack(spacing: 13) { TileIcon(icon: icon); VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)); Text(detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } } }
    private func sleep() {
        guard let client = services.homeAssistant else { return }
        isBusy = true
        Task { defer { isBusy = false }; do { try await client.service("script", "homehub_welterusten", data: [:]); withAnimation { isDone = true } } catch ServiceError.uncertain { withAnimation { isDone = true } } catch { store.show("Welterusten", error) } }
    }
}

// MARK: Wat het huis zelf doet

struct SelfRunView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var heals: Bool?
    private static let all: [(key: String, title: String, icon: String, text: String)] = [
        ("filmlicht", "Licht dimmen bij film of serie", "popcorn", "Start je iets in Jellyfin, dan gaan de lampen in de woonkamer die aan zijn naar 10%. Na pauze of einde gaan ze terug."),
        ("vertrekcheck", "Vertrekcheck", "figure.walk.departure", "Ga je weg en staat er nog iets aan, dan krijg je één melding met een knop om alles uit te zetten. Geef hiervoor de Home Assistant-app op je iPhone altijd toegang tot je locatie."),
        ("luiedag", "Luie dag voorstellen", "bed.double", "Op een vrije dag blijft het huis stil tot je opstaat."),
        ("dagverslag", "Dagverslag van de butler", "text.book.closed", "Om tien uur 's avonds hoor je wat het huis die dag deed.")]
    var body: some View {
        List {
            ForEach(Self.all, id: \.key) { item in
                let id = "input_boolean.homehub_\(item.key)"
                if let s = status.states.first(where: { $0.id == id }) {
                    Section { Toggle(isOn: Binding(get: { s.isOn }, set: { on in Task { do { try await services.homeAssistant?.service("input_boolean", on ? "turn_on" : "turn_off", entity: id); try? await Task.sleep(for: .milliseconds(300)); await status.loadHome(services) } catch { store.show(item.title, error) } } })) { RowLabel(item.title, systemImage: item.icon) } } footer: { Text(item.text) }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { heals ?? !(store.extra?.herstelUit ?? false) }, set: { on in heals = on; Task { do { try await store.order(on ? .heal : .noHeal) } catch { heals = nil; store.show("Zelfherstel", error) } } })) { RowLabel("Apps zelf weer starten", systemImage: "cross.case") }
            } footer: { Text("Valt een app op je server uit, dan start de server hem één keer opnieuw en krijg je bericht. Apps die jij zelf uitzet, blijven uit.") }
            Section { ExtraRow(extra: .habits); ExtraRow(extra: .report) }
        }
        .pageTitle("Wat het huis zelf doet")
        .task(id: services.homeAssistantURL) { if store.extra == nil { await store.loadExtra() }; await poll(every: 15) { await status.loadHome(services) } }
    }
}

// MARK: Gewoontes

struct HabitsView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage(Habit.skippedKey) private var skipped = ""
    @State private var habits: [Habit]?
    @State private var error: String?
    @State private var busy: String?
    @State private var asked: Habit?
    private var skip: Set<String> { Set(Box.read(skipped, [String]())) }
    var body: some View {
        let shown = (habits ?? []).filter { !skip.contains($0.id) }
        List {
            Section { Text("De app kijkt naar de laatste twee weken. Zet je een lamp bijna elke dag rond dezelfde tijd zelf aan of uit, dan staat dat hier. Er verandert pas iets als jij ja zegt.").foregroundStyle(Theme.muted) }
            ForEach(shown) { h in
                Section {
                    VStack(alignment: .leading, spacing: 4) { Text(h.text).font(.body.weight(.semibold)); Text("\(h.times) van de \(h.days) dagen").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                    HStack { Button("Doe dit voortaan zelf") { asked = h }.fontWeight(.semibold); Spacer(); if busy == h.id { ProgressView() } else { Button("Nee") { withAnimation { skipped = Box.text((skip.union([h.id])).sorted()) } }.foregroundStyle(Theme.muted) } }.buttonStyle(.borderless)
                }
            }
            if !skip.isEmpty { Section { Button("Toon ook wat ik heb weggeklikt") { skipped = "" } } }
        }
        .overlay {
            if let error { ContentUnavailableView("Laden lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) }
            else if habits == nil { ProgressView("Twee weken doorbladeren…") }
            else if shown.isEmpty { ContentUnavailableView("Geen vaste gewoontes", systemImage: "wand.and.stars", description: Text("Je bent onvoorspelbaar. Of je hebt alles al geregeld.")).padding(.top, 120) }
        }
        .pageTitle("Gewoontes")
        .confirmationDialog(asked.map { "\($0.name) voortaan elke dag om \($0.time) \($0.on ? "aan" : "uit")?" } ?? "", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), titleVisibility: .visible, presenting: asked) { h in Button("Ja, regel het") { make(h) } } message: { _ in Text("Dit wordt een automatisering in Home Assistant. Daar kun je hem ook weer weghalen.") }
        .refreshable { await load() }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { if status.states.isEmpty { await status.loadHome(services) }; await load() }
    }
    private func load() async {
        guard let client = services.homeAssistant, !status.states.isEmpty else { return }
        let lamps = status.states.filter { $0.isLamp && $0.attributes["is_hue_group"] == nil }
        do { habits = Habit.find(try await client.switched(lamps.map { ($0.id, $0.name) }, days: 14), days: 14); error = nil } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func make(_ h: Habit) {
        guard let client = services.homeAssistant else { return }
        busy = h.id
        Task { defer { busy = nil }; do { try await client.create(h); skipped = Box.text(skip.union([h.id]).sorted()); store.alert = AppAlert(title: "Geregeld", message: "\(h.text). Vanaf nu doe ik het.") } catch { store.show("Gewoontes", error) } }
    }
}
extension HomeAssistant {
    /// Wanneer lampen met de hand zijn geschakeld. Wat een automatisering of script deed, telt niet mee.
    func switched(_ lamps: [(id: String, name: String)], days: Int, now: Date = Date()) async throws -> [(entity: String, name: String, on: Bool, date: Date)] {
        guard !lamps.isEmpty else { return [] }
        let iso = ISO8601DateFormatter(), from = iso.string(from: now.addingTimeInterval(Double(-days) * 86400)), names = Dictionary(lamps.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let rows: [JSONValue] = try HTTP.decode(name, try await call("/logbook/\(HTTP.encode(from))?entity=\(HTTP.encode(lamps.map(\.id).joined(separator: ",")))&end_time=\(HTTP.encode(iso.string(from: now)))", timeout: 90))
        return rows.compactMap { r in
            guard let id = r["entity_id"]?.text, let state = r["state"]?.text, ["on", "off"].contains(state), let date = r["when"]?.text.flatMap(Format.date), !["automation_triggered", "script_started"].contains(r["context_event_type"]?.text ?? ""), !["automation", "script"].contains(r["context_domain"]?.text ?? "") else { return nil }
            return (id, names[id] ?? id, state == "on", date)
        }
    }
    func create(_ habit: Habit) async throws { _ = try await call("/config/automation/config/homehub_gewoonte_\(Int(Date().timeIntervalSince1970))", body: habit.automation, post: true) }
}

// MARK: Zelfbouwkastje

struct BoxView: View {
    @State private var copied = false
    private static let parts: [(String, String)] = [("ESP32-ontwikkelbord (30 pinnen, USB-C)", "€ 6 tot 10"), ("Schermpje 1,3 inch OLED, SH1106, I2C, 4 pinnen", "€ 5 tot 8"), ("4 drukknoppen 12 mm met gekleurde doppen", "€ 2 tot 4"), ("Dupont-draadjes, vrouw naar vrouw", "€ 2 tot 4"), ("Kastje van ongeveer 10 bij 7 cm, of een lege lasdoos", "€ 3 tot 6"), ("USB-C-kabel en oplader", "Ligt vast nog ergens")]
    private static let steps = ["Installeer in Home Assistant de app ESPHome (Instellingen, Apps, App installeren).", "Maak daar een nieuw apparaat met de naam homehub-kastje en sla de eerste stappen over. Zet je wifi bij Secrets.", "Vul in de configuratie bij trein de naam van je eigen treinsensor in, of haal dat stukje weg.", "Plak de configuratie hieronder in het apparaat. De sleutel die ESPHome zelf had gemaakt laat je staan.", "Sluit de ESP32 met de USB-kabel aan op je Mac en kies Install, Plug into this computer.", "Verbind het schermpje: GND op GND, VCC op 3V3, SDA op 21, SCL op 22.", "Verbind elke knop met GND en met 25, 26, 27 en 33. Welke kant van de knop maakt niet uit.", "Home Assistant vindt het kastje vanzelf. Kies Toevoegen, en zet bij het apparaat aan dat het acties mag uitvoeren.", "Schroef het dicht, plak er een label op en doe alsof het gekocht is."]
    var body: some View {
        List {
            Section { Text("Een kastje met vier knoppen en een schermpje. Het toont de tijd, de eerstvolgende trein en de temperatuur. De knoppen doen Focus, Gamen, Alles uit en Welterusten.") } footer: { Text("Solderen hoeft niet als je knoppen en bord met pinnetjes koopt.") }
            Section { ForEach(Self.parts, id: \.0) { LabeledContent($0.0, value: $0.1) } } header: { Text("Bestellijst") } footer: { Text("Ongeveer € 20 tot 30 in totaal. De prijzen zijn een schatting. Zet het gerust eerst op je afkoellijst.") }
            Section("Zo bouw je het") { ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, s in HStack(alignment: .top, spacing: 13) { Text("\(i + 1)").font(.headline).foregroundStyle(.white).frame(width: 30, height: 30).background(Theme.accent, in: Circle()); Text(s) } } }
            Section {
                Button(copied ? "Gekopieerd" : "Kopieer de configuratie", systemImage: copied ? "checkmark" : "doc.on.doc") { UIPasteboard.general.string = Self.config; withAnimation { copied = true } }
                ShareLink(item: Self.config) { Label("Stuur naar je Mac", systemImage: "square.and.arrow.up") }
                Text(Self.config).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            } header: { Text("Configuratie voor ESPHome") }
        }
        .pageTitle("Zelfbouwkastje")
    }
    static let config = #"""
esphome:
  name: homehub-kastje
  friendly_name: HomeHub kastje

esp32:
  board: esp32dev
  framework:
    type: esp-idf

logger:
api:
ota:
  - platform: esphome
wifi:
  ssid: !secret wifi_ssid
  password: !secret wifi_password

i2c:
  sda: 21
  scl: 22

time:
  - platform: homeassistant
    id: klok

sensor:
  - platform: homeassistant
    id: temperatuur
    entity_id: weather.forecast_thuis
    attribute: temperature

text_sensor:
  - platform: homeassistant
    id: stand
    entity_id: input_select.homehub_stand
  - platform: homeassistant
    id: trein
    entity_id: sensor.VUL_HIER_JE_TREIN_IN

font:
  - file: "gfonts://Inter@700"
    id: groot
    size: 28
  - file: "gfonts://Inter"
    id: klein
    size: 12

display:
  - platform: ssd1306_i2c
    model: "SH1106 128x64"
    address: 0x3C
    lambda: |-
      it.strftime(0, 0, id(groot), "%H:%M", id(klok).now());
      if (id(temperatuur).has_state()) it.printf(127, 8, id(klein), TextAlign::TOP_RIGHT, "%.0f°", id(temperatuur).state);
      if (id(trein).has_state()) it.printf(0, 34, id(klein), "Trein %s", id(trein).state.c_str());
      if (id(stand).has_state()) it.printf(0, 50, id(klein), "Stand: %s", id(stand).state.c_str());

binary_sensor:
  - platform: gpio
    name: Knop focus
    pin: { number: 25, mode: INPUT_PULLUP, inverted: true }
    filters: [ delayed_on: 20ms ]
    on_press:
      - homeassistant.action:
          action: script.homehub_stand
          data: { stand: Focus, minuten: "90" }
  - platform: gpio
    name: Knop gamen
    pin: { number: 26, mode: INPUT_PULLUP, inverted: true }
    filters: [ delayed_on: 20ms ]
    on_press:
      - homeassistant.action:
          action: script.homehub_stand
          data: { stand: Gamen, minuten: "120" }
  - platform: gpio
    name: Knop alles uit
    pin: { number: 27, mode: INPUT_PULLUP, inverted: true }
    filters: [ delayed_on: 20ms ]
    on_press:
      - homeassistant.action:
          action: script.homehub_alles_uit
  - platform: gpio
    name: Knop welterusten
    pin: { number: 33, mode: INPUT_PULLUP, inverted: true }
    filters: [ delayed_on: 20ms ]
    on_press:
      - homeassistant.action:
          action: script.homehub_welterusten
"""#
}
