import XCTest
import UIKit
final class WebHostTests: XCTestCase {
    @MainActor private func makeApplication(webRenderer: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if webRenderer { app.launchEnvironment["TIGEREST_WEB_FIXTURE"] = "1" }
        // Opt-in workaround for device XCTest sessions that never receive the
        // animation-idle notification. This changes the runner's wait only;
        // app animations and all explicit UI/playback assertions remain active.
        if ProcessInfo.processInfo.environment["TIGEREST_UI_SKIP_ANIMATION_IDLE_WAIT"] == "1" {
            let setter = NSSelectorFromString("setIdleAnimationWaitEnabled:")
            precondition(app.responds(to: setter), "This XCTest runtime cannot configure animation-idle waiting")
            app.setValue(false, forKey: "idleAnimationWaitEnabled")
        }
        return app
    }
    @MainActor private var fixtureURL: String {
        ProcessInfo.processInfo.environment["TIGEREST_FIXTURE_URL"] ?? "http://127.0.0.1:18768/sub/"
    }
    /// 3.3.6: native/serverSkinFilter.js in WKWebView. A skin on an Emby server
    /// of 4.8 to 4.10 adds a script and a stylesheet to the page
    /// (Tests/fixtures/skin.html); once the version is known the filter removes
    /// them as the page is parsed, before the script runs. On a first visit
    /// with no server in the web view's storage embycompat.js asks the server
    /// before the page is parsed, so that visit is filtered too; a first visit
    /// after another server's knows no version and is left alone, the next is
    /// filtered. A stock page keeps its import map and apploader.js; Emby 4.11
    /// and Jellyfin keep their skins. The web client's own stylesheet, scripts
    /// and module, which apploader.js adds after parsing (and a page's script
    /// later), stay and run on every page, Emby 4.10's too (Codex, stage 5).
    @MainActor func testSkinTagsAreLeftOutOfTheEmbyPagesTheFilterKnows() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        let own = ["应用脚本 运行 ", "应用模块 运行 ", "详情脚本 运行 ", "应用样式 生效"]
        let ran = ["皮肤脚本 运行1次", "样式表 在", "样式 生效", "载入器 运行"] + own
        let filtered = ["皮肤脚本 未运行", "样式表 已删", "样式 未生效", "导入表 在", "载入器 运行"] + own
        let stock = ["皮肤脚本 未运行", "导入表 在", "载入器 运行"] + own
        // Each launch starts with empty storage: the servers visited in turn, and what
        // the page says on a visit and after a reload.
        let launches: [[(String, String, [String], [String])]] = [
            [("skin49", "emby 4.9.1.80", filtered, filtered)],
            [("skinstock", "emby 4.9.1.80", stock, stock), ("skin49", "emby 4.9.1.80", ran, filtered)],
            [("skin411", "emby 4.11.0.0", ran, ran)],
            [("skinjf", "jellyfin 10.11.11", ran, ran)],
            [("skin410", "emby 4.10.2.0", filtered, filtered)],
            [("stock410", "emby 4.10.2.0", stock, stock)],
        ]
        for visits in launches {
            let app = makeApplication()
            app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
            app.launch()
            for (number, (server, version, first, next)) in visits.enumerated() {
                if number > 0 {
                    app.webViews.buttons["切换服务器"].tap()
                    XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5))
                    Thread.sleep(forTimeInterval: 0.8)
                }
                app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
                let field = app.textFields["服务器地址"]
                XCTAssertTrue(field.waitForExistence(timeout: 10))
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
                let current = field.value as? String ?? ""
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current == "服务器地址" ? 0 : current.count) + base + server)
                tapOnceStill(app.buttons["连接服务器"])
                let line = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "皮肤夹具 " + server + " ")).firstMatch
                func reads(_ visit: Int, _ parts: [String]) -> String {
                    let end = Date().addingTimeInterval(30)
                    var text = ""
                    repeat {
                        text = line.exists ? line.label : ""
                        if text.contains("第\(visit)次"), text.contains("服务器 " + version), parts.allSatisfy(text.contains) { break }
                        Thread.sleep(forTimeInterval: 0.3)
                    } while Date() < end
                    return text
                }
                let label = number == 0 ? server : "after-" + server
                let one = reads(1, first)
                XCTAssertTrue(one.contains("服务器 " + version) && first.allSatisfy(one.contains), label + " first visit: " + one)
                keep(app, "skin-\(label)-first")
                app.webViews.buttons["重新载入"].tap()
                let two = reads(2, next)
                XCTAssertTrue(two.contains("服务器 " + version) && next.allSatisfy(two.contains), label + " visit after a reload: " + two)
                print("Skin fixture \(label): first «\(one)» next «\(two)»")
                keep(app, "skin-\(label)-next")
            }
            app.terminate()
        }
    }
    /// iPad: the keyboard comes up only after the text is typed and pushes the sheet up by a
    /// quarter of the screen. A tap aimed before that lands beside the button.
    @MainActor private func tapOnceStill(_ button: XCUIElement) {
        var frame = button.frame, since = Date()
        let end = Date().addingTimeInterval(8)
        while Date() < end, Date().timeIntervalSince(since) < 1 {
            Thread.sleep(forTimeInterval: 0.2)
            if button.frame != frame { frame = button.frame; since = Date() }
        }
        button.tap()
    }
    @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    private let noPage = "这台服务器没有开放网页端，暂时打不开。大河影院正在更新这一块，日后会支持。"
    @MainActor func testServerSelectionPreservesOldPageUntilHTMLLoadsAndClearsHistoryOnSuccess() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        let original = base + "selection-old"
        let app = makeApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launch()
        func enter(_ url: String) {
            let field = app.textFields["服务器地址"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let current = field.value as? String ?? ""
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current == "服务器地址" ? 0 : current.count) + url)
        }
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap(); enter(original)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-old 就绪"].waitForExistence(timeout: 15))
        let identity = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '页面身份 '")).firstMatch.label
        for failedServer in ["selection-denied", "selection-disconnected", "selection-empty", "selection-locked", "selection-delayed"] {
            app.webViews.buttons["切换服务器"].tap()
            XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.8) // Wait for the sheet to settle before tapping.
            app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
            XCTAssertTrue(app.textFields["服务器地址"].waitForExistence(timeout: 5))
            XCTAssertTrue((app.textFields["服务器地址"].value as? String)?.contains("selection-old") == true)
            enter(base + failedServer); tapOnceStill(app.buttons["连接服务器"])
            if failedServer == "selection-delayed" {
                Thread.sleep(forTimeInterval: 1)
            } else {
                let wrong = app.staticTexts["连接错误"]
                XCTAssertTrue(wrong.waitForExistence(timeout: 15), "HTML failure must return to the chooser")
                // A server that wants a sign-in for its page is in trouble, and not one without a page.
                if failedServer == "selection-locked" { XCTAssertTrue(wrong.label.hasPrefix("无法连接服务器"), wrong.label) }
                else { XCTAssertEqual(wrong.label, noPage, failedServer) }
                if failedServer == "selection-empty" { keep(app, "chosen-without-page") }
            }
            app.buttons["取消"].tap()
            XCTAssertTrue(app.webViews.staticTexts[identity].waitForExistence(timeout: 5), "Cancel/failure must preserve the original document")
            XCTAssertEqual(app.webViews.textFields["原页未保存文本"].value as? String, "保留原页状态")
            app.webViews.buttons["检查保存地址和会话"].tap()
            let saved = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '保存地址 '")).firstMatch
            XCTAssertTrue(saved.waitForExistence(timeout: 5))
            XCTAssertTrue(saved.label.contains(original) && saved.label.contains("模式 custom") && saved.label.contains("会话 original-session") && saved.label.contains("缓存 150") && saved.label.contains("历史 selection-old"))
        }
        app.webViews.buttons["检查没有网页的服务器"].tap()
        let heard = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '没有网页的服务器 '")).firstMatch
        XCTAssertTrue(heard.waitForExistence(timeout: 30))
        XCTAssertEqual(heard.label, "没有网页的服务器 empty false no-page false；denied false no-page false；gone false no-page false；disconnected false no-page false；locked false true false；broken false true false；old false no-page-here false")
        XCTAssertTrue(app.webViews.staticTexts[identity].exists)
        app.webViews.buttons["检查非法切服目标"].tap()
        XCTAssertTrue(app.staticTexts["非法目标和模式已拒绝"].waitForExistence(timeout: 5))
        app.webViews.buttons["切换服务器"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap(); enter(base + "selection-denied")
        tapOnceStill(app.buttons["连接服务器"])
        XCTAssertTrue(app.staticTexts["连接错误"].waitForExistence(timeout: 15))
        enter(base + "selection-new"); tapOnceStill(app.buttons["连接服务器"])
        XCTAssertTrue(app.staticTexts["事务页面 selection-new 就绪"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.webViews.staticTexts[identity].exists)
        app.webViews.buttons["检查新页历史"].tap()
        XCTAssertTrue(app.staticTexts["新页历史与保存地址通过"].waitForExistence(timeout: 5))
    }
    /// Issue #42: a saved server that does not answer shows the connecting card
    /// with a way out at once; stopping leaves the retry page, an address that
    /// never answers ends within seconds, and one tap switches to the other
    /// remembered server.
    @MainActor func testConnectingCardSwitchesServerAndEndsUnansweredAttempt() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        func fixture(_ path: String) {
            let done = expectation(description: path)
            URLSession.shared.dataTask(with: URL(string: base + path)!) { _, _, _ in done.fulfill() }.resume()
            wait(for: [done], timeout: 5)
        }
        fixture("unsilence/selection-home"); fixture("unsilence/selection-away") // a run that failed may have left them silent
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        func enter(_ url: String) {
            let field = app.textFields["服务器地址"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let current = field.value as? String ?? ""
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current == "服务器地址" ? 0 : current.count) + url)
        }
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap(); enter(base + "selection-home"); tapOnceStill(app.buttons["连接服务器"])
        XCTAssertTrue(app.staticTexts["事务页面 selection-home 就绪"].waitForExistence(timeout: 15))
        app.webViews.buttons["切换服务器"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap(); enter(base + "selection-away"); tapOnceStill(app.buttons["连接服务器"])
        XCTAssertTrue(app.staticTexts["事务页面 selection-away 就绪"].waitForExistence(timeout: 15))

        fixture("silence/selection-away")
        app.terminate(); app.launchArguments.append("--ui-testing-keep-profile"); app.launch()
        let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '改用 '")).firstMatch
        let switchServer = app.buttons["connecting-switch-server"]
        XCTAssertTrue(switchServer.waitForExistence(timeout: 5), "The connecting card must offer 切换服务器")
        XCTAssertTrue(other.exists, "The other remembered server must be one tap away")
        switchServer.tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '已停止连接'")).firstMatch.waitForExistence(timeout: 5))

        let started = Date()
        app.buttons["重试"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '连不上服务器。'")).firstMatch.waitForExistence(timeout: 20))
        XCTAssertLessThan(Date().timeIntervalSince(started), 20, "An address that never answers must end well before the page's own minute")

        other.tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-home 就绪"].waitForExistence(timeout: 15))
        // From the connecting card to a server that is slow as well: the card stays until that one answers.
        fixture("silence/selection-home")
        app.terminate(); app.launch()
        XCTAssertTrue(switchServer.waitForExistence(timeout: 5)); XCTAssertTrue(other.exists)
        other.tap()
        for _ in 0..<6 {
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertTrue(switchServer.exists, "nothing says that the app is connecting: " + app.debugDescription)
        }
        fixture("unsilence/selection-home"); fixture("unsilence/selection-away")
    }
    /// The server was only away: it is asked again by itself, and its page opens without a tap.
    @MainActor func testAServerThatComesBackIsOpenedByItself() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        func fixture(_ path: String) { let done = expectation(description: path); URLSession.shared.dataTask(with: URL(string: base + path)!) { _, _, _ in done.fulfill() }.resume(); wait(for: [done], timeout: 5) }
        func says(_ beginning: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch }
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(base + "selection-back")
        tapOnceStill(app.buttons["连接服务器"])
        XCTAssertTrue(app.staticTexts["事务页面 selection-back 就绪"].waitForExistence(timeout: 15))
        fixture("silence/selection-back"); defer { fixture("unsilence/selection-back") }
        app.terminate(); app.launchArguments.append("--ui-testing-keep-profile"); app.launch()
        XCTAssertTrue(says("连不上服务器。").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.buttons["重试"].exists)
        keep(app, "connection-waiting")
        XCTAssertTrue(says("服务器没有回应，正在再试").waitForExistence(timeout: 20), app.debugDescription)
        keep(app, "connection-asking")
        XCTAssertTrue(says("连不上服务器。").waitForExistence(timeout: 15), app.debugDescription)
        fixture("unsilence/selection-back")
        XCTAssertTrue(app.staticTexts["事务页面 selection-back 就绪"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertFalse(app.staticTexts["暂时无法打开媒体库"].exists)
    }
    /// The server in use sends an empty page at the start: it says so instead of showing it, asks no more by
    /// itself, and says the same in the server list and for another remembered server without a page.
    @MainActor func testAServerWhosePageIsEmptySaysSoAndIsNotAskedAgain() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        @discardableResult func fixture(_ path: String) -> String {
            let done = expectation(description: path); nonisolated(unsafe) var said = ""
            URLSession.shared.dataTask(with: URL(string: base + path)!) { data, _, _ in said = String(decoding: data ?? Data(), as: UTF8.self); done.fulfill() }.resume()
            wait(for: [done], timeout: 5); return said
        }
        let both = ["selection-bare", "selection-other"]
        both.forEach { fixture("page/\($0)/0") }; defer { both.forEach { fixture("page/\($0)/0") } }
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        func ready(_ server: String) { XCTAssertTrue(app.staticTexts["事务页面 \(server) 就绪"].waitForExistence(timeout: 15), app.debugDescription) }
        for server in both.reversed() {
            if server == "selection-bare" { app.webViews.buttons["切换服务器"].tap(); XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8) }
            app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
            let field = app.textFields["服务器地址"]; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let old = field.value as? String ?? ""
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old == "服务器地址" ? 0 : old.count) + base + server)
            tapOnceStill(app.buttons["连接服务器"]); ready(server)
        }
        let failure = app.staticTexts["connection.failure"]
        both.forEach { fixture("page/\($0)/200") }
        app.terminate(); app.launchArguments.append("--ui-testing-keep-profile"); app.launch()
        XCTAssertTrue(failure.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(failure.label, noPage)
        keep(app, "in-use-without-page")
        let asked = fixture("asked/selection-bare")
        XCTAssertNotEqual(asked, "0")
        // A server that was only away would have been asked again twice by now.
        for _ in 0..<20 { Thread.sleep(forTimeInterval: 1); XCTAssertEqual(failure.label, noPage) }
        XCTAssertEqual(fixture("asked/selection-bare"), asked, "Nobody asks again for a page that is not there")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '改用 '")).firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(failure.waitForExistence(timeout: 15)); XCTAssertEqual(failure.label, noPage)
        app.buttons["选择服务器"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["server.connect.custom:" + base + "selection-other/"].tap()
        XCTAssertTrue(app.staticTexts["连接错误"].waitForExistence(timeout: 15)); XCTAssertEqual(app.staticTexts["连接错误"].label, noPage)
        keep(app, "list-without-page")
        app.buttons["取消"].tap()
        // Refused at the start, the page of the server in use is told of as before: it may be there again.
        fixture("page/selection-bare/403"); app.buttons["重试"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '服务器页面加载失败'")).firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        fixture("page/selection-bare/0"); app.buttons["重试"].tap()
        ready("selection-bare")
        XCTAssertFalse(failure.exists)
    }
    /// The web pages of real servers must not be taken for empty ones. TIGEREST_TEST_SERVERS names stock servers on
    /// the loopback, set up with nothing but what they come with, with commas between them.
    @MainActor func testTheStockPagesOfRealServersOpen() throws {
        guard let servers = ProcessInfo.processInfo.environment["TIGEREST_TEST_SERVERS"]?.split(separator: ",").map(String.init), !servers.isEmpty else { throw XCTSkip("Stock servers required") }
        continueAfterFailure = false
        for (number, server) in servers.enumerated() {
            let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
            app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
            let field = app.textFields["服务器地址"]; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(server)
            tapOnceStill(app.buttons["连接服务器"])
            for visit in ["chosen", "started"] {
                XCTAssertTrue(app.webViews.staticTexts.firstMatch.waitForExistence(timeout: 40), server + " " + visit + ": " + app.debugDescription)
                XCTAssertTrue(field.waitForNonExistence(timeout: 5)); XCTAssertFalse(app.staticTexts["连接错误"].exists)
                Thread.sleep(forTimeInterval: 5)
                XCTAssertFalse(app.staticTexts["connection.failure"].exists, server + " " + visit)
                keep(app, "stock-\(number)-" + visit)
                if visit == "chosen" { app.terminate(); app.launchArguments.append("--ui-testing-keep-profile"); app.launch() }
            }
            app.terminate()
        }
    }
    @MainActor func testRememberedServersConnectEditRemoveAndReturn() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        func enter(_ suffix: String) {
            let field = app.textFields["服务器地址"]
            XCTAssertTrue(field.waitForExistence(timeout: 5)); field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            let old = field.value as? String ?? ""
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old == "服务器地址" ? 0 : old.count) + base + suffix)
            XCTAssertEqual(field.value as? String, base + suffix)
            tapOnceStill(app.buttons["连接服务器"])
        }
        func chooser() {
            Thread.sleep(forTimeInterval: 0.8) // Let the previous sheet finish dismissing.
            app.webViews.buttons["切换服务器"].tap()
            XCTAssertTrue(app.staticTexts["已连接的服务器"].waitForExistence(timeout: 5))
        }
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap(); enter("selection-old")
        XCTAssertTrue(app.staticTexts["事务页面 selection-old 就绪"].waitForExistence(timeout: 15))
        chooser()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap(); enter("selection-new")
        XCTAssertTrue(app.staticTexts["事务页面 selection-new 就绪"].waitForExistence(timeout: 15))
        chooser()
        let oldKey = "custom:" + base + "selection-old/"
        let newKey = "custom:" + base + "selection-new/"
        XCTAssertTrue(app.buttons["server.connect." + oldKey].exists)
        XCTAssertFalse(app.buttons["server.remove." + newKey].exists)
        app.buttons["server.connect." + oldKey].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-old 就绪"].waitForExistence(timeout: 15))
        chooser()
        app.buttons["server.edit." + newKey].tap(); enter("selection-edited")
        XCTAssertTrue(app.staticTexts["事务页面 selection-edited 就绪"].waitForExistence(timeout: 15))
        chooser()
        XCTAssertFalse(app.buttons["server.connect." + newKey].exists)
        app.buttons["server.remove." + oldKey].tap()
        XCTAssertTrue(app.buttons["确认移除"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8) // External audit disables idle waits; let the popover reach its final position.
        app.buttons["确认移除"].tap()
        XCTAssertTrue(app.buttons["server.connect." + oldKey].waitForNonExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-edited 就绪"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments.append("--ui-testing-keep-profile"); app.launch()
        XCTAssertTrue(app.staticTexts["事务页面 selection-edited 就绪"].waitForExistence(timeout: 15))
        chooser()
        XCTAssertTrue(app.buttons["server.connect.custom:" + base + "selection-edited/"].exists)
        XCTAssertFalse(app.buttons["server.connect." + oldKey].exists)
        app.buttons["管理配置档"].tap()
        let name = app.textFields["名称"]; XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap(); name.typeText("History isolation")
        tapOnceStill(app.buttons["创建"])
        XCTAssertTrue(app.buttons["连接自建 Emby / Jellyfin 服务器"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["已连接的服务器"].exists)
        app.buttons["管理配置档"].tap()
        XCTAssertTrue(app.buttons["默认配置"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        app.buttons["默认配置"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-edited 就绪"].waitForExistence(timeout: 15))
        chooser()
        XCTAssertTrue(app.buttons["server.connect.custom:" + base + "selection-edited/"].exists)
        app.buttons["取消"].tap()
    }

    @MainActor func testProfileStartupSurvivesOldChooserDismissal() throws {
        guard ProcessInfo.processInfo.environment["TIGEREST_TEST_PRESET_URL"] != nil else {
            throw XCTSkip("Build the isolated validation app with a fixture-only server_defaults.json")
        }
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        let app = makeApplication(); app.launchArguments = ["--ui-testing"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let address = app.textFields["服务器地址"]; address.tap(); address.typeText(base + "selection-old")
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-old 就绪"].waitForExistence(timeout: 15))
        app.webViews.buttons["切换服务器"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["连接大河李斯特专属 EMBY 服务器"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-delayed 就绪"].waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 0.8) // The sheet is on its way out.
        app.webViews.buttons["切换服务器"].tap()
        XCTAssertTrue(app.buttons["管理配置档"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["管理配置档"].tap()
        let name = app.textFields["名称"]; XCTAssertTrue(name.waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        name.tap(); name.typeText("Startup isolation"); app.buttons["创建"].tap()
        XCTAssertTrue(app.buttons["连接自建 Emby / Jellyfin 服务器"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["管理配置档"].tap()
        XCTAssertTrue(app.buttons["默认配置"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["默认配置"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-delayed 就绪"].waitForExistence(timeout: 25), "Dismissing the old profile chooser must not cancel the selected profile's dedicated startup")
    }

    /// The dedicated server is opened anew at every start. An empty page is told of as with any other server; one
    /// refused at the start may be there again, and chosen in the list it is a server without a page.
    @MainActor func testTheDedicatedServerWithoutAPageSaysSo() throws {
        guard ProcessInfo.processInfo.environment["TIGEREST_TEST_PRESET_URL"] != nil else {
            throw XCTSkip("Build the isolated validation app with a fixture-only server_defaults.json")
        }
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        func page(_ status: Int) { let done = expectation(description: "page"); URLSession.shared.dataTask(with: URL(string: base + "page/selection-delayed/\(status)")!) { _, _, _ in done.fulfill() }.resume(); wait(for: [done], timeout: 5) }
        page(0); defer { page(0) }
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let address = app.textFields["服务器地址"]; XCTAssertTrue(address.waitForExistence(timeout: 5)); address.tap(); address.typeText(base + "selection-old")
        tapOnceStill(app.buttons["连接服务器"])
        XCTAssertTrue(app.staticTexts["事务页面 selection-old 就绪"].waitForExistence(timeout: 15))
        app.webViews.buttons["切换服务器"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["连接大河李斯特专属 EMBY 服务器"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-delayed 就绪"].waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 0.8) // The sheet is on its way out.
        page(200)
        app.terminate(); app.launchArguments.append("--ui-testing-keep-profile"); app.launch()
        let failure = app.staticTexts["connection.failure"]
        XCTAssertTrue(failure.waitForExistence(timeout: 20), app.debugDescription); XCTAssertEqual(failure.label, noPage)
        page(403); app.buttons["重试"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '专属服务器暂时无法连接'")).firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["选择服务器"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.8)
        app.buttons["连接大河李斯特专属 EMBY 服务器"].tap()
        XCTAssertTrue(app.staticTexts["连接错误"].waitForExistence(timeout: 15)); XCTAssertEqual(app.staticTexts["连接错误"].label, noPage)
        app.buttons["取消"].tap()
        page(0); app.buttons["重试"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-delayed 就绪"].waitForExistence(timeout: 25))
    }

    @MainActor func testSPAPageHideAndRealDocumentReplacementKeepBridgeLifecycleCorrect() {
        let app = makeApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["验证文档生命周期"].tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "文档关闭清理及新页桥接通过", "生命周期失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(result.label, "文档关闭清理及新页桥接通过")
    }

    @MainActor func testOnboardingAndOfflineEntryAreAvailableWithoutNetwork() {
        let app = makeApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["连接大河李斯特专属 EMBY 服务器"].waitForExistence(timeout:10))
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        XCTAssertTrue(app.textFields["服务器地址"].waitForExistence(timeout: 10))
        app.buttons["离线媒体"].tap()
        XCTAssertTrue(app.staticTexts["尚无离线媒体"].waitForExistence(timeout: 5))
    }
}
extension WebHostTests {
    @MainActor func testVolumeAndMuteSurvivePlayerReplacement() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["验证音量保留"].tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "音量保留校验通过", "音量保留失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        XCTAssertEqual(result.label, "音量保留校验通过")
    }

    @MainActor func testBootstrapNamesTheBuildAndTheDevice() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["验证构建号"].tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "构建号校验通过", "构建号失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        let device = UIDevice.current.userInterfaceIdiom == .phone ? "iOS" : "iPadOS"
        XCTAssertTrue(result.label.hasPrefix("构建号校验通过 ") && result.label.hasSuffix(" " + device), result.label)
    }

    @MainActor func testControlledBridgePlaybackAndDownload() {
        let app=makeApplication();app.launchArguments=["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"];app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field=app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout:20),app.debugDescription)
        XCTAssertFalse(app.buttons["服务器"].exists)
        XCTAssertFalse(app.buttons["配置"].exists)
        XCTAssertFalse(app.buttons["重新载入"].exists)
        app.buttons["验证播放循环"].tap()
        let playbackResult = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "20 次播放和定位通过", "播放失败")).firstMatch
        XCTAssertTrue(playbackResult.waitForExistence(timeout:150))
        XCTAssertEqual(playbackResult.label, "20 次播放和定位通过")
        app.buttons["验证离线下载"].tap()
        XCTAssertTrue(app.staticTexts["下载完成并校验通过"].waitForExistence(timeout:40),app.debugDescription)
        app.buttons["打开离线媒体"].tap()
        XCTAssertTrue(app.staticTexts["离线夹具"].waitForExistence(timeout:5))
    }
}

extension WebHostTests {
    /// An offline copy watched to the end, or closed in its last half second, starts from the
    /// beginning next time (3.3.4): it used to open at its end and close at once.
    @MainActor func testOfflineCopyWatchedToTheEndStartsFromTheBeginning() {
        continueAfterFailure = false
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["验证离线下载"].tap()
        XCTAssertTrue(app.staticTexts["下载完成并校验通过"].waitForExistence(timeout: 40), app.debugDescription)
        let video = app.descendants(matching: .any)["playerVideo"]
        func play() {
            app.buttons["打开离线媒体"].tap()
            XCTAssertTrue(app.staticTexts["离线夹具"].waitForExistence(timeout: 5))
            app.buttons["播放"].firstMatch.tap()
            XCTAssertTrue(video.waitForExistence(timeout: 10))
        }
        func seconds() -> Int {
            let time = app.staticTexts["playbackTime"]
            if !time.exists { video.tap() }
            XCTAssertTrue(time.waitForExistence(timeout: 3))
            let shown = time.label.components(separatedBy: " / ").first ?? ""
            let parts = shown.split(separator: ":").compactMap { Int($0) }
            return parts.reduce(0) { $0 * 60 + $1 }
        }
        func startsFromTheBeginning(_ note: String) {
            play()
            Thread.sleep(forTimeInterval: 3)
            XCTAssertTrue(video.exists, "再播不能一闪就关：" + note)
            let at = seconds()
            XCTAssertTrue(at <= 6, "再播从头开始：" + note + "，现在在 \(at) 秒")
        }
        // Watched to the end: the player closes by itself.
        play()
        XCTAssertTrue(video.waitForNonExistence(timeout: 40), "播完后播放器自行关闭")
        startsFromTheBeginning("播到结尾之后")
        // Closed in the last half second.
        if !app.buttons["暂停"].exists { video.tap() }
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 3)); app.buttons["暂停"].tap()
        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        // Not too near the end: from there the paused player reaches the end by itself.
        slider.adjust(toNormalizedSliderPosition: 0.97)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(video.exists, "停在结尾前，还没播完")
        XCTAssertTrue(seconds() >= 11, "已拖到结尾前")
        app.buttons["退出播放"].tap()
        XCTAssertTrue(video.waitForNonExistence(timeout: 10))
        startsFromTheBeginning("离结尾不到 0.5 秒时关掉之后")
        app.buttons["退出播放"].firstMatch.tap()
    }

    /// A server's page names the remembered server it is (3.3.4 lets a page change only that).
    @MainActor func testAServersPageNamesItsRememberedServer() {
        continueAfterFailure = false
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText(base + "selection-named")
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["事务页面 selection-named 就绪"].waitForExistence(timeout: 15))
        // The page waits for its load and another 1.5 s before it names the server.
        Thread.sleep(forTimeInterval: 4)
        app.webViews.buttons["切换服务器"].tap()
        XCTAssertTrue(app.staticTexts["已连接的服务器"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["命名夹具"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["取消"].tap()
    }
}

extension WebHostTests {
    @MainActor func testQueueSelectionUsesWebPlaylistId() {
        let app = openQueueFixture()
        XCTAssertTrue(titled(app, "第一项").waitForExistence(timeout: 10))
        app.buttons["下一集"].tap()
        XCTAssertTrue(titled(app, "重复媒体第二项").waitForExistence(timeout: 10), "换集须通过共享 inputPlugin 真正加载另一播放列表项")
        app.buttons["上一集"].tap()
        XCTAssertTrue(titled(app, "第一项").waitForExistence(timeout: 10))
        app.buttons["选集"].tap()
        XCTAssertTrue(app.buttons["S01E01 · 第一项"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["S01E02 · 重复媒体第二项"].exists)
        app.buttons["S02E03 · 跨季第三项"].tap()
        XCTAssertTrue(titled(app, "跨季第三项").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["下一集"].isEnabled, "末项不能继续向后跳转")
        app.buttons["上一集"].tap()
        XCTAssertTrue(titled(app, "重复媒体第二项").waitForExistence(timeout: 10))
        app.buttons["上一集"].tap()
        XCTAssertTrue(titled(app, "第一项").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["上一集"].isEnabled, "首项不能继续向前跳转")
    }

    /// 3.3.7: a show continued from its page lists the whole season. Emby queues the fourth episode
    /// and those after it; the earlier ones can be chosen, and previous / next go through all of
    /// them in the same order. Fixture: verifySeasonQueue.
    @MainActor func testContinuingAShowListsItsWholeSeason() {
        let app = openQueueFixture("验证整季选集")
        XCTAssertTrue(titled(app, "第4集标题").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["上一集"].isEnabled, "前面还有看过的集")
        app.buttons["选集"].tap()
        XCTAssertTrue(app.buttons["S01E01 · 第1集标题"].waitForExistence(timeout: 5), app.debugDescription)
        let listed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "S01E")).allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(listed.map { String($0.prefix(6)) }, (1...6).map { "S01E0\($0)" }, listed.joined(separator: " | "))
        keep(app, "整季选集")
        app.buttons["S01E02 · 第2集标题"].tap()
        XCTAssertTrue(titled(app, "第2集标题").waitForExistence(timeout: 10), "点前面的集要能播")
        app.buttons["上一集"].tap()
        XCTAssertTrue(titled(app, "第1集标题").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["上一集"].isEnabled, "第一集前面没有了")
        for n in 2...6 {
            app.buttons["下一集"].tap()
            XCTAssertTrue(titled(app, "第\(n)集标题").waitForExistence(timeout: 10), "下一集按同一个顺序走到第 \(n) 集")
        }
        XCTAssertFalse(app.buttons["下一集"].isEnabled, "最后一集后面没有了")
    }

    /// 3.3.7: a server that needs a minute and a half for a file's header is waited for (the player
    /// used to stop after 30 seconds), and one that sends nothing still ends. Real player plugin,
    /// Tests/fixtures/slow.html at /slowstart/.
    @MainActor func testASlowServerIsWaitedForUntilItsFileOpens() {
        let (app, status) = openSlowServer("很慢的服务器")
        let picture = app.descendants(matching: .any)["playerVideo"], sign = app.descendants(matching: .any)["player.waiting"]
        Thread.sleep(forTimeInterval: 45)
        XCTAssertTrue(sign.exists, "45 秒时还在等：" + app.debugDescription)
        XCTAssertTrue(sign.label.contains("或者返回后重试"), "要说怎么离开：" + sign.label)
        XCTAssertEqual(app.alerts.count, 0)
        keep(app, "慢服务器-等待中")
        // (The tree lists the picture under the black as well.)
        XCTAssertTrue(sign.waitForNonExistence(timeout: 80), "画面出来，黑场结束：" + app.debugDescription)
        XCTAssertTrue(picture.exists, app.debugDescription)
        // It opens after a minute and a half, plays its 12 seconds and leaves the player.
        XCTAssertTrue(picture.waitForNonExistence(timeout: 110), "打开以后要能播完：" + app.debugDescription)
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        print("Slow server: " + status.label)
        XCTAssertTrue(status.label.contains("原生播放@"), status.label)
        XCTAssertFalse(status.label.contains("出错") || status.label.contains("询问"), status.label)
    }

    /// mpv's own 60 seconds without data end this one.
    @MainActor func testASilentServerEndsTheWait() {
        let label = waitForTheEnd("不回数据的服务器")
        XCTAssertTrue(label.contains("原生出错「无法播放此媒体"), label)
    }

    /// The page's timer ends this one.
    @MainActor func testThePageEndsTheWaitForAServerThatHardlySends() {
        let label = waitForTheEnd("每秒一个字节的服务器")
        XCTAssertTrue(label.contains("播放器启动超时") && label.contains("服务器没有传来视频数据"), label)
        XCTAssertFalse(label.contains("原生出错"), label)
    }

    /// 3.5.0: a film left before its first picture, or asked for in another quality by then, keeps its place;
    /// the first place that is reported is the one it goes on from, or Jellyfin would skip an intro too early.
    @MainActor func testAHalfWatchedFilmKeepsItsPlaceBeforeThePicture() {
        var (app, status) = openSlowServer("看了一半，服务器很慢")
        Thread.sleep(forTimeInterval: 3)
        keep(app, "half-watched-waiting")
        app.buttons["player.start.leave"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["player.waiting"].waitForNonExistence(timeout: 2), app.debugDescription)
        print("Left before the picture: " + status.label)
        XCTAssertTrue(status.label.contains("停在6.0@"), status.label)
        XCTAssertFalse(status.label.contains("首报"), status.label)
        app.terminate()
        (app, status) = openSlowServer("看了一半，换清晰度")
        XCTAssertTrue(app.descendants(matching: .any)["playerVideo"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["playerVideo"].waitForNonExistence(timeout: 40), app.debugDescription)
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        print("Another quality before the picture: " + status.label)
        let first = status.label.firstMatch(of: /首报([\d.]+)@/).flatMap { Double($0.1) }
        XCTAssertTrue((5.5...7.5).contains(first ?? 0), status.label)
    }

    @MainActor private func waitForTheEnd(_ button: String) -> String {
        let (app, status) = openSlowServer(button)
        let sign = app.descendants(matching: .any)["player.waiting"]
        Thread.sleep(forTimeInterval: 40)
        XCTAssertTrue(sign.exists, "40 秒时还在等：" + app.debugDescription)
        XCTAssertTrue(sign.waitForNonExistence(timeout: 90), "不能一直等，黑场也不能留下")
        XCTAssertFalse(app.descendants(matching: .any)["playerVideo"].exists, app.debugDescription)
        keep(app, button + "-结束后")
        if app.alerts.firstMatch.exists { app.alerts.firstMatch.buttons.firstMatch.tap() }
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        print("Server without data: " + status.label)
        XCTAssertTrue(status.label.contains("询问「"), "要告诉用户：" + status.label)
        XCTAssertFalse(status.label.contains("原生播放@"), status.label)
        return status.label
    }

    /// 3.5.1: a film starts in black. The viewer can leave while it is black, also while the page
    /// has not even asked for the file yet, and black never stays: not for a film that the page
    /// gives up, not after the app was behind another.
    @MainActor func testAFilmStartsInBlackAndBlackNeverStays() {
        let (app, status) = openSlowServer("看了一半，服务器很慢")
        let sign = app.descendants(matching: .any)["player.waiting"], leave = app.buttons["player.start.leave"], picture = app.descendants(matching: .any)["playerVideo"]
        func press(_ title: String) { let button = app.buttons[title]; for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }; button.tap() }
        XCTAssertTrue(sign.waitForExistence(timeout: 3), app.debugDescription)
        // (The tree of the tests lists what is hidden as well, the page under a film included.)
        XCTAssertFalse(picture.isHittable || app.buttons["playbackTime"].isHittable || app.sliders.firstMatch.isHittable, "no player on the black: " + app.debugDescription)
        Thread.sleep(forTimeInterval: 5)
        XCTAssertTrue(sign.label.contains("正在加载") && (sign.label.contains("正在哄服务器交出影片") || sign.label.contains("影片来啦")), "after some seconds it says what it waits for: " + sign.label)
        keep(app, "black-start")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.springboard").icons.firstMatch.waitForExistence(timeout: 10))
        app.activate()
        XCTAssertTrue(leave.waitForExistence(timeout: 5), app.debugDescription)
        leave.tap()
        XCTAssertTrue(sign.waitForNonExistence(timeout: 2), app.debugDescription)
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        // The page announces a film and says later that none comes.
        press("说要播，三秒后作罢")
        XCTAssertTrue(sign.waitForExistence(timeout: 2), app.debugDescription)
        XCTAssertTrue(sign.waitForNonExistence(timeout: 6), app.debugDescription)
        // The viewer leaves before the page has the film's address: it is not played after all.
        press("说要播，五秒后才播")
        XCTAssertTrue(leave.waitForExistence(timeout: 2), app.debugDescription); leave.tap()
        XCTAssertTrue(sign.waitForNonExistence(timeout: 2), app.debugDescription)
        Thread.sleep(forTimeInterval: 7)
        XCTAssertFalse(picture.exists || sign.exists, app.debugDescription)
        print("Left before the address: " + status.label)
        XCTAssertTrue(status.label.contains("stopped") && !status.label.contains("原生出错") && !status.label.contains("播放被拒"), status.label)
        // Pressed on a native page and left before the server's page has said a word: what it says later neither
        // brings the black back nor plays the film.
        press("在原生页面点播放，五秒后才播")
        XCTAssertTrue(leave.waitForExistence(timeout: 2), app.debugDescription); leave.tap()
        XCTAssertTrue(sign.waitForNonExistence(timeout: 2), app.debugDescription)
        for _ in 0..<14 { Thread.sleep(forTimeInterval: 0.5); XCTAssertFalse(picture.exists || sign.exists, "it came by itself: " + app.debugDescription) }
        // And the next one plays.
        press("很快的服务器")
        XCTAssertTrue(picture.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(sign.waitForNonExistence(timeout: 2), app.debugDescription)
        keep(app, "out-of-black")
        XCTAssertTrue(picture.waitForNonExistence(timeout: 40), "it ends by itself, and nothing is left")
        XCTAssertFalse(sign.exists, app.debugDescription)
    }

    /// 3.5.1: from one episode to the next the screen is black, also while the page has not asked for the next one yet.
    @MainActor func testTheNextEpisodeComesOutOfBlackAndNotOutOfThePage() {
        let (app, _) = openSlowServer("有下一集，要等三秒")
        let sign = app.descendants(matching: .any)["player.waiting"], next = app.buttons["下一集"], leave = app.buttons["player.start.leave"]
        XCTAssertTrue(sign.waitForNonExistence(timeout: 10), app.debugDescription)
        if !next.isHittable { app.descendants(matching: .any)["playerVideo"].tap() }
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.debugDescription); next.tap()
        XCTAssertTrue(sign.waitForExistence(timeout: 2), "black takes the first one's place: " + app.debugDescription)
        Thread.sleep(forTimeInterval: 1.5)
        // (The tree lists the page under the black as well: what is seen decides.)
        XCTAssertTrue(sign.exists && leave.exists, app.debugDescription)
        XCTAssertLessThan(brightest(app, app.buttons["很慢的服务器"].frame), 0.1, "the page shows between two episodes")
        keep(app, "between-two-episodes")
        XCTAssertTrue(sign.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["playerVideo"].exists, app.debugDescription)
        // The viewer leaves: no black for an episode that was chosen before.
        if !app.buttons["退出播放"].isHittable { app.descendants(matching: .any)["playerVideo"].tap() }
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["playerVideo"].waitForNonExistence(timeout: 3), app.debugDescription)
        XCTAssertFalse(sign.waitForExistence(timeout: 2), app.debugDescription)
    }

    /// 3.5.1: a jump made in a pause says what it waits for, as one while the film runs.
    @MainActor func testAJumpInAPauseSaysThatItIsWaitedFor() {
        let (app, _) = openSlowServer("跳转要等六秒的服务器")
        let sign = app.descendants(matching: .any)["player.loading"], picture = app.descendants(matching: .any)["playerVideo"]
        XCTAssertTrue(app.descendants(matching: .any)["player.waiting"].waitForNonExistence(timeout: 10), app.debugDescription)
        if !app.buttons["暂停"].isHittable { picture.tap() }
        app.buttons["暂停"].tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 3), app.debugDescription)
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertTrue(sign.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(sign.label.contains("正在跳过去"), sign.label)
        keep(app, "jump-in-a-pause")
        XCTAssertTrue(sign.waitForNonExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.buttons["播放"].exists, "it is still paused: " + app.debugDescription)
    }

    /// How bright the brightest point in this part of the screen is, from 0 to 1.
    @MainActor private func brightest(_ app: XCUIApplication, _ frame: CGRect) -> Double {
        guard let image = app.screenshot().image.cgImage, app.frame.width > 0 else { return 1 }
        let scale = CGFloat(image.width) / app.frame.width
        guard let part = image.cropping(to: frame.applying(CGAffineTransform(scaleX: scale, y: scale))) else { return 1 }
        let width = 40, height = 20; var pixels = [UInt8](repeating: 255, count: width * height)
        pixels.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height)) }
        return Double(pixels.max() ?? 255) / 255
    }

    /// 3.5.0: a film refused because of a phone call is asked about once at a time, and may be tried as often as the viewer likes.
    @MainActor func testAFilmRefusedDuringACallCanBeTriedAgain() {
        let (app, status) = openSlowServer("通话中打开，重试两次", calls: "11")
        Thread.sleep(forTimeInterval: 3)
        if !app.buttons["退出播放"].exists { app.descendants(matching: .any)["playerVideo"].tap() }
        app.buttons["退出播放"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        print("Tried again during a call: " + status.label)
        XCTAssertEqual(status.label.components(separatedBy: "原生出错「正在通话，挂断后再播放」").count, 3, status.label)
        XCTAssertEqual(status.label.components(separatedBy: "」重试@").count, 3, status.label)
        XCTAssertEqual(status.label.components(separatedBy: "询问").count, 3, status.label)
        XCTAssertTrue(status.label.contains("原生播放") && !status.label.contains("播放被拒"), status.label)
    }

    @MainActor func testAFilmDeclinedDuringACallIsOver() {
        let (app, status) = openSlowServer("通话中打开，不重试", calls: "1", plays: false)
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        Thread.sleep(forTimeInterval: 5)
        print("Declined during a call: " + status.label)
        XCTAssertEqual(status.label.components(separatedBy: "询问").count, 2, status.label)
        XCTAssertTrue(status.label.contains("stopped"), status.label)
        XCTAssertFalse(status.label.contains("原生播放") || status.label.contains("播放被拒") || status.label.contains("error"), status.label)
        XCTAssertFalse(app.descendants(matching: .any)["playerVideo"].exists, app.debugDescription)
    }

    /// The room asks again for as long as the call lasts: that is said once. A viewer who presses play hears it every time.
    @MainActor func testTheRoomIsToldOfACallOnce() {
        let (app, status) = openSlowServer("通话中，房间在问", calls: "01110")
        let notice = app.staticTexts["正在通话，挂断后再播放"], picture = app.descendants(matching: .any)["playerVideo"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(notice.waitForNonExistence(timeout: 7), app.debugDescription)
        XCTAssertFalse(notice.waitForExistence(timeout: 8), "said again to the room")
        func press(_ title: String) { if !app.buttons[title].exists { picture.tap() }; XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5), app.debugDescription); app.buttons[title].tap() }
        press("播放")
        XCTAssertTrue(notice.waitForExistence(timeout: 3), app.debugDescription)
        press("播放")
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5), app.debugDescription)
        press("退出播放")
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        print("The room during a call: " + status.label)
        XCTAssertEqual(status.label.components(separatedBy: "房间得到false").count, 3, status.label)
    }

    @MainActor private func openSlowServer(_ button: String, calls: String = "", plays: Bool = true) -> (XCUIApplication, XCUIElement) {
        continueAfterFailure = false
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launchEnvironment["TIGEREST_TEST_CALLS"] = calls; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let entry = app.textFields["服务器地址"]; entry.tap(); entry.typeText(base + "slowstart")
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["慢服务器夹具就绪"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons[button].tap()
        if plays { XCTAssertTrue(app.buttons["退出播放"].waitForExistence(timeout: 10), app.debugDescription) }
        return (app, app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "慢服务器记录")).firstMatch)
    }

    @MainActor func testEpisodeMenuWorksDuringPlayback() {
        let app = openQueueFixture()
        XCTAssertTrue(titled(app, "第一项").waitForExistence(timeout: 10))
        app.buttons["播放"].tap()
        app.buttons["选集"].tap()
        let episode = app.buttons["S01E02 · 重复媒体第二项"]
        XCTAssertTrue(episode.waitForExistence(timeout: 2))
        // Deliberately keep choosing beyond the OSD's 3.5-second hide deadline.
        Thread.sleep(forTimeInterval: 4)
        XCTAssertTrue(episode.exists, "选择期间不能被控制栏自动隐藏收掉")
        XCTAssertFalse(statusBarContent.exists, "选集浮层也不能露出系统顶栏")
        episode.tap()
        XCTAssertTrue(titled(app, "重复媒体第二项").waitForExistence(timeout: 10))
    }

    @MainActor func testPlaybackHidesStatusBarUntilExit() {
        let app = openQueueFixture()
        XCTAssertTrue(titled(app, "第一项").waitForExistence(timeout: 10))
        XCTAssertTrue(statusBarContent.waitForNonExistence(timeout: 5), "暂停及 OSD 显示时也应隐藏系统顶栏")
        app.buttons["播放"].tap()
        XCTAssertTrue(statusBarContent.waitForNonExistence(timeout: 5))
        app.buttons["退出播放"].tap()
        XCTAssertTrue(statusBarContent.waitForExistence(timeout: 5), "退出播放器后应恢复系统顶栏")
    }

    /// Emby plays a series page's theme song behind the page (3.2.1): the page
    /// stays in front and takes taps; the next video opens the player as before.
    @MainActor func testThemeSongPlaysBehindThePage() {
        continueAfterFailure = false
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        XCTAssertTrue(statusBarContent.waitForExistence(timeout: 5))
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["播放主题曲"].tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "主题曲播放中", "主题曲失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15), "主题曲播放时网页不能被播放界面盖住")
        XCTAssertFalse(app.buttons["退出播放"].exists, "主题曲不打开播放界面")
        XCTAssertTrue(statusBarContent.exists, "主题曲不隐藏系统顶栏")
        XCTAssertEqual(result.label, "主题曲播放中")
        app.buttons["离开剧集页"].tap()
        XCTAssertTrue(app.staticTexts["主题曲之后的单集"].waitForExistence(timeout: 10), "之后的视频照常打开播放界面")
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.staticTexts["主题曲已停止"].waitForExistence(timeout: 5))
    }

    /// 3.5.0: mpv calls a song over with its last 3.6 seconds still to be heard, and the next one cut them off.
    @MainActor func testASongIsHeardToItsEnd() throws {
        let app = openQueueFixture("听到结尾")
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '听完 ' OR label BEGINSWITH '没有听完'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 70), app.debugDescription)
        let times = result.label.split(separator: " ").dropFirst().compactMap { Double($0) }
        guard times.count == 6 else { return XCTFail(result.label) }
        XCTAssertEqual(times[0], 6, accuracy: 0.8, "a song of 6 seconds")
        XCTAssertEqual(times[1] + times[2], 6, accuracy: 1, "paused near its end, it goes on where it was: " + result.label)
        XCTAssertEqual(times[3], 1, accuracy: 0.6, "moved to its last second in a pause: " + result.label)
        XCTAssertLessThan(times[4], 0.6, "a film pauses at once in its last seconds, too: " + result.label)
        XCTAssertLessThan(times[5], 0.7, "and is over when the rest of it has been shown: " + result.label)
    }

    @MainActor func testASongDisturbedInItsLastSecondsIsHeardToItsEnd() throws {
        let app = openQueueFixture("结尾被打断", environment: ["TIGEREST_TEST_CALL_AT": "4 2"])
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '打断后'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 90), app.debugDescription)
        let times = result.label.split(separator: " ").dropFirst().compactMap { Double($0) }
        guard times.count == 6 else { return XCTFail(result.label) }
        XCTAssertEqual(times[0], 8, accuracy: 0.8, "a call of 2 seconds, and then the rest: " + result.label)
        XCTAssertEqual(times[1], 5.1, accuracy: 0.5, "a jump to where less than two seconds are left: " + result.label)
        XCTAssertEqual(times[2], 7.2, accuracy: 0.6, "a jump back in the last second: " + result.label)
        XCTAssertEqual(times[3], 6, accuracy: 0.8, "other speakers in the middle lose nothing: " + result.label)
        XCTAssertEqual(times[4], 6, accuracy: 0.8, "the volume no longer levelled, in the last seconds: " + result.label)
        XCTAssertEqual(times[5], 6.8, accuracy: 0.8, "levelled again in a pause of about 0.7 seconds: " + result.label)
    }

    /// 3.5.0: without a picture the clock follows the sound output, so the place must be read before that is changed. The
    /// settings are applied in an order that every start of the app draws anew: one that passes once has not passed yet.
    @MainActor func testOtherSpeakersInTheMiddleKeepThePlace() throws {
        for start in 1...3 {
            let app = openQueueFixture("中途换声道")
            let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '换声道后'")).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 60), app.debugDescription)
            print("Start \(start): " + result.label)
            let off = result.label.split(separator: " ").dropFirst().compactMap { Double($0) }
            XCTAssertEqual(off.count, 7, result.label)
            XCTAssertTrue(off.allSatisfy { abs($0) < 0.8 }, "seconds from its place: " + result.label)
        }
    }

    /// 3.5.0: paused by another app's sound in its last seconds, a film leaves that app the sound until it plays on.
    @MainActor func testAFilmTurnedDuringACallOpensNoSoundOutput() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = openQueueFixture("来电时转动", environment: ["TIGEREST_TEST_CALL_AT": "10.2 12"])
        let video = app.descendants(matching: .any)["playerVideo"], play = app.buttons["播放"], rotate = app.buttons["player.rotate"]
        XCTAssertTrue(video.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(play.waitForExistence(timeout: 12), "the call pauses it: " + app.debugDescription)
        let before = app.frame.size
        if rotate.exists { rotate.tap() } else { XCUIDevice.shared.orientation = .landscapeLeft }
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.size != before }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 5), .completed, "the picture has another size")
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '来电时 '")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 30), "it plays on after the call, to its end: " + app.debugDescription)
        let seen = result.label.split(separator: " ").dropFirst().compactMap { Int($0) }
        guard seen.count == 3 else { return XCTFail(result.label) }
        XCTAssertEqual(seen[0], 0, "an output was open during the call: " + result.label)
        XCTAssertGreaterThan(seen[1], 20, result.label)
        XCTAssertEqual(seen[2], 1, "the picture fits its new size once it plays on: " + result.label)
    }

    /// 3.5.0: with the phone locked a film without sound was taken for one that is over.
    @MainActor func testAFilmWithoutSoundWaitsForItsPicture() {
        let app = openQueueFixture("没有声音的片子")
        XCTAssertTrue(app.buttons["退出播放"].waitForExistence(timeout: 10), app.debugDescription)
        Thread.sleep(forTimeInterval: 1.5)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.springboard").icons.firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 7); app.activate()
        let video = app.descendants(matching: .any)["playerVideo"]
        XCTAssertTrue(video.waitForExistence(timeout: 10), app.debugDescription)
        if !app.buttons["播放"].exists { video.tap() }
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 5), "it waited, paused: " + app.debugDescription)
        let time = app.staticTexts["playbackTime"], place = time.label
        XCTAssertNotEqual(place, "0:12 / 0:12")
        app.buttons["播放"].tap()
        let moving = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", place), object: time)
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 5), .completed, "and goes on from " + place)
    }

    /// Signed out, a swipe back from the sign-in page opens the server list (3.2.1),
    /// also once nothing is left behind the page.
    @MainActor func testSwipeBackFromSignInOpensServerList() {
        continueAfterFailure = false
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let signedOut = app.buttons["退出登录后的登录页"]
        for _ in 0..<4 where !signedOut.isHittable { app.webViews.firstMatch.swipeUp() }
        signedOut.tap()
        let ready = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "登录页")).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 5)); XCTAssertEqual(ready.label, "登录页就绪")
        for step in ["后面是服务器的起始页", "后面没有页面"] {
            Thread.sleep(forTimeInterval: 0.8) // Let the previous sheet finish dismissing.
            let web = app.webViews.firstMatch, edge = web.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 6, dy: 0))
            edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 220, dy: 0)))
            XCTAssertTrue(app.staticTexts["已连接的服务器"].waitForExistence(timeout: 5), "登录页左滑返回应打开服务器列表：" + step)
            app.buttons["取消"].tap()
            XCTAssertTrue(app.staticTexts["已连接的服务器"].waitForNonExistence(timeout: 5))
        }
    }

    // iPadOS retains empty status-bar containers in SpringBoard even when hidden.
    // Assert its actual clock/battery content rather than the container's existence.
    @MainActor private var statusBarContent: XCUIElement {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").statusBars
            .descendants(matching: .any).matching(NSPredicate(format: "label != ''")).firstMatch
    }

    /// The player's title: the show and the number stand before the name.
    @MainActor private func titled(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@ OR label ENDSWITH %@", name, " · " + name)).firstMatch
    }
    /// With 杜比全景声 on, a film without it plays as ever, and one with it in 7.1.4 unless the user chose a
    /// layout. The second needs a clip nobody may hand on: run a fixture server with one of your own
    /// (--media, --port), TEST_RUNNER_TIGEREST_FIXTURE_URL for its address and TEST_RUNNER_TIGEREST_ATMOS=1.
    @MainActor func testTheSwitchForDolbyAtmos() {
        let app = openQueueFixture("验证全景声")
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '全景声结果' OR label BEGINSWITH '全景声失败'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 60), app.debugDescription)
        print("Dolby Atmos: " + result.label)
        let atmos = ProcessInfo.processInfo.environment["TIGEREST_ATMOS"] == "1", films = result.label.components(separatedBy: "；")
        XCTAssertEqual(films.count, 3, result.label)
        XCTAssertTrue(films.allSatisfy { $0.hasSuffix("播放中") }, result.label)
        XCTAssertEqual(films[0].contains("-tfl-tfr-tbl-tbr → "), atmos, result.label)
        XCTAssertFalse(films.dropFirst().contains { $0.contains("-tfl-") }, result.label)
    }

    @MainActor private func openQueueFixture(_ button: String = "验证选集", environment: [String: String] = [:]) -> XCUIApplication {
        continueAfterFailure = false
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launchEnvironment.merge(environment) { $1 }; app.launch()
        XCTAssertTrue(statusBarContent.waitForExistence(timeout: 5))
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        for _ in 0..<5 where !app.buttons[button].isHittable { app.webViews.firstMatch.swipeUp() }
        app.buttons[button].tap()
        return app
    }

    @MainActor func testQuickLibraryPlaybackAndIntroSkip() {
        continueAfterFailure = false
        let app = openQueueFixture("验证原生播放往返")
        let skip = app.buttons["player.skipIntro"]
        XCTAssertTrue(skip.waitForExistence(timeout: 20), app.debugDescription)
        // Paused, so the controls are there with it. Together they must fit: controls taller than the
        // screen made the picture grow beyond it.
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any)["playerVideo"].firstMatch.frame.size, app.frame.size)
        XCTAssertTrue(app.frame.contains(app.buttons["退出播放"].frame) && app.frame.contains(app.buttons["更多"].frame))
        XCTAssertFalse(skip.frame.intersects(app.buttons["更多"].frame) || skip.frame.intersects(app.buttons["下一集"].frame))
        XCTAssertLessThan(skip.frame.maxY, app.sliders.firstMatch.frame.midY - 8, "beside the progress bar, not on it")
        keep(app, "player-skip-with-controls")
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["退出播放"].waitForNonExistence(timeout: 15))
        // The automatic second jump uses the same clip without another tap.
        // Wait for the native surface after both loads before swiping back.
        let scene = app.descendants(matching: .any).matching(identifier: "library.quick").firstMatch
        XCTAssertTrue(scene.waitForExistence(timeout: 15), app.debugDescription)
        keep(app, "quick-library-after-video")
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard scene.exists else { return false }
                let page = scene.frame, window = app.frame
                return (window.width > window.height) == orientation.isLandscape
                    && window.insetBy(dx: -1, dy: -1).contains(page)
                    && page.width > window.width * 0.75 && page.height > window.height * 0.75
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [resized], timeout: 10), .completed,
                           "横竖屏变化后，原生媒体库应该随当前窗口重新布局")
            keep(app, orientation.isLandscape ? "quick-library-landscape" : "quick-library-portrait")
        }
        XCUIDevice.shared.press(.home)
        let background = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.state == .runningBackground || app.state == .runningBackgroundSuspended
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [background], timeout: 10), .completed)
        app.activate()
        XCTAssertTrue(scene.waitForExistence(timeout: 10), "返回前台应恢复原生媒体库")
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 8, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 160, dy: 0)))
        XCTAssertTrue(app.staticTexts["原生播放往返通过"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// iOS takes the page's process when memory is short. A test cannot do that: run with TEST_RUNNER_TIGEREST_KILL_PAGE=1
    /// and end the simulator's com.apple.WebKit.WebContent processes whenever this prints "End the page now".
    @MainActor func testTheAppComesBackWhenThePagesProcessEnds() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TIGEREST_KILL_PAGE"] == "1", "needs somebody to end the process")
        func end(_ when: String) { print("End the page now: \(when)"); Thread.sleep(forTimeInterval: 4) }
        let app = openQueueFixture("验证播放器面板")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 20))
        app.buttons["更多"].tap(); app.buttons["播放器设置"].firstMatch.tap()
        XCTAssertTrue(app.buttons["退出播放"].waitForNonExistence(timeout: 10))
        end("settings over a video")
        XCTAssertTrue(app.buttons["退出播放"].waitForExistence(timeout: 10), "the player comes back from behind settings that are gone")
        keep(app, "page-ended-in-settings")
        app.buttons["音轨"].tap()
        XCTAssertTrue(app.navigationBars["音轨"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["国语 AAC"].exists, "without the page mpv's own tracks are listed")
        app.buttons["完成"].firstMatch.tap(); app.buttons["退出播放"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20), "the page is opened again behind the video that was left: " + app.debugDescription)
        Thread.sleep(forTimeInterval: 31)
        // Music has its controls on the page, and the page that comes back would know nothing of it.
        func tap(_ button: String) { for _ in 0..<5 where !app.buttons[button].isHittable { app.webViews.firstMatch.swipeUp() }; app.buttons[button].tap() }
        tap("播放主题曲")
        app.webViews.firstMatch.swipeDown(); app.webViews.firstMatch.swipeDown()
        XCTAssertTrue(app.staticTexts["主题曲播放中"].waitForExistence(timeout: 15), app.debugDescription)
        end("library")
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20), app.debugDescription)
        tap("还有声音吗")
        XCTAssertTrue(app.staticTexts["没有声音"].waitForExistence(timeout: 5), "music that nobody can stop: " + app.debugDescription)
        XCTAssertFalse(app.staticTexts["暂时无法打开媒体库"].exists)
        end("library again at once")
        XCTAssertTrue(app.staticTexts["暂时无法打开媒体库"].waitForExistence(timeout: 10), "a page that ends again and again is told")
    }

    /// 3.5.0: the native pages reach the edges of the screen, the web page above them begins at the safe area.
    /// What one tells the other of places on the screen (the tour's light, menus) must fit all the same.
    @MainActor func testPlacesOfTheNativePagesFitTheWebPage() {
        let app = openQueueFixture("验证原生位置")
        defer { XCUIDevice.shared.orientation = .portrait }
        let line = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '原生位置' AND label CONTAINS 'settings'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 20), app.debugDescription)
        let scene = app.descendants(matching: .any).matching(identifier: "library.quick").firstMatch
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation; Thread.sleep(forTimeInterval: 2.5)
            keep(app, orientation.isLandscape ? "native-places-landscape" : "native-places-portrait"); Thread.sleep(forTimeInterval: 0.6)
            let numbers = line.label.matches(of: /-?\d+/).compactMap { Int($0.output) }
            guard numbers.count >= 6 else { return XCTFail(line.label) }
            print("Native places: \(line.label) web \(app.webViews.firstMatch.frame) window \(app.frame)")
            // width, height of the page, then x y w h of the gear: in the bar at the top, near the right edge.
            let (width, x, y, w, h) = (numbers[0], numbers[2], numbers[3], numbers[4], numbers[5])
            XCTAssertTrue((0...40).contains(y) && h >= 20, line.label)
            XCTAssertTrue(x > width / 2 && x + w <= width, line.label)
            if scene.exists { XCTAssertEqual(scene.frame.size, app.frame.size, "the native page fills the window") }
        }
    }

    /// The server page as Android and the desktop show it, upright, lying down and with the address field.
    @MainActor func testTheServerPageFitsTheScreen() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        let own = app.buttons["连接自建 Emby / Jellyfin 服务器"], dedicated = app.buttons["连接大河李斯特专属 EMBY 服务器"]
        XCTAssertTrue(own.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(own.isHittable && dedicated.isHittable && app.buttons["离线媒体"].isHittable)
        for button in [own, dedicated] {
            XCTAssertGreaterThanOrEqual(button.frame.height, 88)
            XCTAssertTrue(app.frame.insetBy(dx: 15, dy: 0).contains(button.frame), "\(button.frame) \(app.frame)")
        }
        keep(app, "server-page-portrait"); Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.orientation = .landscapeLeft; Thread.sleep(forTimeInterval: 1.5)
        keep(app, "server-page-landscape")
        // Lying down the two cards stand side by side; on a small phone the rest is reached by scrolling.
        XCTAssertTrue(own.frame.minX >= 0 && own.frame.maxX <= app.frame.maxX && dedicated.frame.minX >= 0, "\(own.frame) \(dedicated.frame) \(app.frame)")
        XCTAssertFalse(own.frame.intersects(dedicated.frame))
        for _ in 0..<4 where !app.buttons["离线媒体"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["离线媒体"].isHittable)
        XCUIDevice.shared.orientation = .portrait; Thread.sleep(forTimeInterval: 1.5)
        own.tap()
        XCTAssertTrue(app.textFields["服务器地址"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["连接服务器"].isEnabled, "nothing to connect to yet")
        for item in [app.textFields["服务器地址"], app.buttons["连接服务器"]] { XCTAssertTrue(app.frame.insetBy(dx: 15, dy: 0).contains(item.frame), "\(item.frame)") }
        keep(app, "server-page-address"); Thread.sleep(forTimeInterval: 1)
        app.buttons["返回选择服务器"].tap()
        XCTAssertTrue(own.waitForExistence(timeout: 5))
    }

    /// 3.5.0: what QML let go of was never deleted without a loop of Qt's own, so the last account's
    /// page stayed drawn under the next one, one more with every page load.
    @MainActor func testAPageThatHasGoneLeavesNothingOnTheNativeStage() {
        let app = openQueueFixture("验证原生页面重载")
        let scene = app.descendants(matching: .any).matching(identifier: "library.quick").firstMatch
        var held: [Int: Int] = [:]
        let end = Date().addingTimeInterval(60)
        while Date() < end, held[4] == nil || held.count < 2 {
            if let numbers = (scene.exists ? scene.value as? String : nil)?.matches(of: /\d+/).compactMap({ Int($0.output) }), numbers.count == 2 { held[numbers[0]] = numbers[1] }
            Thread.sleep(forTimeInterval: 0.25)
        }
        Thread.sleep(forTimeInterval: 2.5)
        if let numbers = (scene.value as? String)?.matches(of: /\d+/).compactMap({ Int($0.output) }), numbers.count == 2 { held[numbers[0]] = numbers[1] }
        print("Native stage: \(held.sorted { $0.key < $1.key })")
        keep(app, "native-after-reloads")
        // The first page may be counted before it is complete; a stage that keeps old pages grows with every later one, too.
        guard let first = held.keys.filter({ $0 > 1 }).min(), let last = held.keys.max(), last > first, let before = held[first], let after = held[last] else { return XCTFail("the page was not loaded anew: \(held)") }
        XCTAssertGreaterThan(before, 5)
        XCTAssertLessThanOrEqual(after, before + 5, "\(held)")
    }

    /// 3.5.0: the bar opens lists as on Android; the server's own subtitles are among them, the choice is
    /// asked of the page, and the client's settings open over the paused video and give it back.
    /// The client's page of the settings, opened over the video that plays. A phone's settings open on the
    /// page of the video there and have no way to the others.
    @MainActor private func openClientSettingsOverTheVideo(_ app: XCUIApplication, _ action: String) {
        let web = app.webViews.firstMatch, wanted = web.buttons[action].firstMatch
        let client = web.buttons.matching(NSPredicate(format: "label BEGINSWITH '客户端'")).firstMatch
        if !app.buttons["更多"].exists { app.descendants(matching: .any)["playerVideo"].tap() }
        app.buttons["更多"].tap(); app.buttons["播放器设置"].firstMatch.tap()
        let closing = web.buttons.matching(NSPredicate(format: "label == '返回' OR label == '关闭' OR label == '完成'")).firstMatch
        XCTAssertTrue(closing.waitForExistence(timeout: 10), app.debugDescription)
        Thread.sleep(forTimeInterval: 0.8)
        for _ in 0..<4 where !client.isHittable { web.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        client.tap()
        XCTAssertTrue(wanted.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<6 where !wanted.isHittable { web.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        wanted.tap()
    }
    @MainActor func testAProfileSheetFromTheSettingsLetsTheVideoPlayOn() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "only an iPad's settings lead there")
        let app = openQueueFixture("验证播放器面板")
        defer { XCUIDevice.shared.orientation = .portrait }
        let done = app.navigationBars.buttons["完成"].firstMatch
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 20))
        // One that waited before the settings goes on waiting.
        openClientSettingsOverTheVideo(app, "管理配置档")
        XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
        keep(app, "profiles-over-a-video")
        done.tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 10), app.debugDescription); Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.buttons["播放"].exists, "a video that was paused stays so: " + app.debugDescription)
        app.buttons["播放"].tap()
        openClientSettingsOverTheVideo(app, "管理配置档")
        XCTAssertTrue(done.waitForExistence(timeout: 10)); done.tap()
        // The clip has 12 seconds, and a simulator may take a minute until it looks again: the page has kept
        // count of how often the video began to play.
        let heard = playedAndLeft(app)
        XCTAssertEqual(heard.filter { $0 == "放" }.count, 2, "played by the viewer, and again after the sheet: \(heard)")
    }
    /// Leaves the video, should it still be on, and gives what the page has heard of it.
    @MainActor private func playedAndLeft(_ app: XCUIApplication) -> [String] {
        let video = app.descendants(matching: .any)["playerVideo"], heard = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '面板收到' AND label ENDSWITH '结束'")).firstMatch
        Thread.sleep(forTimeInterval: 1.5)
        if video.exists {
            if !app.buttons["退出播放"].exists { video.tap() }
            if app.buttons["退出播放"].waitForExistence(timeout: 3) { app.buttons["退出播放"].tap() }
        }
        XCTAssertTrue(heard.waitForExistence(timeout: 15), app.debugDescription); Thread.sleep(forTimeInterval: 1)
        return heard.label.components(separatedBy: " ")
    }
    /// Needs a signed app: the downloads keep their addresses in the keychain.
    @MainActor func testAnOfflineFilmFromTheSettingsEndsTheOnlineOneForThePage() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "only an iPad's settings lead there")
        let app = openQueueFixture("验证离线下载")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.staticTexts["下载完成并校验通过"].waitForExistence(timeout: 40), app.debugDescription)
        app.webViews.firstMatch.swipeUp(); app.buttons["验证播放器面板"].tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 20))
        openClientSettingsOverTheVideo(app, "打开下载与离线媒体管理")
        XCTAssertTrue(app.staticTexts["离线夹具"].waitForExistence(timeout: 10), app.debugDescription)
        app.collectionViews.buttons["播放"].firstMatch.tap() // the player behind the sheet has one, too
        XCTAssertTrue(app.staticTexts["离线夹具"].waitForNonExistence(timeout: 10)); Thread.sleep(forTimeInterval: 1)
        let order = playedAndLeft(app).filter { ["放", "结束"].contains($0) }
        XCTAssertEqual(order.first, "结束", "the page hears that its video has ended before the offline one plays: \(order)")
        XCTAssertEqual(order.filter { $0 == "结束" }.count, 2, "\(order)")
    }
    /// Needs a signed app, as above.
    @MainActor func testDownloadsStayWhenTheServerMovesToHTTPS() {
        let app = openQueueFixture("换地址后的离线下载")
        let result = app.staticTexts.matching(NSPredicate(format: "label == '换地址后下载还在' OR label BEGINSWITH '换地址失败'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40), app.debugDescription)
        XCTAssertEqual(result.label, "换地址后下载还在")
    }
    @MainActor func testALateSubtitleFileDoesNotTakeTheLaterChoice() {
        let app = openQueueFixture("晚到的外挂字幕")
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '晚到的字幕' OR label BEGINSWITH '之后的字幕'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40), app.debugDescription)
        XCTAssertEqual(result.label, "晚到的字幕没有盖掉选择")
    }
    @MainActor func testPlayerListsMessagesAndSettings() {
        continueAfterFailure = false
        let app = openQueueFixture("验证播放器面板")
        defer { XCUIDevice.shared.orientation = .portrait }
        let message = app.staticTexts["player.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(message.label, "小河 加入了房间")
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 5), "paused, so the controls stay")
        keep(app, "player-landscape")
        func choose(_ button: String, _ row: String, in title: String) {
            app.buttons[button].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), app.debugDescription)
            keep(app, "player-list-" + button)
            app.buttons[row].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[title].waitForNonExistence(timeout: 5))
        }
        choose("字幕", "简体中文 (ASS 外挂)", in: "字幕")
        choose("音轨", "国语 AAC", in: "音轨")
        // What was chosen is marked; without subtitles says so to the page as well.
        app.buttons["音轨"].tap()
        XCTAssertTrue(app.buttons["国语 AAC"].waitForExistence(timeout: 5) && app.buttons["国语 AAC"].isSelected, app.debugDescription)
        app.buttons["完成"].firstMatch.tap()
        // A file that the server does not have: subtitles are off then, and it is said.
        choose("字幕", "English (SRT)", in: "字幕")
        XCTAssertTrue(app.staticTexts["字幕加载失败，可以在菜单里重新选择"].waitForExistence(timeout: 8), app.debugDescription)
        app.buttons["字幕"].tap()
        XCTAssertTrue(app.buttons["关闭字幕"].waitForExistence(timeout: 5) && app.buttons["关闭字幕"].isSelected, app.debugDescription)
        XCTAssertFalse(app.buttons["English (SRT)"].isSelected)
        app.buttons["完成"].firstMatch.tap()
        choose("字幕", "关闭字幕", in: "字幕")
        choose("倍速", "1.5×", in: "播放速度")
        app.buttons["更多"].tap()
        XCTAssertTrue(app.navigationBars["播放选项"].waitForExistence(timeout: 5))
        keep(app, "player-list-更多")
        app.buttons["字幕偏移"].firstMatch.tap()
        let offset = app.textFields["player.subtitleOffset"]
        XCTAssertTrue(offset.waitForExistence(timeout: 5))
        app.buttons["延后 0.5 秒"].tap(); app.buttons["延后 0.5 秒"].tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(offset.value as? String, "1", "\(String(describing: offset.value))")
        keep(app, "player-offset")
        app.buttons["完成"].firstMatch.tap()
        app.buttons["更多"].tap()
        app.buttons["播放器设置"].firstMatch.tap()
        let closing = app.webViews.buttons.matching(NSPredicate(format: "label == '返回' OR label == '关闭' OR label == '完成'")).firstMatch
        XCTAssertTrue(closing.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["退出播放"].exists, "the video waits behind the settings")
        keep(app, "player-settings")
        // The swipe from the left edge leaves them as it does in the library: first the page, then the window.
        for _ in 0..<3 where !app.buttons["退出播放"].exists {
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.6)).withOffset(CGVector(dx: 8, dy: 0))
            edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 260, dy: 0))); Thread.sleep(forTimeInterval: 1.2)
        }
        XCTAssertTrue(app.buttons["退出播放"].waitForExistence(timeout: 10), "closing the settings gives the player back")
        XCUIDevice.shared.orientation = .portrait
        if app.buttons["player.rotate"].exists { app.buttons["player.rotate"].tap() }
        Thread.sleep(forTimeInterval: 1.5)
        keep(app, "player-portrait")
        app.buttons["退出播放"].tap()
        let heard = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '面板收到'")).firstMatch
        XCTAssertTrue(heard.waitForExistence(timeout: 10))
        XCTAssertTrue(heard.label.contains("字幕3") && heard.label.contains("字幕-1") && heard.label.contains("音轨2") && heard.label.contains("倍速1.5") && heard.label.contains("结束"), heard.label)
    }

    /// How the video plays is found where one watches it, two taps away. The same rows stand in the settings,
    /// behind 播放器设置 → 全部设置 → 播放器 → 导入着色器与播放诊断, and that page opens over the video, too.
    @MainActor func testHowTheVideoPlaysIsFoundInThePlayer() {
        let app = openQueueFixture("验证播放器面板")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 20), "paused, so the controls stay")
        let sound = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '声音'")).firstMatch
        func rows(_ name: String) {
            app.buttons["更多"].tap()
            let row = app.buttons["播放诊断"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5) && row.isHittable, app.debugDescription)
            keep(app, "player-more-" + name)
            row.tap()
            XCTAssertTrue(app.navigationBars["播放诊断"].waitForExistence(timeout: 5) && sound.waitForExistence(timeout: 5) && sound.isHittable, app.debugDescription)
            print("How it plays, \(name): \(sound.label)")
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '未播放'")).firstMatch.exists)
            keep(app, "player-diagnostics-" + name)
            app.buttons["完成"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["播放诊断"].waitForNonExistence(timeout: 5))
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5)
        rows("landscape")
        XCUIDevice.shared.orientation = .portrait
        if app.buttons["player.rotate"].exists { app.buttons["player.rotate"].tap() }
        Thread.sleep(forTimeInterval: 1.5)
        rows("portrait")
        app.buttons["更多"].tap(); app.buttons["播放器设置"].firstMatch.tap()
        // They open at 视频. On a phone the other pages stand behind the button beside its name.
        let mpv = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '播放器'")).firstMatch, all = app.webViews.buttons["全部设置"]
        XCTAssertTrue(app.webViews.buttons["恢复本页默认值"].waitForExistence(timeout: 10), app.debugDescription)
        if all.exists && all.isHittable { all.tap(); Thread.sleep(forTimeInterval: 1); keep(app, "player-settings-all") }
        XCTAssertTrue(mpv.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where !mpv.isHittable { app.webViews.firstMatch.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        mpv.tap()
        let link = app.webViews.buttons["导入着色器与播放诊断"]
        XCTAssertTrue(link.waitForExistence(timeout: 5) && link.isHittable, app.debugDescription)
        Thread.sleep(forTimeInterval: 0.8); keep(app, "player-settings-mpv")
        link.tap()
        XCTAssertTrue(app.navigationBars["画质设置"].waitForExistence(timeout: 5), "the page lies over the settings and the video: " + app.debugDescription)
        for _ in 0..<6 where !(sound.exists && sound.isHittable) { app.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertTrue(sound.exists && sound.isHittable, app.debugDescription)
        keep(app, "player-settings-quality")
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["画质设置"].waitForNonExistence(timeout: 5))
    }

    /// A new theme colour repaints the progress bar during playback and leaves the
    /// quality, the tracks and the position alone; reset and a bad value too (3.3.6).
    @MainActor func testThemeColourChangesLeavePlaybackAlone() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons["验证外观不动播放"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "外观设置不动播放通过", "外观设置失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 60), app.debugDescription)
        // The line names the tracks chosen at each step, with subtitles off and with one chosen.
        print("Appearance evidence: " + result.label)
        XCTAssertTrue(result.label.hasPrefix("外观设置不动播放通过"), result.label)
        XCTAssertTrue(result.label.contains("选字幕 基线[") && result.label.contains("sub:"), result.label)
    }

    /// Codex, Apple stage 4: native/detailPage.js mounts in WKWebView for real,
    /// on Emby's item page markup (Tests/fixtures/index.html, 验证详情挂载): its
    /// styles, a backdrop that loads and spreads, then an episode's number and
    /// name and its still.
    /// Codex, stage 5 (figure 27: on the iOS 26.0 runtime the web text drew as
    /// boxes): the same words in the default font, the home's stack,
    /// -apple-system, PingFang SC, system-ui and monospace, in the page and in a
    /// frame the app injects nothing into. Evidence, printed and kept; asks only
    /// that the comparison ran.
    @MainActor func testFontsCompareInThePageAndAFrameWithoutTheAppsStyles() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        // The app's own (native) Chinese, for comparison with the web view's.
        XCTAssertTrue(app.buttons["连接自建 Emby / Jellyfin 服务器"].waitForExistence(timeout: 10))
        keep(app, "原生界面文字")
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons["字体对比"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "字体对比")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), app.debugDescription)
        print("Font comparison: " + result.label)
        XCTAssertFalse(result.label.hasPrefix("字体对比失败"), result.label)
        Thread.sleep(forTimeInterval: 0.5)
        keep(app, "字体对比")
    }

    @MainActor func testTheDetailPageMountsInTheWebView() {
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons["验证详情挂载"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "详情挂载通过", "详情挂载失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 30), app.debugDescription)
        print("Detail mount evidence: " + result.label)
        for key in ["帧换页电影", "帧换页单集"] {
            print("Page change frames \(key): " + (result.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") } ?? "无"))
        }
        XCTAssertTrue(result.label.hasPrefix("详情挂载通过"), result.label)
        keep(app, "detail-mounted")
        // Codex, stage 5: the play button is hit at its centre, in screen coordinates
        // (the web view's corner, the visual viewport's offset and scale).
        func numbers(_ key: String) -> [Double] {
            guard let part = result.label.components(separatedBy: " · ").first(where: { $0.hasPrefix(key + " ") }) else { return [] }
            return part.dropFirst(key.count + 1).split(whereSeparator: { !"-0123456789.".contains($0) }).compactMap { Double($0) }
        }
        let play = numbers("播放键中心"), viewport = numbers("视口")
        XCTAssertEqual(play.count, 2, result.label); XCTAssertEqual(viewport.count, 5, result.label)
        guard play.count == 2, viewport.count == 5 else { return }
        let web = app.webViews.firstMatch.frame, scale = viewport[4]
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.minX + (play[0] - viewport[2]) * scale, dy: web.minY + (play[1] - viewport[3]) * scale)).tap()
        let played = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "播放点中")).firstMatch
        XCTAssertTrue(played.waitForExistence(timeout: 5), "the play button takes a tap at its centre: " + result.label)
    }

    /// Shared f52df49 (Codex): the Emby series page in the web view, with the home's bar and
    /// the app's mark from the bundle, five tabs in one row and the whole season below
    /// (Tests/fixtures/index.html, verifySeriesDetail). Real taps on a tab, the list, grid
    /// and order switches and an episode's play button, then a finger scroll down to the
    /// season's last episode and a tap on it. Each tap's effect is read from the status line,
    /// with the scroll's trace (touches, scroll positions, the transitions' page copy coming
    /// and going). With SERIES_WITHOUT_PAGE_COPY=1 (TEST_RUNNER_ in the environment) the
    /// fixture keeps homeTransitions.js's offscreen copy of the page out, which tells the item
    /// page's own scrolling from that copy's effect on it.
    @MainActor func testTheSeriesPageTapsAndReachesTheSeasonsLastEpisode() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons[ProcessInfo.processInfo.environment["SERIES_WITHOUT_PAGE_COPY"] == "1" ? "剧集详情拦下页面副本" : "验证剧集详情"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "剧集详情就绪", "剧集详情失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        print("Series detail evidence: " + status.label)
        XCTAssertTrue(status.label.hasPrefix("剧集详情就绪"), status.label)
        for part in ["选项卡 剧集|评论|演职人员|作品资料|相关推荐 一行 当前 episodes", "3 / 28 集已看", "共 28 张 末张 e1-28", "横向溢出 无", "原标 home-art/tigerest.png"] {
            XCTAssertTrue(status.label.contains(part), part + " · " + status.label)
        }
        if app.windows.firstMatch.frame.width < 600 { XCTAssertTrue(status.label.contains("间距 标签高 44 "), status.label) }
        keep(app, "剧集详情-顶部")
        let web = app.webViews.firstMatch
        func named(_ label: String, prefix: Bool = false) -> XCUIElement {
            web.descendants(matching: .any).matching(NSPredicate(format: prefix ? "label BEGINSWITH %@" : "label == %@", label)).firstMatch
        }
        func expect(_ effect: String, after what: String) {
            let done = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", effect)).firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5), what + " → " + effect + " · " + status.label)
        }
        // Tabs, switches and a play button, each a real tap at its place on screen.
        for (label, effect) in [("演职人员", "标签 cast"), ("剧集", "标签 episodes"), ("列表视图", "视图 列表"), ("网格视图", "视图 网格"),
                                ("改为倒序", "排序 倒序 首张 e1-28"), ("改为正序", "排序 正序 首张 e1-1")] {
            let target = named(label)
            for _ in 0..<6 where !(target.exists && target.isHittable) { web.swipeUp(velocity: .slow) }
            XCTAssertTrue(target.isHittable, label + " · " + app.debugDescription)
            target.tap(); expect(effect, after: label)
        }
        // On touch (no hover) the quick play button is clear and lets taps through by
        // design (detailPage.js): a tap where it sits opens that episode's page.
        // Frames first: asking whether a card takes taps while it still flies can throw.
        func onScreen(_ element: XCUIElement) -> Bool {
            element.exists && element.frame.height > 0 && element.frame.minY > web.frame.minY + 60 && element.frame.maxY <= web.frame.maxY + 1
        }
        let card = named("第 04 集 标题4", prefix: true), quick = named("播放第 04 集 标题4")
        for _ in 0..<8 where !(onScreen(card) && quick.frame.maxY < web.frame.maxY - 8) { web.swipeUp(velocity: .slow) }
        print("Series detail quick play on touch: hittable \(quick.isHittable) at \(quick.frame), card \(card.frame) · " + status.label)
        keep(app, "剧集详情-第4集")
        XCTAssertTrue(card.isHittable && quick.frame.maxY < web.frame.maxY - 8, "第 4 集没有滑到屏上 \(card.frame) · " + status.label)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: quick.frame.midX, dy: quick.frame.midY)).tap()
        expect("打开 e1-4", after: "第 4 集剧照中央（快捷播放键处）")
        // Down to the season's last card with a finger, until it is whole on screen below the bar.
        // (The page ends at that card: at the bottom of the scroll it meets the screen's edge.)
        let last = named("第 28 集 本季末集", prefix: true)
        var swipes = 0
        while swipes < 30 && !onScreen(last) {
            web.swipeUp(velocity: .slow); swipes += 1
        }
        print("Series detail last card after \(swipes) swipes: \(last.frame) in \(web.frame) · " + status.label)
        XCTAssertTrue(last.isHittable && last.frame.maxY <= web.frame.maxY + 1, "本季末集 \(swipes) 次上滑后仍在 \(last.frame) · " + status.label)
        keep(app, "剧集详情-本季末集")
        last.tap(); expect("打开 e1-28", after: "本季末集")
        print("Series detail actions: " + status.label.components(separatedBy: " · 动作 ").last!)
    }

    /// Shared 2df932a/e4e5fee (Codex): an episode below 50em with the app's own safe areas
    /// (Tests/fixtures/index.html, verifyEpisodeActions): one wide image right under the bar
    /// and none left blank without art, the actions on one row and each hit-testable (play;
    /// resume with a trailer; resume as an administrator), watch together arriving late as a
    /// round button, and long track choices inside the window. Then real taps on each action
    /// and on two track fields. On the iPad (wider than 50em) the layout is the wide one: its
    /// figures are kept, the phone's row rules are not asked of it.
    @MainActor func testTheEpisodeActionsFitAndTakeTaps() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons["验证单集操作"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "单集操作就绪", "单集操作失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        print("Episode actions evidence: " + status.label)
        XCTAssertTrue(status.label.hasPrefix("单集操作就绪"), status.label)
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        // 627a84e: near the bottom edge each track's sheet opens above it; other menus, a
        // fullscreen sheet and a row with room below keep Emby's placement.
        // 1300a51: beside a long version and audio name the subtitle's "关" and "关闭" keep room
        // between its icon and arrow, and both ends of the field take the tap.
        var parts = ["超宽 无", "页面横向溢出 无", "字幕关闭态 正常", "版本/音频/字幕 above↑/above↑/above↑ · 其他菜单 bottom 全屏 bottom · 宽松时 bottom/bottom/bottom"]
        if phone { parts += ["重复图 无", "无图 贴顶栏 藏图 贴顶栏", "圆 · 续播管理员加一起看"] }
        for part in parts { XCTAssertTrue(status.label.contains(part), part + " · " + status.label) }
        // Every action takes a tap at its icon, at once or once layout settles (the fixture looks
        // again 400 ms later and says so), the main button included (2b57a94): its icon whole and
        // inside it, a tap at its icon and its middle, its clock whole, inside and clear of the
        // icon. That is geometry, judged on every runtime. Only the row count depends on the
        // words' widths: a runtime that draws Chinese as boxes (the iOS 26.0 simulator) gives them
        // widths the page meets nowhere real, so there the phone's one-line rows aren't judged.
        let glyphs = !status.label.contains("中文字形缺失")
        if !glyphs { print("Episode actions: this runtime has no Chinese glyphs; row counts not judged") }
        // On an iPad every set stays on one row, the administrator's six with an hour on the clock too (eb4dcb1).
        for name in ["播放", "预告片", "续播管理员", "续播管理员加一起看", "六控长进度"] {
            let reachable = "(全可点|点不中 [^·]* 稍后全可点)"
            let rows = glyphs && (!phone || name == "播放" || name == "预告片") ? " 1 行" : " [0-9]+ 行"
            let pattern = " · " + name + " " + reachable + rows + "[^·]* 主钮 图标[^·]* 正常"
            XCTAssertNotNil(status.label.range(of: pattern, options: .regularExpression), name + " · " + status.label)
        }
        // Codex (C review, 2036607): the watch-together icon is the shared SVG as drawn, in the
        // admin's six controls and the viewer's five.
        let drawn = "一起看图标 SVG1 图形[1-9][0-9]* [0-9]+x[0-9]+ 正常"
        XCTAssertNotNil(status.label.range(of: "续播管理员加一起看 [^·]*· " + drawn, options: .regularExpression), status.label)
        XCTAssertNotNil(status.label.range(of: "五控 " + drawn, options: .regularExpression), status.label)
        keep(app, "单集操作-顶部")
        let web = app.webViews.firstMatch
        // The resume button is named by its icon, words and time (▶ 继续播放 10:42).
        func named(_ label: String) -> XCUIElement {
            web.descendants(matching: .any).matching(NSPredicate(format: label == "继续播放" ? "label CONTAINS %@" : "label == %@", label)).firstMatch
        }
        func expect(_ effects: [String], after what: String) {
            let done = app.staticTexts.matching(NSCompoundPredicate(orPredicateWithSubpredicates: effects.map { NSPredicate(format: "label CONTAINS %@", $0) })).firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5), what + " → " + effects.joined(separator: "|") + " · " + status.label)
        }
        for (label, effects) in [("一起看", ["点中 一起看"]), ("标记已看", ["点中 标记已看"]), ("收藏", ["点中 收藏"]), ("删除", ["点中 删除"]),
                                 ("更多", ["点中 更多"]), ("继续播放", ["点中 继续播放", "播放 ep-4"]), ("音频", ["菜单 音频"]), ("版本", ["菜单 版本"]),
                                 ("字幕", ["菜单 字幕 值 关 点在 右端"])] {
            // The subtitle field is tapped on its arrow: the fixture marks the field's last 14 px (the
            // mark takes no hits, so XCUITest never calls it hittable; it must be on screen).
            let target = label == "字幕" ? named("字幕箭头") : named(label)
            func ready() -> Bool { label == "字幕" ? target.exists && web.frame.insetBy(dx: 0, dy: 40).contains(CGPoint(x: target.frame.midX, y: target.frame.midY)) : target.exists && target.isHittable }
            for _ in 0..<3 where !ready() { web.swipeUp(velocity: .slow) }
            XCTAssertTrue(ready(), label + " · buttons " + web.buttons.allElementsBoundByIndex.map { "\($0.label)@\(Int($0.frame.minY))" }.joined(separator: ",") + " · " + status.label)
            if label == "字幕" {
                print("Episode actions subtitle arrow: \(target.frame)")
                target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else { target.tap() }
            expect(effects, after: label)
        }
        keep(app, "单集操作-点按后")
        print("Episode actions taps: " + status.label.components(separatedBy: " · 动作 ").last!)
    }

    /// Codex (C review, 2036607): a viewer's five controls (resume 10:42, watch together, watched,
    /// favourite, more) as the last screen. On a phone with Chinese glyphs the resume button keeps
    /// its words beside the icon and the time; the six-control case folding them is expected. On a
    /// wide page the watch-together icon and words share one line. Fixture: verifyEpisodeActions.
    @MainActor func testTheViewersFiveEpisodeControls() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons["验证单集五控"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "单集操作就绪", "单集操作失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 60), app.debugDescription)
        print("Viewer controls evidence: " + status.label)
        XCTAssertTrue(status.label.hasPrefix("单集操作就绪"), status.label)
        let five = status.label.components(separatedBy: " · ").first { $0.hasPrefix("续播普通加一起看 ") } ?? ""
        print("Viewer five controls: " + five)
        XCTAssertTrue(five.hasPrefix("续播普通加一起看 全可点"), status.label)
        XCTAssertNotNil(five.range(of: "时间 10:42 主钮 [^·]* 正常 宽[0-9]+ ", options: .regularExpression), five)
        XCTAssertNotNil(status.label.range(of: "五控 一起看图标 SVG1 图形[1-9][0-9]* [0-9]+x[0-9]+ 正常", options: .regularExpression), status.label)
        let phone = app.windows.firstMatch.frame.width < 600
        if phone, !status.label.contains("中文字形缺失") {
            XCTAssertTrue(five.contains("文案 继续播放 宽"), five)
        }
        if !phone { XCTAssertTrue(status.label.contains("五控 一起看图标") && status.label.contains("一起看图文 同一行"), status.label) }
        // Codex (f92214f review): with Emby's wide rules an iPad shows one 继续播放 and keeps 标记已看 inside its circle.
        // (A phone's six controls fold the main button's words away, so none there; never two.)
        XCTAssertNotNil(status.label.range(of: "六控 续播文字 " + (phone ? "[01]" : "1") + " 份 圆钮出界 无 ", options: .regularExpression), status.label)
        XCTAssertTrue(status.label.contains("五控 续播文字 1 份 圆钮出界 无"), status.label)
        keep(app, "单集操作-五控")
    }

    @MainActor private func openFixtureCheck(_ name: String, ready: String, failed: String) -> (XCUIApplication, XCUIElement) {
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons[name]
        for _ in 0..<5 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", ready, failed)).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 40), app.debugDescription)
        return (app, status)
    }

    /// Shared fab4af7/d532713 (Codex), the user's case: Emby merges two folders into one show and
    /// season 2 keeps the other folder's SeriesId. Opened from S2E3, the row lists only the two
    /// real seasons side by side (no season detail entry); a tap switches to season 1 (12 episodes)
    /// and back (11), the watched count and titles following. Fixture: verifySeriesDetail(false, {entry}).
    @MainActor func testMergedSeasonsSwitchByATap() {
        continueAfterFailure = false
        let (app, status) = openFixtureCheck("验证合并季", ready: "合并季就绪", failed: "剧集详情失败")
        print("Merged seasons evidence: " + status.label)
        XCTAssertTrue(status.label.hasPrefix("合并季就绪"), status.label)
        for part in ["入口 episode", "归属 是/是/否", "中心可点 是", "横向溢出 无",
                     "初始 季 s2 · 选项 s1=第 1 季/s2=第 2 季 · 可选 是 · 本季详情入口 无 · 共 11 张 首张 e2-1 末张 e2-11 · 已看 2 / 11 集已看 · 首张标题 01S2 标题1"] {
            XCTAssertTrue(status.label.contains(part), part + " · " + status.label)
        }
        keep(app, "合并季-S2E3")
        let web = app.webViews.firstMatch
        func choose(_ season: String, expect: String) {
            // A button with aria-pressed is a switch to the system.
            let button = web.switches[season].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), web.debugDescription)
            for _ in 0..<4 where !button.isHittable { web.swipeUp() }
            button.tap()
            let changed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", expect)).firstMatch
            XCTAssertTrue(changed.waitForExistence(timeout: 10), expect + " · " + status.label)
            XCTAssertEqual(button.value as? String, "1", season)
        }
        choose("第 1 季", expect: "切换 季 s1 · 选项 s1=第 1 季/s2=第 2 季 · 可选 是 · 本季详情入口 无 · 共 12 张 首张 e1-1 末张 e1-12 · 已看 3 / 12 集已看 · 首张标题 01S1 标题1")
        keep(app, "合并季-切到第1季")
        choose("第 2 季", expect: "共 11 张 首张 e2-1 末张 e2-11 · 已看 2 / 11 集已看 · 首张标题 01S2 标题1")
        keep(app, "合并季-回到第2季")
        let last = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "合并季就绪")).firstMatch
        print("Merged seasons after switching: " + last.label)
    }

    /// 3.3.7: fourteen seasons side by side. On a phone they are one line a finger moves, without
    /// the page or the chosen season moving with it; a wider page gives them lines of their own.
    /// One tap chooses a season, also the first one after a swipe, and the page stays where it is.
    /// Fixture: verifyManySeasons.
    @MainActor func testManySeasonsSwipeOnAPhoneAndWrapOnAPad() {
        continueAfterFailure = false
        let (app, status) = openFixtureCheck("验证多季", ready: "多季就绪", failed: "剧集详情失败")
        XCTAssertTrue(status.label.hasPrefix("多季就绪"), status.label)
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        func number(_ key: String) -> Int { Int(field(key)) ?? -1 }
        let web = app.webViews.firstMatch, line = web.otherElements["选择季"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), web.debugDescription)
        Thread.sleep(forTimeInterval: 0.6)
        print("Many seasons: " + status.label)
        keep(app, "多季-开始")
        func choose(_ id: Int) {
            let before = number("点按"), at = number("页位置")
            web.switches["第 \(id) 季"].firstMatch.tap()
            let done = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "选中 s\(id) ", "首张 e\(id)-1 ")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: done, object: status)], timeout: 10), .completed, "点一下就切换：" + status.label)
            XCTAssertEqual(number("点按"), before + 1, status.label)
            XCTAssertEqual(number("页位置"), at, "点选季不能带动整页：" + status.label)
            XCTAssertEqual(number("页横移"), 0, status.label)
        }
        XCTAssertEqual(number("页横移"), 0, status.label)
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertEqual(number("行数"), 1, status.label)
            let chosen = field("选中"), page = number("页位置"), start = number("行位置")
            func swipe(from: Double, to: Double) {
                line.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5)).press(forDuration: 0.05, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)), withVelocity: 600, thenHoldForDuration: 0.1)
                Thread.sleep(forTimeInterval: 1.2)
            }
            swipe(from: 0.85, to: 0.15); swipe(from: 0.85, to: 0.15)
            print("Many seasons swiped: " + status.label)
            XCTAssertGreaterThan(number("行位置"), start + 150, "横滑带动这一行：" + status.label)
            XCTAssertEqual(number("页位置"), page, "横滑不能带动整页：" + status.label)
            XCTAssertEqual(number("页横移"), 0, status.label)
            XCTAssertEqual(field("选中"), chosen, "横滑不算点按：" + status.label)
            keep(app, "多季-横滑后")
            let shown = field("露出").split(separator: ",").compactMap { Int($0.dropFirst()) }.filter { "s\($0)" != chosen }
            XCTAssertGreaterThanOrEqual(shown.count, 2, status.label)
            choose(shown[1])
            let kept = number("行位置")
            swipe(from: 0.15, to: 0.85)
            XCTAssertLessThan(number("行位置"), kept - 60, "往回滑：" + status.label)
            XCTAssertEqual(number("页位置"), page, "往回滑也不能带动整页：" + status.label)
            // A finger that starts on the line and goes up moves the page.
            let begun = line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            begun.press(forDuration: 0.05, thenDragTo: begun.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: 600, thenHoldForDuration: 0.1)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertGreaterThan(number("页位置"), page + 80, "从这一行往上滑仍然滚动页面：" + status.label)
        } else {
            XCTAssertGreaterThan(number("行数"), 1, "季多时换行：" + status.label)
            XCTAssertEqual(field("露出").split(separator: ",").count, 14, "每一季都看得到：" + status.label)
            choose(13); choose(9)
        }
        keep(app, "多季-选过")
    }

    /// Shared d532713 (Codex): a direct link to a season keeps its episode list and hides the tabs
    /// whose sections are empty (an empty cast scroller, hidden related items, no about links).
    @MainActor func testADirectSeasonLinkHidesItsEmptyTabs() {
        continueAfterFailure = false
        let (app, status) = openFixtureCheck("验证季页直达", ready: "合并季就绪", failed: "剧集详情失败")
        print("Direct season evidence: " + status.label)
        XCTAssertTrue(status.label.hasPrefix("合并季就绪"), status.label)
        for part in ["入口 season", "初始 季 s1 · 选项 s1=第 1 季/s2=第 2 季 · 可选 是 · 本季详情入口 无 · 共 12 张", "横向溢出 无"] {
            XCTAssertTrue(status.label.contains(part), part + " · " + status.label)
        }
        XCTAssertNotNil(status.label.range(of: "标签 episodes(\\|comments)? 当前 episodes", options: .regularExpression), status.label)
        keep(app, "季页直达")
    }

    /// Shared e791381 (Codex): with the motion script this app injects, a series opened from a wall
    /// returns there (its poster's scroll restored) after a title link, a resume link, the next
    /// episode of the same show and an episode of a merged sibling; other servers' links stay native.
    /// The routes are those of tests/test_episode_motion_ui.cjs. Fixture: verifyReturnRoutes.
    @MainActor func testEpisodeLinksReturnThroughTheSeriesToTheWall() {
        continueAfterFailure = false
        let (app, status) = openFixtureCheck("验证返回路线", ready: "返回路线就绪", failed: "返回路线失败")
        print("Return routes evidence: " + status.label)
        XCTAssertTrue(status.label.hasPrefix("返回路线就绪 · 一致 6/6"), status.label)
        XCTAssertTrue(status.label.contains("回墙落点 160/160/160/160"), status.label)
        keep(app, "返回路线")
    }

    /// Shared bb5a900/2036607 (Codex): Emby's "hide episode spoilers" setting, read from its
    /// usersettings module, hides an unwatched episode's still, title and synopsis in the season
    /// grid and at the top of its page (its art never asked for), keeps its number, the whole
    /// season and the tracks, and follows the setting after a return and when it changes; a
    /// watched episode, the setting off and a server without the module show everything
    /// (Tests/fixtures/index.html, verifySpoilers).
    @MainActor func testEpisodeSpoilerSettingHidesOnlyUnwatched() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        let button = app.buttons["验证防剧透"]
        for _ in 0..<4 where !button.isHittable { app.webViews.firstMatch.swipeUp() }
        button.tap()
        func status(_ prefix: String) -> XCUIElement {
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", prefix, "防剧透失败")).firstMatch
        }
        for (n, name) in [(1, "防剧透-选集-开"), (2, "防剧透-单集-未看"), (3, "防剧透-单集-已看")] {
            let shown = status("防剧透 第\(n)步")
            XCTAssertTrue(shown.waitForExistence(timeout: 40), name + " · " + app.debugDescription)
            print("Spoiler step \(n): " + shown.label)
            XCTAssertFalse(shown.label.hasPrefix("防剧透失败"), shown.label)
            keep(app, name)
        }
        let done = status("防剧透就绪")
        XCTAssertTrue(done.waitForExistence(timeout: 40), app.debugDescription)
        print("Spoiler evidence: " + done.label)
        XCTAssertTrue(done.label.hasPrefix("防剧透就绪"), done.label)
        let hidden = "共28 未看隐藏 25/25 已看照常 3/3"
        for part in ["选集 开 " + hidden + " 标题一行 28/28 未看剧照请求 0", "返回后 " + hidden, "关 共28 未看隐藏 0/25 已看照常 3/3",
                     "再开 " + hidden + " 标题一行 28/28 未看剧照请求 0",
                     "单集 未看开 隐藏 标题 第 1 季 · 第 4 集 集号行 无 不显示 简介/横幅/剧照/顶图 剧照请求 0 选轨 3 项 主钮 有 顶距 "] {
            XCTAssertTrue(done.label.contains(part), part + " · " + done.label)
        }
        // On a phone the protected episode starts right below the bar (shared test: -1...16 px).
        let gap = done.label.range(of: "未看开 隐藏 标题 第 1 季 · 第 4 集 集号行 无 [^·]* 顶距 -?[0-9]+ · 再进入 隐藏", options: .regularExpression)
        XCTAssertNotNil(gap, done.label)
        if let gap, app.windows.firstMatch.frame.width < 600,
           let value = Int(done.label[gap].split(separator: " ").drop(while: { $0 != "顶距" }).dropFirst().first ?? "") {
            XCTAssertTrue((-1...16).contains(value), "顶距 \(value) · " + done.label)
        }
        for state in ["已看开", "未看无设置", "未看关"] {
            let pattern = "单集 " + state + " 显示 标题 灵魂长眠之地 集号行 第 1 季 · 第 4 集 不显示 [^·]*剧照请求 [1-9][0-9]* 选轨 3 项 主钮 有 顶距 -?[0-9]+ · 再进入 显示"
            XCTAssertNotNil(done.label.range(of: pattern, options: .regularExpression), state + " · " + done.label)
        }
    }

    /// Codex, Apple stage 4 supplement (task d): the app's 16 pt back strip
    /// lies over the web view's left edge (WebHost.swift). On the real home
    /// (Tests/fixtures/gallery.html), taps at screen coordinates on the left
    /// row arrow's own left edge and middle, a drag along the row, a swipe in
    /// from the left edge and a tap on the tab bar each do what they should,
    /// upright and, on a phone, on its side.
    @MainActor func testTheHomesArrowsAndTabsClearTheBackStrip() throws {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(base + "edge")
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("首页就绪"), status.label)
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in [(UIDeviceOrientation.portrait, "竖屏")] + (phone ? [(.landscapeLeft, "横屏")] : []) {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
            try edgeChecks(app, status, name)
        }
    }

    /// 7278ded: on a pale picture the home's text stays readable, and on a
    /// phone a short title's shade spans the hero with no hard edge on its
    /// right. The pictures are judged from the kept screenshots.
    @MainActor func testTheHomeOnAPalePictureWithAShortTitle() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(base + "edgebright")
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("首页就绪"), status.label)
        Thread.sleep(forTimeInterval: 2)
        print("Pale home: web view \(app.webViews.firstMatch.frame)")
        keep(app, "首页-亮图-短标题")
    }

    /// 3.3.7: from one library to another on a server that answers after 0.7 s. The row below keeps
    /// the works it has until the new ones are there and never stands empty, one looked at before
    /// comes back at once, and a touch screen reads nothing ahead. Tests/fixtures/gallery.html at
    /// /edgeswitch/.
    @MainActor func testTheHomesRowNeverStandsEmptyBetweenLibraries() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let entry = app.textFields["服务器地址"]; entry.tap(); entry.typeText(base + "edgeswitch")
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("首页就绪"), status.label)
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        // Longer than the pause after which a home with a mouse begins to read ahead.
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(field("悬停"), "false", status.label)
        XCTAssertEqual(field("文档位置"), "0", status.label)
        XCTAssertEqual(field("请求"), "zero×1 one×0 two×0", "触屏不预读：" + status.label)
        let web = app.webViews.firstMatch.frame
        func turn(_ id: String, _ count: Int) -> [Int] {
            let at = field("库位置").components(separatedBy: " | ").first { $0.hasPrefix(id + " ") }!.dropFirst(id.count + 1).split(separator: ",").compactMap { Double($0) }
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.minX + at[0], dy: web.minY + at[1])).tap()
            let done = NSPredicate { _, _ in field("切换").components(separatedBy: " | ").count == count && field("切换") != "无" }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: done, object: nil)], timeout: 10), .completed, status.label)
            let last = field("切换").components(separatedBy: " | ").last!
            XCTAssertTrue(last.hasPrefix(id + " "), last)
            print("Home turned: " + last + " · " + field("请求"))
            return last.split(whereSeparator: { !"0123456789".contains($0) }).compactMap { Int($0) }
        }
        // Each: how long until the new works were there, frames with an empty row, the fewest covers, frames looked at.
        for (n, id) in ["one", "two", "zero", "one"].enumerated() {
            let seen = turn(id, n + 1)
            XCTAssertEqual(seen.count, 4, status.label)
            XCTAssertEqual(seen[1], 0, "换到 \(id) 时那一排不能空：" + status.label)
            XCTAssertGreaterThanOrEqual(seen[2], 24, "新的到之前原来的作品都在：" + status.label)
            XCTAssertGreaterThan(seen[3], 40, "每一帧都看过：" + status.label)
            if n < 2 { XCTAssertGreaterThan(seen[0], 600, "没看过的要等服务器：" + status.label) }
            else { XCTAssertLessThan(seen[0], 450, "看过的马上换：" + status.label) }
            if n == 0 { keep(app, "首页-换到电影") }
        }
        XCTAssertEqual(field("请求"), "zero×1 one×1 two×1", "看过的一分钟内不再读：" + status.label)
    }

    /// 3.3.7 (c862e0d): a library whose works are still on their way is tapped, then the one
    /// before it again. The row was left dimmed and out of reach; it has to be bright, open its
    /// works, and stay as it is when the late answer comes. /edgeswitchslow/: that library
    /// answers after 12 s.
    @MainActor func testTheHomesRowWorksAgainAfterALookAtALibraryThatHasNotAnswered() {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let entry = app.textFields["服务器地址"]; entry.tap(); entry.typeText(base + "edgeswitchslow")
        tapOnceStill(app.buttons["连接服务器"])
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("首页就绪"), status.label)
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        func wait(_ what: String, _ seconds: TimeInterval, _ check: @escaping () -> Bool) {
            let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in check() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: seconds), .completed, what + "：" + status.label)
        }
        let web = app.webViews.firstMatch.frame
        func tap(_ point: Substring) {
            let at = point.split(separator: ",").compactMap { Double($0) }
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.minX + at[0], dy: web.minY + at[1])).tap()
        }
        func library(_ id: String) { tap(field("库位置").components(separatedBy: " | ").first { $0.hasPrefix(id + " ") }!.dropFirst(id.count + 1)) }
        XCTAssertEqual(field("那一排"), "zero 能点 亮度1.00", status.label)
        Thread.sleep(forTimeInterval: 1)
        library("two")
        wait("没回答的库：原来的一排先变暗等着", 6) { field("那一排").hasPrefix("zero 点不动") }
        keep(app, "首页-等没回答的库")
        library("zero")
        wait("点回看过的库：海报亮着，能点", 4) { field("那一排") == "zero 能点 亮度1.00" }
        XCTAssertEqual(field("答完"), "zero×1 one×0 two×0", "那时慢的库还没有回答：" + status.label)
        keep(app, "首页-点回看过的库")
        let cover = field("海报").components(separatedBy: " #")
        XCTAssertEqual(cover.count, 2, status.label)
        // The first tap chooses a cover, the next one opens it.
        for _ in 0..<2 where field("打开") == "无" { tap(Substring(cover[0])); Thread.sleep(forTimeInterval: 0.8) }
        wait("海报点得开", 4) { field("打开").components(separatedBy: ",").last == cover[1] }
        wait("慢的库后来回答了", 20) { field("答完").hasSuffix("two×1") }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(field("那一排"), "zero 能点 亮度1.00", "迟到的回答不改这一排：" + status.label)
        XCTAssertEqual(field("排头"), "zero", status.label)
        // And the library that was late is still there to be chosen.
        library("two")
        wait("再点慢的库，能换过去", 20) { field("那一排") == "two 能点 亮度1.00" && field("排头") == "two" }
    }

    /// 3.3.6 (Codex, stage 5): a finger drags the home's poster row both ways, at
    /// least half a card each, upright and lying down; a drag opens nothing, and
    /// the next tap after it still chooses a poster and a second one opens it. A
    /// plain overflow-x list beside it (the fixture's control) has to scroll too,
    /// or the simulator, not the home, is at fault. Tests/fixtures/gallery.html at
    /// /edgeprobe/. (On the iPad the row moved about 10 px and sprang back until
    /// ipadResponsive.css gave the home a compositing layer of its own.)
    @MainActor func testAFingerDragsTheHomesRowBothWays() throws {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let entry = app.textFields["服务器地址"]; entry.tap(); entry.typeText(base + "edgeprobe")
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("首页就绪"), status.label)
        defer { XCUIDevice.shared.orientation = .portrait }
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        func numbers(_ key: String) -> [Double] {
            field(key).split(whereSeparator: { !"-0123456789.".contains($0) }).compactMap { Double($0) }
        }
        func probe(_ key: String) -> Double {
            guard let range = field("探针").range(of: " " + key + "(-?[0-9]+)", options: .regularExpression) else { return .nan }
            return Double(field("探针")[range].dropFirst(key.count + 1)) ?? .nan
        }
        var outcome: [String] = []
        for (orientation, name) in [(UIDeviceOrientation.portrait, "竖屏"), (.landscapeLeft, "横屏")] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
            app.buttons["行居中"].tap(); Thread.sleep(forTimeInterval: 0.6)
            let openedBefore = field("打开")
            let web = app.webViews.firstMatch.frame, viewport = numbers("视口偏移"), origin = app.coordinate(withNormalizedOffset: .zero)
            let scale = viewport.count > 2 ? max(viewport[2], 0.01) : 1
            func point(_ x: Double, _ y: Double) -> XCUICoordinate {
                origin.withOffset(CGVector(dx: web.minX + (x - viewport[0]) * scale, dy: web.minY + (y - viewport[1]) * scale))
            }
            let pitch = numbers("行尺寸").count > 3 ? numbers("行尺寸")[3] : 0
            XCTAssertGreaterThan(pitch, 40, status.label)
            print("Drag \(name) setup: web view \(web) · " + status.label)
            // Each drag: where it starts, how far (the start's x minus where it ends), and what it has to move.
            func drag(_ what: String, from start: [Double], by distance: Double, least: Double) {
                point(start[0], start[1]).press(forDuration: 0.05, thenDragTo: point(start[0] - distance, start[1]), withVelocity: 600, thenHoldForDuration: 0.1)
                Thread.sleep(forTimeInterval: 1.4)
                let moved = probe("一秒") - probe("起点"), report = field("探针")
                outcome.append("\(name) \(what) 移\(moved.isFinite ? String(Int(moved)) : "?")：" + report)
                print("Drag " + outcome.last!)
                XCTAssertGreaterThanOrEqual(moved * (distance > 0 ? 1 : -1), least, "\(name) \(what) moves at least \(Int(least)) px: " + report)
                XCTAssertFalse(report.contains("click"), "\(name) \(what) is no tap: " + report)
            }
            let width = Double(web.width) / scale
            // The plain list first, then the row, so the tap below comes right after a drag of the row
            // (Codex, 344bd09).
            let control = numbers("对照")
            drag("对照-左拖", from: [width * 0.7, control[2]], by: width * 0.4, least: 65)
            drag("对照-右拖", from: [width * 0.3, control[2]], by: -width * 0.4, least: 65)
            drag("行-海报左拖", from: numbers("海报70"), by: width * 0.4, least: pitch / 2)
            drag("行-海报右拖", from: numbers("海报30"), by: -width * 0.4, least: pitch / 2)
            // (A title the tab bar lies over, a phone's lying down, is no place to start.)
            let bar = field("底栏").range(of: "(?<=^y)[0-9]+", options: .regularExpression).flatMap { Double(field("底栏")[$0]) }, title = numbers("标题70")
            if bar == nil || title[1] < bar! - 12 { drag("行-标题左拖", from: title, by: width * 0.4, least: pitch / 2) }
            else { outcome.append("\(name) 行-标题左拖 跳过：标题 y\(Int(title[1])) 在底栏 y\(Int(bar!)) 下") }
            XCTAssertEqual(field("打开"), openedBefore, "no drag opened a work: " + status.label)
            XCTAssertEqual(field("页面"), "#", status.label)
            // The next tap after a drag chooses the poster under it; a second tap opens it.
            // (Opening only records the work here; the page stays.)
            let chosen = Int(numbers("选中").first ?? -1)
            let target = Int(numbers("海报30").last ?? -1) != chosen ? numbers("海报30") : numbers("海报70"), index = Int(target.last ?? -1)
            XCTAssertNotEqual(chosen, index, status.label)
            if let bar, target[1] >= bar - 12 {
                outcome.append("\(name) 松手后点按 跳过：海报中心 y\(Int(target[1])) 在底栏 y\(Int(bar)) 下"); continue
            }
            point(target[0], target[1]).tap()
            XCTAssertTrue(waitFor(3) { Int(numbers("选中").first ?? -1) == index }, "the tap after a drag chooses the poster: " + status.label)
            XCTAssertEqual(field("打开"), openedBefore, "a first tap only chooses: " + status.label)
            // A second press, not a double tap: a moment after the first.
            let first = Date()
            Thread.sleep(forTimeInterval: 0.8)
            point(target[0], target[1]).tap()
            let gap = Date().timeIntervalSince(first)
            let opened = waitFor(3) { field("打开") != openedBefore }
            print("Drag \(name) second tap \(String(format: "%.2f", gap)) s after the first: " + field("探针") + " · 打开 " + field("打开"))
            XCTAssertTrue(opened, "and a second tap opens it: " + status.label)
            // Only the work chosen is added to what was opened.
            let work = field("选中作品")
            XCTAssertEqual(field("打开"), (openedBefore == "无" ? "" : openedBefore + ",") + work, "the second tap opens the work chosen, and only it: " + status.label)
            outcome.append("\(name) 松手后点按 选中#\(index)（\(work)）打开 " + field("打开"))
            keep(app, "横滑-" + name)
            // Noted, not asked: a second tap right after the first (as soon as the choice shows).
            if name == "竖屏" {
                let next = numbers("海报70"), quick = Int(next.last ?? -1), before = field("打开")
                point(next[0], next[1]).tap()
                let chose = waitFor(3) { Int(numbers("选中").first ?? -1) == quick }, at = Date()
                point(next[0], next[1]).tap()
                let gap = Date().timeIntervalSince(at)
                let quickOpened = waitFor(2) { field("打开") != before }
                print("Drag 竖屏 quick second tap (chosen \(chose), \(String(format: "%.2f", gap)) s): " + (quickOpened ? "opened" : "not opened") + " · " + field("探针"))
            }
        }
        print("Drag outcome:\n" + outcome.joined(separator: "\n"))
    }

    /// Codex, stage 5 (iPad 横滑): finger drags along the home's row and along a
    /// plain overflow-x list (Tests/fixtures/gallery.html at /edgeprobe/), from a
    /// poster and from a title, both ways, quick, slow and after a long press,
    /// with what the page saw of each touch. Prints its findings; run with
    /// EDGE_DRAG_PROBE (TEST_RUNNER_EDGE_DRAG_PROBE=1).
    @MainActor func testRowDragProbe() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EDGE_DRAG_PROBE"] != nil, "a probe: EDGE_DRAG_PROBE")
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(base + "edgeprobe")
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("首页就绪"), status.label)
        defer { XCUIDevice.shared.orientation = .portrait }
        for (orientation, name) in [(UIDeviceOrientation.portrait, "竖屏"), (.landscapeLeft, "横屏")] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
            func field(_ key: String) -> String {
                status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
            }
            func number(_ key: String, _ index: Int = 0) -> Double {
                let parts = field(key).split(whereSeparator: { !"-0123456789.".contains($0) }).compactMap { Double($0) }
                return parts.indices.contains(index) ? parts[index] : -1
            }
            let web = app.webViews.firstMatch.frame
            let offset = (x: number("视口偏移", 0), y: number("视口偏移", 1)), scale = max(number("视口偏移", 2), 0.01)
            // Page (layout viewport) to screen: the web view's corner, the visual viewport's offset and scale.
            let origin = app.coordinate(withNormalizedOffset: .zero)
            func point(_ x: Double, _ y: Double) -> XCUICoordinate {
                origin.withOffset(CGVector(dx: web.minX + (x - offset.x) * scale, dy: web.minY + (y - offset.y) * scale))
            }
            let width = Double(web.width) / scale
            print("Probe \(name) setup: web view \(web) · " + status.label)
            let poster = number("海报中线"), title = number("标题中线"), control = number("对照", 2)
            let drags: [(String, Double, Double, Double, TimeInterval, XCUIGestureVelocity, TimeInterval)] = [
                ("行-海报-左拖", poster, 0.7, 0.3, 0.05, 600, 0.1), ("行-海报-右拖", poster, 0.3, 0.7, 0.05, 600, 0.1),
                ("行-标题-左拖", title, 0.7, 0.3, 0.05, 600, 0.1), ("行-海报-快扫", poster, 0.7, 0.3, 0, 2500, 0),
                ("行-海报-长按后拖", poster, 0.7, 0.3, 0.8, 400, 0.1),
                ("对照-左拖", control, 0.7, 0.3, 0.05, 600, 0.1), ("对照-右拖", control, 0.3, 0.7, 0.05, 600, 0.1),
            ]
            var lines: [String] = []
            for (label, y, from, to, press, velocity, hold) in drags where y > 0 {
                point(width * from, y).press(forDuration: press, thenDragTo: point(width * to, y), withVelocity: velocity, thenHoldForDuration: hold)
                Thread.sleep(forTimeInterval: 1.4)
                lines.append(label + "：" + field("探针"))
            }
            // One page style at a time (the fixture's 下一种样式), the same left drag on a poster.
            if name == "竖屏" {
                let styles = app.buttons["下一种样式"]
                for _ in 0..<2 {
                    styles.tap(); Thread.sleep(forTimeInterval: 0.6)
                    for key in ["海报中线", "对照"] {
                        let y = key == "对照" ? number("对照", 2) : number(key)
                        guard y > 0 else { continue }
                        point(width * 0.7, y).press(forDuration: 0.05, thenDragTo: point(width * 0.3, y), withVelocity: 600, thenHoldForDuration: 0.1)
                        Thread.sleep(forTimeInterval: 1.4)
                        lines.append(field("探针样式") + " · " + key + "：" + field("探针"))
                    }
                }
                styles.tap()
            }
            print("Probe \(name) results:\n" + lines.joined(separator: "\n"))
            keep(app, "横滑探针-" + name)
        }
    }

    /// Codex, stage 5: the banner editor a long press on a library opens stays
    /// inside the safe area, its buttons too, upright and lying down; × closes it.
    /// Tests/fixtures/gallery.html at /edge/.
    @MainActor func testTheBannerEditorKeepsInsideTheSafeArea() throws {
        continueAfterFailure = false
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let entry = app.textFields["服务器地址"]; entry.tap(); entry.typeText(base + (ProcessInfo.processInfo.environment["BANNER_SELECT_FIX"] == nil ? "edgebanner" : "edgebannerfix"))
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        defer { XCUIDevice.shared.orientation = .portrait }
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        func value(_ key: String, _ name: String) -> Double {
            guard let range = field(key).range(of: "(?<=" + name + ")-?[0-9.]+", options: .regularExpression) else { return .nan }
            return Double(field(key)[range]) ?? .nan
        }
        func span(_ key: String, _ name: String) -> (Double, Double) {
            guard let range = field(key).range(of: "(?<=" + name + ")-?[0-9.]+--?[0-9.]+", options: .regularExpression) else { return (.nan, .nan) }
            let text = String(field(key)[range]), cut = text.dropFirst().firstIndex(of: "-")!
            return (Double(text[..<cut]) ?? .nan, Double(text[text.index(after: cut)...]) ?? .nan)
        }
        var outcome: [String] = []
        for (orientation, name) in [(UIDeviceOrientation.portrait, "竖屏"), (.landscapeLeft, "横屏")] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 1.5)
            let web = app.webViews.firstMatch.frame, origin = app.coordinate(withNormalizedOffset: .zero)
            // The second library brought to the middle (a phone lying down shows the row further down).
            func libraryAt() -> [Double] { field("库横幅").split(separator: ",").compactMap { Double($0) } }
            app.webViews.buttons["库居中"].tap()
            Thread.sleep(forTimeInterval: 0.8)
            let library = libraryAt()
            XCTAssertEqual(library.count, 2, status.label)
            let viewport = field("视口").split(separator: "x").compactMap { Double($0) }
            let top = Double(field("安全上")) ?? 0, bottom = value("安全区", "下"), left = value("安全区", "左"), right = value("安全区", "右")
            keep(app, "横幅编辑前-" + name)
            origin.withOffset(CGVector(dx: web.minX + library[0], dy: web.minY + library[1])).press(forDuration: 0.9)
            // Open, the editor is modal and the page around it (the status line too) is out of reach:
            // it is measured as the system sees it, in the web view's coordinates.
            let editor = app.webViews.otherElements.matching(NSPredicate(format: "label BEGINSWITH '更换'")).firstMatch
            guard editor.waitForExistence(timeout: 5) else {
                keep(app, "横幅编辑未见-" + name)
                print("Banner editor not seen, the web view: " + app.webViews.firstMatch.debugDescription)
                return XCTFail("\(name): a long press at \(library) opens the banner editor: " + status.label)
            }
            Thread.sleep(forTimeInterval: 0.6)
            // The finger still down when the editor opens under it: the system's own long press
            // can then select the editor's text and show its edit menu (stage 5, iPhone). Logged,
            // with a picture, for the shared page to decide; not this test's verdict.
            let menu = ["Copy", "拷贝", "Look Up", "查询"].contains { app.menuItems[$0].exists || app.buttons[$0].exists }
            func local(_ frame: CGRect) -> CGRect { frame.offsetBy(dx: -web.minX, dy: -web.minY) }
            let found = editor.buttons.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
            let box = local(editor.frame), buttons = found.map { local($0.frame) }
            let named = zip(found, buttons).map { "\($0.0.label)@x\(Int($0.1.minX))-\(Int($0.1.maxX)) y\(Int($0.1.minY))-\(Int($0.1.maxY))" }.joined(separator: " ")
            let low = buttons.map(\.maxY).max() ?? .nan
            let line = "\(name) 视口 \(viewport.map { Int($0) }) 安全区 上\(top) 下\(bottom) 左\(left) 右\(right) 编辑框 x\(Int(box.minX))-\(Int(box.maxX)) y\(Int(box.minY))-\(Int(box.maxY)) 按钮\(buttons.count)个 最低\(Int(low)) 按住处\(library.map { Int($0) }) 系统选字菜单\(menu ? "出现" : "无")"
            outcome.append(line); print("Banner editor " + line)
            keep(app, "横幅编辑-" + name)
            XCTAssertGreaterThanOrEqual(box.minY, top, line)
            XCTAssertLessThanOrEqual(box.maxY, viewport[1] - bottom, line)
            XCTAssertGreaterThanOrEqual(box.minX, left, line)
            XCTAssertLessThanOrEqual(box.maxX, viewport[0] - right, line)
            XCTAssertLessThanOrEqual(low, viewport[1] - bottom, "the buttons end above the home indicator: " + line)
            for button in buttons { XCTAssertTrue(button.minX >= left && button.maxX <= viewport[0] - right, line + " · " + named) }
            print("Banner editor buttons " + named)
            let close = editor.buttons["关闭"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 3) && close.isHittable, editor.debugDescription)
            // With the edit menu up, its selection handle can sit on × (iPhone): a tap on the
            // editor's empty foot clears the selection first.
            if menu { editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.985)).tap(); Thread.sleep(forTimeInterval: 0.6) }
            close.tap()
            XCTAssertTrue(waitFor(3) { !editor.exists }, "× closes it: " + app.webViews.firstMatch.debugDescription)
            XCTAssertTrue(status.waitForExistence(timeout: 3) && waitFor(3) { field("横幅编辑").hasPrefix("无") }, "× closes it")
        }
        print("Banner editor outcome:\n" + outcome.joined(separator: "\n"))
    }

    /// Codex, stage 5: frame times of the banner's crossfade in WebKit (下一部, three times,
    /// each measured for 1.2 s from the click). Simulator figures: relative, not a device's.
    @MainActor func testTheBannerCrossfadeFrameTimes() throws {
        let app = makeApplication(webRenderer: true); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        let base = URL(string: fixtureURL)!.deletingLastPathComponent().absoluteString
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let entry = app.textFields["服务器地址"]; entry.tap(); entry.typeText(base + "edgebanner")
        app.buttons["连接服务器"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "首页就绪", "首页失败")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), app.debugDescription)
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        let next = app.webViews.buttons["下一部"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        for round in 1...3 {
            next.tap()
            XCTAssertTrue(waitFor(4) { field("帧横幅").components(separatedBy: " | ").count >= round && !field("帧横幅").hasPrefix("无") }, status.label)
            Thread.sleep(forTimeInterval: 0.6)
        }
        print("Banner crossfade frames: " + field("帧横幅"))
        keep(app, "横幅淡切后")
        // The long home, scrolled down and back (Codex, 344bd09), from its left edge.
        let web = app.webViews.firstMatch
        for (round, (from, to)) in [(0.8, 0.2), (0.8, 0.2), (0.2, 0.8), (0.2, 0.8)].enumerated() {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: from)).press(forDuration: 0.02, thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: to)), withVelocity: 1500, thenHoldForDuration: 0)
            _ = waitFor(4) { field("帧滚动").components(separatedBy: " | ").count > round && !field("帧滚动").hasPrefix("无") }
            Thread.sleep(forTimeInterval: 0.3)
        }
        print("Home scroll frames: " + field("帧滚动"))
        XCTAssertFalse(field("帧滚动").hasPrefix("无"), status.label)
    }

    @MainActor private func edgeChecks(_ app: XCUIApplication, _ status: XCUIElement, _ name: String) throws {
        func field(_ key: String) -> String {
            status.label.components(separatedBy: " · ").first { $0.hasPrefix(key + " ") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
        }
        func numbers(_ key: String) -> [Double] {
            field(key).split(whereSeparator: { !"-0123456789.".contains($0) || $0 == "-" }).compactMap { Double($0) }
        }
        func settle(_ seconds: TimeInterval = 0.8) { Thread.sleep(forTimeInterval: seconds) }
        let web = app.webViews.firstMatch.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func point(_ x: Double, _ y: Double) -> XCUICoordinate { origin.withOffset(CGVector(dx: web.minX + x, dy: web.minY + y)) }
        let arrow = numbers("左箭头"), tabs = numbers("底栏"), safe = numbers("安全区"), viewport = numbers("视口")
        XCTAssertEqual(arrow.count, 4, status.label)
        // Clear of the 16 pt strip, and the full 44 pt.
        XCTAssertGreaterThanOrEqual(arrow[0], 16, status.label)
        XCTAssertGreaterThanOrEqual(arrow[1] - arrow[0], 44, status.label)
        // The tab bar's buttons stay above the home indicator.
        if tabs.count >= 3, safe.count == 3, viewport.count == 2 { XCTAssertLessThanOrEqual(tabs[2], viewport[1] - safe[2] + 0.5, status.label) }
        let (left, right, middle) = (arrow[0], arrow[1], (arrow[2] + arrow[3]) / 2)
        print("Edge \(name): web view \(web) · " + status.label)
        keep(app, "边缘-" + name + "-首页")
        var outcome: [String] = []
        // The arrow's own left edge (3 pt in), then its middle.
        for (label, x) in [("左缘", left + 3), ("中间", (left + right) / 2)] {
            let before = field("箭头点击")
            point(x, middle).tap(); settle()
            let landed = field("箭头点击") != before
            outcome.append("箭头\(label) x\(Int(web.minX + x)) " + (landed ? "命中" : "未命中"))
        }
        // A drag along the row scrolls it.
        let from = field("行位置")
        point(web.width * 0.7, middle).press(forDuration: 0.1, thenDragTo: point(web.width * 0.45, middle), withVelocity: 400, thenHoldForDuration: 0.2); settle(1.2)
        let moved = abs((Double(field("行位置")) ?? 0) - (Double(from) ?? 0))
        outcome.append("横向拖动 " + from + "→" + field("行位置") + "（" + field("拖动轨迹") + "）" + (moved > 60 ? "" : " 未拖动"))
        if ProcessInfo.processInfo.environment["EDGE_DRAG_PROBE"] != nil {
            for (label, drag) in [("快拖", { point(web.width * 0.7, middle).press(forDuration: 0, thenDragTo: point(web.width * 0.3, middle)) }),
                                  ("慢拖无停", { point(web.width * 0.7, middle).press(forDuration: 0.05, thenDragTo: point(web.width * 0.3, middle), withVelocity: 250, thenHoldForDuration: 0) }),
                                  ("列表左滑", { app.webViews.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.width * 0.6, dy: middle)).press(forDuration: 0.3, thenDragTo: point(web.width * 0.2, middle)) }),
                                  ("左缘内拖", { point(24, middle + 60).press(forDuration: 0.05, thenDragTo: point(web.width * 0.5, middle + 60), withVelocity: 400, thenHoldForDuration: 0.2) })] as [(String, () -> Void)] {
                let before = field("行位置"); drag(); settle(1.2)
                outcome.append(label + " " + before + "→" + field("行位置") + "（" + field("拖动轨迹") + "）")
            }
            app.buttons["关吸附"].tap(); settle(0.5)
            let before = field("行位置")
            point(web.width * 0.7, middle).press(forDuration: 0.05, thenDragTo: point(web.width * 0.3, middle), withVelocity: 300, thenHoldForDuration: 0.2); settle(1.2)
            outcome.append("关吸附后拖 " + before + "→" + field("行位置") + "（" + field("拖动轨迹") + "）")
            let page = field("页位置")
            point(web.width * 0.5, web.height * 0.8).press(forDuration: 0.05, thenDragTo: point(web.width * 0.5, web.height * 0.5), withVelocity: 400, thenHoldForDuration: 0.2); settle(1.2)
            outcome.append("竖向拖页 " + page + "→" + field("页位置"))
            point(web.width * 0.5, web.height * 0.5).press(forDuration: 0.05, thenDragTo: point(web.width * 0.5, web.height * 0.8), withVelocity: 400, thenHoldForDuration: 0.2); settle(1.2)
        }
        // A swipe in from the left edge goes back a page.
        app.buttons["进入下一层"].tap()
        XCTAssertTrue(waitFor { field("页面") == "#/deeper" }, status.label)
        point(3, web.height * 0.45).press(forDuration: 0.05, thenDragTo: point(180, web.height * 0.45)); settle(1.2)
        outcome.append("左缘返回 " + (field("页面") == "#/deeper" ? "未返回" : "返回到 " + field("页面")))
        // The tab bar, where a phone shows one.
        if tabs.count >= 2 {
            let before = field("底栏点击")
            point(web.width * 0.12, (tabs[0] + tabs[1]) / 2).tap(); settle()
            outcome.append("底栏 y\(Int(tabs[0]))-\(Int(tabs[1])) 钮底\(Int(tabs.count > 2 ? tabs[2] : 0)) 视口高\(Int(web.height)) " + (field("底栏点击") != before ? "点中" : "未点中"))
        } else { outcome.append("底栏 无") }
        print("Edge \(name) outcome: " + outcome.joined(separator: "；"))
        keep(app, "边缘-" + name + "-之后")
        XCTAssertFalse(outcome.contains { $0.contains("未命中") || $0.contains("未返回") || $0.contains("未点中") || $0.contains("未拖动") }, outcome.joined(separator: "；"))
    }

    @MainActor private func waitFor(_ timeout: TimeInterval = 5, _ check: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if check() { return true }; Thread.sleep(forTimeInterval: 0.2) }
        return check()
    }

    @MainActor func testSubtitleSettingsReachPlayerAndReset() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["验证字幕设置"].tap()
        let result = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "字幕设置校验通过", "字幕设置失败")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        XCTAssertEqual(result.label, "字幕设置校验通过")
    }
}


