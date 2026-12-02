import Foundation
import Testing
@testable import AppleCore

// The title search of Apple TV is a port of native/librarySearch.js. The
// first six tests are the ones of tests/test_library_search.js with the same
// names, inputs and expected results: every client finds the same titles in
// the same order. Change one side only together with the other.

/// The tables the other clients load, read from the repository's own copy.
private let tables: SearchTables = {
    let script = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../native/librarySearchData.js").standardizedFileURL
    return try! SearchTables(script: String(contentsOf: script, encoding: .utf8))
}()

private func work(_ id: String, _ type: String, _ name: String, _ original: String = "") -> TitleIndex.Item {
    TitleIndex.Item(id: id, type: type, name: name, originalTitle: original)
}
private let works = [
    work("1", "Series", "进击的巨人", "進撃の巨人"),
    work("2", "Movie", "进击的巨人 剧场版 前篇", "劇場版 進撃の巨人 前編"),
    work("3", "Movie", "长安三万里"),
    work("4", "Series", "長安十二時辰"),
    work("5", "Series", "乾隆王朝"),
    work("6", "Series", "芸汐传"),
    work("7", "Movie", "重庆森林", "重慶森林"),
    work("8", "Series", "Re:从零开始的异世界生活", "Re:ゼロから始める異世界生活"),
    work("9", "Movie", "巨人"),
    work("10", "Movie", "绿皮书", "Green Book"),
    work("11", "Series", "航海王", "ONE PIECE"),
    work("12", "Movie", "The Dark Knight"),
    work("13", "Movie", "女神异闻录3 剧场版", "PERSONA3 THE MOVIE"),
    work("14", "BoxSet", "巨人收藏集"),
    work("15", "Movie", "Pokémon: The First Movie"),
    work("16", "Movie", "Ａ計劃", "Project A"),
    work("17", "Series", "反叛的鲁路修", "コードギアス 反逆のルルーシュ"),
]

private func names(_ index: TitleIndex, _ term: String, types: [String]? = nil, limit: Int = 200) -> [String] {
    index.search(term, types: types, limit: limit).map { position in works.first { $0.id == index.ids[position] }!.name }
}
private func ids(_ index: TitleIndex, _ term: String) -> [String] { index.search(term).map { index.ids[$0] } }
private func movies(_ titles: KeyValuePairs<String, String>) -> TitleIndex {
    TitleIndex(items: titles.map { work($0.key, "Movie", $0.value) }, tables: tables)
}

@Suite struct LibrarySearchMatchingTests {
    @Test func theTablesReadTraditionalAndJapaneseCharactersAsSimplifiedOnesWithEveryReading() {
        for (from, to) in [("進", "进"), ("撃", "击"), ("擊", "击"), ("長", "长"), ("乾", "干"), ("芸", "艺"), ("気", "气"), ("竜", "龙"), ("戦", "战")] as [(Character, Character)] {
            #expect(tables.variant(of: from) == to, "\(from)")
        }
        #expect(tables.variant(of: "进") == nil)
        #expect(tables.readings(of: "长") == ["chang", "zhang"])
        #expect(tables.readings(of: "重") == ["chong", "zhong"])
        #expect(tables.readings(of: "乐") == ["le", "yue"])
        // ü is typed as v, and as u after l and n.
        #expect(tables.readings(of: "女") == ["nu", "nv"])
        // A character keeps the readings of the forms it stands for.
        #expect(tables.readings(of: "干").contains("qian") && tables.readings(of: "干").contains("gan"))
        #expect(tables.readings(of: "艺").contains("yun") && tables.readings(of: "艺").contains("yi"))
        #expect(tables.readings(of: "〇") == ["ling"])
        #expect(tables.readings(of: "長") == [], "a folded character has no entry of its own")
    }

    @Test func titlesAndSearchesAreComparedWithoutCaseWidthAccentsPunctuationOrScriptVariant() {
        #expect(tables.fold("進撃の巨人") == "进击の巨人")
        #expect(tables.fold("Re:ゼロから始める異世界生活") == "reゼロから始める异世界生活")
        #expect(tables.fold("２００１太空漫游") == "2001太空漫游")
        #expect(tables.fold("Pokémon: The First Movie") == "pokemonthefirstmovie")
        #expect(tables.fold("Ａ計劃") == "a计划")
        #expect(tables.fold("你的名字。") == "你的名字")
        #expect(tables.fold("  Dark—Knight!  ") == "darkknight")
        #expect(tables.fold("【推しの子】") == "推しの子")
        #expect(tables.fold(nil) == "")
        #expect(tables.fold("…！？") == "")
    }

