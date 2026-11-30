import AppleCore
import SwiftUI

/// Where the parts of the screen the tour lights are, by identifier.
struct TVTourFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks a part of the screen the usage tour can light.
    func tvTourTarget(_ id: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: TVTourFrames.self, value: [id: proxy.frame(in: .global)])
        })
    }
}

/// The lit area: the dimmed screen with a rounded hole. An empty rectangle
/// (a card in the middle of the screen) dims everything.
private struct TVTourDim: Shape {
    var spot: CGRect
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(spot.minX, spot.minY), AnimatablePair(spot.width, spot.height)) }
        set { spot = CGRect(x: newValue.first.first, y: newValue.first.second, width: newValue.second.first, height: newValue.second.second) }
    }
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if spot.width > 1, spot.height > 1 { path.addRoundedRect(in: spot, cornerSize: CGSize(width: TVTourView.radius, height: TVTourView.radius)) }
        return path
    }
}

/// The usage tour on Apple TV, with the look of native/onboardingTour.js: the
/// screen dims, the part being explained stays lit and a bubble beside it
/// explains it. Left and right change cards, up and down move between the
/// card's buttons, select presses the focused one and Back leaves (or, for a
/// new user, goes back a card). Shown over the home page as a clear cover, so
/// nothing under it takes the remote.
struct TVTourView: View {
    static let radius: CGFloat = 18
    let tour: TVTour
    /// Where the parts of the screen are, in the screen's coordinates.
    let frames: [String: CGRect]
    let act: ((inout TVTour) -> Void) -> Void
    @FocusState private var focused: Bool
    @State private var bubbleSize = CGSize.zero
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dim = Color(red: 6 / 255, green: 7 / 255, blue: 10 / 255).opacity(0.66)
    private static let background = Color(red: 24 / 255, green: 23 / 255, blue: 21 / 255).opacity(0.98)
    private static let border = Color(red: 239 / 255, green: 195 / 255, blue: 110 / 255).opacity(0.32)
    private static let titleColor = Color(red: 0xf1 / 255, green: 0xec / 255, blue: 0xe3 / 255)
    private static let bodyColor = Color(red: 0xd6 / 255, green: 0xcf / 255, blue: 0xc2 / 255)
    private static let muted = Color(red: 0xa3 / 255, green: 0x9b / 255, blue: 0x8d / 255)
    private static let accent = Color(red: 0xef / 255, green: 0xc3 / 255, blue: 0x6e / 255)
    private static let accentText = Color(red: 0x1d / 255, green: 0x19 / 255, blue: 0x12 / 255)
    private static let bubbleWidth: CGFloat = 780

