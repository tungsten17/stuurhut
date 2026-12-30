import SwiftUI

/// Alle camera's uit Home Assistant naast elkaar. Tik op een beeld voor de grote versie.
struct CamerasView: View {
    @Environment(ServicesStore.self) private var services
    @Environment(HomeStatus.self) private var status
    @Environment(Router.self) private var router
    @State private var cameras: [HAState] = []
    @State private var hasLoaded = false
    @AppStorage("hiddenCameras") private var hiddenText = ""
    @State private var round = 0
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.hasSidebar) private var isWide
    /// Op een iPhone die je dwars houdt, vullen alle camera's samen het scherm.
    private var isWall: Bool { height == .compact && !isWide && visible.count > 0 }

    private var hidden: Set<String> { Set(hiddenText.split(separator: ",").map(String.init)) }
    private var visible: [HAState] { cameras.filter { !hidden.contains($0.id) } }

    var body: some View {
        Group { if isWall { wall } else { page } }
            .onChange(of: isWall, initial: true) { _, wall in if router.tab == .cameras { router.hidesBar = wall } }
            .onDisappear { if isWall { router.hidesBar = false } }
            .task { if services.homeAssistantURL == nil { await services.resolveHomeAssistant() } }
            .task(id: services.homeAssistantURL) { await poll(every: 30) { await load() } }
    }
    private var wall: some View {
        let columns = visible.count == 1 ? 1 : visible.count <= 4 ? 2 : 3
        return GeometryReader { geo in
            let rows = (visible.count + columns - 1) / columns
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                ForEach(visible) { camera in NavigationLink { CameraScreen(camera: camera) } label: { CameraTile(camera: camera, round: round, isBare: true).frame(height: (geo.size.height - CGFloat(rows - 1) * 6) / CGFloat(rows)) }.buttonStyle(.plain) }
            }
        }
        .background(Color.black.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar).statusBarHidden()
    }
    private var page: some View {
        MainPage(tab: .cameras, title: "Camera's", subtitle: visible.isEmpty ? "" : "\(visible.count) in beeld") {
            if HomePick.bell(status.states) != nil || HomePick.doorButton(status.states) != nil { HeaderButton("Deurbel", "bell.and.waves.left.and.right") { router.showsDoorbell = true } }
            HeaderButton("Ververs alle beelden", "arrow.clockwise") { round += 1; Task { await load() } }.sensoryFeedback(.impact(weight: .light), trigger: round)
            if !hidden.isEmpty { HeaderButton("Toon alle camera's", "eye") { hiddenText = "" } }
        } content: {
            if !services.isConfigured(.homeAssistant) { ConnectPrompt(service: .homeAssistant, text: "Dan zie je hier al je camera's.").frame(minHeight: 340) }
            else if !hasLoaded { ServiceUnavailable(service: .homeAssistant).frame(maxWidth: .infinity, minHeight: 340) }
            else if visible.isEmpty { ContentUnavailableView("Geen camera's", systemImage: "video.slash") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                ForEach(visible) { camera in
                    NavigationLink { CameraScreen(camera: camera) } label: { CameraTile(camera: camera, round: round, canTurn: !HomePick.motors(camera, status.states).isEmpty) }
                        .buttonStyle(PressStyle())
                        .contextMenu { Button { hide(camera) } label: { Label("Verberg deze camera", systemImage: "eye.slash") } }
                }
            }
        }
    }

    private func hide(_ camera: HAState) { hiddenText = (hidden.union([camera.id])).sorted().joined(separator: ",") }
    private func load() async {
        guard let states = try? await services.homeAssistant?.states() else { return }
        cameras = HomePick.cameras(states)
        hasLoaded = true
    }
}

private struct CameraTile: View {
    let camera: HAState
    /// Telt op als je op ververs tikt; dan haalt elke tegel meteen een nieuw beeld.
    var round = 0
    var canTurn = false
    var isBare = false
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    @State private var hasFailed = false

