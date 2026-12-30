import Charts
import MapKit
import PhotosUI
import SwiftUI

private let nl = Locale(identifier: "nl_NL")

// MARK: Steam

struct SteamView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage(SteamStore.profileKey) private var profile = ""
    @State private var steam = SteamStore.shared
    @State private var search = ""
    @State private var hits: [SteamGame]?
    @State private var links = false
    var body: some View {
        List {
            if !search.isEmpty {
                Section("Gevonden in de aanbieding") { ForEach(hits ?? []) { SteamRow(game: $0) }; if hits == nil { ProgressView() } else if hits!.isEmpty { Text("Niets met korting. Je portemonnee bedankt je.").foregroundStyle(Theme.muted) } }
            } else {
                if profile.isEmpty { Section { Button { links = true } label: { RowLabel("Koppel je Steam-profiel", systemImage: "person.crop.circle.badge.plus") } } footer: { Text("Dan zie je je verlanglijst en wat bij je past.") } }
                let sale = steam.wishes.filter { $0.percent > 0 }
                if !steam.wishes.isEmpty { Section(sale.isEmpty ? "Je verlanglijst" : "Van je verlanglijst, nu goedkoper") { if sale.isEmpty { Text("Niets in de aanbieding. Geduld is ook een spel.").foregroundStyle(Theme.muted) }; ForEach(sale) { SteamRow(game: $0) } } }
                if let note = steam.note { Section { Label(note, systemImage: "info.circle").foregroundStyle(Theme.muted) } }
                if !steam.fits.isEmpty { Section { ForEach(steam.fits.prefix(12)) { SteamRow(game: $0) } } header: { Text("Past bij jou") } footer: { Text("Berekend uit de spellen die je het meest speelt. Wat je al hebt, staat er niet bij.") } }
                if !steam.deals.isEmpty { Section("Aanbiedingen") { ForEach(steam.deals) { SteamRow(game: $0) } } }
                if !profile.isEmpty { Section { Button("Ontkoppel Steam", role: .destructive) { steam.disconnect() } } footer: { Text("Rond kwart over zeven 's avonds kijkt je server of iets van je lijst goedkoper is geworden. Dan krijg je een melding.") } }
            }
        }
        .overlay { if let error = steam.error, steam.deals.isEmpty { ContentUnavailableView("Laden lukt niet", systemImage: "wifi.exclamationmark", description: Text(error)) } else if !steam.hasLoaded { ProgressView() } }
        .searchable(text: $search, prompt: "Zoek een spel met korting")
        .pageTitle("Steam")
        .toolbar { if steam.isLoading && steam.hasLoaded { ToolbarItem(placement: .primaryAction) { ProgressView() } } }
        .refreshable { await steam.load(services, store) }
        .task(id: profile) { await steam.load(services, store) }
        .task(id: search) { hits = nil; guard search.count > 1 else { return }; try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { hits = await steam.search(search) } }
        .sheet(isPresented: $links) { NavigationStack { SteamSetup() }.lockable() }
    }
}
private struct SteamRow: View {
    let game: SteamGame
    @Environment(\.openURL) private var openURL
    @AppStorage(Wanted.key) private var wantedText = ""
    @State private var added = false
    var body: some View {
        Button { if let url = game.link { openURL(url) } } label: {
            HStack(spacing: 13) {
                AsyncImage(url: game.picture) { p in if let i = p.image { i.resizable().scaledToFill() } else { Theme.accent.opacity(0.2) } }.frame(width: 104, height: 49).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(game.name).font(.body.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 7) { if game.percent > 0 { Text("-\(game.percent)%").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2).background(Color(uiColor: Theme.hex("2E7D32")), in: Capsule()) }; Text(SteamGame.money(game.now)).fontWeight(.semibold); if game.old > game.now { Text(SteamGame.money(game.old)).strikethrough().foregroundStyle(Theme.muted) } }.font(.system(size: 14))
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(Color.primary)
        .swipeActions { Button(added ? "Staat erop" : "Afkoelen", systemImage: "snowflake") { cool() }.tint(Theme.barBlue) }
        .contextMenu { Button("Zet op je afkoellijst", systemImage: "snowflake") { cool() } }
    }
    private func cool() {
        var list = Box.read(wantedText, [Wanted]())
        guard !list.contains(where: { $0.name == game.name }) else { return }
        list.append(Wanted(name: game.name, price: Double(game.now) / 100, link: game.link?.absoluteString ?? "")); wantedText = Box.text(list); added = true
    }
}
private struct SteamSetup: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var profile = ""
    @State private var key = ""
    @State private var error: String?
    @State private var isBusy = false
    var body: some View {
        Form {
            Section { TextField("Profielnaam of link", text: $profile).textInputAutocapitalization(.never).autocorrectionDisabled() } footer: { Text("Open Steam, ga naar je profiel en kopieer de link van de pagina.") }
            Section { SecureField("Sleutel", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled(); Button("Maak een sleutel bij Steam", systemImage: "safari") { openURL(URL(string: "https://steamcommunity.com/dev/apikey")!) } } footer: { Text("Vul bij domeinnaam thuis in. De sleutel kan alleen lezen, niet kopen. Je wachtwoord van Steam heeft de app nooit nodig.") }
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) } }
        }
        .pageTitle("Steam koppelen").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { if isBusy { ProgressView() } else { Button("Koppel") { isBusy = true; Task { defer { isBusy = false }; do { try await SteamStore.shared.connect(profile, key.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() } catch ServiceError.unauthorized { error = "Steam weigert deze sleutel." } catch { self.error = error.localizedDescription } } }.disabled(profile.isEmpty || key.isEmpty) } }
        }
    }
}

