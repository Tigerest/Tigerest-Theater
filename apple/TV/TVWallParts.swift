import AppleCore
import SwiftUI

// What the anime wall and the walls the server lists have in common: the rail
// of filters on the left, the shortcuts and conditions above the cards, and
// what a long press on a card offers. `area` begins the identifiers.

/// The filters of a wall.
struct TVWallRail: View {
    let groups: [TVAnimeFilterGroup]
    let expanded: Set<String>
    let area: String
    let unit: String
    let focused: FocusState<String?>.Binding
    let toggleGroup: (String) -> Void
    let toggle: (String) -> Void
    var mode: (TVAnimeTagMode) -> Void = { _ in }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(groups) { group in
                    let open = expanded.contains(group.id), picked = group.options.filter(\.selected).count
                    Button { toggleGroup(group.id) } label: {
                        HStack(spacing: 10) {
                            Text(group.title).font(.system(size: 20, weight: .semibold))
                            if picked > 0 { TVAnimeChosenCount(count: picked) }
                            Spacer(minLength: 8)
                            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 14))
                        }
                    }
                    .buttonStyle(TVAnimeRowStyle(heading: true)).focusEffectDisabled()
                    .focused(focused, equals: area + ".group." + group.id)
                    .accessibilityIdentifier(area + ".group." + group.id)
                    .accessibilityValue(open ? "展开" : "收起")
                    if open, !group.modes.isEmpty { modes(of: group) }
                    if open {
                        ForEach(group.options) { option in
                            Button { toggle(option.id) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: option.selected ? "checkmark.square.fill" : "square").font(.system(size: 17))
                                    Text(option.title).lineLimit(1)
                                    Spacer(minLength: 8)
                                    if let count = option.count { Text("\(count)").font(.system(size: 16, design: .monospaced)) }
                                }
                                .font(.system(size: 19))
                            }
                            // An option that would leave nothing is greyed, and stays in reach.
                            .buttonStyle(TVAnimeRowStyle(selected: option.selected, dimmed: option.count == 0 && !option.selected)).focusEffectDisabled()
                            .focused(focused, equals: area + ".filter." + option.id)
                            .accessibilityIdentifier(area + ".filter." + option.id)
                            .accessibilityLabel(option.title)
                            .accessibilityValue((option.selected ? "已选，" : "") + (option.count.map { "\($0) \(unit)" } ?? ""))
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
        }
        .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.06), lineWidth: 1))
    }

    /// The tags' switch, between the heading and the options: up and down reach it, left and right go along it.
    private func modes(of group: TVAnimeFilterGroup) -> some View {
        HStack(spacing: 6) {
            ForEach(group.modes) { option in
                Button { if let value = TVAnimeTagMode(rawValue: option.id) { mode(value) } } label: {
                    Text(option.title).font(.system(size: 16, weight: option.selected ? .semibold : .regular)).lineLimit(1).fixedSize()
                }
                .buttonStyle(TVAnimePillStyle(selected: option.selected, compact: true)).focusEffectDisabled()
                .focused(focused, equals: area + ".tagmode." + option.id)
                .accessibilityIdentifier(area + ".tagmode." + option.id)
                .accessibilityLabel(group.title + "的选法：" + option.title)
                .accessibilityValue(option.selected ? "已选" : "")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
    }
}

/// The shortcuts above the cards.
struct TVWallPresets: View {
    let presets: [TVAnimeOption]
    let area: String
    let focused: FocusState<String?>.Binding
    let choose: (String) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(presets) { preset in
                    Button { choose(preset.id) } label: {
                        HStack(spacing: 8) {
                            Text(preset.title)
                            if let count = preset.count { Text("\(count)").font(.system(size: 17, design: .monospaced)).opacity(0.7) }
                        }
                    }
                    .buttonStyle(TVAnimePillStyle(selected: preset.selected)).focusEffectDisabled()
                    .focused(focused, equals: area + ".preset." + preset.id)
                    .accessibilityIdentifier(area + ".preset." + preset.id)
                    .accessibilityValue(preset.selected ? "已选" : "")
                }
            }
            .font(.system(size: 20, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 6)
        }
        .scrollClipDisabled()
    }
}

/// The conditions in force, each with a cross.
struct TVWallConditions: View {
    let chosen: [TVAnimeOption]
    let area: String
    let focused: FocusState<String?>.Binding
    let remove: (String) -> Void
    let clear: () -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(chosen) { option in
                    Button { remove(option.id) } label: {
                        HStack(spacing: 8) { Text(option.title); Image(systemName: "xmark").font(.system(size: 13, weight: .bold)) }
                    }
                    .buttonStyle(TVAnimePillStyle(selected: true)).focusEffectDisabled()
                    .focused(focused, equals: area + ".chosen." + option.id)
                    .accessibilityIdentifier(area + ".chosen." + option.id)
                    .accessibilityLabel("去掉条件：" + option.title)
                }
                Button("清除", action: clear)
                    .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                    .focused(focused, equals: area + ".clear").accessibilityIdentifier(area + ".clear")
            }
            .font(.system(size: 18, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }
}

