import AppleCore
import Combine
import Foundation

/// 上报问题 as pages one after another: what is wrong, chosen from ready words; what will be sent; that it was. Without a
/// work to begin with the viewer says first what it is about. 我的报错 lists what became of earlier ones. The report goes to
/// the people who run the server the viewer is signed in to; the Android television edition has the same (ReportFlow.kt).
@MainActor final class TVReport: ObservableObject, Identifiable {
    enum Page: Hashable { case works, kinds, check, words, log, own, mine(Int) }
    static let works: Set<String> = ["Movie", "Series", "Episode"]

    let id = UUID()
    @Published private(set) var pages: [Page]
    /// nil where the server is none the service knows of.
    @Published private(set) var report: FaultReport?
    /// Whether reports can be made here; nil while it is asked.
    @Published private(set) var possible: Bool?
    @Published private(set) var problem: String?
    /// 最近看过, for a report that begins without a work.
    @Published private(set) var recent: [JSONValue]?
    @Published private(set) var recentProblem: String?
    /// The viewer's own reports, the newest first.
    @Published private(set) var own: [JSONValue] = []
    @Published private(set) var ownLoading = false
    @Published private(set) var ownProblem: String?
    @Published private(set) var ownNext: String?
    @Published private(set) var ownRead = false

    private let service: (any FaultService)?
    private let client: (any TVReportLibrary)?
    private let snapshot: @Sendable () async -> JSONValue?
    /// Says what became of a report whose page the viewer has left.
    private let say: (String) -> Void
    private var closed = false
    /// Its own page has shown that the report went out.
    private var seen = false
    /// Since when that page shows what became of it. Whoever leaves within `reading` seconds has not read it.
    private var shownAt: Date?
    var reading: TimeInterval = 1
    private var watching: AnyCancellable?
    private var asking: Task<Void, Never>?
    var page: Page { pages.last ?? .kinds }

    init(service: (any FaultService)?, client: (any TVReportLibrary)?, subject: FaultSubject = FaultSubject(), own: Bool = false, version: String, platform: String,
         snapshot: @escaping @Sendable () async -> JSONValue?, say: @escaping (String) -> Void) {
        self.service = service; self.client = client; self.snapshot = snapshot; self.say = say
        pages = [own ? .own : Self.works.contains(subject.item?["Type"].string ?? "") ? .kinds : .works]
        if own { readOwn(); return }
        if let service { follow(FaultReport(service: service, subject: subject, version: version, platform: platform, snapshot: snapshot)) }
        ask()
        if page == .works { readRecent() }
    }
    private func follow(_ next: FaultReport) {
        report = next; seen = false; shownAt = nil
        // Published says so before the change: looked at once it is made.
        watching = next.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.look() }
        // Holds on to this until it is settled: the viewer who has left the page by then is told all the same.
        next.settled = { [self, weak next] outcome in
            guard let next else { return }
            let here = report === next
            // That it was sent is said once, here or on its page.
            if here && visible { if shownAt == nil || next.problem != nil { shownAt = Date() } } else if !(here && seen && next.problem == nil) { say(outcome) }
            if closed || !here { next.settled = nil }
        }
    }
    private var visible: Bool { !closed && page == .check }
    private func look() { if visible, report?.stage == .sent { seen = true; if shownAt == nil { shownAt = Date() } }; objectWillChange.send() }
    /// Its page goes away. What came only just before is said once more, or once it is known altogether.
    private func turnAway() {
        guard visible, let shownAt, Date().timeIntervalSince(shownAt) < reading else { return }
        if let outcome = report?.outcome { say(outcome) } else { seen = false }
    }

    func ask() {
        guard let service else { possible = false; return }
        possible = nil; problem = nil
        asking?.cancel()
        asking = Task { [weak self] in
            do { let answer = try await service.privateAvailable(); if !Task.isCancelled { self?.possible = answer } }
            catch { if !Task.isCancelled { self?.problem = "连不上报错服务，请检查网络后重试。" } }
        }
    }
    func readRecent() {
        guard let client else { recent = []; return }
        recent = nil; recentProblem = nil
        Task { [weak self] in
            do { let items = try await client.lastPlayed(); self?.recent = items } catch { self?.recentProblem = "暂时读不到最近看过的作品。" }
        }
    }

    // MARK: The pages

    func open(_ page: Page) { if self.page != page { pages.append(page) } }
    /// Back by one page; false on the first one, which is left altogether.
    func back() -> Bool { guard pages.count > 1 else { return false }; turnAway(); pages.removeLast(); return true }
    /// The page is left; what is on its way goes on to its end.
    func close() {
        turnAway(); closed = true
        // Nothing is on its way: nobody has to be told any more.
        if let report, report.stage == .writing || report.outcome != nil { report.settled = nil }
    }

    /// What is chosen after a report went out is another one.
    private var writing: FaultReport? {
        guard let report else { return nil }
        let next = report.current(snapshot: snapshot)
        if next !== report { follow(next) }
        return next
    }
    func about(_ item: JSONValue, general: Bool = false) { writing?.about(item, general: general); open(.kinds) }
    func choose(_ kind: FaultKind, _ text: String) { writing?.choose(kind, text); open(.check) }
    /// None of the ready words: the viewer writes some.
    func chooseOwn() { writing?.choose(.other, ""); open(.check); open(.words) }
    func send() {
        guard let report else { return }
        if report.ready { seen = false; shownAt = nil; report.send() } else { open(.words) }
    }

    func readOwn() {
        guard !ownLoading else { return }
        guard let service else { ownProblem = FaultReport.unavailable; ownRead = true; return }
        ownLoading = true; ownProblem = nil
        Task { [weak self, ownNext] in
            do {
                guard try await service.privateAvailable() else { self?.ownProblem = FaultReport.unavailable; self?.ownLoading = false; self?.ownRead = true; return }
                let page = try await service.ownReports(cursor: ownNext)
                guard let self else { return }
                let known = Set(own.map { $0["id"].string })
                own += (page["items"].array ?? []).filter { !known.contains($0["id"].string) }
                self.ownNext = page["nextCursor"].string.flatMap { $0.isEmpty ? nil : $0 }; ownRead = true
            } catch {
                self?.ownProblem = switch (error as? CommunityError)?.status {
                case 401: "媒体服务器的登录已经失效，请重新登录服务器。"
                case 429: error.localizedDescription
                default: "暂时读不到报错记录，请检查网络后重试。"
                }
            }
            self?.ownLoading = false
        }
    }

    // MARK: Words

    static func name(_ item: JSONValue) -> String { "《" + (item["SeriesName"].string ?? TVMedia.title(item)) + "》" }
    /// S01E05 · 名字
    static func episode(_ item: JSONValue) -> String? {
        item["SeriesName"].string == nil ? nil : [TVMedia.episodeLabel(item), TVMedia.title(item)].compactMap { $0 }.joined(separator: " · ")
    }
    static func time(_ value: JSONValue) -> String? {
        guard let text = value.string else { return nil }
        let plain = ISO8601DateFormatter(), exact = ISO8601DateFormatter(); exact.formatOptions.insert(.withFractionalSeconds)
        guard let date = plain.date(from: text) ?? exact.date(from: text) else { return nil }
        let format = DateFormatter(); format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd HH:mm"
        return format.string(from: date)
    }
}

