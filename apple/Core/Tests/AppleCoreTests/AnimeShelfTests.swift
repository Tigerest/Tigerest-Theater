import Foundation
import Testing
@testable import AppleCore

/// A clock the test moves.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock(); private var value: Date
    init(_ text: String) { value = ISO8601DateFormatter().date(from: text)! }
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

/// An invented Emby: it answers the reader's queries from a list of items the test edits.
private final class FakeEmby: AnimeLibraryAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: [String: Any]] = [:]
    private var sent: [[String: String]] = []
    private let clock: TestClock
    /// A server that ignores MinDateLastSaved, or MinDateLastSavedForUser.
    var ignoresChanges = false, ignoresUserChanges = false
    /// failingEpisodes: the works are listed, the long list of every episode breaks off.
    var failing = false, failingEpisodes = false
    init(_ clock: TestClock) { self.clock = clock }

    var queries: [[String: String]] { lock.withLock { sent } }
    func forgetQueries() { lock.withLock { sent = [] } }
    private func stamp(_ date: Date) -> String { AnimeLibraryReader.stamp(date) }

    /// Adds or replaces an item, saved now.
    func put(_ item: [String: Any]) {
        var item = item
        item["_saved"] = stamp(clock.now)
        lock.withLock { items[item["Id"] as! String] = item }
    }
    func remove(_ id: String) { lock.withLock { items[id] = nil } }
    /// The user watched it (or took that back), now.
    func watch(_ id: String, _ played: Bool = true, tellsTheServer: Bool = true) {
        lock.withLock {
            guard var item = items[id] else { return }
            item["UserData"] = ["Played": played, "LastPlayedDate": played ? stamp(clock.now) : NSNull()] as [String: Any]
            if tellsTheServer { item["_userSaved"] = stamp(clock.now) }
            items[id] = item
        }
    }

    func series(_ id: String, _ name: String, tmdb: String) {
        put(["Id": id, "Type": "Series", "Name": name, "SortName": name, "ProductionYear": 2026, "PremiereDate": "2026-10-07T00:00:00.0000000Z",
             "ProviderIds": ["Tmdb": tmdb], "DateCreated": "2026-10-07T10:00:00.0000000Z", "ImageTags": ["Primary": "p" + id], "UserData": ["IsFavorite": false, "Played": false]])
    }
    func season(_ id: String, of series: String, _ number: Int) {
        put(["Id": id, "Type": "Season", "SeriesId": series, "IndexNumber": number, "PremiereDate": "2026-10-07T00:00:00.0000000Z"])
    }
    func episode(_ id: String, of series: String, season: String, _ number: Int, aired: String, played: Bool = false) {
        put(["Id": id, "Type": "Episode", "SeriesId": series, "SeasonId": season, "ParentIndexNumber": 1, "IndexNumber": number, "PremiereDate": aired + "T00:00:00.0000000Z",
             "DateCreated": aired + "T15:00:00.0000000Z", "UserData": ["Played": played, "LastPlayedDate": played ? aired + "T16:00:00.0000000Z" : NSNull()] as [String: Any]])
    }
    func movie(_ id: String, _ name: String, tmdb: String, played: Bool = false) {
        put(["Id": id, "Type": "Movie", "Name": name, "SortName": name, "ProductionYear": 2020, "PremiereDate": "2020-05-05T00:00:00.0000000Z", "ProviderIds": ["Tmdb": tmdb],
             "DateCreated": "2024-01-01T09:00:00.0000000Z", "RunTimeTicks": 60_000_000_000, "Genres": ["动画"], "UserData": ["Played": played, "IsFavorite": false]])
    }

    func entries<Entry: Decodable & Sendable>(_ type: Entry.Type, query: [String: String]) async throws -> EmbyEntryPage<Entry> {
        let (found, total): ([[String: Any]], Int?) = try lock.withLock {
            sent.append(query)
            if failing || failingEpisodes && query["IncludeItemTypes"] == "Episode" && query["MinPremiereDate"] == nil { throw EmbyClientError.invalidResponse }
            var list = items.values.sorted { ($0["Id"] as! String) < ($1["Id"] as! String) }
            if let ids = query["Ids"] {
                let wanted = Set(ids.split(separator: ",").map(String.init))
                list = list.filter { wanted.contains($0["Id"] as! String) }
            } else {
                let types = Set((query["IncludeItemTypes"] ?? "").split(separator: ",").map(String.init))
                list = list.filter { types.contains($0["Type"] as! String) }
            }
            if let since = query["MinPremiereDate"] { list = list.filter { ($0["PremiereDate"] as? String ?? "") >= since } }
            if let since = query["MinDateLastSaved"], !ignoresChanges { list = list.filter { ($0["_saved"] as? String ?? "") >= since } }
            if let since = query["MinDateLastSavedForUser"], !ignoresUserChanges { list = list.filter { ($0["_userSaved"] as? String ?? "") >= since } }
            if query["IsPlayed"] == "true" { list = list.filter { ($0["UserData"] as? [String: Any])?["Played"] as? Bool == true } }
            let total = query["EnableTotalRecordCount"] == "true" ? list.count : nil
            let start = Int(query["StartIndex"] ?? "") ?? 0, limit = Int(query["Limit"] ?? "") ?? 100
            return (Array(list.dropFirst(start).prefix(limit)), total)
        }
        let data = try JSONSerialization.data(withJSONObject: found)
        return EmbyEntryPage(items: try JSONDecoder().decode([Entry].self, from: data), totalRecordCount: total, date: clock.now)
    }
}

