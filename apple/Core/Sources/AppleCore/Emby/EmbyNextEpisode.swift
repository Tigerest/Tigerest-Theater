import Foundation

/// What 继续观看 on a series or season page plays, from its episodes in order.
public enum EmbyNextEpisode {
    public struct Choice: Sendable, Equatable {
        public let episode: JSONValue
        /// Something in the list was watched, in full or in part.
        public let started: Bool
        public init(episode: JSONValue, started: Bool) { self.episode = episode; self.started = started }
    }

    /// An episode that can be played: a real (not virtual) Episode whose id
    /// the client will send to the server (EmbyClient.identifier: letters,
    /// digits, - and _). Anything else is passed over, never played.
    public static func isPlayable(_ item: JSONValue) -> Bool {
        guard let id = episodeID(item) else { return false }
        return (try? EmbyClient.identifier(id)) != nil
    }

    /// The same for the invented works of the fixtures, whose ids have dots
    /// in them (fixture.episode.1) and never reach a server: single dots
    /// between other characters, nothing that could step out of a path.
    public static func isFixturePlayable(_ item: JSONValue) -> Bool {
        guard let id = episodeID(item) else { return false }
        return fixtureID(id)
    }

    /// Any item (a season) whose id the client will send, or with `fixture`
    /// one of the fixtures' dotted ids.
    public static func hasUsableID(_ item: JSONValue, fixture: Bool = false) -> Bool {
        guard let id = item["Id"].string, !id.isEmpty else { return false }
        return fixture ? fixtureID(id) : (try? EmbyClient.identifier(id)) != nil
    }

    private static func fixtureID(_ id: String) -> Bool {
        guard id.utf8.count <= 256, !id.contains(".."), !id.hasPrefix("."), !id.hasSuffix(".") else { return false }
        return id.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.").contains($0) }
    }

    private static func episodeID(_ item: JSONValue) -> String? {
        guard item["Type"].string == "Episode", item["LocationType"].string != "Virtual", let id = item["Id"].string, !id.isEmpty else { return nil }
        return id
    }

    /// The first episode stopped midway; else the first unwatched one after the
    /// last watched; else the first unwatched. nil once every episode is
    /// watched. Missing (virtual) episodes and ones without a usable id cannot
    /// play and are passed over (`playable`: isFixturePlayable for the fixtures).
    public static func pick(_ episodes: [JSONValue], playable isPlayable: (JSONValue) -> Bool = isPlayable) -> Choice? {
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
