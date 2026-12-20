import Foundation
import Testing
@testable import AppleCore

private struct HomeFixtureAPI: EmbyHomeAPI {
    let response: @Sendable (Bool, [String: String]) throws -> EmbyItemPage
    func items(query: [String: String]) async throws -> EmbyItemPage { try response(false, query) }
    func resumableItems(query: [String: String]) async throws -> EmbyItemPage { try response(true, query) }
}

private func homeItem(_ id: String, type: String = "Movie", added: String = "2026-10-01", played: Bool? = nil,
                      last: String? = nil, series: String? = nil, percent: Double? = nil) -> JSONValue {
    var object: [String: JSONValue] = ["Id": .string(id), "Type": .string(type), "Name": .string(id), "DateCreated": .string(added)]
    var user: [String: JSONValue] = [:]
    if let played { user["Played"] = .bool(played) }
    if let last { user["LastPlayedDate"] = .string(last) }
    if let percent { user["PlayedPercentage"] = .number(percent) }
    object["UserData"] = .object(user)
    if let series { object["SeriesId"] = .string(series); object["SeriesName"] = .string("Show " + series) }
    return .object(object)
}

private let homeLibrary: JSONValue = .object(["Id": .string("library"), "CollectionType": .string("tvshows")])

@Suite struct EmbyHomeDataTests {
    @Test func aliasesShareOneHomeCardAndKeepLatestPlayback() async throws {
        let api = HomeFixtureAPI { resume, query in
            if let ids = query["Ids"] {
                let requested = ids.split(separator: ",").map(String.init)
                let selected = query["GroupByPresentationUniqueKey"] == "false" ? requested : requested.filter { $0 != "alias" || !requested.contains("show") }
                return .init(items: selected.map { id in .object(["Id": .string(id), "Type": .string("Series"), "Name": .string("Same title"), "PresentationUniqueKey": .string(id == "other" ? "different" : "same-work")]) })
            }
            if resume { return .init(items: [homeItem("current", type: "Episode", last: "2026-10-16", series: "show", percent: 40)]) }
            if query["IsPlayed"] == "true" { return .init(items: [homeItem("old", type: "Episode", played: true, last: "2026-10-15", series: "alias")]) }
            return .init(items: [homeItem("new", type: "Episode", added: "2026-10-17", played: false, series: "alias"), homeItem("different", type: "Episode", series: "other")])
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary)
        #expect(cards.count == 2)
        #expect(cards.filter { $0.item["PresentationUniqueKey"].string == "same-work" }.count == 1)
        let card = try #require(cards.first { $0.item["PresentationUniqueKey"].string == "same-work" })
        #expect(card.resumeItem?["Id"].string == "current")
        #expect(card.latestEpisode?["Id"].string == "new")
        #expect(cards.contains { $0.id == "other" })
    }

    @Test func orderedAliasesDeduplicateBeforeVisibleLimit() async throws {
        let api = HomeFixtureAPI { _, _ in
            .init(items: (0..<25).map { .object(["Id": .string("alias-\($0)"), "Type": .string("Series"), "PresentationUniqueKey": .string("same-work"), "CommunityRating": .number(9)]) } + [homeItem("other", type: "Series")])
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary, order: .rating)
        #expect(cards.map(\.id) == ["alias-0", "other"])
    }

