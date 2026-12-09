import AppleCore
import Combine
import Foundation

// The anime wall on Apple TV (design of 2026-12-04, sections 7 to 9): what
// its views draw, and the questions they put to whatever holds the library.
//
// Nothing here works a rule out. Which season a card stands for, what is
// airing, 在追／有新集／搁置, the numbers beside the filters and the merging
// of duplicate entries belong to the index, which is ported from
// native/animeIndex.js and compared with it case by case. Until it is here,
// TVAnimeWallFixture answers with invented works.

/// One choice: a filter option, a preset, a sort order, a quarter.
struct TVAnimeOption: Identifiable, Equatable {
    let id: String
    var title: String
    /// How many works are left with it chosen; nil where no number is shown.
    var count: Int?
    var selected = false
}

struct TVAnimeFilterGroup: Identifiable, Equatable {
    let id: String
    var title: String
    /// One option at a time (the score): choosing another lets go of the first.
    var single = false
    var options: [TVAnimeOption]
}

/// A line of the info bar whose entries can become filters: 标签, 原作, 动画制作, 监督.
struct TVAnimeLinks: Identifiable, Equatable {
    let id: String
    var title: String
    /// Each id is the filter option it turns on.
    var links: [TVAnimeOption]
}

/// Another season, film or OVA of the work that the library holds.
struct TVAnimeSeasonChip: Identifiable, Equatable {
    let id: String
    var title: String
    var note: String
    /// Fewer episodes in the library than the season has.
    var missing = false
}

struct TVAnimeCard: Identifiable, Equatable {
    let id: String
    /// What a press opens; null for a work the library does not hold.
    var item: JSONValue = .null
    var title: String
    var original: String?
    var poster: URL?
    /// The colour of the placeholder while there is no poster, 0 to 1 around the wheel.
    var hue: Double = 0.6

    // The marks on the poster.
    var score: String?
    /// "TMDB" where the score is not Bangumi's.
    var scoreSource: String?
    /// 8 and above is gold.
    var scoreHigh = false
    /// Shown only for a work watched in part.
    var unwatched: Int?
    /// 有新集: the count is red.
    var hasNew = false
    /// A tick, and the poster a little darker.
    var finished = false
    /// 「更新至 08 / 12」「全 12 集」「片库 8 / 12 集」「12/25 开播」.
    var ribbon = ""
    /// 放送中: the ribbon is gold.
    var airing = false
    var progress: Double?

    // Under the poster.
    /// 「2026 秋 · 周五 23:30」, a quarter, or a range of years.
    var line = ""
    var tags: [String] = []

    // The columns of the list view.
    var quarter = ""
    var episodes = ""
    var rank: String?
    var studio: String?
    var added = ""
    var status = ""

    // The info bar.
    var votes: String?
    var links: [TVAnimeLinks] = []
    var overview = ""
    var watched: String?
    /// 「继续看第 7 集」.
    var next: String?
    var seasons: [TVAnimeSeasonChip] = []
}

/// The cards under one heading; sorted by first broadcast, a quarter each.
struct TVAnimeSection: Identifiable, Equatable {
    let id: String
    var title: String?
    var cards: [TVAnimeCard]
}

/// What the viewer has asked the wall for.
struct TVAnimeQuery: Equatable {
    var filters: Set<String> = []
    var preset: String?
    /// nil is the library's own order: 最近更新.
    var sort: String?
    var search = ""
}

/// The answer to a query: the cards, and every choice with its number and its tick.
struct TVAnimeArrangement: Equatable {
    /// The works of the library, whatever is chosen.
    var total = 0
    var sections: [TVAnimeSection] = []
    var groups: [TVAnimeFilterGroup] = []
    var presets: [TVAnimeOption] = []
    var sorts: [TVAnimeOption] = []
    /// The conditions in force, in the order they are listed above the cards.
    var chosen: [TVAnimeOption] = []
}

enum TVAnimeScheduleState: Equatable {
    /// In the library: this week's episode watched, or so many still to watch.
    case watched, unwatched(Int)
    /// Broadcast, not yet in the library.
    case waiting
    /// 「今天 23:30 播出」.
    case today(String)
    /// Later this week.
    case later
    /// No episode this week.
    case off
    /// Not in the library; listed only with 展示全部当季新番.
    case absent
    /// The index's own words for where this week's episode stands.
    case words(String)
}

struct TVAnimeScheduleEntry: Identifiable, Equatable {
    var id: String { card.id }
    var card: TVAnimeCard
    /// The device's own time; a day runs from 5:00, so 「25:30」 is 1:30 the next morning.
    var time: String?
    var episode: String?
    var state: TVAnimeScheduleState
    var following = false
}

struct TVAnimeScheduleDay: Identifiable, Equatable {
    /// 1 Monday to 7 Sunday.
    let id: Int
    var title: String
    var date: String
    var today = false
    var entries: [TVAnimeScheduleEntry] = []
}

struct TVAnimeScheduleQuery: Equatable {
    /// nil is the quarter now airing.
    var quarter: String?
    /// 只看我在追的.
    var following = false
    /// 展示全部当季新番: the works the library does not hold are listed too.
    var everything = false
}

