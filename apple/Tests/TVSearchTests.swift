import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// 搜索 of the whole server: rows by kind, one search at a time, and the searches before.
@MainActor final class TVSearchTests: XCTestCase {
    private actor Server {
        struct Ask: Equatable { let term: String, types: String, start: Int }
        var asks: [Ask] = [], works: [String: [JSONValue]] = [:], episodes: [JSONValue] = [], failing = false, held: Set<String> = [], episodesHeld = false
        func give(_ term: String, _ items: [JSONValue]) { works[term] = items }
        func give(episodes: [JSONValue]) { self.episodes = episodes }
        func fail(_ on: Bool) { failing = on }
        func hold(_ term: String, _ on: Bool) { if on { held.insert(term) } else { held.remove(term) } }
        func holdEpisodes(_ on: Bool) { episodesHeld = on }
        func read(_ term: String, _ types: String, _ start: Int, _ limit: Int) async throws -> EmbyItemPage {
            asks.append(Ask(term: term, types: types, start: start))
            let episode = types == "Episode"
            while held.contains(term) || (episode && episodesHeld) { try await Task.sleep(for: .milliseconds(5)) }
            if failing { throw URLError(.notConnectedToInternet) }
            let all = episode ? episodes : works[term] ?? []
            return EmbyItemPage(items: Array(all.dropFirst(start).prefix(limit)), totalRecordCount: all.count)
        }
    }
    private func item(_ id: String, _ type: String) -> JSONValue { .object(["Id": .string(id), "Name": .string(id), "Type": .string(type), "UserData": .object(["Played": .bool(false)])]) }
    private var kept: [String] = []
    private func make(_ server: Server, recent: [String] = []) -> TVSearch { TVSearch(recent: recent, keep: { [weak self] in self?.kept = $0 }) { try await server.read($0, $1, $2, $3) } }
    private func until(_ message: String = "Expected state never arrived", _ condition: () async -> Bool) async throws {
        for _ in 0..<300 { if await condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        XCTFail(message)
    }

    func testEveryKindHasARowAndTypingAsksOnce() async throws {
        let server = Server(), search = make(server)
        await server.give("星海", [item("f", "Movie"), item("s", "Series"), item("b", "BoxSet"), item("v", "MusicVideo"), item("x", "Person"), item("f", "Movie")])
        await server.give(episodes: [item("e", "Episode")])
        search.text = "星"; search.text = "星海"
        try await until { search.rows.count == 5 && !search.asking }
        XCTAssertEqual(search.rows.map(\.kind), [.series, .movie, .set, .video, .episode])
        XCTAssertEqual(search.rows[1].items.count, 1, "A work that comes twice shows once")
        let asks = await server.asks
        XCTAssertEqual(Set(asks.map(\.term)), ["星海"], "Letters on the way are not asked for")
        XCTAssertEqual(asks.count, 2)
        XCTAssertFalse(search.wantsResults, "The viewer is still typing")
        search.change { var object = $0.object!; object["UserData"] = .object(["Played": .bool(true)]); return .object(object) }
        XCTAssertEqual(search.rows[0].items[0]["UserData"]["Played"].bool, true)
        search.text = "  "
        XCTAssertTrue(search.rows.isEmpty && search.term.isEmpty)
    }

    /// Before the list of titles is there only the server's own search answers; what the list adds comes by itself.
    func testWhatTheListOfTitlesFindsComesOnceTheListIsThere() async throws {
        let server = Server()
        let search = TVSearch(recent: [], preparing: true, keep: { _ in }) { try await server.read($0, $1, $2, $3) }
        search.text = "xinghai"; search.submit()
        try await until { search.term == "xinghai" && !search.asking }
        XCTAssertTrue(search.rows.isEmpty && search.preparing)
        await server.give("xinghai", [item("星海", "Series")])
        search.titlesCame()
        try await until { search.rows.count == 1 }
        XCTAssertFalse(search.preparing)
        search.titlesCame(); try await Task.sleep(for: .milliseconds(40))
        let asks = await server.asks.filter { $0.types != "Episode" }
        XCTAssertEqual(asks.count, 2, "Once more and not again")

        // It comes while a search is under way: that one is completed.
        let other = TVSearch(recent: [], preparing: true, keep: { _ in }) { try await server.read($0, $1, $2, $3) }
        await server.holdEpisodes(true)
        other.text = "lvtu"; other.submit()
        try await until { other.term == "lvtu" }
        await server.give("lvtu", [item("旅途", "Movie")])
        other.titlesCame(); XCTAssertTrue(other.rows.isEmpty)
        await server.holdEpisodes(false)
        try await until { other.rows.count == 1 && !other.asking }
    }

    func testAnOlderAnswerNeverReplacesTheNewer() async throws {
        let server = Server(), search = make(server)
        await server.give("old", [item("old", "Movie")]); await server.give("new", [item("new", "Movie")]); await server.hold("old", true)
        search.text = "old"; search.submit()
        try await until { await !server.asks.isEmpty }
        search.text = "new"; search.submit()
        try await until { search.term == "new" && !search.asking }
        await server.hold("old", false)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(search.rows.first?.items.first?["Id"].string, "new")
        XCTAssertEqual(kept, ["new", "old"])
    }

    func testTheTextThatIsInTheFieldAgainKeepsItsRows() async throws {
        let server = Server(), search = make(server)
        await server.give("a", [item("a", "Movie")]); await server.give("ab", [item("ab", "Movie")]); await server.give(episodes: [item("e", "Episode")])
        search.text = "a"; search.submit()
        try await until { search.rows.count == 2 && !search.asking }
        await server.hold("ab", true)
        search.text = "ab"
        try await until { await server.asks.contains { $0.term == "ab" } }
        search.text = "a"
        XCTAssertFalse(search.asking)
        await server.hold("ab", false)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(search.term, "a")
        XCTAssertEqual(search.rows.first?.items.first?["Id"].string, "a")
        // What was not all there yet is asked for again.
        await server.holdEpisodes(true); await server.give("c", [item("c", "Movie")])
        search.text = "c"; search.submit()
        try await until { search.term == "c" && search.asking }
        search.text = "cd"; search.text = "c"; search.submit()
        await server.holdEpisodes(false)
        try await until { search.rows.map(\.kind) == [.movie, .episode] && !search.asking }
        XCTAssertEqual(search.term, "c")
    }

    func testSlowEpisodesComeAfterTheWorksAndAFailureCanBeTriedAgain() async throws {
        let server = Server(), search = make(server)
        await server.give("a", [item("f", "Movie")]); await server.give(episodes: [item("e", "Episode")]); await server.holdEpisodes(true)
        search.text = "a"; search.submit()
        try await until("The works do not wait") { search.rows.map(\.kind) == [.movie] }
        await server.holdEpisodes(false)
        try await until { search.rows.map(\.kind) == [.movie, .episode] }
        await server.fail(true)
        search.text = "b"; search.submit()
        try await until { search.problem != nil }
        XCTAssertTrue(search.rows.isEmpty)
        await server.fail(false); await server.give("b", [item("g", "Series")])
        search.again()
        try await until { search.problem == nil && search.rows.first?.kind == .series }
    }

    func testALongRowIsReadOn() async throws {
        let server = Server(), search = make(server)
        await server.give("a", (0..<150).map { item("f\($0)", "Movie") })
        search.text = "a"; search.submit()
        try await until { search.rows.first?.items.count == 100 && !search.asking }
        search.readMore(.movie); search.readMore(.movie)
        try await until { search.rows.first?.items.count == 150 }
        search.readMore(.movie)
        let starts = await server.asks.filter { $0.types != "Episode" }.map(\.start)
        XCTAssertEqual(starts, [0, 100], "Asked for once, and no more at the end")
    }

    func testTheSearchesBeforeAreKeptNewestFirst() async throws {
        let server = Server(), search = make(server, recent: (1...8).map { "t\($0)" })
        search.pick("t3")
        XCTAssertEqual(search.recent.first, "t3"); XCTAssertEqual(search.recent.count, 8)
        XCTAssertTrue(search.wantsResults)
        search.text = "neu"; search.submit()
        XCTAssertEqual(Array(search.recent.prefix(2)), ["neu", "t3"]); XCTAssertEqual(search.recent.count, 8)
        search.remember(nil)
        XCTAssertEqual(kept, []); XCTAssertEqual(search.recent, [])
    }

    func testTheModelOpensASearchAndComesBackToIt() async throws {
        let model = TVAppModel(fixtureMode: true)
        await model.start()
        await model.openSearch()
        let search = try XCTUnwrap(model.search)
        XCTAssertEqual(model.focusTarget, "tv.search.field"); XCTAssertNil(model.currentWall)
        search.text = "星海"; search.submit()
        try await until { search.rows.contains { $0.kind == .series } && !search.asking }
        let show = try XCTUnwrap(search.rows.first?.items.first)
        await model.open(show)
        XCTAssertEqual(model.pages.count, 2)
        await model.mark(show, favorite: true)
        XCTAssertEqual(search.rows.first?.items.first?["UserData"]["IsFavorite"].bool, true)
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.item." + TVMedia.id(show)); XCTAssertNotNil(model.search)
        model.goBack()
        XCTAssertNil(model.search); XCTAssertEqual(model.focusTarget, "tv.search"); XCTAssertTrue(model.pages.isEmpty)
    }
}