// MARK: Ochtendblad

/// Een krantje met een laatste pagina. Daarna mag de telefoon weg.
struct PaperView: View {
    static let cityKey = "paperCity"
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PaperView.cityKey) private var city = ""
    @State private var local: [NewsItem]?
    @State private var tech: [NewsItem]?
    @State private var games: [NewsItem]?
    @State private var typed = ""
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(Date.FormatStyle(locale: nl).weekday(.wide).day().month(.wide)).capitalizedFirst).font(.system(size: 34, weight: .bold, design: .serif)).minimumScaleFactor(0.7).lineLimit(1)
                    Rectangle().fill(Color.primary).frame(height: 2)
                    Text("Editie voor één lezer").font(.system(size: 14, design: .serif)).italic().foregroundStyle(Theme.muted)
                }
                if let w = HomePick.weather(status.states) { fact(HomePick.weatherText(w.state).icon, (w.number("temperature").map { "\(Int($0.rounded())) graden, " } ?? "") + HomePick.weatherText(w.state).text.lowercased(), forecast) }
                if let shift = status.agenda.first(where: { i in ["dienst", "werk", "kantoor", "vroeg", "laat", "balie", "telefonie"].contains(where: i.title.lowercased().contains) }), let start = shift.start { fact("briefcase", "Je begint om \(start.clock)", shift.title) }
                if let train = Departure.train(status.states).first { fact("tram", "Trein om \(train.time.clock)", train.note ?? (train.delay > 0 ? "\(train.delay) minuten later" : "Op tijd") + (train.platform.map { ", spoor \($0)" } ?? "")) }
                if city.isEmpty { VStack(alignment: .leading, spacing: 10) { PanelTitle("Je stad"); HStack { TextField("Bijvoorbeeld Utrecht", text: $typed).onSubmit { city = typed.trimmingCharacters(in: .whitespaces) }; Button("Bewaar") { city = typed.trimmingCharacters(in: .whitespaces) }.disabled(typed.isEmpty) }.padding(15).card() } } else { news(city, local) }
                news("Techniek", tech)
                news("Games", games)
                VStack(spacing: 12) {
                    Image(systemName: "sun.max.fill").font(.system(size: 40)).foregroundStyle(Theme.warm)
                    Text("Dat was het.").font(.system(size: 26, weight: .bold, design: .serif))
                    Text("Er is niets meer onder deze regel. Telefoon weg, raam open.").multilineTextAlignment(.center).foregroundStyle(Theme.muted)
                    Button("Klaar") { dismiss() }.buttonStyle(PillButton())
                }
                .frame(maxWidth: .infinity).padding(.vertical, 30)
            }
            .padding(18)
        }
        .pageTitle("Ochtendblad").navigationBarTitleDisplayMode(.inline)
        .toolbar { if !city.isEmpty { ToolbarItem(placement: .primaryAction) { Button("Andere stad", systemImage: "mappin.and.ellipse") { typed = city; city = "" } } } }
        .task(id: city) { local = nil; if let url = Feed.city(city), !city.isEmpty { local = Feed.pick(await read(url, city), 5) } }
        .task { tech = Feed.pick(await read(URL(string: "https://tweakers.net/feeds/nieuws.xml")!, "Tweakers"), 5); games = Feed.pick(await read(URL(string: "https://nl.ign.com/feed.xml")!, "IGN"), 4) }
        .task(id: services.homeAssistantURL) { if status.states.isEmpty { await status.loadHome(services) }; await status.loadForecast(services); await status.loadAgenda(services) }
    }
    private var forecast: String { let f = status.forecast.first; return [f?.temperature.map { "Vandaag tot \(Int($0.rounded()))°" }, (f?.precipitation ?? 0) >= 0.5 ? "neem een jas mee" : "droog"].compactMap { $0 }.joined(separator: ", ") }
    private func fact(_ icon: String, _ title: String, _ detail: String) -> some View { HStack(spacing: 13) { TileIcon(icon: icon); VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)); Text(detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } } }
    @ViewBuilder private func news(_ title: String, _ items: [NewsItem]?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 22, weight: .bold, design: .serif))
            if let items {
                if items.isEmpty { Text("Geen nieuws. Dat is ook nieuws.").foregroundStyle(Theme.muted) }
                ForEach(items) { n in Button { openURL(n.link) } label: { VStack(alignment: .leading, spacing: 3) { Text(n.title).font(.system(size: 18, weight: .medium, design: .serif)).multilineTextAlignment(.leading); Text([n.source, n.date.map { Format.day($0).lowercased() }].compactMap { $0 }.joined(separator: ", ")).font(.system(size: 13)).foregroundStyle(Theme.muted) }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6) }.buttonStyle(.plain); if n.id != items.last?.id { Rectangle().fill(Theme.line).frame(height: 1) } }
            } else { ProgressView() }
        }
    }
    private func read(_ url: URL, _ source: String) async -> [NewsItem] {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HOMEHUB_DEMO"] != nil { return [NewsItem(title: "Brug drie weken dicht voor onderhoud", source: source, link: url, date: Date())] }
        #endif
        var request = URLRequest(url: url); request.timeoutInterval = 15
        guard let (data, _) = try? await Net.session.data(for: request) else { return [] }
        return Feed.parse(String(decoding: data, as: UTF8.self), source: source)
    }
}

// MARK: Afkoellijst