    @Test func paginatedAliasesDoNotStopBeforeTwentyFourWorks() async throws {
        for order in [EmbyHomeOrder.recent, .resume] {
            let api = HomeFixtureAPI { resume, query in
                if let ids = query["Ids"] {
                    return .init(items: ids.split(separator: ",").map { part in
                        let id = String(part), key = id.hasPrefix("alias-") ? "work-" + String(Int(id.dropFirst(6))! / 2) : id
                        return .object(["Id": .string(id), "Type": .string("Series"), "PresentationUniqueKey": .string(key)])
                    })
                }
                if query["IsPlayed"] == "true" || resume != (order == .resume) { return .init(items: []) }
                if query["StartIndex"] == "0" {
                    return .init(items: (0..<100).map { homeItem("ep-\($0)", type: "Episode", added: "2026-10-16", last: "2026-10-16", series: "alias-\($0 % 24)", percent: 40) }, totalRecordCount: 112)
                }
                return .init(items: (0..<12).map { homeItem("next-\($0)", type: "Episode", added: "2026-10-15", last: "2026-10-15", series: "distinct-\($0)", percent: 30) }, totalRecordCount: 112)
            }
            #expect(try await EmbyHomeData(api: api).load(library: homeLibrary, order: order).count == 24)
        }
    }

    @Test func dedicatedLibrariesAndArtworkPreserveRealNamesAndThirdPartyLibraries() {
        let source = (0..<7).map { JSONValue.object(["Id": .string("lib\($0)"), "Name": .string("自建库\($0)")]) }
        let all = EmbyHomeData.libraries(source, serverID: "another-server")
        #expect(all.count == 8)
        #expect(all[6]["Name"].string == "自建库6")
        #expect(all.last?["kind"].string == "continue")
        #expect(EmbyHomeData.libraries(source, serverID: "another-server", summary: .favorites).last?["kind"].string == "favorites")
        #expect(EmbyHomeData.libraries(source, serverID: "62526c3bf747439c99327ddec5fed4a8").count == 4)
        #expect(EmbyHomeData.libraryArtwork(.object(["Name": .string("阿你妹"), "CollectionType": .string("movies")])) == "anime")
        #expect(EmbyHomeData.libraryArtwork(.object(["CollectionType": .string("movies")])) == "movies")
        // The names homeGallery.js gives the anime banner, in any case.
        for name in ["番剧", "本季新番", "动画电影", "啊你妹", "ANIME", "Anime 2026", "アニメ"] {
            #expect(EmbyHomeData.libraryArtwork(.object(["Name": .string(name), "CollectionType": .string("tvshows")])) == "anime", "\(name)")
        }
        #expect(EmbyHomeData.libraryArtwork(.object(["Name": .string("电视剧"), "CollectionType": .string("tvshows")])) == "series")
        #expect(EmbyHomeData.libraryArtwork(.object(["Name": .string("番外"), "CollectionType": .string("movies")])) == "movies")
    }

    @Test func defaultBannersKeepTheirSubjectInACrop() {
        let album = EmbyHomeData.libraryArtworkFocus("favorites")
        #expect(album.x == 0.92 && album.y == 0.5)
        for name in ["anime", "movies", "series"] {
            let focus = EmbyHomeData.libraryArtworkFocus(name)
            #expect(focus.x == 0.73 && focus.y == 0.5)
        }
        // A 3:1 picture in a 300×200 card: the subject at 73% across lands at 73% of the card.
        let wide = EmbyHomeData.fill(CGSize(width: 1500, height: 500), in: CGSize(width: 300, height: 200), focus: (0.73, 0.5))
        #expect(wide.size == CGSize(width: 600, height: 200))
        #expect(abs(wide.minX - -219) < 0.0001 && wide.minY == 0)
        #expect(abs((wide.minX + wide.width * 0.73) - 300 * 0.73) < 0.0001)
        // The album's bookmark at 92% stays in a narrow card.
        let narrow = EmbyHomeData.fill(CGSize(width: 1500, height: 500), in: CGSize(width: 150, height: 120), focus: (0.92, 0.5))
        #expect(narrow.minX + narrow.width * 0.92 > 0 && narrow.minX + narrow.width * 0.92 < 150)
        // A picture taller than the card is placed by the vertical focus.
        let tall = EmbyHomeData.fill(CGSize(width: 100, height: 400), in: CGSize(width: 100, height: 100), focus: (0.73, 0.5))
        #expect(tall.minX == 0 && tall.minY == -150)
        #expect(EmbyHomeData.fill(.zero, in: CGSize(width: 10, height: 10), focus: (0.5, 0.5)) == CGRect(x: 0, y: 0, width: 10, height: 10))
    }

