import Combine
import Foundation

/// The kinds of trouble the service knows, each with what is most often wrong: a remote control is no keyboard.
public enum FaultKind: String, Sendable, CaseIterable {
    case playback = "playback_error", missing = "subtitle_missing", wrong = "subtitle_error", other = "other"
    public var title: String {
        switch self { case .playback: "播放错误"; case .missing: "字幕缺失"; case .wrong: "字幕错误"; case .other: "其他问题" }
    }
    public var texts: [String] {
        switch self {
        case .playback: ["视频打不开，提示无法播放", "一直在加载，很久没有画面", "有声音，没有画面", "有画面，没有声音", "画面卡顿、掉帧", "声音和画面对不上", "颜色不对：发灰、太暗或太亮", "播放中途自己停了"]
        case .missing: ["选了字幕，画面上不显示", "没有中文字幕", "缺少需要的字幕"]
        case .wrong: ["字幕和声音对不上", "字幕不是这部作品的", "字幕乱码或缺字", "字幕的大小或位置不对"]
        case .other: ["弹幕不对，或者没有弹幕", "片名、海报或简介不对", "遥控器的按键没有反应", "应用卡住或自己退出"]
        }
    }
    public static func title(_ id: String?) -> String { (id.flatMap(FaultKind.init) ?? .other).title }
}

/// What a report is about. Without an item the viewer has to say. The position is in seconds.
public struct FaultSubject: Sendable, Equatable {
    public var item: JSONValue?, position: Double?, sourceID: String?, subtitle: Int?
    public init(item: JSONValue? = nil, position: Double? = nil, sourceID: String? = nil, subtitle: Int? = nil) {
        self.item = item; self.position = position; self.sourceID = sourceID; self.subtitle = subtitle
    }
}

public protocol FaultService: Sendable {
    func report(_ body: JSONValue) async throws -> JSONValue
    func attachLog(reportID: String, log: JSONValue) async throws
    /// Whether the service takes reports from this server's viewers.
    func privateAvailable() async throws -> Bool
    func ownReports(cursor: String?) async throws -> JSONValue
}
extension CommunityClient: FaultService {}

/// One report on its way to the people who run the known server. The log goes after it as a file of its own: that it
/// did not get there never makes the report look lost. `snapshot` is the log of the moment the viewer asked for the
/// page. The Android television edition does the same (FaultReport.kt).
@MainActor public final class FaultReport: ObservableObject {
    public enum Stage: Sendable { case writing, sending, sent }
    /// failed: can be tried again.
    public enum Log: Sendable { case none, sending, sent, failed, lost }

    @Published public private(set) var subject: FaultSubject
    @Published public private(set) var kind: FaultKind?
    @Published private var text = ""
    @Published public private(set) var more = ""
    @Published public private(set) var withLog = true
    /// Still being put together; without a text there is none.
    @Published public private(set) var gathering = true
    @Published public private(set) var logText: String?
    @Published public private(set) var stage = Stage.writing
    @Published public private(set) var log = Log.none
    /// Why it was not sent, or why the log was not.
    @Published public private(set) var problem: String?
    /// The media server's sign-in is not taken any more: the viewer has to sign in there again.
    @Published public private(set) var needsLogin = false
    /// The viewer named no work: the service wants one all the same, so another one carries the report and the words say so.
    @Published public private(set) var general = false
    /// Told when a step is over, with what became of the report once that is certain.
    public var settled: ((String) -> Void)?

    private let service: any FaultService, version: String, platform: String
    private let snapshot: Task<JSONValue?, Never>
    /// An unanswered attempt sent again with the same words is the same report.
    private var attempt: (body: JSONValue, id: String)?
    private var reportID: String?, file: JSONValue?

    public init(service: any FaultService, subject: FaultSubject, version: String, platform: String, snapshot: @escaping @Sendable () async -> JSONValue?) {
        self.service = service; self.subject = subject; self.version = version; self.platform = platform
        self.snapshot = Task { await snapshot() }
        Task { [weak self] in
            guard let gathered = await self?.snapshot.value ?? nil, let text = gathered["logText"].string, !text.isEmpty else { self?.gathering = false; self?.withLog = false; return }
            self?.logText = text; self?.gathering = false
        }
    }