/// Where a report without a work finds one.
protocol TVReportLibrary: Sendable { func lastPlayed() async throws -> [JSONValue] }
extension EmbyClient: TVReportLibrary {
    /// Begun or watched to the end, the last one first; the service wants a work of the library for every report, so without a history any will do.
    func lastPlayed() async throws -> [JSONValue] {
        let query = ["Recursive": "true", "IncludeItemTypes": "Movie,Episode", "Limit": "8"]
        async let begun = resumableItems(query: query).items, watched = items(query: query.merging(["Filters": "IsPlayed", "SortBy": "DatePlayed", "SortOrder": "Descending"]) { $1 }).items
        var seen = Set<String>()
        let all = try await (begun + watched).filter { TVReport.works.contains($0["Type"].string ?? "") && seen.insert($0["Id"].string ?? "").inserted }
        guard all.isEmpty else { return Array(all.sorted { ($0["UserData"]["LastPlayedDate"].string ?? "") > ($1["UserData"]["LastPlayedDate"].string ?? "") }.prefix(12)) }
        return try await items(query: ["Recursive": "true", "IncludeItemTypes": "Movie,Series", "Limit": "1"]).items
    }
}
/// A fixture run sends nothing anywhere: the report is taken here, the first one after `failures` tries.
actor TVReportFixture: FaultService, TVReportLibrary {
    private let items: [JSONValue]
    private var failures: Int, sent: [JSONValue] = []
    init(items: [JSONValue], failures: Int = 0) { self.items = items; self.failures = failures }
    func lastPlayed() async throws -> [JSONValue] { items }
    func privateAvailable() async throws -> Bool { true }
    func report(_ body: JSONValue) async throws -> JSONValue {
        try await Task.sleep(for: .milliseconds(600))
        guard failures == 0 else { failures -= 1; throw CommunityError("NETWORK_UNAVAILABLE") }
        let id = "fixture-\(sent.count + 1)", item = items.first { $0["Id"] == body["itemId"] } ?? .null
        sent.insert(.object(["id": .string(id), "status": .string("pending"), "category": body["category"], "description": body["description"], "createdAt": .string("2026-12-30T12:00:00Z"),
                             "location": .object(["workTitle": item["SeriesName"], "title": item["Name"], "seasonNumber": item["ParentIndexNumber"], "episodeNumber": item["IndexNumber"]])]), at: 0)
        return .object(["report": .object(["id": .string(id)])])
    }
    func attachLog(reportID: String, log: JSONValue) async throws { try await Task.sleep(for: .milliseconds(400)) }
    func ownReports(cursor: String?) async throws -> JSONValue {
        .object(["items": .array(sent + [.object(["id": .string("fixture-0"), "status": .string("resolved"), "category": .string("subtitle_error"), "description": .string("字幕和声音对不上"),
            "createdAt": .string("2026-12-20T12:00:00Z"), "resolvedAt": .string("2026-12-21T12:00:00Z"), "resolution": .string("已经换成时间轴正确的字幕。"),
            "location": .object(["workTitle": .string("星海纪事"), "seasonNumber": .number(1), "episodeNumber": .number(1)])])])])
    }
}
