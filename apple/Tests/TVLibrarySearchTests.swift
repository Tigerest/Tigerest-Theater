import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// A library's search on Apple TV with the list of titles kept on the device,
/// through the production TVAppModel and EmbyClient.
@MainActor final class TVLibrarySearchTests: XCTestCase {
    private static let tables: SearchTables = {
        let script = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("../../native/librarySearchData.js").standardizedFileURL
        return try! SearchTables(script: String(contentsOf: script, encoding: .utf8))
    }()
    private var root = URL(fileURLWithPath: NSTemporaryDirectory()), suite = ""
    /// 新海报墙 is off: the anime wall has a search of its own on the device.
    private func choices() -> UserDefaults { let defaults = UserDefaults(suiteName: suite)!; defaults.set(false, forKey: "tv.library.animeWall"); return defaults }

    override func setUp() async throws {
        _ = URLProtocol.registerClass(SearchFixtureProtocol.self)
        SearchFixtureProtocol.reset()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("tv-library-search-" + UUID().uuidString)
        suite = root.lastPathComponent
    }
    override func tearDown() async throws {
        URLProtocol.unregisterClass(SearchFixtureProtocol.self)
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
    private func session(kind: MediaServerKind? = .emby) -> EmbySession {
        EmbySession(serverURL: "https://search-fixture.invalid", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture", serverKind: kind)
    }
    private func eventually(seconds: Double = 8, _ condition: () -> Bool) async throws {
        for _ in 0..<Int(seconds * 50) {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition(), "Expected state never arrived")
    }
    private func shown(_ model: TVAppModel) -> [String] { model.currentPage?.items.map(TVMedia.id) ?? [] }

    func testALibrarySearchFindsTitlesByAnyPartEitherScriptPinyinAndSound() async throws {
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session()), searchTables: Self.tables, searchRoot: root, defaults: choices())
        await model.start()
        let file = LibraryTitles.file(root: root, session: session())
        // The list is read in the background a moment after the home screen.
        try await eventually { FileManager.default.fileExists(atPath: file.path) }
        let list = SearchFixtureProtocol.requests().filter { $0["Fields"] == "OriginalTitle" && $0["Limit"] == "2000" }
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?["IncludeItemTypes"], "Movie,Series,BoxSet,Video")
        XCTAssertEqual(list.first?["EnableImages"], "false")

        let anime = try XCTUnwrap(model.libraries.first { TVMedia.id($0) == "tv" })
        await model.open(anime)
        XCTAssertEqual(shown(model), ["1", "4", "17"])
        // Emby's own search finds none of these: the middle of a title, initials, the other script, a like sound.
        for (term, expected) in [("巨人", ["1"]), ("jjdjr", ["1"]), ("長安", ["4"]), ("changan", ["4"]), ("鲁鲁修", ["17"]), ("没有这部", [])] {
            await model.searchWall(term)
            XCTAssertEqual(shown(model), expected, term)
            XCTAssertNil(model.error)
        }
        await model.searchWall("")
        XCTAssertEqual(shown(model), ["1", "4", "17"])
        model.goBack()

        let movies = try XCTUnwrap(model.libraries.first { TVMedia.id($0) == "movies" })
        await model.open(movies)
        await model.searchWall("巨人")
        // The whole title before the title that holds it; the series belongs to the other library.
        XCTAssertEqual(shown(model), ["9", "2"])
        XCTAssertFalse(model.currentPage?.hasMore ?? true)
        XCTAssertEqual(model.focusTarget, "tv.item.9")

        // Signing out removes the list from the device.
        await model.logout()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
    }

    func testAServerNotKnownToBeEmbyIsSearchedAsBefore() async throws {
        for kind in [MediaServerKind.jellyfin, nil] {
            SearchFixtureProtocol.reset()
            let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session(kind: kind)), searchTables: Self.tables, searchRoot: root, defaults: choices())
            await model.start()
            try await eventually { !model.libraries.isEmpty }
            try await Task.sleep(for: .milliseconds(1800))
            await model.open(try XCTUnwrap(model.libraries.first { TVMedia.id($0) == "tv" }))
            await model.searchWall("巨人")
            XCTAssertEqual(shown(model), [], "the server matches a title from its start only")
            await model.searchWall("进击")
            XCTAssertEqual(shown(model), ["1"])
            XCTAssertFalse(SearchFixtureProtocol.requests().contains { $0["Fields"] == "OriginalTitle" || $0["Ids"] != nil })
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        }
    }

    func testWithoutTheTablesTheServerIsSearchedAsBefore() async throws {
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: session()), searchTables: nil, searchRoot: root, defaults: choices())
        await model.start()
        try await eventually { !model.libraries.isEmpty }
        await model.open(try XCTUnwrap(model.libraries.first { TVMedia.id($0) == "tv" }))
        await model.searchWall("jjdjr")
        XCTAssertEqual(shown(model), [])
        XCTAssertFalse(SearchFixtureProtocol.requests().contains { $0["Fields"] == "OriginalTitle" })
    }
}

/// An Emby server with two libraries whose search matches a title from its start only.
private final class SearchFixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var seen: [[String: String]] = []
    static func reset() { lock.withLock { seen = [] } }
    /// The queries of the item list requests so far.
    static func requests() -> [[String: String]] { lock.withLock { seen } }
    private static let works: [(id: String, type: String, name: String)] = [
        ("1", "Series", "进击的巨人"), ("2", "Movie", "进击的巨人 剧场版 前篇"), ("3", "Movie", "长安三万里"), ("4", "Series", "長安十二時辰"),
        ("9", "Movie", "巨人"), ("17", "Series", "反叛的鲁路修")]

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "search-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, path = url.path
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, new in new })
        let value: JSONValue
        // Emby names the user in the path; Jellyfin has routes of its own.
        if path.hasSuffix("/Views") || path.hasSuffix("/UserViews") {
            value = page([.object(["Id": .string("movies"), "Name": .string("电影"), "Type": .string("CollectionFolder"), "CollectionType": .string("movies")]),
                          .object(["Id": .string("tv"), "Name": .string("动画"), "Type": .string("CollectionFolder"), "CollectionType": .string("tvshows")])], total: 2)
        } else if path.hasSuffix("/Items/Resume") {
            value = page([], total: 0)
        } else if path.hasSuffix("/Items") {
            Self.lock.withLock { Self.seen.append(query) }
            var list = Self.works
            if let ids = query["Ids"], !ids.isEmpty { list = ids.split(separator: ",").compactMap { id in Self.works.first { $0.id == id } } }
            if let types = query["IncludeItemTypes"], !types.isEmpty { list = list.filter { types.split(separator: ",").map(String.init).contains($0.type) } }
            if let parent = query["ParentId"] { list = list.filter { ($0.type == "Series" ? "tv" : "movies") == parent } }
            if let term = query["SearchTerm"] { list = list.filter { $0.name.hasPrefix(term) } }
            if query["MinDateLastSaved"] != nil { list = [] }
            let total = list.count, rest = list.dropFirst(Int(query["StartIndex"] ?? "0") ?? 0).prefix(Int(query["Limit"] ?? "100") ?? 100)
            value = page(rest.map { .object(["Id": .string($0.id), "Type": .string($0.type), "Name": .string($0.name)]) }, total: total)
        } else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL)); return
        }
        do {
            let data = try JSONEncoder().encode(value)
            let headers = ["Date": "Tue, 01 Dec 2026 00:00:00 GMT", "Content-Type": "application/json"]
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
    private func page(_ items: [JSONValue], total: Int) -> JSONValue { .object(["Items": .array(items), "TotalRecordCount": .number(Double(total))]) }
}
