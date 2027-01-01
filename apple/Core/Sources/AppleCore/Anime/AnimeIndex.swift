import Foundation

// The poster wall's own picture of a library: cards, every filter, count and
// sort. A port of native/animeIndex.js (see AnimeDays.swift); names follow the
// script so the two can be read side by side.

/// One season of a series, with what the backend knows of it.
public struct AnimeSeasonCard: Sendable {
    /// A season in two cours is two Bangumi subjects, each with its own start.
    public struct Part: Sendable, Equatable {
        public var first: String
        /// The Bangumi subject of the part; empty without one.
        public var subject: String
    }
    public struct Match: Sendable, Equatable {
        public var id: String
        /// The season's episode number the subject's first episode is.
        public var first: Int
        public var match: String
        public var data: AnimeSubject
    }
    public var i: Int
    public var id: String, img: String
    /// The day it started airing.
    public var first: String
    public var parts: [Part]
    public var quarters: [AnimeQuarter]
    /// Episodes in the library, and the files they are in.
    public var count: Int, files: Int
    public var maxIndex: Int
    public var lastAired: String, lastCreated: String, lastPlayed: String
    public var watched: Int, unwatched: Int
    /// Episodes the season has by Bangumi's count, and the number of its last one.
    public var expected: Int, lastNumber: Int
    /// Episodes a finished season lacks.
    public var missing: Int
    public var airing: Bool, upcoming: Bool
    public var weekday: Int?
    /// '25:30', and the same on a clock, '01:30'.
    public var time: String, clock: String
    public var late: Bool
    public var minutes: Int?
    public var subject: AnimeSubject?
    public var subjectId: String
    public var matches: [Match]
    public var score: Double
    public var rank: Int, votes: Int
    public var eps: [AnimeEpisodeValue]
    /// For each season-level group of filters, the options the season has.
    public var bits: [String: UInt32] = [:]
    /// Year and quarter together, once for each cour.
    public var cours: [[String: UInt32]] = []

    static let airingWindow = 21.0              // days since the newest episode aired
    static let runningWindow = 200.0            // days a broadcast without an end date is taken to run

    static let partFits = 21.0, otherFits = 21.0, movedFits = 10.0      // days

    /// Which Bangumi subjects each season of a show is (the script's
    /// partsOfShow). The backend lays a show's subjects out by TMDB's seasons
    /// and says the day each began and ended; it cannot see the library, so
    /// the library's own air dates have the last word:
    ///  - a part stands when its first episode in the library aired within
    ///    three weeks of the day the part began (or, where the library lacks
    ///    the part's first episodes, no later than a weekly run would put it).
    ///    An episode shown ahead of the run, or one dated wrongly, does not
    ///    unseat it: the part also stands when most of its episodes in the
    ///    library aired where the run puts them, or the last of them within
    ///    three weeks of the day the part ended;
    ///  - a later part the library has no episode of does not;
    ///  - a season left with none takes whichever of the show's subjects began
    ///    when it did, from those the backend put at no season (`others`) or
    ///    at a season where they did not stand.
    /// An administrator's match is not questioned, and neither is one there
    /// is no date to hold against. While the episodes are still being read
    /// (`whole` is false) the backend's layout is taken as it is.
    static func placed(matches: [AnimeSeasonMatch], others: [AnimeSeasonMatch], seasons: [AnimeLibrary.Season],
                       subjects: [String: AnimeSubject], whole: Bool) -> [Int: [AnimeSeasonMatch]] {
        func known(_ match: AnimeSeasonMatch) -> Bool { subjects[match.subject] != nil && match.confidence != "low" }
        func apart(_ match: AnimeSeasonMatch, _ day: String) -> Double? {
            guard let began = match.firstAired, !began.isEmpty, !day.isEmpty else { return nil }
            return abs(AnimeDays.between(began, day))
        }
        func numbered(_ season: AnimeLibrary.Season) -> [AnimeEpisodeValue] { season.eps.filter { $0.number > 0 } }
        func final(_ episode: AnimeEpisodeValue) -> Int { episode.end != 0 ? episode.end : episode.number }
        var placed: [Int: [AnimeSeasonMatch]] = [:]
        // Parts that did not stand at the season the backend put them at.
        var free: [(season: Int, match: AnimeSeasonMatch)] = []
        for season in seasons {
            let own = numbered(season)
            var kept: [AnimeSeasonMatch] = []
            for (at, match) in matches.filter({ $0.season == season.i && known($0) }).enumerated() {
                if match.confidence == "manual" || !whole { kept.append(match); continue }
                let first = match.firstEpisode ?? 0, from = first != 0 ? first : 1, to = match.lastEpisode ?? 0
                let held = own.filter { final($0) >= from }, dated = held.first { !$0.aired.isEmpty }
                var fits = true
                if at != 0, held.isEmpty {
                    fits = false
                } else if let began = match.firstAired, !began.isEmpty, let dated {
                    // Days from the part's start to an episode: a weekly run puts episode n at (n - first) weeks, a release in one go at none.
                    func begins(_ episode: AnimeEpisodeValue) -> Bool {
                        let after = AnimeDays.between(episode.aired, began)
                        return after >= -partFits && after <= partFits + 7 * Double(max(0, episode.number - from))
                    }
                    fits = begins(dated)
                    if !fits {
                        // Days from the last episode here to the part's end: none, or a week for each episode the library lacks after it.
                        let run = held.filter { !$0.aired.isEmpty && (to == 0 || $0.number <= to) }
                        var ends = false
                        if let last = run.last, let ended = match.lastAired, !ended.isEmpty {
                            let before = AnimeDays.between(ended, last.aired)
                            ends = before >= -partFits && before <= partFits + 7 * Double(max(0, to - final(last)))
                        }
                        fits = run.filter(begins).count * 2 > run.count || ends
                    }
                } else if at == 0, dated == nil {
                    fits = apart(match, season.p).map { $0 <= partFits } ?? true
                }
                if fits { kept.append(match) } else { free.append((season.i, match)) }
            }
            placed[season.i] = kept
        }
        guard whole else { return placed }
        var taken = Set<String>()
        for season in seasons where season.i >= 1 && (placed[season.i] ?? []).isEmpty {
            let own = numbered(season), aired = own.first { !$0.aired.isEmpty }?.aired ?? ""
            let day = !aired.isEmpty ? aired : season.p
            guard !day.isEmpty else { continue }
            var best: (off: Double, match: AnimeSeasonMatch)?
            func offer(_ match: AnimeSeasonMatch, _ within: Double) {
                guard known(match), match.confidence != "manual", !taken.contains(match.subject), let off = apart(match, day) else { return }
                if off <= within, best.map({ off < $0.off }) ?? true { best = (off, match) }
            }
            for match in others { offer(match, otherFits) }
            for (from, match) in free where from != season.i { offer(match, movedFits) }
            guard let best else { continue }
            taken.insert(best.match.subject)
            let last = own.reduce(0) { max($0, final($1)) }
            placed[season.i] = [AnimeSeasonMatch(season: season.i, subject: best.match.subject, firstEpisode: 1, lastEpisode: max(last, 1),
                                                 firstAired: best.match.firstAired, lastAired: best.match.lastAired, confidence: "medium")]
        }
        return placed
    }