/// An invented backend, behind the client's own transport.
private final class ShelfBackendFixture: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest, Data) throws -> (Int, Data))?
    static func install(_ handler: @escaping @Sendable (URLRequest, Data) throws -> (Int, Data)) -> URLSession {
        lock.withLock { self.handler = handler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ShelfBackendFixture.self]
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable { let read = stream.read(&buffer, maxLength: buffer.count); if read <= 0 { break }; body.append(buffer, count: read) }
            }
            let (status, data) = try Self.lock.withLock { Self.handler }!(request, body)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock(); private var rows: [(path: String, body: JSONValue)] = []
    func add(_ request: URLRequest, _ body: Data) {
        let value = (try? JSONDecoder().decode(JSONValue.self, from: body)) ?? .null
        lock.withLock { rows.append((request.url!.path + (request.url!.query.map { "?" + $0 } ?? ""), value)) }
    }
    var all: [(path: String, body: JSONValue)] { lock.withLock { rows } }
}

private struct World {
    // The library was last touched a day before the wall first opens.
    let clock = TestClock("2026-12-08T12:40:00Z")
    let emby: FakeEmby
    let root = FileManager.default.temporaryDirectory.appending(path: "anime-shelf-" + UUID().uuidString)
    let session = EmbySession(serverURL: "https://emby.test/emby/", userID: "user1", accessToken: "private-token", deviceID: "tv-device", serverKind: .emby)
    var store: AnimeIndexStore { AnimeIndexStore(root: root, session: session) }
    let zone = TimeZone(identifier: "Asia/Shanghai")!

    init() {
        emby = FakeEmby(clock)
        // A show airing on Wednesdays, nine episodes in, seven watched; an older one never opened.
        emby.series("s1", "星海旅团", tmdb: "9001"); emby.season("a1", of: "s1", 1)
        for number in 1...9 {
            let day = AnimeDays.add("2026-10-07", (number - 1) * 7)
            emby.episode("e1-\(number)", of: "s1", season: "a1", number, aired: day, played: number <= 7)
        }
        emby.series("s2", "旧日回声", tmdb: "9002"); emby.season("a2", of: "s2", 1)
        for number in 1...3 { emby.episode("e2-\(number)", of: "s2", season: "a2", number, aired: AnimeDays.add("2024-01-05", (number - 1) * 7)) }
        emby.movie("m1", "风之城", tmdb: "9500", played: true); emby.movie("m2", "光物语", tmdb: "9501")
        clock.advance(86_400)
    }

    func shelf(_ type: String = "tvshows", backend: AnimeBackend? = nil) -> AnimeShelf {
        let clock = clock
        return AnimeShelf(view: .init(id: type == "tvshows" ? "lib1" : "lib2", name: "番剧", type: type), reader: AnimeLibraryReader(api: emby), store: store,
                          backend: backend, now: { clock.now }, zone: zone)!
    }
    func backend(_ asked: Asked, _ answer: @escaping @Sendable (String, JSONValue) throws -> [String: Any]) -> AnimeBackend {
        let transport = ShelfBackendFixture.install { request, body in
            asked.add(request, body)
            let value = (try? JSONDecoder().decode(JSONValue.self, from: body)) ?? .null
            return (200, try JSONSerialization.data(withJSONObject: ["data": try answer(request.url!.path, value)]))
        }
        let clock = clock
        return AnimeBackend(client: AnimeMetadataClient(embyAddress: session.serverURL, urlSession: transport, now: { clock.now }), store: store, now: { clock.now })
    }
    func record() -> AnimeShelfRecord? { store.read(AnimeShelfRecord.self, .library("lib1"))?.record }
}

