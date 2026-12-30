import Foundation
import Testing
@testable import AppleCore

/// The service as the tests want it.
private actor Desk: FaultService {
    var reports: [JSONValue] = [], logs: [JSONValue] = [], failures: [CommunityError] = [], logFailures: [CommunityError] = []
    func fail(_ error: CommunityError) { failures.append(error) }
    func failLog(_ errors: [CommunityError]) { logFailures = errors }
    func report(_ body: JSONValue) async throws -> JSONValue {
        reports.append(body)
        if !failures.isEmpty { throw failures.removeFirst() }
        return .object(["report": .object(["id": .string("r\(reports.count)")])])
    }
    func attachLog(reportID: String, log: JSONValue) async throws {
        logs.append(log)
        if !logFailures.isEmpty { throw logFailures.removeFirst() }
    }
    func privateAvailable() async throws -> Bool { true }
    func ownReports(cursor: String?) async throws -> JSONValue { .object(["items": .array([])]) }
}

@MainActor @Suite struct FaultReportTests {
    private let item: JSONValue = .object(["Id": .string("film"), "Type": .string("Movie"), "Name": .string("Film")])
    private nonisolated static func log(_ text: String = "a line\n") -> JSONValue { .object(["capturedAt": .string("2026-12-30T00:00:00Z"), "truncated": .bool(false), "logText": .string(text)]) }
    private func make(_ desk: Desk, subject: FaultSubject? = nil, log: JSONValue? = Self.log()) -> FaultReport {
        FaultReport(service: desk, subject: subject ?? FaultSubject(item: item, position: 61.26, sourceID: "source", subtitle: 3), version: "3.5.1", platform: "tvOS") { log }
    }
    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<300 { if condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        Issue.record("The state never came")
    }

    @Test func onlyWhatTheServiceTakesIsSent() async throws {
        let desk = Desk(), report = make(desk)
        #expect(!report.ready)
        report.choose(.playback, FaultKind.playback.texts[0]); report.write("  昨天还可以  ")
        #expect(report.ready && report.description == "视频打不开，提示无法播放\n昨天还可以")
        #expect(report.context == .object(["platform": .string("tvOS"), "clientVersion": .string("3.5.1"), "positionSeconds": .number(61.3), "mediaSourceId": .string("source"), "subtitleStreamIndex": .number(3)]))
        var said: [String] = []
        report.settled = { said.append($0) }
        report.send()
        try await until { report.log == .sent }
        let sent = try #require(await desk.reports.first)
        #expect(Set(sent.object?.keys.map { $0 } ?? []) == ["itemId", "category", "description", "context", "clientRequestId"])
        #expect(sent["itemId"].string == "film" && sent["category"].string == "playback_error")
        #expect(UUID(uuidString: sent["clientRequestId"].string ?? "") != nil)
        let log = try #require(await desk.logs.first)
        #expect(log["logText"].string == "a line\n" && log["clientRequestId"] != sent["clientRequestId"])
        try await until { said == ["报错已提交。"] }
    }

    @Test func theSameReportKeepsItsNumberAndAnotherHasItsOwn() async throws {
        let desk = Desk(), report = make(desk)
        report.choose(.missing, "没有中文字幕")
        await desk.fail(CommunityError("NETWORK_UNAVAILABLE"))
        report.send()
        try await until { report.stage == .writing && report.problem != nil }
        #expect(report.outcome == "刚才的报错没有提交成功，请从「上报问题」再报一次。")
        #expect(report.current { nil } === report, "What is not sent is still being written")
        report.send()
        try await until { report.log == .sent }
        // Another one about the same work is a report of its own: it goes out, and is not only said to have.
        let second = report.current { Self.log() }
        #expect(second !== report && second.stage == .writing && second.kind == nil && second.subject == report.subject)
        second.choose(.missing, "没有中文字幕"); second.send()
        try await until { second.log == .sent }
        let ids = await desk.reports.map { $0["clientRequestId"].string }
        #expect(ids.count == 3 && ids[0] == ids[1] && ids[1] != ids[2])
    }

    @Test func aReportAboutNoWorkSaysSo() async throws {
        let desk = Desk(), report = make(desk, subject: FaultSubject())
        report.choose(.other, "遥控器的按键没有反应")
        #expect(!report.ready, "The service wants a work")
        report.about(item, general: true)
        #expect(report.ready && report.context == .object(["platform": .string("tvOS"), "clientVersion": .string("3.5.1")]))
        let kept: JSONValue = .object(["description": .string(report.description), "location": .object(["title": .string("Film")])])
        #expect(FaultReport.work(kept) == "和具体作品无关" && FaultReport.text(kept) == "遥控器的按键没有反应")
        #expect(FaultReport.work(.object(["location": .object(["workTitle": .string("Show"), "seasonNumber": .number(1), "episodeNumber": .number(2)])])) == "Show 第 1 季 第 2 集")
    }

