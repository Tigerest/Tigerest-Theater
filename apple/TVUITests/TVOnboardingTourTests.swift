import XCTest

/// The usage tour on Apple TV (TVTourView), driven by the remote on the
/// fixture's home page. `-TigerestOnboardingTour` stands in for the new or
/// upgraded decision; fixture runs keep the tour off without it.
@MainActor
final class TVOnboardingTourTests: XCTestCase {
    private func launch(_ progress: String?, keepProgress: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tv-fixture"] + (progress.map { ["-TigerestOnboardingTour", $0] } ?? []) + (keepProgress ? ["--tv-fixture-keep-tour"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["tv.library.fixture.movies"].waitForExistence(timeout: 15), app.debugDescription)
        return app
    }
    private func expect(_ description: String, timeout: TimeInterval = 6, _ condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        expectation.expectationDescription = description
        wait(for: [expectation], timeout: timeout)
    }
    private func title(_ app: XCUIApplication) -> String { app.staticTexts["tv.tour.title"].exists ? app.staticTexts["tv.tour.title"].label : "" }
    private func count(_ app: XCUIApplication) -> String { app.staticTexts["tv.tour.count"].exists ? app.staticTexts["tv.tour.count"].label : "" }
    private func card(_ app: XCUIApplication, _ expected: String, _ position: String) {
        expect("The tour shows \(expected) as \(position); now \(title(app)) \(count(app))") { self.title(app) == expected && self.count(app) == position }
    }
    private func progress(_ app: XCUIApplication) -> String { app.staticTexts["tv.fixture"].value as? String ?? "" }
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    /// The colour on screen at a point of the app (accessibility cannot tell a card that is not drawn).
    private func colour(_ app: XCUIApplication, at point: CGPoint) -> (red: Int, green: Int, blue: Int) {
        guard let image = app.screenshot().image.cgImage else { return (0, 0, 0) }
        let scale = CGFloat(image.width) / app.frame.width
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0, 0) }
        context.translateBy(x: -(point.x * scale).rounded(), y: -(CGFloat(image.height) - 1 - (point.y * scale).rounded()))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }
    /// The card is on screen: its main button is drawn in the tour's gold, inside the screen.
    private func assertCardDrawn(_ app: XCUIApplication, _ name: String) {
        let button = app.staticTexts["tv.tour.next"].frame, card = app.staticTexts["tv.tour.title"].frame
        XCTAssertTrue(app.frame.insetBy(dx: 40, dy: 40).contains(button) && app.frame.insetBy(dx: 40, dy: 40).contains(card), "\(name): the card is inside the screen")
        let edge = colour(app, at: CGPoint(x: button.minX + 9, y: button.midY))
        XCTAssertTrue(edge.red > 200 && edge.green > 150 && edge.blue < 170 && edge.red > edge.blue + 60, "\(name): the card's button is drawn in gold, found \(edge)")
    }
    /// The lit area is brighter than the dimmed screen: a point inside a lit button against the same point under the dim.
    private func brightness(_ app: XCUIApplication, of identifier: String) -> Int {
        let frame = app.buttons[identifier].frame
        let found = colour(app, at: CGPoint(x: frame.minX + 14, y: frame.midY))
        return found.red + found.green + found.blue
    }

    /// A new Apple TV: eight cards, nothing leaves the tour before the last
    /// one, Back goes back a card, and a finished tour stays finished.
    func testNewUserWalksEightCardsWithTheRemote() {
        let app = launch("new")
        XCTAssertTrue(app.staticTexts["tv.tour.title"].waitForExistence(timeout: 10), app.debugDescription)
        card(app, "欢迎使用大河影院", "1 / 8")
        XCTAssertEqual(app.staticTexts["tv.tour.next"].label, "开始")
        XCTAssertFalse(app.staticTexts["tv.tour.skip"].exists, "A new user's tour offers no 跳过")
        XCTAssertFalse(app.staticTexts["tv.tour.body"].label.contains("返回键"))
        keep(app, "tv-tour-new-01")
        // Back has nothing to go back to on the first card, and does not leave.
        XCUIRemote.shared.press(.menu)
        Thread.sleep(forTimeInterval: 1)
        card(app, "欢迎使用大河影院", "1 / 8")
        XCTAssertEqual(app.state, .runningForeground)
        XCUIRemote.shared.press(.left)
        Thread.sleep(forTimeInterval: 1)
        card(app, "欢迎使用大河影院", "1 / 8")

        XCUIRemote.shared.press(.right)
        card(app, "顶栏", "2 / 8")
        XCUIRemote.shared.press(.menu)
        card(app, "欢迎使用大河影院", "1 / 8")

        let titles = ["欢迎使用大河影院", "顶栏", "媒体库", "推荐海报", "作品列表", "作品页", "遥控器播放", "引导结束"]
        var dimmed = 0
        for (index, expected) in titles.enumerated() {
            card(app, expected, "\(index + 1) / 8")
            XCTAssertEqual(app.staticTexts["tv.tour.next"].label, index == 0 ? "开始" : index == 7 ? "完成" : "下一步")
            XCTAssertTrue(app.staticTexts["tv.tour.next"].isSelected, "Each card starts on its main button")
            XCTAssertEqual(app.staticTexts["tv.tour.previous"].exists, index > 0)
            if index > 0 { keep(app, String(format: "tv-tour-new-%02d", index + 1)) }
            assertCardDrawn(app, expected)
            // The header's buttons are lit on the 顶栏 card and dimmed on the others.
            if index == 0 { dimmed = brightness(app, of: "tv.logout") }
            if index == 1 { XCTAssertGreaterThan(brightness(app, of: "tv.logout"), dimmed + 30, "顶栏 lights the header's buttons") }
            if index < 7 { XCUIRemote.shared.press(.select) }
        }
        // Up and down move between the card's buttons; select presses the focused one.
        XCUIRemote.shared.press(.up)
        expect("上一步 takes the focus") { app.staticTexts["tv.tour.previous"].isSelected && !app.staticTexts["tv.tour.next"].isSelected }
        XCUIRemote.shared.press(.select)
        card(app, "遥控器播放", "7 / 8")
        XCUIRemote.shared.press(.left)
        card(app, "作品页", "6 / 8")
        XCUIRemote.shared.press(.right); XCUIRemote.shared.press(.right)
        card(app, "引导结束", "8 / 8")
        XCTAssertEqual(progress(app), "引导 new", "Nothing is saved before the tour ends")
        XCUIRemote.shared.press(.select)
        expect("完成 closes the tour") { !app.staticTexts["tv.tour.title"].exists }
        expect("A finished tour is saved as done") { self.progress(app) == "引导 done" }
        expect("The home page takes the remote again") { app.buttons["tv.library.fixture.movies"].hasFocus }

        app.terminate()
        let again = launch("new", keepProgress: true)
        XCTAssertEqual(progress(again), "引导 done")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(again.staticTexts["tv.tour.title"].exists, "A finished tour does not start again")
    }

    /// An Apple TV that was already in use: Back or 跳过 leaves the tour, and
    /// 播放设置 opens it again from any page.
    func testUpgradedUserSkipsAndReopensFromPlaybackSettings() {
        let app = launch("upgrade")
        XCTAssertTrue(app.staticTexts["tv.tour.title"].waitForExistence(timeout: 10), app.debugDescription)
        card(app, "欢迎使用大河影院", "1 / 8")
        XCTAssertTrue(app.staticTexts["tv.tour.skip"].exists && app.staticTexts["tv.tour.next"].isSelected)
        XCTAssertTrue(app.staticTexts["tv.tour.body"].label.contains("返回键随时退出"))
        keep(app, "tv-tour-upgrade-01")
        assertCardDrawn(app, "欢迎使用大河影院")
        XCUIRemote.shared.press(.right); XCUIRemote.shared.press(.right)
        card(app, "媒体库", "3 / 8")
        XCUIRemote.shared.press(.menu)
        expect("Back leaves a tour that can be skipped") { !app.staticTexts["tv.tour.title"].exists }
        expect("Leaving is saved as skipped") { self.progress(app) == "引导 skipped" }
        XCTAssertEqual(app.state, .runningForeground)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(app.staticTexts["tv.tour.title"].exists, "A skipped tour does not start again")

        // From a library's poster wall: 重新打开引导 returns to the home page first.
        expect("The home page takes the remote again") { app.buttons["tv.library.fixture.movies"].hasFocus }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["tv.item.fixture.movie"].waitForExistence(timeout: 10), app.debugDescription)
        reopen(app)
        XCTAssertTrue(app.staticTexts["tv.tour.title"].waitForExistence(timeout: 10), "The tour starts again from 播放设置")
        card(app, "欢迎使用大河影院", "1 / 8")
        XCTAssertTrue(app.buttons["tv.home.hero"].exists && !app.buttons["tv.back"].exists, "The tour runs on the home page")
        XCTAssertEqual(progress(app), "引导 replay")
        XCUIRemote.shared.press(.down)
        expect("跳过 takes the focus") { app.staticTexts["tv.tour.skip"].isSelected }
        XCUIRemote.shared.press(.select)
        expect("跳过 closes the tour") { !app.staticTexts["tv.tour.title"].exists }
        expect("跳过 is saved as skipped") { self.progress(app) == "引导 skipped" }
    }

    /// Other fixture tests never meet the tour.
    func testFixtureRunsKeepTheTourOff() {
        let app = launch(nil)
        XCTAssertEqual(progress(app), "引导 off")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(app.staticTexts["tv.tour.title"].exists)
    }

    private func reopen(_ app: XCUIApplication) {
        focus("tv.quality", in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["tv.quality.native"].waitForExistence(timeout: 8), app.debugDescription)
        let entry = app.buttons["tv.settings.tour"]
        for _ in 0..<60 {
            if entry.exists, entry.hasFocus { break }
            XCUIRemote.shared.press(.down)
        }
        XCTAssertTrue(entry.exists && entry.hasFocus, "播放设置 ends with 重新打开引导")
        XCUIRemote.shared.press(.select)
        expect("播放设置 closes") { !app.buttons["tv.quality.native"].exists }
    }

    private func focus(_ identifier: String, in app: XCUIApplication) {
        let target = app.buttons[identifier]
        XCTAssertTrue(target.waitForExistence(timeout: 8), "Missing button: \(identifier)")
        for _ in 0..<24 {
            if target.hasFocus { return }
            guard let current = app.buttons.allElementsBoundByIndex.first(where: { $0.hasFocus }) else {
                XCUIRemote.shared.press(.up); continue
            }
            let vertical = target.frame.midY - current.frame.midY, horizontal = target.frame.midX - current.frame.midX
            if abs(vertical) > max(50, min(current.frame.height, target.frame.height) * 0.6) {
                XCUIRemote.shared.press(vertical > 0 ? .down : .up)
            } else {
                XCUIRemote.shared.press(horizontal > 0 ? .right : .left)
            }
        }
        XCTFail("Remote could not focus \(identifier). UI: \(app.debugDescription)")
    }
}