    /// placed: the subjects the season is, as `placed(matches:…)` decided.
    init(series: AnimeWorkRow, season: AnimeLibrary.Season, works: AnimeWorks?, clock: AnimeClock, whole: Bool, placed: [AnimeSeasonMatch]) {
        let numbered = season.eps.filter { $0.number > 0 }
        let aired = numbered.filter { !$0.aired.isEmpty && !AnimeText.before(clock.today, $0.aired) }
        let matches: [Match] = placed.compactMap { match in
            guard let data = works?.subjects[match.subject] else { return nil }
            return Match(id: match.subject, first: match.firstEpisode ?? 1, match: match.confidence ?? "", data: data)
        }
        let firstOwn = numbered.first { !$0.aired.isEmpty }?.aired ?? season.p
        let parts: [Part]
        if matches.count > 1 {
            parts = matches.map { match in
                let own = numbered.first { $0.number >= match.first && !$0.aired.isEmpty }?.aired ?? "", dated = match.data.date ?? ""
                return Part(first: !own.isEmpty ? own : !dated.isEmpty ? dated : firstOwn, subject: match.id)
            }
        } else {
            parts = [Part(first: !firstOwn.isEmpty ? firstOwn : matches.first?.data.date ?? "", subject: matches.first?.id ?? "")]
        }
        let count = numbered.reduce(0) { $0 + $1.span }
        let maxIndex = numbered.reduce(0) { max($0, $1.end != 0 ? $1.end : $1.number) }
        let lastAired = aired.reduce("") { AnimeText.later($0, $1.aired) }
        let latest = matches.last
        let expected = !matches.isEmpty && matches.allSatisfy { ($0.data.eps ?? 0) != 0 } ? matches.reduce(0) { $0 + ($1.data.eps ?? 0) } : 0
        let recently = !lastAired.isEmpty && AnimeDays.between(clock.today, lastAired) <= Self.airingWindow
        let upcoming = !firstOwn.isEmpty && AnimeText.before(clock.today, firstOwn) && aired.isEmpty
        let lastNumber = latest.map { ($0.data.eps ?? 0) != 0 ? $0.first - 1 + ($0.data.eps ?? 0) : 0 } ?? 0
        var airing = recently
        if let data = latest?.data, !upcoming {
            let began = data.broadcastStart.map(AnimeDays.parse) ?? .nan, end = data.end ?? ""
            let ended = !end.isEmpty && AnimeDays.parse(end) < clock.now - 2 * AnimeDays.day
            let complete = lastNumber > 0 && maxIndex >= lastNumber && !numbered.contains { AnimeText.before(clock.today, $0.aired) }
            let running = began <= clock.now && end.isEmpty && began >= clock.now - Self.runningWindow * AnimeDays.day
            airing = !ended && !complete && (recently || running)
        }
        let slot = latest?.data.broadcastStart.flatMap { AnimeSlot(start: $0, local: clock.local, near: clock.now) }
        var weekday = slot?.weekday
        if weekday == nil {
            // Without a broadcast time: the weekday the last three episodes share.
            let days = aired.suffix(3).map { AnimeDays.weekday($0.aired) }
            if days.count == 3, let shared = days[0], days.allSatisfy({ $0 == shared }) { weekday = shared }
        }
        let scored = matches.last { ($0.data.score ?? 0) != 0 }
        let watched = numbered.reduce(0) { $0 + ($1.played ? 1 : 0) }
        i = season.i; id = season.id; img = season.img
        first = parts[0].first
        self.parts = parts
        quarters = parts.filter { !$0.first.isEmpty }.map { AnimeQuarter(day: $0.first) }
        self.count = count; files = numbered.count; self.maxIndex = maxIndex; self.lastAired = lastAired
        lastCreated = season.eps.reduce("") { AnimeText.later($0, $1.created) }
        lastPlayed = season.eps.reduce("") { AnimeText.later($0, $1.lastPlayed) }
        self.watched = watched; unwatched = numbered.count - watched; self.expected = expected; self.lastNumber = lastNumber
        missing = whole && !airing && !upcoming && expected > count ? expected - count : 0
        self.airing = airing; self.upcoming = upcoming; self.weekday = weekday
        time = slot?.label ?? ""; self.clock = slot?.time ?? ""; late = slot?.late ?? false; minutes = slot?.minutes
        subject = latest?.data; subjectId = latest?.id ?? ""
        self.matches = matches
        score = scored?.data.score ?? 0; rank = scored?.data.rank ?? 0; votes = scored?.data.votes ?? 0
        eps = season.eps
    }
}

/// A series or a film on the wall.
public struct AnimeCard: Sendable, Identifiable {
    public enum Kind: String, Sendable { case series, movie }
    /// The first episode not watched after the last one that was.
    public struct Next: Sendable, Equatable {
        public var s: Int, e: Int
        public var started: Bool
    }
    public var kind: Kind
    public var id: String, library: String
    public var name: String, original: String, sortName: String
    public var year: Double
    public var img: String, backdrop: String, tmdb: String
    public var tmdbRating: Double
    public var created: String
    public var fav: Bool
    public var genres: [String]
    public var minutes: Int
    public var premiere: String
    /// The numbered seasons, and how many files the specials are.
    public var seasons: [AnimeSeasonCard]
    public var specials: Int
    public var count: Int, files: Int, watched: Int, unwatched: Int
    public var lastPlayed: String, lastAdded: String, lastAired: String
    public var airing: Bool
    /// following, new, shelved, unseen, done, fav
    public var my: [String]
    public var score: Double
    public var rank: Int, votes: Int, collects: Int
    public var tags: [String], studios: [String], directors: [String]
    public var source: String, nameCn: String
    public var aliases: [String]
    public var summary: String
    public var next: Next?
    /// The backend knows it.
    public var matched: Bool
    /// For each card-level group of filters, the options the card has: as
    /// bits for the small groups, as lists of option numbers for the open-ended ones.
    public var bits: [String: UInt32] = [:]
    public var lists: [String: [Int]] = [:]

