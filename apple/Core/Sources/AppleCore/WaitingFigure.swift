import Foundation

/// The little 妹抖酱 who stands over the line while a film starts from the black: two pictures for each line of the
/// opening, and jelly for as long as the client waits, so that nobody takes the wait for a hang. All of it follows from
/// the time gone by since she came; whoever draws her asks for it anew each time. The numbers are those of every client.
public enum WaitingFigure {
    /// In the order of `opening` in tests/fixtures/wait-words.json: each picture shows what its line says.
    public static let names = ["bbq", "oven", "carry", "curtain", "run", "popcorn"]
    /// The episode that follows has its own line, 下一集马上端来, and she who carries the film goes with it.
    public static func name(turn: Int?) -> String { turn.flatMap { names.indices.contains($0) ? names[$0] : nil } ?? "run" }
    /// Where her feet stand in the picture, from the top: this point never moves.
    public static let feet = 0.975
    /// One breath, and the time she takes to plop in.
    public static let breath = 1.6, plop = 0.32

    public struct Pose: Equatable, Sendable {
        public var width = 1.0, height = 1.0
        /// How far the head leans to the side, as a part of its height over the feet.
        public var lean = 0.0
        /// The second picture of the pair.
        public var second = false
        public init() {}
    }
    /// `t`: seconds since she came.
    public static func pose(at t: Double, name: String) -> Pose {
        var pose = Pose()
        guard t.isFinite, t >= 0 else { return pose }
        let s = sin(2 * .pi * t / breath)
        pose.width = 1 + 0.030 * s; pose.height = 1 - 0.030 * s
        pose.lean = 0.018 * sin(2 * .pi * t / breath - .pi / 2)
        if t < plop {
            // One overshoot: past her height once, and there.
            let p = t / plop, rest = (1 - p) * cos(1.5 * .pi * p)
            pose.width *= 1 + 0.10 * rest; pose.height *= 1 - 0.14 * rest
        }
        // The pictures change where she is widest and where she is highest, so that the squash hides it. The one who
        // runs takes a step between them too.
        let each = name == "run" ? breath / 4 : breath / 2
        pose.second = Int(((t - breath / 4) / each).rounded(.down)) % 2 == 0
        return pose
    }
}