    @Test func newestUnwatchedEpisodePromotesWatchedSeriesAheadOfNeverWatchedWorks() async throws {
        let api = HomeFixtureAPI { resume, query in
            #expect(query["Fields"]?.contains("UserDataLastPlayedDate") == true)
            if let ids = query["Ids"] { return .init(items: ids.split(separator: ",").map { homeItem(String($0), type: "Series") }) }
            #expect(query["ParentId"] == "library")
            if resume { return .init(items: [homeItem("paused", last: "2026-10-07", percent: 40)]) }
            if query["IsPlayed"] == "true" { return .init(items: [homeItem("old-episode", type: "Episode", played: true, last: "2026-10-04", series: "show")]) }
            return .init(items: [homeItem("fresh", added: "2026-10-12"), homeItem("new-episode", type: "Episode", added: "2026-10-09", played: false, series: "show")])
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary)
        #expect(cards.map(\.id) == ["show", "paused", "fresh"])
        #expect(cards[0].newEpisode?["Id"].string == "new-episode")
        #expect(cards[0].item["Type"].string == "Series")
        #expect(cards[1].resumeItem?["Id"].string == "paused")
    }

    @Test func latestCompletedEpisodeRemovesAnOlderEpisodeResumeBar() async throws {
        let api = HomeFixtureAPI { resume, query in
            if query["Ids"] != nil { return .init(items: [homeItem("show", type: "Series")]) }
            if resume { return .init(items: [homeItem("old", type: "Episode", last: "2026-10-02", series: "show", percent: 50)]) }
            if query["IsPlayed"] == "true" { return .init(items: [homeItem("done", type: "Episode", played: true, last: "2026-10-08", series: "show")]) }
            return .init(items: [])
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary)
        #expect(cards.count == 1)
        #expect(cards[0].id == "show")
        #expect(cards[0].resumeItem == nil)
    }

    @Test func favoriteSeriesIncludesItsUnfavoritedResumableEpisodeButNotOtherWorks() async throws {
        let api = HomeFixtureAPI { resume, query in
            if query["Ids"] != nil { return .init(items: [homeItem("favorite", type: "Series")]) }
            if resume {
                #expect(query["IsFavorite"] == nil)
                #expect(query["ParentId"] == nil)
                return .init(items: [homeItem("unrelated", last: "2026-10-12"), homeItem("episode", type: "Episode", last: "2026-10-09", series: "favorite")])
            }
            if query["IsFavorite"] == "true" { return .init(items: [homeItem("favorite", type: "Series")]) }
            return .init(items: [])
        }
        let cards = try await EmbyHomeData(api: api).load(library: EmbyHomeData.favorites)
        #expect(cards.map(\.id) == ["favorite"])
        #expect(cards[0].resumeItem?["Id"].string == "episode")
    }

    @Test func recentPagesPastOneHundredEpisodesFromSameWorkAndHydratesSeriesMetadata() async throws {
        let api = HomeFixtureAPI { resume, query in
            #expect(!resume)
            if let ids = query["Ids"] {
                return .init(items: ids.split(separator: ",").map { .object(["Id": .string(String($0)), "Type": .string("Series"), "Overview": .string("Work synopsis")]) })
            }
            if query["StartIndex"] == "0" { return .init(items: (0..<100).map { homeItem("ep\($0)", type: "Episode", series: "first") }, totalRecordCount: 101) }
            return .init(items: [homeItem("second", added: "2026-09-01")], totalRecordCount: 101)
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary, order: .recent)
        #expect(cards.map(\.id) == ["first", "second"])
        #expect(cards[0].item["Overview"].string == "Work synopsis")
    }

