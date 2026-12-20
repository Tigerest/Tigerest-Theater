import XCTest

/// The library search (native/librarySearch.js) in the app's own web view, on
/// the page of Tests/fixtures/search.html: the list of titles is kept by the
/// web view between launches, the client setting switches it, and typing into
/// a search box finds titles the server's own search does not.
final class LibrarySearchTests: XCTestCase {
    @MainActor private var searchURL: String {
        let fixture = ProcessInfo.processInfo.environment["TIGEREST_FIXTURE_URL"] ?? "http://127.0.0.1:18768/sub/"
        return URL(string: fixture)!.deletingLastPathComponent().absoluteString + "search"
    }
    @MainActor private func launch(keepProfile: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"] + (keepProfile ? ["--ui-testing-keep-profile"] : [])
        app.launch()
        return app
    }
    @MainActor private func button(_ app: XCUIApplication, _ title: String) -> XCUIElement { app.webViews.buttons[title] }
    @MainActor private func text(_ app: XCUIApplication, _ label: String) -> XCUIElement { app.webViews.staticTexts[label] }
    @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor private func search(_ app: XCUIApplication, _ term: String, finds result: String, _ message: String) {
        if button(app, "清空搜索").isHittable { button(app, "清空搜索").tap() }
        let box = app.webViews.textFields["搜索片名"]
        XCTAssertTrue(box.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        box.tap()
        // Typed text goes through the keyboard that is up; an earlier run may have left the Pinyin one.
        if app.keyboards.firstMatch.keys["delete"].exists, app.keyboards.firstMatch.keys["delete"].label != "delete" { keyboard(app, reading: "delete") }
        box.typeText(term)
        XCTAssertTrue(text(app, "结果 " + result).waitForExistence(timeout: 10), message + "\n" + app.webViews.firstMatch.debugDescription)
    }

    /// Cycles the software keyboard until its delete key reads `label`: 删除 on the
    /// Simplified Pinyin keyboard, delete on the English one. The simulator keeps
    /// the keyboard last used, for the tests that follow as well.
    @MainActor @discardableResult private func keyboard(_ app: XCUIApplication, reading label: String) -> Bool {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 5) else { return false }
        // The emoji keyboard has no key of that name.
        func reads() -> String { let key = keyboard.keys["delete"]; return key.exists ? key.label : "" }
        seenKeyboards = [reads()]
        for _ in 0..<8 where reads() != label {
            guard app.buttons["Next keyboard"].exists else { break }
            app.buttons["Next keyboard"].tap(); Thread.sleep(forTimeInterval: 1)
            seenKeyboards.append(reads())
        }
        return reads() == label
    }
    private var seenKeyboards: [String] = []

    @MainActor private func connect(_ app: XCUIApplication) {
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText(searchURL)
        app.buttons["连接服务器"].tap()
    }

