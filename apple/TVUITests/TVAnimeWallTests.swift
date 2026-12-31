import UIKit
import XCTest

/// The anime wall's skeleton and the settings beside it, with the remote, on
/// the fixture's invented works (`--tv-anime-wall`). What is checked here is
/// the page: that the focus reaches every part and each part answers. The
/// works, their numbers and the filtering are the fixture's, not the index's.
@MainActor
final class TVAnimeWallTests: XCTestCase {
    private func launch(wall: Bool = true, accent: String? = nil, extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tv-fixture"] + (wall ? ["--tv-anime-wall"] : []) + (accent.map { ["--tv-fixture-accent", $0] } ?? []) + extra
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
        // The card is in the middle of the wall, so the first quarter may be above it.
        expect("The order is kept") {
            app.buttons["tv.anime.sort"].label.contains("开播时间")
                && app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "20\\d\\d [春夏秋冬] · \\d+ 部")).firstMatch.exists
        }
        keep("quarters-after-back", of: app)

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

    /// 3.5.1: what has no day this week is behind two buttons under the days, folded at first and one open at a time.
    func testWhatHasFinishedIsBehindAButton() throws {
        let app = launch(), remote = XCUIRemote.shared
        func slot(_ number: String) -> XCUIElement { app.buttons["tv.anime.slot.fixture.anime." + number] }
        func fold(_ name: String) -> XCUIElement { app.buttons["tv.anime.schedule.fold." + name] }
        func onSlot() -> Bool { app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH %@", "tv.anime.slot.")).firstMatch.exists }
        func isOpen(_ name: String) -> Bool { fold(name).value as? String == "已展开" }
        let ended = fold("ended"), upcoming = fold("upcoming"), info = app.descendants(matching: .any)["tv.anime.info"]
        try select("tv.library.fixture.series", in: app)
        try select("tv.anime.schedule", in: app)
        XCTAssertTrue(ended.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(ended.label, "已播完，13 部"); XCTAssertEqual(upcoming.label, "还没开播，1 部")
        XCTAssertFalse(isOpen("ended") || isOpen("upcoming") || slot("04").exists || slot("13").exists, "both are folded at first")

        // Under a day's last show are the buttons, and up from them is that day again, not the one over the button.
        for (day, last) in [("Friday", "17"), ("Sunday", "06"), ("Monday", "05")] {
            try focus("tv.anime.slot.fixture.anime." + last, in: app)
            remote.press(.down)
            expect("\(day)'s last show leads down to a button") { ended.hasFocus || upcoming.hasFocus }
            remote.press(.up)
            expect("and the button back up to \(day)") { slot(last).hasFocus }
        }

        // The focus stays on the button; the works under it are the week's own rows.
        try focus("tv.anime.slot.fixture.anime.17", in: app)
        remote.press(.down)
        try select("tv.anime.schedule.fold.ended", in: app)
        expect("The works that are over are shown") { isOpen("ended") && slot("04").exists && slot("23").exists }
        XCTAssertTrue(ended.hasFocus, "the focus stays on the button")
        XCTAssertTrue(slot("04").label.contains("12/6 播完") && slot("04").label.contains("看完了"), slot("04").label)
        XCTAssertTrue(slot("15").label.contains("还有 5 集没看"), slot("15").label)
        Thread.sleep(forTimeInterval: 0.6)
        keep("schedule-ended", of: app)
        XCTAssertTrue(slot("04").isHittable, "its first row is on the screen: \(slot("04").frame)")
        XCTAssertEqual(slot("09").frame.minX, slot("03").frame.minX, accuracy: 1, "the rows stand in the days' columns")
        remote.press(.down)
        expect("Down leads to the works") { onSlot() }
        for _ in 0..<4 { remote.press(.right) }
        remote.press(.down)
        expect("The info bar is about the one with the focus") { onSlot() && info.exists && info.label.contains("播完") }
        keep("schedule-ended-second-row", of: app)
        remote.press(.up); remote.press(.up)
        expect("Up from the first row is the button that is open") { ended.hasFocus }
        remote.press(.up)
        expect("and above it the day one came from") { slot("17").hasFocus }

        // One at a time: the other button puts its works there instead.
        try select("tv.anime.schedule.fold.upcoming", in: app)
        expect("What has not begun takes the place") { isOpen("upcoming") && !isOpen("ended") && slot("13").exists && !slot("04").exists }
        remote.press(.down)
        expect("It is reached") { slot("13").hasFocus && info.label.contains("1/8 开播") }
        remote.press(.up)
        expect("and leads back to its own button, not to the first") { upcoming.hasFocus }

        // A work opens from here, and the page is as it was afterwards.
        try select("tv.anime.schedule.fold.ended", in: app)
        try select("tv.anime.slot.fixture.anime.15", in: app)
        expect("The work's page opens") { !ended.exists && app.buttons["tv.back"].exists }
        remote.press(.menu)
        expect("Back on the work, with the button still open", timeout: 10) { isOpen("ended") && slot("15").hasFocus }

        // One the library does not hold is listed with the whole quarter, and only named.
        try select("tv.anime.schedule.everything", in: app)
        expect("The one that is not in the library") { ended.label == "已播完，14 部" && slot("29").exists }
        XCTAssertTrue(slot("29").label.contains("片库里没有"), slot("29").label)
        try select("tv.anime.slot.fixture.anime.29", in: app)
        XCTAssertTrue(app.staticTexts["片库里没有《沉船打捞日志》"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(slot("29").exists, "nothing opens")

        // Another press folds it.
        try select("tv.anime.schedule.fold.ended", in: app)
        expect("The works are gone and the focus stays") { !isOpen("ended") && !slot("04").exists && ended.hasFocus }

        // A week without anything still leads to the buttons.
        try select("tv.anime.schedule.quarter", in: app)
        try select("2026 夏", in: app)
        expect("Nothing of the summer is in the week") { ended.label == "已播完，3 部" && !slot("01").exists }
        try focus("tv.anime.schedule.following", in: app)
        remote.press(.down)
        expect("Down from the bar are the buttons") { ended.hasFocus }
        keep("schedule-empty-week", of: app)
        remote.press(.select); remote.press(.down)
        expect("and under them the works") { onSlot() }
        remote.press(.up); remote.press(.up)
        expect("and above them the bar") { !onSlot() && !ended.hasFocus }
    }

    /// Tags go one at a time unless the switch in their group says otherwise, as on the other clients.
    func testTheTagsSwitchIsReachedWithTheRemote() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        let count = app.staticTexts["tv.anime.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10), app.debugDescription)
        func number() -> Int { Int(count.label.prefix { $0.isNumber }) ?? -1 }
        func chosen(_ tag: String) -> Bool { (app.buttons["tv.anime.filter.tag." + tag].value as? String)?.hasPrefix("已选") == true }
        func mode(_ id: String) -> Bool { app.buttons["tv.anime.tagmode." + id].value as? String == "已选" }

        try select("tv.anime.group.tag", in: app)
        let heading = app.buttons["tv.anime.group.tag"], one = app.buttons["tv.anime.tagmode.one"], first = app.buttons["tv.anime.filter.tag.日常"]
        XCTAssertTrue(one.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(mode("one") && !mode("all") && !mode("any"), "单选 is where a wall starts")
        XCTAssertTrue(one.frame.minY >= heading.frame.maxY - 1 && one.frame.maxY <= first.frame.minY + 1, "The switch is between the heading and the options")
        for id in ["one", "all", "any"] {
            let frame = app.buttons["tv.anime.tagmode." + id].frame
            XCTAssertTrue(frame.minX >= heading.frame.minX - 1 && frame.maxX <= heading.frame.maxX + 1, "\(id) fits in the rail")
        }

        // One at a time: a second tag takes the first one's place.
        try select("tv.anime.filter.tag.日常", in: app)
        try select("tv.anime.filter.tag.奇幻", in: app)
        expect("Only the second tag is chosen") { chosen("奇幻") && !chosen("日常") }
        let alone = number()
        keep("tags-one", of: app)

        // 同时满足, reached with the arrows: works that hold both.
        try select("tv.anime.tagmode.all", in: app)
        expect("同时满足 is chosen") { mode("all") && !mode("one") }
        XCTAssertTrue(chosen("奇幻"), "The tag stays chosen")
        try select("tv.anime.filter.tag.日常", in: app)
        expect("Both tags are chosen") { chosen("奇幻") && chosen("日常") }
        let both = number()
        XCTAssertLessThanOrEqual(both, alone)
        keep("tags-all", of: app)
        // 满足其一: works that hold either.
        try select("tv.anime.tagmode.any", in: app)
        expect("满足其一 is chosen") { mode("any") && !mode("all") }
        expect("At least as many works as with one of them") { number() >= alone && number() >= both }

        // Back to one at a time: the tag chosen last stays.
        try select("tv.anime.tagmode.one", in: app)
        expect("日常, chosen last, stays") { mode("one") && chosen("日常") && !chosen("奇幻") }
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

    /// 新海报墙 off: the library opens as the server lists it. 获取番剧资料 off:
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
        expect("The wall the server lists takes its place") { !app.staticTexts["tv.anime.count"].exists && app.buttons["tv.library.sort"].exists }
        XCTAssertTrue(app.buttons["tv.item.fixture.show"].exists)
    }

    /// Without the launch flag the anime wall is not shown at all.
    func testTheWallIsOnlyShownWhenAskedFor() throws {
        let app = launch(wall: false)
        try select("tv.library.fixture.series", in: app)
        XCTAssertTrue(app.buttons["tv.library.sort"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.staticTexts["tv.anime.count"].exists)
    }

    /// The orders run both ways, a mark can be set from a card, and another library opens from its name.
    func testTheWallTurnsRoundMarksAndChangesLibrary() throws {
        let app = launch()
        try select("tv.library.fixture.series", in: app)
        let sort = app.buttons["tv.anime.sort"]
        XCTAssertTrue(sort.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(sort.label.hasSuffix("↓"), sort.label)
        try select("tv.anime.sort", in: app)
        keep("directions", of: app)
        try select("升序 ↑", in: app)
        expect("The order runs the other way") { sort.label.hasSuffix("↑") }

        let first = try firstCard("tv.anime.card.", in: app)
        try focus(first, in: app)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(line("收藏", in: app).waitForExistence(timeout: 5), app.debugDescription)
        keep("menu", of: app)
        try choose("收藏", in: app)
        expect("What came of it is said") { app.staticTexts["tv.notice"].exists && app.staticTexts["tv.notice"].label == "已收藏" }

        try select("tv.wall.library", in: app)
        try select("电影", in: app)
        expect("The film library takes its place", timeout: 10) { app.staticTexts["tv.anime.count"].exists && app.staticTexts["tv.anime.count"].label == "8 部" }
        XCUIRemote.shared.press(.menu)
        expect("Back is the home, not the other library") { app.buttons["tv.home.hero"].exists }
    }

    /// 搜索 looks through the whole server: rows by kind, one press down from one to the next, and Back to the card it left.
    func testASearchOfTheWholeServer() throws {
        let app = launch(wall: false, extra: ["--tv-fixture-long-library", "--tv-fixture-art", try art().path])
        try select("tv.search", in: app)
        let earlier = app.buttons["tv.search.recent.0"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5), app.debugDescription)
        keep("search-before", of: app)
        try select("tv.search.recent.0", in: app)
        let series = app.buttons["tv.item.fixture.show"]
        expect("The first result has the focus", timeout: 10) { series.exists && series.hasFocus }
        XCTAssertTrue(app.staticTexts["tv.search.kind.剧集"].exists && app.staticTexts["tv.search.kind.电影"].exists)
        keep("search-found", of: app)
        XCUIRemote.shared.press(.down)
        expect("One press down is the next kind") { app.buttons["tv.item.fixture.movie"].hasFocus }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 8), app.debugDescription)
        XCUIRemote.shared.press(.menu)
        expect("Back is the card", timeout: 8) { app.buttons["tv.item.fixture.movie"].exists && app.buttons["tv.item.fixture.movie"].hasFocus }
        XCUIRemote.shared.press(.menu)
        expect("Back again is the home, on the way in") { app.buttons["tv.home.hero"].exists && app.buttons["tv.search"].hasFocus }
    }

    /// Far to the right in a row of results: Back is that card, though the row is made anew from its beginning.
    func testAResultFarToTheRightHasTheFocusAgain() throws {
        let app = launch(wall: false, extra: ["--tv-fixture-long-library"])
        try select("tv.search", in: app)
        try select("tv.search.recent.1", in: app)
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tv.item.")), held = cards.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        expect("The first result has the focus", timeout: 10) { held.exists }
        let first = held.identifier
        for _ in 0..<13 { XCUIRemote.shared.press(.right); Thread.sleep(forTimeInterval: 0.2) }
        expect("Far to the right") { held.exists && held.identifier != first }
        let left = held.identifier
        for round in 1...2 {
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 8), app.debugDescription)
            XCUIRemote.shared.press(.menu)
            expect("Back is the card, round \(round)", timeout: 8) { app.buttons[left].exists && app.buttons[left].hasFocus }
        }
        keep("search-far-right", of: app)
    }

    /// A work of an anime library opened on the home leads back to its card on the wall, each time, and not to 返回.
    func testAHomeWorkLeadsBackToItsCardOnTheWall() throws {
        let app = launch()
        try focus("tv.library.fixture.series", in: app)
        try focus("tv.home.hero", in: app)
        XCUIRemote.shared.press(.down)
        try select("tv.item.fixture.anime.13", in: app)
        let card = app.buttons["tv.anime.card.fixture.anime.13"], count = app.staticTexts["tv.anime.count"]
        for round in 1...2 {
            expect("Its page is open, round \(round)", timeout: 8) { app.buttons["tv.detail.favorite"].exists && !count.exists }
            XCUIRemote.shared.press(.menu)
            expect("Back is its card on the wall, round \(round)", timeout: 10) { card.exists && card.hasFocus }
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(card.hasFocus, "And it stays there")
            if round == 1 { XCUIRemote.shared.press(.select) }
        }
        keep("home-work-back", of: app)
        XCUIRemote.shared.press(.menu)
        expect("Then the home") { app.buttons["tv.home.hero"].exists }
    }

    /// A library that cannot be read says so in its place and is read when asked again.
    func testALibraryThatCannotBeReadOffersToTryAgain() throws {
        let app = launch(extra: ["--tv-fixture-wall-fails", "1"])
        try select("tv.library.fixture.series", in: app)
        let said = app.staticTexts["tv.anime.failed"]
        XCTAssertTrue(said.waitForExistence(timeout: 10), app.debugDescription)
        expect("The remote is where something can be done") { app.buttons["tv.anime.failed.action"].hasFocus }
        keep("failed", of: app)
        XCUIRemote.shared.press(.select)
        expect("The works are there") { app.staticTexts["tv.anime.count"].label == "24 部" && !said.exists }
    }

    /// On both walls the row the focus comes to is to be seen whole, its names above the info bar, step by step and
    /// after a fast way down.
    func testTheRowWithTheFocusIsSeenWhole() throws {
        var cut: [String] = []
        for anime in [false, true] {
            let app = launch(wall: anime, extra: anime ? [] : ["--tv-fixture-long-library"])
            try select(anime ? "tv.library.fixture.series" : "tv.library.fixture.movies", in: app)
            let card = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            expect("The focus is on a card", timeout: 10) { card.exists && (card.identifier.hasPrefix("tv.item.") || card.identifier.hasPrefix("tv.anime.card.")) }
            let bar = app.descendants(matching: .any)["tv.anime.info"].firstMatch
            let edge = app.buttons[anime ? "tv.anime.preset.updates" : "tv.wall.preset.recent"]
            for presses in anime ? [1, 1, 1] : [1, 1, 1, 9] {
                for _ in 0..<presses { XCUIRemote.shared.press(.down) }
                // What the viewer sees at once: a wall that is put right only later would jump.
                RunLoop.current.run(until: Date().addingTimeInterval(1.4))
                let name = app.staticTexts["tv.anime.title." + (card.identifier.components(separatedBy: anime ? "tv.anime.card." : "tv.item.").last ?? "")]
                if !edge.exists || card.frame.minY < edge.frame.maxY { cut.append("\(card.identifier) begins at \(card.frame.minY)") }
                if name.exists ? name.frame.maxY > bar.frame.minY : card.frame.maxY > bar.frame.minY { cut.append("\(card.identifier) ends under the info bar") }
            }
            keep(anime ? "whole-anime" : "whole-library", of: app)
            app.terminate()
        }
        XCTAssertEqual(cut, [])
    }

    /// The wall of a library the server lists: filters, orders, looks and shortcuts, and a library longer than one part.
    func testTheWallTheServerListsAnswersTheRemote() throws {
        let app = launch(wall: false, extra: ["--tv-fixture-long-library", "--tv-fixture-art", try art().path])
        try select("tv.library.fixture.movies", in: app)
        let count = app.staticTexts["tv.wall.count"], first = app.buttons["tv.item.fixture.film.001"]
        XCTAssertTrue(count.waitForExistence(timeout: 10), app.debugDescription)
        expect("The number of works is told") { count.label == "201 部" }
        expect("The first card takes the focus") { first.exists && first.hasFocus }
        let info = app.descendants(matching: .any)["tv.anime.info"]
        expect("The info bar is about it") { info.exists && info.label.contains("第 1 部影片") }
        keep("server-wall", of: app)

        // Further down, the rest has arrived without a button to press for it.
        XCTAssertFalse(app.buttons["加载更多"].exists)
        for _ in 0..<18 { XCUIRemote.shared.press(.down) }
        expect("The focus is past the first part", timeout: 10) {
            let focused = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            return focused.exists && (Int(focused.identifier.suffix(3)) ?? 0) > 90
        }
        // The wall has come to rest: the whole card with the focus is to be seen.
        RunLoop.current.run(until: Date().addingTimeInterval(1.8))
        keep("server-wall-deep", of: app)
        let deep = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.identifier
        XCTAssertGreaterThanOrEqual(app.buttons[deep].frame.minY, app.buttons["tv.wall.preset.recent"].frame.maxY, "The head of the card is not cut")
        // A work opens and Back returns to its card.
        XCUIRemote.shared.press(.select)
        expect("The work opens") { !count.exists }
        XCUIRemote.shared.press(.menu)
        expect("Back returns to the card", timeout: 10) { app.buttons[deep].exists && app.buttons[deep].hasFocus }
        XCUIRemote.shared.press(.menu)
        expect("Back again is the home") { app.buttons["tv.home.hero"].exists }

        try select("tv.library.fixture.movies", in: app)
        try select("tv.wall.filter.state.done", in: app)
        expect("Only what was watched") { count.label == "40 / 201 部" }
        XCTAssertTrue(app.buttons["tv.wall.filter.state.done"].hasFocus, "The focus stays in the rail")
        XCTAssertTrue(app.buttons["tv.wall.chosen.state.done"].exists)
        keep("server-filtered", of: app)
        try select("tv.wall.clear", in: app)
        expect("All of them again") { count.label == "201 部" }

        let sort = app.buttons["tv.library.sort"]
        try select("tv.library.sort", in: app)
        keep("server-sorts", of: app)
        try select("评分", in: app)
        expect("The highest scores first") { sort.label.contains("评分 ↓") }
        try select("tv.library.sort", in: app)
        try select("升序 ↑", in: app)
        expect("The other way round") { sort.label.contains("评分 ↑") }

        try select("tv.library.look", in: app)
        try select("列表", in: app)
        expect("The list is shown") { app.buttons["tv.library.look"].label.contains("列表") }
        keep("server-list", of: app)
        try select("tv.library.look", in: app)
        try select("宽图", in: app)
        expect("Wide pictures are shown") { app.buttons["tv.library.look"].label.contains("宽图") }
        keep("server-wide", of: app)
        try select("tv.library.look", in: app)
        try select("海报", in: app)

        try select("tv.wall.preset.unseen", in: app)
        expect("A shortcut filters and sorts") { sort.label.contains("最近添加 ↓") && app.buttons["tv.wall.chosen.state.unseen"].exists }
        try select("tv.wall.preset.unseen", in: app)
        expect("Pressed again the kept order is back") { sort.label.contains("评分 ↑") && count.label == "201 部" }

        try select("tv.wall.library", in: app)
        try select("录像", in: app)
        expect("Recordings have wide cards of their own accord", timeout: 10) { count.label == "7 项" && app.buttons["tv.library.look"].label.contains("宽图") }
        keep("server-recordings", of: app)
        let recording = try firstCard("tv.item.", in: app)
        try focus(recording, in: app)
        XCUIRemote.shared.press(.select, forDuration: 1.2)
        XCTAssertTrue(line("打开作品", in: app).waitForExistence(timeout: 5), app.debugDescription)
        keep("server-menu", of: app)
    }

    private func firstCard(_ prefix: String, in app: XCUIApplication) throws -> String {
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), app.debugDescription)
        return card.identifier
    }
    /// Posters of two colours for the long library.
    private func art() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tv-wall-art", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 1...201 {
            let colours = [UIColor(hue: CGFloat(number % 17) / 17, saturation: 0.6, brightness: 0.5, alpha: 1), UIColor(hue: CGFloat(number % 11) / 11, saturation: 0.7, brightness: 0.2, alpha: 1)]
            try Self.poster(colours).write(to: folder.appendingPathComponent(String(format: "fixture.film.%03d.poster.jpg", number)))
        }
        return folder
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
            let row = app.buttons["tv.anime.slot.fixture.anime.01"]
            XCTAssertTrue(row.label.contains("在追"), "the reader says 在追 too: \(row.label)")

            // The works behind the button are rows as in the week: in 2026 夏 one
            // of them is followed (排球部) and one not (风铃坂), each focused in turn.
            try select("tv.anime.schedule.following", in: app)
            try select("tv.anime.schedule.quarter", in: app)
            try select("2026 夏", in: app)
            try focus("tv.anime.schedule.fold.ended", in: app)
            keep("时间表按钮-聚焦-" + name, of: app)
            XCUIRemote.shared.press(.select)
            let followed = app.buttons["tv.anime.slot.fixture.anime.15"], other = app.buttons["tv.anime.slot.fixture.anime.04"]
            expect("The ended works are listed under the button") { followed.exists && other.exists }
            XCTAssertTrue(followed.label.contains("在追"), followed.label)
            XCTAssertFalse(other.label.contains("在追"), other.label)
            try focus("tv.anime.slot.fixture.anime.04", in: app)
            keep("时间表已播完-未追聚焦-" + name, of: app)
            try focus("tv.anime.slot.fixture.anime.15", in: app)
            keep("时间表已播完-在追聚焦-" + name, of: app)
            app.terminate()
        }
    }

    /// 3.3.6 (Codex, Apple stage 3b): the marks of a card over posters as they
    /// come, light and dark, with a title on two lines, a score that names its
    /// source and a count of three digits on the same card. The corners must not
    /// meet, the row's tops stay in line and the white stays readable. The
    /// posters are drawn here, in a folder of this run that goes with it.
    func testCardMarksOverLightAndDarkPosters() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tv-wall-art-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let posters: [(String, [UIColor])] = [
            ("01", [UIColor(white: 0.98, alpha: 1), UIColor(red: 0.96, green: 0.92, blue: 0.80, alpha: 1)]),   // light: paper and cream
            ("20", [UIColor(white: 0.04, alpha: 1), UIColor(red: 0.05, green: 0.08, blue: 0.20, alpha: 1)]),   // dark: night
            ("05", [UIColor(red: 0.86, green: 0.93, blue: 1, alpha: 1), .white]),                               // light: sky
            ("12", [UIColor(red: 0.12, green: 0.02, blue: 0.03, alpha: 1), UIColor(red: 0.55, green: 0.10, blue: 0.12, alpha: 1)]),
            ("13", [UIColor(red: 1, green: 0.97, blue: 0.70, alpha: 1), .white]),
        ]
        for (number, colours) in posters {
            try Self.poster(colours).write(to: folder.appending(path: "fixture.anime.\(number).poster.jpg"))
        }
        for (accent, name) in [("#5CDEC6", "薄荷青"), ("#E4E9F4", "雾白")] {
            let app = launch(accent: accent, extra: ["--tv-fixture-showcase", "--tv-fixture-art", folder.path])
            try select("tv.library.fixture.series", in: app)
            let first = app.buttons["tv.anime.card.fixture.anime.01"]
            expect("The first card takes the focus") { first.exists && first.hasFocus }
            Thread.sleep(forTimeInterval: 1)
            // The row's tops in line: the cards that are not focused start at one height.
            let row = ["13", "20", "05", "12", "06"].map { app.buttons["tv.anime.card.fixture.anime." + $0].frame.minY }
            XCTAssertLessThan((row.max() ?? 0) - (row.min() ?? 0), 1, "tops of the first row: \(row)")
            // A long title takes two lines, and the line under it moves down rather than over it.
            let long = app.staticTexts["tv.anime.title.fixture.anime.20"].frame, short = app.staticTexts["tv.anime.title.fixture.anime.13"].frame
            XCTAssertGreaterThan(long.height, short.height * 1.6, "two lines: \(long) against \(short)")
            keep("卡面压力-浅色焦点-" + name, of: app)
            try focus("tv.anime.card.fixture.anime.20", in: app)
            keep("卡面压力-深色焦点-" + name, of: app)
            app.terminate()
        }
    }

    /// A plain poster of two colours with a few soft shapes, the size Emby sends.
    private static func poster(_ colours: [UIColor]) throws -> Data {
        let size = CGSize(width: 400, height: 600)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours.map(\.cgColor) as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            for (index, colour) in colours.reversed().enumerated() {
                colour.withAlphaComponent(0.5).setFill()
                cg.fillEllipse(in: CGRect(x: 40 + index * 150, y: 80 + index * 260, width: 220, height: 220))
            }
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.85))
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

    /// A line of the menu a long press opened: a cell, where the lists of the wall are buttons.
    private func line(_ title: String, in app: XCUIApplication) -> XCUIElement { app.cells.containing(NSPredicate(format: "label == %@", title)).firstMatch }
    private func choose(_ title: String, in app: XCUIApplication) throws {
        let line = line(title, in: app)
        XCTAssertTrue(line.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<12 where !line.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(line.hasFocus, app.debugDescription)
        XCUIRemote.shared.press(.select)
    }
    private func focus(_ identifier: String, in app: XCUIApplication) throws { try focus(app.buttons[identifier].firstMatch, called: identifier, in: app) }
    /// Walks the focus to a button with the arrows, as a viewer would.
    private func focus(_ target: XCUIElement, called identifier: String, in app: XCUIApplication) throws {
        XCTAssertTrue(target.waitForExistence(timeout: 8), "Missing button: \(identifier). UI: \(app.debugDescription)")
        var wanted: XCUIRemote.Button?, stuck = 0, previous = ""
        for _ in 0..<60 {
            if target.hasFocus { return }
            // The search field lies on the way from the rail to the name of the library. The tree does not say that a
            // field has the focus; where no button has it, the field does.
            let button = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            let current = button.exists ? button : app.textFields.firstMatch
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
