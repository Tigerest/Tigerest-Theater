import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// The home's summary entry (汇总栏目) and the two settings of the anime wall
/// on Apple TV, through the production TVAppModel and EmbyClient.
@MainActor final class TVHomeSummaryTests: XCTestCase {
    private var root = URL(fileURLWithPath: NSTemporaryDirectory())
    private var suites: [String] = []

    override func setUp() async throws {
        _ = URLProtocol.registerClass(SummaryFixtureProtocol.self)
        SummaryFixtureProtocol.reset()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("tv-anime-index-" + UUID().uuidString)
    }
    override func tearDown() async throws {
        URLProtocol.unregisterClass(SummaryFixtureProtocol.self)
        try? FileManager.default.removeItem(at: root)
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }
    /// Choices of one test, kept apart from the machine's own.
    private func choices(_ values: [String: Any] = [:]) -> UserDefaults {
        let name = "tv-home-summary-tests-" + UUID().uuidString
        suites.append(name)
        let defaults = UserDefaults(suiteName: name)!
        for (key, value) in values { defaults.set(value, forKey: key) }
        return defaults
    }
    private func session(_ path: String = "a", user: String = "user", kind: MediaServerKind? = .emby) -> EmbySession {
        EmbySession(serverURL: "https://summary-fixture.invalid/" + path + "/", userID: user, accessToken: "fixture", deviceID: "fixture", serverID: "fixture", serverKind: kind)
    }
    private func model(_ defaults: UserDefaults, session: EmbySession? = nil) async throws -> TVAppModel {
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session ?? self.session()), searchTables: nil, animeRoot: root, defaults: defaults)
        await model.start()
        try await eventually { model.homeCards.count == 2 }
        return model
    }
    private func eventually(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "Expected state never arrived")
    }
    private func show(_ model: TVAppModel, _ id: String, cards: [String]) async throws {
        model.previewLibrary(id)
        try await eventually { model.homeLibraryID == id && !model.homeLoading && model.homeCards.map(\.id) == cards }
    }
    /// A full index: what Emby answered and what the backend answered.
    private func fill(_ store: AnimeIndexStore) throws {
        try store.write(["series"], .library("tv"))
        try store.write(["state"], .userState("tv"))
        try store.write(["details"], .metadata)
        try store.write(["schedule"], .schedule("2026-10"))
    }
    private func kept(_ store: AnimeIndexStore) -> [Bool] {
        [store.read([String].self, .library("tv")), store.read([String].self, .userState("tv")),
         store.read([String].self, .metadata), store.read([String].self, .schedule("2026-10"))].map { $0 != nil }
    }

    func testTheHomeEndsWithContinueWatchingWhichHasNoPageOfItsOwn() async throws {
        let model = try await model(choices())
        XCTAssertEqual(model.homeSummary, .continue)
        XCTAssertEqual(model.libraries.map(TVMedia.id), ["films", "tv", "tigerest-continue"])
        XCTAssertEqual(model.libraries.last.map(TVMedia.title), "继续观看")
        SummaryFixtureProtocol.reset()
        try await show(model, "tigerest-continue", cards: ["show-a", "midway"])
        XCTAssertEqual(model.homeCards.first?.item["Type"].string, "Series")
        XCTAssertEqual(model.homeCards.last?.resumeItem?["Id"].string, "midway")
        let lists = SummaryFixtureProtocol.requests().filter { $0["IncludeItemTypes"] == "Episode,Movie,Video" }
        XCTAssertGreaterThanOrEqual(lists.count, 3)
        XCTAssertTrue(lists.allSatisfy { $0["ParentId"] == nil && $0["IsFavorite"] == nil && $0["Recursive"] == "true" }, "read across the libraries")

        // A press opens no page, and a work opened from the row returns to the row.
        await model.open(try XCTUnwrap(model.selectedHomeLibrary))
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertFalse(model.canGoBack)
        XCTAssertEqual(model.homeCards.map(\.id), ["show-a", "midway"], "the row is still there")
        await model.openHomeWork(SummaryFixtureProtocol.movie("midway"))
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), "midway")
        XCTAssertTrue(model.pages.isEmpty, "no library page stands under the work")
        model.goBack()
        XCTAssertFalse(model.canGoBack)
        XCTAssertEqual(model.focusTarget, "tv.item.midway")
        XCTAssertEqual(model.homeLibraryID, "tigerest-continue")
    }

    func testAnotherOrderSortsTheSameWorksOfContinueWatching() async throws {
        let model = try await model(choices())
        try await show(model, "tigerest-continue", cards: ["show-a", "midway"])
        model.setHomeOrder(.rating)
        try await eventually { !model.homeLoading && model.homeCards.map(\.id) == ["midway", "show-a"] }
    }

    func testChoosingFavoritesChangesTheEntryAtOnceAndIsKeptOnTheDevice() async throws {
        let defaults = choices()
        let model = try await model(defaults)
        try await show(model, "tigerest-continue", cards: ["show-a", "midway"])
        model.setHomeSummary(.favorites)
        XCTAssertEqual(model.libraries.map(TVMedia.id), ["films", "tv", "tigerest-favorites"])
        XCTAssertEqual(model.homeLibraryID, "tigerest-favorites", "the row that was showing gives way to the one chosen")
        try await eventually { !model.homeLoading && model.homeCards.map(\.id) == ["liked"] }
        XCTAssertEqual(defaults.string(forKey: "tv.home.summaryEntry"), "favorites")

        let restarted = try await self.model(defaults)
        XCTAssertEqual(restarted.homeSummary, .favorites)
        XCTAssertEqual(restarted.libraries.last?["kind"].string, "favorites")
        // A library that was showing stays when the entry changes.
        restarted.setHomeSummary(.continue)
        XCTAssertEqual(restarted.homeLibraryID, "films")
        XCTAssertEqual(restarted.libraries.last?["kind"].string, "continue")
        XCTAssertEqual(defaults.string(forKey: "tv.home.summaryEntry"), "continue")

        defaults.set("something else", forKey: "tv.home.summaryEntry")
        XCTAssertEqual(TVAppModel(fixtureMode: false, store: TVSessionStore(), searchTables: nil, animeRoot: root, defaults: defaults).homeSummary, .continue,
                       "an unknown value falls back to the default")
    }

    func testTheFavoritesPageReturnsToTheSummaryEntryWhicheverItIsByThen() async throws {
        let model = try await model(choices(["tv.home.summaryEntry": "favorites"]))
        XCTAssertEqual(model.libraries.last?["kind"].string, "favorites")
        await model.open(EmbyHomeData.favorites)
        XCTAssertEqual(model.currentPage?.item["kind"].string, "favorites")
        XCTAssertEqual(model.currentPage?.items.map(TVMedia.id), ["liked"])
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.library.tigerest-favorites")
        await model.open(EmbyHomeData.favorites)
        model.setHomeSummary(.continue)
        model.goBack()
        XCTAssertEqual(model.focusTarget, "tv.library.tigerest-continue")
    }

    func testTheAnimeIndexIsKeptOnlyForEmbyAndOnlyWhileTheWallIsOn() async throws {
        for kind in [MediaServerKind.jellyfin, nil] {
            let other = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session(kind: kind)), searchTables: nil, animeRoot: root, defaults: choices())
            await other.start()
            XCTAssertNotNil(other.session)
            XCTAssertTrue(other.animeWall)
            XCTAssertNil(other.animeIndex, "the wall is built on what Emby answers")
        }
        let defaults = choices()
        let model = try await model(defaults)
        XCTAssertTrue(model.animeWall && model.animeMetadata && model.animeBackendAllowed, "both are on until turned off")
        let index = try XCTUnwrap(model.animeIndex)
        XCTAssertEqual(index.directory, root.appending(path: session().storageIdentity))
        // Another user's index on the same Apple TV.
        let other = AnimeIndexStore(root: root, session: session(user: "other"))
        try fill(index); try fill(other)

        model.setAnimeMetadata(false)
        XCTAssertEqual(kept(index), [true, true, false, false], "what the backend sent goes, what Emby sent stays")
        XCTAssertEqual(kept(other), [true, true, false, false], "for every user: the setting is the device's")
        XCTAssertFalse(model.animeBackendAllowed)
        XCTAssertNotNil(model.animeIndex)
        XCTAssertEqual(defaults.object(forKey: "tv.library.animeMetadata") as? Bool, false)

        model.setAnimeWall(false)
        XCTAssertNil(model.animeIndex)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path), "no index is kept while the wall is off")
        XCTAssertEqual(defaults.object(forKey: "tv.library.animeWall") as? Bool, false)

        let restarted = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session()), searchTables: nil, animeRoot: root, defaults: defaults)
        XCTAssertFalse(restarted.animeWall)
        XCTAssertFalse(restarted.animeMetadata)
        restarted.setAnimeWall(true)
        XCTAssertFalse(restarted.animeBackendAllowed, "turning the wall back on does not turn the backend on")
        restarted.setAnimeMetadata(true)
        XCTAssertTrue(restarted.animeBackendAllowed)
        XCTAssertEqual(defaults.object(forKey: "tv.library.animeWall") as? Bool, true)
    }

    private func library(_ model: TVAppModel, _ id: String) throws -> JSONValue {
        try XCTUnwrap(model.libraries.first { TVMedia.id($0) == id })
    }

    func testALibraryOfEmbyOpensItsAnimeWallReadThroughTheSession() async throws {
        let model = try await model(choices())
        await model.open(try library(model, "films"))
        let wall = try XCTUnwrap(model.currentAnimeWall, "a film library on Emby has a wall")
        XCTAssertEqual(wall.source.libraryName, "Films")
        XCTAssertNil(wall.source.scheduleTitle, "films have no schedule")
        try await eventually { wall.load == .ready && wall.cards.count == 2 }
        XCTAssertEqual(Set(wall.cards.map(\.id)), ["film-a", "film-b"])
        XCTAssertEqual(wall.cards.first?.item["Type"].string, "Movie")
        let asked = SummaryFixtureProtocol.requests().filter { $0["Limit"] == "5000" }
        XCTAssertTrue(asked.contains { $0["ParentId"] == "films" && $0["IncludeItemTypes"] == "Movie" && $0["Recursive"] == "true" })
        // What was read is kept in this user's folder, to open the wall at once the next time.
        let store = try XCTUnwrap(model.animeIndex)
        try await eventually { store.read(AnimeShelfRecord.self, .library("films")) != nil }
        XCTAssertEqual(store.read(AnimeShelfRecord.self, .library("films"))?.record.movies.count, 2)

        // The wall goes with its page, and a library with nothing in it still has one.
        model.goBack()
        XCTAssertTrue(model.animeWalls.isEmpty)
        await model.open(try library(model, "tv"))
        let empty = try XCTUnwrap(model.currentAnimeWall)
        try await eventually { empty.load == .ready }
        XCTAssertEqual(empty.countText, "0 部")
        XCTAssertNotNil(empty.source.scheduleTitle)

        // Turned off, the page is the plain poster wall again and nothing is kept.
        model.setAnimeWall(false)
        XCTAssertNil(model.currentAnimeWall)
        XCTAssertNotNil(model.currentPage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testALibraryThatCannotBeReadForAWallStaysThePlainPosterWall() async throws {
        let model = try await model(choices())
        SummaryFixtureProtocol.breakWall(true)
        defer { SummaryFixtureProtocol.breakWall(false) }
        await model.open(try library(model, "films"))
        try await eventually { model.currentAnimeWall == nil && model.currentPage?.items.count == 2 }
        XCTAssertEqual(model.currentPage?.items.map(TVMedia.id), ["film-a", "film-b"], "the page had loaded its own posters")
        XCTAssertTrue(model.animeWalls.isEmpty)
        // Opened again it is tried again.
        SummaryFixtureProtocol.breakWall(false)
        model.goBack()
        await model.open(try library(model, "films"))
        let wall = try XCTUnwrap(model.currentAnimeWall)
        try await eventually { wall.cards.count == 2 }
    }

    func testWhileTheSettingIsOffALibraryHasNoWallAndNothingIsRead() async throws {
        let off = try await model(choices(["tv.library.animeWall": false]))
        SummaryFixtureProtocol.reset()
        await off.open(try library(off, "films"))
        XCTAssertNil(off.currentAnimeWall)
        XCTAssertEqual(off.currentPage?.items.count, 2)
        XCTAssertFalse(SummaryFixtureProtocol.requests().contains { $0["Limit"] == "5000" }, "the wall's whole-library reads are not sent")
        // Turned on with the page open, the page becomes the wall.
        off.setAnimeWall(true)
        let wall = try XCTUnwrap(off.currentAnimeWall)
        try await eventually { wall.cards.count == 2 }
    }

    func testSigningOutRemovesThatUsersAnimeIndex() async throws {
        let model = try await model(choices())
        let index = try XCTUnwrap(model.animeIndex), other = AnimeIndexStore(root: root, session: session(user: "other"))
        try fill(index); try fill(other)
        await model.logout()
        XCTAssertFalse(FileManager.default.fileExists(atPath: index.directory.path))
        XCTAssertEqual(kept(other), [true, true, true, true])
        XCTAssertNil(model.animeIndex)
    }

    func testForgettingAServerRemovesItsAnimeIndex() async throws {
        var state = ServerSessionHistory(current: session("a"))
        try state.commit(session("b"), mode: "custom")
        try state.commit(session("a"), mode: "custom")
        let store = TVSessionStore(state: state)
        let model = TVAppModel(fixtureMode: false, store: store, searchTables: nil, animeRoot: root, defaults: choices())
        await model.start()
        try await eventually { model.homeCards.count == 2 }
        let current = try XCTUnwrap(model.animeIndex), forgotten = AnimeIndexStore(root: root, session: session("b"))
        XCTAssertNotEqual(current.directory, forgotten.directory)
        try fill(current); try fill(forgotten)
        let record = try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/b/") })
        model.forgetServer(record.key)
        XCTAssertFalse(model.rememberedServers.contains { $0.key == record.key })
        XCTAssertFalse(FileManager.default.fileExists(atPath: forgotten.directory.path))
        XCTAssertEqual(kept(current), [true, true, true, true])
    }

    func testTheFixtureModeNeitherReadsNorWritesTheseChoices() async throws {
        let saved = choices(["tv.home.summaryEntry": "favorites", "tv.library.animeWall": false, "tv.library.animeMetadata": false])
        let fixture = TVAppModel(fixtureMode: true, animeRoot: root, defaults: saved)
        XCTAssertEqual(fixture.homeSummary, .continue)
        XCTAssertTrue(fixture.animeWall && fixture.animeMetadata)

        let defaults = choices()
        let model = TVAppModel(fixtureMode: true, animeRoot: root, defaults: defaults)
        await model.start()
        XCTAssertEqual(model.libraries.last?["kind"].string, "continue")
        let index = AnimeIndexStore(root: root, session: session())
        try fill(index)
        model.setHomeSummary(.favorites); model.setAnimeMetadata(false); model.setAnimeWall(false)
        XCTAssertEqual(model.libraries.last?["kind"].string, "favorites", "the choice shows on the fixture's home")
        XCTAssertFalse(model.animeWall || model.animeMetadata)
        XCTAssertNil(model.animeIndex)
        for key in ["tv.home.summaryEntry", "tv.library.animeWall", "tv.library.animeMetadata"] { XCTAssertNil(defaults.object(forKey: key), key) }
        XCTAssertEqual(kept(index), [true, true, true, true], "and nothing on the device is removed")
    }

    /// 主题色 is kept on this Apple TV only as a colour value; a fixture run keeps nothing.
    func testThemeColourIsKeptOnlyAsAColour() {
        let defaults = choices()
        func open(_ defaults: UserDefaults, fixture: Bool = false) -> TVAppModel {
            TVAppModel(fixtureMode: fixture, store: TVSessionStore(initialSession: session()), searchTables: nil, animeRoot: root, defaults: defaults)
        }
        let model = open(defaults)
        XCTAssertEqual(model.accentChoice, AccentPalette.defaultHex)
        XCTAssertTrue(model.setAccent(" #5cdec6 "))
        XCTAssertEqual(model.accentChoice, "#5CDEC6")
        XCTAssertEqual(defaults.string(forKey: "tv.appearance.accent"), "#5CDEC6")
        for refused in ["5CDEC6", "#5CDEC", "#5CDEC6;color:red", "url(x)", "", "#ＦＦＢ６３８"] {
            XCTAssertFalse(model.setAccent(refused), refused)
        }
        XCTAssertEqual(model.accentChoice, "#5CDEC6")
        // Too dark for the dark surfaces: the setting keeps the choice, the interface lightens it.
        XCTAssertTrue(model.setAccent("#1E3A8A"))
        XCTAssertEqual(model.accentChoice, "#1E3A8A")
        XCTAssertTrue(model.accent.lightened)
        XCTAssertEqual(model.accent.accent, "#84A0F0")
        XCTAssertEqual(open(defaults).accentChoice, "#1E3A8A")
        // A saved value that is not a colour is not used.
        XCTAssertEqual(open(choices(["tv.appearance.accent": "red;}"])).accentChoice, AccentPalette.defaultHex)
        let fixture = open(defaults, fixture: true)
        XCTAssertEqual(fixture.accentChoice, AccentPalette.defaultHex)
        XCTAssertTrue(fixture.setAccent("#B8A1FF"))
        XCTAssertEqual(defaults.string(forKey: "tv.appearance.accent"), "#1E3A8A")
    }
}

/// Two libraries, one film stopped midway, one series with an episode watched,
/// one favorite; the lists answer by what they were asked for, as Emby does.
private final class SummaryFixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var seen: [[String: String]] = []
    private static var broken = false
    static func reset() { lock.withLock { seen = [] } }
    /// The anime wall's own reads (whole lists, 5000 at a time) fail; everything else answers.
    static func breakWall(_ on: Bool) { lock.withLock { broken = on } }
    static func requests() -> [[String: String]] { lock.withLock { seen } }
    static func movie(_ id: String, rating: Double = 0, user: [String: JSONValue] = ["Played": .bool(false)]) -> JSONValue {
        .object(["Id": .string(id), "Name": .string(id), "Type": .string("Movie"), "DateCreated": .string("2026-01-01T00:00:00Z"),
                 "CommunityRating": .number(rating), "RunTimeTicks": .number(1_000_000_000), "UserData": .object(user)])
    }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "summary-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, path = url.path
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, new in new })
        Self.lock.withLock { Self.seen.append(query) }
        let midway = Self.movie("midway", rating: 8, user: ["Played": .bool(false), "PlaybackPositionTicks": .number(500_000_000), "PlayedPercentage": .number(50), "LastPlayedDate": .string("2026-10-05T00:00:00Z")])
        let watched: JSONValue = .object(["Id": .string("a-1"), "Type": .string("Episode"), "Name": .string("Episode 1"), "SeriesId": .string("show-a"), "SeriesName": .string("Show A"),
                                           "DateCreated": .string("2026-01-01T00:00:00Z"), "UserData": .object(["Played": .bool(true), "LastPlayedDate": .string("2026-10-10T00:00:00Z")])])
        let everywhere = query["ParentId"] == nil
        if query["Limit"] == "5000", Self.lock.withLock({ Self.broken }) {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 500, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self); return
        }
        let value: JSONValue
        if path.hasSuffix("/Views") {
            value = page([.object(["Id": .string("films"), "Name": .string("Films"), "Type": .string("CollectionFolder"), "CollectionType": .string("movies")]),
                          .object(["Id": .string("tv"), "Name": .string("TV"), "Type": .string("CollectionFolder"), "CollectionType": .string("tvshows")])])
        } else if path.hasSuffix("/Items/Resume") {
            value = page(everywhere ? [midway] : [])
        } else if path.hasSuffix("/Items") {
            if let ids = query["Ids"] {
                value = page(ids.split(separator: ",").map { .object(["Id": .string(String($0)), "Type": .string("Series"), "Name": .string("Show A"), "CommunityRating": .number(6),
                                                                           "UserData": .object(["Played": .bool(false)])]) })
            } else if query["IsFavorite"] == "true" { value = page([Self.movie("liked")]) }
            else if query["IsPlayed"] == "true" { value = page(everywhere ? [watched] : []) }
            else if query["ParentId"] == "films" { value = page([Self.movie("film-a"), Self.movie("film-b")]) }
            else if everywhere { value = page([Self.movie("never-played", rating: 9.9)]) }
            else { value = page([]) }
        } else if path.contains("/Items/") {
            value = Self.movie(url.lastPathComponent)
        } else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)); return
        }
        do {
            let data = try JSONEncoder().encode(value)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
    private func page(_ items: [JSONValue]) -> JSONValue { .object(["Items": .array(items), "TotalRecordCount": .number(Double(items.count))]) }
}
