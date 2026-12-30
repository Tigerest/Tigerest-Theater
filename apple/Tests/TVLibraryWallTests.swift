import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// The walls the server lists: what is asked of it, what is kept, and where
/// the focus goes, through the production TVAppModel and EmbyClient.
@MainActor final class TVLibraryWallTests: XCTestCase {
    private var suite = "", root = URL(fileURLWithPath: NSTemporaryDirectory())
    override func setUp() async throws {
        _ = URLProtocol.registerClass(WallServer.self)
        WallServer.reset()
        suite = "tv-library-wall-" + UUID().uuidString
        root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    }
    override func tearDown() async throws {
        URLProtocol.unregisterClass(WallServer.self)
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }
    private func model() async throws -> TVAppModel {
        let session = EmbySession(serverURL: "https://wall.invalid", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture", serverKind: .jellyfin)
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session), searchTables: nil, searchRoot: root, animeRoot: root, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        await model.start()
        try await eventually { !model.libraries.isEmpty }
        return model
    }
    private func eventually(_ message: String = "Expected state never arrived", _ condition: () -> Bool) async throws {
        for _ in 0..<400 { if condition() { return }; try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), message)
    }
    private func open(_ id: String, in model: TVAppModel) async throws { await model.open(try XCTUnwrap(model.libraries.first { TVMedia.id($0) == id })) }
    private func shown(_ model: TVAppModel) -> [String] { model.currentPage?.items.map(TVMedia.id) ?? [] }

    func testTheRestOfTheLibraryArrivesAheadOfTheViewer() async throws {
        let model = try await model()
        try await open("films", in: model)
        XCTAssertEqual(model.currentWall?.countText, "130 部")
        XCTAssertEqual(shown(model).count, 80)
        XCTAssertEqual(model.focusTarget, "tv.item.w000")
        // The card with the focus stays; the target does not move to the works that arrive.
        await model.loadMoreAhead()
        XCTAssertEqual(shown(model).count, 130)
        XCTAssertEqual(model.focusTarget, "tv.item.w000")
        XCTAssertEqual(model.currentPage?.hasMore, false)
        let asked = WallServer.asked().count
        await model.loadMoreAhead()
        XCTAssertEqual(WallServer.asked().count, asked, "there is nothing more")
    }

    func testWhatWasWatchedElsewhereShowsWhenTheAppComesBack() async throws {
        let model = try await model(), left = Date()
        func played(_ id: String) -> Bool? { model.currentPage?.items.first { TVMedia.id($0) == id }?["UserData"]["Played"].bool }
        try await open("films", in: model)
        WallServer.playElsewhere(5)
        let asked = WallServer.asked().count, target = model.focusTarget
        model.suspend(now: left); model.cameBack(now: left.addingTimeInterval(20))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(WallServer.asked().count, asked, "A moment is nothing to ask for")
        model.suspend(now: left); model.cameBack(now: left.addingTimeInterval(4000))
        try await eventually { played("w005") == true }
        XCTAssertEqual(model.focusTarget, target); XCTAssertFalse(model.busy)
        // A film's page, too; the wall under it on the way back.
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "w006" }))
        XCTAssertEqual(model.selectedItem?["UserData"]["Played"].bool, false)
        WallServer.playElsewhere(6); WallServer.playElsewhere(7)
        model.suspend(now: left); model.cameBack(now: left.addingTimeInterval(4000))
        try await eventually { model.selectedItem?["UserData"]["Played"].bool == true }
        XCTAssertFalse(model.busy)
        model.goBack()
        try await eventually { played("w007") == true }
    }

    func testAPartThatCannotBeReadIsSaidAndLeavesTheFocus() async throws {
        let model = try await model()
        try await open("films", in: model)
        WallServer.fail(true)
        await model.loadMoreAhead()
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.focusTarget, "tv.item.w000")
        XCTAssertEqual(shown(model).count, 80, "what was read stays")
        await model.loadMoreAhead()
        XCTAssertEqual(WallServer.asked().filter { $0["StartIndex"] == "80" }.count, 1, "not asked for over and over")
        WallServer.fail(false)
        await model.retry()
        XCTAssertNil(model.error)
        XCTAssertEqual(shown(model).count, 130)
    }

    func testAnOrderItsWayAndTheLookAreKeptForEachLibrary() async throws {
        let first = try await model()
        try await open("films", in: first)
        XCTAssertEqual(first.currentWall?.query, LibraryQuery())
        await first.setWallSort(.rating)
        XCTAssertEqual(WallServer.asked().last?["SortBy"], "CommunityRating,SortName")
        XCTAssertEqual(WallServer.asked().last?["SortOrder"], "Descending")
        await first.setWallDirection(.ascending)
        XCTAssertEqual(WallServer.asked().last?["SortOrder"], "Ascending")
        first.setWallLook(.list)
        first.goBack()
        try await open("recordings", in: first)
        XCTAssertEqual(first.currentWall?.query, LibraryQuery(), "another library has its own")
        XCTAssertEqual(first.currentWall?.shownLook, .wide, "recordings have frames for pictures")
        XCTAssertFalse(first.currentWall?.sorts.contains(.rating) ?? true)

        let again = try await model()
        try await open("films", in: again)
        XCTAssertEqual(again.currentWall?.query, LibraryQuery(sort: .rating, direction: .ascending))
        XCTAssertEqual(again.currentWall?.shownLook, .list)
        XCTAssertEqual(WallServer.asked().last?["SortOrder"], "Ascending")
        // Another order begins in its own way.
        await again.setWallSort(.recent)
        XCTAssertEqual(again.currentWall?.query, LibraryQuery(sort: .recent))
        await again.setWallDirection(.descending)
        XCTAssertEqual(again.currentWall?.query.direction, .own)
        let kept = String(decoding: UserDefaults(suiteName: suite)?.data(forKey: "tv.wall.choices") ?? Data(), as: UTF8.self)
        XCTAssertFalse(kept.isEmpty || kept.contains("wall.invalid"), "the server is not named in what is kept")
    }

    func testTheOneOrderOfEarlierVersionsIsWhereALibraryBegins() async throws {
        UserDefaults(suiteName: suite)?.set("recent", forKey: "tv.library.sort")
        let model = try await model()
        try await open("films", in: model)
        XCTAssertEqual(model.currentWall?.query.sort, .recent)
        await model.setWallSort(.name)
        model.goBack()
        try await open("films", in: model)
        XCTAssertEqual(model.currentWall?.query.sort, .name)
    }

    func testFiltersAreTheServersAndLeaveTheFocusInTheRail() async throws {
        let model = try await model()
        try await open("films", in: model)
        try await eventually { model.currentWall?.offers != nil }
        let groups = try XCTUnwrap(model.currentWall?.offers?.groups(LibraryQuery()))
        XCTAssertEqual(groups.map(\.title), ["我的状态", "年份", "类型"])
        XCTAssertEqual(groups[0].options.map(\.title), ["没看过", "看过"], "nothing is begun or marked")
        XCTAssertEqual(groups[0].options.map(\.count), [120, 10])
        XCTAssertEqual(groups[2].options.map(\.title), ["剧情", "动作"])
        await model.toggleWallFilter("state.done")
        XCTAssertEqual(WallServer.asked().last?["Filters"], "IsPlayed")
        XCTAssertEqual(model.currentWall?.countText, "10 / 130 部")
        XCTAssertEqual(model.focusTarget, "tv.item.w000", "no new target")
        await model.toggleWallFilter("state.unseen")
        XCTAssertEqual(model.currentWall?.query.filters, ["state.unseen"])
        await model.toggleWallFilter("genre.动作", focusFirst: true)
        XCTAssertEqual(WallServer.asked().last?["Genres"], "动作")
        XCTAssertEqual(model.focusTarget, "tv.item." + (shown(model).first ?? ""))
        await model.removeWallCondition("genre.动作")
        XCTAssertEqual(model.currentWall?.query.filters, ["state.unseen"])
        await model.clearWallConditions()
        XCTAssertEqual(model.currentWall?.countText, "130 部")
    }

    func testAShortcutIsDroppedByTheNextPressAndGivesBackTheKeptOrder() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.setWallSort(.release)
        try await eventually { model.currentWall?.offers != nil }
        XCTAssertEqual(model.currentWall?.presets.map(\.title), ["没看过的", "最近添加", "随机一部"])
        await model.chooseWallPreset("unseen")
        XCTAssertEqual(model.currentWall?.query, LibraryQuery(sort: .recent, filters: ["state.unseen"]))
        await model.chooseWallPreset("unseen")
        XCTAssertEqual(model.currentWall?.query, LibraryQuery(sort: .release))
        // A work far down the library opens from where it stands, and the focus comes back to where it was.
        model.point(at: "w007", on: try XCTUnwrap(model.currentPage?.id))
        model.pick = { XCTAssertEqual($0, 130); return 123 }
        await model.chooseWallPreset(LibraryPreset.random)
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), "w123")
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.item.w007")
    }

    func testBackFromASearchShowsTheLibraryAgain() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.searchWall("  Work 12 ")
        XCTAssertEqual(WallServer.asked().last?["SearchTerm"], "Work 12")
        XCTAssertEqual(model.currentWall?.countText, "找到 11 部")
        model.handleExit(from: model.navigationContext)
        try await eventually { model.currentWall?.search == "" && self.shown(model).count == 80 }
        model.handleExit(from: model.navigationContext)
        XCTAssertNil(model.currentPage)
    }

    func testAQuestionThatFailsLeavesNoWorksOfTheOneBefore() async throws {
        let model = try await model()
        try await open("films", in: model)
        WallServer.fail(true)
        await model.setWallSort(.rating)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(shown(model), [])
        WallServer.fail(false)
        await model.retry()
        XCTAssertEqual(shown(model).count, 80)
        XCTAssertEqual(WallServer.asked().last?["SortBy"], "CommunityRating,SortName")
    }

    func testAMarkTakesAWorkOutOfAWallThatIsFilteredByIt() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.toggleWallFilter("state.unseen")
        let page = try XCTUnwrap(model.currentPage), second = shown(model)[1], third = shown(model)[2]
        model.point(at: second, on: page.id)
        await model.mark(page.items[1], played: true)
        XCTAssertEqual(model.notice, "已标为已看")
        try await eventually { !self.shown(model).contains(second) }
        XCTAssertEqual(model.focusTarget, "tv.item." + third, "the focus is on the work in its place")
        XCTAssertEqual(model.currentWall?.total, 119)
        // Without such a filter the card only shows its mark.
        await model.clearWallConditions()
        let before = WallServer.asked().count
        await model.mark(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == third }), played: true)
        XCTAssertEqual(model.currentPage?.items.first { TVMedia.id($0) == third }?["UserData"]["Played"].bool, true)
        XCTAssertFalse(WallServer.asked().dropFirst(before).contains { $0["Limit"] == "100" })
        await model.mark(try XCTUnwrap(model.currentPage?.items.first), favorite: true)
        XCTAssertEqual(model.notice, "已收藏")
    }

    func testAnotherLibraryOpensInTheSamePlace() async throws {
        let model = try await model()
        XCTAssertEqual(model.wallLibraries.map(TVMedia.id), ["films", "recordings"], "music has no wall of films")
        try await open("films", in: model)
        await model.switchLibrary("recordings")
        XCTAssertEqual(model.pages.count, 1)
        XCTAssertEqual(model.currentPage.map { TVMedia.id($0.item) }, "recordings")
        XCTAssertEqual(model.currentWall?.countText, "3 项")
        XCTAssertTrue(model.wallOpensAsFolders)
        await model.openWallFolders()
        XCTAssertEqual(model.pages.count, 2)
        XCTAssertEqual(model.currentWall?.kind, .folder)
        XCTAssertEqual(WallServer.asked().last { $0["Limit"] == "80" }?["Recursive"], "false")
        XCTAssertEqual(shown(model), ["dir"])
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        XCTAssertEqual(model.currentWall?.kind, .folder)
        model.goBack(); model.goBack(); model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.library.recordings")
    }

    func testAPlayKeyPlaysAFilmFromTheServersPlaceAndOpensWhatHasNothingToPlay() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.playWork(try XCTUnwrap(model.currentPage?.items[4]))
        XCTAssertEqual(model.player.played.map { TVMedia.id($0.item) }, ["w004"])
        XCTAssertEqual(model.player.played.first?.startSeconds, 90, "the place is the server's, not the list's")
        XCTAssertNil(model.selectedItem)
        await model.playWork(try XCTUnwrap(model.currentPage?.items[4]), resume: false)
        XCTAssertEqual(model.player.played.last?.startSeconds, 0)
        await model.playWork(.object(["Id": .string("dir"), "Type": .string("Folder"), "IsFolder": .bool(true)]))
        XCTAssertEqual(model.player.played.count, 2)
        XCTAssertEqual(model.currentPage.map { TVMedia.id($0.item) }, "dir")
    }

    func testTheFavouritesAreSortedOnTheDeviceByTheRuleOfEveryClient() async throws {
        let model = try await model()
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(shown(model), ["w003", "w002", "w001"], "the latest first")
        await model.setWallSort(.rating)
        XCTAssertEqual(shown(model), ["w002", "w001", "w003"], "w003 has no score")
        await model.setWallDirection(.ascending)
        XCTAssertEqual(shown(model), ["w001", "w002", "w003"], "without a score last both ways")
        XCTAssertEqual(model.currentWall?.offers?.groups(LibraryQuery()).first?.options.map(\.title), ["没看过"], "everything here is a favourite")
        let asked = WallServer.asked().count
        await model.searchWall("work 2")
        XCTAssertEqual(shown(model), ["w002"])
        XCTAssertEqual(WallServer.asked().count, asked, "what is on the device is not asked for again")
    }

    // MARK: A reading that was cut short

    private func item(_ id: String, in model: TVAppModel) throws -> JSONValue { try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == id }) }
    private func stopWaiting(_ held: Task<Void, Never>) async { WallServer.hold(nil); await held.value }

    func testAWallLeftBeforeItWasReadIsReadOnTheReturn() async throws {
        let model = try await model(), films = try XCTUnwrap(model.libraries.first { TVMedia.id($0) == "films" })
        WallServer.hold("films")
        let opening = Task { await model.open(films) }
        try await eventually { WallServer.held() > 0 }
        await model.openSearch()
        await stopWaiting(opening)
        XCTAssertEqual(model.currentPage?.kind, .search)
        XCTAssertNil(model.pages.first?.readAt, "the answer came for a page no longer asked about")
        model.goBack()
        XCTAssertTrue(model.busy, "it does not stand empty before it is read")
        try await eventually { self.shown(model).count == 80 && !model.busy }
        // The same from the servers, which are no page.
        model.goBack()
        WallServer.hold("films")
        let again = Task { await model.open(films) }
        try await eventually { WallServer.held() > 0 }
        model.openServerSettings()
        await stopWaiting(again)
        XCTAssertEqual(shown(model), [])
        model.closeServerSettings()
        try await eventually { self.shown(model).count == 80 && !model.busy }
    }

    func testAFilterWhoseAnswerWasLeftIsAskedForAgain() async throws {
        let model = try await model()
        try await open("films", in: model)
        WallServer.hold("films")
        let asking = Task { await model.toggleWallFilter("state.done") }
        try await eventually { WallServer.held() > 0 }
        model.point(at: "w012", on: try XCTUnwrap(model.currentPage?.id))
        await model.open(try item("w012", in: model))
        await stopWaiting(asking)
        XCTAssertEqual(model.currentPage?.asking, true)
        model.goBack()
        try await eventually { model.currentPage?.asking == false }
        XCTAssertEqual(model.currentWall?.countText, "10 / 130 部")
        XCTAssertEqual(model.focusTarget, "tv.item.w012", "the work left is among them")
    }

    func testAFilmTakenBackLetsTheWallBeRead() async throws {
        let model = try await model()
        try await open("films", in: model)
        WallServer.hold("films")
        let asking = Task { await model.toggleWallFilter("state.done") }
        try await eventually { WallServer.held() > 0 }
        WallServer.hold("PlaybackInfo", also: true)
        let film = try item("w004", in: model), starting = Task { await model.playWork(film) }
        try await eventually { WallServer.held("PlaybackInfo") > 0 }
        model.player.leave()
        WallServer.hold(nil)
        await asking.value; await starting.value
        try await eventually { model.currentPage?.asking == false && !model.busy }
        XCTAssertTrue(model.player.played.isEmpty)
        XCTAssertEqual(model.currentWall?.total, 10)
    }

    /// A mark, or the report of the film before, makes the wall due while the next film is asked for: that one starts all the same.
    func testTheWallsOwnReadingNeverTakesTheFilmAway() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.toggleWallFilter("state.unseen")
        let first = try item("w001", in: model), film = try item("w004", in: model)
        WallServer.hold("PlaybackInfo")
        let starting = Task { await model.playWork(film) }
        try await eventually { WallServer.held() > 0 }
        await model.mark(first, played: true)
        XCTAssertEqual(model.currentPage?.stale, true, "it stays due")
        await stopWaiting(starting)
        XCTAssertEqual(model.player.played.map { TVMedia.id($0.item) }, ["w004"])
        model.player.onStopped?(film, 100, 6000); model.player.onStopReported?(film, try XCTUnwrap(model.client))
        try await eventually { !self.shown(model).contains("w001") && model.currentPage?.stale == false }
    }

    func testAViewerWhoWentOnIsNotTakenBack() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.toggleWallFilter("state.unseen")
        let page = try XCTUnwrap(model.currentPage).id
        model.point(at: "w001", on: page)
        WallServer.hold("films")
        await model.mark(try item("w001", in: model), played: true)
        try await eventually { model.busy }
        model.point(at: "w040", on: page)
        let before = model.focusTarget
        WallServer.hold(nil)
        try await eventually { !self.shown(model).contains("w001") }
        XCTAssertEqual(model.focusTarget, before, "the focus stays where the viewer has gone")
    }

    func testAReadingAgainThatFailsKeepsTheWorksAndThePlace() async throws {
        let model = try await model()
        try await open("films", in: model)
        await model.loadMoreAhead()
        await model.toggleWallFilter("state.unseen"); await model.loadMoreAhead()
        let page = try XCTUnwrap(model.currentPage).id, count = shown(model).count
        model.point(at: "w100", on: page)
        WallServer.fail(true)
        let target = model.focusTarget
        await model.mark(try item("w100", in: model), played: true)
        try await eventually { model.error != nil }
        XCTAssertEqual(shown(model).count, count)
        XCTAssertEqual(model.focusTarget, target, "not on 重试")
        WallServer.fail(false)
        await model.retry()
        XCTAssertNil(model.error)
        XCTAssertEqual(shown(model).count, 119, "as many as were read, and not only the first of them")
        XCTAssertEqual(model.focusTarget, "tv.item.w101")
    }

    func testASecondMarkOnItsWayIsNotSaidToBeDone() async throws {
        let model = try await model()
        try await open("films", in: model)
        let film = try item("w001", in: model)
        WallServer.hold("FavoriteItems")
        let marking = Task { await model.mark(film, favorite: true) }
        try await eventually { WallServer.held() > 0 }
        await model.mark(film, played: true)
        XCTAssertEqual(model.notice, "上一个操作还没有完成，请稍后再试")
        await stopWaiting(marking)
        XCTAssertEqual(model.notice, "已收藏")
        XCTAssertNotEqual(try item("w001", in: model)["UserData"]["Played"].bool, true)
    }

    func testAFavouriteAtRandomIsOneOfThem() async throws {
        WallServer.manyFavorites(true)
        let model = try await model()
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(shown(model).count, 80)
        let asked = WallServer.asked().count
        model.pick = { XCTAssertEqual($0, 120); return 110 }
        await model.chooseWallPreset(LibraryPreset.random)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), "w001", "the 111th of them, the latest first")
        XCTAssertEqual(WallServer.asked().count, asked, "the favourites are on the device")
    }

    func testAnErrorStaysWithItsPageAndASearchLeadsBackToTheFilm() async throws {
        let model = try await model()
        WallServer.fail(true)
        try await open("films", in: model)
        XCTAssertNotNil(model.error)
        await model.openSearch()
        XCTAssertNil(model.error, "its 重试 would do nothing here")
        WallServer.fail(false)
        model.goBack()
        try await eventually { self.shown(model).count == 80 }
        await model.open(try item("w004", in: model))
        await model.openSearch()
        XCTAssertNil(model.selectedItem)
        model.goBack()
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), "w004")
        XCTAssertEqual(model.focusTarget, "tv.search")
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.item.w004")
        XCTAssertEqual(shown(model).count, 80)
    }

    func testASeriesLeftBeforeItsSeasonsCameIsReadOnTheReturn() async throws {
        let model = try await model()
        WallServer.hold("Seasons")
        let opening = Task { await model.open(.object(["Id": .string("show"), "Name": .string("Show"), "Type": .string("Series"), "IsFolder": .bool(true)])) }
        try await eventually { WallServer.held() > 0 }
        XCTAssertNil(model.currentPage?.readAt)
        await model.openSearch()
        await stopWaiting(opening)
        model.goBack()
        XCTAssertTrue(model.busy)
        try await eventually { self.shown(model) == ["season"] }
        XCTAssertNotNil(model.currentPage?.readAt)
        // A film's page that still showed what its card knew.
        try await open("films", in: model)
        let film = try item("w004", in: model)
        XCTAssertEqual(TVMedia.resumeSeconds(film), 0)
        WallServer.hold("w004")
        let detail = Task { await model.open(film) }
        try await eventually { WallServer.held() > 0 }
        model.openServerSettings()
        await stopWaiting(detail)
        model.closeServerSettings()
        try await eventually { model.selectedItem.map(TVMedia.resumeSeconds) == 90 }
    }
}

