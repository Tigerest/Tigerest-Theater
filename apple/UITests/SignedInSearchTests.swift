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
    @MainActor func testTheSearchPageOfTheSignedInServerShowsTheGivenTitles() throws {
        guard let raw = ProcessInfo.processInfo.environment["TIGEREST_SEARCH_CASES"],
              let cases = try? JSONDecoder().decode([[String]].self, from: Data(raw.utf8)), !cases.isEmpty, cases.allSatisfy({ $0.count == 2 }) else {
            throw XCTSkip("TIGEREST_SEARCH_CASES names the searches and the titles they have to show")
        }
        continueAfterFailure = true
        let app = XCUIApplication(); app.launch()
        // From the client's home to a library's page, where Emby's own navigation is.
        let more = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "查看更多")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 40), "The home page of a signed-in profile")
        Thread.sleep(forTimeInterval: 6)
        more.tap()
        let tab = app.webViews.links.matching(NSPredicate(format: "label CONTAINS %@", "搜索")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "Emby's navigation has a Search entry\n" + app.webViews.firstMatch.debugDescription)
        Thread.sleep(forTimeInterval: 2)
        keep(app, "library-page")
        tab.tap()
        Thread.sleep(forTimeInterval: 4)
        let box = app.webViews.searchFields.firstMatch.exists ? app.webViews.searchFields.firstMatch : app.webViews.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 15), "The search page has its box")
        for (at, one) in cases.enumerated() {
            let term = one[0], title = one[1]
            box.tap()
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
