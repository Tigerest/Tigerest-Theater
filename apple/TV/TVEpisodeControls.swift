import SwiftUI
import AppleCore

struct TVEpisodeControls: View {
    @ObservedObject var model: TVAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var operation: Task<Void, Never>?
    @State private var chosen: Task<Void, Never>?
    @State private var closed = false
    /// The row that has the focus, by the episode's id.
    @FocusState private var row: String?
    /// The list has been opened at the episode that plays.
    @State private var placed = false
    @State private var standing: Task<Void, Never>?
    private struct Shown: Equatable { let season: String?, loading: Bool }

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("选集").font(.largeTitle.bold())
                    Spacer()
                    Button("完成") { dismiss() }.accessibilityIdentifier("tv.episodes.done")
                }
                if !model.episodeSeasons.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 24) {
                            ForEach(model.episodeSeasons, id: \.selfID) { season in
                                Button(TVMedia.title(season)) { run { await model.selectEpisodeSeason(season) } }
                                    .disabled(model.episodeLoading || model.busy)
                                    .accessibilityIdentifier("tv.episodes.season." + TVMedia.id(season))
                                    .accessibilityValue(model.episodeSeasonID == TVMedia.id(season) ? "已选择" : "未选择")
                            }
                            if model.episodeSeasonsHaveMore {
                                Button("更多季") { run { await model.loadMoreEpisodeSeasons() } }
                                    .disabled(model.busy || model.episodeLoading)
                                    .accessibilityIdentifier("tv.episodes.moreSeasons")
                            }
                        }.padding(12)
                    }
                }
                if let error = model.episodeError {
                    HStack(spacing: 24) {
                        Text(error).foregroundStyle(.yellow).accessibilityIdentifier("tv.episodes.error")
                        Button("重试") { run { await model.reloadEpisodeContext() } }
                            .disabled(model.busy || model.episodeLoading).accessibilityIdentifier("tv.episodes.retry")
                    }
                }
                if model.episodeLoading || model.busy { ProgressView(model.busy ? "正在准备播放…" : "正在获取剧集…") }
                ScrollViewReader { list in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(model.episodeQueue, id: \.selfID) { item in
                                let current = model.currentEpisodeID == TVMedia.id(item)
                                Button {
                                    // What plays already goes on.
                                    if current { dismiss() } else { play(item) }
                                } label: {
                                    HStack(spacing: 20) {
                                        Image(systemName: current ? "play.circle.fill" : "play.circle")
                                        Text([TVMedia.episodeLabel(item), TVMedia.title(item)].compactMap { $0 }.joined(separator: " · "))
                                            .lineLimit(2)
                                        Spacer()
                                        if let note = Self.note(item, current: current) { Text(note).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .disabled(model.busy || model.episodeLoading)
                                .focused($row, equals: TVMedia.id(item))
                                .accessibilityIdentifier("tv.episodes.item." + TVMedia.id(item))
                                .accessibilityValue(current ? "已选择" : "未选择")
                            }
                            if model.episodeQueue.isEmpty && !model.episodeLoading { Text("暂无可播放剧集。").foregroundStyle(.secondary) }
                            if model.episodeHasMore, !model.episodeReading {
                                Button("加载更多剧集") { run { await model.loadMoreEpisodes() } }
                                    .disabled(model.busy || model.episodeLoading).accessibilityIdentifier("tv.episodes.more")
                            }
                        }.padding(12)
                    }
                    .task(id: Shown(season: model.episodeSeasonID, loading: model.episodeLoading)) {
                        guard !model.episodeLoading else { return }
                        await place(list)
                        await model.readEpisodesOn()
                    }
                    // What is read later may come in above the row the viewer stands on: they stay on it.
                    .onChange(of: model.episodeQueue.count) { if let row { stand(on: row, in: list) } }
                }
            }.padding(60)
        }
        .onExitCommand {
            // Back takes an episode back that has not begun yet.
            if model.busy { chosen?.cancel() }
            dismiss()
        }
        .onDisappear { closed = true; standing?.cancel(); operation?.cancel(); operation = nil }
    }

    /// Opens the list at the episode that plays.
    private func place(_ list: ScrollViewProxy) async {
        guard !placed, let current = model.currentEpisodeID, model.episodeQueue.contains(where: { TVMedia.id($0) == current }) else { return }
        placed = true
        stand(on: current, in: list)
        await standing?.value
    }
    /// The row is made only once it has been scrolled to, and a list that grows drops it for a moment: the focus is
    /// asked for until it stays.
    private func stand(on id: String, in list: ScrollViewProxy) {
        standing?.cancel()
        standing = Task { @MainActor in
            var there = 0
            for _ in 0..<20 where there < 3 {
                list.scrollTo(id, anchor: .center)
                if row == id { there += 1 } else { there = 0; row = id }
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
            }
        }
    }
    private static func note(_ item: JSONValue, current: Bool) -> String? {
        if current { return "正在播放" }
        return TVMedia.watchState(item) == .unplayed ? nil : TVEpisodeCard.progress(item)
    }

    /// Outlives this panel: it closes when the episode before ends, and the
    /// neighbours of the new one are read after it has begun.
    private func play(_ item: JSONValue) {
        guard operation == nil, chosen == nil else { return }
        chosen = Task { @MainActor in
            await model.playEpisode(item)
            if !closed, model.currentEpisodeID == TVMedia.id(item), model.player.active { dismiss() }
            chosen = nil
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        guard operation == nil, chosen == nil else { return }
        operation = Task { @MainActor in
            await action()
            operation = nil
        }
    }
}
