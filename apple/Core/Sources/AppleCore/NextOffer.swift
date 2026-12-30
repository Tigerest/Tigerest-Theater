import Foundation

/// The card that offers the next episode while one comes to its end: where the credits begin, when the server knows,
/// else for the last seconds. As NextOffer of the Android television edition; times in seconds.
public struct NextOffer: Sendable {
    /// `seconds` until the next episode starts by itself, nil when it waits for the viewer.
    public struct Card: Equatable, Sendable {
        public let seconds: Int?
        public init(seconds: Int?) { self.seconds = seconds }
    }
    /// The viewer does not want what follows this film.
    public private(set) var dismissed = false
    public init() {}

    /// Going back to before the card takes a refusal back.
    public mutating func look(position: Double, duration: Double, credits: Double?, rate: Double, hasNext: Bool, automatic: Bool) -> Card? {
        guard let at = Self.showAt(duration: duration, credits: credits) else { return nil }
        if position < at - 1 { dismissed = false }
        guard hasNext, !dismissed, position >= at else { return nil }
        return Card(seconds: automatic ? Int((max(0, duration - position) / max(rate, 0.1)).rounded(.up)) : nil)
    }
    public mutating func dismiss() { dismissed = true }

    /// Where in the film the card appears; nil in one too short for it.
    public static func showAt(duration: Double, credits: Double?) -> Double? {
        guard duration.isFinite, duration >= 45 else { return nil }
        if let credits, credits > duration / 2, credits < duration - 5 { return credits }
        return duration - (duration >= 600 ? 30 : duration >= 120 ? 20 : 12)
    }
    /// Where the closing credits begin, from the chapters of the server.
    public static func credits(_ chapters: [JSONValue]?) -> Double? {
        chapters?.first { $0["MarkerType"].string == "CreditsStart" }?["StartPositionTicks"].number
            .flatMap { $0.isFinite && $0 > 0 ? $0 / 10_000_000 : nil }
    }
}
