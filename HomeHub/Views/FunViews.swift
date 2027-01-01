import Charts
import SwiftUI

extension Shade { var color: Color { Color(red: red, green: green, blue: blue) } }

// MARK: Afstandsbediening

struct RemoteView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage("remoteTarget") private var target = "apple"
    @State private var busy: String?
    @State private var presses = 0
    private var states: [HAState] { status.states }
    private var apple: HAState? { HomePick.appleTV(states) }
    private var tv: HAState? { HomePick.television(states) }
    private var bar: HAState? { HomePick.soundbar(states) }
    private var isApple: Bool { target == "apple" && HomePick.appleRemote(states) != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if HomePick.appleRemote(states) == nil && HomePick.tvRemote(states) == nil {
                    if states.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) } else { ContentUnavailableView("Geen tv gevonden", systemImage: "tv", description: Text("Koppel je tv of Apple TV in Home Assistant.")) }
                } else {
                    if HomePick.appleRemote(states) != nil && HomePick.tvRemote(states) != nil { Picker("Bedien", selection: $target) { Text("Apple TV").tag("apple"); Text("Tv").tag("tv") }.pickerStyle(.segmented) }
                    now
                    pad
                    if isApple { apps } else { inputs }
                    volume
                    MovieNightCard()
                }
            }
            .padding(18)
        }
        .pageTitle("Afstandsbediening")
        .sensoryFeedback(.impact(weight: .light), trigger: presses)
        .task(id: services.homeAssistantURL) { await poll(every: 5) { await status.loadHome(services) } }
    }
    private var now: some View {
        let s = isApple ? apple : tv, title = s?.attributes["media_title"]?.text, app = s?.attributes["app_name"]?.text ?? s?.attributes["source"]?.text
        let isOff = ["off", "standby", "unavailable"].contains(s?.state ?? "off")
        return HStack(spacing: 14) {
            TileIcon(icon: isApple ? "appletv" : "tv")
            VStack(alignment: .leading, spacing: 2) {
                Text(isOff ? (isApple ? "Apple TV slaapt" : "Tv staat uit") : title ?? app ?? (isApple ? "Apple TV" : "Tv staat aan")).font(.body.weight(.semibold)).lineLimit(2)
                if !isOff, title != nil, let app { Text(app).font(.system(size: 14)).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 0)
            Button { power(isOff) } label: { Image(systemName: "power").font(.system(size: 18, weight: .bold)).foregroundStyle(isOff ? Color.primary : .white).frame(width: 48, height: 48).background(isOff ? AnyShapeStyle(Color.primary.opacity(0.1)) : AnyShapeStyle(Color(uiColor: Theme.hex("C23B2E"))), in: Circle()) }.accessibilityLabel(isOff ? "Zet aan" : "Zet uit")
        }
        .padding(14).card()
    }
    private var pad: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Theme.card).overlay { Circle().strokeBorder(Theme.line) }
                VStack { arrow("chevron.up", "Omhoog", "up", "KEY_UP"); Spacer(); arrow("chevron.down", "Omlaag", "down", "KEY_DOWN") }.padding(8)
                HStack { arrow("chevron.left", "Links", "left", "KEY_LEFT"); Spacer(); arrow("chevron.right", "Rechts", "right", "KEY_RIGHT") }.padding(8)
                Button { press("select", "KEY_ENTER") } label: { Text("OK").font(.title2.weight(.bold)).foregroundStyle(.white).frame(width: 100, height: 100).background(Theme.accent, in: Circle()) }.buttonStyle(PressStyle())
            }
            .frame(width: 256, height: 256)
            HStack(spacing: 12) {
                key("Terug", "arrow.uturn.backward", "menu", "KEY_RETURN")
                key("Beginscherm", "house", "home", "KEY_HOME")
                if isApple { key("Pauze of speel", "playpause", "play_pause", "KEY_PLAY") } else { key("Vorige zender", "chevron.down.square", "down", "KEY_CHDOWN"); key("Volgende zender", "chevron.up.square", "up", "KEY_CHUP") }
            }
        }
        .frame(maxWidth: .infinity)
    }
    private func arrow(_ icon: String, _ label: String, _ a: String, _ b: String) -> some View {
        Button { press(a, b) } label: { Image(systemName: icon).font(.system(size: 24, weight: .bold)).frame(width: 68, height: 62).contentShape(Rectangle()) }.buttonStyle(PressStyle()).accessibilityLabel(label)
    }
    private func key(_ label: String, _ icon: String, _ a: String, _ b: String) -> some View {
        Button { press(a, b) } label: { Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 56).card(20).contentShape(Rectangle()) }.buttonStyle(PressStyle()).accessibilityLabel(label)
    }
    private var volume: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelTitle("Geluid")
            HStack(spacing: 12) {
                sound("speaker.minus", "Zachter", "volume_down", "KEY_VOLDOWN"); sound("speaker.slash", "Geluid uit", "mute", "KEY_MUTE"); sound("speaker.plus", "Harder", "volume_up", "KEY_VOLUP")
            }
        }
    }
    private func sound(_ icon: String, _ label: String, _ service: String, _ code: String) -> some View {
        Button { loud(service, code) } label: { Image(systemName: icon).font(.system(size: 22, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 60).card(20).contentShape(Rectangle()) }.buttonStyle(PressStyle()).accessibilityLabel(label)
    }
    private var apps: some View {
        let known = HomePick.watchApps(apple), rest = HomePick.sources(apple).filter { !known.contains($0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) { PanelTitle("Apps"); Spacer(); if !rest.isEmpty { Menu("Meer") { ForEach(rest, id: \.self) { a in Button(a) { open(a) } } }.font(.system(size: 15)) } }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(known, id: \.self) { a in
                    Button { open(a) } label: {
                        Text(a).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 56)
                            .background(Color(uiColor: Theme.hex(Self.colors[a] ?? "33406B")), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).opacity(busy == a ? 0.4 : 1).overlay { if busy == a { ProgressView().tint(.white) } }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            Text("Slaapt de Apple TV, dan maakt de app hem eerst wakker. Dat duurt een paar tellen.").font(.footnote).foregroundStyle(Theme.muted)
        }
    }
    private static let colors = ["Netflix": "B1060F", "NLZIET": "0A7A6E", "NPO Start": "C75000", "NPO": "C75000", "Videoland": "B3123F", "Prime Video": "0F6FA8", "Disney+": "14307E", "HBO Max": "5A2A9C", "YouTube": "C4110C", "CANAL+": "2B2B2B", "Jellyfin": "6B4FBF", "Infuse": "B86A00", "Spotify": "147A3B"]
    @ViewBuilder private var inputs: some View {
        let list = HomePick.sources(tv)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PanelTitle("Bron")
                HStack(spacing: 10) { ForEach(list, id: \.self) { s in Button { source(s) } label: { Text(s).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52).card(18) }.buttonStyle(PressStyle()) } }
            }
        }
    }

    private func press(_ a: String, _ b: String) {
        guard let remote = isApple ? HomePick.appleRemote(states) : HomePick.tvRemote(states) else { return }
        presses += 1
        run("Afstandsbediening") { try await $0.service("remote", "send_command", data: ["entity_id": .string(remote.id), "command": .string(isApple ? a : b)]) }
    }
    private func power(_ isOff: Bool) {
        presses += 1
        if isApple, let apple { run("Apple TV") { try await $0.service("media_player", isOff ? "turn_on" : "turn_off", entity: apple.id) } }
        else if let remote = HomePick.tvRemote(states) { run("Tv") { try await $0.service("remote", isOff ? "turn_on" : "turn_off", entity: remote.id) } }
    }
    /// Staat de tv aan, dan regelt die het geluid, ook van een soundbar die erop zit.
    private func loud(_ service: String, _ code: String) {
        presses += 1
        if let remote = HomePick.tvRemote(states), remote.isOn { run("Geluid") { try await $0.service("remote", "send_command", data: ["entity_id": .string(remote.id), "command": .string(code)]) }; return }
        guard let bar = bar ?? tv else { return }
        if service == "mute" {
            var isMuted = false
            if case .bool(let b)? = bar.attributes["is_volume_muted"] { isMuted = b }
            run("Geluid") { try await $0.service("media_player", "volume_mute", data: ["entity_id": .string(bar.id), "is_volume_muted": .bool(!isMuted)]) }
        } else { run("Geluid") { try await $0.service("media_player", service, entity: bar.id) } }
    }
    private func open(_ app: String) {
        guard busy == nil, let apple else { return }
        busy = app; presses += 1
        let script = states.first { $0.id == "script.apple_tv_app_starten" }
        Task {
            defer { busy = nil }
            guard let client = services.homeAssistant else { return }
            do {
                if script != nil { try await client.service("script", "apple_tv_app_starten", data: ["app": .string(app)]) }
                else { try await client.service("media_player", "select_source", data: ["entity_id": .string(apple.id), "source": .string(app)]) }
                await status.loadHome(services)
            } catch { store.show(app, error) }
        }
    }
    private func source(_ name: String) { guard let tv else { return }; presses += 1; run(name) { try await $0.service("media_player", "select_source", data: ["entity_id": .string(tv.id), "source": .string(name)]) } }
    private func run(_ title: String, _ work: @escaping @MainActor (HomeAssistant) async throws -> Void) {
        guard let client = services.homeAssistant else { return }
        Task { do { try await work(client) } catch { store.show(title, error) } }
    }
}