struct ChillView: View {
    @AppStorage(Wanted.key) private var text = ""
    @AppStorage(Saved.key) private var savedText = ""
    @Environment(\.openURL) private var openURL
    @State private var adds = false
    @State private var name = ""
    @State private var price = ""
    @State private var link = ""
    @State private var cheer = 0
    var body: some View {
        let list = Box.read(text, [Wanted]()).sorted { $0.added < $1.added }, saved = Box.read(savedText, Saved())
        List {
            Section { VStack(alignment: .leading, spacing: 4) { Text("Bespaard").foregroundStyle(Theme.muted); Text(Saved.money(saved.total)).font(.system(size: 40, weight: .bold)).monospacedDigit(); Text([saved.resisted > 0 ? "\(saved.resisted) keer toch niet gekocht" : nil, saved.snoozes > 0 ? "\(saved.snoozes) keer gesnoozed" : nil].compactMap { $0 }.joined(separator: ", ")).font(.system(size: 14)).foregroundStyle(Theme.muted) }.padding(.vertical, 6) }
            if list.isEmpty { Section { Text("Wil je iets kopen? Zet het hier zeven dagen neer. De meeste dingen wil je daarna niet meer.").foregroundStyle(Theme.muted) } }
            ForEach(list) { w in
                let left = w.daysLeft()
                Section {
                    HStack { VStack(alignment: .leading, spacing: 2) { Text(w.name).font(.body.weight(.semibold)); Text(left == 0 ? "Afgekoeld. Wil je het nog?" : left == 1 ? "Nog 1 dag" : "Nog \(left) dagen").font(.system(size: 14)).foregroundStyle(left == 0 ? Theme.good : Theme.muted) }; Spacer(); Text(Saved.money(w.price)).monospacedDigit() }
                    HStack {
                        Button("Toch niet") { done(w, bought: false) }.fontWeight(.semibold)
                        Spacer()
                        if let url = URL(string: w.link), w.link.hasPrefix("http") { Button("Bekijk") { openURL(url) } }
                        if left == 0 { Button("Gekocht") { done(w, bought: true) }.foregroundStyle(Theme.muted) }
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .pageTitle("Afkoellijst")
        .sensoryFeedback(.success, trigger: cheer)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Voeg toe", systemImage: "plus") { if UIPasteboard.general.hasURLs { link = UIPasteboard.general.url?.absoluteString ?? "" }; adds = true } } }
        .alert("Wat wil je kopen?", isPresented: $adds) {
            TextField("Wat", text: $name); TextField("Prijs", text: $price).keyboardType(.decimalPad); TextField("Link (mag leeg)", text: $link).textInputAutocapitalization(.never).keyboardType(.URL)
            Button("Zet in de koeling") { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { text = Box.text(list + [Wanted(name: n, price: Saved.amount(price) ?? 0, link: link)]) }; name = ""; price = ""; link = "" }
            Button("Annuleer", role: .cancel) {}
        }
    }
    private func done(_ w: Wanted, bought: Bool) {
        withAnimation {
            text = Box.text(Box.read(text, [Wanted]()).filter { $0.id != w.id })
            if !bought { var s = Box.read(savedText, Saved()); s.resist(w.price); savedText = Box.text(s); cheer += 1 }
        }
    }
}

// MARK: Abonnementen

struct SubscriptionsView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @AppStorage(Subscription.key) private var text = ""
    @State private var library = DocumentLibrary.shared
    @State private var editing: Subscription?
    var body: some View {
        let list = Box.read(text, [Subscription]()).sorted { $0.yearly > $1.yearly }, total = list.reduce(0) { $0 + $1.yearly }, known = Set(list.compactMap(\.document))
        let papers = library.expiring.filter { !known.contains($0.id) }
        List {
            Section { VStack(alignment: .leading, spacing: 4) { Text("Per jaar").foregroundStyle(Theme.muted); Text(Saved.money(total)).font(.system(size: 40, weight: .bold)).monospacedDigit(); Text("\(Saved.money(total / 12)) per maand").font(.system(size: 14)).foregroundStyle(Theme.muted) }.padding(.vertical, 6) }
            if let worst = list.filter({ $0.rating == 1 }).max(by: { $0.yearly < $1.yearly }) { Section { Label("\(worst.name) gaf je één ster en kost \(Saved.money(worst.yearly)) per jaar. Ik stel alleen vragen.", systemImage: "eyebrow").foregroundStyle(Theme.warm) } }
            Section {
                ForEach(list) { s in
                    Button { editing = s } label: {
                        HStack { VStack(alignment: .leading, spacing: 2) { Text(s.name).font(.body.weight(.semibold)); Text(([s.renews.map { "Verlengt \(Format.day($0).lowercased())" }, s.rating > 0 ? String(repeating: "★", count: s.rating) : nil] as [String?]).compactMap { $0 }.joined(separator: "  ")).font(.system(size: 14)).foregroundStyle((s.daysLeft() ?? 99) < 30 ? Theme.warm : Theme.muted) }; Spacer(); VStack(alignment: .trailing) { Text(Saved.money(s.price)).monospacedDigit(); Text("per \(s.every.rawValue)").font(.system(size: 13)).foregroundStyle(Theme.muted) } }
                    }
                    .foregroundStyle(Color.primary)
                    .swipeActions { Button("Opgezegd", role: .destructive) { text = Box.text(list.filter { $0.id != s.id }) } }
                }
                Button("Voeg een abonnement toe", systemImage: "plus") { editing = Subscription(name: "", price: 0) }
            } footer: { Text("Opzeggen doe je zelf bij het bedrijf. Veeg daarna naar links en tik op Opgezegd.") }
            if !papers.isEmpty { Section("Uit je documenten") { ForEach(papers) { d in Button { editing = Subscription(name: d.title, price: 0, renews: d.expiry(library.expiryField).flatMap { Samen.day($0) }, document: d.id) } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text(d.title); Text("Loopt tot \(DocumentsView.date(d.expiry(library.expiryField) ?? "") ?? "")").font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer(); Image(systemName: "plus.circle").foregroundStyle(Theme.tint) } }.foregroundStyle(Color.primary) } } }
        }
        .pageTitle("Abonnementen")
        .task { if store.containers.isEmpty { await store.loadContainers() }; if !library.hasLoaded || library.documents.isEmpty { await library.load(services.paperless(store)) } }
        .sheet(item: $editing) { s in NavigationStack { SubscriptionEditor(item: s) { new in text = Box.text(Box.read(text, [Subscription]()).filter { $0.id != new.id } + [new]) } }.lockable() }
    }
}
private struct SubscriptionEditor: View {
    @State var item: Subscription
    let save: (Subscription) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var price = ""
    @State private var hasDate = false
    @State private var date = Date()
    @State private var remind = true
    var body: some View {
        Form {
            Section { TextField("Naam", text: $item.name); HStack { Text("Prijs"); Spacer(); Text("€"); TextField("9,99", text: $price).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90) }; Picker("Per", selection: $item.every) { ForEach(Subscription.Every.allCases, id: \.self) { Text($0.rawValue) } } }
            Section { Toggle("Verlengt of opzeggen voor", isOn: $hasDate); if hasDate { DatePicker("Datum", selection: $date, displayedComponents: .date).environment(\.locale, nl); if HomePick.reminders(status.states) != nil { Toggle("Herinner me een maand ervoor", isOn: $remind) } } }
            Section { HStack { Text("Hoe blij ben je ermee?"); Spacer(); ForEach(1...5, id: \.self) { n in Button { item.rating = n } label: { Image(systemName: n <= item.rating ? "star.fill" : "star").foregroundStyle(Theme.warm) }.buttonStyle(.borderless).accessibilityLabel("\(n) sterren") } } }
        }
        .pageTitle(item.name.isEmpty ? "Abonnement" : item.name).navigationBarTitleDisplayMode(.inline)
        .onAppear { if item.price > 0 { price = String(format: "%.2f", item.price).replacingOccurrences(of: ".", with: ",") }; if let d = item.renews { hasDate = true; date = d } }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { finish() }.disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty) } }
    }
    private func finish() {
        let old = item.renews
        item.price = Saved.amount(price) ?? 0; item.renews = hasDate ? date : nil; save(item)
        if hasDate, remind, old != date, let list = HomePick.reminders(status.states), let when = Calendar.current.date(byAdding: .month, value: -1, to: date).map({ max($0, Date().addingTimeInterval(86400)) }) {
            Task { do { try await services.homeAssistant?.addReminder(list.id, "\(item.name): opzeggen of houden?", when, hasTime: false) } catch { store.show("Herinnering", error) } }
        }
        dismiss()
    }
}

