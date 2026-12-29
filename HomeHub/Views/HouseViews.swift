import SwiftUI

// MARK: Pakketten

struct ParcelsView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(\.openURL) private var openURL
    @State private var isRefreshing = false
    private var open: Int { status.parcelGroups.filter { $0.title != "Bezorgd" }.reduce(0) { $0 + $1.parcels.count } }

    var body: some View {
        NavigationStack {
            MainPage(tab: .parcels, title: "Pakketten", subtitle: open == 0 ? "Niets onderweg" : open == 1 ? "1 pakket onderweg" : "\(open) pakketten onderweg") {
                HeaderButton("Ververs", "arrow.clockwise") { Task { await refresh() } }.disabled(isRefreshing).opacity(isRefreshing ? 0.5 : 1)
            } content: {
                if !services.isConfigured(.homeAssistant) {
                    ConnectPrompt(service: .homeAssistant, text: "Dan zie je hier de pakketten van al je bezorgdiensten.").frame(minHeight: 340)
                } else if status.parcelGroups.isEmpty {
                    if status.states.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) } else { ContentUnavailableView("Geen pakketten", systemImage: "shippingbox") }
                }
                ForEach(status.parcelGroups) { group in
                    CardSection(group.title) {
                        ForEach(group.parcels) { p in
                            if let link = p.link {
                                Button { openURL(link) } label: { HStack(spacing: 8) { ParcelRow(parcel: p); Image(systemName: "arrow.up.forward").font(.footnote.weight(.bold)).foregroundStyle(Theme.tint) } }
                                    .accessibilityHint("Opent het volgen op de site van \(p.carrier)")
                                    .contextMenu {
                                        Button("Volg op de site", systemImage: "safari") { openURL(link) }
                                        Button("Kopieer barcode", systemImage: "doc.on.doc") { UIPasteboard.general.string = p.id }
                                    }
                            } else { ParcelRow(parcel: p) }
                        }
                    }
                }
            }
            .refreshable { await refresh() }
            .task(id: services.homeAssistantURL) { await poll(every: 30) { await status.loadHome(services) } }
        }
    }
    /// Vraagt de bezorgdiensten in Home Assistant om nu te kijken.
    private func refresh() async {
        guard let client = services.homeAssistant else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let sources = Set(status.states.filter { $0.attributes["parcels"] != nil }.compactMap { $0.entity_id.split(separator: ".").last?.split(separator: "_").first.map(String.init) })
        for button in status.states where button.domain == "button" && button.entity_id.hasSuffix("_verversen") && sources.contains(where: { button.entity_id.hasPrefix("button.\($0)") }) {
            try? await client.service("button", "press", entity: button.id)
        }
        try? await Task.sleep(for: .seconds(3))
        await status.loadHome(services)
    }
}

// MARK: Deurbel