    @Test func aSearchMatchesAnywhereInATitleAcrossScriptsByPinyinAndByInitials() {
        let index = TitleIndex(items: works, tables: tables)
        func found(_ term: String) -> [String] { names(index, term) }
        // Emby finds none of these three.
        #expect(found("巨人") == ["巨人", "巨人收藏集", "进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("十二") == ["長安十二時辰"])
        #expect(found("零开始") == ["Re:从零开始的异世界生活"])
        #expect(found("長安") == ["长安三万里", "長安十二時辰"])
        #expect(found("长安") == ["长安三万里", "長安十二時辰"])
        #expect(found("進擊") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("a计划") == ["Ａ計劃"])
        #expect(found("pokemon") == ["Pokémon: The First Movie"])
        // Pinyin: whole syllables, initials, a mix, and a last syllable still being typed.
        #expect(found("jinji") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("jjdjr") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("jinjdejr") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("jinjidejur") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("hhw") == ["航海王"])
        // Either reading of a character with several.
        #expect(found("changan") == ["长安三万里", "長安十二時辰"])
        #expect(found("zhangan") == ["长安三万里", "長安十二時辰"])
        #expect(found("chongqing") == ["重庆森林"])
        #expect(found("zhongqing") == ["重庆森林"])
        #expect(found("lvpishu") == ["绿皮书"])
        #expect(found("lupishu") == ["绿皮书"])
        #expect(found("nvshen") == ["女神异闻录3 剧场版"])
        // 乾 and 芸 are read as 干 and 艺, which keep their readings.
        #expect(found("qianlong") == ["乾隆王朝"])
        #expect(found("乾隆") == ["乾隆王朝"])
        #expect(found("yunxi") == ["芸汐传"])
        // zh, ch and sh count as initials too.
        #expect(found("sheshch") == ["長安十二時辰"])
        #expect(found("caseshch") == ["長安十二時辰"])
        // Letters and digits in a title are typed as they are, among the pinyin.
        #expect(found("recongling") == ["Re:从零开始的异世界生活"])
        #expect(found("ywl3jcb") == ["女神异闻录3 剧场版"])
        // The original title is searched as well.
        #expect(found("piece") == ["航海王"])
        #expect(found("greenbook") == ["绿皮书"])
        #expect(found("劇場版") == ["进击的巨人 剧场版 前篇", "女神异闻录3 剧场版"])
        // Words may be apart and in any order.
        #expect(found("knight dark") == ["The Dark Knight"])
        #expect(found("巨人  剧场") == ["进击的巨人 剧场版 前篇"])
        #expect(found("jinji qianpian") == ["进击的巨人 剧场版 前篇"])
        // An input method sends the letters it has not yet turned into characters with spaces between
        // its syllables. A letter alone is such a syllable, not a word: the search is read as one.
        #expect(found("j j d j r") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("jin ji de ju ren") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("jin j d ju r") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("h h w") == ["航海王"])
        // Without that, every title holding a d and a k would be found.
        #expect(found("d k") == [])
        // A digit alone still is a word.
        #expect(found("剧场版 3") == ["女神异闻录3 剧场版"])
        // A match never runs from one title into the next, or from a title into its original title.
        #expect(found("巨人进击") == [])
        #expect(found("里长安") == [])
        #expect(found("王one") == [])
        #expect(found("hhwo") == [])
        // One letter is not read as pinyin; nothing matches nothing.
        #expect(found("q") == [])
        #expect(found("   ") == [])
        #expect(found("。") == [])
    }

