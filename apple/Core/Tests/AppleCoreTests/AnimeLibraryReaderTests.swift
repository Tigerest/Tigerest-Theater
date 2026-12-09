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

@Suite(.serialized) struct AnimeLibraryReaderTests {
    @Test func eachListIsAskedForAsTheSharedScriptAsksForIt() async throws {
        let queries = Queries()
        let reader = try reader(queries) { query, request in
            #expect(request.url?.path == "/emby/Users/user1/Items")
            var reply = try items([["Id": "s1", "Name": "星海旅团", "ProviderIds": ["Tmdb": "9001"], "UserData": ["IsFavorite": true]], ["Id": "s2"]])
            reply.headers = ["Date": "Wed, 09 Dec 2026 12:40:00 GMT"]
            return reply
        }
        let read = try await reader.items(library: "lib1", type: .series)
        // Items come back as the server wrote them; AnimeRows keeps what the index needs.
        #expect(read.items.count == 2 && AnimeRows.series(read.items[0]).tmdb == "9001" && AnimeRows.series(read.items[0]).ud?.fav == 1)
        #expect(read.date == ISO8601DateFormatter().date(from: "2026-12-09T12:40:00Z"))
        _ = try await reader.items(library: "lib1", type: .season)
        _ = try await reader.items(library: "lib1", type: .episode)
        _ = try await reader.items(library: "lib1", type: .movie)

        let fields = ["OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated", "PremiereDate", "PremiereDate,DateCreated,UserDataLastPlayedDate",
                      "OriginalTitle,SortName,ProductionYear,PremiereDate,CommunityRating,ProviderIds,DateCreated,Genres,Studios,People,UserDataLastPlayedDate"]
        #expect(queries.all.map { $0["IncludeItemTypes"] } == ["Series", "Season", "Episode", "Movie"])
        #expect(queries.all.map { $0["Fields"] } == fields)
        #expect(queries.all.map { $0["EnableUserData"] } == ["true", "false", "true", "true"])
        #expect(queries.all.map { $0["EnableImageTypes"] } == ["Primary,Backdrop", "Primary", nil, "Primary,Backdrop"])
        #expect(queries.all[2]["EnableImages"] == "false")
        for query in queries.all {
            #expect(query["ParentId"] == "lib1" && query["Recursive"] == "true" && query["EnableTotalRecordCount"] == "false")
            #expect(query["SortBy"] == "SortName" && query["SortOrder"] == "Ascending" && query["StartIndex"] == "0" && query["Limit"] == "5000")
            #expect(query["MinDateLastSaved"] == nil && query["MinPremiereDate"] == nil && query["IsPlayed"] == nil)
        }
    }

    @Test func aLongListIsReadInPagesOfFiveThousand() async throws {
        let queries = Queries()
        let reader = try reader(queries) { query, _ in
            let start = Int(query["StartIndex"] ?? "") ?? 0, count = start == 0 ? 5000 : 12
            return try items((0..<count).map { ["Id": "e\(start + $0)"] })
        }
        let read = try await reader.items(library: "lib1", type: .episode)
        #expect(read.items.count == 5012 && AnimeRows.id(read.items[5011]["Id"]) == "e5011")
        #expect(queries.all.map { $0["StartIndex"] } == ["0", "5000"])
    }