    @Test func unavailableOrInconsistentEpisodeCountsDoNotInventZero() async throws {
        let api = HomeFixtureAPI { _, query in
            #expect(query["Limit"] == "0")
            #expect(query["ExcludeLocationTypes"] == "Virtual")
            #expect(query["IsMissing"] == "false")
            let id = query["ParentId"]
            if id == "good" { return .init(items: [], totalRecordCount: query["IsPlayed"] == "true" ? 3 : 10) }
            if id == "bad" { return .init(items: [], totalRecordCount: query["IsPlayed"] == "true" ? 4 : 2) }
            return .init(items: [])
        }
        let cards = ["good", "bad", "unknown"].map { EmbyHomeCard(item: homeItem($0, type: "Series")) }
        let result = try await EmbyHomeData(api: api).watchProgress(cards)
        #expect(result[0].watchState.played == 3)
        #expect(result[0].watchState.total == 10)
        #expect(result[0].watchState.unwatched == true)
        #expect(result[1].watchState.total == nil)
        #expect(result[2].watchState.unwatched == nil)
    }

    @Test func ratingQueriesSeriesAndOrdersWorksInsteadOfEpisodes() async throws {
        let api = HomeFixtureAPI { resume, query in
            #expect(!resume)
            #expect(query["IncludeItemTypes"] == "Series")
            #expect(query["SortBy"] == "CommunityRating,SortName")
            return .init(items: [.object(["Id": .string("low"), "CommunityRating": .number(6)]), .object(["Id": .string("high"), "CommunityRating": .number(9)])])
        }
        #expect(try await EmbyHomeData(api: api).load(library: homeLibrary, order: .rating).map(\.id) == ["high", "low"])
    }

    @Test func heroUsesParentBackdropWhilePosterUsesPrimary() {
        let item: JSONValue = .object(["Id": .string("episode"), "ImageTags": .object(["Primary": .string("poster")]), "ParentBackdropItemId": .string("series"), "ParentBackdropImageTags": .array([.string("parent-art")])])
        let hero = EmbyHomeArtwork.select(item, purpose: .hero)
        #expect(hero?.itemID == "series")
        #expect(hero?.type == "Backdrop")
        #expect(hero?.index == 0)
        #expect(hero?.tag == "parent-art")
        #expect(EmbyHomeArtwork.select(item, purpose: .poster)?.tag == "poster")
        #expect(EmbyHomeArtwork.select(.object(["Id": .string("empty")]), purpose: .hero) == nil)
    }

    @Test func returningSeriesOutsideHistoryWindowIsRecognisedWhenNewEpisodeArrives() async throws {
        let api = HomeFixtureAPI { resume, query in
            if let ids = query["Ids"] { return .init(items: ids.split(separator: ",").map { homeItem(String($0), type: "Series") }) }
            if resume { return .init(items: []) }
            if query["ParentId"] == "returning" {
                #expect(query["Limit"] == "1")
                #expect(query["IsPlayed"] == "true")
                return .init(items: [homeItem("old-episode", type: "Episode", played: true, last: "2026-03-01", series: "returning")])
            }
            if query["ParentId"] == "stranger" { return .init(items: []) }
            if query["IsPlayed"] == "true" {
                #expect(query["StartIndex"] == "0")
                return .init(items: (0..<100).map { homeItem("film-\($0)", played: true, last: "2026-10-09") }, totalRecordCount: 150)
            }
            return .init(items: [homeItem("returning-new", type: "Episode", added: "2026-10-12", played: false, series: "returning"), homeItem("stranger-new", type: "Episode", added: "2026-10-11", played: false, series: "stranger")])
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary)
        #expect(cards.count == 24)
        #expect(cards[0].id == "returning")
        #expect(cards[0].newEpisode?["Id"].string == "returning-new")
        #expect(!cards.contains { $0.id == "stranger" })
    }