extension WebHostTests {
    @MainActor private func openGestureFixture() -> XCUIApplication {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        app.buttons["验证播放手势"].tap()
        XCTAssertTrue(app.buttons["锁定"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["playbackTime"].wait(for: \.label, toEqual: "0:00 / 0:12", timeout: 3))
        return app
    }
    @MainActor func testTouchLockRequiresLongPressToUnlock() {
        let app = openGestureFixture()
        app.buttons["锁定"].tap()
        let unlock = app.buttons["长按解除防误触锁"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 2), app.debugDescription)
        unlock.tap()
        XCTAssertTrue(unlock.exists, "短按不能解除防误触锁")
        let video = app.otherElements["playerVideo"]
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).doubleTap()
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).press(forDuration: 0.1, thenDragTo: video.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)))
        XCTAssertTrue(unlock.waitForNonExistence(timeout: 5), "锁定提示应自动隐藏，即使暂停也不能永久遮挡")
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(unlock.waitForExistence(timeout: 2), "锁定时轻点画面应唤回解锁按钮")
        unlock.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["锁定"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["playbackTime"].label, "0:00 / 0:12")
    }
    @MainActor func testHorizontalSeekAndBrightnessGestureFeedback() {
        let app = openGestureFixture()
        let video = app.otherElements["playerVideo"]
        XCTAssertTrue(video.exists)
        let row = emptyRow(app)
        let start = video.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: row))
        let end = video.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: row))
        start.press(forDuration: 0.1, thenDragTo: end)
        let position = app.staticTexts["playbackTime"]
        XCTAssertTrue(position.wait(for: \.label, toEqual: "0:02 / 0:12", timeout: 3) || position.label == "0:03 / 0:12", position.label)
        // Start above the transport row: on a portrait phone it sits near 40% of the height.
        let brightStart = video.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3))
        brightStart.press(forDuration: 0.1, thenDragTo: video.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.1)))
        XCTAssertTrue(app.staticTexts["playerGestureFeedback"].label.hasPrefix("亮度"))
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.buttons["验证播放手势"].exists)
    }
    /// 小窗播放 (issue #46): the window opens from its button, stays while another
    /// app is in front, and gives the picture back to the player.
    @MainActor func testPictureInPictureOpensAndReturnsToThePlayer() throws {
        let app = openGestureFixture()
        let enter = app.buttons["小窗播放"], back = app.buttons["回到播放器"]
        guard enter.waitForExistence(timeout: 3) else { throw XCTSkip("此模拟器不支持画中画") }
        enter.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 10), "小窗打开后播放界面应提示正在小窗播放")
        XCTAssertFalse(enter.exists, "小窗打开时不再显示小窗按钮")
        XCUIDevice.shared.press(.home)
        // XCTest reports an app with an open window as still in front.
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.springboard").icons.firstMatch.waitForExistence(timeout: 10), "回到主屏幕")
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(back.waitForExistence(timeout: 10), "自己打开的小窗，回到应用后仍保留")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10), "画面应回到播放器")
        XCTAssertEqual(app.staticTexts["playbackTime"].label, "0:00 / 0:12")
        app.buttons["播放"].tap()
        let moving = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != '0:00 / 0:12'"), object: app.staticTexts["playbackTime"])
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 5), .completed, "回到播放器后能继续播放")
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.buttons["验证播放手势"].waitForExistence(timeout: 5))
    }
    /// Between the top bar and the transport row, which is higher up on a landscape phone.
    @MainActor private func emptyRow(_ app: XCUIApplication) -> CGFloat { app.frame.height < 500 ? 0.24 : 0.32 }
    /// A phone plays in landscape and turns back afterwards; the button shows
    /// the video in portrait, which turning the phone does not change.
    @MainActor func testPhonePlaysInLandscapeAndTheButtonTurnsThePicture() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("只有手机自动横屏") }
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        let app = openGestureFixture(), rotate = app.buttons["player.rotate"]
        func landscape(_ expected: Bool, _ message: String) {
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (app.frame.width > app.frame.height) == expected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 5), .completed, message)
        }
        landscape(true, "手机上开始播放应自动横屏")
        XCTAssertEqual(rotate.label, "切换到竖屏")
        rotate.tap(); landscape(false, "按钮应切到竖屏")
        XCTAssertEqual(rotate.label, "切换到横屏")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5); landscape(false, "转动手机不切换横竖屏")
        XCUIDevice.shared.orientation = .portrait
        app.buttons["player.rotate"].tap(); landscape(true, "按钮应切回横屏")
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.buttons["验证播放手势"].waitForExistence(timeout: 5))
        landscape(false, "退出播放后恢复竖屏")
    }
    @MainActor func testStationaryHoldRestoresPlaybackSpeed() {
        let app = openGestureFixture()
        app.buttons["播放"].tap()
        let video = app.otherElements["playerVideo"]
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: emptyRow(app))).press(forDuration: 0.9)
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.staticTexts["长按倍速及恢复通过"].waitForExistence(timeout: 4))
    }
}

