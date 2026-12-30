import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

@MainActor final class TVHomeModelTests: XCTestCase {
    private func model(homeRounds: RetryRounds? = nil) async throws -> TVAppModel {
        _ = URLProtocol.registerClass(HomeFixtureProtocol.self)
        HomeFixtureProtocol.reset()
        let session = EmbySession(serverURL: "https://home-fixture.invalid", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture")
        // The choices these tests make stay out of the machine's own defaults.
        let suite = "tv-home-model-tests-" + UUID().uuidString
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session), defaults: UserDefaults(suiteName: suite)!, homeRounds: homeRounds)
        await model.start()
        try await eventually { model.homeCards.count == 2 }
        addTeardownBlock { URLProtocol.unregisterClass(HomeFixtureProtocol.self); UserDefaults.standard.removePersistentDomain(forName: suite) }
        return model
    }
    private func eventually(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "Expected home state never arrived")
    }
    func testStoppedWorkOutsideHomeAppearsOnlyAfterReportCompletes() async throws {
        let model = try await model()
        let client = try XCTUnwrap(model.client)
        await model.open(try XCTUnwrap(model.selectedHomeLibrary))
        await model.open(HomeFixtureProtocol.movie("new"))
        model.player.onStopped?(HomeFixtureProtocol.movie("new"), 50, 100)
        model.goBack(); model.goBack()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.homeCards.map(\.id), ["old", "other"], "Keep the row until the delayed stop report finishes")
        HomeFixtureProtocol.finishStop()
        model.player.onStopReported?(HomeFixtureProtocol.movie("new"), client)
        try await eventually { model.homeCards.first?.id == "new" }
        XCTAssertEqual(model.homeCards.first?.resumeItem?["UserData"]["PlayedPercentage"].number, 50)
        XCTAssertEqual(model.focusTarget, "tv.library.library")
    }
    func testLocalProgressUpdatesExistingCardBeforeNetworkRoundTrip() async throws {
        let model = try await model()
        model.selectHomeCard("old")
        await model.open(HomeFixtureProtocol.movie("old"))
        model.player.onStopped?(HomeFixtureProtocol.movie("old"), 50, 100)
        XCTAssertEqual(model.homeCards.first?.resumeItem?["UserData"]["PlayedPercentage"].number, 50)
        XCTAssertEqual(model.selectedItem?["UserData"]["PlaybackPositionTicks"].number, 500_000_000)
    }
    func testLateStopReportDoesNotRepopulateLoggedOutHome() async throws {
        let model = try await model()
        let client = try XCTUnwrap(model.client)
        model.player.onStopped?(HomeFixtureProtocol.movie("new"), 50, 100)
        await model.logout()
        HomeFixtureProtocol.finishStop()
        model.player.onStopReported?(HomeFixtureProtocol.movie("new"), client)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(model.isAuthenticated)
        XCTAssertTrue(model.homeCards.isEmpty)
    }
    func testReturningFocusKeepsSelectedWorkDuringDirtyRefresh() async throws {
        let model = try await model()
        let client = try XCTUnwrap(model.client)
        model.selectHomeCard("other")
        await model.open(HomeFixtureProtocol.movie("other"))
        model.player.onStopped?(HomeFixtureProtocol.movie("other"), 50, 100)
        model.goBack()
        HomeFixtureProtocol.finishStop()
        model.player.onStopReported?(HomeFixtureProtocol.movie("other"), client)
        // Restoring a library focus can invoke the home view's preview callback.
        model.previewLibrary("library")
        XCTAssertEqual(model.homeCardID, "other")
        try await eventually { model.homeCards.first?.id == "new" }
        XCTAssertEqual(model.homeCardID, "other")
        XCTAssertEqual(model.focusTarget, "tv.item.other")
    }
    func testConsecutiveStopsWaitForBothReports() async throws {
        let model = try await model()
        let client = try XCTUnwrap(model.client)
        await model.open(HomeFixtureProtocol.movie("new"))
        model.player.onStopped?(HomeFixtureProtocol.movie("new"), 20, 100)
        model.player.onStopped?(HomeFixtureProtocol.movie("new"), 50, 100)
        model.goBack()
        model.player.onStopReported?(HomeFixtureProtocol.movie("new"), client)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.homeCards.map(\.id), ["old", "other"])
        HomeFixtureProtocol.finishStop()
        model.player.onStopReported?(HomeFixtureProtocol.movie("new"), client)
        try await eventually { model.homeCards.first?.id == "new" }
    }
    func testLibraryOpensRecursiveWorksAndPaginatesWithoutFolderLevel() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.open(try XCTUnwrap(model.selectedHomeLibrary))
        XCTAssertEqual(model.currentPage?.items.count, 80)
        XCTAssertEqual(model.currentPage?.items.first?["Type"].string, "Movie")
        XCTAssertEqual(model.currentPage?.hasMore, true)
        await model.loadMore()
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.currentPage?.hasMore, false)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
        await model.open(try XCTUnwrap(model.currentPage?.items.last))
        model.goBack()
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.library.library")
    }
    func testSeriesLibraryStillNavigatesSeasonsThenEpisodes() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.open(try XCTUnwrap(model.libraries.first { $0["Id"].string == "series-library" }))
        XCTAssertEqual(model.currentPage?.items.first?["Type"].string, "Series")
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        XCTAssertEqual(model.currentPage?.items.first?["Type"].string, "Season")
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        XCTAssertEqual(model.currentPage?.items.first?["Type"].string, "Episode")
        XCTAssertEqual(model.currentPage?.items.first.map(TVMedia.episodeLabel), "S01E01")
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.item.season")
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.item.show")
    }
    func testFavoriteWorksHaveBoundedPages() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(model.currentPage?.items.count, 80)
        XCTAssertEqual(model.currentPage?.hasMore, true)
        await model.loadMore()
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.currentPage?.hasMore, false)
        XCTAssertTrue(model.currentPage?.items.allSatisfy { $0["Type"].string == "Movie" } == true)
    }

    func testHomeMovieReturnsToItsLibraryAndFindsWorkAfterFirstPage() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        XCTAssertEqual(model.selectedItem?["Id"].string, "movie80")
        XCTAssertEqual(model.pages.map { TVMedia.id($0.item) }, ["library"])
        // A second callback from the now-hidden home view must not stack pages.
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        XCTAssertEqual(model.pages.count, 1)
        model.goBack()
        try await eventually { !model.busy }
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
        XCTAssertEqual(model.currentPage?.hasMore, false)
        let wallID = model.currentPage?.id
        await model.open(HomeFixtureProtocol.movie("movie80"))
        model.goBack()
        XCTAssertEqual(model.pages.count, 1)
        XCTAssertEqual(model.currentPage?.id, wallID)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.library.library")
    }

    func testHomeSeriesKeepsLibrarySeasonAndEpisodeReturnLevels() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        model.previewLibrary("series-library")
        await model.openHomeWork(HomeFixtureProtocol.series())
        XCTAssertEqual(model.pages.map { TVMedia.id($0.item) }, ["series-library", "show"])
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        model.goBack()
        XCTAssertEqual(model.currentPage?.item["Id"].string, "season")
        XCTAssertEqual(model.focusTarget, "tv.item.episode")
        model.goBack()
        XCTAssertEqual(model.currentPage?.item["Id"].string, "show")
        XCTAssertEqual(model.focusTarget, "tv.item.season")
        model.goBack()
        try await eventually { !model.busy }
        XCTAssertEqual(model.currentPage?.item["Id"].string, "series-library")
        XCTAssertEqual(model.currentPage?.items.map { TVMedia.id($0) }, ["show"])
        XCTAssertEqual(model.focusTarget, "tv.item.show")
    }

    /// The server goes away while the home page is open: its row comes by itself later, the works that are there stay,
    /// and a film that could not be started is not started behind the viewer's back.
    func testTheRowOfTheHomePageComesOnceTheServerIsThere() async throws {
        var now = 0.0
        let model = try await model(homeRounds: RetryRounds(watchesNetwork: false, now: { now }, sleep: { now += $0; try await Task.sleep(for: .milliseconds(5)) }))
        HomeFixtureProtocol.down = true; defer { HomeFixtureProtocol.down = false }
        await model.play(HomeFixtureProtocol.movie("old"), resume: true)
        XCTAssertNotNil(model.error); XCTAssertFalse(model.rounds.active)
        await model.refresh()
        XCTAssertNotNil(model.error); XCTAssertFalse(model.rounds.active, "The page is there: nothing takes it away later")
        model.previewLibrary("series-library")
        try await eventually { model.homeError == RetryRounds.words(.waiting) }
        model.homeRounds.watched = true
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertNotNil(model.homeError); XCTAssertEqual(model.homeCards, [])
        HomeFixtureProtocol.down = false
        try await eventually { model.homeError == nil && !model.homeLoading && !model.homeCards.isEmpty }
        XCTAssertEqual(model.homeLibraryID, "series-library"); XCTAssertFalse(model.homeRounds.active)
    }

    func testUnavailableReturnWallDoesNotBlockDetailAndCanRetry() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        HomeFixtureProtocol.failWall(at: 0)
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        XCTAssertEqual(model.selectedItem?["Id"].string, "movie80")
        XCTAssertNil(model.error)
        model.goBack()
        try await eventually { !model.busy }
        XCTAssertEqual(model.currentPage?.item["Id"].string, "library")
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.focusTarget, "tv.retry")
        HomeFixtureProtocol.failWall(at: nil)
        await model.retry()
        XCTAssertNil(model.selectedItem, "Retry must load the wall, not reopen the detail")
        XCTAssertNil(model.error)
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
    }

    func testReturnWallRetryResumesFailedPageWithoutLosingPosition() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        HomeFixtureProtocol.failWall(at: 80)
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        model.goBack()
        try await eventually { !model.busy }
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.currentPage?.items.count, 80)
        HomeFixtureProtocol.failWall(at: nil)
        await model.retry()
        XCTAssertNil(model.error)
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
    }

    func testRepeatedExitCallbackOnlyPopsItsOriginalPage() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.open(try XCTUnwrap(model.selectedHomeLibrary))
        await model.open(HomeFixtureProtocol.movie("movie0"))
        let detailContext = model.navigationContext
        model.handleExit(from: detailContext)
        model.handleExit(from: detailContext)
        XCTAssertEqual(model.pages.count, 1)
        XCTAssertEqual(model.currentPage?.item["Id"].string, "library")
        XCTAssertEqual(model.focusTarget, "tv.item.movie0")
        model.handleExit(from: model.navigationContext)
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertEqual(model.focusTarget, "tv.library.library")
    }

    func testHomeFavoriteReturnsToFavoritesAndRestoresLaterPage() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        // The summary entry is Continue Watching until the viewer chooses the favorites.
        model.setHomeSummary(.favorites)
        model.previewLibrary(TVMedia.id(EmbyHomeData.favorites))
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        model.goBack()
        try await eventually { !model.busy }
        XCTAssertEqual(model.currentPage?.item["kind"].string, "favorites")
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.focusTarget, "tv.item.movie80")
    }

    func testMissingHomeWorkStopsAtEndOfReturnWall() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.openHomeWork(HomeFixtureProtocol.movie("removed"))
        model.goBack()
        try await eventually { !model.busy }
        XCTAssertNil(model.error)
        XCTAssertEqual(model.currentPage?.items.count, 81)
        XCTAssertEqual(model.currentPage?.hasMore, false)
        XCTAssertEqual(model.focusTarget, "tv.item.movie0")
    }

    func testLeavingPendingReturnWallDoesNotReopenIt() async throws {
        let model = try await model()
        HomeFixtureProtocol.enablePosterWall()
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        model.goBack()
        model.goBack()
        await model.logout()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertNil(model.selectedItem)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.busy)
        XCTAssertFalse(model.isAuthenticated)
    }
    /// 重新打开引导 in 播放设置 returns to the home page from any depth.
    func testGoHomeLeavesEveryPageAndRestoresTheHomeFocus() async throws {
        let model = try await model()
        model.goHome()
        XCTAssertFalse(model.canGoBack)
        // From a work opened on the home page: its details and the library wall under it.
        await model.openHomeWork(HomeFixtureProtocol.movie("movie80"))
        XCTAssertNotNil(model.selectedItem)
        XCTAssertEqual(model.pages.count, 1)
        model.goHome()
        XCTAssertNil(model.selectedItem)
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertFalse(model.busy, "Nothing is left loading for a page that was closed")
        XCTAssertEqual(model.focusTarget, "tv.library.library")
        try await eventually { !model.homeLoading && model.homeCards.count == 2 }
        // From a library's wall and a work on it.
        await model.open(try XCTUnwrap(model.selectedHomeLibrary))
        await model.open(HomeFixtureProtocol.movie("new"))
        model.goHome()
        XCTAssertFalse(model.canGoBack)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.focusTarget, "tv.library.library")
    }
}

