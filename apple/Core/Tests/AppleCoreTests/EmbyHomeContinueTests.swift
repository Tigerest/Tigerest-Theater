import Foundation
import Testing
@testable import AppleCore

// The home's summary entry: Continue Watching by default, Favorites by choice.
// These are the cases of tests/test_home_continue.js, which the shared home
// script passes on the other platforms; the answers must be the same here.

private struct ContinueFixtureAPI: EmbyHomeAPI {
    let response: @Sendable (Bool, [String: String]) throws -> EmbyItemPage
    func items(query: [String: String]) async throws -> EmbyItemPage { try response(false, query) }
    func resumableItems(query: [String: String]) async throws -> EmbyItemPage { try response(true, query) }
}

private final class ContinueCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [(resume: Bool, query: [String: String])] = []
    func add(_ resume: Bool, _ query: [String: String]) { lock.withLock { list.append((resume, query)) } }
    var all: [(resume: Bool, query: [String: String])] { lock.withLock { list } }
    /// The list requests: everything but the lookups of series by id.
    var lists: [[String: String]] { all.map(\.query).filter { $0["Ids"] == nil } }
}

/// A server answering playback history, recent additions and series lookups
/// separately, as Emby does. `library` names the one library whose lists it
/// answers when asked by parent; asked for a single series it has nothing.
private func continueServer(resume: [JSONValue] = [], history: [JSONValue] = [], recent: [JSONValue] = [], library: String? = nil,
                            lookupFails: Bool = false, calls: ContinueCalls = ContinueCalls(),
                            series: @escaping @Sendable (String) -> [String: JSONValue] = { _ in [:] }) -> ContinueFixtureAPI {
    ContinueFixtureAPI { resumable, query in
        calls.add(resumable, query)
        func slice(_ items: [JSONValue]) -> EmbyItemPage {
            let start = Int(query["StartIndex"] ?? "") ?? 0, limit = Int(query["Limit"] ?? "") ?? items.count
            return .init(items: Array(items.dropFirst(start).prefix(limit)), totalRecordCount: items.count)
        }
        if resumable { return slice(resume) }
        if let ids = query["Ids"] {
            if lookupFails { throw URLError(.badServerResponse) }
            return .init(items: ids.split(separator: ",").map { part in
                var object: [String: JSONValue] = ["Id": .string(String(part)), "Type": .string("Series"), "Name": .string("Series " + part),
                                                   "UserData": .object(["Played": .bool(false)])]
                object.merge(series(String(part))) { _, new in new }
                return .object(object)
            })
        }
        if let parent = query["ParentId"], parent != library { return .init(items: []) }
        return slice(query["IsPlayed"] == "true" ? history : recent)
    }
}

private func watchItem(_ id: String, series: String? = nil, added: String = "2026-01-01", played: Bool? = nil, midway: Bool = false,
                       last: String? = nil, extra: [String: JSONValue] = [:]) -> JSONValue {
    var object: [String: JSONValue] = ["Id": .string(id), "Type": .string(series == nil ? "Movie" : "Episode"), "DateCreated": .string(added)]
    if let series { object["SeriesId"] = .string(series); object["SeriesName"] = .string(series) } else { object["Name"] = .string(id) }
    var user: [String: JSONValue] = [:]
    if let played { user["Played"] = .bool(played) }
    if midway { user["PlaybackPositionTicks"] = .number(100) }
    if let last { user["LastPlayedDate"] = .string(last) }
    object["UserData"] = .object(user)
    object.merge(extra) { _, new in new }
    return .object(object)
}
private func paused(_ id: String, _ date: String, _ extra: [String: JSONValue] = [:]) -> JSONValue { watchItem(id, midway: true, last: date, extra: extra) }
private func seen(_ id: String, _ date: String) -> JSONValue { watchItem(id, played: true, last: date) }
private func stopped(_ id: String, _ series: String, _ date: String) -> JSONValue { watchItem(id, series: series, midway: true, last: date) }
private func played(_ id: String, _ series: String, _ date: String) -> JSONValue { watchItem(id, series: series, played: true, last: date) }
private func added(_ id: String, _ series: String, _ date: String) -> JSONValue { watchItem(id, series: series, added: date, played: false) }
private let neverPlayed: JSONValue = .object(["Id": .string("film-new"), "Type": .string("Movie"), "Name": .string("never played"), "DateCreated": .string("2026-10-12"),
                                               "CommunityRating": .number(9.9), "UserData": .object(["Played": .bool(false)])])
