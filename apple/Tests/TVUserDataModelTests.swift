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

    /// Codex, Apple stage 4: what 继续观看 picks on a season page, and on a
    /// series page from its first season when the server names nothing, is an
    /// episode the client will ask for: one stopped midway whose id has a dot
    /// is passed over for the next.
    func testContinueWatchingPicksOnlyEpisodesTheClientWillAskFor() async throws {
        let model = try await setup()
        guard case .object(var dotted) = UserDataServer.episode("e.1", series: "show") else { return XCTFail() }
        dotted["IndexNumber"] = .number(1)
        dotted["UserData"] = .object(["Played": .bool(false), "PlaybackPositionTicks": .number(3_000_000_000)])
        UserDataServer.seasonEpisodes = [.object(dotted), UserDataServer.episode("e2", series: "show")]
        await model.open(UserDataServer.series("show"))
        try await eventually("the series' answer") { !model.pageNextPending }
        XCTAssertEqual(model.pageNextEpisode?.episode["Id"].string, "e2")
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        XCTAssertEqual(model.currentPage?.item["Type"].string, "Season")
        try await eventually("the season's episodes") { model.currentPage?.items.count == 2 && !model.busy }
        XCTAssertEqual(model.pageNextEpisode?.episode["Id"].string, "e2")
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

    /// Codex, Apple stage 4: the unfavorite is answered after Back. The page
    /// showing is read again then, the focus in the work's place, and the next
    /// page is never cut from the new reading at the old count.
    func testAnUnfavoriteAnsweredAfterBackRefreshesThePageShown() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = (0..<81).map { UserDataServer.movie("m\($0)") }
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(model.currentPage?.items.count, 80)
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "m1" }))
        UserDataServer.hold("DELETE /a/Users/user/FavoriteItems/m1")
        let write = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), false) }
        try await eventually("the write is out") { UserDataServer.heldCount("DELETE /a/") == 1 }
        model.goBack()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(ids(model).contains("m1"), "nothing changed yet")
        UserDataServer.release("DELETE /a/")
        await write.value
        try await eventually("read again") { !self.ids(model).contains("m1") && !model.busy }
        XCTAssertEqual(ids(model).count, 80)
        XCTAssertEqual(ids(model).last, "m80", "the 81st work moves up")
        XCTAssertEqual(model.focusTarget, "tv.item.m2", "the focus is on the work in m1's place")
        XCTAssertEqual(model.currentPage?.hasMore, false)
        await model.loadMore()
        XCTAssertEqual(Set(ids(model)).count, ids(model).count, "no work twice")
        XCTAssertEqual(ids(model).count, 80)
    }

    /// The same, with the next page asked for before the new reading: the pages
    /// shown are replaced with it whole rather than joined at the old count.
    func testTheNextPageOfStaleFavoritesIsNeverCutAtTheOldCount() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = (0..<81).map { UserDataServer.movie("m\($0)") }
        await model.open(EmbyHomeData.favorites)
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "m1" }))
        UserDataServer.hold("DELETE /a/Users/user/FavoriteItems/m1")
        let write = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), false) }
        try await eventually("the write is out") { UserDataServer.heldCount("DELETE /a/") == 1 }
        model.goBack()
        // The server has dropped m1 (its answer is held), and the page is asked for more.
        UserDataServer.favorites["a"]?.removeAll { TVMedia.id($0) == "m1" }
        UserDataServer.hold("GET /a/Users/user/Items")
        await model.loadMore()
        UserDataServer.release("DELETE /a/")
        await write.value
        UserDataServer.release("GET /a/")
        try await eventually("read again") { !self.ids(model).contains("m1") && !model.busy }
        XCTAssertEqual(Set(ids(model)).count, ids(model).count, "no work twice")
        XCTAssertTrue(ids(model).contains("m80"), "the 81st work is shown: \(ids(model).suffix(3))")
        XCTAssertEqual(ids(model).count, 80)
    }

    /// Back on the home before the answer: the home is read again once it comes.
    func testAChangeAnsweredAfterReturningHomeReadsTheHomeAgain() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = ["m0", "m1"].map { UserDataServer.movie($0) }
        await model.open(EmbyHomeData.favorites)
        await model.open(try XCTUnwrap(model.currentPage?.items.last))
        UserDataServer.hold("DELETE /a/Users/user/FavoriteItems/m1")
        let write = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), false) }
        try await eventually("the write is out") { UserDataServer.heldCount("DELETE /a/") == 1 }
        model.goBack(); model.goBack()
        XCTAssertFalse(model.canGoBack)
        try await eventually("home settled") { !model.homeLoading }
        let before = UserDataServer.answered.count
        UserDataServer.release("DELETE /a/")
        await write.value
        try await eventually("the home is read again") { UserDataServer.answered.dropFirst(before).contains { !$0.contains("/FavoriteItems/") } && !model.homeLoading }
    }

    /// Codex, Apple stage 4: a favorite answered after the episode's season was
    /// marked watched takes only its own field: the episode stays watched, its
    /// progress is not put back, and it is a favorite.
    func testAFavoriteAnsweredAfterTheSeasonWasMarkedKeepsTheNewMark() async throws {
        let model = try await setup()
        guard case .object(var episode) = UserDataServer.episode("e2", series: "show") else { return XCTFail() }
        episode["UserData"] = .object(["Played": .bool(false), "IsFavorite": .bool(false), "PlaybackPositionTicks": .number(3_000_000_000), "PlayedPercentage": .number(30)])
        // (The fixture answers a read of an item from this list.)
        UserDataServer.favorites["a"] = [.object(episode)]
        await model.open(.object(episode))
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(model.selectedItem)), .partial(0.3))
        UserDataServer.hold("POST /a/Users/user/FavoriteItems/e2")
        let favorite = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), true) }
        try await eventually("the favorite is out") { UserDataServer.heldCount("POST /a/Users/user/FavoriteItems") == 1 }
        await model.setPlayed(UserDataServer.season("s1", series: "show"), true)
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(model.selectedItem)), .played)
        UserDataServer.release("POST /a/Users/user/FavoriteItems")
        await favorite.value
        let after = try XCTUnwrap(model.selectedItem)
        XCTAssertEqual(after["UserData"]["IsFavorite"].bool, true)
        XCTAssertEqual(TVMedia.watchState(after), .played, "the season's mark stays")
        XCTAssertEqual(after["UserData"]["PlaybackPositionTicks"].number, 0, "the old progress does not come back")
    }

    /// Codex, Apple stage 5: the reading again that Back starts is held, a card
    /// is opened meanwhile (that reading no longer counts), and only then does it
    /// come. Back again, 我的收藏 is read again: no m1, the 81st moves up, the
    /// order kept and the focus on the work returned from.
    func testAnInterruptedReadingOfMyFavoritesIsDoneAgainOnReturn() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = (0..<81).map { UserDataServer.movie("m\($0)") }
        await model.open(EmbyHomeData.favorites)
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "m1" }))
        await model.setFavorite(try XCTUnwrap(model.selectedItem), false)
        XCTAssertNil(model.userDataError)
        UserDataServer.hold("GET /a/Users/user/Items$")
        model.goBack()
        try await eventually("the reading again is out") { UserDataServer.heldCount("GET /a/Users/user/Items") == 1 }
        // The cards shown can still be opened; m2's page makes the held reading stale.
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "m2" }))
        XCTAssertEqual(model.selectedItem.map { TVMedia.id($0) }, "m2")
        UserDataServer.release("GET /a/Users/user/Items")
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(model.selectedItem.map { TVMedia.id($0) }, "m2", "the late reading leaves the page open alone")
        model.goBack()
        try await eventually("read again on return") { !self.ids(model).contains("m1") && !model.busy }
        XCTAssertEqual(ids(model), ["m0"] + (2..<81).map { "m\($0)" }, "no m1, the 81st moves up, the order kept")
        XCTAssertEqual(model.focusTarget, "tv.item.m2")
        XCTAssertEqual(model.currentPage?.hasMore, false)
    }

    /// A reading of 我的收藏 that began before a later change was answered is not
    /// the page after that change: the page stays due to be read again.
    func testAReadingOlderThanAChangeDoesNotSettleMyFavorites() async throws {
        let model = try await setup()
        UserDataServer.favorites["a"] = (0..<81).map { UserDataServer.movie("m\($0)") }
        await model.open(EmbyHomeData.favorites)
        // m1 unfavorited: the page is due to be read again; its next page reads it whole.
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "m1" }))
        await model.setFavorite(try XCTUnwrap(model.selectedItem), false)
        // m3's unfavorite goes out from its page and is held; back on the list, the reading is held too.
        model.goBack()
        try await eventually("read again") { !self.ids(model).contains("m1") && !model.busy }
        await model.open(try XCTUnwrap(model.currentPage?.items.first { TVMedia.id($0) == "m3" }))
        UserDataServer.hold("DELETE /a/Users/user/FavoriteItems/m3")
        let write = Task { await model.setFavorite(try! XCTUnwrap(model.selectedItem), false) }
        try await eventually("the write is out") { UserDataServer.heldCount("DELETE /a/") == 1 }
        UserDataServer.hold("GET /a/Users/user/Items$")
        model.goBack()
        // The server has taken m3 away; the reading that began before the answer is let through after it.
        UserDataServer.favorites["a"]?.removeAll { TVMedia.id($0) == "m3" }
        UserDataServer.release("DELETE /a/")
        await write.value
        UserDataServer.release("GET /a/Users/user/Items")
        try await eventually("settled") { !self.ids(model).contains("m3") && !model.busy }
        XCTAssertEqual(ids(model), ["m0", "m2"] + (4..<81).map { "m\($0)" })
        XCTAssertEqual(model.focusTarget, "tv.item.m4")
    }

    /// Codex, Apple stage 5: the work's page shows the list's copy at once and
    /// reads the whole work. Marked watched and favorite while that reading is
    /// out, the marks stay once it comes; the rest of the reading is shown.
    func testMarksMadeWhileTheWorkIsReadStayWhenTheReadingComes() async throws {
        let model = try await setup()
        guard case .object(var listed) = UserDataServer.movie("m5", favorite: false) else { return XCTFail() }
        listed["Name"] = .string("列表里的名字")
        UserDataServer.hold("GET /a/Users/user/Items/m5")
        let open = Task { await model.open(.object(listed)) }
        try await eventually("the reading is out") { UserDataServer.heldCount("GET /a/Users/user/Items/m5") == 1 }
        XCTAssertEqual(model.selectedItem.map { TVMedia.id($0) }, "m5")
        await model.setPlayed(try XCTUnwrap(model.selectedItem), true)
        await model.setFavorite(try XCTUnwrap(model.selectedItem), true)
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(model.selectedItem)), .played)
        UserDataServer.release("GET /a/Users/user/Items/m5")
        await open.value
        let shown = try XCTUnwrap(model.selectedItem)
        XCTAssertEqual(shown["Name"].string, "m5", "the reading is shown")
        XCTAssertEqual(TVMedia.watchState(shown), .played, "and the mark made meanwhile stays")
        XCTAssertEqual(shown["UserData"]["IsFavorite"].bool, true)
    }

    /// The episode marked watched, its answer held; its season then marked
    /// unwatched, answered at once. The episode's late answer does not undo the
    /// later mark; nor, the other way round, does a season's late answer undo an
    /// episode marked after it.
    func testALateAnswerDoesNotUndoALaterMarkOfTheSeasonOrTheEpisode() async throws {
        let model = try await setup()
        UserDataServer.seasonEpisodes = [UserDataServer.episode("e2", series: "show")]
        await model.open(UserDataServer.series("show"))
        await model.open(try XCTUnwrap(model.currentPage?.items.first))
        try await eventually("the season's episodes") { self.ids(model) == ["e2"] && !model.busy }
        func e2() -> JSONValue? { model.currentPage?.items.first { TVMedia.id($0) == "e2" } }

        UserDataServer.hold("POST /a/Users/user/PlayedItems/e2")
        let episode = Task { await model.setPlayed(try! XCTUnwrap(e2()), true) }
        try await eventually("the episode's mark is out") { UserDataServer.heldCount("PlayedItems/e2") == 1 }
        await model.setPlayed(try XCTUnwrap(model.currentPage?.item), false)
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(e2())), .unplayed)
        UserDataServer.release("PlayedItems/e2")
        await episode.value
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(e2())), .unplayed, "the season's later mark stays")

        UserDataServer.hold("POST /a/Users/user/PlayedItems/s1")
        let season = Task { await model.setPlayed(try! XCTUnwrap(model.currentPage?.item), true) }
        try await eventually("the season's mark is out") { UserDataServer.heldCount("PlayedItems/s1") == 1 }
        await model.setPlayed(try XCTUnwrap(e2()), false)
        UserDataServer.release("PlayedItems/s1")
        await season.value
        XCTAssertEqual(TVMedia.watchState(try XCTUnwrap(e2())), .unplayed, "the episode's later mark stays")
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
    private static var _answered: [String] = []
    private static var _seasonEpisodes: [JSONValue] = []
    private var stopped = false

    static func reset() {
        lock.withLock { holding = []; held = []; _favorites = [:]; _nextUp = [:]; _refuseWrites = false; _favoriteReads = 0; _answered = []; _seasonEpisodes = [] }
    }
    static var favorites: [String: [JSONValue]] {
        get { lock.withLock { _favorites } }
        set { lock.withLock { _favorites = newValue } }
    }
    static var nextUp: [String: [JSONValue]] {
        get { lock.withLock { _nextUp } }
        set { lock.withLock { _nextUp = newValue } }
    }
    /// The episodes of season s1 of show.
    static var seasonEpisodes: [JSONValue] {
        get { lock.withLock { _seasonEpisodes } }
        set { lock.withLock { _seasonEpisodes = newValue } }
    }
    static var refuseWrites: Bool {
        get { lock.withLock { _refuseWrites } }
        set { lock.withLock { _refuseWrites = newValue } }
    }
    static var favoriteReads: Int { lock.withLock { _favoriteReads } }
    /// Every request answered, as "METHOD path", in order.
    static var answered: [String] { lock.withLock { _answered } }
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
        // By its number: "m10" comes after "m2".
        let sortName = String(id.prefix { !$0.isNumber }) + String(format: "%03d", Int(id.drop { !$0.isNumber }) ?? 0)
        return .object(["Id": .string(id), "Name": .string(id), "SortName": .string(sortName), "Type": .string("Movie"), "RunTimeTicks": .number(10_000_000_000),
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
            // A fragment ending in $ holds only a request whose "METHOD path" ends with it.
            guard Self.holding.contains(where: { $0.hasSuffix("$") ? key.hasSuffix($0.dropLast()) : key.contains($0) }) else { return false }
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
        let (status, body) = Self.lock.withLock { Self._answered.append(method + " " + url.path); return answer(method: method, server: server, path: path, query: query) }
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
        if path.hasSuffix("/Shows/show/Episodes") { return (200, Self.page(Self._seasonEpisodes)) }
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
            if query["ParentId"] == "s1", !Self._seasonEpisodes.isEmpty { return (200, Self.page(Self._seasonEpisodes)) }
            return (200, Self.page([]))
        }
        if path.contains("/Items/"), method == "GET" {
            if last == "show" { return (200, Self.encode(Self.series("show"))) }
            if last == "s1" { return (200, Self.encode(Self.season("s1", series: "show"))) }
            if let favorite = (Self._favorites[server] ?? []).first(where: { TVMedia.id($0) == last }) { return (200, Self.encode(favorite)) }
            return (200, Self.encode(Self.movie(last, favorite: false)))
        }
        return (200, Self.page([]))
    }
}