/// A server with 130 films, three recordings in a folder and a music library.
private final class WallServer: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [[String: String]] = [], failing = false, played: Set<Int> = [], favorites: Set<Int> = [], many = false
    /// The requests whose path or library names one of these wait until they are let go.
    nonisolated(unsafe) private static var holding: [String] = [], waiting: [WallServer] = []
    static func reset() { lock.withLock { seen = []; failing = false; played = Set(0..<130).filter { $0 % 13 == 12 }; favorites = []; many = false; holding = []; waiting = [] } }
    static func playElsewhere(_ number: Int) { lock.withLock { _ = played.insert(number) } }
    static func manyFavorites(_ on: Bool) { lock.withLock { many = on } }
    static func held(_ name: String = "") -> Int { lock.withLock { waiting.filter { name.isEmpty || $0.request.url?.absoluteString.contains(name) == true }.count } }
    static func hold(_ name: String?, also: Bool = false) {
        let free: [WallServer] = lock.withLock { holding = (also ? holding : []) + (name.map { [$0] } ?? []); if name == nil { defer { waiting = [] }; return waiting }; return [] }
        for request in free { request.reply() }
    }
    /// The queries for works so far.
    static func asked() -> [[String: String]] { lock.withLock { seen.filter { $0["Limit"] != "0" } } }
    static func fail(_ on: Bool) { lock.withLock { failing = on } }

    /// Called with the lock held.
    private static func work(_ n: Int, begun: Bool = false) -> JSONValue {
        var fields: [String: JSONValue] = ["Id": .string(String(format: "w%03d", n)), "Name": .string("Work \(n)"), "SortName": .string(String(format: "work %03d", n)), "Type": .string("Movie"),
            "DateCreated": .string(String(format: "2026-01-%02dT00:00:00Z", 1 + n % 28)), "ProductionYear": .number(Double(2000 + n % 20)), "Genres": .array([.string(n % 2 == 0 ? "动作" : "剧情")]),
            "RunTimeTicks": .number(60_000_000_000), "PrimaryImageAspectRatio": .number(0.667), "ImageTags": .object(["Primary": .string("p")]),
            "UserData": .object(["Played": .bool(played.contains(n)), "IsFavorite": .bool(favorites.contains(n)), "PlaybackPositionTicks": .number(begun ? 900_000_000 : 0)])]
        if n != 3 { fields["CommunityRating"] = .number(5 + Double(n % 5) / 2) }
        return .object(fields)
    }
    private static let folder: JSONValue = .object(["Id": .string("dir"), "Name": .string("2026"), "Type": .string("Folder"), "IsFolder": .bool(true)])

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "wall.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let address = request.url?.absoluteString ?? ""
        let held = Self.lock.withLock { let held = Self.holding.contains { address.contains($0) }; if held { Self.waiting.append(self) }; return held }
        if !held { reply() }
    }
    private func reply() {
        let url = request.url!, path = url.path, method = request.httpMethod ?? "GET"
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        guard let value = Self.lock.withLock({ Self.answer(method, path, query) }) else { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONEncoder().encode(value)); client?.urlProtocolDidFinishLoading(self)
    }
    private static func page(_ items: [JSONValue], total: Int? = nil) -> JSONValue { .object(["Items": .array(items), "TotalRecordCount": .number(Double(total ?? items.count))]) }
    private static func answer(_ method: String, _ path: String, _ query: [String: String]) -> JSONValue? {
        let last = path.split(separator: "/").last.map(String.init) ?? "", number = last.hasPrefix("w") ? Int(last.dropFirst()) : nil
        if path.hasSuffix("/UserViews") {
            return page([("films", "Films", "movies"), ("recordings", "Recordings", "homevideos"), ("music", "Music", "music")].map { id, name, type in
                .object(["Id": .string(id), "Name": .string(name), "Type": .string("CollectionFolder"), "CollectionType": .string(type)]) })
        }
        if path.hasSuffix("/PlaybackInfo") {
            return .object(["PlaySessionId": .string("p"), "MediaSources": .array([.object(["Id": .string("s"), "SupportsDirectPlay": .bool(true), "Container": .string("mkv"), "MediaStreams": .array([])])])])
        }
        if let number, path.contains("PlayedItems") { if method == "POST" { played.insert(number) } else { played.remove(number) }; return .object(["Played": .bool(method == "POST")]) }
        if let number, path.contains("FavoriteItems") { if method == "POST" { favorites.insert(number) } else { favorites.remove(number) }; return .object(["IsFavorite": .bool(method == "POST")]) }
        if path.hasSuffix("/Genres") { return page([.object(["Name": .string("剧情")]), .object(["Name": .string("动作")])]) }
        if path.hasSuffix("/Years") { return page((2000..<2020).map { .object(["Name": .string(String($0))]) }) }
        if path.hasSuffix("/Items") {
            if query["IsFavorite"] == "true" {
                guard many else { return page([work(1), work(2), work(3)]) }
                let start = Int(query["StartIndex"] ?? "0") ?? 0, limit = Int(query["Limit"] ?? "100") ?? 100
                return query["IncludeItemTypes"]?.contains("Movie") == false ? page([]) : page((0..<120).dropFirst(start).prefix(limit).map { work($0) }, total: 120)
            }
            seen.append(query)
            if failing { return nil }
            let start = Int(query["StartIndex"] ?? "0") ?? 0, limit = Int(query["Limit"] ?? "100") ?? 100
            if query["ParentId"] == "recordings" {
                if query["Recursive"] == "false" { return query["IncludeItemTypes"] == nil ? page([folder]) : page([]) }
                return page((1...3).map { .object(["Id": .string("r\($0)"), "Name": .string("Recording \($0)"), "Type": .string("Video"), "PrimaryImageAspectRatio": .number(1.78), "ImageTags": .object(["Primary": .string("p")])]) })
            }
            if query["ParentId"] == "dir" { return page([]) }
            guard query["ParentId"] == "films" else { return page([]) }
            var numbers = Array(0..<130)
            for filter in (query["Filters"] ?? "").split(separator: ",") {
                numbers = numbers.filter { switch filter { case "IsPlayed": played.contains($0); case "IsUnplayed": !played.contains($0); case "IsFavorite": favorites.contains($0); default: false } }
            }
            if let genres = query["Genres"] { numbers = numbers.filter { genres.contains($0 % 2 == 0 ? "动作" : "剧情") } }
            if let term = query["SearchTerm"]?.lowercased() { numbers = numbers.filter { "work \($0)".hasPrefix(term) } }
            return page(numbers.dropFirst(start).prefix(limit).map { work($0) }, total: numbers.count)
        }
        if path.hasSuffix("/Seasons") { return page([.object(["Id": .string("season"), "Name": .string("Season 1"), "Type": .string("Season"), "IndexNumber": .number(1), "IsFolder": .bool(true)])]) }
        if let number { return work(number, begun: number == 4) }
        return page([])
    }
}
