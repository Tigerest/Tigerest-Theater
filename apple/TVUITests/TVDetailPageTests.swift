import XCTest

/// The v3 detail pages on the fixture: series, season and episode, the
/// actions at the top and the way back. The fixture keeps every change in
/// memory; no server is reached. Pictures come from TV_FIXTURE_ART (an
/// absolute folder, passed as TEST_RUNNER_TV_FIXTURE_ART) when it is set.
@MainActor
final class TVDetailPageTests: XCTestCase {
    func testSeriesSeasonAndEpisodePagesAndTheWayBack() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        // The series page: 继续观看 names the episode it plays; under the
        // app's name, where 返回 goes.
        let next = app.buttons["tv.detail.nextUp"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(next.label.contains("继续观看") && next.label.contains("第 1 集"), next.label)
        XCTAssertEqual(app.staticTexts["tv.header.trail"].label, "返回到 剧集")
        XCTAssertTrue(app.buttons["tv.item.fixture.season.0"].exists, "The specials season is listed")
        attach(app, "剧集页")

        try select("tv.item.fixture.season.2", in: app)
        XCTAssertTrue(app.buttons["tv.item.fixture.episode.s2.2"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tv.header.trail"].label, "返回到 星海纪事")
        XCTAssertEqual(app.staticTexts["tv.detail.series"].label, "星海纪事")
        let seasonNext = app.buttons["tv.detail.nextUp"]
        XCTAssertTrue(seasonNext.label.contains("第 2 集") && !seasonNext.label.contains("第 2 季"), "After the watched episode 1: \(seasonNext.label)")
        attach(app, "季页")

        try select("tv.item.fixture.episode.s2.2", in: app)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tv.header.trail"].label, "返回到 第 2 季")
        XCTAssertEqual(app.staticTexts["tv.detail.episodeNumber"].label, "第 2 季 · 第 2 集")
        attach(app, "单集页")

        try focus("tv.detail.favorite", in: app)
        expect("The round button says what it does") { app.staticTexts["tv.detail.hint"].label == "收藏" }
        XCUIRemote.shared.press(.select)
        expect("Favorite shows at once") { app.buttons["tv.detail.favorite"].label == "已收藏" }
        try select("tv.detail.played", in: app)
        expect("An episode is marked watched without asking") { app.buttons["tv.detail.played"].label == "已看完" }
        attach(app, "单集页-收藏与已看")
        let card = app.buttons["tv.item.fixture.episode.s2.2"]

        XCUIRemote.shared.press(.menu)
        expect("Back lands on the episode it came from") { card.hasFocus }
        XCTAssertTrue(card.label.contains("已看完"), "The season page shows the change: \(card.label)")
        XCUIRemote.shared.press(.menu)
        let season = app.buttons["tv.item.fixture.season.2"]
        expect("Back again lands on the season") { season.hasFocus }
    }

    func testSpecialsAndLongTitles() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season.0", in: app)
        try select("tv.item.fixture.episode.s0.1", in: app)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tv.detail.episodeNumber"].label, "特别篇 · 第 1 集")
        XCTAssertTrue(app.staticTexts["tv.detail.title"].label.hasPrefix("特别篇：在群星尽头"))
        attach(app, "特别篇长标题")
        // Its season is chosen among the others.
        XCTAssertEqual(app.buttons["tv.detail.season.fixture.season.0"].value as? String, "当前季")
    }

    func testMarkingASeasonWatchedAsksFirst() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        let played = app.buttons["tv.detail.played"]
        XCTAssertTrue(played.waitForExistence(timeout: 5))
        try select("tv.detail.played", in: app)
        let confirm = app.buttons["全部标为已看"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        attach(app, "整季标为已看-确认")
        XCUIRemote.shared.press(.menu)
        expect("Cancelling changes nothing") { !confirm.exists && played.label == "标为已看" }
        try select("tv.detail.played", in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        for _ in 0..<4 where !confirm.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(confirm.hasFocus)
        XCUIRemote.shared.press(.select)
        expect("The season is watched") { played.label == "已看完" }
        expect("And every episode in it") {
            ["tv.item.fixture.episode.1", "tv.item.fixture.episode.2"].allSatisfy { app.buttons[$0].label.contains("已看完") }
        }
        XCTAssertFalse(app.buttons["tv.detail.nextUp"].exists, "Nothing is left to continue in the season")
    }

    func testThemeColourOnTheDetailPage() throws {
        let app = launch(accent: "#5CDEC6")
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.item.fixture.episode.1", in: app)
        XCTAssertTrue(app.buttons["tv.resume"].waitForExistence(timeout: 5))
        expect("Resume is focused first") { app.buttons["tv.resume"].hasFocus }
        attach(app, "单集页-薄荷青-继续观看")
        try focus("tv.item.fixture.episode.2", in: app)
        attach(app, "单集页-薄荷青-剧集卡焦点")
    }

    /// No pictures at all (a server without Backdrop or Primary), in 雾白:
    /// the page keeps its layout on the plain background, and the white
    /// button's focus ring and the accent round buttons stay readable.
    func testPagesWithoutPicturesInFogWhite() throws {
        let app = launch(accent: "#E4E9F4", pictures: false)
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        XCTAssertTrue(app.buttons["tv.detail.nextUp"].waitForExistence(timeout: 5))
        expect("The page opens on 继续观看") { app.buttons["tv.detail.nextUp"].hasFocus }
        attach(app, "剧集页-无图-雾白")
        try select("tv.item.fixture.season", in: app)
        try select("tv.item.fixture.episode.1", in: app)
        XCTAssertTrue(app.buttons["tv.resume"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tv.detail.title"].label, "启程")
        attach(app, "单集页-无图-雾白-继续观看")
        try select("tv.detail.favorite", in: app)
        expect("Favorite shows at once") { app.buttons["tv.detail.favorite"].label == "已收藏" }
        attach(app, "单集页-无图-雾白-收藏聚焦")
        try focus("tv.item.fixture.episode.2", in: app)
        attach(app, "单集页-无图-雾白-剧集卡焦点")
    }

    // MARK: Helpers

    private func launch(accent: String? = nil, pictures: Bool = true) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        var arguments = ["--tv-fixture", "--tv-fixture-showcase"]
        if pictures, let art = ProcessInfo.processInfo.environment["TV_FIXTURE_ART"], art.hasPrefix("/") { arguments += ["--tv-fixture-art", art] }
        if let accent { arguments += ["--tv-fixture-accent", accent] }
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.buttons["tv.library.fixture.movies"].waitForExistence(timeout: 15))
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        // Let pictures and focus settle.
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func select(_ identifier: String, in app: XCUIApplication) throws {
        try focus(identifier, in: app)
        XCUIRemote.shared.press(.select)
    }

    /// Moves the focus with the remote toward the target, as a person would.
    private func focus(_ identifier: String, in app: XCUIApplication) throws {
        let target = app.buttons[identifier].firstMatch
        // Grids below the fold are lazy: move down until the target is made.
        if !target.waitForExistence(timeout: 5) {
            for _ in 0..<6 where !target.waitForExistence(timeout: 1) { XCUIRemote.shared.press(.down) }
        }
        XCTAssertTrue(target.waitForExistence(timeout: 8), "Missing button: \(identifier)")
        for _ in 0..<30 {
            if target.hasFocus { return }
            guard let current = app.buttons.allElementsBoundByIndex.first(where: { $0.hasFocus }) else {
                XCUIRemote.shared.press(.down)
                continue
            }
            let vertical = target.frame.midY - current.frame.midY
            let horizontal = target.frame.midX - current.frame.midX
            if abs(vertical) > max(50, min(current.frame.height, target.frame.height) * 0.6) {
                XCUIRemote.shared.press(vertical > 0 ? .down : .up)
            } else {
                XCUIRemote.shared.press(horizontal > 0 ? .right : .left)
            }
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
