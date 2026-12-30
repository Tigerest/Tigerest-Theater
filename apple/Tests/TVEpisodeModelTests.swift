import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

@MainActor final class TVEpisodeModelTests: XCTestCase {
    private func model() async -> TVAppModel {
        _ = URLProtocol.registerClass(EpisodeFixtureProtocol.self)
        EpisodeFixtureProtocol.reset()
        let session = EmbySession(serverURL: "https://episode-fixture.invalid/proxy", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture")
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session))
        await model.start()
        addTeardownBlock { URLProtocol.unregisterClass(EpisodeFixtureProtocol.self) }
        return model
    }
    /// A list shows an episode's title for its file name; the queue, what is
    /// played and the requests keep the server's own name and id.
    func testFileNamesAreCleanedInListsAndKeptInTheQueue() async throws {
        let model = await model()
        EpisodeFixtureProtocol.fileNames = true
        await model.open(EpisodeFixtureProtocol.episode(1))
        XCTAssertEqual(model.episodeQueue.prefix(2).map(TVMedia.title), ["冬日的约定 1", "第 2 集"])
        let names = model.episodeQueue.prefix(2).map { $0["Name"].string }
        XCTAssertEqual(names, ["灯火之海 [tmdbid=100001] S01E01 - 冬日的约定 1 1080p.mkv", "Sea.of.Lamps.S01E02.1080p.WEB-DL.x265-GROUP.mkv"])
        await model.playNextEpisode()
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep2")
        XCTAssertEqual(model.player.played.last?.item["Name"].string, names[1], "What is played keeps the server's own name")
        XCTAssertEqual(model.episodeSeasons.map(TVMedia.title), ["第 1 季", "第 2 季"])
    }
    func testDeepEpisodeLoadsBoundedContextAndCorrectAdjacentEpisodes() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(500))
        XCTAssertEqual(model.episodeSeasons.count, 2)
        XCTAssertEqual(model.episodeSeasonID, "season1")
        XCTAssertEqual(model.currentEpisodeID, "ep500")
        XCTAssertTrue(model.canPlayPreviousEpisode && model.canPlayNextEpisode)
        XCTAssertTrue(model.episodeQueue.contains { TVMedia.id($0) == "ep499" })
        XCTAssertTrue(model.episodeHasMore)
        XCTAssertEqual(EpisodeFixtureProtocol.episodeOffsets, [0], "Never scan hundreds of earlier episodes to find the current one")
        await model.playPreviousEpisode()
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep499")
        XCTAssertEqual(model.player.played.last?.startSeconds, 49)
        await model.loadMoreEpisodes()
        XCTAssertEqual(EpisodeFixtureProtocol.episodeOffsets, [0, 80], "Adjacent rows must not shift the catalogue pagination offset")
        XCTAssertTrue(model.episodeQueue.contains { TVMedia.id($0) == "ep81" })
        XCTAssertEqual(Set(model.episodeQueue.map(TVMedia.id)).count, model.episodeQueue.count)
    }
    /// 选集 over the film: a long season is read to its end, and what plays next can be chosen all the while.
    func testTheOpenListIsReadToTheEndOfTheSeasonBehindTheViewersBack() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(300))
        XCTAssertEqual(model.episodeQueue.count, 83)
        let reading = Task { await model.readEpisodesOn() }
        while model.episodeHasMore {
            XCTAssertFalse(model.episodeLoading); XCTAssertTrue(model.canPlayNextEpisode && model.canPlayPreviousEpisode)
            try await Task.sleep(for: .milliseconds(5))
        }
        await reading.value
        XCTAssertEqual(EpisodeFixtureProtocol.episodeOffsets, [0, 80, 160, 240, 320, 400, 480])
        XCTAssertEqual(model.episodeQueue.map(TVMedia.id), (1...501).map { "ep\($0)" })
        XCTAssertFalse(model.episodeReading)
        // Another season chosen meanwhile ends the reading of the first.
        await model.open(EpisodeFixtureProtocol.episode(1, season: 2)); await model.open(EpisodeFixtureProtocol.episode(1))
        let again = Task { await model.readEpisodesOn() }
        while !model.episodeReading { await Task.yield() }
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.last))
        await again.value
        XCTAssertEqual(model.episodeQueue.map(TVMedia.id), ["s2ep1", "s2ep2"]); XCTAssertFalse(model.episodeReading)
    }
    /// Watched to its end, a season or a series is played from its first episode with 重播, and by nothing else.
    func testAFinishedWorkIsPlayedFromTheBeginning() async throws {
        let model = await model()
        EpisodeFixtureProtocol.finished = true
        let season: JSONValue = .object(["Id": .string("season2"), "Type": .string("Season"), "Name": .string("第 2 季"), "SeriesId": .string("show"), "UserData": .object(["Played": .bool(true)])])
        let series: JSONValue = .object(["Id": .string("show"), "Type": .string("Series"), "Name": .string("Show"), "UserData": .object(["Played": .bool(true)])])
        await model.open(season)
        XCTAssertNil(model.pageNextEpisode); XCTAssertTrue(model.pageReplay); XCTAssertEqual(model.focusTarget, "tv.detail.nextUp")
        await model.playWork(season, resume: false)
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "s2ep1"); XCTAssertEqual(model.player.played.last?.startSeconds, 0)
        model.player.stop(); let before = model.player.played.count
        await model.playWork(season)
        XCTAssertEqual(model.player.played.count, before, "The play key on a finished card opens its page")
        XCTAssertEqual(model.pages.count, 2); model.goBack(); model.goBack()
        await model.playWork(series, resume: false)
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep1", "The first season, not the specials")
        XCTAssertEqual(model.player.played.last?.startSeconds, 0)
        model.player.stop()
        EpisodeFixtureProtocol.finished = false
        await model.open(season)
        XCTAssertFalse(model.pageReplay); XCTAssertNotNil(model.pageNextEpisode)
    }
    /// 查看作品: the page of the series that lies below, or a new one over the episode.
    func testAnEpisodeLeadsToItsWork() async throws {
        let model = await model()
        let series: JSONValue = .object(["Id": .string("show"), "Type": .string("Series"), "Name": .string("Show")])
        await model.open(EpisodeFixtureProtocol.episode(3))
        await model.openWork(of: try XCTUnwrap(model.selectedItem))
        XCTAssertEqual(model.pages.map { TVMedia.id($0.item) }, ["ep3", "show"]); XCTAssertNil(model.selectedItem)
        model.goBack()
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), "ep3"); XCTAssertTrue(model.pages.isEmpty)
        model.goBack()
        await model.open(series)
        await model.open(.object(["Id": .string("season1"), "Type": .string("Season"), "Name": .string("第 1 季"), "SeriesId": .string("show")]))
        await model.open(EpisodeFixtureProtocol.episode(3))
        await model.openWork(of: try XCTUnwrap(model.selectedItem))
        XCTAssertEqual(model.pages.map { TVMedia.id($0.item) }, ["show"], "The one it was reached from, and no second one"); XCTAssertNil(model.selectedItem)
        XCTAssertEqual(model.focusTarget, "tv.item.season1")
    }
    /// The beginning of a long season does not say where the viewer is in it.
    func testTheNextEpisodeOfALongSeasonIsAskedOfTheServer() async throws {
        let model = await model()
        EpisodeFixtureProtocol.nextUp = 300
        let season: JSONValue = .object(["Id": .string("season1"), "Type": .string("Season"), "Name": .string("第 1 季"), "SeriesId": .string("show")])
        await model.open(season)
        XCTAssertEqual(model.currentPage?.items.count, 80); XCTAssertEqual(model.currentPage?.hasMore, true)
        for _ in 0..<200 where model.pageNextPending { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.pageNextEpisode?.episode["Id"].string, "ep300"); XCTAssertEqual(model.pageNextEpisode?.started, true)
        await model.playWork(season)
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep300", "The play key on its card plays the same")
    }
    /// Codex, Apple stage 5: an episode after the one open that cannot play (an id
    /// the client will not send, or a missing, virtual one) is neither the next
    /// episode nor in the season's list, and a season with such an id is not in
    /// the seasons; nothing asks the server for them. The list's next page still
    /// starts after the whole first page.
    func testAnEpisodeThatCannotPlayIsNeverOfferedNextOrInTheList() async throws {
        for odd in ["dotted", "virtual"] {
            let model = await model()
            EpisodeFixtureProtocol.oddThird = odd
            await model.open(EpisodeFixtureProtocol.episode(2))
            XCTAssertEqual(model.currentEpisodeID, "ep2", odd)
            XCTAssertTrue(model.canPlayPreviousEpisode, odd)
            XCTAssertFalse(model.canPlayNextEpisode, "no next episode that cannot play: " + odd)
            await model.playNextEpisode()
            XCTAssertTrue(model.player.played.isEmpty, odd)
            let ids = model.episodeQueue.map(TVMedia.id)
            XCTAssertFalse(ids.contains("ep.3") || ids.contains("ep3"), "not in the list: \(odd) \(ids.prefix(5))")
            XCTAssertTrue(ids.contains("ep4"), odd)
            XCTAssertFalse(model.episodeSeasons.contains { TVMedia.id($0) == "season.3" }, odd)
            await model.loadMoreEpisodes()
            XCTAssertEqual(EpisodeFixtureProtocol.episodeOffsets, [0, 80], "the next page starts after the whole first page: " + odd)
            XCTAssertNil(model.episodeError, odd)
            XCTAssertFalse(EpisodeFixtureProtocol.requested.contains { $0.contains("ep3") || $0.contains("ep.3") || $0.contains("season.3") }, "\(odd): \(EpisodeFixtureProtocol.requested)")
        }
    }
    /// The numbers of a season that is there as a whole say what comes next, not the server's order.
    func testTheNextEpisodeFollowsTheNumbersAndNotTheServersOrder() async throws {
        func neighbours(_ order: [String], of id: String) async -> (previous: String?, next: String?) {
            let model = await model()
            EpisodeFixtureProtocol.order = order
            await model.open(EpisodeFixtureProtocol.ordered(id))
            XCTAssertEqual(model.currentEpisodeID, id)
            var found: (String?, String?) = (nil, nil)
            if model.canPlayNextEpisode { await model.playNextEpisode(); found.1 = model.player.played.last?.item["Id"].string }
            await model.open(EpisodeFixtureProtocol.ordered(id))
            if model.canPlayPreviousEpisode { await model.playPreviousEpisode(); found.0 = model.player.played.last?.item["Id"].string }
            return found
        }
        func expect(_ order: [String], _ id: String, _ previous: String?, _ next: String?, line: UInt = #line) async {
            let found = await neighbours(order, of: id)
            XCTAssertEqual(found.previous, previous, "before \(id)", line: line); XCTAssertEqual(found.next, next, "after \(id)", line: line)
        }
        // Specials that the server lists by the day they were shown.
        let specials = ["ep2", "ep1", "ep4", "ep3"]
        await expect(specials, "ep1", nil, "ep2"); await expect(specials, "ep2", "ep1", "ep3")
        await expect(specials, "ep3", "ep2", "ep4"); await expect(specials, "ep4", "ep3", nil)
        // A special of another season between two episodes: the server's three items hold no neighbour of either.
        let between = ["ep11", "ep12", "sp1", "ep13"]
        await expect(between, "ep12", "ep11", "ep13"); await expect(between, "ep13", "ep12", nil)
        // A special in the season's own folder has another numbering, and the server knows its place.
        let inside = ["ep6", "own13", "ep7"]
        await expect(inside, "ep6", nil, "own13"); await expect(inside, "own13", "ep6", "ep7")
        // An episode in another folder of the season is no neighbour yet, and must not be passed over in silence.
        let apart = ["ep3", "ep4", "far5", "ep6"]
        await expect(apart, "ep4", "ep3", nil); await expect(apart, "ep6", nil, nil)
        // Without a number for each episode the server's order stays.
        await expect(["ep2", "plain7", "ep1"], "plain7", "ep2", "ep1")
    }
    func testSwitchingSeasonAndEpisodeKeepsOneDetailAndOriginalReturnFocus() async throws {
        let model = await model()
        let library: JSONValue = .object(["Id": .string("library"), "Type": .string("CollectionFolder")])
        await model.open(library)
        await model.open(EpisodeFixtureProtocol.episode(1))
        let depth = model.pages.count
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.last))
        XCTAssertEqual(model.episodeQueue.map(TVMedia.id), ["s2ep1", "s2ep2"])
        XCTAssertEqual(model.selectedItem?["Id"].string, "ep1", "Choosing a season only changes the picker")
        await model.openEpisode(try XCTUnwrap(model.episodeQueue.last))
        XCTAssertEqual(model.pages.count, depth)
        XCTAssertEqual(model.selectedItem?["Id"].string, "s2ep2")
        XCTAssertEqual(model.currentEpisodeID, "s2ep2")
        XCTAssertFalse(model.canPlayNextEpisode)
        XCTAssertEqual(TVMedia.episodeLabel(try XCTUnwrap(model.selectedItem)), "S02E02")
        model.goBack()
        XCTAssertNil(model.selectedItem)
        XCTAssertEqual(model.focusTarget, "tv.item.ep1")
    }
    func testStoppedEpisodePositionIsUsedWhenSelectingItAgain() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        model.player.onStopped?(EpisodeFixtureProtocol.episode(1), 35, 100)
        await model.playNextEpisode()
        await model.playPreviousEpisode()
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep1")
        XCTAssertEqual(model.player.played.last?.startSeconds, 35, "Use local stop progress until its server report is persisted")
    }
    func testClosingPlayerDuringPendingEpisodeSwitchDoesNotReopenIt() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        EpisodeFixtureProtocol.delayPlayback = true
        let switching = Task { await model.playNextEpisode() }
        try await Task.sleep(for: .milliseconds(40))
        model.player.stop()
        await switching.value
        XCTAssertFalse(model.player.active)
        XCTAssertEqual(model.player.played.count, 1)
        XCTAssertFalse(model.busy)
    }
    func testAutoNextStartsFromTheBeginningAndIgnoresOldGenerations() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        let first = model.player.playbackGeneration
        await model.player.onAutoNext?(first)
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep2")
        XCTAssertEqual(model.player.played.last?.startSeconds, 0)
        await model.player.onAutoNext?(first)
        XCTAssertEqual(model.player.played.count, 2)
        let second = model.player.playbackGeneration
        EpisodeFixtureProtocol.delayPlayback = true
        let advancing = Task { await model.player.onAutoNext?(second) }
        try await Task.sleep(for: .milliseconds(40))
        model.player.stop()
        await advancing.value
        XCTAssertFalse(model.player.active)
        XCTAssertEqual(model.player.played.count, 2)
    }
    func testAutoNextWaitsForTheEpisodeTheViewerAskedFor() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(2))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first { TVMedia.id($0) == "ep2" }))
        EpisodeFixtureProtocol.delayPlayback = true
        var ending = model.player.playbackGeneration
        let previous = Task { await model.playPreviousEpisode() }
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertTrue(model.busy)
        await model.player.onAutoNext?(ending)
        await previous.value
        XCTAssertEqual(model.player.played.map { $0.item["Id"].string }, ["ep2", "ep1"], "The viewer's choice plays, once")
        XCTAssertTrue(model.player.active)
        // A request that comes to nothing leaves the way to the next episode open.
        ending = model.player.playbackGeneration
        let abandoned = Task { await model.playNextEpisode() }
        try await Task.sleep(for: .milliseconds(40))
        let advancing = Task { await model.player.onAutoNext?(ending) }
        abandoned.cancel()
        await advancing.value; await abandoned.value
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep2")
        XCTAssertEqual(model.player.played.last?.startSeconds, 0)
        XCTAssertEqual(model.player.played.count, 3)
        // Leaving while it waits ends the wait and plays nothing more.
        ending = model.player.playbackGeneration
        let switching = Task { await model.playPreviousEpisode() }
        try await Task.sleep(for: .milliseconds(40))
        let waiting = Task { await model.player.onAutoNext?(ending) }
        try await Task.sleep(for: .milliseconds(20))
        model.player.stop()
        await waiting.value; await switching.value
        XCTAssertFalse(model.player.active || model.busy)
        XCTAssertEqual(model.player.played.count, 3)
    }
    func testLeavingDetailDiscardsDelayedSeasonResponse() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        EpisodeFixtureProtocol.delaySeason = true
        let selecting = Task { await model.selectEpisodeSeason(try! XCTUnwrap(model.episodeSeasons.last)) }
        try await Task.sleep(for: .milliseconds(30))
        model.goBack()
        await selecting.value
        XCTAssertNil(model.selectedItem)
        XCTAssertTrue(model.episodeQueue.isEmpty)
        XCTAssertFalse(model.episodeLoading)
    }
    func testBrowsingAnotherSeasonDoesNotRemovePlayingEpisodeNeighbors() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(2))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first { TVMedia.id($0) == "ep2" }))
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.last))
        XCTAssertEqual(model.episodeSeasonID, "season2")
        XCTAssertEqual(model.selectedItem?["Id"].string, "ep2")
        XCTAssertTrue(model.canPlayPreviousEpisode && model.canPlayNextEpisode)
        await model.playPreviousEpisode()
        XCTAssertEqual(model.player.played.last?.item["Id"].string, "ep1")
    }
    func testSwitchFailureIsVisibleWithoutStoppingCurrentEpisode() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        EpisodeFixtureProtocol.failPlayback = true
        await model.playNextEpisode()
        XCTAssertNotNil(model.episodeError)
        XCTAssertTrue(model.player.active)
        XCTAssertEqual(model.currentEpisodeID, "ep1")
        XCTAssertFalse(model.busy)
    }
    func testCancelingPickerWorkReleasesBusyAndLoadingWithoutApplyingResponse() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        EpisodeFixtureProtocol.delayPlayback = true
        let switching = Task { await model.playNextEpisode() }
        try await Task.sleep(for: .milliseconds(30))
        switching.cancel(); await switching.value
        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.player.played.count, 1)
        EpisodeFixtureProtocol.delaySeason = true
        let selecting = Task { await model.selectEpisodeSeason(try! XCTUnwrap(model.episodeSeasons.last)) }
        try await Task.sleep(for: .milliseconds(30))
        selecting.cancel(); await selecting.value
        XCTAssertFalse(model.episodeLoading)
        XCTAssertNil(model.episodeError)
        XCTAssertTrue(model.episodeQueue.isEmpty, "Canceled season response cannot populate the picker")
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.first))
        XCTAssertFalse(model.episodeQueue.isEmpty)
    }
    func testPlayerReplacementFailureRemainsVisibleAfterItsGenerationChanges() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        model.player.failNextPlayback = true
        await model.playNextEpisode()
        XCTAssertNotNil(model.episodeError)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.player.active)
        XCTAssertFalse(model.busy)
    }
    func testStopPositionSurvivesSeasonSwitchAndDetailReload() async throws {
        let model = await model()
        await model.open(EpisodeFixtureProtocol.episode(1))
        model.player.onStopped?(EpisodeFixtureProtocol.episode(1), 35, 100)
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.last))
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.first))
        await model.openEpisode(try XCTUnwrap(model.episodeQueue.first))
        XCTAssertEqual(model.selectedItem.map(TVMedia.resumeSeconds), 35)
        await model.playEpisode(try XCTUnwrap(model.episodeQueue.first))
        XCTAssertEqual(model.player.played.last?.startSeconds, 35)
    }
    func testUnknownEpisodeNumbersDoNotFabricateSeasonZero() async {
        XCTAssertNil(TVMedia.episodeLabel(.object(["Type": .string("Episode"), "IndexNumber": .number(2)])))
        XCTAssertEqual(TVMedia.episodeLabel(.object(["Type": .string("Episode"), "ParentIndexNumber": .number(0), "IndexNumber": .number(1)])), "S00E01")
    }
    func testFixtureContainsSecondSeasonAndTrustworthyDetails() async throws {
        let model = TVAppModel(fixtureMode: true)
        await model.start()
        await model.open(.object(["Id": .string("fixture.show"), "Type": .string("Series")]))
        XCTAssertEqual(model.currentPage?.items.map(TVMedia.id), ["fixture.season", "fixture.season.2"])
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        XCTAssertEqual(model.episodeQueue.map(TVMedia.id), ["fixture.episode.1", "fixture.episode.2"])
        XCTAssertEqual(EmbyMediaDetails(item: try XCTUnwrap(model.selectedItem)).genres, ["科幻", "冒险"])
        await model.selectEpisodeSeason(try XCTUnwrap(model.episodeSeasons.last))
        XCTAssertEqual(model.episodeQueue.map(TVMedia.id), ["fixture.episode.s2.1", "fixture.episode.s2.2"])
    }
}

