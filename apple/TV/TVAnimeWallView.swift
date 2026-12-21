import AppleCore
import SwiftUI

private let animeRed = Color(red: 0.92, green: 0.34, blue: 0.32)

/// The anime wall of one library (design of 2026-12-04, section 7), drawn for
/// the remote: the filters are a rail on the left, the focus on a card brings
/// up the info bar, and a long press on a card offers what the info bar names.
/// It draws what TVAnimeWallModel holds and decides nothing itself.
struct TVAnimeWallView: View {
    @Environment(\.tvAccent) private var accent
    @ObservedObject var app: TVAppModel
    @ObservedObject var wall: TVAnimeWallModel
    @FocusState private var focused: String?
    @State private var searchText = ""
    @State private var choosingSort = false
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 26, alignment: .top), count: 6)

    var body: some View {
        if wall.screen == .schedule {
            TVAnimeScheduleView(app: app, wall: wall)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                topBar.focusSection()
                HStack(alignment: .top, spacing: 28) {
                    filters.frame(width: 300).focusSection()
                    VStack(alignment: .leading, spacing: 12) {
                        presets.focusSection()
                        if !wall.arrangement.chosen.isEmpty { chosen.focusSection() }
                        results.focusSection()
                    }
                }
            }
            // Coming in, and coming back from a work or the schedule, the focus is on the card last looked at.
            .defaultFocus($focused, (wall.focusRequest?.id ?? wall.selectedID).map { "tv.anime.card." + $0 }, priority: .userInitiated)
            .onAppear {
                searchText = wall.query.search
                focused = (wall.focusRequest?.id ?? wall.selectedID).map { "tv.anime.card." + $0 }
                wall.source.revisit()
            }
            // A preset clears the search, and so does 清除全部.
            .onChange(of: wall.query.search) { _, text in if searchText != text { searchText = text } }
            .onChange(of: focused) { _, target in
                if let target, target.hasPrefix("tv.anime.card.") { wall.select(String(target.dropFirst("tv.anime.card.".count))) }
            }
            .confirmationDialog("排序", isPresented: $choosingSort) {
                ForEach(wall.arrangement.sorts) { sort in
                    Button((sort.selected ? "✓ " : "") + sort.title) { wall.setSort(sort.id) }
                }
            }
        }
    }

    // MARK: The top bar

    private var topBar: some View {
        HStack(spacing: 18) {
            Rectangle().fill(accent.color).frame(width: 4, height: 34)
            Text(wall.source.libraryName).font(.system(size: 34, weight: .bold)).lineLimit(1)
            Text(wall.countText + (wall.note.map { " · " + $0 } ?? "")).font(.system(size: 21)).foregroundStyle(.secondary)
                .accessibilityIdentifier("tv.anime.count")
            TextField(wall.source.searchHint, text: $searchText)
                .frame(width: 400)
                .onSubmit { wall.search(searchText) }
                .focused($focused, equals: "tv.anime.search").accessibilityIdentifier("tv.anime.search")
            Spacer(minLength: 12)
            Button { choosingSort = true } label: { Label("排序：" + wall.sortTitle, systemImage: "arrow.up.arrow.down") }
                .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                .focused($focused, equals: "tv.anime.sort").accessibilityIdentifier("tv.anime.sort")
            Button { wall.setLayout(wall.layout == .posters ? .list : .posters) } label: {
                Label(wall.layout == .posters ? "海报" : "列表", systemImage: wall.layout == .posters ? "square.grid.3x2" : "list.bullet")
            }
            .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
            .focused($focused, equals: "tv.anime.layout").accessibilityIdentifier("tv.anime.layout")
            .accessibilityValue(wall.layout == .posters ? "海报" : "列表")
            if let title = wall.source.scheduleTitle {
                Button { wall.openSchedule() } label: { Label(title, systemImage: "calendar") }
                    .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                    .focused($focused, equals: "tv.anime.schedule").accessibilityIdentifier("tv.anime.schedule")
            }
        }
        .font(.system(size: 21, weight: .semibold))
    }

    // MARK: The filters

    private var filters: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(wall.arrangement.groups) { group in
                    let open = wall.expanded.contains(group.id), picked = group.options.filter(\.selected).count
                    Button { wall.toggleGroup(group.id) } label: {
                        HStack(spacing: 10) {
                            Text(group.title).font(.system(size: 20, weight: .semibold))
                            if picked > 0 { TVAnimeChosenCount(count: picked) }
                            Spacer(minLength: 8)
                            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 14))
                        }
                    }
                    .buttonStyle(TVAnimeRowStyle(heading: true)).focusEffectDisabled()
                    .focused($focused, equals: "tv.anime.group." + group.id)
                    .accessibilityIdentifier("tv.anime.group." + group.id)
                    .accessibilityValue(open ? "展开" : "收起")
                    if open, !group.modes.isEmpty {
                        // The tags' switch, between the heading and the options: up and down reach it, left and right go along it.
                        HStack(spacing: 6) {
                            ForEach(group.modes) { mode in
                                Button { if let value = TVAnimeTagMode(rawValue: mode.id) { wall.setTagMode(value) } } label: {
                                    Text(mode.title).font(.system(size: 16, weight: mode.selected ? .semibold : .regular)).lineLimit(1).fixedSize()
                                }
                                .buttonStyle(TVAnimePillStyle(selected: mode.selected, compact: true)).focusEffectDisabled()
                                .focused($focused, equals: "tv.anime.tagmode." + mode.id)
                                .accessibilityIdentifier("tv.anime.tagmode." + mode.id)
                                .accessibilityLabel(group.title + "的选法：" + mode.title)
                                .accessibilityValue(mode.selected ? "已选" : "")
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    if open {
                        ForEach(group.options) { option in
                            Button { wall.toggle(filter: option.id) } label: {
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
                            .focused($focused, equals: "tv.anime.filter." + option.id)
                            .accessibilityIdentifier("tv.anime.filter." + option.id)
                            .accessibilityLabel(option.title)
                            .accessibilityValue((option.selected ? "已选，" : "") + (option.count.map { "\($0) 部" } ?? ""))
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
        }
        .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.06), lineWidth: 1))
    }

    // MARK: The presets and the conditions in force

    private var presets: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(wall.arrangement.presets) { preset in
                    Button { wall.choose(preset: preset.id) } label: {
                        HStack(spacing: 8) {
                            Text(preset.title)
                            if let count = preset.count { Text("\(count)").font(.system(size: 17, design: .monospaced)).opacity(0.7) }
                        }
                    }
                    .buttonStyle(TVAnimePillStyle(selected: preset.selected)).focusEffectDisabled()
                    .focused($focused, equals: "tv.anime.preset." + preset.id)
                    .accessibilityIdentifier("tv.anime.preset." + preset.id)
                    .accessibilityValue(preset.selected ? "已选" : "")
                }
            }
            .font(.system(size: 20, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 6)
        }
        .scrollClipDisabled()
    }

    private var chosen: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(wall.arrangement.chosen) { option in
                    Button { wall.remove(condition: option.id) } label: {
                        HStack(spacing: 8) { Text(option.title); Image(systemName: "xmark").font(.system(size: 13, weight: .bold)) }
                    }
                    .buttonStyle(TVAnimePillStyle(selected: true)).focusEffectDisabled()
                    .focused($focused, equals: "tv.anime.chosen." + option.id)
                    .accessibilityIdentifier("tv.anime.chosen." + option.id)
                    .accessibilityLabel("去掉条件：" + option.title)
                }
                Button("清除") { wall.clearFilters(); searchText = "" }
                    .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                    .focused($focused, equals: "tv.anime.clear").accessibilityIdentifier("tv.anime.clear")
            }
            .font(.system(size: 18, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }

    // MARK: The cards

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if wall.cards.isEmpty, wall.load == .loading {
                    // The first visit reads the library; the wall is up as soon as the works are known.
                    VStack(spacing: 18) {
                        ProgressView()
                        Text("正在读取片库…").font(.title3).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 320)
                    .accessibilityIdentifier("tv.anime.loading")
                } else if wall.cards.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "sparkle.magnifyingglass").font(.system(size: 60)).foregroundStyle(.secondary)
                        Text(wall.arrangement.total == 0 ? "这个片库里还没有作品。" : "没有符合这些条件的作品").font(.title3).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 320)
                    .accessibilityIdentifier("tv.anime.empty")
                } else if wall.layout == .posters {
                    posters
                } else {
                    list
                }
            }
            // The info bar lies over the foot of the wall; the focused row stays above it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let card = wall.selected { TVAnimeInfoBar(card: card).padding(.top, 8) }
            }
            .onChange(of: wall.focusRequest) { _, request in
                guard let request else { return }
                proxy.scrollTo(request.id, anchor: .center)
                focused = "tv.anime.card." + request.id
            }
            .onAppear { if let id = wall.focusRequest?.id ?? wall.selectedID { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    private var posters: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
            ForEach(wall.arrangement.sections) { section in
                Section {
                    ForEach(section.cards) { card in
                        cardButton(card) { TVAnimeCardLabel(card: card, marked: wall.selectedID == card.id) }
                            .buttonStyle(.borderless)
                    }
                } header: {
                    if let title = section.title {
                        HStack(spacing: 10) {
                            Rectangle().fill(accent.color).frame(width: 3, height: 20)
                            Text(title).font(.system(size: 21, weight: .semibold))
                            Spacer()
                        }
                        .padding(.top, 6)
                    }
                }
            }
        }
        // Room for the focused poster to lift without meeting the edge.
        .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 36)
    }

    private var list: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            TVAnimeListRow(cells: ["片名", "季度", "集数", "评分", "排名", "动画制作", "入库", "状态"])
                .font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 14)
            ForEach(wall.cards) { card in
                cardButton(card) {
                    TVAnimeListRow(cells: [card.title, card.quarter, card.episodes, [card.score, card.scoreSource].compactMap { $0 }.joined(separator: " "),
                                           card.rank ?? "", card.studio ?? "", card.added, card.status])
                        .font(.system(size: 19))
                }
                .buttonStyle(TVAnimeRowStyle(selected: wall.selectedID == card.id)).focusEffectDisabled()
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
    }

    private func cardButton(_ card: TVAnimeCard, @ViewBuilder label: () -> some View) -> some View {
        Button { open(card) } label: { label() }
            .focused($focused, equals: "tv.anime.card." + card.id)
            .accessibilityIdentifier("tv.anime.card." + card.id)
            .accessibilityLabel([card.title, card.ribbon, card.status].filter { !$0.isEmpty }.joined(separator: "，"))
            .id(card.id)
            // What the info bar names is offered here: the focus cannot leave the cards for the bar.
            .contextMenu {
                if let next = card.next { Button(next) { open(card, next: true) } }
                ForEach(card.links) { group in
                    // An entry that is no filter (a genre the library has no group for) is only shown.
                    ForEach(group.links.filter { !$0.id.isEmpty }) { link in
                        Button("只看" + group.title + "：" + link.title) { wall.toggle(filter: link.id) }
                    }
                }
            }
    }

    /// next: the episode 「继续看」 names rather than the work, where the library can tell which.
    private func open(_ card: TVAnimeCard, next: Bool = false) {
        guard card.item != .null else { return }
        wall.opening(card.id)
        Task {
            let episode = next ? await wall.source.nextItem(for: card.id) : nil
            await app.open(episode ?? card.item)
        }
    }
}

