import XCTest

/// The anime wall's skeleton and the settings beside it, with the remote, on
/// the fixture's invented works (`--tv-anime-wall`). What is checked here is
/// the page: that the focus reaches every part and each part answers. The
/// works, their numbers and the filtering are the fixture's, not the index's.
@MainActor
final class TVAnimeWallTests: XCTestCase {
    private func launch(wall: Bool = true, accent: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tv-fixture"] + (wall ? ["--tv-anime-wall"] : []) + (accent.map { ["--tv-fixture-accent", $0] } ?? [])
        app.launch()
        XCTAssertTrue(app.buttons["tv.library.fixture.series"].waitForExistence(timeout: 15))
        return app
    }

    func testTheWallAnswersTheRemote() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        let count = app.staticTexts["tv.anime.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(count.label, "24 部")
        // The focus starts on a card, and the info bar is about that card.
        let first = app.buttons["tv.anime.card.fixture.anime.01"]
        expect("The first card takes the focus") { first.exists && first.hasFocus }
        let info = app.descendants(matching: .any)["tv.anime.info"]
        expect("The info bar names the focused work") { info.exists && info.label.contains("星海纪事") }
        keep("wall", of: app)
        XCUIRemote.shared.press(.right)
        expect("The info bar follows the focus") { info.label.contains("猫又事务所") || !info.label.contains("星海纪事") }

        // Left of the cards is the filter rail.
        try select("tv.anime.filter.state.following", in: app)
        expect("Six works are being followed") { count.label == "6 / 24 部" }
        XCTAssertTrue(app.buttons["tv.anime.chosen.state.following"].exists, "The condition is listed above the cards")
        XCTAssertEqual(app.buttons["tv.anime.filter.state.following"].value as? String, "已选，6 部")
        try select("tv.anime.preset.updates", in: app)
        expect("Three of them have a new episode") { count.label == "3 / 24 部" }
        keep("filtered", of: app)
        try select("tv.anime.clear", in: app)
        expect("Clearing shows the library again") { count.label == "24 部" }
        XCTAssertFalse(app.buttons["tv.anime.clear"].exists)

        // A group opens and closes; an option that would leave nothing stays in reach.
        try select("tv.anime.group.tag", in: app)
        XCTAssertTrue(app.buttons["tv.anime.filter.tag.百合"].waitForExistence(timeout: 5), app.debugDescription)
        try select("tv.anime.group.tag", in: app)
        expect("The group closes") { !app.buttons["tv.anime.filter.tag.百合"].exists }

        // The list view and back.
        try select("tv.anime.layout", in: app)
        expect("The list view is shown") { app.buttons["tv.anime.layout"].value as? String == "列表" }
        keep("list", of: app)
        try select("tv.anime.layout", in: app)

        // By first broadcast the wall is in quarters.
        try select("tv.anime.sort", in: app)
        let premiere = app.buttons["开播时间"]
        XCTAssertTrue(premiere.waitForExistence(timeout: 5), app.debugDescription)
        try select("开播时间", in: app)
        expect("Each quarter has its heading") { app.staticTexts["2027 冬 · 1 部"].exists }
        keep("quarters", of: app)

        // A work opens, and Back returns to its card.
        try select("tv.anime.card.fixture.anime.13", in: app)
        expect("The work's page opens") { !count.exists && app.buttons["tv.back"].exists }
        XCUIRemote.shared.press(.menu)
        let opened = app.buttons["tv.anime.card.fixture.anime.13"]
        expect("Back returns to the card that was opened", timeout: 10) { opened.exists && opened.hasFocus }
        expect("The order is kept") { app.staticTexts["2027 冬 · 1 部"].exists }

        // The schedule, and Back from it to the wall.
        try select("tv.anime.schedule", in: app)
        XCTAssertTrue(app.staticTexts["今天"].waitForExistence(timeout: 10), app.debugDescription)
        expect("Today's column has the focus") {
            let slot = app.buttons["tv.anime.slot.fixture.anime.20"]
            return slot.exists && slot.hasFocus
        }
        XCTAssertFalse(app.buttons["tv.anime.slot.fixture.anime.25"].exists, "Only the library's works are listed at first")
        keep("schedule", of: app)
        try select("tv.anime.schedule.everything", in: app)
        expect("This quarter's other works are listed when asked for") { app.buttons["tv.anime.slot.fixture.anime.25"].exists }
        try select("tv.anime.schedule.following", in: app)
        expect("Only the followed works stay") { !app.buttons["tv.anime.slot.fixture.anime.25"].exists && !app.buttons["tv.anime.slot.fixture.anime.03"].exists
            && app.buttons["tv.anime.slot.fixture.anime.01"].exists }
        keep("schedule-following", of: app)
        XCUIRemote.shared.press(.menu)
        expect("Back leaves the schedule for the wall") { count.exists }
        XCUIRemote.shared.press(.menu)
        expect("Back again leaves the library for the home") { app.buttons["tv.home.hero"].exists }
    }

