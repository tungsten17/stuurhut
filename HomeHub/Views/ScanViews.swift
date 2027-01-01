import AVFoundation
import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private let nl = Locale(identifier: "nl_NL")

// MARK: Foto's en filmpjes inladen

/// Een filmpje uit je foto's, als kopie in de tijdelijke map.
private struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { got in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("scan-\(UUID().uuidString).mov")
            try FileManager.default.copyItem(at: got.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}
enum Frames {
    /// Haalt een handvol beelden uit een filmpje, netjes verdeeld. De rest van het filmpje gaat nergens heen.
    static func from(_ url: URL, limit: Int = 9) async -> [UIImage] {
        let asset = AVURLAsset(url: url), seconds = (try? await asset.load(.duration).seconds) ?? 0
        guard seconds > 0 else { return [] }
        let maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true; maker.maximumSize = CGSize(width: 1280, height: 1280)
        maker.requestedTimeToleranceBefore = CMTime(seconds: 0.3, preferredTimescale: 600); maker.requestedTimeToleranceAfter = CMTime(seconds: 0.3, preferredTimescale: 600)
        let count = min(max(Int(seconds / 1.5), 3), limit)
        var all: [UIImage] = []
        for i in 0..<count { if let shot = try? await maker.image(at: CMTime(seconds: seconds * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)).image { all.append(UIImage(cgImage: shot)) } }
        return all
    }
}
/// Filmt met de camera, hooguit een halve minuut.
struct MoviePicker: UIViewControllerRepresentable {
    let done: (URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.mediaTypes = [UTType.movie.identifier]; c.cameraCaptureMode = .video; c.videoMaximumDuration = 30; c.videoQuality = .typeHigh; c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (URL?) -> Void
        init(_ done: @escaping (URL?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { done(info[.mediaURL] as? URL) }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

// MARK: Kast scannen

/// Maak foto's of een filmpje van de koelkast of kast. De app zoekt uit wat er ligt en jij zet het in de voorraad.
struct StockScanView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @State private var place = "Koelkast"
    @State private var items: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var camera = false
    @State private var films = false
    @State private var step: String?
    @State private var error: String?
    @State private var finds: [StockFind] = []
    @State private var gone: Set<String> = []
    @State private var isAll = false
    @State private var saved: Int?
    private var stock: [Samen.Stock] { Together.shared.state?.voorraad ?? [] }
    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        List {
            if let saved { Section { Label(saved == 1 ? "1 ding staat in de voorraad." : "\(saved) dingen staan in de voorraad.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good); Button("Scan nog een kast", systemImage: "arrow.counterclockwise") { reset() } } }
            else {
                Section {
                    Picker("Wat scan je?", selection: $place) { ForEach(["Koelkast", "Vriezer", "Kast", "Berging"], id: \.self) { Text($0) } }
                    if hasCamera {
                        Button { camera = true } label: { Label("Maak een foto", systemImage: "camera").fontWeight(.semibold) }
                        Button { films = true } label: { Label("Maak een filmpje", systemImage: "video") }
                    }
                    PhotosPicker(selection: $items, maxSelectionCount: 8, matching: .any(of: [.images, .videos])) { Label("Kies foto's of een filmpje", systemImage: "photo.on.rectangle") }
                    if !images.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(Array(images.enumerated()), id: \.offset) { i, image in
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(alignment: .topTrailing) { Button { images.remove(at: i) } label: { Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6)) }.buttonStyle(.borderless).padding(4).accessibilityLabel("Haal beeld \(i + 1) weg") }
                        } } }
                        Button { look() } label: { HStack { Text(step ?? "Kijk wat er ligt").fontWeight(.semibold); Spacer(); if step != nil { ProgressView() } } }.disabled(step != nil)
                    } else if let step { HStack { Text(step); Spacer(); ProgressView() } }
                    if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
                } footer: { Text("Film rustig, plank voor plank. Uit een filmpje pakt de app een paar beelden. Die gaan naar je AI-dienst in Home Assistant en worden daarna gewist.") }
                if !finds.isEmpty {
                    Section {
                        ForEach($finds) { $f in FindRow(find: $f, known: StockFind.known(f.name, in: stock)) }
                    } header: { Text("Dit zag ik") } footer: { Text("Haal het vinkje weg bij wat niet klopt. Tik op een naam om hem te verbeteren. Wat al in de voorraad stond, staat uit.") }
                    Section {
                        Toggle("Dit is alles wat er ligt", isOn: $isAll)
                        if isAll {
                            let list = StockFind.gone(finds, in: stock, place: place)
                            if list.isEmpty { Text("Niets ontbreekt.").foregroundStyle(Theme.muted) }
                            ForEach(list) { v in Button { if !gone.insert(v.id).inserted { gone.remove(v.id) } } label: { HStack { Image(systemName: gone.contains(v.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(gone.contains(v.id) ? Theme.warm : Theme.muted); Text(v.naam).foregroundStyle(Color.primary); Spacer(); Text("Op?").foregroundStyle(Theme.muted) } } }
                        }
                    } footer: { if isAll { Text("Deze dingen staan wel in de voorraad, maar zag ik niet. Tik aan wat echt op is.") } }
                    Section { Button { Task { await save() } } label: { HStack { Text(saveTitle).fontWeight(.semibold); Spacer(); if step != nil { ProgressView() } } }.disabled(step != nil || (finds.allSatisfy { !$0.isOn } && gone.isEmpty)) }
                }
            }
        }
        .pageTitle("Kast scannen")
        .task(id: services.homeAssistantURL) { if store.extra?.samen == nil { await store.loadExtra() }; if status.states.isEmpty { await status.loadHome(services) }; await Together.shared.load(services, store) }
        .onChange(of: items) { _, new in if !new.isEmpty { Task { await load(new) } } }
        .fullScreenCover(isPresented: $camera) { CameraPicker { new in camera = false; if let new { images.append(new.fitted(1280)) } }.ignoresSafeArea() }
        .fullScreenCover(isPresented: $films) { MoviePicker { url in films = false; if let url { Task { step = "Beelden uitzoeken…"; images += await Frames.from(url); try? FileManager.default.removeItem(at: url); step = nil } } }.ignoresSafeArea() }
        .sensoryFeedback(.success, trigger: saved) { $1 != nil }
    }
    private var saveTitle: String { let n = finds.filter(\.isOn).count; return n == 0 ? "Werk de voorraad bij" : n == 1 ? "Zet 1 ding in de voorraad" : "Zet \(n) dingen in de voorraad" }
    private func reset() { saved = nil; images = []; finds = []; gone = []; isAll = false; items = []; error = nil }
    private func load(_ new: [PhotosPickerItem]) async {
        step = "Beelden uitzoeken…"; defer { step = nil; items = [] }
        for i in new {
            if i.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) { if let movie = try? await i.loadTransferable(type: PickedMovie.self) { images += await Frames.from(movie.url); try? FileManager.default.removeItem(at: movie.url) } }
            else if let data = try? await i.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image.fitted(1280)) }
        }
        if images.isEmpty { error = "Hier kan ik geen beeld uit halen." }
    }
    private func look() {
        guard let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { error = "Er is geen AI-dienst gevonden in Home Assistant."; return }
        error = nil; step = "Even kijken wat er ligt…"
        // Meer dan twaalf beelden maakt het alleen trager. Neem er dan een paar verspreid.
        let most = images.count <= 12 ? images : stride(from: 0, to: images.count, by: max(images.count / 12, 1)).prefix(12).map { images[$0] }
        let jpegs = most.compactMap { $0.jpegData(compressionQuality: 0.7) }, place = place
        Task {
            defer { step = nil }
            do {
                var new = StockFind.parse(try await home.look(jpegs, StockFind.question(place), entity: brain.id), place: place)
                if new.isEmpty { error = "Ik herken hier geen eten in. Probeer foto's van dichterbij."; return }
                for i in new.indices where StockFind.known(new[i].name, in: stock) != nil { new[i].isOn = false }
                finds = new
            } catch { self.error = error.localizedDescription }
        }
    }
    private func save() async {
        step = "Bewaren…"; defer { step = nil }
        var n = 0
        for i in finds.indices where finds[i].isOn {
            if await StockSaver.add(finds[i], services, store) { finds[i].isOn = false; n += 1 } else { return }
        }
        for id in gone { _ = await Together.shared.act("voorraadaf", ["id": .string(id), "alles": .bool(true)], services, store) }
        gone = []; saved = n
    }
}
@MainActor enum StockSaver {
    static func add(_ f: StockFind, _ services: ServicesStore, _ store: ServerStore) async -> Bool {
        var data: [String: JSONValue] = ["naam": .string(f.name.capitalizedFirst), "plek": .string(f.place), "aantal": .number(Double(f.count))]
        if let d = f.days, let date = Calendar.current.date(byAdding: .day, value: d, to: Date()) { data["houdbaar"] = .string(Samen.text(date)) }
        return await Together.shared.act("voorraadbij", data, services, store)
    }
}
private struct FindRow: View {
    @Binding var find: StockFind
    var known: Samen.Stock?
    var showsPlace = false
    var body: some View {
        HStack(spacing: 12) {
            Button { find.isOn.toggle() } label: { Image(systemName: find.isOn ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(find.isOn ? Theme.tint : Theme.muted) }.buttonStyle(.borderless).accessibilityLabel(find.isOn ? "Haal \(find.name) weg" : "Neem \(find.name) mee")
            VStack(alignment: .leading, spacing: 2) {
                TextField("Naam", text: $find.name)
                HStack(spacing: 6) {
                    if let known { Text("Staat er al (\(known.aantal))") }
                    Menu(find.days.map { $0 == 1 ? "nog 1 dag goed" : "nog \($0) dagen goed" } ?? "geen datum") { Button("Geen datum") { find.days = nil }; ForEach([1, 2, 3, 5, 7, 10, 14, 21, 30, 60, 90], id: \.self) { d in Button(d == 1 ? "1 dag" : "\(d) dagen") { find.days = d } } }
                    if showsPlace { Menu(find.place) { ForEach(["Kast", "Koelkast", "Vriezer", "Berging"], id: \.self) { p in Button(p) { find.place = p } } } }
                }
                .font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            Stepper("\(find.count)", value: $find.count, in: 1...99).fixedSize()
        }
        .opacity(find.isOn ? 1 : 0.6)
    }
}

// MARK: Bestelling van Picnic

/// Picnic geeft geen lijst van wat er bezorgd is. De server onthoudt daarom wat er in de wagen lag toen hij leeg ging.
struct PicnicStockView: View {
    let cart: Samen.Cart
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var finds: [StockFind] = []
    @State private var isBusy = false
    var body: some View {
        List {
            Section { ForEach($finds) { $f in FindRow(find: $f, known: nil, showsPlace: true) } } header: { Text("Dit lag in je wagen") } footer: { Text("Je wagen ging leeg op \(cart.date.dayAndClock.lowercased()). Zet het pas in de voorraad als het bezorgd is, en haal het vinkje weg bij wat er niet bij zat.") }
            Section {
                Button { Task { await save() } } label: { HStack { Text("Zet \(finds.filter(\.isOn).count) in de voorraad").fontWeight(.semibold); Spacer(); if isBusy { ProgressView() } } }.disabled(isBusy || finds.allSatisfy { !$0.isOn })
                Button("Dit was geen bestelling") { Task { if await Together.shared.act("picnicklaar", [:], services, store) { dismiss() } } }.disabled(isBusy)
            }
        }
        .pageTitle("Picnic-bestelling").navigationBarTitleDisplayMode(.inline)
        .onAppear { if finds.isEmpty { finds = cart.items.map { StockFind(name: $0, count: 1, place: "Kast", days: nil) } } }
    }
    private func save() async {
        isBusy = true; defer { isBusy = false }
        for i in finds.indices where finds[i].isOn { if await StockSaver.add(finds[i], services, store) { finds[i].isOn = false } else { return } }
        if await Together.shared.act("picnicklaar", [:], services, store) { dismiss() }
    }
}

// MARK: Koken met wat op moet

struct UseUpView: View {
    var day = Date()
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @State private var ideas: [FridgeIdea] = []
    @State private var step: String?
    @State private var error: String?
    @State private var draft: RecipeDraft?
    @State private var order: Order?
    @State private var planned: Set<String> = []
    private struct Order: Identifiable { let id = UUID(); let items: [String] }
    private var stock: [Samen.Stock] { Together.shared.state?.voorraad ?? [] }
    private var soon: [Samen.Stock] { stock.filter { ($0.days() ?? 999) <= 7 }.sorted { ($0.days() ?? 999) < ($1.days() ?? 999) } }
    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.startOfDay(for: Date())) } }
    var body: some View {
        List {
            Section("Moet snel op") {
                if Together.shared.state == nil { HStack { Text("Voorraad ophalen…"); Spacer(); ProgressView() } }
                else if stock.isEmpty { Text("Je voorraad is nog leeg.").foregroundStyle(Theme.muted); ExtraRow(extra: .stockScan) }
                else if soon.isEmpty { Text("Niets binnen een week. Netjes.").foregroundStyle(Theme.muted) }
                ForEach(soon.prefix(12)) { v in LabeledContent(v.naam, value: v.expiry() ?? "") }
            }
            if !stock.isEmpty {
                Section { Button { think() } label: { HStack { Label(step ?? (ideas.isEmpty ? "Bedenk drie gerechten" : "Bedenk iets anders"), systemImage: "wand.and.stars").fontWeight(.semibold); Spacer(); if step != nil { ProgressView() } } }.disabled(step != nil); if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) } } footer: { Text("De app stuurt alleen de namen uit je voorraadkast naar je AI-dienst.") }
            }
            ForEach(ideas) { i in
                Section {
                    VStack(alignment: .leading, spacing: 4) { Text(i.name).font(.body.weight(.semibold)); Text(i.why).foregroundStyle(Theme.muted); if !i.missing.isEmpty { Text("Nog nodig: \(i.missing.joined(separator: ", "))").font(.system(size: 14)) } }
                    if services.secrets[.mealie] != nil {
                        Menu { ForEach(days, id: \.self) { d in Button(Calendar.current.isDateInToday(d) || Calendar.current.isDateInTomorrow(d) ? Format.day(d) : d.formatted(Date.FormatStyle(locale: nl).weekday(.wide)).capitalizedFirst) { plan(i, d) } } } label: { Label(planned.contains(i.name) ? "Staat op het menu" : "Zet op het weekmenu", systemImage: planned.contains(i.name) ? "checkmark" : "calendar.badge.plus") }
                        Button("Maak het recept", systemImage: "book") { write(i) }.disabled(step != nil)
                    }
                    if !i.missing.isEmpty, HomePick.shoppingList(status.states) != nil { Button("Zet wat mist in Picnic", systemImage: "cart.badge.plus") { order = Order(items: i.missing) } }
                }
            }
        }
        .pageTitle("Koken met wat op moet")
        .task(id: services.homeAssistantURL) { if store.containers.isEmpty { await store.loadContainers() }; if store.extra?.samen == nil { await store.loadExtra() }; await Together.shared.load(services, store); if status.states.isEmpty { await status.loadHome(services) } }
        .sheet(item: $order) { o in NavigationStack { OrderView(items: o.items) }.lockable() }
        .sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } })) { if let draft { NavigationStack { NewRecipeView(draft: draft) }.lockable() } }
    }
    private func brain() -> (HomeAssistant, String)? { guard let home = services.homeAssistant, let b = HomePick.thinker(status.states) else { error = "Er is geen AI-dienst gevonden in Home Assistant."; return nil }; return (home, b.id) }
    private func think() {
        guard let (home, id) = brain() else { return }
        error = nil; step = "Even in de kast kijken…"
        Task { defer { step = nil }; do { if let hit = FridgeIdea.parse(try await home.generate(UseUp.question(stock), entity: id)) { ideas = hit.ideas } else { error = "Dat lukte niet. Probeer het nog eens." } } catch { self.error = error.localizedDescription } }
    }
    private func write(_ i: FridgeIdea) {
        guard let (home, id) = brain() else { return }
        error = nil; step = "Recept schrijven…"
        Task { defer { step = nil }; do { draft = RecipeDraft.parse(try await home.generate(FridgeIdea.recipe(i.name, (soon + stock).map(\.naam)), entity: id)); if draft == nil { error = "Dat werd geen recept. Probeer het nog eens." } } catch { self.error = error.localizedDescription } }
    }
    private func plan(_ i: FridgeIdea, _ d: Date) { Task { do { try await services.mealie(store)?.plan(d, recipe: nil, title: i.name); planned.insert(i.name) } catch { store.show("Weekmenu", error) } } }
}

