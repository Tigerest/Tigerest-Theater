#if NATIVE_PIP
import AVKit
import SwiftUI
import AppleCore

/// The layer the system's floating window shows, behind the player's picture.
final class PictureInPictureView: UIView {
    private final class Screen: UIView { override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self } }
    private var screen = Screen()
    var display: AVSampleBufferDisplayLayer { screen.layer as! AVSampleBufferDisplayLayer }
    override init(frame: CGRect) { super.init(frame: frame); renew() }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func renew() {
        screen.removeFromSuperview(); screen = Screen(frame: bounds)
        screen.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        display.videoGravity = .resizeAspect
        addSubview(screen)
    }
}
struct PictureInPictureSurface: UIViewRepresentable {
    let view: PictureInPictureView
    func makeUIView(context: Context) -> PictureInPictureView { view }
    func updateUIView(_ view: PictureInPictureView, context: Context) {}
}

/// Over the player while its picture is in the floating window.
struct PictureInPictureNotice: View {
    @ObservedObject var pictureInPicture: PictureInPicture
    var body: some View {
        if pictureInPicture.phase == .on {
            ZStack {
                Color.black
                VStack(spacing: 16) {
                    Image(systemName: "pip").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("正在小窗播放").font(.headline)
                    Button("回到播放器") { pictureInPicture.stop() }.buttonStyle(.borderedProminent).accessibilityIdentifier("pip.return")
                }
            }.accessibilityIdentifier("pip.notice")
        }
    }
}
struct PictureInPictureButton: View {
    @ObservedObject var pictureInPicture: PictureInPicture
    var body: some View {
        if pictureInPicture.offered, pictureInPicture.phase == .off {
            Button { pictureInPicture.start() } label: { Image(systemName: "pip.enter") }.accessibilityLabel("小窗播放").accessibilityIdentifier("pip.enter")
        }
    }
}

/// 小窗播放 (issue #46). mpv keeps its decoder, output and sound; only where its
/// frames go changes (NativePictureInPicture). The layer and the controller live
/// as long as the player, so the window stays open from one episode to the next.
@MainActor final class PictureInPicture: NSObject, ObservableObject {
    enum Phase: String { case off, starting, on, stopping }
    @Published private(set) var phase = Phase.off
    let view = PictureInPictureView()
    private unowned let player: PlaybackController
    private var controller: AVPictureInPictureController?
    private let timebase: CMTimebase
    private var shown = (position: -1.0, rate: -1.0, duration: -1.0)
    private(set) var events: [String] = []
    /// Keeps the layer fed behind the picture so that the system can start the
    /// window by itself when the app is left.
    var automatic = false { didSet { if automatic != oldValue { refresh() } } }
    private var requested = false, endTask: Task<Void, Never>?
    /// Subtitles fit a picture about 340 points wide; a smaller window enlarges them.
    private(set) var subtitleScale = 1.0
    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    /// Dolby Vision profile 5 has no ordinary picture underneath: only the
    /// player's GPU output turns it into colours the window could show.
    var offered: Bool {
        Self.supported && player.presented &&
            !player.tracks.contains { $0["type"].string == "video" && $0["selected"].bool == true && $0["dolby-vision-profile"].number == 5 }
    }