    @Test func aSearchTypedInChineseAlsoFindsTitlesThatOnlySoundTheSame() {
        let index = TitleIndex(items: works, tables: tables)
        func found(_ term: String) -> [String] { names(index, term) }
        // 路 and 鲁 are both read lu.
        #expect(found("鲁鲁修") == ["反叛的鲁路修"])
        #expect(found("卢录秀") == ["反叛的鲁路修"])
        #expect(found("反判的鲁路修") == ["反叛的鲁路修"])
        #expect(found("近击") == ["进击的巨人", "进击的巨人 剧场版 前篇"])
        #expect(found("长按") == ["长安三万里", "長安十二時辰"])
        // Any reading of a character with several: 行 is hang as well as xing.
        #expect(found("行海王") == ["航海王"])
        // Letters and digits stay as typed.
        #expect(found("re从领开始") == ["Re:从零开始的异世界生活"])
        #expect(found("异闻路3") == ["女神异闻录3 剧场版"])
        // A different syllable is a different title; tones are not told apart.
        #expect(found("鲁路西") == [])
        #expect(found("鲁路羞") == ["反叛的鲁路修"])
        // One character alone is matched as written only.
        #expect(found("陆") == [])
        // Never from one title into the next.
        #expect(found("修巨") == [])
        // The characters as typed come first, then the fewest that differ.
        let mixed = movies(["a": "事件", "b": "时件", "c": "时间旅行", "d": "时间", "e": "失联"])
        #expect(ids(mixed, "时间") == ["d", "c", "b", "a"])
        // Words apart may each be matched by sound.
        #expect(found("鲁鲁修 反判") == ["反叛的鲁路修"])
    }

    @Test func resultsAreRankedByHowAndWhereTheyMatchAndCanBeLimitedToItemTypes() {
        let index = TitleIndex(items: works, tables: tables)
        // The whole title, then its start, then inside it; shorter titles first.
        #expect(names(index, "巨人") == ["巨人", "巨人收藏集", "进击的巨人", "进击的巨人 剧场版 前篇"])
        // The characters themselves before their pinyin.
        let mixed = movies(["a": "居人", "b": "Juren", "c": "机日"])
        #expect(ids(mixed, "juren") == ["b", "a"])
        #expect(ids(mixed, "jr") == ["a", "c"])
        // Whole syllables before a syllable still being typed, and that before initials.
        let typing = movies(["a": "云霄", "b": "芸汐传奇故事", "c": "云溪", "d": "月下"])
        #expect(ids(typing, "yunxi") == ["c", "b", "a"])
        #expect(ids(typing, "yx") == ["a", "c", "d", "b"])
        // A title before an original title.
        let both = TitleIndex(items: [work("a", "Movie", "甲", "森林"), work("b", "Movie", "森林")], tables: tables)
        #expect(ids(both, "森林") == ["b", "a"])
        #expect(names(index, "巨人", types: ["Movie"]) == ["巨人", "进击的巨人 剧场版 前篇"])
        #expect(names(index, "巨人", types: ["BoxSet", "Series"]) == ["巨人收藏集", "进击的巨人"])
        #expect(names(index, "巨人", types: ["Episode"]) == [])
        #expect(names(index, "巨人", limit: 2) == ["巨人", "巨人收藏集"])
        #expect(index.typeName(index.search("hhw")[0]) == "Series")
    }

    @Test func theListTakesAddedRenamedAndRemovedTitlesWithoutBeingReadAgain() throws {
        let index = TitleIndex(items: works, tables: tables)
        let next = index.merged([work("9", "Movie", "小人物"), work("20", "Series", "三体", "Three-Body")])
        #expect(next.count == works.count + 1)
        #expect(ids(next, "巨人") == ["14", "1", "2"])
        #expect(ids(next, "xiaorenwu") == ["9"])
        #expect(ids(next, "threebody") == ["20"])
        #expect(index.merged([]).titles == index.titles)
        let fewer = next.without(["1", "20"])
        #expect(fewer.count == works.count - 1)
        #expect(ids(fewer, "巨人") == ["14", "2"])
        #expect(ids(fewer, "santi") == [])
        #expect(fewer.without(["none"]).ids == fewer.ids)
        // A stored list whose parts disagree is refused, not searched.
        #expect(throws: TitleIndex.Failure.self) { try TitleIndex(ids: ["1", "2"], types: "11", text: "one\u{0}", tables: tables) }
        #expect(throws: TitleIndex.Failure.self) { try TitleIndex(ids: ["1"], types: "1", text: "one\u{0}two\u{0}", tables: tables) }
        // What is stored reads back as the same list.
        let stored = try TitleIndex(ids: next.ids, types: next.typeCodes, text: next.titles, tables: tables)
        #expect(ids(stored, "巨人") == ["14", "1", "2"])
        #expect(stored.typeName(stored.search("santi")[0]) == "Series")
    }