// MARK: Geheugen van het huis

struct MemoryView: View {
    @AppStorage(Remember.key) private var text = ""
    @State private var search = ""
    @State private var editing: Remember?
    var body: some View {
        let list = Box.read(text, [Remember]()).sorted { $0.date > $1.date }
        let shown = search.isEmpty ? list : Remember.isQuestion(search) ? Remember.find(list, search) : list.filter { Match.hit(search, [$0.thing, $0.place]) }
        List {
            Section { Button("Onthoud waar iets ligt", systemImage: "plus") { editing = Remember(thing: "", place: "") } } footer: { Text("Je kunt het ook zeggen bij Vraag het je huis: \"het paspoort ligt in de bovenste la\". Bewaar hier geen pincodes of wachtwoorden.") }
            ForEach(shown) { r in
                Button { editing = r } label: { VStack(alignment: .leading, spacing: 2) { Text(r.thing.capitalizedFirst).font(.body.weight(.semibold)); Text(r.place.capitalizedFirst); Text("Sinds \(Format.day(r.date).lowercased())").font(.system(size: 13)).foregroundStyle(Theme.muted) } }.foregroundStyle(Color.primary)
                    .swipeActions { Button("Vergeet", role: .destructive) { text = Box.text(list.filter { $0.id != r.id }) } }
            }
            if !search.isEmpty && shown.isEmpty { Text("Dat weet ik niet. Heb je onder de kat gekeken?").foregroundStyle(Theme.muted) }
        }
        .searchable(text: $search, prompt: "Waar ligt…")
        .pageTitle("Waar ligt het?")
        .sheet(item: $editing) { r in NavigationStack { MemoryEditor(item: r) { new in var c = new; c.date = Date(); text = Box.text(Box.read(text, [Remember]()).filter { $0.id != c.id } + [c]) } }.lockable() }
    }
}
private struct MemoryEditor: View {
    @State var item: Remember
    let save: (Remember) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form { TextField("Wat? Bijvoorbeeld paspoort", text: $item.thing); TextField("Waar? Bijvoorbeeld bovenste la, slaapkamer", text: $item.place, axis: .vertical) }
            .pageTitle("Onthouden").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { save(item); dismiss() }.disabled(item.thing.trimmingCharacters(in: .whitespaces).isEmpty || item.place.trimmingCharacters(in: .whitespaces).isEmpty) } }
    }
}

// MARK: Kattenpaspoort

