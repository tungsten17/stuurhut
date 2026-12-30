import SwiftUI

struct LogListView: View {
    @Environment(ServerStore.self) private var store
    @State private var files: [LogFile] = []
    @State private var error: String?
    @State private var isLoading = true

    var body: some View {
        List {
            if let error { Label(error, systemImage: "exclamationmark.triangle") }
            ForEach(files) { file in
                NavigationLink { LogScreen(source: .file(file)) } label: {
                    LabeledContent(file.name, value: Format.bytes(Double(file.size)))
                }
            }
        }
        .overlay { if isLoading && files.isEmpty { ProgressView() } }
        .pageTitle("Logboeken")
        .task {
            do {
                let reply: LogFilesReply = try await store.fetch(Q.logFiles)
                files = reply.logFiles.sorted { $0.name < $1.name }
            } catch let e as APIError { error = e.localizedDescription } catch {}
            isLoading = false
        }
    }
}

struct LogScreen: View {
    enum Source { case container(name: String), file(LogFile) }
    let source: Source
    @Environment(ServerStore.self) private var store
    @State private var lines: [String] = []
    @State private var error: String?
    @State private var isLive = true
    @State private var search = ""

    private var title: String {
        switch source {
        case .container(let name): return name
        case .file(let file): return file.name
        }
    }
    private var shown: [(offset: Int, element: String)] {
        let all = Array(lines.enumerated())
        return search.isEmpty ? all : all.filter { $0.element.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if let error { Label(error, systemImage: "exclamationmark.triangle").padding(.bottom, 8) }
                    ForEach(shown, id: \.offset) { item in
                        Text(item.element).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal)
            }
            .onChange(of: lines) { _, _ in if isLive && search.isEmpty { proxy.scrollTo("end", anchor: .bottom) } }
        }
        .pageTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek in dit logboek")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { isLive.toggle() } label: { Label(isLive ? "Pauzeer" : "Volg live", systemImage: isLive ? "pause" : "play") }
                ExplainButton(app: title, lines: lines)
                ShareLink(item: lines.joined(separator: "\n"))
            }
        }
        .task(id: isLive) {
            if isLive { await poll(every: 4) { await load() } }
        }
    }

    private func load() async {
        do {
            let new: [String]
            switch source {
            case .container(let name):
                guard let c = store.container(named: name) else { return }
                let reply: DockerReply<ContainerLogs> = try await store.fetch(Q.containerLogs, ["id": .string(c.apiID), "tail": .number(400)])
                new = reply.docker.logs.lines.map { Format.plain($0.message) }
            case .file(let file):
                let reply: LogFileReply = try await store.fetch(Q.logFile, ["path": .string(file.path), "lines": .number(400)])
                new = reply.logFile.content.split(separator: "\n", omittingEmptySubsequences: false).map { Format.plain(String($0)) }
            }
            if new != lines { lines = new }
            error = nil
        } catch let e as APIError { error = e.localizedDescription } catch {}
    }
}
