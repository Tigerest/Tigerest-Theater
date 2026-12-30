import UIKit
import AVFoundation
import MediaPlayer
import AppleCore
@MainActor final class PlaybackController: NSObject, ObservableObject {
    unowned let model: AppModel
    let surface = MetalSurface(frame: .zero)
    let systemVolume = SystemMediaVolume()
    private(set) lazy var orientation = PlayerOrientation { [weak self] in self?.model.diagnostics.record("warning", $0) }
    #if NATIVE_PIP
    private(set) lazy var pictureInPicture = PictureInPicture(player: self)
    #endif
    @Published private(set) var interactionRevision: UInt64 = 0
    private(set) var engine: MPVEngine?
    private(set) var danmakuEpoch: UInt64 = 0
    private var state = PlaybackState(), temporary = TemporarySpeed(), watchdog = PlaybackWatchdog()
    private var intro = IntroSkip()
    private var hasPlaybackClock = false
    private var lastViewerInput: TimeInterval?
    @Published private(set) var showSkipIntro = false
    private var timer: Timer?, startSeconds = 0.0, loaded = false, openingUntil = 0.0
    private var audio: JSONValue = .number(1), subtitle: JSONValue = .number(-1)
    private var preferredVolume = 100.0, preferredMuted = false
    private var volumeProfile: UUID?
    private var priorBrightness: (screen: UIScreen, value: CGFloat)?
    private var interruptionIntent: UInt64?
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    @Published var active = false
    /// The player covers the page: while a video plays. Music (an Emby series
    /// page's theme song too) plays behind the page, which has its own controls.
    @Published private(set) var presented = false
    @Published var paused = true
    @Published var buffering = false
    @Published var locked = false
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var rate = 1.0
    @Published var title = ""
    /// Said over the picture for a while, whether the controls are shown or not: the page's messages
    /// (watching together) and the player's own.
    struct Message: Equatable { let id: UInt64, text: String, seconds: Double }
    @Published private(set) var message: Message?
    private var messageID: UInt64 = 0
    func say(_ text: String, seconds: Double = 4) {
        messageID &+= 1; message = text.isEmpty ? nil : Message(id: messageID, text: text, seconds: seconds)
    }
    func said(_ id: UInt64) { if message?.id == id { message = nil } }
    /// native/mpvVideoPlayer.js knows a film refused because of a call by its first four characters.
    private static let inCall = "正在通话，挂断后再播放"
    private var noSoundSaid = false
    /// A phone call has the sound before everybody else: setActive then throws insufficientPriority.
    private func takeSound() throws {
        #if DEBUG
        // The simulator has no calls. "101": one lasts while the sound is asked for the first and the third time.
        if !callsInTests.isEmpty, callsInTests.removeFirst() == "1" { throw NSError(domain: NSOSStatusErrorDomain, code: AVAudioSession.ErrorCode.insufficientPriority.rawValue) }
        #endif
        try AVAudioSession.sharedInstance().setActive(true)
    }
    #if DEBUG
    /// "4 2": a call comes 4 seconds into the first thing that plays and lasts 2 seconds.
    private var callInTests = (ProcessInfo.processInfo.arguments.contains("--ui-testing") ? ProcessInfo.processInfo.environment["TIGEREST_TEST_CALL_AT"] ?? "" : "").split(separator: " ").compactMap { Double($0) }
    private func callForTests() {
        guard callInTests.count == 2, position >= callInTests[0] else { return }
        let length = callInTests[1]; callInTests = []
        func tell(_ type: AVAudioSession.InterruptionType) {
            NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: [
                AVAudioSessionInterruptionTypeKey: type.rawValue, AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue])
        }
        tell(.began); DispatchQueue.main.asyncAfter(deadline: .now() + length) { tell(.ended) }
    }
    private var callsInTests = Array(ProcessInfo.processInfo.arguments.contains("--ui-testing") ? ProcessInfo.processInfo.environment["TIGEREST_TEST_CALLS"] ?? "" : "")
    #endif
    /// The file is not open yet: the wait is for the server, not for the cache.
    @Published private(set) var opening = false
    /// The black a film starts from, over the page or the film before.
    @Published private(set) var curtain = StartCurtain()
    /// What is waited for, in words. While a film starts there is always something.
    @Published private(set) var waiting: PlaybackWait.Words?
    private var wait = PlaybackWait(leave: "点左上角的按钮退出"), speed = TransferSpeed()
    private var waitTimer: Timer?
    /// The page asks the server about a film: it says so before it calls `load`. Or it does not know of one yet
    /// (`announced` is false): the episode before has ended, and another was chosen or follows by itself.
    private var asked: (until: Double, announced: Bool)?
    /// Another entry of the queue was chosen. The page stops this film first and asks for that one afterwards.
    private var chosenAt: Double?
    /// The first picture of this film has been on the screen.
    private var pictured = false
    private var movedAt = 0.0, movedTo = 0.0
    /// The page never came back to it, as when its server hangs. A page that asks fails after a minute itself.
    private static let askedLimit = 75.0
    /// How long black stands between two episodes for a page that says nothing: after a choice, and after an end,
    /// where the page may not go on at all.
    private static let chosenLimit = 10.0, followingLimit = 1.5
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    /// The page's word that a film comes, or that it does not (mpvVideoPlayer.js).
    /// With a film on the screen black waits for `load`, which alone can tell
    /// another film from another quality of the same.
    private func expect(_ coming: Bool) {
        guard coming else { asked = nil; look(); return }
        asked = (uptime + Self.askedLimit, true)
        guard !presented, !showingPictureInPicture else { return }
        fall()
    }
    private func fall(gone: Bool = false) {
        var next = curtain; next.fall(now: uptime, gone: gone); if next != curtain { curtain = next }
        look()
        if waitTimer == nil { waitTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in Task { @MainActor in self?.look() } } }
    }
    /// What keeps the picture from the screen, or from going on.
    private func waitStep(_ now: Double) -> PlaybackWait.Step? {
        guard presented, let engine else { return asked == nil ? nil : .server }
        if !loaded { return .file }
        if resumeAskedAt != nil { return .place }
        if !pictured { return .picture }
        // A jump is waited for in a pause as well.
        if engine.flag("seeking") { return .jump }
        if paused { return nil }
        return engine.flag("paused-for-cache") || now - movedAt >= PlaybackWait.still && backgroundVideoTrack == nil ? .data : nil
    }
    /// Five times a second while a film is on the screen or on its way: what is
    /// waited for, and that black never outlives it.
    private func look() {
        let now = uptime
        if let late = asked, now > late.until {
            // A film that begins after all, minutes later over the page, is not what the viewer was told.
            if late.announced, !presented { leaveStart(); model.say("服务器一直没有回应，请稍后再试"); return }
            asked = nil
        }
        let step = waitStep(now)
        var next = curtain; next.look(now: now, starting: step?.opens == true, alive: presented || asked != nil)
        if next != curtain { curtain = next }
        var ahead: Double?, percent: Int?
        if step == .picture { ahead = engine.map { max(0, $0.number("demuxer-cache-duration")) } }
        if step == .data, engine?.flag("paused-for-cache") == true { percent = engine.flatMap { Int(exactly: $0.number("cache-buffering-state").rounded()) } }
        let coming = step?.opens == true ? speed.look(now: now, bytesPerSecond: engine?.number("cache-speed")) : nil
        let words = wait.look(now: now, at: curtain.stage == .leaving ? nil : step, place: startSeconds >= 1 ? Self.clock(startSeconds) : nil,
                              percent: percent, dry: ahead.map { $0 < PlaybackWait.dry } ?? false, speed: coming)
        if waiting != words { waiting = words }
        if !curtain.shown, !presented { waitTimer?.invalidate(); waitTimer = nil }
    }
    /// The picture is taken as shown: the old one has just been there.
    private func sameFilm() {
        var next = curtain; next.fall(now: uptime); next.look(now: uptime, starting: false, alive: true)
        if curtain.stage == .away { curtain = next }
        if waitTimer == nil { waitTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in Task { @MainActor in self?.look() } } }
    }
    private static func clock(_ seconds: Double) -> String {
        let s = Int(min(1_000_000_000, max(0, seconds)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// The button on the black. While only the page knows of the film it cannot be stopped here:
    /// the page keeps in mind that it was left, and declines it when the server answers (mpvVideoPlayer.js).
    func leaveStart() {
        asked = nil
        if presented { leaveFilm(); orientation.end(now: true) } else { look(); emit("startLeft") }
    }
    private var pausedSince: Double?, resumeAskedAt: Double?, justLoaded = false
    /// Whether the pause is the room's, that waits for somebody, and not this viewer's; nil until the page has said.
    private var roomWaits: Bool?, roomAskedAt = -Double.infinity
    private func askWhetherTheRoomWaits(at uptime: Double) {
        roomAskedAt = uptime
        model.web.view.evaluateJavaScript("Boolean(window.TigerestWatch?.waiting?.())") { [weak self] waits, _ in
            if let self, self.pausedSince != nil { self.roomWaits = waits as? Bool ?? false }
        }
    }
    @Published private(set) var askedBitrate: Int?
    private var priorBitrate: Int?
    @Published private(set) var pageLost = false
    /// The page's settings window is open over the paused video, which waits behind it.
    @Published private(set) var settingsShown = false
    /// Shown once per media when the VO reports its target colorspace.
    @Published var dynamicRangeNotice = ""
    private var dynamicRangeReported = false
    /// Shown once per media when RIFE cannot keep up (the desktop rule); interpolation stays on.
    @Published var performanceNotice = ""
    private var rifeGuard = RifePerformanceGuard(), rifeWarned = false, rifePolledAt = 0.0
    /// The native filter's last told status (once per item) and when it was read.
    private var nativeNoticeShown = "", nativePolledAt = 0.0
    @Published var tracks: [JSONValue] = []
    @Published var queue: [JSONValue] = []
    var currentID = "", metadata: JSONValue = .null
    /// The theme colour the progress bar draws, read from the appearance setting.
    /// Changing it only repaints: playback, quality and danmaku stay as they are.
    @Published private(set) var accent = AccentPalette(nil)
    /// How many times the player settings were applied (diagnostics only).
    private(set) var settingsApplications = 0
    var pauseIntent: UInt64 { state.pauseIntent }
    init(model: AppModel) {
        self.model = model
        super.init()
        refreshAccent()
        surface.onDrawableSizeChange = { [weak self] _ in self?.surfaceResized() }
        NotificationCenter.default.addObserver(self, selector: #selector(interruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(suspendInteraction), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationBackgrounded), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationForegrounded), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationEnteringForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ method: String) {
            let target = command.addTarget { [weak self] _ in Task { @MainActor in if method == "stop" { self?.chosenAt = nil }; _ = try? self?.dispatch(method, []) }; return .success }
            remoteTargets.append((command, target))
        }
        // A headset with one button sends neither play nor pause.
        remoteTargets.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if let self { _ = try? self.dispatch(self.paused ? "play" : "pause", []) } }; return .success
        }))
        bind(center.playCommand, "play"); bind(center.pauseCommand, "pause"); bind(center.stopCommand, "stop")
        remoteTargets.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in _ = try? self?.dispatch("seekTo", [.number(event.positionTime * 1000)]) }; return .success
        }))
    }
    private func emit(_ name: String, _ args: [JSONValue] = []) { model.bridge.emit("player", name, args) }
    private func track(_ name: String, _ value: JSONValue) throws {
        let text = value.string ?? String(Int(value.number ?? -1))
        if name == "sid" { newSubtitle(brought: false) }
        if name == "sid", text.hasPrefix("#,") {
            let url = String(text.dropFirst(2)); try validateMedia(url); try engine?.command(["sub-add", url, "select"], reply: subtitleRequest)
        } else { try engine?.set(name, PlaybackContract.track(text)) }
    }
    /// A file of subtitles is fetched beside the video. The newest one asked for tells here that it could not be had.
    private var subtitleRequest: UInt64 = 0, subtitleBrought = false
    /// The file asked for before is given up: arriving late, it would take the place of this choice.
    private func newSubtitle(brought: Bool) { engine?.abandon(subtitleRequest); subtitleRequest &+= 1; subtitleBrought = brought }
    private func subtitleFailed(_ engine: MPVEngine) {
        subtitleRequest &+= 1
        // The one before a file of the viewer's stays on; before one of the server's, it would stay under the name of that.
        if subtitleBrought {
            say("这个字幕文件加载失败")
            // Before the file is open nothing was given up: it is asked for once it is.
            if loaded, ServerTrack.asksAgain(subtitle.string, tracks: engine.json("track-list").array ?? []) { try? track("sid", subtitle) }
            return
        }
        subtitle = .number(-1); try? engine.set("sid", "no"); mark(audio: false, -1); say("字幕加载失败，可以在菜单里重新选择")
    }
    private func mark(audio: Bool, _ index: Int) { objectWillChange.send(); metadata = ServerTrack.marked(metadata, audio: audio, index: index) }
    private func validateMedia(_ address: String) throws {
        guard let url = URL(string: address), url.user == nil, url.password == nil else { throw CoreError.invalidAddress }
        if ["http", "https"].contains(url.scheme) { return }
        if url.isFileURL, url.standardizedFileURL.path.hasPrefix(model.profiles.directory.path + "/") { return }
        throw CoreError.invalidAddress
    }
    @discardableResult func dispatch(_ method: String, _ args: [JSONValue]) throws -> JSONValue {
        func arg(_ index: Int) -> JSONValue { args.indices.contains(index) ? args[index] : .null }
        if volumeProfile != model.profiles.currentID {
            volumeProfile = model.profiles.currentID; preferredVolume = 100; preferredMuted = false
        }
        if ["load", "stop", "play", "pause", "seekTo"].contains(method) { model.diagnostics.record("info", "Player command: " + method) }
        switch method {
        case "expectPlayback": expect(arg(0).bool == true)
        case "load":
            guard let url = arg(0).string else { throw CoreError.invalidAddress }; try validateMedia(url)
            let before = presented ? metadata["metadata"]["Id"].string : nil
            asked = (uptime + Self.askedLimit, true) // Until the player is there; the film before it ends in between.
            defer { asked = nil; chosenAt = nil; look() }
            stop(notify: false, replaced: true); pageLost = false
            let served = ["http", "https"].contains(URL(string: url)?.scheme?.lowercased() ?? "")
            metadata = arg(2); let video = PlaybackContract.isVideo(metadata["type"].string); title = metadata["title"].string ?? PlaybackContract.title(metadata["metadata"]) ?? "正在播放"
            let session = AVAudioSession.sharedInstance()
            // Playback already permits AirPlay/A2DP. Their explicit options are for
            // playAndRecord and produce paramErr (-50) on physical iPads.
            try session.setCategory(.playback, mode: video ? .moviePlayback : .default)
            // Without this every route reports two channels and mpv downmixes
            // 5.1/7.1 to stereo. Spatial-capable routes (AirPods Pro/Max) then
            // present multichannel output, which the system spatializes.
            try? session.setSupportsMultichannelContent(true)
            do { try takeSound() }
            catch let error as NSError where error.code == AVAudioSession.ErrorCode.insufficientPriority.rawValue {
                // Said first, and then refused: the page asks the viewer, and what they answer is the answer to its play().
                // It knows this case by the first words. An offline film and music have no such question.
                // After an error the page sends no stop, which closes the floating window: the film in it has ended above.
                closePictureInPicture()
                if video, served { emit("error", [.string(Self.inCall)]) }
                throw error
            }
            noSoundSaid = false
            try? session.setPreferredOutputNumberOfChannels(session.maximumOutputNumberOfChannels)
            let next = try MPVEngine(layer: surface.metal); engine = next
            do {
                try applySettings()
                #if NATIVE_ATMOS
                // Only here: another decoder in the middle of a film would drop the sound that is already waiting.
                try next.set("ad-lavc-atmos", model.settings.get("audio", "atmos").bool == true && ["", "auto"].contains(model.settings.get("audio", "channels").string ?? "") ? "yes" : "no")
                #endif
                interpolationSuspended = video && showingPictureInPicture
                if video, !interpolationSuspended { try addInterpolation(next) }
                if !video { try next.set("vid", "no") } // Cover art is not a video.
                try next.set("keep-open-pause", "no") // At the end the system still has sound, see `soundGoesOn`.
                try next.set("volume", String(preferredVolume))
                try next.set("mute", preferredMuted ? "yes" : "no")
                audio = arg(3); subtitle = arg(4)
                startSeconds = try PlaybackContract.seconds(arg(1)["startMilliseconds"].number ?? 0)
                paused = arg(1)["autoplay"].bool == false; rate = model.settings.get("video", "default_playback_speed").number ?? 1
                try next.set("pause", paused ? "yes" : "no"); try next.set("speed", String(rate))
                var headers: [String] = []
                for (name, value) in metadata["headers"].object ?? [:] {
                    guard ["User-Agent", "Referer"].contains(name), let text = value.string, !text.contains(where: { $0 == "\r" || $0 == "\n" }) else { throw CoreError.invalidRequest }
                    headers.append(name + ": " + text)
                }
                if !headers.isEmpty { try next.set("http-header-fields", headers.joined(separator: ",")) }
                try next.command(["loadfile", url, "replace"])
            } catch { next.close(); engine = nil; throw error }
            backgroundVideoTrack = nil; foregroundCheckTask?.cancel()
            pictured = false; movedAt = 0; movedTo = 0; speed = TransferSpeed()
            model.diagnostics.record("info", "Player load requested"); state.begin(); active = true; presented = video; opening = video; locked = false; loaded = false; dynamicRangeReported = false; resetValidationTimeline(); dynamicRangeNotice = ""; performanceNotice = ""; rifeGuard.reset(); rifeWarned = false; nativeNoticeShown = ""; nativePolledAt = 0; position = startSeconds; duration = 0; watchdog = PlaybackWatchdog()
            // The page waits for a video from a server to open: after 75 seconds it asks a slow one
            // whether it still sends, for 5 minutes at most (mpvVideoPlayer.js), and stops the player.
            // One that sends nothing at all ends sooner: mpv gives up after 60 seconds without data.
            openingUntil = video && served ? ProcessInfo.processInfo.systemUptime + 360 : 0
            UIApplication.shared.isIdleTimerDisabled = video
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            // Another quality of the same film goes on where it was, without black.
            if video, !showingPictureInPicture, before == nil || before != metadata["metadata"]["Id"].string { fall() }
            else if video { sameFilm() }
            refreshPictureInPicture()
            if video { orientation.begin() }
            if video { model.danmaku.autoMatch(metadata["metadata"],mediaURL:URL(string:url)) }
            emit("windowVisible", [.bool(video)]); emit("onMetaData", [metadata, .string(url)])
        case "setIntroSkip":
            guard presented, model.offlinePlayback == nil else { return .bool(false) }
            let target = intro.set(arg(0), time: introTime)
            if applyIntro(target) { say("已跳过片头", seconds: 2) }
        case "showMessage":
            guard let text = arg(0).string, text.utf8.count <= 8192 else { throw CoreError.invalidRequest }
            // Argument-array command: room/member text cannot become an mpv command.
            // The small window shows mpv's picture alone, so there mpv draws the message.
            let seconds = PlaybackContract.noticeSeconds(arg(1))
            if showingPictureInPicture { try engine?.command(["show-text", String(text.prefix(1024)), String(Int(seconds * 1000))]) }
            else if presented { say(String(text.prefix(200)), seconds: seconds) }
        case "stop": stop(notify: true)
        case "pause":
            endTemporarySpeed(); state.userPaused(); interruptionIntent = nil
            if let engine { try pause(engine) }
        case "play":
            // Another app may have taken the sound while this one was paused; without the session both would play.
            if engine != nil {
                do { try takeSound(); noSoundSaid = false }
                catch let error as NSError where error.code == AVAudioSession.ErrorCode.insufficientPriority.rawValue {
                    // "room": 一起看 asks, and asks again for as long as the call lasts. That is said once, to a viewer every time.
                    if arg(0).string != "room" || !noSoundSaid { say(Self.inCall) }
                    noSoundSaid = true; return .bool(false)
                } catch { model.diagnostics.record("warning", "Audio session: \(error.localizedDescription)") }
            }
            if let engine { try resume(engine) }
        case "seekTo": if let engine { try jump(engine, to: try PlaybackContract.seconds(arg(0).number ?? 0)) }; watchdog = PlaybackWatchdog(); soundIsReadAgain()
        case "setPlaybackRate": endTemporarySpeed(); try engine?.set("speed", String(try PlaybackContract.rate(arg(0).number ?? 1000)))
        case "setVolume":
            guard let value = arg(0).number, value.isFinite else { throw CoreError.invalidRequest }
            let next = min(100, max(0, value))
            try engine?.set("volume", String(next)); preferredVolume = next
            emit("volumeChanged", [.number(next)])
        case "setMuted":
            guard let value = arg(0).bool else { throw CoreError.invalidRequest }
            try engine?.set("mute", value ? "yes" : "no"); preferredMuted = value
        case "volume": return .number(engine?.number("volume") ?? preferredVolume)
        case "muted": return .bool(engine?.flag("mute") ?? preferredMuted)
        case "notifyVolumeChange":
            if let value = arg(0).number, value.isFinite { emit("volumeChanged", [.number(min(100, max(0, value * 100)))]) }
        case "getPosition": return .number(position * 1000)
        case "getDuration": return .number(duration * 1000)
        case "getSubtitleStreams": return metadata["media"]["subtitleStreams"].array.map(JSONValue.array) ?? .array([])
        // Before the file is open the choice takes the place of the one it was opened with.
        case "setAudioStream": audio = arg(0); if loaded { try track("aid", audio) }
        case "setSubtitleStream":
            subtitle = arg(0)
            if loaded { try track("sid", subtitle) }
        // Whoever chose it, a menu here or another device: the page tells what it has switched to. That alone moves the mark.
        case "trackChosen":
            if let kind = arg(0).string, ["Audio", "Subtitle"].contains(kind), let index = arg(1).number.flatMap({ Int(exactly: $0) }) { mark(audio: kind == "Audio", index) }
        case "setAudioDelay": try engine?.set("audio-delay", String((arg(0).number ?? 0) / 1000))
        case "setSubtitleDelay": try engine?.set("sub-delay", String((arg(0).number ?? 0) / 1000))
        case "getAudioDeviceList": return .array([.object(["name": .string("auto"), "description": .string(UIDevice.current.model + " 系统音频输出")])])
        case "setAudioDevice": guard arg(0).string == "auto" else { throw CoreError.invalidRequest }
        case "getWebPlaylist": return .array(queue)
        case "getCurrentWebPlaylistItemId": return .string(currentID)
        case "setWebPlaylist": queue = arg(0).array ?? []; currentID = arg(1).string ?? currentID; emit("webPlaylistChanged", [.array(queue), .string(currentID)])
        case "clearQueue": break // Internal gapless queue only; Emby owns the visible playlist.
        case "queueMedia": throw CoreError.invalidRequest
        case "setVideoRectangle": emit("onVideoRecangleChanged")
        case "streamSwitch": break
        case "setVideoOnlyMode": if arg(0).bool == true, settingsShown { settingsShown = false; turnBack() }   // the page's settings window has closed
        case "mpvDiagnostics": return diagnostics()
        case "notifyMetadata": if let text = PlaybackContract.title(arg(0)) { title = text }; updateNowPlaying()
        case "notifyStreamingBitrateResult":
            if arg(1).bool != true { askedBitrate = priorBitrate }
            say(arg(1).bool == true ? "画质已切换" : "画质切换失败")
        default:
            guard ["notifyShuffleChange", "notifyRepeatChange", "notifyFullscreenChange", "notifyRateChange", "notifyQueueChange", "notifyPlaybackStop", "notifyDurationChange", "notifyPlaybackState", "notifyPosition", "notifySeek"].contains(method) else { throw CoreError.invalidRequest }
            updateNowPlaying()
        }
        return .bool(true)
    }
    /// Emby's inactivity timer cannot see touches on top of the video. Send its
    /// ordinary input signal, coalesced like the desktop and Android players.
    func viewerInput() {
        let now = ProcessInfo.processInfo.systemUptime
        guard presented, model.offlinePlayback == nil,
              lastViewerInput.map({ now - $0 >= 60 }) ?? true else { return }
        lastViewerInput = now
        model.bridge.emit("input", "hostInput", [.array([.string("unknown")])])
    }
    /// Before the first playback restart a resume seek may still be pending.
    /// A missing mpv clock must never look like the beginning of the intro.
    private var introTime: Double? {
        guard presented, loaded, hasPlaybackClock, let engine, !engine.flag("seeking"),
              let time = Double(engine.string("time-pos")), time.isFinite else { return nil }
        return time
    }
    @discardableResult private func applyIntro(_ target: Double?) -> Bool {
        if showSkipIntro != intro.button { showSkipIntro = intro.button }
        guard let target, presented else { return false }
        do { try dispatch("seekTo", [.number(target * 1000)]); return true }
        catch { say("跳过片头失败"); return false }
    }
    func skipIntro() {
        guard !locked, showSkipIntro, let time = introTime else { return }
        viewerInput()
        // Recheck the marker. A drag beyond it may have just completed.
        let target = intro.decide(time) ?? intro.skip()
        applyIntro(target)
    }
    private func tick() {
        #if DEBUG
        writeValidationDiagnostics(); callForTests()
        #endif
        guard let engine, state.active else { return }
        let generation = state.generation
        var restarted = false
        for event in engine.events() {
            switch event {
            case .loaded:
                loaded = true; opening = false; model.diagnostics.record("info", "Player file loaded")
                func demux(_ name: String) -> Double { engine.number("current-tracks/video/demux-" + name) }
                orientation.fit(width: demux("w"), height: demux("h"), rotation: demux("rotation"))
                do {
                    // Until that jump has happened the clock still stands at the start, inside the intro.
                    if startSeconds > 0 { try jump(engine, to: startSeconds); resumeAskedAt = ProcessInfo.processInfo.systemUptime; justLoaded = true }
                    try track("aid", audio); try track("sid", subtitle)
                    try applyAspect()
                } catch { say("部分音轨或字幕设置未能应用") }
                emit(paused ? "paused" : "playing"); emit("videoPlaybackActive", [.bool(!paused)])
            case .restarted:
                // Reset with the newly observed playback position, never with
                // the stale position present when an asynchronous seek starts.
                danmakuEpoch &+= 1
                hasPlaybackClock = true
                restarted = true
                if !justLoaded { goingTo = nil } // Else it is the start of the file, and the jump to the resume place is still to come.
                if soundEnds != nil { soundEnds = .infinity }
            case .ended: finish(generation); return
            case .failed: fail("无法播放此媒体，请检查格式和网络"); return
            }
        }
        if engine.failedReply == subtitleRequest, subtitleRequest != 0 { subtitleFailed(engine) }
        if !engine.flag("eof-reached") { soundEnds = nil } else if !soundGoesOn(engine) { finish(generation); return }
        let nextPaused = engine.flag("pause"), nextDuration = engine.number("duration"), nextRate = engine.number("speed")
        if nextPaused != paused {
            paused = nextPaused
            // Of a video from a server told once it is open (`.loaded`): the page takes "playing" for a start and would stop waiting for a slow one.
            if loaded || openingUntil == 0 { emit(paused ? "paused" : "playing"); emit("videoPlaybackActive", [.bool(!paused)]) }
        }
        if nextDuration != duration { duration = nextDuration; emit("updateDuration", [.number(duration * 1000)]) }
        if nextRate > 0, nextRate != rate { rate = nextRate; emit("playbackRateChanged", [.number(rate)]) }
        let clock = Double(engine.string("time-pos"))
        let uptime = ProcessInfo.processInfo.systemUptime
        // In the poll that opened the file `restarted` is its beginning, and the clock may stand at the target before the picture is there.
        let jumped = justLoaded; justLoaded = false
        if !jumped, let asked = resumeAskedAt, let clock, clock >= startSeconds - 0.5 || restarted || uptime - asked > 5 { resumeAskedAt = nil }
        // Until the jump to where a video was left has happened, that is the place: whoever leaves by then would
        // find the video at its beginning the next time.
        let waitsForStart = startSeconds > 0 && (!loaded || resumeAskedAt != nil)
        let nextPosition = waitsForStart ? startSeconds : max(0, clock ?? 0), nextBuffering = engine.flag("paused-for-cache") || !loaded
        let nextTracks = engine.json("track-list").array ?? []
        if loaded, let clock, resumeAskedAt == nil {
            let ran = clock != movedTo && movedAt > 0
            if ran || movedAt == 0 || nextPaused || engine.flag("seeking") { movedAt = uptime; movedTo = clock }
            // The player says so when the first picture is there; a clock that runs says the same. Without a picture there is none to wait for.
            if !pictured, restarted || ran || !nextTracks.isEmpty && !nextTracks.contains(where: { $0["type"].string == "video" }) { pictured = true; movedAt = uptime; look() }
        }
        if nextPosition != position { position = nextPosition }
        if nextBuffering != buffering { buffering = nextBuffering }
        // The screen stays on for a video that plays, and for two minutes of a pause.
        pausedSince = paused ? pausedSince ?? uptime : nil
        let rests = pausedSince.map { uptime - $0 >= 120 } ?? false
        if !rests { roomWaits = nil; roomAskedAt = -.infinity } else if uptime - roomAskedAt > 20 { askWhetherTheRoomWaits(at: uptime) }
        let awake = !rests || roomWaits != false
        if presented, UIApplication.shared.isIdleTimerDisabled != awake { UIApplication.shared.isIdleTimerDisabled = awake }
        if nextTracks != tracks { tracks = nextTracks; refreshPictureInPicture() }
        if loaded, resumeAskedAt == nil, hasPlaybackClock, presented, let clock, clock.isFinite, !engine.flag("seeking") {
            let target = restarted ? intro.restarted(clock) : intro.decide(clock)
            if applyIntro(target) { say("已跳过片头", seconds: 2) }
        }
        // The page takes the first report for the picture, and Jellyfin skips an intro at it.
        if !waitsForStart { emit("positionUpdate", [.number(position * 1000)]) }
        emit("buffering", [.number(buffering ? 0 : 100)])
        if loaded, !dynamicRangeReported {
            let video = nextTracks.first { $0["type"].string == "video" && $0["selected"].bool == true }
            if let text = DynamicRangeSummary.text(source: engine.json("video-params"), target: engine.json("video-target-params"),
                                                   dolbyVisionProfile: video?["dolby-vision-profile"].number.map { Int($0) },
                                                   toneMapping: engine.string("tone-mapping")) {
                dynamicRangeReported = true; dynamicRangeNotice = text
                model.diagnostics.record("info", "Dynamic range: " + text.replacingOccurrences(of: "\n", with: " | "))
            }
        }
        if loaded { pollRifePerformance(engine); pollNativeInterpolation(engine) }
        let now = ProcessInfo.processInfo.systemUptime, opening = !loaded && openingUntil > 0
        // Only when the page did not end the wait, as when its process is gone.
        if opening, !paused, now >= openingUntil { fail("视频一直没有打开，请检查网络和服务器后重试"); return }
        if watchdog.stalled(position: position, now: now, paused: paused, opening: opening) { fail("播放超过 30 秒没有进展，请检查网络后重试"); return }
        updateNowPlaying()
        #if NATIVE_PIP
        pictureInPicture.update()
        #endif
    }
    /// Once a second, the desktop CoreML guard over the filter's counters. Like
    /// the desktop, a sustained shortfall only shows a hint: a presentation
    /// drop is not proof that inference is too slow, so the user decides.
    private func pollRifePerformance(_ engine: MPVEngine) {
        let now = ProcessInfo.processInfo.systemUptime
        guard !rifeWarned, now - rifePolledAt >= 1 else { return }
        rifePolledAt = now
        let rife = engine.json("vf-metadata/tigerest-rife")
        guard case .object = rife else { rifeGuard.reset(); return }
        func count(_ key: String) -> UInt64 { UInt64(rife[key].string ?? "") ?? 0 }
        let drops = UInt64(max(0, engine.number("frame-drop-count"))) + UInt64(max(0, engine.number("decoder-frame-drop-count")))
        let suspended = paused || buffering || engine.flag("seeking") || rife["status"].string != "active"
        let fps = engine.number("container-fps"), p95 = Double(rife["inferenceP95Ms"].string ?? "") ?? 0
        guard rifeGuard.update(nowMs: Int64(now * 1000), predictions: count("generated"), pairs: count("inputs"), p95Ms: p95,
                               drops: drops, fps: fps, suspended: suspended) else { return }
        rifeWarned = true
        performanceNotice = "检测到持续丢帧，可在「画质设置」查看播放诊断，并考虑降低性能开销"
        model.diagnostics.record("warning", "RIFE playback warning (interpolation retained): drops=\(drops) generated=\(count("generated")) inputs=\(count("inputs")) p95Ms=\(p95) sourceFps=\(fps)")
    }
    /// Once a second: why the native filter keeps the video's frames, or that
    /// the quality mode handed over to the efficient one; told once per item.
    private func pollNativeInterpolation(_ engine: MPVEngine) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - nativePolledAt >= 1 else { return }
        nativePolledAt = now
        guard case .object(let metadata) = engine.json("vf-metadata/" + NativeInterpolation.label),
              let status = metadata["status"]?.string else { return }
        let fellBack = metadata["fallback"]?.string == "efficient"
        let key = fellBack && status == "active" ? "fallback" : status
        guard key != nativeNoticeShown, let notice = NativeInterpolation.notice(status: status, fellBack: fellBack) else { return }
        nativeNoticeShown = key
        performanceNotice = notice
        model.diagnostics.record("info", "Native interpolation: \(status) \(metadata["error"]?.string ?? "")")
    }
    /// The filter for the settings, nil when off; the screen's refresh rate
    /// for "跟随屏幕刷新率" (120 on ProMotion screens).
    func nativeInterpolationFilter() -> String? {
        let screen = surface.window?.screen ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        return NativeInterpolation.filter(mode: model.settings.get("video", "nativeInterpolation").string ?? "off",
                                          target: model.settings.get("video", "nativeInterpolationTarget").string ?? "2x",
                                          displayFps: Double(screen?.maximumFramesPerSecond ?? 60), qualityAvailable: true)
    }
    /// Music, and a film whose picture is off, are over for mpv as soon as the last of the sound is on its way:
    /// up to 3.6 seconds are still to be heard then, and in a pause all of them. This is when they have been;
    /// infinity after a jump and in a pause, it is counted when it plays on.
    private var soundEnds: TimeInterval?
    private func soundGoesOn(_ engine: MPVEngine) -> Bool {
        guard soundEnds != nil || engine.string("vid") == "no" else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        let left = max(0, engine.number("duration") - engine.number("time-pos")) / max(0.1, engine.number("speed"))
        try? engine.command(["ignore"]) // mpv is asleep by now; its clock goes on only when it is woken.
        if engine.flag("pause") {
            guard soundEnds != nil || left > 0.1 else { return false }
            soundEnds = .infinity; return true
        }
        let end = soundEnds.flatMap { $0.isFinite ? $0 : nil } ?? now + min(5, left)
        soundEnds = end
        return now < end
    }
    /// In the last seconds the system has all the rest of the sound: it is quiet at once only without that output,
    /// and the rest is read again. After a call only when it plays on, as a new output takes the sound back.
    /// Until then nothing else may seek: that opens one, too, and the other app falls silent.
    private var readsAgain = false
    private func soundIsAllRead(_ engine: MPVEngine) -> Bool { engine.soundIsDecoded || engine.flag("eof-reached") && soundGoesOn(engine) }
    private func pause(_ engine: MPVEngine, interrupted: Bool = false) throws {
        // A call can come in a pause, too: it is quiet then, and after a jump the clock of the sound is empty in the middle of a film.
        let last = !engine.flag("pause") && soundIsAllRead(engine)
        if last { engine.closeSoundOutput() }
        try engine.set("pause", "yes")
        if last { if interrupted { readsAgain = true } else { engine.readSoundAgain() } }
    }
    private func resume(_ engine: MPVEngine) throws {
        if backgroundVideoTrack != nil, engine.string("aid") == "no" { return } // It would be over at once; it waits for its picture.
        if readsAgain { engine.readSoundAgain(); soundIsReadAgain() }
        try engine.set("pause", "no")
    }
    /// It plays on, or the viewer has jumped: now comes what had to wait.
    private func soundIsReadAgain() {
        guard readsAgain else { return }
        readsAgain = false; surfaceResized()
        if !showingPictureInPicture, UIApplication.shared.applicationState != .background { resumeInterpolation() }
    }
    private func finish(_ generation: UInt64) {
        guard state.active, generation == state.generation else { return }
        model.diagnostics.record("info", "Player reached end of file")
        let whole = engine.map { PlaybackContract.readToTheEnd(position: Double($0.string("stream-pos")), size: Double($0.string("file-size"))) } == true
        let cutShort = presented && !whole ? PlaybackContract.cutShortNotice(position: position, duration: duration) : nil
        // A stream that broke off is left where it was: the page keeps the place and does not go on to
        // the next one, and an offline copy keeps its own.
        if let cutShort { stop(notify: true); model.say(cutShort); return }
        guard state.finish(generation: generation) else { return }
        // Watched to the end: an offline copy starts from the beginning next time.
        let offline = model.offlinePlayback
        if let (coordinator,id)=offline { coordinator.saveProgress(id,seconds:0); model.offlinePlayback=nil }
        stop(notify: false, follows: offline == nil && adjacentID(1) != nil)
        #if NATIVE_PIP
        pictureInPicture.playbackEnded()
        #endif
        emit("finished"); emit("stopped")
    }
    /// The viewer turns to something else over the video: settings, the gestures' page. The video waits,
    /// a room is told that this member is away instead of being paused with it, and what played plays on.
    private var turnedAway: (resume: Bool, intent: UInt64)?
    /// Turned back, but the page has not answered yet whether the video may play on.
    private var turningBack: (resume: Bool, intent: UInt64)?
    func turnAway() {
        guard turnedAway == nil, active else { return }
        // A sheet that is asked for as the settings close takes over their wish to play on.
        let resume = engine?.flag("pause") == false || turningBack.map { $0.resume && $0.intent == state.pauseIntent } == true
        turningBack = nil
        // Told before the pause: a room goes on without this viewer instead of stopping with them.
        model.web.view.evaluateJavaScript("window.TigerestWatch?.covered?.(true)")
        try? dispatch("pause", [])
        turnedAway = (resume, state.pauseIntent)
    }
    func turnBack() {
        guard let away = turnedAway else { return }
        turnedAway = nil; turningBack = away
        let generation = state.generation
        model.web.view.evaluateJavaScript("Boolean(window.TigerestWatch?.covered?.(false))") { [weak self] timed, _ in
            guard let self else { return }
            if self.turningBack?.intent == away.intent { self.turningBack = nil }
            // In a room the page starts the video again, at the room's place.
            guard (timed as? Bool) != true, away.resume, self.active, self.state.generation == generation,
                  away.intent == self.state.pauseIntent, UIApplication.shared.applicationState == .active else { return }
            _ = try? self.dispatch("play", [])
        }
    }
    /// The settings of the client over the paused video, as on Android. The page owns the window and says
    /// when it closes (`setVideoOnlyMode`); a page that cannot open it leaves the video where it is.
    func openSettings(_ section: String = "video") {
        guard presented, model.offlinePlayback == nil else { say("离线播放时不能打开设置"); return }
        turnAway()
        let generation = state.generation
        model.web.view.evaluateJavaScript("Boolean(window.tigerestPlayerSettings?.open(\(String(decoding: (try? JSONEncoder().encode(section)) ?? Data("null".utf8), as: UTF8.self))))") { [weak self] opened, _ in
            guard let self, self.presented, self.state.generation == generation else { return }
            if (opened as? Bool) == true { self.settingsShown = true } else { self.turnBack(); self.say("设置暂时打不开，请退出播放后再试") }
        }
    }
    /// Tracks of the server's list are asked of the page: it knows the address or the place in the file, whether
    /// that takes another stream, and keeps the choice for another quality and the next episode. -1: no subtitle.
    func selectServerAudio(_ index: Int) { model.bridge.emit("player", "audioStreamRequested", [.number(Double(index))]) }
    func selectServerSubtitle(_ index: Int) {
        // Also at once, and where the page believes that none is on: a file the viewer brought is mpv's alone.
        if index < 0 { _ = try? dispatch("setSubtitleStream", [.number(-1)]) }
        model.bridge.emit("player", "subtitleStreamRequested", [.number(Double(index))])
    }
    func selectBitrate(_ value: Int) { priorBitrate = askedBitrate; askedBitrate = value; model.bridge.emit("player", "streamingBitrateRequested", [.number(Double(value))]) }
    /// Subtitles from a file of the viewer's, listed under its own name.
    func addSubtitle(_ file: URL, name: String) throws {
        try validateMedia(file.absoluteString); newSubtitle(brought: true)
        try engine?.command(["sub-add", file.absoluteString, "select", name], reply: subtitleRequest)
    }
    /// iOS has taken the page's process. Its settings window over the video is gone with it, and what it would
    /// choose, mpv chooses from its own tracks until the next video.
    func pageGone() {
        if active { pageLost = true }
        // What it was asking the server for does not come any more.
        if !presented { asked = nil; look() }
        if settingsShown { settingsShown = false; turnBack() }
    }
    /// The page tells a failure of music itself; an alert would interrupt it for a theme song.
    private func fail(_ message: String) { let video = presented; chosenAt = nil; stop(notify: false); closePictureInPicture(); emit("error", [.string(message)]); emit("stopped"); if video { model.error = message } }
    /// The viewer leaves the film, whatever was chosen a moment before.
    func leaveFilm() { chosenAt = nil; _ = try? dispatch("stop", []) }
    /// `replaced`: another film takes its place now. `follows`: one may come by itself.
    func stop(notify: Bool, replaced: Bool = false, follows: Bool = false) {
        defer {
            // The page stops one film and starts the next: black takes the first one's place, and not the page.
            let chosen = chosenAt.map { uptime - $0 < Self.chosenLimit } == true || follows
            chosenAt = nil
            if !replaced, asked == nil, chosen, curtain.stage == .film, !showingPictureInPicture { asked = (uptime + (follows ? Self.followingLimit : Self.chosenLimit), false) }
            if !replaced, curtain.stage == .film, asked != nil { fall(gone: true) }
            if !replaced, asked == nil { var next = curtain; next.leave(now: uptime); if next != curtain { curtain = next }; look() }
        }
        intro.clear(); showSkipIntro = false; hasPlaybackClock = false; lastViewerInput = nil
        message = nil; opening = false; soundEnds = nil; readsAgain = false; goingTo = nil; pausedSince = nil; resumeAskedAt = nil
        turningBack = nil
        if turnedAway != nil { turnedAway = nil; model.web.view.evaluateJavaScript("window.TigerestWatch?.covered?.(false)") }
        // Held to the end, the finger's speed must not become the page's, which the next one starts with.
        if let usual = temporary.end() { emit("playbackRateChanged", [.number(usual)]) }
        if settingsShown { settingsShown = false; model.web.view.evaluateJavaScript("window.tigerestPlayerSettings?.close()") }
        model.diagnostics.record("info", "Player stop; notify=" + String(notify))
        if let (coordinator,id)=model.offlinePlayback {
            // Closed in the last half second counts as watched, as on the TV.
            let ended = duration.isFinite && duration > 0 && position >= max(0, duration - 0.5)
            coordinator.saveProgress(id,seconds:ended ? 0 : position); model.offlinePlayback=nil
        }
        let wasActive = state.finish(generation: state.generation)
        danmakuEpoch &+= 1; model.danmaku.clear(); timer?.invalidate(); timer = nil; temporary = TemporarySpeed()
        engine?.close(); engine = nil; active = false; presented = false; loaded = false
        backgroundVideoTrack = nil; foregroundCheckTask?.cancel(); refreshPictureInPicture()
        interactionRevision &+= 1
        UIApplication.shared.isIdleTimerDisabled = false
        restoreBrightness(); orientation.end()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        emit("windowVisible", [.bool(false)])
        if notify { closePictureInPicture() }
        if notify && wasActive { emit("canceled"); emit("stopped") }
    }
    @discardableResult func beginTemporarySpeed() -> Bool {
        guard active, !paused, !locked, let speed = temporary.begin(current: rate) else { return false }
        do { try engine?.set("speed", String(speed)); return true }
        catch { _ = temporary.end(); return false }
    }
    func endTemporarySpeed() { endTemporarySpeedIfActive() }
    @discardableResult func endTemporarySpeedIfActive() -> Bool {
        guard let rate = temporary.end() else { return false }
        try? engine?.set("speed", String(rate)); return true
    }
    var brightness: Double { Double(surface.window?.screen.brightness ?? 0.5) }
    func setBrightness(_ value: Double) {
        guard let screen = surface.window?.screen, value.isFinite else { return }
        if priorBrightness == nil { priorBrightness = (screen, screen.brightness) }
        screen.brightness = CGFloat(min(1, max(0.02, value)))
    }
    private func restoreBrightness() {
        if let priorBrightness { priorBrightness.screen.brightness = priorBrightness.value }
        priorBrightness = nil
    }
    func setTouchLocked(_ value: Bool) {
        model.diagnostics.record("info", "Touch lock=" + String(value))
        endTemporarySpeed(); interactionRevision &+= 1; locked = value
    }
    /// The video track while the app is in the background, nil otherwise.
    /// There (screen locked, another app in front) only the sound goes on:
    /// VideoToolbox sessions are lost in the background, so mpv fell back to
    /// software decoding for the rest of the item, which also kept native
    /// interpolation off, and the output came back at 1x1 with a frozen
    /// picture (iPhone 17 Pro, 3.0.0). Decoding stops until the app returns.
    private var backgroundVideoTrack: String?
    private var foregroundCheckTask: Task<Void, Never>?
    @objc private func applicationBackgrounded() {
        #if NATIVE_PIP
        // The floating window goes on showing the video, also in a watch-together room.
        if pictureInPicture.phase != .off { return }
        #endif
        emit("backgrounded"); stopBackgroundVideo()
    }
    private func stopBackgroundVideo() {
        guard active, let engine, backgroundVideoTrack == nil else { return }
        let track = engine.string("vid")
        guard !track.isEmpty, track != "no" else { return }
        foregroundCheckTask?.cancel()
        if engine.string("aid") == "no" { _ = try? dispatch("pause", []) } // Nothing is left of a film without sound.
        do { try engine.set("vid", "no"); backgroundVideoTrack = track; model.diagnostics.record("info", "Background: video decoding stopped") }
        catch { model.diagnostics.record("warning", "Background: video decoding could not be stopped") }
    }
    @objc private func applicationEnteringForeground() {
        restoreVideoAfterBackground()
        #if NATIVE_PIP
        pictureInPicture.applicationForegrounding()
        #endif
    }
    @objc private func applicationForegrounded() {
        emit("foregrounded"); restoreVideoAfterBackground()
        #if NATIVE_PIP
        pictureInPicture.applicationForegrounded()
        #endif
    }
    private func restoreVideoAfterBackground() {
        guard let track = backgroundVideoTrack else { return }
        backgroundVideoTrack = nil
        guard active, let engine else { return }
        // Paused meanwhile, the picture would come back where the sound was read
        // ahead to and wait there for seconds after "play": start both again here.
        let position = engine.flag("pause") ? engine.number("time-pos") : nil
        do {
            try engine.set("vid", track); model.diagnostics.record("info", "Foreground: video track " + track + " restored")
            if let position, !readsAgain { try engine.command(["seek", String(position), "absolute+exact"]) }
        }
        catch { model.diagnostics.record("warning", "Foreground: video track could not be restored") }
        resumeInterpolation(); checkOutputAfterReturn()
    }
    /// The output can come back at the size it had in the background; check
    /// until frames flow again and the drawable has settled.
    private func checkOutputAfterReturn() {
        foregroundCheckTask?.cancel()
        foregroundCheckTask = Task { @MainActor [weak self] in
            for _ in 0..<10 {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard let self, self.active, let engine = self.engine else { return }
                if self.outputMismatched(engine) {
                    self.model.diagnostics.record("info", "Foreground: video output resized")
                    await self.reconfigureVideoOutput(engine)
                }
            }
        }
    }
    /// Apple-native interpolation takes the item where it is on; RIFE otherwise.
    private func addInterpolation(_ engine: MPVEngine) throws {
        var interpolation: String?
        #if NATIVE_VTFI
        interpolation = nativeInterpolationFilter()
        if let interpolation { try engine.command(["vf", "add", interpolation]) }
        #endif
        #if RIFE_NATIVE
        if interpolation == nil, model.settings.get("video", "aiRife").bool == true { try engine.command(["vf", "add", "@tigerest-rife:tigerest-rife"]) }
        #endif
    }
    /// Taken out for the floating window; back once the player shows the video.
    private var interpolationSuspended = false
    private func resumeInterpolation() {
        guard interpolationSuspended, !readsAgain, active, presented, backgroundVideoTrack == nil, let engine else { return }
        interpolationSuspended = false
        do { try addInterpolation(engine) } catch { model.diagnostics.record("warning", "Interpolation could not be resumed") }
    }
    private var showingPictureInPicture: Bool {
        #if NATIVE_PIP
        pictureInPicture.phase == .on
        #else
        false
        #endif
    }
    /// Subtitles keep a readable size in points, however small the floating window is.
    private var pictureInPictureSubtitleScale: Double {
        #if NATIVE_PIP
        showingPictureInPicture ? pictureInPicture.subtitleScale : 1
        #else
        1
        #endif
    }
    private func closePictureInPicture() {
        #if NATIVE_PIP
        pictureInPicture.stop()
        #endif
    }
    private func refreshPictureInPicture() {
        #if NATIVE_PIP
        pictureInPicture.automatic = model.settings.get("video", "autoPictureInPicture").bool == true
        pictureInPicture.refresh()
        #endif
    }
    #if NATIVE_PIP
    /// The picture moved to the floating window or came back. Interpolation is
    /// taken out meanwhile: the app may not use the GPU in the background.
    func setPictureInPicture(_ on: Bool) {
        emit("pictureInPictureChanged", [.bool(on)])
        guard let engine, active else { return }
        try? applySubtitles()
        if on {
            let labels = (engine.json("vf").array ?? []).compactMap { $0["label"].string }
            for label in labels where [NativeInterpolation.label, "tigerest-rife"].contains(label) {
                interpolationSuspended = true; try? engine.command(["vf", "remove", "@" + label])
            }
        } else if UIApplication.shared.applicationState != .background { resumeInterpolation(); checkOutputAfterReturn() }
    }
    func pictureInPictureResized() { try? applySubtitles() }
    /// The window was closed. Back in the app the player goes on; with the app
    /// in the background nothing is left to watch: pause, and stop decoding.
    func pictureInPictureStopped() {
        guard UIApplication.shared.applicationState == .background else { return }
        // First, or a room would take the pause for the member's own.
        emit("pictureInPictureChanged", [.bool(false)]); emit("backgrounded")
        _ = try? dispatch("pause", []); stopBackgroundVideo()
    }
    #endif
    @objc private func suspendInteraction() {
        endTemporarySpeed(); restoreBrightness(); interactionRevision &+= 1
    }
    func adjacentID(_ delta: Int) -> String? {
        let ids = queue.compactMap { $0["PlaylistItemId"].string }
        return EpisodeQueue(ids: ids, current: currentID).neighbor(delta)
    }
    func adjacent(_ delta: Int) {
        if let id = adjacentID(delta) { selectQueueItem(id) }
    }
    func selectQueueItem(_ id: String) {
        guard queue.contains(where: { $0["PlaylistItemId"].string == id }) else { return }
        chosenAt = uptime
        model.bridge.emit("input", "playlistItemRequested", [.string(id)])
    }
    func updateNowPlaying() { guard active else { return }; MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: position, MPNowPlayingInfoPropertyPlaybackRate: paused ? 0 : rate] }
    @objc private func interruption(_ note: Notification) {
        guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        if type == AVAudioSession.InterruptionType.began.rawValue {
            noSoundSaid = false; endTemporarySpeed(); interruptionIntent = !paused ? state.pauseIntent : nil
            // Pulled out headphones interrupt as well, but nobody else has the sound then.
            let reason = (note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt).flatMap(AVAudioSession.InterruptionReason.init)
            if let engine { try? pause(engine, interrupted: reason != .routeDisconnected) }
        } else {
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if let intent = interruptionIntent, state.mayResume(interruptedAt: intent), AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) { try? AVAudioSession.sharedInstance().setActive(true); if let engine { try? resume(engine) } }
            interruptionIntent = nil
        }
    }
    private var fallbackTask: Task<Void, Never>?, fallbackLimit: String?
    /// Switching hwdec mid-file restarts the decoder at the current packet, without
    /// the frames it refers back to. VideoToolbox rejects those, and after three
    /// failed frames mpv decodes the rest of the file in software. Allow more
    /// failures while the caller restarts from the preceding keyframe, then put the
    /// limit back so a format VideoToolbox cannot decode still falls back quickly.
    private func allowDecoderRestart(_ engine: MPVEngine) {
        if fallbackLimit == nil { fallbackLimit = engine.string("hwdec-software-fallback") }
        try? engine.set("hwdec-software-fallback", "60")
        fallbackTask?.cancel()
        fallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            if let limit = self.fallbackLimit, !limit.isEmpty { try? self.engine?.set("hwdec-software-fallback", limit) }
            self.fallbackLimit = nil
        }
    }
    private var resizeTask: Task<Void, Never>?
    private func surfaceResized() {
        resizeTask?.cancel()
        resizeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            // The drawable can still be settling after the first try; check and try again.
            for _ in 0..<3 {
                guard !Task.isCancelled, let self, self.active, !self.showingPictureInPicture, let engine = self.engine, self.outputMismatched(engine) else { return }
                await self.reconfigureVideoOutput(engine)
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }
    /// Only an open output can be the wrong size: before the first frame the
    /// VO is configured for the drawable as it is then, so there is nothing to do.
    private func outputMismatched(_ engine: MPVEngine) -> Bool {
        let drawable = surface.metal.drawableSize
        guard loaded, drawable.width > 1, drawable.height > 1, case .object(let osd) = engine.json("osd-dimensions"),
              let width = osd["w"]?.number, let height = osd["h"]?.number, width > 0, height > 0 else { return false }
        return width != drawable.width || height != drawable.height
    }
    /// mpv's MoltenVK context sizes its swapchain only when the video output is
    /// configured, so after a rotation the picture stays at the old size in a corner.
    /// A momentary aspect change reconfigures the output on the next frame and keeps
    /// the decoder (reopening the output would drop VideoToolbox). While paused,
    /// redecode the shown frame so there is a next frame.
    /// One at a time: a second one would take the momentary aspect for the viewer's and put that back.
    private var reconfiguring = false
    private func reconfigureVideoOutput(_ engine: MPVEngine) async {
        if readsAgain || reconfiguring { return } // `soundIsReadAgain` sees to it, or the next look at the size.
        reconfiguring = true; defer { reconfiguring = false }
        let aspect = engine.string("video-aspect-override"), paused = engine.flag("pause")
        let refresh = { if paused { try? engine.command(["seek", String(engine.number("time-pos")), "absolute+exact"]) } }
        try? engine.set("video-aspect-override", aspect == "1.000000" ? "2" : "1"); refresh()
        // Restore only once a frame with the changed aspect has reached the VO;
        // a filter such as RIFE may need a few frames after a seek to output one.
        var waited = 0
        while waited < 30, outputMismatched(engine) { try? await Task.sleep(for: .milliseconds(50)); waited += 1 }
        try? engine.set("video-aspect-override", aspect); refresh()
    }
    @objc nonisolated private func routeChanged(_ note: Notification) {
        // The system says so on a thread of its own.
        let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
        guard reason == .oldDeviceUnavailable || reason == .newDeviceAvailable else { return }
        Task { @MainActor [weak self] in
            if reason == .oldDeviceUnavailable { _ = try? self?.dispatch("pause", []) }
            // Headphones or AirPlay connected/disconnected: the new route may carry
            // a different channel count.
            self?.renegotiateOutputChannels()
        }
    }
    private var routeTask: Task<Void, Never>?
    private func renegotiateOutputChannels() {
        guard active, let engine else { return }
        let session = AVAudioSession.sharedInstance(), channels = Int(engine.number("audio-out-params/channel-count"))
        try? session.setPreferredOutputNumberOfChannels(channels > 0 ? min(channels, session.maximumOutputNumberOfChannels) : session.maximumOutputNumberOfChannels)
        // RemoteIO has the channels of the route it was opened for. AVFoundation's
        // output goes on by itself, with every channel; opening it again would
        // lose the three seconds of sound that were decoded in advance.
        // One that is only about to open does so for the new route anyway.
        if engine.string("current-ao") == "audiounit" {
            let last = soundIsAllRead(engine); engine.closeSoundOutput()
            if last { engine.readSoundAgain() }
            return
        }
        // Should it stand still after all, a new one is better than silence.
        routeTask?.cancel()
        routeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            let before = engine.number("audio-pts")
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.active, self.engine === engine, !self.paused, !engine.flag("core-idle"), !engine.flag("seeking"),
                  before > 0, engine.number("audio-pts") == before else { return }     // 0: all the sound is decoded
            try? engine.command(["ao-reload"])
        }
    }
    #if DEBUG
    /// Validation builds only: the latest diagnostics in Caches for devicectl.
    private var diagnosticsWrittenAt = Date.distantPast
    private func writeValidationDiagnostics() {
        guard Date().timeIntervalSince(diagnosticsWrittenAt) >= 5, let data = try? JSONEncoder().encode(diagnostics()) else { return }
        diagnosticsWrittenAt = Date()
        try? data.write(to: URL.cachesDirectory.appending(path: "playback-diagnostics.json"), options: .atomic)
        appendValidationTimeline()
    }
    /// One line per 5 s for long-playback investigations (frame drops, RIFE
    /// inference time, thermal state, memory). Restarted for every media.
    private var timelineStarted = false
    private func appendValidationTimeline() {
        guard let engine else { return }
        let url = URL.cachesDirectory.appending(path: "playback-timeline.jsonl")
        if !timelineStarted || ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 2_000_000 {
            try? Data().write(to: url); timelineStarted = true
        }
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let footprint = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } } == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
        let rife = engine.json("vf-metadata/tigerest-rife")
        var line: [String: JSONValue] = [
            "uptime": .number(ProcessInfo.processInfo.systemUptime.rounded()), "position": .number(position.rounded()),
            "paused": .bool(paused), "speed": .number(rate), "thermal": .number(Double(ProcessInfo.processInfo.thermalState.rawValue)),
            "lowPower": .bool(ProcessInfo.processInfo.isLowPowerModeEnabled), "memoryMB": .number(footprint.rounded()),
            "brightness": .number(brightness), "ao": .string(engine.string("current-ao")),
        ]
        for key in ["frame-drop-count", "decoder-frame-drop-count", "vo-delayed-frame-count", "mistimed-frame-count",
                    "avsync", "total-avsync-change", "display-fps", "estimated-vf-fps", "container-fps", "demuxer-cache-duration"] {
            line[key] = .number(engine.number(key))
        }
        line["paused-for-cache"] = .bool(engine.flag("paused-for-cache"))
        // Timing keys exist because Debug defines TIGEREST_RIFE_TIMING; colorBackend
        // turns to "swscale" for the rest of the file once a Metal conversion fails.
        for key in ["status", "inferenceMs", "generated", "bypassed", "resets", "failures", "inputs", "outputs",
                    "colorBackend", "software_format", "downloadMs", "conversionMs", "conversionCPUMs",
                    "pipelineMs", "pipelinePeakMs", "pipeline_samples", "pipeline_over_budget",
                    "inputQueueFrames", "outputQueueFrames"] {
            if rife[key] != .null { line["rife." + key] = rife[key] }
        }
        guard var data = try? JSONEncoder().encode(JSONValue.object(line)), let handle = try? FileHandle(forWritingTo: url) else { return }
        data.append(0x0A); handle.seekToEndOfFile(); handle.write(data); try? handle.close()
    }
    #endif
    #if DEBUG
    private func resetValidationTimeline() { timelineStarted = false }
    #else
    private func resetValidationTimeline() {}
    #endif
    func diagnostics() -> JSONValue { .object(["nativeRife": engine?.json("vf-metadata/tigerest-rife") ?? .null, "nativeInterpolation": engine?.json("vf-metadata/" + NativeInterpolation.label) ?? .null,"qualityPreset": .string(qualitySelection.preset), "shaderPaths": engine?.json("glsl-shaders") ?? .array([]), "renderPasses": engine?.json("vo-passes") ?? .null, "brightness": .number(brightness), "systemVolume": .number(systemVolume.value), "version": .string(engine?.string("mpv-version") ?? ""), "renderBackend": .string("Metal / Vulkan (MoltenVK)"), "currentVo": .string(engine?.string("current-vo") ?? ""), "outputFits": .bool(engine.map { !outputMismatched($0) } ?? false), "audioOutput": .object(["driver": .string(engine?.string("current-ao") ?? ""), "sampleRate": .number(engine?.number("audio-out-params/samplerate") ?? 0), "normalizeDownmix": .bool(engine?.flag("audio-normalize-downmix") ?? false), "channels": .string(engine?.string("audio-out-params/channels") ?? ""), "sourceChannels": .string(engine?.string("audio-params/channels") ?? ""), "sessionOutputChannels": .number(Double(AVAudioSession.sharedInstance().outputNumberOfChannels)), "sessionMaximumOutputChannels": .number(Double(AVAudioSession.sharedInstance().maximumOutputNumberOfChannels)), "supportsMultichannel": .bool(AVAudioSession.sharedInstance().supportsMultichannelContent), "route": .array(AVAudioSession.sharedInstance().currentRoute.outputs.map { .object(["type": .string($0.portType.rawValue), "channels": .number(Double($0.channels?.count ?? 0)), "spatialAudio": .bool($0.isSpatialAudioEnabled)]) })]), "hwdec": .string(engine?.string("hwdec-current") ?? ""), "voDrops": .number(engine?.number("frame-drop-count") ?? 0), "decoderDrops": .number(engine?.number("decoder-frame-drop-count") ?? 0), "tracks": .array(tracks), "subtitleSettings": .object(Dictionary(uniqueKeysWithValues: ["sub-scale", "sub-border-size", "sub-align-x", "sub-pos", "sub-font", "sub-fonts-dir"].map { ($0, JSONValue.string(engine?.string($0) ?? "")) })), "videoParams": engine?.json("video-params") ?? .null, "videoOutParams": engine?.json("video-out-params") ?? .null, "edrHeadroom": .object(["current": .number(Double(surface.window?.screen.currentEDRHeadroom ?? 0)), "potential": .number(Double(surface.window?.screen.potentialEDRHeadroom ?? 0)), "brightness": .number(Double(surface.window?.screen.brightness ?? -1))]), "colorOutput": .object(Dictionary(uniqueKeysWithValues: ["target-colorspace-hint", "tone-mapping", "target-trc", "target-prim", "target-peak"].map { ($0, JSONValue.string(engine?.string($0) ?? "")) })), "sourceWidth": .number(engine?.number("video-params/w") ?? 0), "sourceHeight": .number(engine?.number("video-params/h") ?? 0), "accent": .string(accent.accent), "settingsApplications": .number(Double(settingsApplications))]) }
    func refreshAccent() {
        let next = AccentPalette(model.settings.get("appearance", "accent").string)
        if next != accent { accent = next }
    }
    /// Where the last jump goes, until it plays there. mpv never answers one that the stream refuses.
    private var goingTo: Double?
    private func jump(_ engine: MPVEngine, to seconds: Double) throws {
        try engine.command(["seek", String(seconds), "absolute+exact"]); goingTo = engine.flag("seekable") ? seconds : nil
    }
    func applySettings() throws {
        settingsApplications += 1
        refreshPictureInPicture()
        guard let engine else { return }
        // Read before anything is set: without a picture the clock follows the sound output, and once that is
        // another one it stands seconds ahead, or where the last jump went. No place is no jump.
        let place = goingTo ?? Double(engine.string("time-pos"))
        try engine.resetQuality()
        let settings = model.settings
        func text(_ section: String, _ key: String) -> String { let v = settings.get(section, key); return v.string ?? v.number.map(String.init(describing:)) ?? v.bool.map { $0 ? "yes" : "no" } ?? "" }
        let hardware = text("video", "hardwareDecoding")
        // Previous iPad and desktop defaults are unavailable to libass/CoreText fallback.
        let subtitleFont = text("subtitles", "font")
        let nativeSubtitleFont = ["PingFang SC", "Segoe UI"].contains(subtitleFont) ? "Source Han Sans SC" : subtitleFont
        // Request an HDR swapchain only where the screen can show EDR. Other
        // iPads keep libplacebo's tone mapping to SDR, as before 2.9.1.
        let screen = surface.window?.screen ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        let hdrDisplay = (screen?.potentialEDRHeadroom ?? 1) > 1
        #if NATIVE_VTFI
        let interpolating = nativeInterpolationFilter() != nil
        #else
        let interpolating = false
        #endif
        let decoder = NativeInterpolation.hardwareDecoding(hardware == "disabled" ? "no" : hardware == "copy" ? "videotoolbox-copy" : "videotoolbox", interpolating: interpolating)
        let mapping = ["hwdec": decoder, "demuxer-max-bytes": String(Int((settings.get("video", "cache").number ?? 100) * 1048576)), "demuxer-max-back-bytes": String(Int((settings.get("mpv", "demuxerMaxBackBytes").number ?? 50) * 1048576)), "video-sync": text("video", "sync_mode"), "alang": text("mpv", "audioLanguage"), "slang": text("mpv", "subtitleLanguage"), "cache-pause": text("mpv", "cachePause"), "deband": text("mpv", "deband"), "tone-mapping": text("mpv", "toneMapping"), "target-colorspace-hint": hdrDisplay ? text("mpv", "targetColorspaceHint") : "no", "deinterlace": text("video", "deinterlace"), "audio-delay": String((settings.get("video", "audio_delay.normal").number ?? 0) / 1000), "sub-font": nativeSubtitleFont, "sub-ass-override": text("subtitles", "ass_style_override")]
        let decoderChanged = loaded && mapping["hwdec"] != engine.string("hwdec")
        let channels = text("audio", "channels")
        #if NATIVE_ATMOS
        // Of 7.1.4 in a smaller layout mpv drops the two speakers above the back: such a choice during a film has it decoded to 5.1 again.
        if loaded, channels != "auto" { try engine.set("ad-lavc-atmos", "no") }
        #endif
        let output = { [engine.string("audio-channels"), engine.string("audio-normalize-downmix")] }, before = output()
        if decoderChanged { allowDecoderRestart(engine) }
        for (key, value) in mapping { try engine.setting(key, value.isEmpty ? nil : value) }
        try engine.setting("audio-channels", channels.isEmpty ? nil : channels)
        // Match PlayerComponent::setAudioConfiguration. The iOS FFmpeg build
        // omits dynaudnorm; an unsupported filter silently disables audio.
        try engine.set("audio-normalize-downmix", settings.get("audio", "normalize").bool == true ? "yes" : "no")
        // Another output starts with what is decoded next, 3.6 seconds on, and in the last seconds there is nothing left for it.
        if let place, decoderChanged || loaded && !readsAgain && before != output() { try jump(engine, to: place) }
        try applySubtitles()
        try applyAspect()
        try applyQuality()
        try applyAdvancedQuality()
    }

    /// The desktop's quality parameters (设置 → MPV), over the preset only
    /// while 「用下方高级参数覆盖当前档位」 is on, as on the desktop.
    private static let advancedQuality: [(String, String)] = [
        ("scale", "scale"), ("cscale", "cscale"), ("dscale", "dscale"), ("interpolation", "interpolation"), ("tscale", "tscale"),
        ("deband", "deband"), ("debandIterations", "deband-iterations"), ("debandThreshold", "deband-threshold"),
        ("debandRange", "deband-range"), ("debandGrain", "deband-grain"), ("sigmoidUpscaling", "sigmoid-upscaling"),
        ("correctDownscaling", "correct-downscaling"), ("scaleAntiring", "scale-antiring"), ("cscaleAntiring", "cscale-antiring"),
        ("toneMapping", "tone-mapping"), ("gamutMappingMode", "gamut-mapping-mode"), ("hdrComputePeak", "hdr-compute-peak"),
        ("ditherDepth", "dither-depth"), ("blendSubtitles", "blend-subtitles")]
    private func applyAdvancedQuality() throws {
        guard let engine, model.settings.get("mpv", "advancedProfileOverrides").bool == true else { return }
        for (key, option) in Self.advancedQuality {
            let value = model.settings.get("mpv", key)
            // Whole numbers without a fraction: deband-iterations is an integer option.
            let text = value.bool.map { $0 ? "yes" : "no" }
                ?? value.number.map { $0 == $0.rounded() ? String(Int($0)) : String($0) }
                ?? value.string ?? ""
            if !text.isEmpty { try engine.qualitySetting(option, text) }
        }
    }

    private func applySubtitles() throws {
        guard let engine else { return }
        func value(_ key: String) -> JSONValue { model.settings.get("subtitles", key) }
        let size = value("size").number ?? -1, border = value("border_size").number ?? -1
        let enlarged = pictureInPictureSubtitleScale
        try engine.setting("sub-scale", size >= 0 || enlarged != 1 ? String((size >= 0 ? size / 32 : 1) * enlarged) : nil)
        try engine.setting("sub-border-size", border >= 0 ? String(border) : nil)
        try engine.setting("sub-ass-style-overrides", value("ass_scale_border_and_shadow").bool == true ? "ScaledBorderAndShadow=yes" : "ScaledBorderAndShadow=no")
        for (key, property) in [("color", "sub-color"), ("border_color", "sub-border-color")] {
            let color = value(key).string ?? ""
            try engine.setting(property, color.isEmpty ? nil : color)
        }
        let color = value("background_color").string ?? "", alpha = value("background_transparency").string ?? ""
        try engine.setting("sub-back-color", !color.isEmpty && !alpha.isEmpty ? "#" + alpha + color.dropFirst() : nil)
        try engine.setting("sub-bold", value("bold").bool == true ? "yes" : "no")
        let placement = (value("placement").string ?? "").split(separator: ",")
        try engine.setting("sub-align-x", placement.count == 2 ? String(placement[0]) : nil)
        // A vertical position of its own goes before the one the placement implies (the desktop's rule).
        let vertical = value("vertical_position").number ?? -1
        try engine.setting("sub-pos", vertical >= 0 ? String(Int(min(vertical, 150))) : placement.count == 2 ? (placement[1] == "bottom" ? "100" : "10") : nil)
    }
    private func applyAspect() throws {
        guard let engine else { return }
        let mode = model.settings.get("video", "aspect").string ?? "normal"
        guard mode != "custom" else { return }
        let sourceAspect = engine.sourceAspect
        let force = mode == "force_4_3" ? "4:3" : (mode == "force_16_9" || (mode == "force_16_9_if_4_3" && abs(sourceAspect - 4 / 3) < 0.1) ? "16:9" : "no")
        try engine.set("video-unscaled", mode == "noscaling" ? "yes" : "no")
        try engine.set("video-aspect-override", force)
        try engine.set("keepaspect", mode == "stretch" ? "no" : "yes")
        try engine.set("panscan", mode == "zoom" ? "1" : "0")
    }
}