/// Eén knop voor een filmavond, en één om alles weer terug te zetten.
struct MovieNightCard: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage("movieNight") private var isOn = false
    @State private var isBusy = false
    var body: some View {
        if status.states.contains(where: { $0.id == "script.homehub_filmavond" }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 13) {
                    TileIcon(icon: "popcorn", color: isOn ? Color(uiColor: Theme.hex("7A3FF0")) : nil)
                    VStack(alignment: .leading, spacing: 2) { Text("Filmavond").font(.body.weight(.semibold)); Text(isOn ? "Klaar? Dan zet de app je lampen en gordijn terug zoals ze stonden. De beamer zet je zelf uit." : "Dimt het licht, sluit het gordijn en zet de beamer aan.").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                }
                HStack(spacing: 10) {
                    Button("Start") { run("homehub_filmavond", true) }.buttonStyle(PillButton())
                    Button("Film klaar") { run("homehub_film_klaar", false) }.buttonStyle(PillButton(color: Theme.bar))
                    if isBusy { ProgressView().padding(.leading, 6) }
                }
                .disabled(isBusy)
            }
            .padding(15).frame(maxWidth: .infinity, alignment: .leading).card(highlighted: isOn)
        }
    }
    private func run(_ script: String, _ on: Bool) {
        guard let client = services.homeAssistant else { return }
        isBusy = true
        Task { defer { isBusy = false }; do { try await client.service("script", "turn_on", entity: "script." + script); withAnimation { isOn = on }; try? await Task.sleep(for: .seconds(2)); await status.loadHome(services) } catch { store.show("Filmavond", error) } }
    }
}

