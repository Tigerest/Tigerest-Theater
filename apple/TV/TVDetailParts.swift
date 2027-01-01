import AppleCore
import CoreText
import SwiftUI
import UIKit

/// The page colours of the v3 design (README 视觉规则).
enum TVDetailPalette {
    /// #10131A, the page.
    static let page = Color(red: 16 / 255, green: 19 / 255, blue: 26 / 255)
    /// #191E28, panels on the page.
    static let surface = Color(red: 25 / 255, green: 30 / 255, blue: 40 / 255)
    /// #F6F8FC and #A6AEBD, main and secondary text.
    static let text = Color(red: 246 / 255, green: 248 / 255, blue: 252 / 255)
    static let muted = Color(red: 166 / 255, green: 174 / 255, blue: 189 / 255)
}

/// Titles on the detail pages are set in Songti, as on the other clients.
/// tvOS does not carry it but downloads it on request from Apple's font
/// assets; until it is here, or if it never comes, the system font stands in.
@MainActor final class TVTitleFont: ObservableObject {
    static let shared = TVTitleFont()
    static let name = "STSongti-SC-Bold"
    @Published private(set) var ready: Bool
    private var asked = false
    private init() { ready = UIFont(name: Self.name, size: 12) != nil }

    func request() {
        guard !ready, !asked else { return }
        asked = true
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: Self.name] as CFDictionary)
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler([descriptor] as CFArray, nil) { state, _ in
            if state == .didFinish {
                Task { @MainActor in TVTitleFont.shared.ready = UIFont(name: TVTitleFont.name, size: 12) != nil }
            }
            return true
        }
    }

    func font(size: CGFloat) -> Font {
        ready ? .custom(Self.name, size: size) : .system(size: size * 0.92, weight: .bold)
    }
}

/// The detail page's picture across the top right of the screen, behind the
/// header, fading into the page on the left and below. It moves up with the
/// page as it scrolls.
struct TVDetailBackdrop: View {
    let url: URL?
    /// How much of the screen's width the picture covers.
    let widthFraction: CGFloat
    let scroll: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width * widthFraction
            let height = geometry.size.height * 0.74
            let page = TVDetailPalette.page
            ZStack(alignment: .topTrailing) {
                page
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.35))) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
                }
                .id(url)
                .frame(width: width, height: height).clipped()
                .overlay {
                    LinearGradient(stops: [.init(color: page, location: 0), .init(color: page.opacity(0.8), location: 0.16),
                                           .init(color: page.opacity(0), location: 0.52)], startPoint: .leading, endPoint: .trailing)
                }
                .overlay {
                    LinearGradient(stops: [.init(color: page.opacity(0), location: 0.42), .init(color: page.opacity(0.72), location: 0.78),
                                           .init(color: page, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .offset(y: -min(max(0, scroll), height))
                // The header's buttons sit on the picture: shade the whole top edge.
                LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom).frame(height: 190)
                    .offset(y: -min(max(0, scroll), 190))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The white capsule of a detail page's main action. Focus lifts it and rings
/// it in the theme colour; the button itself stays white.
struct TVPrimaryCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    private struct Face: View {
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @Environment(\.tvAccent) private var accent
        let configuration: Configuration
        var body: some View {
            configuration.label
                .foregroundStyle(TVAccent.ink)
                .padding(.horizontal, 36).frame(height: 76)
                .background(Capsule().fill(Color.white))
                .overlay(Capsule().stroke(accent.color, lineWidth: focused ? 4 : 0).padding(-8))
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.06 : 1)
                .shadow(color: .black.opacity(focused ? 0.45 : 0.2), radius: focused ? 22 : 8, y: focused ? 10 : 3)
                .opacity(enabled ? 1 : 0.55)
                .animation(.easeOut(duration: 0.16), value: focused)
        }
    }
}

/// A round button beside the main action: from the start, favorite, watched,
/// more. `on` draws its state in the theme colour; focus fills it.
struct TVRoundButtonStyle: ButtonStyle {
    var on = false
    var waiting = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, style: self) }
    private struct Face: View {
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @Environment(\.tvAccent) private var accent
        let configuration: Configuration
        let style: TVRoundButtonStyle
        var body: some View {
            configuration.label
                .font(.system(size: 29, weight: .semibold))
                .foregroundStyle(focused ? TVAccent.ink : style.on ? accent.color : TVDetailPalette.text)
                .frame(width: 76, height: 76)
                .background(Circle().fill(focused ? accent.color : Color.white.opacity(0.13)))
                .overlay(Circle().stroke(style.on && !focused ? accent.color.opacity(0.55) : .white.opacity(0.1), lineWidth: 1.5))
                .scaleEffect(configuration.isPressed ? 0.95 : focused ? 1.1 : 1)
                .opacity(!enabled || style.waiting ? 0.5 : 1)
                .animation(.easeOut(duration: 0.16), value: focused)
        }
    }
}

