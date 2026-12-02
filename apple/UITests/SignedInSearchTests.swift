import XCTest

/// Emby's own search page in the app as a person left it signed in to their
/// server (no test profile, no fixture): each search has to show its title.
/// Runs only when told what to search for, with titles of that server's library:
///
///   TEST_RUNNER_TIGEREST_SEARCH_CASES='[["jjdjr","进击的巨人"],["巨人","进击的巨人"]]' xcodebuild … \
///     -only-testing:TigerestUITests/SignedInSearchTests test
///
/// The first-run tour must be over in that profile. Nothing on the server is changed.
/// The text goes into the box as a whole: letters an input method has not yet
/// turned into characters are not what this types.
final class SignedInSearchTests: XCTestCase {
    @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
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

    /// From the client's home to a library's page, where Emby's own navigation is, and on to its search page.
    @MainActor private func searchBox(_ app: XCUIApplication) -> XCUIElement {
        let more = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "查看更多")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 40), "The home page of a signed-in profile")
        Thread.sleep(forTimeInterval: 6)
        more.tap()
        let tab = app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", "搜索")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "Emby's navigation has a Search entry\n" + app.webViews.firstMatch.debugDescription)
        Thread.sleep(forTimeInterval: 2)
        tab.tap()
        Thread.sleep(forTimeInterval: 4)
        let box = app.webViews.searchFields.firstMatch.exists ? app.webViews.searchFields.firstMatch : app.webViews.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 15), "The search page has its box")
        return box
    }

    /// TEST_RUNNER_TIGEREST_SEARCH_PINYIN='["jjdjr","进击的巨人"]': the letters, typed on the
    /// simulator's Simplified Pinyin keyboard and not yet turned into characters, show the title.
    @MainActor func testLettersThePinyinKeyboardHasNotYetCommittedShowTheGivenTitle() throws {
        guard let raw = ProcessInfo.processInfo.environment["TIGEREST_SEARCH_PINYIN"],
              let one = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)), one.count == 2 else {
            throw XCTSkip("TIGEREST_SEARCH_PINYIN names the letters and the title they have to show")
        }
        continueAfterFailure = true
        let app = XCUIApplication(); app.launch()
        let box = searchBox(app)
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
            for letter in one[0] { keyboard.keys[String(letter)].tap() }
            Thread.sleep(forTimeInterval: 1.5)
        }
        let card = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND elementType != %d", one[1], XCUIElement.ElementType.textField.rawValue)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "\(one[0]), still being composed (the box holds \(String(describing: box.value))), shows \(one[1])")
        keep(app, "pinyin-composing")
        // The letters are taken back and the keyboard is left as it was found.
        for _ in one[0] { keyboard.keys["delete"].tap() }
        self.keyboard(app, reading: before)
    }

    @MainActor func testTheSearchPageOfTheSignedInServerShowsTheGivenTitles() throws {
        guard let raw = ProcessInfo.processInfo.environment["TIGEREST_SEARCH_CASES"],
              let cases = try? JSONDecoder().decode([[String]].self, from: Data(raw.utf8)), !cases.isEmpty, cases.allSatisfy({ $0.count == 2 }) else {
            throw XCTSkip("TIGEREST_SEARCH_CASES names the searches and the titles they have to show")
        }
        continueAfterFailure = true
        let app = XCUIApplication(); app.launch()
        let box = searchBox(app)
        for (at, one) in cases.enumerated() {
            let term = one[0], title = one[1]
            box.tap()
            if at == 0, app.keyboards.firstMatch.keys["delete"].exists, app.keyboards.firstMatch.keys["delete"].label != "delete" { keyboard(app, reading: "delete") }
            // What is in the box is replaced: a tap alone puts the cursor anywhere.
            if at > 0 { app.typeKey("a", modifierFlags: .command) }
            box.typeText(term)
            XCTAssertEqual(box.value as? String, term, "The box holds the search as typed")
            let found = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND elementType != %d", title, XCUIElement.ElementType.textField.rawValue)).firstMatch
            let shown = found.waitForExistence(timeout: 15)
            print("CASE \(term) -> \(title): \(shown ? "shown" : "NOT shown")")
            XCTAssertTrue(shown, "\(term) shows \(title)")
            if at == 0 || !shown { keep(app, "search-\(at)") }
        }
    }
}