// MARK: Muziek

struct MusicView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var level = 0.0
    @State private var isTouching = false
    @State private var busy: String?
    private var player: HAState? { HomePick.spotify(status.states) }
    private var isActive: Bool { ["playing", "paused"].contains(player?.state ?? "") }
    private var cover: URL? {
        guard let base = services.homeAssistantURL, let path = player?.attributes["entity_picture"]?.text else { return nil }
        return path.hasPrefix("/") ? URL(string: base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) : URL(string: path)
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                if let player {
                    if isActive { playing(player) } else {
                        ContentUnavailableView { Label("Er speelt niets", systemImage: "music.note") } description: { Text("Start iets in Spotify. Daarna bedien je het hier, en kies je op welke speaker het speelt.") } actions: { Button("Open Spotify") { openURL(URL(string: "https://open.spotify.com")!) }.buttonStyle(PillButton()) }
                    }
                    speakers(player)
                } else if status.states.isEmpty { ProgressView().padding(.top, 60) } else { ContentUnavailableView("Spotify is niet gekoppeld", systemImage: "music.note", description: Text("Voeg Spotify toe in Home Assistant.")) }
            }
            .padding(18)
        }
        .pageTitle("Muziek")
        .task(id: services.homeAssistantURL) { await poll(every: 5) { await status.loadHome(services) } }
        .onChange(of: player?.number("volume_level"), initial: true) { _, new in if !isTouching { level = new ?? 0 } }
    }
    private func playing(_ p: HAState) -> some View {
        VStack(spacing: 20) {
            AsyncImage(url: cover) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { ZStack { Theme.accent.opacity(0.2); Image(systemName: "music.note").font(.system(size: 54)).foregroundStyle(Theme.muted) } } }
                .frame(width: 250, height: 250).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)).shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            VStack(spacing: 4) {
                Text(p.attributes["media_title"]?.text ?? "Onbekend").font(.title2.weight(.bold)).multilineTextAlignment(.center).lineLimit(2)
                Text(p.attributes["media_artist"]?.text ?? "").font(.body).foregroundStyle(Theme.muted).lineLimit(1)
            }
            HStack(spacing: 30) {
                control("backward.fill", "Vorige", 24) { send("media_previous_track") }
                Button { send("media_play_pause") } label: { Image(systemName: p.state == "playing" ? "pause.fill" : "play.fill").font(.system(size: 30)).foregroundStyle(.white).frame(width: 76, height: 76).background(Theme.accent, in: Circle()) }.buttonStyle(PressStyle()).accessibilityLabel(p.state == "playing" ? "Pauze" : "Speel")
                control("forward.fill", "Volgende", 24) { send("media_next_track") }
            }
            if HomePick.does(p, 4) {
                HStack(spacing: 12) {
                    Image(systemName: "speaker.fill").foregroundStyle(Theme.muted)
                    Slider(value: $level, in: 0...1) { touching in isTouching = touching; if !touching { send("volume_set", ["volume_level": .number((level * 100).rounded() / 100)]) } }
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(Theme.muted)
                }
                .accessibilityLabel("Volume")
            }
        }
        .frame(maxWidth: .infinity).padding(22).card()
    }
    private func control(_ icon: String, _ label: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View { Button(action: action) { Image(systemName: icon).font(.system(size: size)).frame(width: 58, height: 58).contentShape(Rectangle()) }.buttonStyle(PressStyle()).accessibilityLabel(label) }
    @ViewBuilder private func speakers(_ p: HAState) -> some View {
        let list = HomePick.sources(p), now = p.attributes["source"]?.text
        if !list.isEmpty {
            CardSection("Speel op", footer: isActive ? nil : "Tik op een speaker om verder te gaan waar je gebleven was.") {
                ForEach(list, id: \.self) { s in
                    Button { move(s) } label: {
                        HStack(spacing: 13) { TileIcon(icon: s.lowercased().contains("mac") ? "desktopcomputer" : s.lowercased().contains("bar") ? "hifispeaker" : s.lowercased().contains("phone") ? "iphone" : "homepod"); Text(s).font(.body.weight(.medium)); Spacer(); if busy == s { ProgressView() } else if s == now && isActive { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Theme.tint) } }.contentShape(Rectangle())
                    }
                }
            }
        }
    }
    private func send(_ service: String, _ data: [String: JSONValue] = [:]) {
        guard let client = services.homeAssistant, let player else { return }
        Task { do { try await client.service("media_player", service, data: data.merging(["entity_id": .string(player.id)]) { a, _ in a }); try? await Task.sleep(for: .milliseconds(900)); await status.loadHome(services) } catch { store.show("Spotify", error) } }
    }
    private func move(_ speaker: String) {
        guard let client = services.homeAssistant, let player, busy == nil else { return }
        busy = speaker
        Task { defer { busy = nil }; do { try await client.service("media_player", "select_source", data: ["entity_id": .string(player.id), "source": .string(speaker)]); try? await Task.sleep(for: .seconds(2)); await status.loadHome(services) } catch { store.show(speaker, error) } }
    }
}