struct DoorbellView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bellCamera") private var chosen = ""
    @State private var image: UIImage?
    @State private var misses = 0
    @State private var events: [Moment] = []
    @State private var state = Door.closed
    private enum Door: Equatable { case closed, opening, open }
    private struct Moment: Identifiable { let title: String; let date: Date; var id: String { "\(title)\(date.timeIntervalSince1970)" } }

    private var camera: HAState? { HomePick.bellCamera(HomePick.cameras(status.states), chosen: chosen) }
    private var rang: Date? { HomePick.bell(status.states).flatMap { Format.date($0.state) } }
    private var isNow: Bool { rang.map { Date().timeIntervalSince($0) < 180 } ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    HeaderButton("Sluit", "xmark") { dismiss() }
                    Spacer()
                    if HomePick.cameras(status.states).count > 1 {
                        Menu {
                            Picker("Camera", selection: Binding(get: { camera?.id ?? "" }, set: { chosen = $0; image = nil })) { ForEach(HomePick.cameras(status.states)) { Text($0.shortName).tag($0.id) } }
                        } label: { HeaderIcon(icon: "video") }.accessibilityLabel("Kies een camera")
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(isNow ? "Er wordt aangebeld" : "Deurbel").font(.system(size: 33, weight: .bold)).tracking(-0.7)
                    Text(rang.map { isNow ? "Voordeur, zojuist" : "Laatst aangebeld: \(when($0).lowercased())" } ?? "Voordeur").opacity(0.88)
                }
                picture
                if HomePick.doorButton(status.states) != nil {
                    SlideToOpen(isBusy: state == .opening, isDone: state == .open) { Task { await open() } }
                } else if !status.states.isEmpty { Text("Home Assistant heeft geen knop om de voordeur te openen.").foregroundStyle(Theme.muted) }
                Button { dismiss() } label: { Text(isNow ? "Negeren" : "Sluiten").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 58).background(Theme.card, in: Capsule()).overlay { Capsule().strokeBorder(Theme.line) } }.buttonStyle(.plain)
                if !events.isEmpty {
                    CardSection("Eerder aangebeld") {
                        ForEach(events.prefix(12)) { e in HStack { Text(e.title).fontWeight(.semibold); Spacer(); Text(when(e.date)).foregroundStyle(Theme.muted).monospacedDigit() } }
                    }
                }
            }
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
        .background(alignment: .top) {
            ZStack(alignment: .top) { Theme.page; UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous).fill(Theme.header()).frame(height: 330) }.environment(\.colorScheme, .dark).ignoresSafeArea()
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task { if services.homeAssistantURL == nil { await services.resolveHomeAssistant() } }
        .task(id: services.homeAssistantURL) { await poll(every: 5) { await status.loadHome(services) } }
        .task(id: "\(camera?.id ?? "")\(services.homeAssistantURL?.absoluteString ?? "")") {
            guard let camera else { return }
            await poll(every: 0.7) {
                if let data = try? await services.homeAssistant?.snapshot(camera.id), let new = UIImage(data: data) { image = new; misses = 0 } else if !Task.isCancelled { misses += 1 }
            }
        }
        .task(id: rang) { await loadHistory() }
        .sensoryFeedback(.success, trigger: state) { $1 == .open }
        .alert("De deur ging niet open", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK") {} } message: { Text(failure ?? "") }
    }

    private var picture: some View {
        Color.black.aspectRatio(1.18, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else if misses > 3 { ContentUnavailableView("Geen beeld van de camera", systemImage: "video.slash") }
                else { ProgressView().tint(.white) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.2)) }
            .overlay(alignment: .topLeading) { if image != nil { tag { HStack(spacing: 7) { Circle().fill(misses < 3 ? Color(uiColor: Theme.hex("FF7A6B")) : .gray).frame(width: 8, height: 8); Text(misses < 3 ? "Live" : "Beeld hapert").fontWeight(.semibold) } } } }
            .overlay(alignment: .bottomLeading) { if let camera { tag { Text(camera.shortName) } } }
            .accessibilityElement(children: .combine)
    }
    private func tag<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().font(.system(size: 14)).padding(.horizontal, 13).frame(height: 32).background(Color(uiColor: Theme.hex("050A1C")).opacity(0.78), in: Capsule()).padding(13)
    }

    private func open() async {
        guard state == .closed, let door = HomePick.doorButton(status.states), let client = services.homeAssistant else { return }
        guard await lock.confirm("Open de voordeur") else { return }
        state = .opening
        do {
            try await client.service(door.domain, door.domain == "lock" ? "unlock" : "press", entity: door.id)
            state = .open
            try? await Task.sleep(for: .seconds(5))
            state = .closed
            await loadHistory()
        } catch { state = .closed; failure = error.localizedDescription }
    }
    @State private var failure: String?

    private func loadHistory() async {
        guard let client = services.homeAssistant else { return }
        var all: [Moment] = []
        if let bell = HomePick.bell(status.states), let dates = try? await client.moments(bell.id) { all += dates.map { Moment(title: "Aangebeld", date: $0) } }
        if let opened = HomePick.opened(status.states), let dates = try? await client.moments(opened.id) { all += dates.map { Moment(title: "Deur geopend", date: $0) } }
        if !Task.isCancelled { events = all.sorted { $0.date > $1.date } }
    }
    private func when(_ date: Date) -> String { "\(Format.day(date)) \(date.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))" }
}