struct PetsView: View {
    @AppStorage(Pet.key) private var text = ""
    @AppStorage(Pet.vetKey) private var vet = ""
    @Environment(\.openURL) private var openURL
    var body: some View {
        let list = Box.read(text, [Pet]())
        List {
            ForEach(list) { p in
                Section {
                    NavigationLink { PetView(id: p.id) } label: {
                        HStack(spacing: 14) { PetPicture(id: p.id).frame(width: 60, height: 60).clipShape(Circle()); VStack(alignment: .leading, spacing: 3) { Text(p.name).font(.title3.weight(.semibold)); Text([p.age(), p.weights.max { $0.date < $1.date }.map { "\(Self.kilo($0.kilo)) kg" }].compactMap { $0 }.joined(separator: ", ")).foregroundStyle(Theme.muted) } }
                    }
                    if let alarm = p.weightAlarm() { Label(alarm, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
                    ForEach(p.care.filter { $0.daysLeft() <= 14 }) { c in Label(c.daysLeft() < 0 ? "\(c.name) was \(-c.daysLeft()) dagen geleden nodig" : "\(c.name) \(c.daysLeft() == 0 ? "vandaag" : "over \(c.daysLeft()) dagen")", systemImage: "syringe").foregroundStyle(Theme.warm) }
                }
            }
            Section { Button("Voeg een kat toe", systemImage: "plus") { var p = Pet(); p.name = "Kat \(list.count + 1)"; text = Box.text(list + [p]) } }
            Section { HStack { Label("Dierenarts", systemImage: "phone"); Spacer(); TextField("Telefoonnummer", text: $vet).keyboardType(.phonePad).multilineTextAlignment(.trailing) }; if let url = URL(string: "tel:\(vet.filter { $0.isNumber || $0 == "+" })"), vet.count > 5 { Button("Bel de dierenarts", systemImage: "phone.fill") { openURL(url) } } }
        }
        .pageTitle("Kattenpaspoort")
    }
    static func kilo(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
}
private struct PetPicture: View {
    let id: String
    @AppStorage(Pet.photosKey) private var text = ""
    static func save(_ image: UIImage?, _ id: String) {
        let d = UserDefaults.standard
        var all = Box.read(d.string(forKey: Pet.photosKey) ?? "", [String: Data]())
        all[id] = image?.fitted(320).jpegData(compressionQuality: 0.7)
        d.set(Box.text(all), forKey: Pet.photosKey)
    }
    var body: some View { if let image = Box.read(text, [String: Data]())[id].flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFill() } else { ZStack { Theme.accent.opacity(0.2); Image(systemName: "cat.fill").font(.title2).foregroundStyle(Theme.muted) } } }
}
private struct PetView: View {
    let id: String
    @AppStorage(Pet.key) private var text = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var photo: PhotosPickerItem?
    @State private var weight = ""
    @State private var asks = false
    @State private var weighs = false
    @State private var library = DocumentLibrary.shared
    private var pet: Pet { Box.read(text, [Pet]()).first { $0.id == id } ?? Pet() }
    private func change(_ edit: (inout Pet) -> Void) { var all = Box.read(text, [Pet]()); if let i = all.firstIndex(where: { $0.id == id }) { edit(&all[i]); text = Box.text(all) } }
    private func bind<T>(_ path: WritableKeyPath<Pet, T>) -> Binding<T> { Binding(get: { pet[keyPath: path] }, set: { v in change { $0[keyPath: path] = v } }) }
    var body: some View {
        let p = pet, weights = p.weights.sorted { $0.date < $1.date }
        List {
            Section {
                HStack { Spacer(); PhotosPicker(selection: $photo, matching: .images) { PetPicture(id: id).frame(width: 120, height: 120).clipShape(Circle()) }.buttonStyle(.plain).accessibilityLabel("Kies een foto"); Spacer() }
                TextField("Naam", text: bind(\.name)); TextField("Chipnummer", text: bind(\.chip)).keyboardType(.numberPad)
                DatePicker("Geboren", selection: Binding(get: { p.born ?? Date() }, set: { v in change { $0.born = v } }), in: ...Date(), displayedComponents: .date).environment(\.locale, nl)
            }
            Section("Gewicht") {
                if weights.count > 1 { Chart(weights) { LineMark(x: .value("Dag", $0.date), y: .value("kg", $0.kilo)).foregroundStyle(Theme.barBlue); PointMark(x: .value("Dag", $0.date), y: .value("kg", $0.kilo)).foregroundStyle(Theme.barBlue) }.chartYScale(domain: .automatic(includesZero: false)).frame(height: 140).padding(.vertical, 8) }
                ForEach(weights.suffix(4).reversed()) { w in LabeledContent(Format.day(w.date), value: "\(PetsView.kilo(w.kilo)) kg") }
                Button("Weeg en vul in", systemImage: "scalemass") { weighs = true }
            }
            Section {
                ForEach(p.care) { c in
                    VStack(alignment: .leading, spacing: 6) { HStack { Text(c.name).font(.body.weight(.semibold)); Spacer(); Text(c.daysLeft() < 0 ? "Te laat" : "Over \(c.daysLeft()) dagen").foregroundStyle(c.daysLeft() <= 14 ? Theme.warm : Theme.muted) }; HStack { Text("Laatst \(Format.day(c.last).lowercased()), elke \(c.months) maanden").font(.system(size: 14)).foregroundStyle(Theme.muted); Spacer(); Button("Vandaag gedaan") { done(c) }.font(.system(size: 14, weight: .semibold)) } }.buttonStyle(.borderless)
                        .swipeActions { Button("Verwijder", role: .destructive) { change { $0.care.removeAll { $0.id == c.id } } } }
                }
                Menu { ForEach(Pet.usual, id: \.0) { name, months in Button("\(name), elke \(months == 1 ? "maand" : "\(months) maanden")") { change { $0.care.append(.init(name: name, last: Date(), months: months)) } } } } label: { Label("Voeg verzorging toe", systemImage: "plus") }
            } header: { Text("Verzorging") } footer: { Text("Tik je op Vandaag gedaan, dan zet de app de volgende keer in je herinneringen. Vraag je dierenarts welke termijn bij jouw kat past.") }
            Section("Papieren") {
                ForEach(library.documents.filter { p.documents.contains($0.id) }) { d in NavigationLink { DocumentView(document: d, catalog: $library.catalog) {} } label: { Text(d.title) } }
                Menu { ForEach(library.documents.prefix(40)) { d in Button(d.title) { change { if !$0.documents.contains(d.id) { $0.documents.append(d.id) } } } } } label: { Label("Koppel een document", systemImage: "paperclip") }
            }
            Section("Bijzonderheden") { TextField("Voer, medicijnen, allergieën, karakter", text: bind(\.notes), axis: .vertical).lineLimit(2...8) }
            Section { Button("Verwijder \(p.name)", role: .destructive) { asks = true } }
        }
        .pageTitle(p.name)
        .task { if library.documents.isEmpty { if store.containers.isEmpty { await store.loadContainers() }; await library.load(services.paperless(store)) } }
        .onChange(of: photo) { _, item in Task { if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) { PetPicture.save(image, id) } } }
        .alert("Hoeveel kilo?", isPresented: $weighs) { TextField("4,3", text: $weight).keyboardType(.decimalPad); Button("Bewaar") { if let k = Saved.amount(weight), (0.1...30).contains(k) { change { $0.weights.append(.init(date: Date(), kilo: k)) } }; weight = "" }; Button("Annuleer", role: .cancel) {} } message: { Text("Tip: ga zelf op de weegschaal met en zonder kat. Het verschil is de kat.") }
        .confirmationDialog("\(p.name) uit de app halen?", isPresented: $asks, titleVisibility: .visible) { Button("Verwijder", role: .destructive) { PetPicture.save(nil, id); dismiss(); text = Box.text(Box.read(text, [Pet]()).filter { $0.id != id }) } } message: { Text("De kat zelf blijft gewoon wonen.") }
    }
    private func done(_ c: Pet.Care) {
        change { if let i = $0.care.firstIndex(where: { $0.id == c.id }) { $0.care[i].last = Date() } }
        guard let list = HomePick.reminders(status.states), let next = Calendar.current.date(byAdding: .month, value: c.months, to: Date()) else { return }
        Task { do { try await services.homeAssistant?.addReminder(list.id, "\(pet.name): \(c.name.lowercased())", next, hasTime: false) } catch { store.show("Herinnering", error) } }
    }
}
extension UIImage {
    func fitted(_ side: CGFloat) -> UIImage {
        let scale = min(side / max(size.width, size.height), 1), new = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: new, format: format).image { _ in draw(in: CGRect(origin: .zero, size: new)) }
    }
}