struct TVAnimeSchedulePage: Equatable {
    var quarters: [TVAnimeOption] = []
    var days: [TVAnimeScheduleDay] = []
    /// Finished this quarter, and not yet started: under the table, out of the columns.
    var ended: [TVAnimeScheduleEntry] = []
    var upcoming: [TVAnimeScheduleEntry] = []
    /// The backend lists the quarter, so the shows the library does not hold can be shown too.
    var canShowEverything = false
    /// 「这一季在播 42 部 · 片库里有 18 部 · 我在追 6 部」.
    var summary = ""
}

/// Whether the source has a library to answer from yet.
enum TVAnimeWallLoad: Equatable {
    case ready, loading
    /// The library could not be read; the page then shows the plain poster wall.
    case failed(String)
}

/// A card for the view to move the focus to. Asking for the same card twice is two requests.
struct TVAnimeFocusRequest: Equatable {
    let id: String
    let serial: Int
}

/// Whatever holds the library answers these. Each answer is whole: the views
/// draw it as it is.
@MainActor protocol TVAnimeWallSource: AnyObject {
    var libraryName: String { get }
    var kind: AnimeLibraryKind { get }
    /// 「新番时间表」, or 「更新时间表」 with Emby's data alone; nil where there is none (a film library).
    var scheduleTitle: String? { get }
    func arrange(_ query: TVAnimeQuery) -> TVAnimeArrangement
    func schedule(_ query: TVAnimeScheduleQuery) -> TVAnimeSchedulePage
    /// Called when the library the source answers from is newer: every answer is then asked for again.
    var changed: (() -> Void)? { get set }
    var load: TVAnimeWallLoad { get }
    /// Beside the count while the library is still being read: 「正在读取集数」.
    var note: String? { get }
    var searchHint: String { get }
    /// The order a search starts in (by how well a title matches), where the source has one.
    var searchSort: String? { get }
    /// The query a preset turns a query into; nil where a preset is a list of its own (`TVAnimeQuery.preset`).
    func applying(preset id: String, to query: TVAnimeQuery) -> TVAnimeQuery?
    /// What the schedule needs from elsewhere, asked for when it opens.
    func prepareSchedule() async
    /// The episode a card's 「继续看」 names; nil opens the work instead.
    func nextItem(for cardID: String) async -> JSONValue?
    /// The wall is on screen again.
    func revisit()
}
extension TVAnimeWallSource {
    var load: TVAnimeWallLoad { .ready }
    var note: String? { nil }
    var searchHint: String { "搜索片名、原名" }
    var searchSort: String? { nil }
    func applying(preset id: String, to query: TVAnimeQuery) -> TVAnimeQuery? { nil }
    func prepareSchedule() async {}
    func nextItem(for cardID: String) async -> JSONValue? { nil }
    func revisit() {}
}

/// One library's wall: what is chosen, what is shown, and which card the info bar is about.
@MainActor final class TVAnimeWallModel: ObservableObject {
    enum Layout: String { case posters, list }
    enum Screen { case wall, schedule }
    /// The preset that picks a card rather than a set of cards.
    static let random = "random"
    /// The searched text, where it is listed among the conditions.
    static let searchCondition = "search"

    let source: any TVAnimeWallSource
    @Published private(set) var query = TVAnimeQuery()
    @Published private(set) var arrangement = TVAnimeArrangement()
    @Published private(set) var layout = Layout.posters
    @Published private(set) var screen = Screen.wall
    /// The card the info bar is about: the last one the focus was on.
    @Published private(set) var selectedID: String?
    /// A card for the view to move the focus to: 随机一部, or the work just returned from.
    @Published private(set) var focusRequest: TVAnimeFocusRequest?
    private var requests = 0
    /// The filter groups shown open.
    @Published private(set) var expanded: Set<String> = []
    @Published private(set) var scheduleQuery = TVAnimeScheduleQuery()
    @Published private(set) var schedulePage = TVAnimeSchedulePage()
    @Published private(set) var scheduleSelectedID: String?
    @Published private(set) var load = TVAnimeWallLoad.ready
    @Published private(set) var note: String?
    /// The library could not be read and there is nothing to show: the page goes back to the plain poster wall.
    var failed: (() -> Void)?
    /// The order chosen before a search put its own in its place.
    private var sortBeforeSearch: String?
    private let pick: (Int) -> Int

    /// `pick`: chooses among so many cards, for 随机一部.
    init(source: any TVAnimeWallSource, pick: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.source = source
        self.pick = pick
        arrangement = source.arrange(query)
        load = source.load; note = source.note
        // The first groups are open; the long ones open when asked.
        expanded = Set(arrangement.groups.prefix(3).map(\.id))
        selectedID = cards.first?.id
        source.changed = { [weak self] in self?.sourceChanged() }
    }