extension WebHostTests {
    @MainActor func testVideoTapAndDoubleTapControlPlayback() {
        let app = openGestureFixture()
        let point = app.otherElements["playerVideo"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        point.doubleTap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 2))
        point.doubleTap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 2))
        // The double tap's 播放／暂停 message leaves by itself within a second;
        // it used to stay until the next gesture.
        let message = app.staticTexts.matching(NSPredicate(format: "label == '播放' OR label == '暂停'")).firstMatch
        XCTAssertTrue(message.waitForNonExistence(timeout: 3), "The play/pause message must disappear")
        point.tap()
        XCTAssertTrue(app.buttons["锁定"].waitForNonExistence(timeout: 2))
        point.tap()
        XCTAssertTrue(app.buttons["锁定"].waitForExistence(timeout: 2))
    }
}

extension WebHostTests {
    @MainActor func testBundledArtSettingsDanmakuAndReturnTransition() {
        let app = makeApplication(); app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]; app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]; field.tap(); field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout: 20))
        for (button, result) in [("验证首页资源", "四张首页图片加载通过"), ("验证主设置画质", "主设置画质校验通过"), ("验证返回转场", "返回转场全分辨率与清理通过")] {
            app.buttons[button].tap()
            XCTAssertTrue(app.staticTexts[result].waitForExistence(timeout: 15), app.debugDescription)
        }
        app.buttons["验证弹幕"].tap()
        XCTAssertTrue(app.staticTexts["danmakuStatus"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["danmakuStatus"].wait(for: \.label, toEqual: "已载入 3 条弹幕", timeout: 15), app.debugDescription)
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "danmaku-rendered"; screenshot.lifetime = .keepAlways; add(screenshot)
        XCTAssertFalse(app.buttons["画质"].exists)
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.staticTexts["弹幕匹配开关与偏移通过"].waitForExistence(timeout: 10), app.debugDescription)
    }
}

