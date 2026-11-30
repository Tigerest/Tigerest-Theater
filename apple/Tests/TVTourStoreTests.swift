import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// The usage tour's saved progress on Apple TV: who is new, who was upgraded,
/// what stays saved, and that fixture runs keep away from the real preferences.
@MainActor final class TVTourStoreTests: XCTestCase {
    private var suites: [String] = []
    private func defaults() -> UserDefaults {
        let name = "tv-tour-store-tests-" + UUID().uuidString
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }
    override func tearDown() {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
        suites = []
    }
    private func store(_ defaults: UserDefaults, signedIn: Bool = false) -> TVTourStore {
        TVTourStore(fixtureMode: false, defaults: defaults, fixtureDefaults: nil, keepFixtureProgress: false, requested: "off", signedIn: { signedIn })
    }

    func testANewAppleTVStartsNewAndStaysNewAfterSigningIn() {
        let defaults = defaults()
        let first = store(defaults)
        XCTAssertEqual(first.progress, "new")
        XCTAssertEqual(first.mode, .new)
        XCTAssertEqual(defaults.string(forKey: "tv.onboardingTour"), "new", "The decision is saved at once")
        // Signing in and choosing a home order before the tour ends changes nothing.
        defaults.set("recent", forKey: "tv.home.displayOrder")
        XCTAssertEqual(store(defaults, signedIn: true).progress, "new")
    }

    func testAnAppleTVAlreadyInUseStartsUpgraded() {
        XCTAssertEqual(store(defaults(), signedIn: true).mode, .upgrade)
        for key in TVTourStore.earlierKeys {
            let defaults = defaults()
            if key == "tv.playbackSettings" { defaults.set(["video.sync_mode": "audio"], forKey: key) } else { defaults.set("x", forKey: key) }
            var askedKeychain = false
            let store = TVTourStore(fixtureMode: false, defaults: defaults, fixtureDefaults: nil, keepFixtureProgress: false, requested: nil,
                                    signedIn: { askedKeychain = true; return false })
            XCTAssertEqual(store.progress, "upgrade", key)
            XCTAssertFalse(askedKeychain, "Saved preferences decide without reading the Keychain")
        }
    }

    func testProgressIsSavedAndOnlyPendingValuesStartTheTour() {
        let defaults = defaults()
        let tour = store(defaults, signedIn: true)
        tour.set("done")
        XCTAssertNil(tour.mode)
        XCTAssertEqual(store(defaults).progress, "done", "A finished tour stays finished on the next launch")
        tour.set("replay")
        XCTAssertEqual(store(defaults).mode, .replay)
        for value in ["skipped", "off", "done"] {
            tour.set(value)
            XCTAssertNil(store(defaults).mode, value)
        }
    }

    func testFixtureRunsUseTheirOwnStoreAndStartOff() {
        let real = defaults(), fixture = defaults()
        real.set("recent", forKey: "tv.home.displayOrder")
        func run(_ requested: String?, keep: Bool = false) -> TVTourStore {
            TVTourStore(fixtureMode: true, defaults: real, fixtureDefaults: fixture, keepFixtureProgress: keep, requested: requested,
                        signedIn: { XCTFail("Fixture runs never read the Keychain"); return true })
        }
        XCTAssertEqual(run(nil).progress, "off")
        XCTAssertEqual(run("new").mode, .new)
        let tour = run("upgrade")
        XCTAssertEqual(tour.mode, .upgrade)
        tour.set("skipped")
        XCTAssertEqual(run("upgrade", keep: true).progress, "skipped", "A kept run sees what the earlier one saved")
        XCTAssertEqual(run("upgrade").progress, "upgrade", "A fresh run starts over")
        XCTAssertNil(real.object(forKey: "tv.onboardingTour"), "Fixture runs leave the real preferences alone")
    }
}
