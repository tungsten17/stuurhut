import Charts
import EventKit
import SwiftUI

extension Shift {
    var color: Color {
        switch self {
        case .balie: return Color(uiColor: Theme.hex("3D7BFF"))
        case .phone: return Color(uiColor: Theme.hex("1FA97A"))
        case .serviceNow: return Color(uiColor: Theme.hex("9A6BFF"))
        case .watch: return Color(uiColor: Theme.hex("E0592A"))
        case .other: return Color(uiColor: Theme.hex("5E6E9E"))
        }
    }
    var short: String { self == .phone ? "Tel." : self == .serviceNow ? "SNow" : rawValue }
}
private let dutch = Locale(identifier: "nl_NL")

// MARK: Rooster

struct RosterView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var work: [WorkDay] = []
    @State private var published: Date?
    @State private var chosen: Date?
    @State private var hasLoaded = false
    private var calendar: Calendar { .current }
    private var roster: RosterMonth { RosterMonth(month, work, published: published) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let next = work.first(where: { $0.end > Date() }) { nextCard(next) }
                grid
                legend
                totals
                if hasLoaded, HomePick.roster(status.states) == nil { Text("Er is geen roosteragenda gevonden in Home Assistant.").foregroundStyle(Theme.muted) }
            }
            .padding(18)
        }
        .pageTitle("Rooster")
        .refreshable { await load() }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(month.timeIntervalSince1970)\(HomePick.roster(status.states)?.id ?? "")") { await load() }
    }
    private func nextCard(_ w: WorkDay) -> some View {
        HStack(spacing: 14) {
            TileIcon(icon: w.isHome ? "house" : "building.2", color: w.shift.color)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.start < Date() ? "Je werkt nu" : "Volgende dienst").font(.system(size: 14)).foregroundStyle(Theme.muted)
                Text("\(Format.day(w.start)), \(w.shift.rawValue)").font(.title3.weight(.semibold))
                Text("\(w.start.clock)–\(w.end.clock), \(w.isHome ? "thuis" : "op kantoor")").font(.system(size: 15)).foregroundStyle(Theme.muted).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(15).card(highlighted: true)
    }
    private var grid: some View {
        let r = roster
        return VStack(spacing: 12) {
            HStack {
                step(-1, "Vorige maand", "chevron.left")
                Spacer()
                Text(month.formatted(Date.FormatStyle(locale: dutch).month(.wide).year()).capitalizedFirst).font(.title3.weight(.semibold))
                Spacer()
                step(1, "Volgende maand", "chevron.right")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(["ma", "di", "wo", "do", "vr", "za", "zo"], id: \.self) { Text($0).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted) }
                ForEach(0..<r.blanks, id: \.self) { _ in Color.clear.frame(height: 56) }
                ForEach(r.days) { cell($0) }
            }
            if let day = r.days.first(where: { $0.date == chosen }) { Text(sentence(day)).font(.system(size: 15)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2) }
        }
        .padding(14).card()
    }
    private func step(_ n: Int, _ label: String, _ icon: String) -> some View {
        Button { withAnimation(.snappy) { month = calendar.date(byAdding: .month, value: n, to: month) ?? month; chosen = nil } } label: { Image(systemName: icon).font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(label)
    }
    private func cell(_ d: RosterMonth.Day) -> some View {
        let isToday = calendar.isDateInToday(d.date), shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        var work: WorkDay?
        if case .work(let w) = d.kind { work = w }
        return Button { chosen = chosen == d.date ? nil : d.date } label: {
            VStack(spacing: 3) {
                HStack(spacing: 2) {
                    Text("\(calendar.component(.day, from: d.date))").font(.system(size: 15, weight: isToday ? .bold : .medium)).monospacedDigit()
                    if work?.isHome == true { Image(systemName: "house.fill").font(.system(size: 8)) }
                }
                Text(work?.shift.short ?? (d.kind == .free ? "Vrij" : " ")).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(work == nil ? (d.kind == .free ? Color.primary.opacity(0.75) : Theme.muted.opacity(0.7)) : .white)
            .frame(maxWidth: .infinity).frame(height: 56)
            .background { if let work { shape.fill(work.shift.color) } else if d.kind == .free { shape.fill(Color.primary.opacity(0.06)) } }
            .overlay { if isToday { shape.strokeBorder(Theme.warm, lineWidth: 2.5) } else if chosen == d.date { shape.strokeBorder(Color.primary.opacity(0.6), lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(sentence(d))
    }
    private func sentence(_ d: RosterMonth.Day) -> String {
        let day = d.date.formatted(Date.FormatStyle(locale: dutch).weekday(.wide).day().month(.wide)).capitalizedFirst
        switch d.kind {
        case .work(let w): return "\(day): \(w.shift.rawValue), \(w.start.clock)–\(w.end.clock), \(w.isHome ? "thuis" : "op kantoor")"
        case .free: return "\(day): vrij"
        case .unknown: return "\(day): nog niet bekend"
        }
    }
    private var legend: some View {
        let used = Shift.allCases.filter { k in roster.count { $0.shift == k } > 0 }
        return HStack(spacing: 14) {
            ForEach(used, id: \.self) { k in HStack(spacing: 6) { Circle().fill(k.color).frame(width: 9, height: 9); Text(k.rawValue) } }
            HStack(spacing: 5) { Image(systemName: "house.fill").font(.system(size: 10)); Text("Thuis") }
        }
        .font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
    }
    @ViewBuilder private var totals: some View {
        let r = roster, all = r.count { _ in true }, home = r.count(\.isHome)
        if all > 0 {
            CardSection("Deze maand", footer: "Dagen zonder tekst staan nog niet op het rooster.") {
                LabeledContent("Werkdagen", value: "\(all)")
                LabeledContent("Op kantoor", value: "\(all - home)")
                LabeledContent("Thuis", value: "\(home)")
                LabeledContent("Lange dagen", value: "\(r.count(\.isLong))")
            }
        }
    }
    private func load() async {
        if status.states.isEmpty { await status.loadHome(services) }
        guard let client = services.homeAssistant, let id = HomePick.roster(status.states)?.id else { hasLoaded = !status.states.isEmpty; return }
        let now = Date(), from = min(month, calendar.startOfDay(for: now)), end = calendar.date(byAdding: .month, value: 1, to: month) ?? now
        if let list = try? await client.work(id, from: from, to: max(end, now.addingTimeInterval(150 * 86400))), !Task.isCancelled {
            work = list
            published = max(list.last?.start ?? now, calendar.startOfDay(for: now))
        }
        hasLoaded = true
    }
}

// MARK: Vertrekken

@MainActor @Observable
final class TravelInfo {
    var rain: [RainPoint] = []
    var today: WorkDay?
    func loadRain(_ status: HomeStatus) async { if let list = try? await Rain.load(status.states.first { $0.id == "zone.home" }), !Task.isCancelled, !list.isEmpty { rain = list } }
    func loadToday(_ status: HomeStatus, _ services: ServicesStore) async {
        guard let client = services.homeAssistant, let id = HomePick.roster(status.states)?.id else { return }
        let start = Calendar.current.startOfDay(for: Date())
        if let list = try? await client.work(id, from: start, to: start.addingTimeInterval(86400)), !Task.isCancelled { today = list.first }
    }
}
struct DepartureRow: View {
    let departure: Departure
    let rain: [RainPoint]
    let now: Date
    var body: some View {
        let d = departure, m = d.minutes(now), wet = Rain.at(d.time, rain)
        HStack(spacing: 13) {
            TileIcon(icon: d.isTrain ? "tram" : "bus", color: d.isTrain ? Color(uiColor: Theme.hex("1F4FD8")) : Color(uiColor: Theme.hex("C98A00")))
            VStack(alignment: .leading, spacing: 2) {
                Text(d.goal.isEmpty ? d.line : "\(d.line) naar \(d.goal)").font(.body.weight(.semibold)).lineLimit(2)
                HStack(spacing: 6) {
                    Text(d.time.clock).monospacedDigit()
                    if d.delay > 0 { Text("+\(d.delay) min").foregroundStyle(Theme.warm).fontWeight(.semibold) } else { Text("op tijd") }
                    if let p = d.platform { Text("· spoor \(p)") }
                }
                .font(.system(size: 14)).foregroundStyle(Theme.muted)
                if let note = d.note { Text(note).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.warm) }
                if let wet, wet >= 0.1 { Label("\(Rain.word(wet)) als je gaat", systemImage: "umbrella").font(.system(size: 14)).foregroundStyle(Theme.barBlue) }
            }
            Spacer(minLength: 4)
            VStack(spacing: 0) { Text(m <= 0 ? "nu" : "\(m)").font(.system(size: 24, weight: .semibold)).monospacedDigit(); if m > 0 { Text("min").font(.system(size: 12)).foregroundStyle(Theme.muted) } }
        }
        .accessibilityElement(children: .combine)
    }
}
struct TroubleRow: View {
    let trouble: ServerExtra.Trouble
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button { if let link = trouble.link { openURL(link) } } label: {
            HStack(alignment: .top, spacing: 13) {
                TileIcon(icon: "exclamationmark.triangle", color: trouble.mijn == true ? Color(uiColor: Theme.hex("C2521B")) : nil)
                VStack(alignment: .leading, spacing: 3) { Text(trouble.titel).font(.body.weight(.semibold)); Text(trouble.tekst ?? trouble.kort ?? "").font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(6) }.multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
struct TravelView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var info = TravelInfo()
    @State private var showsAll = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { time in
            let now = time.date, train = Departure.train(status.states, now: now), lines = Departure.lines(status.states, now: now), troubles = store.extra?.storing ?? []
            let mine = troubles.filter { $0.mijn == true }, others = troubles.filter { $0.mijn != true }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !mine.isEmpty { CardSection("Op jouw route") { ForEach(mine) { TroubleRow(trouble: $0) } } }
                    if !train.isEmpty { CardSection("Trein") { ForEach(train) { DepartureRow(departure: $0, rain: info.rain, now: now) } } }
                    ForEach(lines, id: \.title) { l in CardSection(l.stop.isEmpty ? l.title : "\(l.title.prefix { $0 != " " }) \(l.all.first?.line.split(separator: " ").last ?? "") vanaf \(l.stop)") { ForEach(l.all.prefix(3)) { DepartureRow(departure: $0, rain: info.rain, now: now) } } }
                    if train.isEmpty && lines.isEmpty { if status.states.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 50) } else { ContentUnavailableView("Geen vertrektijden", systemImage: "tram", description: Text("Er rijdt nu niets, of Home Assistant krijgt geen gegevens.")) } }
                    rain(now)
                    if mine.isEmpty && !others.isEmpty {
                        CardSection("Verder op het spoor", footer: "Dit raakt je eigen route niet.") {
                            ForEach(showsAll ? others : Array(others.prefix(2))) { TroubleRow(trouble: $0) }
                            if others.count > 2 { Button(showsAll ? "Toon minder" : "Toon alle \(others.count)") { withAnimation { showsAll.toggle() } }.foregroundStyle(Theme.tint) }
                        }
                    }
                }
                .padding(18)
            }
        }
        .pageTitle("Vertrekken")
        .refreshable { await status.loadHome(services); await info.loadRain(status); await store.loadExtra() }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { await poll(every: 240) { if status.states.isEmpty { await status.loadHome(services) }; await info.loadRain(status) } }
        .task(id: services.homeAssistantURL) { await poll(every: 20) { await status.loadHome(services) } }
    }
    @ViewBuilder private func rain(_ now: Date) -> some View {
        if !info.rain.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PanelTitle("Regen")
                VStack(alignment: .leading, spacing: 12) {
                    Text(Rain.text(info.rain, now: now)).font(.body.weight(.semibold))
                    if info.rain.contains(where: { $0.amount >= 0.1 }) {
                        Chart(info.rain) { p in BarMark(x: .value("Tijd", p.date), y: .value("Regen", min(p.amount, 8)), width: 8).foregroundStyle(Theme.barBlue).cornerRadius(3) }
                            .chartYAxis(.hidden).chartYScale(domain: 0...max(info.rain.map { min($0.amount, 8) }.max() ?? 1, 1.5))
                            .chartXAxis { AxisMarks(values: .stride(by: .minute, count: 30)) { _ in AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()) } }
                            .environment(\.locale, dutch).frame(height: 96)
                    }
                    Text("Van Buienradar").font(.footnote).foregroundStyle(Theme.muted)
                }
                .padding(15).frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }
}
/// Op Start, alleen op kantoordagen rond de tijd dat je reist.
struct TravelPanel: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var info = TravelInfo()
    private var hour: Int {
        #if DEBUG
        if let h = ProcessInfo.processInfo.environment["HOMEHUB_HOUR"].flatMap({ Int($0) }) { return h }
        #endif
        return Calendar.current.component(.hour, from: Date())
    }
    private var isTime: Bool { (5..<10).contains(hour) || (15..<19).contains(hour) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let today = info.today, !today.isHome, isTime {
                TimelineView(.periodic(from: .now, by: 20)) { time in
                    let all = Departure.train(status.states, now: time.date).prefix(1) + Departure.lines(status.states, now: time.date).compactMap(\.all.first)
                    if !all.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) { PanelTitle("Vertrekken"); Spacer(); Button("Meer") { router.extra = .travel }.font(.system(size: 15)) }
                            CardSection {
                                ForEach((store.extra?.storing ?? []).filter { $0.mijn == true }) { TroubleRow(trouble: $0) }
                                ForEach(all) { d in Button { router.extra = .travel } label: { DepartureRow(departure: d, rain: info.rain, now: time.date) } }
                            }
                        }
                    }
                }
            }
        }
        // Is er niets te tonen, dan mag er ook geen lege ruimte overblijven.
        .padding(.bottom, info.today?.isHome == false && isTime ? 0 : -22)
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(status.states.isEmpty)") { await poll(every: 600) { await info.loadToday(status, services); if info.today?.isHome == false && isTime { await info.loadRain(status) } } }
    }
}