    @Test func watchedSeriesOutsideRecentWindowLooksUpItsNewestAvailableEpisode() async throws {
        let api = HomeFixtureAPI { resume, query in
            if let ids = query["Ids"] { return .init(items: ids.split(separator: ",").map { homeItem(String($0), type: "Series") }) }
            if resume { return .init(items: []) }
            if query["ParentId"] == "watched" {
                #expect(query["ExcludeLocationTypes"] == "Virtual")
                #expect(query["SortBy"] == "DateCreated,SortName")
                return .init(items: [homeItem("watched-new", type: "Episode", added: "2026-09-25", played: false, series: "watched")])
            }
            if query["IsPlayed"] == "true" { return .init(items: [homeItem("film", played: true, last: "2026-09-20"), homeItem("old-episode", type: "Episode", played: true, last: "2026-09-01", series: "watched")]) }
            return .init(items: (0..<100).map { homeItem("new-\($0)", added: "2026-10-10") }, totalRecordCount: 200)
        }
        let cards = try await EmbyHomeData(api: api).load(library: homeLibrary)
        #expect(Array(cards.prefix(3)).map(\.id) == ["watched", "film", "new-0"])
        #expect(cards[0].newEpisode?["Id"].string == "watched-new")
    }

    @Test func favoritesScanAllPagesBeforeSortingByLatestEpisode() async throws {
        let api = HomeFixtureAPI { resume, query in
            #expect(!resume)
            if query["IsFavorite"] == "true" {
                let offset = Int(query["StartIndex"] ?? "0")!
                return .init(items: (offset..<min(offset + 100, 101)).map { homeItem("favorite-\($0)", type: "Series", added: "2020-01-01") }, totalRecordCount: 101)
            }
            let id = query["ParentId"]!
            return .init(items: [homeItem("latest-" + id, type: "Episode", added: id == "favorite-100" ? "2026-10-09" : "2026-10-01", series: id)])
        }
        let cards = try await EmbyHomeData(api: api).load(library: EmbyHomeData.favorites, order: .recent)
        #expect(cards.count == 24)
        #expect(cards[0].id == "favorite-100")
    }
}

// The title of an episode the server calls by its file name is a port of
// `episodeTitle` in native/homeGallery.js. The names of the first test are
// those of tests/test_home_gallery_ui.cjs; the second reads what the script
// itself answered.

private func episodeTitle(_ name: String?, season: Int? = 0, number: Int? = 3) -> String {
    var item: [String: JSONValue] = [:]
    if let name { item["Name"] = .string(name) }
    if let season { item["ParentIndexNumber"] = .number(Double(season)) }
    if let number { item["IndexNumber"] = .number(Double(number)) }
    return EmbyHomeData.episodeTitle(.object(item))
}

