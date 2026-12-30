import AppleCore
import SwiftUI
import UIKit

/// The pages of 上报问题 and 我的报错, over a film, a page or the settings.
struct TVReportView: View {
    @ObservedObject var flow: TVReport
    let leave: () -> Void
    @State private var words = ""
    @FocusState private var focused: String?
    @Environment(\.tvAccent) private var accent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title).font(.system(size: 46, weight: .bold)).accessibilityIdentifier("tv.report.title")
                content
            }
            .frame(maxWidth: 1240, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 64)
            .font(.system(size: 27))
        }
        // Another page begins at its top, with its own first choice.
        .id(flow.page)
        .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        .tint(accent.color)
        .onExitCommand { back() }
        .onChange(of: flow.page, initial: true) { _, page in if page == .words { words = flow.report?.more ?? "" }; settle() }
        // What a page waits for has come, or it says something else now.
        .onChange(of: state) { _, _ in settle() }
    }
    private func back() { if !flow.back() { leave() } }
    private var state: String { "\(String(describing: flow.possible)) \(flow.problem ?? "") \(flow.recent?.count ?? -1) \(flow.recentProblem ?? "") \(String(describing: flow.report?.stage)) \(String(describing: flow.report?.log)) \(flow.own.count) \(flow.ownLoading)" }
    private var title: String {
        switch flow.page {
        case .works, .kinds: "上报问题"
        case .check: "确认内容"
        case .words: "补充说明"
        case .log: "诊断日志"
        case .own: "我的报错"
        case .mine(let at): flow.own.indices.contains(at) ? FaultReport.state(flow.own[at]) : "我的报错"
        }
    }
    /// The remote stands on what the page is for.
    private func settle() {
        let target: String
        switch flow.page {
        case .works: target = flow.recentProblem != nil ? "reload" : flow.recent == nil ? "busy" : "general"
        case .kinds: target = FaultKind.playback.rawValue + "0"
        case .check: target = flow.report?.stage == .sending ? "busy" : flow.report?.needsLogin == true || flow.report?.stage != .sent ? "send" : flow.report?.log == .failed ? "retry" : "done"
        case .words: target = "field"
        case .log: target = "log0"
        case .own: target = flow.own.isEmpty ? (flow.ownProblem == nil ? "leave" : "again") : "own0"
        case .mine: target = "leave"
        }
        let stand = !obstacle ? target : flow.problem != nil ? "again" : "leave"
        Task { await Task.yield(); focused = stand }
    }
    /// Something stands in the way of any report.
    private var obstacle: Bool {
        switch flow.page { case .works, .kinds: flow.problem != nil || flow.possible != true; default: false }
    }

    @ViewBuilder private var content: some View {
        if obstacle {
            if let problem = flow.problem { text(problem); button("again", "重试") { flow.ask() } }
            else if flow.possible == nil { busy("正在连接报错服务…"); button("leave", "返回", action: back) }
            else { text(FaultReport.unavailable); button("leave", "返回", action: back) }
        } else {
            switch flow.page {
            case .works: works
            case .kinds: kinds
            case .check: check
            case .words: writing
            case .log: log
            case .own: own
            case .mine(let at): if flow.own.indices.contains(at) { mine(flow.own[at]) }
            }
        }
    }

    // MARK: What it is about

    @ViewBuilder private var works: some View {
        if let problem = flow.recentProblem { text(problem); button("reload", "重试") { flow.readRecent() } }
        else if let recent = flow.recent {
            if let first = recent.first {
                head("哪部作品出了问题？")
                button("general", "和具体作品无关", note: "应用、遥控器、整个媒体库的问题") { flow.about(first, general: true) }
                head("最近看过")
                ForEach(Array(recent.enumerated()), id: \.offset) { at, item in
                    button("work\(at)", TVReport.name(item), note: TVReport.episode(item)) { flow.about(item) }
                }
                text("别的作品：播放它，按下遥控器显示播放控制，选「更多」里的「上报问题」。", quiet: true)
            } else { text("媒体库里还没有作品，暂时不能上报。"); button("general", "返回", action: back) }
        } else { waiting("正在读取最近看过的作品…") }
    }

    @ViewBuilder private var kinds: some View {
        ForEach(FaultKind.allCases, id: \.rawValue) { kind in
            head(kind.title)
            ForEach(Array(kind.texts.enumerated()), id: \.offset) { at, text in button(kind.rawValue + "\(at)", text) { flow.choose(kind, text) } }
        }
        button("own", "都不是，自己写") { flow.chooseOwn() }.padding(.top, 16)
    }

    // MARK: What is sent

    @ViewBuilder private var check: some View {
        if let report = flow.report {
            switch report.stage {
            case .sending: waiting("正在提交…")
            case .sent: sent(report)
            case .writing:
                head("将发送给服务器的管理员")
                if !report.general, let item = report.subject.item {
                    text([TVReport.name(item), TVReport.episode(item), report.subject.position.flatMap { $0 >= 1 ? "播放到 " + TVMedia.time($0) : nil }].compactMap { $0 }.joined(separator: "\n"))
                }
                text("\(report.kind?.title ?? "")：\(report.description.isEmpty ? "还没有写" : report.description)").accessibilityIdentifier("tv.report.words")
                text("设备：\(TVDeviceFacts.model)，应用版本 \(AppVersion.current)", quiet: true)
                if let problem = report.problem { text(problem, warning: true).accessibilityIdentifier("tv.report.problem") }
                button("send", report.problem == nil ? "发送" : "重新发送", note: report.ready ? nil : "请先写一句说明") { flow.send() }
                button("more", report.more.isEmpty ? "补充说明" : "修改补充说明", note: report.more.isEmpty ? "可以不写" : nil) { flow.open(.words) }
                button("log", "附带诊断日志", note: report.gathering ? "正在整理…" : report.logText == nil ? "现在没有可用的日志" : "最近 10 分钟的播放记录和设备能力，已去掉服务器地址和登录信息，只有你和管理员能看",
                       mark: report.withLog) { report.attach(!report.withLog) }
                if report.withLog, report.logText != nil { button("read", "查看日志内容") { flow.open(.log) } }
            }
        }
    }
    @ViewBuilder private func sent(_ report: FaultReport) -> some View {
        text("报错已提交。").accessibilityIdentifier("tv.report.sent")
        switch report.log {
        case .none: EmptyView()
        case .sending: busy("正在附带日志…")
        case .sent: text("诊断日志已附带。", quiet: true).accessibilityIdentifier("tv.report.logged")
        case .failed:
            text((report.problem ?? "") + "报错本身已经提交，可以只重试日志。", warning: true)
            button("retry", "重试日志附件") { report.retryLog() }
        case .lost: text((report.problem ?? "") + "报错本身已经提交。", warning: true)
        }
        text("管理员的处理结果在「播放设置 → 诊断与关于 → 我的报错」里查看。", quiet: true)
        button("done", "完成", action: leave)
    }
    @ViewBuilder private var writing: some View {
        text("什么时候发生、怎样重现。可以用 iPhone 或 iPad 输入。", quiet: true)
        TextField("补充说明", text: $words).focused($focused, equals: "field").accessibilityIdentifier("tv.report.field")
            // Kept at once, also when the viewer leaves with Back.
            .onChange(of: words) { _, words in flow.report?.write(words) }
        button("ok", "写好了", action: back)
        button("clear", "不写了") { words = ""; flow.report?.write(""); back() }
    }

    @ViewBuilder private var log: some View { TVLogLines(text: flow.report?.logText ?? "", focused: $focused) }

    // MARK: What became of earlier ones

    @ViewBuilder private var own: some View {
        ForEach(Array(flow.own.enumerated()), id: \.offset) { at, report in
            button("own\(at)", FaultReport.work(report), note: [FaultKind.title(report["category"].string), TVReport.time(report["createdAt"])].compactMap { $0 }.joined(separator: " · ") + "\n" + FaultReport.text(report),
                   value: FaultReport.state(report)) { flow.open(.mine(at)) }
        }
        if let problem = flow.ownProblem {
            text(problem, warning: true)
            if problem == FaultReport.unavailable { button("again", "返回", action: back) } else { button("again", "重试") { flow.readOwn() } }
        } else if flow.ownLoading { busy("正在读取…") }
        else if flow.ownNext != nil { button("next", "更早的报错") { flow.readOwn() } }
        else if flow.own.isEmpty, flow.ownRead { text("还没有提交报错。") }
        if flow.own.isEmpty, flow.ownProblem == nil { button("leave", "返回", action: back) }
    }
    @ViewBuilder private func mine(_ report: JSONValue) -> some View {
        text(FaultReport.work(report) + "\n" + [FaultKind.title(report["category"].string), TVReport.time(report["createdAt"])].compactMap { $0 }.joined(separator: " · "), quiet: true)
        head("我写的"); text(FaultReport.text(report))
        head("修复结果")
        text(report["resolution"].string.flatMap { $0.isEmpty ? nil : $0 } ?? (report["status"].string == "resolved" ? "已修复，管理员没有留下说明。" : "管理员还没有处理。")).accessibilityIdentifier("tv.report.resolution")
        if let time = TVReport.time(report["resolvedAt"]) { text("处理时间 " + time, quiet: true) }
        button("leave", "返回", action: back)
    }

    // MARK: Lines

    private func head(_ title: String) -> some View { Text(title).font(.system(size: 24, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 18) }
    private func text(_ text: String, quiet: Bool = false, warning: Bool = false) -> some View {
        Text(text).foregroundStyle(warning ? AnyShapeStyle(.yellow) : quiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14)
    }
    private func busy(_ text: String) -> some View { HStack(spacing: 18) { ProgressView(); Text(text).foregroundStyle(.secondary) }.padding(.horizontal, 14) }
    /// All there is on the page: the focus stays on it, for Back reaches a page only through what has the focus in it.
    private func waiting(_ text: String) -> some View { busy(text).focusable().focused($focused, equals: "busy") }
    private func button(_ id: String, _ title: String, note: String? = nil, value: String? = nil, mark: Bool? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 20) {
                if let mark { Image(systemName: mark ? "checkmark.square.fill" : "square") }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                    if let note, !note.isEmpty { Text(note).font(.system(size: 21)).opacity(0.65).lineLimit(3).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 16)
                if let value { Text(value).opacity(0.7) }
            }
            .padding(.vertical, 8)
        }
        .buttonStyle(TVAnimeRowStyle()).focusEffectDisabled()
        .focused($focused, equals: id).accessibilityIdentifier("tv.report." + id)
        .accessibilityValue(mark.map { $0 ? "已选" : "未选" } ?? value ?? "")
    }
}

