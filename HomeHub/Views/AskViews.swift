import AVFoundation
import Speech
import SwiftUI

/// Zet wat je zegt om in tekst, op de iPhone zelf als dat kan.
@MainActor @Observable
final class Dictation {
    private(set) var isListening = false
    var error: String?
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?

    func toggle(_ heard: @escaping (String) -> Void, finished: @escaping () -> Void) async {
        if isListening { stop(); finished(); return }
        let speech = await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) } }
        guard speech == .authorized, await AVAudioApplication.requestRecordPermission() else { error = "Geef HomeHub toegang tot de microfoon en spraakherkenning in de Instellingen van je iPhone."; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "nl-NL")), recognizer.isAvailable else { error = "Spraakherkenning werkt nu niet."; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request
            let input = engine.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { error = "De microfoon is niet beschikbaar."; return }
            Self.listen(input, format, request)
            engine.prepare()
            try engine.start()
            isListening = true
            task = Self.recognize(recognizer, request) { [weak self] text, isFinal in
                Task { @MainActor in
                    guard let self, self.isListening else { return }
                    if let text { heard(text) }
                    self.silence?.cancel()
                    if isFinal { self.stop(); finished(); return }
                    // Na twee tellen stilte is de vraag klaar.
                    self.silence = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled && self.isListening { self.stop(); finished() } }
                }
            }
        } catch { stop(); self.error = "De microfoon is niet beschikbaar." }
    }
    // Deze twee roept iOS buiten het hoofdproces aan, dus ze horen niet bij het scherm.
    nonisolated private static func listen(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }
    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest, _ done: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in done(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true) }
    }
    func stop() {
        silence?.cancel()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil; isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct ChatLine: Identifiable, Equatable { let id = UUID(); let text: String; let isMine: Bool }

private struct ChatBox: View {
    let prompt: String
    @Binding var text: String
    let isBusy: Bool
    let send: () -> Void
    @State private var dictation = Dictation()
    var body: some View {
        HStack(spacing: 10) {
            Button { Task { await dictation.toggle({ text = $0 }, finished: send) } } label: {
                Image(systemName: dictation.isListening ? "waveform" : "mic.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(dictation.isListening ? Color.white : Color.primary).symbolEffect(.variableColor, isActive: dictation.isListening)
                    .frame(width: 46, height: 46).background(dictation.isListening ? AnyShapeStyle(Color.red) : AnyShapeStyle(Color.primary.opacity(0.1)), in: Circle())
            }
            .accessibilityLabel(dictation.isListening ? "Stop met luisteren" : "Praat")
            TextField(dictation.isListening ? "Ik luister…" : prompt, text: $text, axis: .vertical).lineLimit(1...4).submitLabel(.send).onSubmit(send)
                .padding(.horizontal, 16).padding(.vertical, 12).background(Theme.card, in: RoundedRectangle(cornerRadius: 23, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(Theme.line) }
            Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white).frame(width: 46, height: 46).background(Theme.accent, in: Circle()) }
                .disabled(isBusy || text.trimmingCharacters(in: .whitespaces).isEmpty).opacity(isBusy || text.isEmpty ? 0.5 : 1).accessibilityLabel("Verstuur")
        }
        .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 10).background(.bar)
        .onDisappear { dictation.stop() }
        .alert("Praten lukt niet", isPresented: Binding(get: { dictation.error != nil }, set: { if !$0 { dictation.error = nil } })) { Button("OK") {} } message: { Text(dictation.error ?? "") }
    }
}
private struct Bubble: View {
    let line: ChatLine
    var body: some View {
        Text(line.text).textSelection(.enabled).foregroundStyle(line.isMine ? Color.white : Color.primary).padding(.horizontal, 16).padding(.vertical, 12)
            .background(line.isMine ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(maxWidth: .infinity, alignment: line.isMine ? .trailing : .leading).padding(line.isMine ? .leading : .trailing, 44)
    }
}

/// Stelt vragen en geeft opdrachten aan je huis, via de assistent in Home Assistant.
struct AskHouseView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var lines: [ChatLine] = []
    @State private var text = ""
    @State private var isBusy = false
    @State private var conversation: String?
    @AppStorage(Remember.key) private var memory = ""
    @AppStorage(Wanted.key) private var wanted = ""
    private let examples = ["Doe de lampen in de woonkamer uit en zet melk op de lijst", "Het paspoort ligt in de bovenste la", "Waar ligt mijn paspoort?", "De kattenbak is gedaan", "Hoe warm is het binnen?"]

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if lines.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Typ of zeg wat je wilt weten of doen.").foregroundStyle(Theme.muted)
                            ForEach(examples, id: \.self) { e in Button { text = e; send() } label: { Text(e).frame(maxWidth: .infinity, alignment: .leading).padding(15).card(18) }.buttonStyle(PressStyle()) }
                        }
                    }
                    ForEach(lines) { Bubble(line: $0) }
                    if isBusy { ProgressView().padding(.leading, 12) }
                    Color.clear.frame(height: 1).id("einde")
                }
                .padding(18)
            }
            .onChange(of: lines) { withAnimation { scroll.scrollTo("einde", anchor: .bottom) } }
        }
        .safeAreaInset(edge: .bottom) { ChatBox(prompt: "Vraag het je huis", text: $text, isBusy: isBusy, send: send) }
        .pageTitle("Vraag het je huis")
        .task(id: services.homeAssistantURL) { if status.states.isEmpty { await status.loadHome(services) }; if status.rooms.isEmpty { await status.loadRooms(services) }; if Together.shared.state == nil { if store.extra?.samen == nil { await store.loadExtra() }; await Together.shared.load(services, store) } }
    }
    private func send() {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isBusy else { return }
        guard let client = services.homeAssistant else { lines.append(ChatLine(text: "Home Assistant is nu niet bereikbaar.", isMine: false)); return }
        text = ""
        lines.append(ChatLine(text: question, isMine: true))
        // Waar iets ligt weet de app zelf, daar is geen AI voor nodig.
        if Remember.isQuestion(question), let hit = recall(question) { lines.append(ChatLine(text: hit, isMine: false)); return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                if !question.hasSuffix("?"), let brain = HomePick.thinker(status.states) {
                    if status.rooms.isEmpty { await status.loadRooms(services) }
                    let answer = try await client.generate(HouseTask2.prompt(question, rooms: status.rooms.map(\.name), chores: (Together.shared.state?.klusjes ?? []).map(\.naam)), entity: brain.id)
                    let tasks = HouseTask2.parse(answer)
                    if tasks.contains(where: { if case .question = $0 { return false } else { return true } }) {
                        for task in tasks { lines.append(ChatLine(text: await perform(task, client), isMine: false)) }
                        await status.loadHome(services); return
                    }
                }
                lines.append(ChatLine(text: try await answer(question, client), isMine: false))
                await status.loadHome(services)
            } catch { lines.append(ChatLine(text: error.localizedDescription, isMine: false)) }
        }
    }
    private func answer(_ question: String, _ client: HomeAssistant) async throws -> String {
        // De voordeur gaat alleen open met Face ID, dus nooit met een zin.
        if question.range(of: "\\b(voor)?deur\\b.*\\b(open|ontgrendel|los)|\\b(open|ontgrendel)\\w*\\b.*\\b(voor)?deur\\b", options: [.regularExpression, .caseInsensitive]) != nil, !question.hasSuffix("?") { return "De deur open je zelf, met Face ID, op het scherm Deurbel." }
        let reply = try await client.converse(question, agent: HomePick.assistant(status.states)?.id, conversation: conversation)
        conversation = reply.conversation
        return reply.text
    }
    private func recall(_ question: String) -> String? { Remember.find(Box.read(memory, [Remember]()), question).first.map { "\($0.thing.capitalizedFirst): \($0.place). Dat zei je \(Format.day($0.date).lowercased())." } }

    /// Voert één opdracht uit. De deur openen, iets bestellen, verwijderen of berichten sturen zit hier bewust niet bij.
    private func perform(_ task: HouseTask2, _ client: HomeAssistant) async -> String {
        do {
            switch task {
            case .lights(let room, let on, let percent):
                let all = ["alles", "overal", "huis"].contains(room.lowercased())
                let ids = all ? status.states.filter(\.isLamp).map(\.id) : status.rooms.first { Match.fold($0.name) == Match.fold(room) }.map { $0.lights(status.states).map(\.id) } ?? []
                guard !ids.isEmpty else { return "Ik ken geen lampen in \(room)." }
                var data: [String: JSONValue] = ["entity_id": .array(ids.map { .string($0) })]
                if on, let percent { data["brightness_pct"] = .number(Double(percent)) }
                try await client.service("light", on ? "turn_on" : "turn_off", data: data)
                return "\(all ? "Alle lampen" : "Lampen \(room.lowercased())") \(on ? percent.map { "op \($0)%" } ?? "aan" : "uit")."
            case .groceries(let items):
                guard let list = HomePick.shoppingList(status.states) else { return "Ik kan je boodschappenlijst niet vinden." }
                var failed: [String] = []
                for i in items { do { try await client.service("todo", "add_item", data: ["entity_id": .string(list.id), "item": .string(i)]) } catch { failed.append(i) } }
                let good = items.filter { !failed.contains($0) }
                return (good.isEmpty ? "" : "In je wagen bij Picnic: \(good.joined(separator: ", ")). ") + (failed.isEmpty ? "Bestellen doe je zelf." : "Niet gelukt: \(failed.joined(separator: ", ")).")
            case .reminder(let title, let date):
                guard let list = HomePick.reminders(status.states) else { return "Ik kan je herinneringen niet vinden." }
                try await client.addReminder(list.id, title.capitalizedFirst, date, hasTime: date != nil)
                return "Ik herinner je aan \(title)" + (date.map { ", \(Format.day($0).lowercased()) om \($0.clock)." } ?? ".")
            case .remember(let r):
                memory = Box.text(Box.read(memory, [Remember]()).filter { Match.fold($0.thing) != Match.fold(r.thing) } + [r])
                return "Onthouden: \(r.thing), \(r.place)."
            case .recall(let thing): return recall(thing) ?? "Dat weet ik niet. Zeg waar het ligt, dan onthoud ik het."
            case .chore(let name):
                guard let k = Together.shared.state?.klusjes.first(where: { Match.fold($0.naam) == Match.fold(name) }) else { return "Dat klusje ken ik niet." }
                return await Together.shared.act("klaar", ["klus": .string(k.id)], services, store) ? "\(k.naam): afgevinkt. Goed bezig." : "Afvinken lukte niet."
            case .mode(let name):
                try await client.service("script", "homehub_stand", data: ["stand": .string(name), "minuten": .number(name == "Gewoon" ? 0 : 90)])
                return name == "Gewoon" ? "Alles weer gewoon." : "\(name) staat aan, anderhalf uur lang."
            case .allOff: try await client.service("script", "homehub_alles_uit", data: [:]); return "Alles is uit."
            case .chill(let name, let price):
                wanted = Box.text(Box.read(wanted, [Wanted]()) + [Wanted(name: name.capitalizedFirst, price: price)])
                return "\(name.capitalizedFirst) staat op je afkoellijst. Over zeven dagen praten we verder."
            case .question(let text): return try await answer(text, client)
            }
        } catch { return error.localizedDescription }
    }
}

