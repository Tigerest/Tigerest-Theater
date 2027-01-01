import AppleCore
import SwiftUI

/// 搜索: the field, the searches before, and what was found, a row for each kind.
struct TVSearchView: View {
    @ObservedObject var app: TVAppModel
    @ObservedObject var search: TVSearch
    @FocusState private var focused: String?
    @State private var confirming: JSONValue?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 24) {
                TextField("搜索片名", text: $search.text)
                    .frame(width: 760).onSubmit { search.submit() }
                    .focused($focused, equals: "tv.search.field").accessibilityIdentifier("tv.search.field")
                if search.asking { ProgressView().accessibilityLabel("正在搜索") }
                Spacer()
            }
            .focusSection()
            if search.text.trimmingCharacters(in: .whitespaces).isEmpty { before } else if let problem = search.problem {
                TVWallMessage(text: problem, symbol: "exclamationmark.triangle", id: "tv.search.problem", action: "重试", focused: $focused) { search.again() }
            } else if search.rows.isEmpty {
                if !search.asking, !search.term.isEmpty { TVWallMessage(text: "没有找到「\(search.term)」" + (search.preparing ? "\n片名列表还在准备，拼音和简繁搜索稍后可用。" : ""), symbol: "magnifyingglass", id: "tv.search.none", focused: $focused) }
            } else {
                ScrollViewReader { proxy in
                    results
                        .onAppear { arrive(app.focusTarget, proxy) }
                        .onChange(of: app.focusTarget) { _, target in arrive(target, proxy) }
                }
            }
            Spacer(minLength: 0)
        }
        .modifier(TVPlayedQuestion(item: $confirming, app: app))
        .onAppear { toField(app.focusTarget) }
        .onChange(of: app.focusTarget) { _, target in toField(target) }
        .onChange(of: focused) { _, target in
            guard let target, target.hasPrefix("tv.item.") else { return }
            search.pointed = String(target.dropFirst("tv.item.".count))
        }
        // The viewer has finished typing: on to what was found.
        .onChange(of: search.rows.first?.items.first.map(TVMedia.id)) { _, _ in follow() }
        .onChange(of: search.wantsResults) { _, _ in follow() }
    }
    private func follow() {
        guard search.wantsResults, !search.asking || !search.rows.isEmpty, search.term == search.text.trimmingCharacters(in: .whitespacesAndNewlines), let first = search.rows.first?.items.first else { return }
        search.arrived()
        Task { await Task.yield(); focused = "tv.item." + TVMedia.id(first) }
    }
    private func toField(_ target: String?) {
        if target == "tv.search.field" { Task { await Task.yield(); focused = target } }
    }
    /// Back from a work: its row first, then its card, which is not made before it is in sight.
    private func arrive(_ target: String?, _ proxy: ScrollViewProxy) {
        guard let target, target.hasPrefix("tv.item.") else { return }
        let id = String(target.dropFirst("tv.item.".count))
        guard let row = search.rows.first(where: { $0.items.contains { TVMedia.id($0) == id } }) else { return }
        proxy.scrollTo("tv.search.row." + row.id, anchor: .top)
        TVCardReturn.go(to: target, card: id, proxy) { focused == nil } focus: { focused = $0 }
    }

    @ViewBuilder private var before: some View {
        if search.recent.isEmpty {
            TVWallMessage(text: app.session?.serverKind == .jellyfin ? "输入片名开始搜索" : "片名的任何一段都可以，也可以输入拼音或首字母", symbol: "magnifyingglass", id: "tv.search.hint", focused: $focused)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                Text("最近搜索").font(.system(size: 24, weight: .semibold)).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    ForEach(Array(search.recent.enumerated()), id: \.element) { at, term in
                        Button { search.pick(term) } label: { Text(term).lineLimit(1).frame(maxWidth: 260) }
                            .focused($focused, equals: "tv.search.recent.\(at)").accessibilityIdentifier("tv.search.recent.\(at)")
                    }
                    Button("清除记录") { search.remember(nil); focused = "tv.search.field" }.accessibilityIdentifier("tv.search.forget")
                }
                .buttonStyle(TVAnimePillStyle()).focusEffectDisabled().font(.system(size: 22, weight: .medium))
            }
            .focusSection()
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ForEach(search.rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.kind.rawValue).font(.system(size: 28, weight: .bold)).padding(.leading, 22).accessibilityIdentifier("tv.search.kind." + row.kind.rawValue)
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 26) {
                                ForEach(Array(row.items.enumerated()), id: \.element.foundID) { place, item in card(item, row, at: place) }
                            }
                            .padding(.horizontal, 22).padding(.vertical, 20)
                        }
                        .scrollClipDisabled()
                    }
                    .focusSection().id("tv.search.row." + row.id)
                }
            }
            .padding(.bottom, 40)
        }
    }
    private func card(_ item: JSONValue, _ row: TVSearch.Row, at place: Int) -> some View {
        let wide = row.kind.wide, card = TVLibraryCards.card(item, sort: .name, wide: wide) { app.wallImage($0, of: item, wide: wide) }
        return Button { Task { await app.open(item) } } label: { TVAnimeCardLabel(card: card, aspect: wide ? 16.0 / 9.0 : 2.0 / 3.0).frame(width: wide ? 370 : 220) }
            .buttonStyle(.borderless).id(card.id)
            .focused($focused, equals: "tv.item." + card.id).accessibilityIdentifier("tv.item." + card.id)
            .accessibilityLabel([card.title, card.line, card.status].filter { !$0.isEmpty }.joined(separator: "，"))
            .onAppear { if place >= row.items.count - 8 { search.readMore(row.kind) } }
            .onPlayPauseCommand { Task { await app.playWork(item) } }
            .contextMenu {
                if TVWorkMarks.films.contains(item["Type"].string ?? "") { Button(TVMedia.resumeSeconds(item) > 0 ? "继续观看" : "播放") { Task { await app.playWork(item) } } }
                if item["Type"].string == "Series" { Button("播放下一集") { Task { await app.playWork(item) } } }
                Button("打开") { Task { await app.open(item) } }
                TVWorkMarks(item: item, app: app, confirming: $confirming)
            }
    }
}
/// The focus returns to a card of a row that scrolls sideways. A lazy row makes a card once it is in sight, so the row
/// goes there first, and the focus follows as soon as the card can take it.
@MainActor enum TVCardReturn {
    static func go(to target: String, card: String, _ proxy: ScrollViewProxy, lost: @escaping () -> Bool, focus: @escaping (String) -> Void) {
        proxy.scrollTo(card, anchor: .center)
        Task {
            await Task.yield(); focus(target)
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(120))
                guard lost() else { return }
                proxy.scrollTo(card, anchor: .center); focus(target)
            }
        }
    }
}
private extension JSONValue { var foundID: String { TVMedia.id(self) } }
