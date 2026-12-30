import Foundation

/// What the viewer reads while no picture is there, or none that moves: at
/// first only that it is on its way, after some seconds what it waits for, and
/// at last what to do about it. A wait for data or for a jump that is over in a
/// moment shows nothing. The words are 妹抖酱's, who has no other way of speaking; errors, questions and settings are
/// not hers. Every client says the same: PlaybackWaitTests holds them to tests/fixtures/wait-words.json.
public struct PlaybackWait: Sendable {
    public enum Step: String, Sendable, CaseIterable {
        /// The server is asked for the file, the player reads its beginning, it
        /// goes to where it was left, and only the first picture is missing.
        case server, file, place, picture
        case jump, data, next
        /// A step of opening a film.
        public var opens: Bool { self == .server || self == .file || self == .place || self == .picture }
    }
    /// How a viewer leaves: the television's remote has a key for it.
    public enum Leave: Sendable {
        case television, phone
        var text: String { self == .television ? "按返回键退出" : "返回后重试" }
    }
    /// `text` stays from the press to the picture, and `speed`, how fast the data comes, has a line of its own beneath it.
    /// `label` is what VoiceOver reads in the place of `text`. `turn`: which of the opening's lines it is, for a picture that belongs to it.
    public struct Words: Sendable, Equatable {
        public let text: String, label: String, speed: String?, note: String?, turn: Int?
        public init(text: String, label: String? = nil, speed: String? = nil, note: String? = nil, turn: Int? = nil) {
            self.text = text; self.label = label ?? text; self.speed = speed; self.note = note; self.turn = turn
        }
        /// A film is on its way, or the next episode: these stand on the black, and keep their looks until they are gone.
        public var starts: Bool { label == PlaybackWait.openingLabel || text == PlaybackWait.next }
        /// All of it for somebody who does not see it.
        public var spoken: String { [label, note].compactMap { $0 }.joined(separator: "，") }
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
    private let leave: Leave
    /// Every start has the next of the opening's lines, and keeps it. The next episode has said its own already.
    private var opened = -1, follows = false

    public init(leave: Leave = .television) { self.leave = leave }

    /// The same with the step it is still at.
    public func steps(now: Double) -> [Took] {
        guard let step, step.opens else { return steps }
        return steps + [Took(step: step, milliseconds: Int(((now - stepSince) * 1000).rounded()))]
    }

    /// `place`: where the film goes to, in words. `percent`: how much of the data
    /// it needs is there. `dry`: next to nothing is, so that it cannot be the decoder.
    /// `speed`: how fast the data comes, in words.
    public mutating func look(now: Double, at step: Step?, place: String? = nil, percent: Int? = nil, dry: Bool = false, speed: String? = nil) -> Words? {
        let before = self.step; self.step = step
        if let before, before.opens, before != step {
            let took = Int(((now - stepSince) * 1000).rounded())
            if let at = steps.firstIndex(where: { $0.step == before }) { steps[at].milliseconds += took } else { steps.append(Took(step: before, milliseconds: took)) }
        }
        if step?.opens == true, before?.opens != true {
            steps = []; follows = before == .next
            if !follows { opened = (opened + 1) % Self.opening.count }
        }
        guard let step else { return nil }
        // The steps of opening a film are one wait; whatever comes later is a new one.
        if before == nil || step.opens != before?.opens { since = now }
        if before != step { stepSince = now }
        let waited = now - since
        if !step.opens, waited < Self.moment { return nil }
        let note = now - stepSince >= Self.long ? long(step, dry: dry) : waited >= Self.soon ? soon(step, place: place, dry: dry, comes: speed != nil) : nil
        return switch step {
        case .jump: Words(text: "正在跳过去，抓稳啦~", note: note)
        case .data: Words(text: (1...99).contains(percent ?? 0) ? "正在缓冲 \(percent!)%，妹抖酱在想办法~" : "正在缓冲，妹抖酱在想办法~", note: note)
        case .next: Words(text: Self.next)
        default: Words(text: follows ? Self.next : Self.opening[opened], label: Self.openingLabel, speed: speed, note: note, turn: follows ? nil : opened)
        }
    }

    static let openingLabel = "正在加载", next = "下一集马上端来，妹抖酱早有准备~"
    static let opening = ["妹抖酱正在全力烧烤~", "影片马上出炉，妹抖酱先闻一下~", "妹抖酱去搬影片啦，稍等一小下~", "妹抖酱准备拉幕啦，偷偷数到三~", "妹抖酱端着影片一路小跑~", "妹抖酱偷尝了一颗爆米花，马上开演~"]
    public static let subtitleLoading = "妹抖酱正在翻找字幕~"

    /// `comes`: the server sends the file already, and the player reads its beginning.
    private func soon(_ step: Step, place: String?, dry: Bool, comes: Bool) -> String? {
        switch step {
        case .server: "服务器还没有回应，妹抖酱再去敲敲门~"
        case .file: comes ? "影片来啦，让妹抖酱先帮你瞅一眼~" : "妹抖酱正在哄服务器交出影片~"
        case .place: place.map { "正在翻回 \($0)，妹抖酱偷偷夹了书签~" } ?? "正在翻回上次的地方，妹抖酱偷偷夹了书签~"
        case .picture: dry ? "影片打开了，画面还在路上，妹抖酱去接~" : "影片打开了，妹抖酱先偷看第一眼~"
        case .jump: "妹抖酱正在翻这一段，保证不剧透~"
        case .data: "影片送得有点慢，妹抖酱在后面悄悄推~"
        case .next: nil
        }
    }
    private func long(_ step: Step, dry: Bool) -> String? {
        switch step {
        case .server: "服务器很久没有回应，妹抖酱也没辙了。可以再等等，或者\(leave.text)"
        case .file: "影片送得很慢，请检查一下网络和服务器。可以再等等，或者\(leave.text)"
        case .place, .jump: "这个位置的数据来得很慢，请检查一下网络和服务器"
        case .picture: dry ? "画面的数据来得很慢，请检查一下网络和服务器" : "第一个画面还没有出来，这台设备解码这部影片可能很吃力"
        case .data: "数据来得很慢，请检查一下网络和服务器"
        case .next: nil
        }
    }
}