    public var latest: AnimeSeasonCard? { seasons.last }

    static let followingWindow = 90.0           // days since the user last watched it
    static let newWindow = 14.0                 // days an unwatched episode counts as new

    /// The values the subjects of a show share most: the commonest first, then
    /// the one that stands earlier in its subject's list, then the one met first.
    static func gather(_ subjects: [AnimeSubject], _ pick: (AnimeSubject) -> [String], _ limit: Int) -> [String] {
        struct Seen { var value: String; var count: Int; var at: Int; var met: Int }
        var seen: [AnimeTextKey: Seen] = [:]
        for subject in subjects {
            for (at, value) in pick(subject).enumerated() {
                var entry = seen[AnimeTextKey(value)] ?? Seen(value: value, count: 0, at: at, met: seen.count)
                entry.count += 1
                seen[AnimeTextKey(value)] = entry
            }
        }
        return seen.values.sorted { a, b in a.count != b.count ? a.count > b.count : a.at != b.at ? a.at < b.at : a.met < b.met }.prefix(limit).map(\.value)
    }
    static func names(_ subject: AnimeSubject) -> [String] { ([subject.name, subject.nameCn] + subject.aliases.map(Optional.some)).compactMap { $0 }.filter { !$0.isEmpty } }

    static func next(_ seasons: [AnimeSeasonCard]) -> Next? {
        let all = seasons.flatMap { season in season.eps.filter { $0.number > 0 }.map { (season: season.i, episode: $0) } }
        let last = all.lastIndex { $0.episode.played } ?? -1
        guard let next = all[(last + 1)...].first(where: { !$0.episode.played }) else { return nil }
        return Next(s: next.season, e: next.episode.number, started: last >= 0)
    }

    /// whole: the library's episodes are all read. Until then a card knows its
    /// seasons and what aired lately, but not what the user has watched.
    init(series: AnimeLibrary.Series, works: AnimeWorks?, clock: AnimeClock, library: String, whole: Bool) {
        let row = series.row
        let placed = AnimeSeasonCard.placed(matches: works?.tv[row.tmdb] ?? [], others: works?.others[row.tmdb] ?? [], seasons: series.seasons,
                                            subjects: works?.subjects ?? [:], whole: whole)
        let all = series.seasons.map { AnimeSeasonCard(series: row, season: $0, works: works, clock: clock, whole: whole, placed: placed[$0.i] ?? []) }
        let seasons = all.filter { $0.i > 0 && ($0.files != 0 || !whole) }
        let subjects = seasons.flatMap { $0.matches.map(\.data) }
        let watched = seasons.reduce(0) { $0 + $1.watched }, unwatched = seasons.reduce(0) { $0 + $1.unwatched }
        let lastPlayed = all.reduce("") { AnimeText.later($0, $1.lastPlayed) }, airing = seasons.contains(where: \.airing)
        // Watched in part comes in three kinds; "new" can hold together with "following".
        let partly = watched > 0 && unwatched > 0
        let following = partly && (airing || (!lastPlayed.isEmpty && AnimeDays.between(clock.today, lastPlayed) <= Self.followingWindow))
        let fresh = partly && seasons.contains { season in
            season.eps.contains { $0.number > 0 && !$0.played && !$0.created.isEmpty && AnimeDays.between(clock.today, $0.created) <= Self.newWindow }
        }
        let scored = seasons.last { $0.score != 0 }
        var my: [String] = []
        if whole {
            if following { my.append("following") }
            if fresh { my.append("new") }
            if partly && !following { my.append("shelved") }
            if watched == 0 { my.append("unseen") }
            if watched != 0 && unwatched == 0 { my.append("done") }
        } else if (row.ud?.played ?? 0) != 0 { my.append("done") }
        if (row.ud?.fav ?? 0) != 0 { my.append("fav") }
        let added = all.reduce("") { AnimeText.later($0, $1.lastCreated) }
        kind = .series; id = row.id; self.library = library
        name = row.n; original = row.o; sortName = row.s.isEmpty ? row.n : row.s; year = row.y; img = row.img; backdrop = row.bd
        tmdb = row.tmdb; tmdbRating = row.r; created = row.dc; fav = (row.ud?.fav ?? 0) != 0; genres = []; minutes = 0; premiere = row.p
        self.seasons = seasons
        specials = all.filter { $0.i <= 0 }.reduce(0) { $0 + $1.eps.count }
        count = seasons.reduce(0) { $0 + $1.count }; files = watched + unwatched; self.watched = watched; self.unwatched = unwatched
        self.lastPlayed = lastPlayed; lastAdded = added.isEmpty ? row.dc : added; lastAired = seasons.reduce("") { AnimeText.later($0, $1.lastAired) }
        self.airing = airing; self.my = my
        score = scored?.score ?? 0; rank = scored?.rank ?? 0; votes = scored?.votes ?? 0
        collects = subjects.reduce(0) { max($0, $1.collects ?? 0) }
        tags = Self.gather(subjects, \.tags, 8); studios = Self.gather(subjects, \.studios, 3); directors = Self.gather(subjects, \.directors, 3)
        source = subjects.first { !($0.source ?? "").isEmpty }?.source ?? ""; nameCn = subjects.first?.nameCn ?? ""
        aliases = Self.gather(subjects, Self.names, 16)
        summary = subjects.last?.summary ?? ""
        next = whole && unwatched != 0 ? Self.next(seasons) : nil
        matched = !subjects.isEmpty
    }

