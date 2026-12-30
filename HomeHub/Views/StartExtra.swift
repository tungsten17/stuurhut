import Charts
import SwiftUI

// MARK: Gemiste bel en ochtend

/// Er is aangebeld terwijl de deur dicht bleef.
struct MissedRing: View {
    @Environment(HomeStatus.self) private var status
    @Environment(Router.self) private var router
    @AppStorage("doorSeen") private var seen = 0.0
    @State private var photo: BellPhoto?
    var body: some View {
        if let ring = DoorLog.missed(status.rings, seen: Date(timeIntervalSince1970: seen)) {
            HStack(spacing: 13) {
                if let p = ring.photo { Button { photo = p } label: { BellPicture(photo: p).frame(width: 92, height: 64).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)) }.accessibilityLabel("Bekijk de foto") } else { TileIcon(icon: "bell.and.waves.left.and.right") }
                VStack(alignment: .leading, spacing: 2) { Text("Gemist: \(ring.date.clock)").font(.body.weight(.semibold)); Text("Er is aangebeld").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                Spacer(minLength: 0)
                Button { withAnimation { seen = Date().timeIntervalSince1970 } } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 40, height: 40).contentShape(Rectangle()) }.accessibilityLabel("Gezien")
            }
            .buttonStyle(.plain).padding(.leading, 13).padding(.vertical, 11).padding(.trailing, 5).card(highlighted: true)
            .sheet(item: $photo) { BellPhotoView(photo: $0).lockable() }
        }
    }
}

/// Alles voor vandaag in een paar regels. Alleen 's ochtends.
struct MorningPanel: View {
    @Environment(HomeStatus.self) private var status
    @Environment(Router.self) private var router
    @AppStorage("ownerName") private var owner = ""
    @AppStorage("startLayout") private var layoutText = ""
    private struct Row: Identifiable { let icon, title, detail: String; var id: String { title } }
    private static var hour: Int {
        #if DEBUG
        if let h = ProcessInfo.processInfo.environment["HOMEHUB_HOUR"].flatMap({ Int($0) }) { return h }
        #endif
        return Calendar.current.component(.hour, from: Date())
    }

    private var rows: [Row] {
        let states = status.states
        func find(_ id: String) -> HAState? { states.first { $0.id == id } }
        var all: [Row] = []
        if let w = HomePick.weather(states) {
            let look = HomePick.weatherText(w.state), today = status.forecast.first { f in Format.date(f.datetime).map { Calendar.current.isDateInToday($0) } ?? false } ?? status.forecast.first
            var facts = [look.text.capitalizedFirst]
            if let high = today?.temperature { facts.append("vandaag tot \(Int(high.rounded()))°") }
            if let rain = today?.precipitation, rain >= 0.5 { facts.append("\(String(format: "%.0f", max(rain, 1))) mm regen verwacht") } else if let p = today?.precipitation_probability, p >= 40 { facts.append("\(Int(p))% kans op regen") }
            all.append(Row(icon: look.icon, title: w.number("temperature").map { "Het is \(Int($0.rounded()))°" } ?? "Het weer", detail: facts.joined(separator: ", ")))
        }
        let shift = status.agenda.first { i in ["dienst", "werk", "kantoor", "shift", "vroeg", "laat", "thuiswerk"].contains(where: i.title.lowercased().contains) }
        if let shift { all.append(Row(icon: "briefcase", title: shift.title, detail: shift.start.map { s in s.clock + (shift.end.map { " tot \($0.clock)" } ?? "") } ?? "Hele dag")) }
        // Tot tien uur staat de trein al bij Vertrekken, tenzij je dat hebt verborgen.
        let hasTravel = Self.hour < 10 && !StartLayout.load(layoutText).hidden.contains(.travel)
        if !hasTravel, find("binary_sensor.kantoordienst_vanochtend")?.isOn == true || shift?.title.lowercased().contains("kantoor") == true, let train = states.first(where: { $0.entity_id.hasSuffix("woon_werk_vertrek") }), let time = train.attributes["departure_time_actual"]?.text ?? train.attributes["departure_time_planned"]?.text {
            let late = train.attributes["departure_time_planned"]?.text.map { $0 != time } ?? false
            all.append(Row(icon: "tram", title: "Trein om \(time)", detail: [late ? "vertraagd" : "op tijd", train.attributes["departure_platform_actual"]?.text.map { "spoor \($0)" }, train.attributes["next"]?.text.map { "daarna \($0)" }].compactMap { $0 }.joined(separator: ", ").capitalizedFirst))
        }
        let parcels = status.parcels.filter { !$0.isDelivered && ($0.from.map { Calendar.current.isDateInToday($0) } ?? false) }
        if !parcels.isEmpty { all.append(Row(icon: "shippingbox", title: parcels.count == 1 ? "1 pakket vandaag" : "\(parcels.count) pakketten vandaag", detail: Array(Set(parcels.map(\.carrier))).sorted().joined(separator: ", "))) }
        for item in status.agenda where ["jarig", "verjaardag", "birthday"].contains(where: item.title.lowercased().contains) { all.append(Row(icon: "gift", title: item.title, detail: "Vergeet niet te feliciteren")) }
        return all
    }
    var body: some View {
        let hour = Self.hour, rows = rows
        if (5..<12).contains(hour) && !rows.isEmpty {
            CardSection("Je ochtend") {
                Button { router.extra = .paper } label: { HStack(spacing: 13) { TileIcon(icon: "newspaper"); VStack(alignment: .leading, spacing: 2) { Text("Ochtendblad").font(.body.weight(.semibold)); Text("Nieuws, en dan mag de telefoon weg").font(.system(size: 14)).foregroundStyle(Theme.muted) } } }
                ForEach(rows) { r in HStack(spacing: 13) { TileIcon(icon: r.icon); VStack(alignment: .leading, spacing: 2) { Text(r.title).font(.body.weight(.semibold)).lineLimit(2); Text(r.detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } }.accessibilityElement(children: .combine) }
            }
        }
    }
}

// MARK: Verder kijken

struct WatchingPanel: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var items: [Jellyfin.ResumeItem] = []
    @State private var web: WebTarget?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !items.isEmpty {
                PanelTitle("Verder kijken")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 13) {
                        ForEach(items) { item in
                            Button { if let url = services.jellyfin(store)?.page(item) { web = WebTarget(title: store.containers.first(where: Service.jellyfin.matches)?.name ?? "jellyfin", url: url) } } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Poster(url: services.jellyfin(store)?.picture(item), title: item.title).frame(width: 108)
                                    ThinBar(fraction: item.fraction, color: Theme.barBlue)
                                    Text(item.title).font(.caption.weight(.semibold)).lineLimit(1)
                                    Text(item.detail).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                                }
                                .frame(width: 108)
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .navigationDestination(item: $web) { WebScreen(target: $0) }
        .task(id: services.baseURL(.jellyfin, store)) { await poll(every: 300) { if let list = try? await services.jellyfin(store)?.resume(), !Task.isCancelled { items = list } } }
    }
}

