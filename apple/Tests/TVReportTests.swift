import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// 上报问题 page by page, with a service in place of the real one.
@MainActor final class TVReportTests: XCTestCase {
    private actor Service: FaultService {
        var sent: [JSONValue] = [], logs = 0, possible = true, down = false, held = false, pages: [JSONValue] = []
        func set(possible: Bool = true, down: Bool = false, held: Bool = false) { self.possible = possible; self.down = down; self.held = held }
        func give(_ pages: [JSONValue]) { self.pages = pages }
        func privateAvailable() async throws -> Bool { if down { throw CommunityError("NETWORK_UNAVAILABLE") }; return possible }
        func report(_ body: JSONValue) async throws -> JSONValue {
            while held { try await Task.sleep(for: .milliseconds(5)) }
            if down { throw CommunityError("NETWORK_UNAVAILABLE") }
            sent.append(body); return .object(["report": .object(["id": .string("r\(sent.count)")])])
        }
        func attachLog(reportID: String, log: JSONValue) async throws { logs += 1 }
        func ownReports(cursor: String?) async throws -> JSONValue { pages.isEmpty ? .object(["items": .array([])]) : pages.removeFirst() }
    }
    private struct Library: TVReportLibrary { let items: [JSONValue]; func lastPlayed() async throws -> [JSONValue] { items } }
    private let film: JSONValue = .object(["Id": .string("film"), "Name": .string("星海远航"), "Type": .string("Movie")])
    private let episode: JSONValue = .object(["Id": .string("e2"), "Name": .string("群星之间"), "Type": .string("Episode"), "SeriesName": .string("星海纪事"), "ParentIndexNumber": .number(1), "IndexNumber": .number(2)])
    private var said: [String] = []
    private func flow(_ service: Service?, _ subject: FaultSubject = FaultSubject(), own: Bool = false) -> TVReport {
        TVReport(service: service, client: Library(items: [episode, film]), subject: subject, own: own, version: "3.5.1", platform: "tvOS",
                 snapshot: { .object(["logText": .string("a line\n"), "capturedAt": .string("2026-12-30T00:00:00Z"), "truncated": .bool(false)]) }, say: { [weak self] in self?.said.append($0) })
    }
    private func eventually(_ message: String = "Expected state never arrived", _ condition: () async -> Bool) async throws {
        for _ in 0..<300 { if await condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        XCTFail(message)
    }

    func testAFilmsReportIsChosenCheckedAndSent() async throws {
        let service = Service(), flow = flow(service, FaultSubject(item: film, position: 90))
        XCTAssertEqual(flow.page, .kinds, "What it is about is known")
        try await eventually { flow.possible == true }
        flow.choose(.playback, "画面卡顿、掉帧")
        XCTAssertEqual(flow.page, .check)
        flow.send()
        try await eventually { flow.report?.log == .sent }
        XCTAssertEqual(flow.page, .check, "The same page says what became of it")
        let count = await service.sent.count
        XCTAssertEqual(count, 1)
        flow.reading = 0; flow.close()
        XCTAssertEqual(said, [], "It was said on its page")
    }

    func testWhatCameOnlyJustBeforeLeavingIsSaidOnceMore() async throws {
        let service = Service()
        func sent(down: Bool = false, _ until: (TVReport) -> Bool) async throws -> TVReport {
            said = []
            let flow = flow(service, FaultSubject(item: film)); flow.reading = 60
            try await eventually { flow.possible == true }
            await service.set(down: down)
            flow.choose(.playback, "画面卡顿、掉帧"); flow.send()
            try await eventually { until(flow) }
            return flow
        }
        let left = try await sent { $0.report?.log == .sent }
        left.close(); left.close()
        XCTAssertEqual(said, ["报错已提交。"])
        let back = try await sent { $0.report?.log == .sent }
        XCTAssertTrue(back.back()); back.close()
        XCTAssertEqual(said, ["报错已提交。"])
        let failed = try await sent(down: true) { $0.report?.problem != nil }
        try await Task.sleep(for: .milliseconds(20))
        failed.close()
        XCTAssertEqual(said, ["刚才的报错没有提交成功，请从「上报问题」再报一次。"])
    }

    func testWhoeverLeavesIsToldWhatBecameOfIt() async throws {
        let service = Service()
        await service.set(held: true)
        // The page is gone, and nobody holds on to it.
        do {
            let flow = flow(service, FaultSubject(item: film))
            try await eventually { flow.possible == true }
            flow.choose(.other, "应用卡住或自己退出"); flow.send(); flow.close()
        }
        XCTAssertEqual(said, [])
        await service.set()
        try await eventually { self.said == ["报错已提交。"] }
        let logs = await service.logs
        XCTAssertEqual(logs, 1, "The log went too")
        // Not sent.
        said = []
        await service.set(held: true)
        do {
            let flow = flow(service, FaultSubject(item: film))
            try await eventually { flow.possible == true }
            flow.choose(.other, "应用卡住或自己退出"); flow.send(); _ = flow.back()
            await service.set(down: true)
            try await eventually { !self.said.isEmpty }
            XCTAssertEqual(said, ["刚才的报错没有提交成功，请从「上报问题」再报一次。"])
            flow.close()
        }
    }

    func testTheSecondReportIsANewOne() async throws {
        let service = Service(), flow = flow(service, FaultSubject(item: film))
        try await eventually { flow.possible == true }
        flow.choose(.playback, "画面卡顿、掉帧"); flow.send()
        try await eventually { flow.report?.log == .sent }
        XCTAssertTrue(flow.back())
        flow.choose(.missing, "没有中文字幕")
        XCTAssertEqual(flow.report?.stage, .writing, "It is not said to have been sent already")
        flow.send()
        try await eventually { flow.report?.log == .sent }
        let sent = await service.sent
        XCTAssertEqual(sent.map { $0["description"].string }, ["画面卡顿、掉帧", "没有中文字幕"])
        XCTAssertNotEqual(sent[0]["clientRequestId"], sent[1]["clientRequestId"])
    }

    func testWithoutAWorkTheViewerSaysWhichOne() async throws {
        let service = Service(), flow = flow(service)
        XCTAssertEqual(flow.page, .works)
        try await eventually { flow.recent?.count == 2 && flow.possible == true }
        XCTAssertEqual(TVReport.name(episode), "《星海纪事》"); XCTAssertEqual(TVReport.episode(episode), "S01E02 · 群星之间")
        flow.about(film)
        XCTAssertEqual(flow.page, .kinds)
        XCTAssertTrue(flow.back()); flow.about(episode, general: true)
        flow.chooseOwn()
        XCTAssertEqual(flow.page, .words)
        XCTAssertTrue(flow.back())
        XCTAssertEqual(flow.page, .check)
        XCTAssertEqual(flow.report?.ready, true, "that it is about no work is a description")
        flow.report?.write("首页一直是空的"); flow.send()
        try await eventually { flow.report?.stage == .sent }
        let sent = await service.sent.first
        XCTAssertEqual(sent?["itemId"].string, "e2")
        XCTAssertEqual(sent?["description"].string, "（和具体作品无关）\n首页一直是空的")
        XCTAssertTrue(flow.back() && flow.back()); XCTAssertFalse(flow.back(), "The first page is left altogether")
    }

    func testWhereNoReportCanBeMadeThatIsSaid() async throws {
        XCTAssertEqual(flow(nil, FaultSubject(item: film)).possible, false)
        let service = Service()
        await service.set(possible: false)
        let foreign = flow(service, FaultSubject(item: film))
        try await eventually { foreign.possible == false }
        await service.set(down: true)
        let offline = flow(service, FaultSubject(item: film))
        try await eventually { offline.problem != nil }
        XCTAssertNil(offline.possible)
        await service.set(); offline.ask()
        try await eventually { offline.possible == true && offline.problem == nil }
        let own = flow(nil, own: true)
        XCTAssertEqual(own.ownProblem, FaultReport.unavailable)
    }

    func testTheViewersOwnReportsArePagedWithoutRepeats() async throws {
        let service = Service()
        func report(_ id: String) -> JSONValue { .object(["id": .string(id)]) }
        await service.give([.object(["items": .array([report("3"), report("2")]), "nextCursor": .string("c")]), .object(["items": .array([report("2"), report("1")])])])
        let flow = flow(service, own: true)
        try await eventually { flow.ownRead && !flow.ownLoading }
        XCTAssertEqual(flow.own.count, 2); XCTAssertEqual(flow.ownNext, "c")
        flow.readOwn()
        try await eventually { flow.own.count == 3 && !flow.ownLoading }
        XCTAssertNil(flow.ownNext)
        XCTAssertNotNil(TVReport.time(.string("2026-12-20T12:00:00.123Z"))); XCTAssertNil(TVReport.time(.string("yesterday")))
    }

    func testTheModelGivesAReportItsLogAndSaysWhatBecameOfIt() async throws {
        let model = TVAppModel(fixtureMode: true)
        model.deviceFacts = { ["设备：测试"] }
        await model.start()
        model.openReport(FaultSubject(item: film, position: 5))
        let report = try XCTUnwrap(model.report)
        try await eventually { report.possible == true && report.report?.gathering == false }
        XCTAssertTrue(report.report?.logText?.contains("Device: 设备：测试") == true)
        report.choose(.playback, "有声音，没有画面"); report.send(); model.closeReport()
        XCTAssertNil(model.report)
        try await eventually("The viewer is told on whatever page they are") { model.notice == "报错已提交。" }
        // It is among the viewer's own afterwards.
        let own = model.makeReport(own: true)
        try await eventually { own.own.count == 2 }
        XCTAssertEqual(FaultReport.text(own.own[0]), "有声音，没有画面")
    }
}
