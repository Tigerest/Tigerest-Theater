import Foundation
public struct PlaybackState: Sendable {
    public private(set) var generation: UInt64 = 0
    public private(set) var active = false
    public private(set) var pauseIntent: UInt64 = 0
    public init() {}
    @discardableResult public mutating func begin() -> UInt64 { generation &+= 1; active = true; return generation }
    public mutating func finish(generation: UInt64) -> Bool { guard active, generation == self.generation else { return false }; active = false; return true }
    public mutating func userPaused() { pauseIntent &+= 1 }
    public func mayResume(interruptedAt: UInt64) -> Bool { active && interruptedAt == pauseIntent }
}
public enum PlaybackContract {
    /// The shared page loads music, theme songs included, as `music`; as on Android, anything else is a video.
    public static func isVideo(_ type: String?) -> Bool { !["audio", "music"].contains((type ?? "").lowercased()) }
    public static func track(_ value: String) -> String { let clean = value.hasPrefix("#") ? String(value.dropFirst()) : value; return (Int(clean).map { $0 >= 0 } == true) ? clean : "no" }
    public static func rate(_ value: Double) throws -> Double { let rate = value / 1000; guard rate.isFinite, (0.25...4).contains(rate) else { throw CoreError.invalidRequest }; return rate }
    public static func seconds(_ milliseconds: Double) throws -> Double { guard milliseconds.isFinite else { throw CoreError.invalidRequest }; return max(0, milliseconds / 1000) }
    /// How long a page message stays over the picture, in seconds: the page's milliseconds within
    /// 0.5–30 s; a page that gives none gets 3 s. As on Android.
    public static func noticeSeconds(_ value: JSONValue) -> Double {
        guard let ms = value.number ?? value.string.flatMap(Double.init), ms.isFinite else { return 3 }
        return min(30, max(0.5, ms / 1000))
    }
    /// The shape of the file itself. mpv's video-params has an override in it already: judged by that, a 4:3
    /// picture made 16:9 would go back when the settings are applied again.
    public static func sourceAspect(number: (String) -> Double) -> Double {
        let decoded = number("video-dec-params/aspect")
        if decoded > 0 { return decoded }
        // Before the first picture is decoded: what the file says of itself.
        let height = number("current-tracks/video/demux-h"), pixel = number("current-tracks/video/demux-par")
        return height > 0 ? number("current-tracks/video/demux-w") / height * (pixel > 0 ? pixel : 1) : 0
    }
    /// The player has read the file to its end: an end of file is then the video's own, also when a late
    /// subtitle or a header makes the video longer than its picture and sound. A stream that was cut
    /// short, or one whose size is not known, never answers yes.
    public static func readToTheEnd(position: Double?, size: Double?) -> Bool {
        guard let position, let size, position.isFinite, size.isFinite, size > 0 else { return false }
        return position >= size - 65_536
    }
    /// What to say when a video's data ends long before the video does: the player closes as it does
    /// after the last picture, which looks like leaving by itself. The same rule and words as on Android.
    public static func cutShortNotice(position: Double, duration: Double) -> String? {
        guard position.isFinite, position >= 0, duration.isFinite, duration > 0, duration - position > 60 else { return nil }
        return "视频提前结束了，还剩约 \(max(1, Int(((duration - position) / 60).rounded()))) 分钟。可能是网络或服务器中断，重新打开可以接着看"
    }
}
/// A sound track or a subtitle of the server's list for this video, files beside it included. The page
/// is asked for one of them: it knows whether that takes a new stream, and keeps the choice for the next video.
public struct ServerTrack: Equatable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public static func subtitles(_ media: JSONValue) -> [ServerTrack] { list(media["subtitleStreams"], unnamed: "字幕") }
    public static func audio(_ media: JSONValue) -> [ServerTrack] { list(media["audioStreams"], unnamed: "音轨") }
    private static func list(_ streams: JSONValue, unnamed: String) -> [ServerTrack] {
        (streams.array ?? []).compactMap { stream in
            guard let index = stream["index"].number.flatMap({ Int(exactly: $0) }), index >= 0 else { return nil }
            let title = stream["title"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return ServerTrack(id: index, title: title.isEmpty ? unnamed : title)
        }
    }
}
public struct TemporarySpeed {
    private var saved: Double?
    public init() {}
    public mutating func begin(current: Double) -> Double? { guard saved == nil else { return nil }; saved = current; return max(2, current) }
    public mutating func end() -> Double? { defer { saved = nil }; return saved }
}
public struct EpisodeQueue: Sendable {
    public var ids: [String]; public var current: String
    public init(ids: [String], current: String) { self.ids = ids; self.current = current }
    public func neighbor(_ delta: Int) -> String? { guard let index = ids.firstIndex(of: current), ids.indices.contains(index + delta) else { return nil }; return ids[index + delta] }
}
public struct PlaybackWatchdog: Sendable {
    private var changedAt: Double = 0, position: Double = -1
    public init() {}
    /// `opening`: the file is not open yet and the page waits for its server; the 30 seconds begin once it is.
    public mutating func stalled(position: Double, now: Double, paused: Bool, opening: Bool = false) -> Bool { if paused || opening || abs(position - self.position) > 0.01 { changedAt = now; self.position = position }; return !paused && !opening && now - changedAt >= 30 }
}
