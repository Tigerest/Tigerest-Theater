import SwiftUI
import AppleCore

/// Carries out what `StartCurtain` decides. The fade runs in the system's
/// render server: the player gets ready on the main thread meanwhile and would
/// make it stumble. Each fade begins at the darkness on the screen.
struct StartCurtainView: UIViewRepresentable {
    let move: StartCurtain.Move
    /// The system's reduced motion: black and picture change at once.
    let still: Bool
    final class Curtain: UIView {
        private var turn = 0
        func carryOut(_ move: StartCurtain.Move, still: Bool) {
            guard move.turn != turn else { return }
            turn = move.turn
            let from = move.from.map { Float($0) } ?? layer.presentation()?.opacity ?? layer.opacity
            layer.removeAllAnimations()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.opacity = Float(move.to)
            CATransaction.commit()
            guard !still, from != Float(move.to) else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = from; fade.toValue = Float(move.to)
            // The way that is left takes the time that is left.
            fade.duration = move.seconds * Double(abs(from - Float(move.to)))
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "fade")
        }
    }
    func makeUIView(context: Context) -> Curtain {
        let view = Curtain(); view.backgroundColor = .black; view.isUserInteractionEnabled = false
        view.layer.opacity = 0
        return view
    }
    func updateUIView(_ view: Curtain, context: Context) { view.carryOut(move, still: still) }
}

/// A small ring of dots, turned by the render server as well.
struct DotSpinner: UIViewRepresentable {
    let size: CGFloat
    let still: Bool
    final class Ring: UIView {
        private let dots = CAReplicatorLayer(), dot = CALayer()
        private let still: Bool
        init(size: CGFloat, still: Bool) {
            // The UI tests wait for every animation to end before each tap, and this one has no end.
            let still = still || ProcessInfo.processInfo.arguments.contains("--ui-testing")
            self.still = still
            super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
            let count = 8, each = size * 0.17
            dots.frame = bounds; dots.instanceCount = count
            dots.instanceTransform = CATransform3DMakeRotation(.pi * 2 / CGFloat(count), 0, 0, 1)
            dots.instanceDelay = 0.9 / Double(count)
            dot.frame = CGRect(x: (size - each) / 2, y: 0, width: each, height: each)
            dot.cornerRadius = each / 2; dot.backgroundColor = UIColor.white.cgColor; dot.opacity = still ? 0.8 : 0.2
            dots.addSublayer(dot); layer.addSublayer(dots)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
        override var intrinsicContentSize: CGSize { bounds.size }
        /// The system drops animations of a view that leaves the window or the app the screen.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !still else { return }
            let turn = CABasicAnimation(keyPath: "opacity")
            turn.fromValue = 1; turn.toValue = 0.16; turn.duration = 0.9; turn.repeatCount = .infinity
            turn.isRemovedOnCompletion = false
            dot.add(turn, forKey: "turn")
        }
    }
    func makeUIView(context: Context) -> Ring { Ring(size: size, still: still) }
    func updateUIView(_ view: Ring, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Ring, context: Context) -> CGSize? { CGSize(width: size, height: size) }
}

/// What is waited for: on the black nothing but the ring and its lines, over a
/// picture the same on a shade. It goes faster than the black does.
struct WaitingSign: View {
    let words: PlaybackWait.Words?
    let black: Bool, still: Bool
    #if os(tvOS)
    private static let ring: CGFloat = 54, line = Font.system(size: 28), small = Font.system(size: 24), dim = Font.system(size: 21), width: CGFloat = 900
    #else
    private static let ring: CGFloat = 30, line = Font.system(size: 16), small = Font.system(size: 14), dim = Font.system(size: 12), width: CGFloat = 320
    #endif
    var body: some View {
        ZStack {
            if let words {
                VStack(spacing: Self.ring * 0.4) {
                    DotSpinner(size: Self.ring, still: still)
                    VStack(spacing: Self.ring * 0.16) {
                        Text(words.text).font(Self.line).monospacedDigit().foregroundStyle(.white.opacity(0.86)).multilineTextAlignment(.center)
                        // On the black each line has its place from the start: nothing moves when it comes.
                        if black || words.speed != nil { Text(words.speed ?? " ").font(Self.dim).monospacedDigit().foregroundStyle(.white.opacity(0.45)) }
                    }
                    if black || words.note != nil {
                        Text(words.note ?? " ").font(Self.small).foregroundStyle(.white.opacity(0.62)).multilineTextAlignment(.center)
                            .lineLimit(2, reservesSpace: black)
                    }
                }
                .frame(maxWidth: Self.width).fixedSize(horizontal: !black, vertical: true)
                .padding(Self.ring * 0.7)
                .background(.black.opacity(black ? 0 : 0.6), in: RoundedRectangle(cornerRadius: Self.ring * 0.4))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words.spoken)
                .accessibilityIdentifier("player.waiting")
                .transition(.opacity)
            }
        }
        .animation(still ? nil : .easeOut(duration: StartCurtain.sign), value: words == nil)
    }
}
