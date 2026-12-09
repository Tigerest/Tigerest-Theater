import Foundation
import Testing
@testable import AppleCore

private final class AnimeLibraryFixture: URLProtocol, @unchecked Sendable {
    struct Reply { var data: Data; var headers: [String: String] = [:] }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) throws -> Reply)?
    static func install(_ handler: @escaping @Sendable (URLRequest) throws -> Reply) -> URLSession {
        lock.withLock { self.handler = handler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AnimeLibraryFixture.self]
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let handler = Self.lock.withLock { Self.handler }
            let reply = try handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: reply.headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

/// The queries the reader sent, in order.
private final class Queries: @unchecked Sendable {
    private let lock = NSLock(); private var rows: [[String: String]] = []
    func add(_ request: URLRequest) -> [String: String] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last })
        lock.withLock { rows.append(query) }
        return query
    }
    var all: [[String: String]] { lock.withLock { rows } }
}

private func items(_ rows: [[String: Any]], total: Int? = nil) throws -> AnimeLibraryFixture.Reply {
    var body: [String: Any] = ["Items": rows]
    if let total { body["TotalRecordCount"] = total }
    return .init(data: try JSONSerialization.data(withJSONObject: body))
}
private func reader(_ queries: Queries, _ answer: @escaping @Sendable ([String: String], URLRequest) throws -> AnimeLibraryFixture.Reply) throws -> AnimeLibraryReader {
    let transport = AnimeLibraryFixture.install { request in try answer(queries.add(request), request) }
    let session = EmbySession(serverURL: "https://emby.test/emby/", userID: "user1", accessToken: "private-token", deviceID: "tv-device", serverKind: .emby)
    return AnimeLibraryReader(api: try EmbyClient(session: session, urlSession: transport))
}
private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

@Suite(.serialized) struct AnimeLibraryReaderTests {
    @Test func aLibrarysSeriesAreReadWithTheIndexFieldsAndTheUsersState() async throws {
        let queries = Queries()
        let read = try await reader(queries) { query, request in
            #expect(request.url?.path == "/emby/Users/user1/Items")
            #expect(request.value(forHTTPHeaderField: "X-Emby-Token") == "private-token")
            return try .init(data: items([
                ["Id": "101", "Name": "进击的巨人", "OriginalTitle": "進撃の巨人", "SortName": "jinjidejuren", "ProductionYear": 2013,
                 "PremiereDate": "2013-04-06T16:00:00.0000000Z", "EndDate": "2023-11-04T00:00:00.0000000Z", "CommunityRating": 8.7,
                 "ProviderIds": ["Tvdb": "267440", "tmdb": "1429"], "DateCreated": "2024-01-02T03:04:05.0000000Z",
                 "ImageTags": ["Primary": "poster-tag"], "BackdropImageTags": ["backdrop-tag", "second"],
                 "UserData": ["Played": false, "UnplayedItemCount": 12, "IsFavorite": true, "LastPlayedDate": "2026-12-01T12:00:00.0000000Z"]],
                ["Id": "102", "Name": "没有编号", "ProviderIds": ["Tmdb": "tt123"]],
            ]).data, headers: ["Date": "Wed, 09 Dec 2026 10:00:00 GMT"])
        }.works(library: "lib1", kind: .series)

        let query = try #require(queries.all.first)
        #expect(queries.all.count == 1)
        #expect(query["ParentId"] == "lib1")
        #expect(query["Recursive"] == "true")
        #expect(query["IncludeItemTypes"] == "Series")
        #expect(query["Fields"] == "OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated,UserDataLastPlayedDate")
        #expect(query["EnableUserData"] == "true")
        #expect(query["ImageTypeLimit"] == "1")
        #expect(query["EnableImageTypes"] == "Primary,Backdrop")
        #expect(query["StartIndex"] == "0")
        #expect(query["Limit"] == "2000")
        #expect(query["EnableTotalRecordCount"] == "false")
        #expect(query["MinDateLastSaved"] == nil)

        #expect(read.date == date("2026-12-09T10:00:00Z"))
        #expect(read.items.count == 2)
        let work = read.items[0]
        #expect(work.id == "101")
        #expect(work.name == "进击的巨人")
        #expect(work.originalTitle == "進撃の巨人")
        #expect(work.year == 2013)
        // Dates stay as the server wrote them: this one is the server's local midnight.
        #expect(work.premiere == "2013-04-06T16:00:00.0000000Z")
        #expect(work.rating == 8.7)
        #expect(work.tmdb == "1429")
        #expect(work.poster == "poster-tag")
        #expect(work.backdrop == "backdrop-tag")
        #expect(work.state == AnimeUserState(played: false, unplayed: 12, favorite: true, lastPlayed: "2026-12-01T12:00:00.0000000Z"))
        // Only a TMDB number is kept as one.
        #expect(read.items[1].tmdb == nil)
        #expect(read.items[1].state == AnimeUserState())
    }