extension WebHostTests {
    @MainActor func testSpacePausesAfterOSDAutoHideWithoutReloading() {
        let app=makeApplication();app.launchArguments=["--ui-testing","-TigerestPlaybackGesturesSeen","YES"];app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field=app.textFields["服务器地址"];field.tap();field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout:20))
        app.buttons["验证实体键盘"].tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout:8))
        XCTAssertTrue(app.buttons["暂停"].waitForNonExistence(timeout:6))
        app.typeKey(" ",modifierFlags:[])
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:2), "隐藏 OSD 后空格必须暂停")
        let position=app.staticTexts["playbackTime"].label
        XCTAssertFalse(position.hasPrefix("0:00 "));XCTAssertFalse(position.hasPrefix("0:02 "))
        app.buttons["弹幕"].tap()
        let search=app.textFields["搜索作品"];XCTAssertTrue(search.waitForExistence(timeout:3));search.tap();search.typeText("Blue Box")
        XCTAssertEqual(search.value as? String,"Blue Box","搜索框内空格必须作为文本输入")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:3))
        app.buttons["锁定"].tap()
        app.typeKey(" ",modifierFlags:[])
        let unlock=app.buttons["长按解除防误触锁"]
        XCTAssertTrue(unlock.waitForExistence(timeout:2));unlock.press(forDuration:0.8)
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:2),"锁定状态的空格不能改变播放")
        app.typeKey(" ",modifierFlags:[])
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout:2))
        app.buttons["退出播放"].tap()
        XCTAssertTrue(app.staticTexts["键盘播放次数 1"].waitForExistence(timeout:3), "空格不可穿透重新载入底层网页的剧集")
    }
}