/// A log, the newest first: that is where the fault is. The remote moves by some lines at a time.
struct TVLogLines: View {
    let text: String
    let focused: FocusState<String?>.Binding
    var body: some View {
        let lines = Array(text.split(separator: "\n").reversed()), parts = stride(from: 0, to: lines.count, by: 6).map { lines[$0..<min($0 + 6, lines.count)].joined(separator: "\n") }
        LazyVStack(alignment: .leading, spacing: 4) {
            Text("新的在前").font(.system(size: 21)).foregroundStyle(.secondary)
            ForEach(Array(parts.enumerated()), id: \.offset) { at, part in
                Text(part).font(.system(size: 19, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(focused.wrappedValue == "log\(at)" ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .focusable().focused(focused, equals: "log\(at)").accessibilityIdentifier("tv.log.\(at)")
            }
        }
    }
}

/// 诊断日志 on a page of its own, for a photograph where no report can be made.
struct TVLogView: View {
    let read: () async -> String
    @State private var text: String?
    @FocusState private var focused: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("诊断日志").font(.system(size: 46, weight: .bold))
                Text("这台 Apple TV 的解码能力和最近 10 分钟的播放记录，不含服务器地址和账号。只显示在屏幕上。").foregroundStyle(.secondary)
                if let text { TVLogLines(text: text, focused: $focused) } else { ProgressView() }
            }
            .font(.system(size: 25)).padding(64)
        }
        .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        .onExitCommand { dismiss() }
        .task { text = await read(); await Task.yield(); focused = "log0" }
    }
}