    init(movie: AnimeWorkRow, works: AnimeWorks?, clock: AnimeClock, library: String) {
        let found = works?.movie[movie.tmdb], subject = found.flatMap { $0.confidence != "low" ? works?.subjects[$0.subject] : nil }
        let played = (movie.ud?.played ?? 0) != 0, favorite = (movie.ud?.fav ?? 0) != 0
        kind = .movie; id = movie.id; self.library = library
        name = movie.n; original = movie.o; sortName = movie.s.isEmpty ? movie.n : movie.s; year = movie.y; img = movie.img; backdrop = movie.bd
        tmdb = movie.tmdb; tmdbRating = movie.r; created = movie.dc; fav = favorite; genres = movie.g ?? []; minutes = movie.min ?? 0; premiere = movie.p
        seasons = []; specials = 0; count = 1; files = 1; watched = played ? 1 : 0; unwatched = played ? 0 : 1
        lastPlayed = movie.ud?.last ?? ""; lastAdded = movie.dc; lastAired = movie.p; airing = false
        my = [played ? "done" : "unseen"] + (favorite ? ["fav"] : [])
        score = subject?.score ?? 0; rank = subject?.rank ?? 0; votes = subject?.votes ?? 0; collects = subject?.collects ?? 0
        tags = Array((subject?.tags ?? []).prefix(8))
        studios = Array((subject.flatMap { $0.studios.isEmpty ? nil : $0.studios } ?? movie.studios ?? []).prefix(3))
        directors = Array((subject.flatMap { $0.directors.isEmpty ? nil : $0.directors } ?? movie.directors ?? []).prefix(3))
        source = subject?.source ?? ""; nameCn = subject?.nameCn ?? ""
        aliases = subject.map(Self.names) ?? []
        summary = subject?.summary ?? ""; next = nil; matched = subject != nil
    }
}

/// A group of filters.
public struct AnimeFacet: Sendable {
    public enum Level: String, Sendable { case card, season }
    public struct Option: Sendable, Equatable {
        public var value: String, label: String
        public var hint = ""
    }
    public var key: String, label: String
    /// A season-level group holds for one and the same season of a card.
    public var level: Level
    public var options: [Option]
    /// Open-ended: tags, studios, people. `shown` of them are listed before 「更多」.
    public var open = false
    /// Every chosen option has to hold (tags), not any.
    public var all = false
    /// One option at a time (the score).
    public var single = false
    public var shown = 0, columns = 0
    public var note = ""
    var index: [AnimeTextKey: Int] = [:]

    public func position(of value: String) -> Int? { index[AnimeTextKey(value)] }
}

/// A card that passed a query, and the season that made it pass when a
/// season-level group is in use. Both are positions: `card` in the index's
/// cards, `season` in that card's seasons.
public struct AnimeEntry: Sendable, Equatable {
    public var card: Int
    public var season: Int?
    /// The day it started airing: set by the order by start.
    public var premiere = ""
    public init(card: Int, season: Int? = nil) { self.card = card; self.season = season }
}

/// Which way an order runs, the same on every client: `own` is the order's
/// own way, and what is kept for it is the empty text.
public enum SortDirection: String, Sendable, CaseIterable {
    case own = "", ascending = "asc", descending = "desc"
    /// The way in force; `down` says that the order runs down by itself.
    public func inForce(descending down: Bool) -> SortDirection { self == .own ? (down ? .descending : .ascending) : self }
    /// What is kept of a choice: the order's own way needs no word.
    public func kept(descending down: Bool) -> SortDirection { self == SortDirection.own.inForce(descending: down) ? .own : self }
    public var title: String { self == .ascending ? "升序" : "降序" }
    public var arrow: String { self == .ascending ? "↑" : self == .descending ? "↓" : "" }
}

public struct AnimeSort: Sendable, Equatable {
    public var value: String, label: String
    /// The direction the order has by itself.
    public var descending = false
    /// Shown in groups by quarter.
    public var grouped = false
    /// Only with the backend's data.
    public var enriched = false
}

/// A shortcut above the wall.
public struct AnimePreset: Sendable, Equatable {
    public var key: String, label: String
    public var selection: [String: [String]]?
    public var sort: String?
    /// How many cards it leaves.
    public var count: Int?
    public var random = false
}

/// The texts and marks of a card.
public struct AnimeCardView: Sendable, Equatable {
    public struct Score: Sendable, Equatable {
        public var text: String
        public var tmdb: Bool, top: Bool
    }
    public struct Poster: Sendable, Equatable {
        public var id: String, tag: String
    }
    public var title: String
    public var score: Score?
    public var ribbon = ""
    /// soon, airing, gap
    public var kind = ""
    public var unwatched = 0
    public var fresh = false
    public var progress = 0.0
    public var meta = "", tags = ""
    public var done = false
    public var poster: Poster?
}

public struct AnimeIndex: Sendable {
    public typealias Selection = [String: [String]]

    public private(set) var cards: [AnimeCard]
    public let type: String
    public let library: String
    /// Shown with the backend's data.
    public let enriched: Bool
    public let complete: Bool
    public let clock: AnimeClock
    /// Other spellings of studios and people, to search by.
    public let names: [String: [String]]
    public private(set) var facets: [AnimeFacet] = []
    private let byId: [String: Int]

    public var isSeries: Bool { type == "tvshows" }
    public func position(of id: String) -> Int? { byId[id] }
    public func season(_ entry: AnimeEntry) -> AnimeSeasonCard? { entry.season.map { cards[entry.card].seasons[$0] } }

    static let votes = 50                       // a Bangumi score with fewer votes is not shown
    static let matchedShare = 0.2               // a library with a smaller share of matched works is shown from Emby alone
    static let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    static let weekOrder = [1, 2, 3, 4, 5, 6, 0]

    /// library: what AnimeLibrary assembled. works: the backend's answer for
    /// it, or nil to go by Emby alone. A library the backend knows almost
    /// nothing of (live action, or before its first answer) is shown from
    /// Emby alone as well.
    public init(library: AnimeLibrary, works: AnimeWorks?, clock: AnimeClock) {
        let series = library.isSeries, complete = library.complete
        func make(_ from: AnimeWorks?) -> [AnimeCard] {
            series ? library.series.map { AnimeCard(series: $0, works: from, clock: clock, library: library.id, whole: complete) }.filter { !$0.seasons.isEmpty || $0.specials != 0 }
                : library.movies.map { AnimeCard(movie: $0, works: from, clock: clock, library: library.id) }
        }
        var cards = make(works), enriched = works != nil
        if enriched, Double(cards.filter(\.matched).count) < Double(cards.count) * Self.matchedShare { enriched = false; cards = make(nil) }
        self.cards = cards
        type = library.type; self.library = library.id; self.enriched = enriched; self.complete = complete; self.clock = clock
        names = enriched ? works?.names ?? [:] : [:]
        var byId: [String: Int] = [:]
        for (at, card) in cards.enumerated() { byId[card.id] = at }
        self.byId = byId
        describe()
    }