// MARK: 112

struct AlarmsView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(\.openURL) private var openURL
    @AppStorage("alarmsOnlyUrgent") private var onlyUrgent = false
    var body: some View {
        let all = Alarm.all(status.states).filter { !onlyUrgent || $0.isUrgent }, national = Alarm.national(status.states)
        List {
            if national?.isOn == true { Section { Label("Er is een NL-Alert voor jouw plek. Kijk op je telefoon of op nl-alert.nl.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm).font(.headline) } }
            Section { Toggle("Alleen spoed", isOn: $onlyUrgent) }
            Section {
                ForEach(all) { a in
                    Button { if let link = a.link { openURL(link) } } label: {
                        HStack(spacing: 13) {
                            TileIcon(icon: a.icon, color: a.isUrgent ? Color(uiColor: Theme.hex("B3261E")) : nil)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.text).font(.body.weight(.semibold)).lineLimit(3)
                                Text([a.date.dayAndClock, a.place, a.distance.map { String(format: "%.1f km", $0).replacingOccurrences(of: ".", with: ",") }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 14)).foregroundStyle(Theme.muted)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: { if !all.isEmpty { Text("Openbare meldingen van 112hier.nl. Rood is spoed. Tik voor meer informatie.") } }
        }
        .overlay { if all.isEmpty { if status.states.isEmpty { ProgressView() } else { ContentUnavailableView("Geen meldingen", systemImage: "checkmark.shield", description: Text("Er is niets gemeld in je gemeente.")) } } }
        .pageTitle("112-meldingen")
        .refreshable { await status.loadHome(services) }
        .task(id: services.homeAssistantURL) { await poll(every: 45) { await status.loadHome(services) } }
    }
}

// MARK: Post en verzonden

struct LetterPicture: View {
    let letter: Letter
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()
    var body: some View {
        ZStack { Theme.accent.opacity(0.14); if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView() } }
            .task(id: services.homeAssistantURL) {
                if let hit = Self.cache.object(forKey: letter.id as NSString) { image = hit; return }
                if let data = try? await services.homeAssistant?.image(letter.id), let new = UIImage(data: data) { Self.cache.setObject(new, forKey: letter.id as NSString); image = new }
            }
            .accessibilityLabel("Foto van de envelop, \(letter.title)")
    }
}
struct MailSection: View {
    @Environment(HomeStatus.self) private var status
    @State private var open: Letter?
    var body: some View {
        let letters = Letter.all(status.states)
        if !letters.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PanelTitle("Post")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(letters) { l in
                            Button { open = l } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    LetterPicture(letter: l).frame(width: 190, height: 128).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    HStack(spacing: 6) { if l.isUnread { Circle().fill(Theme.warm).frame(width: 8, height: 8) }; Text(l.title.capitalizedFirst).font(.system(size: 14, weight: .semibold)) }
                                }
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
                .scrollClipDisabled()
            }
            .sheet(item: $open) { LetterView(letter: $0).lockable() }
        }
    }
}
struct LetterView: View {
    let letter: Letter
    @Environment(\.dismiss) private var dismiss
    @State private var scale = 1.0
    @GestureState private var pinch = 1.0
    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) { LetterPicture(letter: letter).frame(width: UIScreen.main.bounds.width * scale * pinch, height: UIScreen.main.bounds.width * 0.75 * scale * pinch) }
                .defaultScrollAnchor(.center)
                .gesture(MagnifyGesture().updating($pinch) { v, s, _ in s = v.magnification }.onEnded { scale = min(max(scale * $0.magnification, 1), 5) })
                .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2.5 } }
                .pageTitle("Post van \(letter.title)").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
        }
    }
}
struct SentSection: View {
    @AppStorage(ParcelNotes.key) private var notesText = ""
    @State private var renaming: ParcelName?
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @Environment(\.openURL) private var openURL
    @State private var showsDone = false
    var body: some View {
        let all = ParcelNotes.read(notesText).apply(Sent.all(status.states)), open = all.filter { !$0.isDelivered }, done = all.filter(\.isDelivered)
        if !all.isEmpty {
            CardSection("Verstuurd en retour") {
                ForEach(showsDone ? all : open) { p in
                    Button { if let link = p.link { openURL(link) } } label: {
                        HStack(spacing: 13) {
                            TileIcon(icon: p.isDelivered ? "checkmark" : p.isReturn ? "arrow.uturn.backward" : "paperplane", color: p.isDelivered ? Color(red: 0.09, green: 0.5, blue: 0.35) : nil)
                            VStack(alignment: .leading, spacing: 2) { Text(p.receiver).font(.body.weight(.semibold)).lineLimit(1); Text(p.deliveredAt.map { "\(p.status), \(Format.day($0).lowercased())" } ?? p.status).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading) }
                            Spacer(minLength: 6)
                            Text(p.carrier).font(.system(size: 14)).foregroundStyle(Theme.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .contextMenu {
                        Button("Wijzig naam", systemImage: "pencil") { renaming = ParcelName(id: p.id, name: p.receiver) }
                        Button("Kopieer code", systemImage: "doc.on.doc") { UIPasteboard.general.string = p.id }
                        Button("Niet meer volgen", systemImage: "eye.slash", role: .destructive) { var n = ParcelNotes.read(notesText); n.hide(p.id, p.receiver, p.carrier); withAnimation { status.change(n, services) } }
                    }
                }
                if !done.isEmpty { Button(showsDone ? "Verberg wat is aangekomen" : done.count == 1 ? "Toon 1 dat is aangekomen" : "Toon \(done.count) die zijn aangekomen") { withAnimation { showsDone.toggle() } }.foregroundStyle(Theme.tint) }
            }
        }
    }
}

// MARK: Herinneringen

/// De Herinneringen-app van Apple, als je daar toegang toe geeft.
@MainActor @Observable
final class AppleReminders {
    struct Item: Identifiable, Equatable { let id, title, list: String; let date: Date?; let hasTime: Bool }
    private(set) var items: [Item] = []
    private(set) var isAllowed = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    private(set) var isRefused = EKEventStore.authorizationStatus(for: .reminder) == .denied
    @ObservationIgnored private let store = EKEventStore()
    func allow() async {
        isAllowed = (try? await store.requestFullAccessToReminders()) ?? false
        isRefused = !isAllowed
        await load()
    }
    func load() async {
        guard isAllowed else { return }
        let query = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let found: [Item] = await withCheckedContinuation { done in
            store.fetchReminders(matching: query) { list in
                done.resume(returning: (list ?? []).map { r in Item(id: r.calendarItemIdentifier, title: r.title ?? "", list: r.calendar?.title ?? "", date: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, hasTime: r.dueDateComponents?.hour != nil) })
            }
        }
        items = found.sorted { ($0.date ?? .distantFuture, $0.title) < ($1.date ?? .distantFuture, $1.title) }
    }
    func finish(_ id: String) throws {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = true
        try store.save(r, commit: true)
        items.removeAll { $0.id == id }
    }
    func add(_ title: String, _ date: Date?, hasTime: Bool) throws {
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = store.defaultCalendarForNewReminders()
        if let date {
            r.dueDateComponents = Calendar.current.dateComponents(hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: date)
            if hasTime { r.addAlarm(EKAlarm(absoluteDate: date)) }
        }
        try store.save(r, commit: true)
    }
}
struct RemindersView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage("reminderPlace") private var place = "huis"
    @State private var apple = AppleReminders()
    @State private var items: [HouseTask] = []
    @State private var text = ""
    @State private var date: Date?
    @State private var hasTime = false
    @State private var picksDate = false
    @State private var isBusy = false
    @State private var hasLoaded = false
    @State private var dictation = Dictation()
    private var list: HAState? { HomePick.reminders(status.states) }
    private var guess: Spoken { ReminderText.parse(text) }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Button { Task { await dictation.toggle({ text = $0 }, finished: add) } } label: { Image(systemName: dictation.isListening ? "waveform" : "mic.fill").font(.title3).frame(width: 40, height: 40).foregroundStyle(dictation.isListening ? Color.white : Theme.tint).background(dictation.isListening ? AnyShapeStyle(Color.red) : AnyShapeStyle(Color.primary.opacity(0.08)), in: Circle()) }.accessibilityLabel(dictation.isListening ? "Stop met luisteren" : "Spreek in")
                    TextField(dictation.isListening ? "Ik luister…" : "Morgen om 9 uur de tandarts bellen", text: $text, axis: .vertical).lineLimit(1...3).submitLabel(.done).onSubmit(add)
                    if isBusy { ProgressView() } else { Button(action: add) { Image(systemName: "plus.circle.fill").font(.title2) }.disabled(guess.title.isEmpty).accessibilityLabel("Voeg toe") }
                }
                .buttonStyle(.borderless)
                if !text.isEmpty { Label(when(date ?? guess.date, date == nil ? guess.hasTime : hasTime), systemImage: "clock").foregroundStyle(Theme.muted).font(.subheadline) }
                Toggle("Zelf een tijd kiezen", isOn: Binding(get: { picksDate }, set: { on in withAnimation { picksDate = on; date = on ? (guess.date ?? Date().addingTimeInterval(3600)) : nil; hasTime = on } }))
                if picksDate { DatePicker("Wanneer", selection: Binding(get: { date ?? Date() }, set: { date = $0 })).environment(\.locale, dutch) }
                Picker("Bewaar in", selection: $place) { Text("Huis en tablet").tag("huis"); Text("Herinneringen van Apple").tag("apple") }
            } footer: { Text("Zeg of typ de dag en tijd er gewoon bij. Met een tijd krijg je op dat moment een melding.") }
            let open = items.filter { !$0.isDone }, done = items.filter(\.isDone)
            if !open.isEmpty { Section("Huis en tablet") { ForEach(open) { t in row(t.summary, t.date, t.hasTime, false) { finish(t, true) }.swipeActions { Button("Verwijder", role: .destructive) { remove(t) } } } } }
            else if hasLoaded && list != nil { Section("Huis en tablet") { Text("Niets te doen.").foregroundStyle(Theme.muted) } }
            if apple.isAllowed {
                Section("Herinneringen van Apple") {
                    ForEach(apple.items.prefix(60)) { i in row(i.title, i.date, i.hasTime, false, i.list) { do { try apple.finish(i.id) } catch { store.show(i.title, error) } } }
                    if apple.items.isEmpty { Text("Niets te doen.").foregroundStyle(Theme.muted) }
                }
            } else {
                Section { Button("Toon ook je Apple-herinneringen", systemImage: "checklist") { Task { await apple.allow() } } } footer: { if apple.isRefused { Text("Geef HomeHub toegang tot Herinneringen in de Instellingen van je iPhone, bij Privacy en beveiliging.") } }
            }
            if !done.isEmpty { Section("Klaar") { ForEach(done.prefix(15)) { t in row(t.summary, nil, false, true) { finish(t, false) }.swipeActions { Button("Verwijder", role: .destructive) { remove(t) } } } } }
        }
        .pageTitle("Herinneringen")
        .refreshable { await load() }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(list?.id ?? "")") { if status.states.isEmpty { await status.loadHome(services) }; await load(); await apple.load() }
        .sensoryFeedback(.success, trigger: items.filter(\.isDone).count) { $1 > $0 }
        .onDisappear { dictation.stop() }
        .alert("Praten lukt niet", isPresented: Binding(get: { dictation.error != nil }, set: { if !$0 { dictation.error = nil } })) { Button("OK") {} } message: { Text(dictation.error ?? "") }
    }
    private func when(_ d: Date?, _ timed: Bool) -> String {
        guard let d else { return "Zonder tijd" }
        return timed ? "\(Format.day(d)) om \(d.clock)" : "\(Format.day(d)), zonder tijd"
    }
    private func row(_ title: String, _ date: Date?, _ timed: Bool, _ isDone: Bool, _ note: String? = nil, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 13) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isDone ? Theme.good : Theme.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).strikethrough(isDone).foregroundStyle(isDone ? Theme.muted : Color.primary).multilineTextAlignment(.leading)
                    if date != nil || note != nil { Text([date.map { timed ? $0.dayAndClock : Format.day($0) }, note].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 14)).foregroundStyle(date.map { $0 < (timed ? Date() : Calendar.current.startOfDay(for: Date())) } == true ? Theme.warm : Theme.muted) }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(isDone ? "Zet terug" : "Vink af")
    }
    private func add() {
        let g = guess, title = date == nil ? g.title : (g.title.isEmpty ? text : g.title), goal = date ?? g.date, timed = date == nil ? g.hasTime : true
        guard !title.isEmpty, !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                if place == "apple" {
                    if !apple.isAllowed { await apple.allow() }
                    guard apple.isAllowed else { place = "huis"; return }
                    try apple.add(title, goal, hasTime: timed)
                    await apple.load()
                } else {
                    guard let client = services.homeAssistant, let list else { throw ServiceError.unreachable("Home Assistant") }
                    try await client.addReminder(list.id, title, goal, hasTime: timed)
                    await load()
                }
                text = ""; date = nil; picksDate = false
            } catch { store.show(title, error) }
        }
    }
    private func finish(_ t: HouseTask, _ done: Bool) {
        guard let client = services.homeAssistant, let list else { return }
        Task { do { try await client.service("todo", "update_item", data: ["entity_id": .string(list.id), "item": .string(t.id), "status": .string(done ? "completed" : "needs_action")]); await load() } catch { store.show(t.summary, error) } }
    }
    private func remove(_ t: HouseTask) {
        guard let client = services.homeAssistant, let list else { return }
        Task { do { try await client.service("todo", "remove_item", data: ["entity_id": .string(list.id), "item": .array([.string(t.id)])]); await load() } catch { store.show(t.summary, error) } }
    }
    private func load() async {
        guard let client = services.homeAssistant, let list else { return }
        if let found = try? await client.reminders(list.id), !Task.isCancelled { withAnimation { items = found }; hasLoaded = true }
    }
}
/// Op Start: wat vandaag of eerder klaar moest zijn, plus wat nog geen dag heeft.
struct RemindersPanel: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(Router.self) private var router
    @State private var items: [HouseTask] = []
    private var tomorrow: Date { Calendar.current.startOfDay(for: Date().addingTimeInterval(86400)) }
    var body: some View {
        let now = items.filter { !$0.isDone && ($0.date.map { $0 < tomorrow } ?? true) }
        VStack(alignment: .leading, spacing: 10) {
            if !now.isEmpty {
                HStack(alignment: .firstTextBaseline) { PanelTitle("Herinneringen"); Spacer(); Button("Alles") { router.extra = .reminders }.font(.system(size: 15)) }
                CardSection {
                    ForEach(now.prefix(4)) { t in
                        Button { finish(t) } label: {
                            HStack(spacing: 13) { Image(systemName: "circle").font(.title2).foregroundStyle(Theme.muted).frame(width: 44); VStack(alignment: .leading, spacing: 2) { Text(t.summary).font(.body.weight(.semibold)).multilineTextAlignment(.leading); if let d = t.date { Text(t.hasTime ? d.dayAndClock : Format.day(d)).font(.system(size: 14)).foregroundStyle(Theme.muted) } }; Spacer(minLength: 0) }.contentShape(Rectangle())
                        }
                        .accessibilityHint("Vink af")
                    }
                }
            }
        }
        .padding(.bottom, now.isEmpty ? -22 : 0)
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(HomePick.reminders(status.states)?.id ?? "")\(HomePick.reminders(status.states)?.state ?? "")") { await poll(every: 300) { await load() } }
    }
    private func load() async { if let list = HomePick.reminders(status.states), let found = try? await services.homeAssistant?.reminders(list.id), !Task.isCancelled { items = found } }
    private func finish(_ t: HouseTask) {
        guard let client = services.homeAssistant, let list = HomePick.reminders(status.states) else { return }
        withAnimation { items.removeAll { $0.id == t.id } }
        Task { try? await client.service("todo", "update_item", data: ["entity_id": .string(list.id), "item": .string(t.id), "status": .string("completed")]); await load() }
    }
}
