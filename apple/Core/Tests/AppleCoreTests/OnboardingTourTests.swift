import Testing
@testable import AppleCore

private let home: Set<String> = ["tv.servers", "tv.quality", "tv.refresh", "tv.logout", "tv.home.libraries", "tv.home.hero", "tv.home.order", "tv.home.more"]

@Test func tourProgressStartsNewForANewClientAndUpgradeForAnExistingOne() {
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: false) == "new")
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: true) == "upgrade")
    // The description's default (an empty string) is not a decision.
    #expect(OnboardingTourProgress.initial(saved: "", existingUser: true) == "upgrade")
    for saved in ["new", "upgrade", "replay", "done", "skipped", "off"] {
        #expect(OnboardingTourProgress.initial(saved: saved, existingUser: false) == saved)
        #expect(OnboardingTourProgress.initial(saved: saved, existingUser: true, testing: true, requested: "new") == saved)
    }
}

@Test func tourProgressStaysOffInTestRunsUnlessOneAsksForIt() {
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: false, testing: true) == "off")
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: true, testing: true, requested: "new") == "new")
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: false, testing: true, requested: "upgrade") == "upgrade")
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: false, testing: true, requested: "anything") == "off")
    // The request belongs to test runs only.
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: false, requested: "off") == "new")
    // A test run can ask for the client's own decision.
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: false, testing: true, requested: "auto") == "new")
    #expect(OnboardingTourProgress.initial(saved: nil, existingUser: true, testing: true, requested: "auto") == "upgrade")
}

@Test func tourProgressForAProfilesSettingsFile() {
    // No file: a new install or a new profile.
    #expect(OnboardingTourProgress.decide(settings: nil, fileExists: false) == "new")
    // Settings from before the tour existed, with or without the description's empty default.
    #expect(OnboardingTourProgress.decide(settings: ["main": ["userWebClient": .string("https://example.invalid/")]], fileExists: true) == "upgrade")
    #expect(OnboardingTourProgress.decide(settings: ["main": ["onboardingTour": .string("")]], fileExists: true) == "upgrade")
    #expect(OnboardingTourProgress.decide(settings: ["video": [:]], fileExists: true) == "upgrade")
    // A file that could not be read still belongs to an existing user.
    #expect(OnboardingTourProgress.decide(settings: nil, fileExists: true) == "upgrade")
    // What is saved stays, in test runs too.
    for saved in ["new", "upgrade", "replay", "done", "skipped", "off"] {
        #expect(OnboardingTourProgress.decide(settings: ["main": ["onboardingTour": .string(saved)]], fileExists: true) == nil)
        #expect(OnboardingTourProgress.decide(settings: ["main": ["onboardingTour": .string(saved)]], fileExists: true, testing: true, requested: "new") == nil)
    }
    // A value of the wrong type is not a decision.
    #expect(OnboardingTourProgress.decide(settings: ["main": ["onboardingTour": .bool(true)]], fileExists: true) == "upgrade")
    #expect(OnboardingTourProgress.decide(settings: nil, fileExists: false, testing: true) == "off")
    #expect(OnboardingTourProgress.decide(settings: nil, fileExists: false, testing: true, requested: "upgrade") == "upgrade")
}

@Test func tvTourWalksEightCardsAndEndsDone() {
    var tour = TVTour(mode: .new, available: home)
    #expect(tour.steps.map(\.id) == ["welcome", "header", "libraries", "hero", "rail", "detail", "player", "end"])
    #expect(tour.count == "1 / 8")
    #expect(tour.actions == [.next] && tour.title(.next) == "开始")
    #expect(!tour.step.body.contains("返回键"))
    for position in 2...8 {
        tour.press()
        #expect(tour.count == "\(position) / 8")
        #expect(tour.actions == [.previous, .next] && tour.focus == .next)
        #expect(tour.title(.next) == (position == 8 ? "完成" : "下一步"))
    }
    #expect(tour.step.id == "end" && tour.result == nil)
    tour.press()
    #expect(tour.result == "done")
    // Nothing moves a tour that has ended.
    tour.back(); tour.forward(); tour.exit()
    #expect(tour.result == "done" && tour.step.id == "end")
}

@Test func tvTourOfANewUserCannotBeLeft() {
    var tour = TVTour(mode: .new, available: home)
    tour.exit(); tour.back()
    #expect(tour.index == 0 && tour.result == nil)
    tour.forward(); tour.forward()
    #expect(tour.step.id == "libraries")
    // The Back key goes back a card.
    tour.exit()
    #expect(tour.step.id == "header" && tour.result == nil)
    tour.moveFocus()
    #expect(tour.focus == .previous)
    tour.press()
    #expect(tour.step.id == "welcome" && tour.focus == .next)
    // One button: moving between buttons stays on it.
    tour.moveFocus()
    #expect(tour.focus == .next)
}

@Test func tvTourOfAnUpgradedUserCanBeSkipped() {
    for mode in [TVTour.Mode.upgrade, .replay] {
        var tour = TVTour(mode: mode, available: home)
        #expect(tour.actions == [.skip, .next] && tour.focus == .next)
        #expect(tour.step.body.contains("返回键随时退出"))
        tour.moveFocus()
        #expect(tour.focus == .skip && tour.title(.skip) == "跳过")
        tour.moveFocus()
        #expect(tour.focus == .next)
        tour.moveFocus(); tour.press()
        #expect(tour.result == "skipped")

        var later = TVTour(mode: mode, available: home)
        later.forward(); later.forward(); later.exit()
        #expect(later.result == "skipped" && later.step.id == "libraries")
    }
}

@Test func tvTourLeavesOutWhatIsNotOnScreen() {
    // A library without works has no poster to explain.
    var tour = TVTour(mode: .upgrade, available: home.subtracting(["tv.home.hero"]))
    #expect(tour.steps.map(\.id) == ["welcome", "header", "libraries", "rail", "detail", "player", "end"])
    #expect(tour.count == "1 / 7")
    tour.forward(); tour.forward(); tour.forward()
    #expect(tour.step.id == "rail" && tour.count == "4 / 7")
    // Part of a group is enough, and the last card stays without its button.
    let bare = TVTour(mode: .new, available: ["tv.logout", "tv.home.more"])
    #expect(bare.steps.map(\.id) == ["welcome", "header", "rail", "detail", "player", "end"])
    let empty = TVTour(mode: .new, available: [])
    #expect(empty.steps.map(\.id) == ["welcome", "detail", "player", "end"])
    #expect(empty.steps.last?.optionalTarget == true)
}