    // MARK: What can be filtered by

    static let my = [("following", "在追"), ("new", "有新集"), ("shelved", "搁置"), ("unseen", "没看过"), ("done", "看完"), ("fav", "收藏")]
    static let sources = ["漫画", "轻小说", "原创", "游戏", "小说"]

    private struct Bucket { var value: String, label: String; var from: Double, to: Double }
    private static func yearBuckets(_ clock: AnimeClock) -> [Bucket] {
        let number = AnimeText.number(AnimeText.slice(clock.today, 0, 4)), thisYear = number.isFinite ? Int(number) : 0
        var buckets: [Bucket] = []
        for year in stride(from: thisYear, to: thisYear - 8, by: -1) { buckets.append(Bucket(value: String(year), label: String(year), from: Double(year), to: Double(year))) }
        // The last of these starts at 2000, so that "older" is the same years whatever year it is (inBucket).
        for to in stride(from: thisYear - 8, through: 2000, by: -5) {
            let from = max(2000, to - 4)
            buckets.append(Bucket(value: "\(from)-\(to)", label: from == to ? String(to) : "\(from)–\(to)", from: Double(from), to: Double(to)))
        }
        let last = buckets.last?.from ?? 0
        buckets.append(Bucket(value: "older", label: "\(Int(last) - 1) 以前", from: 0, to: last - 1))
        return buckets
    }
    private static func length(_ total: Int) -> String { total <= 6 ? "short" : total <= 13 ? "one" : total <= 26 ? "two" : "long" }
    /// A Bangumi score counts once enough people voted; without Bangumi, TMDB's.
    static func score(_ card: AnimeCard, _ enriched: Bool) -> Double { enriched && card.score != 0 ? (card.votes >= votes ? card.score : 0) : card.tmdbRating }

    /// Each group of options, and for a card (or one of its seasons) which of them it has.
    private mutating func describe() {
        struct Source {
            var facet: AnimeFacet
            var card: ((AnimeCard) -> [String])?
            var season: ((AnimeSeasonCard) -> [String])?
        }
        let series = isSeries, enriched = enriched, cards = cards
        var sources: [Source] = []
        func add(_ facet: AnimeFacet, card: ((AnimeCard) -> [String])? = nil, season: ((AnimeSeasonCard) -> [String])? = nil) {
            var facet = facet
            for (at, option) in facet.options.enumerated() { facet.index[AnimeTextKey(option.value)] = at }
            sources.append(Source(facet: facet, card: card, season: season))
        }
        func options(_ list: [(String, String)]) -> [AnimeFacet.Option] { list.map { AnimeFacet.Option(value: $0.0, label: $0.1) } }
        add(AnimeFacet(key: "my", label: "我的状态", level: .card, options: options(Self.my.filter { series || ["unseen", "done", "fav"].contains($0.0) })), card: \.my)
        if series {
            var air = [("airing", "放送中"), ("finished", "已完结")]
            if cards.contains(where: { $0.seasons.contains(where: \.upcoming) }) { air.append(("upcoming", "即将开播")) }
            add(AnimeFacet(key: "air", label: "放送", level: .season, options: options(air)), season: { [$0.upcoming ? "upcoming" : $0.airing ? "airing" : "finished"] })
        }
        let years = Self.yearBuckets(clock), yearOptions = years.map { AnimeFacet.Option(value: $0.value, label: $0.label) }
        func bucket(_ year: Double) -> [String] { years.first { year >= $0.from && year <= $0.to }.map { [$0.value] } ?? [] }
        if series {
            add(AnimeFacet(key: "year", label: "年份", level: .season, options: yearOptions, columns: 4), season: { $0.quarters.flatMap { bucket(Double($0.year)) } })
            add(AnimeFacet(key: "quarter", label: "季度", level: .season, options: [1, 4, 7, 10].map { AnimeFacet.Option(value: String($0), label: "\($0) 月", hint: AnimeQuarter.names[$0] ?? "") }, columns: 4),
                season: { $0.quarters.map { String($0.month) } })
            add(AnimeFacet(key: "weekday", label: "每周几", level: .season, options: Self.weekOrder.map { AnimeFacet.Option(value: String($0), label: AnimeText.slice(Self.weekdays[$0], 1)) }, columns: 7, note: "放送中的"),
                season: { season in season.airing ? season.weekday.map { [String($0)] } ?? [] : [] })
        } else {
            add(AnimeFacet(key: "year", label: "年份", level: .card, options: yearOptions, columns: 4), card: { bucket($0.year) })
        }
        func open(_ key: String, _ label: String, _ pick: @escaping (AnimeCard) -> [String], all: Bool = false, shown: Int = 12, note: String = "") {
            var counts: [AnimeTextKey: Int] = [:]
            for card in cards { for value in pick(card) { counts[AnimeTextKey(value), default: 0] += 1 } }
            let found = counts.sorted { a, b in a.value != b.value ? a.value > b.value : AnimeText.before(a.key.text, b.key.text) }.map { AnimeFacet.Option(value: $0.key.text, label: $0.key.text) }
            if !found.isEmpty { add(AnimeFacet(key: key, label: label, level: .card, options: found, open: true, all: all, shown: shown, note: note), card: pick) }
        }
        if enriched {
            open("tag", "标签", \.tags, all: true, note: "同时满足")
            let found = Self.sources.filter { source in cards.contains { AnimeText.same($0.source, source) } }
            if !found.isEmpty { add(AnimeFacet(key: "source", label: "原作", level: .card, options: found.map { AnimeFacet.Option(value: $0, label: $0) }), card: { $0.source.isEmpty ? [] : [$0.source] }) }
        } else if !series {
            open("tag", "类型", \.genres)
        }
        if enriched || !series {
            open("studio", series ? "动画制作" : "制作公司", \.studios)
            open("director", series ? "监督" : "导演", \.directors, shown: 8)
        }
        add(AnimeFacet(key: "score", label: enriched ? "评分" : "评分（TMDB）", level: .card, options: options([("8", "8 分以上"), ("7", "7 分以上"), ("6", "6 分以上")]), single: true),
            card: { card in ["8", "7", "6"].filter { Self.score(card, enriched) >= AnimeText.number($0) } })
        if series && complete {
            add(AnimeFacet(key: "length", label: "集数", level: .season, options: [("short", "短篇", "≤ 6"), ("one", "1 季度", "≤ 13"), ("two", "2 季度", "≤ 26"), ("long", "长篇", "> 26")]
                    .map { AnimeFacet.Option(value: $0.0, label: $0.1, hint: $0.2) }), season: { [Self.length(max($0.expected, $0.count))] })
            if enriched { add(AnimeFacet(key: "gap", label: "片库", level: .season, options: options([("gap", "缺集")])), season: { $0.missing != 0 ? ["gap"] : [] }) }
        }
        func numbers(_ facet: AnimeFacet, _ values: [String]) -> [Int] { values.compactMap { facet.index[AnimeTextKey($0)] } }
        func bits(_ list: [Int]) -> UInt32 { list.reduce(0) { $0 | (UInt32(1) << UInt32($1)) } }
        let dates = sources.filter { $0.facet.level == .season && ["year", "quarter"].contains($0.facet.key) }
        for at in self.cards.indices {
            for source in sources {
                if let pick = source.card {
                    let found = numbers(source.facet, pick(self.cards[at]))
                    if source.facet.open { self.cards[at].lists[source.facet.key] = found } else { self.cards[at].bits[source.facet.key] = bits(found) }
                } else if let pick = source.season {
                    for season in self.cards[at].seasons.indices { self.cards[at].seasons[season].bits[source.facet.key] = bits(numbers(source.facet, pick(self.cards[at].seasons[season]))) }
                }
            }
            for season in self.cards[at].seasons.indices {
                let whole = self.cards[at].seasons[season]
                self.cards[at].seasons[season].cours = whole.quarters.map { quarter in
                    var one = whole
                    one.quarters = [quarter]
                    var cour: [String: UInt32] = [:]
                    for source in dates { cour[source.facet.key] = bits(numbers(source.facet, source.season?(one) ?? [])) }
                    return cour
                }
            }
        }
        facets = sources.map(\.facet)
    }

