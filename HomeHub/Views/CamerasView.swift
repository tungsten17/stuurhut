import SwiftUI

/// Alle camera's uit Home Assistant naast elkaar. Tik op een beeld voor de grote versie.
struct CamerasView: View {
    @Environment(ServicesStore.self) private var services
    @State private var cameras: [HAState] = []
    @State private var hasLoaded = false
    @AppStorage("hiddenCameras") private var hiddenText = ""

    private var hidden: Set<String> { Set(hiddenText.split(separator: ",").map(String.init)) }
    private var visible: [HAState] { cameras.filter { !hidden.contains($0.id) } }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                ForEach(visible) { camera in
                    NavigationLink { CameraScreen(camera: camera) } label: { CameraTile(camera: camera) }
                        .buttonStyle(PressStyle())
                        .contextMenu { Button { hide(camera) } label: { Label("Verberg deze camera", systemImage: "eye.slash") } }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .overlay {
            if !services.isConfigured(.homeAssistant) { ConnectPrompt(service: .homeAssistant, text: "Dan zie je hier al je camera's.") }
            else if !hasLoaded { ServiceUnavailable(service: .homeAssistant) }
            else if visible.isEmpty { ContentUnavailableView("Geen camera's", systemImage: "video.slash") }
        }
        .navigationTitle("Camera's")
        .toolbar {
            if !hidden.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Toon alle") { hiddenText = "" } } }
        }
        .task { if services.homeAssistantURL == nil { await services.resolveHomeAssistant() } }
        .task(id: services.homeAssistantURL) { await poll(every: 30) { await load() } }
    }

    private func hide(_ camera: HAState) { hiddenText = (hidden.union([camera.id])).sorted().joined(separator: ",") }
    private func load() async {
        guard let states = try? await services.homeAssistant?.states() else { return }
        cameras = states.filter { $0.domain == "camera" }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        hasLoaded = true
    }
}

private struct CameraTile: View {
    let camera: HAState
    @Environment(ServicesStore.self) private var services
    @State private var image: UIImage?
    @State private var hasFailed = false

    var body: some View {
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
                Text(camera.name).font(.body.weight(.medium)).lineLimit(1)
                Spacer()
                if camera.showsRecording && image != nil { Text("Laatste opname").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(12)
        }
        .card()
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .task(id: services.homeAssistantURL) {
            await poll(every: camera.showsRecording ? 60 : 5) {
                guard let client = services.homeAssistant else { return }
                if let data = try? await client.snapshot(camera.id), let new = UIImage(data: data) { image = new; hasFailed = false } else if !Task.isCancelled { hasFailed = true }
            }
        }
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

    var body: some View {
        Group {
            if showsLive || camera.showsRecording {
                HAWebScreen(page: HAPage(title: camera.name, icon: "video", path: "/lovelace?more-info-entity-id=\(camera.id)"))
            } else { still }
        }
        .navigationTitle(camera.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var still: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image).resizable().scaledToFit().scaleEffect(zoom)
                    .gesture(MagnifyGesture().onChanged { zoom = min(max(startZoom * $0.magnification, 1), 5) }.onEnded { _ in startZoom = zoom })
                    .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5; startZoom = zoom } }
                    .accessibilityLabel("Beeld van \(camera.name)")
            } else { ProgressView().tint(.white) }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Live") { showsLive = true } } }
        .toolbarBackground(.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: services.homeAssistantURL) {
            var misses = 0
            await poll(every: 1) {
                guard let client = services.homeAssistant else { return }
                if let data = try? await client.snapshot(camera.id), let new = UIImage(data: data) { image = new; misses = 0 }
                else if !Task.isCancelled { misses += 1; if misses > 1 && image == nil { showsLive = true } }
            }
        }
    }
}