    init(player: PlaybackController) {
        self.player = player
        var made: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &made)
        timebase = made!
        super.init()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.display.controlTimebase = timebase
    }
    private func note(_ text: String) {
        events.append(String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + text)
        if events.count > 200 { events.removeFirst(50) }
        player.model.diagnostics.record("info", "Picture in picture: " + text)
    }
    private func prepare() {
        guard Self.supported else { return }
        if let controller {
            if controller.contentSource != nil { return }
            // Its content was taken away (see stop): a window opened again with
            // the same layer stays black, also with a new controller.
            view.renew(); view.display.controlTimebase = timebase; route()
        }
        let made = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: view.display, playbackDelegate: self))
        made.delegate = self
        controller = made
    }
    /// Where mpv's frames go now. Nothing is drawn with the GPU in the
    /// background: the system refuses the work and the output can be lost.
    private func route() {
        let both = UIApplication.shared.applicationState != .background
        let mode: UInt32
        switch phase {
        case .on: mode = TIGEREST_PIP_ONLY.rawValue
        case .starting, .stopping: mode = (both ? TIGEREST_PIP_BOTH : TIGEREST_PIP_ONLY).rawValue
        case .off: mode = (automatic && offered && both ? TIGEREST_PIP_BOTH : TIGEREST_PIP_OFF).rawValue
        }
        tigerest_pip_set_output(Unmanaged.passUnretained(view.display).toOpaque(), Int32(mode))
    }
    private func enter(_ next: Phase) {
        guard next != phase else { return }
        let wasOn = phase == .on
        phase = next; route()
        // Interpolated frames are lost on a small window, and RIFE needs the GPU.
        if next == .on { player.setPictureInPicture(true) } else if wasOn { player.setPictureInPicture(false) }
    }
    func start() {
        prepare()
        guard let controller, phase == .off, offered else { return }
        let before = tigerest_pip_get_stats(false).shown
        note("start requested"); requested = true; enter(.starting)
        Task { @MainActor in
            // The call does nothing until the layer shows a picture and the
            // system has taken note of it, a little after it says "possible".
            for attempt in 1...40 {
                try? await Task.sleep(for: .milliseconds(50))
                guard phase == .starting else { return }
                guard tigerest_pip_get_stats(false).shown > before, controller.isPictureInPicturePossible, attempt % 5 == 0 else { continue }
                note("start attempt \(attempt)"); controller.startPictureInPicture()
            }
            if phase == .starting { note("did not start"); requested = false; enter(.off) }
        }
    }
    func stop() {
        guard let controller, controller.isPictureInPictureActive else { return }
        // The system takes the stop call only from an app in front. Without its
        // content the window closes from the background too.
        if UIApplication.shared.applicationState == .background { note("content removed"); controller.contentSource = nil }
        else { controller.stopPictureInPicture() }
    }
    /// A video began or ended, or the automatic setting changed.
    func refresh() {
        if player.presented { endTask?.cancel(); if automatic { prepare() } }
        controller?.canStartPictureInPictureAutomaticallyFromInline = automatic && offered
        route()
    }
    /// The video ended by itself. The page may start the next episode, which
    /// goes on in the same window; without one the window closes.
    func playbackEnded() {
        guard phase != .off else { return }
        endTask?.cancel()
        endTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard let self, !self.player.presented else { return }
            self.note("no next video"); self.stop()
        }
    }
    func applicationForegrounding() { route() }
    /// Back in the app. A window the system opened on leaving closes again; one
    /// the user asked for stays until it is closed.
    func applicationForegrounded() { route(); if phase == .on, !requested { note("returning"); stop() } }
    /// Ten times a second from the player: the window's position, rate and length.
    func update() {
        guard controller != nil, phase != .off || automatic else { return }
        let rate = player.paused || player.buffering ? 0 : player.rate, position = player.position
        let drift = abs(CMTimebaseGetTime(timebase).seconds - position)
        if rate != shown.rate || drift > 0.3 {
            CMTimebaseSetRateAndAnchorTime(timebase, rate: rate, anchorTime: CMTime(seconds: position, preferredTimescale: 90000),
                                           immediateSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
        }
        if rate != shown.rate || player.duration != shown.duration || drift > 1 { controller?.invalidatePlaybackState() }
        shown = (position, rate, player.duration)
    }
    var status: [String: JSONValue] {
        let stats = tigerest_pip_get_stats(false)
        var format = stats.pixelFormat.bigEndian
        let code = withUnsafeBytes(of: &format) { String(bytes: $0, encoding: .ascii) ?? "" }
        return ["supported": .bool(Self.supported), "phase": .string(phase.rawValue), "automatic": .bool(automatic),
                "possible": .bool(controller?.isPictureInPicturePossible ?? false), "active": .bool(controller?.isPictureInPictureActive ?? false),
                "suspended": .bool(controller?.isPictureInPictureSuspended ?? false),
                "shown": .number(Double(stats.shown)), "subtitled": .number(Double(stats.subtitled)), "failed": .number(Double(stats.failed)),
                "flushed": .number(Double(stats.flushed)), "notReady": .number(Double(stats.notReady)), "gpu": .number(Double(stats.gpu)),
                "prepareMs": .number(stats.prepareMs), "prepareMaxMs": .number(stats.prepareMaxMs), "lastPts": .number(stats.lastPts),
                "longestGapMs": .number(stats.longestGapMs), "layerStatus": .number(Double(stats.layerStatus)), "layerError": .number(Double(stats.layerError)),
                "format": .string(code), "size": .string("\(stats.width)x\(stats.height)"), "hardware": .bool(stats.hardware),
                "events": .array(events.suffix(40).map(JSONValue.string))]
    }
}

// AVKit calls both delegates on the main thread.
extension PictureInPicture: @MainActor AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        note("will start, state \(UIApplication.shared.applicationState.rawValue)"); enter(.on)
    }
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) { note("did start") }
    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        note("failed: \(error)"); requested = false; enter(.off)
    }
    func pictureInPictureController(_ controller: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        note("restore, state \(UIApplication.shared.applicationState.rawValue)"); enter(.stopping)
        // The window flies back onto the player: let its picture be there first.
        Task { @MainActor in
            let drawn = tigerest_pip_get_stats(false).gpu
            for _ in 0..<20 where tigerest_pip_get_stats(false).gpu <= drawn { try? await Task.sleep(for: .milliseconds(25)) }
            completionHandler(true)
        }
    }
    func pictureInPictureControllerWillStopPictureInPicture(_ controller: AVPictureInPictureController) {
        note("will stop, state \(UIApplication.shared.applicationState.rawValue)")
        if UIApplication.shared.applicationState != .background { enter(.stopping) }
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        note("did stop, state \(UIApplication.shared.applicationState.rawValue)"); requested = false
        // Frames stop before the GPU output would get them in the background.
        player.pictureInPictureStopped(); enter(.off)
    }
}
extension PictureInPicture: @MainActor AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
        note(playing ? "play" : "pause"); _ = try? player.dispatch(playing ? "play" : "pause", [])
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        player.duration > 0 ? CMTimeRange(start: .zero, duration: CMTime(seconds: player.duration, preferredTimescale: 90000))
                            : CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { player.paused }
    func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        note("render size \(newRenderSize.width)x\(newRenderSize.height)")
        let scale = newRenderSize.width > 0 ? min(2, max(1, 340 / Double(newRenderSize.width))) : 1
        if scale != subtitleScale { subtitleScale = scale; if phase == .on { player.pictureInPictureResized() } }
    }
    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        note("skip \(skipInterval.seconds)")
        _ = try? player.dispatch("seekTo", [.number(min(max(0, player.position + skipInterval.seconds), max(0, player.duration - 1)) * 1000)])
        completionHandler()
    }
}
#endif