    func testAFilmLibraryHasItsOwnPresetsAndNoSchedule() throws {
        let app = launch()
        try select("tv.library.fixture.movies", in: app)
        let count = app.staticTexts["tv.anime.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(count.label, "8 部")
        XCTAssertTrue(app.buttons["tv.anime.preset.unseenTop"].exists)
        XCTAssertFalse(app.buttons["tv.anime.preset.following"].exists)
        XCTAssertFalse(app.buttons["tv.anime.schedule"].exists)
        XCTAssertFalse(app.buttons["tv.anime.group.air"].exists)
        keep("films", of: app)
    }

    /// 新海报墙 off: the library opens the plain poster wall. 获取番剧资料 off:
    /// the wall shows what Emby alone can tell.
    func testTheTwoSettingsChangeWhatALibraryOpens() throws {
        let app = launch()
        try select("tv.quality", in: app)
        let metadata = app.buttons["tv.setting.library.animeMetadata"]
        try select("tv.setting.library.animeMetadata", in: app)
        expect("获取番剧资料 is off") { metadata.value as? String == "关" }
        keep("settings", of: app)
        XCUIRemote.shared.press(.menu)
        try select("tv.library.fixture.series", in: app)
        XCTAssertTrue(app.staticTexts["tv.anime.count"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["tv.anime.group.tag"].exists, "No tags without the backend")
        XCTAssertTrue(app.buttons["tv.anime.schedule"].label.contains("更新时间表"))
        keep("emby-only", of: app)

        try select("tv.quality", in: app)
        let wall = app.buttons["tv.setting.library.animeWall"]
        try select("tv.setting.library.animeWall", in: app)
        expect("新海报墙 is off") { wall.value as? String == "关" }
        XCUIRemote.shared.press(.menu)
        expect("The plain poster wall takes its place") { !app.staticTexts["tv.anime.count"].exists && app.buttons["tv.library.sort"].exists }
        XCTAssertTrue(app.buttons["tv.item.fixture.show"].exists)
    }

    /// Without the launch flag the anime wall is not shown at all.
    func testTheWallIsOnlyShownWhenAskedFor() throws {
        let app = launch(wall: false)
        try select("tv.library.fixture.series", in: app)
        XCTAssertTrue(app.buttons["tv.library.sort"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.staticTexts["tv.anime.count"].exists)
    }

    /// The home's last entry: Continue Watching, which opens no page, until the viewer chooses the favorites.
    func testTheSummaryEntryIsContinueWatchingUntilFavoritesIsChosen() throws {
        let app = launch(wall: false)
        let entry = app.buttons["tv.library.tigerest-continue"]
        XCTAssertTrue(entry.exists, app.debugDescription)
        XCTAssertEqual(entry.label, "继续观看")
        XCTAssertFalse(app.buttons["tv.library.tigerest-favorites"].exists)
        try focus("tv.library.tigerest-continue", in: app)
        let work = app.buttons["tv.item.fixture.show"]
        XCTAssertTrue(work.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["tv.home.more"].isEnabled, "There is no page to see more of")
        keep("continue", of: app)
        XCUIRemote.shared.press(.select)
        expect("A press goes to its works, and opens no page") { work.hasFocus && !app.buttons["tv.back"].exists }
        XCUIRemote.shared.press(.select)
        expect("A work opens") { app.buttons["tv.back"].exists }
        XCUIRemote.shared.press(.menu)
        expect("Back returns to the row on the home") { app.buttons["tv.home.hero"].exists && !app.buttons["tv.back"].exists }

        try select("tv.quality", in: app)
        try select("tv.setting.home.summary.favorites", in: app)
        expect("The choice shows") { app.buttons["tv.setting.home.summary.favorites"].value as? String == "已选" }
        XCUIRemote.shared.press(.menu)
        let favorites = app.buttons["tv.library.tigerest-favorites"]
        expect("The entry changes at once") { favorites.exists && !entry.exists }
        try focus("tv.library.tigerest-favorites", in: app)
        expect("The favorites have their page") { app.buttons["tv.home.more"].isEnabled }
    }

    /// 3.3.6: the card's marks and lines as in v3, and the count of chosen
    /// options on a group's heading, which must stay readable when the heading
    /// has the focus and its fill is the theme colour. Mint and fog white.
    func testTheCardsAndTheRailInThemeColours() throws {
        for (accent, name) in [("#5CDEC6", "薄荷青"), ("#E4E9F4", "雾白")] {
            let app = launch(accent: accent)
            try select("tv.library.fixture.series", in: app)
            let first = app.buttons["tv.anime.card.fixture.anime.01"]
            expect("The first card takes the focus") { first.exists && first.hasFocus }
            let title = app.staticTexts["tv.anime.title.fixture.anime.01"]
            XCTAssertTrue(title.exists, "The title stands under the poster")
            keep("卡片焦点-" + name, of: app)

            try select("tv.anime.filter.state.following", in: app)
            let heading = app.buttons["tv.anime.group.state"]
            XCTAssertTrue(heading.label.contains("1"), "The heading counts the chosen option: \(heading.label)")
            try focus("tv.anime.group.state", in: app)
            keep("分组已选数-聚焦-" + name, of: app)

            // The schedule's bar for a followed work stays visible on its focused row.
            try select("tv.anime.schedule", in: app)
            XCTAssertTrue(app.staticTexts["今天"].waitForExistence(timeout: 10), app.debugDescription)
            try select("tv.anime.schedule.following", in: app)
            expect("Only the followed works stay") { app.buttons["tv.anime.slot.fixture.anime.01"].exists }
            try focus("tv.anime.slot.fixture.anime.01", in: app)
            keep("时间表在追-聚焦-" + name, of: app)
            app.terminate()
        }
    }

    // MARK: The remote

    private func keep(_ name: String, of app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "anime-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func select(_ identifier: String, in app: XCUIApplication) throws {
        try focus(identifier, in: app)
        XCUIRemote.shared.press(.select)
    }

    /// Walks the focus to a button with the arrows, as a viewer would.
    private func focus(_ identifier: String, in app: XCUIApplication) throws {
        let target = app.buttons[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 8), "Missing button: \(identifier). UI: \(app.debugDescription)")
        var wanted: XCUIRemote.Button?, stuck = 0, previous = ""
        for _ in 0..<60 {
            if target.hasFocus { return }
            let current = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            guard current.exists else { XCUIRemote.shared.press(.down); continue }
            let targetFrame = target.frame, currentFrame = current.frame
            let vertical = targetFrame.midY - currentFrame.midY, horizontal = targetFrame.midX - currentFrame.midX
            // First to the target's column (the parts of a page stand side by side), then along it.
            let sameColumn = min(currentFrame.maxX, targetFrame.maxX) - max(currentFrame.minX, targetFrame.minX) > 0
            let along: XCUIRemote.Button = vertical > 0 ? .down : .up, across: XCUIRemote.Button = horizontal > 0 ? .right : .left
            var direction = sameColumn && abs(vertical) > 4 ? along : across
            // Where the focus cannot go that way, go round by the other axis.
            stuck = current.identifier == previous && direction == wanted ? stuck + 1 : 0
            wanted = direction
            if stuck >= 1 { direction = direction == along ? across : along; stuck = 0; wanted = nil }
            previous = current.identifier
            XCUIRemote.shared.press(direction)
        }
        XCTFail("Remote could not focus \(identifier). UI: \(app.debugDescription)")
        throw Failure.focusUnavailable
    }

    private func expect(_ description: String, timeout: TimeInterval = 5, condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        expectation.expectationDescription = description
        wait(for: [expectation], timeout: timeout)
    }

    private enum Failure: Error { case focusUnavailable }
}
