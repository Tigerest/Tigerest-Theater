import SwiftUI
import AppleCore

/// What a button of the player's bar opens. The bar stays while one is open.
enum PlayerPanel: Hashable { case queue, speed, subtitles, audio, more }

/// One row of a panel's list.
struct PlayerChoice: Identifiable { let id: String, title: String, chosen: Bool; let action: () -> Void }

/// The words of the bar on a quiet plate, wide enough for a thumb, as on Android.
struct PlayerActionLabel: View {
    let title: String, symbol: String
    /// `full`: with a picture; `words`: without; `small`: as wide as a thumb needs; `fills`: a third of the row.
    enum Size { case full, words, small, fills }
    var size = Size.full
    var body: some View {
        HStack(spacing: 6) {
            if size == .full || size == .fills { Image(systemName: symbol).font(.footnote).accessibilityHidden(true) }
            Text(title).lineLimit(1).minimumScaleFactor(size == .fills ? 0.7 : 1).fixedSize(horizontal: size != .fills, vertical: false)
        }
        .padding(.horizontal, size == .fills || size == .small ? 6 : 12).frame(minWidth: 44, maxWidth: size == .fills ? .infinity : nil, minHeight: 44)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12)).contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// A list to choose from, opened at the row in use.
struct PlayerChoiceList: View {
    let title: String
    var empty = ""
    let choices: [PlayerChoice]
    let done: () -> Void
    var body: some View {
        ScrollViewReader { list in
            List {
                if choices.isEmpty { Text(empty).foregroundStyle(.secondary) }
                ForEach(choices) { choice in
                    Button { choice.action(); done() } label: {
                        HStack {
                            Text(choice.title).frame(maxWidth: .infinity, alignment: .leading)
                            if choice.chosen { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
                        }.contentShape(Rectangle())
                    }.id(choice.id).accessibilityAddTraits(choice.chosen ? .isSelected : [])
                }
            }.onAppear { if let id = choices.first(where: \.chosen)?.id { list.scrollTo(id, anchor: .center) } }
        }.playerPanel(title, done: done)
    }
}

extension View {
    /// Every page of a panel closes it; a bar that belongs to the first page alone is gone on the next.
    func playerPanel(_ title: String, done: @escaping () -> Void) -> some View {
        navigationTitle(title).navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成", action: done) } }
    }
}

/// Subtitles earlier or later: a step at a time, or a number.
struct SubtitleOffsetForm: View {
    let current: () -> Double
    let set: (Double) -> Void
    let done: () -> Void
    @State private var text = ""
    @State private var wrong = false
    @FocusState private var typing: Bool
    private func show(_ value: Double) { text = String(format: "%g", (value * 1000).rounded() / 1000); wrong = false }
    private func apply(_ value: Double) { set(value); show(value) }
    var body: some View {
        Form {
            Section {
                HStack {
                    Button { apply(max(-600, current() - 0.5)) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }.accessibilityLabel("提前 0.5 秒")
                    TextField("秒", text: $text).multilineTextAlignment(.center).keyboardType(.numbersAndPunctuation).focused($typing)
                        .submitLabel(.done).onSubmit { typed() }.accessibilityIdentifier("player.subtitleOffset")
                    Button { apply(min(600, current() + 0.5)) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }.accessibilityLabel("延后 0.5 秒")
                }.buttonStyle(.borderless)
                Button("恢复为 0") { typing = false; apply(0) }.disabled(current() == 0)
            } footer: { Text(wrong ? "请输入 -600 到 600 之间的秒数" : "单位是秒。正数让字幕晚一点出现，负数让字幕早一点出现。").foregroundStyle(wrong ? .red : .secondary) }
        }.playerPanel("字幕偏移") { if typed() { done() } }   // stays while the number is wrong, and says so
            .onAppear { show(current()) }
            .onChange(of: typing) { _, now in if !now { typed() } }
    }
    @discardableResult private func typed() -> Bool {
        guard let value = PlaybackContract.typedSeconds(text, limit: 600) else { wrong = true; return false }
        if value != current() { apply(value) } else { show(value) }
        return true
    }
}

/// Over the page and the player: a film starts in black, with nothing on it but
/// what is waited for. The way back stands in its place in the corner once the
/// wait is long enough to be explained, or as soon as the viewer touches the screen.
struct StartCover: View {
    @ObservedObject var player: PlaybackController
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var touched = false
    var body: some View {
        let black = player.curtain.black
        ZStack {
            StartCurtainView(move: player.curtain.move, still: still)
            if black { Color.clear.contentShape(Rectangle()).onTapGesture { touched = true }.accessibilityHidden(true) }
            WaitingSign(words: black ? player.waiting : nil, black: true, still: still).allowsHitTesting(false)
            if black {
                // Not to be seen yet, but who knows the corner leaves with the first touch: only the
                // arrow is hidden, for a button that is itself as good as transparent takes no touch.
                Button { player.leaveStart() } label: {
                    Image(systemName: "chevron.down").font(.title2).opacity(touched || player.waiting?.note != nil ? 1 : 0)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.86)).accessibilityLabel("退出播放").accessibilityIdentifier("player.start.leave")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, 24).padding(.vertical, 20)
                    .safeAreaPadding()
            }
        }
        .ignoresSafeArea().allowsHitTesting(black)
        .onChange(of: black) { _, _ in touched = false }
    }
}

