import Foundation
import Testing
@testable import AppleCore

// What native/animeIndex.js makes of an invented library, written by
// apple/tools/anime_index_cases.cjs. The Swift port has to give the same
// answers case by case: a rule that is wrong is fixed in the script, the file
// is written again, and the port follows.

private func loadCases() -> JSONValue {
    let file = Bundle.module.url(forResource: "anime-index-cases", withExtension: "json", subdirectory: "Fixtures")!
    return try! JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
}

private extension JSONValue {
    subscript(_ at: Int) -> JSONValue { array.flatMap { $0.indices.contains(at) ? $0[at] : nil } ?? .null }
}
private func int(_ value: Int) -> JSONValue { .number(Double(value)) }
private func int(_ value: Int?) -> JSONValue { value.map { .number(Double($0)) } ?? .null }
private func texts(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }
private func encoded<Value: Encodable>(_ value: Value) -> JSONValue {
    try! JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
}
private func decoded<Value: Decodable>(_ value: JSONValue, as type: Value.Type = Value.self) -> Value {
    try! JSONDecoder().decode(type, from: JSONEncoder().encode(value))
}
private func shown(_ value: JSONValue) -> String {
    let text = String(decoding: (try? JSONEncoder().encode(value)) ?? Data(), as: UTF8.self)
    return text.count > 240 ? String(text.prefix(240)) + "…" : text
}

/// Where two values first differ; nil when they are the same. A key one side
/// lacks is null on the other: JSON drops what the script left undefined.
private func difference(_ expected: JSONValue, _ actual: JSONValue, _ path: String) -> String? {
    switch (expected, actual) {
    case (.object(let a), .object(let b)):
        for key in Set(a.keys).union(b.keys).sorted() {
            if let found = difference(a[key] ?? .null, b[key] ?? .null, path + "." + key) { return found }
        }
        return nil
    case (.array(let a), .array(let b)):
        guard a.count == b.count else { return "\(path): \(a.count) expected, \(b.count) found — \(shown(expected)) / \(shown(actual))" }
        for (at, pair) in zip(a, b).enumerated() {
            if let found = difference(pair.0, pair.1, path + "[\(at)]") { return found }
        }
        return nil
    default:
        return expected == actual ? nil : "\(path): expected \(shown(expected)), found \(shown(actual))"
    }
}

private func json(_ library: AnimeLibrary) -> JSONValue {
    var out: [String: JSONValue] = ["id": .string(library.id), "name": .string(library.name), "type": .string(library.type), "complete": .bool(library.complete)]
    guard library.isSeries else {
        out["movies"] = encoded(library.movies)
        return .object(out)
    }
    out["hidden"] = .object(library.hidden.mapValues(JSONValue.string))
    out["unfiled"] = int(library.unfiled)
    out["series"] = .array(library.series.map { series in
        guard case .object(var row) = encoded(series.row) else { return .null }
        row["seasons"] = .array(series.seasons.map { season in
            .object(["i": int(season.i), "id": .string(season.id), "p": .string(season.p), "img": .string(season.img), "eps": encoded(season.eps)])
        })
        return .object(row)
    })
    return .object(out)
}

private func json(_ season: AnimeSeasonCard) -> JSONValue {
    .object([
        "i": int(season.i), "id": .string(season.id), "img": .string(season.img), "first": .string(season.first),
        "count": int(season.count), "files": int(season.files), "maxIndex": int(season.maxIndex),
        "lastAired": .string(season.lastAired), "lastCreated": .string(season.lastCreated), "lastPlayed": .string(season.lastPlayed),
        "watched": int(season.watched), "unwatched": int(season.unwatched), "expected": int(season.expected), "lastNumber": int(season.lastNumber),
        "missing": int(season.missing), "airing": .bool(season.airing), "upcoming": .bool(season.upcoming), "weekday": int(season.weekday),
        "time": .string(season.time), "clock": .string(season.clock), "late": .bool(season.late), "minutes": int(season.minutes),
        "subjectId": .string(season.subjectId), "score": .number(season.score), "rank": int(season.rank), "votes": int(season.votes),
        "parts": .array(season.parts.map { .array([.string($0.first), .string($0.subject)]) }),
        "quarters": texts(season.quarters.map(\.key)), "matches": texts(season.matches.map(\.id)),
    ])
}

