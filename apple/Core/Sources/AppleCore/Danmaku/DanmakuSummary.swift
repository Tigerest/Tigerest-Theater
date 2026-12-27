import Foundation
/// The line under the danmaku switch: on or off, and what there is to show for this video. A video with
/// few comments looks the same as one with danmaku switched off. The same words as on Android.
public enum DanmakuSummary {
    public struct Source: Sendable {
        public let title: String, count: Int, enabled: Bool
        public init(title: String, count: Int, enabled: Bool) { self.title = title; self.count = count; self.enabled = enabled }
    }
    public static func text(enabled: Bool, matching: Bool, sources: [Source], said: String) -> String {
        guard enabled else { return "已关闭" }
        let shown = sources.filter(\.enabled), several = sources.count > 1
        if sources.isEmpty {
            if matching { return "已开启 · 正在匹配弹幕…" }
            let reason = said.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            return "已开启 · 没有加载到弹幕" + (reason.map { "\n" + $0 } ?? "，可以搜索或导入")
        }
        if shown.isEmpty { return "已开启 · " + (several ? "已加载的 \(sources.count) 个来源都被屏蔽" : "已加载的来源被屏蔽") }
        return "已开启 · 已加载 \(shown.reduce(0) { $0 + $1.count }) 条" + (several ? "，来自 \(shown.count) 个来源" : "")
            + (shown.count < sources.count ? "，另有 \(sources.count - shown.count) 个被屏蔽" : "") + (several ? "" : "\n" + shown[0].title)
    }
}