private final class HomeFixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var stopped = false
    private static var posterWall = false
    private static var failedWallOffset: Int?
    static func reset() { lock.withLock { stopped = false; posterWall = false; failedWallOffset = nil } }
    static func finishStop() { lock.withLock { stopped = true } }
    static func enablePosterWall() { lock.withLock { posterWall = true } }
    nonisolated(unsafe) static var down = false
    static func failWall(at offset: Int?) { lock.withLock { failedWallOffset = offset } }
    static func series() -> JSONValue { .object(["Id": .string("show"), "Name": .string("Show"), "Type": .string("Series")]) }
    static func movie(_ id: String) -> JSONValue {
        .object(["Id": .string(id), "Name": .string(id), "SortName": .string(String(id.prefix { !$0.isNumber }) + String(format: "%03d", Int(id.drop { !$0.isNumber }) ?? 0)), "Type": .string("Movie"), "DateCreated": .string("2026-01-01T00:00:00Z"),
                 "RunTimeTicks": .number(1_000_000_000), "UserData": .object(["PlaybackPositionTicks": .number(0), "PlayedPercentage": .number(0), "Played": .bool(false)])])
    }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "home-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, path = url.path
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, new in new })
        if Self.down { client?.urlProtocol(self, didFailWithError: URLError(.timedOut)); return }
        let (afterStop, posterWall) = Self.lock.withLock { (Self.stopped, Self.posterWall) }
        if query["SortBy"] == "SortName", query["ParentId"] == "library",
           let failedOffset = Self.lock.withLock({ Self.failedWallOffset }), Int(query["StartIndex"] ?? "0") == failedOffset {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
        }
        let value: JSONValue
        if path.hasSuffix("/Views") {
            value = page([.object(["Id": .string("library"), "Name": .string("Movies"), "Type": .string("CollectionFolder"), "CollectionType": .string("movies")]),
                          .object(["Id": .string("series-library"), "Name": .string("Anime"), "Type": .string("CollectionFolder"), "CollectionType": .string("tvshows")])])
        } else if path.hasSuffix("/Shows/show/Seasons") {
            value = page([.object(["Id": .string("season"), "Name": .string("Season 1"), "Type": .string("Season"), "SeriesId": .string("show")])])
        } else if path.hasSuffix("/Shows/show/Episodes"), query["SeasonId"] == "season" {
            value = page([.object(["Id": .string("episode"), "Name": .string("Episode 1"), "Type": .string("Episode"), "ParentIndexNumber": .number(1), "IndexNumber": .number(1)])])
        } else if path.hasSuffix("/Items/Resume") {
            var recent = Self.movie("new").object!
            recent["UserData"] = .object(["PlaybackPositionTicks": .number(500_000_000), "PlayedPercentage": .number(50), "LastPlayedDate": .string("2026-10-15T00:00:00Z"), "Played": .bool(false)])
            value = page(afterStop ? [.object(recent)] : [])
        } else if path.hasSuffix("/Items") {
            if posterWall, query["Recursive"] == "false" {
                value = page([.object(["Id": .string("server-folder"), "Name": .string("Anime Files"), "Type": .string("Folder"), "IsFolder": .bool(true)])])
            } else if posterWall, query["ParentId"] == "series-library", query["Recursive"] == "true", query["IncludeItemTypes"] == "Series" {
                value = page([.object(["Id": .string("show"), "Name": .string("Show"), "Type": .string("Series")])])
            } else if posterWall, query["IsFavorite"] == "true" || (query["Recursive"] == "true" && query["IncludeItemTypes"] == "Movie") {
                let start = Int(query["StartIndex"] ?? "0") ?? 0, limit = Int(query["Limit"] ?? "80") ?? 80
                let movies = (0..<81).map { Self.movie("movie\($0)") }
                value = .object(["Items": .array(Array(movies.dropFirst(start).prefix(limit))), "TotalRecordCount": .number(81)])
            } else {
                value = page(query["IsPlayed"] == "true" ? [] : [Self.movie("old"), Self.movie("other")])
            }
        } else if path.contains("/Items/") {
            if url.lastPathComponent == "show" { value = .object(["Id": .string("show"), "Name": .string("Show"), "Type": .string("Series")]) }
            else if url.lastPathComponent == "season" { value = .object(["Id": .string("season"), "Name": .string("Season 1"), "Type": .string("Season"), "SeriesId": .string("show")]) }
            else { value = Self.movie(url.lastPathComponent) }
        } else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)); return
        }
        do {
            let data = try JSONEncoder().encode(value)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
    private func page(_ items: [JSONValue]) -> JSONValue { .object(["Items": .array(items), "TotalRecordCount": .number(Double(items.count))]) }
}