    @Test func anEntryThatIsNoItemDoesNotLoseItsPage() async throws {
        let reader = try reader(Queries()) { _, _ in
            .init(data: Data(#"{"Items":[{"Id":"a","IndexNumber":"x","UserData":7},null,3,"text",{"Id":"b","IndexNumber":2,"ParentIndexNumber":1}]}"#.utf8))
        }
        let read = try await reader.items(library: "lib1", type: .episode)
        #expect(read.items.count == 2)
        #expect(AnimeRows.episode(read.items[0]).v.number == -1 && AnimeRows.episode(read.items[1]).v.number == 2)
    }

    @Test func aQueryNarrowsTheListOrAsksOnlyForTheUsersState() async throws {
        let queries = Queries()
        let reader = try reader(queries) { _, _ in try items([]) }
        _ = try await reader.items(library: "lib1", type: .episode, query: ["MinPremiereDate": "2026-08-11T12:40:00.000Z"])
        _ = try await reader.items(library: "lib1", type: .series, query: ["MinDateLastSaved": "2026-12-09T12:30:00.000Z"])
        var state = AnimeLibraryReader.state
        state["IsPlayed"] = "true"
        _ = try await reader.items(library: "lib1", type: .episode, query: state)
        #expect(queries.all[0]["MinPremiereDate"] == "2026-08-11T12:40:00.000Z" && queries.all[0]["Fields"] == "PremiereDate,DateCreated,UserDataLastPlayedDate")
        #expect(queries.all[1]["MinDateLastSaved"] == "2026-12-09T12:30:00.000Z" && queries.all[1]["IncludeItemTypes"] == "Series")
        // The user's state alone: no images, and of the fields only the time of the last play.
        #expect(queries.all[2]["IsPlayed"] == "true" && queries.all[2]["Fields"] == "UserDataLastPlayedDate" && queries.all[2]["EnableImages"] == "false")
        #expect(AnimeLibraryReader.stamp(Date(timeIntervalSince1970: 1_796_820_000)) == "2026-12-09T12:40:00.000Z")
    }

    @Test func aCountAsksForNoItems() async throws {
        let queries = Queries()
        let reader = try reader(queries) { query, _ in try items([], total: query["MinDateLastSaved"] == nil ? 731 : 0) }
        #expect(try await reader.total(library: "lib1", types: [.series, .season, .episode]) == 731)
        #expect(try await reader.total(library: "lib1", types: [.episode], query: ["MinDateLastSaved": "2027-12-09T12:40:00.000Z"]) == 0)
        #expect(queries.all[0]["IncludeItemTypes"] == "Series,Season,Episode" && queries.all[0]["Limit"] == "0" && queries.all[0]["EnableTotalRecordCount"] == "true")
        #expect(queries.all[0]["EnableImages"] == "false" && queries.all[0]["EnableUserData"] == "false" && queries.all[0]["ParentId"] == "lib1")
        #expect(queries.all[1]["MinDateLastSaved"] == "2027-12-09T12:40:00.000Z")
        // A server that sends no count cannot be checked against.
        let silent = try AppleCoreTests.reader(Queries()) { _, _ in try items([]) }
        await #expect(throws: EmbyClientError.self) { _ = try await silent.total(library: "lib1", types: [.movie]) }
    }

    @Test func itemsTheListLeavesOutAreIdentifiedFortyAtATime() async throws {
        let queries = Queries()
        let reader = try reader(queries) { query, _ in
            let asked = (query["Ids"] ?? "").split(separator: ",").map(String.init)
            // One of them has no TMDB id, one is not sent back, and the server adds one nobody asked about.
            var rows: [[String: Any]] = asked.filter { $0 != "h3" }.map { $0 == "h2" ? ["Id": $0, "ProviderIds": [:] as [String: Any]] : ["Id": $0, "ProviderIds": ["Tmdb": "9" + $0.dropFirst()]] }
            rows.append(["Id": "other", "ProviderIds": ["Tmdb": "1"]])
            return try items(rows)
        }
        let ids = (1...45).map { "h\($0)" } + ["h1", "bad id", ""]
        let found = try await reader.strayTmdb(ids: ids)
        #expect(queries.all.count == 2 && queries.all[0]["Ids"]?.split(separator: ",").count == 40 && queries.all[1]["Ids"]?.split(separator: ",").count == 5)
        #expect(queries.all[0]["Fields"] == "ProviderIds" && queries.all[0]["EnableUserData"] == "false" && queries.all[0]["ParentId"] == nil)
        // Every id that was asked about has an answer, so it is not asked about again; an empty one leaves it to the name.
        #expect(found.count == 45 && found["h1"] == "91" && found["h2"] == "" && found["h3"] == "" && found["h45"] == "945" && found["other"] == nil)
    }

    @Test func aLibraryIdThatCannotBeSentIsRefusedBeforeAnyRequest() async throws {
        let queries = Queries()
        let reader = try reader(queries) { _, _ in try items([]) }
        await #expect(throws: CoreError.self) { _ = try await reader.items(library: "lib/../1", type: .series) }
        await #expect(throws: CoreError.self) { _ = try await reader.total(library: "", types: [.series]) }
        #expect(queries.all.isEmpty)
    }

    @Test func onlyTheTwoKindsOfLibraryTheWallShowsHaveAKind() {
        #expect(AnimeLibraryKind(collectionType: "tvshows") == .series && AnimeLibraryKind(collectionType: "movies") == .movies)
        for other in ["music", "boxsets", "homevideos", "", nil] as [String?] { #expect(AnimeLibraryKind(collectionType: other) == nil) }
        #expect(AnimeItemType.types(of: .series) == [.series, .season, .episode] && AnimeItemType.types(of: .movies) == [.movie])
    }
}