/// What a film in the middle waits for, beside the controls, where the buttons keep the middle.
struct PlayerLoadingLine: View {
    let words: PlaybackWait.Words, tint: Color
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().tint(tint)
            // Two lines: together they are wider than a phone held upright.
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(words.text).font(.subheadline).monospacedDigit()
                    if let speed = words.speed { Text(speed).font(.footnote).monospacedDigit().foregroundStyle(.white.opacity(0.55)) }
                }
                if let note = words.note { Text(note).font(.footnote).foregroundStyle(.white.opacity(0.7)) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
            .padding(.horizontal, 14).padding(.vertical, 7).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 17))
            .accessibilityElement(children: .ignore).accessibilityLabel(words.spoken).accessibilityIdentifier("player.loading").allowsHitTesting(false)
    }
}

/// Messages over the picture, also while the controls are hidden: the page's and the player's, and for a
/// few seconds what the danmaku has to say.
struct PlayerMessages: View {
    @ObservedObject var player: PlaybackController
    @ObservedObject var danmaku: DanmakuRepository
    /// The picture's format or a hint of the interpolation, in the corner; the messages stand below it.
    let corner: String
    let danmakuShownInBar: Bool
    @State private var status = ""
    private func pill(_ text: String) -> some View {
        Text(text).font(.subheadline).multilineTextAlignment(.center).lineLimit(3)
            .padding(.horizontal, 16).padding(.vertical, 10).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12)).frame(maxWidth: 572)
    }
    var body: some View {
        VStack(spacing: 8) {
            if !corner.isEmpty {
                Text(corner).font(.footnote.monospacedDigit()).multilineTextAlignment(.leading)
                    .padding(.horizontal, 14).padding(.vertical, 10).background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .leading).transition(.opacity).accessibilityIdentifier("dynamicRangeNotice")
            }
            if let message = player.message { pill(message.text).accessibilityIdentifier("player.message") }
            if !status.isEmpty && !danmakuShownInBar { pill(status).accessibilityIdentifier("danmakuNotice") }
            Spacer()
        }
        .padding(.top, 72).padding(.horizontal, 24).allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: player.message).animation(.easeOut(duration: 0.2), value: status)
        .task(id: player.message?.id) {
            guard let message = player.message else { return }
            AccessibilityNotification.Announcement(message.text).post()
            do { try await Task.sleep(for: .seconds(message.seconds)) } catch { return }
            player.said(message.id)
        }
        .task(id: danmaku.status) {
            status = danmaku.status
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            status = ""
        }
    }
}
