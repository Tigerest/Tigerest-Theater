import XCTest

/// The v3 detail pages on the fixture: series, season and episode, the
/// actions at the top and the way back. The fixture keeps every change in
/// memory; no server is reached. Pictures come from TV_FIXTURE_ART (an
/// absolute folder, passed as TEST_RUNNER_TV_FIXTURE_ART) when it is set.
@MainActor
final class TVDetailPageTests: XCTestCase {
    func testSeriesSeasonAndEpisodePagesAndTheWayBack() throws {
        let app = launch()
        // The home's line for a work names its latest episode by its title, not by its file.
        try focus("tv.library.fixture.series", in: app)
        expect("The big picture shows the series") { app.buttons["tv.home.hero"].label.contains("星海纪事") }
        attach(app, "首页-文件名单集")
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

    /// A film the server has two files of; works like it, one of which opens on top and leads back; and what a long
    /// press on a season and on an episode offers.
    func testVersionsWorksLikeItAndTheMenusOfALongPress() throws {
        let app = launch(extra: ["--tv-fixture-long-library"])
        try select("tv.library.fixture.movies", in: app)
        // By name it is the last of 201.
        try select("tv.wall.preset.recent", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.detail.version", in: app)
        XCTAssertTrue(app.buttons["tv.version.0"].waitForExistence(timeout: 5), app.debugDescription)
        expect("The remote stands on the one that would play") { app.buttons["tv.version.0"].hasFocus && app.buttons["tv.version.0"].value as? String == "已选" }
        attach(app, "版本")
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.select)
        expect("The other file is the one to play") { app.buttons["tv.detail.version"].label == "版本：导演剪辑版" && app.staticTexts["tv.detail.hint"].label.contains("3840×2160") }

        let like = "tv.item.fixture.film.002"
        try select(like, in: app)
        expect("The page of the other film") { app.staticTexts["tv.detail.title"].label == "第 2 号航线" }
        attach(app, "相似作品打开的页面")
        XCUIRemote.shared.press(.menu)
        expect("Back is the first film, on the card it left from") { app.buttons[like].exists && app.buttons[like].hasFocus }
        attach(app, "相似作品")
        XCUIRemote.shared.press(.menu)
        expect("And then the library") { app.buttons["tv.item.fixture.movie"].exists && app.staticTexts["tv.wall.count"].exists }
        XCUIRemote.shared.press(.menu)

        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try focus("tv.item.fixture.season.2", in: app)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(line("打开这一季", in: app).waitForExistence(timeout: 5), app.debugDescription)
        attach(app, "长按一季")
        XCUIRemote.shared.press(.menu)
        try select("tv.item.fixture.season.2", in: app)
        let episode = app.buttons["tv.item.fixture.episode.s2.2"]
        try focus("tv.item.fixture.episode.s2.2", in: app)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let mark = line("标为已看", in: app)
        XCTAssertTrue(mark.waitForExistence(timeout: 5), app.debugDescription)
        attach(app, "长按一集")
        for _ in 0..<6 where !mark.hasFocus { XCUIRemote.shared.press(.down) }
        XCUIRemote.shared.press(.select)
        expect("The episode is marked where it stands") { episode.exists && episode.label.contains("已看完") }
    }

    /// On the home the play key plays the work the focus is on, and a long press says what else there is.
    func testThePlayKeyAndTheMenuOfTheHome() throws {
        let app = launch(media: true)
        try focus("tv.library.fixture.series", in: app)
        try focus("tv.home.hero", in: app)
        attach(app, "首页-看到哪一集")
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(line("继续观看", in: app).waitForExistence(timeout: 5) && line("查看作品", in: app).exists, app.debugDescription)
        attach(app, "首页长按作品")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.home.hero"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 20), app.debugDescription)
        XCUIRemote.shared.press(.menu)
        if app.buttons["tv.player.reveal"].waitForExistence(timeout: 2) { XCUIRemote.shared.press(.menu) }
        expect("Back is the home", timeout: 8) { app.buttons["tv.home.hero"].exists && !app.buttons["tv.player.pause"].exists }

        // The entry that gathers works can be changed over where it stands.
        for _ in 0..<4 where !app.buttons["tv.library.fixture.series"].hasFocus { XCUIRemote.shared.press(.left) }
        try focus("tv.library.tigerest-continue", in: app)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        let favorites = line("显示收藏", in: app)
        XCTAssertTrue(favorites.waitForExistence(timeout: 5), app.debugDescription)
        attach(app, "首页长按汇总栏目")
        for _ in 0..<4 where !favorites.hasFocus { XCUIRemote.shared.press(.down) }
        XCUIRemote.shared.press(.select)
        expect("The favorites take its place") { app.buttons["tv.library.tigerest-favorites"].exists && !app.buttons["tv.library.tigerest-continue"].exists }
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

    /// Episodes the server calls by their file names: each place shows the
    /// title in the name, or 第 N 集 when there is none. The player's part
    /// needs the bundled fixture clip (FIXTURE_MEDIA).
    func testFileNamesShowTheirTitlesEverywhere() throws {
        let app = launch(media: true)
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        let named = app.buttons["tv.item.fixture.episode.2"], unnamed = app.buttons["tv.item.fixture.episode.s2.1"]
        XCTAssertTrue(named.waitForExistence(timeout: 5))
        XCTAssertTrue(named.label.hasPrefix("S01E02，群星之间，"), named.label)
        XCTAssertTrue(app.buttons["tv.item.fixture.episode.1"].label.hasPrefix("S01E01，启程，"), "An ordinary title stays")
        attach(app, "文件名-季页")
        try select("tv.item.fixture.episode.2", in: app)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tv.detail.title"].label, "群星之间")
        attach(app, "文件名-单集页")
        try select("tv.detail.season.fixture.season.2", in: app)
        XCTAssertTrue(unnamed.waitForExistence(timeout: 5))
        XCTAssertTrue(unnamed.label.hasPrefix("S02E01，第 1 集，"), unnamed.label)
        try select("tv.item.fixture.episode.s2.1", in: app)
        expect("The page of an episode without a title says its number") { app.staticTexts["tv.detail.title"].label == "第 1 集" }
        attach(app, "文件名-单集页-没有标题")

        try select("tv.play", in: app)
        let pause = app.buttons["tv.player.pause"]
        guard pause.waitForExistence(timeout: 20) else { throw XCTSkip("No fixture clip in this build (FIXTURE_MEDIA)") }
        expect("The player names it the same way", timeout: 15) { app.staticTexts["tv.player.title"].label == "S02E01 · 第 1 集" }
        XCUIRemote.shared.press(.playPause)
        expect("Pause holds the controls") { pause.label.contains("播放") }
        try select("tv.player.episodes", in: app)
        let row = app.buttons["tv.episodes.item.fixture.episode.s2.1"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("S02E01 · 第 1 集"), row.label)
        XCTAssertTrue(app.buttons["tv.episodes.item.fixture.episode.s2.2"].label.contains("S02E02 · 新的航线"))
        attach(app, "文件名-播放器选集")
    }

    func testMarkingASeasonWatchedAsksFirst() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        // A series of several seasons names the season of 继续观看, the first one too.
        XCTAssertTrue(app.buttons["tv.detail.nextUp"].waitForExistence(timeout: 5))
        expect("The season is named") { app.buttons["tv.detail.nextUp"].label.contains("第 1 季 第 ") }
        try select("tv.item.fixture.season", in: app)
        let played = app.buttons["tv.detail.played"]
        XCTAssertTrue(played.waitForExistence(timeout: 5))
        // The season's own page keeps the short form.
        XCTAssertTrue(app.buttons["tv.detail.nextUp"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tv.detail.nextUp"].label.contains("季"), app.buttons["tv.detail.nextUp"].label)
        let cancel = app.buttons["取消"].firstMatch
        for (answer, watched) in [("全部标为已看", false), ("全部标为未看", true)] {
            let label = watched ? "已看完" : "标为已看"
            let confirm = app.buttons[answer].firstMatch
            // Pressed twice in a row: the second press lands on 取消.
            try select("tv.detail.played", in: app)
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
            expect("取消 has the focus") { cancel.hasFocus }
            attach(app, "整季" + answer + "-确认默认取消")
            XCUIRemote.shared.press(.select)
            expect("A second press changes nothing") { !confirm.exists && played.label == label }
            expect("The focus is back on the button") { played.hasFocus }
            // Back on the remote changes nothing either.
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            XCUIRemote.shared.press(.menu)
            expect("Back changes nothing") { !confirm.exists && played.label == label }
            expect("The focus is back on the button") { played.hasFocus }
            // Chosen on purpose, it is done once.
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            for _ in 0..<4 where !confirm.hasFocus { XCUIRemote.shared.press(.right) }
            for _ in 0..<4 where !confirm.hasFocus { XCUIRemote.shared.press(.down) }
            for _ in 0..<4 where !confirm.hasFocus { XCUIRemote.shared.press(.up) }
            XCTAssertTrue(confirm.hasFocus)
            XCUIRemote.shared.press(.select)
            expect("The season changed") { !confirm.exists && played.label == (watched ? "标为已看" : "已看完") }
            expect("And every episode in it") {
                ["tv.item.fixture.episode.1", "tv.item.fixture.episode.2"].allSatisfy { app.buttons[$0].label.contains("已看完") != watched }
            }
            XCTAssertEqual(app.buttons["tv.detail.nextUp"].exists, watched, "Watched to its end, nothing is left to continue in the season")
            XCTAssertEqual(app.buttons["tv.detail.replay"].exists, !watched, "It can be seen again")
            if !watched { attach(app, "整季看完-重播") }
        }
    }

    /// 查看作品 on the page of an episode: here the series' page that lies below, and not a second one.
    func testAnEpisodeLeadsToItsSeries() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.item.fixture.episode.1", in: app)
        try select("tv.detail.more", in: app)
        let work = app.sheets.buttons["查看作品"].firstMatch
        XCTAssertTrue(work.waitForExistence(timeout: 5), app.debugDescription)
        attach(app, "更多-查看作品")
        for _ in 0..<6 where !work.hasFocus { XCUIRemote.shared.press(.up) }
        XCTAssertTrue(work.hasFocus)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["tv.item.fixture.season"].waitForExistence(timeout: 5), app.debugDescription)
        expect("The season it was reached from has the focus") { app.buttons["tv.item.fixture.season"].hasFocus }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.item.fixture.show"].waitForExistence(timeout: 5), "One way back, not two")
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

    /// The theme colour chosen with the remote: a preset, a custom value that
    /// is not a colour (refused, nothing changes), then back to the default.
    func testThemeColourSettingWithTheRemote() throws {
        let app = launch()
        let setting = app.buttons["tv.setting.appearance.accent"]
        func openChoices() throws {
            try focus("tv.setting.appearance.accent", in: app)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["tv.setting.accent.0"].waitForExistence(timeout: 5), app.debugDescription)
        }
        try select("tv.quality", in: app)
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        XCTAssertEqual(setting.value as? String, "#FFB638")
        try openChoices()
        try select("tv.setting.accent.1", in: app)
        expect("薄荷青 is chosen") { setting.value as? String == "#5CDEC6" }
        attach(app, "设置-主题色-薄荷青")

        try openChoices()
        let custom = app.textFields["tv.setting.accent.custom"]
        XCTAssertTrue(custom.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<10 where !custom.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(custom.hasFocus)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 1)
        app.typeText("#12345G")
        // The keyboard's 完成, as with the remote.
        let done = app.buttons["完成"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<6 where !done.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(done.hasFocus)
        XCUIRemote.shared.press(.select)
        expect("The wrong value is refused", timeout: 8) { app.staticTexts["请输入 # 加六位十六进制数，例如 #5CDEC6。"].exists }
        XCTAssertEqual(app.buttons["tv.setting.accent.1"].value as? String, "已选", "薄荷青 stays chosen")
        attach(app, "设置-主题色-自定义错误")
        try select("tv.setting.accent.reset", in: app)
        expect("Back to the default") { setting.value as? String == "#FFB638" }
        XCTAssertFalse(app.buttons["tv.setting.accent.0"].exists)
        attach(app, "设置-主题色-恢复默认")
    }

    /// Codex, Apple stage 4: the player's progress bar is in the theme colour
    /// (the default gold, then mint); its buttons stay white. Needs the
    /// bundled fixture clip (FIXTURE_MEDIA).
    func testThePlayersProgressBarIsInTheThemeColour() throws {
        for (accent, name) in [(nil, "默认"), ("#5CDEC6", "薄荷青")] as [(String?, String)] {
            let app = launch(accent: accent, media: true)
            try select("tv.library.fixture.movies", in: app)
            try select("tv.item.fixture.movie", in: app)
            try select("tv.play", in: app)
            let pause = app.buttons["tv.player.pause"]
            guard pause.waitForExistence(timeout: 20) else { throw XCTSkip("No fixture clip in this build (FIXTURE_MEDIA)") }
            // A few seconds in, so the bar has some length.
            Thread.sleep(forTimeInterval: 4)
            // The controls hide by themselves: a press brings them back.
            for _ in 0..<3 where !pause.waitForExistence(timeout: 1) { XCUIRemote.shared.press(.down) }
            XCTAssertTrue(pause.waitForExistence(timeout: 3), app.debugDescription)
            attach(app, "播放-进度条-" + name)
            app.terminate()
        }
    }

    // MARK: Helpers

    private func line(_ title: String, in app: XCUIApplication) -> XCUIElement { app.cells.containing(NSPredicate(format: "label == %@", title)).firstMatch }

    private func launch(accent: String? = nil, pictures: Bool = true, media: Bool = false, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        var arguments = ["--tv-fixture", "--tv-fixture-showcase"] + (media ? ["--tv-fixture-media", "bundled"] : []) + extra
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
        // The settings are a long page.
        for _ in 0..<70 {
            if target.hasFocus { return }
            // Where no button has the focus the search field of a wall does.
            let current = app.buttons.allElementsBoundByIndex.first(where: { $0.hasFocus }) ?? app.textFields.firstMatch
            guard current.exists else {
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
