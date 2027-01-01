import Charts
import PhotosUI
import SwiftUI

private let nl = Locale(identifier: "nl_NL")

/// De katten staan op je eigen server, zodat de site en de app hetzelfde laten zien.
private struct CatCopy: Codable { var cats: [Samen.Cat] = []; var vet: Samen.Vet? }

struct PetsView: View {
    @AppStorage(Pet.key) private var old = ""
    @AppStorage("petsMoved") private var hasMoved = false
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var adds = false
    @State private var editsVet = false
    @State private var moving: String?
    @State private var kept = CatCopy()
    private var shared: Together { .shared }
    private var cats: [Samen.Cat] { shared.state?.katten ?? kept.cats }
    private var vet: Samen.Vet? { shared.state?.dierenarts ?? kept.vet }

    var body: some View {
        let mine = Box.read(old, [Pet]()), isOffline = shared.state == nil
        List {
            if isOffline, !cats.isEmpty { Label("De server is nu niet bereikbaar. Dit is wat er het laatst stond.", systemImage: "wifi.slash").foregroundStyle(Theme.muted) }
            if !hasMoved, !mine.isEmpty, !isOffline {
                Section {
                    Text("Op deze iPhone \(mine.count == 1 ? "staat nog 1 kat" : "staan nog \(mine.count) katten"): \(mine.map(\.name).joined(separator: ", ")).")
                    Button { Task { await move(mine) } } label: { HStack { Text("Zet ze op de site").fontWeight(.semibold); Spacer(); if moving != nil { ProgressView() } } }.disabled(moving != nil)
                    if let moving { Text(moving).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                    Button("Niet nodig") { hasMoved = true }.disabled(moving != nil)
                } header: { Text("Eén keer verhuizen") } footer: { Text("Met foto, gewichten, verzorging en papieren. Staat een kat met dezelfde naam er al, dan vult de app die aan.") }
            }
            ForEach(cats) { c in
                Section {
                    NavigationLink { CatView(id: c.id, last: c) } label: {
                        HStack(spacing: 14) { CatPicture(cat: c).frame(width: 60, height: 60).clipShape(Circle()); VStack(alignment: .leading, spacing: 3) { Text(c.naam).font(.title3.weight(.semibold)); Text([c.leeftijd, c.gewichten?.last.map { "\(Self.kilo($0.kilo)) kg" }, c.verzekeraar].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(Theme.muted) } }
                    }
                    if let a = c.alarm, !a.isEmpty { Label(a, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
                    ForEach((c.zorg ?? []).filter { ($0.nog ?? 99) <= 14 }) { z in let n = z.nog ?? 0; Label(n < 0 ? "\(z.naam) was \(-n) \(-n == 1 ? "dag" : "dagen") geleden nodig" : n == 0 ? "\(z.naam) vandaag" : "\(z.naam) over \(n) \(n == 1 ? "dag" : "dagen")", systemImage: "syringe").foregroundStyle(Theme.warm) }
                }
            }
            if !isOffline { Section { Button("Voeg een kat toe", systemImage: "plus") { adds = true } } }
            Section("Dierenarts") {
                if let v = vet, !v.naam.isEmpty {
                    VStack(alignment: .leading, spacing: 3) { Text(v.naam).font(.body.weight(.semibold)); if let t = v.tijden, !t.isEmpty { Text(t).font(.system(size: 14)).foregroundStyle(Theme.muted) } }
                    call("Bel", v.telefoon, "phone.fill"); call("Bel de spoedlijn", v.spoed, "cross.case.fill")
                    if let a = v.adres, !a.isEmpty { Button(a, systemImage: "map") { if let url = URL(string: "https://maps.apple.com/?q=" + HTTP.encode(a)) { openURL(url) } } }
                    if let u = v.site.flatMap(URL.init(string:)), u.scheme?.hasPrefix("http") == true { Button("Open de site", systemImage: "safari") { openURL(u) } }
                }
                if !isOffline { Button(vet == nil ? "Vul de dierenarts in" : "Pas aan", systemImage: "pencil") { editsVet = true } }
            }
        }
        .overlay { if isOffline, cats.isEmpty { if let e = shared.error { ContentUnavailableView("Laden lukt niet", systemImage: "wifi.exclamationmark", description: Text(e)) } else { ProgressView() } } }
        .pageTitle("Kattenpaspoort")
        .refreshable { await shared.load(services, store) }
        .sheet(isPresented: $adds) { NavigationStack { CatEditor(cat: nil) }.lockable() }
        .sheet(isPresented: $editsVet) { NavigationStack { VetEditor(vet: vet ?? Samen.Vet()) }.lockable() }
        .task(id: store.address) {
            if let c = Remembered.load("katten", as: CatCopy.self)?.value { kept = c }
            if store.extra?.samen == nil { await store.loadExtra() }
            await shared.load(services, store)
            if let s = shared.state, let data = try? JSONEncoder().encode(CatCopy(cats: s.katten ?? [], vet: s.dierenarts)) { Remembered.save("katten", data, every: 0) }
        }
    }
    @ViewBuilder private func call(_ title: String, _ number: String?, _ icon: String) -> some View {
        if let number, let url = URL(string: "tel:\(number.filter { $0.isNumber || $0 == "+" })"), number.filter(\.isNumber).count > 5 { Button("\(title) \(number)", systemImage: icon) { openURL(url) } }
    }
    static func kilo(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }

    /// Zet wat op deze iPhone stond over naar de server. Wat daar al is ingevuld, blijft staan.
    private func move(_ pets: [Pet]) async {
        guard let client = services.samen(store) else { return }
        moving = "Bezig…"; defer { moving = nil }
        let photos = Box.read(UserDefaults.standard.string(forKey: Pet.photosKey) ?? "", [String: Data]())
        do {
            for p in pets {
                moving = "\(p.name) verhuist…"
                func there(_ s: Samen.State?) -> Samen.Cat? { s?.katten?.first { Match.fold($0.naam) == Match.fold(p.name.trimmingCharacters(in: .whitespaces)) } }
                let now = there(try await client.state())
                let chip = p.chip.filter(\.isNumber), isChip = (9...24).contains(chip.count)
                func keep(_ a: String?, _ b: String) -> JSONValue { .string(a.flatMap { $0.isEmpty ? nil : $0 } ?? b) }
                var data: [String: JSONValue] = ["wat": .string("bewaar"), "naam": .string(now?.naam ?? p.name), "chip": keep(now?.chip, isChip ? chip : ""), "geboren": keep(now?.geboren, p.born.map { Samen.text($0) } ?? ""),
                                                 "ras": keep(now?.ras, ""), "paspoort": keep(now?.paspoort, ""), "verzekeraar": keep(now?.verzekeraar, ""), "polis": keep(now?.polis, ""),
                                                 "notitie": keep(now?.notitie, p.notes + (isChip || p.chip.isEmpty ? "" : "\nChip: \(p.chip)")), "papieren": .array(Array(Set((now?.papieren ?? []) + p.documents)).map { .number(Double($0)) })]
                if let now { data["id"] = .string(now.id) }
                guard let cat = there(try await client.act("kat", data)) else { continue }
                let id = JSONValue.string(cat.id)
                for w in p.weights where !(cat.gewichten ?? []).contains(where: { $0.op == Samen.text(w.date) }) { try await client.act("kat", ["wat": .string("gewicht"), "id": id, "kilo": .number(w.kilo), "op": .string(Samen.text(w.date))]) }
                for c in p.care where !(cat.zorg ?? []).contains(where: { Match.fold($0.naam) == Match.fold(c.name) }) { try await client.act("kat", ["wat": .string("zorg"), "id": id, "naam": .string(c.name), "laatst": .string(Samen.text(c.last)), "maanden": .number(Double(c.months))]) }
                if let photo = photos[p.id], (cat.foto ?? 0) == 0 { try await client.putCatFile(cat.id, photo: true, photo) }
            }
            hasMoved = true
            await shared.load(services, store)
            store.alert = AppAlert(title: "Verhuisd", message: "De katten staan nu op de site en in de app. Op dezelfde plek, zoals het hoort bij katten.")
        } catch { store.show("Katten", error) }
    }
}
struct CatPicture: View {
    let cat: Samen.Cat
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var image: UIImage?
    var body: some View {
        Group { if let image { Image(uiImage: image).resizable().scaledToFill() } else { ZStack { Theme.accent.opacity(0.2); Image(systemName: "cat.fill").font(.title2).foregroundStyle(Theme.muted) } } }
            .task(id: "\(cat.id)\(cat.foto ?? 0)") {
                guard (cat.foto ?? 0) > 0 else { image = nil; return }
                let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("kat-\(cat.id)-\(Int(cat.foto ?? 0)).jpg")
                if let data = try? Data(contentsOf: file), let hit = UIImage(data: data) { image = hit; return }
                if let data = try? await services.samen(store)?.catFile(cat.id, photo: true), let new = UIImage(data: data) { image = new; try? data.write(to: file) }
            }
    }
}
struct CatView: View {
    let id: String
    let last: Samen.Cat
    @Environment(\.dismiss) private var dismiss
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var photo: PhotosPickerItem?
    @State private var weight = ""
    @State private var weighs = false
    @State private var edits = false
    @State private var asks = false
    @State private var asksPolicy = false
    @State private var picks = false
    @State private var isBusy = false
    @State private var policy: Policy?
    @State private var library = DocumentLibrary.shared
    private struct Policy: Identifiable { let id = UUID(); let data: Data; let url: URL }
    private var cat: Samen.Cat { Together.shared.state?.katten?.first { $0.id == id } ?? last }

    var body: some View {
        let c = cat, weights = c.gewichten ?? []
        List {
            Section {
                HStack { Spacer(); PhotosPicker(selection: $photo, matching: .images) { CatPicture(cat: c).frame(width: 120, height: 120).clipShape(Circle()) }.buttonStyle(.plain).accessibilityLabel("Kies een foto"); Spacer() }
                row("Geboren", c.geboren.flatMap { Samen.day($0) }.map { $0.formatted(Date.FormatStyle(locale: nl).day().month(.wide).year()) + (c.leeftijd.map { $0.isEmpty ? "" : " (\($0))" } ?? "") })
                row("Ras", c.ras); row("Chipnummer", c.chip, copies: true); row("Paspoort", c.paspoort, copies: true)
                Button("Pas aan", systemImage: "pencil") { edits = true }
            }
            Section {
                row("Verzekeraar", c.verzekeraar); row("Polisnummer", c.polis, copies: true)
                if let pdf = c.pdf {
                    Button { Task { await open(c) } } label: { HStack { Label(pdf.naam, systemImage: "doc.richtext"); Spacer(); if isBusy { ProgressView() } } }
                        .swipeActions { Button("Verwijder", role: .destructive) { asksPolicy = true } }
                }
                Button(c.pdf == nil ? "Voeg de polis toe (pdf)" : "Vervang de polis", systemImage: "square.and.arrow.down") { picks = true }.disabled(isBusy)
            } header: { Text("Verzekering") } footer: { Text("De pdf staat op je eigen server en is ook op de site te openen.") }
            Section("Gewicht") {
                if let a = c.alarm, !a.isEmpty { Label(a, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
                if weights.count > 1 { Chart(weights) { LineMark(x: .value("Dag", Samen.day($0.op) ?? Date()), y: .value("kg", $0.kilo)).foregroundStyle(Theme.barBlue); PointMark(x: .value("Dag", Samen.day($0.op) ?? Date()), y: .value("kg", $0.kilo)).foregroundStyle(Theme.barBlue) }.chartYScale(domain: .automatic(includesZero: false)).environment(\.locale, nl).frame(height: 140).padding(.vertical, 8) }
                ForEach(weights.suffix(5).reversed()) { w in LabeledContent(Format.day(Samen.day(w.op) ?? Date()), value: "\(PetsView.kilo(w.kilo)) kg").swipeActions { Button("Verwijder", role: .destructive) { act("gewichtweg", ["op": .string(w.op)]) } } }
                Button("Weeg en vul in", systemImage: "scalemass") { weighs = true }
            }
            Section {
                ForEach(c.zorg ?? []) { z in
                    let n = z.nog ?? 0
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(z.naam).font(.body.weight(.semibold)); Spacer(); Text(n < 0 ? "Te laat" : n == 0 ? "Vandaag" : "Over \(n) \(n == 1 ? "dag" : "dagen")").foregroundStyle(n <= 14 ? Theme.warm : Theme.muted) }
                        HStack { Text("Laatst \(Format.day(Samen.day(z.laatst) ?? Date()).lowercased()), elke \(z.maanden == 1 ? "maand" : "\(z.maanden) maanden")").font(.system(size: 14)).foregroundStyle(Theme.muted); Spacer(); Button("Vandaag gedaan") { done(z) }.font(.system(size: 14, weight: .semibold)).buttonStyle(.borderless) }
                    }
                    .swipeActions { Button("Verwijder", role: .destructive) { act("zorgweg", ["zorg": .string(z.id)]) } }
                }
                Menu { ForEach(Pet.usual, id: \.0) { name, months in Button("\(name), elke \(months == 1 ? "maand" : "\(months) maanden")") { act("zorg", ["naam": .string(name), "laatst": .string(Samen.text(Date())), "maanden": .number(Double(months))]) } } } label: { Label("Voeg verzorging toe", systemImage: "plus") }
            } header: { Text("Verzorging") } footer: { Text("Tik je op Vandaag gedaan, dan zet de app de volgende keer in je herinneringen. Vraag je dierenarts welke termijn bij jouw kat past.") }
            Section("Papieren uit Paperless") {
                let mine = c.papieren ?? []
                ForEach(library.documents.filter { mine.contains($0.id) }) { d in NavigationLink { DocumentView(document: d, catalog: $library.catalog) {} } label: { Text(d.title) }.swipeActions { Button("Ontkoppel") { save(c, papers: mine.filter { $0 != d.id }) } } }
                Menu { ForEach(library.documents.prefix(40)) { d in Button(d.title) { if !mine.contains(d.id) { save(c, papers: mine + [d.id]) } } } } label: { Label("Koppel een document", systemImage: "paperclip") }
            }
            if let t = c.notitie, !t.isEmpty { Section("Bijzonderheden") { Text(t) } }
            Section { Button("Verwijder \(c.naam)", role: .destructive) { asks = true } }
        }
        .pageTitle(c.naam)
        .task { if library.documents.isEmpty { if store.containers.isEmpty { await store.loadContainers() }; await library.load(services.paperless(store)) } }
        .onChange(of: photo) { _, item in Task { if let data = try? await item?.loadTransferable(type: Data.self), let jpeg = UIImage(data: data)?.fitted(900).jpegData(compressionQuality: 0.8) { await put(jpeg, photo: true, "") } } }
        .alert("Hoeveel kilo?", isPresented: $weighs) { TextField("4,3", text: $weight).keyboardType(.decimalPad); Button("Bewaar") { act("gewicht", ["kilo": .string(weight), "op": .string(Samen.text(Date()))]); weight = "" }; Button("Annuleer", role: .cancel) {} } message: { Text("Tip: ga zelf op de weegschaal met en zonder kat. Het verschil is de kat.") }
        .sheet(isPresented: $edits) { NavigationStack { CatEditor(cat: c) }.lockable() }
        .sheet(isPresented: $picks) { FilePicker(types: [.pdf]) { urls in if let url = urls.first, let data = try? Data(contentsOf: url) { Task { await put(data, photo: false, url.lastPathComponent) } } }.ignoresSafeArea() }
        .sheet(item: $policy) { p in NavigationStack { PDFPreview(data: p.data).ignoresSafeArea(edges: .bottom).pageTitle(c.pdf?.naam ?? "Polis").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { policy = nil } }; ToolbarItem(placement: .primaryAction) { ShareLink(item: p.url) } } }.lockable() }
        .confirmationDialog("\(c.naam) verwijderen?", isPresented: $asks, titleVisibility: .visible) { Button("Verwijder", role: .destructive) { Task { if await Together.shared.act("kat", ["id": .string(id), "wat": .string("weg")], services, store) { dismiss() } } } } message: { Text("Ook de foto, de gewichten en de polis gaan weg, in de app en op de site. De kat zelf blijft gewoon wonen.") }
        .confirmationDialog("Polis verwijderen?", isPresented: $asksPolicy, titleVisibility: .visible) { Button("Verwijder", role: .destructive) { act("pdfweg") } }
    }
    @ViewBuilder private func row(_ title: String, _ value: String?, copies: Bool = false) -> some View {
        if let value, !value.isEmpty { LabeledContent(title, value: value).contextMenu { if copies { Button("Kopieer", systemImage: "doc.on.doc") { UIPasteboard.general.string = value } } } }
    }
    private func act(_ what: String, _ data: [String: JSONValue] = [:]) { Task { await Together.shared.act("kat", data.merging(["id": .string(id), "wat": .string(what)]) { a, _ in a }, services, store) } }
    private func save(_ c: Samen.Cat, papers: [Int]) { var d = CatEditor.fields(c); d["papieren"] = .array(papers.map { .number(Double($0)) }); act("bewaar", d) }
    private func put(_ data: Data, photo: Bool, _ name: String) async {
        guard let client = services.samen(store) else { return }
        isBusy = true; defer { isBusy = false }
        do { try await client.putCatFile(id, photo: photo, data, name: name); await Together.shared.load(services, store) } catch { store.show(photo ? "Foto" : "Polis", error) }
    }
    private func open(_ c: Samen.Cat) async {
        guard let client = services.samen(store) else { return }
        isBusy = true; defer { isBusy = false }
        do {
            let data = try await client.catFile(c.id, photo: false), url = FileManager.default.temporaryDirectory.appendingPathComponent("Polis \(c.naam.filter { $0.isLetter || $0.isNumber }).pdf")
            try data.write(to: url); policy = Policy(data: data, url: url)
        } catch { store.show("Polis", error) }
    }
    private func done(_ z: Samen.Cat.Care) {
        act("zorg", ["zorg": .string(z.id), "naam": .string(z.naam), "laatst": .string(Samen.text(Date())), "maanden": .number(Double(z.maanden))])
        guard let list = HomePick.reminders(status.states), let next = Calendar.current.date(byAdding: .month, value: z.maanden, to: Date()) else { return }
        Task { do { try await services.homeAssistant?.addReminder(list.id, "\(cat.naam): \(z.naam.lowercased())", next, hasTime: false) } catch { store.show("Herinnering", error) } }
    }
}
private struct CatEditor: View {
    let cat: Samen.Cat?
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var chip = ""
    @State private var passport = ""
    @State private var breed = ""
    @State private var notes = ""
    @State private var insurer = ""
    @State private var policy = ""
    @State private var knowsBirth = false
    @State private var born = Date()
    @State private var loaded = false
    static func fields(_ c: Samen.Cat) -> [String: JSONValue] { ["naam": .string(c.naam), "chip": .string(c.chip ?? ""), "paspoort": .string(c.paspoort ?? ""), "geboren": .string(c.geboren ?? ""), "ras": .string(c.ras ?? ""), "notitie": .string(c.notitie ?? ""), "verzekeraar": .string(c.verzekeraar ?? ""), "polis": .string(c.polis ?? "")] }
    var body: some View {
        Form {
            Section { TextField("Naam", text: $name); TextField("Ras", text: $breed); Toggle("Geboortedag bekend", isOn: $knowsBirth); if knowsBirth { DatePicker("Geboren", selection: $born, in: ...Date(), displayedComponents: .date).environment(\.locale, nl) } }
            Section { TextField("Chipnummer", text: $chip).keyboardType(.numberPad); TextField("Nummer van het paspoort", text: $passport) } footer: { Text("Een chipnummer heeft meestal vijftien cijfers.") }
            Section("Verzekering") { TextField("Verzekeraar", text: $insurer); TextField("Polisnummer", text: $policy).autocorrectionDisabled() }
            Section("Bijzonderheden") { TextField("Voer, medicijnen, allergieën, karakter", text: $notes, axis: .vertical).lineLimit(3...8) }
        }
        .pageTitle(cat == nil ? "Nieuwe kat" : "Aanpassen").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) } }
        .onAppear {
            guard !loaded else { return }; loaded = true
            guard let c = cat else { insurer = "Ohra"; return }
            name = c.naam; chip = c.chip ?? ""; passport = c.paspoort ?? ""; breed = c.ras ?? ""; notes = c.notitie ?? ""; insurer = (c.verzekeraar ?? "").isEmpty ? "Ohra" : c.verzekeraar ?? ""; policy = c.polis ?? ""
            if let d = c.geboren.flatMap({ Samen.day($0) }) { knowsBirth = true; born = d }
        }
    }
    private func save() {
        var data: [String: JSONValue] = ["wat": .string("bewaar"), "naam": .string(name), "chip": .string(chip), "paspoort": .string(passport), "geboren": .string(knowsBirth ? Samen.text(born) : ""), "ras": .string(breed), "notitie": .string(notes), "verzekeraar": .string(insurer), "polis": .string(policy)]
        if let cat { data["id"] = .string(cat.id) }
        Task { if await Together.shared.act("kat", data, services, store) { dismiss() } }
    }
}
private struct VetEditor: View {
    @State var vet: Samen.Vet
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private func text(_ path: WritableKeyPath<Samen.Vet, String?>) -> Binding<String> { Binding(get: { vet[keyPath: path] ?? "" }, set: { vet[keyPath: path] = $0 }) }
    var body: some View {
        Form {
            TextField("Naam", text: $vet.naam); TextField("Telefoon", text: text(\.telefoon)).keyboardType(.phonePad); TextField("Spoednummer", text: text(\.spoed)).keyboardType(.phonePad)
            TextField("Adres", text: text(\.adres)); TextField("Website", text: text(\.site)).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled(); TextField("Openingstijden", text: text(\.tijden), axis: .vertical).lineLimit(2...6)
        }
        .pageTitle("Dierenarts").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Bewaar") { Task { if await Together.shared.act("dierenarts", ["naam": .string(vet.naam), "telefoon": .string(vet.telefoon ?? ""), "spoed": .string(vet.spoed ?? ""), "adres": .string(vet.adres ?? ""), "site": .string(vet.site ?? ""), "tijden": .string(vet.tijden ?? "")], services, store) { dismiss() } } }.disabled(vet.naam.isEmpty) } }
    }
}
