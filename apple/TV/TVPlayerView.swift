import SwiftUI
import AppleCore

private struct TVVideoSurface: UIViewRepresentable {
    let player: TVPlaybackController
    func makeUIView(context: Context) -> MetalSurface { player.surface }
    func updateUIView(_ view: MetalSurface, context: Context) {}
}

/// Something for the remote to stand on that draws nothing, not even its focus.
private struct TVUnseenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(0.001) }
}

struct TVPlayerView: View {
    @ObservedObject var player: TVPlaybackController
    @ObservedObject var model: TVAppModel
    @Environment(\.tvAccent) private var accent
    @State private var controlsVisible = false
    @State private var interaction = 0
    @State private var showingDanmaku = false
    @State private var showingSubtitles = false
    @State private var showingEpisodes = false
    @State private var showingOptions = false
    @State private var panelDismissedAt = Date.distantPast
    @FocusState private var focused: Bool
    @FocusState private var optionsFocused: Bool
    @FocusState private var introFocused: Bool
    @FocusState private var startFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    private func reveal() { controlsVisible = true; interaction += 1 }
    private var panelVisible: Bool { showingSubtitles || showingDanmaku || showingEpisodes || showingOptions }
    private var skipButton: some View {
        Button {
            player.skipIntro()
            if controlsVisible { reveal(); focused = true }
        } label: {
            Label("跳过片头", systemImage: "forward.end.fill")
        }
        .accessibilityIdentifier("tv.player.skipIntro")
        .focused($introFocused)
    }
    private func time(_ value: Double) -> String {
        let s = value.isFinite ? Int(min(1_000_000_000, max(0, value))) : 0; return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    private var playbackOptions: some View {
        HStack(spacing: 24) {
            if model.currentEpisodeID != nil {
                Button("上一集") { Task { await model.playPreviousEpisode(); reveal() } }
                    .disabled(!model.canPlayPreviousEpisode || model.busy || model.episodeLoading)
                    .accessibilityIdentifier("tv.player.previous")
                Button("选集") { showingEpisodes = true; reveal() }.accessibilityIdentifier("tv.player.episodes")
                Button("下一集") { Task { await model.playNextEpisode(); reveal() } }
                    .disabled(!model.canPlayNextEpisode || model.busy || model.episodeLoading)
                    .accessibilityIdentifier("tv.player.next")
                if model.busy || model.episodeLoading { ProgressView("正在准备剧集…") }
            }
            Spacer()
            if player.introOffered { skipButton }
            Button {
                showingOptions = true; reveal()
            } label: {
                Label("音轨与倍速 · \(player.rate, specifier: "%.3g")×", systemImage: "slider.horizontal.3")
            }
            .focused($optionsFocused)
            .accessibilityIdentifier("tv.player.options")
        }
        .focusSection()
    }

    private var controlBar: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 30) {
                Text(player.title).font(.title2).lineLimit(2).accessibilityIdentifier("tv.player.title")
                Spacer()
                Text(time(player.position) + " / " + time(player.duration)).monospacedDigit().accessibilityIdentifier("tv.player.position")
            }
            playbackOptions
            if let error = model.episodeError { Text(error).font(.callout).foregroundStyle(.yellow) }
            // The theme colour, as on iPhone and iPad; the controls stay white.
            ProgressView(value: min(player.position, max(player.duration, 1)), total: max(player.duration, 1)).tint(accent.color)
            HStack(spacing: 24) {
                Button { player.seek(by: -10); reveal() } label: { Label("后退 10 秒", systemImage: "gobackward.10") }.accessibilityIdentifier("tv.player.back")
                Button { player.togglePause(); reveal() } label: { Label(player.paused ? "播放" : "暂停", systemImage: player.paused ? "play.fill" : "pause.fill") }.focused($focused).accessibilityIdentifier("tv.player.pause")
                Button { player.seek(by: 10); reveal() } label: { Label("前进 10 秒", systemImage: "goforward.10") }.accessibilityIdentifier("tv.player.forward")
                Spacer()
                Button("字幕") { showingSubtitles = true; reveal() }.accessibilityIdentifier("tv.player.subtitles")
                if player.danmaku != nil { Button("弹幕") { showingDanmaku = true; reveal() }.accessibilityIdentifier("tv.player.danmaku") }
                Button("退出播放") { player.stop() }.accessibilityIdentifier("tv.player.close")
            }
            if let error = player.error { Text(error).font(.callout).foregroundStyle(.yellow) }
            if let notice = player.notice { Text(notice).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("tv.player.notice") }
        }
        .padding(50).background(.black.opacity(0.78))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Until the first picture the page lies under the black, or the film before.
            Color.black.ignoresSafeArea().opacity(player.curtain.film ? 1 : 0)
            TVVideoSurface(player: player).ignoresSafeArea().opacity(player.curtain.film ? 1 : 0)
            if let repository = player.danmaku, !player.curtain.black, player.curtain.film {
                DanmakuOverlay(repository: repository, player: player).ignoresSafeArea().allowsHitTesting(false)
            }
            StartCurtainView(move: player.curtain.move, still: still).ignoresSafeArea().allowsHitTesting(false)
            WaitingSign(words: player.waiting, black: player.curtain.black, still: still)
                .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
            if let message = player.message, !player.curtain.black {
                Text(message).font(.callout).multilineTextAlignment(.center).lineLimit(3)
                    .padding(.horizontal, 34).padding(.vertical, 18).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
                    .frame(maxWidth: 1100).frame(maxHeight: .infinity, alignment: .top).padding(.top, 60)
                    .allowsHitTesting(false).accessibilityIdentifier("tv.player.message")
            }
            if player.advancing {
                Button("结束连播") { player.stop() }.padding(50).accessibilityIdentifier("tv.player.cancelAutoNext")
            } else if player.curtain.stage != .film {
                // Nothing but the sign on the black. The remote still needs something to stand on, for its Back.
                Button("正在打开视频") {}.buttonStyle(TVUnseenStyle()).focused($startFocused).accessibilityHidden(true)
            } else if controlsVisible {
                controlBar.transition(.opacity)
            } else if player.introOffered {
                HStack {
                    Spacer()
                    skipButton.onAppear { introFocused = true }
                }
                .padding(50)
            } else {
                Button("显示播放控制") { reveal(); focused = true }
                    .opacity(0.015).accessibilityLabel("显示播放控制").accessibilityIdentifier("tv.player.reveal")
            }
        }
        .onPlayPauseCommand { guard !panelVisible, !player.advancing, !player.curtain.black else { return }; player.togglePause(); reveal() }
        .onMoveCommand { direction in
            guard !panelVisible, !player.advancing, !player.curtain.black else { return }
            if !controlsVisible {
                if direction == .left { player.seek(by: -10) }
                if direction == .right { player.seek(by: 10) }
                reveal(); focused = true
            } else { reveal() }
        }
        .onExitCommand {
            // A Menu event that dismissed a presented panel must not also
            // leave playback if SwiftUI forwards it during that transition.
            guard !panelVisible, Date().timeIntervalSince(panelDismissedAt) > 0.5 else { return }
            if player.advancing || player.curtain.black { player.leave(); return }
            // Back first hides the playback controls; only a bare video leaves.
            if controlsVisible { controlsVisible = false; return }
            player.stop()
        }
        // Pausing (remote, route loss or a room) shows the controls; they stay
        // until Back hides them because the timer below skips paused playback.
        .onChange(of: player.paused) { _, paused in if paused { reveal() } }
        .onChange(of: player.advancing) { _, advancing in
            if advancing {
                showingOptions = false; showingDanmaku = false; showingEpisodes = false; showingSubtitles = false
            } else if player.active { reveal(); focused = true }
        }
        .onChange(of: player.curtain.stage) { _, stage in
            // A panel over the film before would stay over the black.
            if stage == .black {
                showingOptions = false; showingDanmaku = false; showingEpisodes = false; showingSubtitles = false
                controlsVisible = false; startFocused = true
            }
        }
        .onChange(of: player.buffering) { _, buffering in if !buffering && controlsVisible { reveal() } }
        .onChange(of: optionsFocused) { _, active in if active { reveal() } }
        .onChange(of: player.introOffered) { _, offered in
            if !offered && introFocused && controlsVisible && !panelVisible { focused = true }
        }
        // A new playback notice (settings, interpolation) shows with the controls.
        .onChange(of: player.notice) { _, notice in if notice != nil { reveal() } }
        // The controls come once the picture is out of the black.
        .task(id: player.curtain.stage) {
            guard player.curtain.stage == .film else { return }
            if !still { try? await Task.sleep(for: .seconds(StartCurtain.opening)) }
            guard !Task.isCancelled, !panelVisible, player.active else { return }
            withAnimation(still ? nil : .easeOut(duration: 0.2)) { reveal() }
            await Task.yield()
            focused = true
        }
        .task(id: interaction) {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, !player.paused, !player.buffering, !model.busy, !panelVisible else { return }
            controlsVisible = false
        }
        .onAppear { startFocused = true }
        .fullScreenCover(isPresented: $showingDanmaku, onDismiss: { panelDismissedAt = Date(); reveal(); focused = true }) {
            if let repository = player.danmaku { TVDanmakuControls(repository: repository) }
        }
        .fullScreenCover(isPresented: $showingSubtitles, onDismiss: { panelDismissedAt = Date(); reveal(); focused = true }) {
            TVSubtitleControls(subtitles: player.subtitles)
        }
        .fullScreenCover(isPresented: $showingEpisodes, onDismiss: { panelDismissedAt = Date(); reveal(); focused = true }) {
            TVEpisodeControls(model: model)
        }
        .fullScreenCover(isPresented: $showingOptions, onDismiss: { panelDismissedAt = Date(); reveal(); optionsFocused = true }) {
            TVPlaybackPanel(player: player)
        }
    }
}