// MARK: Wekker

struct WakeView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @AppStorage(WakePlan.key) private var text = ""
    @AppStorage(WakeStore.lampKey) private var lamp = ""
    @AppStorage(Saved.key) private var savedText = ""
    @State private var dates: [Date] = []
    @State private var error: String?
    @State private var isBusy = false
    @State private var once = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date().addingTimeInterval(86400)) ?? Date()
    var body: some View {
        let plan = Box.read(text, WakePlan()), saved = Box.read(savedText, Saved())
        List {
            if Wake.isAvailable {
                Section {
                    Toggle("Wek me voor mijn dienst", isOn: bind(plan, \.isOn))
                    Stepper("\(plan.before) minuten ervoor", value: bind(plan, \.before), in: 30...240, step: 5)
                    Stepper("Snooze duurt \(plan.snooze) minuten", value: bind(plan, \.snooze), in: 3...15)
                } footer: { Text("De tijden komen uit je rooster. Op een vrije dag gaat er niets af. Open de app af en toe, dan zet hij de wekkers voor de komende diensten.") }
                Section { HStack { DatePicker("Eén keer", selection: $once, in: Date()...).environment(\.locale, nl); Button("Zet") { run(once) }.buttonStyle(.borderedProminent).tint(Theme.accent) } }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) } }
                Section("Deze wekkers staan") { if dates.isEmpty { Text("Nog geen").foregroundStyle(Theme.muted) }; ForEach(dates, id: \.self) { d in Label("\(Format.day(d)) om \(d.clock)", systemImage: "alarm").swipeActions { if WakeStore.once.contains(where: { abs($0.timeIntervalSince(d)) < 30 }) { Button("Verwijder", role: .destructive) { WakeStore.once = WakeStore.once.filter { abs($0.timeIntervalSince(d)) >= 30 }; run(nil) } } } } }
                Section {
                    Toggle("Lamp feller bij elke snooze", isOn: bind(plan, \.light))
                    if plan.light { Picker("Lamp", selection: $lamp) { Text("Kies").tag(""); ForEach(status.states.filter { $0.isLamp && $0.isAvailable }) { Text($0.shortName).tag($0.id) } } }
                } footer: { Text("Zet de lamp eerst aan met 40%, dan 75%, dan is het gewoon dag.") }
            } else { Section { Label("Deze wekker werkt vanaf iOS 26. Werk je iPhone bij in Instellingen, Algemeen, Software-update.", systemImage: "alarm.waves.left.and.right") } }
            Section { VStack(alignment: .leading, spacing: 4) { Text("Snoozepot").foregroundStyle(Theme.muted); Text(Saved.money(saved.snoozed)).font(.system(size: 34, weight: .bold)); Text("\(saved.snoozes) keer gesnoozed, \(Saved.money(saved.perSnooze)) per keer").font(.system(size: 14)).foregroundStyle(Theme.muted) }.padding(.vertical, 6) } footer: { Text("Dit telt alleen op. Of je het echt opzij zet, is tussen jou en je bank.") }
            Section { Label("Laat de eerste week ook je gewone wekker aan staan. Vertrouwen moet groeien.", systemImage: "hand.raised").foregroundStyle(Theme.muted) }
        }
        .pageTitle("Wekker")
        .task { if status.states.isEmpty { await status.loadHome(services) }; dates = Wake.dates }
        .onChange(of: lamp) { _, _ in WakeStore.prepare(services, on: plan.isOn || !WakeStore.once.isEmpty) }
    }
    private func bind<T>(_ plan: WakePlan, _ path: WritableKeyPath<WakePlan, T>) -> Binding<T> { Binding(get: { plan[keyPath: path] }, set: { v in var p = plan; p[keyPath: path] = v; text = Box.text(p); run(nil) }) }
    private func run(_ extra: Date?) { Task { try? await Task.sleep(for: .milliseconds(400)); error = await Wake.plan(services, extra: extra); dates = Wake.dates } }
}