    /// The library behind the wall is newer: the same questions, asked again.
    private func sourceChanged() {
        let first = arrangement.groups.isEmpty
        load = source.load; note = source.note
        rearrange()
        if first { expanded = Set(arrangement.groups.prefix(3).map(\.id)) }
        if screen == .schedule { reschedule() }
        if case .failed = load { failed?() }
    }

    var cards: [TVAnimeCard] { arrangement.sections.flatMap(\.cards) }
    var selected: TVAnimeCard? { cards.first { $0.id == selectedID } }
    /// 「36 / 729 部」 once anything is chosen, 「729 部」 before.
    var countText: String {
        cards.count == arrangement.total ? "\(arrangement.total) 部" : "\(cards.count) / \(arrangement.total) 部"
    }
    var sortTitle: String { arrangement.sorts.first(where: \.selected)?.title ?? "" }
    var scheduleEntries: [TVAnimeScheduleEntry] { schedulePage.days.flatMap(\.entries) + schedulePage.ended + schedulePage.upcoming }
    var scheduleSelected: TVAnimeScheduleEntry? { scheduleEntries.first { $0.id == scheduleSelectedID } }

    private func rearrange() {
        arrangement = source.arrange(query)
        // The info bar stays on its card while the card is still shown.
        if selected == nil { selectedID = cards.first?.id }
    }

    func toggle(filter id: String) {
        if query.filters.contains(id) {
            query.filters.remove(id)
        } else {
            if let group = arrangement.groups.first(where: { group in group.single && group.options.contains { $0.id == id } }) {
                for option in group.options { query.filters.remove(option.id) }
            }
            query.filters.insert(id)
        }
        // A choice made by hand is no longer the preset's.
        rearrange()
    }
    func clearFilters() {
        guard !query.filters.isEmpty || query.preset != nil || !query.search.isEmpty else { return }
        query.filters = []; query.preset = nil
        setSearchText("")
        rearrange()
    }
    /// The cross on one of the conditions listed above the cards.
    func remove(condition id: String) {
        if id == Self.searchCondition { search("") } else if query.filters.contains(id) { toggle(filter: id) }
    }
    /// A preset is chosen by a press and dropped by the next; 随机一部 picks a card among those shown.
    func choose(preset id: String) {
        if id == Self.random {
            let shown = cards
            guard !shown.isEmpty else { return }
            let card = shown[min(max(0, pick(shown.count)), shown.count - 1)]
            selectedID = card.id; requestFocus(card.id)
            return
        }
        if let applied = source.applying(preset: id, to: query) { query = applied } else { query.preset = query.preset == id ? nil : id }
        rearrange()
    }
    func setSort(_ id: String) {
        guard arrangement.sorts.first(where: \.selected)?.id != id else { return }
        query.sort = id
        rearrange()
    }
    func search(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.search != text else { return }
        setSearchText(text)
        rearrange()
    }
    /// A search begins in the order of the matches and gives the earlier order back when it ends.
    private func setSearchText(_ text: String) {
        if let match = source.searchSort {
            if query.search.isEmpty, !text.isEmpty, query.sort != match { sortBeforeSearch = query.sort; query.sort = match }
            else if text.isEmpty, query.sort == match { query.sort = sortBeforeSearch }
        }
        query.search = text
    }
    func setLayout(_ layout: Layout) { self.layout = layout }
    func toggleGroup(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }
    /// The focus is on this card: the info bar follows.
    func select(_ id: String) {
        guard selectedID != id, cards.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }
    /// A work is about to open: the focus comes back to its card.
    func opening(_ id: String) { selectedID = id; requestFocus(id) }
    private func requestFocus(_ id: String) { requests += 1; focusRequest = TVAnimeFocusRequest(id: id, serial: requests) }

    func openSchedule() {
        guard source.scheduleTitle != nil else { return }
        schedulePage = source.schedule(scheduleQuery)
        // Today's first show, or the first of the week on a day nothing airs.
        if scheduleSelected == nil { scheduleSelectedID = (schedulePage.days.first(where: \.today)?.entries.first ?? scheduleEntries.first)?.id }
        screen = .schedule
        // What the table needs from elsewhere arrives after it is up; the source then says it has changed.
        Task { await source.prepareSchedule() }
    }
    func closeSchedule() { screen = .wall }
    private func reschedule() {
        schedulePage = source.schedule(scheduleQuery)
        if scheduleSelected == nil { scheduleSelectedID = scheduleEntries.first?.id }
    }
    func setScheduleQuarter(_ id: String) {
        let current = schedulePage.quarters.first(where: \.selected)?.id
        guard current != id else { return }
        scheduleQuery.quarter = id
        reschedule()
    }
    func setScheduleFollowing(_ on: Bool) {
        guard scheduleQuery.following != on else { return }
        scheduleQuery.following = on
        reschedule()
    }
    func setScheduleEverything(_ on: Bool) {
        guard scheduleQuery.everything != on else { return }
        scheduleQuery.everything = on
        reschedule()
    }
    func selectSchedule(_ id: String) {
        guard scheduleSelectedID != id, scheduleEntries.contains(where: { $0.id == id }) else { return }
        scheduleSelectedID = id
    }
}
