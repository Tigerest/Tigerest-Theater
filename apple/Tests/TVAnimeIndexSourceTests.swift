import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// The wall of a real library: how the index's answers reach the views. The
/// index's own rules are compared with the shared script in AppleCore; here
/// an invented library of three shows is asked through the wall's model.
@MainActor final class TVAnimeIndexSourceTests: XCTestCase {
    private static let zone = TimeZone(identifier: "Asia/Shanghai")!
    /// Thursday 2026-12-10, noon in Shanghai.
    private static let now = Date(timeIntervalSince1970: 1_796_875_200)

    private static func json(_ value: Any) -> JSONValue {
        try! JSONDecoder().decode(JSONValue.self, from: JSONSerialization.data(withJSONObject: value))
    }
    private static func day(_ start: String, plus weeks: Int) -> String {
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian); format.timeZone = TimeZone(identifier: "UTC"); format.dateFormat = "yyyy-MM-dd"
        return format.string(from: format.date(from: start)!.addingTimeInterval(Double(weeks) * 7 * 86400))
    }

    /// 「星海旅人」 airs on Wednesdays since October and is watched up to episode 8 of 10;
    /// 「白夜书店」 ended in 2024 and is watched through; 「风之庭」 has two seasons and is untouched.
    private static func lists() -> AnimeLists {
        var lists = AnimeLists()
        func series(_ id: String, _ name: String, _ original: String, year: Int, premiere: String, tmdb: String) {
            lists.series.append(AnimeRows.series(json(["Id": id, "Type": "Series", "Name": name, "OriginalTitle": original, "SortName": name, "ProductionYear": year,
                                                       "PremiereDate": premiere + "T00:00:00.0000000Z", "ProviderIds": ["Tmdb": tmdb], "CommunityRating": 7.6,
                                                       "DateCreated": premiere + "T10:00:00.0000000Z", "ImageTags": ["Primary": "p" + id], "UserData": ["IsFavorite": false, "Played": false]])))
        }
        func season(_ id: String, of series: String, _ number: Int, premiere: String, count: Int, watched: Int) {
            lists.seasons.append(AnimeRows.season(json(["Id": id, "Type": "Season", "SeriesId": series, "IndexNumber": number, "PremiereDate": premiere + "T00:00:00.0000000Z"])))
            for number in 1...count {
                let aired = day(premiere, plus: number - 1), played = number <= watched
                var data: [String: Any] = ["Played": played]
                if played { data["LastPlayedDate"] = aired + "T16:00:00.0000000Z" }
                lists.episodes.append(AnimeRows.episode(json(["Id": "\(id)e\(number)", "Type": "Episode", "SeriesId": series, "SeasonId": id, "ParentIndexNumber": number == 0 ? 0 : Int(id.suffix(1))!,
                                                               "IndexNumber": number, "PremiereDate": aired + "T00:00:00.0000000Z", "DateCreated": aired + "T15:00:00.0000000Z", "UserData": data])))
            }
        }
        series("a", "星海旅人", "Hoshi no Tabibito", year: 2026, premiere: "2026-10-07", tmdb: "1")
        season("as1", of: "a", 1, premiere: "2026-10-07", count: 10, watched: 8)
        series("b", "白夜书店", "Byakuya Shoten", year: 2024, premiere: "2024-01-05", tmdb: "2")
        season("bs1", of: "b", 1, premiere: "2024-01-05", count: 12, watched: 12)
        series("c", "风之庭", "Kaze no Niwa", year: 2025, premiere: "2025-04-03", tmdb: "3")
        season("cs1", of: "c", 1, premiere: "2025-04-03", count: 12, watched: 0)
        season("cs2", of: "c", 2, premiere: "2025-10-02", count: 12, watched: 0)
        return lists
    }
    private static func index(works: AnimeWorks? = nil, complete: Bool = true, now: Date = now) -> AnimeIndex {
        var lists = lists()
        lists.complete = complete
        return AnimeIndex(library: AnimeLibrary(id: "lib", name: "番剧", type: "tvshows", lists: lists), works: works, clock: AnimeClock(now: now, zone: zone))
    }
    /// What the backend says of 「星海旅人」.
    private static func works() -> AnimeWorks {
        var subject = AnimeSubject()
        subject.name = "星の旅人"; subject.nameCn = "星海旅人"; subject.aliases = ["Star Voyager"]
        subject.date = "2026-10-07"; subject.eps = 12; subject.score = 8.4; subject.votes = 12345; subject.rank = 77
        subject.tags = ["科幻", "冒险"]; subject.source = "漫画改"; subject.studios = ["晨光动画"]; subject.directors = ["林一"]
        subject.broadcastStart = "2026-10-07T15:30:00.000Z"; subject.broadcastPeriod = "P7D"; subject.summary = "一艘旧船和它的三个乘客。"
        var works = AnimeWorks()
        works.tv["1"] = [try! JSONDecoder().decode(AnimeSeasonMatch.self, from: Data(#"{"season":1,"subject":"900","firstEpisode":1,"lastEpisode":12}"#.utf8))]
        works.subjects["900"] = subject
        return works
    }
    private func source() -> TVAnimeIndexSource {
        TVAnimeIndexSource(name: "番剧", kind: .series, shelf: nil, backend: nil, tables: nil) { id, tag, width in
            URL(string: "https://emby.example/Items/\(id)/Images/Primary?tag=\(tag)&w=\(width)")
        }
    }

    func testTheWallWaitsForTheLibraryAndThenShowsIt() {
        let source = source(), wall = TVAnimeWallModel(source: source)
        XCTAssertEqual(wall.load, .loading)
        XCTAssertTrue(wall.cards.isEmpty)
        XCTAssertTrue(wall.arrangement.groups.isEmpty)

        source.show(Self.index(complete: false))
        XCTAssertEqual(wall.load, .ready)
        XCTAssertEqual(wall.countText, "3 部")
        XCTAssertEqual(wall.note, "正在读取集数")
        XCTAssertEqual(wall.selectedID, wall.cards.first?.id)
        XCTAssertEqual(wall.expanded.count, 3)
        // Who is following what is not known until every episode is read.
        XCTAssertFalse(wall.arrangement.presets.contains { $0.id == "following" })
        XCTAssertEqual(wall.cards.first { $0.id == "a" }?.watched, "正在读取集数和观看进度…")

        source.show(Self.index())
        XCTAssertNil(wall.note)
        XCTAssertTrue(wall.arrangement.presets.contains { $0.id == "following" })
    }

    func testACardSaysWhatTheIndexKnowsOfIt() throws {
        let source = source(), wall = TVAnimeWallModel(source: source)
        source.show(Self.index())
        let card = try XCTUnwrap(wall.cards.first { $0.id == "a" })
        XCTAssertEqual(card.title, "星海旅人")
        XCTAssertEqual(card.original, "Hoshi no Tabibito")
        XCTAssertEqual(card.poster?.absoluteString, "https://emby.example/Items/a/Images/Primary?tag=pa&w=400")
        XCTAssertEqual(card.item["Type"].string, "Series")
        XCTAssertEqual(card.item["IsFolder"], .bool(true))
        XCTAssertEqual(card.item["ImageTags"]["Primary"].string, "pa")
        XCTAssertEqual(card.unwatched, 2)
        XCTAssertEqual(card.watched, "看了 8 / 10 集 · 还有 2 集没看")
        XCTAssertEqual(card.next, "继续看 第 9 集")
        XCTAssertEqual(card.episodes, "更新至 10")
        XCTAssertTrue(card.airing)
        XCTAssertEqual(card.scoreSource, "TMDB")
        XCTAssertEqual(card.votes, "7.6")
        // Emby alone names no tags, studio or rank of a show.
        XCTAssertTrue(card.links.isEmpty)
        XCTAssertNil(card.rank)

        let done = try XCTUnwrap(wall.cards.first { $0.id == "b" })
        XCTAssertEqual(done.status, "看完")
        XCTAssertTrue(done.finished)
        XCTAssertEqual(done.watched, "12 集 · 全部看完")
        XCTAssertNil(done.next)
        let untouched = try XCTUnwrap(wall.cards.first { $0.id == "c" })
        XCTAssertEqual(untouched.status, "没看过")
        XCTAssertEqual(untouched.next, "从第 1 集开始")
        XCTAssertEqual(untouched.seasons.map(\.title).map { String($0.prefix(5)) }, ["第 1 季", "第 2 季"])
        XCTAssertEqual(untouched.seasons.map(\.note), ["12 集", "12 集"])
    }

    func testFiltersAreTheIndexsGroupsAndCountTheirCards() throws {
        let source = source(), wall = TVAnimeWallModel(source: source), index = Self.index()
        source.show(index)
        XCTAssertEqual(wall.arrangement.groups.map(\.id), index.facets.map(\.key))
        let mine = try XCTUnwrap(wall.arrangement.groups.first { $0.id == "my" })
        XCTAssertEqual(mine.options.first { $0.id == "my.done" }?.count, 1)
        wall.toggle(filter: "my.done")
        XCTAssertEqual(wall.cards.map(\.id), ["b"])
        XCTAssertEqual(wall.countText, "1 / 3 部")
        XCTAssertEqual(wall.arrangement.chosen.map(\.title), ["看完"])
        XCTAssertEqual(wall.arrangement.groups.first { $0.id == "my" }?.options.first { $0.id == "my.done" }?.selected, true)
        wall.toggle(filter: "my.unseen")
        XCTAssertEqual(Set(wall.cards.map(\.id)), ["b", "c"])

        // The score is one line at a time: a second choice takes the first one's place.
        wall.clearFilters()
        XCTAssertEqual(wall.arrangement.groups.first { $0.id == "score" }?.single, true)
        wall.toggle(filter: "score.8"); wall.toggle(filter: "score.7")
        XCTAssertEqual(wall.query.filters, ["score.7"])
        XCTAssertEqual(wall.cards.count, 3)
        // A choice the index has no option for asks nothing.
        wall.clearFilters(); wall.toggle(filter: "my.nothing")
        XCTAssertEqual(wall.cards.count, 3)
        XCTAssertTrue(wall.arrangement.chosen.isEmpty)
    }

    func testAPresetIsItsFiltersAndItsOrderAndLetsGoOfBoth() throws {
        let source = source(), wall = TVAnimeWallModel(source: source), index = Self.index()
        source.show(index)
        let preset = try XCTUnwrap(index.presets().first { $0.key == "following" })
        XCTAssertEqual(wall.arrangement.presets.first { $0.id == "following" }?.count, preset.count)
        wall.search("白夜")
        wall.choose(preset: "following")
        XCTAssertEqual(wall.query.filters, ["my.following"])
        XCTAssertEqual(wall.query.sort, "played")
        XCTAssertEqual(wall.query.search, "")
        XCTAssertEqual(wall.cards.map(\.id), ["a"])
        XCTAssertEqual(wall.arrangement.presets.first { $0.id == "following" }?.selected, true)
        XCTAssertEqual(wall.arrangement.sorts.first(where: \.selected)?.id, "played")
        // Another filter by hand, and it is no longer the preset.
        wall.toggle(filter: "my.done")
        XCTAssertEqual(wall.arrangement.presets.first { $0.id == "following" }?.selected, false)
        wall.toggle(filter: "my.done")
        wall.choose(preset: "following")
        XCTAssertTrue(wall.query.filters.isEmpty)
        XCTAssertNil(wall.query.sort)
        XCTAssertEqual(wall.cards.count, 3)
        // Two values of one group, whatever order the group lists them in.
        wall.choose(preset: "partly")
        XCTAssertEqual(wall.query.filters, ["my.following", "my.shelved"])
        XCTAssertEqual(wall.arrangement.presets.first { $0.id == "partly" }?.selected, true)
    }

    func testASearchStartsByMatchAndGivesTheOrderBack() {
        let source = source(), wall = TVAnimeWallModel(source: source)
        source.show(Self.index())
        XCTAssertEqual(wall.arrangement.sorts.map(\.id), ["recent", "premiere", "score", "played", "added", "name"])
        XCTAssertEqual(wall.arrangement.sorts.first { $0.id == "score" }?.title, "评分（TMDB）")
        wall.setSort("name")
        wall.search("kaze")
        XCTAssertEqual(wall.cards.map(\.id), ["c"])
        XCTAssertEqual(wall.arrangement.sorts.first?.id, "match")
        XCTAssertEqual(wall.arrangement.sorts.first(where: \.selected)?.id, "match")
        XCTAssertEqual(wall.arrangement.chosen.map(\.title), ["搜索：kaze"])
        wall.remove(condition: TVAnimeWallModel.searchCondition)
        XCTAssertEqual(wall.query.sort, "name")
        XCTAssertEqual(wall.arrangement.sorts.first(where: \.selected)?.id, "name")
        XCTAssertFalse(wall.arrangement.sorts.contains { $0.id == "match" })
        XCTAssertEqual(wall.cards.count, 3)
    }

    func testByFirstBroadcastTheWallIsInQuarters() {
        let source = source(), wall = TVAnimeWallModel(source: source), index = Self.index()
        source.show(index)
        XCTAssertEqual(wall.arrangement.sections.map(\.id), ["all"])
        wall.setSort("premiere")
        let expected = index.sorted(index.query([:], allowed: nil).list, by: "premiere", selection: [:])
        XCTAssertEqual(wall.cards.map(\.id), expected.map { index.cards[$0.card].id })
        XCTAssertEqual(wall.arrangement.sections.count, Set(expected.map { AnimeIndex.group(of: $0.premiere) }).count)
        XCTAssertEqual(wall.arrangement.sections.first?.title, AnimeIndex.group(of: expected[0].premiere) + " · 1 部")
    }

    func testWithTheBackendACardNamesItsBangumiEntry() throws {
        let source = source(), wall = TVAnimeWallModel(source: source)
        source.show(Self.index(works: Self.works()))
        XCTAssertEqual(source.scheduleTitle, "新番时间表")
        XCTAssertTrue(wall.arrangement.sorts.contains { $0.id == "rank" })
        let card = try XCTUnwrap(wall.cards.first { $0.id == "a" })
        XCTAssertEqual(card.votes, "8.4 Bangumi · 1.2 万人评分")
        XCTAssertNil(card.scoreSource)
        XCTAssertEqual(card.rank, "#77")
        XCTAssertEqual(card.studio, "晨光动画")
        XCTAssertEqual(card.overview, "一艘旧船和它的三个乘客。")
        XCTAssertEqual(card.links.map(\.title), ["标签", "原作", "动画制作", "监督"])
        XCTAssertEqual(card.links.first?.links.map(\.id), ["tag.科幻", "tag.冒险"])
        XCTAssertEqual(card.seasons.map(\.note), ["更新至 10 · 看到 8"])
        // The other name the backend knows finds the card.
        wall.search("voyager")
        XCTAssertTrue(wall.cards.isEmpty, "without the title tables only the library's own names are searched")
        // What the info bar names is a filter.
        wall.search("")
        wall.toggle(filter: "tag.科幻")
        XCTAssertEqual(wall.cards.map(\.id), ["a"])
    }

    /// Tags for all three shows: 星海旅人 科幻·冒险, 白夜书店 日常·冒险, 风之庭 日常·治愈.
    private static func tagged() -> AnimeWorks {
        var works = AnimeWorks()
        for (series, subject, name, tags) in [("1", "900", "星海旅人", ["科幻", "冒险"]), ("2", "901", "白夜书店", ["日常", "冒险"]), ("3", "902", "风之庭", ["日常", "治愈"])] {
            var one = AnimeSubject()
            one.nameCn = name; one.tags = tags; one.score = 7.5
            works.tv[series] = [try! JSONDecoder().decode(AnimeSeasonMatch.self, from: Data(#"{"season":1,"subject":"\#(subject)"}"#.utf8))]
            works.subjects[subject] = one
        }
        return works
    }

    func testTagsGoOneAtATimeUnlessSeveralAreAskedFor() throws {
        let source = source(), wall = TVAnimeWallModel(source: source)
        var told: [String] = []
        wall.kept = { told.append($0.tags) }
        source.show(Self.index(works: Self.tagged()))
        func tags() throws -> TVAnimeFilterGroup { try XCTUnwrap(wall.arrangement.groups.first { $0.id == "tag" }) }
        func count(_ tag: String) throws -> Int? { try tags().options.first { $0.id == "tag." + tag }?.count }

        // One at a time by default, with the switch in place of the note.
        XCTAssertEqual(try tags().title, "标签")
        XCTAssertEqual(try tags().single, true)
        XCTAssertEqual(try tags().modes.map(\.title), ["单选", "同时满足", "满足其一"])
        XCTAssertEqual(try tags().modes.filter(\.selected).map(\.id), ["one"])
        wall.toggle(filter: "tag.冒险")
        XCTAssertEqual(Set(wall.cards.map(\.id)), ["a", "b"])
        // Another tag takes the first one's place, and a tag's number is what is left with it instead.
        wall.toggle(filter: "tag.日常")
        XCTAssertEqual(wall.query.filters, ["tag.日常"])
        XCTAssertEqual(Set(wall.cards.map(\.id)), ["b", "c"])
        XCTAssertEqual(try count("冒险"), 2)
        XCTAssertEqual(try count("科幻"), 1)
        // A name in the info bar does the same.
        wall.toggle(filter: "tag.科幻")
        XCTAssertEqual(wall.query.filters, ["tag.科幻"])
        XCTAssertEqual(wall.cards.map(\.id), ["a"])

        // 同时满足: works that hold every tag chosen, and a further tag counts among them.
        wall.setTagMode(.all)
        XCTAssertEqual(try tags().single, false)
        XCTAssertEqual(try tags().modes.filter(\.selected).map(\.id), ["all"])
        wall.toggle(filter: "tag.冒险")
        XCTAssertEqual(wall.query.filters, ["tag.科幻", "tag.冒险"])
        XCTAssertEqual(wall.cards.map(\.id), ["a"])
        XCTAssertEqual(try count("日常"), 0)
        XCTAssertEqual(try count("冒险"), 1)
        // 满足其一: works that hold any of them.
        wall.setTagMode(.any)
        wall.toggle(filter: "tag.治愈")
        XCTAssertEqual(Set(wall.cards.map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(try count("日常"), 2)
        // Back to one at a time: the tag chosen last stays, wherever the group lists it.
        wall.setTagMode(.one)
        XCTAssertEqual(wall.query.filters, ["tag.治愈"])
        XCTAssertEqual(wall.cards.map(\.id), ["c"])
        wall.setTagMode(.all); wall.toggle(filter: "tag.冒险"); wall.toggle(filter: "tag.治愈"); wall.toggle(filter: "tag.日常")
        XCTAssertEqual(wall.query.filters, ["tag.冒险", "tag.日常"])
        wall.setTagMode(.one)
        XCTAssertEqual(wall.query.filters, ["tag.日常"])
        XCTAssertEqual(told, ["all", "any", "", "all", ""])

        // Clearing keeps the 选法; the library's next wall starts with the one it had.
        wall.setTagMode(.any); wall.clearFilters()
        XCTAssertEqual(wall.query.tagMode, .any)
        let next = TVAnimeWallModel(source: source, choice: WallChoice(tags: "any"))
        XCTAssertEqual(next.query.tagMode, .any)
        XCTAssertEqual(next.arrangement.groups.first { $0.id == "tag" }?.modes.filter(\.selected).map(\.id), ["any"])
        next.toggle(filter: "tag.科幻"); next.toggle(filter: "tag.治愈")
        XCTAssertEqual(Set(next.cards.map(\.id)), ["a", "c"])
    }

    func testTheScheduleIsTheWeekTheIndexMakes() throws {
        let source = source(), wall = TVAnimeWallModel(source: source), index = Self.index()
        source.show(index)
        XCTAssertEqual(source.scheduleTitle, "更新时间表")
        wall.openSchedule()
        let page = wall.schedulePage, week = index.week(nil)
        XCTAssertEqual(page.days.map(\.title), ["周一", "周二", "周三", "周四", "周五", "周六", "周日"])
        XCTAssertEqual(page.days.map(\.today), [false, false, false, true, false, false, false])
        XCTAssertEqual(page.days.map(\.date), ["12/7", "12/8", "12/9", "12/10", "12/11", "12/12", "12/13"])
        XCTAssertEqual(page.days.map { $0.entries.count }, week.days.map(\.items.count))
        XCTAssertFalse(page.canShowEverything)
        XCTAssertTrue(page.quarters.isEmpty)
        XCTAssertEqual(page.summary, "片库里正在放送 1 部 · 我在追 1 部")
        let entry = try XCTUnwrap(page.days[2].entries.first)
        XCTAssertEqual(entry.card.title, "星海旅人")
        XCTAssertEqual(entry.card.id, "a.1")
        XCTAssertTrue(entry.following)
        XCTAssertEqual(entry.state, .words(week.days[2].items[0].state))
        // Nothing airs today: the info bar is about the first show of the week.
        XCTAssertEqual(wall.scheduleSelectedID, entry.id)
        // A newer library is a newer table while the table is open.
        source.show(Self.index(works: Self.works()))
        XCTAssertEqual(wall.schedulePage.summary, "片库里正在放送 1 部 · 我在追 1 部", "the quarter's list has not been asked for: the table is still the library's own")
    }

    /// The table stays open over the last night of the quarter: at five the new quarter's list is asked for, and the old one is gone.
    func testTheTableOfTheNewQuarterIsAskedForWhenTheDayTurns() async throws {
        let session = QuarterBackend.session()
        let backend = AnimeBackend(client: AnimeMetadataClient(embyAddress: "https://emby.test/emby/", urlSession: session), store: nil)
        let source = TVAnimeIndexSource(name: "番剧", kind: .series, shelf: nil, backend: backend, tables: nil) { _, _, _ in nil }, wall = TVAnimeWallModel(source: source)
        func settled(_ quarters: [String]) async throws {
            for _ in 0..<200 where QuarterBackend.asked != quarters || wall.schedulePage.quarters.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(QuarterBackend.asked, quarters)
        }
        func show(_ time: String) throws { source.show(Self.index(works: Self.works(), now: try Date(time, strategy: .iso8601))) }
        try show("2026-12-31T14:00:00Z")                 // 22:00 in Shanghai
        wall.openSchedule()
        try await settled(["2026-10"])
        XCTAssertEqual(wall.schedulePage.quarters.map(\.id), ["2026-10"])
        XCTAssertEqual(wall.schedulePage.days.first(where: \.today)?.date, "12/31")
        try show("2026-12-31T16:30:00Z")                 // 00:30: the evening goes on
        try await Task.sleep(for: .milliseconds(100))
        try await settled(["2026-10"])
        XCTAssertEqual(wall.schedulePage.days.first(where: \.today)?.date, "12/31")
        try show("2026-12-31T21:00:00Z")                 // 05:00
        XCTAssertEqual(wall.schedulePage.days.first(where: \.today)?.date, "1/1")
        XCTAssertTrue(wall.schedulePage.quarters.isEmpty, "the old quarter's list under the new day")
        try await settled(["2026-10", "2027-01"])
        XCTAssertEqual(wall.schedulePage.quarters.map(\.id), ["2027-01"])
    }

    /// What has finished or not begun is there as shows are in the week: a card that opens, the day, and how far one is with it.
    func testWhatHasNoDayThisWeekStandsBesideIt() async throws {
        func item(_ subject: String, _ name: String, _ first: String, _ last: String) -> String {
            #"{"subject":"\#(subject)","name":"\#(name)","nameCn":"","broadcast":{"start":"\#(first)T14:00:00Z","period":"P7D"},"episodes":[{"sort":1,"airdate":"\#(first)"},{"sort":2,"airdate":"\#(last)"}]}"#
        }
        let session = QuarterBackend.session(items: [item("900", "星海旅人", "2026-10-07", "2026-12-09"), item("901", "白夜书店", "2026-10-05", "2026-11-30"), item("902", "风之庭", "2026-10-03", "2026-12-05"),
                                                     item("903", "片库外的", "2026-10-06", "2026-12-01"), item("904", "明年的", "2026-12-20", "2026-12-27")])
        let backend = AnimeBackend(client: AnimeMetadataClient(embyAddress: "https://emby.test/emby/", urlSession: session), store: nil)
        let source = TVAnimeIndexSource(name: "番剧", kind: .series, shelf: nil, backend: backend, tables: nil) { id, tag, _ in URL(string: "https://emby.example/\(id)/\(tag)") }, wall = TVAnimeWallModel(source: source)
        var works = Self.works()
        for (tmdb, season, subject) in [("2", 1, "901"), ("3", 2, "902")] {
            works.tv[tmdb] = [try JSONDecoder().decode(AnimeSeasonMatch.self, from: Data(#"{"season":\#(season),"subject":"\#(subject)","firstEpisode":1,"lastEpisode":12}"#.utf8))]
            works.subjects[subject] = works.subjects["900"]
        }
        source.show(Self.index(works: works))
        wall.openSchedule()
        for _ in 0..<200 where wall.schedulePage.folds.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(wall.schedulePage.week.map(\.id), ["a.1"])
        XCTAssertEqual(wall.schedulePage.folds, [.ended], "nothing of the library is still to begin")
        XCTAssertEqual(wall.schedulePage.ended.map(\.id), ["c.2", "b.1"], "what finished last is in front")
        XCTAssertEqual(wall.schedulePage.ended.map(\.time), ["12/5 播完", "11/30 播完"])
        XCTAssertEqual(wall.schedulePage.ended.map(\.state), [.words("已入库"), .words("看完了")])
        XCTAssertEqual(wall.schedulePage.ended.map(\.episode), [nil, nil])
        XCTAssertEqual(wall.schedulePage.ended.map { $0.card.item["Id"].string }, ["c", "b"])
        XCTAssertEqual(wall.schedulePage.ended.last?.card.poster?.absoluteString, "https://emby.example/b/pb")

        wall.setScheduleEverything(true)
        XCTAssertEqual(wall.schedulePage.ended.map(\.id), ["c.2", "subject.903", "b.1"])
        XCTAssertEqual(wall.schedulePage.ended[1].state, .absent)
        XCTAssertEqual(wall.schedulePage.ended[1].card.item, .null)
        XCTAssertEqual(wall.schedulePage.upcoming.map(\.time), ["12/20 开播"])
        XCTAssertEqual(wall.schedulePage.folds, [.ended, .upcoming])
        // Looked at behind its button, and folded away.
        wall.selectSchedule("b.1")
        XCTAssertEqual(wall.scheduleSelectedID, "a.1", "what is folded away is not looked at")
        wall.toggleSchedule(.ended); wall.selectSchedule("b.1")
        XCTAssertEqual(wall.scheduleSelected?.card.title, "白夜书店")
        wall.toggleSchedule(.upcoming)
        XCTAssertEqual(wall.scheduleFold, .upcoming)
        XCTAssertEqual(wall.scheduleSelectedID, "a.1")
    }

    func testALibraryThatCannotBeReadSaysSoAndIsAskedAgain() {
        let source = source(), wall = TVAnimeWallModel(source: source)
        source.show(nil, error: "服务器没有回答")
        XCTAssertEqual(wall.load, .failed("服务器没有回答"))
        XCTAssertTrue(wall.cards.isEmpty)
        wall.retry()
        XCTAssertEqual(wall.load, .loading)
        source.show(Self.index())
        XCTAssertEqual(wall.load, .ready)
        XCTAssertEqual(wall.cards.count, 3)
        // A failed look for news leaves what was read on the wall.
        source.show(nil, error: "服务器没有回答")
        XCTAssertEqual(wall.load, .ready)
        XCTAssertEqual(wall.cards.count, 3)
    }

    func testAnOrderTurnsRoundAndIsKept() throws {
        let source = source(), wall = TVAnimeWallModel(source: source), index = Self.index(works: Self.works())
        var kept: [WallChoice] = []
        wall.kept = { kept.append($0) }
        source.show(index)
        func expected(_ sort: String, _ way: SortDirection) -> [String] {
            index.sorted(index.query([:], allowed: nil).list, by: sort, selection: [:], direction: way).map { index.cards[$0.card].id }
        }
        XCTAssertEqual(wall.arrangement.way, .descending)
        for sort in ["score", "rank", "name", "premiere", "added"] {
            wall.setSort(sort)
            let own = AnimeIndex.direction(of: sort), other: SortDirection = own == .ascending ? .descending : .ascending
            XCTAssertEqual(wall.arrangement.way, own, sort)
            XCTAssertEqual(wall.cards.map(\.id), expected(sort, .own), sort)
            wall.setDirection(other)
            XCTAssertEqual(wall.arrangement.way, other, sort)
            XCTAssertEqual(wall.cards.map(\.id), expected(sort, other), sort)
            XCTAssertTrue(wall.sortText.hasSuffix(" " + other.arrow))
            XCTAssertEqual(kept.last, WallChoice(sort: sort, direction: other))
        }
        // Back to the order's own way there is nothing to keep of it, and another order begins in its own.
        wall.setDirection(.descending)
        XCTAssertEqual(kept.last, WallChoice(sort: "added"))
        wall.setDirection(.ascending); wall.setSort("score")
        XCTAssertEqual(wall.arrangement.way, .descending)

        // A search stands by how well it matches, which has one way; the order comes back turned as it was.
        wall.setDirection(.ascending); wall.search("a")
        XCTAssertNil(wall.arrangement.way)
        XCTAssertEqual(wall.sortText, "匹配度")
        wall.setDirection(.ascending)
        XCTAssertEqual(wall.query.direction, .own)
        wall.search("")
        XCTAssertEqual(wall.query.sort, "score"); XCTAssertEqual(wall.arrangement.way, .ascending)

        // The next wall of the library begins as this one was left.
        let next = TVAnimeWallModel(source: source, choice: try XCTUnwrap(kept.last))
        XCTAssertEqual(next.cards.map(\.id), wall.cards.map(\.id))
        // A preset asks for an order in its own way: turned round it is the viewer's own again. Let go of, the kept order is back.
        guard let preset = next.arrangement.presets.first(where: { $0.id == "added" }) else { return XCTFail("no preset") }
        next.choose(preset: preset.id)
        XCTAssertEqual(next.arrangement.presets.first { $0.id == preset.id }?.selected, true)
        next.choose(preset: preset.id)
        XCTAssertEqual(next.query.sort, "score"); XCTAssertEqual(next.query.direction, .ascending)
    }
}

/// Answers every question for a quarter's broadcasts with the same list, empty unless a test gives one, and remembers which were asked for.
private final class QuarterBackend: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var quarters: [String] = []
    nonisolated(unsafe) private static var items = ""
    static var asked: [String] { lock.withLock { quarters } }
    static func session(items: [String] = []) -> URLSession {
        lock.withLock { quarters = []; self.items = items.joined(separator: ",") }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [QuarterBackend.self]
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let quarter = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "quarter" }?.value ?? ""
        let items = Self.lock.withLock { Self.quarters.append(quarter); return Self.items }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"data":{"quarter":"\#(quarter)","items":[\#(items)]}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
