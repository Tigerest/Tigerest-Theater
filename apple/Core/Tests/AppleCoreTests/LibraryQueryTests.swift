import Foundation
import Testing
@testable import AppleCore

@Suite struct LibraryQueryTests {
    private func item(_ id: String, _ fields: [String: Any] = [:]) throws -> JSONValue { try JSONValue(any: ["Id": id, "Name": id].merging(fields) { $1 }) }

    @Test func everyLibraryHasTheOrdersThatSaySomething() throws {
        #expect(LibrarySort.of(try JSONValue(any: ["CollectionType": "tvshows"])) == [.name, .recent, .release, .rating, .played])
        #expect(LibrarySort.of(try JSONValue(any: ["CollectionType": "homevideos"])) == [.name, .recent, .release, .played, .length])
        #expect(LibrarySort.of(try JSONValue(any: ["CollectionType": "boxsets"])) == [.name, .recent, .release, .rating])
        #expect(LibrarySort.of(try JSONValue(any: ["CollectionType": "movies"])).count == 6)
        #expect(LibrarySort.allCases.filter { !$0.descending } == [.name])
    }

    @Test func theServerIsAskedInTheWayThatWasChosen() throws {
        let library = try JSONValue(any: ["Id": "lib", "CollectionType": "movies"])
        func asked(_ query: LibraryQuery, folder: Bool = false, years: [Int] = []) throws -> [String: String] { try EmbyClient.wallQuery(library, query, folder: folder, years: years, start: 48, limit: 48) }
        let plain = try asked(LibraryQuery())
        #expect(plain["SortBy"] == "SortName" && plain["SortOrder"] == "Ascending" && plain["StartIndex"] == "48" && plain["Recursive"] == "true" && plain["IncludeItemTypes"] == "Movie")
        #expect(plain["Filters"] == nil && plain["Years"] == nil && plain["Genres"] == nil && plain["SearchTerm"] == nil)
        #expect(try asked(LibraryQuery(sort: .rating))["SortOrder"] == "Descending")
        #expect(try asked(LibraryQuery(sort: .rating, direction: .ascending))["SortOrder"] == "Ascending")
        #expect(try asked(LibraryQuery(direction: .descending))["SortOrder"] == "Descending" && asked(LibraryQuery(search: " \n "))["SearchTerm"] == nil)
        let filtered = try asked(LibraryQuery(sort: .recent, filters: ["state.unseen", "state.fav", "year.2024", "year.2010-2016", "genre.动作", "genre.喜剧"], search: " 海 "), years: [2024, 2016, 2012, 2005])
        #expect(filtered["Filters"] == "IsUnplayed,IsFavorite" && filtered["Years"] == "2024,2016,2012" && filtered["Genres"] == "动作|喜剧" && filtered["SearchTerm"] == "海")
        let folder = try asked(LibraryQuery(), folder: true)
        #expect(folder["Recursive"] == "false" && folder["IncludeItemTypes"] == nil)
    }

    @Test func ofTheStatesOfWatchingOnlyOneHolds() {
        var query = LibraryQuery().toggled("state.unseen").toggled("state.fav").toggled("state.done")
        #expect(query.filters == ["state.fav", "state.done"])
        query = query.toggled("year.2020").toggled("year.2021").toggled("state.done")
        #expect(query.filters == ["state.fav", "year.2020", "year.2021"])
        #expect(LibraryFilters.marks(query) && !LibraryFilters.marks(LibraryQuery()) && LibraryFilters.marks(LibraryQuery(sort: .played)))
    }

    @Test func manyYearsAreOfferedByDecade() {
        #expect(LibraryFilters.years([2001, 1999, 2001, 0]).map(\.value) == ["2001", "1999"])
        let years = LibraryFilters.years(Array(1994...2026))
        #expect(years.prefix(8).map(\.value) == (2019...2026).reversed().map(String.init))
        #expect(years.dropFirst(8).map(\.value) == ["2010-2018", "2000-2009", "1994-1999"])
        #expect(years.dropFirst(8).first?.title == "2010–2018")
        #expect(LibraryFilters.span("x") == nil && LibraryFilters.span("2010-2016") == 2010...2016)
    }

    @Test func theRailShowsWhatTheLibraryHas() {
        let offers = LibraryOffers(total: 10, counts: [.unseen: 4, .part: 0, .done: 6], years: [2020], genres: ["动作"])
        let groups = offers.groups(LibraryQuery())
        #expect(groups.map(\.title) == ["我的状态", "年份", "类型"])
        // Nothing is being watched; how many are marked could not be read, and that choice stays.
        #expect(groups[0].options.map(\.title) == ["没看过", "看过", "收藏"] && groups[0].options.map(\.count) == [4, 6, nil])
        let chosen = LibraryQuery(filters: ["state.unseen", "genre.剧情"])
        #expect(offers.groups(chosen)[0].options.map(\.count) == [nil, nil, nil], "beside another choice the number would be wrong")
        #expect(offers.chosen(chosen).map(\.title) == ["没看过", "剧情"])
        #expect(LibraryOffers(nothing: true).groups(LibraryQuery()).isEmpty)
        let again = LibraryOffers(counts: [.unseen: 3], unread: ["year", "genre"]).over(offers)
        #expect(again.total == 10 && again.years == [2020] && again.genres == ["动作"] && again.counts[.unseen] == 3 && again.counts[.done] == 6)
        let presets = LibraryPreset.of(LibraryOffers(total: 10, counts: [.unseen: 4, .part: 2]), sorts: LibrarySort.allCases, size: 10)
        #expect(presets.map(\.title) == ["接着看", "没看过的", "最近添加", "随机一部"])
        #expect(presets[1].isOn(LibraryQuery(sort: .recent, filters: ["state.unseen"])) && !presets[1].isOn(LibraryQuery(sort: .recent, direction: .ascending, filters: ["state.unseen"])))
        #expect(LibraryPreset.of(LibraryOffers(total: 4, counts: [.unseen: 4]), sorts: [.name], size: 1).map(\.title) == ["最近添加"])
    }