// MARK: - A card

/// The poster with its marks, and the lines under it. The poster alone takes
/// the system's focus effect: it lifts, and tilts under the finger on the remote.
struct TVAnimeCardLabel: View {
    @Environment(\.tvAccent) private var accent
    let card: TVAnimeCard
    /// The info bar is about this card.
    var marked = false
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TVAnimePoster(card: card)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(marked ? accent.color : .clear, lineWidth: 3))
                .hoverEffect(.highlight)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.title).font(.system(size: 20, weight: .semibold)).lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(marked ? accent.color : .white)
                    .accessibilityIdentifier("tv.anime.title." + card.id)
                if !card.line.isEmpty {
                    Text(card.line).font(.system(size: 16)).monospacedDigit().foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                }
                Text(card.tags.isEmpty ? (card.studio ?? " ") : card.tags.joined(separator: " · "))
                    .font(.system(size: 15)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The lifted poster is larger: its lines step out of its way.
            .offset(y: focused ? 16 : 0)
            .animation(.easeOut(duration: 0.18), value: focused)
        }
    }
}

struct TVAnimePoster: View {
    @Environment(\.tvAccent) private var accent
    let card: TVAnimeCard

    var body: some View {
        ZStack {
            if card.poster != nil { TVArtwork(url: card.poster, symbol: "") } else { placeholder }
            VStack(spacing: 0) {
                Spacer()
                if !card.ribbon.isEmpty {
                    HStack(spacing: 7) {
                        if card.airing { Circle().fill(accent.color).frame(width: 8, height: 8) }
                        Text(card.ribbon).font(.system(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.top, 30).padding(.bottom, 9)
                    // Dark enough behind the words that white reads over a light poster too (4.5:1 and up).
                    .background(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.62), location: 0.45),
                                                        .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom))
                }
                if let progress = card.progress {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(.white.opacity(0.22))
                            Rectangle().fill(accent.color).frame(width: geometry.size.width * min(1, max(0, progress)))
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if let score = card.score {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(card.scoreHigh ? accent.color : .white.opacity(0.85))
                    Text(score).font(.system(size: 17, weight: .bold)).monospacedDigit().foregroundStyle(card.scoreHigh ? accent.color : .white)
                    if let source = card.scoreSource { Text(source).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7)) }
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5)).padding(8)
            }
        }
        .overlay(alignment: .topTrailing) {
            if card.finished {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(.white, .black.opacity(0.6)).padding(8)
            } else if let unwatched = card.unwatched, unwatched > 0 {
                // Red is for an episode that has just arrived; the rest are plain.
                Text("\(unwatched)").font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 7).frame(minWidth: 30, minHeight: 30)
                    .background(card.hasNew ? animeRed : Color.black.opacity(0.72), in: Capsule()).padding(8)
            }
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// Until there is a poster: the work's colour and the first character of its name.
    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: card.hue, saturation: 0.55, brightness: 0.5), Color(hue: card.hue + 0.08, saturation: 0.7, brightness: 0.18)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(card.title.prefix(1))).font(.system(size: 84, weight: .heavy)).foregroundStyle(.white.opacity(0.22))
        }
    }
}

