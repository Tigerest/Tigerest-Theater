import XCTest

/// The anime wall (native/animeWall.js) in the app's own web view, on the page
/// of Tests/fixtures/wall.html around the shared test's made-up Emby: the wall
/// opens from the app's own copies of the scripts, a phone has the filters in
/// a sheet that stands on the bottom edge, a tap opens the work, a finger held
/// on a work (and an iPad pointer's secondary click) opens Emby's menu for it,
/// the schedule opens, and the web view keeps the index between launches and
/// drops it when the user signs out.
final class AnimeWallTests: XCTestCase {
    /// What the page's line at the top says of itself.
    private struct Status {
        var text = ""
        var cards = 0, complete = false, columns = 0
        var sheetOpen = false, railTop = 0, railBottom = 0
        var width = 0, height = 0
        /// What the wall keeps clear at the bottom, what the system says lies over that edge (env),
        /// where the wall's root ends and where its info strip does.
        var clear = -1, system = 0, rootBottom = 0, stripBottom = 0
        var keptAtLoad = -1, kept = -1, wholeReads = 0
        var page = "", strip = "", played = 0
        /// Requests for a context menu the page saw, how often the wall asked Emby for its menu, and whether that is open.
        var asked = 0, menus = 0, menuOpen = false
        /// The work the last menu was for, and where the last request was: on a poster or a line of the wall or not, and at which place of the page.
        var menuWork = "", askedOnWork = false, askedAt = CGPoint(x: -1, y: -1)
        /// Where the last press landed in the page, and whether a click came of it.
        var touched = ""
        /// What holds the keyboard focus, and whether it is drawn.
        var focus = "", focusRing = false

