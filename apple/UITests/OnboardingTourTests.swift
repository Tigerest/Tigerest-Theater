import XCTest
import UIKit

/// The first-run usage tour (native/onboardingTour.js) on iPhone and iPad, on
/// the fixture's home and item pages (apple/Tests/fixtures/tour.html). The
/// profile's settings decide who may skip it; -TigerestOnboardingTour stands in
/// for that decision on a test profile that has nothing saved.
final class OnboardingTourTests: XCTestCase {
    @MainActor private var tourURL: String {
        let fixture = ProcessInfo.processInfo.environment["TIGEREST_FIXTURE_URL"] ?? "http://127.0.0.1:18768/sub/"
        return URL(string: fixture)!.deletingLastPathComponent().absoluteString + "tour"
    }
    @MainActor private func launch(_ progress: String, keepProfile: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TIGEREST_WEB_FIXTURE"] = "1"
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES", "-TigerestOnboardingTour", progress]
            + (keepProfile ? ["--ui-testing-keep-profile"] : [])
        app.launch()
        return app
    }
    @MainActor private func connect(_ app: XCUIApplication) {
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText(tourURL)
        app.buttons["连接服务器"].tap()
    }
    @MainActor private func button(_ app: XCUIApplication, _ title: String) -> XCUIElement { app.webViews.buttons[title] }
    @MainActor private func text(_ app: XCUIApplication, _ label: String) -> XCUIElement { app.webViews.staticTexts[label] }
    @MainActor private func count(_ app: XCUIApplication) -> String {
        let element = app.webViews.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ / [0-9]+")).firstMatch
        return element.waitForExistence(timeout: 5) ? element.label : ""
    }
    @MainActor private func expect(_ description: String, timeout: TimeInterval = 10, _ condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        expectation.expectationDescription = description
        wait(for: [expectation], timeout: timeout)
    }
    /// The client's back: a swipe in from the left edge (WebHost.swipeBack).
    @MainActor private func swipeBack(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
    }
    @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    override func tearDown() async throws {
        await MainActor.run { XCUIDevice.shared.orientation = .portrait }
    }