extension WebHostTests {
    /// Real read-only GitHub check through WKWebView -> native bridge -> HTTP.
    @MainActor func testIPadUpdateEntryShowsPlatformStatusWithoutInstaller() {
        let app=makeApplication();app.launchArguments=["--ui-testing","-TigerestPlaybackGesturesSeen","YES"];app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field=app.textFields["服务器地址"];field.tap();field.typeText(fixtureURL)
        app.buttons["连接服务器"].tap()
        XCTAssertTrue(app.staticTexts["桥接校验通过"].waitForExistence(timeout:20))
        let entry=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@ OR label BEGINSWITH %@","客户端更新","客户端有新版本")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout:5),app.debugDescription);entry.tap()
        let result=app.staticTexts.matching(NSPredicate(format:"label == %@ OR label == %@ OR label == %@","iPad / iPhone 版本发布情况","发现新版本","检查完成")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout:35),app.debugDescription)
        XCTAssertTrue(app.buttons["查看发布说明"].exists)
        XCTAssertFalse(app.buttons["立即更新"].exists);XCTAssertFalse(app.buttons["安装更新"].exists)
        let capture=XCTAttachment(screenshot:app.screenshot());capture.name="ipad-update-status";capture.lifetime = .keepAlways;add(capture)
        app.buttons["关闭"].tap()
    }
}


