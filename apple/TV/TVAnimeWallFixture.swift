import AppleCore
import Foundation

/// Invented works that stand in for the index while the anime wall is a
/// skeleton. Every work says outright what it is (airing, 在追, short of
/// episodes): nothing is inferred from dates, so nothing here is one of the
/// design's rules. The filtering below is plain membership in the lists the
/// works carry, enough to see the page move; it is not the index's, and goes
/// when the port of native/animeIndex.js answers these questions.
@MainActor final class TVAnimeWallFixture: TVAnimeWallSource {
    let libraryName: String
    let kind: AnimeLibraryKind
    /// With 获取番剧资料 off the wall has Emby's data alone (design, section 10).
    let backend: Bool
    var changed: (() -> Void)?
    /// So many readings of the library fail before one succeeds.
    private var failures: Int
    var load: TVAnimeWallLoad { failures > 0 ? .failed("服务器没有回答") : .ready }
    func retry() { failures -= 1; Task { changed?() } }
    private let works: [Work]
    private let absent: [Work]

    /// `item`: what every card opens, the fixture having one series and one film.
    /// `poster`: a picture for a card from --tv-fixture-art, by the card's id.
    /// `showcase` (--tv-fixture-showcase): the first row as hard as cards come.
    init(name: String, kind: AnimeLibraryKind, backend: Bool, item: JSONValue, poster: @MainActor (String) -> URL? = { _ in nil }, showcase: Bool = false, fails: Int = 0) {
        libraryName = name; self.kind = kind; self.backend = backend; failures = fails
        let all = kind == .series ? Self.series : Self.films
        works = all.map { work in
            var work = work
            work.card.item = item
            // Marks as a server keeps them, for the menu of a card.
            if var object = item.object, item["UserData"] == .null {
                object["UserData"] = .object(["Played": .bool(work.card.finished), "IsFavorite": .bool(false)]); work.card.item = .object(object)
            }
            if !backend { work = Self.embyOnly(work) }
            if showcase { work = Self.crowded(work) }
            work.card.poster = poster(work.card.id)
            return work
        }
        absent = backend && kind == .series ? Self.absent : []
    }

    var scheduleTitle: String? { kind == .series ? (backend ? "新番时间表" : "更新时间表") : nil }

    // MARK: The wall

    private static let groups: [(id: String, title: String, backend: Bool, options: [(String, String)])] = [
        ("state", "我的状态", false, [("following", "在追"), ("new", "有新集"), ("shelved", "搁置"), ("unseen", "没看过"), ("done", "看完"), ("favorite", "收藏")]),
        ("air", "放送", false, [("airing", "放送中"), ("ended", "已完结"), ("upcoming", "即将开播")]),
        ("year", "年份", false, [("2027", "2027"), ("2026", "2026"), ("2025", "2025"), ("2024", "2024"), ("2023", "2023"), ("old", "2018–2022")]),
        ("month", "季度", false, [("1", "1 月"), ("4", "4 月"), ("7", "7 月"), ("10", "10 月")]),
        ("weekday", "每周几", false, [("1", "周一"), ("2", "周二"), ("3", "周三"), ("4", "周四"), ("5", "周五"), ("6", "周六"), ("7", "周日")]),
        ("tag", "标签", true, ["日常", "奇幻", "科幻", "校园", "治愈", "冒险", "搞笑", "悬疑", "百合", "音乐", "运动", "战斗", "恋爱"].map { ($0, $0) }),
        ("source", "原作", true, ["漫画", "轻小说", "原创", "游戏", "小说"].map { ($0, $0) }),
        ("studio", "动画制作", true, ["星轨动画", "白塔工房", "青鸟映像", "月见工作室", "灯塔社"].map { ($0, $0) }),
        ("director", "监督", true, ["岸本 遥", "森川 透", "早濑 千寻", "久住 朗", "神原 纱"].map { ($0, $0) }),
        ("score", "评分", false, [("8", "8 分以上"), ("7", "7 分以上"), ("6", "6 分以上")]),
        ("length", "集数", false, [("short", "短篇"), ("one", "1 季度"), ("two", "2 季度"), ("long", "长篇")]),
        ("library", "片库", true, [("missing", "缺集")]),
    ]
    /// 评分 is one choice; the other groups take several.
    private static let single: Set<String> = ["score"]
    /// Series only: a film has no air state, weekday or episode count.
    private static let seriesOnly: Set<String> = ["air", "month", "weekday", "length", "library"]
    private static let presets: [(id: String, title: String, films: Bool, sort: String?)] = [
        ("updates", "追番更新", false, "updated"), ("season", "本季新番", false, nil), ("following", "在追", false, "played"),
        ("unfinished", "没看完的", false, "played"), ("unseenTop", "没看过的高分", true, "score"), ("recent", "最近入库", true, "added"),
        (TVAnimeWallModel.random, "随机一部", true, nil),
    ]
    private static let sorts: [(id: String, title: String, backend: Bool)] = [
        ("updated", "最近更新", false), ("premiere", "开播时间", false), ("rank", "Bangumi 排名", true), ("score", "评分", false),
        ("collected", "收藏人数", true), ("played", "最近观看", false), ("added", "入库时间", false), ("name", "片名", false),
    ]

