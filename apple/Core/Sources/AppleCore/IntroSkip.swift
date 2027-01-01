import Foundation

/// One file's Emby intro. The phone's web player and the TV's Emby client
/// validate the account and feature first. Everything here uses seconds.
public struct IntroSkip: Sendable {
    private var start = 0.0
    private var end = 0.0
    private var automatic = false
    private var margin = 2.0
    private var seekDeadline: Double?
    public private(set) var button = false

    /// Where the opening lies, when it is known.
    public var span: ClosedRange<Double>? { end > start ? start...end : nil }

    public init() {}

    public mutating func clear() { self = Self() }

    /// The same {start, end, auto} payload as mpvVideoPlayer.js. A malformed
    /// or absent marker clears any previous offer.
    public mutating func set(_ value: JSONValue, time: Double?) -> Double? {
        clear()
        guard let start = Self.seconds(value["start"]), let end = Self.seconds(value["end"]),
              start >= 0, end > start, end <= 1_000_000_000 else { return nil }
        self.start = start
        self.end = end
        automatic = value["auto"].bool == true
        return decide(time)
    }

    /// Use the explicit end when present. Emby also accepts a chapter
    /// immediately after IntroStart as the end if there is no IntroEnd.
    static func marker(chapters: [JSONValue], durationTicks: Double?, automatic: Bool) -> JSONValue? {
        guard let index = chapters.lastIndex(where: { $0["MarkerType"].string == "IntroStart" }),
              let start = seconds(chapters[index]["StartPositionTicks"]), start >= 0 else { return nil }
        let following = chapters.dropFirst(index + 1)
        guard let finish = following.first(where: { $0["MarkerType"].string == "IntroEnd" }) ?? following.first,
              let end = seconds(finish["StartPositionTicks"]), end > start,
              durationTicks.map({ $0 <= 0 || end < $0 }) ?? true else { return nil }
        return .object(["start": .number(start / 10_000_000), "end": .number(end / 10_000_000),
                        "auto": .bool(automatic)])
    }

    private static func seconds(_ value: JSONValue) -> Double? {
        guard let number = value.number ?? value.string.flatMap(Double.init), number.isFinite else { return nil }
        return number
    }

    /// Evaluate a loaded position. An automatic offer is consumed here.
    /// A failed seek must never produce an endless loop of automatic seeks.
    public mutating func decide(_ time: Double?, now: Double = ProcessInfo.processInfo.systemUptime) -> Double? {
        button = false
        guard end > 0, let time, time.isFinite, time >= 0 else { return nil }
        if let seekDeadline {
            guard now >= seekDeadline else { return nil }
            self.seekDeadline = nil
        }
        if time <= start { margin = 2 }
        guard time >= start, time < end - margin else { return nil }
        if automatic {
            automatic = false
            return take(now: now)
        }
        button = true
        return nil
    }

    public mutating func skip(now: Double = ProcessInfo.processInfo.systemUptime) -> Double? {
        guard button else { return nil }
        return take(now: now)
    }

    private mutating func take(now: Double) -> Double {
        button = false
        margin = 5
        seekDeadline = now + 3
        return end
    }

    public mutating func restarted(_ time: Double?) -> Double? {
        seekDeadline = nil
        return decide(time)
    }
}
