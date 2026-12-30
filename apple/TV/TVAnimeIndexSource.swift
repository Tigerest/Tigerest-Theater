import AppleCore
import Foundation

/// The anime wall of a library on the signed-in server. Every answer comes
/// from the index ported from native/animeIndex.js (AnimeIndex), which
/// AnimeShelf reads and keeps; this class only puts the index's answers into
/// the words and shapes the views draw, the way native/animeWall.js does for
/// the other clients.
@MainActor final class TVAnimeIndexSource: TVAnimeWallSource {
    let libraryName: String
    let kind: AnimeLibraryKind
    var changed: (() -> Void)?
    private(set) var load = TVAnimeWallLoad.loading

    private let shelf: AnimeShelf?
    private let backend: AnimeBackend?
    private let tables: SearchTables?
    /// The address of an item's poster: its id, the image's tag, a width.
    private let image: (String, String, Int) -> URL?
    private var index: AnimeIndex?
    private var titles: TitleIndex?
    private var answer: AnimeSchedule?
    /// Why the library was last not read, or not to its end.
    private var error = ""
    private var following: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var turning: Task<Void, Never>?
    /// The table was opened: a list that belongs to it is asked for again when the day turns.
    private var scheduled = false

    /// `shelf`: nil in tests, which hand an index over with `show`.
    init(name: String, kind: AnimeLibraryKind, shelf: AnimeShelf?, backend: AnimeBackend?, tables: SearchTables?, image: @escaping (String, String, Int) -> URL?) {
        libraryName = name; self.kind = kind; self.shelf = shelf; self.backend = backend; self.tables = tables; self.image = image
    }