    // MARK: Filters and counts

    /// selection: the values chosen in each group. allowed: nil, or the ids of
    /// the cards a search found. modes: "all" or "any" for a group the person
    /// switches between wanting all its choices and any of them (the tags); a
    /// group left out keeps its own rule. Returns the cards that pass, each with the
    /// season that made it pass when a season-level group is in use, and for
    /// every option how many cards there would be with it chosen.
    /// Season-level choices have to hold for one and the same season, a year and a
    /// quarter for one and the same cour of it: autumn 2023 and winter 2026 are no autumn 2026.
    public func query(_ selection: Selection = [:], allowed: Set<String>? = nil, modes: [String: String] = [:]) -> (list: [AnimeEntry], counts: [String: [Int]]) {
        enum Chosen { case bits(UInt32), list([Int]) }
        func wantsAll(_ facet: AnimeFacet) -> Bool { modes[facet.key].flatMap { $0.isEmpty ? nil : $0 == "all" } ?? facet.all }
        let cardFacets = facets.filter { $0.level != .season }, seasonFacets = facets.filter { $0.level == .season }
        var chosen: [String: Chosen] = [:], counts: [String: [Int]] = [:]
        for facet in facets {
            let numbers = (selection[facet.key] ?? []).compactMap { facet.index[AnimeTextKey($0)] }
            if !numbers.isEmpty { chosen[facet.key] = facet.open ? .list(numbers) : .bits(numbers.reduce(0) { $0 | (UInt32(1) << UInt32($1)) }) }
            counts[facet.key] = [Int](repeating: 0, count: facet.options.count)
        }
        let activeSeason: [(key: String, want: UInt32)] = seasonFacets.compactMap { facet in
            if case .bits(let want)? = chosen[facet.key] { return (facet.key, want) }
            return nil
        }
        let beside = ["year": "quarter", "quarter": "year"]
        func group(_ key: String) -> String { beside[key] == nil ? key : "cour" }
        // What a season has of a group; of the years only those of the chosen quarters, and the other way round.
        func held(_ season: AnimeSeasonCard, _ key: String) -> UInt32 {
            guard let other = beside[key], case .bits(let want)? = chosen[other] else { return season.bits[key] ?? 0 }
            return season.cours.reduce(UInt32(0)) { found, cour in (cour[other] ?? 0) & want != 0 ? found | (cour[key] ?? 0) : found }
        }
        func passes(_ facet: AnimeFacet, _ card: AnimeCard) -> Bool {
            switch chosen[facet.key] {
            case nil: return true
            case .bits(let want)?: return (card.bits[facet.key] ?? 0) & want != 0
            case .list(let want)?:
                let has = card.lists[facet.key] ?? []
                return wantsAll(facet) ? want.allSatisfy(has.contains) : want.contains(where: has.contains)
            }
        }
        func count(_ key: String, _ bits: UInt32) {
            var bits = bits, at = 0
            while bits != 0 {
                if bits & 1 != 0 { counts[key]?[at] += 1 }
                at += 1; bits >>= 1
            }
        }
        var list: [AnimeEntry] = []
        for (at, card) in cards.enumerated() {
            if let allowed, !allowed.contains(card.id) { continue }
            var failed: String?, failures = 0
            for facet in cardFacets where !passes(facet, card) {
                failed = facet.key; failures += 1
                if failures > 1 { break }
            }
            if failures > 1 { continue }
            // Seasons: which pass every season-level choice, and which fail just one.
            var shown: Int?, seasonOk = activeSeason.isEmpty
            var nearly: [(season: Int, miss: String?)] = []       // the one group it fails; year and quarter are one
            if !seasonFacets.isEmpty && !card.seasons.isEmpty {
                for index in card.seasons.indices.reversed() {
                    var misses: Set<String> = []
                    for facet in activeSeason where held(card.seasons[index], facet.key) & facet.want == 0 { misses.insert(group(facet.key)) }
                    if misses.isEmpty {
                        seasonOk = true
                        if shown == nil { shown = index }
                        nearly.append((index, nil))
                    } else if misses.count == 1 { nearly.append((index, misses.first)) }
                }
            }
            if failures == 0 && seasonOk { list.append(AnimeEntry(card: at, season: activeSeason.isEmpty ? nil : shown)) }
            if failures == 0 {
                for facet in seasonFacets {
                    var bits: UInt32 = 0
                    for (season, miss) in nearly where miss == nil || miss == group(facet.key) { bits |= held(card.seasons[season], facet.key) }
                    if activeSeason.isEmpty { for season in card.seasons { bits |= season.bits[facet.key] ?? 0 } }
                    count(facet.key, bits)
                }
            }
            if !seasonOk { continue }
            for facet in cardFacets {
                if let failed, failed != facet.key { continue }
                if facet.open {
                    let has = card.lists[facet.key] ?? []
                    // With "all of these", a further option only counts for cards that hold the chosen ones.
                    if wantsAll(facet), case .list(let want)? = chosen[facet.key], !want.allSatisfy(has.contains) { continue }
                    for position in has { counts[facet.key]?[position] += 1 }
                } else {
                    count(facet.key, card.bits[facet.key] ?? 0)
                }
            }
        }
        return (list, counts)
    }