/// Schuif de knop helemaal naar rechts. Zo gaat de deur nooit per ongeluk open.
struct SlideToOpen: View {
    let isBusy: Bool
    let isDone: Bool
    let action: () -> Void
    @State private var offset: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            let end = geo.size.width - 76
            ZStack(alignment: .leading) {
                Capsule().fill(Color(uiColor: Theme.hex("123F33"))).overlay { Capsule().strokeBorder(Color(uiColor: Theme.hex("5BE8A8")).opacity(0.5)) }
                Capsule().fill(Color(uiColor: Theme.hex("5BE8A8")).opacity(0.25)).frame(width: offset + 70).padding(6)
                Text(isDone ? "De deur is open" : isBusy ? "Bezig…" : "Schuif om te openen").font(.system(size: 18, weight: .semibold)).frame(maxWidth: .infinity).padding(.leading, isDone ? 0 : 60).opacity(isDone ? 1 : 1 - Double(offset / max(end, 1)))
                Circle().fill(Color(uiColor: Theme.hex("5BE8A8"))).frame(width: 64, height: 64)
                    .overlay { Group { if isBusy { ProgressView().tint(.black) } else { Image(systemName: isDone ? "door.left.hand.open" : "door.left.hand.closed").font(.system(size: 24, weight: .semibold)) } }.foregroundStyle(Color(uiColor: Theme.hex("06281B"))) }
                    .offset(x: 6 + offset)
                    .gesture(DragGesture().onChanged { offset = min(max($0.translation.width, 0), end - 0) }.onEnded { _ in
                        if offset > end * 0.88 { offset = end; action() }
                        withAnimation(.snappy) { offset = 0 }
                    })
            }
        }
        .frame(height: 76).disabled(isBusy || isDone)
        .accessibilityElement(children: .ignore).accessibilityLabel("Open de voordeur").accessibilityAddTraits(.isButton).accessibilityAction { action() }
    }
}

// MARK: Meldingen