    /// What native/librarySearch.js answers for a made-up library, written by
    /// apple/tools/library_search_cases.cjs. LIBRARY_SEARCH_CASES names a
    /// larger file of the same kind for a one-off comparison.
    @Test func everySearchOfTheSharedCasesGivesWhatTheOtherClientsScriptGives() throws {
        struct Cases: Decodable {
            struct Case: Decodable { let term: String, types: [String]?, limit: Int, ids: [String], typed: Int }
            let tables: String, titles: [[String]], cases: [Case], folds: [[String]]
        }
        let file = ProcessInfo.processInfo.environment["LIBRARY_SEARCH_CASES"].map { URL(filePath: $0) }
            ?? Bundle.module.url(forResource: "library-search-cases", withExtension: "json", subdirectory: "Fixtures")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: try #require(file)))
        #expect(cases.tables == tables.version, "made with other tables: run apple/tools/library_search_cases.cjs again")
        for pair in cases.folds { #expect(tables.fold(pair[0]) == pair[1], "fold \(pair[0].debugDescription)") }
        let clock = ContinuousClock(), items = cases.titles.map { work($0[0], $0[1], $0[2], $0[3]) }
        var index = TitleIndex(items: [], tables: tables)
        let building = clock.measure { index = TitleIndex(items: items, tables: tables) }
        var wrong = 0
        let began = clock.now
        defer { print("library search cases: \(items.count) titles indexed in \(building), \(cases.cases.count) searches in \(clock.now - began)") }
        for one in cases.cases {
            let match = index.match(one.term, types: one.types, limit: one.limit)
            if match.positions.map({ index.ids[$0] }) != one.ids || match.typed != one.typed {
                wrong += 1
                if wrong <= 5 {
                    Issue.record("\(one.term.debugDescription) \(one.types ?? []) limit \(one.limit): \(match.positions.map { index.ids[$0] }) typed \(match.typed), expected \(one.ids) typed \(one.typed)")
                }
            }
        }
        #expect(wrong == 0, "\(wrong) of \(cases.cases.count) searches differ")
        #expect(cases.cases.count >= 300 && cases.cases.filter { !$0.ids.isEmpty }.count >= 200)
    }
}

/// A clock the tests move by hand, in milliseconds since 1970.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!.timeIntervalSince1970 * 1000
    var now: Double { lock.withLock { value } }
    func advance(minutes: Double) { lock.withLock { value += minutes * 60_000 } }
}

/// An Emby server as far as the search needs it: the item list, ids, types,
/// libraries, paging, changes since a date, and a search that matches a title
/// only from its start. The same server tests/test_library_search.js uses.
private actor FakeLibrary: LibraryTitleAPI {
    struct Work { var id, type, name, original: String; var saved = 0.0; var library: String }
    struct Offline: Error {}
    var all: [Work]
    let clock: Clock
    var titleCalls: [[String: String]] = [], itemCalls: [[String: String]] = []
    var fail = false, failIds = false, ignoresDates = false

    init(_ items: [TitleIndex.Item] = works, clock: Clock = Clock()) {
        all = items.map { Work(id: $0.id, type: $0.type, name: $0.name, original: $0.originalTitle, library: $0.type == "Series" ? "tv" : "movies") }
        self.clock = clock
    }
    func add(_ id: String, _ type: String, _ name: String, saved: Double = 0, library: String = "movies") {
        all.append(Work(id: id, type: type, name: name, original: "", saved: saved, library: library))
    }
    func rename(_ id: String, _ name: String, saved: Double) {
        let at = all.firstIndex { $0.id == id }!
        all[at].name = name; all[at].saved = saved
    }
    func remove(_ id: String) { all.removeAll { $0.id == id } }
    func set(fail: Bool? = nil, failIds: Bool? = nil, ignoresDates: Bool? = nil) {
        if let fail { self.fail = fail }
        if let failIds { self.failIds = failIds }
        if let ignoresDates { self.ignoresDates = ignoresDates }
    }
    func forgetCalls() { titleCalls = []; itemCalls = [] }

    private func run(_ query: [String: String]) -> (items: [Work], total: Int) {
        var list = all
        if let ids = query["Ids"], !ids.isEmpty { list = ids.split(separator: ",").compactMap { id in all.first { $0.id == id } } }
        if let types = query["IncludeItemTypes"], !types.isEmpty { list = list.filter { types.split(separator: ",").map(String.init).contains($0.type) } }
        if let parent = query["ParentId"] { list = list.filter { $0.library == parent } }
        if let term = query["SearchTerm"] { list = list.filter { $0.name.hasPrefix(term) } }
        if let since = query["MinDateLastSaved"], !ignoresDates {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let time = formatter.date(from: since)!.timeIntervalSince1970 * 1000
            list = list.filter { $0.saved >= time }
        }
        let total = list.count, rest = list.dropFirst(Int(query["StartIndex"] ?? "") ?? 0)
        return (Array(query["Limit"].map { rest.prefix(Int($0)!) } ?? rest), total)
    }
    func titles(query: [String: String]) async throws -> LibraryTitlePage {
        titleCalls.append(query)
        if fail { throw Offline() }
        let page = run(query)
        return LibraryTitlePage(items: page.items.map { work($0.id, $0.type, $0.name, $0.original) }, totalRecordCount: page.total,
                                date: Date(timeIntervalSince1970: clock.now / 1000))
    }
    func items(query: [String: String]) async throws -> EmbyItemPage {
        itemCalls.append(query)
        if fail || (failIds && query["Ids"] != nil) { throw Offline() }
        let page = run(query)
        return EmbyItemPage(items: try page.items.map { try JSONValue(any: ["Id": $0.id, "Type": $0.type, "Name": $0.name]) }, totalRecordCount: page.total)
    }
}