    private func shownGroups() -> [(id: String, title: String, backend: Bool, options: [(String, String)])] {
        Self.groups.filter { (backend || !$0.backend) && (kind == .series || !Self.seriesOnly.contains($0.id)) }
    }
    /// Several of one group: any of them; of different groups: each; several tags: every one under 同时满足.
    private func matches(_ work: Work, _ filters: Set<String>, tags: TVAnimeTagMode, without group: String? = nil) -> Bool {
        var chosen: [String: [String]] = [:]
        for filter in filters {
            let name = String(filter.prefix { $0 != "." })
            if name != group { chosen[name, default: []].append(filter) }
        }
        return chosen.allSatisfy { name, options in
            name == TVAnimeTagMode.group && tags == .all ? options.allSatisfy(work.facets.contains) : options.contains(where: work.facets.contains)
        }
    }
    private func searched(_ work: Work, _ text: String) -> Bool {
        text.isEmpty || work.card.title.localizedCaseInsensitiveContains(text) || (work.card.original ?? "").localizedCaseInsensitiveContains(text)
    }

    func arrange(_ query: TVAnimeQuery) -> TVAnimeArrangement {
        guard failures <= 0 else { return TVAnimeArrangement() }
        // Choosing a second score drops the first.
        var filters = query.filters
        for group in Self.single {
            let chosen = filters.filter { $0.hasPrefix(group + ".") }.sorted()
            for extra in chosen.dropLast() { filters.remove(extra) }
        }
        let preset = Self.presets.first { $0.id == query.preset }
        let inPreset = works.filter { preset == nil || $0.presets.contains(preset!.id) }
        let found = inPreset.filter { searched($0, query.search) }
        let shown = found.filter { matches($0, filters, tags: query.tagMode) }
        let order = query.sort ?? preset?.sort ?? "updated"

        var result = TVAnimeArrangement(total: works.count)
        result.groups = shownGroups().map { group in
            let tags = group.id == TVAnimeTagMode.group
            return TVAnimeFilterGroup(id: group.id, title: group.title, single: Self.single.contains(group.id) || (tags && query.tagMode == .one), options: group.options.map { key, title in
                let id = group.id + "." + key
                // Under 同时满足 a further tag counts among the works that hold the chosen ones.
                let others = tags && query.tagMode == .all ? shown : found.filter { matches($0, filters, tags: query.tagMode, without: group.id) }
                return TVAnimeOption(id: id, title: title, count: others.filter { $0.facets.contains(id) }.count, selected: filters.contains(id))
            }, modes: tags ? TVAnimeTagMode.allCases.map { TVAnimeOption(id: $0.rawValue, title: $0.title, selected: $0 == query.tagMode) } : [])
        }
        result.presets = Self.presets.filter { kind == .series || $0.films }.map { preset in
            let counted = !["recent", TVAnimeWallModel.random].contains(preset.id)
            return TVAnimeOption(id: preset.id, title: preset.title, count: counted ? works.filter { $0.presets.contains(preset.id) }.count : nil,
                                 selected: query.preset == preset.id)
        }
        result.sorts = Self.sorts.filter { backend || !$0.backend }.map { TVAnimeOption(id: $0.id, title: $0.title, selected: $0.id == order) }
        result.chosen = result.groups.flatMap { $0.options.filter(\.selected) }
            + (query.search.isEmpty ? [] : [TVAnimeOption(id: TVAnimeWallModel.searchCondition, title: "搜索：" + query.search, selected: true)])

        let sorted = shown.sorted { Self.before($0, $1, order, up: way(order, query) == .ascending) }
        result.way = way(order, query)
        if order == "premiere" {
            // By first broadcast the wall is in quarters, each under its name.
            var names: [String] = [], cards: [String: [TVAnimeCard]] = [:]
            for work in sorted {
                if cards[work.card.quarter] == nil { names.append(work.card.quarter) }
                cards[work.card.quarter, default: []].append(work.card)
            }
            result.sections = names.map { TVAnimeSection(id: $0, title: "\($0) · \(cards[$0]!.count) 部", cards: cards[$0]!) }
        } else if !sorted.isEmpty {
            result.sections = [TVAnimeSection(id: "all", title: nil, cards: sorted.map(\.card))]
        }
        return result
    }