@Test func aFileNameIsNotAnEpisodeTitle() {
    for (name, expected) in [
        ("灯火之海 (2023) [tmdbid=100001] S00E03 第3集 - 冬日的约定", "冬日的约定"),
        ("灯火之海 (2023) [tmdbid=100001] S00E03 第03集", ""),
        ("Sea.of.Lamps.S00E03.1080p.WEB-DL.x265-GROUP.mkv", ""),
        ("Sea.of.Lamps.S00E03.A.Winter.Promise.1080p.BluRay.mkv", "A Winter Promise"),
        ("Sea of Lamps - S00E03 - A Web of Lights [BD 1080p]", "A Web of Lights"),
        ("灯火之海 S01E07 另一集", "灯火之海 S01E07 另一集"),
        ("第3话 冬日", "第3话 冬日"),
        ("冬日的约定 {tmdb-100001}", "冬日的约定"),
    ] { #expect(episodeTitle(name) == expected, "\(name)") }
    #expect(episodeTitle("灯火之海 S02E03 冬日的约定", season: nil) == "冬日的约定", "no season: the number alone decides")
    #expect(episodeTitle("灯火之海 S00E03 冬日的约定", number: nil) == "灯火之海 S00E03 冬日的约定", "no number: the name stays")
    #expect(episodeTitle(nil) == "")
}

private func shown(_ name: String?, type: String = "Episode", season: Int? = 0, number: Double? = 3, through last: Int? = nil) -> String? {
    var item: [String: JSONValue] = ["Type": .string(type)]
    if let name { item["Name"] = .string(name) }
    if let season { item["ParentIndexNumber"] = .number(Double(season)) }
    if let number { item["IndexNumber"] = .number(number) }
    if let last { item["IndexNumberEnd"] = .number(Double(last)) }
    return EmbyHomeData.displayName(.object(item))
}

@Test func anEpisodeIsShownByItsTitleOrItsNumber() {
    #expect(shown("灯火之海 (2023) [tmdbid=100001] S00E03 第3集 - 冬日的约定") == "冬日的约定")
    for empty in ["灯火之海 (2023) [tmdbid=100001] S00E03 第03集", "Sea.of.Lamps.S00E03.1080p.WEB-DL.x265-GROUP.mkv", "", "  ", nil] {
        #expect(shown(empty) == "第 3 集", "\(empty ?? "no name")")
    }
    #expect(shown("Sea.of.Lamps.S00E03.1080p.mkv", through: 4) == "第 3–4 集")
    #expect(shown("Sea.of.Lamps.S00E03.1080p.mkv", through: 3) == "第 3 集")
}

@Test func aNameWithoutAnEpisodeNumberStaysAsItIs() {
    let file = "灯火之海 (2023) [tmdbid=100001]  S00E03 第03集.mkv"
    for number in [nil, 3.5, -1, .nan, .infinity] as [Double?] { #expect(shown(file, number: number) == file) }
    #expect(shown(nil, number: nil) == nil)
    // Only episodes are called by file names: a library, a film, a season or a series keeps its own.
    for type in ["Movie", "Series", "Season", "CollectionFolder", "Video"] { #expect(shown(file, type: type) == file) }
    #expect(shown(nil, type: "Movie") == nil)
}

@Test func anOrdinaryTitleIsShownToTheLetter() {
    for name in ["启程", "第 3 集", "第3话 冬日", "Episode 3", "雨　　夜", "A  Winter  Promise", " 冬日的约定 ", "3.5", "S级任务", "E03", "[前篇] 冬日的约定",
                 "冬日的约定 {修正版}", "4K", "1080p", "WEB-DL 的秘密", "x264", "A.Winter.Promise", "冬日的约定.mkv", "- 序章 -", "S1E4", "灯火之海 S01E07 另一集", "👨‍👩‍👧 的夜", "e\u{301}t\u{e9}"] {
        #expect(shown(name).map { Array($0.utf8) } == Array(name.utf8), "\(name)")
    }
}

/// What native/homeGallery.js answered for made-up names
/// (apple/tools/episode_title_cases.cjs). EPISODE_TITLE_CASES names a larger
/// file for a one-off comparison.
@Test func episodeTitlesMatchTheHomePagesOwn() throws {
    struct Cases: Decodable { struct One: Decodable { let item: JSONValue; let title: String }; let cases: [One] }
    let file = ProcessInfo.processInfo.environment["EPISODE_TITLE_CASES"].map { URL(filePath: $0) }
        ?? Bundle.module.url(forResource: "episode-title-cases", withExtension: "json", subdirectory: "Fixtures")
    let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: try #require(file))).cases
    #expect(cases.count >= 200)
    func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }
    for one in cases {
        #expect(EmbyHomeData.episodeTitle(one.item) == one.title, "\(one.item["Name"].string ?? "")")
        var item = one.item.object!; item["Type"] = .string("Episode")
        let name = item["Name"]!.string!, shown = EmbyHomeData.displayName(.object(item))
        if item["IndexNumber"] == nil { #expect(shown == name) }
        else if one.title.isEmpty { #expect(shown?.hasPrefix("第 ") == true, "\(name)") }
        else { #expect(shown == one.title || shown == name && words(one.title) == words(name), "\(name)") }
    }
}
