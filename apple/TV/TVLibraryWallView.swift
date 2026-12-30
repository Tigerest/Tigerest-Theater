import AppleCore
import SwiftUI

/// The works of a library the server lists, in the words and shapes of the wall's cards.
enum TVLibraryCards {
    static let columns = ["名称", "日期", "时长", "评分", "类型", "入库", "状态"]
    static let widths: [CGFloat] = [0, 150, 130, 90, 260, 150, 150]

    private static func day(_ value: JSONValue) -> String { String((value.string ?? "").prefix(10)) }
    private static func length(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 60 else { return seconds >= 1 ? "\(Int(seconds)) 秒" : "" }
        let minutes = Int(min(seconds / 60, 100_000))
        return minutes < 60 ? "\(minutes) 分钟" : "\(minutes / 60) 小时" + (minutes % 60 == 0 ? "" : " \(minutes % 60) 分")
    }
    /// `sort`: under a card stands the day it came in, or was watched, where the wall is in that order.
    static func card(_ item: JSONValue, sort: LibrarySort, wide: Bool, image: (LibraryArt.Picture) -> URL?) -> TVAnimeCard {
        let type = item["Type"].string ?? "", series = type == "Series" || type == "Season", filmed = LibraryArt.filmed.contains(type), state = TVMedia.watchState(item), data = item["UserData"]
        let folder = type == "BoxSet" ? "合集" : type == "Playlist" ? "播放列表" : !series && item["IsFolder"].bool == true ? "文件夹" : ""
        let added = day(item["DateCreated"]), seen = day(data["LastPlayedDate"]), seconds = (item["RunTimeTicks"].number ?? 0) / 10_000_000
        let own = day(item["PremiereDate"]), date = own.isEmpty && filmed ? added : own
        let year = item["ProductionYear"].number.flatMap { (1...9999).contains($0) ? String(Int($0)) : nil } ?? ""
        let length = series || !folder.isEmpty ? "" : length(seconds), genres = (item["Genres"].array ?? []).compactMap(\.string).filter { !$0.isEmpty }
        let score = item["CommunityRating"].number.flatMap { $0 > 0 ? $0 : nil }, played = state == .played
        var left: Int?, part: Double?
        switch state { case .remaining(let count): left = count; case .partial(let done): part = done; default: break }

        var card = TVAnimeCard(id: TVMedia.id(item), item: item, title: TVMedia.title(item))
        if let picture = LibraryArt.choose(item, wide: wide) { card.poster = image(picture); card.whole = picture.whole }
        card.hue = Double(card.id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % 1000 }) / 1000
        card.score = score.map { String(format: "%.1f", $0) }; card.scoreHigh = (score ?? 0) >= 8
        card.unwatched = left; card.finished = played; card.progress = part
        card.ribbon = folder.isEmpty ? length : folder
        card.line = TVMedia.episodeLabel(item).map { [item["SeriesName"].string, $0].compactMap { $0 }.joined(separator: " · ") }
            ?? (sort == .recent && !added.isEmpty ? added + " 入库" : sort == .played && !seen.isEmpty ? seen + " 看过" : filmed && !date.isEmpty ? date : year)
        card.tags = Array(genres.prefix(3))
        card.status = !folder.isEmpty ? (played ? "看完" : "") : played ? (series ? "看完" : "看过") : part.map { "看到 \(Int($0 * 100))%" } ?? left.map { "剩 \($0) 集" } ?? "没看过"
        // The info bar.
        card.votes = card.score
        func fact(_ title: String, _ values: [TVAnimeOption]) { if !values.isEmpty { card.links.append(TVAnimeLinks(id: title, title: title, links: values)) } }
        fact("类型", genres.prefix(4).map { TVAnimeOption(id: LibraryFilters.genre + "." + $0, title: $0) })
        if !date.isEmpty { fact(filmed ? "日期" : "首播", [TVAnimeOption(id: "", title: date)]) }
        if !length.isEmpty { fact("时长", [TVAnimeOption(id: "", title: length)]) }
        if !added.isEmpty, added != date { fact("入库", [TVAnimeOption(id: "", title: added)]) }
        card.overview = TVMedia.plainText(item["Overview"].string ?? "")
        card.watched = !folder.isEmpty ? folder : played ? (series ? "全部看完" : "看过了")
            : part != nil ? "看到 \(TVMedia.time(TVMedia.resumeSeconds(item))) / \(TVMedia.time(seconds))" : left.map { "还有 \($0) 集没看" } ?? "还没看"
        return card
    }
    /// The columns of the list view.
    static func cells(_ card: TVAnimeCard) -> [String] {
        func fact(_ title: String) -> String { card.links.first { $0.id == title }?.links.first?.title ?? "" }
        let year = card.item["ProductionYear"].number.map { String(Int($0)) } ?? "", filmed = fact("日期")
        return [card.title, filmed.isEmpty ? year : filmed, fact("时长"), card.score ?? "", card.tags.joined(separator: "、"), day(card.item["DateCreated"]), card.status]
    }
}