    private static func own(_ order: String) -> SortDirection { ["name", "rank"].contains(order) ? .ascending : .descending }
    private func way(_ order: String, _ query: TVAnimeQuery) -> SortDirection { query.direction.inForce(descending: Self.own(order) == .descending) }
    func kept(_ direction: SortDirection, sort: String) -> SortDirection { direction.kept(descending: Self.own(sort) == .descending) }
    private static func before(_ a: Work, _ b: Work, _ order: String, up: Bool) -> Bool {
        func key(_ work: Work) -> Double {
            switch order {
            case "premiere": work.premiere
            case "rank": work.rank
            case "score": work.score
            case "collected": work.collected
            case "played": work.played
            case "added": work.added
            default: work.updated
            }
        }
        if order == "name" { return a.card.title.localizedStandardCompare(b.card.title) == (up ? .orderedAscending : .orderedDescending) }
        return key(a) == key(b) ? a.card.id < b.card.id : (key(a) < key(b)) == up
    }

    // MARK: The schedule

    func schedule(_ query: TVAnimeScheduleQuery) -> TVAnimeSchedulePage {
        let quarters = backend ? [("2026 秋", "2026 秋"), ("2026 夏", "2026 夏")] : [("2026 秋", "2026 秋")]
        let quarter = quarters.contains { $0.0 == query.quarter } ? query.quarter! : "2026 秋"
        var page = TVAnimeSchedulePage(quarters: quarters.map { TVAnimeOption(id: $0.0, title: $0.1, selected: $0.0 == quarter) })
        page.canShowEverything = backend
        func shown(_ works: [Work]) -> [Work] { works.filter { !query.following || $0.following } }
        let all = works + (query.everything ? absent : []), listed = shown(all.filter { $0.card.quarter == quarter })
        func entry(_ work: Work) -> TVAnimeScheduleEntry {
            TVAnimeScheduleEntry(card: work.card, time: backend ? work.time : nil, episode: work.episode,
                                 state: work.week ?? (work.card.item == .null ? .absent : .watched), following: work.following)
        }
        // The fixture's week: Monday the 7th to Sunday the 13th of December 2026, today the Wednesday.
        let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        let now = quarter == "2026 秋"
        page.days = (1...7).map { day in
            TVAnimeScheduleDay(id: day, title: names[day - 1], date: "12/" + String(format: "%02d", 6 + day), today: now && day == 3,
                               entries: listed.filter { $0.weekday == day }.sorted { ($0.time ?? "") < ($1.time ?? "") }.map(entry))
        }
        // Emby alone does not know the dates of what is over or to come.
        guard backend else { return page }
        // This quarter as at its end: every work of the library that is over stands for one that finished in it, more than a
        // row of them, and what begins next is known. The summer before has nothing left in the week.
        func beside(_ works: [Work], _ time: (Int) -> String) -> [TVAnimeScheduleEntry] {
            shown(works).enumerated().map { at, work in
                let card = work.card, state: TVAnimeScheduleState = card.item == .null ? .absent
                    : .words(work.facets.contains("air.upcoming") ? "还没播出" : card.finished ? "看完了" : card.unwatched.map { "还有 \($0) 集没看" } ?? "已入库")
                return TVAnimeScheduleEntry(card: card, time: time(at), state: state, following: work.following)
            }
        }
        page.ended = beside((now ? all : listed).filter { $0.facets.contains("air.ended") } + (now && query.everything ? Self.over : [])) { now ? "12/\(6 - $0 / 3) 播完" : "9/\(27 - $0) 播完" }
        page.upcoming = now ? beside(all.filter { $0.facets.contains("air.upcoming") }) { _ in "1/8 开播" } : []
        return page
    }