// MARK: Kassabonnen

enum Receipts {
    static let key = "receipts"
    static func load(_ text: String) -> [Receipt] { Box.read(text, [Receipt]()).sorted { $0.date > $1.date } }
}
struct ReceiptsView: View {
    @AppStorage(Receipts.key) private var text = ""
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var step: String?
    @State private var error: String?
    @State private var fresh: Receipt?
    var body: some View {
        let all = Receipts.load(text), months = Receipt.months(all)
        List {
            Section {
                if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { camera = true } label: { Label("Maak een foto van de bon", systemImage: "camera").fontWeight(.semibold) } }
                PhotosPicker(selection: $item, matching: .images) { Label("Kies een foto", systemImage: "photo") }
                if let step { HStack { Text(step); Spacer(); ProgressView() } }
                if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
            } footer: { Text("Leg de bon glad en zorg dat hij er helemaal op staat. De foto gaat naar je AI-dienst in Home Assistant en wordt daarna gewist. De bedragen blijven op je iPhone en in je reservekopie.") }
            ForEach(months, id: \.month) { m in
                Section {
                    HStack(alignment: .firstTextBaseline) { Text(Saved.money(m.total)).font(.system(size: 28, weight: .bold)).monospacedDigit(); Spacer(); if let before = months.first(where: { $0.month < m.month }), m.month == months.first?.month { Text("vorige keer \(Saved.money(before.total))").font(.system(size: 14)).foregroundStyle(Theme.muted) } }
                    ForEach(m.shops, id: \.0) { shop, sum in VStack(spacing: 6) { HStack { Text(shop); Spacer(); Text(Saved.money(sum)).monospacedDigit().foregroundStyle(Theme.muted) }; ThinBar(fraction: m.total > 0 ? sum / m.total : 0, color: Theme.barBlue) } }
                    NavigationLink("Bonnen bekijken") { ReceiptList(month: m.month) }
                } header: { Text(m.month.formatted(Date.FormatStyle(locale: nl).month(.wide).year()).capitalizedFirst) }
            }
        }
        .overlay(alignment: .center) { if all.isEmpty, step == nil { Text("Nog geen bonnen").foregroundStyle(Theme.muted).padding(.top, 220).allowsHitTesting(false) } }
        .pageTitle("Kassabonnen")
        .task(id: services.homeAssistantURL) { if status.states.isEmpty { await status.loadHome(services) }; if store.extra?.samen == nil { await store.loadExtra() } }
        .onChange(of: item) { _, new in Task { if let data = try? await new?.loadTransferable(type: Data.self), let image = UIImage(data: data) { look(image) }; item = nil } }
        .fullScreenCover(isPresented: $camera) { CameraPicker { new in camera = false; if let new { look(new) } }.ignoresSafeArea() }
        .sheet(item: $fresh) { r in NavigationStack { ReceiptEditor(receipt: r) }.lockable() }
    }
    private func look(_ image: UIImage) {
        guard let home = services.homeAssistant, let brain = HomePick.thinker(status.states), let data = image.fitted(1800).jpegData(compressionQuality: 0.8) else { error = "Er is geen AI-dienst gevonden in Home Assistant."; return }
        error = nil; step = "Bon lezen…"
        Task { defer { step = nil }; do { if let r = Receipt.parse(try await home.look(data, Receipt.question, entity: brain.id)) { fresh = r } else { error = "Ik kan deze bon niet lezen. Probeer een scherpere foto." } } catch { self.error = error.localizedDescription } }
    }
}
private struct ReceiptList: View {
    let month: Date
    @AppStorage(Receipts.key) private var text = ""
    @State private var edit: Receipt?
    var body: some View {
        let list = Receipts.load(text).filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
        List {
            ForEach(list) { r in
                DisclosureGroup { ForEach(r.lines) { l in HStack { Text("\(l.count > 1 ? "\(l.count)× " : "")\(l.name)"); Spacer(); if let p = l.price { Text(Saved.money(p)).monospacedDigit().foregroundStyle(Theme.muted) } }.font(.system(size: 15)) } } label: {
                    HStack { VStack(alignment: .leading, spacing: 2) { Text(r.shop.isEmpty ? "Onbekend" : r.shop).fontWeight(.semibold); Text(Format.day(r.date)).font(.system(size: 14)).foregroundStyle(Theme.muted) }; Spacer(); Text(Saved.money(r.total)).monospacedDigit() }
                }
            }
            .onDelete { gone in let ids = gone.map { list[$0].id }; text = Box.text(Receipts.load(text).filter { !ids.contains($0.id) }) }
        }
        .pageTitle(month.formatted(Date.FormatStyle(locale: nl).month(.wide).year()).capitalizedFirst)
    }
}
private struct ReceiptEditor: View {
    @State var receipt: Receipt
    @AppStorage(Receipts.key) private var text = ""
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var finds: [StockFind] = []
    @State private var toStock = true
    @State private var total = ""
    @State private var isBusy = false
    @State private var isKept = false
    var body: some View {
        Form {
            Section { TextField("Winkel", text: $receipt.shop); DatePicker("Datum", selection: $receipt.date, in: ...Date(), displayedComponents: .date).environment(\.locale, nl); HStack { Text("Totaal"); Spacer(); TextField("0,00", text: $total).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 110) } }
            if !finds.isEmpty {
                Section { Toggle("Zet het eten in de voorraad", isOn: $toStock); if toStock { ForEach($finds) { $f in FindRow(find: $f, known: nil, showsPlace: true) } } }
            }
        }
        .disabled(isBusy)
        .pageTitle("Klopt dit?").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { if isBusy { ProgressView() } else { Button("Bewaar") { Task { await save() } } } } }
        .onAppear { if finds.isEmpty, total.isEmpty { total = String(format: "%.2f", receipt.total).replacingOccurrences(of: ".", with: ","); finds = receipt.lines.filter(\.isFood).map { StockFind(name: $0.name, count: $0.count, place: "Kast", days: nil) } } }
    }
    private func save() async {
        isBusy = true; defer { isBusy = false }
        receipt.total = Saved.amount(total) ?? receipt.total
        // Eerst de bon zelf, zodat die niet verdwijnt als de server even weg is.
        if !isKept { text = Box.text(Receipts.load(text) + [receipt]); isKept = true }
        if toStock { for i in finds.indices where finds[i].isOn { if await StockSaver.add(finds[i], services, store) { finds[i].isOn = false } else { return } } }
        dismiss()
    }
}
