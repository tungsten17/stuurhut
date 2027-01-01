import AVFoundation
import MediaPlayer
import SwiftUI
import UniformTypeIdentifiers

/// Geeft de speler stukjes van het geluidsbestand, via dezelfde verbinding als de rest van de app. Zo werkt het ook via Tailscale.
private final class ShelfLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    let path: String, mime: String
    let client: @Sendable () async -> AudioShelf?
    private let lock = NSLock()
    private var total: Int64 = 0
    private static let piece: Int64 = 768 * 1024
    init(path: String, mime: String, client: @escaping @Sendable () async -> AudioShelf?) { self.path = path; self.mime = mime; self.client = client }

    func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        nonisolated(unsafe) let request = request
        Task { await serve(request) }
        return true
    }
    private func get(_ from: Int64, _ to: Int64) async throws -> (Data, Int64) {
        // Valt het netwerk even weg, dan eerst nog een paar keer proberen.
        var last: Error = URLError(.cannotConnectToHost)
        for wait in [0, 1, 3, 6] {
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
            guard let shelf = await client(), let url = HTTP.url(shelf.base, path) else { continue }
            var r = URLRequest(url: url); r.timeoutInterval = 30
            for (k, v) in shelf.headers { r.setValue(v, forHTTPHeaderField: k) }
            r.setValue("bytes=\(from)-\(to)", forHTTPHeaderField: "Range")
            do {
                let (data, response) = try await Net.session.data(for: r)
                guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else { last = URLError(.badServerResponse); continue }
                let all = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int64($0) } ?? Int64(data.count)
                return (http.statusCode == 200 ? data.subdata(in: Int(min(from, Int64(data.count)))..<Int(min(to + 1, Int64(data.count)))) : data, all)
            } catch { last = error }
        }
        throw last
    }
    private func size() async throws -> Int64 {
        if let known = lock.withLock({ total > 0 ? total : nil }) { return known }
        let n = try await get(0, 1).1; lock.withLock { total = n }; return n
    }
    private func serve(_ request: AVAssetResourceLoadingRequest) async {
        do {
            let all = try await size()
            if let info = request.contentInformationRequest {
                info.contentType = (UTType(mimeType: mime) ?? .mp3).identifier; info.contentLength = all; info.isByteRangeAccessSupported = true
            }
            if let want = request.dataRequest {
                var at = want.currentOffset
                let end = want.requestsAllDataToEndOfResource ? all : min(want.requestedOffset + Int64(want.requestedLength), all)
                while at < end, !request.isCancelled {
                    let (data, _) = try await get(at, min(at + Self.piece, end) - 1)
                    if data.isEmpty || request.isCancelled { break }
                    want.respond(with: data); at += Int64(data.count)
                }
            }
            if !request.isCancelled { request.finishLoading() }
        } catch { if !request.isCancelled { request.finishLoading(with: error) } }
    }
}

/// Speelt luisterboeken, ook met het scherm uit. De stand gaat naar je server, dus een ander apparaat weet waar je bent.
@MainActor @Observable
final class AudioPlayer {
    static let shared = AudioPlayer()
    private(set) var book: AudioShelf.Book?
    private(set) var session: AudioShelf.Session?
    private(set) var time = 0.0
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var cover: UIImage?
    var error: String?
    private(set) var speed = UserDefaults.standard.object(forKey: speedKey) as? Double ?? 1
    enum Sleep: Equatable { case off, at(Date), chapter(Int) }
    private(set) var sleep = Sleep.off
    static let speedKey = "audioSpeed"
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var loader: ShelfLoader?
    @ObservationIgnored private var track = 0
    @ObservationIgnored private var client: @MainActor () -> AudioShelf? = { nil }
    @ObservationIgnored private var heard = 0.0
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var isReady = false
    var duration: Double { session?.duration ?? book?.seconds ?? 0 }
    var chapter: AudioShelf.Chapter? { session.flatMap { s in s.chapter(at: time).map { (s.chapters ?? [])[$0] } } }