/// Beantwoordt een vraag met je eigen documenten.
struct AskPapersView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var library = DocumentLibrary.shared
    @State private var text = ""
    @State private var question = ""
    @State private var answer: String?
    @State private var used: [PaperlessDocument] = []
    @State private var step: String?
    private let examples = ["Tot wanneer loopt mijn huurcontract?", "Wat betaal ik per maand aan internet?", "Hoe lang heb ik nog garantie op mijn wasmachine?"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if question.isEmpty {
                    Text("De app zoekt zelf de documenten erbij. Alleen die paar documenten gaan naar je AI-dienst in Home Assistant, en alleen als jij iets vraagt.").foregroundStyle(Theme.muted)
                    ForEach(examples, id: \.self) { e in Button { text = e; send() } label: { Text(e).frame(maxWidth: .infinity, alignment: .leading).padding(15).card(18) }.buttonStyle(PressStyle()) }
                } else {
                    Bubble(line: ChatLine(text: question, isMine: true))
                    if let answer { Bubble(line: ChatLine(text: answer, isMine: false)) }
                    if let step { HStack(spacing: 12) { ProgressView(); Text(step).foregroundStyle(Theme.muted) } }
                    if !used.isEmpty && answer != nil {
                        PanelTitle("Gelezen documenten")
                        ForEach(used.enumerated().map { ($0.offset + 1, $0.element) }, id: \.1.id) { n, d in
                            NavigationLink { DocumentView(document: d, catalog: $library.catalog) {} } label: {
                                HStack(spacing: 13) {
                                    Text("\(n)").font(.headline).monospacedDigit().foregroundStyle(Theme.muted).frame(width: 20)
                                    DocumentThumbnail(id: d.id).frame(width: 40, height: 54)
                                    VStack(alignment: .leading, spacing: 3) { Text(d.title).fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.leading); Text(DocumentsView.date(d.day) ?? "").font(.subheadline).foregroundStyle(Theme.muted) }
                                    Spacer(minLength: 0)
                                }
                                .padding(12).card(18)
                            }
                            .buttonStyle(PressStyle())
                        }
                        Text("Controleer belangrijke dingen altijd in het document zelf.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        }
        .safeAreaInset(edge: .bottom) { ChatBox(prompt: "Stel een vraag", text: $text, isBusy: step != nil, send: send) }
        .pageTitle("Vraag je documenten")
        .task(id: services.homeAssistantURL) { if status.states.isEmpty { await status.loadHome(services) } }
    }
    private func send() {
        let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, step == nil else { return }
        text = ""; question = new; answer = nil; used = []
        guard let papers = services.paperless(store) else { answer = "Paperless is nu niet bereikbaar."; return }
        guard let home = services.homeAssistant, let brain = HomePick.thinker(status.states) else { answer = "Er is geen AI-dienst gevonden in Home Assistant."; return }
        step = "Zoeken in je documenten…"
        Task {
            defer { step = nil }
            do {
                let words = AskPapers.terms((try? await home.generate(AskPapers.keywords(new), entity: brain.id)) ?? new)
                var found: [PaperlessDocument] = []
                // Eerst alle woorden samen, daarna los, tot er genoeg gevonden is.
                for search in [words.joined(separator: " ")] + words where found.count < 5 && !search.isEmpty {
                    for d in try await papers.documents(search: search).prefix(4) where !found.contains(where: { $0.id == d.id }) && found.count < 5 { found.append(d) }
                }
                guard !found.isEmpty else { answer = "Ik vind geen documenten die hierover gaan."; return }
                step = "Lezen en nadenken…"
                var texts: [(title: String, day: String, text: String)] = []
                for d in found { texts.append((d.title, d.day, (try? await papers.text(d.id)) ?? "")) }
                answer = try await home.generate(AskPapers.prompt(new, texts), entity: brain.id)
                used = found
            } catch { answer = error.localizedDescription }
        }
    }
}