    // MARK: Order

    private static func inBucket(_ year: Int, _ value: String) -> Bool {
        let digits = Array(value.utf8)
        func number(_ range: Range<Int>) -> Int? {
            guard range.upperBound <= digits.count, digits[range].allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
            return digits[range].reduce(0) { $0 * 10 + Int($1) - 48 }
        }
        if digits.count == 4, let one = number(0..<4) { return year == one }
        if digits.count == 9, digits[4] == 45, let from = number(0..<4), let to = number(5..<9) { return year >= from && year <= to }
        return value == "older" ? year < 2000 : true
    }
    /// A season in two cours sits in two quarters: the one that was asked for.
    static func quarterShown(_ season: AnimeSeasonCard, _ selection: Selection) -> AnimeQuarter? {
        let years = selection["year"] ?? [], months = selection["quarter"] ?? []
        if season.quarters.count > 1 && (!years.isEmpty || !months.isEmpty) {
            if let hit = season.quarters.first(where: { quarter in
                (months.isEmpty || months.contains(String(quarter.month))) && (years.isEmpty || years.contains { inBucket(quarter.year, $0) })
            }) { return hit }
        }
        return season.quarters.first
    }
    /// The day an entry started airing, for the order by start and its groups.
    public func premiere(_ entry: AnimeEntry, selection: Selection = [:]) -> String {
        let card = cards[entry.card]
        guard let season = season(entry) ?? card.latest else { return !card.premiere.isEmpty ? card.premiere : card.year != 0 ? AnimeText.string(card.year) : "" }
        let quarter = Self.quarterShown(season, selection)
        let part = season.parts.first { !$0.first.isEmpty && AnimeQuarter(day: $0.first).key == quarter?.key }?.first ?? ""
        return !part.isEmpty ? part : season.first
    }
    /// The heading a start falls under in the order by start.
    public static func group(of premiere: String) -> String {
        if premiere.utf16.count >= 10 { return AnimeQuarter(day: premiere).label }
        let year = AnimeText.slice(premiere, 0, 4)
        return year.isEmpty ? "时间不明" : year
    }

    public static let sorts = [
        AnimeSort(value: "recent", label: "最近更新", descending: true),
        AnimeSort(value: "premiere", label: "开播时间", descending: true, grouped: true),
        AnimeSort(value: "rank", label: "Bangumi 排名", enriched: true),
        AnimeSort(value: "score", label: "评分", descending: true),
        AnimeSort(value: "collects", label: "收藏人数", descending: true, enriched: true),
        AnimeSort(value: "played", label: "最近观看", descending: true),
        AnimeSort(value: "added", label: "入库时间", descending: true),
        AnimeSort(value: "name", label: "片名"),
    ]

    /// The direction an order stands in.
    public static func direction(of value: String, _ asked: SortDirection = .own) -> SortDirection {
        asked.inForce(descending: sorts.first { $0.value == value }?.descending == true)
    }

    /// A direction turns only what has a value: works without one (no rank, no
    /// score, no date, never watched) come last both ways, and before them those
    /// whose score has too few votes. Equal keys fall back to the sort name and
    /// then the id, ascending both ways, so the order is the same everywhere.
    /// Only the order by name depends on the platform: it uses the platform's
    /// own Chinese collation. Every platform's port is checked against
    /// tests/fixtures/anime-index/sort-directions.json.
    public func sorted(_ list: [AnimeEntry], by value: String, selection: Selection = [:], direction: SortDirection = .own) -> [AnimeEntry] {
        enum Key { case text(String), number(Double), few, none }
        let rule = Self.sorts.first { $0.value == value } ?? Self.sorts[0], locale = Locale(identifier: "zh_CN")
        let turn = Self.direction(of: rule.value, direction) == .descending ? -1 : 1
        func text(_ value: String) -> Key { value.isEmpty ? .none : .text(value) }
        func number(_ value: Double) -> Key { value == 0 ? .none : .number(value) }
        let keyed: [(key: Key, place: Int, entry: AnimeEntry)] = list.map { entry in
            var entry = entry
            let card = cards[entry.card], season = season(entry), key: Key
            switch rule.value {
            case "premiere":
                entry.premiere = premiere(entry, selection: selection)
                key = text(entry.premiere)
            case "rank": key = number(Double((season?.rank ?? 0) != 0 ? season?.rank ?? 0 : card.rank))
            case "score":
                if !enriched { key = number(card.tmdbRating) }
                else if card.score == 0 { key = .none }
                else { key = card.votes >= Self.votes ? .number((season?.score ?? 0) != 0 ? season?.score ?? 0 : card.score) : .few }
            case "collects": key = number(Double(card.collects))
            case "played": key = text(card.lastPlayed)
            case "added": key = text(card.created)
            case "name": key = text(card.sortName)
            default: key = text(card.lastAdded)
            }
            let place = switch key { case .none: 2; case .few: 1; default: 0 }
            return (key, place, entry)
        }
        return keyed.sorted { a, b in
            if a.place != b.place { return a.place < b.place }
            var order = 0
            switch (a.key, b.key) {
            case (.number(let x), .number(let y)): order = x < y ? -1 : x > y ? 1 : 0
            case (.text(let x), .text(let y)):
                order = rule.value == "name" ? { $0 == .orderedAscending ? -1 : $0 == .orderedDescending ? 1 : 0 }(x.compare(y, locale: locale)) : AnimeText.order(x, y)
            default: break
            }
            order *= turn
            if order == 0 { order = AnimeText.order(cards[a.entry.card].sortName, cards[b.entry.card].sortName) }
            if order == 0 { order = AnimeText.order(cards[a.entry.card].id, cards[b.entry.card].id) }
            return order < 0
        }.map(\.entry)
    }

