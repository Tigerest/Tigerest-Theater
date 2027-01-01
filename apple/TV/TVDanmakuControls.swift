import SwiftUI
import AppleCore

/// The catalog and selection contract are shared with iPad; only focusable TV
/// controls differ. Shared correction requires a deliberate opt-in each visit.
struct TVDanmakuControls: View {
    @ObservedObject var repository: DanmakuRepository
    /// 弹幕样子, over the film: this panel closes for it.
    let look: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var sourceURL = ""
    @State private var works: [JSONValue] = []
    @State private var episodes: [JSONValue] = []
    @State private var work: JSONValue = .null
    @State private var busy = false
    @State private var message = ""
    @State private var share = false
    @State private var operation: Task<Void, Never>?
    @State private var operationID = UUID()
    /// Which of the episodes is the one that plays.
    @State private var playing: Int?
    @FocusState private var onPlaying: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { rows in List {
                Section("当前视频") {
                    Toggle("启用弹幕", isOn: Binding(get: { repository.enabled }, set: { enabled in
                        run { _ = try await repository.dispatch("setEnabled", [.bool(enabled)]) }
                    })).disabled(busy).accessibilityIdentifier("tv.danmaku.enabled")
                    Button("重新自动匹配") { repository.refresh() }
                        .disabled(busy || !repository.enabled).accessibilityIdentifier("tv.danmaku.refresh")
                    if !repository.status.isEmpty { Text(repository.status).foregroundStyle(.secondary) }
                }
                Section("样子") {
                    Button("调整范围、字号、不透明度和速度") { look() }
                        .disabled(!repository.enabled).accessibilityIdentifier("tv.danmaku.look")
                    Text("回到画面上调，改了马上看到。").font(.caption).foregroundStyle(.secondary)
                }
                Section("手动搜索与选集") {
                    TextField("搜索作品", text: $keyword).onSubmit(search)
                        .accessibilityIdentifier("tv.danmaku.query")
                    Button("搜索") { search() }.disabled(busy || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("tv.danmaku.search")
                    Text("动画输入作品名；电视剧可输入“名称|tv”，电影可输入“名称|dy”。")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(works.enumerated()), id: \.offset) { index, candidate in
                        Button {
                            episodes = []; work = candidate
                            run {
                                let result = try await repository.episodes(for: candidate)
                                try Task.checkCancellation(); episodes = result
                                if result.isEmpty { message = "此作品暂无可选择的集数。" }
                                playing = repository.playing(in: result)
                                if playing != nil { standOnPlaying(in: rows) }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(candidate["animeTitle"].string ?? "作品")
                                if let hint = candidate["typeDescription"].string { Text(hint).font(.caption).foregroundStyle(.secondary) }
                            }
                        }.disabled(busy).accessibilityIdentifier("tv.danmaku.work.\(index)")
                    }
                }
                if !episodes.isEmpty {
                    Section(work["animeTitle"].string ?? "选择集数") {
                        if work["_extra"] == .null {
                            Toggle("同时纠正共享匹配", isOn: $share).disabled(busy)
                                .accessibilityIdentifier("tv.danmaku.share")
                            Text("仅开启此项后，所选集数才会提交到共享服务；需要当前服务器账号具有权限。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        // The one that plays stands first: the way to the 200th row of a list is long, and a list does not keep its place on it.
                        if let playing, episodes.indices.contains(playing) {
                            Button { choose(episodes[playing]) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(name(episodes[playing]))
                                    Text("正在播放的是这一集").font(.caption).foregroundStyle(.secondary)
                                }
                            }.disabled(busy).focused($onPlaying).id("playing").accessibilityIdentifier("tv.danmaku.playing")
                        }
                        ForEach(Array(episodes.enumerated()), id: \.offset) { index, episode in
                            Button(name(episode)) { choose(episode) }.disabled(busy).accessibilityIdentifier("tv.danmaku.episode.\(index)")
                        }
                    }
                }
                if !repository.sources.isEmpty {
                    Section("已加载来源") {
                        ForEach(repository.sources) { source in
                            VStack(alignment: .leading, spacing: 16) {
                                Toggle(source.title, isOn: Binding(get: {
                                    repository.sources.first { $0.id == source.id }?.enabled ?? false
                                }, set: { enabled in updateSource(source.id, enabled: enabled) }))
                                Text("\(source.comments.count) 条 · 偏移 \(source.delay, specifier: "%.1f") 秒")
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack(spacing: 24) {
                                    Button("提前 0.5 秒") { updateSource(source.id, delta: -0.5) }.disabled(source.delay <= -3600)
                                    Button("延后 0.5 秒") { updateSource(source.id, delta: 0.5) }.disabled(source.delay >= 3600)
                                    Button("重置偏移") { updateSource(source.id, reset: true) }.disabled(source.delay == 0)
                                }
                            }.disabled(busy)
                        }
                    }
                }
                Section("从网址加载") {
                    TextField("弹幕来源网址", text: $sourceURL).keyboardType(.URL).textInputAutocapitalization(.never)
                    Button("加载网址") {
                        let url = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        run { _ = try await repository.dispatch("loadUrl", [.string(url)]) }
                    }.disabled(busy || sourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if busy { ProgressView("正在获取弹幕…") }
                if !message.isEmpty { Text(message).foregroundStyle(.yellow) }
                Button("完成") { dismiss() }.accessibilityIdentifier("tv.danmaku.done")
            }
            }
            .navigationTitle("弹幕")
            .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        }
        .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        .onExitCommand { dismiss() }
        .onAppear { keyword = repository.searchTitle }
        .onDisappear { operationID = UUID(); operation?.cancel(); operation = nil; busy = false }
    }

    private func search() {
        guard !busy else { return }
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        works = []; episodes = []; work = .null
        run {
            let result = try await repository.search(query)
            try Task.checkCancellation(); works = result
            if result.isEmpty { message = "未找到对应作品，请尝试其他名称。" }
        }
    }
    private func name(_ episode: JSONValue) -> String { episode["episodeTitle"].string ?? DanmakuMatch.scalar(episode["episodeId"]) }
    private func choose(_ episode: JSONValue) {
        let selectedWork = work, shouldShare = share
        run { try await repository.select(episode, work: selectedWork, share: shouldShare) }
    }
    /// Its row takes the focus only once it is made and nothing is being read any more.
    private func standOnPlaying(in rows: ScrollViewProxy) {
        Task { @MainActor in
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(150))
                if onPlaying { return }
                rows.scrollTo("playing", anchor: .center); onPlaying = true
            }
        }
    }
    private func updateSource(_ id: String, enabled: Bool? = nil, delta: Double = 0, reset: Bool = false) {
        guard let source = repository.sources.first(where: { $0.id == id }) else { return }
        do { try repository.setSource(id, enabled: enabled ?? source.enabled, delay: reset ? 0 : min(3600, max(-3600, source.delay + delta))) }
        catch { message = "未能更新来源，请重新选择。" }
    }
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true; message = ""
        let id = UUID(); operationID = id
        operation = Task { @MainActor in
            defer { if operationID == id { busy = false; operation = nil } }
            do { try await action() }
            catch is CancellationError {}
            catch { if !Task.isCancelled { message = DanmakuRepository.words(error) } }
        }
    }
}