    // MARK: The works

    fileprivate struct Work {
        var card: TVAnimeCard
        /// The filter options the work is listed under.
        var facets: Set<String> = []
        var presets: Set<String> = []
        // What the orders sort by, larger first.
        var updated = 0.0, premiere = 0.0, rank = Double.infinity, score = 0.0, collected = 0.0, played = 0.0, added = 0.0
        // Its place in this week's table.
        var weekday: Int?
        var time: String?
        var episode: String?
        var week: TVAnimeScheduleState?
        var following = false
    }
    fileprivate enum Air { case airing(Int, String), ended, upcoming(String) }
    fileprivate enum Watch { case unseen, following(seen: Int, new: Bool), shelved(seen: Int), done }

    /// Every mark at once on the first row's cards: a title on two lines, a
    /// score that names its source and an unwatched count of three digits, so
    /// that the corners, the row's top edge and the white over a light poster
    /// can be looked at (Codex, Apple stage 3b).
    private static func crowded(_ work: Work) -> Work {
        var work = work
        let long = ["fixture.anime.01": "星海纪事：群星之间寻找回家的航线", "fixture.anime.20": "猫又事务所 第二季 · 尾巴分成两条的委托人"]
        guard ["fixture.anime.01", "fixture.anime.20", "fixture.anime.05", "fixture.anime.12"].contains(work.card.id) else { return work }
        if let title = long[work.card.id] { work.card.title = title }
        if work.card.score != nil { work.card.scoreSource = "TMDB" }
        work.card.finished = false
        work.card.unwatched = ["fixture.anime.01": 128, "fixture.anime.20": 112, "fixture.anime.05": 245, "fixture.anime.12": 9][work.card.id]
        work.card.hasNew = work.card.id == "fixture.anime.01"
        return work
    }

    /// With Emby's data alone: TMDB's score, no tags, makers or rank, and no count of what is missing.
    private static func embyOnly(_ work: Work) -> Work {
        var work = work
        work.card.scoreSource = work.card.score == nil ? nil : "TMDB"
        work.card.tags = []; work.card.rank = nil; work.card.studio = nil; work.card.votes = nil; work.card.links = []
        // How many episodes a season has, and when it is broadcast, only the backend knows.
        let have = String(work.card.episodes.prefix { $0 != " " })
        if work.card.ribbon.hasPrefix("片库") { work.card.ribbon = have + " 集"; work.card.episodes = have }
        if work.card.airing {
            work.card.ribbon = "更新至 " + have; work.card.episodes = have
            work.card.line = work.card.line.split(separator: " ").filter { !$0.contains(":") }.joined(separator: " ")
        }
        work.card.seasons = work.card.seasons.map { var chip = $0; chip.missing = false; chip.note = String(chip.note.prefix { $0 != "/" }) + (chip.note.contains("/") ? " 集" : ""); return chip }
        work.facets = work.facets.filter { id in !["tag", "source", "studio", "director", "library"].contains { id.hasPrefix($0 + ".") } }
        return work
    }

    private static let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private static let seasonNames = [1: "冬", 4: "春", 7: "夏", 10: "秋"]