        init(_ text: String) {
            self.text = text
            func numbers(_ pattern: String) -> [Int] {
                guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return [] }
                return (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).flatMap { Int(text[$0]) } }
            }
            func word(_ pattern: String) -> String {
                guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                      let range = Range(match.range(at: 1), in: text) else { return "" }
                return String(text[range])
            }
            cards = numbers("墙 (\\d+) 部").first ?? 0; complete = text.contains("部 读完")
            columns = numbers("· (\\d+) 列").first ?? 0
            sheetOpen = text.contains("面板 展开")
            let rail = numbers("面板 \\S+ (-?\\d+)-(-?\\d+)/(\\d+)")
            if rail.count == 3 { railTop = rail[0]; railBottom = rail[1] }
            let window = numbers("窗 (\\d+)x(\\d+)")
            if window.count == 2 { width = window[0]; height = window[1] }
            clear = numbers("留边 (\\d+)/").first ?? -1; system = numbers("留边 [^/]+/(\\d+)").first ?? 0
            rootBottom = numbers("根 (\\d+)").first ?? 0; stripBottom = numbers("条 (\\d+)").first ?? 0
            keptAtLoad = numbers("开页记录 (\\d+)").first ?? -1; kept = numbers("现有 (\\d+)").first ?? -1
            wholeReads = numbers("整库读取 (\\d+)").first ?? 0
            page = word("页 (\\S+)"); strip = word("资料条 (.+?) · 播放"); played = numbers("播放 (\\d+)").first ?? 0
            let menu = numbers("菜单 (\\d+)/(\\d+)")
            if menu.count == 2 { asked = menu[0]; menus = menu[1] }
            menuOpen = text.contains(" 开 ")
            menuWork = word("菜单 \\d+/\\d+ \\S+ (\\S+) \\[")
            askedOnWork = text.contains(" 卡@")
            let place = numbers("卡@(-?\\d+),(-?\\d+)\\]")
            if place.count == 2 { askedAt = CGPoint(x: place[0], y: place[1]) }
            focus = word("焦点 (\\S+)"); focusRing = text.contains(" 有框 ·")
            touched = word("点 (.+)$")
        }
    }

    @MainActor private var wallURL: String {
        let fixture = ProcessInfo.processInfo.environment["TIGEREST_FIXTURE_URL"] ?? "http://127.0.0.1:18768/sub/"
        return URL(string: fixture)!.deletingLastPathComponent().absoluteString + "wall"
    }
    @MainActor private func launch(keepProfile: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["TIGEREST_WEB_FIXTURE"] = "1"
        app.launchArguments = ["--ui-testing", "-TigerestPlaybackGesturesSeen", "YES"] + (keepProfile ? ["--ui-testing-keep-profile"] : [])
        app.launch()
        return app
    }
    @MainActor private func connect(_ app: XCUIApplication) {
        app.buttons["连接自建 Emby / Jellyfin 服务器"].tap()
        let field = app.textFields["服务器地址"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText(wallURL)
        app.buttons["连接服务器"].tap()
    }
    @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
        _ = app
    }
    @MainActor private func status(_ app: XCUIApplication) -> Status {
        let line = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '墙 '")).firstMatch
        return Status(line.exists ? line.label : "")
    }
    /// The page's line, once it says what is waited for.
    @MainActor @discardableResult private func wait(_ app: XCUIApplication, _ what: String, timeout: TimeInterval = 40, until done: (Status) -> Bool) -> Status {
        let end = Date().addingTimeInterval(timeout)
        var last = status(app)
        while !done(last), Date() < end {
            Thread.sleep(forTimeInterval: 0.3)
            last = status(app)
        }
        XCTAssertTrue(done(last), what + "\n" + last.text)
        return last
    }
    @MainActor private func open(_ app: XCUIApplication, library: String) -> Status {
        wait(app, "The fixture page is up and the two settings are on", timeout: 60) { $0.text.hasPrefix("墙 未打开") }
        app.webViews.buttons[library].tap()
        return wait(app, "The library was read") { $0.complete && $0.columns > 0 }
    }

    /// 3.3.6 (shared e22c7e6): opened by a tap, the filter panel holds the focus
    /// itself and × has no ring; closed, it gives the focus back to 全部筛选.
    /// iPad. (From a keyboard × takes the focus with its ring; that the simulator
    /// cannot show here: the keys reach the web view only while a text field has
    /// the focus. Tab from the search box moves once, to the order list, whose
    /// system picker then takes the keys, or back to 返回, and goes no further.)
    @MainActor func testATappedFilterPanelHoldsTheFocusAndGivesItBack() throws {
        let app = launch(); connect(app)
        let opened = open(app, library: "打开剧集库")
        guard opened.width >= 700 else { throw XCTSkip("The phone's panel is the edge test's") }
        let web = app.webViews.firstMatch
        let entry = web.descendants(matching: .any).matching(NSPredicate(format: "label == '全部筛选'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), web.debugDescription)
        let panel = app.webViews.otherElements.matching(NSPredicate(format: "label BEGINSWITH '筛选番剧'")).firstMatch
        entry.tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 5), web.debugDescription)
        Thread.sleep(forTimeInterval: 0.6)
        keep(app, "anime-wall-ipad-filters-tapped")
        app.webViews.buttons["关闭筛选"].firstMatch.tap()
        let closed = wait(app, "× closes the panel and 全部筛选 has the focus again") { $0.page == "wall" && $0.focus == "全部筛选" }
        XCTAssertEqual(closed.cards, opened.cards)
        Thread.sleep(forTimeInterval: 0.4)
        keep(app, "anime-wall-ipad-filters-closed")
        // (Shared 40e2124: a tap gives it back with focusVisible: false; Esc or a key, with the ring.)
        XCTAssertFalse(closed.focusRing, "a tap gives the focus back without a ring: " + closed.text)
    }

    /// A phone's wall is two or three posters wide with no filter rail: 筛选
    /// opens the whole filter panel (3.3.6), inside the screen and clear of the
    /// home indicator, and closing it leaves the wall as it was.
    @MainActor func testTheWallOpensAndThePhonesFiltersKeepClearOfTheEdges() throws {
        let app = launch(); connect(app)
        let opened = open(app, library: "打开剧集库")
        XCTAssertGreaterThan(opened.cards, 10)
        XCTAssertEqual(opened.page, "wall")
        XCTAssertEqual(opened.rootBottom, opened.height, "the wall reaches the bottom of the web view")
        // The web view reaches the bottom edge of the screen; the wall keeps clear of what the system has lying over it.
        XCTAssertEqual(opened.clear, opened.system, "the wall keeps clear of the home indicator: " + opened.text)
        // (The strip slides in from below when the wall opens.)
        wait(app, "The info strip ends above the home indicator", timeout: 10) { $0.stripBottom == $0.height - $0.system }
        keep(app, "anime-wall-opened")

        let narrow = opened.width < 700
        if narrow {
            XCTAssertTrue((2...3).contains(opened.columns), opened.text)
            XCTAssertFalse(opened.sheetOpen)
            XCTAssertEqual(opened.railBottom, 0, "no filter rail on a phone: " + opened.text)
            let filter = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '筛选'")).firstMatch
            XCTAssertTrue(filter.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
            filter.tap()
            // The panel is modal: the page around it, its line too, is out of reach
            // while it is open, so the panel itself is measured.
            let panel = app.webViews.otherElements.matching(NSPredicate(format: "label BEGINSWITH '筛选番剧'")).firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
            Thread.sleep(forTimeInterval: 0.6)
            let web = app.webViews.firstMatch.frame, box = panel.frame
            XCTAssertGreaterThan(box.minY, web.minY, "the panel is inside the web view: \(box) in \(web)")
            XCTAssertLessThanOrEqual(box.maxY, web.maxY - CGFloat(opened.system) + 1, "and ends above the home indicator: \(box) in \(web), \(opened.system)")
            XCTAssertGreaterThan(box.height, web.height / 2, "\(box)")
            keep(app, "anime-wall-sheet-open")
            // The button that closes the panel says how many works the filters leave.
            let done = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '查看 '")).firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            done.tap()
            let lowered = wait(app, "The panel closes") { $0.page == "wall" && $0.cards > 0 }
            XCTAssertEqual(lowered.cards, opened.cards)
            Thread.sleep(forTimeInterval: 0.6)
            keep(app, "anime-wall-sheet-closed")
            XCTAssertFalse(lowered.focusRing, "closed by a tap, nothing has a ring: " + lowered.text)
            // Opened again and closed with ×: 筛选 has the focus back, without a ring (shared 40e2124).
            filter.tap()
            XCTAssertTrue(panel.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
            Thread.sleep(forTimeInterval: 0.6)
            app.webViews.buttons["关闭筛选"].firstMatch.tap()
            let crossed = wait(app, "× closes the panel and 筛选 has the focus again") { $0.page == "wall" && $0.focus.hasPrefix("筛选") }
            Thread.sleep(forTimeInterval: 0.4)
            keep(app, "anime-wall-sheet-closed-by-cross")
            XCTAssertFalse(crossed.focusRing, "a tap gives the focus back without a ring: " + crossed.text)
        } else {
            // An iPad held upright has room for the filters and three posters; lying down, for more.
            XCTAssertGreaterThanOrEqual(opened.columns, opened.width > 1100 ? 4 : 3, opened.text)
            XCTAssertLessThan(opened.railTop, opened.height, "a wide window has the filters beside the wall")
            XCTAssertLessThanOrEqual(opened.railBottom, opened.height - opened.system, "and they end above the home indicator: " + opened.text)
        }

        // A tap on a poster opens the work (the script chooses the card and opens it in one go), and going back gives the wall as it was.
        // (Once the cards have been dealt: what a tap does while they still come in is testATapDuringTheEntranceIsNotLost's.)
        Thread.sleep(forTimeInterval: 2)
        let cards = app.webViews.links
        XCTAssertGreaterThan(cards.count, 3, app.webViews.firstMatch.debugDescription)
        cards.element(boundBy: 2).tap()
        wait(app, "A tap opens the work") { $0.page == "/item" }
        // (The poster flies to its place on the work's page first.)
        Thread.sleep(forTimeInterval: 1.5)
        keep(app, "anime-wall-tapped")
        let back = app.webViews.buttons["返回"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        back.tap()
        let returned = wait(app, "Back on the wall") { $0.page == "wall" && $0.columns > 0 }
        XCTAssertEqual(returned.cards, opened.cards)
        XCTAssertEqual(returned.wholeReads, opened.wholeReads, "coming back reads nothing of the library whole again: " + returned.text)
    }

    /// The first work of the wall that is on the screen and is not the one the info strip already shows.
    @MainActor private func work(_ app: XCUIApplication, from first: Int = 1) -> XCUIElement {
        let links = app.webViews.links, shown = status(app).strip
        for index in first..<min(links.count, first + 8) {
            let one = links.element(boundBy: index)
            if one.isHittable, shown.isEmpty || !one.label.contains(shown) { return one }
        }
        return links.element(boundBy: first)
    }
    /// Where an element is in the page: the page counts from the web view's corner, the test from the screen's.
    @MainActor private func place(_ app: XCUIApplication, of element: XCUIElement) -> CGRect {
        let web = app.webViews.firstMatch.frame
        return element.frame.offsetBy(dx: -web.minX, dy: -web.minY).insetBy(dx: -2, dy: -2)
    }
    /// A finger rests on a work until Emby's menu is open, and what the page says of it then:
    /// asked for once, for the work under the finger, at the finger, with nothing opened by the lifting.
    @MainActor private func hold(_ app: XCUIApplication, on element: XCUIElement, _ name: String, menus: Int) -> Status {
        let frame = place(app, of: element)
        element.press(forDuration: 1.0)
        wait(app, "Emby's menu is open for " + name, timeout: 15) { $0.menus == menus && $0.menuOpen }
        // What the lifting of the finger might do has been done by now.
        Thread.sleep(forTimeInterval: 1.2)
        keep(app, "anime-wall-held-" + name)
        let held = status(app)
        XCTAssertEqual(held.menus, menus, "Emby is asked for its menu once: " + held.text)
        XCTAssertTrue(held.menuOpen, "lifting the finger does not close the menu: " + held.text)
        XCTAssertTrue(held.askedOnWork, "the request names a work: " + held.text)
        XCTAssertTrue(frame.contains(held.askedAt), "at the finger, \(frame): " + held.text)
        XCTAssertFalse(held.menuWork.isEmpty || held.menuWork == "—", held.text)
        XCTAssertFalse(held.touched.hasSuffix("点到"), "no click came of the lifting: " + held.text)
        // The system's own menu for a picture stays away.
        for item in ["Save to Photos", "存储到照片", "Copy", "拷贝"] { XCTAssertFalse(app.buttons[item].exists, "the system's own menu is up: " + item) }
        return held
    }
    @MainActor private func closeMenu(_ app: XCUIApplication) {
        let close = app.webViews.buttons["关闭菜单"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        close.tap()
        wait(app, "The menu is closed", timeout: 8) { !$0.menuOpen }
    }

    /// Emby's own menu for a work (3.3.1) opens when the wall hears a request for
    /// a context menu on it. This web view makes none of a finger held still (it
    /// showed the system's own menu for the picture instead), so the app's script
    /// does (Resources/ipadResponsive.js): the menu is asked for once, for the
    /// work under the finger, the wall is still there when the finger lifts, and
    /// with the menu closed a tap opens the work as before.
    @MainActor func testAFingerHeldOnAPosterOpensEmbysMenuForThatWork() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "打开剧集库")
        Thread.sleep(forTimeInterval: 2)
        let card = work(app, from: 2)
        XCTAssertTrue(card.exists, app.webViews.firstMatch.debugDescription)
        let title = card.label

        let held = hold(app, on: card, "poster", menus: 1)
        XCTAssertEqual(held.page, "wall", "the work is not opened: " + held.text)
        XCTAssertTrue(title.contains(held.strip), "the wall chose the work under the finger (\(title)): " + held.text)
        XCTAssertEqual(held.asked, 1, "one request reached the page: " + held.text)

        closeMenu(app)
        XCTAssertEqual(status(app).page, "wall")
        card.tap()
        let opened = wait(app, "With the menu closed a tap opens the work as before") { $0.page == "/item" }
        XCTAssertEqual(opened.menus, 1, "and a tap asks for no menu: " + opened.text)
    }

    /// A finger that moves is scrolling the wall and asks for nothing, however
    /// long it is down; the wall has scrolled, and no work was opened by it.
    @MainActor func testAFingerThatMovesScrollsTheWallAndAsksForNoMenu() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "打开剧集库")
        Thread.sleep(forTimeInterval: 2)
        let card = app.webViews.links.element(boundBy: 2)
        XCTAssertTrue(card.exists, app.webViews.firstMatch.debugDescription)
        let before = card.frame
        let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        from.press(forDuration: 0.15, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -220)), withVelocity: .slow, thenHoldForDuration: 0.9)
        Thread.sleep(forTimeInterval: 1.2)
        let moved = status(app)
        keep(app, "anime-wall-dragged")
        XCTAssertEqual(moved.asked, 0, "no request for a menu: " + moved.text)
        XCTAssertEqual(moved.menus, 0, moved.text)
        XCTAssertEqual(moved.page, "wall", "and no work opened: " + moved.text)
        XCTAssertNotEqual(card.frame.minY, before.minY, "the wall scrolled under the finger")
    }

    /// The lines of the list and the entries of the schedule have the menu too,
    /// and a filter has none.
    @MainActor func testAFingerHeldOnAListLineAndOnAScheduleEntryOpensTheMenuAndAFilterHasNone() throws {
        let app = launch(); connect(app)
        let opened = open(app, library: "打开剧集库")
        Thread.sleep(forTimeInterval: 2)
        let list = app.webViews.buttons["列表"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        list.tap()
        Thread.sleep(forTimeInterval: 1.5)
        let line = work(app, from: 2)
        XCTAssertTrue(line.exists, app.webViews.firstMatch.debugDescription)
        let title = line.label
        let onLine = hold(app, on: line, "list-line", menus: 1)
        XCTAssertEqual(onLine.page, "wall", onLine.text)
        XCTAssertTrue(title.contains(onLine.strip), "the wall chose the line under the finger (\(title)): " + onLine.text)
        closeMenu(app)

        // A filter is no work: a finger held on one asks Emby for nothing. (On a phone the filters are in the sheet.)
        if opened.width < 700 {
            app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '筛选'")).firstMatch.tap()
            XCTAssertTrue(app.webViews.buttons["关闭筛选"].firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
        }
        // (In the panel a filter is a switch to the system, on the rail a button.)
        let filter = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "(elementType == %d OR elementType == %d) AND label BEGINSWITH '看完'",
                                                                                     XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.switch.rawValue)).firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        filter.press(forDuration: 1.0)
        Thread.sleep(forTimeInterval: 1.2)
        if opened.width < 700 {
            // The panel is modal: the page's line is read once it is closed.
            let close = app.webViews.buttons["关闭筛选"].firstMatch
            if close.waitForExistence(timeout: 5) { close.tap() }
            wait(app, "The panel closes") { $0.page == "wall" && $0.cards > 0 }
        }
        let onFilter = status(app)
        XCTAssertEqual(onFilter.menus, 1, "no menu for a filter: " + onFilter.text)
        XCTAssertFalse(onFilter.menuOpen, onFilter.text)
        XCTAssertEqual(onFilter.page, "wall", onFilter.text)

        let link = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '时间表'")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        link.tap()
        wait(app, "The schedule is shown") { $0.page == "schedule" }
        Thread.sleep(forTimeInterval: 1.5)
        let entry = work(app, from: 0)
        XCTAssertTrue(entry.exists && entry.isHittable, app.webViews.firstMatch.debugDescription)
        let frame = place(app, of: entry)
        entry.press(forDuration: 1.0)
        wait(app, "Emby's menu is open for an entry of the schedule", timeout: 15) { $0.menus == 2 && $0.menuOpen }
        Thread.sleep(forTimeInterval: 1.2)
        keep(app, "anime-wall-held-schedule-entry")
        let after = status(app)
        XCTAssertTrue(after.menuOpen, "lifting the finger does not close the menu: " + after.text)
        XCTAssertEqual(after.page, "schedule", "and opens no work: " + after.text)
        XCTAssertTrue(frame.contains(after.askedAt), "at the finger, \(frame): " + after.text)
        XCTAssertFalse(after.touched.hasSuffix("点到"), "no click came of the lifting: " + after.text)
        closeMenu(app)
    }

    /// A pointer on an iPad (a mouse or a trackpad): its secondary click on a
    /// work opens Emby's menu for it. The web view's own event names the document
    /// and no place; the app's script gives it the pointer's. (XCUITest's
    /// rightClick() in the simulator, not a hand on a trackpad.)
    @MainActor func testAPointersSecondaryClickOpensEmbysMenuOnAnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "a pointer's secondary click is an iPad's")
        let app = launch(); connect(app)
        _ = open(app, library: "打开剧集库")
        Thread.sleep(forTimeInterval: 2)
        let card = work(app, from: 2)
        XCTAssertTrue(card.exists, app.webViews.firstMatch.debugDescription)
        let title = card.label, frame = place(app, of: card)
        card.rightClick()
        wait(app, "Emby's menu is open for the work under the pointer", timeout: 15) { $0.menus == 1 && $0.menuOpen }
        Thread.sleep(forTimeInterval: 1.2)
        keep(app, "anime-wall-secondary-click")
        let after = status(app)
        XCTAssertTrue(after.menuOpen, after.text)
        XCTAssertEqual(after.page, "wall", "the work is not opened: " + after.text)
        XCTAssertTrue(title.contains(after.strip), "the wall chose the work under the pointer (\(title)): " + after.text)
        XCTAssertTrue(after.askedOnWork && frame.contains(after.askedAt), "at the pointer, \(frame): " + after.text)
        for item in ["Save to Photos", "存储到照片", "Copy", "拷贝"] { XCTAssertFalse(app.buttons[item].exists, "the system's own menu is up: " + item) }
        closeMenu(app)
        card.tap()
        wait(app, "With the menu closed a tap opens the work as before") { $0.page == "/item" }
    }

    /// The table of the week opens from the wall and gives the wall back.
    @MainActor func testTheScheduleOpensFromTheWallAndReturns() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "打开剧集库")
        let link = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '时间表'")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10), app.webViews.firstMatch.debugDescription)
        link.tap()
        wait(app, "The schedule is shown") { $0.page == "schedule" }
        Thread.sleep(forTimeInterval: 0.8)
        keep(app, "anime-wall-schedule")
        // On a phone the days are side by side, one to a swipe.
        Thread.sleep(forTimeInterval: 1)
        app.webViews.firstMatch.swipeLeft()
        Thread.sleep(forTimeInterval: 0.8)
        keep(app, "anime-wall-schedule-swiped")
        XCTAssertEqual(status(app).page, "schedule", "a swipe across the days does not leave the table")
        // The first tap after a swipe counts like any other (a page script that took the swipe for a
        // mouse drag used to swallow the click that followed it).
        let back = app.webViews.buttons["回海报墙"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        wait(app, "The tap after a swipe goes back to the wall", timeout: 8) { $0.page == "wall" }
    }

    /// 3.5.1: at the end of a season nearly all of it has finished. What has no day this week is behind two buttons under
    /// the days, folded at first and one open at a time; open, its works leave the days room, scroll by themselves and open,
    /// and the page is as it was afterwards. Upright and on its side; a phone on its side has no room for more than a row.
    @MainActor func testWhatHasFinishedIsBehindAButtonUnderTheDays() throws {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(); connect(app)
        wait(app, "The fixture page is up and the two settings are on", timeout: 60) { $0.text.hasPrefix("墙 未打开") }
        app.webViews.buttons["季末"].tap()
        XCTAssertTrue(app.webViews.buttons["季末 好了"].waitForExistence(timeout: 5))
        _ = open(app, library: "打开剧集库")
        app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '时间表'")).firstMatch.tap()
        wait(app, "The schedule is shown") { $0.page == "schedule" }
        // (A button that stays pressed is a switch to the system.)
        let everything = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "(elementType == %d OR elementType == %d) AND label BEGINSWITH '展示全部'",
                                                                                         XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.switch.rawValue)).firstMatch
        XCTAssertTrue(everything.waitForExistence(timeout: 15), app.webViews.firstMatch.debugDescription)
        everything.tap()

        /// The buttons' heights, the days' height, how much of the works is seen and how much there is.
        func measure(_ text: String) -> (buttons: [Int], week: Int, seen: Int, all: Int, gap: Int)? {
            guard let match = try? NSRegularExpression(pattern: "表 钮 ([0-9+]*) 周 (\\d+) 架 (\\d+)/(\\d+) 距条 (-?\\d+)").firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            let parts = (1...5).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
            return (parts[0].split(separator: "+").compactMap { Int($0) }, Int(parts[1])!, Int(parts[2])!, Int(parts[3])!, Int(parts[4])!)
        }
        func fold(_ name: String) -> XCUIElement { app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch }
        let ended = fold("这一季已经播完"), later = fold("还没开播")
        wait(app, "Two buttons, both folded", timeout: 15) { measure($0.text).map { $0.buttons.count == 2 && $0.seen == 0 } ?? false }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(ended.isHittable && later.isHittable, status(app).text)
        let count = Int(ended.label.filter { $0.isASCII && $0.isNumber }) ?? 0
        XCTAssertGreaterThanOrEqual(count, 30, ended.label)

        func look(_ shot: String) throws {
            let folded = try XCTUnwrap(measure(status(app).text))
            keep(app, "时间表-\(shot)-收起")
            ended.tap()
            let open = wait(app, "Its works are shown", timeout: 8) { (measure($0.text)?.seen ?? 0) > 0 }
            Thread.sleep(forTimeInterval: 0.8)
            keep(app, "时间表-\(shot)-已播完")
            let now = try XCTUnwrap(measure(open.text))
            print("Schedule evidence \(shot) 窗 \(open.width)x\(open.height) 钮 \(now.buttons) 周 \(folded.week) → \(now.week) 架 \(now.seen)/\(now.all) 距条 \(now.gap)")
            XCTAssertGreaterThanOrEqual(now.buttons.min() ?? 0, 36, "a finger's height: " + open.text)
            XCTAssertGreaterThanOrEqual(now.week, pad || open.width < open.height ? 200 : 100, "the days are still there: " + open.text)
            XCTAssertGreaterThanOrEqual(now.gap, 0, "nothing under the info strip or below the page: " + open.text)
            XCTAssertTrue(ended.isHittable && later.isHittable, open.text)
            later.tap()
            wait(app, "The other's works in its place", timeout: 8) { measure($0.text).map { $0.seen > 0 && $0.all < now.all } ?? false }
            Thread.sleep(forTimeInterval: 0.5)
            keep(app, "时间表-\(shot)-还没开播")
            later.tap()
            wait(app, "Pressed again it folds", timeout: 8) { measure($0.text)?.seen == 0 }
        }
        try look("竖屏")
        XCUIDevice.shared.orientation = .landscapeLeft
        wait(app, "The page turned", timeout: 10) { $0.width > $0.height }
        Thread.sleep(forTimeInterval: 1)
        try look("横屏")
        if !pad {
            XCUIDevice.shared.orientation = .portrait
            wait(app, "The page turned back", timeout: 10) { $0.width < $0.height }
            Thread.sleep(forTimeInterval: 1)
        }

        // The works behind the button scroll by themselves, and one of the library opens.
        ended.tap()
        wait(app, "Its works are shown", timeout: 8) { (measure($0.text)?.seen ?? 0) > 0 }
        let work = app.webViews.links.matching(NSPredicate(format: "label CONTAINS '旅猫'")).firstMatch
        for _ in 0..<12 where !(work.exists && work.isHittable) {
            let from = ended.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 150))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -110)))
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(work.exists && work.isHittable, "a finger reaches it: " + status(app).text)
        keep(app, "时间表-滚到片库里的")
        XCTAssertTrue(work.label.contains("播完") && work.label.contains("集没看"), work.label)
        work.tap()
        wait(app, "The work opens", timeout: 10) { $0.page == "/item" }
        app.webViews.buttons["返回"].firstMatch.tap()
        wait(app, "Back on the schedule with the button still open", timeout: 10) { $0.page == "schedule" && (measure($0.text)?.seen ?? 0) > 0 }
        keep(app, "时间表-从作品回来")
    }

    /// The system's Back (a swipe from the left edge of the web view) inside the
    /// wall, as on Android (3.3.6): it first leaves the full filters without
    /// applying what was ticked, then the schedule for the wall, and only then the page.
    @MainActor func testSystemBackLeavesTheFiltersThenTheScheduleFirst() throws {
        let app = launch(); connect(app)
        let before = open(app, library: "打开剧集库")
        func swipeBack() {
            let web = app.webViews.firstMatch.frame
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.minX + 4, dy: web.midY))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 320, dy: 0)))
        }
        // 全部筛选 on the rail opens the whole panel; a phone has no rail and its 筛选 opens it.
        // (aria-haspopup makes 全部筛选 a pop-up button, not a plain one, to the system.)
        let all = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label == '全部筛选'")).firstMatch
        if all.waitForExistence(timeout: 3) && all.isHittable { all.tap() }
        else { app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '筛选'")).firstMatch.tap() }
        let apply = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '查看 '")).firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        let unchosen = apply.label
        // Tick an option of the first group (a switch to the system: "在追 9"), and do not apply it.
        let options = app.webViews.switches.matching(NSPredicate(format: "label MATCHES %@", ".* [0-9]+$"))
            .allElementsBoundByIndex.filter { $0.isHittable }
        for option in options.prefix(6) where apply.label == unchosen { option.tap(); Thread.sleep(forTimeInterval: 0.3) }
        let ticked = apply.label
        XCTAssertNotEqual(ticked, unchosen, "an option was ticked: " + app.webViews.firstMatch.debugDescription)
        keep(app, "anime-wall-filters-draft")
        swipeBack()
        let closed = wait(app, "Back closed the filters and left the wall as it was", timeout: 8) { !apply.exists && $0.page == "wall" }
        XCTAssertEqual(closed.cards, before.cards, "nothing ticked was applied (\(unchosen) → \(ticked))")

        let link = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '时间表'")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        wait(app, "The schedule is shown") { $0.page == "schedule" }
        Thread.sleep(forTimeInterval: 0.8)
        swipeBack()
        let back = wait(app, "The first Back returns to the wall", timeout: 8) { $0.page == "wall" }
        XCTAssertEqual(back.cards, before.cards)
    }

    /// The entrance of a page never holds a tap back: the way out of the
    /// schedule works from the moment it is shown.
    @MainActor func testATapDuringTheEntranceIsNotLost() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "打开剧集库")
        Thread.sleep(forTimeInterval: 2.5)
        app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '时间表'")).firstMatch.tap()
        wait(app, "The schedule is shown", timeout: 8) { $0.page == "schedule" }
        app.webViews.buttons["回海报墙"].firstMatch.tap()
        wait(app, "A tap while the schedule is still coming in goes back to the wall", timeout: 5) { $0.page == "wall" }
    }

    /// A film library has a wall too, and no schedule.
    @MainActor func testAFilmLibraryHasAWallAndNoSchedule() throws {
        let app = launch(); connect(app)
        let opened = open(app, library: "打开电影库")
        XCTAssertGreaterThan(opened.cards, 0)
        XCTAssertFalse(app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '时间表'")).firstMatch.exists)
        keep(app, "anime-wall-films")
    }

    /// What the wall read is in the web view's IndexedDB (tigerest-anime-index):
    /// after the app was closed it is there before anything is asked, and the
    /// wall opens from it without reading the library again.
    @MainActor func testTheIndexIsKeptByTheWebViewBetweenLaunches() throws {
        let app = launch(); connect(app)
        let first = open(app, library: "打开剧集库")
        XCTAssertEqual(first.keptAtLoad, 0, "a new profile has kept nothing: " + first.text)
        XCTAssertGreaterThan(first.wholeReads, 0, "the first visit reads the library")
        // The library's rows and the backend's answers: both are written before the app goes.
        let stored = wait(app, "The index is written to the device") { $0.kept >= 2 }
        Thread.sleep(forTimeInterval: 1)

        app.terminate()
        let again = launch(keepProfile: true)
        let waiting = wait(again, "The page is up again", timeout: 60) { $0.text.hasPrefix("墙 未打开") }
        XCTAssertEqual(waiting.keptAtLoad, stored.kept, "kept across the launch: " + waiting.text)
        again.webViews.buttons["打开剧集库"].tap()
        let reopened = wait(again, "The wall opens from what was kept") { $0.complete && $0.columns > 0 }
        XCTAssertEqual(reopened.cards, first.cards)
        XCTAssertEqual(reopened.wholeReads, 0, "nothing of the library is read whole again: " + reopened.text)
        keep(again, "anime-wall-reopened")
    }

    /// Signing out takes what the wall kept of that user off the device.
    @MainActor func testSigningOutDropsWhatWasKept() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "打开剧集库")
        wait(app, "The index is written to the device") { $0.kept >= 2 }
        let back = app.webViews.buttons["返回"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        back.tap()
        wait(app, "Home again, with the index still kept") { $0.text.hasPrefix("墙 未打开") && $0.kept >= 2 }
        app.webViews.buttons["退出登录"].tap()
        let gone = wait(app, "Nothing of the user is kept") { $0.kept == 0 }
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(status(app).kept, 0, "and nothing is written back afterwards: " + gone.text)
    }

    /// Shared e791381 on the real wall, with the app's page changes: the poster flies between the wall and
    /// a work, and the pages of one work dissolve into each other (shared 5723d1e). A work opened from a filtered,
    /// scrolled wall, an episode reached by its card, the show's title link back to the work and Back
    /// to the wall; then the resume link, the next episode (it takes the place of the first) and the
    /// system's Back twice; then the resume link, the show's title and the system's Back. Each Back
    /// lands on the page below, and the wall comes back as it was left.
    @MainActor func testEpisodeLinksFromTheWallReturnThroughTheShowToTheWall() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "动效打开剧集库")
        func line() -> String { status(app).text }
        func value(_ name: String) -> String {
            let text = line()
            guard let match = try? NSRegularExpression(pattern: name + " (\\S+)").firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return "" }
            return String(text[range])
        }
        // Every step below is one transition, a flight or a dissolve. The route can reach its page a moment before it
        // starts (忙 still 0), so a step is over when its transition has been counted as well, not on the route alone.
        var awaited = 0
        func settled(_ what: String, timeout: TimeInterval = 10, _ done: @escaping (String) -> Bool) {
            awaited += 1
            let end = Date().addingTimeInterval(timeout)
            func over() -> Bool { (Int(value("共")) ?? -1) >= awaited && value("忙") == "0" && done(value("栈")) }
            while !over(), Date() < end { Thread.sleep(forTimeInterval: 0.3) }
            if over() { return }
            // Late: what the page shows, then whether the transition ends at all within 30 s more.
            let late = line()
            keep(app, "回墙-超时-" + what)
            let more = Date().addingTimeInterval(30)
            while !over(), Date() < more { Thread.sleep(forTimeInterval: 0.5) }
            XCTFail(what + " (not within \(Int(timeout)) s)\n" + late + "\nafter 30 s more: " + line())
        }
        func flights() -> [String] { value("飞").split(separator: ",").map(String.init) }
        func flown() -> Int { Int(value("共")) ?? -1 }
        // A route's transitions: the poster out, a plain dissolve for each step among the work's own pages, the poster back.
        func route(_ what: String, dissolves: Int) {
            let last = Array(flights().suffix(dissolves + 2)), text = what + ": " + line()
            XCTAssertEqual(last.count, dissolves + 2, text)
            XCTAssertTrue(last.first?.hasPrefix("poster") == true && last.last?.hasPrefix("poster:") == true, text)
            XCTAssertEqual(Array(last.dropFirst().dropLast()), Array(repeating: "dissolve:-", count: dissolves), text)
        }
        // A poster on the screen that is not the work the strip shows, and whether it stands wholly inside the band
        // the wall leaves alone when it brings a card back into view (区 on the line). A card outside it is brought
        // in by design (animeWall's setFocus), so the wall then moves and the card must be in view.
        func poster() -> (XCUIElement, Bool) {
            let shownWork = status(app).strip, frame = app.webViews.firstMatch.frame, links = app.webViews.links
            let band = value("区").split(separator: "-").compactMap { Double($0) }
            XCTAssertEqual(band.count, 2, line())
            let top = frame.minY + (band.first ?? 120) + 4, bottom = frame.minY + (band.last ?? frame.height - 40) - 30
            var seen: XCUIElement?
            for index in 0..<min(links.count, 40) {
                let one = links.element(boundBy: index)
                guard one.isHittable, one.frame.minY > frame.minY + 60, one.frame.maxY < frame.maxY - 20, shownWork.isEmpty || !one.label.contains(shownWork) else { continue }
                if one.frame.minY >= top, one.frame.maxY <= bottom { return (one, true) }
                if seen == nil { seen = one }
            }
            return (seen ?? work(app), false)
        }
        // Back on the wall: as it was left when the card stood in the band; else the card was brought into view.
        func wallKept(_ name: String, _ inBand: Bool, _ what: String) {
            let now = line()
            XCTAssertEqual(status(app).strip, name, "the strip shows the work that was opened: " + now)
            if inBand {
                XCTAssertLessThanOrEqual(abs((Int(value("滚")) ?? -99) - (Int(scrolled) ?? 0)), 1, what + ": the wall is where it was left: " + now)
            } else {
                let card = app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
                XCTAssertTrue(card.isHittable, what + ": the work's card was brought into view: " + now)
            }
        }
        func swipeBack() {
            let web = app.webViews.firstMatch.frame
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.minX + 4, dy: web.midY))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 320, dy: 0)))
        }
        XCTAssertTrue(line().contains(" 动效 栈 首>墙 "), line())

        // A filter applied (全部筛选 beside a wide wall, 筛选 on a phone) and the wall scrolled.
        let all = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label == '全部筛选'")).firstMatch
        if all.waitForExistence(timeout: 3) && all.isHittable { all.tap() }
        else { app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '筛选'")).firstMatch.tap() }
        let apply = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '查看 '")).firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        let unchosen = apply.label
        let count = { (one: XCUIElement) in Int(one.label.split(separator: " ").last ?? "") ?? 0 }
        let options = app.webViews.switches.matching(NSPredicate(format: "label MATCHES %@", ".* [0-9]+$"))
            .allElementsBoundByIndex.filter { $0.isHittable }.sorted { count($0) > count($1) }
        for option in options.prefix(8) where apply.label == unchosen { option.tap(); Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertNotEqual(apply.label, unchosen, "an option was ticked")
        apply.tap()
        let applyEnd = Date().addingTimeInterval(6)
        while apply.exists, Date() < applyEnd { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertFalse(apply.exists, "the filters closed: " + line())
        Thread.sleep(forTimeInterval: 1)
        let shown = value("显示")
        XCTAssertGreaterThan(Int(shown) ?? 0, 3, line())
        let web = app.webViews.firstMatch.frame
        let low = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.midX + web.width * 0.15, dy: web.minY + web.height * 0.75))
        low.press(forDuration: 0.05, thenDragTo: low.withOffset(CGVector(dx: 0, dy: -web.height * 0.3)))
        Thread.sleep(forTimeInterval: 1.5)
        let scrolled = value("滚")
        XCTAssertGreaterThan(Int(scrolled) ?? 0, 0, "the wall scrolled: " + line())
        keep(app, "回墙-出发的墙")
        let wallAt = line()

        // 1. A poster, the work's episode card, the show's title link, 返回.
        let before = flown()
        awaited = before
        let (firstCard, firstInBand) = poster()
        firstCard.tap()
        settled("A tap on a poster opens the work") { $0.hasPrefix("首>墙>S") && $0.split(separator: ">").count == 3 }
        let show = value("栈"), firstName = status(app).strip
        XCTAssertEqual(flown(), before + 1, line())
        // (A wide window's detail script may let the flight in give way to a plain change of page, 退 on the line.)
        XCTAssertTrue(flights().last?.hasPrefix("poster") == true, "a poster flight to the work: " + line())
        keep(app, "回墙-番剧页")
        let episodeCard = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '集卡 '")).firstMatch
        XCTAssertTrue(episodeCard.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        episodeCard.tap()
        settled("The episode card opens the episode") { $0.hasPrefix(show + ">E") }
        keep(app, "回墙-集卡进单集")
        let title = app.webViews.links.matching(NSPredicate(format: "label BEGINSWITH '剧名 '")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        title.tap()
        settled("The show's title goes back to the work, not to a new page of it") { $0 == show }
        let back = app.webViews.buttons["返回"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        settled("返回 reaches the wall") { $0 == "首>墙" }
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(flown(), before + 4, "a flight out, a dissolve into the episode, one back to the work, a flight back to the wall: " + line())
        route("route 1", dissolves: 2)
        keep(app, "回墙-路线一回到墙")
        let first = line()
        XCTAssertTrue(flights().last?.hasPrefix("poster:") == true, "the poster flew back to the wall: " + first)
        XCTAssertLessThan(Double(flights().last?.split(separator: ":").last ?? "") ?? 99, 3, "it lands on its card: " + first)
        XCTAssertEqual(value("显示"), shown, "the filter holds: " + first)
        wallKept(firstName, firstInBand, "route 1")
        XCTAssertTrue(first.contains("面板 收起"), first)
        let scrolledAgain = value("滚")

        // 2. A poster, the resume link, the next episode (in the first one's place), the system's Back twice.
        let again = flown()
        let (secondCard, secondInBand) = poster()
        secondCard.tap()
        settled("A tap on a poster opens the work") { $0.hasPrefix("首>墙>S") && $0.split(separator: ">").count == 3 }
        let other = value("栈"), secondName = status(app).strip
        XCTAssertNotEqual(other, show, "another work")
        let resume = app.webViews.links.matching(NSPredicate(format: "label BEGINSWITH '续看 '")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        resume.tap()
        settled("The resume link opens the episode") { $0.hasPrefix(other + ">E") }
        let episodeA = value("栈")
        let next = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '下一集 '")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        next.tap()
        settled("The next episode takes the first one's place") { $0.hasPrefix(other + ">E") && $0 != episodeA }
        keep(app, "回墙-同剧下一集")
        Thread.sleep(forTimeInterval: 0.6)
        swipeBack()
        settled("The first Back reaches the work") { $0 == other }
        Thread.sleep(forTimeInterval: 0.6)
        swipeBack()
        settled("The second Back reaches the wall") { $0 == "首>墙" }
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(flown(), again + 5, "out, into the episode, to the next one, back to the work, back to the wall: " + line())
        route("route 2", dissolves: 3)
        keep(app, "回墙-路线二回到墙")
        let second = line()
        XCTAssertTrue(flights().last?.hasPrefix("poster:") == true, "the poster flew back to the wall: " + second)
        XCTAssertLessThan(Double(flights().last?.split(separator: ":").last ?? "") ?? 99, 3, "it lands on its card: " + second)
        XCTAssertEqual(value("显示"), shown, "the filter holds: " + second)
        XCTAssertEqual(status(app).strip, secondName, "the strip shows the work that was opened: " + second)
        if secondInBand { XCTAssertLessThanOrEqual(abs((Int(value("滚")) ?? -99) - (Int(scrolledAgain) ?? 0)), 1, "route 2: the wall is where it was left: " + second) }
        else { XCTAssertTrue(app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", secondName)).firstMatch.isHittable, "route 2: the work's card was brought into view: " + second) }
        let scrolledThird = value("滚")

        // 3. (Codex, f92214f review: the iPad's first screen) a poster, the resume link, the show's title, the system's Back.
        let third = flown()
        let (thirdCard, thirdInBand) = poster()
        thirdCard.tap()
        settled("A tap on a poster opens the work") { $0.hasPrefix("首>墙>S") && $0.split(separator: ">").count == 3 }
        let work3 = value("栈"), thirdName = status(app).strip
        let resume3 = app.webViews.links.matching(NSPredicate(format: "label BEGINSWITH '续看 '")).firstMatch
        XCTAssertTrue(resume3.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        resume3.tap()
        settled("The resume link opens the episode") { $0.hasPrefix(work3 + ">E") }
        keep(app, "回墙-续看进单集")
        let title3 = app.webViews.links.matching(NSPredicate(format: "label BEGINSWITH '剧名 '")).firstMatch
        XCTAssertTrue(title3.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        title3.tap()
        settled("The show's title goes back to the work") { $0 == work3 }
        Thread.sleep(forTimeInterval: 0.6)
        swipeBack()
        settled("Back reaches the wall") { $0 == "首>墙" }
        Thread.sleep(forTimeInterval: 0.5)
        keep(app, "回墙-路线三回到墙")
        let last3 = line()
        XCTAssertEqual(flown(), third + 4, "out, into the episode, back to the work, back to the wall: " + last3)
        route("route 3", dissolves: 2)
        XCTAssertTrue(flights().last?.hasPrefix("poster:") == true, "the poster flew back to the wall: " + last3)
        XCTAssertLessThan(Double(flights().last?.split(separator: ":").last ?? "") ?? 99, 3, "it lands on its card: " + last3)
        XCTAssertEqual(value("显示"), shown, "the filter holds: " + last3)
        XCTAssertEqual(status(app).strip, thirdName, "the strip shows the work that was opened: " + last3)
        if thirdInBand { XCTAssertLessThanOrEqual(abs((Int(value("滚")) ?? -99) - (Int(scrolledThird) ?? 0)), 1, "route 3: the wall is where it was left: " + last3) }
        else { XCTAssertTrue(app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", thirdName)).firstMatch.isHittable, "route 3: the work's card was brought into view: " + last3) }
        print("Wall return bands: route 1 " + (firstInBand ? "in" : "outside") + ", route 2 " + (secondInBand ? "in" : "outside") + ", route 3 " + (thirdInBand ? "in" : "outside"))
        print("Wall return evidence: 出发 " + wallAt + " ‖ 路线一 " + first + " ‖ 路线二 " + second + " ‖ 路线三 " + last3)
    }

    /// 3.3.6 (shared 1938811): on an iPad held upright the filters leave the info strip little width, and its two buttons
    /// keep their words, their padding and their place for a short label (1001 星海旅团, 继续看 第 8 集) and a season's
    /// (花城物语, 继续看 第 2 季 第 12 集: the fixture's 长文案). Before, the last letter was cut off. Upright, then on its
    /// side; then a tap near the long label's last letter plays, and 详情 opens the work and 返回 comes back to the wall
    /// where it was. A phone's strip has no buttons.
    @MainActor func testTheInfoStripKeepsBothButtonsReadableOnAnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "a phone's info strip has no buttons")
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(); connect(app)
        wait(app, "The fixture page is up and the two settings are on", timeout: 60) { $0.text.hasPrefix("墙 未打开") }
        app.webViews.buttons["长文案"].tap()
        _ = open(app, library: "动效打开剧集库")
        func value(_ pattern: String, in text: String) -> String {
            guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return "" }
            return String(text[range])
        }
        func still(_ what: String, _ route: @escaping (String) -> Bool) -> Status {
            Thread.sleep(forTimeInterval: 0.4)
            return wait(app, what, timeout: 12) { route(value("栈 (\\S+)", in: $0.text)) && value("忙 (\\S+)", in: $0.text) == "0" }
        }
        // The work under a finger, opened and left: the strip then shows it, the wall stands where it stood.
        func visit(_ name: String) {
            let card = app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5) && card.isHittable, name + " is on the wall: " + status(app).text)
            let before = value("滚 (-?\\d+)", in: status(app).text)
            card.tap()
            _ = still(name + " opens") { $0.hasPrefix("首>墙>S") }
            app.webViews.buttons["返回"].firstMatch.tap()
            let back = still("返回 reaches the wall") { $0 == "首>墙" }
            XCTAssertEqual(back.strip, name, back.text)
            XCTAssertEqual(value("滚 (-?\\d+)", in: back.text), before, "the wall stands where it stood: " + back.text)
        }
        func check(_ label: String, _ shot: String) {
            let now = wait(app, "The strip's button says " + label, timeout: 8) { $0.text.contains("条钮 [" + label + "]") }
            Thread.sleep(forTimeInterval: 0.6)
            let line = value("(条钮 .+?) · ", in: status(app).text)
            print("Info strip evidence " + shot + " 窗 \(now.width)x\(now.height): " + line)
            keep(app, "信息条-" + shot)
            XCTAssertTrue(line.contains("毛病 无"), line)
            // eb4dcb1: the long label no longer costs the left column a letter (1200人评 for 1200人评分).
            XCTAssertTrue(line.hasSuffix("评分 完整 标题 完整"), line)
            let rooms = line.components(separatedBy: "] ").dropFirst().map { $0.components(separatedBy: " ")[0].components(separatedBy: "/").compactMap(Double.init) }
            XCTAssertEqual(rooms.count, 2, "继续看 and 详情: " + line)
            for room in rooms { XCTAssertTrue(room.count == 2 && room[0] >= 8 && room[1] >= 8, "the words keep their padding: " + line) }
            let resume = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch, details = app.webViews.buttons["详情"].firstMatch
            XCTAssertTrue(resume.isHittable && details.isHittable, line)
        }
        let short = "继续看 第 8 集", long = "继续看 第 2 季 第 12 集"
        visit("星海旅团"); check(short, "竖屏-第8集")
        visit("花城物语"); check(long, "竖屏-第2季第12集")
        XCUIDevice.shared.orientation = .landscapeLeft
        wait(app, "The page turned", timeout: 10) { $0.width > $0.height }
        check(long, "横屏-第2季第12集")
        XCUIDevice.shared.orientation = .portrait
        wait(app, "The page turned back", timeout: 10) { $0.width < $0.height }
        check(long, "竖屏-转回")
        let played = status(app).played, resume = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", long)).firstMatch
        resume.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -14, dy: 0)).tap()
        wait(app, "A tap on the label's last letter plays", timeout: 8) { $0.played == played + 1 }
        app.webViews.buttons["详情"].firstMatch.tap()
        _ = still("详情 opens the work") { $0.hasPrefix("首>墙>S") }
        keep(app, "信息条-详情打开的番剧")
        app.webViews.buttons["返回"].firstMatch.tap()
        let last = still("返回 reaches the wall") { $0 == "首>墙" }
        XCTAssertEqual(last.strip, "花城物语", last.text)
        check(long, "竖屏-详情返回")
    }

    /// 3.3.6: Back from an episode dissolves into its work and gives the taps back, so 返回 reaches the wall straight
    /// away, whether or not the work shows the episode's card (shared 5723d1e; before f8e8558 a work without it held
    /// the taps off for 2.4 s). On the fixture 1001 星海旅团's resume link opens S1E8 and its work page draws only
    /// S1E1 and S1E2 (as a work showing its comments or another season has none): A, the show's title from that
    /// episode; B, the next episode in its place, then the system's Back. C, 1030 光梦第5话: its resume episode has
    /// its card on the work, and Back is the same dissolve.
    @MainActor func testBackFromAnEpisodeWithNoCardOnItsWorkGivesTheTapsBackAtOnce() throws {
        let app = launch(); connect(app)
        _ = open(app, library: "动效打开剧集库")
        func line() -> String { status(app).text }
        func value(_ name: String) -> String {
            let text = line()
            guard let match = try? NSRegularExpression(pattern: name + " (\\S+)").firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return "" }
            return String(text[range])
        }
        func flown() -> Int { Int(value("共")) ?? -1 }
        func lastFlight() -> String { value("飞").split(separator: ",").last.map(String.init) ?? "" }
        func landing() -> Double { Double(lastFlight().split(separator: ":").last ?? "") ?? 99 }
        /// Until this step's transition is counted and over and the route is where it should be; how long that took, as the test sees it.
        func settled(_ what: String, after count: Int, timeout: TimeInterval = 10, _ done: (String) -> Bool) -> TimeInterval {
            let start = Date(), end = start.addingTimeInterval(timeout)
            while Date() < end {
                if flown() > count, value("忙") == "0", done(value("栈")) { return Date().timeIntervalSince(start) }
                Thread.sleep(forTimeInterval: 0.05)
            }
            keep(app, "无集卡-超时-" + what)
            XCTFail(what + " (not within \(Int(timeout)) s): " + line())
            return timeout
        }
        func swipeBack() {
            let web = app.webViews.firstMatch.frame
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.minX + 4, dy: web.midY))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 320, dy: 0)))
        }
        // The work's poster, the wall moved by a finger until it is in view.
        func openWork(_ name: String) -> String {
            let card = app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            let web = app.webViews.firstMatch.frame
            let low = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: web.midX + web.width * 0.15, dy: web.minY + web.height * 0.7))
            for turn in 0..<16 where !(card.exists && card.isHittable && card.frame.minY > web.minY + 80 && card.frame.maxY < web.maxY - 60) {
                let up = turn < 8
                low.press(forDuration: 0.05, thenDragTo: low.withOffset(CGVector(dx: 0, dy: (up ? -1 : 1) * web.height * 0.25)))
                Thread.sleep(forTimeInterval: 0.8)
            }
            XCTAssertTrue(card.isHittable, name + " is on the wall: " + line())
            let count = flown()
            card.tap()
            _ = settled("A tap on " + name + " opens the work", after: count) { $0.hasPrefix("首>墙>S") && $0.split(separator: ">").count == 3 }
            return value("栈")
        }
        func tapLink(_ prefix: String) {
            let link = app.webViews.links.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
            link.tap()
        }
        /// Back from the episode to the work (by `how`), then 返回 with no pause: a dissolve that needed no way out and
        /// soon gave the taps back (挡, timed by the page; and the step as the test sees it), then the poster's flight.
        func back(_ label: String, work: String, _ how: () -> Void) {
            // A moment on the episode first, as a person takes.
            Thread.sleep(forTimeInterval: 1.5)
            let count = flown()
            how()
            let seen = settled(label + ": back to the work", after: count) { $0 == work }
            Thread.sleep(forTimeInterval: 0.4)
            let fallback = value("因"), held = Int(value("挡").replacingOccurrences(of: "ms", with: "")) ?? -1, change = lastFlight(), there = line()
            keep(app, "无集卡-" + label + "-番剧")
            XCTAssertEqual(change, "dissolve:-", label + ": the episode dissolves into its work: " + there)
            XCTAssertEqual(fallback, "无", label + ": and needs no way out: " + there)
            XCTAssertTrue(held >= 0 && held < 1000, label + ": the taps come back within a second: " + there)
            XCTAssertLessThan(seen, 2.5, label + ": " + there)
            let returned = app.webViews.buttons["返回"].firstMatch
            XCTAssertTrue(returned.exists, line())
            let again = flown()
            returned.tap()
            _ = settled(label + ": 返回 at once reaches the wall", after: again) { $0 == "首>墙" }
            Thread.sleep(forTimeInterval: 0.5)
            keep(app, "无集卡-" + label + "-回墙")
            let now = line()
            XCTAssertTrue(lastFlight().hasPrefix("poster:"), label + ": the poster flew back to the wall: " + now)
            XCTAssertLessThan(landing(), 3, label + ": it lands on its card: " + now)
            print("No-card evidence " + label + ": 因 \(fallback) 挡 \(held)ms 测试所见 " + String(format: "%.2f", seen) + "s 回番剧 " + change + " ‖ " + now)
        }

        // A. 1001: the resume link, the show's title, 返回.
        let a = openWork("星海旅团")
        let resumeA = flown()
        tapLink("续看 ")
        _ = settled("A: the resume link opens the episode", after: resumeA) { $0.hasPrefix(a + ">E") }
        Thread.sleep(forTimeInterval: 0.4)
        back("A-1001续看剧名", work: a) { tapLink("剧名 ") }

        // B. 1001: the resume link, the next episode in its place, the system's Back, 返回.
        let b = openWork("星海旅团")
        let resumeB = flown()
        tapLink("续看 ")
        _ = settled("B: the resume link opens the episode", after: resumeB) { $0.hasPrefix(b + ">E") }
        let episode = value("栈")
        let next = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '下一集 '")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.webViews.firstMatch.debugDescription)
        let beforeNext = flown()
        next.tap()
        _ = settled("B: the next episode takes its place", after: beforeNext) { $0.hasPrefix(b + ">E") && $0 != episode }
        Thread.sleep(forTimeInterval: 0.6)
        back("B-1001换集返回", work: b) { swipeBack() }

        // C. 1030: the resume episode has its card on the work; the show's title is the same dissolve.
        let c = openWork("光梦第5话")
        let cards = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH '集卡 '")).count
        let resumeC = flown()
        tapLink("续看 ")
        _ = settled("C: the resume link opens the episode", after: resumeC) { $0.hasPrefix(c + ">E") }
        Thread.sleep(forTimeInterval: 0.4)
        back("C-1030续看剧名", work: c) { tapLink("剧名 ") }
        XCTAssertGreaterThan(cards, 0, "1030's work page has episode cards")
        print("No-card evidence C: \(cards) episode cards on the work page")
    }
}