// MARK: Terugzetten

/// Een balkje onderin waarmee je de laatste actie terugdraait.
struct UndoBar: View {
    let text: String
    let undo: () -> Void
    var body: some View {
        HStack(spacing: 14) { Text(text).font(.system(size: 15, weight: .medium)).lineLimit(1); Spacer(minLength: 0); Button("Zet terug", action: undo).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.tint) }
            .padding(.horizontal, 18).frame(height: 50).glass(Capsule()).transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: Stroom per dag

struct PowerDays: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @AppStorage("energyPrice") private var price = 0.0
    @State private var use: PowerUse?
    @State private var text = ""
    @FocusState private var isTyping: Bool
    @ViewBuilder var body: some View {
        if let use {
                Section {
                    row("Vandaag", use.today); row("Gisteren", use.yesterday); row("Deze maand", use.month)
                } header: { Text("Verbruik") } footer: { Text("Vandaag telt tot het laatste hele uur. " + (price > 0 ? "Zonder vaste kosten van je leverancier." : "Vul hieronder je prijs in, dan zie je ook wat het kost.")) }
                if use.days.count > 1 {
                    Section("Per dag") { DayBars(days: Array(use.days.suffix(31))).frame(height: 150).padding(.vertical, 8) }
                }
        }
            Section {
                HStack { Text("Prijs per kWh"); Spacer(); Text("€"); TextField("0,28", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80).focused($isTyping).toolbar { if isTyping { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Gereed") { isTyping = false } } } } }
            } footer: { Text("Deze staat op je energierekening of in je contract, inclusief belasting.") }
        .onAppear { if price > 0 { text = String(format: "%.4f", price).replacingOccurrences(of: "0{1,2}$", with: "", options: .regularExpression).replacingOccurrences(of: ".", with: ",") } }
        .onChange(of: text) { _, new in price = PowerUse.price(new) ?? 0 }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(HomePick.meter(status.states)?.id ?? "")") {
            guard let id = HomePick.meter(status.states)?.id else { return }
            await poll(every: 300) {
                let start = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date(), week = Calendar.current.startOfDay(for: Date().addingTimeInterval(-14 * 86400))
                if let points = try? await services.homeAssistant?.statistics([id], since: min(start, week), period: "day", kind: "change")[id], !Task.isCancelled { use = PowerUse(points) }
            }
        }
    }
    private func row(_ title: String, _ kwh: Double) -> some View {
        LabeledContent(title) { HStack(spacing: 12) { Text("\(kwh.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "nl_NL")))) kWh"); if price > 0 { Text(PowerUse.money(kwh, price)).fontWeight(.semibold).foregroundStyle(.primary) } }.monospacedDigit() }
    }
}

struct DayBars: View {
    let days: [StatPoint]
    var body: some View {
        Chart(days) { d in BarMark(x: .value("Dag", d.date, unit: .day), y: .value("kWh", max(d.value, 0))).foregroundStyle(Calendar.current.isDateInToday(d.date) ? Theme.warm : Theme.barBlue).cornerRadius(4) }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: days.count > 14 ? 7 : 3)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true) } }
            .chartXScale(range: .plotDimension(startPadding: 6, endPadding: 22))
            .environment(\.locale, Locale(identifier: "nl_NL"))
    }
}