    /// Read the library and follow what the shelf makes of it.
    func start() {
        guard let shelf, following == nil else { return }
        following = Task { [weak self] in
            for await snapshot in await shelf.updates() {
                guard let self, !Task.isCancelled else { return }
                self.show(snapshot.index, error: snapshot.error)
            }
        }
        reading = Task { await shelf.start() }
        // The page may stay open for days. An app that slept meanwhile looks as soon as it is awake: the wait is over by then.
        turning = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { await shelf.turned() }
            }
        }
    }
    func retry() {
        guard let shelf else { return }
        load = .loading
        reading?.cancel(); reading = Task { await shelf.refresh(force: true) }
    }
    func marked() {
        guard let shelf else { return }
        Task { try? await Task.sleep(for: .seconds(1)); await shelf.refresh(force: true) }
    }
    /// The page is gone, the user signed out, or the wall was switched off.
    func stop() {
        following?.cancel(); reading?.cancel(); turning?.cancel()
        following = nil; reading = nil; turning = nil
        if let shelf { Task { await shelf.stop() } }
    }
    /// Back on the wall: what was watched in the meantime shows.
    func revisit() {
        guard let shelf else { return }
        Task { await shelf.turned(); await shelf.refresh() }
    }

    /// A newer index, or word that the library could not be read.
    func show(_ index: AnimeIndex?, error: String = "") {
        if let index {
            if scheduled, self.index?.clock.isSameDay(as: index.clock) == false {
                // The list of the quarter before does not belong under the new one's name.
                if answer?.quarter != index.clock.quarter { answer = nil }
                Task { await prepareSchedule() }
            }
            self.index = index; self.error = error
            titles = Self.titles(of: index, tables)
            load = .ready
        } else if !error.isEmpty, self.index == nil {
            load = .failed(error)
        }
        changed?()
    }

    private static func titles(of index: AnimeIndex, _ tables: SearchTables?) -> TitleIndex? {
        guard let tables else { return nil }
        var items: [TitleIndex.Item] = []
        for card in index.cards {
            items.append(.init(id: card.id, type: card.kind == .movie ? "Movie" : "Series", name: card.name, originalTitle: card.original))
            // The backend's other names find the card too: each is one more line of the index.
            if index.enriched {
                for (at, alias) in card.aliases.enumerated() where alias != card.name && alias != card.original {
                    items.append(.init(id: card.id + "|\(at)", type: "Series", name: alias))
                }
            }
        }
        return TitleIndex(items: items, tables: tables)
    }

    var note: String? {
        guard let index, !index.complete else { return nil }
        return error.isEmpty ? "正在读取集数" : "集数没有读全，回到这里时会再读"
    }
    var scheduleTitle: String? { kind == .series ? (index?.enriched == true ? "新番时间表" : "更新时间表") : nil }
    var searchHint: String { index?.enriched == true ? "片名、拼音、别名" : "片名、拼音" }
    let searchSort: String? = "match"

    // MARK: The wall

    private static func people(_ count: Int) -> String {
        guard count >= 10000 else { return String(count) }
        let tenths = Int((Double(count) / 1000).rounded())
        return (tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)") + " 万"
    }
    private static func month(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[1])/\(parts[2])" : day
    }
    /// A filter's id is its group and its value: 「tag.奇幻」. A group's key has no dot in it.
    private static func filter(_ key: String, _ value: String) -> String { key + "." + value }
    private func selection(_ filters: Set<String>, _ index: AnimeIndex, tags: TVAnimeTagMode) -> AnimeIndex.Selection {
        var selection: AnimeIndex.Selection = [:]
        for facet in index.facets {
            // In the order the group lists them, and only what the index has an option for.
            let chosen = facet.options.map(\.value).filter { filters.contains(Self.filter(facet.key, $0)) }
            let single = facet.single || (facet.key == TVAnimeTagMode.group && tags == .one)
            if !chosen.isEmpty { selection[facet.key] = single ? [chosen[chosen.count - 1]] : chosen }
        }
        return selection
    }
    /// One tag at a time asks for "any": a tag's number is then what is left with it in the chosen one's place.
    private static func modes(_ tags: TVAnimeTagMode) -> [String: String] { [TVAnimeTagMode.group: tags == .all ? "all" : "any"] }
    private func filters(_ selection: AnimeIndex.Selection) -> Set<String> {
        Set(selection.flatMap { key, values in values.map { Self.filter(key, $0) } })
    }
    /// The cards a search finds, each with its place among the hits.
    private func found(_ text: String, _ index: AnimeIndex) -> [String: Int]? {
        guard !text.isEmpty else { return nil }
        var allowed: [String: Int] = [:]
        if let titles {
            for position in titles.search(text, limit: 20000) {
                let id = String(titles.ids[position].prefix { $0 != "|" })
                if allowed[id] == nil { allowed[id] = allowed.count }
            }
        } else {
            let low = text.lowercased()
            for card in index.cards where (card.name + " " + card.original).lowercased().contains(low) { allowed[card.id] = allowed.count }
        }
        return allowed
    }
    private func sorts(_ index: AnimeIndex, searching: Bool) -> [(id: String, title: String)] {
        var list = AnimeIndex.sorts.filter { !$0.enriched || index.enriched }.map { rule in
            (rule.value, rule.value == "premiere" && !index.isSeries ? "上映时间" : rule.value == "score" && !index.enriched ? "评分（TMDB）" : rule.label)
        }
        if searching { list.insert(("match", "匹配度"), at: 0) }
        return list
    }
    private func presets(_ index: AnimeIndex) -> [AnimePreset] {
        // Until every episode is read nobody knows what is being followed: those shortcuts wait.
        index.presets().filter { index.complete || $0.selection?["my"] == nil }
    }
    private func order(_ query: TVAnimeQuery, _ index: AnimeIndex) -> String {
        let searching = !query.search.isEmpty, known = sorts(index, searching: searching).map(\.id)
        let wanted = query.sort ?? "recent"
        return known.contains(wanted) ? wanted : known[0] == "match" ? "match" : "recent"
    }

    /// The way asked for, as long as it is about the order in force.
    private func direction(_ query: TVAnimeQuery, _ order: String) -> SortDirection { order == (query.sort ?? "recent") ? query.direction : .own }
    func kept(_ direction: SortDirection, sort: String) -> SortDirection {
        direction.kept(descending: AnimeIndex.direction(of: sort) == .descending)
    }

    func arrange(_ query: TVAnimeQuery) -> TVAnimeArrangement {
        guard let index else { return TVAnimeArrangement() }
        let selection = selection(query.filters, index, tags: query.tagMode), allowed = found(query.search, index), order = order(query, index)
        let result = index.query(selection, allowed: allowed.map { Set($0.keys) }, modes: Self.modes(query.tagMode))
        let list: [AnimeEntry]
        if order == "match", let allowed {
            list = result.list.sorted { (allowed[index.cards[$0.card].id] ?? .max) < (allowed[index.cards[$1.card].id] ?? .max) }
        } else {
            list = index.sorted(result.list, by: order, selection: selection, direction: direction(query, order))
        }

        var out = TVAnimeArrangement(total: index.cards.count)
        out.groups = index.facets.map { facet in
            let chosen = Set(selection[facet.key] ?? []), row = result.counts[facet.key] ?? []
            var options = facet.options.enumerated().map { at, option in
                TVAnimeOption(id: Self.filter(facet.key, option.value), title: option.label + (option.hint.isEmpty || facet.columns >= 4 ? "" : " " + option.hint),
                              count: at < row.count ? row[at] : 0, selected: chosen.contains(option.value))
            }
            if facet.open {
                // The busiest ones under the current filters first, the chosen ones always.
                let rest = options.enumerated().filter { !$0.element.selected }
                    .sorted { ($0.element.count ?? 0) != ($1.element.count ?? 0) ? ($0.element.count ?? 0) > ($1.element.count ?? 0) : $0.offset < $1.offset }.map(\.element)
                options = Array((options.filter(\.selected) + rest.prefix(facet.shown)).prefix(max(facet.shown, chosen.count)))
            }
            // The tags say how they go together with their switch, not with a note.
            guard facet.key == TVAnimeTagMode.group else {
                return TVAnimeFilterGroup(id: facet.key, title: facet.label + (facet.note.isEmpty ? "" : "（\(facet.note)）"), single: facet.single, options: options)
            }
            return TVAnimeFilterGroup(id: facet.key, title: facet.label, single: query.tagMode == .one, options: options,
                                      modes: TVAnimeTagMode.allCases.map { TVAnimeOption(id: $0.rawValue, title: $0.title, selected: $0 == query.tagMode) })
        }
        let chosen = selection.mapValues(Set.init)
        out.presets = presets(index).map { preset in
            let same = !preset.random && query.search.isEmpty && order == preset.sort && kept(direction(query, order), sort: order) == .own && (preset.selection ?? [:]).mapValues(Set.init) == chosen
            return TVAnimeOption(id: preset.key, title: preset.label, count: preset.count, selected: same)
        }
        out.sorts = sorts(index, searching: !query.search.isEmpty).map { TVAnimeOption(id: $0.id, title: $0.title, selected: $0.id == order) }
        if AnimeIndex.sorts.contains(where: { $0.value == order }) { out.way = AnimeIndex.direction(of: order, direction(query, order)) }
        for facet in index.facets {
            for value in selection[facet.key] ?? [] {
                guard let option = facet.position(of: value).map({ facet.options[$0] }) else { continue }
                out.chosen.append(TVAnimeOption(id: Self.filter(facet.key, value), title: option.label + (!option.hint.isEmpty && facet.key == "quarter" ? " " + option.hint : ""), selected: true))
            }
        }
        if !query.search.isEmpty { out.chosen.append(TVAnimeOption(id: TVAnimeWallModel.searchCondition, title: "搜索：" + query.search, selected: true)) }

        let cards = list.map { card($0, index, selection) }
        if order == "premiere" {
            // By first broadcast the wall is in quarters, each under its name.
            var names: [String] = [], grouped: [String: [TVAnimeCard]] = [:]
            for (entry, card) in zip(list, cards) {
                let name = AnimeIndex.group(of: entry.premiere)
                if grouped[name] == nil { names.append(name) }
                grouped[name, default: []].append(card)
            }
            out.sections = names.map { TVAnimeSection(id: $0, title: "\($0) · \(grouped[$0]?.count ?? 0) 部", cards: grouped[$0] ?? []) }
        } else if !cards.isEmpty {
            out.sections = [TVAnimeSection(id: "all", title: nil, cards: cards)]
        }
        return out
    }

    /// A preset is a set of filters and an order; pressed again it lets go of both.
    func applying(preset id: String, to query: TVAnimeQuery) -> TVAnimeQuery? {
        guard let index, let preset = presets(index).first(where: { $0.key == id }), !preset.random else { return nil }
        let on = arrange(query).presets.first { $0.id == id }?.selected == true
        return TVAnimeQuery(filters: on ? [] : filters(preset.selection ?? [:]), tagMode: query.tagMode, preset: nil, sort: on ? nil : preset.sort, search: "")
    }

    private func item(_ card: AnimeCard) -> JSONValue {
        var item: [String: JSONValue] = ["Id": .string(card.id), "Name": .string(card.name), "Type": .string(card.kind == .movie ? "Movie" : "Series"), "IsFolder": .bool(card.kind == .series),
                                         "UserData": .object(["Played": .bool(card.my.contains("done")), "IsFavorite": .bool(card.fav)])]
        if !card.img.isEmpty { item["ImageTags"] = .object(["Primary": .string(card.img)]) }
        if !card.backdrop.isEmpty { item["BackdropImageTags"] = .array([.string(card.backdrop)]) }
        if card.year != 0 { item["ProductionYear"] = .number(card.year) }
        return .object(item)
    }
    private static func hue(_ id: String) -> Double { Double(id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % 1000 }) / 1000 }

    /// `id`: another name for the card, where one work is shown more than once (the schedule).
    private func card(_ entry: AnimeEntry, _ index: AnimeIndex, _ selection: AnimeIndex.Selection, id: String? = nil) -> TVAnimeCard {
        let card = index.cards[entry.card], asked = index.season(entry), season = asked ?? card.latest
        let view = index.view(entry, selection: selection), enriched = index.enriched, movie = card.kind == .movie
        var out = TVAnimeCard(id: id ?? card.id, item: item(card), title: view.title, original: card.original.isEmpty || card.original == card.name ? nil : card.original)
        out.poster = view.poster.flatMap { image($0.id, $0.tag, 400) }
        out.hue = Self.hue(card.id)
        out.score = view.score?.text; out.scoreSource = view.score?.tmdb == true ? "TMDB" : nil; out.scoreHigh = view.score?.top ?? false
        out.unwatched = view.unwatched == 0 ? nil : view.unwatched; out.hasNew = view.fresh; out.finished = view.done
        out.ribbon = view.ribbon; out.airing = view.kind == "airing"
        out.progress = view.progress == 0 ? nil : view.progress
        out.line = view.meta
        out.tags = view.tags.isEmpty ? [] : view.tags.components(separatedBy: " · ")

        // The columns of the list.
        out.quarter = view.meta
        if movie { out.episodes = card.minutes == 0 ? "" : "\(card.minutes) 分" }
        else if let season, season.airing { out.episodes = "更新至 " + (season.maxIndex < 10 ? "0" : "") + "\(season.maxIndex)" }
        else if !index.complete { out.episodes = "" }
        else if let season, season.missing != 0, asked != nil || card.seasons.count == 1 { out.episodes = "\(season.count)/\(season.expected)" }
        else { out.episodes = "\(asked?.count ?? card.count) 集" }
        out.rank = enriched && card.rank != 0 ? "#\(card.rank)" : nil
        out.studio = (enriched || movie) && !card.studios.isEmpty ? card.studios.joined(separator: "、") : nil
        out.added = String(card.lastAdded.prefix(10))
        out.status = movie ? (card.watched != 0 ? "看过" : "没看")
            : card.my.contains("new") ? "有新集" : card.my.contains("following") ? "在追" : card.my.contains("done") ? "看完" : card.my.contains("shelved") ? "搁置" : index.complete ? "没看过" : ""

        // The info bar. A Bangumi score is the asked season's where it has one.
        let score = (asked?.score ?? 0) != 0 ? asked?.score ?? 0 : card.score, votes = (asked?.votes ?? 0) != 0 ? asked?.votes ?? 0 : card.votes
        if enriched, score != 0 {
            out.votes = AnimeIndex.one(score) + " Bangumi" + (votes != 0 ? " · " + Self.people(votes) + "人评分" : "")
            out.scoreSource = nil
            let rank = (asked?.rank ?? 0) != 0 ? asked?.rank ?? 0 : card.rank
            if rank != 0 { out.rank = "#\(rank)" }
        } else if card.tmdbRating != 0 {
            out.votes = AnimeIndex.one(card.tmdbRating); out.scoreSource = "TMDB"
        }
        func links(_ key: String, _ title: String, _ values: [String]) {
            guard !values.isEmpty else { return }
            // Only what is a filter can be pressed into one.
            let facet = index.facets.first { $0.key == key }
            out.links.append(TVAnimeLinks(id: key, title: title, links: values.map { TVAnimeOption(id: facet?.position(of: $0) == nil ? "" : Self.filter(key, $0), title: $0) }))
        }
        links("tag", enriched ? "标签" : "类型", enriched ? card.tags : movie ? card.genres : [])
        if enriched, !card.source.isEmpty { links("source", "原作", [card.source]) }
        if enriched || movie {
            links("studio", movie ? "制作" : "动画制作", card.studios)
            links("director", movie ? "导演" : "监督", card.directors)
        }
        out.overview = enriched ? card.summary : ""
        if movie {
            out.watched = card.watched != 0 ? "看过了" : "还没看"
            out.next = "播放"
        } else if !index.complete {
            out.watched = "正在读取集数和观看进度…"
        } else if let next = card.next {
            out.watched = next.started ? "看了 \(card.watched) / \(card.files) 集 · 还有 \(card.unwatched) 集没看" : "\(card.files) 集 · 还没开始看"
            out.next = next.started ? "继续看 " + (card.seasons.count > 1 ? "第 \(next.s) 季 " : "") + "第 \(next.e) 集" : "从第 1 集开始"
        } else {
            out.watched = "\(card.files) 集 · 全部看完"
        }
        let many = card.seasons.count > 1
        out.seasons = card.seasons.map { one in
            let quarters = one.quarters.map(\.label).joined(separator: " / ")
            var chip = TVAnimeSeasonChip(id: "\(card.id).\(one.i)", title: [many ? "第 \(one.i) 季" : "", quarters].filter { !$0.isEmpty }.joined(separator: " · "), note: "")
            guard index.complete else { return chip }
            chip.note = one.airing ? "更新至 " + (one.maxIndex < 10 ? "0" : "") + "\(one.maxIndex)" : one.missing != 0 ? "\(one.count)/\(one.expected) 集" : "\(one.count) 集"
            chip.note += one.watched != 0 && one.unwatched == 0 ? " ✓" : one.watched != 0 ? " · 看到 \(one.watched)" : ""
            chip.missing = !one.airing && one.missing != 0
            return chip
        }
        return out
    }

    /// The episode 「继续看」 names, for the page that plays it; nil when it cannot be told.
    func nextItem(for cardID: String) async -> JSONValue? {
        guard let shelf, let index, let at = index.position(of: cardID), let next = index.cards[at].next,
              let id = await shelf.episodeID(card: cardID, season: next.s, number: next.e) else { return nil }
        return .object(["Id": .string(id), "Type": .string("Episode"), "SeriesId": .string(cardID), "SeriesName": .string(index.cards[at].name),
                        "ParentIndexNumber": .number(Double(next.s)), "IndexNumber": .number(Double(next.e))])
    }

    // MARK: The schedule

    /// The backend's list of the quarter, asked for when the table opens.
    func prepareSchedule() async {
        scheduled = true
        guard let backend, let index, index.enriched else { return }
        let fresh = await backend.schedule(clock: index.clock)
        // The day turned while the answer was under way: that one is asked for by itself.
        guard self.index?.clock.quarter == index.clock.quarter else { return }
        if fresh != answer { answer = fresh; changed?() }
    }

    func schedule(_ query: TVAnimeScheduleQuery) -> TVAnimeSchedulePage {
        guard let index, index.isSeries else { return TVAnimeSchedulePage() }
        let listed = index.enriched ? answer : nil
        let week = index.week(listed, mine: query.following, all: query.everything)
        var page = TVAnimeSchedulePage()
        page.canShowEverything = week.enriched
        if week.enriched, !week.quarter.isEmpty {
            page.quarters = [TVAnimeOption(id: week.quarter, title: AnimeQuarter(day: week.quarter + "-01").label, selected: true)]
        }
        page.summary = week.enriched
            ? "这一季在播 \(week.totals.all) 部 · 片库里有 \(week.totals.library) 部 · 我在追 \(week.totals.mine) 部"
            : "片库里正在放送 \(week.totals.all) 部 · 我在追 \(week.totals.mine) 部"
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        page.days = week.days.enumerated().map { at, day in
            TVAnimeScheduleDay(id: at + 1, title: names[day.weekday], date: Self.month(day.day), today: day.today, entries: day.items.map { entry(for: $0, index) })
        }
        // Works of the library open from here as well; the others are only named.
        func outside(_ group: String, _ titles: [String], _ places: [AnimeEntry?], _ words: String) -> [TVAnimeScheduleEntry] {
            zip(titles, places).enumerated().map { offset, one in
                var card = one.1.map { self.card($0, index, [:], id: "\(group).\(offset)") } ?? TVAnimeCard(id: "\(group).\(offset)", title: "")
                card.title = one.0
                return TVAnimeScheduleEntry(card: card, state: .words(words + (one.1 == nil ? " · 片库里没有" : "")))
            }
        }
        page.ended = outside("finished", week.finished, week.finishedAt, "这一季已经播完")
        page.upcoming = outside("later", week.later, week.laterAt, "还没开播")
        return page
    }

    private func entry(for one: AnimeWeek.Entry, _ index: AnimeIndex) -> TVAnimeScheduleEntry {
        let number = one.number == 0 ? nil : "第 " + (one.number == one.number.rounded() ? String(Int(one.number)) : String(one.number)) + " 集"
        let time = one.time.isEmpty ? nil : one.time
        guard let at = one.card else {
            // A show the library does not hold: the backend's name and cover, and nothing to open.
            var card = TVAnimeCard(id: "subject." + one.subjectId, title: one.title)
            card.poster = backend?.imageURL(one.image)
            card.hue = Self.hue(one.subjectId)
            return TVAnimeScheduleEntry(card: card, time: time, episode: number, state: .absent, following: false)
        }
        // Two seasons of one work can air in the same week: each entry is its own.
        let id = index.cards[at].id + "." + (one.season.map { String(index.cards[at].seasons[$0].i) } ?? "0")
        var card = self.card(AnimeEntry(card: at, season: one.season), index, [:], id: id)
        if let poster = one.poster { card.poster = image(poster.id, poster.tag, 400) }
        return TVAnimeScheduleEntry(card: card, time: time, episode: number, state: .words(one.state), following: one.mine)
    }
}
