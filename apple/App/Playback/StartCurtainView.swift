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
    final class Ring: UIView {
        private let dots = CAReplicatorLayer(), dot = CALayer()
        private let still: Bool
        init(size: CGFloat) {
            // The UI tests wait for every animation to end before each tap, and this one has no end.
            let still = ProcessInfo.processInfo.arguments.contains("--ui-testing")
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
    func makeUIView(context: Context) -> Ring { Ring(size: size) }
    func updateUIView(_ view: Ring, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Ring, context: Context) -> CGSize? { CGSize(width: size, height: size) }
}

/// The little 妹抖酱 in the place of the ring. She is drawn on the main thread, by the time gone by: were the app to
/// hang, she would stand still with it.
struct WaitingFigureView: View {
    struct Pictures { let first: UIImage, second: UIImage }
    let name: String, pictures: Pictures, height: CGFloat, still: Bool
    /// From here on she moves; the fade that takes her away does not stop her.
    @State private var came = Date()
    var body: some View {
        if still { figure(.init()) } else {
            TimelineView(.animation) { time in figure(WaitingFigure.pose(at: time.date.timeIntervalSince(came), name: name)) }
        }
    }
    private func figure(_ pose: WaitingFigure.Pose) -> some View {
        // Everything turns about the feet.
        let x = height / 2, y = height * WaitingFigure.feet
        return Image(uiImage: pose.second ? pictures.second : pictures.first).resizable().interpolation(.high).frame(width: height, height: height)
            .transformEffect(CGAffineTransform(a: pose.width, b: 0, c: -pose.lean, d: pose.height, tx: x - pose.width * x + pose.lean * y, ty: y - pose.height * y))
    }

    @MainActor private static var kept: (name: String, pictures: Pictures)?
    /// nil: one of the two cannot be read, and the ring stays.
    @MainActor static func pictures(_ name: String) -> Pictures? {
        if let kept, kept.name == name { return kept.pictures }
        func read(_ part: String) -> UIImage? {
            let folder = ["Web/home-art/wait", "home-art/wait"].lazy.compactMap { Bundle.main.url(forResource: name + part, withExtension: "png", subdirectory: $0) }.first
            return folder.flatMap { UIImage(contentsOfFile: $0.path) }.map { $0.preparingForDisplay() ?? $0 }
        }
        guard let first = read("-a"), let second = read("-b") else { return nil }
        let pictures = Pictures(first: first, second: second)
        kept = (name, pictures)
        return pictures
    }
    /// About a quarter of the picture; on a phone lying down less, so that her lines still have their place.
    @MainActor static func height(in room: CGFloat) -> CGFloat {
        #if os(tvOS)
        return 280
        #else
        return room < 500 ? min(130, room * 0.32) : min(UIDevice.current.userInterfaceIdiom == .pad ? 220 : 180, room * 0.3)
        #endif
    }
}

/// What is waited for: on the black 妹抖酱 and her lines, over a picture the ring
/// and the same on a shade. It goes faster than the black does.
struct WaitingSign: View {
    let words: PlaybackWait.Words?
    let black: Bool, still: Bool
    #if os(tvOS)
    private static let ring: CGFloat = 54, line = Font.system(size: 28), small = Font.system(size: 24), dim = Font.system(size: 21), width: CGFloat = 900
    #else
    private static let ring: CGFloat = 30, line = Font.system(size: 16), small = Font.system(size: 14), dim = Font.system(size: 12), width: CGFloat = 320
    #endif
    var body: some View {
        GeometryReader { room in
            sign(room.size.height).frame(width: room.size.width, height: room.size.height)
        }
    }
    @ViewBuilder private func top(_ words: PlaybackWait.Words, _ room: CGFloat) -> some View {
        let name = WaitingFigure.name(turn: words.turn)
        if black, let pictures = WaitingFigureView.pictures(name) {
            WaitingFigureView(name: name, pictures: pictures, height: WaitingFigureView.height(in: room), still: still)
            // Standing still she says nothing of the wait: something has to turn.
            if still { DotSpinner(size: Self.ring * 0.6) }
        } else { DotSpinner(size: Self.ring) }
    }
    private func sign(_ room: CGFloat) -> some View {
        ZStack {
            if let words {
                VStack(spacing: Self.ring * 0.4) {
                    top(words, room)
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