private func json(_ card: AnimeCard) -> JSONValue {
    .object([
        "kind": .string(card.kind.rawValue), "id": .string(card.id), "library": .string(card.library), "name": .string(card.name),
        "original": .string(card.original), "sortName": .string(card.sortName), "year": .number(card.year), "img": .string(card.img),
        "backdrop": .string(card.backdrop), "tmdb": .string(card.tmdb), "tmdbRating": .number(card.tmdbRating), "created": .string(card.created),
        "fav": .bool(card.fav), "genres": texts(card.genres), "minutes": int(card.minutes), "premiere": .string(card.premiere),
        "specials": int(card.specials), "count": int(card.count), "files": int(card.files), "watched": int(card.watched), "unwatched": int(card.unwatched),
        "lastPlayed": .string(card.lastPlayed), "lastAdded": .string(card.lastAdded), "lastAired": .string(card.lastAired), "airing": .bool(card.airing),
        "my": texts(card.my), "score": .number(card.score), "rank": int(card.rank), "votes": int(card.votes), "collects": int(card.collects),
        "tags": texts(card.tags), "studios": texts(card.studios), "directors": texts(card.directors), "source": .string(card.source),
        "nameCn": .string(card.nameCn), "aliases": texts(card.aliases), "summary": .string(card.summary),
        "next": card.next.map { .object(["s": int($0.s), "e": int($0.e), "started": .bool($0.started)]) } ?? .null,
        "matched": .bool(card.matched), "latest": int(card.latest?.i), "seasons": .array(card.seasons.map(json)),
    ])
}

private func json(_ facet: AnimeFacet) -> JSONValue {
    .object([
        "key": .string(facet.key), "label": .string(facet.label), "level": .string(facet.level.rawValue), "open": .bool(facet.open), "all": .bool(facet.all),
        "single": .bool(facet.single), "shown": int(facet.shown), "columns": int(facet.columns), "note": .string(facet.note),
        "options": .array(facet.options.map { .array([.string($0.value), .string($0.label), .string($0.hint)]) }),
    ])
}

private func json(_ preset: AnimePreset) -> JSONValue {
    .object([
        "key": .string(preset.key), "label": .string(preset.label), "selection": preset.selection.map { .object($0.mapValues(texts)) } ?? .null,
        "sort": preset.sort.map(JSONValue.string) ?? .null, "count": int(preset.count), "random": preset.random ? .bool(true) : .null,
    ])
}

private func json(_ poster: AnimeCardView.Poster?) -> JSONValue {
    poster.map { .object(["id": .string($0.id), "tag": .string($0.tag)]) } ?? .null
}

private func json(_ view: AnimeCardView) -> JSONValue {
    .object([
        "title": .string(view.title), "score": view.score.map { .object(["text": .string($0.text), "tmdb": .bool($0.tmdb), "top": .bool($0.top)]) } ?? .null,
        "ribbon": .string(view.ribbon), "kind": .string(view.kind), "unwatched": int(view.unwatched), "fresh": .bool(view.fresh), "progress": .number(view.progress),
        "meta": .string(view.meta), "tags": .string(view.tags), "done": .bool(view.done), "poster": json(view.poster),
    ])
}

private struct AnimeCases: Sendable {
    let root: JSONValue
    let libraries: [AnimeLibrary]
    let works: AnimeWorks
    let schedule: AnimeSchedule?
    let indexes: [AnimeIndex]

    init() {
        let root = loadCases()
        self.root = root
        libraries = (root["libraries"].array ?? []).map { one in
            AnimeLibrary(id: one["view"]["id"].string ?? "", name: one["view"]["name"].string ?? "", type: one["view"]["type"].string ?? "", lists: decoded(one["lists"]))
        }
        // The backend's answers pass through the client's own reading of them, as they do in the app.
        works = AnimeMetadataClient.works(root["works"])
        schedule = AnimeMetadataClient.schedule(root["schedule"])
        let libraries = libraries, works = works, now = root["now"].number ?? 0
        indexes = (root["indexes"].array ?? []).map { plan in
            let zone = TimeZone(identifier: plan["zone"].string ?? "")!
            return AnimeIndex(library: libraries[Int(plan["library"].number ?? 0)], works: plan["works"].bool == true ? works : nil,
                              clock: AnimeClock(now: now, local: AnimeClock.zoneTime(zone)))
        }
    }

    static let shared = AnimeCases()
}

private func report(_ problems: [String], of total: Int) {
    #expect(problems.isEmpty, Comment(rawValue: "\(problems.count) of \(total) differ:\n" + problems.prefix(6).joined(separator: "\n")))
}