// MARK: - The info bar

/// What the wall knows of the card the focus is on. It only shows: on Apple
/// TV the focus stays among the cards, and a long press offers its entries.
struct TVAnimeInfoBar: View {
    @Environment(\.tvAccent) private var accent
    let card: TVAnimeCard
    /// In the schedule: when it is broadcast and where this week's episode stands.
    var note: String?

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 6) {
                Text(card.title).font(.system(size: 27, weight: .bold)).lineLimit(1)
                if let original = card.original, !original.isEmpty {
                    Text(original).font(.system(size: 16)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                HStack(spacing: 12) {
                    if let votes = card.votes {
                        Label(votes + (card.scoreSource.map { " · " + $0 } ?? ""), systemImage: "star.fill")
                            .foregroundStyle(card.scoreHigh ? accent.color : .white)
                    }
                    if let rank = card.rank { Text("排名 " + rank).foregroundStyle(.white.opacity(0.7)) }
                }
                .font(.system(size: 17, weight: .medium)).lineLimit(1)
                if let note { Text(note).font(.system(size: 17)).foregroundStyle(accent.color).lineLimit(1) }
                else if card.watched != nil || card.next != nil {
                    HStack(spacing: 12) {
                        if let watched = card.watched { Text(watched).foregroundStyle(.white.opacity(0.7)) }
                        if let next = card.next { Label(next, systemImage: "play.fill").foregroundStyle(accent.color) }
                    }
                    .font(.system(size: 17)).lineLimit(1)
                }
            }
            .frame(width: 380, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                if !card.links.isEmpty {
                    HStack(spacing: 20) {
                        ForEach(card.links) { group in
                            HStack(spacing: 7) {
                                Text(group.title).foregroundStyle(.white.opacity(0.45))
                                Text(group.links.map(\.title).joined(separator: " · "))
                            }
                        }
                    }
                    .font(.system(size: 16)).lineLimit(1)
                }
                Text(card.overview).font(.system(size: 17)).lineSpacing(5).foregroundStyle(.white.opacity(0.78)).lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !card.seasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(card.seasons.prefix(3)) { season in
                        HStack(spacing: 8) {
                            Text(season.title).font(.system(size: 15, weight: .semibold))
                            Text(season.note).font(.system(size: 15)).foregroundStyle(season.missing ? animeRed : .white.opacity(0.6))
                        }
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .frame(width: 290, alignment: .leading)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Color(red: 0.06, green: 0.07, blue: 0.095).opacity(0.96), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.1), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tv.anime.info")
    }
}

// MARK: - Parts

/// How many options of a filter group are chosen: the accent on the rail, and
/// the row's own ink when the row has the focus, since its fill is the accent then.
struct TVAnimeChosenCount: View {
    @Environment(\.isFocused) private var focused
    @Environment(\.tvAccent) private var accent
    let count: Int
    var body: some View {
        Text("\(count)").font(.system(size: 16, weight: .bold)).monospacedDigit()
            .foregroundStyle(focused ? TVAccent.ink : accent.color)
    }
}

/// One line of the list view; the name takes what the other columns leave.
struct TVAnimeListRow: View {
    let cells: [String]
    private static let widths: [CGFloat] = [0, 150, 120, 110, 90, 190, 120, 170]
    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                if index == 0 { Text(cell).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                else { Text(cell).lineLimit(1).frame(width: Self.widths[min(index, Self.widths.count - 1)], alignment: .leading) }
            }
        }
    }
}