    @Test func aLongListIsReadInPagesOfTwoThousand() async throws {
        let queries = Queries()
        let read = try await reader(queries) { query, _ in
            let start = Int(query["StartIndex"] ?? "") ?? -1
            let count = start == 0 ? 2000 : 3
            return try items((0..<count).map { ["Id": "s\(start + $0)", "Name": "第 \(start + $0) 部"] })
        }.works(library: "lib1", kind: .series, userState: false)
        #expect(queries.all.map { $0["StartIndex"] } == ["0", "2000"])
        #expect(queries.all.allSatisfy { $0["Limit"] == "2000" && $0["EnableUserData"] == "false" })
        #expect(queries.all.allSatisfy { $0["Fields"]?.contains("UserDataLastPlayedDate") == false })
        #expect(read.items.count == 2003)
        #expect(read.items.last?.id == "s2002")
        #expect(read.items.allSatisfy { $0.state == nil })
    }

    @Test func anOddItemOrFieldDoesNotLoseItsPage() async throws {
        let queries = Queries()
        let read = try await reader(queries) { _, _ in
            try items([
                ["Id": "1", "Name": "正常"],
                // Fields of another type read as missing.
                ["Id": "2", "Name": "古怪", "ProductionYear": "2020", "CommunityRating": "high", "ProviderIds": ["Tmdb": 55], "ImageTags": "none", "UserData": "?"],
                // An item without an id that can go into a URL is left out.
                ["Id": "a/b", "Name": "坏编号"], ["Name": "没有编号"],
            ])
        }.works(library: "lib1", kind: .series)
        #expect(read.items.map(\.id) == ["1", "2"])
        let odd = read.items[1]
        #expect(odd.year == nil && odd.rating == nil && odd.tmdb == nil && odd.poster == nil)
        #expect(odd.state == AnimeUserState())
    }

    @Test func filmsAlsoBringTheirStudiosAndDirectors() async throws {
        let queries = Queries()
        let read = try await reader(queries) { _, _ in
            try items([["Id": "m1", "Name": "你的名字。", "RunTimeTicks": 63_900_000_000, "ProviderIds": ["Tmdb": "372058"],
                        "Studios": [["Name": "CoMix Wave Films"], ["Name": ""]],
                        "People": [["Name": "新海诚", "Type": "Director"], ["Name": "神木隆之介", "Type": "Actor"], ["Type": "Director"]],
                        "UserData": ["Played": true, "PlaybackPositionTicks": 0]]])
        }.works(library: "films", kind: .movies)
        let query = try #require(queries.all.first)
        #expect(query["IncludeItemTypes"] == "Movie")
        #expect(query["Fields"] == "OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated,Studios,People,RunTimeTicks,UserDataLastPlayedDate")
        let film = try #require(read.items.first)
        #expect(film.studios == ["CoMix Wave Films"])
        #expect(film.directors == ["新海诚"])
        #expect(film.runTimeTicks == 63_900_000_000)
        #expect(film.state?.played == true)
    }