    /// `days`: how long ago the newest episode came into the library; `played`: how long ago it was last watched.
    private static func show(_ number: Int, _ title: String, _ original: String, _ year: Int, _ month: Int, _ air: Air, _ watch: Watch,
                             have: Int, of total: Int, score: Double?, votes: Int = 900, rank: Int? = nil, tags: [String], source: String,
                             studio: Int, director: Int, days: Int, played: Int? = nil, favorite: Bool = false, seasons: Int = 1, years: String? = nil,
                             week: TVAnimeScheduleState? = nil, _ overview: String) -> Work {
        let studios = ["星轨动画", "白塔工房", "青鸟映像", "月见工作室", "灯塔社"], directors = ["岸本 遥", "森川 透", "早濑 千寻", "久住 朗", "神原 纱"]
        let quarter = "\(year) \(seasonNames[month]!)", id = String(format: "fixture.anime.%02d", number)
        var card = TVAnimeCard(id: id, title: title, original: original, hue: Double((number * 37) % 100) / 100)
        var work = Work(card: card)
        var facets: Set<String> = ["year." + (year >= 2023 ? String(year) : "old"), "month.\(month)", "source." + source,
                                   "studio." + studios[studio], "director." + directors[director]]
        tags.forEach { facets.insert("tag." + $0) }
        facets.insert("length." + (total <= 6 ? "short" : total <= 13 ? "one" : total <= 26 ? "two" : "long"))
        // A score counts once 50 people have given one.
        if let score, votes >= 50 {
            card.score = String(format: "%.1f", score); card.scoreHigh = score >= 8; work.score = score
            for floor in [8, 7, 6] where score >= Double(floor) { facets.insert("score.\(floor)") }
        }
        card.votes = score.map { String(format: "%.1f", $0) + " · \(votes) 人评分" }
        card.rank = rank.map { "#\($0)" }; work.rank = rank.map(Double.init) ?? .infinity
        card.studio = studios[studio]; card.tags = Array(tags.prefix(2)); card.quarter = quarter; card.overview = overview
        card.links = [TVAnimeLinks(id: "tag", title: "标签", links: tags.map { TVAnimeOption(id: "tag." + $0, title: $0) }),
                      TVAnimeLinks(id: "source", title: "原作", links: [TVAnimeOption(id: "source." + source, title: source)]),
                      TVAnimeLinks(id: "studio", title: "动画制作", links: [TVAnimeOption(id: "studio." + studios[studio], title: studios[studio])]),
                      TVAnimeLinks(id: "director", title: "监督", links: [TVAnimeOption(id: "director." + directors[director], title: directors[director])])]
        let count = String(format: "%02d", have)
        switch air {
        case .airing(let weekday, let time):
            facets.formUnion(["air.airing", "weekday.\(weekday)"])
            card.airing = true; card.ribbon = "更新至 \(count) / \(total)"; card.line = "\(quarter) · \(weekdays[weekday - 1]) \(time)"
            card.episodes = "\(have) / \(total)"
            work.weekday = weekday; work.time = time; work.episode = "第 \(have + 1) 集"
        case .ended:
            facets.insert("air.ended")
            card.line = years ?? quarter
            if seasons > 1 { card.ribbon = "\(seasons) 季 · \(have) 集"; card.episodes = "\(have)" }
            else if have < total { card.ribbon = "片库 \(have) / \(total) 集"; card.episodes = "\(have) / \(total)"; facets.insert("library.missing") }
            else { card.ribbon = "全 \(total) 集"; card.episodes = "\(total)" }
        case .upcoming(let date):
            facets.insert("air.upcoming")
            card.ribbon = date + " 开播"; card.line = quarter; card.episodes = "—"
        }
        switch watch {
        case .unseen:
            facets.insert("state.unseen"); card.status = "没看过"
            if (work.score >= 7) { work.presets.insert("unseenTop") }
        case .following(let seen, let new):
            facets.insert("state.following"); if new { facets.insert("state.new"); work.presets.insert("updates") }
            card.unwatched = have - seen; card.hasNew = new; card.progress = Double(seen) / Double(max(1, total))
            card.status = new ? "在追 · 有新集" : "在追"; card.watched = "看到第 \(seen) 集"
            if have > seen { card.next = "继续看第 \(seen + 1) 集" }
            work.presets.formUnion(["following", "unfinished"]); work.following = true
        case .shelved(let seen):
            facets.insert("state.shelved"); card.unwatched = have - seen; card.progress = Double(seen) / Double(max(1, total))
            card.status = "搁置"; card.watched = "看到第 \(seen) 集"; card.next = "继续看第 \(seen + 1) 集"
            work.presets.insert("unfinished")
        case .done:
            facets.insert("state.done"); card.finished = true; card.status = "看完"; card.watched = "已看完"
        }
        if favorite { facets.insert("state.favorite") }
        if year == 2026, month == 10 { work.presets.insert("season") }
        work.presets.insert("recent")
        card.added = days == 0 ? "今天" : "\(days) 天前"
        card.seasons = seasons > 1 ? (1...seasons).map { TVAnimeSeasonChip(id: "\(id).s\($0)", title: "第 \($0) 季", note: "\(have / seasons) 集 · 已看完") }
            : [TVAnimeSeasonChip(id: id + ".s1", title: "第 1 季 · " + quarter, note: have < total ? "\(have)/\(total) 集" : "\(total) 集", missing: facets.contains("library.missing"))]
        work.card = card; work.facets = facets
        work.updated = -Double(days); work.added = -Double(days + (seasons > 1 ? 400 : 0)); work.played = played.map { -Double($0) } ?? -.infinity
        work.premiere = Double(year * 100 + month); work.collected = Double(votes) * 2.5
        work.week = week
        return work
    }

