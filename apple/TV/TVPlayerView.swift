import SwiftUI
import AppleCore

private struct TVVideoSurface: UIViewRepresentable {
    let player: TVPlaybackController
    func makeUIView(context: Context) -> MetalSurface { player.surface }
    func updateUIView(_ view: MetalSurface, context: Context) {}
}

/// Hears the remote's left and right go down and come up again; SwiftUI tells only of the move. It takes nothing away from
/// whoever has the focus.
private struct TVSeekKeys: UIViewRepresentable {
    let changed: (_ forward: Bool, _ down: Bool) -> Void
    func makeUIView(context: Context) -> Listener { let view = Listener(); view.isUserInteractionEnabled = false; view.keys.changed = changed; return view }
    func updateUIView(_ view: Listener, context: Context) { view.keys.changed = changed }
    static func dismantleUIView(_ view: Listener, coordinator: ()) { view.keys.view?.removeGestureRecognizer(view.keys) }

    final class Listener: UIView {
        let keys = Keys(target: nil, action: nil)
        /// On the window: a press goes to the view with the focus and to those around it.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            keys.view?.removeGestureRecognizer(keys)
            window?.addGestureRecognizer(keys)
        }
    }
    final class Keys: UIGestureRecognizer {
        var changed: (Bool, Bool) -> Void = { _, _ in }
        private var forward: Bool?
        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            allowedPressTypes = [NSNumber(value: UIPress.PressType.leftArrow.rawValue), NSNumber(value: UIPress.PressType.rightArrow.rawValue)]
            allowedTouchTypes = []; cancelsTouchesInView = false; delaysTouchesEnded = false
        }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            guard forward == nil, let press = presses.first else { return }
            forward = press.type == .rightArrow; changed(forward!, true)
        }
        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { up(); state = .failed }
        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { up(); state = .failed }
        override func reset() { up() }
        private func up() { if let forward { self.forward = nil; changed(forward, false) } }
    }
}

/// The line of the film: with the focus on it, left and right move through the film.
private struct TVTimelineStyle: ButtonStyle {
    let share: Double
    let colour: Color
    /// Shares of the line where a chapter, the opening or the ending begins.
    var marks: [Double] = []
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { room in
            let height: CGFloat = focused ? 14 : 8
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.24)).frame(height: height)
                Capsule().fill(colour).frame(width: max(height, room.size.width * share), height: height)
                ForEach(marks, id: \.self) { mark in
                    Rectangle().fill(.black.opacity(0.7)).frame(width: 4, height: height).offset(x: room.size.width * mark - 2)
                }
                if focused { Circle().fill(.white).frame(width: 30, height: 30).offset(x: min(room.size.width - 30, max(0, room.size.width * share - 15))) }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 30).contentShape(Rectangle())
    }
}

/// Something for the remote to stand on that draws nothing, not even its focus.
private struct TVUnseenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(0.001) }
}

/// Dark of its own on any picture; with the focus it has the theme colour around it.
private struct TVNextCardStyle: ButtonStyle {
    let colour: Color
    @Environment(\.isFocused) private var focused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(20)
            .background(Color(red: 0.05, green: 0.06, blue: 0.08).opacity(0.94), in: RoundedRectangle(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(focused ? colour : .white.opacity(0.14), lineWidth: focused ? 5 : 1) }
            .scaleEffect(focused ? 1.03 : 1).animation(.easeOut(duration: 0.16), value: focused)
    }
}