    func start(_ new: AudioShelf.Book, _ get: @escaping @MainActor () -> AudioShelf?) async {
        if book?.id == new.id, session != nil { play(); return }
        await stop()
        client = get; isLoading = true; error = nil; book = new; cover = nil
        defer { isLoading = false }
        guard let shelf = get() else { error = "Audiobookshelf is nu niet bereikbaar."; book = nil; return }
        do {
            let s = try await shelf.play(new.id)
            guard !(s.audioTracks ?? []).isEmpty else { error = "Bij dit boek staan geen geluidsbestanden."; book = nil; return }
            session = s; prepare()
            // Bijna aan het eind? Dan begint hij opnieuw.
            let from = s.currentTime ?? 0
            await seek(from > (s.duration ?? 0) - 10 ? 0 : from)
            play()
            if let url = shelf.cover(new.id), let data = try? await HTTP.send("Audiobookshelf", shelf.base, url.path, query: [("width", "600")], headers: shelf.headers) { cover = UIImage(data: data); show() }
        } catch { self.error = error.localizedDescription; book = nil; session = nil }
    }
    private func prepare() {
        guard !isReady else { return }
        isReady = true
        player.automaticallyWaitsToMinimizeStalling = true
        player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { _ in MainActor.assumeIsolated { AudioPlayer.shared.tick() } }
        let center = NotificationCenter.default
        center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { n in let item = n.object as? AVPlayerItem; MainActor.assumeIsolated { if item === AudioPlayer.shared.player.currentItem { AudioPlayer.shared.ended() } } }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { n in
            let type = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init), options = (n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init)
            MainActor.assumeIsolated { if type == .began { AudioPlayer.shared.pause() } else if options?.contains(.shouldResume) == true { AudioPlayer.shared.play() } }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { n in
            // Oortjes eruit: stil.
            let reason = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated { if reason == .oldDeviceUnavailable { AudioPlayer.shared.pause() } }
        }
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { _ in MainActor.assumeIsolated { AudioPlayer.shared.play() }; return .success }
        c.pauseCommand.addTarget { _ in MainActor.assumeIsolated { AudioPlayer.shared.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { _ in MainActor.assumeIsolated { AudioPlayer.shared.toggle() }; return .success }
        c.skipForwardCommand.preferredIntervals = [30]; c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { _ in MainActor.assumeIsolated { AudioPlayer.shared.skip(30) }; return .success }
        c.skipBackwardCommand.addTarget { _ in MainActor.assumeIsolated { AudioPlayer.shared.skip(-15) }; return .success }
        c.changePlaybackPositionCommand.addTarget { e in let to = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime; MainActor.assumeIsolated { if let to { Task { await AudioPlayer.shared.seek(to) } } }; return .success }
    }
    private func open(_ index: Int) {
        guard let t = session?.audioTracks, t.indices.contains(index) else { return }
        track = index
        let get = client, new = ShelfLoader(path: t[index].contentUrl, mime: t[index].mimeType ?? "audio/mpeg") { await get() }
        loader = new
        let asset = AVURLAsset(url: URL(string: "homehub-geluid://boek/\(index)")!)
        asset.resourceLoader.setDelegate(new, queue: DispatchQueue(label: "luisterboek"))
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        player.currentItem?.audioTimePitchAlgorithm = .timeDomain
    }
    func play() {
        guard session != nil else { return }
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio); try? audio.setActive(true)
        if player.currentItem?.status == .failed { let at = time; Task { open(session?.track(at: at) ?? 0); await seek(at); player.playImmediately(atRate: Float(speed)) } } else { player.playImmediately(atRate: Float(speed)) }
        isPlaying = true; lastTick = Date(); show()
    }
    func pause() { guard isPlaying else { return }; player.pause(); isPlaying = false; show(); Task { await sync() } }
    func toggle() { isPlaying ? pause() : play() }
    func skip(_ seconds: Double) { Task { await seek(time + seconds) } }
    func seek(_ to: Double) async {
        guard let s = session, let tracks = s.audioTracks else { return }
        let goal = min(max(to, 0), max(duration - 1, 0)), index = s.track(at: goal)
        if index != track || player.currentItem == nil { open(index); if isPlaying { player.playImmediately(atRate: Float(speed)) } }
        time = goal
        await player.seek(to: CMTime(seconds: goal - tracks[index].startOffset, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        show()
    }
    func set(speed new: Double) { speed = new; UserDefaults.standard.set(new, forKey: Self.speedKey); if isPlaying { player.rate = Float(new) }; show() }
    func set(sleep new: Sleep) { sleep = new }
    func stop() async {
        guard session != nil else { return }
        player.pause(); isPlaying = false; await sync(close: true)
        player.replaceCurrentItem(with: nil); session = nil; book = nil; time = 0; track = 0; sleep = .off
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func tick() {
        guard isPlaying, let t = session?.audioTracks, t.indices.contains(track) else { return }
        if player.currentItem?.status == .failed { error = "Het geluid komt niet binnen. Tik op afspelen om het opnieuw te proberen."; pause(); return }
        let now = player.currentTime().seconds
        if player.timeControlStatus == .playing { if now.isFinite { time = t[track].startOffset + now }; heard += min(Date().timeIntervalSince(lastTick), 2); if error != nil { error = nil } }
        lastTick = Date()
        switch sleep { case .at(let d) where d <= Date(): sleep = .off; pause(); case .chapter(let n) where (session?.chapter(at: time) ?? n) != n: sleep = .off; pause(); default: break }
        if heard >= 15 { Task { await sync() } }
    }
    private func ended() {
        guard let t = session?.audioTracks else { return }
        if track + 1 < t.count { let next = t[track + 1].startOffset + 0.05; Task { await seek(next); player.playImmediately(atRate: Float(speed)) } } else { time = duration; isPlaying = false; show(); Task { await sync() } }
    }
    private func sync(close: Bool = false) async {
        guard let s = session, let shelf = client() else { return }
        let listened = heard; heard = 0
        do { try await shelf.sync(s.id, at: time, listened: listened, of: duration, close: close) } catch { heard += listened }
    }
    private func show() {
        guard let s = session else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: chapter.map { $0.title } ?? s.displayTitle ?? book?.title ?? "", MPMediaItemPropertyAlbumTitle: s.displayTitle ?? book?.title ?? "", MPMediaItemPropertyArtist: s.displayAuthor ?? book?.author ?? "",
                                   MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: time, MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0]
        if let cover { info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover } }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

// MARK: Schermen

struct AudioCover: View {
    let book: AudioShelf.Book
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()
    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { LinearGradient(colors: [Color(uiColor: Theme.hex("3A2A6B")), Color(uiColor: Theme.hex("15264F"))], startPoint: .top, endPoint: .bottom).overlay { VStack(spacing: 6) { Image(systemName: "headphones").font(.title3).opacity(0.8); Text(book.title).font(.system(.footnote, weight: .semibold)).lineLimit(3) }.multilineTextAlignment(.center).foregroundStyle(.white).padding(8) } }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
            .task(id: book.id) {
                if let hit = Self.cache.object(forKey: book.id as NSString) { image = hit; return }
                guard let shelf = services.audioShelf(store), let url = shelf.cover(book.id), let data = try? await HTTP.send("Audiobookshelf", shelf.base, url.path, query: [("width", "400")], headers: shelf.headers), let new = UIImage(data: data) else { return }
                Self.cache.setObject(new, forKey: book.id as NSString); image = new
            }
    }
}
private struct AudioCard: View {
    let book: AudioShelf.Book
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    private var player: AudioPlayer { .shared }
    var body: some View {
        Button { let services = services, store = store; Task { await player.start(book) { services.audioShelf(store) } } } label: {
            VStack(alignment: .leading, spacing: 6) {
                AudioCover(book: book).overlay { if player.book?.id == book.id { ZStack { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.4)); if player.isLoading { ProgressView().tint(.white) } else { Image(systemName: player.isPlaying ? "waveform" : "pause.fill").font(.title).foregroundStyle(.white) } } } }
                if book.progress > 0.005, !book.isFinished { ThinBar(fraction: book.progress, color: Theme.accent).frame(height: 5) }
                Text(book.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                Text([book.author, book.isFinished ? "uitgeluisterd" : book.length].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(2)
            }
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityHint("Speelt af")
    }
}
/// Het balkje met wat er speelt. Tik erop voor de hele speler.
struct AudioMini: View {
    @State private var opens = false
    private var player: AudioPlayer { .shared }
    var body: some View {
        if let b = player.book {
            HStack(spacing: 13) {
                Button { opens = true } label: { HStack(spacing: 13) { AudioCover(book: b).frame(width: 52); VStack(alignment: .leading, spacing: 2) { Text(b.title).font(.body.weight(.semibold)).lineLimit(1); Text(player.chapter?.title ?? b.author).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1) }; Spacer(minLength: 0) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opent de speler")
                if player.isLoading { ProgressView() } else { Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 48, height: 48) }.accessibilityLabel(player.isPlaying ? "Pauze" : "Speel af") }
            }
            .padding(12).card()
            .sheet(isPresented: $opens) { AudioPlayerView().lockable() }
        }
        if let e = player.error { Label(e, systemImage: "exclamationmark.triangle").font(.system(size: 15)).foregroundStyle(Theme.warm) }
    }
}
struct AudioView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var books: [AudioShelf.Book] = []
    @State private var search = ""
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var hasAccount: Bool?
    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 14, alignment: .top)]
    var body: some View {
        if services.secrets[.audiobookshelf] == nil {
            ScrollView {
                ConnectPrompt(service: .audiobookshelf, text: hasAccount == false ? "Audiobookshelf staat klaar op je server, maar heeft nog geen account. Open hem in de browser, maak een account en een bibliotheek, en daarna een API-sleutel." : "Dan luister je hier naar je audioboeken, ook met het scherm uit.").frame(minHeight: 420)
            }
            .task { if store.containers.isEmpty { await store.loadContainers() }; if let url = services.baseURL(.audiobookshelf, store) { hasAccount = await AudioShelf.isReady(url) } }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    AudioMini()
                    if let error, books.isEmpty { ContentUnavailableView { Label("Audiobookshelf werkt niet", systemImage: "exclamationmark.triangle") } description: { Text(error) } actions: { Button("Probeer opnieuw") { Task { await load() } } } }
                    else if !hasLoaded { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) }
                    else if books.isEmpty { ContentUnavailableView("Nog geen audioboeken", systemImage: "headphones", description: Text("Zet je boeken op de server in de map media, books, audiobooks. Elk boek in een eigen map. Maak daarna in Audiobookshelf een bibliotheek die naar die map kijkt.")) }
                    else {
                        let shown = Match.filter(books, search, name: { $0.title }, more: { [$0.author, $0.series] }), busy = books.filter { $0.progress > 0.005 && !$0.isFinished }.sorted { $0.progress > $1.progress }
                        if search.isEmpty {
                            if !busy.isEmpty { block("Verder luisteren", busy) }
                            block("Alle audioboeken", books)
                        } else if shown.isEmpty { ContentUnavailableView.search(text: search) } else { block("Gevonden", shown) }
                    }
                }
                .padding(18)
            }
            .topSearch($search, "Zoek een audioboek of schrijver")
            .refreshable { await load() }
            .task(id: services.baseURL(.audiobookshelf, store)) { if store.containers.isEmpty { await store.loadContainers() }; await load() }
        }
    }
    private func block(_ title: String, _ list: [AudioShelf.Book]) -> some View { VStack(alignment: .leading, spacing: 12) { PanelTitle(title); LazyVGrid(columns: columns, spacing: 18) { ForEach(list) { AudioCard(book: $0) } } } }
    private func load() async {
        guard let shelf = services.audioShelf(store) else { if !store.containers.isEmpty { error = "De app staat niet aan op je server."; hasLoaded = true }; return }
        do { books = try await shelf.books(); error = nil; hasLoaded = true } catch is CancellationError {} catch { self.error = error.localizedDescription; hasLoaded = true }
    }
}
/// Audioboeken bij het zoeken in Media en in Zoek overal.
struct AudioResults: View {
    let search: String
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var books: [AudioShelf.Book] = []
    var body: some View {
        let shown = Match.filter(books, search, name: { $0.title }, more: { [$0.author, $0.series] })
        VStack(alignment: .leading, spacing: 12) {
            if !shown.isEmpty { Text("Audioboeken").font(.title3.weight(.semibold)); AudioMini(); LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 14, alignment: .top)], spacing: 18) { ForEach(shown.prefix(12)) { AudioCard(book: $0) } } }
        }
        .task(id: services.baseURL(.audiobookshelf, store)) { if let list = try? await services.audioShelf(store)?.books() { books = list } }
    }
}
struct AudioPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var drag: Double?
    private var player: AudioPlayer { .shared }
    var body: some View {
        NavigationStack {
            ScrollView {
                if let b = player.book {
                    VStack(spacing: 20) {
                        AudioCover(book: b).frame(maxWidth: 280).shadow(color: .black.opacity(0.25), radius: 16, y: 8)
                        VStack(spacing: 4) { Text(b.title).font(.title2.weight(.bold)); Text(b.author).foregroundStyle(Theme.muted); if let c = player.chapter { Text(c.title).font(.body.weight(.semibold)).padding(.top, 4) } }.multilineTextAlignment(.center)
                        VStack(spacing: 4) {
                            Slider(value: Binding(get: { drag ?? player.time }, set: { drag = $0 }), in: 0...max(player.duration, 1)) { edits in if !edits, let d = drag { Task { await player.seek(d); drag = nil } } }.accessibilityLabel("Plek in het boek").accessibilityValue(AudioShelf.clock(player.time))
                            HStack { Text(AudioShelf.clock(drag ?? player.time)); Spacer(); Text("nog \(AudioShelf.length(max(player.duration - (drag ?? player.time), 0) / player.speed))") }.font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.muted)
                        }
                        HStack(spacing: 34) {
                            Button { player.skip(-15) } label: { Image(systemName: "gobackward.15").font(.system(size: 32)).frame(width: 56, height: 56) }.accessibilityLabel("15 seconden terug")
                            Button { player.toggle() } label: { Group { if player.isLoading { ProgressView().tint(.white) } else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 34)) } }.foregroundStyle(.white).frame(width: 84, height: 84).background(Theme.accent, in: Circle()) }.accessibilityLabel(player.isPlaying ? "Pauze" : "Speel af")
                            Button { player.skip(30) } label: { Image(systemName: "goforward.30").font(.system(size: 32)).frame(width: 56, height: 56) }.accessibilityLabel("30 seconden vooruit")
                        }
                        .buttonStyle(.plain)
                        HStack(spacing: 12) {
                            Menu { ForEach([0.8, 1, 1.1, 1.2, 1.3, 1.5, 1.75, 2], id: \.self) { s in Button(name(s)) { player.set(speed: s) } } } label: { Label(name(player.speed), systemImage: "gauge.with.needle") }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                            Menu {
                                Button("Uit") { player.set(sleep: .off) }
                                ForEach([10, 20, 30, 45, 60], id: \.self) { m in Button("Over \(m) minuten") { player.set(sleep: .at(Date().addingTimeInterval(Double(m) * 60))) } }
                                if let n = player.session?.chapter(at: player.time) { Button("Aan het eind van dit hoofdstuk") { player.set(sleep: .chapter(n)) } }
                            } label: { Label(sleepText, systemImage: "moon.zzz") }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }
                        if let e = player.error { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warm) }
                        if let list = player.session?.chapters, list.count > 1 {
                            CardSection("Hoofdstukken") {
                                ForEach(Array(list.enumerated()), id: \.offset) { i, c in
                                    Button { Task { await player.seek(c.start); player.play() } } label: { HStack { Image(systemName: player.session?.chapter(at: player.time) == i ? "speaker.wave.2.fill" : "circle").foregroundStyle(Theme.tint).frame(width: 24); Text(c.title).multilineTextAlignment(.leading); Spacer(); Text(AudioShelf.clock(c.end - c.start)).monospacedDigit().foregroundStyle(Theme.muted) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                                }
                            }
                        }
                        Button("Stop met luisteren") { Task { await player.stop(); dismiss() } }.padding(.top, 6)
                    }
                    .padding(22)
                }
            }
            .pageTitle("Audioboek").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
        }
        .tint(Theme.tint)
    }
    private func name(_ s: Double) -> String { String(format: "%g×", s).replacingOccurrences(of: ".", with: ",") }
    private var sleepText: String { switch player.sleep { case .off: "Slaaptimer"; case .at(let d): "Stopt om \(d.clock)"; case .chapter: "Na dit hoofdstuk" } }
}