@Suite struct AnimeIndexCasesTests {
    private var cases: AnimeCases { .shared }
    private var root: JSONValue { cases.root }

    @Test func theFileIsTheOneThePortWasWrittenFor() {
        #expect(root["version"].number == 1)
        #expect(root["libraries"].array?.count == 5 && root["indexes"].array?.count == 8)
        #expect((root["queries"].array?.count ?? 0) > 300 && root["schedules"].array?.count == 20)
    }

    @Test func daysMinutesAndQuarters() {
        var problems: [String] = []
        for one in root["days"].array ?? [] where AnimeDays.day(one[0].string) != one[1].string {
            problems.append("day \(shown(one)): \(AnimeDays.day(one[0].string))")
        }
        for one in root["minutes"].array ?? [] where AnimeDays.minute(one[0].string) != one[1].string {
            problems.append("minute \(shown(one)): \(AnimeDays.minute(one[0].string))")
        }
        for one in root["quarters"].array ?? [] {
            let quarter = AnimeQuarter(day: one[0].string ?? "")
            if quarter.key != one[1].string || quarter.label != one[2].string { problems.append("quarter \(shown(one)): \(quarter.key) \(quarter.label)") }
        }
        for one in root["daysBetween"].array ?? [] where AnimeDays.between(one[0].string ?? "", one[1].string ?? "") != one[2].number {
            problems.append("between \(shown(one)): \(AnimeDays.between(one[0].string ?? "", one[1].string ?? ""))")
        }
        #expect(AnimeClock(now: root["now"].number ?? 0, local: AnimeClock.zoneTime(TimeZone(identifier: root["zone"].string ?? "")!)).today == root["today"].string)
        report(problems, of: 33)
    }

    @Test func broadcastSlots() {
        var problems: [String] = []
        let all = root["slots"].array ?? []
        for one in all {
            let slot = AnimeSlot(start: one[1].string, local: AnimeClock.zoneTime(TimeZone(identifier: one[0].string ?? "")!), near: one[2].number)
            let found: JSONValue = slot.map { .object(["weekday": int($0.weekday), "minutes": int($0.minutes), "time": .string($0.time), "label": .string($0.label), "late": .bool($0.late)]) } ?? .null
            if let where_ = difference(one[3], found, "slot \(shown(.array([one[0], one[1], one[2]])))") { problems.append(where_) }
        }
        #expect(all.count == 80)
        report(problems, of: all.count)
    }

    @Test func rowsKeptOfEmbyItems() {
        var problems: [String] = []
        let all = root["rows"].array ?? []
        for (at, one) in all.enumerated() {
            let item = one["item"], found: JSONValue
            switch one["kind"].string {
            case "series": found = encoded(AnimeRows.series(item))
            case "season": found = encoded(AnimeRows.season(item))
            case "episode": found = encoded(AnimeRows.episode(item))
            default: found = encoded(AnimeRows.movie(item))
            }
            if let where_ = difference(one["row"], found, "rows[\(at)] \(one["kind"].string ?? "")") { problems.append(where_) }
        }
        #expect(all.count == 35)
        report(problems, of: all.count)
    }

    @Test func librariesAssembled() {
        var problems: [String] = []
        let all = root["libraries"].array ?? []
        for (at, one) in all.enumerated() {
            let lists: AnimeLists = decoded(one["lists"])
            if let where_ = difference(one["strays"], texts(AnimeLibrary.strays(lists)), "libraries[\(at)].strays") { problems.append(where_) }
            if let where_ = difference(one["assembled"], json(cases.libraries[at]), "libraries[\(at)].assembled") { problems.append(where_) }
        }
        report(problems, of: all.count * 2)
    }

    @Test func cardsFacetsAndPresets() {
        var problems: [String] = []
        let all = root["indexes"].array ?? []
        for (at, plan) in all.enumerated() {
            let index = cases.indexes[at], name = "indexes[\(at)]"
            if index.clock.today != plan["today"].string { problems.append("\(name).today: \(index.clock.today)") }
            if index.enriched != plan["enriched"].bool || index.complete != plan["complete"].bool { problems.append("\(name): enriched \(index.enriched), complete \(index.complete)") }
            let cards = plan["cards"].array ?? []
            if cards.count != index.cards.count { problems.append("\(name).cards: \(cards.count) expected, \(index.cards.count) found") }
            for (card, pair) in zip(cards, index.cards).enumerated() {
                if let where_ = difference(pair.0, json(pair.1), "\(name).cards[\(card)] \(pair.1.id)") { problems.append(where_) }
            }
            if let where_ = difference(plan["facets"], .array(index.facets.map(json)), "\(name).facets") { problems.append(where_) }
            if let where_ = difference(plan["presets"], .array(index.presets().map(json)), "\(name).presets") { problems.append(where_) }
        }
        report(problems, of: all.count)
    }