    /// The shortcuts above the wall, each with how many cards it leaves. An order one names stands in its own direction.
    public func presets() -> [AnimePreset] {
        var list: [AnimePreset] = []
        let today = clock.today
        if isSeries {
            let number = AnimeText.number(AnimeText.slice(today, 5, 7)), month = Int((((number.isFinite ? number : 0) - 1) / 3).rounded(.down)) * 3 + 1
            list.append(AnimePreset(key: "new", label: "追番更新", selection: ["my": ["new"]], sort: "recent"))
            list.append(AnimePreset(key: "quarter", label: "本季新番", selection: ["year": [AnimeText.slice(today, 0, 4)], "quarter": [String(month)]], sort: "recent"))
            list.append(AnimePreset(key: "following", label: "在追", selection: ["my": ["following"]], sort: "played"))
            list.append(AnimePreset(key: "partly", label: "没看完的", selection: ["my": ["following", "shelved"]], sort: "played"))
        }
        list.append(AnimePreset(key: "unseen", label: "没看过的高分", selection: ["my": ["unseen"], "score": ["7"]], sort: "score"))
        for at in list.indices { list[at].count = query(list[at].selection ?? [:]).list.count }
        list.append(AnimePreset(key: "added", label: "最近入库", selection: [:], sort: "added"))
        list.append(AnimePreset(key: "random", label: "随机一部", random: true))
        return list
    }

    // MARK: What a card shows

    /// A score to one decimal, a half rounded up, the same on every platform.
    public static func one(_ value: Double) -> String {
        let tenths = AnimeDays.round(value * 10)
        guard tenths.isFinite, abs(tenths) < 1e9 else { return "0.0" }
        let whole = Int(abs(tenths))
        return (tenths < 0 ? "-" : "") + "\(whole / 10).\(whole % 10)"
    }

    /// The image of a card: the show's own poster, the one Emby's library and
    /// the page a card opens show, also when the card stands for one season.
    /// A season's poster stands in only for a show that has none. The platform
    /// makes the address.
    static func poster(_ card: AnimeCard, _ season: AnimeSeasonCard?) -> AnimeCardView.Poster? {
        if !card.img.isEmpty { return .init(id: card.id, tag: card.img) }
        if let season, !season.img.isEmpty, !season.id.isEmpty { return .init(id: season.id, tag: season.img) }
        return nil
    }

    /// The texts and marks of an entry's card. An index whose episodes are
    /// not all read leaves out what is counted from them.
    public func view(_ entry: AnimeEntry, selection: Selection = [:]) -> AnimeCardView {
        let card = cards[entry.card], asked = season(entry)
        var out = AnimeCardView(title: card.name, done: card.watched > 0 && card.unwatched == 0, poster: Self.poster(card, asked))
        // A Bangumi score needs its votes to be shown; a card Bangumi does not know falls back to TMDB.
        let seasonScored = enriched && (asked?.score ?? 0) != 0, score = seasonScored ? asked?.score ?? 0 : card.score, votes = seasonScored ? asked?.votes ?? 0 : card.votes
        if enriched && card.matched {
            if score != 0 && votes >= Self.votes { out.score = .init(text: Self.one(score), tmdb: false, top: score >= 8) }
        } else if card.tmdbRating != 0 {
            out.score = .init(text: Self.one(card.tmdbRating), tmdb: true, top: false)
        }
        if !complete {
            out.done = card.my.contains("done")
        } else if card.watched != 0 && card.unwatched != 0 {
            out.unwatched = card.unwatched; out.fresh = card.my.contains("new"); out.progress = Double(card.watched) / Double(card.files)
        }
        if card.kind == .movie {
            out.meta = [card.year != 0 ? AnimeText.string(card.year) : "", card.minutes != 0 ? "\(card.minutes) 分钟" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        } else if let season = asked ?? card.latest {
            let many = card.seasons.count > 1, lead = asked != nil || (season.airing && many) ? "第 \(season.i) 季 · " : ""
            if season.upcoming {
                out.ribbon = lead + AnimeText.replacingFirst(AnimeText.slice(season.first, 5), "-", "/") + " 开播"; out.kind = "soon"
            } else if season.airing {
                out.ribbon = lead + "更新至 " + AnimeText.pad(season.maxIndex) + (season.lastNumber >= season.maxIndex ? " / \(season.lastNumber)" : ""); out.kind = "airing"
            } else if !complete {
                out.ribbon = many && asked == nil ? "\(card.seasons.count) 季" : asked != nil ? "第 \(season.i) 季" : ""
            } else if season.missing != 0 && (asked != nil || !many) {
                out.ribbon = lead + "片库 \(season.count) / \(season.expected) 集"; out.kind = "gap"
            } else if many && asked == nil {
                out.ribbon = "\(card.seasons.count) 季 · \(card.count) 集"
            } else {
                out.ribbon = lead + "全 \(season.count) 集"
            }
            let quarter = Self.quarterShown(season, selection), year = card.year != 0 ? AnimeText.string(card.year) : ""
            if season.airing {
                let slot = season.weekday.map { Self.weekdays[$0] + (season.time.isEmpty ? "" : " " + season.time) } ?? ""
                out.meta = [quarter?.label ?? "", slot].filter { !$0.isEmpty }.joined(separator: " · ")
            } else if many && asked == nil {
                let first = card.seasons[0].quarters.first?.year ?? 0, last = card.latest?.quarters.last?.year ?? 0
                out.meta = first != 0 && last != 0 && first != last ? "\(first)–\(last)" : first != 0 ? String(first) : year
            } else {
                out.meta = quarter?.label ?? year
            }
        }
        out.tags = enriched ? { $0.isEmpty ? card.studios.first ?? "" : $0 }(card.tags.prefix(2).joined(separator: " · ")) : ""
        return out
    }
}