// MARK: Tycoon

struct TycoonView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage(Saved.key) private var savedText = ""
    @State private var facts = Tycoon.Facts()
    @State private var library = DocumentLibrary.shared
    @State private var hasLoaded = false
    var body: some View {
        let game = Tycoon(facts), won = game.medals.filter(\.isWon)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Niveau \(game.level)").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    Text(game.title).font(.system(size: 30, weight: .bold)).minimumScaleFactor(0.7).lineLimit(1)
                    Text("\(game.income) munten per dag").foregroundStyle(.white.opacity(0.85))
                    Town(buildings: game.buildings).frame(height: 130).padding(.top, 8)
                }
                .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).padding(20)
                .background(LinearGradient(colors: [Theme.accent, Color(uiColor: Theme.hex("1C2340"))], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                CardSection("Je gebouwen", footer: "Alles is echt: het spel leest je huis en je server. Munten zijn nergens geldig, ook niet bij Steam.") {
                    ForEach(game.buildings) { b in
                        HStack(spacing: 13) {
                            TileIcon(icon: b.icon, color: b.health < 0.6 ? Theme.warm : nil)
                            VStack(alignment: .leading, spacing: 4) { HStack { Text(b.name).font(.body.weight(.semibold)); Spacer(); Text("Niveau \(b.level)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.tint) }; Text(b.state).font(.system(size: 14)); Text(b.tip).font(.system(size: 14)).foregroundStyle(Theme.muted); ThinBar(fraction: b.health, color: b.health < 0.6 ? Theme.warm : Theme.good) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    PanelTitle("Medailles, \(won.count) van \(game.medals.count)")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(game.medals) { m in
                            VStack(spacing: 7) { Image(systemName: m.icon).font(.system(size: 26)).foregroundStyle(m.isWon ? Theme.warm : Theme.muted).frame(height: 32); Text(m.name).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center); Text(m.how).font(.system(size: 13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center); if !m.isWon { ThinBar(fraction: m.progress, color: Theme.barBlue) } }
                                .frame(maxWidth: .infinity, minHeight: 130).padding(12).card(20, highlighted: m.isWon)
                        }
                    }
                }
            }
            .padding(18)
        }
        .pageTitle("HomeHub Tycoon")
        .refreshable { await load() }
        .task(id: "\(services.homeAssistantURL?.absoluteString ?? "")\(store.address?.absoluteString ?? "")") { await load() }
    }
    private func load() async {
        if status.states.isEmpty { await status.loadHome(services) }
        if store.containers.isEmpty { await store.loadContainers() }
        if store.updates.isEmpty { await store.loadContainerExtras() }
        await store.loadArray(); await status.loadBackups(store, services); await Together.shared.load(services, store)
        if library.documents.isEmpty { await library.load(services.paperless(store)) }
        var f = Tycoon.Facts()
        if let id = HomePick.meter(status.states)?.id, let days = try? await services.homeAssistant?.statistics([id], since: Date().addingTimeInterval(-15 * 86400), period: "day", kind: "change")[id] {
            let today = Calendar.current.startOfDay(for: Date()), week = today.addingTimeInterval(-7 * 86400), before = today.addingTimeInterval(-14 * 86400)
            f.kwhWeek = days.filter { $0.date >= week && $0.date < today }.reduce(0) { $0 + max($1.value, 0) }
            f.kwhBefore = days.filter { $0.date >= before && $0.date < week }.reduce(0) { $0 + max($1.value, 0) }
        }
        let auto = store.containers.filter { $0.autoStart || $0.isRunning }
        f.containers = auto.count; f.running = auto.filter(\.isRunning).count; f.updates = store.updatable.count
        f.backupDays = status.backups.first { $0.name == "Server" }?.date.map { max(Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: $0), to: Calendar.current.startOfDay(for: Date())).day ?? 0, 0) }
        if let s = Together.shared.state { f.choresOnTime = s.gedaan.count; f.choresLate = s.klusjes.filter { $0.nu && $0.telaat > 0 }.count; f.km = s.reis.km; f.outings = s.uitjes.filter { $0.geweest != nil }.count; f.matchesWon = (s.uitslagen ?? []).filter { !$0.goed.isEmpty }.count }
        f.documents = library.documents.count; f.saved = Box.read(savedText, Saved()).cooled
        if let c = store.array?.capacity.kilobytes, c.total.value > 0 { f.storage = c.used.value / c.total.value }
        withAnimation { facts = f }; hasLoaded = true
    }
}
/// Een stadje van je huis: elk gebouw is zo hoog als zijn niveau. 's Avonds branden de ramen.
private struct Town: View {
    let buildings: [Tycoon.Building]
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(buildings) { b in
                VStack(spacing: 5) {
                    Image(systemName: b.icon).font(.system(size: 14))
                    VStack(spacing: 5) { ForEach(0..<b.level, id: \.self) { n in HStack(spacing: 5) { ForEach(0..<2, id: \.self) { k in RoundedRectangle(cornerRadius: 2).fill((n + k) % 3 == 0 && b.health < 0.9 ? Color.white.opacity(0.18) : Color(uiColor: Theme.hex("FFD27A"))).frame(width: 9, height: 9) } } } }
                        .padding(.vertical, 8).frame(maxWidth: .infinity).background(.white.opacity(b.health < 0.6 ? 0.12 : 0.22), in: UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8))
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom).overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.5)).frame(height: 2) }.accessibilityHidden(true)
    }
}