    @Test func theLogGoesAfterItAndNeverMakesItLookLost() async throws {
        let long = String(repeating: "0123456789 a line of the log\n", count: 400)
        // Too long for the service: the newer half, then half of that.
        var desk = Desk(), report = make(desk, log: Self.log(long))
        report.choose(.playback, "画面卡顿、掉帧")
        await desk.failLog([CommunityError("X", status: 413), CommunityError("X", status: 413)])
        report.send()
        try await until { report.log == .sent }
        let logs = await desk.logs, sizes = logs.map { $0["logText"].string!.utf8.count }
        #expect(sizes.count == 3 && sizes[0] == long.utf8.count && sizes[1] <= sizes[0] / 2 && sizes[2] <= sizes[1] / 2)
        #expect(logs.last?["truncated"].bool == true && logs.last?["logText"].string?.hasPrefix("0123456789") == true)
        // No answer: only the log is sent again.
        desk = Desk(); report = make(desk)
        report.choose(.playback, "画面卡顿、掉帧")
        await desk.failLog([CommunityError("NETWORK_UNAVAILABLE")])
        report.send()
        try await until { report.log == .failed }
        #expect(report.outcome == "报错已提交，但诊断日志没有附上。")
        report.retryLog()
        try await until { report.log == .sent }
        let twice = await desk.logs, once = await desk.reports
        #expect(once.count == 1 && twice.count == 2 && twice[0] == twice[1])
        // Without a log there is none to choose, and none to wait for.
        desk = Desk(); report = make(desk, log: nil)
        try await until { !report.gathering }
        report.attach(true)
        #expect(!report.withLog)
        report.choose(.playback, "画面卡顿、掉帧"); report.send()
        try await until { report.stage == .sent }
        #expect(report.outcome == "报错已提交。" && report.log == .none)
    }

    @Test func whyItWasNotSentIsSaid() async throws {
        let desk = Desk(), report = make(desk)
        report.choose(.wrong, "字幕乱码或缺字")
        await desk.fail(CommunityError("AUTH_INVALID", status: 401))
        report.send()
        try await until { report.problem != nil }
        #expect(report.needsLogin && report.problem == "媒体服务器的登录已经失效，请重新登录服务器后再上报。")
        #expect(FaultReport.words(CommunityError("SERVER_NOT_ALLOWED")) == FaultReport.unavailable)
        #expect(FaultReport.words(CommunityError("NOT_FOUND", status: 404)).hasPrefix("服务器上找不到这部作品"))
        for text in FaultKind.allCases.flatMap(\.texts) { #expect((3...2000).contains(text.unicodeScalars.count)) }
    }

    @Test func aLongLogIsSentWholeAndPutToTheReportsOwnPlace() async throws {
        // Through the real client: other requests stay as small as they were.
        let session = EmbySession(serverURL: "https://media.invalid", userID: "user", accessToken: "token", deviceID: "device", serverID: "0123456789abcdef0123456789abcdef", serverKind: .emby)
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [ReportProtocol.self]
        let client = CommunityClient(emby: session, urlSession: URLSession(configuration: configuration))
        let id = try await client.report(.object(["itemId": .string("film")]))["report"]["id"].string
        #expect(id == "r1")
        let text = String(repeating: "x", count: 900_000)
        try await client.attachLog(reportID: "r1", log: Self.log(text))
        let seen = ReportProtocol.seen.withLock { $0 }
        #expect(seen.map(\.0) == ["GET /capabilities", "POST /reports", "PUT /reports/r1/diagnostics"])
        #expect(seen.last.map { $0.1 > 900_000 } == true)
        await #expect(throws: CommunityError.self) { try await client.attachLog(reportID: "../me", log: .null) }
        await #expect(throws: CommunityError.self) { try await client.report(.object(["description": .string(text)])) }
        await #expect(throws: CommunityError.self) { try await client.attachLog(reportID: "r1", log: Self.log(String(repeating: "x", count: 4_300_000))) }
    }
}

import os
private final class ReportProtocol: URLProtocol, @unchecked Sendable {
    static let seen = OSAllocatedUnfairLock(initialState: [(String, Int)]())
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var size = request.httpBody?.count ?? 0
        if let stream = request.httpBodyStream {
            stream.open(); var buffer = [UInt8](repeating: 0, count: 65536)
            while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 { size += read }
            stream.close()
        }
        let path = request.url!.path.replacingOccurrences(of: #"^.*/community/v\d"#, with: "", options: .regularExpression)
        let entry = ((request.httpMethod ?? "GET") + " " + path, size)
        Self.seen.withLock { $0.append(entry) }
        let data = path == "/capabilities"
            ? #"{"data":{"enabled":true,"auth":["emby-exchange"],"mediaIdentity":"tmdb-aired","embyExchangeServerId":"0123456789abcdef0123456789abcdef"}}"# : #"{"data":{"report":{"id":"r1"}}}"#
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(data.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
}