    /// A new profile: the tour starts by itself, has no way out before its last
    /// card, the back swipe goes back a card, and it does not come back. An iPad
    /// runs it lying down (the bubble beside what it explains), the other test
    /// standing up; an iPhone runs both standing up (the bubble across the screen).
    @MainActor func testNewProfileWalksEveryStepOnceAndCannotSkip() {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        let app = launch("new"); connect(app)
        XCTAssertTrue(button(app, "开始").waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(text(app, "欢迎使用大河影院").exists)
        XCTAssertFalse(button(app, "跳过").exists, "A new user's tour offers no 跳过")
        XCTAssertFalse(button(app, "退出引导").exists, "A new user's tour has no ×")
        let total = Int(count(app).components(separatedBy: " / ").last ?? "") ?? 0
        XCTAssertTrue((11...12).contains(total), "iPhone and iPad have 11 steps, 12 with interpolation: \(count(app))")
        swipeBack(app)
        XCTAssertTrue(button(app, "开始").exists && count(app) == "1 / \(total)", "The first card has nothing to go back to")
        button(app, "开始").tap()
        XCTAssertTrue(text(app, "媒体夹").waitForExistence(timeout: 10))
        swipeBack(app)
        XCTAssertTrue(button(app, "开始").waitForExistence(timeout: 10), "The back swipe goes back a card for a new user")

        // The 3.3.6 shared tour (dcbadc9) renamed 媒体库 and 推荐海报.
        var titles = ["欢迎使用大河影院", "媒体夹", "正在观看", "作品列表", "作品页", "一起看", "评论区", "客户端菜单", "消息", "播放器"]
        if total == 12 { titles.append("补帧") }
        titles.append("引导结束")
        for (index, title) in titles.enumerated() {
            XCTAssertTrue(text(app, title).waitForExistence(timeout: 15), "Step \(index + 1) should be \(title): \(app.webViews.firstMatch.debugDescription)")
            expect("\(title) is card \(index + 1) of \(total)") { self.count(app) == "\(index + 1) / \(total)" }
            XCTAssertFalse(button(app, "退出引导").exists)
            keep(app, String(format: "tour-new-%02d", index + 1))
            if title == "客户端菜单" {
                XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "下载与离线媒体")).firstMatch.exists)
            }
            if title == "播放器" {
                XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "双击暂停", "手势图标")).firstMatch.exists, "Touch devices are told the gestures and where to see them again")
            }
            let next = button(app, index == 0 ? "开始" : index == titles.count - 1 ? "完成" : "下一步")
            XCTAssertTrue(next.waitForExistence(timeout: 10), "Card \(title) lacks its button")
            next.tap()
        }
        XCTAssertTrue(text(app, "引导状态 done").waitForExistence(timeout: 10), "A finished tour is saved as done")
        XCTAssertFalse(button(app, "完成").exists)

        app.terminate()
        let again = launch("new", keepProfile: true)
        XCTAssertTrue(text(again, "引导状态 done").waitForExistence(timeout: 30), again.debugDescription)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(button(again, "开始").exists, "A finished tour does not start again")
        XCTAssertTrue(text(again, "引导状态 done").exists)
    }

    /// Settings an earlier version left: the tour starts by itself and can be
    /// left with ×, 跳过 or the back swipe; the client settings open it again.
    @MainActor func testUpgradedProfileCanSkipAndReopenFromTheClientSettings() {
        let app = launch("upgrade"); connect(app)
        XCTAssertTrue(button(app, "开始").waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(button(app, "跳过").exists && button(app, "退出引导").exists)
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "随时可以点 × 退出")).firstMatch.exists)
        keep(app, "tour-upgrade-welcome")
        button(app, "开始").tap()
        XCTAssertTrue(text(app, "媒体夹").waitForExistence(timeout: 10))
        button(app, "退出引导").tap()
        XCTAssertTrue(text(app, "引导状态 skipped").waitForExistence(timeout: 10), "× saves skipped")
        XCTAssertFalse(button(app, "下一步").exists)

        // 恢复本页默认值 resets what the page shows and keeps what it does not: the
        // tour's progress (it must not start again) and the server (the page stays).
        button(app, "打开客户端设置").tap()
        let reset = button(app, "恢复本页默认值")
        XCTAssertTrue(reset.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.8)
        reset.tap()
        let confirm = button(app, "恢复默认")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        confirm.tap()
        Thread.sleep(forTimeInterval: 1.5) // The settings page is rebuilt with the defaults.
        // This profile started with the web pages. The default brings the native ones back, for
        // which the page is loaded anew, and the window goes with it.
        let close = button(app, "返回")
        if close.waitForExistence(timeout: 5) { close.tap() }
        XCTAssertTrue(text(app, "引导状态 skipped").waitForExistence(timeout: 10), "恢复本页默认值 keeps the tour's progress")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(button(app, "开始").exists, "恢复本页默认值 does not start the tour again")

        func reopen() {
            button(app, "打开客户端设置").tap()
            let entry = button(app, "重新打开引导")
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "The client settings offer 重新打开引导")
            Thread.sleep(forTimeInterval: 0.8)
            XCTAssertEqual(app.keyboards.count, 0, "Opening the settings does not raise the keyboard over their buttons")
            entry.tap()
            XCTAssertTrue(button(app, "开始").waitForExistence(timeout: 15), "The tour starts again from the client settings")
            XCTAssertTrue(button(app, "跳过").exists, "A reopened tour can be skipped")
        }
        reopen()
        button(app, "跳过").tap()
        XCTAssertTrue(text(app, "引导状态 skipped").waitForExistence(timeout: 10))

        reopen()
        button(app, "开始").tap()
        XCTAssertTrue(text(app, "媒体夹").waitForExistence(timeout: 10))
        swipeBack(app)
        XCTAssertTrue(text(app, "引导状态 skipped").waitForExistence(timeout: 10), "The back swipe closes a tour that can be skipped")
        XCTAssertFalse(button(app, "下一步").exists)

        app.terminate()
        let again = launch("upgrade", keepProfile: true)
        XCTAssertTrue(text(again, "引导状态 skipped").waitForExistence(timeout: 30), again.debugDescription)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(button(again, "开始").exists, "A skipped tour does not start again")
    }

    /// The profile's own decision (`auto` asks a test run for it): one without settings is new.
    @MainActor func testAProfileWithoutSettingsIsNew() {
        let app = launch("auto"); connect(app)
        XCTAssertTrue(button(app, "开始").waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertFalse(button(app, "跳过").exists, "A profile without settings cannot skip the tour")
        XCTAssertFalse(button(app, "退出引导").exists)
    }

    /// Other UI tests never meet the tour: without the argument a test profile has it off.
    @MainActor func testTestProfilesKeepTheTourOffByDefault() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launch(); connect(app)
        XCTAssertTrue(text(app, "引导状态 off").waitForExistence(timeout: 30), app.debugDescription)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(button(app, "开始").exists)
    }
}
