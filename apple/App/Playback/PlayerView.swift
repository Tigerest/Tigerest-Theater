import SwiftUI
import AppleCore
struct PlayerSurface: UIViewRepresentable {
    let player: PlaybackController
    func makeUIView(context: Context) -> MetalSurface {
        player.surface.addSubview(player.systemVolume.view)
        return player.surface
    }
    func updateUIView(_ view: MetalSurface, context: Context) { view.setNeedsLayout() }
}
struct GestureVideoView: View {
    @StateObject private var gestures: PlayerGestureCoordinator
    let tapped: () -> Void
    let feedback: (String, Bool) -> Void
    init(player: PlaybackController, tapped: @escaping () -> Void, feedback: @escaping (String, Bool) -> Void) {
        _gestures = StateObject(wrappedValue: PlayerGestureCoordinator(player: player, tapped: tapped, feedback: feedback))
        self.tapped = tapped; self.feedback = feedback
    }
    var body: some View {
        ZStack {
            PlayerSurface(player: gestures.player).allowsHitTesting(false)
            Color.clear.contentShape(Rectangle())
            .gesture(VideoGesture(kind: .tap, handler: gestures, tapped: tapped, feedback: feedback))
            .gesture(VideoGesture(kind: .doubleTap, handler: gestures, tapped: tapped, feedback: feedback))
            .gesture(VideoGesture(kind: .pan, handler: gestures, tapped: tapped, feedback: feedback))
            .gesture(VideoGesture(kind: .hold, handler: gestures, tapped: tapped, feedback: feedback))
        }.onDisappear { gestures.detach() }
    }
}
struct PlayerRotateButton: View {
    @ObservedObject var orientation: PlayerOrientation
    var body: some View {
        Button { orientation.toggle() } label: { Image(systemName: orientation.landscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate") }
            .accessibilityLabel(orientation.landscape ? "切换到竖屏" : "切换到横屏").accessibilityIdentifier("player.rotate")
    }
}
struct PlayerView: View {
    @ObservedObject var player: PlaybackController
    @State private var controls = true
    @State private var scrub = 0.0
    @State private var seeking = false
    @State private var importSubtitle = false
    @State private var dynamicRangeNotice = ""
    @State private var dynamicRangeTask: Task<Void, Never>?
    @State private var showDanmaku = false
    @State private var panel: PlayerPanel?
    @State private var unlockVisible = false
    @State private var unlockTask: Task<Void, Never>?
    @State private var gestureMessage = ""
    @State private var interacting = false
    @State private var hideTask: Task<Void, Never>?
    @State private var feedbackTask: Task<Void, Never>?
    @State private var showTutorial = false
    @AppStorage("TigerestPlaybackGesturesSeen") private var tutorialSeen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    /// A portrait phone: rows that fit a landscape screen have to be split or tightened.
    private var narrow: Bool { widthClass == .compact && heightClass == .regular }
    /// A landscape phone has its camera in the middle of one side.
    private var low: Bool { heightClass == .compact }
    private var sideMargin: CGFloat { narrow ? 16 : heightClass == .compact ? 62 : 28 }
    private func act(_ method: String, _ args: [JSONValue] = []) { do { try player.dispatch(method, args) } catch { player.say("播放操作未完成") } }
    private var playbackTime: some View {
        // While the knob is held, the time is the one it would jump to.
        Text("\(time(seeking ? scrub : player.position)) / \(time(player.duration))").monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).accessibilityIdentifier("playbackTime")
    }
    private static let speeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4]
    /// The choices of the Android player; 0 lets the server send the file as it is.
    private static let bitrates = [0, 40_000_000, 25_000_000, 15_000_000, 8_000_000, 4_000_000]
    private var speedText: String { String(format: "%.3g×", player.rate) }
    /// One button of the bar and what it opens.
    private func panelButton<Content: View>(_ id: PlayerPanel, _ title: String, _ symbol: String, _ size: PlayerActionLabel.Size, disabled: Bool = false, height: CGFloat = 440,
                                            @ViewBuilder content: @escaping () -> Content) -> some View {
        Button { panel = id } label: { PlayerActionLabel(title: title, symbol: symbol, size: size) }
            .disabled(disabled).opacity(disabled ? 0.35 : 1)
            .popover(isPresented: Binding(get: { panel == id }, set: { if !$0, panel == id { panel = nil } })) {
                NavigationStack { content() }
                    .buttonStyle(.plain)
                    .frame(minWidth: 280, idealWidth: 360, maxWidth: 420, minHeight: 200, idealHeight: height, maxHeight: 560)
                    .presentationCompactAdaptation(.popover)
                    // Glass over a bright picture leaves the words unreadable.
                    .presentationBackground(Color(red: 0.09, green: 0.1, blue: 0.125).opacity(0.97)).preferredColorScheme(.dark)
            }
    }
    private func close() { panel = nil }
    private var skipOffered: Bool { player.showSkipIntro && !player.locked && !seeking && !showTutorial && !player.settingsShown }
    private var skipButton: some View {
        Button(action: player.skipIntro) {
            Label("跳过片头", systemImage: "forward.end.fill")
                .font(.callout.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
                .background(.black.opacity(0.76), in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("player.skipIntro")
    }
    @Environment(\.accessibilityReduceMotion) private var still
    /// What is waited for in the middle of a film; the black of a start says it itself.
    private var waiting: PlaybackWait.Words? { player.curtain.black ? nil : player.waiting }
    private var clock: some View {
        HStack(spacing: 10) {
            playbackTime
            if abs(player.rate - 1) > 0.001 { Text(speedText).monospacedDigit().lineLimit(1).accessibilityLabel("播放速度 \(speedText)") }
        }
    }
    /// The widest form the window has room for. The time is never cut: it says how long the video is.
    @ViewBuilder private var bar: some View {
        let grid = VStack(alignment: .leading, spacing: 10) {
            clock
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) { playbackActions(.fills) }
        }
        if narrow { grid } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { clock.fixedSize(); Spacer(minLength: 8); playbackActions(.full) }
                HStack(spacing: 8) { clock.fixedSize(); Spacer(minLength: 8); playbackActions(.words) }
                HStack(spacing: 4) { clock.fixedSize(); Spacer(minLength: 4); playbackActions(.small) }
                if low { ScrollView(.horizontal) { HStack(spacing: 4) { clock.fixedSize(); playbackActions(.small) } }.scrollIndicators(.hidden) } else { grid }
            }
        }
    }
    @ViewBuilder private func playbackActions(_ size: PlayerActionLabel.Size) -> some View {
        panelButton(.queue, "选集", "list.bullet", size, disabled: player.queue.isEmpty) {
            PlayerChoiceList(title: "选集", choices: player.queue.compactMap { item in
                item["PlaylistItemId"].string.map { id in PlayerChoice(id: id, title: queueLabel(item), chosen: id == player.currentID) { if id != player.currentID { player.selectQueueItem(id) } } }
            }, done: close)
        }
        Button { showDanmaku = true } label: { PlayerActionLabel(title: "弹幕", symbol: "text.bubble", size: size) }
        panelButton(.speed, "倍速", "speedometer", size) {
            PlayerChoiceList(title: "播放速度", choices: Self.speeds.map { rate in
                PlayerChoice(id: String(rate), title: String(format: "%g×", rate), chosen: abs(rate - player.rate) < 0.01) { act("setPlaybackRate", [.number(rate * 1000)]) }
            }, done: close)
        }
        panelButton(.subtitles, "字幕", "captions.bubble", size) {
            PlayerChoiceList(title: "字幕", choices: subtitleChoices, done: close)
        }
        panelButton(.audio, "音轨", "waveform", size, height: 300) {
            PlayerChoiceList(title: "音轨", empty: "没有可以选择的音轨", choices: audioChoices, done: close)
        }
        panelButton(.more, "更多", "ellipsis", size, height: 380) { more }
    }
    private var more: some View {
        List {
            if player.model.offlinePlayback == nil {
                NavigationLink("画质") {
                    PlayerChoiceList(title: "播放画质", choices: Self.bitrates.map { bitrate in
                        PlayerChoice(id: String(bitrate), title: bitrate == 0 ? "自动" : "\(bitrate / 1_000_000) Mbps", chosen: bitrate == player.askedBitrate) { player.selectBitrate(bitrate) }
                    }, done: close)
                }
            }
            NavigationLink("字幕偏移") {
                SubtitleOffsetForm(current: { player.engine?.number("sub-delay") ?? 0 }, set: { act("setSubtitleDelay", [.number($0 * 1000)]) }, done: close)
            }
            Button { close(); importSubtitle = true } label: { row("导入字幕") }
            if player.model.offlinePlayback == nil { Button { close(); player.openSettings() } label: { row("播放器设置") } }
            NavigationLink("播放诊断") { List { PlaybackDiagnostics(player: player) }.playerPanel("播放诊断", done: close) }
            Button { close(); presentTutorial() } label: { row("手势教程") }
        }.playerPanel("播放选项", done: close)
    }
    private func row(_ title: String) -> some View { Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
    /// The server's list where the page gave one: it has the files beside the video, too, which mpv
    /// knows only once they are loaded. Else, or once the page is gone, what mpv found in the file.
    private var subtitleChoices: [PlayerChoice] {
        let served = player.pageLost ? [] : ServerTrack.subtitles(player.metadata["media"])
        let selected = player.tracks.first { $0["type"].string == "sub" && $0["selected"].bool == true }
        // Files the viewer brought are mpv's alone.
        func brought(_ track: JSONValue) -> Bool { track["type"].string == "sub" && track["external-filename"].string?.hasPrefix("file:") == true }
        let current = selected.map(brought) == true ? nil
            : ServerTrack.begun(player.metadata["media"], audio: false) ?? ServerTrack.current(served, type: "sub", tracks: player.tracks)
        let off = PlayerChoice(id: "off", title: "关闭字幕", chosen: served.isEmpty ? selected == nil : current == -1 || current == nil && selected == nil) {
            if served.isEmpty { act("setSubtitleStream", [.number(-1)]) } else { player.selectServerSubtitle(-1) }
        }
        if served.isEmpty { return [off] + trackChoices("sub", method: "setSubtitleStream") }
        return [off] + served.map { stream in PlayerChoice(id: "server-\(stream.id)", title: stream.title, chosen: stream.id == current) { player.selectServerSubtitle(stream.id) } }
            + player.tracks.filter(brought).enumerated().map { trackChoice($1, $0, "setSubtitleStream", name: "导入的字幕") }
    }
    private var audioChoices: [PlayerChoice] {
        let served = player.pageLost ? [] : ServerTrack.audio(player.metadata["media"])
        let current = ServerTrack.begun(player.metadata["media"], audio: true) ?? ServerTrack.current(served, type: "audio", tracks: player.tracks)
        return served.isEmpty ? trackChoices("audio", method: "setAudioStream")
            : served.map { stream in PlayerChoice(id: "server-\(stream.id)", title: stream.title, chosen: stream.id == current) { player.selectServerAudio(stream.id) } }
    }
    private func trackChoices(_ type: String, method: String) -> [PlayerChoice] {
        player.tracks.filter { $0["type"].string == type }.enumerated().map { trackChoice($1, $0, method, name: type == "audio" ? "音轨" : "字幕") }
    }
    private func trackChoice(_ track: JSONValue, _ index: Int, _ method: String, name: String) -> PlayerChoice {
        let id = Int(track["id"].number ?? -1), language = track["lang"].string ?? ""
        let title = track["title"].string ?? ""
        let text = [title.isEmpty ? (language.isEmpty ? "\(name) \(index + 1)" : language) : title, title.isEmpty ? "" : language].filter { !$0.isEmpty }.joined(separator: " · ")
        return PlayerChoice(id: "track-\(id)", title: text, chosen: track["selected"].bool == true) { act(method, [.number(Double(id))]) }
    }
    var body: some View {
        ZStack {
            Color.black
            PlayerKeyboardInput(enabled:!showTutorial && !showDanmaku && panel == nil && !importSubtitle && !player.settingsShown) { key in
                player.viewerInput()
                // A temporary speed always ends, even if the player was locked meanwhile.
                if case .holdEnded = key { if player.endTemporarySpeedIfActive() { gestureFeedback("", false) }; return }
                guard !player.locked else { revealUnlock(); return }
                keyboard(key)
            }.frame(width:0,height:0).allowsHitTesting(false)
            GestureVideoView(player: player, tapped: { if player.locked { revealUnlock() } else { controls.toggle(); scheduleHide() } }, feedback: gestureFeedback)
                .accessibilityIdentifier("playerVideo").accessibilityLabel("视频画面")
            DanmakuOverlay(repository:player.model.danmaku,player:player).allowsHitTesting(false)
            #if NATIVE_PIP
            PictureInPictureNotice(pictureInPicture: player.pictureInPicture)
            #endif
            WaitingSign(words: !player.settingsShown && (!controls || player.locked) ? waiting : nil, black: false, still: still).allowsHitTesting(false)
            if !gestureMessage.isEmpty {
                Text(gestureMessage).font(.title3.monospacedDigit()).multilineTextAlignment(.center)
                    .padding(20).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
                    .allowsHitTesting(false).accessibilityIdentifier("playerGestureFeedback")
                    // Held for as long as the finger stays down: out of the middle of the picture.
                    .frame(maxHeight: .infinity, alignment: gestureMessage.hasPrefix("临时") ? .top : .center).padding(.top, gestureMessage.hasPrefix("临时") ? 24 : 0)
            }
            // Also out of reach of VoiceOver while the settings cover the player.
            if controls && !player.locked && !player.settingsShown {
                LinearGradient(colors: [.black.opacity(0.6), .clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
                // Laid over the picture, never beside it: controls taller than the screen would make the picture grow with them.
                Color.clear.overlay { VStack(spacing: low ? 12 : 20) {
                    HStack {
                        if !player.locked { Button { player.leaveFilm(); player.orientation.end(now: true) } label: { Image(systemName: "chevron.down").font(.title2) }.accessibilityLabel("退出播放"); Text(player.title).font(.headline).lineLimit(1) }
                        Spacer()
                        #if NATIVE_PIP
                        if !player.locked { PictureInPictureButton(pictureInPicture: player.pictureInPicture) }
                        #endif
                        if PlayerOrientation.offered, !player.locked { PlayerRotateButton(orientation: player.orientation) }
                        Button { player.setTouchLocked(true); controls = false } label: { Image(systemName: "lock.open") }.accessibilityLabel("锁定")
                    }
                    Spacer()
                    if !player.locked {
                        // What is waited for is said under the buttons: a viewer may pause a server that takes long.
                        HStack(spacing: narrow ? 24 : 40) {
                            Button { player.adjacent(-1) } label: { Image(systemName: "backward.end.fill") }.accessibilityLabel("上一集")
                                .disabled(player.adjacentID(-1) == nil)
                            Button { act("seekTo", [.number(max(0, player.position - 10) * 1000)]) } label: { Image(systemName: "gobackward.10") }
                            Button { act(player.paused ? "play" : "pause") } label: { Image(systemName: player.paused ? "play.fill" : "pause.fill").font(.largeTitle) }.accessibilityLabel(player.paused ? "播放" : "暂停")
                            Button { act("seekTo", [.number((player.position + 10) * 1000)]) } label: { Image(systemName: "goforward.10") }
                            Button { player.adjacent(1) } label: { Image(systemName: "forward.end.fill") }.accessibilityLabel("下一集")
                                .disabled(player.adjacentID(1) == nil)
                        }.font(.title2)
                            .overlay(alignment: .bottom) {
                                if let waiting { PlayerLoadingLine(words: waiting, tint: Color(accentHex: player.accent.accent)).offset(y: 40) }
                            }
                        Spacer()
                        Slider(value: Binding(get: { seeking ? scrub : player.duration > 0 ? player.position : 0 }, set: { scrub = $0 }), in: 0...max(1, player.duration), onEditingChanged: { editing in seeking = editing; if !editing { act("seekTo", [.number(scrub * 1000)]) } })
                            .tint(Color(accentHex: player.accent.accent))
                            // Above its right end and outside the column's height, which a phone lying down has none to spare of.
                            .overlay(alignment: .topTrailing) { if skipOffered { skipButton.offset(y: -48) } }
                        bar.font(.callout)
                        DanmakuPlaybackStatus(repository: player.model.danmaku)
                    }
                }.buttonStyle(PlayerTouchButtonStyle()).padding(.vertical, narrow || low ? 16 : 28).padding(.horizontal, sideMargin) }
            }
            PlayerMessages(player: player, danmaku: player.model.danmaku, corner: dynamicRangeNotice, danmakuShownInBar: controls && !player.locked)
            // With the controls it stands among them, above the progress bar it would otherwise lie on.
            if skipOffered && !controls {
                skipButton.padding(.trailing, sideMargin).padding(.bottom, 48)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            if player.locked && unlockVisible {
                HStack {
                    Button { revealUnlock() } label: { Label("长按解锁", systemImage: "lock.fill").padding(14).background(.black.opacity(0.75), in: Capsule()) }
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in unlock() })
                        .simultaneousGesture(DragGesture(minimumDistance: 0)
                            .onChanged { _ in unlockTask?.cancel() }
                            .onEnded { _ in if player.locked { revealUnlock() } })
                        .accessibilityLabel("长按解除防误触锁")
                        .accessibilityAction(named: Text("解除防误触锁")) { unlock() }
                    Spacer()
                }.padding(.vertical, 28).padding(.horizontal, max(28, sideMargin))
            }
        }.ignoresSafeArea().foregroundStyle(.white)
            // Observe taps on buttons, scrubs and video gestures without
            // competing with the player's recognizers or changing playback.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in player.viewerInput() })
            // Neither the lesson nor the controls' few seconds begin on the black.
            .onChange(of: player.curtain.black, initial: true) { _, black in
                guard !black else { return }
                if !tutorialSeen { presentTutorial() }
                scheduleHide()
            }
            .onChange(of: player.dynamicRangeNotice) { _, text in showCornerNotice(text, seconds: 4) }
            .onChange(of: player.performanceNotice) { _, text in showCornerNotice(text, seconds: 7) }
            .onDisappear { unlockTask?.cancel(); hideTask?.cancel(); feedbackTask?.cancel(); dynamicRangeTask?.cancel(); player.endTemporarySpeed() }
            .onChange(of: [seeking, showTutorial, showDanmaku, panel != nil, importSubtitle, player.settingsShown]) { _, _ in scheduleHide() }
            // The bar takes another form: a list that hangs on one of its buttons goes with it.
            .onChange(of: [narrow, low]) { _, _ in panel = nil }
            .onChange(of: player.locked) { _, locked in
                feedbackTask?.cancel(); gestureMessage = ""
                if locked { revealUnlock() } else { unlockTask?.cancel(); unlockVisible = false }
            }
            .onChange(of: player.paused) { _, paused in if paused && !player.locked { controls = true }; scheduleHide() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { hideTask?.cancel(); gestureMessage = ""; interacting = false } }
            .sheet(isPresented: $showTutorial, onDismiss: finishTutorial) {
                NavigationStack {
                    ScrollView {
                        Text("轻点画面：显示或隐藏控制栏\n\n双击画面：播放或暂停\n\n左右滑动：预览快进或快退，松手跳转\n\n左侧上下滑动：调整本次播放的亮度，退出后恢复\n\n右侧上下滑动：调整系统媒体音量\n\n长按空白画面：临时 2× 播放，松手恢复原速度；原速度超过 2× 时保持原速度\n\n锁定后提示会自动隐藏；轻点画面唤回按钮，长按解锁恢复操作\n\n请从画面内部开始滑动，屏幕边缘留给系统手势。")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(24)
                    }.navigationTitle("播放手势").toolbar { Button("知道了") { showTutorial = false } }
                }.presentationDetents([.large])
            }
            .sheet(isPresented:$showDanmaku) {
                DanmakuControls(repository:player.model.danmaku,openStyle:player.model.offlinePlayback == nil ? { showDanmaku=false; player.openSettings("danmaku") } : nil)
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .tigerestTourPlayer)) { note in
                switch note.object as? String {
                case "controls": controls = true; hideTask?.cancel()
                case "danmaku": showDanmaku = true
                case "queue": controls = true; hideTask?.cancel(); panel = .queue
                case "tutorial": showTutorial = true
                case "none": showDanmaku = false; panel = nil; showTutorial = false
                default: break
                }
            }
            #endif
            .fileImporter(isPresented: $importSubtitle, allowedContentTypes: [.data]) { result in
                do {
                    let source = try result.get(), granted = source.startAccessingSecurityScopedResource(); defer { if granted { source.stopAccessingSecurityScopedResource() } }
                    guard ["srt", "ass", "ssa", "vtt", "sup", "sub"].contains(source.pathExtension.lowercased()) else { throw CoreError.invalidRequest }
                    let directory = player.model.profiles.directory.appending(path: "Imported"); try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let target = directory.appending(path: UUID().uuidString + "." + source.pathExtension)
                    try FileManager.default.copyItem(at: source, to: target)
                    try player.addSubtitle(target, name: source.lastPathComponent)
                } catch { player.say("字幕导入失败，请检查文件格式") }
            }
    }
    private func revealUnlock() {
        unlockTask?.cancel(); unlockVisible = true
        unlockTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            unlockVisible = false
        }
    }
    private func unlock() { player.setTouchLocked(false); controls = true; scheduleHide() }
    /// Hardware keyboard: the same feedback and limits as the matching gestures.
    private func keyboard(_ key: PlayerKeyAction) {
        func flash(_ text: String) { gestureFeedback(text, true); gestureFeedback("", false) }
        switch key {
        case .togglePlayback:
            act((player.engine?.flag("pause") ?? player.paused) ? "play" : "pause")
        case .volume(let step):
            // One step matches an iPad volume button press (1/16).
            let next = min(1, max(0, player.systemVolume.value + Double(step) / 16))
            flash(player.systemVolume.set(next) ? "音量 \(Int((next * 100).rounded()))%" : "请使用音量键调整当前输出")
        case .seek(let seconds):
            guard player.duration > 0 else { flash("此视频暂不支持跳转"); return }
            let target = min(player.duration, max(0, player.position + Double(seconds)))
            act("seekTo", [.number(target * 1000)])
            flash("\(seconds >= 0 ? "快进" : "快退") \(abs(seconds)) 秒\n\(time(target)) / \(time(player.duration))")
        case .holdBegan:
            if player.beginTemporarySpeed() { gestureFeedback(String(format: "临时 %.2g×", max(2, player.rate)), true) }
        case .holdEnded: break
        }
    }
    /// The top-left notice: the output format at start, or a RIFE performance hint.
    private func showCornerNotice(_ text: String, seconds: Double) {
        dynamicRangeTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { dynamicRangeNotice = text }
        guard !text.isEmpty else { return }
        dynamicRangeTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            withAnimation(.easeOut(duration: 0.4)) { dynamicRangeNotice = "" }
        }
    }
    private func gestureFeedback(_ text: String, _ touching: Bool) {
        feedbackTask?.cancel(); interacting = touching
        if !text.isEmpty { gestureMessage = text }
        // A finished action (a double tap's 播放／暂停) leaves by itself like the
        // end of a drag; only a message while a finger is down stays.
        if text.isEmpty || !touching {
            feedbackTask = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(text.isEmpty ? 800 : 1000)) } catch { return }
                gestureMessage = ""
            }
        }
        if touching { hideTask?.cancel() } else { scheduleHide() }
    }
    private func scheduleHide() {
        hideTask?.cancel()
        guard controls, !player.paused, !player.locked, !interacting, !seeking,
              !showTutorial, !showDanmaku, panel == nil, !importSubtitle, !player.settingsShown else { return }
        hideTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(3500)) } catch { return }
            guard !player.paused, !player.locked, !interacting, !seeking,
                  !showTutorial, !showDanmaku, panel == nil, !importSubtitle, !player.settingsShown else { return }
            controls = false
        }
    }
    private func presentTutorial() {
        guard !player.locked else { return }
        player.endTemporarySpeed(); hideTask?.cancel()
        player.turnAway(); showTutorial = true
    }
    private func finishTutorial() {
        tutorialSeen = true; player.turnBack(); scheduleHide()
    }
    private func queueLabel(_ item: JSONValue) -> String {
        let code = [("S", "ParentIndexNumber"), ("E", "IndexNumber")].compactMap { prefix, key -> String? in
            guard let raw = item[key].number ?? item[key].string.flatMap(Double.init),
                  let number = Int(exactly: raw), number >= 0 else { return nil }
            return prefix + (number < 10 ? "0" : "") + String(number)
        }.joined()
        let name = item["Name"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = name.isEmpty ? "媒体" : name
        return code.isEmpty ? title : "\(code) · \(title)"
    }
    /// H:MM:SS only when the media reaches an hour; shorter media show M:SS.
    private func time(_ value: Double) -> String {
        let v = Int(max(0, value))
        return max(value, player.duration) >= 3600 ? String(format: "%d:%02d:%02d", v / 3600, v / 60 % 60, v % 60) : String(format: "%d:%02d", v / 60, v % 60)
    }
}