/// The snapshots a shelf tells of, until one passes.
private func wait(_ shelf: AnimeShelf, _ passes: @escaping @Sendable (AnimeShelf.Snapshot) -> Bool) async -> AnimeShelf.Snapshot? {
    await withTaskGroup(of: AnimeShelf.Snapshot?.self) { group in
        group.addTask {
            for await snapshot in await shelf.updates() where passes(snapshot) { return snapshot }
            return nil
        }
        group.addTask { try? await Task.sleep(for: .seconds(5)); return nil }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

@Suite(.serialized) struct AnimeShelfTests {
    @Test func theFirstTimeAWallOpensBeforeEveryEpisodeIsRead() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        async let early = wait(shelf) { $0.index != nil }
        await shelf.start()
        // First what makes a wall: the shows, their seasons, and what aired in the last 120 days.
        let first = try #require(await early?.index)
        _ = first
        let queries = world.emby.queries
        #expect(Set(queries.prefix(3).map { $0["IncludeItemTypes"] ?? "" }) == ["Series", "Season", "Episode"])
        let recent = try #require(queries.prefix(3).first { $0["IncludeItemTypes"] == "Episode" })
        #expect(recent["MinPremiereDate"] == "2026-08-11T12:40:00.000Z")
        // Then every episode, whether the server reports changes, and its own counts.
        let later = Array(queries.dropFirst(3))
        #expect(later.first?["IncludeItemTypes"] == "Episode" && later.first?["MinPremiereDate"] == nil)
        #expect(later.contains { $0["MinDateLastSaved"] == "2027-12-09T12:40:00.000Z" && $0["Limit"] == "0" && $0["IncludeItemTypes"] == "Series,Season,Episode" })
        #expect(later.contains { $0["MinDateLastSavedForUser"] == "2027-12-09T12:40:00.000Z" && $0["IncludeItemTypes"] == "Episode" })

        let done = try #require(await wait(shelf) { $0.index?.complete == true })
        let index = try #require(done.index)
        #expect(!done.busy && done.error.isEmpty && index.cards.map(\.id) == ["s1", "s2"])
        #expect(index.cards[0].watched == 7 && index.cards[0].unwatched == 2 && index.cards[0].my.contains("following"))
        #expect(index.cards[1].count == 3 && index.cards[1].my == ["unseen"])

        let record = try #require(world.record())
        #expect(record.type == "tvshows" && record.series.count == 2 && record.seasons.count == 2 && record.episodes.count == 12)
        #expect(record.delta && record.userDelta && record.skew == [0, 0, 0] && record.synced == 1_796_820_000_000 && record.full == 1_796_820_000_000)
    }

    @Test func untilEveryEpisodeIsReadTheWallKnowsWhatAiredLately() async throws {
        // The index of the first lists: the old show has its season and no episodes yet, and nothing is said of what was watched.
        let world = World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let reader = AnimeLibraryReader(api: world.emby)
        var lists = AnimeLists(complete: false)
        lists.series = try await reader.items(library: "lib1", type: .series).items.map(AnimeRows.series)
        lists.seasons = try await reader.items(library: "lib1", type: .season).items.map(AnimeRows.season)
        lists.episodes = try await reader.items(library: "lib1", type: .episode, query: ["MinPremiereDate": "2026-08-11T12:40:00.000Z"]).items.map(AnimeRows.episode)
        let index = AnimeIndex(library: AnimeLibrary(id: "lib1", name: "番剧", type: "tvshows", lists: lists), works: nil, clock: AnimeClock(now: world.clock.now, zone: world.zone))
        #expect(!index.complete && index.cards.count == 2 && index.cards[0].airing && index.cards[1].seasons.count == 1 && index.cards[1].count == 0)
        #expect(index.cards.allSatisfy { $0.my.isEmpty && $0.next == nil })
    }

    @Test func afterwardsTheRecordOpensTheWallAndOnlyChangesAreRead() async throws {
        let world = World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let first = world.shelf()
        await first.start()
        #expect(world.record() != nil)

        // Two hours later: a new episode is in, and the user watched one on another device.
        world.clock.advance(2 * 3600)
        world.emby.episode("e1-10", of: "s1", season: "a1", 10, aired: "2026-12-09")
        world.emby.watch("e1-8")
        world.emby.forgetQueries()
        let shelf = world.shelf()
        await shelf.start()
        let queries = world.emby.queries
        // Nothing is read whole: every list asks for what changed, or for the user's state alone.
        #expect(!queries.contains { $0["Limit"] == "5000" && $0["MinDateLastSaved"] == nil && $0["Fields"] != "UserDataLastPlayedDate" })
        let changes = queries.filter { $0["MinDateLastSaved"] != nil }
        #expect(changes.map { $0["IncludeItemTypes"] } == ["Series", "Season", "Episode"] && changes.allSatisfy { $0["MinDateLastSaved"] == "2026-12-09T12:30:00.000Z" })
        #expect(queries.contains { $0["IncludeItemTypes"] == "Series" && $0["Fields"] == "UserDataLastPlayedDate" && $0["EnableImages"] == "false" })
        #expect(queries.contains { $0["MinDateLastSavedForUser"] == "2026-12-09T12:30:00.000Z" && $0["Fields"] == "UserDataLastPlayedDate" })
        // The count of watched episodes agrees, so the watched ones are not read whole.
        #expect(queries.contains { $0["IsPlayed"] == "true" && $0["Limit"] == "0" } && !queries.contains { $0["IsPlayed"] == "true" && $0["Limit"] == "5000" })

        let index = try #require(await wait(shelf) { $0.index?.cards.first?.count == 10 }?.index)
        #expect(index.complete && index.cards[0].watched == 8 && index.cards[0].unwatched == 2)
        let record = try #require(world.record())
        #expect(record.episodes.count == 13 && record.synced == 1_796_820_000_000 + 2 * 3_600_000 && record.full == 1_796_820_000_000)
    }

    @Test func whatWasWatchedWithoutTheServerSayingSoIsFoundByItsCount() async throws {
        let world = World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        await world.shelf().start()
        world.clock.advance(3600)
        // One more watched and one taken back, neither reported as changed for the user.
        world.emby.watch("e1-8", tellsTheServer: false); world.emby.watch("e1-9", tellsTheServer: false); world.emby.watch("e1-1", false, tellsTheServer: false)
        world.emby.forgetQueries()
        let shelf = world.shelf()
        await shelf.start()
        #expect(world.emby.queries.contains { $0["IsPlayed"] == "true" && $0["Limit"] == "5000" && $0["Fields"] == "UserDataLastPlayedDate" })
        let index = try #require(await wait(shelf) { $0.index?.cards.first?.watched == 8 }?.index)
        // Nothing is left to watch after the last one watched, so there is no next episode to offer.
        #expect(index.cards[0].unwatched == 1 && index.cards[0].next == nil)
    }

    @Test func aServerThatDoesNotReportChangesIsCheckedByItsCounts() async throws {
        let world = World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        world.emby.ignoresChanges = true; world.emby.ignoresUserChanges = true
        await world.shelf().start()
        var record = try #require(world.record())
        #expect(!record.delta && !record.userDelta)

        world.clock.advance(3600)
        world.emby.forgetQueries()
        let same = world.shelf()
        await same.start()
        // No list of changes is asked for; the user's state is read whole, and the counts agree.
        #expect(!world.emby.queries.contains { $0["MinDateLastSaved"] != nil || $0["MinDateLastSavedForUser"] != nil })
        #expect(world.emby.queries.contains { $0["IsPlayed"] == "true" && $0["Limit"] == "5000" })
        #expect(!world.emby.queries.contains { $0["IncludeItemTypes"] == "Episode" && $0["Fields"] == "PremiereDate,DateCreated,UserDataLastPlayedDate" })

        // An episode is gone: the counts no longer agree, and the library is read again.
        world.clock.advance(3600)
        world.emby.remove("e2-3")
        world.emby.forgetQueries()
        let shelf = world.shelf()
        await shelf.start()
        #expect(world.emby.queries.contains { $0["IncludeItemTypes"] == "Episode" && $0["Fields"] == "PremiereDate,DateCreated,UserDataLastPlayedDate" && $0["MinPremiereDate"] == nil })
        record = try #require(world.record())
        #expect(record.episodes.count == 11 && record.full == 1_796_820_000_000 + 2 * 3_600_000)
    }

    @Test func aLibraryIsReadInFullAgainAfterThirtyDays() async throws {
        let world = World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        await world.shelf().start()
        world.clock.advance(31 * 86_400)
        world.emby.forgetQueries()
        let shelf = world.shelf()
        await shelf.start()
        #expect(world.emby.queries.contains { $0["IncludeItemTypes"] == "Series" && $0["Limit"] == "5000" && $0["MinDateLastSaved"] == nil && $0["Fields"] != "UserDataLastPlayedDate" })
        // Not the first time: the wall keeps what it has until all of it is read, so nothing is asked by air date.
        #expect(!world.emby.queries.contains { $0["MinPremiereDate"] != nil })
        #expect(try #require(world.record()).full == 1_796_820_000_000 + 31 * 86_400_000)
    }

    @Test func twoChecksAreTwentySecondsApartUnlessForced() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        await shelf.start()
        #expect(await shelf.refresh() == false)
        world.emby.forgetQueries()
        world.clock.advance(5)
        #expect(await shelf.refresh() == false && world.emby.queries.isEmpty)
        world.clock.advance(20)
        world.emby.watch("e1-8")
        #expect(await shelf.refresh() == true && !world.emby.queries.isEmpty)
        #expect(await shelf.refresh(force: true) == false)
    }

    @Test func aFilmLibraryIsOneListAndItsMarks() async throws {
        let world = World(), shelf = world.shelf("movies")
        defer { try? FileManager.default.removeItem(at: world.root) }
        await shelf.start()
        #expect(world.emby.queries.first?["IncludeItemTypes"] == "Movie" && !world.emby.queries.contains { $0["MinDateLastSavedForUser"] != nil || $0["IncludeItemTypes"] == "Episode" })
        var index = try #require(await wait(shelf) { $0.index?.complete == true }?.index)
        #expect(index.cards.map(\.id) == ["m1", "m2"] && index.cards[0].my == ["done"] && index.cards[1].my == ["unseen"] && index.cards[0].minutes == 100)

        world.clock.advance(60)
        world.emby.watch("m2")
        #expect(await shelf.refresh() == true)
        index = try #require(await wait(shelf) { $0.index?.cards.last?.my == ["done"] }?.index)
        #expect(index.cards.count == 2)
    }

    @Test func aViewThatIsNoLibraryOfShowsOrFilmsHasNoShelf() {
        let world = World()
        #expect(AnimeShelf(view: .init(id: "lib3", name: "音乐", type: "music"), reader: AnimeLibraryReader(api: world.emby), store: nil, backend: nil) == nil)
    }

    @Test func aLibraryThatCannotBeReadSaysSoAndIsNotKept() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        world.emby.failing = true
        await shelf.start()
        let failed = try #require(await wait(shelf) { !$0.error.isEmpty })
        #expect(failed.index == nil && !failed.busy && world.record() == nil)
        // In words, never the name the code has for it.
        #expect(!failed.error.contains("httpStatus") && !failed.error.contains("unauthorized") && !failed.error.contains("invalidResponse"))
    }

    // Once the server answers again, the next look at the wall reads the library from the start,
    // instead of staying where the first read stopped.
    @Test func aFirstReadThatFailedIsReadAgainOnTheNextLook() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        world.emby.failing = true
        await shelf.start()
        _ = try #require(await wait(shelf) { !$0.error.isEmpty })
        world.emby.failing = false
        #expect(await shelf.refresh() == true)
        let read = try #require(await wait(shelf) { $0.index?.complete == true })
        #expect(read.error.isEmpty && read.index?.cards.count == 2 && world.record() != nil)
    }

    // The works were read and the episodes were not: it says so until they are, whatever builds the index again meanwhile.
    @Test func aReadingThatBrokeOffPartWayIsSaidUntilItIsWhole() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        world.emby.failingEpisodes = true
        await shelf.start()
        let part = try #require(await wait(shelf) { !$0.error.isEmpty })
        #expect(part.index?.complete == false && !part.busy)
        world.clock.advance(86400)
        #expect(await shelf.turned() == true)
        let turned = try #require(await wait(shelf) { $0.index?.complete == false })
        #expect(!turned.error.isEmpty)
        world.emby.failingEpisodes = false
        #expect(await shelf.refresh() == true)
        let read = try #require(await wait(shelf) { $0.index?.complete == true })
        #expect(read.error.isEmpty)
    }

    @Test func theEpisodeToPlayIsTheCopyNotWatchedYet() async throws {
        let world = World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        // The show is in a second folder too: another Series item the list does not show, with a copy of episode 8.
        world.emby.put(["Id": "h1", "Type": "Series", "Name": "星海旅团", "ProviderIds": ["Tmdb": "9001"]])
        world.emby.remove("h1")
        world.emby.season("b1", of: "h1", 1)
        world.emby.episode("x-8", of: "h1", season: "b1", 8, aired: "2026-11-25")
        world.emby.watch("e1-8")
        world.emby.put(["Id": "h1", "Type": "Hidden", "Name": "星海旅团", "ProviderIds": ["Tmdb": "9001"]])
        let shelf = world.shelf()
        await shelf.start()
        #expect(world.emby.queries.contains { $0["Ids"] == "h1" && $0["Fields"] == "ProviderIds" })
        let index = try #require(await wait(shelf) { $0.index?.complete == true }?.index)
        // One card, and the two copies of episode 8 count once, watched.
        #expect(index.cards.count == 2 && index.cards[0].count == 9 && index.cards[0].watched == 8)
        #expect(await shelf.episodeID(card: "s1", season: 1, number: 8) == "x-8")
        #expect(await shelf.episodeID(card: "s1", season: 1, number: 7) == "e1-7")
        #expect(await shelf.episodeID(card: "s1", season: 1, number: 9) == "e1-9")
        #expect(await shelf.episodeID(card: "s1", season: 2, number: 1) == nil)
        #expect(await shelf.episodeID(card: "s2", season: 1, number: 8) == nil)
    }

    @Test func theBackendIsAskedByTMDBIdAndSeasonAndItsAnswerKept() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let answer: @Sendable (String, JSONValue) throws -> [String: Any] = { _, _ in
            ["tv": ["9001": ["seasons": ["1": [["subject": "701", "episodes": [1, 12], "match": "high"]]]]],
             "subjects": ["701": ["name": "ほしうみ旅団", "nameCn": "星海旅团", "eps": 12, "score": 7.8, "votes": 900, "rank": 640, "tags": ["奇幻"], "studios": ["工房甲"],
                                  "broadcast": ["start": "2026-10-07T14:00:00Z", "period": "P7D"]]],
             "names": ["工房甲": ["Studio Kou"]]]
        }
        let backend = world.backend(asked, answer), shelf = world.shelf(backend: backend)
        await shelf.start()
        let index = try #require(await wait(shelf) { $0.index?.enriched == true && $0.index?.complete == true }?.index)
        #expect(index.cards[0].score == 7.8 && index.cards[0].seasons[0].expected == 12 && index.cards[0].studios == ["工房甲"] && !index.cards[1].matched)
        #expect(index.names == ["工房甲": ["Studio Kou"]])
        // Only TMDB ids and season numbers were sent, once, and nothing of the Emby session.
        let sent = asked.all
        #expect(sent.count == 1 && sent[0].path == "/community/v1/anime/works")
        #expect(sent[0].body == .object(["tv": .array([.object(["id": .string("9001"), "seasons": .array([.number(1)])]), .object(["id": .string("9002"), "seasons": .array([.number(1)])])]), "movie": .array([])]))
        let kept = try #require(world.store.read(AnimeWorksRecord.self, .metadata)?.record)
        #expect(kept.tv["9001"]?.asked == [1] && kept.tv["9001"]?.matches.first?.subject == "701" && kept.tv["9002"]?.matches == [] && kept.subjects["701"]?.eps == 12)

        // A later opening has the answer from the device. What is airing is asked about again after a day, the rest after a week.
        world.clock.advance(2 * 3600)
        let again = world.backend(asked, answer), second = world.shelf(backend: again)
        await second.start()
        #expect(await wait(second) { $0.index?.enriched == true }?.index?.cards[0].rank == 640)
        try await Task.sleep(for: .milliseconds(200))
        #expect(asked.all.count == 1)
        world.clock.advance(23 * 3600)
        #expect(await again.learn(index) == true)
        #expect(asked.all.count == 2 && asked.all[1].body["tv"].array?.count == 1 && asked.all[1].body["tv"].array?.first?["id"].string == "9001")
        world.clock.advance(7 * 86_400)
        #expect(await again.learn(index) == true && asked.all[2].body["tv"].array?.count == 2)
    }

    // Emby can hold a show twice, each series with seasons of its own: its TMDB id is asked about
    // once, for the seasons of both, and nothing is missing the next time (it was asked without end).
    @Test func aShowOnTwoCardsIsAskedAboutOnceForTheSeasonsOfBoth() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        world.emby.series("s4", "星海旅团 第二季", tmdb: "9001"); world.emby.season("a4", of: "s4", 2)
        world.emby.episode("e4-1", of: "s4", season: "a4", 1, aired: "2026-10-08")
        // The show is answered for both seasons: with nothing matched the wall is shown from Emby alone and never enriched.
        let answer: @Sendable (String, JSONValue) throws -> [String: Any] = { _, _ in
            ["tv": ["9001": ["seasons": ["1": [["subject": "701", "episodes": [1, 12], "match": "high"]], "2": [["subject": "702", "episodes": [1, 12], "match": "high"]]]]],
             "subjects": ["701": ["name": "ほしうみ旅団", "nameCn": "星海旅团", "eps": 12], "702": ["name": "ほしうみ旅団 2", "nameCn": "星海旅团 第二季", "eps": 12]]]
        }
        let backend = world.backend(asked, answer), shelf = world.shelf(backend: backend)
        await shelf.start()
        let index = try #require(await wait(shelf) { $0.index?.enriched == true && $0.index?.complete == true }?.index)
        try await Task.sleep(for: .milliseconds(200))
        #expect(asked.all.count == 1)
        let shows = asked.all[0].body["tv"].array?.filter { $0["id"].string == "9001" } ?? []
        #expect(shows.count == 1 && shows.first?["seasons"] == .array([.number(1), .number(2)]))
        let kept = try #require(world.store.read(AnimeWorksRecord.self, .metadata)?.record)
        #expect(kept.tv["9001"]?.asked == [1, 2])
        #expect(await backend.learn(index) == false && asked.all.count == 1)
    }

    // The second card comes after the show was asked about for the first: the request names both seasons,
    // once. Asked for the new season alone, its answer replaced the first one's and each look found the
    // other season missing, back and forth without end (one request of both cards was already merged).
    @Test func aShowThatGetsASecondCardLaterIsAskedAboutOnceForTheSeasonsOfBoth() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let answer: @Sendable (String, JSONValue) throws -> [String: Any] = { _, _ in
            ["tv": ["9001": ["seasons": ["1": [["subject": "701", "episodes": [1, 12], "match": "high"]], "2": [["subject": "702", "episodes": [1, 12], "match": "high"]]]]],
             "subjects": ["701": ["name": "ほしうみ旅団", "nameCn": "星海旅团", "eps": 12], "702": ["name": "ほしうみ旅団 2", "nameCn": "星海旅团 第二季", "eps": 12]]]
        }
        let backend = world.backend(asked, answer), shelf = world.shelf(backend: backend)
        await shelf.start()
        _ = try #require(await wait(shelf) { $0.index?.enriched == true && $0.index?.complete == true })
        try await Task.sleep(for: .milliseconds(200))
        #expect(asked.all.count == 1 && world.store.read(AnimeWorksRecord.self, .metadata)?.record.tv["9001"]?.asked == [1])

        world.clock.advance(3600)
        world.emby.series("s4", "星海旅团 第二季", tmdb: "9001"); world.emby.season("a4", of: "s4", 2)
        world.emby.episode("e4-1", of: "s4", season: "a4", 1, aired: "2026-10-08")
        #expect(await shelf.refresh(force: true))
        let index = try #require(await wait(shelf) { $0.index?.cards.count == 3 && $0.index?.enriched == true }?.index)
        try await Task.sleep(for: .milliseconds(300))
        #expect(asked.all.count == 2)
        #expect(asked.all.dropFirst().first?.body["tv"] == .array([.object(["id": .string("9001"), "seasons": .array([.number(1), .number(2)])])]))
        #expect(world.store.read(AnimeWorksRecord.self, .metadata)?.record.tv["9001"]?.asked == [1, 2])
        #expect(await backend.learn(index) == false && asked.all.count == 2)
    }

    @Test func whatTheBackendIsStillFindingOutIsAskedAgainWhenItSaysAndThreeTimesAtMost() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        // A show whose TMDB id is whatever its owner typed: nothing to ask the backend about.
        world.emby.series("s3", "手填的编号", tmdb: "tt0123"); world.emby.season("a3", of: "s3", 1)
        world.emby.episode("e3-1", of: "s3", season: "a3", 1, aired: "2025-04-03")
        // 9001 is answered with an entry the backend put at no season; 9002 it is still finding out about.
        let answer: @Sendable (String, JSONValue) throws -> [String: Any] = { _, _ in
            ["tv": ["9001": ["seasons": ["1": [["subject": "701", "episodes": [1, 12], "airs": ["2026-10-07", "2026-12-23"], "match": "medium"]]],
                             "others": [["subject": "702", "airs": ["2025-01-10", "2025-01-10"]]]]],
             "subjects": ["701": ["name": "ほしうみ旅団", "eps": 12], "702": ["name": "ほしうみ旅団 OVA"]],
             "again": 120]
        }
        let backend = world.backend(asked, answer), shelf = world.shelf(backend: backend)
        await shelf.start()
        let index = try #require(await wait(shelf) { $0.index?.enriched == true && $0.index?.complete == true }?.index)
        try await Task.sleep(for: .milliseconds(200))
        #expect(asked.all.count == 1)
        #expect(asked.all[0].body["tv"].array?.compactMap { $0["id"].string } == ["9001", "9002"], "only TMDB numbers are sent")
        let at = (world.clock.now.timeIntervalSince1970 * 1000).rounded()
        var kept = try #require(world.store.read(AnimeWorksRecord.self, .metadata)?.record)
        #expect(kept.tv["9001"]?.retry == nil && kept.tv["9001"]?.others?.map(\.subject) == ["702"] && kept.subjects["702"] != nil)
        #expect(kept.tv["9002"]?.retry == at + 120_000 && kept.tv["9002"]?.tries == 1)
        #expect(await backend.retryDelay() == 120)

        // Not before the backend said, and then only what it was still finding out about.
        world.clock.advance(119)
        #expect(await backend.learn(index) == false && asked.all.count == 1)
        for round in 2...3 {
            world.clock.advance(121)
            #expect(await backend.learn(index) == true)
            #expect(asked.all.count == round && asked.all[round - 1].body["tv"].array?.compactMap { $0["id"].string } == ["9002"])
            kept = try #require(world.store.read(AnimeWorksRecord.self, .metadata)?.record)
            #expect(kept.tv["9002"]?.tries == round)
        }
        // The fourth answer without it ends the asking: the id waits its week like any other the backend has nothing for.
        world.clock.advance(121)
        #expect(await backend.learn(index) == true && asked.all.count == 4)
        kept = try #require(world.store.read(AnimeWorksRecord.self, .metadata)?.record)
        #expect(kept.tv["9002"]?.retry == nil && kept.tv["9002"]?.tries == nil)
        #expect(await backend.retryDelay() == nil)
        world.clock.advance(3600)
        #expect(await backend.learn(index) == false && asked.all.count == 4)
        await shelf.stop()
    }

    @Test func withoutABackendTheWallShowsWhatEmbyHolds() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let backend = world.backend(asked) { _, _ in throw URLError(.cannotConnectToHost) }, shelf = world.shelf(backend: backend)
        await shelf.start()
        let index = try #require(await wait(shelf) { $0.index?.complete == true }?.index)
        #expect(!index.enriched && index.cards.count == 2)
        try await Task.sleep(for: .milliseconds(200))
        // One failure, and nothing more is asked for half an hour.
        #expect(asked.all.count == 1 && world.store.read(AnimeWorksRecord.self, .metadata) == nil)
        world.clock.advance(29 * 60)
        #expect(await backend.learn(index) == false && asked.all.count == 1)
        #expect(await backend.schedule(clock: index.clock) == nil && asked.all.count == 1)
        world.clock.advance(2 * 60)
        #expect(await backend.learn(index) == false && asked.all.count == 2)
    }

    @Test func theScheduleOfTheQuarterIsKeptSixHours() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let answer: @Sendable (String, JSONValue) throws -> [String: Any] = { _, _ in
            ["quarter": "2026-10", "items": [["subject": "701", "name": "ほしうみ旅団", "broadcast": ["start": "2026-10-07T14:00:00Z"], "episodes": [["sort": 10, "airdate": "2026-12-09"]]]]]
        }
        let backend = world.backend(asked, answer)
        let clock = AnimeClock(now: world.clock.now, zone: world.zone)
        #expect(await backend.schedule(clock: clock)?.items.first?.subject == "701")
        #expect(asked.all.map(\.path) == ["/community/v1/anime/schedule?quarter=2026-10"])
        world.clock.advance(5 * 3600)
        // Fresh enough, also for another start of the app.
        #expect(await world.backend(asked, answer).schedule(clock: clock) != nil && asked.all.count == 1)
        world.clock.advance(2 * 3600)
        #expect(await world.backend(asked, answer).schedule(clock: clock) != nil && asked.all.count == 2)
        // Switching anime details off removes it with the rest of what the backend sent, and keeps Emby's.
        try world.store.write(AnimeWorksRecord(), .metadata)
        world.store.removeMetadata()
        #expect(world.store.read(AnimeScheduleRecord.self, .schedule("2026-10")) == nil && world.store.read(AnimeWorksRecord.self, .metadata) == nil)
    }

    /// Until five in the morning the schedule shows the evening before, so the list is still that quarter's (as in animeIndex.js).
    @Test func theQuarterBeginsWithTheDayOfTheSchedule() async throws {
        let world = World(), asked = Asked()
        defer { try? FileManager.default.removeItem(at: world.root) }
        for (time, quarter) in [("2026-12-31T15:59:00Z", "2026-10"), ("2026-12-31T16:01:00Z", "2026-10"), ("2026-12-31T20:59:00Z", "2026-10"), ("2026-12-31T21:00:00Z", "2027-01")] {
            let backend = world.backend(asked) { _, _ in ["quarter": quarter, "items": []] }
            world.store.removeMetadata()
            _ = await backend.schedule(clock: AnimeClock(now: try Date(time, strategy: .iso8601), zone: world.zone))
            #expect(asked.all.last?.path == "/community/v1/anime/schedule?quarter=" + quarter, "\(time)")
        }
        #expect(asked.all.count == 4)
    }

    /// The app stays on the page overnight: at midnight and at five the week is another one, and in between nothing is built.
    @Test func theDayTurnsWhileThePageStaysOpen() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        #expect(await shelf.turned() == false)
        await shelf.start()
        // Wednesday 9 December 2026, 20:40 in Shanghai.
        let evening = try #require(await wait(shelf) { $0.index != nil && !$0.busy }?.index)
        #expect(evening.week(nil).days.first(where: \.today)?.day == "2026-12-09")
        #expect(await shelf.turned() == false)
        world.clock.advance(3 * 3600)                    // 23:40
        #expect(await shelf.turned() == false)
        world.clock.advance(3600)                        // 00:40: still the evening's broadcasts
        #expect(await shelf.turned() == true)
        #expect(await shelf.turned() == false)
        let night = try #require(await wait(shelf) { $0.index != nil }?.index)
        #expect(night.clock.today == "2026-12-10" && night.week(nil).days.first(where: \.today)?.day == "2026-12-09")
        world.clock.advance(5 * 3600)                    // 05:40
        #expect(await shelf.turned() == true)
        let morning = try #require(await wait(shelf) { $0.index != nil }?.index)
        #expect(morning.week(nil).days.first(where: \.today)?.day == "2026-12-10")
        await shelf.stop()
        world.clock.advance(86_400)
        #expect(await shelf.turned() == false)
    }

    @Test func aShelfThatWasStoppedTellsNothingMore() async throws {
        let world = World(), shelf = world.shelf()
        defer { try? FileManager.default.removeItem(at: world.root) }
        await shelf.stop()
        await shelf.start()
        var told = 0
        for await _ in await shelf.updates() { told += 1 }
        #expect(told <= 1 && world.record() == nil)
    }
}