/// The wall of a library the server lists and sorts, of a folder, a box set, or the favorites: drawn like the anime
/// wall, with what the server knows of the library to filter by, and cards that follow the shape of its pictures.
struct TVLibraryWallView: View {
    @Environment(\.tvAccent) private var accent
    @ObservedObject var app: TVAppModel
    let page: TVBrowsePage
    @FocusState private var focused: String?
    @State private var searchText = ""
    @State private var choosingSort = false
    @State private var choosingLook = false
    @State private var confirming: JSONValue?
    @State private var expanded: Set<String> = [LibraryFilters.state, LibraryFilters.year, LibraryFilters.genre]
    /// The work the info bar is about: the last one the focus was on.
    @State private var pointed: String?
    /// Cards whose head is above the edge of the wall.
    @State private var cut: Set<String> = []

    private var groups: [TVAnimeFilterGroup] {
        (page.offers ?? LibraryOffers()).groups(page.query).map { group in
            TVAnimeFilterGroup(id: group.id, title: group.title, options: group.options.map { TVAnimeOption(id: $0.id, title: $0.title, count: $0.count, selected: $0.selected) })
        }
    }
    private var chosen: [TVAnimeOption] {
        (page.offers ?? LibraryOffers()).chosen(page.query).map { TVAnimeOption(id: $0.id, title: $0.title, selected: true) }
            + (page.search.isEmpty ? [] : [TVAnimeOption(id: TVAnimeWallModel.searchCondition, title: "搜索：" + page.search, selected: true)])
    }

    var body: some View {
        let groups = groups, chosen = chosen
        VStack(alignment: .leading, spacing: 16) {
            topBar.focusSection()
            HStack(alignment: .top, spacing: 28) {
                if !groups.isEmpty {
                    TVWallRail(groups: groups, expanded: expanded, area: "tv.wall", unit: "", focused: $focused,
                               toggleGroup: { if expanded.contains($0) { expanded.remove($0) } else { expanded.insert($0) } },
                               toggle: { id in Task { await app.toggleWallFilter(id) } })
                        .frame(width: 300).focusSection()
                }
                VStack(alignment: .leading, spacing: 12) {
                    if page.readAt != nil, !(page.items.isEmpty && chosen.isEmpty) {
                        TVWallPresets(presets: page.presets.map { TVAnimeOption(id: $0.id, title: $0.title, selected: $0.isOn(page.query)) }, area: "tv.wall", focused: $focused) { id in
                            Task { await app.chooseWallPreset(id) }
                        }.focusSection()
                    }
                    if !chosen.isEmpty {
                        TVWallConditions(chosen: chosen, area: "tv.wall", focused: $focused, remove: { id in Task { await app.removeWallCondition(id) } }) { Task { await app.clearWallConditions() } }
                            .focusSection()
                    }
                    results(columns: groups.isEmpty).focusSection()
                }
            }
        }
        .onAppear { searchText = page.search; pointed = app.pointedID(on: page.id) }
        // A shortcut clears the search, and so does 清除.
        .onChange(of: page.search) { _, text in if searchText != text { searchText = text } }
        .onChange(of: focused) { _, target in
            guard let target, target.hasPrefix("tv.item.") else { return }
            let id = String(target.dropFirst("tv.item.".count))
            pointed = id; app.point(at: id, on: page.id)
        }
        .confirmationDialog("排序", isPresented: $choosingSort) {
            ForEach(page.sorts, id: \.rawValue) { sort in
                Button((sort == page.query.sort ? "✓ " : "") + sort.title) { Task { await app.setWallSort(sort) } }
            }
            TVWallDirections(way: page.query.way) { direction in Task { await app.setWallDirection(direction) } }
        }
        .modifier(TVPlayedQuestion(item: $confirming, app: app))
    }