    var body: some View {
        GeometryReader { screen in
            let bounds = CGRect(origin: .zero, size: screen.size)
            let spot = Self.spot(for: tour.step, frames: frames, in: bounds)
            let placed = Self.place(bubbleSize, beside: spot, in: bounds)
            ZStack(alignment: .topLeading) {
                TVTourDim(spot: spot ?? CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0))
                    .fill(Self.dim, style: FillStyle(eoFill: true))
                if let spot {
                    RoundedRectangle(cornerRadius: Self.radius).stroke(Self.accent, lineWidth: 3)
                        .frame(width: spot.width, height: spot.height)
                        .position(x: spot.midX, y: spot.midY)
                        .accessibilityHidden(true)
                }
                if let pointer = Self.pointer(of: placed, toward: spot) {
                    // The half of it under the bubble is covered: what shows points at the lit area.
                    Rectangle().fill(Self.background).overlay(Rectangle().stroke(Self.border, lineWidth: 2))
                        .frame(width: 26, height: 26).rotationEffect(.degrees(45))
                        .position(pointer)
                        .accessibilityHidden(true)
                }
                bubble
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { bubbleSize = $0 }
                    .position(x: placed.midX, y: placed.midY)
                    // In place once measured, then gliding between cards.
                    .opacity(bubbleSize == .zero ? 0 : 1)
            }
            .animation(reduceMotion || bubbleSize == .zero ? nil : .easeOut(duration: 0.3), value: tour.index)
        }
        .ignoresSafeArea()
        // The cover itself appears without the system's transition; the tour fades in.
        .opacity(shown ? 1 : 0)
        .onMoveCommand { direction in
            switch direction {
            case .left: act { $0.back() }
            case .right: act { $0.forward() }
            case .up, .down: act { $0.moveFocus() }
            @unknown default: break
            }
        }
        .onExitCommand { act { $0.exit() } }
        .onAppear {
            focused = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { shown = true }
        }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tour.step.title).font(.system(size: 38, weight: .bold)).foregroundStyle(Self.titleColor)
                .accessibilityIdentifier("tv.tour.title")
            Text(tour.step.body).font(.system(size: 29)).lineSpacing(9).foregroundStyle(Self.bodyColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tv.tour.body")
            HStack(spacing: 18) {
                Text(tour.count).font(.system(size: 25).monospacedDigit()).foregroundStyle(Self.muted)
                    .accessibilityIdentifier("tv.tour.count")
                Spacer(minLength: 24)
                ForEach(tour.actions, id: \.self) { action in pill(action) }
            }
            .padding(.top, 16)
            // One focusable host takes the remote, so left and right change
            // cards instead of moving between two buttons side by side.
            .background {
                Button { act { $0.press() } } label: { Color.clear }
                    .buttonStyle(TVTourHostStyle()).focusEffectDisabled()
                    .focused($focused)
                    .accessibilityIdentifier("tv.tour.host")
                    .accessibilityLabel(tour.step.title + "。" + tour.step.body)
                    .accessibilityValue(tour.title(tour.focus))
                    .accessibilityHint("左右切换，上下选择按钮")
            }
        }
        .padding(.horizontal, 38).padding(.vertical, 32)
        .frame(width: Self.bubbleWidth, alignment: .leading)
        .background(Self.background, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Self.border, lineWidth: 2))
        .shadow(color: .black.opacity(0.45), radius: 40, y: 18)
    }

    private func pill(_ action: TVTour.Action) -> some View {
        let primary = action == .next, selected = tour.focus == action
        return Text(tour.title(action)).font(.system(size: 28, weight: .semibold))
            .foregroundStyle(primary ? Self.accentText : Self.titleColor)
            .padding(.horizontal, 30).padding(.vertical, 13)
            .background(primary ? Self.accent : Color.white.opacity(selected ? 0.2 : 0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(selected ? Self.titleColor : .clear, lineWidth: 3).padding(-6))
            .scaleEffect(selected ? 1.06 : 1)
            .opacity(selected || tour.actions.count == 1 ? 1 : 0.72)
            .animation(.easeOut(duration: 0.15), value: selected)
            .accessibilityIdentifier("tv.tour." + String(describing: action))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The lit area of a step: around everything it names that is on screen.
    static func spot(for step: TVTour.Step, frames: [String: CGRect], in bounds: CGRect) -> CGRect? {
        let found = step.targets.compactMap { frames[$0] }.filter { $0.width > 1 && $0.height > 1 && $0.intersects(bounds) }
        guard var union = found.first else { return nil }
        for frame in found.dropFirst() { union = union.union(frame) }
        let lit = union.insetBy(dx: -12, dy: -12).intersection(bounds.insetBy(dx: 8, dy: 8))
        return lit.width > 12 && lit.height > 12 ? lit : nil
    }

    /// The bubble's frame: under, over, right or left of the lit area, where
    /// it fits without covering it; otherwise in the middle of the screen.
    static func place(_ size: CGSize, beside spot: CGRect?, in bounds: CGRect) -> CGRect {
        let middle = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        guard let spot, size.width > 0, size.height > 0 else { return middle }
        let gap: CGFloat = 26, margin: CGFloat = 48
        let room = bounds.insetBy(dx: margin, dy: margin)
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max(value, low), max(low, high)) }
        let x = clamp(spot.midX - size.width / 2, room.minX, room.maxX - size.width)
        let y = clamp(spot.midY - size.height / 2, room.minY, room.maxY - size.height)
        let candidates = [
            CGRect(x: x, y: spot.maxY + gap, width: size.width, height: size.height),
            CGRect(x: x, y: spot.minY - gap - size.height, width: size.width, height: size.height),
            CGRect(x: spot.maxX + gap, y: y, width: size.width, height: size.height),
            CGRect(x: spot.minX - gap - size.width, y: y, width: size.width, height: size.height),
        ]
        return candidates.first { room.contains($0) } ?? middle
    }

    /// Where the bubble's pointer sits: in the middle of the edge that faces
    /// the lit area, as near its centre as the bubble's corners allow. None
    /// for a card in the middle of the screen.
    static func pointer(of bubble: CGRect, toward spot: CGRect?) -> CGPoint? {
        guard let spot, bubble.width > 120, bubble.height > 120, !bubble.intersects(spot) else { return nil }
        let x = min(max(spot.midX, bubble.minX + 48), bubble.maxX - 48), y = min(max(spot.midY, bubble.minY + 48), bubble.maxY - 48)
        if bubble.minY >= spot.maxY { return CGPoint(x: x, y: bubble.minY) }
        if bubble.maxY <= spot.minY { return CGPoint(x: x, y: bubble.maxY) }
        if bubble.minX >= spot.maxX { return CGPoint(x: bubble.minX, y: y) }
        if bubble.maxX <= spot.minX { return CGPoint(x: bubble.maxX, y: y) }
        return nil
    }
}

/// The tour's focus host draws nothing; the card shows which button is focused.
private struct TVTourHostStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
    }
}
