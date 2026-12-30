import Foundation

/// What the viewer reads while no picture is there, or none that moves: at
/// first only that it is on its way, after some seconds what it waits for, and
/// at last what to do about it. A wait for data or for a jump that is over in a
/// moment shows nothing. The Android television edition says the same (WaitSign.kt).
public struct PlaybackWait: Sendable {
    public enum Step: String, Sendable, CaseIterable {
        /// The server is asked for the file, the player reads its beginning, it
        /// goes to where it was left, and only the first picture is missing.
        case server, file, place, picture
        case jump, data, next
        /// A step of opening a film.
        public var opens: Bool { self == .server || self == .file || self == .place || self == .picture }
        public var text: String {
            switch self {
            case .jump: "正在跳转…"
            case .data: "正在缓冲…"
            case .next: "正在准备下一集…"
            default: "正在加载"
            }
        }
    }
    public struct Words: Sendable, Equatable {
        public let text: String, note: String?
        public init(text: String, note: String? = nil) { self.text = text; self.note = note }
    }
    public struct Took: Sendable, Equatable {
        public let step: Step
        public var milliseconds: Int
    }

    static let moment = 0.4, soon = 4.0, long = 15.0
    /// A film that should run and has not moved for so long waits for something, whether the player says so or not.
    public static let still = 1.5
    /// Less than so many seconds of the film in memory is next to nothing.
    public static let dry = 1.0

    private var step: Step?
    /// Since when there is something to wait for at all, and since when for this.
    private var since = 0.0, stepSince = 0.0
    /// How long the steps of the last opening took, for the diagnostics.
    public private(set) var steps: [Took] = []
    /// How a viewer leaves: the television's remote has a key for it.
    private let leave: String

    public init(leave: String = "按返回键退出") { self.leave = leave }

    /// The same with the step it is still at.
    public func steps(now: Double) -> [Took] {
        guard let step, step.opens else { return steps }
        return steps + [Took(step: step, milliseconds: Int(((now - stepSince) * 1000).rounded()))]
    }

    /// `place`: where the film goes to, in words. `percent`: how much of the data
    /// it needs is there. `dry`: next to nothing is, so that it cannot be the decoder.
    /// `speed`: how fast the data comes, in words; it takes the place of the opening's text.
    public mutating func look(now: Double, at step: Step?, place: String? = nil, percent: Int? = nil, dry: Bool = false, speed: String? = nil) -> Words? {
        let before = self.step; self.step = step
        if let before, before.opens, before != step {
            let took = Int(((now - stepSince) * 1000).rounded())
            if let at = steps.firstIndex(where: { $0.step == before }) { steps[at].milliseconds += took } else { steps.append(Took(step: before, milliseconds: took)) }
        }
        if step?.opens == true, before?.opens != true { steps = [] }
        guard let step else { return nil }
        // The steps of opening a film are one wait; whatever comes later is a new one.
        if before == nil || step.opens != before?.opens { since = now }
        if before != step { stepSince = now }
        let waited = now - since
        if !step.opens, waited < Self.moment { return nil }
        let note = now - stepSince >= Self.long ? long(step, dry: dry) : waited >= Self.soon ? soon(step, place: place, dry: dry) : nil
        let text = step == .data && (1...99).contains(percent ?? 0) ? "\(step.text) \(percent!)%" : step.opens ? speed ?? step.text : step.text
        return Words(text: text, note: note)
    }

    private func soon(_ step: Step, place: String?, dry: Bool) -> String? {
        switch step {
        case .server: "正在等服务器回应"
        case .file: "正在等服务器送来影片的开头"
        case .place: place.map { "正在跳到上次看到的 " + $0 } ?? "正在跳到上次看到的地方"
        case .picture: dry ? "影片已经打开，正在等服务器送来画面的数据" : "影片已经打开，正在等第一个画面"
        case .jump: "正在等这个位置的数据"
        case .data: "影片的数据来得比播放慢"
        case .next: nil
        }
    }
    private func long(_ step: Step, dry: Bool) -> String? {
        switch step {
        case .server: "服务器很久没有回应。可以再等等，或者\(leave)"
        case .file: "影片的数据来得很慢，请检查网络和服务器。可以再等等，或者\(leave)"
        case .place, .jump: "这个位置的数据来得很慢，请检查网络和服务器"
        case .picture: dry ? "画面的数据来得很慢，请检查网络和服务器" : "第一个画面还没有出来，这台设备解码这个视频可能很吃力"
        case .data: "数据来得很慢，请检查网络和服务器"
        case .next: nil
        }
    }
}