// 2.8.1 saved a Jellyfin session with its server ID but without the server kind.
extension TVHomeModelTests {
    private func oldJellyfinSession() throws -> EmbySession {
        try JSONDecoder().decode(EmbySession.self, from: Data(#"{"serverURL":"https://jellyfin-fixture.invalid","userID":"user","accessToken":"fixture","deviceID":"fixture","serverID":"jellyfin-server"}"#.utf8))
    }

    func testSavedJellyfinSessionWithoutKindIsCompletedBeforeItsFirstRequest() async throws {
        _ = URLProtocol.registerClass(JellyfinFixtureProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(JellyfinFixtureProtocol.self) }
        JellyfinFixtureProtocol.reset()
        let saved = TVSavedSessions(), session = try oldJellyfinSession()
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session, saved: saved))
        await model.start()
        try await eventually { JellyfinFixtureProtocol.requests().contains { $0.path == "/UserViews" } }
        XCTAssertEqual(saved.sessions.count, 1)
        let completed = try XCTUnwrap(saved.sessions.last)
        XCTAssertEqual(completed.serverKind, .jellyfin)
        XCTAssertEqual(completed.serverVersion, "12.2.0")
        XCTAssertEqual(completed.serverID, "jellyfin-server")
        XCTAssertEqual(completed.serverURL, "https://jellyfin-fixture.invalid")
        XCTAssertEqual(completed.userID, "user")
        XCTAssertEqual(completed.accessToken, "fixture")
        XCTAssertEqual(completed.deviceID, "fixture")
        XCTAssertEqual(model.session?.kind, .jellyfin)
        // Jellyfin 12 answers 401 to X-Emby-Token; every account request uses Authorization.
        let account = JellyfinFixtureProtocol.requests().filter { $0.path != "/System/Info/Public" }
        XCTAssertFalse(account.isEmpty)
        for request in account {
            XCTAssertTrue(request.authorization?.contains("Token=\"fixture\"") == true, request.path)
            XCTAssertNil(request.embyToken, request.path)
        }
    }

