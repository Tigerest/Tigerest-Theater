import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// Favorite and watched changes, and 继续观看 on a series page, against two
/// servers that hold works with the same ids. Answers can be held back, so a
/// late one from the previous server, or from before a change, is exercised.
@MainActor final class TVUserDataModelTests: XCTestCase {
    private func session(_ server: String) -> EmbySession {
        EmbySession(serverURL: "https://user-data.invalid/\(server)/", userID: "user", accessToken: "fixture", deviceID: "fixture",
                    serverID: "fixture", serverKind: .emby, serverVersion: "4.9.3.0")
    }
    private func setup() async throws -> TVAppModel {
        _ = URLProtocol.registerClass(UserDataServer.self)
        UserDataServer.reset()
        addTeardownBlock { URLProtocol.unregisterClass(UserDataServer.self); UserDataServer.reset() }
        var state = ServerSessionHistory(current: session("a"))
        try state.commit(session("b"), mode: "custom")
        try state.commit(session("a"), mode: "custom")
        let suite = "tv-user-data-tests-" + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(state: state), defaults: UserDefaults(suiteName: suite)!)
        await model.start()
        return model
    }
    private func switchTo(_ server: String, _ model: TVAppModel) async throws {
        model.openServerSettings()
        await model.connectRememberedServer(try XCTUnwrap(model.rememberedServers.first { $0.address.hasSuffix("/\(server)/") }))
        XCTAssertTrue(model.session?.serverURL.hasSuffix("/\(server)/") == true)
    }
    private func eventually(_ what: String = "", _ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "never happened: " + what)
    }
    private func ids(_ model: TVAppModel) -> [String] { model.currentPage?.items.map { TVMedia.id($0) } ?? [] }

    // MARK: 继续观看

    func testTheSameSeriesOnAnotherServerNeverPlaysTheFirstServersEpisode() async throws {
        let model = try await setup()
        UserDataServer.nextUp["a"] = [UserDataServer.episode("a-ep", series: "show")]
        UserDataServer.nextUp["b"] = [UserDataServer.episode("b-ep", series: "show")]
        await model.open(UserDataServer.series("show"))
        try await eventually("a's next episode") { model.pageNextEpisode?.episode["Id"].string == "a-ep" }

        // The other server's series has the same id and answers slowly: until
        // it does, the button waits and plays nothing of the first server's.
        try await switchTo("b", model)
        UserDataServer.hold("GET /b/Users/user/Items/Resume")
        await model.open(UserDataServer.series("show"))
        XCTAssertNil(model.pageNextEpisode)
        XCTAssertTrue(model.pageNextPending)

        // And a slow answer started on the first server lands nowhere after a switch.
        try await switchTo("a", model)
        UserDataServer.hold("GET /a/Users/user/Items/Resume")
        await model.open(UserDataServer.series("show"))
        try await switchTo("b", model)
        UserDataServer.release("GET /a/")
        await model.open(UserDataServer.series("show"))
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.pageNextEpisode)
        XCTAssertTrue(model.pageNextPending)
        UserDataServer.release("GET /b/")
        try await eventually("b's next episode") { model.pageNextEpisode?.episode["Id"].string == "b-ep" }
        XCTAssertFalse(model.pageNextPending)
    }

    func testMarkingTheSeriesWatchedDropsTheOldTargetUntilTheServerAnswers() async throws {
        let model = try await setup()
        UserDataServer.nextUp["a"] = [UserDataServer.episode("e1", series: "show")]
        await model.open(UserDataServer.series("show"))
        try await eventually("first answer") { model.pageNextEpisode?.episode["Id"].string == "e1" }

        UserDataServer.nextUp["a"] = []
        UserDataServer.hold("GET /a/Users/user/Items/Resume")
        await model.setPlayed(try XCTUnwrap(model.currentPage?.item), true)
        // Asked again: the old episode can no longer be played from the button.
        XCTAssertNil(model.pageNextEpisode)
        XCTAssertTrue(model.pageNextPending)
        UserDataServer.release("GET /a/")
        try await eventually("answer") { !model.pageNextPending }
        XCTAssertNil(model.pageNextEpisode)
    }

    // MARK: Waiting marks

    func testALateWriteForThePreviousServerNeitherLandsNorEndsTheNewWait() async throws {
        let model = try await setup()
        UserDataServer.hold("POST /a/Users/user/FavoriteItems/m1")
        await model.open(UserDataServer.movie("m1"))
        let first = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), true) }
        try await eventually("a's write sent") { UserDataServer.heldCount("POST /a/") == 1 }

        try await switchTo("b", model)
        XCTAssertTrue(model.userDataPending.isEmpty)
        UserDataServer.hold("POST /b/Users/user/FavoriteItems/m1")
        await model.open(UserDataServer.movie("m1"))
        let second = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), true) }
        try await eventually("b's write sent") { UserDataServer.heldCount("POST /b/") == 1 }
        XCTAssertEqual(model.userDataPending, ["m1"])

        UserDataServer.release("POST /a/")
        await first.value
        XCTAssertEqual(model.userDataPending, ["m1"], "b's change is still waiting")
        XCTAssertNotEqual(model.selectedItem?["UserData"]["IsFavorite"].bool, true, "a's answer does not land on b's work")
        XCTAssertNil(model.userDataError)

        UserDataServer.release("POST /b/")
        await second.value
        XCTAssertTrue(model.userDataPending.isEmpty)
        XCTAssertEqual(model.selectedItem?["UserData"]["IsFavorite"].bool, true)
    }

    // MARK: Watched and unwatched

    func testUnwatchingAPartlyWatchedFilmLeavesNoProgressAnywhere() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = [UserDataServer.movie("p", percent: 35)]
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(ids(model), ["p"])
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(model.selectedItem)), .partial(0.35))

        await model.setPlayed(try XCTUnwrap(model.selectedItem), true)
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(model.selectedItem)), .played)
        // The server's answer to DELETE is empty here: the old 35 % must not come back.
        await model.setPlayed(try XCTUnwrap(model.selectedItem), false)
        for item in [model.selectedItem, model.currentPage?.items.first] {
            let item = try XCTUnwrap(item)
            XCTAssertEqual(TVMedia.watchState(item), .unplayed)
            XCTAssertEqual(item["UserData"]["PlayedPercentage"], .null)
            XCTAssertEqual(item["UserData"]["IsFavorite"].bool, true, "unrelated fields stay")
        }
        model.goBack()
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(model.currentPage?.items.first)), .unplayed)
    }

    func testAWatchedSeasonMarkedUnwatchedKeepsNoCountOfZero() async throws {
        let model = try await setup()
        await model.open(UserDataServer.series("show"))
        let season = try XCTUnwrap(model.currentPage?.items.first)
        XCTAssertEqual(TVMedia.watchState(season), .played)
        await model.setPlayed(season, false)
        let after = try XCTUnwrap(model.currentPage?.items.first)
        XCTAssertEqual(after["UserData"]["Played"].bool, false)
        XCTAssertEqual(after["UserData"]["UnplayedItemCount"], .null)
        XCTAssertEqual(TVMedia.watchState(after), .unplayed)
    }

    // MARK: 我的收藏

    func testUnfavoritingFromMyFavoritesReadsItAgainAndFocusesTheNeighbour() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = ["m0", "m1", "m2"].map { UserDataServer.movie($0) }
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(ids(model), ["m0", "m1", "m2"])

        for (removed, left, focus) in [("m1", ["m0", "m2"], "tv.item.m2"), ("m2", ["m0"], "tv.item.m0"), ("m0", [], "tv.back")] {
            await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == removed }))
            await model.setFavorite(try XCTUnwrap(model.selectedItem), false)
            XCTAssertNil(model.userDataError)
            model.goBack()
            try await eventually("list without \(removed)") { self.ids(model) == left && !model.busy }
            XCTAssertEqual(model.focusTarget, focus)
        }
    }

    func testAFailedUnfavoriteLeavesMyFavoritesAsItWas() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = ["m0", "m1"].map { UserDataServer.movie($0) }
        await model.open(EmbyHomeData.favorites)
        let reads = UserDataServer.favoriteReads
        await model.open(try XCTUnwrap(model.currentPage?.items.last))
        UserDataServer.refuseWrites = true
        await model.setFavorite(try XCTUnwrap(model.selectedItem), false)
        XCTAssertNotNil(model.userDataError)
        model.goBack()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(ids(model), ["m0", "m1"])
        XCTAssertEqual(model.focusTarget, "tv.item.m1")
        XCTAssertEqual(UserDataServer.favoriteReads, reads, "nothing changed, nothing read again")
    }

    func testAWorkWithAFavoriteEpisodeStaysAfterTheWorkIsUnfavorited() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = [UserDataServer.series("show", favorite: true), UserDataServer.episode("e2", series: "show", favorite: true)]
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(ids(model), ["show"])
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        await model.setFavorite(try XCTUnwrap(model.currentPage?.item), false)
        XCTAssertEqual(UserDataServer.favorites["a"]?.map { TVMedia.id($0) }, ["e2"])
        model.goBack()
        try await eventually("read again") { UserDataServer.favoriteReads >= 2 && !model.busy }
        XCTAssertEqual(ids(model), ["show"])
        XCTAssertEqual(model.focusTarget, "tv.item.show")
    }

    func testUnfavoritingOnASecondPageKeepsThePagesShown() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = (0..<81).map { UserDataServer.movie("m\($0)") }
        await model.open(EmbyHomeData.favorites)
        await model.loadMore()
        XCTAssertEqual(model.currentPage?.items.count, 81)
        await model.open(try XCTUnwrap(model.currentPage?.items.last))
        await model.setFavorite(try XCTUnwrap(model.selectedItem), false)
        model.goBack()
        try await eventually("read again") { model.currentPage?.items.count == 80 && !model.busy }
        XCTAssertEqual(model.focusTarget, "tv.item.m79")
        XCTAssertEqual(model.currentPage?.hasMore, false)
    }
}

