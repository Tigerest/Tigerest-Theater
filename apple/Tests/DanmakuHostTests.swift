import Foundation
import XCTest
import AppleCore
@testable import SharedDanmaku

@MainActor final class DanmakuHostTests: XCTestCase {
    private func fixture() throws -> FixtureHost {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return FixtureHost(directory: root)
    }
    private let item: JSONValue = .object(["Id": .string("episode-1"), "SeriesName": .string("作品"),
        "ParentIndexNumber": .number(1), "IndexNumber": .number(1), "Name": .string("开始")])
    private func settled(_ repository: DanmakuRepository) async throws {
        for _ in 0..<100 {
            if !repository.sources.isEmpty || !repository.status.contains("正在") { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Matching never settled")
    }
    func testSharedLookupPopulatesSourcesWithoutEmbyCredentials() async throws {
        let host = try fixture(), repo = DanmakuRepository(host: host)
        repo.autoMatch(item)
        try await settled(repo)
        XCTAssertEqual(repo.sources.first?.comments.first?.text, "来自共享匹配")
        XCTAssertEqual(host.paths, ["/api/tigerest/v1/danmaku"])
    }
    func testRateLimitedSharedLookupDoesNotFallThroughToCommentGET() async throws {
        let host = try fixture(); host.statusCode = 429
        let repo = DanmakuRepository(host: host)
        repo.autoMatch(item)
        try await settled(repo)
        XCTAssertTrue(repo.sources.isEmpty)
        XCTAssertEqual(host.paths, ["/api/tigerest/v1/danmaku"])
    }
    /// A comment session that is not accepted costs one request, not the danmaku, and is not named again.
    func testDanmakuComeWithoutTheCommentAccountWhenThatIsRefusedOrCannotBeChecked() async throws {
        for (status, body) in [(401, ""), (401, #"{"success":false,"errorCode":"AUTH_INVALID"}"#), (503, #"{"success":false,"errorCode" : "AUTH_UNAVAILABLE"}"#)] {
            let host = try fixture(); host.token = "comment-session"; host.refusal = (status, body)
            let repo = DanmakuRepository(host: host)
            repo.autoMatch(item)
            try await settled(repo)
            XCTAssertEqual(repo.sources.first?.comments.first?.text, "来自共享匹配", "\(status) \(body)")
            XCTAssertEqual(host.accounts, ["comment-session", nil], "\(status) \(body)")
            _ = try await repo.search("作品")
            XCTAssertEqual(host.accounts, ["comment-session", nil, nil], "\(status) \(body)")
            host.token = "another-session"; host.refusal = nil
            _ = try await repo.search("作品")
            XCTAssertEqual(host.accounts.last, "another-session", "\(status) \(body)")
        }
    }
    /// A busy service says nothing of the session: a read is repeated once as before, a correction never.
    func testABusyServiceIsNotTakenForARefusedAccount() async throws {
        let host = try fixture(); host.token = "comment-session"; host.refusal = (503, #"{"success":false,"errorMessage":"busy"}"#)
        host.mappingHeaders = ["X-Emby-Token": "fixture-token", "X-Emby-Server-Id": "fixture-server", "X-Emby-User-Id": "fixture-user"]
        let repo = DanmakuRepository(host: host)
        repo.autoMatch(item)
        for _ in 0..<300 where !host.paths.contains("/api/v2/search/anime") { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(host.paths, ["/api/tigerest/v1/danmaku", "/api/tigerest/v1/danmaku", "/api/v2/search/anime"])
        XCTAssertFalse(host.accounts.contains(nil))
        host.refusal = nil
        let works = try await repo.search("作品"), episodes = try await repo.episodes(for: works[0])
        host.refusal = (503, "{}"); host.paths = []; host.accounts = []
        try? await repo.select(episodes[0], work: works[0], share: true)
        XCTAssertEqual(host.paths.filter { $0 == "/api/tigerest/v1/danmaku" }.count, 1, "\(host.paths)")
        XCTAssertFalse(host.accounts.contains(nil))
    }
    func testManualSelectionAndDelayPreserveProviderAndEpisodeIdentity() async throws {
        let host = try fixture(), repo = DanmakuRepository(host: host)
        let works = try await repo.search("作品")
        let episodes = try await repo.episodes(for: works[0])
        try await repo.select(episodes[0], work: works[0], share: false)
        XCTAssertEqual(repo.sources.first?.comments.first?.text, "手动选择")
        XCTAssertEqual(host.paths, ["/api/v2/search/anime", "/api/v2/bangumi/1", "/api/v2/comment/11"])
        let source = try XCTUnwrap(repo.sources.first)
        try repo.setSource(source.id, enabled: true, delay: 0.5)
        XCTAssertEqual(repo.allComments.first?.time, 1.5)
        repo.clear()
        do { try await repo.select(episodes[0], work: works[0], share: true); XCTFail("Stale selection accepted") }
        catch is CancellationError {}
        XCTAssertTrue(repo.sources.isEmpty)
    }
    /// The list of a found work opens at the episode that plays, and a failure says whose it is.
    func testThePlayingEpisodeIsFoundAndFailuresAreToldApart() async throws {
        let host = try fixture(), repo = DanmakuRepository(host: host)
        try host.setSetting("mpv", "enableDanmaku", .bool(false))
        repo.autoMatch(.object(["Id": .string("e"), "Type": .string("Episode"), "SeriesName": .string("作品"), "Name": .string("第 24 集"), "IndexNumber": .number(24), "ParentIndexNumber": .number(1)]))
        func episode(_ id: Int, _ number: JSONValue, _ title: String) -> JSONValue { .object(["episodeId": .number(Double(id)), "episodeNumber": number, "episodeTitle": .string(title)]) }
        var all = (1...30).map { episode($0, .string(String($0)), "第\($0)话") }
        XCTAssertEqual(repo.playing(in: all), 23)
        all.removeFirst(3)
        XCTAssertEqual(repo.playing(in: all), 20)
        XCTAssertNil(repo.playing(in: Array(all.prefix(5)))); XCTAssertNil(repo.playing(in: []))
        host.fault = URLError(.notConnectedToInternet)
        do { _ = try await repo.search("作品"); XCTFail("It has to fail") } catch { XCTAssertEqual(DanmakuRepository.words(error), "连不上弹幕服务，请检查网络后再试。") }
        host.fault = nil; host.statusCode = 500
        do { _ = try await repo.search("作品"); XCTFail("It has to fail") } catch { XCTAssertEqual(DanmakuRepository.words(error), "弹幕操作失败，请检查网络、权限和所选集数。") }
        host.statusCode = 429
        for _ in 0..<2 {
            do { _ = try await repo.search("作品"); XCTFail("It has to fail") } catch { XCTAssertEqual(DanmakuRepository.words(error), "弹幕服务现在太忙，请过一会儿再试。") }
        }
        XCTAssertEqual(host.paths.filter { $0 == "/api/v2/search/anime" }.count, 3, "A busy service is not asked again before its time")
    }
    func testTVPreferencesAndCachesAreIsolatedByServerAndUser() throws {
        let root = try fixture().directory
        func session(_ server: String, _ user: String) -> EmbySession {
            EmbySession(serverURL: server, userID: user, accessToken: "not-for-cache", deviceID: "fixture")
        }
        let first = TVDanmakuHost(session: session("https://one.example", "alice"), storageRoot: root)
        let second = TVDanmakuHost(session: session("https://one.example", "bob"), storageRoot: root)
        let third = TVDanmakuHost(session: session("https://two.example", "alice"), storageRoot: root)
        try first.setSetting("mpv", "enableDanmaku", .bool(false))
        XCTAssertNotEqual(first.directory, second.directory)
        XCTAssertNotEqual(first.directory, third.directory)
        XCTAssertEqual(second.setting("mpv", "enableDanmaku"), .bool(true))
        XCTAssertEqual(TVDanmakuHost(session: session("https://one.example", "alice"), storageRoot: root).setting("mpv", "enableDanmaku"), .bool(false))
        XCTAssertThrowsError(try first.setSetting("danmaku", "opacity", .number(2)))
        XCTAssertThrowsError(try first.setSetting("danmaku", "apiServer", .string("https://valid.example,garbage")))
        XCTAssertFalse(first.directory.path.contains("not-for-cache"))
        XCTAssertTrue(first.mappingHeaders.isEmpty)
    }
    func testExplicitSharedCorrectionUsesTrustedHeadersOnlyForManagedWrite() async throws {
        let host = try fixture()
        host.mappingHeaders = ["X-Emby-Token": "fixture-token", "X-Emby-Server-Id": "fixture-server", "X-Emby-User-Id": "fixture-user"]
        try host.setSetting("mpv", "enableDanmaku", .bool(false))
        let repo = DanmakuRepository(host: host)
        repo.autoMatch(item)
        let works = try await repo.search("作品"), episodes = try await repo.episodes(for: works[0])
        try await repo.select(episodes[0], work: works[0], share: true)
        XCTAssertEqual(repo.sources.first?.comments.first?.text, "来自共享匹配")
        XCTAssertEqual(host.authenticatedPaths, ["/api/tigerest/v1/danmaku"])
        XCTAssertFalse(host.paths.contains("/api/v2/comment/11"))
    }
}

@MainActor private final class FixtureHost: DanmakuHost {
    let directory: URL
    let serverHost: String? = "fixture.invalid"
    let cacheScope = "fixture"
    var mappingHeaders: [String: String] = [:]
    let clientHeaders: [String: String] = [:]
    var token: String?
    func communityAccessToken() async -> String? { token }
    var paths: [String] = []
    var authenticatedPaths: [String] = []
    var statusCode = 200
    var fault: URLError?
    /// What a request that names the comment account is answered with, and whom each request named.
    var refusal: (status: Int, body: String)?, accounts: [String?] = []
    private var enabled = true
    init(directory: URL) { self.directory = directory }
    func setting(_ section: String, _ key: String) -> JSONValue { key == "enableDanmaku" ? .bool(enabled) : .null }
    func setSetting(_ section: String, _ key: String, _ value: JSONValue) throws { enabled = value.bool ?? true }
    func log(_ level: String, _ message: String) {}
    func emit(_ event: String, _ args: [JSONValue]) {}
    func data(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path; paths.append(path)
        if let fault { throw fault }
        let account = request.value(forHTTPHeaderField: "X-Tigerest-User-Token"); accounts.append(account)
        if account != nil, let refusal { return (Data(refusal.body.utf8), HTTPURLResponse(url: request.url!, statusCode: refusal.status, httpVersion: nil, headerFields: nil)!) }
        let body: String
        switch path {
        case "/api/tigerest/v1/danmaku":
            let requestBody = try JSONDecoder().decode(JSONValue.self, from: request.httpBody ?? Data())
            let origin = requestBody["selection"] == .null ? "shared" : "manual"
            body = #"{"success":true,"matched":true,"match":{"origin":"ORIGIN","episodeId":"11","episodeTitle":"开始"},"danmaku":{"comments":[{"p":"1,1,16777215","m":"来自共享匹配"}]}}"#.replacingOccurrences(of: "ORIGIN", with: origin)
        case "/api/v2/search/anime": body = #"{"animes":[{"bangumiId":"1","animeTitle":"作品"}]}"#
        case "/api/v2/bangumi/1": body = #"{"bangumi":{"episodes":[{"episodeId":"11","episodeTitle":"开始"}]}}"#
        case "/api/v2/comment/11": body = #"{"comments":[{"p":"1,1,16777215","m":"手动选择"}]}"#
        default: throw URLError(.badURL)
        }
        if let token = request.value(forHTTPHeaderField: "X-Emby-Token") {
            authenticatedPaths.append(path)
            XCTAssertEqual(token, "fixture-token")
            XCTAssertEqual(path, "/api/tigerest/v1/danmaku")
        }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: ["Retry-After": "60"])!)
    }
}
