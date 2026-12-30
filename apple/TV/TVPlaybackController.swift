import SwiftUI
import AVFoundation
import AppleCore

/// A playback generation owns its engine, timer and server-report sequence.
@MainActor final class TVPlaybackController: ObservableObject, DanmakuPlaybackState {
    var onStopped: ((JSONValue, Double, Double) -> Void)?
    var onStopReported: ((JSONValue, EmbyClient) -> Void)?
    var onAutoNext: (@MainActor (UUID) async -> Void)?
    /// Whether the viewer has asked for another episode that is still being prepared.
    var successorAsked: (() -> Bool)?
    /// Whether an episode follows this one.
    var hasSuccessor: (() -> Bool)?
    var autoNext: Bool { settings.value("video.autoNextEpisode") == "yes" && !offers.dismissed }
    /// The card with the next episode, near the end of one.
    @Published private(set) var offer: NextOffer.Card?
    private var offers = NextOffer(), credits: Double?
    @Published private(set) var advancing = false
    private var advanceTask: Task<Void, Never>?
    let surface = MetalSurface(frame: .zero)
    let subtitles = TVSubtitleController()
    let settings: TVPlaybackSettings
    /// A message about this video's playback settings or interpolation, once per item.
    @Published private(set) var notice: String?
    private var nativeNoticeShown = "", nativePolledAt = 0.0
    @Published private(set) var active = false
    @Published private(set) var paused = false
    @Published private(set) var buffering = false
    @Published private(set) var position = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var title = ""
    @Published var error: String?
    /// The black a film starts from; the player is on the screen for as long as it is `shown`.
    @Published private(set) var curtain = StartCurtain()
    /// What is waited for, in words. While a film starts there is always something.
    @Published private(set) var waiting: PlaybackWait.Words?
    /// A message over the picture, for some seconds.
    @Published private(set) var message: String?
    private var messageUntil = 0.0
    private var wait = PlaybackWait(), speed = TransferSpeed()
    /// The film asked for while the server is still asked about it, and how to take that back.
    private struct Expected { let id: UUID; let cancel: () -> Void; let resumes: Bool }
    private var expected: Expected?
    /// The first picture of this film has been on the screen.
    private var pictured = false
    private var movedAt = 0.0, movedTo = 0.0
    private var subtitleAskedAt: Double?, subtitleError: String?
    var engine: MPVEngine?
    @Published private(set) var danmaku: DanmakuRepository?
    private var danmakuHost: TVDanmakuHost?
    @Published private(set) var qualityPreset = "native"
    @Published private(set) var qualityMessage = ""
    private(set) var effectiveQualityPreset = "native"
    private var frameStability = TVFrameStability()
    private(set) var danmakuEpoch: UInt64 = 0
    /// Where the diagnostics keep what the player tells, and what the picture goes to.
    var log: (_ level: String, _ line: String) -> Void = { _, _ in }
    var screen: () -> String = { "" }
    private lazy var notes = PlaybackNotes(read: { [weak self] in self?.engine?.string($0) }, write: { [weak self] in self?.log($0, $1) })
    /// The film that broke off by itself, for 重试 and 上报问题 beside the reason.
    @Published private(set) var failed: FaultSubject?
    /// The picture's shape for this film, 画面比例.
    @Published private(set) var aspect = "normal"
    /// Where the remote's left and right have got to; the film jumps there once they have rested.
    @Published private(set) var seekTarget: Double?
    /// The film was told to go there. Until its clock says so the line stands at the new place already.
    private var goingTo: (place: Double, since: Double)?
    /// The film has run out under a key that goes back: it is not over before the key has been let go.
    private var ranOut = false, pausedBefore = false
    /// A resume place the stream refuses: the clock runs on from the beginning, and this counts how often it did.
    private var ranFromStart = 0
    private var gesture = SeekGesture()
    private var keys: Task<Void, Never>?
    private var keyDown = false
    /// Paused while the viewer writes a report about it; it goes on by itself afterwards.
    private var held = false
    @Published private(set) var rate = 1.0
    /// Sound, speed and shape as chosen by hand; `subtitles` keeps its own.
    private var wishes = TVPlaybackWishes(), soundWished = false
    @Published private(set) var audioTracks: [TVAudioTrack] = []
    @Published private(set) var audioDelayMS = 0
    @Published private(set) var mediaError: String?
    @Published private(set) var pendingAudioID: Int?
    @Published private(set) var chapters: [TVChapter] = []
    @Published private(set) var introOffered = false
    private var audioSnapshot: [JSONValue] = []
    private var audioDeadline = 0.0
    private var intro = IntroSkip()
    private var introTask: Task<Void, Never>?
    private let fixtureIntro: Bool, fixtureDanmaku: Bool
    private var waitingForResume = false, resumeAskedAt = 0.0
    private var routeObserver: NSObjectProtocol?
    private var mappingTask: Task<Void, Never>?
    private var timer: Timer?
    private var playback: EmbyPlayback?
    private var client: EmbyClient?
    private var loaded = false
    private var reportTask: Task<Void, Never>?
    private var reporting = false
    private var lastReport = 0.0
    private let probeEnabled: Bool
    private let fixtureMode: Bool
    private var lastProbe = 0.0
    private var generation = UUID()
    /// Episode requests capture this token before awaiting the server. Leaving
    /// playback or replacing an engine invalidates late responses.
    var playbackGeneration: UUID { generation }
    private var watchdog = PlaybackWatchdog()
    /// A slow server is waited for this long. One that sends nothing at all ends sooner: mpv gives up after 60 seconds without data.
    private var openingUntil = 0.0
    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        probeEnabled = arguments.contains("--tv-playback-probe")
        fixtureMode = arguments.contains("--tv-fixture")
        fixtureIntro = arguments.contains("--tv-fixture-intro")
        fixtureDanmaku = arguments.contains("--tv-fixture-danmaku")
        settings = TVPlaybackSettings(fixtureMode: fixtureMode)
        if !fixtureMode {
            let saved = UserDefaults.standard.string(forKey: "tv.qualityPreset") ?? "native"
            qualityPreset = ["tigerest-default", "tv-balanced"].contains(saved) ? saved : "native"
        }
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            // AirPods or an HDMI receiver connected/disconnected: the new route may
            // carry a different channel count; let mpv reopen its output for it.
            guard reason == AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue ||
                  reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            Task { @MainActor in self?.renegotiateOutputChannels() }
        }
    }
    deinit {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }
    private func renegotiateOutputChannels() {
        guard active, let engine else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setPreferredOutputNumberOfChannels(session.maximumOutputNumberOfChannels)
        engine.reopenSoundOutput()
    }

    private var clock: Double { ProcessInfo.processInfo.systemUptime }

    /// Play was pressed: black falls at once, and the server is asked meanwhile.
    /// `cancel` runs when the viewer leaves before it has answered. An episode
    /// asked for from the player holds the one before it, which goes on if
    /// nothing comes of it.
    func expect(cancel: @escaping () -> Void) -> UUID {
        let id = UUID(), resumes = expected?.resumes ?? (active && !advancing && !paused)
        if active, !advancing, resumes { try? engine?.set("pause", "yes") }
        expected = Expected(id: id, cancel: cancel, resumes: resumes); speed = TransferSpeed()
        error = nil; failed = nil
        fallToBlack()
        return id
    }
    /// The answer has come and is no film, or nobody waits for it any more. Nothing when the film has begun.
    func endExpecting(_ id: UUID) {
        guard expected?.id == id else { return }
        forgetExpected()
    }
    private func forgetExpected() {
        guard let gone = expected else { return }
        expected = nil
        guard active else { timer?.invalidate(); timer = nil; leaveScreen(); return }
        if !advancing, gone.resumes { try? engine?.set("pause", "no") }
        look(now: clock)
    }
    /// The player comes and goes without the system's transition: the black is the transition.
    private func turnCurtain(_ change: (inout StartCurtain) -> Void) {
        var next = curtain; change(&next)
        guard next != curtain else { return }
        var instantly = Transaction(); instantly.disablesAnimations = true
        withTransaction(instantly) { curtain = next }
    }
    private func fallToBlack() {
        leaving?.cancel(); leaving = nil
        turnCurtain { $0.fall(now: clock) }
        message = nil; subtitleAskedAt = nil
        look(now: clock)
        run()
    }
    private func run() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    private var leaving: Task<Void, Never>?
    /// The page comes back out of the black, and then the player is gone.
    private func leaveScreen() {
        turnCurtain { $0.leave(now: clock) }
        waiting = nil; message = nil
        // This wait is over: the clock that would say so may have stopped, and the next start begins a wait of its own.
        _ = wait.look(now: clock, at: nil)
        guard curtain.shown, leaving == nil else { return }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(StartCurtain.leaving))
            guard !Task.isCancelled, let self else { return }
            self.leaving = nil
            // Whatever the clocks say of these 200 ms.
            self.turnCurtain { $0.look(now: .greatestFiniteMagnitude, starting: false, alive: false) }
        }
    }

    func say(_ text: String, seconds: Double = 5) { message = text; messageUntil = clock + seconds }

    /// What keeps the picture from the screen, or from going on.
    private func step(now: Double) -> PlaybackWait.Step? {
        if expected != nil { return .server }
        if advancing { return .next }
        guard active, let engine else { return nil }
        if !loaded { return .file }
        if waitingForResume { return .place }
        if !pictured { return .picture }
        // A jump is waited for in a pause as well.
        if engine.flag("seeking") { return .jump }
        if paused { return nil }
        return engine.flag("paused-for-cache") || now - movedAt >= PlaybackWait.still ? .data : nil
    }
    private func look(now: Double) {
        let step = step(now: now), starting = step?.opens == true || step == .next
        turnCurtain { $0.look(now: now, starting: starting, alive: active || expected != nil) }
        if !curtain.shown { timer?.invalidate(); timer = nil }
        let start = playback?.startSeconds ?? 0
        var ahead: Double?, percent: Int?
        if step == .picture { ahead = engine.map { max(0, $0.number("demuxer-cache-duration")) } }
        if step == .data, engine?.flag("paused-for-cache") == true { percent = engine.flatMap { Int(exactly: $0.number("cache-buffering-state").rounded()) } }
        // While only the server is asked, whatever still comes belongs to the film before.
        let coming = step?.opens == true && step != .server ? speed.look(now: now, bytesPerSecond: engine?.number("cache-speed")) : nil
        let words = wait.look(now: now, at: curtain.stage == .leaving ? nil : step, place: start >= 1 ? Self.placeText(start) : nil,
                              percent: percent, dry: ahead.map { $0 < PlaybackWait.dry } ?? false, speed: coming)
        if waiting != words { waiting = words }
        if message != nil, now >= messageUntil { message = nil }
    }
    static func placeText(_ seconds: Double) -> String {
        let s = Int(min(1_000_000_000, max(0, seconds)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// A subtitle in a file of its own never holds up the film; that it is slow or does not come is said over the picture.
    private func tellOfSubtitles(now: Double) {
        if subtitles.isLoading {
            let since = subtitleAskedAt ?? now
            subtitleAskedAt = since
            if now - since >= 2, message == nil || message == Self.subtitleComing { message = Self.subtitleComing; messageUntil = now + 1 }
        } else {
            subtitleAskedAt = nil
            if message == Self.subtitleComing { message = nil }
        }
        if subtitleError != subtitles.error {
            subtitleError = subtitles.error
            if let subtitleError { say(subtitleError) }
        }
    }
    private static let subtitleComing = PlaybackWait.subtitleLoading

    func play(_ playback: EmbyPlayback, client: EmbyClient, session: EmbySession? = nil) throws {
        // The film that was expected is here; one that ran before ends now. The
        // player stays on the screen in between, unless this one fails.
        expected = nil
        stop(preservingPresentation: true)
        defer { if engine == nil { active = false; timer?.invalidate(); timer = nil; leaveScreen() } }
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .moviePlayback)
        // Without this every route reports two channels and mpv downmixes 5.1/7.1;
        // with it AirPods get multichannel audio for the system to spatialize.
        try? audio.setSupportsMultichannelContent(true)
        try audio.setActive(true)
        try? audio.setPreferredOutputNumberOfChannels(audio.maximumOutputNumberOfChannels)
        let next: MPVEngine
        do { next = try MPVEngine(layer: surface.metal) }
        catch { try? audio.setActive(false); throw error }
        let work = playback.item["SeriesId"].string ?? playback.item["Id"].string ?? ""
        if work.isEmpty || wishes.work != work { forgetWishes(); wishes.work = work }
        do {
            if !playback.headers.isEmpty {
                let headers = try playback.headers.map { key, value -> String in
                    guard !key.contains(where: { $0 == "\r" || $0 == "\n" || $0 == ":" }),
                          !value.contains(where: { $0 == "\r" || $0 == "\n" }) else { throw CoreError.invalidRequest }
                    return key + ": " + value
                }
                try next.set("http-header-fields", headers.joined(separator: ","))
            }
            do {
                try applyQuality(qualityPreset, to: next)
                effectiveQualityPreset = qualityPreset
                qualityMessage = Self.qualityDescription(qualityPreset)
            } catch {
                guard qualityPreset != "native" else { throw error }
                // Resetting alone returns to shared high-quality defaults. The
                // TV native baseline must also be applied before claiming it.
                try applyQuality("native", to: next)
                qualityPreset = "native"
                effectiveQualityPreset = "native"
                qualityMessage = "增强滤镜未能启用，当前使用原生画质。"
            }
            subtitles.begin(playback: playback, engine: next)
            // The settings replace the subtitle controller's television defaults.
            var refused = settings.apply(to: next)
            if let filter = settings.interpolationFilter {
                do { try next.command(["vf", "add", filter]) } catch { refused.append("vf") }
            }
            notice = refused.isEmpty ? nil : "部分播放设置未能应用，已保持默认：" + refused.joined(separator: "、")
            try next.command(["loadfile", playback.url.absoluteString, "replace"])
        } catch { subtitles.reset(); next.close(); try? audio.setActive(false); throw error }
        self.engine = next; self.playback = playback; self.client = client
        generation = UUID(); loaded = false; reporting = false; reportTask = nil
        lastProbe = 0; nativeNoticeShown = ""; nativePolledAt = 0
        frameStability = TVFrameStability()
        goingTo = nil; ranOut = false; ranFromStart = 0
        position = 0; duration = 0; paused = false; buffering = true; error = nil; failed = nil; held = false
        aspect = wishes.aspect ?? settings.value("video.aspect"); soundWished = false
        let source = playback.item["MediaSources"].array?.first { $0["Id"].string == playback.mediaSourceID } ?? .null
        offers = NextOffer(); offer = nil; credits = NextOffer.credits(playback.chapters ?? source["Chapters"].array ?? playback.item["Chapters"].array)
        notes.file(source, subtitle: playback.defaultSubtitleStreamIndex.map { $0 < 0 ? "none" : "stream \($0)" } ?? "the player's choice", screen: screen())
        pictured = false; movedAt = 0; movedTo = 0; speed = TransferSpeed(); subtitleError = nil
        let season = playback.item["ParentIndexNumber"].number, episode = playback.item["IndexNumber"].number
        let label = season.map { $0.isFinite && (0...9999).contains($0) } == true && episode.map { $0.isFinite && (0...9999).contains($0) } == true ? String(format: "S%02dE%02d · ", Int(season!), Int(episode!)) : ""
        title = label + (EmbyHomeData.displayName(playback.item) ?? "正在播放")
        watchdog = PlaybackWatchdog(); active = true; openingUntil = ProcessInfo.processInfo.systemUptime + 360
        loadIntro(playback, client: client)
        danmakuEpoch &+= 1
        if let session, !isLocalFixture(playback) {
            let host = TVDanmakuHost(session: session)
            danmakuHost = host; dressDanmaku()
            let repository = DanmakuRepository(host: host)
            danmaku = repository
            repository.autoMatch(playback.item, mediaURL: playback.url)
            mappingTask = Task { [weak self, weak host] in
                let headers = try? await CommunityClient(emby: session).mappingHeaders()
                guard !Task.isCancelled, self?.danmaku === repository else { return }
                host?.mappingHeaders = headers ?? [:]
            }
        }
        if fixtureDanmaku, isLocalFixture(playback) {
            let fixture = DanmakuRepository.fixture(playback.item)
            danmaku = fixture.0; danmakuHost = fixture.1; dressDanmaku()
        }
        UIApplication.shared.isIdleTimerDisabled = true
        fallToBlack()
    }
    /// How the comments look, from the settings; the overlay draws its next frame by it.
    private func dressDanmaku() { for (key, value) in settings.danmaku { try? danmakuHost?.setSetting("danmaku", key, value) } }
    func setDanmakuLook(_ key: String, _ value: String) { settings.set(key, value); dressDanmaku() }
    /// Kept, and seen in the film that plays.
    func setSubtitleSize(_ value: String) { settings.set("subtitles.size", value); try? engine?.set("sub-scale", settings.subtitleScale) }
    /// Places worth finding on the line of the film: its chapters, the opening and the ending.
    var marks: [Double] {
        guard duration > 0 else { return [] }
        var kept: [Double] = []
        for place in (chapters.map(\.start) + (intro.span.map { [$0.lowerBound, $0.upperBound] } ?? []) + [credits].compactMap { $0 }).sorted()
        where place > duration * 0.005 && place < duration * 0.995 && place - (kept.last ?? -.infinity) > duration * 0.004 { kept.append(place) }
        return kept
    }
    func tick(now: Double = ProcessInfo.processInfo.systemUptime) {
        // Last, whichever way this ends: black never outlives what it waits for.
        defer { look(now: now) }
        guard let engine, active, !advancing else { return }
        var restarted = false, restoringPosition = false
        for event in engine.events() {
            switch event {
            case .loaded:
                loaded = true
                if let wish = wishes.rate { try? engine.set("speed", String(wish)) }
                if let actual = Double(engine.string("speed")), TVPlaybackSettings.rates.contains(actual) { rate = actual }
                subtitles.fileLoaded()
                chapters = TVChapter.read(engine.json("chapter-list"), generation: generation)
                refreshAudioDelay()
                try? settings.applyAspect(to: engine, mode: aspect)
                if let start = playback?.startSeconds, start > 0 {
                    do {
                        try engine.command(["seek", String(start), "absolute+exact"])
                        position = start; restoringPosition = true; waitingForResume = true; resumeAskedAt = now
                    }
                    catch { self.error = "续播位置未能恢复" }
                }
                sendReport(.start)
            case .ended: reachedEnd(); return
            case .failed: breakOff("无法播放此媒体，请检查服务器连接后重试。"); return
            case .restarted: restarted = true; watchdog = PlaybackWatchdog(); danmakuEpoch &+= 1; frameStability.interrupt()
            }
        }
        let clock = Double(engine.string("time-pos")).flatMap { $0.isFinite && $0 >= 0 ? safeTime($0) : nil }
        let seeking = engine.flag("seeking")
        // The word that comes with the file itself is not from the jump to the old place.
        let arrived = restarted && !restoringPosition && !seeking
        if let clock, !restoringPosition {
            // MPV never answers a seek the stream refuses, so the wait has an end.
            if waitingForResume, !seeking, clock != movedTo { ranFromStart += 1; movedTo = clock }
            if arrived || clock >= (playback?.startSeconds ?? 0) - 0.5 || ranFromStart > 2 || now - resumeAskedAt > 5 { waitingForResume = false }
            if let going = goingTo, arrived || abs(clock - going.place) < 1 || !seeking && now - going.since > 1 { goingTo = nil }
            if !waitingForResume, goingTo == nil { position = clock }
        }
        if let clock, loaded, !waitingForResume {
            let ran = clock != movedTo && movedAt > 0
            if ran || movedAt == 0 || engine.flag("pause") || seeking { movedAt = now; movedTo = clock }
            // The player says so when the first picture is there; a clock that
            // runs says the same. A file without a picture has none to wait for.
            if !pictured, arrived || ran || !Self.hasPicture(engine) { pictured = true; movedAt = now; notes.picture(now: now, steps: wait.steps(now: now), screen: screen()) }
        }
        if let value = Double(engine.string("duration")), value.isFinite, value > 0 { duration = safeTime(value) }
        // Run out under a key that goes back, or before the jump back has begun: the film waits for that, and has stopped by itself.
        let atEnd = loaded && engine.flag("eof-reached")
        let turnsBack = atEnd && (seekTarget ?? goingTo?.place).map { duration > 0 && $0 < duration - 1 } == true
        if turnsBack, !ranOut { pausedBefore = paused }
        ranOut = turnsBack
        paused = turnsBack ? pausedBefore : engine.flag("pause"); buffering = !loaded || engine.flag("paused-for-cache")
        if atEnd, !turnsBack { reachedEnd(); return }
        if loaded {
            let tracks = engine.json("track-list").array ?? []
            subtitles.update(tracks: tracks)
            if !curtain.black { tellOfSubtitles(now: now) }
            refreshAudio(tracks, now: now)
            pollNativeInterpolation(engine, now: now)
            notes.tick(now: now, paused: paused)
            notes.waiting(now: now, !paused && engine.flag("paused-for-cache"), place: position)
            let playingTime = waitingForResume || engine.flag("seeking") || engine.string("seekable") == "no" ? nil : clock
            let target = restarted ? intro.restarted(playingTime) : intro.decide(playingTime)
            if introOffered != intro.button { introOffered = intro.button }
            if let target { seekPastIntro(target) }
            lookForOffer()
        }
        stabilizeQuality(now: now)
        guard active else { return }
        if probeEnabled, loaded, now - lastProbe >= 10 {
            lastProbe = now
            if let data = try? JSONEncoder().encode(playbackProbe()) {
                try? data.write(to: URL.cachesDirectory.appending(path: "tv-playback-probe.json"), options: .atomic)
            }
        }
        #if DEBUG
        if loaded, now - lastAudioTrace >= 5 { lastAudioTrace = now; writeAudioTrace(engine) }
        #endif
        // As on iPhone: the 30 seconds begin once the file is open.
        if !loaded, !paused, now >= openingUntil { breakOff("视频一直没有打开，请检查网络和服务器后重试。"); return }
        if watchdog.stalled(position: position, now: now, paused: paused, opening: !loaded) {
            breakOff("播放长时间没有进展，请检查网络后重试。"); return
        }
        if loaded && now - lastReport >= 10 { sendReport(.progress) }
    }
    private static func hasPicture(_ engine: MPVEngine) -> Bool {
        guard let tracks = engine.json("track-list").array, !tracks.isEmpty else { return true }
        return tracks.contains { $0["type"].string == "video" }
    }
    /// Once a second: why the native filter keeps the video's frames, told once per item.
    private func pollNativeInterpolation(_ engine: MPVEngine, now: Double) {
        guard settings.interpolationFilter != nil, now - nativePolledAt >= 1 else { return }
        nativePolledAt = now
        guard let status = engine.json("vf-metadata/" + NativeInterpolation.label)["status"].string, status != nativeNoticeShown else { return }
        nativeNoticeShown = status
        if let message = NativeInterpolation.notice(status: status, fellBack: false) { notice = message }
    }
    private static let reportFailed = "观看进度暂时未能同步到服务器"
    private func sendReport(_ event: EmbyPlaybackEvent) {
        // Before the file is open the position is 0, and the server would take that for the place left at.
        guard let client, let playback, loaded, !reporting, !isLocalFixture(playback) else { return }
        reporting = true; lastReport = ProcessInfo.processInfo.systemUptime
        let id = generation, position = position, paused = paused, rate = rate
        reportTask = Task { [weak self] in
            do {
                try await client.report(event, playback: playback, position: position, paused: paused, rate: rate)
                if self?.generation == id, self?.error == Self.reportFailed { self?.error = nil }
            } catch { if self?.generation == id { self?.error = Self.reportFailed } }
            if self?.generation == id { self?.reporting = false }
        }
    }
    func togglePause() {
        guard let engine else { return }
        do { try engine.set("pause", paused ? "no" : "yes"); paused.toggle(); sendReport(.progress) }
        catch { self.error = "暂停状态未能切换" }
    }
    /// Left or right goes down. While it stays down the steps repeat, and grow.
    func pressSeek(forward: Bool) {
        guard active, loaded, engine != nil, curtain.stage == .film, !advancing else { return }
        keyDown = true
        seekTarget = gesture.press(forward: forward, from: position, duration: duration, now: clock)
        keys?.cancel()
        keys = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(SeekGesture.every))
                guard !Task.isCancelled, let self, self.followKey(forward: forward, now: self.clock) else { return }
            }
        }
    }
    func releaseSeek() { keyDown = false; gesture.release(now: clock) }
    /// A press that has no length: a swipe, or a button of the control bar.
    func stepSeek(forward: Bool) { pressSeek(forward: forward); releaseSeek() }
    func cancelSeek() { keys?.cancel(); keys = nil; keyDown = false; gesture.cancel(); if seekTarget != nil { seekTarget = nil } }
    /// Goes to the place at once.
    func finishSeek() { guard let target = seekTarget else { return }; cancelSeek(); seek(to: target) }
    /// False once there is nothing more to follow.
    func followKey(forward: Bool, now: Double) -> Bool {
        guard active, loaded, seekTarget != nil else { cancelSeek(); return false }
        if keyDown { seekTarget = gesture.press(forward: forward, repeats: true, from: position, duration: duration, now: now); return true }
        guard let target = gesture.due(now: now) else { return true }
        seekTarget = nil; keys = nil
        seek(to: target)
        return false
    }
    func seek(by seconds: Double) {
        guard seconds.isFinite else { return }
        let target = min(duration > 0 ? duration : .greatestFiniteMagnitude, max(0, position + seconds))
        seek(to: target)
    }
    private func seek(to target: Double) {
        guard let engine else { return }
        do {
            try engine.command(["seek", String(target), "absolute+exact"]); watchdog = PlaybackWatchdog(); danmakuEpoch &+= 1; frameStability.interrupt()
            position = safeTime(target); goingTo = (position, clock)
            if ranOut, !pausedBefore { try engine.set("pause", "no") }
        }
        catch { self.error = "未能跳转播放位置" }
    }

    private func loadIntro(_ playback: EmbyPlayback, client: EmbyClient) {
        if isLocalFixture(playback) {
            if fixtureIntro {
                _ = intro.set(.object(["start": .number(0), "end": .number(25), "auto": .bool(false)]), time: nil)
            }
            return
        }
        guard !playback.url.isFileURL else { return }
        let id = generation
        introTask = Task { [weak self] in
            guard let marker = try? await client.introSkip(for: playback), !Task.isCancelled,
                  let self, self.generation == id else { return }
            // Wait for the next real position. The initial 0 might still be
            // waiting for the resume seek and must never cause an auto skip.
            _ = self.intro.set(marker, time: nil)
        }
    }

    private func lookForOffer() {
        let card = waitingForResume ? nil : offers.look(position: position, duration: duration, credits: credits, rate: rate, hasNext: hasSuccessor?() == true, automatic: autoNext)
        if offer != card { offer = card }
    }
    /// The card is sent away, and the next episode does not follow by itself either.
    func declineOffer() { offers.dismiss(); offer = nil }

    func skipIntro() {
        guard active, loaded, !advancing, introOffered, let engine, !engine.flag("seeking") else { return }
        // The last clock tick can still be inside the intro after a remote seek.
        let target = intro.decide(Double(engine.string("time-pos"))) ?? intro.skip()
        introOffered = intro.button
        if let target { seekPastIntro(target) }
    }

    private func seekPastIntro(_ seconds: Double) {
        guard duration <= 0 || seconds < duration else { intro.clear(); return }
        seek(to: seconds)
    }

    private func refreshAudio(_ tracks: [JSONValue], now: Double) {
        let snapshot = tracks.prefix(512).filter { $0["type"].string == "audio" }
        if audioSnapshot != snapshot {
            audioSnapshot = snapshot
            audioTracks = TVAudioTrack.read(snapshot, generation: generation)
        }
        if !soundWished, !audioTracks.isEmpty {
            soundWished = true
            if let track = wishes.find(audioTracks), !track.selected { apply(track) }
        }
        guard let pendingAudioID else { return }
        if audioTracks.contains(where: { $0.id == pendingAudioID && $0.selected }) {
            self.pendingAudioID = nil
            danmakuEpoch &+= 1
        } else if now >= audioDeadline || !audioTracks.contains(where: { $0.id == pendingAudioID }) {
            self.pendingAudioID = nil
            mediaError = "未能切换到所选音轨，请重试。"
        }
    }

    func selectAudio(_ track: TVAudioTrack) {
        guard engine != nil, loaded, track.generation == generation, audioTracks.contains(track) else { return }
        wishes.audio = (track.title, track.language)
        apply(track)
    }
    private func apply(_ track: TVAudioTrack) {
        guard let engine else { return }
        do {
            try engine.set("aid", String(track.id))
            pendingAudioID = track.id
            audioDeadline = ProcessInfo.processInfo.systemUptime + 5
            mediaError = nil
        } catch { pendingAudioID = nil; mediaError = "播放器未能切换音轨。" }
    }

    func selectRate(_ value: Double) {
        guard loaded, let engine, TVPlaybackSettings.rates.contains(value) else { return }
        do {
            try engine.set("speed", String(value))
            guard let actual = Double(engine.string("speed")), abs(actual - value) < 0.001 else { throw CoreError.invalidSetting }
            rate = value; wishes.rate = value; mediaError = nil
            danmakuEpoch &+= 1
            frameStability.interrupt()
            sendReport(.progress)
        } catch { mediaError = "未能切换播放倍速。" }
    }

    @discardableResult private func refreshAudioDelay() -> Bool {
        guard let engine, let seconds = Double(engine.string("audio-delay")),
              let ms = Int(exactly: (seconds * 1000).rounded()), (-5000...5000).contains(ms) else { return false }
        audioDelayMS = ms
        return true
    }

    func setAudioDelay(milliseconds: Int) {
        guard loaded, let engine, (-5_000...5_000).contains(milliseconds) else { return }
        do {
            try engine.set("audio-delay", String(Double(milliseconds) / 1000))
            guard refreshAudioDelay(), audioDelayMS == milliseconds else { throw CoreError.invalidSetting }
            mediaError = nil
        } catch { mediaError = "未能调整声音时间。" }
    }

    func jump(to chapter: TVChapter) {
        guard loaded, chapter.generation == generation, chapters.contains(chapter),
              duration <= 0 || chapter.start < duration else { return }
        seek(to: chapter.start)
    }
    #if DEBUG
    /// Validation builds only: the current audio path in Caches for devicectl.
    private var lastAudioTrace = 0.0
    private func writeAudioTrace(_ engine: MPVEngine) {
        let session = AVAudioSession.sharedInstance()
        let trace: JSONValue = .object([
            "ao": .string(engine.string("current-ao")), "outChannels": .string(engine.string("audio-out-params/channels")),
            "sourceChannels": .string(engine.string("audio-params/channels")), "codec": .string(engine.string("audio-codec-name")),
            "sessionOutputChannels": .number(Double(session.outputNumberOfChannels)),
            "sessionMaximumOutputChannels": .number(Double(session.maximumOutputNumberOfChannels)),
            "supportsMultichannel": .bool(session.supportsMultichannelContent), "position": .number(position.rounded()),
            "route": .array(session.currentRoute.outputs.map { .object(["type": .string($0.portType.rawValue), "name": .string($0.portName), "channels": .number(Double($0.channels?.count ?? 0)), "spatialAudio": .bool($0.isSpatialAudioEnabled)]) }),
        ])
        if let data = try? JSONEncoder().encode(trace) { try? data.write(to: URL.cachesDirectory.appending(path: "tv-audio-trace.json"), options: .atomic) }
    }
    #endif
    private func safeTime(_ value: Double) -> Double { value.isFinite ? min(1_000_000_000, max(0, value)) : 0 }
    private func isLocalFixture(_ playback: EmbyPlayback) -> Bool {
        fixtureMode && playback.url.isFileURL
    }
    /// MPV may signal both EOF and end-file. Only natural completion can
    /// advance and the same generation may request a successor only once.
    private func reachedEnd() {
        // A network stream cut short reaches MPV's end of file as well. The
        // message's wider margin spares a file whose header promises too much,
        // and one that was read to its last byte has ended by itself.
        let whole = engine.map { PlaybackContract.readToTheEnd(position: Double($0.string("stream-pos")), size: Double($0.string("file-size"))) } == true
        let left = duration > 0 && !whole ? duration - position : 0
        guard left <= 10 else {
            if left > 60 { breakOff("视频提前结束了，可能是网络或服务器中断，重新打开可以接着看。") } else { stop() }
            return
        }
        // An episode the viewer has just asked for is waited for, too, when none follows by itself.
        guard loaded, playback?.item["Type"].string == "Episode",
              autoNext || successorAsked?() == true, let onAutoNext else { stop(); return }
        advancing = true; offer = nil
        // The next episode is a start like any other.
        fallToBlack()
        let id = generation
        advanceTask = Task { [weak self] in
            guard self?.generation == id, !Task.isCancelled else { return }
            await onAutoNext(id)
            // No playable neighbour, or a failed request. A successful handoff
            // has already replaced this generation and owns the presentation.
            if self?.generation == id { self?.stop() }
        }
    }
    func stop() {
        stop(preservingPresentation: false)
        forgetWishes()
    }
    private func forgetWishes() { wishes = TVPlaybackWishes(); subtitles.forgetWish() }
    /// The film ends though nobody asked for it.
    private func breakOff(_ reason: String) {
        let what = subject
        log("error", "Playback broke off: " + (loaded ? "at \(Int(position)) s" : "before the file was open"))
        // 重试 goes on with what was chosen.
        stop(preservingPresentation: false)
        error = reason; failed = what
    }
    /// What a report made now is about.
    var subject: FaultSubject {
        guard let playback else { return FaultSubject() }
        // Before the jump to where it was left has happened, that is the place.
        return FaultSubject(item: playback.item, position: loaded && !waitingForResume ? position : playback.startSeconds, sourceID: playback.mediaSourceID,
                            subtitle: subtitles.selectedID.map { $0.hasPrefix("emby.") ? Int($0.dropFirst("emby.".count)) : nil } ?? -1)
    }
    /// Everything as it is now, for the log of a report.
    func noteState() { if active, loaded { notes.state(screen: screen()) } }
    func hold() { if active, loaded, !paused { togglePause(); held = paused } }
    func release() { if held, active, paused { togglePause() }; held = false }
    func dismissError() { error = nil; failed = nil }
    /// 画面比例 for this film and the episodes that follow it; the next one opens with the one set in the settings.
    func selectAspect(_ mode: String) {
        guard loaded, let engine else { return }
        do { try settings.applyAspect(to: engine, mode: mode); aspect = mode; wishes.aspect = mode; mediaError = nil } catch { mediaError = "未能切换画面比例。" }
    }
    /// 播放信息: what plays, in words, as it is at the moment.
    var facts: [(title: String, text: String)] {
        guard let engine, let playback else { return [] }
        func text(_ property: String) -> String? { let value = engine.string(property); return value.isEmpty ? nil : value }
        func number(_ property: String) -> Double? { text(property).flatMap(Double.init).flatMap { $0.isFinite && $0 > 0 && $0 < 1e12 ? $0 : nil } }
        func whole(_ property: String) -> Int? { number(property).map { Int($0) } }
        func joined(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
        let source = playback.item["MediaSources"].array?.first { $0["Id"].string == playback.mediaSourceID } ?? .null
        let decoder = text("hwdec-current").flatMap { $0 == "no" ? nil : $0 }, range = ["pq": "HDR（PQ）", "hlg": "HDR（HLG）"][text("video-params/gamma") ?? ""] ?? "SDR"
        let picture = whole("video-params/w").map { "\($0) × \(whole("video-params/h") ?? 0)" }
        let rows: [(String, String)] = [
            ("画面", joined(picture, number("container-fps").map { String(format: "%.5g 帧/秒", $0) }, text("video-format")?.uppercased())),
            ("动态范围", picture == nil ? "" : range), ("解码", picture == nil ? "" : decoder.map { "硬件解码（\($0)）" } ?? "软件解码"),
            ("丢帧", "显示 \(whole("frame-drop-count") ?? 0) · 解码 \(whole("decoder-frame-drop-count") ?? 0)"),
            ("声音", joined(text("audio-codec-name")?.uppercased(), whole("audio-params/channel-count").map { "\($0) 声道" }, whole("audio-params/samplerate").map { "\($0) Hz" })),
            ("声音输出", joined(whole("audio-out-params/channel-count").map { "\($0) 声道" }, whole("audio-out-params/samplerate").map { "\($0) Hz" })),
            ("缓冲", "\(whole("demuxer-cache-duration") ?? 0) 秒"), ("画质", qualityMessage), ("电视输出", screen()),
            ("文件", joined(source["Container"].string?.uppercased(), source["Bitrate"].number.flatMap { $0 > 0 ? String(format: "%.1f Mbps", $0 / 1e6) : nil })),
        ]
        return rows.filter { !$0.1.isEmpty }.map { (title: $0.0, text: $0.1) }
    }
    /// The remote's Back while a film is on its way: an episode that has not
    /// begun is taken back, and the one before it goes on; else the player closes.
    func leave() {
        guard let expected, active, !advancing else { stop(); return }
        expected.cancel(); forgetExpected()
    }
    private func stop(preservingPresentation: Bool) {
        let wasActive = active
        if !preservingPresentation, let gone = expected { expected = nil; gone.cancel() }
        // A successful handoff runs inside advanceTask. It still has to load
        // the new episode's neighbours after replacing this engine.
        if !preservingPresentation { advanceTask?.cancel() }
        advanceTask = nil; advancing = false
        subtitles.reset()
        introTask?.cancel(); introTask = nil
        let resuming = waitingForResume
        intro.clear(); introOffered = false; waitingForResume = false; goingTo = nil; ranOut = false
        offer = nil
        pendingAudioID = nil; audioTracks = []; audioSnapshot = []; chapters = []; audioDelayMS = 0; mediaError = nil
        mappingTask?.cancel(); mappingTask = nil; danmaku?.clear(); danmaku = nil; danmakuHost = nil; danmakuEpoch &+= 1
        // Before the jump to where a video was left has happened the clock still stands at the beginning.
        if let engine, let final = Double(engine.string("time-pos")), final.isFinite, final >= 0,
           !resuming || final >= (playback?.startSeconds ?? 0) - 0.5 { position = safeTime(final) }
        cancelSeek()
        notes.end(steps: wait.steps(now: clock))
        timer?.invalidate(); timer = nil; engine?.close(); engine = nil
        messageUntil = 0; subtitleAskedAt = nil
        if wasActive, loaded, let playback, let client, !isLocalFixture(playback) {
            let prior = reportTask, position = position, paused = paused, rate = rate
            Task { [weak self] in
                await prior?.value
                try? await client.report(.stop, playback: playback, position: position, paused: paused, rate: rate)
                self?.onStopReported?(playback.item, client)
            }
        }
        if wasActive, loaded, let playback { onStopped?(playback.item, position, duration) }
        generation = UUID(); reportTask = nil; reporting = false
        playback = nil; client = nil; loaded = false; buffering = false; notice = nil
        rate = 1
        if !preservingPresentation { active = false; leaveScreen() }
        UIApplication.shared.isIdleTimerDisabled = false
        if wasActive { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    func selectQuality(_ preset: String) {
        guard ["native", "tv-balanced", "tigerest-default"].contains(preset) else { return }
        let old = effectiveQualityPreset
        do {
            if let engine { try applyQuality(preset, to: engine) }
            qualityPreset = preset
            effectiveQualityPreset = preset
            frameStability = TVFrameStability()
            if !fixtureMode { UserDefaults.standard.set(preset, forKey: "tv.qualityPreset") }
            qualityMessage = Self.qualityDescription(preset)
        } catch {
            guard let engine else { return }
            do {
                try applyQuality(old, to: engine)
                qualityMessage = "未能应用，已恢复上一画质设置。"
            } catch {
                do {
                    try applyQuality("native", to: engine); qualityPreset = "native"
                    effectiveQualityPreset = "native"
                    qualityMessage = "未能恢复上一画质，已切换原生画质。"
                } catch {
                    stop()
                    self.error = "画质设置未能恢复，请重新播放。"
                    qualityMessage = "画质设置未能恢复，请重新播放。"
                }
            }
        }
    }
    private func stabilizeQuality(now: Double) {
        guard loaded, qualityPreset == "tv-balanced", effectiveQualityPreset == "tv-balanced", let engine else { return }
        let fps = Double(engine.string("estimated-vf-fps"))
        // Sped up, an ordinary video asks for more frames than the output
        // shows. Those drops are not the filter's.
        if rate > 1, (fps ?? 24) < 48, (fps ?? 24) * rate >= 48 { frameStability.interrupt(); return }
        // The guard compares media progress with wall time. A deliberate 4×
        // rate must not be mistaken for a seek every 200 ms.
        guard let reason = frameStability.observe(now: now, position: position / rate,
                fps: fps,
                renderDrops: Double(engine.string("frame-drop-count")),
                decoderDrops: Double(engine.string("decoder-frame-drop-count")), paused: paused, buffering: buffering) else { return }
        do {
            try applyQuality("native", to: engine)
            effectiveQualityPreset = "native"
            qualityMessage = reason == .highFrameRate
                ? "本集帧率较高，已降低滤镜负载以保持流畅。"
                : "检测到持续掉帧，已降低本集滤镜负载以保持流畅。"
        } catch {
            do {
                try applyQuality("tv-balanced", to: engine)
                qualityMessage = "自动减负未能应用，已恢复轻量增强。"
            } catch {
                stop(); self.error = "画质设置未能恢复，请重新播放。"
                qualityMessage = "画质设置未能恢复，请重新播放。"
            }
        }
    }
    private static func qualityDescription(_ preset: String) -> String {
        switch preset {
        case "tv-balanced": return "已选择轻量增强"
        case "tigerest-default": return "已选择完整桌面滤镜"
        default: return "已选择原生画质"
        }
    }
    private func applyQuality(_ selection: String, to engine: MPVEngine) throws {
        // Validate the entire bundled chain before changing a running engine.
        let preset = selection == "native" ? nil : try TVQualityPreset.bundled(selection)
        let paths = try preset?.paths()
        try engine.resetQuality()
        if selection == "native" {
            // Keep full output resolution and color management. Explicitly
            // disable enhancement work instead of inheriting profile defaults.
            try engine.qualitySetting("glsl-shaders", "")
            for scaler in ["scale", "cscale", "dscale"] { try engine.qualitySetting(scaler, "bilinear") }
            for option in ["deband", "sigmoid-upscaling"] { try engine.qualitySetting(option, "no") }
            return
        }
        guard let preset, let paths else { return }
        for (name, value) in preset.options.sorted(by: { $0.key < $1.key }) { try engine.qualitySetting(name, value) }
        try engine.qualitySetting("glsl-shaders", paths.joined(separator: ":"))
    }

    /// Explicit probe mode writes this allowlist only; media metadata, request
    /// headers and URLs are never serialized. One atomic file replaces the last.
    func playbackProbe() -> JSONValue {
        guard let engine else { return .null }
        func number(_ key: String) -> JSONValue {
            guard let value = Double(engine.string(key)), value.isFinite else { return .null }
            return .number(max(0, value))
        }
        func description(_ value: String) -> String {
            String(value.prefix(512))
                .replacingOccurrences(of: #"(?i)\b[a-z][a-z0-9+.-]*://\S+"#, with: "[redacted]", options: .regularExpression)
                .replacingOccurrences(of: #"(?:/[^\s]+)+"#, with: "[path]", options: .regularExpression)
                .components(separatedBy: .controlCharacters).joined(separator: " ")
        }
        let passes = engine.json("vo-passes")
        let passDescriptions = Dictionary(uniqueKeysWithValues: ["fresh", "redraw"].map { kind in
            (kind, JSONValue.array((passes[kind].array ?? []).prefix(128).compactMap { pass in
                pass["desc"].string.map { .string(description($0)) }
            }))
        })
        let passTimings = Dictionary(uniqueKeysWithValues: ["fresh", "redraw"].map { kind in
            (kind, JSONValue.array((passes[kind].array ?? []).prefix(128).map { pass in
                .object(Dictionary(uniqueKeysWithValues: ["avg", "peak", "last"].map { field in
                    let value = pass[field].number
                    return (field, value.map { $0.isFinite && $0 >= 0 ? JSONValue.number($0) : .null } ?? .null)
                }))
            }))
        })
        return .object([
            "capturedAt": .string(ISO8601DateFormatter().string(from: Date())),
            "position": .number(position), "paused": .bool(paused), "buffering": .bool(buffering),
            "qualityPreset": .string(qualityPreset),
            "nativeInterpolation": engine.json("vf-metadata/" + NativeInterpolation.label),
            "playbackSettings": .object(settings.values.mapValues(JSONValue.string)),
            "effectiveQualityPreset": .string(effectiveQualityPreset),
            "estimated-vf-fps": number("estimated-vf-fps"),
            "display-fps": number("display-fps"), "estimated-display-fps": number("estimated-display-fps"),
            "processing": .object(Dictionary(uniqueKeysWithValues: ["deband", "sigmoid-upscaling", "dither", "video-sync", "hwdec-current", "interpolation"].map { ($0, .string(description(engine.string($0)))) })),
            "scalers": .object(Dictionary(uniqueKeysWithValues: ["scale", "cscale", "dscale"].map { ($0, .string(engine.string($0))) })),
            "drawableSize": .object(["width": .number(Double(surface.metal.drawableSize.width)), "height": .number(Double(surface.metal.drawableSize.height))]),
            "cache": .object(["seconds": number("demuxer-cache-duration"), "percent": number("cache-buffering-state")]),
            "videoParams": .object(["width": number("video-params/w"), "height": number("video-params/h"), "codec": .string(description(engine.string("video-codec")))]),
            "frame-drop-count": number("frame-drop-count"), "decoder-frame-drop-count": number("decoder-frame-drop-count"),
            "glsl-shaders": .array((engine.json("glsl-shaders").array ?? []).prefix(64).compactMap { value in
                value.string.map { .string(URL(fileURLWithPath: $0).lastPathComponent) }
            }),
            "vo-passes": .object(passDescriptions), "vo-pass-nanoseconds": .object(passTimings)
        ])
    }
}
