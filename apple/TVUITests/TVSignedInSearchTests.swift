import XCTest

/// A library's search on Apple TV in the app as a person left it signed in to
/// their server (no fixture): each search has to show its title on the poster
/// wall. Runs only when told what to search for, with titles of that server's
/// libraries, each as [part of the library's name, the search, the title]; an
/// empty title stands for a search that has to find nothing:
///
///   TEST_RUNNER_TIGEREST_TV_SEARCH_CASES='[["动画","jjdjr","进击的巨人"]]' xcodebuild … \
///     -only-testing:TigerestTVUITests/TVSignedInSearchTests test
///
/// The build has to be signed (ad hoc will do), or the sign-in cannot be read
/// back from the keychain. Nothing on the server is changed.
final class TVSignedInSearchTests: XCTestCase {
    @MainActor private func focus(_ target: XCUIElement, in app: XCUIApplication) -> Bool {
        guard target.waitForExistence(timeout: 15) else { return false }
        for _ in 0..<40 {
            if target.hasFocus { return true }
            let current = (app.buttons.allElementsBoundByIndex + app.textFields.allElementsBoundByIndex).first { $0.hasFocus }
            guard let current else { XCUIRemote.shared.press(.down); continue }
            let down = target.frame.midY - current.frame.midY, right = target.frame.midX - current.frame.midX
            let vertical = abs(down) > max(50, min(current.frame.height, target.frame.height) * 0.6)
            XCUIRemote.shared.press(vertical ? (down > 0 ? .down : .up) : (right > 0 ? .right : .left))
        }
        return target.hasFocus
    }

    /// From the home screen: the library's card in the column on the left, the
    /// hero beside it, the row under the hero, and 查看更多 at that row's end.
    @MainActor private func open(_ name: String, in app: XCUIApplication) -> Bool {
        let remote = XCUIRemote.shared
        func focused(_ prefix: String) -> XCUIElement? {
            let found = app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH %@", prefix)).firstMatch
            return found.exists ? found : nil
        }
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "tv.library.", name)).firstMatch
        guard card.waitForExistence(timeout: 15) else { return false }
        for _ in 0..<8 where focused("tv.library.") == nil { remote.press(.left) }
        for _ in 0..<12 where !card.hasFocus {
            guard let current = focused("tv.library.") else { remote.press(.left); continue }
            remote.press(card.frame.midY > current.frame.midY ? .down : .up)
        }
        guard card.hasFocus else { return false }
        Thread.sleep(forTimeInterval: 2.5)
        remote.press(.right)
        remote.press(.down)
        let more = app.buttons["tv.home.more"]
        for _ in 0..<8 where !more.hasFocus {
            if focused("tv.item.") != nil { remote.press(.up) } else if focused("tv.home.") != nil { remote.press(.right) } else { remote.press(.down) }
        }
        guard more.hasFocus else { return false }
        remote.press(.select)
        return true
    }

    @MainActor func testALibrarySearchOfTheSignedInServerShowsTheGivenTitles() throws {
        guard let raw = ProcessInfo.processInfo.environment["TIGEREST_TV_SEARCH_CASES"],
              let cases = try? JSONDecoder().decode([[String]].self, from: Data(raw.utf8)), !cases.isEmpty, cases.allSatisfy({ $0.count == 3 }) else {
            throw XCTSkip("TIGEREST_TV_SEARCH_CASES names the libraries, the searches and the titles they have to show")
        }
        continueAfterFailure = true
        let app = XCUIApplication(); app.launch()
        // A usage tour still pending is left with the remote's back button.
        if app.staticTexts["tv.tour.title"].waitForExistence(timeout: 10) { XCUIRemote.shared.press(.menu); Thread.sleep(forTimeInterval: 1.5) }
        XCTAssertTrue(app.buttons["tv.home.hero"].waitForExistence(timeout: 40), "The home screen of a signed-in app\n" + app.debugDescription)
        let field = app.textFields["tv.library.search"]
        for (at, one) in cases.enumerated() {
            let name = one[0], term = one[1], title = one[2]
            // Each search starts from the home screen: a poster wall opened anew has an empty search field.
            // Back first leaves the keyboard or the search, then the wall; at home it would leave the app.
            if at > 0 {
                for _ in 0..<4 where !app.buttons["tv.home.hero"].waitForExistence(timeout: 4) { XCUIRemote.shared.press(.menu) }
                XCTAssertTrue(app.buttons["tv.home.hero"].waitForExistence(timeout: 10), "Back returns to the home screen")
            }
            XCTAssertTrue(open(name, in: app), "查看更多 opens the library \(name)")
            guard field.waitForExistence(timeout: 30) else { XCTFail("The library's poster wall has its search field\n" + app.debugDescription); return }
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(focus(field, in: app), "The search field takes the focus")
            XCUIRemote.shared.press(.select)
            field.typeText(term + "\n")
            let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tv.item."))
            if title.isEmpty {
                // A search with nothing to find leaves the wall empty.
                Thread.sleep(forTimeInterval: 8)
                XCTAssertEqual(posters.count, 0, "\(term) in \(name) finds nothing")
            } else {
                let shown = posters.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.waitForExistence(timeout: 20)
                XCTAssertTrue(shown, "\(term) in \(name) shows \(title); the wall starts \(posters.allElementsBoundByIndex.prefix(4).map(\.label))")
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "tv-search-\(term)"; shot.lifetime = .keepAlways; add(shot)
        }
    }
}
