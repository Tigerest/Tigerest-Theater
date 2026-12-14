import Foundation

/// What the Apple TV reported for an episode it played, against what the server says now.
/// The TV shows its own report until the server has it: a fetch right after the stop report
/// can still return the old position. Then the server's is the one to show, also when the
/// episode was played on another device since.
public enum EpisodeProgress {
    public static func serverCaughtUp(server: JSONValue, local: JSONValue, reportedAt: Date) -> Bool {
        let ticks = { (value: JSONValue) in value["PlaybackPositionTicks"].number ?? 0 }
        let played = { (value: JSONValue) in value["Played"].bool ?? false }
        if abs(ticks(server) - ticks(local)) < 10_000_000, played(server) == played(local) { return true }
        guard let last = lastPlayed(server["LastPlayedDate"].string) else { return false }
        return last > reportedAt
    }
    /// Emby's dates are UTC, with up to seven digits of a second: the second is enough.
    static func lastPlayed(_ value: String?) -> Date? {
        guard let value, value.count >= 19 else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: String(value.prefix(19)) + "Z")
    }
}