    func testSignOutWhileServerIsIdentifiedSavesNothing() async throws {
        _ = URLProtocol.registerClass(JellyfinFixtureProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(JellyfinFixtureProtocol.self) }
        JellyfinFixtureProtocol.reset(holdingInfo: true)
        let saved = TVSavedSessions(), session = try oldJellyfinSession()
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session, saved: saved))
        let starting = Task { await model.start() }
        try await eventually { JellyfinFixtureProtocol.isHoldingInfo() }
        await model.logout()
        JellyfinFixtureProtocol.releaseInfo()
        await starting.value
        XCTAssertTrue(saved.sessions.isEmpty)
        XCTAssertNil(model.session)
        XCTAssertFalse(JellyfinFixtureProtocol.requests().contains { $0.path == "/UserViews" })
    }

    func testUnansweredServerInfoLeavesTheSessionForTheNextStart() async throws {
        _ = URLProtocol.registerClass(HomeFixtureProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(HomeFixtureProtocol.self) }
        HomeFixtureProtocol.reset()
        let saved = TVSavedSessions()
        // The fixture does not answer System/Info/Public.
        let session = EmbySession(serverURL: "https://home-fixture.invalid", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture")
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session, saved: saved))
        await model.start()
        try await eventually { model.homeCards.count == 2 }
        XCTAssertTrue(saved.sessions.isEmpty, "a failed request is not saved as the server kind")
        XCTAssertNil(model.session?.serverKind)
    }

    func testRetryIdentifiesAnOldSessionAfterPublicInfoRecovers() async throws {
        _ = URLProtocol.registerClass(JellyfinFixtureProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(JellyfinFixtureProtocol.self) }
        JellyfinFixtureProtocol.reset(infoFailures: 1)
        let saved = TVSavedSessions(), session = try oldJellyfinSession()
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session, saved: saved))
        await model.start()
        XCTAssertNotNil(model.error)
        XCTAssertTrue(saved.sessions.isEmpty)
        let previousRequests = JellyfinFixtureProtocol.requests().count

        await model.retry()

        XCTAssertNil(model.error, "The visible retry must recover without quitting the application")
        XCTAssertEqual(model.session?.serverKind, .jellyfin)
        XCTAssertEqual(saved.sessions.count, 1)
        XCTAssertEqual(saved.sessions.last?.accessToken, session.accessToken)
        let retried = Array(JellyfinFixtureProtocol.requests().dropFirst(previousRequests))
        XCTAssertEqual(retried.first?.path, "/System/Info/Public")
        XCTAssertTrue(retried.contains { $0.path == "/UserViews" })
        for request in retried where request.path != "/System/Info/Public" {
            XCTAssertTrue(request.authorization?.contains("Token=\"fixture\"") == true, request.path)
            XCTAssertNil(request.embyToken, request.path)
        }
    }

    func testAFreshStartMigratesTheUnchangedSessionAfterPublicInfoRecovers() async throws {
        _ = URLProtocol.registerClass(JellyfinFixtureProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(JellyfinFixtureProtocol.self) }
        JellyfinFixtureProtocol.reset(infoFailures: 1)
        let saved = TVSavedSessions(), session = try oldJellyfinSession()
        let store = TVSessionStore(initialSession: session, saved: saved)
        let first = TVAppModel(fixtureMode: false, store: store)
        await first.start()
        XCTAssertNotNil(first.error)
        XCTAssertTrue(saved.sessions.isEmpty)

        let restarted = TVAppModel(fixtureMode: false, store: store)
        await restarted.start()

        XCTAssertNil(restarted.error)
        XCTAssertEqual(saved.sessions.count, 1)
        let migrated = try XCTUnwrap(saved.sessions.last)
        XCTAssertEqual(migrated.serverKind, .jellyfin)
        XCTAssertEqual(migrated.serverURL, session.serverURL)
        XCTAssertEqual(migrated.serverID, session.serverID)
        XCTAssertEqual(migrated.userID, session.userID)
        XCTAssertEqual(migrated.deviceID, session.deviceID)
        XCTAssertEqual(migrated.accessToken, session.accessToken)
        let subsequent = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: migrated, saved: saved))
        await subsequent.start()
        XCTAssertNil(subsequent.error)
        XCTAssertEqual(subsequent.session?.serverKind, .jellyfin)
        XCTAssertEqual(saved.sessions.count, 1, "An already migrated session is not rewritten")
    }

    func testSignOutDuringRetryDoesNotRestoreTheOldSession() async throws {
        try await retryInterruptedByServerChange(signOut: true)
    }

    func testServerSelectionDuringRetryDoesNotSaveTheOldSession() async throws {
        try await retryInterruptedByServerChange(signOut: false)
    }

    private func retryInterruptedByServerChange(signOut: Bool) async throws {
        _ = URLProtocol.registerClass(JellyfinFixtureProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(JellyfinFixtureProtocol.self) }
        JellyfinFixtureProtocol.reset(infoFailures: 1)
        let saved = TVSavedSessions(), session = try oldJellyfinSession()
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session, saved: saved))
        await model.start()
        XCTAssertNotNil(model.error)
        JellyfinFixtureProtocol.reset(holdingInfo: true)

        let retrying = Task { await model.retry() }
        try await eventually { JellyfinFixtureProtocol.isHoldingInfo() }
        if signOut { await model.logout() }
        else { model.selectServer(.selfHosted); model.serverURL = "https://next.invalid" }
        JellyfinFixtureProtocol.releaseInfo()
        await retrying.value

        XCTAssertTrue(saved.sessions.isEmpty)
        XCTAssertNil(model.session?.serverKind)
        if signOut { XCTAssertNil(model.session) }
        else { XCTAssertEqual(model.serverURL, "https://next.invalid") }
        XCTAssertFalse(JellyfinFixtureProtocol.requests().contains { $0.path == "/UserViews" })
    }
}

