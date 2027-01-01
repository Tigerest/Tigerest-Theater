import Foundation

// The weekly schedule. A port of native/animeIndex.js (see AnimeDays.swift).

/// A week of broadcasts: seven days from Monday, a day running 05:00 to 05:00
/// on the index's clock.
public struct AnimeWeek: Sendable {
    public struct Entry: Sendable, Equatable {
        /// Its place among the week's entries, in the order they were found; those beside the week come after them.
        public var at = 0
        public var title: String
        public var minutes: Int
        /// '25:30'; `timeTitle` then says '次日 01:30'. Beside the week the day it ended or begins: '12/24 播完'.
        public var time: String, timeTitle: String
        /// The episode of this week; 0 without one.
        public var number: Double
        /// in, new, wait or nothing, and the words shown.
        public var kind: String, state: String
        /// Positions in the index's cards and in the card's seasons; nil for a show the library does not have.
        public var card: Int?, season: Int?
        public var mine: Bool
        /// Carried over from an earlier quarter.
        public var carried: Bool
        public var poster: AnimeCardView.Poster?
        /// The backend's cover, for a show the library does not have.
        public var image: String
        public var subjectId: String
    }
    public struct Day: Sendable, Equatable {
        /// 0 Sunday to 6 Saturday.
        public var weekday: Int
        public var day: String
        public var today: Bool, past: Bool
        public var items: [Entry] = []
    }
    public struct Totals: Sendable, Equatable {
        public var all = 0, library = 0, mine = 0
    }
    public var days: [Day]
    public var entries: [Entry] = []
    /// Finished this quarter, and not yet started (with the day they start).
    public var finished: [String] = []
    public var later: [String] = []
    /// The same works as entries, a season once: what finished last and what begins first in front. One that goes on this week, or of which more is to come, has not finished.
    public var finishedBeside: [Entry] = []
    public var laterBeside: [Entry] = []
    public var totals = Totals()
    public var enriched: Bool
    public var quarter: String

    static func days(_ clock: AnimeClock) -> [Day] {
        let at = clock.local(clock.now - Double(AnimeSlot.dayStarts) * AnimeDays.hour), today = at.day, monday = AnimeDays.add(today, -((at.weekday + 6) % 7))
        return AnimeIndex.weekOrder.enumerated().map { offset, weekday in
            let day = AnimeDays.add(monday, offset)
            return Day(weekday: weekday, day: day, today: day == today, past: AnimeText.before(day, today))
        }
    }

    static func state(_ card: AnimeCard, _ season: AnimeSeasonCard, _ episode: AnimeEpisodeValue?, aired: Bool, day: Day, label: String) -> (String, String) {
        if let episode {
            if episode.played { return ("in", "已入库 · 看过了") }
            return card.watched != 0 ? ("new", "已入库 · 还有 \(season.unwatched) 集没看") : ("in", "已入库")
        }
        if aired { return ("wait", "已播出 · 等待入库") }
        return day.today && !label.isEmpty ? ("wait", "今天 \(label) 播出") : ("", "还没播出")
    }

    /// How far the viewer is with a season that has finished.
    static func seen(_ season: AnimeSeasonCard) -> (String, String) {
        season.watched == 0 ? ("in", "已入库") : season.unwatched != 0 ? ("wait", "还有 \(season.unwatched) 集没看") : ("in", "看完了")
    }
}