/// A small button of the wall: a preset, a condition, a tool of the top bar.
struct TVAnimePillStyle: ButtonStyle {
    var selected = false
    /// Narrower, for three side by side in the rail: the tags' switch.
    var compact = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected, compact: compact) }
    private struct Face: View {
        @Environment(\.isFocused) private var focused
        @Environment(\.tvAccent) private var accent
        let configuration: Configuration
        let selected: Bool
        let compact: Bool
        var body: some View {
            configuration.label
                .padding(.horizontal, compact ? 11 : 18).padding(.vertical, compact ? 7 : 10)
                .foregroundStyle(focused ? TVAccent.ink : selected ? accent.color : Color.white.opacity(0.86))
                .background(focused ? accent.color : Color.white.opacity(selected ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(selected && !focused ? accent.color.opacity(0.7) : .white.opacity(0.09), lineWidth: 1))
                .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.05 : 1)
                .animation(.easeOut(duration: 0.14), value: focused)
        }
    }
}

/// A line that fills its column: a filter option, a group's heading, a row of the list view.
struct TVAnimeRowStyle: ButtonStyle {
    var selected = false
    var dimmed = false
    var heading = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, style: self) }
    private struct Face: View {
        @Environment(\.isFocused) private var focused
        @Environment(\.tvAccent) private var accent
        let configuration: Configuration
        let style: TVAnimeRowStyle
        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, style.heading ? 11 : 8)
                .foregroundStyle(focused ? TVAccent.ink : style.selected ? accent.color : Color.white.opacity(style.dimmed ? 0.32 : style.heading ? 0.95 : 0.8))
                .background(focused ? accent.color : style.selected ? Color.white.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: focused)
        }
    }
}