    @Test func aLocalListKeepsTheRuleOfEveryClient() throws {
        let items = [try item("b", ["CommunityRating": 7, "ProductionYear": 2020]), try item("a", ["CommunityRating": 9, "Genres": ["动作"]]), try item("99", ["Name": "同名"]), try item("100", ["Name": "同名"]), try item("c", ["CommunityRating": 0])]
        func ids(_ query: LibraryQuery) -> [String] { LibraryLocal.select(items, query).compactMap { $0["Id"].string } }
        // Without a score last both ways; equal names by the id as text, ascending both ways.
        #expect(ids(LibraryQuery(sort: .rating)).prefix(2) == ["a", "b"] && ids(LibraryQuery(sort: .rating, direction: .ascending)).prefix(2) == ["b", "a"])
        #expect(Set(ids(LibraryQuery(sort: .rating)).suffix(3)) == ["c", "99", "100"] && ids(LibraryQuery(sort: .rating)).suffix(3) == ids(LibraryQuery(sort: .rating, direction: .ascending)).suffix(3))
        let up = ids(LibraryQuery()), down = ids(LibraryQuery(direction: .descending))
        #expect(up.firstIndex(of: "100")! < up.firstIndex(of: "99")! && down.firstIndex(of: "100")! < down.firstIndex(of: "99")!)
        #expect(up.filter { $0.count == 1 } == ["a", "b", "c"] && down.filter { $0.count == 1 } == ["c", "b", "a"])
        #expect(ids(LibraryQuery(filters: ["genre.动作"])) == ["a"] && ids(LibraryQuery(filters: ["year.2018-2021"])) == ["b"] && ids(LibraryQuery(search: "同")) == ["100", "99"])
    }

    @Test func thePicturesDecideTheShapeOfTheCards() throws {
        func work(_ ratio: Double?, _ type: String = "Movie", _ extra: [String: Any] = [:]) throws -> JSONValue {
            try item("x", ["Type": type, "ImageTags": ["Primary": "p"]].merging(ratio.map { ["PrimaryImageAspectRatio": $0] } ?? [:]) { $1 }.merging(extra) { $1 })
        }
        #expect(LibraryLook.fitting(.null, [try work(0.67), try work(0.67), try work(1.78)]) == .posters)
        #expect(LibraryLook.fitting(.null, [try work(1.78), try work(1.78), try work(0.67)]) == .wide)
        #expect(LibraryLook.fitting(try JSONValue(any: ["CollectionType": "homevideos"]), []) == .wide)
        #expect(LibraryArt.choose(try work(0.67), wide: false)?.whole == false)
        #expect(LibraryArt.choose(try work(1.78), wide: false)?.whole == true, "a frame on a poster card is shown in full")
        #expect(LibraryArt.choose(try work(0.67, "Movie", ["BackdropImageTags": ["b"]]), wide: true)?.type == "Backdrop")
        #expect(LibraryArt.choose(try work(nil, "Video"), wide: true) == .init(itemID: "x", type: "Primary", tag: "p"))
        #expect(LibraryArt.choose(try item("x"), wide: true) == nil)
    }

    @Test func choicesAreKeptForEachLibraryWithoutTheServersName() throws {
        var kept = WallChoices()
        let one = WallChoices.key(server: "https://one.invalid", wall: "list", library: "7"), two = WallChoices.key(server: "https://two.invalid", wall: "list", library: "7")
        #expect(one != two && !one.contains("one.invalid"))
        kept[one] = WallChoice(sort: "rating", direction: .ascending, look: "wide"); kept[two] = WallChoice(sort: "recent")
        let again = WallChoices(data: kept.data)
        #expect(again == kept && again[one].way == .ascending && again[WallChoices.key(server: "x", wall: "anime", library: "7")] == WallChoice())
        kept.retain(["https://two.invalid"])
        #expect(kept[one] == WallChoice() && kept[two].sort == "recent")
        kept[two] = WallChoice()
        #expect(kept == WallChoices())
        for at in 0..<130 { kept[WallChoices.key(server: "s", wall: "list", library: "\(at)")] = WallChoice(sort: "name") }
        #expect(kept[WallChoices.key(server: "s", wall: "list", library: "129")].sort == "name" && kept[WallChoices.key(server: "s", wall: "list", library: "1")] == WallChoice())
        #expect(WallChoices(data: Data("nonsense".utf8)) == WallChoices())
    }
}