    /// An input method sends the letters it has not yet turned into characters
    /// with spaces between its syllables (j j d j r). They are searched as
    /// pinyin, as the same letters typed in one piece are. Needs a simulator
    /// with the Simplified Pinyin keyboard.
    @MainActor func testLettersThePinyinKeyboardHasNotYetCommittedAreSearchedAsPinyin() throws {
        let app = launch(); connect(app)
        XCTAssertTrue(text(app, "片名列表 7 部").waitForExistence(timeout: 40), app.webViews.firstMatch.debugDescription)
        let box = app.webViews.textFields["搜索片名"]
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        box.tap()
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 5) else { throw XCTSkip("The simulator shows no software keyboard") }
        let before = keyboard.keys["delete"].label
        guard self.keyboard(app, reading: "删除") else {
            self.keyboard(app, reading: before)
            throw XCTSkip("The simulator has no Simplified Pinyin keyboard; its keyboards' delete keys read \(seenKeyboards)")
        }
        // A keyboard brought up for the first time after a boot can miss its first taps.
        for _ in 0..<2 where (box.value as? String ?? "") == (box.placeholderValue ?? "") {
            for letter in "jjdjr" { keyboard.keys[String(letter)].tap() }
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertTrue(text(app, "结果 进击的巨人、进击的巨人 剧场版 前篇").waitForExistence(timeout: 10),
                      "Initials still being composed find the titles; the box holds \(String(describing: box.value))\n" + app.webViews.firstMatch.debugDescription)
        XCTAssertNotEqual(box.value as? String, "jjdjr", "The input method has put its spaces between the letters")
        keep(app, "library-search-pinyin")
        // The first candidate, committed, is a search like any other.
        keyboard.keys["space"].tap()
        Thread.sleep(forTimeInterval: 3)
        let result = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "结果 ")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertFalse(result.label.hasPrefix("结果 出错"), result.label)
        box.tap(); self.keyboard(app, reading: before)
    }

    /// The switch itself: VoiceOver's frame for it runs from the top of the row's title to the
    /// switch's lower right corner, and the middle of that frame is the row's explanation.
    @MainActor private func turn(_ setting: XCUIElement) {
        setting.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -22, dy: -14)).tap()
    }

    @MainActor func testTheTitleListIsKeptBetweenLaunchesAndTheClientSettingSwitchesTheSearch() {
        let app = launch(); connect(app)

        // A first sign-in reads the whole list and stores it.
        XCTAssertTrue(text(app, "片名列表 7 部").waitForExistence(timeout: 40), app.webViews.firstMatch.debugDescription)
        XCTAssertTrue(text(app, "首次请求前 未读取").exists, "Nothing was stored before the first sign-in")
        XCTAssertTrue(text(app, "列表请求 2 次，整份 1 次").waitForExistence(timeout: 10), "The whole list once, then whether the server tells changes apart")
        XCTAssertTrue(text(app, "本机记录 1 条").waitForExistence(timeout: 10), "The web view stores the list")
        // The server finds a title from its start only; the list adds the rest.
        search(app, "jjdjr", finds: "进击的巨人、进击的巨人 剧场版 前篇", "Initials")
        search(app, "巨人", finds: "巨人、进击的巨人、进击的巨人 剧场版 前篇", "The middle of a title")
        search(app, "changan", finds: "长安三万里、長安十二時辰", "Pinyin, either script")
        search(app, "鲁鲁修", finds: "反叛的鲁路修", "A like sound")
        keep(app, "library-search-found")

        // After the app was closed, the list is there before anything is asked,
        // and the first requests are for changes, not for the whole list.
        app.terminate()
        let again = launch(keepProfile: true)
        XCTAssertTrue(text(again, "片名列表 7 部").waitForExistence(timeout: 40), again.webViews.firstMatch.debugDescription)
        XCTAssertTrue(text(again, "列表请求 0 次，整份 0 次").exists, "Read from the web view's storage, with no request")
        search(again, "jjdjr", finds: "进击的巨人、进击的巨人 剧场版 前篇", "Usable at once")
        XCTAssertTrue(text(again, "列表请求 2 次，整份 0 次").waitForExistence(timeout: 15), "A stored list is only checked for changes")
        XCTAssertTrue(text(again, "首次请求前 7 部").exists)

        // 增强媒体库搜索 in the client settings: off, the server alone answers and the list is gone from the device.
        button(again, "打开客户端设置").tap()
        let setting = again.webViews.switches["增强媒体库搜索"]
        XCTAssertTrue(setting.waitForExistence(timeout: 10), "The client settings show 增强媒体库搜索\n" + again.webViews.firstMatch.debugDescription)
        keep(again, "library-search-setting")
        Thread.sleep(forTimeInterval: 0.8)
        turn(setting)
        button(again, "返回").tap()
        XCTAssertTrue(text(again, "片名列表 已关闭").waitForExistence(timeout: 10))
        XCTAssertTrue(text(again, "本机记录 0 条").waitForExistence(timeout: 10), "Switched off, the list is not kept either")
        search(again, "jjdjr", finds: "无", "Off: the server's own search")
        search(again, "进击", finds: "进击的巨人、进击的巨人 剧场版 前篇", "Off: a title from its start, as the server finds it")
        // On again, it is read again.
        button(again, "打开客户端设置").tap()
        XCTAssertTrue(setting.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.8)
        turn(setting)
        button(again, "返回").tap()
        XCTAssertTrue(text(again, "片名列表 7 部").waitForExistence(timeout: 15))
        XCTAssertTrue(text(again, "本机记录 1 条").waitForExistence(timeout: 10))
        search(again, "jjdjr", finds: "进击的巨人、进击的巨人 剧场版 前篇", "On again")

        // Signing out removes the list from the device.
        button(again, "退出登录").tap()
        XCTAssertTrue(text(again, "本机记录 0 条").waitForExistence(timeout: 10), "Signed out, the list is removed")
        XCTAssertTrue(text(again, "片名列表 未读取").waitForExistence(timeout: 10))
    }
}