/// How the comments look, over the running film: left and right change a row, and the picture shows it at once.
struct TVDanmakuLook: View {
    let player: TVPlaybackController
    @ObservedObject var settings: TVPlaybackSettings
    @FocusState private var focused: String?
    @Environment(\.tvAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("弹幕样子").font(.headline).padding(.leading, 8)
            ForEach(TVPlaybackSettings.danmakuLook) { row in
                // The key goes to the next choice, and from the last to the first; left and right stop at the ends.
                Button { change(row, by: 1, wraps: true) } label: {
                    HStack(spacing: 18) {
                        Text(row.title)
                        Spacer(minLength: 20)
                        Image(systemName: "chevron.left").opacity(settings.beside(row, by: -1) == nil ? 0.2 : 1)
                        Text(settings.title(row)).monospacedDigit().frame(width: 230)
                        Image(systemName: "chevron.right").opacity(settings.beside(row, by: 1) == nil ? 0.2 : 1)
                    }.font(.callout).frame(maxWidth: .infinity)
                }
                .focused($focused, equals: row.key)
                .onMoveCommand { direction in
                    if direction == .left { change(row, by: -1) } else if direction == .right { change(row, by: 1) }
                }
                .accessibilityIdentifier("tv.danmaku.look." + row.key).accessibilityValue(settings.title(row))
            }
            Text("左右键调整，返回键关闭。会记住，以后的影片也这样显示。").font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
        }
        .padding(36).frame(width: 860)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 28))
        .onAppear { focused = TVPlaybackSettings.danmakuLook.first?.key }
    }
    private func change(_ row: TVSettingDefinition, by step: Int, wraps: Bool = false) {
        if let choice = settings.beside(row, by: step, wraps: wraps) { player.setDanmakuLook(row.key, choice.value) }
    }
}