// MARK: Sferen

struct MoodsView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @State private var colors: [String: [Shade]] = [:]
    @State private var chosen: String?
    @State private var last: String?
    @State private var busy: String?
    var body: some View {
        let groups = HueScenes.groups(status.states), group = groups.first { $0.name == chosen } ?? groups.first
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if groups.isEmpty { if status.states.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 60) } else { ContentUnavailableView("Geen sferen gevonden", systemImage: "paintpalette", description: Text("Sferen maak je in de Hue-app. Daarna staan ze ook hier.")) } }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(groups) { g in
                            let isOn = g.id == group?.id
                            Button { withAnimation(.snappy) { chosen = g.name } } label: { Text(g.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(isOn ? Color.white : Color.primary).padding(.horizontal, 17).frame(height: 44).background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card), in: Capsule()).overlay { Capsule().strokeBorder(Theme.line) } }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                        }
                    }
                }
                .scrollClipDisabled()
                if let group {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { ForEach(group.scenes) { tile($0, group.name) } }
                }
            }
            .padding(18)
        }
        .pageTitle("Sferen")
        .sensoryFeedback(.impact(weight: .light), trigger: last)
        .task(id: services.homeAssistantURL) {
            if status.states.isEmpty { await status.loadHome(services) }
            if let old = Remembered.load("sferen", as: [String: [[Double]]].self) { colors = old.value.mapValues { $0.compactMap { $0.count == 3 ? Shade(red: $0[0], green: $0[1], blue: $0[2]) : nil } } }
            if let new = try? await services.homeAssistant?.hueColors(), !new.isEmpty {
                colors = new
                if let data = try? JSONEncoder().encode(new.mapValues { $0.map { [$0.red, $0.green, $0.blue] } }) { Remembered.save("sferen", data) }
            }
        }
    }
    private func tile(_ s: HAState, _ group: String) -> some View {
        let name = s.attributes["name"]?.text ?? s.name, shades = colors[HueScenes.key(group, name)] ?? []
        let list = shades.isEmpty ? [Color(uiColor: Theme.hex("FFB45E")), Color(uiColor: Theme.hex("FFE2B8"))] : shades.count == 1 ? [shades[0].color, shades[0].color.opacity(0.65)] : shades.map(\.color)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button { press(s) } label: {
            ZStack(alignment: .bottomLeading) {
                shape.fill(LinearGradient(colors: list, startPoint: .topLeading, endPoint: .bottomTrailing))
                LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .center, endPoint: .bottom).clipShape(shape)
                HStack { Text(name.capitalizedFirst).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading); Spacer(minLength: 0); if busy == s.id { ProgressView().tint(.white) } else if last == s.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white).font(.title3) } }.padding(13)
            }
            .frame(height: 104).overlay { shape.strokeBorder(last == s.id ? Color.white : Color.white.opacity(0.14), lineWidth: last == s.id ? 2 : 1) }
        }
        .buttonStyle(PressStyle()).accessibilityLabel("Sfeer \(name)")
    }
    private func press(_ s: HAState) {
        guard let client = services.homeAssistant, busy == nil else { return }
        busy = s.id
        Task { defer { busy = nil }; do { try await client.service("scene", "turn_on", entity: s.id); last = s.id } catch { store.show(s.name, error) } }
    }
}