extension AnimeIndex {
    /// answer: the backend's schedule for the quarter, or nil when there is
    /// only Emby to go by. mine: only what the user follows. all: also this
    /// quarter's shows the library does not have.
    public func week(_ answer: AnimeSchedule?, mine: Bool = false, all: Bool = false) -> AnimeWeek {
        var week = AnimeWeek(days: AnimeWeek.days(clock), enriched: answer != nil, quarter: answer?.quarter ?? "")
        let places = Dictionary(week.days.enumerated().map { ($1.weekday, $0) }, uniquingKeysWith: { first, _ in first })
        func following(_ card: AnimeCard) -> Bool { card.my.contains("following") || card.my.contains("new") }
        func shown(_ inLibrary: Bool, _ isMine: Bool) -> Bool { (all || inLibrary) && (!mine || isMine) }
        func put(_ day: Int, _ entry: AnimeWeek.Entry) {
            week.totals.all += 1
            if entry.card != nil { week.totals.library += 1 }
            if entry.mine { week.totals.mine += 1 }
            guard shown(entry.card != nil, entry.mine) else { return }
            var entry = entry
            entry.at = week.entries.count
            week.entries.append(entry)
            week.days[day].items.append(entry)
        }
        // Minutes counted from one fixed day, to tell whether this week's broadcast has gone out.
        let nowAt = clock.local(clock.now), nowMinutes = AnimeDays.at(nowAt.day) / AnimeDays.minute + Double(nowAt.hours * 60 + nowAt.minutes)
        if let answer {
            var owner: [String: (card: Int, season: Int, match: AnimeSeasonCard.Match)] = [:]
            for (cardAt, card) in cards.enumerated() {
                for (seasonAt, season) in card.seasons.enumerated() {
                    for match in season.matches where owner[match.id] == nil { owner[match.id] = (cardAt, seasonAt, match) }
                }
            }
            var over: [(day: String, entry: AnimeWeek.Entry)] = [], ahead: [(day: String, entry: AnimeWeek.Entry)] = []
            for item in answer.items {
                guard let slot = AnimeSlot(start: item.details.broadcastStart, local: clock.local, near: clock.now), let dayAt = places[slot.weekday] else { continue }
                let day = week.days[dayAt], found = owner[item.subject]
                let card = found.map { cards[$0.card] }, season = found.map { cards[$0.card].seasons[$0.season] }
                let dated = item.episodes.filter { !$0.airdate.isEmpty }
                let title = [card?.name, item.details.nameCn, item.details.name].compactMap { $0 }.first { !$0.isEmpty } ?? ""
                // Bangumi dates a late-night episode by either of its two days.
                var place: (at: Int, off: Double)?
                for (at, one) in dated.enumerated() {
                    let off = abs(AnimeDays.between(one.airdate, day.day))
                    if off <= 1, place == nil || off < place!.off { place = (at, off) }
                }
                let isMine = card.map(following) ?? false
                if place == nil, let first = dated.first, let last = dated.last {
                    let listed = shown(card != nil, isMine)
                    func beside(_ day: String, _ said: String, _ state: (String, String)?) -> (day: String, entry: AnimeWeek.Entry) {
                        let date = day.split(separator: "-").compactMap { Int($0) }, state = state ?? ("", "片库里没有")
                        return (day, AnimeWeek.Entry(title: title, minutes: 0, time: (date.count == 3 ? "\(date[1])/\(date[2])" : day) + " " + said, timeTitle: "", number: 0, kind: state.0, state: state.1,
                                                     card: found?.card, season: found?.season, mine: isMine, carried: item.carried,
                                                     poster: card.flatMap { Self.poster($0, season) }, image: found == nil ? item.image ?? "" : "", subjectId: item.subject))
                    }
                    if AnimeText.before(last.airdate, week.days[0].day) {
                        if listed { week.finished.append(title); over.append(beside(last.airdate, "播完", season.map(AnimeWeek.seen))) }
                        continue
                    }
                    if AnimeText.before(week.days[6].day, first.airdate) {
                        if listed { week.later.append(title + " " + AnimeText.replacingFirst(AnimeText.slice(first.airdate, 5), "-", "/")); ahead.append(beside(first.airdate, "开播", season.map { _ in ("", "还没播出") })) }
                        continue
                    }
                }
                let aired = place != nil && AnimeDays.at(day.day) / AnimeDays.minute + Double(slot.minutes) <= nowMinutes
                // Bangumi numbers on across seasons; Emby's number is counted from where the match starts.
                var number = 0.0
                if let place { number = found.map { Double($0.match.first + place.at) } ?? dated[place.at].sort }
                var episode: AnimeEpisodeValue?
                if number != 0, let season {
                    episode = season.eps.first { one in Double(one.number) == number || (one.end != 0 && Double(one.number) <= number && Double(one.end) >= number) }
                }
                var state = ("", "这周停播")
                if place != nil {
                    if let card, let season { state = AnimeWeek.state(card, season, episode, aired: aired, day: day, label: slot.label) } else { state = ("", "片库里没有") }
                }
                put(dayAt, AnimeWeek.Entry(title: title, minutes: slot.minutes, time: slot.label, timeTitle: slot.late ? "次日 \(slot.time)" : "", number: number, kind: state.0, state: state.1,
                                           card: found?.card, season: found?.season, mine: isMine, carried: item.carried,
                                           poster: card.flatMap { Self.poster($0, season) }, image: found == nil ? item.image ?? "" : "", subjectId: item.subject))
            }
            // Two parts of one season are one work here: where it goes on, or what is to come of it, is what counts.
            var told = Set(week.entries.compactMap(Self.place))
            func once(_ list: [(day: String, entry: AnimeWeek.Entry)], last: Bool) -> [AnimeWeek.Entry] {
                list.enumerated().sorted { a, b in
                    var order = AnimeText.order(a.element.day, b.element.day) * (last ? -1 : 1)
                    if order == 0 { order = AnimeText.order(a.element.entry.title, b.element.entry.title) }
                    if order == 0 { order = AnimeText.order(a.element.entry.subjectId, b.element.entry.subjectId) }
                    return order != 0 ? order < 0 : a.offset < b.offset
                }.map(\.element.entry).filter { entry in Self.place(entry).map { told.insert($0).inserted } ?? true }
            }
            week.laterBeside = once(ahead, last: false)
            week.finishedBeside = once(over, last: true)
            for at in week.finishedBeside.indices { week.finishedBeside[at].at = week.entries.count + at }
            for at in week.laterBeside.indices { week.laterBeside[at].at = week.entries.count + week.finishedBeside.count + at }
        } else {
            // Emby alone: what is airing in the library, on the weekday its last three episodes share.
            for (cardAt, card) in cards.enumerated() {
                for (seasonAt, season) in card.seasons.enumerated() {
                    guard season.airing, let weekday = season.weekday, let dayAt = places[weekday] else { continue }
                    let day = week.days[dayAt], episode = season.eps.first { $0.number > 0 && AnimeText.same($0.aired, day.day) }, due = day.past || day.today
                    let state = episode.map { AnimeWeek.state(card, season, $0, aired: true, day: day, label: "") } ?? (due ? "wait" : "", due ? "这周的还没入库" : "更新至第 \(season.maxIndex) 集")
                    put(dayAt, AnimeWeek.Entry(title: card.name, minutes: 0, time: "", timeTitle: "", number: Double(episode?.number ?? 0), kind: state.0, state: state.1,
                                               card: cardAt, season: seasonAt, mine: following(card), carried: false, poster: Self.poster(card, season), image: "", subjectId: ""))
                }
            }
        }
        for at in week.days.indices {
            week.days[at].items = week.days[at].items.enumerated().sorted { a, b in
                let x = a.element, y = b.element
                if x.minutes != y.minutes { return x.minutes < y.minutes }
                var order = AnimeText.order(x.title, y.title)
                if order == 0 { order = AnimeText.order(x.subjectId, y.subjectId) }
                if order == 0 { order = AnimeText.order(x.card.map { cards[$0].id } ?? "", y.card.map { cards[$0].id } ?? "") }
                if order != 0 { return order < 0 }
                let i = x.card.flatMap { card in x.season.map { cards[card].seasons[$0].i } } ?? 0, j = y.card.flatMap { card in y.season.map { cards[card].seasons[$0].i } } ?? 0
                return i != j ? i < j : a.offset < b.offset
            }.map(\.element)
        }
        return week
    }

    /// The season an entry of the week stands for; nil for a show the library does not have.
    private static func place(_ entry: AnimeWeek.Entry) -> [Int]? { entry.card.flatMap { card in entry.season.map { [card, $0] } } }
}
