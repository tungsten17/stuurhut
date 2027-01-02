import AVFoundation
import SwiftUI

/// Piepjes bij het scannen. Ze klinken ook als de stille stand aan staat, want daar is de knop met het luidsprekertje voor.
@MainActor final class ScanSound {
    static let key = "scanIsQuiet"
    private let hit = try? AVAudioPlayer(data: Beep.wav(Beep.hit)), miss = try? AVAudioPlayer(data: Beep.wav(Beep.miss, loud: 0.35, buzz: true)), tick = try? AVAudioPlayer(data: Beep.wav(Beep.tick, loud: 0.15))
    private var isOpen = false
    private var isQuiet: Bool { UserDefaults.standard.bool(forKey: Self.key) }
    func open() {
        // Loopt er een luisterboek in de app, dan blijft dat gewoon doorspelen.
        guard !isOpen, !isQuiet, !AudioPlayer.shared.isPlaying else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers]); try? session.setActive(true); isOpen = true
        [hit, miss, tick].forEach { $0?.prepareToPlay() }
    }
    func close() { guard isOpen else { return }; isOpen = false; if !AudioPlayer.shared.isPlaying { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } }
    private func play(_ p: AVAudioPlayer?) { guard !isQuiet, let p else { return }; open(); p.currentTime = 0; p.play() }
    func read() { play(tick) }
    func known() { play(hit); UINotificationFeedbackGenerator().notificationOccurred(.success) }
    func unknown() { play(miss); UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// Alles achter elkaar scannen. Eerst de plek, dan pak voor pak langs de camera.
struct BarcodesView: View {
    struct Row: Identifiable, Equatable {
        enum Phase: Equatable { case busy, known, unknown(Bool), failed(String) }
        let id = UUID()
        let code: String, place: String
        var count = 1, phase = Phase.busy, name = "", brand = "", item = "", key = ""
        var isFailed: Bool { if case .failed = phase { return true }; return false }
    }
    private enum Flash { case hit, miss }
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage("scanPlace") private var place = Place.all[0]
    @AppStorage(ScanSound.key) private var isQuiet = false
    @State private var rows: [Row] = []
    @State private var typed = ""
    @State private var flash: Flash?
    @State private var draft: StockDraft?
    @State private var sound = ScanSound()
    @State private var isAdding = false
    @State private var newPlace = ""
    @State private var removing: String?
    @FocusState private var naming: UUID?
    private var total: Int { rows.reduce(0) { $0 + $1.count } }

    var body: some View {
        List {
            Section {
                places.listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 10, trailing: 8)).listRowBackground(Color.clear)
                if !CodeScanner.isSupported { HStack { TextField("Streepjescode", text: $typed).keyboardType(.numberPad); Button("Zoek op") { scan(typed); typed = "" }.buttonStyle(.borderless).disabled(!ScanSeries.isReal(typed)) } }
            } header: { Text("Waar ligt het?") } footer: { Text(CodeScanner.isSupported ? "Een eigen plek haal je weg door hem ingedrukt te houden." : "Dit toestel kan niet scannen met de camera. Typ de cijfers onder de streepjes.") }
            Section {
                if rows.isEmpty { Text("Houd de pakken een voor een voor de camera. Hoog piepje: herkend, en het staat meteen in de voorraad. Lage zoemer: onbekend, dan geef je hem hier een naam.").foregroundStyle(Theme.muted) }
                ForEach($rows) { $r in line($r) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if CodeScanner.isSupported, naming == nil { camera } }
        .pageTitle(total == 0 ? "Scannen" : "\(total) gescand").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button(isQuiet ? "Geluid aan" : "Geluid uit", systemImage: isQuiet ? "speaker.slash" : "speaker.wave.2") { isQuiet.toggle(); if !isQuiet { sound.known() } } } }
        .sheet(item: $draft, onDismiss: { Task { await Together.shared.load(services, store); refresh() } }) { d in NavigationStack { StockEditor(draft: d) }.lockable() }
        .alert("Nieuwe plek", isPresented: $isAdding) { TextField("Bijvoorbeeld Vriezer", text: $newPlace); Button("Maak") { addPlace() }; Button("Annuleer", role: .cancel) {} } message: { Text("Je partner ziet hem ook.") }
        .confirmationDialog("\(removing ?? "Plek") weghalen?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible, presenting: removing) { p in Button("Haal weg", role: .destructive) { removePlace(p) } } message: { _ in Text("Wat er ligt, gaat naar de keukenkast.") }
        .keepsAwake()
        .onAppear { sound.open() }
        .task { await Together.shared.load(services, store); if !Place.all.contains(place) { place = Place.fixed[0] } }
        .onDisappear { sound.close(); Task { await Together.shared.load(services, store) } }
    }
    private var camera: some View {
        SeriesScanner(isPaused: draft != nil) { scan($0) }
            .frame(height: 250).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(flash == .miss ? Theme.warm : Theme.good, lineWidth: 7).opacity(flash == nil ? 0 : 1).allowsHitTesting(false) }
            .padding(.horizontal, 16).padding(.bottom, 8).accessibilityLabel("Camera. Houd er een streepjescode voor.")
    }
    private var places: some View {
        // Lezen van de stand zorgt dat een nieuwe plek meteen in beeld komt.
        let own = Together.shared.state?.eigenplekken ?? Place.own
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(Place.fixed + own, id: \.self) { p in
                Button { place = p } label: { chip(p, isOn: place == p) }.buttonStyle(.plain).accessibilityAddTraits(place == p ? .isSelected : [])
                    .contextMenu { if own.contains(p) { Button("Haal deze plek weg", systemImage: "trash", role: .destructive) { removing = p } } }
            }
            Button { newPlace = ""; isAdding = true } label: { chip("+ Plek", isOn: false) }.buttonStyle(.plain).accessibilityLabel("Nieuwe plek")
        }
        .sensoryFeedback(.selection, trigger: place)
    }
    private func chip(_ text: String, isOn: Bool) -> some View {
        Text(text).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(isOn ? Color.white : Color.primary).background(isOn ? Theme.accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
    private func addPlace() {
        let text = newPlace.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        Task { if await Together.shared.act("plekbij", ["naam": .string(text)], services, store) { place = Place.all.first { $0.lowercased() == text.lowercased() } ?? place } }
    }
    private func removePlace(_ p: String) { Task { if await Together.shared.act("plekweg", ["naam": .string(p)], services, store), place == p { place = Place.usual } } }
    private func line(_ row: Binding<Row>) -> some View {
        let r = row.wrappedValue
        return HStack(spacing: 12) {
            icon(r.phase)
            words(row)
            if !r.isFailed { counter(r) }
        }
    }
    @ViewBuilder private func words(_ row: Binding<Row>) -> some View {
        let r = row.wrappedValue
        switch r.phase {
        case .unknown(let later):
            VStack(alignment: .leading, spacing: 4) {
                Text("Onbekend, \(r.code)").font(.system(size: 14)).foregroundStyle(Theme.muted)
                TextField("Wat is het?", text: row.name).focused($naming, equals: r.id).submitLabel(.done).onSubmit { name(r.id) }
                if !r.name.isEmpty { Button("Bewaar") { name(r.id) }.fontWeight(.semibold).buttonStyle(.borderless) }
                else if later { Text("Opzoeken lukte niet. De server probeert het straks nog eens.").font(.system(size: 14)).foregroundStyle(Theme.muted) }
            }
        case .failed(let why):
            VStack(alignment: .leading, spacing: 2) { Text(r.code).monospacedDigit(); Text(why).font(.system(size: 14)).foregroundStyle(Theme.warm) }
            Spacer(minLength: 4)
            Button("Opnieuw") { if let i = index(r.id) { rows[i].phase = .busy; send(r.id, r.key) } }.buttonStyle(.bordered)
        default:
            Button { edit(r) } label: {
                VStack(alignment: .leading, spacing: 2) { Text(r.phase == .busy ? "Opzoeken…" : r.name).lineLimit(2); Text([r.brand, r.place].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 14)).foregroundStyle(Theme.muted) }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(r.phase == .busy).accessibilityHint("Zet er een datum bij")
        }
    }
    private func counter(_ r: Row) -> some View {
        HStack(spacing: 0) {
            Button { less(r) } label: { Image(systemName: "minus.circle").font(.title2).frame(width: 40, height: 44) }.accessibilityLabel("Eentje minder")
            Text("\(r.count)").monospacedDigit().fontWeight(.semibold).frame(minWidth: 22)
            Button { scan(r.code, at: r.place) } label: { Image(systemName: "plus.circle").font(.title2).frame(width: 40, height: 44) }.accessibilityLabel("Eentje meer")
        }
        .buttonStyle(.borderless).disabled(r.phase == .busy)
    }
    @ViewBuilder private func icon(_ phase: Row.Phase) -> some View {
        switch phase {
        case .busy: ProgressView().frame(width: 28)
        case .known: Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.good).frame(width: 28)
        case .unknown: Image(systemName: "questionmark.circle.fill").font(.title2).foregroundStyle(Theme.warm).frame(width: 28)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(Theme.warm).frame(width: 28)
        }
    }
    private func index(_ id: UUID) -> Int? { rows.firstIndex { $0.id == id } }

    private func scan(_ code: String, at spot: String? = nil) {
        let here = spot ?? place, key = UUID().uuidString
        sound.read()
        if let i = rows.firstIndex(where: { $0.code == code && $0.place == here && !$0.isFailed }) {
            rows[i].count += 1
            let id = rows[i].id
            if i > 0, naming == nil, spot == nil { withAnimation { rows.move(fromOffsets: [i], toOffset: 0) } }
            send(id, key)
        } else {
            let new = Row(code: code, place: here, key: key)
            withAnimation { rows.insert(new, at: 0) }
            send(new.id, key)
        }
    }
    private func send(_ id: UUID, _ key: String) {
        guard let i = index(id) else { return }
        let code = rows[i].code, spot = rows[i].place
        Task {
            do {
                guard let client = services.samen(store) else { throw ScanOffline() }
                let hit = try await client.scan(code, place: spot, key: key)
                if let i = index(id) {
                    rows[i].item = hit.id
                    if hit.bekend { rows[i].phase = .known; rows[i].name = hit.naam ?? ""; rows[i].brand = hit.merk ?? "" } else { rows[i].phase = .unknown(hit.stuk == true) }
                }
                if hit.bekend { sound.known(); blink(.hit) } else { sound.unknown(); blink(.miss) }
            } catch {
                if let i = index(id) {
                    // Zijn er al andere goed gegaan, dan telt alleen deze ene niet mee.
                    if rows[i].count > 1 { rows[i].count -= 1; store.show("Scannen", error) } else { rows[i].key = key; rows[i].phase = .failed(error.localizedDescription) }
                }
                sound.unknown(); blink(.miss)
            }
        }
    }
    private func blink(_ f: Flash) {
        withAnimation(.easeOut(duration: 0.1)) { flash = f }
        Task { try? await Task.sleep(for: .milliseconds(450)); withAnimation { flash = nil } }
    }
    private func less(_ r: Row) {
        let isKnown = r.phase == .known
        let data: [String: JSONValue] = isKnown ? ["id": .string(r.item)] : ["id": .string(r.item), "een": .bool(true)]
        Task {
            guard await Together.shared.act(isKnown ? "voorraadaf" : "onbekendweg", data, services, store), let i = index(r.id) else { return }
            if rows[i].count > 1 { rows[i].count -= 1 } else { withAnimation { _ = rows.remove(at: i) } }
        }
    }
    private func name(_ id: UUID) {
        guard let i = index(id) else { return }
        let r = rows[i], text = r.name.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        naming = nil
        let data: [String: JSONValue] = ["naam": .string(text), "code": .string(r.code), "plek": .string(r.place), "aantal": .number(Double(r.count)), "onbekend": .string(r.item)]
        Task {
            guard await Together.shared.act("voorraadbij", data, services, store), let i = index(id) else { return }
            rows[i].phase = .known; rows[i].name = text
            rows[i].item = Together.shared.state?.voorraad.last { $0.naam == text && Place.clean($0.plek) == r.place }?.id ?? ""
            sound.known()
        }
    }
    /// Tik op een herkend product om een datum of andere naam te kiezen.
    private func edit(_ r: Row) {
        Task { await Together.shared.load(services, store); if let v = Together.shared.state?.voorraad.first(where: { $0.id == r.item }) { draft = StockDraft(v) } }
    }
    private func refresh() {
        let stock = Together.shared.state?.voorraad ?? []
        for i in rows.indices where rows[i].phase == .known { if let v = stock.first(where: { $0.id == rows[i].item }) { rows[i].name = v.naam } }
    }
}
private struct ScanOffline: LocalizedError { var errorDescription: String? { "De server is nu niet bereikbaar." } }