/// A season to choose on an episode's page.
struct TVSeasonChipStyle: ButtonStyle {
    var selected = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected) }
    private struct Face: View {
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @Environment(\.tvAccent) private var accent
        let configuration: Configuration
        let selected: Bool
        var body: some View {
            configuration.label
                .foregroundStyle(focused ? TVAccent.ink : selected ? accent.color : TVDetailPalette.text)
                .padding(.horizontal, 26).frame(minHeight: 64)
                .background(Capsule().fill(focused ? accent.color : selected ? accent.color.opacity(0.16) : Color.white.opacity(0.07)))
                .overlay(Capsule().stroke(selected && !focused ? accent.color.opacity(0.7) : .clear, lineWidth: 2))
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.05 : 1)
                .opacity(enabled ? 1 : 0.6)
                .animation(.easeOut(duration: 0.14), value: focused)
        }
    }
}

/// An episode in a season's grid: its own 16:9 still, the number and title
/// under it, then what has been watched of it.
struct TVEpisodeCard: View {
    let item: JSONValue
    let imageURL: URL?
    var current = false
    var focused = false
    @Environment(\.tvAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TVArtwork(url: imageURL, symbol: "play.rectangle.fill")
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if TVMedia.watchState(item) == .played {
                        Image(systemName: "checkmark").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(Circle().fill(.black.opacity(0.62))).padding(10)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if current {
                        Text("当前集").font(.system(size: 18, weight: .bold)).foregroundStyle(TVAccent.ink)
                            .padding(.horizontal, 11).padding(.vertical, 6).background(accent.color, in: RoundedRectangle(cornerRadius: 7)).padding(10)
                    } else if let runtime = Self.runtime(item) {
                        Text(runtime).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 7)).padding(10)
                    }
                }
                .overlay(alignment: .bottom) { TVWatchProgress(state: TVMedia.watchState(item)) }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                // Only the focus draws a ring; the current episode keeps its
                // 当前集 tag and its progress, so the two never look alike.
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? accent.color : .white.opacity(0.08),
                                                                   lineWidth: focused ? 5 : 1).padding(focused ? -7 : 0))
                .scaleEffect(focused ? 1.05 : 1)
                .shadow(color: .black.opacity(focused ? 0.5 : 0), radius: 20, y: 10)
                .animation(.easeOut(duration: 0.16), value: focused)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if let number = Self.number(item) {
                        Text(number).font(.system(size: 22, weight: .semibold)).monospacedDigit().foregroundStyle(TVDetailPalette.muted)
                    }
                    Text(TVMedia.title(item)).font(.system(size: 23, weight: .bold)).foregroundStyle(TVDetailPalette.text).lineLimit(1)
                }
                Text(Self.progress(item)).font(.system(size: 19))
                    .foregroundStyle(Self.isPartial(item) ? accent.color : TVDetailPalette.muted)
            }
            .padding(.horizontal, 4)
        }
    }

    /// "04" for episode 4, "04–05" for a double episode.
    static func number(_ item: JSONValue) -> String? {
        guard let first = item["IndexNumber"].number, first.isFinite, first >= 0, first <= 9999 else { return nil }
        if let last = item["IndexNumberEnd"].number, last.isFinite, last > first, last <= 9999 {
            return String(format: "%02d–%02d", Int(first), Int(last))
        }
        return String(format: "%02d", Int(first))
    }

    static func progress(_ item: JSONValue) -> String {
        switch TVMedia.watchState(item) {
        case .played: return "已看完"
        case .partial(let fraction):
            let seconds = TVMedia.resumeSeconds(item)
            return seconds > 0 ? "已看到 " + TVMedia.time(seconds) : "已看 \(Int((fraction * 100).rounded()))%"
        default: return "未观看"
        }
    }

    private static func isPartial(_ item: JSONValue) -> Bool {
        if case .partial = TVMedia.watchState(item) { return true }
        return false
    }

    /// The running time as a clock, as players show it: 24:00, 1:02:10.
    static func runtime(_ item: JSONValue) -> String? {
        guard let ticks = item["RunTimeTicks"].number, ticks.isFinite, ticks > 0 else { return nil }
        return TVMedia.time(ticks / 10_000_000)
    }
}

/// The words of a detail page's facts line.
enum TVDetailText {
    /// "第 1 季 · 第 4 集"; a specials season says 特别篇.
    static func episodePosition(_ item: JSONValue) -> String? {
        guard item["Type"].string == "Episode", let number = whole(item["IndexNumber"]) else { return nil }
        var episode = "第 \(number) 集"
        if let last = whole(item["IndexNumberEnd"]), last > number { episode = "第 \(number)–\(last) 集" }
        guard let season = whole(item["ParentIndexNumber"]) else { return episode }
        return (season == 0 ? "特别篇" : "第 \(season) 季") + " · " + episode
    }

