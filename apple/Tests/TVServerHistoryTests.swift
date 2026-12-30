import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

@MainActor final class TVServerHistoryTests: XCTestCase {
    private func setup() async throws -> (TVAppModel, TVSessionStore) {
        _ = URLProtocol.registerClass(ServerHistoryProtocol.self)
        addTeardownBlock { URLProtocol.unregisterClass(ServerHistoryProtocol.self) }
        func session(_ path: String) -> EmbySession { EmbySession(serverURL: "https://server-history.invalid/" + path + "/", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture", serverKind: .jellyfin) }
        var state = ServerSessionHistory(current: session("a"))
        try state.commit(session("b"), mode: "custom")
        try state.commit(session("denied"), mode: "custom")
        try state.commit(session("slow"), mode: "custom")
        try state.commit(session("a"), mode: "custom")
        let store = TVSessionStore(state: state), model = TVAppModel(fixtureMode: false, store: store)
        await model.start()
        return (model, store)
    }
    func testSavedServerSuccessAndFailureRetainAuthentication() async throws {
        let (model, store) = try await setup()
        let old = try store.loadState().history
        model.openServerSettings()
        await model.connectRememberedServer(try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/denied/") }))
        XCTAssertTrue(model.session?.serverURL.contains("/a/") == true)
        XCTAssertEqual(try store.loadState().history, old)
        XCTAssertNotNil(model.error)
        await model.connectRememberedServer(try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/b/") }))
        XCTAssertTrue(model.session?.serverURL.contains("/b/") == true)
        XCTAssertFalse(model.showServerPicker)
        XCTAssertNotNil(try store.loadState().cached(key: "custom:https://server-history.invalid/a/"))
        model.forgetServer("custom:https://server-history.invalid/a/")
        XCTAssertNotNil(try store.loadState().cached(key: "custom:https://server-history.invalid/a/"))
    }
    func testCancelAndLateSelectionCannotReplaceNewServer() async throws {
        let (model, store) = try await setup()
        model.openServerSettings()
        let slow = try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/slow/") })
        let pending = Task { await model.connectRememberedServer(slow) }
        try await Task.sleep(for: .milliseconds(20))
        model.closeServerSettings()
        await pending.value
        XCTAssertTrue(model.session?.serverURL.contains("/a/") == true)
        model.openServerSettings()
        let another = Task { await model.connectRememberedServer(slow) }
        try await Task.sleep(for: .milliseconds(20))
        await model.connectRememberedServer(try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/b/") }))
        await another.value
        XCTAssertTrue(model.session?.serverURL.contains("/b/") == true)
        XCTAssertTrue(try store.load()?.serverURL.contains("/b/") == true)
    }

    func testAnAddressWithoutHttpsLeadsToTheHttpsOneOfItsHostAndNowhereElse() async throws {
        let (model, store) = try await setup()
        ServerHistoryProtocol.asked = []
        model.openServerSettings(); model.selectServer(.selfHosted)
        model.serverURL = "server-history.invalid/moved"; model.findServer()
        for _ in 0..<100 where model.foundServer == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.foundServer, "已找到 History fixture · Jellyfin 10.11.11")
        await model.login(username: "viewer", password: "right")
        XCTAssertNil(model.error)
        XCTAssertEqual(model.session?.serverURL, "https://server-history.invalid/moved/")
        XCTAssertEqual(try store.loadState().currentKey, "custom:https://server-history.invalid/moved/")
        XCTAssertFalse(ServerHistoryProtocol.asked.contains { $0.hasPrefix("http://") && !$0.hasSuffix("/System/Info/Public") }, "Only the public question goes out without https: \(ServerHistoryProtocol.asked)")
        // Another host is not followed, and nothing is sent to it.
        ServerHistoryProtocol.asked = []
        model.openServerSettings(); model.selectServer(.selfHosted); model.serverURL = "http://server-history.invalid/elsewhere"
        await model.login(username: "viewer", password: "right")
        XCTAssertEqual(model.error, "这个地址会转到别处，请填写服务器自己的地址")
        XCTAssertEqual(model.loginFault?.field, .server)
        XCTAssertEqual(ServerHistoryProtocol.asked, ["http://server-history.invalid/elsewhere/System/Info/Public"])
        XCTAssertEqual(model.session?.serverURL, "https://server-history.invalid/moved/")
    }

    func testAMistypedPasswordIsNoExpiredSignIn() async throws {
        let (model, _) = try await setup()
        model.openServerSettings(); model.selectServer(.selfHosted); model.serverURL = "https://server-history.invalid/b"
        await model.login(username: "viewer", password: "wrong")
        XCTAssertEqual(model.error, "用户名或密码不对"); XCTAssertFalse(TVAppModel.signInExpired(model.error))
        XCTAssertEqual(model.loginFault?.field, .password)
        let first = model.loginFault
        await model.login(username: "viewer", password: "wrong")
        XCTAssertNotEqual(model.loginFault, first, "Told again, for the focus to go there again")
        await model.login(username: " ", password: "right")
        XCTAssertEqual(model.loginFault?.field, .username)
        await model.login(username: "viewer", password: "right")
        XCTAssertNil(model.error); XCTAssertNil(model.loginFault); XCTAssertFalse(model.showServerPicker)
    }

    /// A clock that runs as far as is waited for.
    @MainActor private final class Clock { var now = 0.0 }
    private func quick() -> RetryRounds {
        let clock = Clock()
        return RetryRounds(watchesNetwork: false, now: { clock.now }, sleep: { clock.now += $0; try await Task.sleep(for: .milliseconds(5)) })
    }
    private func eventually(_ what: String, _ holds: () -> Bool) async throws {
        for _ in 0..<300 where !holds() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }
    func testAServerThatWasAwayIsFoundAgainWithoutAPress() async throws {
        _ = try await setup()
        ServerHistoryProtocol.down = true; ServerHistoryProtocol.asked = []; ServerHistoryProtocol.signed = []
        defer { ServerHistoryProtocol.down = false }
        let model = TVAppModel(fixtureMode: false, store: TVSessionStore(initialSession: EmbySession(serverURL: "https://server-history.invalid/a/", userID: "user", accessToken: "fixture", deviceID: "fixture", serverID: "fixture", serverKind: .jellyfin, serverVersion: "10.11.11")), rounds: quick())
        await model.start()
        XCTAssertEqual(model.error, RetryRounds.words(.waiting)); XCTAssertFalse(model.busy)
        let first = ServerHistoryProtocol.asked.count
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(ServerHistoryProtocol.asked.count, first, "Nobody sees the page")
        model.rounds.watched = true
        try await eventually("asked again and again") { ServerHistoryProtocol.asked.count > first + 3 }
        XCTAssertTrue(ServerHistoryProtocol.asked.dropFirst(first).allSatisfy { $0.hasSuffix("/a/System/Info/Public") }, "\(ServerHistoryProtocol.asked)")
        XCTAssertFalse(ServerHistoryProtocol.signed.contains { $0.hasSuffix("/System/Info/Public") }, "The question carries no sign-in")
        ServerHistoryProtocol.down = false
        try await eventually("the page comes") { model.error == nil && !model.libraries.isEmpty }
        XCTAssertFalse(model.rounds.active)
    }
    func testAnotherChoiceEndsTheAskingAndARefusalIsNotAskedAgain() async throws {
        let (_, store) = try await setup()
        let model = TVAppModel(fixtureMode: false, store: store, rounds: quick())
        model.rounds.watched = true
        await model.start(); model.openServerSettings()
        await model.connectRememberedServer(try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/denied/") }))
        XCTAssertFalse(model.rounds.active); XCTAssertNotNil(model.error)
        ServerHistoryProtocol.down = true; defer { ServerHistoryProtocol.down = false }
        let other = try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/b/") })
        await model.connectRememberedServer(other)
        XCTAssertTrue(model.rounds.active); XCTAssertEqual(model.connectingServerKey, other.key)
        ServerHistoryProtocol.down = false
        try await eventually("it connects by itself") { model.session?.serverURL.contains("/b/") == true && !model.showServerPicker }
        // A sign-in is never repeated, and the way back from the list ends what was asked there.
        ServerHistoryProtocol.down = true
        model.openServerSettings(); model.selectServer(.selfHosted); model.serverURL = "https://server-history.invalid/b/"
        await model.login(username: "viewer", password: "right")
        XCTAssertFalse(model.rounds.active); XCTAssertEqual(model.error, ServerCheck.words(URLError(.cannotConnectToHost)))
        model.resetServerSelection()
        await model.connectRememberedServer(try XCTUnwrap(model.rememberedServers.first { $0.address.contains("/a/") }))
        XCTAssertTrue(model.rounds.active)
        model.editServer(other)
        XCTAssertFalse(model.rounds.active); XCTAssertNil(model.error)
    }

    func testAnExpiredSignInLeadsToTheFormOfItsServerAndStaysUntilTheNewOne() async throws {
        let (model, store) = try await setup()
        XCTAssertTrue(TVAppModel.signInExpired(EmbyClientError.unauthorized.localizedDescription))
        model.signInAgain()
        XCTAssertTrue(model.showServerPicker); XCTAssertEqual(model.serverMode, .selfHosted)
        XCTAssertEqual(model.serverURL, "https://server-history.invalid/a/")
        XCTAssertNotNil(try store.load())
        model.closeServerSettings()
        XCTAssertTrue(model.isAuthenticated)
        // Signed out, the server stays in the list, and the list says what connecting asks for.
        let here = try XCTUnwrap(model.rememberedServers.first { $0.key == model.currentServerKey })
        XCTAssertFalse(model.needsSignIn(here))
        await model.logout()
        XCTAssertTrue(model.needsSignIn(try XCTUnwrap(model.rememberedServers.first { $0.key == here.key })))
    }
}
private final class ServerHistoryProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "server-history.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if request.url!.path.contains("/slow/") { DispatchQueue.global().asyncAfter(deadline: .now() + 0.12) { self.reply() } }
        else { reply() }
    }
    private func reply() {
        let url = request.url!, info = url.path.hasSuffix("/System/Info/Public")
        Self.asked.append(url.absoluteString)
        if request.value(forHTTPHeaderField: "Authorization")?.contains("Token=") == true || request.value(forHTTPHeaderField: "X-Emby-Token") != nil { Self.signed.append(url.absoluteString) }
        if Self.down { client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)); return }
        func answer(_ status: Int, _ headers: [String: String] = [:], _ body: String = "") {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
        }
        if url.scheme == "http", url.path.contains("/moved/") { return answer(301, ["Location": "https" + url.absoluteString.dropFirst(4)]) }
        if url.path.contains("/elsewhere/") { return answer(302, ["Location": "https://other.invalid/System/Info/Public"]) }
        if url.path.hasSuffix("/Users/AuthenticateByName") {
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open(); var buffer = [UInt8](repeating: 0, count: 4096)
                while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { body.append(buffer, count: count) }
            }
            guard String(decoding: body, as: UTF8.self).contains("\"right\"") else { return answer(401) }
            return answer(200, [:], "{\"User\":{\"Id\":\"user\"},\"AccessToken\":\"new\",\"ServerId\":\"fixture\"}")
        }
        let status = url.path.contains("/denied/") && !info ? 403 : 200
        let body = url.path.hasSuffix("Views") ? "{\"Items\":[{\"Id\":\"library\",\"Name\":\"Movies\",\"Type\":\"CollectionFolder\",\"CollectionType\":\"movies\"}]}" : info ? "{\"Id\":\"fixture\",\"Version\":\"10.11.11\",\"ServerName\":\"History fixture\"}" : "{\"Items\":[],\"TotalRecordCount\":0}"
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    nonisolated(unsafe) static var asked: [String] = [], signed: [String] = [], down = false
}