    private static let series: [Work] = [
        show(1, "星海纪事", "Chronicle of the Star Sea", 2026, 10, .airing(5, "23:30"), .following(seen: 6, new: true), have: 8, of: 12, score: 8.4, votes: 5210, rank: 212,
             tags: ["科幻", "冒险"], source: "原创", studio: 0, director: 0, days: 0, played: 2, favorite: true, week: .later,
             "一艘失去航图的考察船，在群星之间寻找回家的航线。隔离测试用的番剧资料。"),
        show(2, "雾港侦探社", "Kirikou Detective Office", 2026, 10, .airing(6, "25:30"), .following(seen: 9, new: false), have: 9, of: 13, score: 7.9, votes: 2104, rank: 640,
             tags: ["悬疑", "日常"], source: "小说", studio: 1, director: 1, days: 3, played: 3, week: .later,
             "常年起雾的港口小城里，一间只在夜里开门的侦探社。"),
        show(3, "千灯夜行", "Night of a Thousand Lanterns", 2026, 10, .airing(3, "24:00"), .unseen, have: 9, of: 12, score: 7.6, votes: 1320,
             tags: ["奇幻", "冒险"], source: "漫画", studio: 2, director: 2, days: 6, week: .today("今天 24:00 播出"),
             "提灯的少年走过一千个夜晚，把迷路的人送回家。"),
        show(4, "风铃坂的夏天", "Summer on Fuurin Hill", 2026, 7, .ended, .done, have: 12, of: 12, score: 8.1, votes: 3050, rank: 388,
             tags: ["日常", "治愈"], source: "轻小说", studio: 3, director: 3, days: 70, played: 60,
             "坡道尽头的旧宅，一个只属于四个人的夏天。"),
        show(5, "放学后天文部", "After-School Astronomy Club", 2026, 10, .airing(1, "22:00"), .following(seen: 8, new: true), have: 10, of: 12, score: 7.8, votes: 1880,
             tags: ["校园", "日常", "百合"], source: "漫画", studio: 3, director: 4, days: 1, played: 5, week: .unwatched(2),
             "只有两名部员的天文部，和一台修不好的望远镜。"),
        show(6, "钢之花嫁", "The Steel Bride", 2026, 10, .airing(7, "17:00"), .shelved(seen: 2), have: 10, of: 24, score: 6.9, votes: 760,
             tags: ["战斗", "奇幻"], source: "游戏", studio: 4, director: 0, days: 2, played: 40, week: .later,
             "被许配给机械城主的公主，带着一把不肯出鞘的剑。"),
        show(7, "银翼邮差", "Silver Wing Courier", 2025, 4, .ended, .shelved(seen: 5), have: 24, of: 24, score: 8.6, votes: 8800, rank: 88,
             tags: ["冒险", "治愈"], source: "漫画", studio: 0, director: 1, days: 230, played: 120,
             "群岛之间没有桥，信件由骑着滑翔翼的邮差送达。"),
        show(8, "深夜便利店物语", "Midnight Convenience Store", 2026, 10, .airing(4, "25:00"), .unseen, have: 10, of: 12, score: 7.2, votes: 640,
             tags: ["日常", "搞笑"], source: "原创", studio: 1, director: 2, days: 5, week: .later,
             "凌晨两点的便利店，来的客人不一定都是人。"),
        show(9, "龙与算盘", "Dragon and Abacus", 2024, 1, .ended, .done, have: 12, of: 12, score: 7.5, votes: 1500,
             tags: ["奇幻", "搞笑"], source: "轻小说", studio: 2, director: 3, days: 600, played: 500, favorite: true,
             "会计出身的勇者发现，恶龙最怕的是查账。"),
        show(10, "第七音乐室", "Music Room No. 7", 2025, 10, .ended, .unseen, have: 8, of: 12, score: 8.0, votes: 2300, rank: 455,
             tags: ["音乐", "校园"], source: "原创", studio: 3, director: 4, days: 300,
             "旧校舍里没人用的第七音乐室，每到放学就传出琴声。"),
        show(11, "潮汐列车", "Tidal Train", 2023, 7, .ended, .unseen, have: 13, of: 13, score: 8.8, votes: 12400, rank: 41,
             tags: ["科幻", "悬疑"], source: "小说", studio: 0, director: 0, days: 800,
             "退潮时才出现的铁轨，通向一座地图上没有的车站。"),
        show(12, "明日的便当", "Tomorrow's Bento", 2026, 10, .airing(2, "23:00"), .following(seen: 10, new: false), have: 10, of: 12, score: 7.4, votes: 980,
             tags: ["日常", "治愈"], source: "漫画", studio: 4, director: 1, days: 1, played: 1, week: .watched,
             "每天一盒便当，写给明天的自己。"),
        show(13, "白夜回廊", "Corridor of White Nights", 2027, 1, .upcoming("1/08"), .unseen, have: 0, of: 12, score: nil,
             tags: ["奇幻", "悬疑"], source: "游戏", studio: 1, director: 2, days: 0,
             "极北的修道院里，一条走不到尽头的回廊。"),
        show(14, "机巧少女物语", "Tales of the Clockwork Girl", 2020, 4, .ended, .done, have: 36, of: 36, score: 7.7, votes: 4100, rank: 720,
             tags: ["战斗", "科幻"], source: "游戏", studio: 2, director: 3, days: 30, played: 400, seasons: 3, years: "2020–2022",
             "发条驱动的少女，在三个季度里走遍了整片大陆。"),
        show(15, "小镇的排球部", "Small Town Volleyball Club", 2026, 7, .ended, .following(seen: 7, new: false), have: 12, of: 12, score: 7.7, votes: 1700,
             tags: ["运动", "校园"], source: "漫画", studio: 4, director: 4, days: 75, played: 8,
             "凑不齐六个人的排球部，目标是先赢一局。"),
        show(16, "魔女的旧书店", "The Witch's Old Bookshop", 2025, 7, .ended, .unseen, have: 12, of: 12, score: 8.3, votes: 3900, rank: 260,
             tags: ["奇幻", "治愈", "百合"], source: "轻小说", studio: 3, director: 0, days: 420,
             "书架深处的每一本书，都记着一个被忘掉的咒语。"),
        show(17, "零点电台", "Radio at Zero O'Clock", 2026, 10, .airing(5, "24:30"), .unseen, have: 9, of: 12, score: 7.1, votes: 31,
             tags: ["音乐", "日常"], source: "原创", studio: 1, director: 1, days: 4, week: .waiting,
             "午夜零点开播的地方电台，只收得到写信来的人。"),
        show(18, "北境骑士团", "Knights of the Northern Border", 2021, 10, .ended, .shelved(seen: 14), have: 48, of: 48, score: 6.8, votes: 2600,
             tags: ["战斗", "奇幻"], source: "轻小说", studio: 0, director: 2, days: 900, played: 700,
             "守着一道没有敌人来犯的边境，骑士们开始怀疑命令本身。"),
        show(19, "纸飞机与海", "Paper Planes and the Sea", 2024, 7, .ended, .done, have: 12, of: 12, score: 7.4, votes: 1200,
             tags: ["恋爱", "校园"], source: "漫画", studio: 2, director: 4, days: 520, played: 450,
             "从教学楼顶飞出去的纸飞机，落进了另一个人的夏天。"),
        show(20, "猫又事务所", "Nekomata Agency", 2026, 10, .airing(3, "23:30"), .following(seen: 7, new: true), have: 9, of: 12, score: 7.3, votes: 870,
             tags: ["搞笑", "奇幻"], source: "漫画", studio: 4, director: 3, days: 0, played: 7, week: .unwatched(2),
             "两条尾巴的猫开的事务所，专接人类办不了的委托。"),
        show(21, "群青赛道", "Ultramarine Track", 2025, 1, .ended, .unseen, have: 12, of: 12, score: 7.9, votes: 2050,
             tags: ["运动"], source: "原创", studio: 0, director: 4, days: 650,
             "田径场上的四百米，是她离大海最近的距离。"),
        show(22, "时计塔的学徒", "Apprentice of the Clock Tower", 2026, 7, .ended, .unseen, have: 5, of: 6, score: 6.9, votes: 540,
             tags: ["奇幻", "冒险"], source: "游戏", studio: 1, director: 0, days: 90,
             "钟楼停摆的那天，学徒成了城里唯一知道时间的人。"),
        show(23, "雨宿咖啡馆", "Rain Shelter Café", 2023, 10, .ended, .done, have: 12, of: 12, score: 8.2, votes: 4700, rank: 150,
             tags: ["日常", "治愈", "恋爱"], source: "漫画", studio: 3, director: 1, days: 760, played: 300, favorite: true,
             "只在下雨天营业的咖啡馆，菜单上写着今天的天气。"),
        show(24, "废土电波", "Wasteland Signal", 2026, 10, .airing(6, "22:30"), .unseen, have: 10, of: 12, score: 7.0, votes: 690,
             tags: ["科幻", "战斗"], source: "原创", studio: 2, director: 2, days: 3, week: .off,
             "荒原上最后一座信号塔，还在播着没人回应的呼叫。"),
    ]

