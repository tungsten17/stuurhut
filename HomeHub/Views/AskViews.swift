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
    @Environment(ServicesStore.self) private var services
    @State private var lines: [ChatLine] = []
    @State private var text = ""
    @State private var isBusy = false
    @State private var conversation: String?
    private let examples = ["Doe de lampen in de woonkamer uit", "Hoe warm is het binnen?", "Komt er vandaag een pakket?", "Wat staat er morgen in mijn agenda?"]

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
        .task(id: services.homeAssistantURL) { if status.states.isEmpty { await status.loadHome(services) } }
    }
    private func send() {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isBusy else { return }
        guard let client = services.homeAssistant else { lines.append(ChatLine(text: "Home Assistant is nu niet bereikbaar.", isMine: false)); return }
        text = ""
        lines.append(ChatLine(text: question, isMine: true))
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let reply = try await client.converse(question, agent: HomePick.assistant(status.states)?.id, conversation: conversation)
                conversation = reply.conversation
                lines.append(ChatLine(text: reply.text, isMine: false))
                await status.loadHome(services)
            } catch { lines.append(ChatLine(text: error.localizedDescription, isMine: false)) }
        }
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
