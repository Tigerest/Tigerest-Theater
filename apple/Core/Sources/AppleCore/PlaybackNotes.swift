import Foundation

/// What a fault report has to tell about picture and sound on a device nobody can look at: which decoder, which way to
/// the screen, how many pictures were lost, where the sound goes, how long everything took. Never a title, an address
/// or a name. `read` asks mpv for a property, `write` keeps a line in the diagnostics. As PlaybackNotes.kt.
@MainActor public final class PlaybackNotes {
    private let read: (String) -> String?, write: (_ level: String, _ line: String) -> Void
    private var decoder: String?
    /// A film was asked for and has not ended.
    private var open = false
    private var pictureAt: Double?, nextAt = 0.0, lookAt = 0.0
    private var lost = 0, undecoded = 0
    /// How it ran at the last look: once the player has let go of a film it can say nothing of it.
    private var last = ""
    private var waits = 0, waited = 0.0, waitSince: Double?

    static let look = 5.0, first = 10.0, every = 60.0
    /// So many lost pictures in a minute are seen; so many seconds between sound and picture heard.
    private static let many = 12, apart = 0.15

    public init(read: @escaping (String) -> String?, write: @escaping (_ level: String, _ line: String) -> Void) { self.read = read; self.write = write }

    private func text(_ property: String) -> String? { read(property).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
    private func number(_ property: String) -> Double? { text(property).flatMap(Double.init).flatMap { $0.isFinite && abs($0) < 1e12 ? $0 : nil } }
    private func int(_ property: String) -> Int? { number(property).map { Int($0) } }
    private func decimal(_ property: String, _ digits: Int) -> String? { number(property).map { String(format: "%.\(digits)f", $0) } }
    private func line(_ parts: String?...) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
    private func whole(_ value: JSONValue) -> Int? { value.number.flatMap { Int(exactly: $0.rounded()) } }

    /// A film was asked for and the server named its file.
    public func file(_ source: JSONValue, subtitle: String, screen: String) {
        pictureAt = nil; nextAt = 0; lost = 0; undecoded = 0; waits = 0; waited = 0; waitSince = nil; decoder = nil; last = ""; open = true
        let streams = source["MediaStreams"].array ?? []
        let video = streams.first { $0["Type"].string == "Video" }, sound = streams.filter { $0["Type"].string == "Audio" }, texts = streams.filter { $0["Type"].string == "Subtitle" }
        func positive(_ key: String) -> Double? { source[key].number.flatMap { $0 > 0 ? $0 : nil } }
        write("info", "File: " + line(source["Container"].string, positive("Bitrate").map { String(format: "%.1f Mbps", $0 / 1e6) }, positive("Size").map { String(format: "%.1f GB", $0 / 1e9) }, "screen \(screen)"))
        if let video {
            write("info", "File video: " + line(video["Codec"].string, video["Profile"].string, whole(video["Level"]).map { "level \($0)" }, whole(video["Width"]).map { "\($0)x\(whole(video["Height"]) ?? 0)" },
                (video["RealFrameRate"].number ?? video["AverageFrameRate"].number).map { String(format: "%.3f fps", $0) }, whole(video["BitDepth"]).map { "\($0) bit" }, video["VideoRange"].string, video["ExtendedVideoSubType"].string))
        }
        let sounds = sound.prefix(8).map { line($0["Codec"].string, $0["Profile"].string, whole($0["Channels"]).map { "\($0) ch" }, $0["IsDefault"].bool == true ? "default" : nil) }.joined(separator: "; ")
        let beside = texts.filter { $0["IsExternal"].bool == true }.count
        write("info", "File sound: \(sounds.isEmpty ? "none" : sounds). Subtitles: \(texts.count - beside) in the file, \(beside) beside it, begins with \(subtitle)")
    }
    private static func told(_ steps: [PlaybackWait.Took]) -> String {
        "after \(steps.reduce(0) { $0 + $1.milliseconds }) ms (\(steps.map { "\($0.step.rawValue) \($0.milliseconds)" }.joined(separator: ", ")))"
    }
    /// The first picture is there. `steps`: what was waited for, and how long.
    public func picture(now: Double, steps: [PlaybackWait.Took], screen: String?) {
        guard pictureAt == nil else { return }
        pictureAt = now; nextAt = now + Self.first; lookAt = now; decoder = text("hwdec-current") ?? "no"
        write("info", "First picture " + Self.told(steps))
        state(screen: screen)
    }
    /// Everything as it is now: at the first picture, and once more when a report is made.
    public func state(screen: String?) {
        write("info", "Video: " + line("decoder " + decoderName, text("current-tracks/video/decoder"), text("video-format"), int("video-params/w").map { "\($0)x\(int("video-params/h") ?? 0)" },
            text("video-params/hw-pixelformat") ?? text("video-params/pixelformat"), decimal("container-fps", 3).map { $0 + " fps" }, text("video-params/gamma"), "output " + (text("current-vo") ?? "none"), screen.map { "screen " + $0 }))
        write("info", "Sound: " + (text("audio-codec-name").map { codec in
            line(codec, int("audio-params/channel-count").map { "\($0) ch" }, int("audio-params/samplerate").map { "\($0) Hz" }, "output " + (text("current-ao") ?? "none"), text("audio-out-params/format"),
                 int("audio-out-params/channel-count").map { "\($0) ch" }, int("audio-out-params/samplerate").map { "\($0) Hz" })
        } ?? "none"))
        write("info", "Running: " + running)
    }
    private static func name(_ decoder: String?) -> String { decoder == nil || decoder == "no" ? "software" : decoder! }
    private var decoderName: String { Self.name(text("hwdec-current")) }
    private var running: String {
        line("lost \(int("frame-drop-count") ?? 0) shown and \(int("decoder-frame-drop-count") ?? 0) decoded pictures", decimal("estimated-vf-fps", 2).map { $0 + " fps now" },
             decimal("avsync", 3).map { "sound against picture \($0) s" }, decimal("demuxer-cache-duration", 1).map { $0 + " s in memory" }, waits > 0 ? "stood still \(waits) times, \(Int(waited)) s" : nil)
    }

    /// Several times a second while the film is shown; writes only what is worth knowing.
    public func tick(now: Double, paused: Bool) {
        guard let pictureAt, !paused, now >= lookAt else { return }
        lookAt = now + Self.look; last = running
        guard now >= nextAt else { return }
        let first = nextAt == pictureAt + Self.first; nextAt = now + Self.every
        let lostNow = int("frame-drop-count") ?? 0, undecodedNow = int("decoder-frame-drop-count") ?? 0, apart = number("avsync") ?? 0, name = text("hwdec-current") ?? "no"
        if let decoder, name != decoder { write("warning", "Decoder changed from \(Self.name(decoder)) to \(Self.name(name))"); self.decoder = name }
        // Less than before is a new count, after another output.
        func more(_ now: Int, _ before: Int) -> Int { now < before ? now : now - before }
        let gone = more(lostNow, lost) + more(undecodedNow, undecoded); lost = lostNow; undecoded = undecodedNow
        let bad = gone >= Self.many || abs(apart) >= Self.apart
        if first || bad { write(bad ? "warning" : "info", "Running: " + last + (first ? "" : ", \(gone) pictures lost since the last look")) }
    }
    /// The film stands still for want of data, or goes on.
    public func waiting(now: Double, _ on: Bool, place: Double) {
        guard pictureAt != nil, on != (waitSince != nil) else { return }
        if let since = waitSince {
            let took = now - since; waitSince = nil; waited += took
            write("info", "Buffering ended after \(Int(took * 1000)) ms")
        } else { waitSince = now; waits += 1; write("info", "Buffering at \(Int(min(1e9, max(0, place)))) s, \(decimal("demuxer-cache-duration", 1) ?? "0") s in memory") }
    }
    /// The film ends, by whatever reason, while the player still has it. One that never came to a picture tells what it was waiting for.
    public func end(steps: [PlaybackWait.Took] = []) {
        guard open else { return }
        open = false
        guard pictureAt != nil else {
            write("warning", "No picture \(Self.told(steps)): " + line(text("video-format") != nil ? "decoder \(decoderName), output \(text("current-vo") ?? "none")" : "nothing decoded",
                "\(decimal("demuxer-cache-duration", 1) ?? "0") s in memory", int("cache-speed").map { "\($0 / 1024) KB/s" }))
            return
        }
        pictureAt = nil; if text("frame-drop-count") != nil { last = running }
        if !last.isEmpty { write("info", "At the end: decoder \(Self.name(decoder)), \(last)") }
    }
}