    /// This quarter's works that the library does not hold: only in the schedule, and only when asked for.
    private static let absent: [Work] = [
        (25, "砂之图书馆", "Library of Sand", 2, "23:00"), (26, "海猫食堂", "Sea Cat Diner", 4, "22:30"),
        (27, "逆光的击剑部", "Fencing Club Against the Light", 6, "24:00"), (28, "月面观光指南", "A Tourist's Guide to the Moon", 7, "23:30"),
    ].map { number, title, original, weekday, time in
        var work = show(number, title, original, 2026, 10, .airing(weekday, time), .unseen, have: 0, of: 12, score: 6.5 + Double(number % 4) / 2, votes: 400,
                        tags: ["日常"], source: "原创", studio: number % 5, director: number % 5, days: 0, week: .absent, "片库里没有的当季新番。")
        work.card.ribbon = ""; work.card.status = "片库里没有"; work.card.seasons = []; work.card.unwatched = nil
        work.episode = "第 10 集"
        return work
    }

    /// One that is over and was never in the library: behind the button, with the whole quarter only.
    private static let over: [Work] = {
        var work = show(29, "沉船打捞日志", "Salvage Log", 2026, 10, .ended, .unseen, have: 0, of: 8, score: 6.9, votes: 210,
                        tags: ["冒险"], source: "原创", studio: 1, director: 3, days: 0, "片库里没有的当季新番。")
        work.card.ribbon = ""; work.card.status = "片库里没有"; work.card.seasons = []
        return [work]
    }()