extension WebHostTests {
    /// Opt-in integration coverage using an isolated instance or a dedicated
    /// remote test account; credentials are injected by the test runner.
    @MainActor func testIsolatedJellyfinLoginAndNativePlayback() throws {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["TIGEREST_JELLYFIN_URL"],
              let username = env["TIGEREST_JELLYFIN_USER"],
              let password = env["TIGEREST_JELLYFIN_PASSWORD"] else {
            throw XCTSkip("An isolated Jellyfin server and test account are required")
        }
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = makeApplication()
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"]
        app.launch()
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let server = app.textFields["服务器地址"]
        server.tap(); server.typeText(url)
        app.buttons["连接服务器"].tap()
        let user = app.webViews.textFields.firstMatch
        let manualLogin = app.webViews.buttons.matching(NSPredicate(format: "label == '手动登录' OR label == 'Manual Login' OR label == 'Manual login'")).firstMatch
        let loginReady = expectation(for: NSPredicate { _, _ in user.exists || manualLogin.exists }, evaluatedWith: nil)
        wait(for: [loginReady], timeout: 45)
        if !user.exists {
            // Device audits disable XCTest animation-idle waiting. The manual
            // button appears before its login page finishes sliding into place.
            Thread.sleep(forTimeInterval: 3)
            if !user.exists { manualLogin.tap() }
        }
        XCTAssertTrue(user.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3) // Allow the web login document to finish replacing its form.
        user.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        user.typeText(username)
        let secret = app.webViews.secureTextFields.firstMatch
        XCTAssertTrue(secret.exists)
        secret.tap(); secret.typeText(password + "\n")
        // Return submits the real web form once. A second tap while its
        // network login is pending can start another authentication request.
        if let libraryName = env["TIGEREST_JELLYFIN_TEST_LIBRARY_NAME"] {
            let library = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", libraryName)).firstMatch
            XCTAssertTrue(library.waitForExistence(timeout: 90))
            // Animation idle waiting is disabled only in the physical-device
            // harness; let the entrance settle before targeting a library.
            Thread.sleep(forTimeInterval: 3)
            library.tap()
        }
        let itemTitle = env["TIGEREST_JELLYFIN_TEST_ITEM_TITLE"] ?? "同名验收作品"
        let hero = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", itemTitle)).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 90), app.debugDescription)
        // An optional inspector on the isolated server measures the real WK
        // DOM and exercises visible navigation while XCTest rotates the device.
        if env["TIGEREST_WEB_LAYOUT_AUDIT"] == "1" {
            defer { XCUIDevice.shared.orientation = .portrait }
            for (orientation, marker) in [(UIDeviceOrientation.portrait, "layout-portrait-passed"), (.landscapeLeft, "layout-landscape-passed")] {
                XCUIDevice.shared.orientation = orientation
                XCTAssertTrue(app.staticTexts[marker].waitForExistence(timeout: 240), app.debugDescription)
                let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = marker; shot.lifetime = .keepAlways; add(shot)
            }
            // The navigation matrix changes the gallery selection. Its caller
            // can run native playback independently with a known media target.
            if env["TIGEREST_WEB_LAYOUT_AUDIT_ONLY"] == "1" { return }
        }
        Thread.sleep(forTimeInterval: 1) // Capture the settled entrance rather than an intermediate animation frame.
        let home = XCTAttachment(screenshot: app.screenshot()); home.name = "isolated-jellyfin-home"; home.lifetime = .keepAlways; add(home)
        XCTAssertTrue(hero.waitForExistence(timeout: 15), app.debugDescription)
        // Touching a small, unselected cover previews it first. The hero then
        // acquires that title and becomes the first matching button.
        let selectingCover = hero.frame.height < app.frame.height * 0.3
        let play = app.webViews.buttons.matching(NSPredicate(format: "label == 'Play' OR label == '播放' OR label == 'Resume' OR label == '继续播放'")).firstMatch
        hero.tap()
        if selectingCover {
            // Library cards open details directly; home rail cards preview the hero.
            let previewReady = expectation(for: NSPredicate { _, _ in play.exists || (hero.exists && hero.frame.height >= app.frame.height * 0.3) }, evaluatedWith: nil)
            wait(for: [previewReady], timeout: 10)
            if !play.exists { hero.tap() }
        }
        XCTAssertTrue(play.waitForExistence(timeout: 15), app.debugDescription)
        play.tap()
        let clock = app.staticTexts["playbackTime"]
        XCTAssertTrue(clock.waitForExistence(timeout: 20), app.debugDescription)
        func seconds() -> Int {
            let parts = clock.label.components(separatedBy: " / ")[0].split(separator: ":").compactMap { Int($0) }
            return parts.reduce(0) { $0 * 60 + $1 }
        }
        let video = app.otherElements["playerVideo"]
        func pausePlayback() {
            let pause = app.buttons["pause.fill"]
            if !pause.isHittable { video.tap() }
            XCTAssertTrue(pause.waitForExistence(timeout: 3))
            pause.tap()
            XCTAssertTrue(app.buttons["play.fill"].waitForExistence(timeout: 5))
        }
        pausePlayback()
        let first = seconds()
        app.buttons["play.fill"].tap()
        Thread.sleep(forTimeInterval: 4)
        pausePlayback()
        let paused = seconds()
        XCTAssertGreaterThanOrEqual(paused, first + 2)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertLessThanOrEqual(abs(seconds() - paused), 1)
        if env["TIGEREST_JELLYFIN_TEST_ITEM_TITLE"] != nil {
            app.buttons["goforward.10"].tap()
            let sought = NSPredicate { _, _ in seconds() >= paused + 9 }
            let seek = expectation(for: sought, evaluatedWith: nil)
            wait(for: [seek], timeout: 15)
        }
        let frame = XCTAttachment(screenshot: app.screenshot()); frame.name = "isolated-jellyfin-native-frame"; frame.lifetime = .keepAlways; add(frame)
        app.buttons["退出播放"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
    }
}
