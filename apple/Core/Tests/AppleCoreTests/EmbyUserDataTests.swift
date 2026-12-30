import Foundation
import Testing
@testable import AppleCore

/// Favorites, watched marks and the next episode of the detail pages, against
/// the routes each server documents. Replies come from a local fixture.
private final class UserDataProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) -> (Int, String))?
    nonisolated(unsafe) private static var seen: [String] = []
    static func install(_ handler: @escaping @Sendable (URLRequest) -> (Int, String)) -> URLSession {
        lock.withLock { self.handler = handler; seen = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserDataProtocol.self]
        return URLSession(configuration: configuration)
    }
    /// "METHOD path" of every request, in order.
    static var requests: [String] { lock.withLock { seen } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let handler = Self.lock.withLock { () -> (@Sendable (URLRequest) -> (Int, String))? in
            Self.seen.append((request.httpMethod ?? "GET") + " " + (request.url?.path ?? ""))
            return Self.handler
        }
        let (status, json) = handler!(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func values(_ request: URLRequest) -> [String: String] {
    Dictionary((URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
               uniquingKeysWith: { _, rhs in rhs })
}
private func embyUser() -> EmbySession { EmbySession(serverURL: "https://emby.test/proxy/emby/", userID: "user1", accessToken: "private-token", deviceID: "tv-device") }
private func jellyfinUser() -> EmbySession { EmbySession(serverURL: "https://media.test/jellyfin/", userID: "user1", accessToken: "private-token", deviceID: "tv-device",
                                   serverID: "server", serverKind: .jellyfin, serverVersion: "10.11.11") }

@Suite(.serialized) struct EmbyUserDataTests {
    @Test func embyMarksFavoritesAndWatchedOnTheUsersItems() async throws {
        let transport = UserDataProtocol.install { request in
            #expect(request.value(forHTTPHeaderField: "X-Emby-Token") == "private-token")
            #expect(request.httpBody == nil)
            let favorite = request.url!.path.contains("FavoriteItems")
            let on = request.httpMethod == "POST"
            return (200, favorite ? #"{"IsFavorite":\#(on),"Played":false}"# : #"{"Played":\#(on),"PlaybackPositionTicks":0}"#)
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        #expect(try await client.setFavorite("movie1", true)["IsFavorite"].bool == true)
        #expect(try await client.setFavorite("movie1", false)["IsFavorite"].bool == false)
        #expect(try await client.setPlayed("series1", true)["Played"].bool == true)
        #expect(try await client.setPlayed("series1", false)["Played"].bool == false)
        #expect(UserDataProtocol.requests == [
            "POST /proxy/emby/Users/user1/FavoriteItems/movie1", "DELETE /proxy/emby/Users/user1/FavoriteItems/movie1",
            "POST /proxy/emby/Users/user1/PlayedItems/series1", "DELETE /proxy/emby/Users/user1/PlayedItems/series1",
        ])
    }

    @Test func jellyfinNamesTheUserAsAQueryParameter() async throws {
        let transport = UserDataProtocol.install { request in
            #expect(request.value(forHTTPHeaderField: "X-Emby-Token") == nil)
            #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("Token=\"private-token\"") == true)
            #expect(values(request)["userId"] == "user1")
            return (200, #"{"IsFavorite":true,"Played":true}"#)
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: jellyfinUser(), urlSession: transport)
        _ = try await client.setFavorite("movie1", true)
        _ = try await client.setPlayed("episode1", false)
        #expect(UserDataProtocol.requests == ["POST /jellyfin/UserFavoriteItems/movie1", "DELETE /jellyfin/UserPlayedItems/episode1"])
    }

    @Test(arguments: ["../Users/other", "movie1/../../System", "", "movie 1"])
    func anItemIDNeverBecomesAPath(_ id: String) async throws {
        let transport = UserDataProtocol.install { _ in (200, "{}") }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        await #expect(throws: (any Error).self) { try await client.setFavorite(id, true) }
        await #expect(throws: (any Error).self) { try await client.setPlayed(id, true) }
        #expect(UserDataProtocol.requests.isEmpty)
    }

    @Test func anEmptyAnswerStillCountsAsDone() async throws {
        let transport = UserDataProtocol.install { _ in (204, "") }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        #expect(try await client.setPlayed("episode1", true) == .null)
    }

    @Test func aRefusalIsAnError() async throws {
        let transport = UserDataProtocol.install { _ in (403, "{}") }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        await #expect(throws: EmbyClientError.unauthorized) { try await client.setFavorite("movie1", true) }
    }

    @Test func theNextEpisodeIsTheOneStoppedMidwayElseNextUp() async throws {
        let transport = UserDataProtocol.install { request in
            let query = values(request)
            switch request.url!.path {
            case "/proxy/emby/Users/user1/Items/Resume":
                #expect(query["ParentId"] == "series1")
                #expect(query["IncludeItemTypes"] == "Episode")
                #expect(query["Recursive"] == "true")
                #expect(query["Limit"] == "5")
                return (200, #"{"Items":[{"Id":"e4","Type":"Episode","SeriesId":"series1","IndexNumber":4}]}"#)
            default:
                Issue.record("Next up is not asked once a stopped episode is known")
                return (404, "{}")
            }
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        #expect(try await client.nextEpisode(seriesID: "series1")?["Id"].string == "e4")
    }

    @Test func aServerThatIgnoresTheSeriesCannotPickAnotherShow() async throws {
        let transport = UserDataProtocol.install { request in
            let query = values(request)
            switch request.url!.path {
            case "/proxy/emby/Users/user1/Items/Resume":
                return (200, #"{"Items":[{"Id":"other","Type":"Episode","SeriesId":"series2"}]}"#)
            case "/proxy/emby/Shows/NextUp":
                #expect(query["SeriesId"] == "series1")
                #expect(query["UserId"] == "user1")
                #expect(query["Limit"] == "5")
                return (200, #"{"Items":[{"Id":"e5","Type":"Episode","SeriesId":"series1","IndexNumber":5}]}"#)
            default:
                Issue.record("Unexpected route \(request.url!.path)")
                return (404, "{}")
            }
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        #expect(try await client.nextEpisode(seriesID: "series1")?["Id"].string == "e5")
    }

    /// A missing episode, a season or a broken id is never handed to the player:
    /// the next answer is taken, and with none left the button has no target.
    @Test func answersThatCannotPlayArePassedOver() async throws {
        let transport = UserDataProtocol.install { request in
            switch request.url!.path {
            case "/proxy/emby/Users/user1/Items/Resume":
                return (200, #"{"Items":[{"Id":"v1","Type":"Episode","SeriesId":"series1","LocationType":"Virtual"},{"Id":"../x","Type":"Episode","SeriesId":"series1"},{"Type":"Episode","SeriesId":"series1"}]}"#)
            case "/proxy/emby/Shows/NextUp":
                return (200, #"{"Items":[{"Id":"s1","Type":"Season","SeriesId":"series1"},{"Id":"e7","Type":"Episode","SeriesId":"series1","IndexNumber":7}]}"#)
            default:
                Issue.record("Unexpected route \(request.url!.path)")
                return (404, "{}")
            }
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        #expect(try await client.nextEpisode(seriesID: "series1")?["Id"].string == "e7")
    }

    @Test func aLongSeasonIsAskedForItsOwnNextEpisode() async throws {
        let season: JSONValue = .object(["Id": .string("s2"), "Type": .string("Season"), "SeriesId": .string("series1")])
        for (next, expected) in [("s2", "e300"), ("s1", "e205")] {
            let transport = UserDataProtocol.install { request in
                let query = values(request)
                switch request.url!.path {
                case "/proxy/emby/Users/user1/Items/Resume": return (200, #"{"Items":[]}"#)
                case "/proxy/emby/Shows/NextUp":
                    return (200, #"{"Items":[{"Id":"e300","Type":"Episode","SeriesId":"series1","SeasonId":"\#(next)"}]}"#)
                case "/proxy/emby/Users/user1/Items":
                    #expect(query["ParentId"] == "s2" && query["IsPlayed"] == "false" && query["Recursive"] == "true" && query["IncludeItemTypes"] == "Episode")
                    return (200, #"{"Items":[{"Id":"e200","Type":"Episode","LocationType":"Virtual"},{"Id":"e201","Type":"Episode"},{"Id":"e205","Type":"Episode","UserData":{"PlaybackPositionTicks":900000000}}]}"#)
                default:
                    Issue.record("Unexpected route \(request.url!.path)")
                    return (404, "{}")
                }
            }
            defer { transport.invalidateAndCancel() }
            let client = try EmbyClient(session: embyUser(), urlSession: transport)
            #expect(try await client.nextEpisode(season: season)?["Id"].string == expected)
        }
    }

    @Test func noPlayableAnswerLeavesNoTarget() async throws {
        let transport = UserDataProtocol.install { request in
            request.url!.path.hasSuffix("NextUp")
                ? (200, #"{"Items":[{"Id":"v2","Type":"Episode","SeriesId":"series1","LocationType":"Virtual"},{"Id":"","Type":"Episode","SeriesId":"series1"}]}"#)
                : (200, #"{"Items":[{"Id":"e1","Type":"Movie","SeriesId":"series1"}]}"#)
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: embyUser(), urlSession: transport)
        #expect(try await client.nextEpisode(seriesID: "series1") == nil)
    }

    @Test func nothingToContinueIsNil() async throws {
        let transport = UserDataProtocol.install { request in
            request.url!.path.hasSuffix("NextUp") ? (200, #"{"Items":[{"Id":"x","Type":"Episode","SeriesId":"series9"}]}"#) : (200, #"{"Items":[]}"#)
        }
        defer { transport.invalidateAndCancel() }
        let client = try EmbyClient(session: jellyfinUser(), urlSession: transport)
        #expect(try await client.nextEpisode(seriesID: "series1") == nil)
        #expect(UserDataProtocol.requests == ["GET /jellyfin/UserItems/Resume", "GET /jellyfin/Shows/NextUp"])
    }

    @Test func detailPagesUseAWidePictureNeverAPoster() throws {
        let client = try EmbyClient(session: embyUser())
        func path(_ fields: [String: Any]) throws -> String? { client.detailArtworkURL(for: try JSONValue(any: fields))?.path }
        // An episode shows its own still, then the series backdrop.
        #expect(try path(["Id": "e1", "Type": "Episode", "ImageTags": ["Primary": "still"], "ParentBackdropItemId": "s", "ParentBackdropImageTags": ["b"]])
                == "/proxy/emby/Items/e1/Images/Primary")
        #expect(try path(["Id": "e1", "Type": "Episode", "ParentBackdropItemId": "s", "ParentBackdropImageTags": ["b"]])
                == "/proxy/emby/Items/s/Images/Backdrop/0")
        // A series or film shows its backdrop; a season its own, else the series'.
        #expect(try path(["Id": "s", "Type": "Series", "ImageTags": ["Primary": "poster"], "BackdropImageTags": ["b"]]) == "/proxy/emby/Items/s/Images/Backdrop/0")
        #expect(try path(["Id": "season", "Type": "Season", "ImageTags": ["Primary": "poster"], "ParentBackdropItemId": "s", "ParentBackdropImageTags": ["b"]])
                == "/proxy/emby/Items/s/Images/Backdrop/0")
        #expect(try path(["Id": "m", "Type": "Movie", "ImageTags": ["Primary": "poster", "Thumb": "wide"]]) == "/proxy/emby/Items/m/Images/Thumb")
        #expect(try path(["Id": "m", "Type": "Movie", "ImageTags": ["Primary": "poster"]]) == nil)
        let url = try #require(client.detailArtworkURL(for: try JSONValue(any: ["Id": "s", "Type": "Series", "BackdropImageTags": ["b"]])))
        #expect(values(URLRequest(url: url))["MaxWidth"] == "1920")
        #expect(values(URLRequest(url: url))["Tag"] == "b")
    }
}

struct EmbyNextEpisodeTests {
    private func episode(_ number: Int, played: Bool = false, ticks: Double = 0, virtual: Bool = false) -> JSONValue {
        var fields: [String: JSONValue] = ["Id": .string("e\(number)"), "Type": .string("Episode"), "IndexNumber": .number(Double(number)),
                                           "UserData": .object(["Played": .bool(played), "PlaybackPositionTicks": .number(ticks)])]
        if virtual { fields["LocationType"] = .string("Virtual") }
        return .object(fields)
    }

    @Test func anEpisodeStoppedMidwayComesFirst() {
        let choice = EmbyNextEpisode.pick([episode(1, played: true), episode(2), episode(3, ticks: 9_000_000_000)])
        #expect(choice?.episode["Id"].string == "e3")
        #expect(choice?.started == true)
    }

    @Test func otherwiseTheEpisodeAfterTheLastWatched() {
        let choice = EmbyNextEpisode.pick([episode(1, played: true), episode(2), episode(3, played: true), episode(4)])
        #expect(choice?.episode["Id"].string == "e4")
        #expect(choice?.started == true)
        // Watched to the end of the list: back to the first one not watched.
        #expect(EmbyNextEpisode.pick([episode(1), episode(2, played: true)])?.episode["Id"].string == "e1")
    }

    @Test func anUnstartedListStartsAtTheFirstPlayableEpisode() {
        let choice = EmbyNextEpisode.pick([episode(1, virtual: true), episode(2), episode(3)])
        #expect(choice?.episode["Id"].string == "e2")
        #expect(choice?.started == false)
    }

    @Test func everythingWatchedOrNothingPlayableIsNil() {
        #expect(EmbyNextEpisode.pick([episode(1, played: true), episode(2, played: true)]) == nil)
        #expect(EmbyNextEpisode.pick([episode(1, virtual: true)]) == nil)
        #expect(EmbyNextEpisode.pick([]) == nil)
        // A watched episode's leftover position does not make it the next one.
        #expect(EmbyNextEpisode.pick([episode(1, played: true, ticks: 5_000_000), episode(2)])?.episode["Id"].string == "e2")
    }

    @Test func anEpisodeWithoutAUsableIdIsPassedOver() {
        var broken = episode(1, ticks: 9_000_000_000).object!; broken["Id"] = .string("a/b")
        var missing = episode(2).object!; missing["Id"] = nil
        #expect(EmbyNextEpisode.pick([.object(broken), .object(missing), episode(3)])?.episode["Id"].string == "e3")
        #expect(EmbyNextEpisode.isPlayable(episode(4)))
        #expect(!EmbyNextEpisode.isPlayable(.object(broken)))
        var stepping = episode(5).object!; stepping["Id"] = .string("..")
        #expect(!EmbyNextEpisode.isPlayable(.object(stepping)))
    }

    /// Codex, Apple stage 4: pick and the requests agree. An id the client
    /// would refuse to send (a dot) is passed over, even one stopped midway.
    @Test func anIdTheClientWillNotSendIsNeverPicked() {
        var dotted = episode(1, ticks: 9_000_000_000).object!; dotted["Id"] = .string("e.1")
        #expect(!EmbyNextEpisode.isPlayable(.object(dotted)))
        #expect(EmbyNextEpisode.pick([.object(dotted), episode(2)])?.episode["Id"].string == "e2")
        for bad in [".", "..", "e..1", ".e1", "e1."] {
            var odd = episode(3).object!; odd["Id"] = .string(bad)
            #expect(!EmbyNextEpisode.isPlayable(.object(odd)), "\(bad)")
            #expect(!EmbyNextEpisode.isFixturePlayable(.object(odd)), "\(bad)")
        }
        #expect(EmbyNextEpisode.pick([episode(1, played: true), episode(2)])?.episode["Id"].string == "e2")
        // The fixtures' own ids have single dots and stay playable there, only there.
        var fixture = episode(4).object!; fixture["Id"] = .string("fixture.episode.4")
        #expect(EmbyNextEpisode.isFixturePlayable(.object(fixture)))
        #expect(!EmbyNextEpisode.isPlayable(.object(fixture)))
        #expect(EmbyNextEpisode.pick([.object(fixture)], playable: EmbyNextEpisode.isFixturePlayable)?.episode["Id"].string == "fixture.episode.4")
        #expect(EmbyNextEpisode.pick([.object(fixture)]) == nil)
    }
}
