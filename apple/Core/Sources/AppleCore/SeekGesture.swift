import Foundation

/// Left and right of the remote. Every press moves a preview by ten seconds; held, the steps grow with the time, but a
/// short film is never crossed in a moment. The film itself jumps once, when the key has rested. As SeekGesture.kt of
/// the Android television edition; times in seconds.
public struct SeekGesture: Sendable {
    public static let step = 10.0
    /// Several short presses are one jump.
    public static let rest = 0.45
    /// A key whose release was lost rests as well.
    public static let lost = 1.5
    public static let every = 0.1

    /// The place shown while the key is at work; nil when it is not.
    public private(set) var target: Double?
    private var forward = true, down = false, heldSince = 0.0, steppedAt = 0.0, heardAt = 0.0
    public init() {}

    /// A press, or its repeats while it is held. `from` is the place in the film, `duration` 0 when it is not known.
    @discardableResult public mutating func press(forward: Bool, repeats: Bool = false, from: Double, duration: Double, now: Double) -> Double {
        let at = target, held = repeats && down && at != nil && forward == self.forward
        if !held { heldSince = now; self.forward = forward }
        down = true; heardAt = now
        // A little less than the time between two: a timer that comes a moment early still counts.
        if held, let at, now - steppedAt < Self.every * 0.9 { return at }
        steppedAt = now
        let step = held ? Self.step(held: now - heldSince, duration: duration) : Self.step
        // The last second is left to play: a jump to the very end would end the film under the viewer's finger.
        let last = duration > 0 ? max(0, duration - 1) : .greatestFiniteMagnitude
        let next = min(last, max(0, (at ?? from) + (forward ? step : -step)))
        target = next
        return next
    }
    public mutating func release(now: Double) { if down { down = false; heardAt = now } }
    /// Where to jump to, once.
    public mutating func due(now: Double) -> Double? {
        guard let target, now - heardAt >= (down ? Self.lost : Self.rest) else { return nil }
        cancel(); return target
    }
    public mutating func cancel() { target = nil; down = false }

    static func step(held: Double, duration: Double) -> Double {
        let wanted = held < 1.5 ? step : held < 3 ? 20 : held < 5 ? 40 : 60
        return duration > 0 ? min(wanted, max(step, duration / 60)) : wanted
    }
}
