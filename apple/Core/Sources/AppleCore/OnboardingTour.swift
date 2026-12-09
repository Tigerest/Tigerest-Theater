import Foundation

/// The first-run usage tour's saved progress. iPhone and iPad keep it in the
/// profile's settings (`main.onboardingTour`, read by native/onboardingTour.js);
/// Apple TV keeps it in its defaults (`tv.onboardingTour`) for its own tour.
/// The values are the same on every platform
/// (docs/superpowers/specs/2026-11-20-first-run-tour-design.md).
public enum OnboardingTourProgress {
    /// Values that start the tour on the home page.
    public static let pending: Set<String> = ["new", "upgrade", "replay"]
    /// `done` and `skipped` end it; `off` keeps test runs clear of it.
    public static let all: Set<String> = pending.union(["done", "skipped", "off"])

    /// The progress a client starts with. A saved value stays. Without one, a
    /// client that already has settings or a sign-in was upgraded and may skip
    /// the tour; a new one may not. Test runs start with the tour off unless
    /// they ask for a value, or for the client's own decision with `auto`.
    public static func initial(saved: String?, existingUser: Bool, testing: Bool = false, requested: String? = nil) -> String {
        if let saved, !saved.isEmpty { return saved }
        if testing, requested != "auto" { return requested.flatMap { all.contains($0) ? $0 : nil } ?? "off" }
        return existingUser ? "upgrade" : "new"
    }

    /// For a profile's settings file (iPhone and iPad): the progress to save,
    /// or nil when the saved one stays. `settings` is what the file holds, nil
    /// when it could not be read; a file that exists belongs to an existing
    /// user whether or not it could be read.
    public static func decide(settings: [String: [String: JSONValue]]?, fileExists: Bool, testing: Bool = false, requested: String? = nil) -> String? {
        if let saved = settings?["main"]?["onboardingTour"]?.string, !saved.isEmpty { return nil }
        return initial(saved: nil, existingUser: fileExists, testing: testing, requested: requested)
    }
}

/// Apple TV's usage tour, the SwiftUI counterpart of native/onboardingTour.js:
/// which card is showing and what the remote does with it.
public struct TVTour: Equatable, Sendable {
    public enum Mode: String, Sendable {
        case new, upgrade, replay
        /// A new user's tour cannot be left before its last card.
        public var skippable: Bool { self != .new }
    }
    public struct Step: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let body: String
        /// Identifiers of what the step lights; none for a card in the middle of the screen.
        public let targets: [String]
        /// Shown in the middle of the screen when nothing it lights is there.
        public let optionalTarget: Bool
        init(_ id: String, _ title: String, _ body: String, targets: [String] = [], optionalTarget: Bool = false) {
            self.id = id; self.title = title; self.body = body; self.targets = targets; self.optionalTarget = optionalTarget
        }
    }
    public enum Action: Equatable, Sendable { case skip, previous, next }

    public let mode: Mode
    /// The steps of this run: a step whose part of the screen is missing is left out.
    public let steps: [Step]
    public private(set) var index = 0
    /// The button the remote's select presses.
    public private(set) var focus: Action = .next
    /// `done` or `skipped` once the tour has ended.
    public private(set) var result: String?

    /// `summary`: the home's entry after the libraries, by the name it has on this device.
    public static func steps(mode: Mode, summary: EmbyHomeSummary = .continue) -> [Step] {
        [
            Step("welcome", "欢迎使用大河影院",
                 "用遥控器左右切换，按下触控板继续。" + (mode.skippable ? "返回键随时退出，以后在「播放设置」里可以重新打开。" : "")),
            Step("header", "顶栏", "切换服务器、播放设置、刷新和退出登录都在这里。",
                 targets: ["tv.servers", "tv.quality", "tv.refresh", "tv.logout"]),
            Step("libraries", "媒体库", "你的媒体库都在这里，另有一项「" + summary.title + "」。选中一个，右边换成它的作品；按下进入整个媒体库。", targets: ["tv.home.libraries"]),
            Step("hero", "推荐海报", "按下打开作品页。", targets: ["tv.home.hero"]),
            Step("rail", "作品列表", "这里可以换展示顺序；「查看更多」打开整个媒体库。", targets: ["tv.home.order", "tv.home.more"]),
            Step("detail", "作品页", "打开作品后，「继续播放」「播放」和「评论」在最上面一行，季和集排在下面。"),
            Step("player", "遥控器播放", "播放时按触控板显示控制栏，左右按快退快进 10 秒，播放/暂停键暂停；返回键先收起控制栏，再按一次退出播放。"),
            Step("end", "引导结束", "以后在「播放设置」里可以重新打开引导。", targets: ["tv.quality"], optionalTarget: true),
        ]
    }

    /// `available`: the identifiers on screen when the tour starts.
    public init(mode: Mode, available: Set<String>, summary: EmbyHomeSummary = .continue) {
        self.mode = mode
        steps = Self.steps(mode: mode, summary: summary).filter { step in
            step.targets.isEmpty || step.optionalTarget || step.targets.contains(where: available.contains)
        }
    }

    public var step: Step { steps[index] }
    public var isLast: Bool { index == steps.count - 1 }
    public var count: String { "\(index + 1) / \(steps.count)" }
    /// The buttons of the card, in order. The first card offers 跳过 where
    /// the tour can be left, and nothing to go back to.
    public var actions: [Action] { index > 0 ? [.previous, .next] : mode.skippable ? [.skip, .next] : [.next] }
    public func title(_ action: Action) -> String {
        switch action {
        case .skip: "跳过"
        case .previous: "上一步"
        case .next: isLast ? "完成" : index == 0 ? "开始" : "下一步"
        }
    }

    /// Right on the remote, or the last button: the next card; the last card ends the tour.
    public mutating func forward() {
        guard result == nil else { return }
        if isLast { result = "done" } else { index += 1; focus = .next }
    }
    /// Left on the remote, or 上一步.
    public mutating func back() {
        guard result == nil, index > 0 else { return }
        index -= 1; focus = .next
    }
    /// Up and down on the remote move between the card's buttons.
    public mutating func moveFocus() {
        let all = actions
        focus = all[((all.firstIndex(of: focus) ?? 0) + 1) % all.count]
    }
    /// The remote's select presses the focused button.
    public mutating func press() {
        switch focus {
        case .next: forward()
        case .previous: back()
        case .skip: exit()
        }
    }
    /// The Back key leaves a tour that can be skipped; a new user's goes back a card.
    public mutating func exit() {
        guard result == nil else { return }
        if mode.skippable { result = "skipped" } else { back() }
    }
}