    // MARK: The top bar

    private var topBar: some View {
        HStack(spacing: 18) {
            TVWallTitle(title: page.title, app: app, focused: $focused)
            Text(page.countText + (page.asking ? " · 正在读取" : "")).font(.system(size: 21)).foregroundStyle(.secondary).accessibilityIdentifier("tv.wall.count")
            if page.kind != .folder {
                TextField("搜索片名", text: $searchText)
                    .frame(width: 400)
                    .onSubmit { Task { await app.searchWall(searchText) } }
                    .focused($focused, equals: "tv.library.search").accessibilityIdentifier("tv.library.search")
            }
            Spacer(minLength: 12)
            if page.search.isEmpty {
                Button { choosingSort = true } label: { Label("排序：\(page.query.sort.title) \(page.query.way.arrow)", systemImage: "arrow.up.arrow.down") }
                    .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                    .focused($focused, equals: "tv.library.sort").accessibilityIdentifier("tv.library.sort")
            }
            Button { choosingLook = true } label: {
                Label("视图：" + page.shownLook.title, systemImage: page.shownLook == .list ? "list.bullet" : page.shownLook == .wide ? "rectangle.grid.2x2" : "square.grid.3x2")
            }
            .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
            .focused($focused, equals: "tv.library.look").accessibilityIdentifier("tv.library.look")
            .confirmationDialog("视图", isPresented: $choosingLook) {
                ForEach(LibraryLook.allCases, id: \.rawValue) { look in
                    Button((look == page.shownLook ? "✓ " : "") + look.title) { app.setWallLook(look) }
                }
                if app.wallOpensAsFolders { Button("按文件夹打开") { Task { await app.openWallFolders() } } }
            }
        }
        .font(.system(size: 21, weight: .semibold))
    }

    // MARK: The cards

    private func card(_ item: JSONValue) -> TVAnimeCard {
        let wide = page.shownLook == .wide
        return TVLibraryCards.card(item, sort: page.query.sort, wide: wide) { app.wallImage($0, of: item, wide: wide) }
    }