    public var description: String { [general ? Self.general : "", text, more].filter { !$0.isEmpty }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
    public var ready: Bool { stage == .writing && kind != nil && subject.item != nil && description.unicodeScalars.count >= 3 }
    /// What became of it, for a viewer who has left its page; nil as long as that is open.
    public var outcome: String? {
        if stage == .writing { return problem == nil ? nil : "刚才的报错没有提交成功，请从「上报问题」再报一次。" }
        if stage == .sending || log == .sending || withLog && log == .none { return nil }
        return problem == nil ? "报错已提交。" : "报错已提交，但诊断日志没有附上。"
    }
    /// The one to write now: this one until it goes out, then another about the same; what was sent goes its own way.
    public func current(snapshot: @escaping @Sendable () async -> JSONValue?) -> FaultReport {
        guard stage != .writing else { return self }
        let next = FaultReport(service: service, subject: subject, version: version, platform: platform, snapshot: snapshot)
        next.general = general
        return next
    }

    public func choose(_ kind: FaultKind, _ text: String) { guard stage == .writing else { return }; self.kind = kind; self.text = text; problem = nil }
    public func write(_ words: String) {
        guard stage == .writing else { return }
        more = String(String.UnicodeScalarView(words.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(Self.maxWords))); problem = nil
    }
    public func attach(_ on: Bool) { guard stage == .writing else { return }; withLog = on && (gathering || logText != nil) }
    public func about(_ item: JSONValue, general: Bool = false) { guard stage == .writing else { return }; subject = FaultSubject(item: item); self.general = general; problem = nil }

    /// What goes to the service besides the words and the log. It takes these five and refuses a report with any other.
    public var context: JSONValue {
        var context: [String: JSONValue] = ["platform": .string(platform), "clientVersion": .string(version)]
        guard !general else { return .object(context) }
        if let position = subject.position, position.isFinite, position >= 0 { context["positionSeconds"] = .number((min(position, 604_800) * 10).rounded() / 10) }
        if let source = subject.sourceID, (1...128).contains(source.utf16.count) { context["mediaSourceId"] = .string(source) }
        if let subtitle = subject.subtitle, (-1...1000).contains(subtitle) { context["subtitleStreamIndex"] = .number(Double(subtitle)) }
        return .object(context)
    }

    public func send() {
        guard ready, let item = subject.item?["Id"].string, let kind else { return }
        let body: [String: JSONValue] = ["itemId": .string(item), "category": .string(kind.rawValue), "description": .string(description), "context": context]
        let id = attempt.flatMap { $0.body == .object(body) ? $0.id : nil } ?? UUID().uuidString.lowercased()
        attempt = (.object(body), id)
        stage = .sending; problem = nil; needsLogin = false
        // Sent to its end, also when the viewer leaves the page the moment after.
        Task {
            do {
                reportID = try await service.report(.object(body.merging(["clientRequestId": .string(id)]) { $1 }))["report"]["id"].string
                stage = .sent
            } catch { stage = .writing; problem = Self.words(error); needsLogin = (error as? CommunityError)?.status == 401 }
            if stage == .sent, withLog {
                log = .sending
                file = await snapshot.value.flatMap { Self.attachment($0, text: $0["logText"].string ?? "", truncated: $0["truncated"].bool == true) }
                await upload()
            }
            if let outcome { settled?(outcome) }
        }
    }
    public func retryLog() {
        guard log == .failed else { return }
        log = .sending
        Task { await upload(); if let outcome { settled?(outcome) } }
    }
    private static func attachment(_ from: JSONValue, text: String, truncated: Bool) -> JSONValue? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return .object(["clientRequestId": .string(UUID().uuidString.lowercased()), "capturedAt": from["capturedAt"], "truncated": .bool(truncated), "logText": .string(text)])
    }
    private func upload() async {
        guard let reportID, file != nil else { log = .lost; problem = "这次没有可用的日志。"; return }
        log = .sending; problem = nil
        for shorter in 0...3 {
            guard let sending = file else { break }
            do { try await service.attachLog(reportID: reportID, log: sending); log = .sent; file = nil; break }
            catch {
                let status = (error as? CommunityError)?.status ?? 0
                // The service measures it again after hiding what is private; its newer half goes instead.
                if status == 413, shorter < 3, let half = Self.newerHalf(sending) { file = half; continue }
                problem = status == 429 ? Self.words(error) : "日志没有送到。"
                log = status == 0 || status == 429 || status >= 500 ? .failed : .lost
                break
            }
        }
    }
    private static func newerHalf(_ sent: JSONValue) -> JSONValue? {
        let text = Array((sent["logText"].string ?? "").utf8)
        guard text.count >= 4096, let cut = text[(text.count / 2)...].firstIndex(of: 10), cut < text.count - 1 else { return nil }
        return attachment(sent, text: String(decoding: text[(cut + 1)...], as: UTF8.self), truncated: true)
    }

    /// Beside the ready words the service takes 2000 characters in all.
    public static let maxWords = 1900
    public static func words(_ error: any Error) -> String {
        guard let error = error as? CommunityError else { return "报错没有提交，请稍后重试。" }
        if error.status == 429 { return error.localizedDescription }
        if error.status == 401 { return "媒体服务器的登录已经失效，请重新登录服务器后再上报。" }
        if error.code == "SERVER_NOT_ALLOWED" { return unavailable }
        if error.status == 404 || error.status == 403 { return "服务器上找不到这部作品，或者当前用户不能访问它。" }
        if error.code == "IDEMPOTENCY_CONFLICT" { return "内容已经变更，请返回后重新填写。" }
        if error.code == "INVALID_REQUEST" { return "内容没有被接受，请换一种写法后重试。" }
        return "连不上报错服务，报错没有提交。请检查网络后重试。"
    }
    public static let unavailable = "当前服务器不能直接上报。媒体的问题请告诉这个服务器的管理员；应用的问题请到 GitHub 的 Tigerest/Tigerest-Theater 提交 Issue，附上「设置 → 诊断与关于 → 诊断日志」的照片。"
    /// The state of one of the viewer's own reports, in words.
    public static func state(_ report: JSONValue) -> String { report["status"].string == "resolved" ? "已修复" : "待处理" }
    /// At the head of a report that is about no work in particular.
    private static let general = "（和具体作品无关）"
    /// What the viewer wrote, without that.
    public static func text(_ report: JSONValue) -> String {
        let text = report["description"].string ?? ""
        return (text.hasPrefix(general) ? String(text.dropFirst(general.count)) : text).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// 名字 第 1 季 第 2 集, as far as it is known.
    public static func work(_ report: JSONValue) -> String {
        if report["description"].string?.hasPrefix(general) == true { return "和具体作品无关" }
        let place = report["location"]
        guard place.object != nil else { return "作品已不可访问" }
        let name = [place["workTitle"].string, place["title"].string].compactMap { $0 }.first { !$0.isEmpty } ?? "未命名作品"
        func number(_ key: String) -> Int? { place[key].number.flatMap { Int(exactly: $0) } }
        return [name, number("seasonNumber").map { "第 \($0) 季" }, number("episodeNumber").map { "第 \($0) 集" }].compactMap { $0 }.joined(separator: " ")
    }
}
