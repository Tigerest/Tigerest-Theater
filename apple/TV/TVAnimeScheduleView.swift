import AppleCore
import SwiftUI

/// 新番时间表 (design of 2026-12-04, section 8): Monday to Sunday in seven
/// columns, in the device's own time. Left and right on the remote change the
/// day, up and down walk the day's works; the focus brings up the info bar.
struct TVAnimeScheduleView: View {
    @Environment(\.tvAccent) private var accent
    @ObservedObject var app: TVAppModel
    @ObservedObject var wall: TVAnimeWallModel
    @FocusState private var focused: String?
    @State private var choosingQuarter = false

    var body: some View {
        let page = wall.schedulePage
        VStack(alignment: .leading, spacing: 16) {
            toolbar(page).focusSection()
            if !page.summary.isEmpty {
                Text(page.summary).font(.system(size: 19)).foregroundStyle(.secondary).padding(.horizontal, 8)
                    .accessibilityIdentifier("tv.anime.schedule.summary")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if page.days.contains(where: { !$0.entries.isEmpty }) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(page.days) { day in column(day).focusSection() }
                        }
                    } else if page.ended.isEmpty && page.upcoming.isEmpty {
                        Text(empty(page)).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 280)
                            .accessibilityIdentifier("tv.anime.schedule.empty")
                    }
                    // Out of the columns: what has finished this quarter, and what has not begun.
                    if !page.ended.isEmpty { shelf("已播完", page.ended).focusSection() }
                    if !page.upcoming.isEmpty { shelf("还没开播", page.upcoming).focusSection() }
                }
                .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 30)
            }
            .infoBar { if let entry = wall.scheduleSelected { TVAnimeInfoBar(card: entry.card, note: note(entry)) } }
        }
        // The table opens on today's column: the button that opened it is gone,
        // and the focus would otherwise fall on the first tool of the bar.
        .defaultFocus($focused, wall.scheduleSelectedID.map { "tv.anime.slot." + $0 }, priority: .userInitiated)
        .task {
            let target = wall.scheduleSelectedID.map { "tv.anime.slot." + $0 }
            focused = target
            try? await Task.sleep(for: .milliseconds(120))
            if focused != target, !(focused ?? "").hasPrefix("tv.anime.slot.") { focused = target }
        }
        .onChange(of: focused) { _, target in
            if let target, target.hasPrefix("tv.anime.slot.") { wall.selectSchedule(String(target.dropFirst("tv.anime.slot.".count))) }
        }
        // Back leaves the table for the wall, not the library for the home.
        .onExitCommand { wall.closeSchedule() }
        .confirmationDialog("季度", isPresented: $choosingQuarter) {
            ForEach(page.quarters) { quarter in
                Button((quarter.selected ? "✓ " : "") + quarter.title) { wall.setScheduleQuarter(quarter.id) }
            }
        }
    }

    private func toolbar(_ page: TVAnimeSchedulePage) -> some View {
        HStack(spacing: 18) {
            Rectangle().fill(accent.color).frame(width: 4, height: 34)
            Text(wall.source.scheduleTitle ?? "").font(.system(size: 34, weight: .bold))
            Text(wall.source.libraryName).font(.system(size: 21)).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            if page.quarters.count > 1 {
                Button { choosingQuarter = true } label: {
                    Label(page.quarters.first(where: \.selected)?.title ?? "季度", systemImage: "chevron.down")
                }
                .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                .focused($focused, equals: "tv.anime.schedule.quarter").accessibilityIdentifier("tv.anime.schedule.quarter")
            }
            toggle("只看我在追的", on: wall.scheduleQuery.following, id: "tv.anime.schedule.following") { wall.setScheduleFollowing(!wall.scheduleQuery.following) }
            // Only the backend knows of this quarter's works that the library does not hold.
            if page.canShowEverything {
                toggle("展示全部当季新番", on: wall.scheduleQuery.everything, id: "tv.anime.schedule.everything") { wall.setScheduleEverything(!wall.scheduleQuery.everything) }
            }
            Button { wall.closeSchedule() } label: { Label("海报墙", systemImage: "square.grid.3x2") }
                .buttonStyle(TVAnimePillStyle()).focusEffectDisabled()
                .focused($focused, equals: "tv.anime.schedule.close").accessibilityIdentifier("tv.anime.schedule.close")
        }
        .font(.system(size: 21, weight: .semibold))
    }

    private func toggle(_ title: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: on ? "checkmark.square.fill" : "square") }
            .buttonStyle(TVAnimePillStyle(selected: on)).focusEffectDisabled()
            .focused($focused, equals: id).accessibilityIdentifier(id).accessibilityValue(on ? "开" : "关")
    }

    private func column(_ day: TVAnimeScheduleDay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(day.title).font(.system(size: 22, weight: .bold)).foregroundStyle(day.today ? accent.color : .white)
                Text(day.date).font(.system(size: 15, design: .monospaced)).foregroundStyle(.white.opacity(0.5))
                if day.today { Text("今天").font(.system(size: 14, weight: .semibold)).foregroundStyle(accent.color) }
            }
            .padding(.horizontal, 10)
            Rectangle().fill(day.today ? accent.color : .white.opacity(0.14)).frame(height: day.today ? 2 : 1)
            if day.entries.isEmpty {
                Text("—").foregroundStyle(.white.opacity(0.25)).frame(maxWidth: .infinity, minHeight: 60)
            }
            ForEach(day.entries) { entry in slot(entry) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.vertical, 10)
        .background(day.today ? accent.color.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 8))
    }

    private func slot(_ entry: TVAnimeScheduleEntry) -> some View {
        Button { open(entry) } label: {
            HStack(alignment: .top, spacing: 10) {
                TVAnimePoster(card: TVAnimeCard(id: entry.card.id, title: entry.card.title, poster: entry.card.poster, hue: entry.card.hue))
                    .frame(width: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.card.title).font(.system(size: 17, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text([entry.time, entry.episode].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 14)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).opacity(0.75)
                    Text(status(entry.state)).font(.system(size: 14, weight: .medium)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            // A work the library does not hold is listed in grey.
            .opacity(entry.state == .absent ? 0.45 : 1)
        }
        .buttonStyle(TVAnimeRowStyle(selected: entry.following)).focusEffectDisabled()
        // On a focused row (filled with the accent) the bar takes the row's ink.
        .overlay(alignment: .leading) {
            if entry.following {
                Rectangle().fill(focused == "tv.anime.slot." + entry.id ? TVAccent.ink : accent.color).frame(width: 3).padding(.vertical, 8)
            }
        }
        .onPlayPauseCommand { play(entry) }
        .focused($focused, equals: "tv.anime.slot." + entry.id)
        .accessibilityIdentifier("tv.anime.slot." + entry.id)
        // The bar is the only mark of 在追: the reader says it too.
        .accessibilityLabel([entry.card.title, entry.following ? "在追" : nil, entry.time, entry.episode, status(entry.state)].compactMap { $0 }.joined(separator: "，"))
    }

    private func shelf(_ title: String, _ entries: [TVAnimeScheduleEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Rectangle().fill(accent.color).frame(width: 3, height: 20)
                Text(title + " · \(entries.count) 部").font(.system(size: 21, weight: .semibold))
            }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(entries) { entry in
                        Button { open(entry) } label: {
                            HStack(spacing: 9) {
                                // 在追 as on the rows: a bar in the text's colour, so it
                                // stays on a focused pill (filled with the accent) too.
                                if entry.following { Capsule().fill(.foreground).frame(width: 3, height: 20) }
                                Text(entry.card.title).lineLimit(1)
                            }
                        }
                            .onPlayPauseCommand { play(entry) }
                            .buttonStyle(TVAnimePillStyle(selected: entry.following)).focusEffectDisabled()
                            .focused($focused, equals: "tv.anime.slot." + entry.id)
                            .accessibilityIdentifier("tv.anime.slot." + entry.id)
                            .accessibilityLabel(entry.following ? entry.card.title + "，在追" : entry.card.title)
                    }
                }
                .font(.system(size: 19)).padding(.horizontal, 6).padding(.vertical, 6)
            }
            .scrollClipDisabled()
        }
    }

    private func status(_ state: TVAnimeScheduleState) -> String {
        switch state {
        case .watched: "已入库 · 看过了"
        case .unwatched(let count): "已入库 · \(count) 集没看"
        case .waiting: "已播出 · 等待入库"
        case .today(let text): text
        case .later: "还没播出"
        case .off: "这周停播"
        case .absent: "片库里没有"
        case .words(let text): text
        }
    }
    private func note(_ entry: TVAnimeScheduleEntry) -> String {
        ([entry.time, entry.episode].compactMap { $0 } + [status(entry.state)]).joined(separator: " · ")
    }
    /// Why there is nothing, and what brings it back.
    private func empty(_ page: TVAnimeSchedulePage) -> String {
        if wall.scheduleQuery.following { return "这一周没有在追的作品\n关掉「只看我在追的」可以看到其他作品" }
        if page.canShowEverything, !wall.scheduleQuery.everything { return "片库里没有这个季度的作品\n打开「展示全部当季新番」可以看到其他作品" }
        return "这个季度没有可列出的作品"
    }
    /// A work in the library opens; of one that is not it is said so.
    private func open(_ entry: TVAnimeScheduleEntry) {
        guard entry.card.item != .null else { return absent(entry) }
        Task { await app.open(entry.card.item) }
    }
    private func play(_ entry: TVAnimeScheduleEntry) {
        guard entry.card.item != .null else { return absent(entry) }
        Task { await app.playWork(await wall.source.nextItem(for: TVMedia.id(entry.card.item)) ?? entry.card.item) }
    }
    private func absent(_ entry: TVAnimeScheduleEntry) { app.say("片库里没有《\(entry.card.title)》") }
}