    /// `columns`: without the rail there is room for another one.
    private func results(columns more: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                if page.items.isEmpty { nothing }
                else if page.shownLook == .list { list }
                else { cards(columns: (page.shownLook == .wide ? 4 : 6) + (more ? 1 : 0)) }
                if page.hasMore, !page.items.isEmpty { ProgressView().padding(.vertical, 24).opacity(app.busy ? 1 : 0).accessibilityHidden(true) }
            }
            .opacity(page.asking ? 0.45 : 1)
            // The info bar lies over the foot of the wall; the focused row stays above it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let item = page.items.first(where: { TVMedia.id($0) == pointed }) ?? page.items.first { TVAnimeInfoBar(card: card(item)).padding(.top, 8) }
            }
            .onAppear { reveal(app.focusTarget, proxy) }
            .onChange(of: app.focusTarget) { _, target in reveal(target, proxy) }
            // Works that arrive while the viewer goes down fast let the wall slip under the focus: once it rests, the
            // card is brought in whole. One that is whole is not moved.
            .task(id: focused) {
                guard let target = focused, target.hasPrefix("tv.item.") else { return }
                let id = String(target.dropFirst("tv.item.".count))
                for wait in [350, 600] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    guard !Task.isCancelled else { return }
                    if cut.contains(id) { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.4)) } }
                }
            }
        }
    }
    private func reveal(_ target: String?, _ proxy: ScrollViewProxy) {
        guard let target, target.hasPrefix("tv.item.") else { return }
        proxy.scrollTo(String(target.dropFirst("tv.item.".count)), anchor: .center)
        focused = target
    }

    @ViewBuilder private var nothing: some View {
        if page.readAt == nil || page.asking {
            if app.error == nil {
                VStack(spacing: 18) { ProgressView(); Text("正在读取…").font(.title3).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 320).accessibilityIdentifier("tv.wall.loading")
            }
        } else if app.error != nil { EmptyView() }
        else if !page.query.filters.isEmpty {
            TVWallMessage(text: "没有符合这些条件的内容", id: "tv.wall.empty", action: "清除筛选", focused: $focused) { Task { await app.clearWallConditions() } }
        } else if !page.search.isEmpty {
            TVWallMessage(text: "没有找到「\(page.search)」", symbol: "magnifyingglass", id: "tv.wall.empty", action: "清除搜索", focused: $focused) { Task { await app.searchWall("") } }
        } else { TVWallMessage(text: page.kind == .favorites ? "还没有收藏" : "这里还没有媒体", symbol: "film", id: "tv.wall.empty", focused: $focused) }
    }

    private func cards(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 26, alignment: .top), count: columns), alignment: .leading, spacing: 30) {
            ForEach(Array(page.items.enumerated()), id: \.element.cardID) { place, item in
                let card = card(item)
                button(card, at: place) { TVAnimeCardLabel(card: card, aspect: page.shownLook == .wide ? 16.0 / 9.0 : 2.0 / 3.0, marked: pointed == card.id) }
                    .buttonStyle(.borderless)
            }
        }
        // Room for the focused poster to lift without meeting the edge.
        .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 36)
    }

    private var list: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            TVAnimeListRow(cells: TVLibraryCards.columns, widths: TVLibraryCards.widths)
                .font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 14)
            ForEach(Array(page.items.enumerated()), id: \.element.cardID) { place, item in
                let card = card(item)
                button(card, at: place) { TVAnimeListRow(cells: TVLibraryCards.cells(card), widths: TVLibraryCards.widths).font(.system(size: 19)) }
                    .buttonStyle(TVAnimeRowStyle(selected: pointed == card.id)).focusEffectDisabled()
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
    }

    private func button(_ card: TVAnimeCard, at place: Int, @ViewBuilder label: () -> some View) -> some View {
        Button { Task { await app.open(card.item) } } label: { label() }
            .focused($focused, equals: "tv.item." + card.id)
            .accessibilityIdentifier("tv.item." + card.id)
            .accessibilityLabel([card.title, card.line, card.status].filter { !$0.isEmpty }.joined(separator: "，"))
            .id(card.id)
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView(axis: .vertical)).minY < -2 } action: { above in
                if above { cut.insert(card.id) } else { cut.remove(card.id) }
            }
            .onDisappear { cut.remove(card.id) }
            // Two rows of screens before the end the next works are asked for.
            .onAppear { if place >= page.items.count - 24 { Task { await app.loadMoreAhead() } } }
            .onPlayPauseCommand { Task { await app.playWork(card.item) } }
            .contextMenu { menu(card) }
    }

    @ViewBuilder private func menu(_ card: TVAnimeCard) -> some View {
        let item = card.item, type = item["Type"].string ?? "", film = TVWorkMarks.films.contains(type), begun = film && TVMedia.resumeSeconds(item) > 0
        if film { Button(begun ? "继续观看" : "播放") { Task { await app.playWork(item) } } }
        if begun { Button("从头播放") { Task { await app.playWork(item, resume: false) } } }
        if type == "Series" { Button("播放下一集") { Task { await app.playWork(item) } } }
        Button(film || type == "Series" ? "打开作品" : "打开") { Task { await app.open(item) } }
        TVWorkMarks(item: item, app: app, confirming: $confirming)
        // Only what the library can be filtered by.
        ForEach(card.links.first { $0.id == "类型" }?.links.filter { page.query.filters.contains($0.id) || page.offers?.genres.contains($0.title) == true } ?? []) { genre in
            Button((page.query.filters.contains(genre.id) ? "不再只看类型：" : "只看类型：") + genre.title) { Task { await app.toggleWallFilter(genre.id, focusFirst: true) } }
        }
    }
}
private extension JSONValue { var cardID: String { TVMedia.id(self) } }