// MARK: Reisdagboek

struct DiaryView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var diary = Diary.shared
    @State private var spots: [Samen.Spot] = []
    @State private var month = Date()
    @State private var asks = false
    @State private var error: String?
    private var range: DateInterval { Calendar.current.dateInterval(of: .month, for: month) ?? DateInterval(start: month, duration: 86400) }
    var body: some View {
        let days = Dictionary(grouping: spots) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        List {
            if !spots.isEmpty {
                Section { Map { ForEach(spots) { s in Marker(s.naam?.isEmpty == false ? s.naam! : s.date.clock, systemImage: "mappin", coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon)).tint(Theme.barBlue) }; MapPolyline(coordinates: spots.sorted { $0.op < $1.op }.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }).stroke(Theme.barBlue.opacity(0.7), lineWidth: 3) }.frame(height: 280).listRowInsets(EdgeInsets()) }
            }
            Section { HStack { step(-1, "chevron.left", "Vorige maand"); Spacer(); Text(month.formatted(Date.FormatStyle(locale: nl).month(.wide).year()).capitalizedFirst).font(.body.weight(.semibold)); Spacer(); step(1, "chevron.right", "Volgende maand") }.buttonStyle(.borderless) }
            ForEach(days, id: \.key) { day, list in Section(day.formatted(Date.FormatStyle(locale: nl).weekday(.wide).day().month(.wide)).capitalizedFirst) { ForEach(list.sorted { $0.op < $1.op }) { s in HStack { Text(s.naam?.isEmpty == false ? s.naam! : "Onbekende plek"); Spacer(); Text(s.date.clock + (s.end.map { " tot \($0.clock)" } ?? "")).foregroundStyle(Theme.muted).monospacedDigit() } } } }
            if spots.isEmpty { Section { Text(diary.isOn ? "Deze maand nog niets. Plekken komen erbij als je ergens een tijdje bent." : "Zet hieronder aan, dan houdt de app bij waar je bent geweest.").foregroundStyle(Theme.muted) } }
            if let error { Section { Label(error, systemImage: "wifi.exclamationmark").foregroundStyle(Theme.warm) } }
            Section {
                Toggle("Houd mijn reizen bij", isOn: Binding(get: { diary.isOn }, set: { diary.turn($0) }))
                Button("Wis het hele dagboek", role: .destructive) { asks = true }
            } footer: { Text((diary.isRefused ? "De app mag je locatie niet zien. Zet Locatie op Altijd bij HomeHub in de Instellingen van je iPhone. " : "") + "Alleen jouw plekken, op je eigen server. Anne en de tablet kunnen dit niet zien. Voor de naam van een plek vraagt je iPhone het adres op bij Apple. Zet je de schakelaar uit, dan stopt het meteen.") }
        }
        .pageTitle("Reisdagboek")
        .refreshable { await load() }
        .task(id: month) { if store.extra?.samen == nil { await store.loadExtra() }; await load() }
        .confirmationDialog("Alles wissen?", isPresented: $asks, titleVisibility: .visible) { Button("Wis alles", role: .destructive) { Task { do { try await diary.erase(services.samen(store)); await load() } catch { self.error = error.localizedDescription } } } } message: { Text("Ook wat op je server staat. Dit kan niet terug.") }
    }
    private func step(_ n: Int, _ icon: String, _ label: String) -> some View { Button { month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month } label: { Image(systemName: icon).fontWeight(.bold).frame(width: 40, height: 36) }.accessibilityLabel(label) }
    private func load() async {
        let client = services.samen(store); await diary.send(client)
        do { let list = try await client?.diary(from: range.start, to: range.end) ?? []; let extra = diary.waiting.filter { w in range.contains(w.date) && !list.contains { $0.op == w.op } }; spots = list + extra; error = client == nil ? "Je server is nu niet bereikbaar." : nil } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

// MARK: Installatie

struct InstallView: View {
    var body: some View {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }.flatMap(InstallProfile.parse)
        List {
            Section { LabeledContent("Versie", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))"); LabeledContent("App-id", value: Bundle.main.bundleIdentifier ?? "") }
            if let p = profile { Section { LabeledContent("Profiel", value: p.name); if let d = p.expires { LabeledContent("Werkt tot", value: d.formatted(Date.FormatStyle(locale: nl).day().month(.wide).year())) }; row("Widgets en deelmenu", p.isWild || p.groups); row("Eigen meldingen", p.push); row("Apple Gezondheid", p.health) } footer: { Text("Dit staat in het profiel waarmee de app is ondertekend.") } }
            else { Section { Text("In deze installatie zit geen profiel om te lezen.").foregroundStyle(Theme.muted) } }
        }
        .pageTitle("Deze installatie")
    }
    private func row(_ t: String, _ on: Bool) -> some View { LabeledContent(t) { Label(on ? "Kan" : "Kan niet", systemImage: on ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(on ? Theme.good : Theme.muted) } }
}