private final class EpisodeFixtureProtocol: URLProtocol, @unchecked Sendable {
    private var delayedResponse: DispatchWorkItem?
    private static let lock = NSLock()
    private static var offsets: [Int] = []
    static var delayPlayback = false
    static var delaySeason = false
    static var failPlayback = false
    /// The episode of season 1 the server names as the next one.
    static var nextUp: Int? { get { lock.withLock { _nextUp } } set { lock.withLock { _nextUp = newValue } } }
    private static var _nextUp: Int?
    /// Every episode has been watched, and so say the series and its seasons.
    static var finished: Bool { get { lock.withLock { _finished } } set { lock.withLock { _finished = newValue } } }
    private static var _finished = false
    private static var _oddThird: String?, _fileNames = false, _requested: [String] = []
    static var episodeOffsets: [Int] { lock.withLock { offsets } }
    /// Episode 3 of season 1 (and a third season) as one that cannot play: "dotted" (an id the client will not send) or "virtual" (missing).
    static var oddThird: String? { get { lock.withLock { _oddThird } } set { lock.withLock { _oddThird = newValue } } }
    /// Every request's path and query, in order.
    static var requested: [String] { lock.withLock { _requested } }
    static func reset() { lock.withLock { offsets = []; delayPlayback = false; delaySeason = false; failPlayback = false; _oddThird = nil; _fileNames = false; _requested = []; _order = []; _nextUp = nil; _finished = false } }
    /// The server calls the episodes by their file names: the odd ones with a title in it.
    /// Season 1 as this server lists it: "ep3" is episode 3, "sp1" a special of another season, "own13" a special
    /// in the season's own folder, "far5" an episode in another folder of the season, "plain7" one without a number.
    static var order: [String] { get { lock.withLock { _order } } set { lock.withLock { _order = newValue } } }
    private static var _order: [String] = []
    static func ordered(_ id: String) -> JSONValue {
        guard case .object(var object) = episode(plain: Int(id.drop { !$0.isNumber }) ?? 1, season: 1) else { return .null }
        object["Id"] = .string(id)
        if id.hasPrefix("sp") { object["SeasonId"] = .string("season0"); object["ParentIndexNumber"] = .number(0) }
        if id.hasPrefix("own") { object["ParentIndexNumber"] = .number(0) }
        if id.hasPrefix("far") { object["SeasonId"] = .string("season1b") }
        if id.hasPrefix("plain") { object["IndexNumber"] = nil }
        return .object(object)
    }
    static var fileNames: Bool { get { lock.withLock { _fileNames } } set { lock.withLock { _fileNames = newValue } } }
    static func episode(_ n: Int, season: Int = 1) -> JSONValue {
        var plain = episode(plain: n, season: season)
        if fileNames, case .object(var object) = plain {
            let place = String(format: "S%02dE%02d", season, n)
            object["Name"] = .string(n % 2 == 1 ? "灯火之海 [tmdbid=100001] \(place) - 冬日的约定 \(n) 1080p.mkv" : "Sea.of.Lamps.\(place).1080p.WEB-DL.x265-GROUP.mkv")
            plain = .object(object)
        }
        guard season == 1, n == 3, let odd = oddThird, case .object(var object) = plain else { return plain }
        if odd == "dotted" { object["Id"] = .string("ep.3") } else { object["LocationType"] = .string("Virtual") }
        return .object(object)
    }
    private static func episode(plain n: Int, season: Int) -> JSONValue {
        .object(["Id": .string(season == 1 ? "ep\(n)" : "s2ep\(n)"), "Type": .string("Episode"), "Name": .string("Episode \(n)"),
                 "SeriesId": .string("show"), "SeasonId": .string("season\(season)"), "ParentIndexNumber": .number(Double(season)), "IndexNumber": .number(Double(n)),
                 "RunTimeTicks": .number(1_000_000_000), "UserData": .object(finished ? ["Played": .bool(true)] : ["PlaybackPositionTicks": .number(Double(n % 50) * 10_000_000)])])
    }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "episode-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, path = url.path
        Self.lock.withLock { Self._requested.append(url.path + "?" + (url.query ?? "")) }
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, new in new })
        let value: JSONValue
        var delayed = false
        if path.hasSuffix("/Views") { value = page([]) }
        else if path.hasSuffix("/Seasons") {
            value = page((1...(Self.oddThird == nil ? 2 : 3)).map { .object(["Id": .string($0 == 3 ? "season.3" : "season\($0)"), "Type": .string("Season"), "Name": .string("第 \($0) 季"), "IndexNumber": .number(Double($0)), "SeriesId": .string("show")]) })
        } else if path.hasSuffix("/Episodes") {
            let season = query["SeasonId"] == "season2" ? 2 : 1
            let count = season == 1 ? 501 : 2
            let order = Self.order
            if !order.isEmpty {
                let at = query["AdjacentTo"].map { order.firstIndex(of: $0) ?? 0 }
                value = page((at.map { Array(order[max(0, $0 - 1)...min(order.count - 1, $0 + 1)]) } ?? order).map(Self.ordered))
            } else if let adjacent = query["AdjacentTo"] {
                let n = Int(adjacent.replacingOccurrences(of: season == 1 ? "ep" : "s2ep", with: "")) ?? 1
                value = page((max(1,n-1)...min(count,n+1)).map { Self.episode($0, season: season) })
            } else {
                let start = Int(query["StartIndex"] ?? "0") ?? 0
                Self.lock.withLock { Self.offsets.append(start) }
                let limit = min(100, Int(query["Limit"] ?? "80") ?? 80)
                value = page(Array((1...count).dropFirst(start).prefix(limit)).map { Self.episode($0, season: season) }, total: count)
                delayed = Self.delaySeason && season == 2
            }
        } else if path.hasSuffix("/Items/Resume") || path.hasSuffix("/NextUp") {
            value = page(path.hasSuffix("/NextUp") ? Self.nextUp.map { [Self.episode($0)] } ?? [] : [])
        } else if path.hasSuffix("/PlaybackInfo") {
            if Self.failPlayback { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
            value = .object(["MediaSources": .array([.object(["Id": .string("source"), "SupportsDirectPlay": .bool(true)])]), "PlaySessionId": .string("play-session")])
            delayed = Self.delayPlayback
        } else if path.contains("/Items/") {
            let id = url.lastPathComponent
            if id == "show" || id.hasPrefix("season") {
                let object: [String: JSONValue] = ["Id": .string(id), "Type": .string(id == "show" ? "Series" : "Season"), "Name": .string(id), "SeriesId": .string("show"), "UserData": .object(["Played": .bool(Self.finished)])]
                reply(page: .object(object)); return
            }
            let season = id.hasPrefix("s2ep") ? 2 : 1
            let n = Int(id.replacingOccurrences(of: season == 1 ? "ep" : "s2ep", with: "")) ?? 1
            value = Self.order.isEmpty ? Self.episode(n, season: season) : Self.ordered(id)
        } else if path.hasSuffix("/Items") { value = page([Self.episode(1)]) }
        else { client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)); return }
        let send = { [weak self] in
            guard let self else { return }
            do {
                let data = try JSONEncoder().encode(value)
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
            } catch { client?.urlProtocol(self, didFailWithError: error) }
        }
        if delayed {
            let work = DispatchWorkItem(block: send)
            delayedResponse = work
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2, execute: work)
        } else { send() }
    }
    private func reply(page: JSONValue) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (try? JSONEncoder().encode(page)) ?? Data()); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { delayedResponse?.cancel(); delayedResponse = nil }
    private func page(_ items: [JSONValue], total: Int? = nil) -> JSONValue {
        .object(["Items": .array(items), "TotalRecordCount": .number(Double(total ?? items.count))])
    }
}