    /// The library's own air dates decide which Bangumi entries a season is (the script's partsOfShow).
    @Test func whichEntriesASeasonIs() {
        var problems: [String] = []
        let all = root["parts"].array ?? []
        let clock = AnimeClock(now: root["now"].number ?? 0, local: AnimeClock.zoneTime(TimeZone(identifier: root["zone"].string ?? "")!))
        for (at, one) in all.enumerated() {
            // The case gives the library as it is assembled: one show with its seasons.
            let source = one["library"]
            var library = AnimeLibrary(id: source["id"].string ?? "", name: source["name"].string ?? "", type: source["type"].string ?? "", lists: AnimeLists())
            library.complete = source["complete"].bool ?? true
            library.series = (source["series"].array ?? []).map { series in
                AnimeLibrary.Series(row: decoded(series), seasons: (series["seasons"].array ?? []).map { season in
                    AnimeLibrary.Season(i: Int(season["i"].number ?? 0), id: season["id"].string ?? "", p: season["p"].string ?? "", img: season["img"].string ?? "", eps: decoded(season["eps"]))
                })
            }
            let seasons = AnimeIndex(library: library, works: AnimeMetadataClient.works(one["works"]), clock: clock).cards.first?.seasons ?? []
            let name = "parts[\(at)] \(one["name"].string ?? "")"
            let found: JSONValue = .array(seasons.map { season in .array([int(season.i), .array(season.parts.map { .array([.string($0.first), .string($0.subject)]) })]) })
            if let where_ = difference(one["seasons"], found, name) { problems.append(where_) }
            // And what the case states in so many words: the entries each season ends up with.
            let stated: JSONValue = .array(seasons.map { season in .array([int(season.i), texts(season.matches.map(\.id))]) })
            if let where_ = difference(one["expect"], stated, name + " (stated)") { problems.append(where_) }
        }
        #expect(all.count == 18)
        report(problems, of: all.count)
    }

    private func selection(_ value: JSONValue) -> AnimeIndex.Selection {
        (value.object ?? [:]).mapValues { ($0.array ?? []).compactMap(\.string) }
    }
    private func entryJSON(_ index: AnimeIndex, _ entry: AnimeEntry) -> JSONValue {
        .array([.string(index.cards[entry.card].id), int(index.season(entry)?.i)])
    }

    @Test func filtersAndCounts() {
        var problems: [String] = [], moded = 0
        let all = root["queries"].array ?? []
        for (at, one) in all.enumerated() {
            let index = cases.indexes[Int(one["index"].number ?? 0)], chosen = selection(one["selection"])
            // The tags' switch: "all" or "any" in place of the group's own rule.
            let modes = (one["modes"].object ?? [:]).compactMapValues(\.string)
            if !modes.isEmpty { moded += 1 }
            let result = index.query(chosen, allowed: one["allowed"].array.map { Set($0.compactMap(\.string)) }, modes: modes)
            let name = "queries[\(at)] index \(Int(one["index"].number ?? 0)) \(shown(one["selection"]))" + (modes.isEmpty ? "" : " \(modes)")
            if let where_ = difference(one["list"], .array(result.list.map { entryJSON(index, $0) }), name + ".list") { problems.append(where_) }
            if let where_ = difference(one["counts"], .object(result.counts.mapValues { .array($0.map(int)) }), name + ".counts") { problems.append(where_) }
        }
        #expect(moded == 55)
        report(problems, of: all.count)
    }