/// The name of the library; pressed, it changes over to another one.
struct TVWallTitle: View {
    @Environment(\.tvAccent) private var accent
    let title: String
    @ObservedObject var app: TVAppModel
    let focused: FocusState<String?>.Binding
    @State private var choosing = false
    var body: some View {
        Rectangle().fill(accent.color).frame(width: 4, height: 34)
        let current = app.currentPage.map { TVMedia.id($0.item) }
        let others = app.wallLibraries.contains { TVMedia.id($0) != current }
        if others, app.pages.count == 1 {
            Button { choosing = true } label: {
                HStack(spacing: 10) { Text(title).lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 17)) }
                    .font(.system(size: 34, weight: .bold))
            }
            .buttonStyle(TVAnimePillStyle(compact: true)).focusEffectDisabled()
            .focused(focused, equals: "tv.wall.library").accessibilityIdentifier("tv.wall.library").accessibilityLabel(title + "，换一个片库")
            .confirmationDialog("片库", isPresented: $choosing) {
                ForEach(app.wallLibraries, id: \.self.wallID) { library in
                    Button((library.wallID == current ? "✓ " : "") + TVMedia.title(library)) { Task { await app.switchLibrary(library.wallID) } }
                }
            }
        } else { Text(title).font(.system(size: 34, weight: .bold)).lineLimit(1) }
    }
}
private extension JSONValue { var wallID: String { TVMedia.id(self) } }

/// 升序 and 降序, under the orders in the same list.
struct TVWallDirections: View {
    let way: SortDirection
    let choose: (SortDirection) -> Void
    var body: some View {
        ForEach([SortDirection.ascending, .descending], id: \.rawValue) { direction in
            Button((way == direction ? "✓ " : "") + direction.title + " " + direction.arrow) { choose(direction) }
        }
    }
}

/// Where the cards would be: that there are none, and what can be done about it.
struct TVWallMessage: View {
    let text: String
    var symbol = "sparkle.magnifyingglass"
    let id: String
    var action: String?
    /// There is nothing else on the page: the remote goes to what can be done at once.
    var alone = false
    let focused: FocusState<String?>.Binding
    var perform: () -> Void = {}
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: symbol).font(.system(size: 60)).foregroundStyle(.secondary)
            Text(text).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).accessibilityIdentifier(id)
            if let action {
                Button(action, action: perform).buttonStyle(TVAnimePillStyle()).focusEffectDisabled().font(.system(size: 22, weight: .medium))
                    .focused(focused, equals: id + ".action").accessibilityIdentifier(id + ".action")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .task { if alone { await Task.yield(); focused.wrappedValue = id + ".action" } }
    }
}

/// Watched and favorite in the list a long press opens, for what the server keeps them of.
struct TVWorkMarks: View {
    let item: JSONValue
    @ObservedObject var app: TVAppModel
    @Binding var confirming: JSONValue?
    static let films: Set<String> = ["Movie", "Video", "MusicVideo", "Episode"], series: Set<String> = ["Series", "Season"]
    var body: some View {
        let type = item["Type"].string ?? "", data = item["UserData"], played = data["Played"].bool == true, favorite = data["IsFavorite"].bool == true
        if data != .null {
            if Self.films.contains(type) || Self.series.contains(type) {
                Button(played ? "标为未看" : "标为已看") {
                    // Every episode of a series changes: that is asked first.
                    if Self.series.contains(type) { confirming = item } else { Task { await app.mark(item, played: !played) } }
                }
            }
            if type != "Folder" { Button(favorite ? "取消收藏" : "收藏") { Task { await app.mark(item, favorite: !favorite) } } }
        }
    }
}

/// Asks before a whole series or season is marked.
struct TVPlayedQuestion: ViewModifier {
    @Environment(\.tvAccent) private var accent
    @Binding var item: JSONValue?
    let app: TVAppModel
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } })) {
            if let item {
                let played = item["UserData"]["Played"].bool == true, scope = item["Type"].string == "Season" ? "这一季" : "整部作品"
                TVPlayedConfirm(title: "将\(scope)标为\(played ? "未看" : "已看")？",
                                message: played ? "其中每一集的观看记录都会清除。" : "其中每一集都会记为已看，未看完的进度也会清除。",
                                action: played ? "全部标为未看" : "全部标为已看", destructive: played) { Task { await app.mark(item, played: !played) } }
                    .environment(\.tvAccent, accent)
            }
        }
    }
}

/// What came of something, for a moment at the foot of the screen.
struct TVNotice: View {
    let text: String?
    var body: some View {
        ZStack {
            if let text {
                Text(text).font(.system(size: 24, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, 30).padding(.vertical, 16)
                    .background(Color(white: 0.13).opacity(0.96), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.14), lineWidth: 1))
                    .frame(maxWidth: 1100).padding(.bottom, 48)
                    .transition(.opacity).accessibilityIdentifier("tv.notice")
            }
        }
        .animation(.easeOut(duration: 0.2), value: text)
    }
}