private struct PlayerTouchButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct DanmakuPlaybackStatus: View {
    @ObservedObject var repository: DanmakuRepository
    var body: some View {
        if !repository.status.isEmpty {
            Text(repository.status).font(.caption).foregroundStyle(.secondary).lineLimit(2).accessibilityIdentifier("danmakuStatus")
        }
    }
}

enum PlayerKeyAction { case togglePlayback, volume(Int), seek(Int), holdBegan, holdEnded }

/// Keep the player in the responder chain when its visible OSD is removed.
/// Suspend during sheets so spaces in search fields remain ordinary text input.
private struct PlayerKeyboardInput: UIViewRepresentable {
    let enabled:Bool
    let action:(PlayerKeyAction)->Void
    func makeUIView(context:Context) -> PlayerKeyboardResponder { PlayerKeyboardResponder() }
    func updateUIView(_ view:PlayerKeyboardResponder,context:Context) {
        view.action=action;view.acceptsKeyboard=enabled
    }
    static func dismantleUIView(_ view:PlayerKeyboardResponder,coordinator:()) {view.acceptsKeyboard=false;view.action=nil}
}
/// Space toggles playback. Up/Down change the volume (repeating while held).
/// Left/Right seek 15 s; holding Right plays at the temporary long-press speed
/// until released, holding Left keeps stepping back.
final class PlayerKeyboardResponder: UIView {
    static let seekSeconds = 15, holdDelay = 0.35, repeatInterval = 0.4, volumeRepeatInterval = 0.12
    var action:((PlayerKeyAction)->Void)?
    var acceptsKeyboard=false {
        didSet {
            guard acceptsKeyboard != oldValue else {return}
            if acceptsKeyboard {becomeFirstResponder()} else {endHeldKey(seek:false);resignFirstResponder()}
        }
    }
    private var held:UIKeyboardHIDUsage?, holding=false, timer:Timer?
    override var canBecomeFirstResponder:Bool {acceptsKeyboard}
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && acceptsKeyboard {becomeFirstResponder()} else if window == nil {endHeldKey(seek:false)}
    }
    override var keyCommands:[UIKeyCommand]? {
        guard acceptsKeyboard else {return nil}
        let command=UIKeyCommand(input:" ",modifierFlags:[],action:#selector(togglePlayback))
        command.wantsPriorityOverSystemBehavior=true
        command.discoverabilityTitle="播放 / 暂停"
        return [command]
    }
    @objc private func togglePlayback() {action?(.togglePlayback)}

    private static let arrows:Set<UIKeyboardHIDUsage> = [.keyboardUpArrow,.keyboardDownArrow,.keyboardLeftArrow,.keyboardRightArrow]
    /// Only plain arrows; modified arrows keep their system meaning.
    private func arrow(_ press:UIPress) -> UIKeyboardHIDUsage? {
        guard acceptsKeyboard, let key=press.key, Self.arrows.contains(key.keyCode),
              key.modifierFlags.intersection([.command,.control,.alternate,.shift]).isEmpty else {return nil}
        return key.keyCode
    }
    override func pressesBegan(_ presses:Set<UIPress>,with event:UIPressesEvent?) {
        var unhandled=Set<UIPress>()
        for press in presses {
            guard let code=arrow(press) else {unhandled.insert(press);continue}
            pressed(code)
        }
        if !unhandled.isEmpty {super.pressesBegan(unhandled,with:event)}
    }
    override func pressesEnded(_ presses:Set<UIPress>,with event:UIPressesEvent?) {
        released(presses,seek:true,event:event) {super.pressesEnded($0,with:$1)}
    }
    override func pressesCancelled(_ presses:Set<UIPress>,with event:UIPressesEvent?) {
        released(presses,seek:false,event:event) {super.pressesCancelled($0,with:$1)}
    }
    private func released(_ presses:Set<UIPress>,seek:Bool,event:UIPressesEvent?,forward:(Set<UIPress>,UIPressesEvent?)->Void) {
        var unhandled=Set<UIPress>()
        for press in presses {
            guard let code=press.key?.keyCode, Self.arrows.contains(code) else {unhandled.insert(press);continue}
            if code == held {endHeldKey(seek:seek)}
        }
        if !unhandled.isEmpty {forward(unhandled,event)}
    }
    private func pressed(_ code:UIKeyboardHIDUsage) {
        endHeldKey(seek:false); held=code
        switch code {
        case .keyboardUpArrow, .keyboardDownArrow:
            let step = code == .keyboardUpArrow ? 1 : -1
            action?(.volume(step))
            schedule(after:Self.holdDelay) {[weak self] in self?.repeating(Self.volumeRepeatInterval) {$0.action?(.volume(step))}}
        case .keyboardRightArrow:
            schedule(after:Self.holdDelay) {[weak self] in guard let self else {return}; self.holding=true; self.action?(.holdBegan)}
        default:
            schedule(after:Self.holdDelay) {[weak self] in
                guard let self else {return}
                self.holding=true; self.action?(.seek(-Self.seekSeconds))
                self.repeating(Self.repeatInterval) {$0.action?(.seek(-Self.seekSeconds))}
            }
        }
    }
    /// A short press seeks once; a press that became a hold does not seek again.
    private func endHeldKey(seek:Bool) {
        timer?.invalidate(); timer=nil
        guard let code=held else {return}
        held=nil
        let wasHolding=holding; holding=false
        switch code {
        case .keyboardRightArrow:
            if wasHolding {action?(.holdEnded)} else if seek {action?(.seek(Self.seekSeconds))}
        case .keyboardLeftArrow:
            if !wasHolding && seek {action?(.seek(-Self.seekSeconds))}
        default: break
        }
    }
    private func schedule(after delay:TimeInterval,_ fire:@escaping @MainActor ()->Void) {
        timer=Timer.scheduledTimer(withTimeInterval:delay,repeats:false) {_ in MainActor.assumeIsolated {fire()}}
    }
    private func repeating(_ interval:TimeInterval,_ fire:@escaping @MainActor (PlayerKeyboardResponder)->Void) {
        timer=Timer.scheduledTimer(withTimeInterval:interval,repeats:true) {[weak self] _ in MainActor.assumeIsolated {if let self {fire(self)}}}
    }
}

extension Color {
    /// A palette value (#RRGGBB, sRGB), as the Apple TV draws it; anything else draws the default accent.
    init(accentHex hex: String) {
        let channels = AccentPalette.components(hex)
        self.init(.sRGB, red: channels.red, green: channels.green, blue: channels.blue)
    }
}