// MARK: Wat zullen we kijken?

struct WatchPickView: View {
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var mood = Mood.any
    @State private var kind = "Alles"
    @State private var isShort = false
    @State private var all: [Jellyfin.Pick] = []
    @State private var picks: [Jellyfin.Pick] = []
    @State private var ideas: [MediaItem] = []
    @State private var hasLoaded = false
    @State private var web: WebTarget?
    @State private var turns = 0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Waar heb je zin in?").font(.title3.weight(.semibold))
                    FlowRow(spacing: 8) {
                        ForEach(Mood.allCases, id: \.self) { m in
                            Button { mood = m; shuffle() } label: { Text(m.rawValue).font(.system(size: 15, weight: .semibold)).foregroundStyle(m == mood ? Color.white : Color.primary).padding(.horizontal, 15).frame(height: 42).background(m == mood ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.09)), in: Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(m == mood ? .isSelected : [])
                        }
                    }
                    Picker("Soort", selection: $kind) { ForEach(["Alles", "Films", "Series"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
                    Toggle("Hooguit anderhalf uur", isOn: $isShort)
                }
                .padding(16).card()
                Button { shuffle() } label: { Label("Verras me", systemImage: "dice").frame(maxWidth: .infinity) }.buttonStyle(PillButton()).sensoryFeedback(.impact, trigger: turns)
                if services.secrets[.jellyfin] == nil { ConnectPrompt(service: .jellyfin, text: "Dan kiest de app uit wat je al in huis hebt.").frame(minHeight: 260) }
                else if !picks.isEmpty {
                    PanelTitle("Staat klaar in huis")
                    ForEach(picks) { p in
                        Button { if let url = services.jellyfin(store)?.page(p) { web = WebTarget(title: store.containers.first(where: Service.jellyfin.matches)?.name ?? "jellyfin", url: url) } } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Poster(url: services.jellyfin(store)?.picture(p), title: p.title).frame(width: 92)
                                VStack(alignment: .leading, spacing: 5) { Text(p.title).font(.headline); Text(p.detail).font(.system(size: 14)).foregroundStyle(Theme.muted); if let text = p.Overview { Text(text).font(.system(size: 14)).lineLimit(4) } }.multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(12).card().contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                } else if hasLoaded { Text(all.isEmpty ? "Er staat niets klaar dat nog niet is gezien." : "Dit staat niet in huis. Kies iets anders, of vraag hieronder iets aan.").foregroundStyle(Theme.muted) }
                else { ProgressView().frame(maxWidth: .infinity) }
                if !ideas.isEmpty {
                    PanelTitle("Of vraag aan")
                    ScrollView(.horizontal, showsIndicators: false) { HStack(alignment: .top, spacing: 12) { ForEach(ideas) { i in NavigationLink { MediaDetailView(id: i.tmdbID, isTV: i.isTV, title: i.displayTitle) } label: { PosterCard(item: i).frame(width: 118) }.buttonStyle(.plain) } } }.scrollClipDisabled()
                }
            }
            .padding(18)
        }
        .pageTitle("Wat zullen we kijken?")
        .navigationDestination(item: $web) { WebScreen(target: $0) }
        .onChange(of: kind) { shuffle() }.onChange(of: isShort) { shuffle() }
        .task(id: services.baseURL(.jellyfin, store)) {
            if store.containers.isEmpty { await store.loadContainers() }
            if let list = try? await services.jellyfin(store)?.unseen() { all = list; hasLoaded = true; shuffle() } else if services.baseURL(.jellyfin, store) != nil { hasLoaded = true }
        }
        .task(id: "\(mood)\(kind)\(services.baseURL(.seerr, store)?.absoluteString ?? "")") { await loadIdeas() }
    }
    private func shuffle() { turns += 1; withAnimation(.snappy) { picks = WatchPick.choose(all, mood: mood, short: isShort, kind: kind) } }
    private func loadIdeas() async {
        guard let client = services.seerr(store) else { return }
        let path = kind == "Series" ? "/discover/tv" : "/discover/movies"
        var query = [("sortBy", "popularity.desc")]
        // Series kennen een paar genres niet; dan gelden de algemene suggesties.
        if kind != "Series", let g = mood.numbers.first { query.append(("genre", "\(g)")) }
        if let list = try? await client.list(path, query: query), !Task.isCancelled { ideas = Array(list.filter { ($0.mediaInfo?.status ?? 1) < 4 }.prefix(12)) }
    }
}
/// Zet knoppen naast elkaar en begint een nieuwe regel als het niet past.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let r = place(proposal.width ?? 320, subviews); return CGSize(width: proposal.width ?? r.width, height: r.height) }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (i, p) in place(bounds.width, subviews).points.enumerated() { subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) } }
    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, points: [CGPoint] = [], most: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y)); x += s.width + spacing; row = max(row, s.height); most = max(most, x - spacing)
        }
        return (points, most, y + row)
    }
}