    /// The episode on 继续观看: "第 4 集", or with its season when that is not
    /// the first and the page is not already that season's.
    /// `everySeason` names season 1 too, for a series with more than one.
    static func episodeShort(_ item: JSONValue, naming season: Bool = true, everySeason: Bool = false) -> String? {
        guard let number = whole(item["IndexNumber"]) else { return nil }
        guard season else { return "第 \(number) 集" }
        switch whole(item["ParentIndexNumber"]) {
        case 0: return "特别篇 第 \(number) 集"
        case let season? where season > 1 || (season == 1 && everySeason): return "第 \(season) 季 第 \(number) 集"
        default: return "第 \(number) 集"
        }
    }

    /// "45 分钟", "1 小时 50 分钟".
    static func duration(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 60 else { return nil }
        let minutes = Int(min(seconds, 6_000_000) / 60)
        return minutes >= 60 ? "\(minutes / 60) 小时" + (minutes % 60 > 0 ? " \(minutes % 60) 分钟" : "") : "\(minutes) 分钟"
    }

    /// "2023 年 9 月 29 日" from the date part of the server's timestamp.
    static func date(_ value: String?) -> String? {
        guard let value, value.count >= 10 else { return nil }
        let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return "\(parts[0]) 年 \(parts[1]) 月 \(parts[2]) 日"
    }

    private static func whole(_ value: JSONValue) -> Int? {
        guard let number = value.number, number.isFinite, number >= 0, number <= 9999, number.rounded() == number else { return nil }
        return Int(number)
    }
}

/// Asks before a whole season or work is marked. 取消 comes first and holds
/// the focus when this opens, so pressing twice in a row changes nothing; Back
/// cancels too, and only moving to the action and pressing it writes, once.
struct TVPlayedConfirm: View {
    let title: String
    let message: String
    let action: String
    let destructive: Bool
    let perform: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: String?
    @State private var done = false

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: 38, weight: .bold)).foregroundStyle(TVDetailPalette.text)
                .multilineTextAlignment(.center)
            Text(message).font(.system(size: 26)).foregroundStyle(TVDetailPalette.muted)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
            VStack(spacing: 18) {
                Button { dismiss() } label: { Text("取消").frame(maxWidth: .infinity) }
                    .focused($focused, equals: "cancel")
                Button {
                    guard !done else { return }
                    done = true; perform(); dismiss()
                } label: {
                    Text(action).frame(maxWidth: .infinity)
                        .foregroundStyle(destructive ? Color(red: 1, green: 0.36, blue: 0.36) : TVDetailPalette.text)
                }
                .focused($focused, equals: "confirm")
            }
            .padding(.top, 40)
        }
        .padding(.horizontal, 48).padding(.vertical, 44)
        .frame(width: 720)
        .background(RoundedRectangle(cornerRadius: 40, style: .continuous).fill(Color(red: 0.09, green: 0.09, blue: 0.11).opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationBackground(Color.black.opacity(0.6))
        .defaultFocus($focused, "cancel")
        .onAppear { focused = "cancel" }
        .onExitCommand { dismiss() }
        .accessibilityIdentifier("tv.detail.confirm")
    }
}

/// The files there are of a film. The system's dialog has no room for what tells them apart.
struct TVVersionChoices: View {
    let versions: [EmbyMediaVersion]
    let chosen: String?
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tvAccent) private var accent
    @FocusState private var focused: Int?
    private var first: Int { versions.firstIndex { $0.id == chosen } ?? 0 }

    var body: some View {
        Group { if versions.count < 7 { list } else { ScrollView { list }.frame(height: 860) } }
        .frame(width: 1000)
        .background(RoundedRectangle(cornerRadius: 40, style: .continuous).fill(Color(red: 0.09, green: 0.09, blue: 0.11).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 40, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationBackground(Color.black.opacity(0.6))
        .tint(accent.color)
        .defaultFocus($focused, first).onAppear { focused = first }
        .onExitCommand { dismiss() }
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("选择版本").font(.system(size: 38, weight: .bold)).foregroundStyle(TVDetailPalette.text).padding(.bottom, 12)
            ForEach(Array(versions.enumerated()), id: \.offset) { at, one in
                Button { choose(one.id); dismiss() } label: {
                    HStack(spacing: 22) {
                        Image(systemName: one.id == chosen ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(one.name).font(.system(size: 28, weight: .semibold)).lineLimit(2)
                            if !one.note.isEmpty { Text(one.note).font(.system(size: 22)).opacity(0.7).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 10).multilineTextAlignment(.leading)
                }
                .buttonStyle(TVAnimeRowStyle()).focusEffectDisabled().focused($focused, equals: at)
                .accessibilityIdentifier("tv.version.\(at)").accessibilityValue(one.id == chosen ? "已选" : "")
            }
        }
        .padding(.horizontal, 48).padding(.vertical, 44)
    }
}
