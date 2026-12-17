import Foundation

/// What 继续观看 on a series or season page plays, from its episodes in order.
public enum EmbyNextEpisode {
    public struct Choice: Sendable, Equatable {
        public let episode: JSONValue
        /// Something in the list was watched, in full or in part.
        public let started: Bool
        public init(episode: JSONValue, started: Bool) { self.episode = episode; self.started = started }
    }

    /// An episode that can be played: a real (not virtual) Episode with a
    /// usable id (letters, digits, - _ and single dots; nothing that could step
    /// out of a path). Anything else is passed over, never played.
    public static func isPlayable(_ item: JSONValue) -> Bool {
        guard item["Type"].string == "Episode", item["LocationType"].string != "Virtual", let id = item["Id"].string,
              !id.isEmpty, id.utf8.count <= 256, !id.contains("..") else { return false }
        return id.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.").contains($0) }
    }

    /// The first episode stopped midway; else the first unwatched one after the
    /// last watched; else the first unwatched. nil once every episode is
    /// watched. Missing (virtual) episodes and ones without a usable id cannot
    /// play and are passed over.
    public static func pick(_ episodes: [JSONValue]) -> Choice? {
        let playable = episodes.filter(isPlayable)
        func played(_ episode: JSONValue) -> Bool { episode["UserData"]["Played"].bool == true }
        func stopped(_ episode: JSONValue) -> Bool {
            let ticks = episode["UserData"]["PlaybackPositionTicks"].number ?? 0
            return ticks.isFinite && ticks > 0 && !played(episode)
        }
        if let partial = playable.first(where: stopped) { return Choice(episode: partial, started: true) }
        let started = playable.contains(where: played)
        let after = playable.lastIndex(where: played).map { $0 + 1 } ?? 0
        guard let next = playable[after...].first(where: { !played($0) }) ?? playable.first(where: { !played($0) }) else { return nil }
        return Choice(episode: next, started: started)
    }
}