struct MessagesView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(HomeStatus.self) private var status
    @Environment(Router.self) private var router
    @State private var messages: [PastMessage] = []
    @State private var hasLoaded = false
    @State private var isTesting = false
    @State private var showUnraid = false

    private static let kinds: [(key: String, title: String, icon: String)] = [("deurbel", "Deurbel", "bell.and.waves.left.and.right"), ("pakketten", "Pakketten", "shippingbox"), ("server", "Server en back-ups", "externaldrive"), ("huis", "Huis", "house"), ("herinneringen", "Herinneringen", "calendar")]
    private var isReady: Bool { status.states.contains { $0.id == HomeAssistant.messageScript || $0.id == "input_boolean.homehub_deurbel" } }
    private var days: [(String, [PastMessage])] {
        var all: [(String, [PastMessage])] = []
        for m in messages { let day = Format.day(m.date).capitalizedFirst; if all.last?.0 == day { all[all.count - 1].1.append(m) } else { all.append((day, [m])) } }
        return all
    }

    var body: some View {
        NavigationStack {
            MainPage(tab: .messages, title: "Meldingen", subtitle: messages.isEmpty ? "Op je iPhone via Home Assistant" : "\(messages.count) in de laatste 10 dagen") {
                if isReady { HeaderButton("Stuur testmelding", "paperplane") { Task { await test() } }.disabled(isTesting) }
            } content: {
                if let count = store.unread?.total, count > 0 {
                    CardSection { Button { showUnraid = true } label: { RowLabel("Meldingen van Unraid", systemImage: "bell", value: "\(count)") } }
                }
                if !services.isConfigured(.homeAssistant) { ConnectPrompt(service: .homeAssistant, text: "Dan stel je hier in welke meldingen je krijgt.").frame(minHeight: 340) }
                else if isReady { settings }
                if hasLoaded && messages.isEmpty { ContentUnavailableView("Nog geen meldingen", systemImage: "bell") }
                ForEach(days, id: \.0) { day, list in
                    CardSection(day) { ForEach(list) { m in Button { if let url = URL(string: m.link) { router.handle(url) } } label: { row(m) } } }
                }
            }
            .navigationDestination(isPresented: $showUnraid) { NotificationsView() }
            .refreshable { await load() }
            .task(id: services.homeAssistantURL) { await poll(every: 30) { await load() } }
        }
    }

    private var settings: some View {
        CardSection("Wat wil je ontvangen?", footer: "Een deurbel komt altijd door, ook 's nachts.") {
            ForEach(Self.kinds, id: \.key) { kind in toggle(kind.key, kind.title, kind.icon) }
            toggle("nachtstilte", "Stil in de nacht", "moon")
            if isOn("nachtstilte") {
                HStack { Text("Stil van"); Spacer(); time("stil_van"); Text("tot"); time("stil_tot") }
            }
            toggle("ook_via_whatsapp", "Deurbel ook via WhatsApp", "message")
        }
    }
    private func isOn(_ key: String) -> Bool { status.states.first { $0.id == "input_boolean.homehub_\(key)" }?.isOn ?? false }
    @ViewBuilder private func toggle(_ key: String, _ title: String, _ icon: String) -> some View {
        let id = "input_boolean.homehub_\(key)"
        if status.states.contains(where: { $0.id == id }) {
            Toggle(isOn: Binding(get: { isOn(key) }, set: { on in
                Task {
                    do { try await services.homeAssistant?.service("input_boolean", on ? "turn_on" : "turn_off", entity: id); try? await Task.sleep(for: .milliseconds(300)); await status.loadHome(services) } catch { store.show(title, error) }
                }
            })) { RowLabel(title, systemImage: icon).environment(\.isInCard, false) }
        }
    }
    private func time(_ key: String) -> some View {
        let id = "input_datetime.homehub_\(key)", parts = (status.states.first { $0.id == id }?.state ?? "23:00").split(separator: ":").compactMap { Int($0) }
        let date = Calendar.current.date(bySettingHour: parts.first ?? 23, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: Date()) ?? Date()
        return DatePicker("", selection: Binding(get: { date }, set: { new in
            let c = Calendar.current.dateComponents([.hour, .minute], from: new)
            Task {
                do { try await services.homeAssistant?.service("input_datetime", "set_datetime", data: ["entity_id": .string(id), "time": .string(String(format: "%02d:%02d:00", c.hour ?? 0, c.minute ?? 0))]); await status.loadHome(services) } catch { store.show("Nachtstilte", error) }
            }
        }), displayedComponents: .hourAndMinute).labelsHidden().environment(\.locale, Locale(identifier: "nl_NL"))
    }

    private func row(_ m: PastMessage) -> some View {
        HStack(alignment: .top, spacing: 13) {
            TileIcon(icon: Self.kinds.first { $0.key == m.kind }?.icon ?? "bell")
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) { Text(m.title).font(.body.weight(.semibold)); Spacer(); Text(m.date.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                Text(m.text).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
            }
        }
        .contentShape(Rectangle())
    }
    private func load() async {
        if let list = try? await services.homeAssistant?.messages(), !Task.isCancelled { messages = list; hasLoaded = true }
    }
    private func test() async {
        guard let client = services.homeAssistant else { return }
        isTesting = true
        defer { isTesting = false }
        do {
            try await client.service("script", "homehub_melding", data: ["soort": .string("huis"), "titel": .string("Testmelding"), "bericht": .string("Zo komt een melding van HomeHub binnen. Tik erop om de app te openen."), "link": .string("homehub://meldingen")])
            store.alert = AppAlert(title: "Testmelding verstuurd", message: "Komt er niets binnen, kijk dan in Instellingen van je iPhone bij Home Assistant of meldingen aanstaan.")
            try? await Task.sleep(for: .seconds(2))
            await load()
        } catch { store.show("Testmelding", error) }
    }
}