// MARK: Verzamelingen

struct SetsView: View {
    @Environment(ServicesStore.self) private var services
    var body: some View {
        ScrollView {
            if services.secrets[.seerr] == nil { ConnectPrompt(service: .seerr, text: "Dan vraag je hieruit films aan.").frame(minHeight: 320) } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(FilmSet.all) { s in
                        NavigationLink { SetView(set: s) } label: {
                            VStack(alignment: .leading, spacing: 14) { Image(systemName: s.icon).font(.system(size: 26, weight: .medium)).foregroundStyle(Theme.tint).frame(height: 30); Text(s.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8) }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(16).card(22).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(18)
            }
        }
        .pageTitle("Filmverzamelingen")
    }
}
struct SetView: View {
    let set: FilmSet
    @Environment(ServerStore.self) private var store
    @Environment(ServicesStore.self) private var services
    @State private var items: [MediaItem] = []
    @State private var error: String?
    @State private var hasLoaded = false
    var body: some View {
        ScrollView {
            let here = items.filter { ($0.mediaInfo?.status ?? 1) >= 4 }.count
            VStack(alignment: .leading, spacing: 16) {
                if hasLoaded && !items.isEmpty { Text(here == 0 ? "Nog niets hiervan in huis" : "\(here) van de \(items.count) in huis").foregroundStyle(Theme.muted) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 18) { ForEach(items) { i in NavigationLink { MediaDetailView(id: i.tmdbID, isTV: i.isTV, title: i.displayTitle) } label: { PosterCard(item: i) }.buttonStyle(.plain) } }
            }
            .padding(18)
        }
        .overlay { if let error { ContentUnavailableView("Laden lukt niet", systemImage: "exclamationmark.triangle", description: Text(error)) } else if !hasLoaded { ProgressView() } else if items.isEmpty { ContentUnavailableView("Niets gevonden", systemImage: "film") } }
        .pageTitle(set.title).navigationBarTitleDisplayMode(.inline)
        .task(id: services.baseURL(.seerr, store)) {
            guard let client = services.seerr(store) else { return }
            do { items = try await client.films(set); error = nil; hasLoaded = true } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: Je jaar in cijfers

struct YearView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @AppStorage("energyPrice") private var price = 0.0
    @State private var year = YearReview.first()
    @State private var lines: [String: [YearReview.Line]] = [:]
    @State private var months: [StatPoint] = []
    @State private var isLoading = true
    private static let order = ["werk", "film", "pakket", "papier", "net"]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Picker("Jaar", selection: $year) { ForEach([YearReview.year() - 1, YearReview.year()], id: \.self) { Text(String($0)).tag($0) } }.pickerStyle(.segmented)
                let all = Self.order.flatMap { lines[$0] ?? [] }
                if !months.isEmpty { power }
                if !all.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                        ForEach(all) { l in
                            HStack(spacing: 15) { TileIcon(icon: l.icon); VStack(alignment: .leading, spacing: 3) { Text(l.title).font(.title3.weight(.bold)); if !l.detail.isEmpty { Text(l.detail).font(.system(size: 14)).foregroundStyle(Theme.muted) } }; Spacer(minLength: 0) }.padding(15).card()
                        }
                    }
                }
                if isLoading { HStack(spacing: 10) { ProgressView(); Text("Je jaar wordt opgeteld…").foregroundStyle(Theme.muted) } }
                else if all.isEmpty && months.isEmpty { ContentUnavailableView("Nog niets bekend", systemImage: "calendar", description: Text("Van dit jaar heeft de app geen gegevens.")) }
                Text("De app telt alleen wat er nog bewaard is. Pakketten telt hij sinds je HomeHub gebruikt, en stroom sinds je meter in Home Assistant staat.").font(.footnote).foregroundStyle(Theme.muted)
            }
            .padding(18)
        }
        .pageTitle("Je jaar in cijfers")
        .task(id: "\(year)\(services.homeAssistantURL?.absoluteString ?? "")\(store.containers.isEmpty)") { await load() }
    }
    private var power: some View {
        let total = months.reduce(0) { $0 + max($1.value, 0) }, top = months.max { $0.value < $1.value }
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(Int(total.rounded())) kWh stroom").font(.title2.weight(.bold))
            Text([price > 0 ? "Ongeveer \(PowerUse.money(total, price))" : nil, top.map { "meeste in \($0.date.formatted(Date.FormatStyle(locale: Locale(identifier: "nl_NL")).month(.wide)))" }].compactMap { $0 }.joined(separator: ", ").capitalizedFirst).font(.system(size: 14)).foregroundStyle(Theme.muted)
            Chart(months) { m in BarMark(x: .value("Maand", m.date, unit: .month), y: .value("kWh", max(m.value, 0))).foregroundStyle(m.id == top?.id ? Theme.warm : Theme.barBlue).cornerRadius(5) }
                .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) } }
                .environment(\.locale, Locale(identifier: "nl_NL")).frame(height: 150)
        }
        .padding(16).card()
    }
    private func load() async {
        isLoading = true; lines = [:]; months = []
        defer { isLoading = false }
        let calendar = Calendar.current, year = year
        guard let start = calendar.date(from: DateComponents(year: year)), let end = calendar.date(from: DateComponents(year: year + 1)) else { return }
        func inYear(_ d: Date?) -> Bool { d.map { $0 >= start && $0 < end } ?? false }
        lines["pakket"] = YearReview.parcels(ParcelArchive.load(), year)
        if status.states.isEmpty { await status.loadHome(services) }
        if let client = services.homeAssistant {
            if let id = HomePick.meter(status.states)?.id, let points = try? await client.statistics([id], since: start, period: "month", kind: "change")[id] { months = points.filter { inYear($0.date) } }
            if let id = HomePick.roster(status.states)?.id, let work = try? await client.work(id, from: start, to: min(end, Date())) { lines["werk"] = YearReview.work(work) }
        }
        if let papers = services.paperless(store) , let list = try? await papers.documents(), let names = try? await papers.catalog() {
            let mine = list.filter { $0.day.hasPrefix("\(year)") }, top = YearReview.top(mine.compactMap { names.name(.correspondents, $0.correspondent) })
            if !mine.isEmpty { lines["papier"] = [YearReview.Line(icon: "doc.on.doc", title: "\(mine.count) documenten", detail: top.map { "De meeste van \($0.0) (\($0.1))" } ?? "")] }
        }
        if let client = services.jellyfin(store), let history = try? await client.history() {
            let films = history.films.values.filter { inYear($0) }.count, series = history.series.values.filter { inYear($0) }.count
            let gone = (try? await services.arr(.radarr, store)?.seen(from: start, to: end)) ?? 0
            let total = max(films, 0) + gone
            if total + series > 0 { lines["film"] = [YearReview.Line(icon: "popcorn", title: [total > 0 ? "\(total) \(total == 1 ? "film" : "films")" : nil, series > 0 ? "\(series) \(series == 1 ? "serie" : "series")" : nil].compactMap { $0 }.joined(separator: " en "), detail: "Bekeken op je eigen server")] }
        }
        if let speeds = store.extra?.snelheid?.filter({ inYear($0.date) }), let best = speeds.map(\.down).max(), year == YearReview.year() { lines["net"] = [YearReview.Line(icon: "speedometer", title: "\(Int(best.rounded())) Mbit per seconde", detail: "Je snelste meting van je internet")] }
    }
}
