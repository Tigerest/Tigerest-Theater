import XCTest
import UIKit

/// The client's settings window (native/nativeshell.js) with an Emby account's
/// options in it (native/embySettings.js), on iPhone and iPad: clear of the
/// screen's edges, left by the system's back swipe, and its password fields
/// above the keyboard. The page is apple/Tests/fixtures/settings.html; no server.
final class SettingsWindowTests: XCTestCase {
    @MainActor private var settingsURL: String {
        let fixture = ProcessInfo.processInfo.environment["TIGEREST_FIXTURE_URL"] ?? "http://127.0.0.1:18768/sub/"
        return URL(string: fixture)!.deletingLastPathComponent().absoluteString + "settings"
    }
    @MainActor private var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    override func tearDown() async throws { await MainActor.run { XCUIDevice.shared.orientation = .portrait } }

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText(settingsURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(line(app, "页 首页").waitForExistence(timeout: 40), app.webViews.firstMatch.debugDescription)
        return app
    }
    @MainActor private func button(_ app: XCUIApplication, _ title: String) -> XCUIElement { app.webViews.buttons[title].firstMatch }
    @MainActor private func line(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }
    @MainActor private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor private func open(_ app: XCUIApplication) {
        button(app, "打开设置").tap()
        XCTAssertTrue(button(app, "返回").waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        // The account's pages come once the server has answered.
        XCTAssertTrue(section(app, "账号").waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        Thread.sleep(forTimeInterval: 0.8)
    }
    /// A row of the list of pages; its line under the name differs, so it is found by how it starts.
    @MainActor private func section(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }
    /// A tap on a row of that list, once it is clear of the strip above the home indicator.
    @MainActor private func choose(_ app: XCUIApplication, _ title: String) {
        let row = section(app, title), web = app.webViews.firstMatch
        for _ in 0..<4 where row.frame.maxY > web.frame.maxY - 40 { web.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        row.tap()
    }
    /// VoiceOver reads a form's first field with the form's name before its own.
    @MainActor private func secure(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.webViews.secureTextFields.matching(NSPredicate(format: "label == %@ OR label ENDSWITH %@", label, " " + label)).firstMatch
    }
    @MainActor private func swipeBack(_ app: XCUIApplication) {
        let edge = app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 6, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 220, dy: 0)))
        Thread.sleep(forTimeInterval: 0.8)
    }
    @MainActor private func closed(_ app: XCUIApplication, _ why: String) {
        let home = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "页 首页 · 层 1 · 窗口 关")).firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), why + "\n" + app.webViews.firstMatch.debugDescription)
    }

    /// The back swipe is the window's 返回: on a phone from a page to the list it
    /// was chosen from, then out; on an iPad out at once. The page it was opened
    /// over is there again, once.
    @MainActor func testTheBackSwipeLeavesThePageThenTheWindow() {
        let app = launch()
        open(app)
        keep("settings-opened")
        choose(app, "账号")
        XCTAssertTrue(button(app, "保存密码").waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        keep("settings-account")
        swipeBack(app)
        if phone {
            XCTAssertTrue(section(app, "字幕").isHittable, "The first swipe shows the list again")
            XCTAssertFalse(button(app, "保存密码").exists && button(app, "保存密码").isHittable)
            swipeBack(app)
        }
        closed(app, "The swipe closes the window and leaves its route")
        // 返回 does the same, and the window opens again after either.
        open(app)
        button(app, "返回").tap()
        closed(app, "返回 closes the window from where it opened")
    }

    /// 返回, the search field and the rows keep inside the safe area in both
    /// orientations, and nothing is wider than the window.
    @MainActor func testTheWindowKeepsInsideTheSafeArea() throws {
        let app = launch()
        for (name, orientation) in [("portrait", UIDeviceOrientation.portrait), ("landscape", .landscapeLeft)] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
            open(app)
            keep("settings-safe-area-" + name)
            let back = button(app, "返回")
            XCTAssertTrue(back.isHittable, name)
            // The clock and the battery are SpringBoard's: 返回 must stand under them.
            if orientation == .portrait {
                let bar = XCUIApplication(bundleIdentifier: "com.apple.springboard").statusBars.firstMatch
                if bar.exists, bar.frame.height > 0 { XCTAssertGreaterThanOrEqual(back.frame.minY, bar.frame.maxY - 8, "\(back.frame) \(bar.frame)") }
            }
            XCTAssertGreaterThanOrEqual(back.frame.height, 38)
            choose(app, "字幕")
            Thread.sleep(forTimeInterval: 0.5)
            keep("settings-safe-area-page-" + name)
            while button(app, "返回").exists { button(app, "返回").tap(); Thread.sleep(forTimeInterval: 1) }
            closed(app, name)
            let text = line(app, "返回键上").label
            print("Settings geometry \(name): \(text)")
            let numbers = text.components(separatedBy: " · 最宽")[0].matches(of: /-?\d+/).compactMap { Int($0.output) }
            XCTAssertEqual(numbers.count, 9, text)
            let (top, left, right, inset, over) = (numbers[0], numbers[1], numbers[2], Array(numbers[3..<7]), numbers[7])
            XCTAssertGreaterThanOrEqual(top, inset[0] + 8, text)
            XCTAssertGreaterThanOrEqual(right, inset[1], text)
            XCTAssertGreaterThanOrEqual(left, inset[3], text)
            XCTAssertLessThanOrEqual(over, 1, text)
        }
    }

    /// 导入着色器与播放诊断 opens the client's own page over the settings, also while nothing plays.
    @MainActor func testThePlayersPageLeadsToTheQualityPage() {
        let app = launch()
        open(app)
        choose(app, "播放器")
        let link = button(app, "导入着色器与播放诊断")
        XCTAssertTrue(link.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        Thread.sleep(forTimeInterval: 0.8); keep("settings-mpv")
        link.tap()
        XCTAssertTrue(app.navigationBars["画质设置"].waitForExistence(timeout: 5), app.debugDescription)
        let sound = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '声音'")).firstMatch
        for _ in 0..<6 where !(sound.exists && sound.isHittable) { app.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertTrue(sound.exists && sound.label.contains("未播放"), app.debugDescription)
        keep("settings-quality")
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["画质设置"].waitForNonExistence(timeout: 5))
    }
    /// The switch is there, and on from the start (3.5.0).
    @MainActor func testTheSoundPageOffersDolbyAtmos() {
        let app = launch()
        open(app)
        choose(app, "音频")
        let row = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '杜比全景声'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        for _ in 0..<4 where !row.isHittable { app.webViews.firstMatch.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        let toggle = app.webViews.switches.matching(NSPredicate(format: "label CONTAINS '杜比全景声'")).firstMatch
        XCTAssertTrue(toggle.exists, app.webViews.firstMatch.debugDescription)
        XCTAssertEqual(toggle.value as? String, "1")
        keep("settings-sound")
    }

    /// The lowest fields of the account page are written in above the keyboard.
    @MainActor func testThePasswordFieldsStayAboveTheKeyboard() throws {
        let app = launch()
        open(app)
        choose(app, "账号")
        XCTAssertTrue(button(app, "保存密码").waitForExistence(timeout: 10))
        let keyboard = app.keyboards.firstMatch, web = app.webViews.firstMatch
        // With the keyboard up every row can still be scrolled out from behind it.
        func reach(_ node: XCUIElement, _ what: String) {
            func low() -> CGFloat { keyboard.exists && keyboard.frame.minY < web.frame.maxY ? keyboard.frame.minY - 60 : web.frame.maxY - 40 }
            for _ in 0..<6 where node.frame.maxY > low() {
                let from = web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -150)))
                Thread.sleep(forTimeInterval: 0.6)
            }
            XCTAssertLessThanOrEqual(node.frame.maxY, low(), what + " cannot be scrolled out from behind the keyboard")
        }
        for (label, typed) in [("新密码", "abc123"), ("再输一遍新密码", "abc123"), ("PIN", "1234")] {
            let field = secure(app, label)
            XCTAssertTrue(field.waitForExistence(timeout: 5), label + "\n" + app.webViews.firstMatch.debugDescription)
            reach(field, label)
            field.tap()
            guard keyboard.waitForExistence(timeout: 8) else { throw XCTSkip("This simulator shows no software keyboard") }
            Thread.sleep(forTimeInterval: 1.5)
            print("Settings keyboard \(label): field \(field.frame) keyboard \(keyboard.frame)")
            XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY, label + " is under the keyboard")
            XCTAssertGreaterThanOrEqual(field.frame.minY, web.frame.minY, label)
            keep("settings-keyboard-" + label)
            field.typeText(typed)
            Thread.sleep(forTimeInterval: 0.8)
            XCTAssertEqual((field.value as? String)?.count, typed.count, label)
        }
        let save = button(app, "保存 PIN")
        reach(save, "保存 PIN")
        save.tap()
        Thread.sleep(forTimeInterval: 0.8)
        // The keyboard gone, the window is whole again.
        XCTAssertTrue(button(app, "返回").waitForExistence(timeout: 5))
        while button(app, "返回").exists { button(app, "返回").tap(); Thread.sleep(forTimeInterval: 1) }
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "PIN 4 位")).firstMatch.waitForExistence(timeout: 5),
                      app.webViews.firstMatch.debugDescription)
    }
}