    @Test func orders() {
        var problems: [String] = [], checked = 0
        for (at, one) in (root["queries"].array ?? []).enumerated() {
            guard let sorts = one["sorts"].object else { continue }
            let index = cases.indexes[Int(one["index"].number ?? 0)], chosen = selection(one["selection"])
            let list = index.query(chosen, allowed: one["allowed"].array.map { Set($0.compactMap(\.string)) }).list
            for (rule, expected) in sorts.sorted(by: { $0.key < $1.key }) {
                checked += 1
                let sorted = index.sorted(list, by: rule, selection: chosen)
                let found: JSONValue = rule == "premiere"
                    ? .array(sorted.map { .array([.string(index.cards[$0.card].id), .string($0.premiere), .string(AnimeIndex.group(of: $0.premiere))]) })
                    : texts(sorted.map { index.cards[$0.card].id })
                if let where_ = difference(expected, found, "queries[\(at)] \(shown(one["selection"])) by \(rule)") { problems.append(where_) }
            }
        }
        #expect(checked == 748)
        report(problems, of: checked)
    }

    /// Every order both ways, by the cases all clients are held to (tests/fixtures/anime-index/make.cjs).
    @Test func ordersInBothDirections() throws {
        let file = URL(fileURLWithPath: #filePath).appending(path: "../../../../../tests/fixtures/anime-index/sort-directions.json").standardizedFileURL
        // The table writes a TMDB id with a letter before it; the client takes only the digits of one.
        let text = try String(contentsOf: file, encoding: .utf8).replacing(#/"[tm](\d+)"/#) { "\"\($0.output.1)\"" }
        let root = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)), works = AnimeMetadataClient.works(root["works"])
        let libraries: [AnimeLibrary] = (root["libraries"].array ?? []).map { one in
            AnimeLibrary(id: one["view"]["id"].string ?? "", name: one["view"]["name"].string ?? "", type: one["view"]["type"].string ?? "", lists: decoded(one["lists"]))
        }
        let indexes = (root["indexes"].array ?? []).map { plan in
            AnimeIndex(library: libraries[Int(plan["library"].number ?? 0)], works: plan["works"].bool == true ? works : nil,
                       clock: AnimeClock(now: root["now"].number ?? 0, local: AnimeClock.zoneTime(TimeZone(identifier: plan["zone"].string ?? "")!)))
        }
        var problems: [String] = [], checked = 0
        for (at, one) in (root["queries"].array ?? []).enumerated() {
            let index = indexes[Int(one["index"].number ?? 0)], chosen = selection(one["selection"])
            // The other way round to begin with: equal keys are put in order, not left as they came.
            let list = Array(index.query(chosen).list.reversed())
            for (rule, expected) in (one["sorts"].object ?? [:]).sorted(by: { $0.key < $1.key }) {
                let name = "queries[\(at)] \(shown(one["selection"])) by \(rule)", own = expected["own"].string ?? ""
                if AnimeIndex.direction(of: rule).rawValue != own { problems.append("\(name): its own way is \(own)") }
                for direction in SortDirection.allCases {
                    checked += 1
                    let sorted = index.sorted(list, by: rule, selection: chosen, direction: direction)
                    let found: JSONValue = rule == "premiere"
                        ? .array(sorted.map { .array([.string(index.cards[$0.card].id), .string($0.premiere), .string(AnimeIndex.group(of: $0.premiere))]) })
                        : texts(sorted.map { index.cards[$0.card].id })
                    if let where_ = difference(expected[direction == .own ? own : direction.rawValue], found, name + " " + direction.rawValue) { problems.append(where_) }
                }
            }
        }
        #expect(indexes.count == 4 && indexes.filter(\.enriched).count == 2 && checked == 198)
        report(problems, of: checked)
    }

    @Test func whichWayAnOrderRuns() {
        #expect(AnimeIndex.sorts.map { AnimeIndex.direction(of: $0.value) } == [.descending, .descending, .ascending, .descending, .descending, .descending, .descending, .ascending])
        #expect(AnimeIndex.direction(of: "rank", .descending) == .descending && AnimeIndex.direction(of: "recent", .ascending) == .ascending)
        #expect(SortDirection.descending.kept(descending: true) == .own && SortDirection.ascending.kept(descending: true) == .ascending && SortDirection.own.kept(descending: false) == .own)
    }

    @Test func whatACardShows() {
        var problems: [String] = [], checked = 0
        for (at, one) in (root["queries"].array ?? []).enumerated() {
            guard let views = one["views"].array else { continue }
            let index = cases.indexes[Int(one["index"].number ?? 0)], chosen = selection(one["selection"])
            let list = index.query(chosen, allowed: one["allowed"].array.map { Set($0.compactMap(\.string)) }).list
            guard list.count == views.count else { problems.append("queries[\(at)].views: \(views.count) expected, \(list.count) found"); continue }
            for (entry, expected) in zip(list, views) {
                checked += 1
                if let where_ = difference(expected, json(index.view(entry, selection: chosen)), "queries[\(at)] \(shown(one["selection"])) view of \(index.cards[entry.card].id)") { problems.append(where_) }
            }
        }
        #expect(checked == 416)
        report(problems, of: checked)
    }