private let continueEntry = EmbyHomeData.continueWatching

@Suite struct EmbyHomeContinueTests {
    @Test func theHomeEndsWithContinueWatchingUnlessTheViewerChoseFavorites() {
        let views: [JSONValue] = [.object(["Id": .string("tv"), "Name": .string("TV"), "CollectionType": .string("tvshows")]),
                                  .object(["Id": .string("films"), "Name": .string("Films"), "CollectionType": .string("movies")])]
        func last(_ setting: String?) -> JSONValue? {
            let libraries = EmbyHomeData.libraries(views, serverID: "server", summary: EmbyHomeSummary(setting: setting))
            #expect(libraries.dropLast().map { $0["Id"].string } == ["tv", "films"])
            return libraries.last
        }
        let expected: JSONValue = .object(["Id": .string("tigerest-continue"), "Name": .string("继续观看"), "kind": .string("continue")])
        #expect(last(nil) == expected)
        #expect(last("continue") == expected)
        #expect(last("favorites") == .object(["Id": .string("tigerest-favorites"), "Name": .string("收藏"), "kind": .string("favorites")]))
        #expect(last("something else") == expected, "an unknown value falls back to the default")
        #expect(EmbyHomeData.libraries(views, serverID: "server").last == expected, "and so does a caller that names none")
        #expect(EmbyHomeData.summary(expected) == .continue)
        #expect(EmbyHomeData.summary(views[0]) == nil)
    }

    @Test func continueWatchingGathersTheWorksWatchedInPartFromEveryLibraryNewestPlayFirst() async throws {
        let calls = ContinueCalls()
        let api = continueServer(resume: [paused("film-midway", "2026-10-05"), stopped("a-3", "show-a", "2026-10-10")],
                                 history: [played("b-1", "show-b", "2026-10-08"), played("c-12", "show-c", "2026-10-09"), seen("film-done", "2026-10-11")],
                                 recent: [neverPlayed], calls: calls) { $0 == "show-c" ? ["UserData": .object(["Played": .bool(true)])] : [:] }
        let cards = try await EmbyHomeData(api: api).load(library: continueEntry)
        #expect(cards.map(\.id) == ["show-a", "show-b", "film-midway"], "a finished series, a finished film and a work never played stay out")
        #expect(cards.first?.item["Type"].string == "Series")
        #expect(cards.first?.resumeItem?["Id"].string == "a-3")
        #expect(cards.last?.resumeItem?["Id"].string == "film-midway")
        let lists = calls.lists
        #expect(lists.count >= 3)
        #expect(lists.allSatisfy { $0["ParentId"] == nil && $0["Recursive"] == "true" }, "every list is read across the libraries")
        #expect(lists.allSatisfy { $0["IncludeItemTypes"] == "Episode,Movie,Video" }, "only what can be watched part of the way")
        #expect(lists.allSatisfy { $0["IsFavorite"] == nil })
    }

    @Test func anUnwatchedEpisodeThatArrivedAfterTheLastPlayBringsItsSeriesToTheFront() async throws {
        let api = continueServer(resume: [paused("film-midway", "2026-10-05")], history: [played("d-1", "show-d", "2026-09-01")], recent: [added("d-2", "show-d", "2026-10-12")])
        let cards = try await EmbyHomeData(api: api).load(library: continueEntry)
        #expect(cards.map(\.id) == ["show-d", "film-midway"])
        #expect(cards.first?.newEpisode?["Id"].string == "d-2")
    }