private final class JellyfinFixtureProtocol: URLProtocol, @unchecked Sendable {
    struct Seen { let path: String; let authorization: String?; let embyToken: String? }
    private static let lock = NSLock()
    private static var seen: [Seen] = []
    private static var holdInfo = false
    private static var infoFailures = 0
    private static var held: JellyfinFixtureProtocol?
    private static let info = #"{"ServerName":"Jellyfin Fixture","Version":"12.2.0","ProductName":"Jellyfin Server","Id":"jellyfin-server"}"#
    static func reset(holdingInfo: Bool = false, infoFailures: Int = 0) {
        lock.withLock { seen = []; holdInfo = holdingInfo; held = nil; Self.infoFailures = infoFailures }
    }
    static func requests() -> [Seen] { lock.withLock { seen } }
    static func isHoldingInfo() -> Bool { lock.withLock { held != nil } }
    static func releaseInfo() {
        let request = lock.withLock { () -> JellyfinFixtureProtocol? in
            let request = held
            held = nil; holdInfo = false
            return request
        }
        request?.reply(200, info)
    }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "jellyfin-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url?.path ?? ""
        let authorization = request.value(forHTTPHeaderField: "Authorization"), embyToken = request.value(forHTTPHeaderField: "X-Emby-Token")
        let hold = Self.lock.withLock { () -> Bool in
            Self.seen.append(Seen(path: path, authorization: authorization, embyToken: embyToken))
            guard path == "/System/Info/Public", Self.holdInfo else { return false }
            Self.held = self
            return true
        }
        if hold { return }
        if path == "/System/Info/Public" {
            let unavailable = Self.lock.withLock { () -> Bool in
                guard Self.infoFailures > 0 else { return false }
                Self.infoFailures -= 1
                return true
            }
            reply(unavailable ? 503 : 200, unavailable ? "{}" : Self.info)
            return
        }
        // Jellyfin 12 disables the legacy X-Emby-* headers by default.
        guard embyToken == nil, authorization?.contains("Token=\"fixture\"") == true else { reply(401, "{}"); return }
        reply(200, #"{"Items":[],"TotalRecordCount":0}"#)
    }
    override func stopLoading() {}
    private func reply(_ status: Int, _ body: String) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
