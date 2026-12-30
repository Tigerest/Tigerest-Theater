import Foundation

/// The black a film starts from. From pressing play the page fades to black,
/// the first picture comes out of it, and whoever leaves gets the page back out
/// of it. This decides what is black and when; the view only carries it out.
/// Black never stays by itself: `look` ends it as soon as nothing starts any more.
public struct StartCurtain: Sendable, Equatable {
    public enum Stage: Sendable { case away, black, film, leaving }
    public struct Move: Sendable, Equatable {
        /// Where it begins; nil: from the darkness there is, so that a start
        /// quicker than the fade neither waits for full black nor flashes.
        public let from: Double?
        public let to: Double, seconds: Double
        /// Two moves alike are still two.
        public let turn: Int
    }
    public static let closing = 0.35, opening = 0.4, leaving = 0.2, sign = 0.15

    public private(set) var stage = Stage.away
    /// Whether the player's picture lies under the black and not the page.
    public private(set) var film = false
    public private(set) var move = Move(from: 0, to: 0, seconds: 0, turn: 0)
    private var since = 0.0

    public init() {}
    /// The player is on the screen, with whatever is left of it.
    public var shown: Bool { stage != .away }
    /// Nothing but the sign belongs on the screen.
    public var black: Bool { stage == .black }

    private mutating func turn(_ stage: Stage, from: Double? = nil, to: Double, seconds: Double, now: Double) {
        self.stage = stage; since = now
        move = Move(from: from, to: to, seconds: seconds, turn: move.turn + 1)
    }
    /// A film was asked for: over the page, or over the film before it. `gone`:
    /// that one has ended already, and black takes its place at once; the page
    /// must not show in between.
    public mutating func fall(now: Double, gone: Bool = false) {
        guard stage != .black else { return }
        film = stage == .film && !gone
        turn(.black, from: gone ? 1 : nil, to: 1, seconds: Self.closing, now: now)
    }
    /// The player closes.
    public mutating func leave(now: Double) {
        guard stage == .black || stage == .film else { return }
        // A film that runs ends in black; one that never came leaves from the darkness reached.
        turn(.leaving, from: film ? 1 : nil, to: 0, seconds: Self.leaving, now: now)
        film = false
    }
    /// Called again and again while the player is shown. `starting`: the picture
    /// is still waited for. `alive`: there is a player that could show one.
    public mutating func look(now: Double, starting: Bool, alive: Bool) {
        switch stage {
        case .black where !alive: leave(now: now)
        case .black where !starting: film = true; turn(.film, to: 0, seconds: Self.opening, now: now)
        case .leaving where now - since >= Self.leaving: stage = .away
        default: break
        }
    }
}

/// How fast a film's data comes, in words: once a second's worth has come, and
/// from then on about once a second. Nothing while nothing comes.
public struct TransferSpeed: Sendable {
    private var began: Double?, told = -Double.infinity, text: String?
    public init() {}
    public mutating func look(now: Double, bytesPerSecond: Double?) -> String? {
        guard let speed = bytesPerSecond, speed.isFinite, speed >= 1000 else {
            // One empty look between two pieces is no standstill.
            if let began, now - max(began, told) > 2 { self = Self() }
            return text
        }
        let since = began ?? now
        began = since
        if now - since >= 1, now - told >= 1 { told = now; text = Self.words(speed) }
        return text
    }
    public static func words(_ bytesPerSecond: Double) -> String {
        bytesPerSecond >= 950_000 ? String(format: "%.1f MB/s", bytesPerSecond / 1_000_000) : String(format: "%.0f KB/s", bytesPerSecond / 1000)
    }
}