private func stamp(_ time: Double) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: Date(timeIntervalSince1970: time / 1000))
}
private func scratch() -> URL { FileManager.default.temporaryDirectory.appending(path: "library-titles-" + UUID().uuidString).appending(path: "titles.json") }
/// A list that has read all of the server's titles.
private func started(_ server: FakeLibrary, file: URL? = nil) async -> LibraryTitles {
    let clock = server.clock
    let list = LibraryTitles(api: server, tables: tables, file: file, now: { Date(timeIntervalSince1970: clock.now / 1000) })
    await list.load()
    await list.sync()
    return list
}
/// What Apple TV asks a library's poster wall for.
private func wall(_ library: String, _ types: String, _ term: String, start: Int = 0, limit: Int = 80, sort: String = "SortName") -> [String: String] {
    ["ParentId": library, "Recursive": "true", "IncludeItemTypes": types, "StartIndex": String(start), "Limit": String(limit),
     "SortBy": sort, "SortOrder": "Ascending", "EnableTotalRecordCount": "true", "Fields": "Overview", "EnableUserData": "true",
     "EnableImages": "true", "SearchTerm": term]
}
private func found(_ page: EmbyItemPage?) -> [String]? { page?.items.map { $0["Id"].string ?? "" } }

@Suite struct LibraryTitlesTests {
    @Test func theListIsReadOnceInPagesStoredAndThenOnlyAskedForChanges() async throws {
        let many = (0..<4500).map { work(String($0 + 1), $0 % 3 == 0 ? "Series" : "Movie", "片名\($0)") }
        let file = scratch()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let first = FakeLibrary(many)
        let list = await started(first, file: file)
        let pages = await first.titleCalls.filter { $0["Limit"] == "2000" }
        #expect(pages.map { $0["StartIndex"] } == ["0", "2000", "4000"])
        #expect(pages.allSatisfy { $0["Recursive"] == "true" && $0["IncludeItemTypes"] == "Movie,Series,BoxSet,Video" && $0["Fields"] == "OriginalTitle"
            && $0["EnableImages"] == "false" && $0["EnableUserData"] == "false" })
        #expect(await list.count == 4500)
        let synced = first.clock.now
        #expect(await list.checked == Date(timeIntervalSince1970: synced / 1000), "the server's clock dates the list")
        #expect(FileManager.default.fileExists(atPath: file.path))

        // The next start reads the stored list and is usable before any request.
        let clock = Clock()
        let second = FakeLibrary(many, clock: clock)
        clock.advance(minutes: 60)
        await second.add("9001", "Movie", "新片", saved: clock.now - 60_000)
        await second.rename("1", "改名", saved: clock.now - 30_000)
        let next = LibraryTitles(api: second, tables: tables, file: file, now: { Date(timeIntervalSince1970: clock.now / 1000) })
        await next.load()
        #expect(await next.count == 4500)
        #expect(await second.titleCalls.isEmpty)
        #expect(await next.sync())
        let calls = await second.titleCalls
        #expect(calls.count == 2, "the changes, then the count")
        // Ten minutes before the last check, by the server's clock.
        #expect(calls.first?["MinDateLastSaved"] == stamp(synced - 10 * 60_000))
        #expect(calls.last?["Limit"] == "0")
        #expect(await next.count == 4501)
        let index = try #require(await next.index)
        #expect(ids(index, "xinpian") == ["9001"])
        #expect(ids(index, "改名") == ["1"])
        // Checked a moment ago: a search does not ask again.
        #expect(await next.sync() == false)
        #expect(await second.titleCalls.count == 2)
        // What was stored holds the change.
        let third = LibraryTitles(api: second, tables: tables, file: file, now: { Date(timeIntervalSince1970: clock.now / 1000) })
        await third.load()
        #expect(await third.count == 4501)
    }

    @Test func aListTheServerHasOutgrownOrCannotBringUpToDateIsReadAgain() async throws {
        let server = FakeLibrary()
        let list = await started(server)
        await server.forgetCalls()
        // A title the change request missed.
        await server.add("50", "Movie", "漏掉的")
        #expect(await list.sync(force: true))
        #expect(await server.titleCalls.contains { $0["Limit"] == "2000" && $0["MinDateLastSaved"] == nil }, "read in full")
        #expect(await list.count == works.count + 1)

        // A server that ignores MinDateLastSaved is asked for its count, not for the whole list every time.
        let old = FakeLibrary()
        await old.set(ignoresDates: true)
        let plain = await started(old)
        #expect(await plain.asksForChanges == false)
        await old.forgetCalls()
        #expect(await plain.sync(force: true))
        #expect(await old.titleCalls.map { $0["Limit"] } == ["0"])
        await old.add("51", "Movie", "又一部")
        #expect(await plain.sync(force: true))
        #expect(await plain.count == works.count + 1)

        // A failed request leaves the list as it was and is tried again in five minutes.
        await server.set(fail: true)
        let before = await list.count
        #expect(await list.sync(force: true) == false)
        #expect(await list.count == before)
        await server.set(fail: false)
        server.clock.advance(minutes: 4)
        #expect(await list.sync() == false)
        server.clock.advance(minutes: 2)
        #expect(await list.sync())
    }

    // The expected lists below are what native/librarySearch.js returns for
    // the same requests against the same server.
    @Test func aSearchInALibraryShowsTheTitlesFoundHereThatBelongToIt() async throws {
        let server = FakeLibrary()
        let list = await started(server)
        await server.forgetCalls()
        #expect(found(await list.items(query: wall("movies", "Movie", "巨人"))) == ["9", "2"])
        let calls = await server.itemCalls
        // The library is the server's to know: a light request by ids says which titles are in it.
        #expect(calls.contains { $0["Ids"] == "9,2" && $0["ParentId"] == "movies" && $0["Fields"] == "" && $0["EnableImages"] == "false" && $0["SearchTerm"] == nil })
        // The titles shown come as the poster wall asked for them.
        #expect(calls.contains { $0["Ids"] == "9,2" && $0["Fields"] == "Overview" && $0["EnableUserData"] == "true" && $0["Limit"] == "2" && $0["SortBy"] == nil })
        // The server's own search is sent as before.
        #expect(calls.contains { $0 == wall("movies", "Movie", "巨人") })
        #expect(calls.count == 3)
        #expect(found(await list.items(query: wall("tv", "Series", "巨人"))) == ["1"])
        #expect(found(await list.items(query: wall("tv", "Series", "jjdjr"))) == ["1"])
        #expect(found(await list.items(query: wall("movies", "Movie", "juren"))) == ["9", "2"])
        #expect(found(await list.items(query: wall("movies", "Series,Movie,Video", "巨人"))) == ["9", "2"])
        #expect(await list.items(query: wall("movies", "Movie", "巨人")).flatMap(\.totalRecordCount) == 2)
        // Nothing found here: the caller asks the server as it always did.
        await server.forgetCalls()
        #expect(await list.items(query: wall("movies", "Movie", "没有这部")) == nil)
        #expect(await list.items(query: wall("movies", "MusicAlbum", "巨人")) == nil)
        #expect(await list.items(query: wall("empty", "Movie", "巨人")) == nil)
        // Not a search, a request by ids, or one for a count only.
        var other = wall("movies", "Movie", ""); other["SearchTerm"] = nil
        #expect(await list.items(query: other) == nil)
        other = wall("movies", "Movie", "巨人"); other["Ids"] = "9"
        #expect(await list.items(query: other) == nil)
        #expect(await list.items(query: wall("movies", "Movie", "巨人", limit: 0)) == nil)
        // A library is a filter: what it leaves out is not gone from the list.
        #expect(await list.count == works.count)
    }

    @Test func titlesTypedComeFirstThenTheServersOwnResultsThenThoseReachedByPinyinOrSoundOnEveryPage() async throws {
        func library() async -> (FakeLibrary, LibraryTitles) {
            let server = FakeLibrary(works + [work("40", "Movie", "剧人")])
            let list = await started(server)
            // Added on the server since the list was read: only the server's search knows them.
            for at in 0..<8 { await server.add(String(50 + at), "Movie", "巨人第\(at)集") }
            return (server, list)
        }
        var (server, list) = await library()
        var page = await list.items(query: wall("movies", "Movie", "巨人", limit: 4))
        #expect(found(page) == ["9", "2", "50", "51"])
        #expect(page?.totalRecordCount == 9)
        await server.forgetCalls()
        page = await list.items(query: wall("movies", "Movie", "巨人", start: 4, limit: 4))
        #expect(found(page) == ["52", "53", "54", "55"])
        // The server's results are read on as bare ids, a hundred at a time.
        #expect(await server.itemCalls.contains { $0["SearchTerm"] == "巨人" && $0["StartIndex"] == "4" && $0["Limit"] == "100" && $0["Fields"] == "" })
        #expect((page?.totalRecordCount ?? 0) > 8, "more to come")
        page = await list.items(query: wall("movies", "Movie", "巨人", start: 8, limit: 4))
        // 剧人 is read the same as 巨人; it waits for the server's results to end.
        #expect(found(page) == ["56", "57", "40"])
        #expect(page?.totalRecordCount == 11)
        #expect(found(await list.items(query: wall("movies", "Movie", "巨人", start: 12, limit: 4))) == [])

        (server, list) = await library()
        var shown: [[String]] = []
        for start in stride(from: 0, to: 15, by: 3) { shown.append(found(await list.items(query: wall("movies", "Movie", "巨人", start: start, limit: 3))) ?? ["none"]) }
        #expect(shown == [["9", "2", "50"], ["51", "52", "53"], ["54", "55", "56"], ["57", "40"], []])

        (server, list) = await library()
        page = await list.items(query: wall("movies", "Movie", "巨人"))
        #expect(found(page) == ["9", "2", "50", "51", "52", "53", "54", "55", "56", "57", "40"])
        #expect(page?.totalRecordCount == 11)
        #expect(found(await list.items(query: wall("movies", "Movie", "巨人", start: 80))) == [])

        // Until the server's results are all read, the count says there is more than is shown.
        (server, list) = await library()
        page = await list.items(query: wall("movies", "Movie", "巨人", limit: 2))
        #expect(found(page) == ["9", "2"])
        #expect((page?.totalRecordCount ?? 0) > 2)
        page = await list.items(query: wall("movies", "Movie", "巨人", start: 2, limit: 2))
        #expect(found(page) == ["50", "51"])
        // Sorted another way, the server's own results are read again in that order.
        await server.forgetCalls()
        page = await list.items(query: wall("movies", "Movie", "巨人", limit: 4, sort: "CommunityRating"))
        #expect(found(page) == ["9", "2", "50", "51"])
        #expect(await server.itemCalls.contains { $0["SearchTerm"] == "巨人" && $0["SortBy"] == "CommunityRating" && $0["StartIndex"] == "0" })
    }

    // Apple TV has no search of the whole server yet; the list answers one
    // the way the other clients' search page is answered, with the same results.
    @Test func aSearchOfTheWholeServerShowsTheTitlesFoundFirstAndForgetsThoseTheServerNoLongerHas() async throws {
        func top(_ term: String, start: Int? = nil, limit: Int = 16, types: String? = nil) -> [String: String] {
            var query = ["SearchTerm": term, "Recursive": "true", "Limit": String(limit), "EnableTotalRecordCount": "false",
                         "Fields": "BasicSyncInfo", "GroupProgramsBySeries": "true"]
            query["StartIndex"] = start.map(String.init); query["IncludeItemTypes"] = types
            return query
        }
        let server = FakeLibrary(works + [work("30", "Episode", "巨人来袭"), work("31", "Episode", "巨人之战")])
        let list = await started(server)
        #expect(await list.count == works.count, "episodes are not in the list")
        await server.forgetCalls()
        let page = await list.items(query: top("巨人"))
        // As typed (9, 14, 1, 2), then the episodes only the server finds.
        #expect(found(page) == ["9", "14", "1", "2", "30", "31"])
        let calls = await server.itemCalls
        #expect(calls.count == 2, "beside the server's own search, one request: nothing to check first")
        #expect(calls.contains { $0["Ids"] == "9,14,1,2" && $0["SearchTerm"] == nil && $0["Fields"] == "BasicSyncInfo" && $0["Limit"] == "4" })
        #expect(found(await list.items(query: top("jjdjr"))) == ["1", "2"])
        #expect(found(await list.items(query: top("巨人", limit: 5))) == ["9", "14", "1", "2", "30"])
        #expect(found(await list.items(query: top("巨人", limit: 3))) == ["9", "14", "1"])
        #expect(found(await list.items(query: top("巨人", types: "Movie"))) == ["9", "2"])
        #expect(await list.items(query: top("巨人", types: "Episode")) == nil, "a kind the list does not hold is the server's alone")
        // Later pages continue the same order.
        #expect(found(await list.items(query: top("巨人", start: 2, limit: 2))) == ["1", "2"])
        #expect(found(await list.items(query: top("巨人", start: 4, limit: 2))) == ["30", "31"])
        #expect(found(await list.items(query: top("巨人", start: 6, limit: 2))) == [])
        // A title the server no longer has leaves the list.
        await server.remove("14")
        // The page it was meant for is a title short; the next search fills it.
        #expect(found(await list.items(query: top("巨人", limit: 4))) == ["9", "1", "2"])
        #expect(await list.count == works.count - 1)
        #expect(found(await list.items(query: top("巨人", limit: 4))) == ["9", "1", "2", "30"])
    }

    @Test func whenARequestForTheTitlesFoundFailsTheCallerAsksTheServerAsBefore() async throws {
        let server = FakeLibrary()
        let list = await started(server)
        await server.set(failIds: true)
        #expect(await list.items(query: wall("movies", "Movie", "巨人")) == nil)
        await server.set(fail: true, failIds: false)
        #expect(await list.items(query: wall("tv", "Series", "jjdjr")) == nil)
        // Before the list has been read there is nothing to add.
        let empty = LibraryTitles(api: FakeLibrary(), tables: tables, file: nil)
        #expect(await empty.items(query: wall("movies", "Movie", "巨人")) == nil)
    }

    @Test func signingOutRemovesTheStoredList() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "library-titles-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = EmbySession(serverURL: "https://emby.test/", userID: "user1", accessToken: "token", deviceID: "device", serverKind: .emby)
        let other = EmbySession(serverURL: "https://emby.test/", userID: "user2", accessToken: "token", deviceID: "device", serverKind: .emby)
        let file = LibraryTitles.file(root: root, session: session)
        #expect(file != LibraryTitles.file(root: root, session: other), "one list for each user of each server")
        #expect(file.deletingLastPathComponent().lastPathComponent.count == 64)
        let list = await started(FakeLibrary(), file: file)
        _ = await started(FakeLibrary(), file: LibraryTitles.file(root: root, session: other))
        #expect(FileManager.default.fileExists(atPath: file.path))
        await list.close(remove: true)
        #expect(!FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
        #expect(await list.count == nil)
        #expect(await list.sync(force: true) == false, "nothing is read again after signing out")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: LibraryTitles.file(root: root, session: other).path), "another user's list stays")
        LibraryTitles.remove(root: root, session: other)
        #expect(!FileManager.default.fileExists(atPath: LibraryTitles.file(root: root, session: other).path))
    }
}
