import Foundation

/// When a server that does not answer may be asked again: one question at a time, further and further apart. Every
/// client keeps to these times (`schedules` in tests/fixtures/address_cases.json). Times are seconds of any steady clock.
public struct RetrySchedule: Sendable {
    public enum Cause: Sendable { case failure, timer, viewer, network }
    public enum Answer: Sendable { case start, join, wait }
    public enum End: Sendable { case silent, offline, there }
    static let waits: [Double] = [15, 15, 15, 30, 30, 60, 60, 120, 300]
    /// The server is there and it still did not work: not at once again. Another network: at most this often.
    static let there = 60.0, network = 15.0

    public private(set) var running = false
    /// The next question may be asked from here on.
    public private(set) var next = -Double.infinity
    private var began = -Double.infinity, asked = 0, found = false
    public init() {}

    /// `watched`: somebody looks at the failure. Nobody does: the timer asks nothing.
    public mutating func ask(_ cause: Cause, at now: Double, watched: Bool = true) -> Answer {
        if cause == .viewer { asked = 0 }
        if running { return .join }
        let may = switch cause {
        case .viewer: true
        case .network: now - began >= Self.network
        case .timer: watched && now >= next
        case .failure: now >= next
        }
        guard may else { return .wait }
        if cause == .network { asked = 0 }
        running = true; began = now
        return .start
    }
    public mutating func ended(_ end: End, at now: Double) {
        running = false; found = end == .there
        // Without a network nobody was asked: that is no reason to wait longer.
        if end == .offline { next = now + Self.waits[0]; return }
        let wait = Self.waits[min(asked, Self.waits.count - 1)]
        next = now + (found ? max(Self.there, wait) : wait)
        asked += 1
    }
    /// Something got through: the next fault is looked at at once, unless the server was there all the time.
    public mutating func through() {
        asked = 0
        if !found { next = -.infinity }
    }
}