    var body: some View {
        Group { if isBare { Color.black.overlay { if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView().tint(.white) } }.overlay(alignment: .bottomLeading) { Text(camera.shortName).font(.footnote.weight(.semibold)).foregroundStyle(.white).padding(8).shadow(radius: 3) } } else { tile } }
        .accessibilityElement(children: .combine)
        .onChange(of: round) { image = nil; hasFailed = false }
        .task(id: "\(round)\(services.homeAssistantURL?.absoluteString ?? "")") {
            await poll(every: camera.showsRecording ? 60 : isBare ? 2 : 5) {
                guard let client = services.homeAssistant else { return }
                if let data = try? await client.snapshot(camera.id), let new = UIImage(data: data) { image = new; hasFailed = false } else if !Task.isCancelled { hasFailed = true }
            }
        }
    }
    private var tile: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.black.aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if let image { Image(uiImage: image).resizable().scaledToFill() }
                    else if hasFailed {
                        VStack(spacing: 8) {
                            Image(systemName: camera.isAvailable ? "play.circle" : "video.slash").font(.largeTitle)
                            Text(camera.isAvailable ? "Tik voor live beeld" : "Niet bereikbaar").font(.subheadline)
                        }
                        .foregroundStyle(.white.opacity(0.8))
                    } else { ProgressView().tint(.white) }
                }
                .clipped()
            HStack {
                Text(camera.shortName).font(.body.weight(.semibold)).lineLimit(1)
                Spacer()
                if camera.showsRecording && image != nil { Text("Laatste opname").font(.system(size: 14)).foregroundStyle(Theme.muted) }
                if canTurn { Label("Kan draaien", systemImage: "arrow.up.and.down.and.arrow.left.and.right").font(.system(size: 14)).foregroundStyle(Theme.muted) }
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .card()
    }
}

/// Eén camera groot. Het beeld ververst steeds; de speler van Home Assistant geeft vloeiend beeld met geluid.
struct CameraScreen: View {
    let camera: HAState
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    @State private var showsLive = false
    @State private var zoom = 1.0
    @State private var startZoom = 1.0
    @State private var turning: HomePick.Direction?
    @Environment(HomeStatus.self) private var status
    @Environment(ServerStore.self) private var store

    var body: some View {
        Group {
            if showsLive || camera.showsRecording {
                HAWebScreen(page: HAPage(title: camera.shortName, icon: "video", path: "/lovelace?more-info-entity-id=\(camera.id)"))
            } else { still }
        }
        .pageTitle(camera.shortName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var motors: [HomePick.Direction: String] { HomePick.motors(camera, status.states) }

    private var still: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image).resizable().scaledToFit().scaleEffect(zoom)
                    .gesture(MagnifyGesture().onChanged { zoom = min(max(startZoom * $0.magnification, 1), 5) }.onEnded { _ in startZoom = zoom })
                    .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5; startZoom = zoom } }
                    .simultaneousGesture(motors.isEmpty ? nil : DragGesture(minimumDistance: 24).onEnded { turn($0.translation) })
                    .accessibilityLabel("Beeld van \(camera.shortName)")
            } else { ProgressView().tint(.white) }
            if !motors.isEmpty && image != nil { controls }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let image { SavePhotoButton(image: image) }
                Button("Live") { showsLive = true }
            }
        }
        .toolbarBackground(.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sensoryFeedback(.impact, trigger: turning) { $1 != nil }
        .task(id: services.homeAssistantURL) {
            if status.states.isEmpty { await status.loadHome(services) }
            var misses = 0
            await poll(every: 1) {
                guard let client = services.homeAssistant else { return }
                if let data = try? await client.snapshot(camera.id), let new = UIImage(data: data) { image = new; misses = 0 }
                else if !Task.isCancelled { misses += 1; if misses > 1 && image == nil { showsLive = true } }
            }
        }
    }

    /// Veeg over het beeld, of tik op een pijl.
    private var controls: some View {
        VStack {
            Spacer()
            VStack(spacing: 6) {
                arrow(.up, "chevron.up")
                HStack(spacing: 34) { arrow(.left, "chevron.left"); arrow(.right, "chevron.right") }
                arrow(.down, "chevron.down")
                Text("Veeg over het beeld om de camera te draaien").font(.footnote).foregroundStyle(.white.opacity(0.75)).padding(.top, 4)
            }
            .padding(.bottom, 18)
        }
    }
    private func arrow(_ direction: HomePick.Direction, _ icon: String) -> some View {
        Button { press(direction) } label: { Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).frame(width: 52, height: 52).background(turning == direction ? Theme.accent : .white.opacity(0.16), in: Circle()) }
            .disabled(motors[direction] == nil || turning != nil)
            .accessibilityLabel(direction == .left ? "Draai naar links" : direction == .right ? "Draai naar rechts" : direction == .up ? "Draai omhoog" : "Draai omlaag")
    }
    /// Je sleept het beeld opzij, dus de camera draait de andere kant op, net als bij een kaart.
    private func turn(_ move: CGSize) {
        guard zoom <= 1.05 else { return }
        if abs(move.width) > abs(move.height) { press(move.width > 0 ? .left : .right) } else { press(move.height > 0 ? .up : .down) }
    }
    private func press(_ direction: HomePick.Direction) {
        guard turning == nil, let id = motors[direction], let client = services.homeAssistant else { return }
        turning = direction
        Task {
            do { try await client.service("button", "press", entity: id) } catch { store.show(camera.shortName, error) }
            turning = nil
        }
    }
}
