import Foundation
import Testing
@testable import AppleCore

@Test func theTVShowsItsOwnReportUntilTheServerHasIt() {
    let reported = Date(timeIntervalSince1970: 1_800_000_000)
    let local: JSONValue = .object(["PlaybackPositionTicks": .number(12_000_000_000), "Played": .bool(false)])
    // Right after the stop report the server can still have the old position.
    let stale: JSONValue = .object(["PlaybackPositionTicks": .number(3_000_000_000), "Played": .bool(false), "LastPlayedDate": .string("2027-01-15T08:00:00.0000000Z")])
    #expect(!EpisodeProgress.serverCaughtUp(server: stale, local: local, reportedAt: reported))
    // The server has the report (to the second).
    let caughtUp: JSONValue = .object(["PlaybackPositionTicks": .number(12_005_000_000), "Played": .bool(false)])
    #expect(EpisodeProgress.serverCaughtUp(server: caughtUp, local: local, reportedAt: reported))
    // Played on a phone an hour later: the server's position, not the TV's.
    let elsewhere: JSONValue = .object(["PlaybackPositionTicks": .number(1_000_000_000), "Played": .bool(false),
                                        "LastPlayedDate": .string("2027-01-15T09:00:00.1234567Z")])
    #expect(EpisodeProgress.serverCaughtUp(server: elsewhere, local: local, reportedAt: reported))
    // Finished on the TV: position 0 and played, which the server shows once it has the report.
    let finished: JSONValue = .object(["PlaybackPositionTicks": .number(0), "Played": .bool(true)])
    #expect(!EpisodeProgress.serverCaughtUp(server: .object(["PlaybackPositionTicks": .number(0), "Played": .bool(false)]), local: finished, reportedAt: reported))
    #expect(EpisodeProgress.serverCaughtUp(server: finished, local: finished, reportedAt: reported))
    #expect(EpisodeProgress.lastPlayed("2027-01-15T08:00:00.0000000Z") == reported)
    #expect(EpisodeProgress.lastPlayed("bad") == nil)
}