    private static let films: [Work] = [
        (1, "星海纪事 剧场版：归航", 2026, 8.5, 6400, 96, "科幻", true, 12), (2, "风铃坂的夏天 特别篇", 2026, 7.8, 900, 420, "日常", false, 40),
        (3, "潮汐列车 终点站", 2024, 8.9, 15200, 30, "科幻", false, 300), (4, "龙与算盘 年终决算", 2025, 7.2, 1100, 0, "搞笑", true, 200),
        (5, "银翼邮差 最后一封信", 2025, 8.3, 5200, 180, "治愈", false, 150), (6, "雨宿咖啡馆 晴天休业", 2024, 7.9, 2400, 260, "恋爱", true, 380),
        (7, "北境骑士团 序章", 2021, 6.6, 800, 0, "战斗", false, 900), (8, "群青赛道 夏之卷", 2025, 7.6, 1300, 0, "运动", false, 90),
    ].map { number, title, year, score, votes, rank, tag, seen, days in
        var work = show(100 + number, title, "", year, 7, .ended, seen ? .done : .unseen, have: 1, of: 1, score: score, votes: votes, rank: rank == 0 ? nil : rank,
                        tags: [tag], source: "原创", studio: number % 5, director: number % 5, days: days, played: seen ? days : nil, "隔离测试用的剧场版资料。")
        work.card.original = nil; work.card.ribbon = ""; work.card.line = String(year); work.card.quarter = String(year); work.card.episodes = "剧场版"
        work.card.seasons = []; work.presets.remove("season")
        work.facets = work.facets.filter { id in !seriesOnly.contains { id.hasPrefix($0 + ".") } }
        return work
    }
}
