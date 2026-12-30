import XCTest

/// 上报问题, 我的报错, the log and 更多 with the remote. The fixture takes the reports itself: nothing is sent anywhere, and
/// what the real service answers is not checked here.
@MainActor
final class TVFaultReportTests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tv-fixture"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["tv.library.fixture.movies"].waitForExistence(timeout: 15))
        return app
    }

    /// From the settings: which work, what is wrong, what is sent, that it was; then it is among one's own.
    func testAReportFromTheSettings() throws {
        let app = launch(["--tv-fixture-report-fails", "1"])
        try select("tv.quality", in: app)
        try select("tv.settings.report", in: app)
        XCTAssertTrue(app.buttons["tv.report.general"].waitForExistence(timeout: 10), app.debugDescription)
        expect("The first choice has the focus") { app.buttons["tv.report.general"].hasFocus }
        keep("report-works")
        try select("tv.report.work0", in: app)
        let first = app.buttons["tv.report.playback_error0"]
        expect("What is wrong is chosen next") { first.exists && first.hasFocus }
        keep("report-kinds")
        try select("tv.report.playback_error1", in: app)
        let send = app.buttons["tv.report.send"]
        expect("What will be sent is shown, with 发送 under the thumb") { send.exists && send.hasFocus }
        keep("report-check")
        // The log can be read before it goes.
        try select("tv.report.read", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["tv.log.0"].waitForExistence(timeout: 5), app.debugDescription)
        keep("report-log")
        XCUIRemote.shared.press(.menu)
        expect("Back is the page before") { send.exists }
        try select("tv.report.send", in: app)
        let problem = app.staticTexts["tv.report.problem"]
        expect("A try that failed is said, and nothing is lost") { problem.exists && send.label.hasPrefix("重新发送") }
        keep("report-failed")
        try select("tv.report.send", in: app)
        expect("Sent, and its log too", timeout: 10) { app.staticTexts["tv.report.sent"].exists && app.staticTexts["tv.report.logged"].exists }
        expect("完成 has the focus") { app.buttons["tv.report.done"].hasFocus }
        keep("report-sent")
        XCUIRemote.shared.press(.select)
        try select("tv.settings.reports", in: app)
        XCTAssertTrue(app.buttons["tv.report.own1"].waitForExistence(timeout: 10), app.debugDescription)
        keep("report-own")
        try select("tv.report.own1", in: app)
        XCTAssertTrue(app.staticTexts["tv.report.resolution"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tv.report.resolution"].label, "已经换成时间轴正确的字幕。")
        keep("report-mine")
        XCUIRemote.shared.press(.menu); XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.settings.log"].waitForExistence(timeout: 5))
        try select("tv.settings.log", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["tv.log.0"].waitForExistence(timeout: 5))
        keep("settings-log")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.settings.log"].waitForExistence(timeout: 5))
        keep("settings-about")
    }

    /// Over a film: that is held, goes on afterwards, and who leaves before the answer is told all the same.
    func testAReportOverAFilmHoldsItAndLetsItGoOn() throws {
        let app = launch(["--tv-fixture-media", "bundled"])
        try play(app)
        try select("tv.player.more", in: app)
        expect("更多 opens on 上报问题") { app.buttons["tv.more.report"].hasFocus }
        keep("more")
        try select("tv.more.aspect.zoom", in: app)
        expect("The shape is chosen on the spot") { app.buttons["tv.more.aspect.zoom"].value as? String == "已选择" }
        let facts = app.descendants(matching: .any)["tv.more.facts"]
        XCTAssertTrue(facts.waitForExistence(timeout: 5), app.debugDescription)
        try select("tv.more.report", in: app)
        XCTAssertTrue(app.buttons["tv.report.playback_error0"].waitForExistence(timeout: 10), app.debugDescription)
        keep("report-over-film")
        try select("tv.report.playback_error1", in: app)
        expect("发送 has the focus") { app.buttons["tv.report.send"].hasFocus }
        XCUIRemote.shared.press(.select)
        XCUIRemote.shared.press(.menu); XCUIRemote.shared.press(.menu)
        let pause = app.buttons["tv.player.pause"]
        keep("report-left")
        expect("The film is there again and runs", timeout: 10) { pause.exists && pause.label.contains("暂停") }
        expect("What became of the report is said over the film", timeout: 8) {
            // The page under the film says it as well.
            let notice = app.staticTexts["tv.notice"].firstMatch
            return notice.exists && notice.label == "报错已提交。"
        }
        keep("report-told-over-film")
    }

    /// The film ends while the page is open: the page stays and can be finished, and behind it is the work's page and no black.
    func testAFilmThatEndsUnderAReportLeavesNoBlackPage() throws {
        let app = launch(["--tv-fixture-media", "bundled", "--tv-fixture-report-outlives-film", "3"])
        try play(app)
        try select("tv.player.more", in: app)
        try select("tv.more.report", in: app)
        let first = app.buttons["tv.report.playback_error0"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
        try select("tv.report.playback_error1", in: app)
        // Well after the end.
        let end = Date().addingTimeInterval(5)
        while Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        XCTAssertTrue(app.buttons["tv.report.send"].waitForExistence(timeout: 5), app.debugDescription)
        keep("report-outlives-film")
        try select("tv.report.send", in: app)
        expect("The report still goes out", timeout: 10) { app.staticTexts["tv.report.sent"].exists }
        try select("tv.report.done", in: app)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5), app.debugDescription)
        expect("Nothing of the player or its black is left") {
            !app.descendants(matching: .any)["player.waiting"].exists && !app.buttons["tv.player.pause"].exists && !app.buttons["tv.player.reveal"].exists && app.buttons["tv.play"].isHittable
        }
        XCUIRemote.shared.press(.down); XCUIRemote.shared.press(.up)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.waitForExistence(timeout: 5), "The page answers the remote")
        keep("after-report")
    }

    private func play(_ app: XCUIApplication) throws {
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 20), app.debugDescription)
    }
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "fault-" + name; shot.lifetime = .keepAlways; add(shot)
    }
    private func select(_ identifier: String, in app: XCUIApplication) throws {
        let target = app.buttons[identifier].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 8), "Missing button: \(identifier). \(app.debugDescription)")
        for _ in 0..<40 {
            if target.hasFocus { XCUIRemote.shared.press(.select); return }
            guard let current = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex.last else { XCUIRemote.shared.press(.down); continue }
            let to = target.frame, from = current.frame, vertical = to.midY - from.midY
            XCUIRemote.shared.press(abs(vertical) > max(24, min(from.height, to.height) * 0.6) ? (vertical > 0 ? .down : .up) : to.midX > from.midX ? .right : .left)
        }
        XCTFail("Remote could not focus \(identifier). \(app.debugDescription)")
        throw Lost.focus
    }
    private func expect(_ description: String, timeout: TimeInterval = 5, condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        expectation.expectationDescription = description
        wait(for: [expectation], timeout: timeout)
    }
    private enum Lost: Error { case focus }
}
