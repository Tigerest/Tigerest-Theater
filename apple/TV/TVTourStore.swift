import AppleCore
import Combine
import Foundation

/// The usage tour's saved progress on this Apple TV (`tv.onboardingTour`,
/// the values of the other clients' `main.onboardingTour`). A new Apple TV's
/// tour cannot be skipped; one that already has a sign-in or preferences was
/// upgraded. Fixture runs start with the tour off and keep their progress in a
/// store of their own, emptied at launch unless `--tv-fixture-keep-tour` asks.
@MainActor final class TVTourStore: ObservableObject {
    static let key = "tv.onboardingTour"
    /// Preferences an earlier version saved.
    static let earlierKeys = ["tv.home.displayOrder", "tv.library.sort", "tv.qualityPreset", "tv.playbackSettings"]
    @Published private(set) var progress: String
    private let defaults: UserDefaults

    init(fixtureMode: Bool = ProcessInfo.processInfo.arguments.contains("--tv-fixture"),
         defaults: UserDefaults = .standard,
         fixtureDefaults: UserDefaults? = UserDefaults(suiteName: "top.tigerest.theater.tv.fixture"),
         keepFixtureProgress: Bool = ProcessInfo.processInfo.arguments.contains("--tv-fixture-keep-tour"),
         requested: String? = UserDefaults.standard.string(forKey: "TigerestOnboardingTour"),
         signedIn: () -> Bool = { ((try? TVSessionStore().loadState()).map { $0.current != nil || !$0.records.isEmpty }) ?? false }) {
        if fixtureMode {
            let store = fixtureDefaults ?? defaults
            if !keepFixtureProgress { store.removeObject(forKey: Self.key) }
            self.defaults = store
            progress = OnboardingTourProgress.initial(saved: store.string(forKey: Self.key), existingUser: false, testing: true, requested: requested)
        } else {
            self.defaults = defaults
            let saved = defaults.string(forKey: Self.key)
            // The Keychain is read only when nothing else decides.
            let existing = saved?.isEmpty == false || Self.earlierKeys.contains { defaults.object(forKey: $0) != nil } || signedIn()
            progress = OnboardingTourProgress.initial(saved: saved, existingUser: existing)
        }
        // Decided once: signing in later does not turn a new user into an upgraded one.
        if self.defaults.string(forKey: Self.key) != progress { self.defaults.set(progress, forKey: Self.key) }
    }

    /// The tour that starts by itself on the home page, if one is due.
    var mode: TVTour.Mode? { TVTour.Mode(rawValue: progress) }
    func set(_ value: String) {
        progress = value
        defaults.set(value, forKey: Self.key)
    }
}