    @Test func theUsersStateOfEveryWorkIsOneLightRequest() async throws {
        let queries = Queries()
        let read = try await reader(queries) { _, _ in
            try items([["Id": "101", "UserData": ["Played": true, "UnplayedItemCount": 0]], ["Id": "102", "UserData": ["UnplayedItemCount": 3]], ["Id": "103"]])
        }.workStates(library: "lib1", kind: .series)
        let query = try #require(queries.all.first)
        #expect(query["IncludeItemTypes"] == "Series")
        #expect(query["Fields"] == "UserDataLastPlayedDate")
        #expect(query["EnableUserData"] == "true")
        #expect(query["EnableImages"] == "false")
        #expect(read.items == [AnimeWorkState(id: "101", state: .init(played: true, unplayed: 0)),
                               AnimeWorkState(id: "102", state: .init(unplayed: 3)), AnimeWorkState(id: "103", state: .init())])
    }

    @Test func seasonsKeepTheSeriesEntryTheyHangUnder() async throws {
        let queries = Queries()
        let read = try await reader(queries) { _, _ in
            try items([["Id": "s1", "SeriesId": "101", "IndexNumber": 3, "PremiereDate": "2026-10-02T00:00:00.0000000Z", "ProductionYear": 2026, "ImageTags": ["Primary": "t"]],
                       // A specials season, under an entry the library's list does not show.
                       ["Id": "s0", "SeriesId": "hidden9", "IndexNumber": 0], ["Id": "s9", "IndexNumber": 1.5]])
        }.seasons(library: "lib1")
        let query = try #require(queries.all.first)
        #expect(query["IncludeItemTypes"] == "Season")
        #expect(query["Fields"] == "PremiereDate,ProductionYear")
        #expect(query["EnableUserData"] == "false")
        #expect(query["EnableImageTypes"] == "Primary")
        #expect(query["ImageTypeLimit"] == "1")
        #expect(read.items == [
            AnimeSeason(id: "s1", seriesID: "101", number: 3, premiere: "2026-10-02T00:00:00.0000000Z", year: 2026, poster: "t"),
            AnimeSeason(id: "s0", seriesID: "hidden9", number: 0, premiere: nil, year: nil, poster: nil),
            AnimeSeason(id: "s9", seriesID: nil, number: nil, premiere: nil, year: nil, poster: nil),
        ])
    }

    @Test func episodesAreReadWholeChangedRecentOrWatched() async throws {
        let queries = Queries()
        let library = try reader(queries) { _, _ in
            try items([["Id": "e1", "SeriesId": "101", "SeasonId": "s1", "SeriesName": "进击的巨人", "ParentIndexNumber": 3, "IndexNumber": 12, "IndexNumberEnd": 13,
                        "PremiereDate": "2026-12-04T16:00:00.0000000Z", "DateCreated": "2026-12-05T02:00:00.0000000Z",
                        "UserData": ["Played": true, "LastPlayedDate": "2026-12-06T13:00:00.0000000Z"]],
                       ["Id": "e2", "SeriesId": "101", "IndexNumber": 14]])
        }
        let whole = try await library.episodes(library: "lib1")
        #expect(whole.items == [
            AnimeEpisode(id: "e1", seriesID: "101", seasonID: "s1", seriesName: "进击的巨人", season: 3, number: 12, numberEnd: 13,
                         premiere: "2026-12-04T16:00:00.0000000Z", created: "2026-12-05T02:00:00.0000000Z", played: true, lastPlayed: "2026-12-06T13:00:00.0000000Z"),
            // Without user data in the answer the state is unknown, not unwatched.
            AnimeEpisode(id: "e2", seriesID: "101", seasonID: nil, seriesName: nil, season: nil, number: 14, numberEnd: nil, premiere: nil, created: nil, played: nil, lastPlayed: nil),
        ])
        _ = try await library.episodes(library: "lib1", .changed(since: date("2026-12-09T10:00:00Z")))
        _ = try await library.episodes(library: "lib1", .aired(since: date("2026-08-11T00:00:00Z")))
        _ = try await library.episodes(library: "lib1", .played)

        let sent = queries.all
        #expect(sent.count == 4)
        for query in sent {
            #expect(query["ParentId"] == "lib1")
            #expect(query["IncludeItemTypes"] == "Episode")
            #expect(query["Fields"] == "PremiereDate,DateCreated,UserDataLastPlayedDate")
            #expect(query["EnableUserData"] == "true")
            #expect(query["EnableImages"] == "false")
            // An item query ignores IsMissing, so it is never sent.
            #expect(query["IsMissing"] == nil)
        }
        #expect(sent[0]["MinDateLastSaved"] == nil && sent[0]["MinPremiereDate"] == nil && sent[0]["IsPlayed"] == nil)
        // Changes are asked for from ten minutes before the last check.
        #expect(sent[1]["MinDateLastSaved"] == "2026-12-09T09:50:00.000Z")
        #expect(sent[2]["MinPremiereDate"] == "2026-08-11T00:00:00.000Z")
        #expect(sent[2]["MinDateLastSaved"] == nil)
        #expect(sent[3]["IsPlayed"] == "true")
        #expect(sent[3]["Filters"] == nil)
    }

    @Test func changedWorksAndSeasonsAreAskedFromBeforeTheLastCheck() async throws {
        let queries = Queries()
        let library = try reader(queries) { _, _ in try items([]) }
        _ = try await library.works(library: "lib1", kind: .series, changedSince: date("2026-12-09T10:00:00Z"))
        _ = try await library.seasons(library: "lib1", changedSince: date("2026-12-09T10:00:00Z"))
        #expect(queries.all.map { $0["MinDateLastSaved"] } == ["2026-12-09T09:50:00.000Z", "2026-12-09T09:50:00.000Z"])
    }

    @Test func entriesMissingFromTheLibrarysListAreIdentifiedFortyAtATime() async throws {
        let queries = Queries()
        let wanted = (1...85).map { "h\($0)" } + ["h1", "bad/id", ""]
        let found = try await reader(queries) { query, request in
            #expect(request.url?.path == "/emby/Users/user1/Items")
            let ids = (query["Ids"] ?? "").split(separator: ",").map(String.init)
            // One the server adds unasked is not taken.
            return try items(ids.map { ["Id": $0, "Name": "条目 " + $0, "ProviderIds": ["Tmdb": String($0.dropFirst())]] } + [["Id": "stray", "Name": "多余"]])
        }.seriesIdentities(ids: wanted)
        #expect(queries.all.count == 3)
        #expect(queries.all.map { ($0["Ids"] ?? "").split(separator: ",").count } == [40, 40, 5])
        for query in queries.all {
            #expect(query["Fields"] == "ProviderIds")
            #expect(query["EnableImages"] == "false")
            #expect(query["ParentId"] == nil)
        }
        #expect(found.count == 85)
        #expect(found.first == AnimeSeriesIdentity(id: "h1", name: "条目 h1", tmdb: "1"))
        #expect(found.last?.id == "h85")
        #expect(try await reader(Queries()) { _, _ in try items([]) }.seriesIdentities(ids: []).isEmpty)
    }

    @Test func aCountAsksForNoItemsAndTellsWhetherTheServerReportsChanges() async throws {
        let queries = Queries()
        let library = try reader(queries) { query, _ in
            // This server honours MinDateLastSaved: nothing has changed a year from now.
            try items([], total: query["MinDateLastSaved"] == nil ? 15631 : 0)
        }
        #expect(try await library.count(library: "lib1", type: .episode) == 15631)
        #expect(try await library.asksForChanges(library: "lib1", type: .episode, serverTime: date("2026-12-09T10:00:00Z")))
        let sent = queries.all
        #expect(sent.allSatisfy { $0["Limit"] == "0" && $0["EnableTotalRecordCount"] == "true" && $0["IncludeItemTypes"] == "Episode" && $0["ParentId"] == "lib1" })
        #expect(sent[0]["MinDateLastSaved"] == nil)
        #expect(sent[1]["MinDateLastSaved"] == "2027-12-09T10:00:00.000Z")

        // A server that ignores the parameter answers with everything, every time.
        let deaf = try reader(Queries()) { _, _ in try items([], total: 731) }
        #expect(try await deaf.asksForChanges(library: "lib1", type: .series, serverTime: date("2026-12-09T10:00:00Z")) == false)
        // Without a count there is nothing to check a read against.
        let silent = try reader(Queries()) { _, _ in try items([]) }
        await #expect(throws: EmbyClientError.invalidResponse) { try await silent.count(library: "lib1", type: .series) }
    }

    @Test func aLibraryIdThatCannotBeSentIsRefusedBeforeAnyRequest() async throws {
        let queries = Queries()
        let library = try reader(queries) { _, _ in try items([]) }
        await #expect(throws: CoreError.invalidRequest) { try await library.works(library: "lib/../1", kind: .series) }
        await #expect(throws: CoreError.invalidRequest) { try await library.episodes(library: "") }
        #expect(queries.all.isEmpty)
    }

    @Test func onlyTheTwoKindsOfLibraryTheWallShowsHaveAKind() {
        #expect(AnimeLibraryKind(collectionType: "tvshows") == .series)
        #expect(AnimeLibraryKind(collectionType: "movies") == .movies)
        #expect(AnimeLibraryKind(collectionType: "music") == nil)
        #expect(AnimeLibraryKind(collectionType: nil) == nil)
    }
}