/// Two Emby servers under one host, /a/ and /b/, with the same work ids.
/// A request whose "METHOD path" contains a held fragment waits for release.
private final class UserDataServer: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var holding: [String] = []
    private static var held: [(UserDataServer, String)] = []
    private static var _favorites: [String: [JSONValue]] = [:]
    private static var _nextUp: [String: [JSONValue]] = [:]
    private static var _refuseWrites = false
    private static var _favoriteReads = 0
    private var stopped = false

    static func reset() {
        lock.withLock { holding = []; held = []; _favorites = [:]; _nextUp = [:]; _refuseWrites = false; _favoriteReads = 0 }
    }
    static var favorites: [String: [JSONValue]] {
        get { lock.withLock { _favorites } }
        set { lock.withLock { _favorites = newValue } }
    }
    static var nextUp: [String: [JSONValue]] {
        get { lock.withLock { _nextUp } }
        set { lock.withLock { _nextUp = newValue } }
    }
    static var refuseWrites: Bool {
        get { lock.withLock { _refuseWrites } }
        set { lock.withLock { _refuseWrites = newValue } }
    }
    static var favoriteReads: Int { lock.withLock { _favoriteReads } }
    static func hold(_ fragment: String) { lock.withLock { holding.append(fragment) } }
    static func heldCount(_ fragment: String) -> Int { lock.withLock { held.filter { $0.1.contains(fragment) }.count } }
    static func release(_ fragment: String) {
        let ready = lock.withLock { () -> [UserDataServer] in
            holding.removeAll { $0.contains(fragment) }
            let ready = held.filter { $0.1.contains(fragment) }.map(\.0)
            held.removeAll { $0.1.contains(fragment) }
            return ready
        }
        for request in ready where !request.stopped { request.reply() }
    }

    static func movie(_ id: String, percent: Double? = nil, favorite: Bool = true) -> JSONValue {
        var data: [String: JSONValue] = ["Played": .bool(false), "IsFavorite": .bool(favorite), "PlaybackPositionTicks": .number(0)]
        if let percent { data["PlayedPercentage"] = .number(percent); data["PlaybackPositionTicks"] = .number(percent / 100 * 10_000_000_000) }
        return .object(["Id": .string(id), "Name": .string(id), "Type": .string("Movie"), "RunTimeTicks": .number(10_000_000_000),
                        "DateCreated": .string("2026-01-01T00:00:00Z"), "UserData": .object(data)])
    }
    static func series(_ id: String, favorite: Bool = false) -> JSONValue {
        .object(["Id": .string(id), "Name": .string("Show"), "Type": .string("Series"), "DateCreated": .string("2026-01-01T00:00:00Z"),
                 "UserData": .object(["Played": .bool(false), "IsFavorite": .bool(favorite), "UnplayedItemCount": .number(2)])])
    }
    static func season(_ id: String, series: String) -> JSONValue {
        .object(["Id": .string(id), "Name": .string("Season 1"), "Type": .string("Season"), "SeriesId": .string(series), "IndexNumber": .number(1),
                 "UserData": .object(["Played": .bool(true), "UnplayedItemCount": .number(0)])])
    }
    static func episode(_ id: String, series: String, favorite: Bool = false) -> JSONValue {
        .object(["Id": .string(id), "Name": .string(id), "Type": .string("Episode"), "SeriesId": .string(series), "SeriesName": .string("Show"),
                 "SeasonId": .string("s1"), "ParentIndexNumber": .number(1), "IndexNumber": .number(2), "DateCreated": .string("2026-01-02T00:00:00Z"),
                 "UserData": .object(["Played": .bool(false), "IsFavorite": .bool(favorite), "PlaybackPositionTicks": .number(0)])])
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "user-data.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let key = (request.httpMethod ?? "GET") + " " + request.url!.path
        let wait = Self.lock.withLock { () -> Bool in
            guard Self.holding.contains(where: { key.contains($0) }) else { return false }
            Self.held.append((self, key)); return true
        }
        if !wait { reply() }
    }
    override func stopLoading() { Self.lock.withLock { stopped = true } }

    private func reply() {
        let url = request.url!, method = request.httpMethod ?? "GET"
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { _, new in new }
        let parts = url.path.split(separator: "/").map(String.init)
        let server = parts.first ?? "", path = "/" + parts.dropFirst().joined(separator: "/")
        let (status, body) = Self.lock.withLock { answer(method: method, server: server, path: path, query: query) }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body); client?.urlProtocolDidFinishLoading(self)
    }
    private static func page(_ items: [JSONValue], total: Int? = nil) -> Data {
        try! JSONEncoder().encode(JSONValue.object(["Items": .array(items), "TotalRecordCount": .number(Double(total ?? items.count))]))
    }
    private static func encode(_ value: JSONValue) -> Data { try! JSONEncoder().encode(value) }

    /// Called with the lock held.
    private func answer(method: String, server: String, path: String, query: [String: String]) -> (Int, Data) {
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        if path.hasSuffix("/System/Info/Public") {
            return (200, Data(#"{"Id":"fixture","Version":"4.9.3.0","ServerName":"User data fixture"}"#.utf8))
        }
        if path.contains("/FavoriteItems/") || path.contains("/PlayedItems/") {
            if Self._refuseWrites { return (500, Data()) }
            let on = method == "POST"
            if path.contains("/FavoriteItems/") {
                if !on { Self._favorites[server]?.removeAll { TVMedia.id($0) == last } }
                return (200, Self.encode(.object(["IsFavorite": .bool(on)])))
            }
            // Unwatching answers with nothing at all, as some servers do.
            return on ? (200, Self.encode(.object(["Played": .bool(true), "PlaybackPositionTicks": .number(0)]))) : (200, Data())
        }
        if path.hasSuffix("/Items/Resume") { return (200, Self.page([])) }
        if path.hasSuffix("/Shows/NextUp") { return (200, Self.page(Self._nextUp[server] ?? [])) }
        if path.hasSuffix("/Shows/show/Seasons") { return (200, Self.page([Self.season("s1", series: "show")])) }
        if path.hasSuffix("/Items") {
            if query["IsFavorite"] == "true" {
                Self._favoriteReads += 1
                let all = Self._favorites[server] ?? [], start = Int(query["StartIndex"] ?? "0") ?? 0, limit = Int(query["Limit"] ?? "100") ?? 100
                return (200, Self.page(Array(all.dropFirst(start).prefix(limit)), total: all.count))
            }
            if let ids = query["Ids"] {
                return (200, Self.page(ids.split(separator: ",").map { $0 == "show" ? Self.series("show") : Self.movie(String($0)) }))
            }
            if query["ParentId"] == "show", query["IncludeItemTypes"] == "Episode" { return (200, Self.page([Self.episode("e2", series: "show")])) }
            return (200, Self.page([]))
        }
        if path.contains("/Items/"), method == "GET" {
            if last == "show" { return (200, Self.encode(Self.series("show"))) }
            if let favorite = (Self._favorites[server] ?? []).first(where: { TVMedia.id($0) == last }) { return (200, Self.encode(favorite)) }
            return (200, Self.encode(Self.movie(last, favorite: false)))
        }
        return (200, Self.page([]))
    }
}