    @Test func anotherDisplayOrderSortsTheSameWorksAndAddsNone() async throws {
        let api = continueServer(resume: [paused("film-midway", "2026-10-05", ["CommunityRating": .number(6.5), "PremiereDate": .string("2020-05-01")]), stopped("a-3", "show-a", "2026-10-10")],
                                 history: [played("b-1", "show-b", "2026-10-08"), seen("film-done", "2026-10-11")], recent: [neverPlayed]) {
            $0 == "show-a" ? ["CommunityRating": .number(7.2), "PremiereDate": .string("2026-10-01")] : ["CommunityRating": .number(8.8), "PremiereDate": .string("2019-01-01")]
        }
        #expect(try await EmbyHomeData(api: api).load(library: continueEntry, order: .rating).map(\.id) == ["show-b", "show-a", "film-midway"])
        #expect(try await EmbyHomeData(api: api).load(library: continueEntry, order: .release).map(\.id) == ["show-a", "film-midway", "show-b"])
        #expect(try await EmbyHomeData(api: api).load(library: continueEntry, order: .recent).map(\.id).sorted() == ["film-midway", "show-a", "show-b"])
    }

    @Test func readingGoesOnPastFinishedShowsUntilTheRowHasItsWorksOrTheHistoryEnds() async throws {
        let start = try #require(ISO8601DateFormatter().date(from: "2026-10-01T00:00:00Z"))
        let finished = (0..<100).map { played("f-\($0)", "done-\($0)", ISO8601DateFormatter().string(from: start.addingTimeInterval(-3600 * Double($0)))) }
        let state: @Sendable (String) -> [String: JSONValue] = { ["UserData": .object(["Played": .bool($0.hasPrefix("done-"))])] }
        let calls = ContinueCalls()
        let api = continueServer(history: finished + [played("g-1", "show-g", "2026-08-01"), played("h-1", "show-h", "2026-07-01")], calls: calls, series: state)
        #expect(try await EmbyHomeData(api: api).load(library: continueEntry).map(\.id) == ["show-g", "show-h"])
        #expect(calls.lists.contains { $0["IsPlayed"] == "true" && $0["StartIndex"] == "100" }, "a first page of finished shows does not end the search")
        // A library row may stop there: finished works belong in it.
        let library = ContinueCalls()
        let other = continueServer(history: finished + [played("g-1", "show-g", "2026-08-01")], library: "tv", calls: library, series: state)
        let row = try await EmbyHomeData(api: other).load(library: .object(["Id": .string("tv"), "CollectionType": .string("tvshows")]))
        #expect(row.count == 24)
        #expect(!library.lists.contains { $0["IsPlayed"] == "true" && $0["StartIndex"] == "100" })
    }

    @Test func aSeriesWhoseOwnStateCannotBeReadIsKeptAndAnEmptyAccountGetsAnEmptyRow() async throws {
        let api = continueServer(history: [played("x-1", "show-x", "2026-10-01")], lookupFails: true)
        #expect(try await EmbyHomeData(api: api).load(library: continueEntry).map(\.id) == ["show-x"])
        #expect(try await EmbyHomeData(api: continueServer()).load(library: continueEntry).isEmpty)
    }

    @Test func continueWatchingBorrowsTheFavoritesPictureAndFavoritesStillReadTheirOwnWay() async throws {
        #expect(EmbyHomeData.libraryArtwork(continueEntry) == "favorites")
        let calls = ContinueCalls()
        _ = try await EmbyHomeData(api: continueServer(calls: calls)).load(library: EmbyHomeData.favorites)
        #expect(calls.lists.contains { $0["IsFavorite"] == "true" })
        #expect(calls.lists.allSatisfy { $0["ParentId"] == nil })
    }
}