    @Test func theWeeklySchedule() {
        var problems: [String] = []
        let all = root["schedules"].array ?? []
        for (at, one) in all.enumerated() {
            let index = cases.indexes[Int(one["index"].number ?? 0)]
            let week = index.week(index.enriched ? cases.schedule : nil, mine: one["mine"].bool ?? false, all: one["all"].bool ?? false)
            func told(_ item: AnimeWeek.Entry) -> JSONValue {
                .object([
                    "at": int(item.at), "title": .string(item.title), "minutes": int(item.minutes), "time": .string(item.time), "timeTitle": .string(item.timeTitle),
                    "number": .number(item.number), "state": .array([.string(item.kind), .string(item.state)]),
                    "card": item.card.map { .string(index.cards[$0].id) } ?? .null,
                    "season": item.card.flatMap { card in item.season.map { int(index.cards[card].seasons[$0].i) } } ?? .null,
                    "mine": .bool(item.mine), "carried": .bool(item.carried), "poster": json(item.poster), "image": .string(item.image), "subjectId": .string(item.subjectId),
                ])
            }
            let found: JSONValue = .object([
                "index": one["index"], "mine": one["mine"], "all": one["all"], "enriched": .bool(week.enriched), "quarter": .string(week.quarter),
                "totals": .object(["all": int(week.totals.all), "library": int(week.totals.library), "mine": int(week.totals.mine)]),
                "finished": texts(week.finished), "later": texts(week.later),
                "beside": .object(["finished": .array(week.finishedBeside.map(told)), "later": .array(week.laterBeside.map(told))]),
                "week": .array(week.days.map { day in
                    .object(["weekday": int(day.weekday), "day": .string(day.day), "today": .bool(day.today), "past": .bool(day.past), "items": .array(day.items.map(told))])
                }),
            ])
            if let where_ = difference(one, found, "schedules[\(at)] index \(Int(one["index"].number ?? 0)) mine \(one["mine"].bool ?? false) all \(one["all"].bool ?? false)") { problems.append(where_) }
        }
        #expect(all.count == 20)
        report(problems, of: all.count)
    }

    /// A season in two parts is one work: while it goes on, or more of it is to come, it has not finished. The file has no such season.
    @Test func aSeasonInTwoPartsStandsBesideTheWeekOnce() throws {
        let name = "旅猫", first = try #require(cases.indexes[0].cards.first { $0.name == name }), schedule = try #require(cases.schedule)
        let subject = try #require(first.seasons[0].matches.first?.id), item = try #require(schedule.items.first { $0.subject == subject })
        func counts(_ parts: [(subject: String, day: String)]) -> [Int] {
            var works = cases.works, answer = schedule
            for part in parts {
                works.tv[first.tmdb, default: []].append(decoded(.object(["season": int(first.seasons[0].i), "subject": .string(part.subject), "confidence": .string("manual")])))
                works.subjects[part.subject] = works.subjects[subject]
                var more = item
                more.subject = part.subject; more.episodes = [decoded(.object(["sort": int(1), "airdate": .string(part.day)]))]
                answer.items.append(more)
            }
            let index = AnimeIndex(library: cases.libraries[0], works: works, clock: cases.indexes[0].clock)
            #expect(index.cards.first { $0.name == name }?.seasons[0].matches.count == parts.count + 1)
            let week = index.week(answer)
            #expect((week.entries + week.finishedBeside + week.laterBeside).map(\.at) == Array(0..<week.entries.count + week.finishedBeside.count + week.laterBeside.count))
            return [week.finishedBeside, week.laterBeside, week.entries].map { $0.filter { $0.title == name }.count }
        }
        #expect(counts([]) == [1, 0, 0])
        #expect(counts([("p2", "2026-11-20")]) == [1, 0, 0])
        #expect(counts([("p2", "2027-01-06")]) == [0, 1, 0] && counts([("p2", "2027-01-06"), ("p3", "2027-01-06")]) == [0, 1, 0])
        // The broadcast of this week is on the weekday the show has: Saturday the 12th.
        #expect(counts([("p2", "2026-12-12")]) == [0, 0, 1])
    }
}