/// 下一集 near the end of an episode: one press plays it, Back sends it away.
private struct TVNextCard: View {
    let episode: JSONValue
    let artwork: URL?
    let seconds: Int?
    let play: () -> Void
    @Environment(\.tvAccent) private var accent
    var body: some View {
        Button(action: play) {
            HStack(spacing: 24) {
                TVArtwork(url: artwork, symbol: "play.tv").frame(width: 240, height: 135).clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 8) {
                    Text(seconds.map { "\($0) 秒后播放下一集" } ?? "下一集").font(.callout.bold()).foregroundStyle(accent.color).monospacedDigit()
                    Text([TVMedia.episodeLabel(episode), TVMedia.title(episode)].compactMap { $0 }.joined(separator: " · ")).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    Text("确定键播放，返回键关闭").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.frame(width: 680, alignment: .leading)
        }
        .buttonStyle(TVNextCardStyle(colour: accent.color)).focusEffectDisabled()
        .accessibilityLabel("播放下一集，" + TVMedia.title(episode)).accessibilityIdentifier("tv.player.offer")
    }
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
    @State private var showingMore = false
    /// 上报问题 was chosen in 更多, which closes first.
    @State private var reporting = false
    /// 弹幕样子 was chosen in 弹幕, which closes first; then it lies over the film.
    @State private var dressing = false
    @State private var showingLook = false
    @State private var panelDismissedAt = Date.distantPast
    @FocusState private var focused: Bool
    @FocusState private var optionsFocused: Bool
    @FocusState private var introFocused: Bool
    @FocusState private var offerFocused: Bool
    @FocusState private var startFocused: Bool
    @FocusState private var lineFocused: Bool
    /// The last press of left or right: the move SwiftUI makes of it is not a second one.
    @State private var pressedAt = Date.distantPast
    /// The controls come up for a jump: the line has the focus as soon as it is there. Asked for before that, the focus goes to the first button.
    @State private var toLine = false
    /// A key that began to seek, though the focus has moved since.
    @State private var seeking = false
    @Environment(\.accessibilityReduceMotion) private var still
    /// Nothing but the sign belongs on the black; the controls come after the first picture by themselves.
    private func reveal() { guard player.curtain.stage == .film else { return }; controlsVisible = true; interaction += 1 }
    private func closePanels() {
        showingOptions = false; showingMore = false; showingDanmaku = false; showingEpisodes = false; showingSubtitles = false; showingLook = false; dressing = false
    }
    private func leaveReport() { model.closeReport(); player.release() }
    private var panelVisible: Bool { showingSubtitles || showingDanmaku || showingEpisodes || showingOptions || showingMore || showingLook || dressing || reporting || model.report != nil }
    /// Left or right of the remote seeks unless the focus stands among the buttons.
    private func key(_ forward: Bool, _ down: Bool) {
        guard down else { if seeking { seeking = false; player.releaseSeek() }; return }
        guard !panelVisible, !player.advancing, !player.curtain.black, player.curtain.stage == .film, !controlsVisible || lineFocused else { return }
        pressedAt = Date(); seeking = true
        player.pressSeek(forward: forward)
        showLine()
    }
    private func showLine() {
        toLine = !controlsVisible
        reveal(); lineFocused = true
    }
    /// Controls that have just come up give the focus to their first button by themselves; the line is asked for until it has it.
    private func holdLine() {
        Task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(30))
                guard controlsVisible, !lineFocused else { return }
                lineFocused = true
            }
        }
    }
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
    private func nextCard(_ card: NextOffer.Card, _ episode: JSONValue) -> some View {
        TVNextCard(episode: episode, artwork: model.artworkURL(for: episode, purpose: .cover), seconds: card.seconds) { Task { await model.playNextEpisode() } }
            .disabled(model.busy).focused($offerFocused)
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
                Text(time(player.seekTarget ?? player.position) + " / " + time(player.duration)).monospacedDigit().foregroundStyle(player.seekTarget == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(accent.color))
                    .accessibilityIdentifier("tv.player.position")
            }
            playbackOptions
            if let error = model.episodeError { Text(error).font(.callout).foregroundStyle(.yellow) }
            // The theme colour, as on iPhone and iPad; the controls stay white.
            Button { if player.seekTarget != nil { player.finishSeek() } else { player.togglePause() }; reveal() } label: { Color.clear }
                .buttonStyle(TVTimelineStyle(share: min(1, max(0, (player.seekTarget ?? player.position) / max(player.duration, 1))), colour: accent.color, marks: player.marks.map { $0 / player.duration })).focusEffectDisabled()
                .focused($lineFocused).accessibilityLabel("播放进度，左右键快退快进").accessibilityIdentifier("tv.player.timeline")
            HStack(spacing: 24) {
                Button { player.stepSeek(forward: false); reveal() } label: { Label("后退 10 秒", systemImage: "gobackward.10") }.accessibilityIdentifier("tv.player.back")
                Button { player.togglePause(); reveal() } label: { Label(player.paused ? "播放" : "暂停", systemImage: player.paused ? "play.fill" : "pause.fill") }.focused($focused).accessibilityIdentifier("tv.player.pause")
                Button { player.stepSeek(forward: true); reveal() } label: { Label("前进 10 秒", systemImage: "goforward.10") }.accessibilityIdentifier("tv.player.forward")
                Spacer()
                Button("字幕") { showingSubtitles = true; reveal() }.accessibilityIdentifier("tv.player.subtitles")
                if player.danmaku != nil { Button("弹幕") { showingDanmaku = true; reveal() }.accessibilityIdentifier("tv.player.danmaku") }
                Button("更多") { showingMore = true; reveal() }.accessibilityIdentifier("tv.player.more")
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
            WaitingSign(words: player.waiting, black: player.waiting?.starts == true, still: still)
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
            } else if showingLook {
                HStack { Spacer(); TVDanmakuLook(player: player, settings: player.settings) }.padding(50)
            } else if controlsVisible {
                VStack(alignment: .trailing, spacing: 24) {
                    // Above the controls it waits to be gone to: nobody who seeks loses the focus to it.
                    if let card = player.offer, let next = model.nextEpisode { nextCard(card, next).padding(.trailing, 50).focusSection() }
                    controlBar.onAppear { if toLine { toLine = false; holdLine() } }
                }.transition(.opacity)
            } else if let card = player.offer, let next = model.nextEpisode {
                HStack {
                    Spacer()
                    nextCard(card, next).onAppear { offerFocused = true }
                }
                .padding(50)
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
            let sideways = direction == .left || direction == .right
            if sideways, !controlsVisible || lineFocused {
                // A swipe; a press has been heard already (`key`).
                if !seeking, Date().timeIntervalSince(pressedAt) > 0.4 { player.stepSeek(forward: direction == .right); pressedAt = .distantPast }
                showLine()
            } else if !controlsVisible { reveal(); focused = true } else { reveal() }
        }
        .onExitCommand {
            if showingLook { showingLook = false; panelDismissedAt = Date(); reveal(); focused = true; return }
            // A Menu event that dismissed a presented panel must not also
            // leave playback if SwiftUI forwards it during that transition.
            guard !panelVisible, Date().timeIntervalSince(panelDismissedAt) > 0.5 else { return }
            if player.advancing || player.curtain.black { player.leave(); return }
            // Back first takes a jump back that has not been made, then hides the controls; only a bare video leaves.
            if player.seekTarget != nil { seeking = false; player.cancelSeek(); return }
            if controlsVisible { controlsVisible = false; return }
            if player.offer != nil { player.declineOffer(); return }
            player.stop()
        }
        // Pausing (remote, route loss or a room) shows the controls; they stay
        // until Back hides them because the timer below skips paused playback.
        .onChange(of: player.paused) { _, paused in if paused { reveal() } }
        .onChange(of: player.advancing) { _, advancing in
            if advancing {
                closePanels()
            } else if player.active { reveal(); focused = true }
        }
        .onChange(of: player.curtain.stage) { _, stage in
            // A panel over the film before would stay over the black.
            if stage == .black {
                closePanels()
                controlsVisible = false; startFocused = true
            }
        }
        .onChange(of: player.buffering) { _, buffering in if !buffering && controlsVisible { reveal() } }
        .onChange(of: optionsFocused) { _, active in if active { reveal() } }
        .onChange(of: player.introOffered) { _, offered in
            if !offered && introFocused && controlsVisible && !panelVisible { focused = true }
        }
        .onChange(of: player.offer == nil) { _, gone in
            if gone && offerFocused && controlsVisible && !panelVisible { focused = true }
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
            guard !Task.isCancelled, !player.paused, !player.buffering, !model.busy, !panelVisible, player.seekTarget == nil else { return }
            controlsVisible = false
        }
        .background(TVSeekKeys(changed: key))
        // Hidden while a key was held: five seconds from the jump on.
        .onChange(of: player.seekTarget == nil) { _, done in if done, controlsVisible { reveal() } }
        .onAppear { startFocused = true }
        .overlay(alignment: .bottom) { TVNotice(text: model.notice).padding(.bottom, controlsVisible ? 330 : 0).allowsHitTesting(false) }
        .fullScreenCover(isPresented: $showingMore, onDismiss: {
            panelDismissedAt = Date()
            guard reporting, player.active else { reporting = false; reveal(); focused = true; return }
            player.hold(); model.openReport(player.subject); reporting = false
        }) { TVMorePanel(player: player) { reporting = true; showingMore = false } }
        // Over the film while that is there; when it ends meanwhile the page goes on outside (TVRootContainer).
        // Back pressed while the page changes over reaches nobody in it, and the system takes the page away by itself.
        .fullScreenCover(isPresented: Binding(get: { model.report != nil && player.curtain.stage == .film }, set: { if !$0, player.curtain.stage == .film { leaveReport() } }), onDismiss: {
            panelDismissedAt = Date(); reveal(); focused = true
        }) { if let report = model.report { TVReportView(flow: report) { leaveReport() } } }
        .fullScreenCover(isPresented: $showingDanmaku, onDismiss: {
            panelDismissedAt = Date()
            guard dressing, player.active, !player.curtain.black else { dressing = false; reveal(); focused = true; return }
            dressing = false; controlsVisible = false; showingLook = true
        }) {
            if let repository = player.danmaku { TVDanmakuControls(repository: repository) { dressing = true; showingDanmaku = false } }
        }
        .fullScreenCover(isPresented: $showingSubtitles, onDismiss: { panelDismissedAt = Date(); reveal(); focused = true }) {
            TVSubtitleControls(player: player, subtitles: player.subtitles, settings: player.settings)
        }
        .fullScreenCover(isPresented: $showingEpisodes, onDismiss: { panelDismissedAt = Date(); reveal(); focused = true }) {
            TVEpisodeControls(model: model)
        }
        .fullScreenCover(isPresented: $showingOptions, onDismiss: { panelDismissedAt = Date(); reveal(); optionsFocused = true }) {
            TVPlaybackPanel(player: player)
        }
    }
}
