import AppleCore
import SwiftUI

/// A work's page (series, season, episode, film), laid out as the v3 design:
/// its picture across the top right (TVDetailBackdrop, drawn by the root),
/// the title in Songti, one line of facts, two lines of description, the
/// actions, then the seasons or episodes and the rest of what is known.
struct TVDetailView: View {
    @ObservedObject var model: TVAppModel
    let item: JSONValue
    var children: [JSONValue]? = nil
    var hasMore = false
    /// The seasons or episodes were asked for and answered: an empty list is one.
    var read = true
    /// The page's scroll position; the picture behind it moves with it.
    var onScroll: (CGFloat) -> Void = { _ in }
    @FocusState private var focused: String?
    @State private var commentsFocusRequest = 0
    @State private var showAllPeople = false
    @State private var showingMore = false
    @State private var confirmingPlayed = false
    @State private var choosingVersion = false
    /// A season or episode whose marks are asked about.
    @State private var confirming: JSONValue?
    /// A part of the page 更多 asked to show.
    @State private var scrollRequest: String?
    @ObservedObject private var titleFont = TVTitleFont.shared
    @Environment(\.tvAccent) private var accent
    private var details: EmbyMediaDetails { EmbyMediaDetails(item: item) }
    private var type: String { item["Type"].string ?? "" }
    private var favorite: Bool { item["UserData"]["IsFavorite"].bool == true }
    private var played: Bool { item["UserData"]["Played"].bool == true }
    private var waiting: Bool { model.userDataPending.contains(TVMedia.id(item)) }
    private var hasComments: Bool { model.client != nil && model.session != nil && ["Movie", "Series", "Season", "Episode"].contains(type) }
    /// The actions at the top: focusing one scrolls the page back to its title.
    private static let actionTargets: Set<String> = ["tv.resume", "tv.play", "tv.detail.nextUp", "tv.detail.favorite", "tv.detail.played", "tv.detail.version", "tv.detail.more"]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 56) {
                    hero.id("tv.detail.top")
                    if type == "Episode" {
                        episodePicker.id("tv.detail.picker")
                    } else if let children {
                        childPicker(children)
                    }
                    about
                    if !people.isEmpty { credits }
                    if let works = model.similar[TVMedia.id(item)], !works.isEmpty { similar(works).id("tv.detail.similar.section") }
                    if !details.media.isEmpty {
                        informationSection("媒体信息", identifier: "tv.detail.media") {
                            ForEach(Array(details.media.enumerated()), id: \.offset) { index, value in
                                TVDetailReadingText(text: value, focus: $focused, key: "tv.detail.media.\(index)")
                            }
                        }
                    }
                    if let client = model.client, let session = model.session, hasComments {
                        TVCommentsView(item: item, client: client, session: session, focusRequest: commentsFocusRequest)
                            .id(session.serverURL + "|" + session.userID + "|" + TVMedia.id(item))
                            .id("tv.comments.section")
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 40)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in onScroll(offset) }
            .accessibilityIdentifier(children == nil ? "tv.detail" : "tv.browse")
            .task(id: TVMedia.id(item)) { await model.readSimilar(to: item) }
            .modifier(TVPlayedQuestion(item: $confirming, app: model))
            // The play key plays the episode the focus is on, else what the first button plays.
            .onPlayPauseCommand { playFocused() }
            .onAppear { focused = model.focusTarget; titleFont.request(); returnToSimilar(proxy) }
            .onChange(of: model.focusTarget) { _, target in focused = target; returnToSimilar(proxy) }
            .onChange(of: focused) { _, target in
                if let target, Self.actionTargets.contains(target) {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("tv.detail.top", anchor: .top) }
                } else if let target, target.hasPrefix("tv.detail.season.") {
                    // The seasons sit low on the page: bring their episodes up with them.
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("tv.detail.picker", anchor: .top) }
                }
            }
            // Back from the player the play buttons may have been rebuilt (the
            // progress changed under them), and the one pressed is gone: the
            // system would put the focus on the header's 返回. 继续观看 takes it.
            .onReceive(model.player.$active.removeDuplicates().dropFirst()) { active in
                if !active { settleFocus(on: playTarget, now: false) }
            }
            .onChange(of: scrollRequest) { _, target in
                guard let target else { return }
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(target, anchor: .top) }
                scrollRequest = nil
            }
            .onChange(of: TVMedia.id(item)) { _, _ in
                showAllPeople = false
                proxy.scrollTo("tv.detail.top", anchor: .top)
                // Another episode chosen in place: its play button is new.
                settleFocus(on: model.focusTarget)
            }
        }
    }

    // MARK: The top of the page

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A season or episode names its series above its own name.
            if ["Season", "Episode"].contains(type), let series = item["SeriesName"].string, !series.isEmpty {
                Text(series).font(.system(size: 25, weight: .semibold)).foregroundStyle(TVDetailPalette.muted).lineLimit(1)
                    .padding(.bottom, 12).accessibilityIdentifier("tv.detail.series")
            }
            Text(TVMedia.title(item)).font(titleFont.font(size: 72)).foregroundStyle(TVDetailPalette.text)
                .lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                .shadow(color: .black.opacity(0.5), radius: 16, y: 2)
                .accessibilityIdentifier("tv.detail.title")
            facts.padding(.top, 22)
            if let overview = item["Overview"].string.map(TVMedia.plainText), !overview.isEmpty {
                Text(overview).font(.system(size: 24)).lineSpacing(7).foregroundStyle(TVDetailPalette.text.opacity(0.84))
                    .lineLimit(2).frame(maxWidth: 1040, alignment: .leading).padding(.top, 20)
                    .shadow(color: .black.opacity(0.4), radius: 10)
            }
            actions.padding(.top, 36)
            hint.padding(.top, 18)
        }
        .frame(maxWidth: 1180, alignment: .leading)
        .padding(.top, 30).padding(.leading, 20)
        // A short title leaves no empty band: the seasons and episodes come up.
        .frame(maxWidth: .infinity, minHeight: 440, alignment: .topLeading)
        .focusSection()
    }

    /// Rating, year, size, kind and studio; an episode's place, length and date.
    private var facts: some View {
        HStack(spacing: 16) {
            ForEach(Array(factParts.enumerated()), id: \.offset) { index, part in
                if index > 0 { Circle().fill(TVDetailPalette.muted.opacity(0.7)).frame(width: 5, height: 5) }
                part
            }
        }
        .font(.system(size: 24, weight: .semibold)).foregroundStyle(TVDetailPalette.text.opacity(0.92)).lineLimit(1)
        .shadow(color: .black.opacity(0.4), radius: 8)
    }

    private var factParts: [AnyView] {
        var parts: [AnyView] = []
        if let position = TVDetailText.episodePosition(item) {
            parts.append(AnyView(Text(position).accessibilityIdentifier("tv.detail.episodeNumber")))
        }
        if let rating = item["CommunityRating"].number, rating.isFinite, rating > 0, rating <= 10 {
            parts.append(AnyView(HStack(spacing: 8) {
                Image(systemName: "star.fill").foregroundStyle(accent.color)
                Text(String(format: "%.1f", rating))
            }.accessibilityElement(children: .combine).accessibilityLabel(String(format: "评分 %.1f", rating))))
        }
        if type == "Episode" {
            if let length = TVDetailText.duration(details.runtimeSeconds) { parts.append(AnyView(Text(length))) }
            if let date = TVDetailText.date(item["PremiereDate"].string) { parts.append(AnyView(Text(date))) }
        } else {
            if let year = details.productionYear { parts.append(AnyView(Text(String(year)))) }
            if let certificate = item["OfficialRating"].string, !certificate.isEmpty { parts.append(AnyView(Text(certificate))) }
            if let count = childCount { parts.append(AnyView(Text(count))) }
            if !TVMedia.isContainer(item), let length = TVDetailText.duration(details.runtimeSeconds) { parts.append(AnyView(Text(length))) }
            if !details.genres.isEmpty { parts.append(AnyView(Text(details.genres.prefix(3).joined(separator: " · ")))) }
            if let studio = (item["Studios"].array ?? []).compactMap({ $0["Name"].string }).first(where: { !$0.isEmpty }) {
                parts.append(AnyView(Text(studio)))
            }
        }
        if let state = watchSummary { parts.append(state) }
        return parts
    }

    /// "2 季" on a series, "12 集" on a season, once the whole list is here.
    private var childCount: String? {
        guard let children, !hasMore, !children.isEmpty else { return nil }
        if type == "Series" {
            let seasons = children.filter { ($0["IndexNumber"].number ?? 1) > 0 }.count
            return seasons > 0 ? "\(seasons) 季" : nil
        }
        return type == "Season" ? "\(children.count) 集" : nil
    }

    /// Watched, partly watched or unwatched, at the end of the facts.
    private var watchSummary: AnyView? {
        switch TVMedia.watchState(item) {
        case .played:
            AnyView(Label(TVMedia.isContainer(item) ? "已全部看完" : "已看完", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color(red: 0.42, green: 0.84, blue: 0.56)).accessibilityIdentifier("tv.detail.watchState"))
        case .partial:
            // 继续观看 shows where it stopped.
            nil
        case .remaining(let count):
            AnyView(Text("\(count) 集未看").foregroundStyle(accent.color).accessibilityIdentifier("tv.detail.watchState"))
        case .unplayed:
            nil
        }
    }

    private var actions: some View {
        HStack(spacing: 24) {
            if !TVMedia.isContainer(item) {
                let resume = TVMedia.resumeSeconds(item)
                if resume > 0 {
                    Button { Task { await model.play(item, resume: true) } } label: { primaryLabel("继续观看", detail: TVMedia.time(resume)) }
                        .buttonStyle(TVPrimaryCapsuleStyle()).focusEffectDisabled()
                        .disabled(model.busy).accessibilityIdentifier("tv.resume").focused($focused, equals: "tv.resume")
                        .accessibilityLabel("继续观看 · " + TVMedia.time(resume))
                    Button { Task { await model.play(item, resume: false) } } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(TVRoundButtonStyle()).focusEffectDisabled()
                        .disabled(model.busy).accessibilityIdentifier("tv.play").accessibilityLabel("从头播放").focused($focused, equals: "tv.play")
                } else {
                    Button { Task { await model.play(item, resume: false) } } label: { primaryLabel("播放", detail: TVDetailText.duration(details.runtimeSeconds)) }
                        .buttonStyle(TVPrimaryCapsuleStyle()).focusEffectDisabled()
                        .disabled(model.busy).accessibilityIdentifier("tv.play").focused($focused, equals: "tv.play")
                        .accessibilityLabel((["播放"] + [TVDetailText.duration(details.runtimeSeconds)].compactMap { $0 }).joined(separator: " · "))
                }
            } else if model.pageReplay {
                // Nothing is left to watch: from the beginning. It stands where 继续观看 waited, with its focus.
                Button { Task { await model.playWork(item, resume: false) } } label: { primaryLabel("重播", detail: "从第一集开始") }
                    .buttonStyle(TVPrimaryCapsuleStyle()).focusEffectDisabled()
                    .disabled(model.busy).accessibilityIdentifier("tv.detail.replay").focused($focused, equals: "tv.detail.nextUp")
                    .accessibilityLabel("重播，从第一集开始")
            } else if model.pageNextEpisode != nil || model.pageNextPending {
                // A series page asks the server which episode; the button waits
                // in place, so the focus can start on it.
                let next = model.pageNextEpisode
                let title = next.map { $0.started ? "继续观看" : "开始观看" } ?? "继续观看"
                // A series of several seasons names the season, the first one too.
                let seasons = (children ?? []).filter { ($0["IndexNumber"].number ?? 0) > 0 }.count
                let episode = next.flatMap { TVDetailText.episodeShort($0.episode, naming: type != "Season", everySeason: seasons > 1) }
                Button { if let next { Task { await model.play(next.episode, resume: true) } } } label: {
                    primaryLabel(title, detail: episode ?? "…")
                }
                .buttonStyle(TVPrimaryCapsuleStyle()).focusEffectDisabled()
                .disabled(model.busy).accessibilityIdentifier("tv.detail.nextUp").focused($focused, equals: "tv.detail.nextUp")
                .accessibilityLabel(([title] + [episode].compactMap { $0 }).joined(separator: " · "))
            }
            Button { Task { await model.setFavorite(item, !favorite) } } label: { Image(systemName: favorite ? "heart.fill" : "heart") }
                .buttonStyle(TVRoundButtonStyle(on: favorite, waiting: waiting)).focusEffectDisabled()
                .accessibilityIdentifier("tv.detail.favorite").accessibilityLabel(favorite ? "已收藏" : "收藏")
                .focused($focused, equals: "tv.detail.favorite")
            Button {
                if TVMedia.isContainer(item) { confirmingPlayed = true } else { Task { await model.setPlayed(item, !played) } }
            } label: { Image(systemName: played ? "checkmark.circle.fill" : "checkmark.circle") }
                .buttonStyle(TVRoundButtonStyle(on: played, waiting: waiting)).focusEffectDisabled()
                .accessibilityIdentifier("tv.detail.played").accessibilityLabel(played ? "已看完" : "标为已看")
                .focused($focused, equals: "tv.detail.played")
            if details.versions.count > 1 {
                Button { choosingVersion = true } label: { Image(systemName: "square.stack") }
                    .buttonStyle(TVRoundButtonStyle(on: model.versions[TVMedia.id(item)] != nil)).focusEffectDisabled()
                    .accessibilityIdentifier("tv.detail.version").accessibilityLabel("版本：" + (version?.name ?? "")).focused($focused, equals: "tv.detail.version")
                    .fullScreenCover(isPresented: $choosingVersion, onDismiss: { settleFocus(on: "tv.detail.version") }) {
                        TVVersionChoices(versions: details.versions, chosen: version?.id) { [item] in model.chooseVersion($0, of: item) }.environment(\.tvAccent, accent)
                    }
            }
            if hasMoreChoices {
                Button { showingMore = true } label: { Image(systemName: "ellipsis") }
                    .buttonStyle(TVRoundButtonStyle()).focusEffectDisabled()
                    .accessibilityIdentifier("tv.detail.more").accessibilityLabel("更多").focused($focused, equals: "tv.detail.more")
            }
        }
        // Not the system dialog: tvOS keeps its 取消 last and puts the focus on
        // the action, so a second press would mark the whole season at once.
        .fullScreenCover(isPresented: $confirmingPlayed, onDismiss: { settleFocus(on: "tv.detail.played") }) {
            TVPlayedConfirm(title: playedQuestion,
                            message: played ? "其中每一集的观看记录都会清除。" : "其中每一集都会记为已看，未看完的进度也会清除。",
                            action: played ? "全部标为未看" : "全部标为已看", destructive: played) { [item, played] in
                Task { await model.setPlayed(item, !played) }
            }
            .environment(\.tvAccent, accent)
        }
        .confirmationDialog("更多", isPresented: $showingMore) {
            if hasWork { Button("查看作品") { Task { await model.openWork(of: item) } } }
            if hasComments { Button("评论") { scrollRequest = "tv.comments.section"; commentsFocusRequest &+= 1 } }
            if overviewText != nil { Button("剧情简介") { focused = "tv.detail.overview.0" } }
            if !factRows.isEmpty { Button("作品信息") { focused = "tv.detail.fact." + factRows[0].id } }
            if !people.isEmpty { Button("演职员") { focused = "tv.detail.person.0" } }
        }
    }

    private var playedQuestion: String {
        let scope = type == "Season" ? "这一季" : "整部作品"
        return played ? "将\(scope)标为未看？" : "将\(scope)标为已看？"
    }

    /// Puts the focus on a button of this page that may only just have been
    /// made. Until it is laid out the system leaves the focus on the header's
    /// 返回, so this tries again for a moment, while the focus is outside the page.
    private func settleFocus(on target: String?, now: Bool = true) {
        guard let target else { return }
        if now { focused = target }
        Task { @MainActor in
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(150))
                guard focused == nil else { return }
                focused = target
            }
        }
    }

    private var version: EmbyMediaVersion? { details.versions.first { $0.id == model.versions[TVMedia.id(item)] } ?? details.versions.first }

    private func playFocused() {
        guard !model.busy, let focused else { return }
        if focused.hasPrefix("tv.item.") {
            let id = String(focused.dropFirst("tv.item.".count)), shown = (children ?? []) + model.episodeQueue + (model.similar[TVMedia.id(item)] ?? [])
            guard let child = shown.first(where: { TVMedia.id($0) == id }) else { return }
            Task { await model.playWork(child) }
        } else if !TVMedia.isContainer(item) { Task { await model.play(item, resume: true) } }
        else if let next = model.pageNextEpisode { Task { await model.play(next.episode, resume: true) } }
        else if model.pageReplay { Task { await model.playWork(item, resume: false) } }
    }
    /// What a long press on a season or an episode offers.
    @ViewBuilder private func menu(_ child: JSONValue, open: @escaping () -> Void) -> some View {
        if TVWorkMarks.films.contains(child["Type"].string ?? "") {
            let begun = TVMedia.resumeSeconds(child) > 0
            Button(begun ? "继续观看 · " + TVMedia.time(TVMedia.resumeSeconds(child)) : "播放") { Task { await model.playWork(child) } }
            if begun { Button("从头播放") { Task { await model.playWork(child, resume: false) } } }
        }
        Button(child["Type"].string == "Season" ? "打开这一季" : "打开这一集", action: open)
        TVWorkMarks(item: child, app: model, confirming: $confirming)
    }

    /// Back from one of 相似作品: its card may lie far along the row, at the foot of the page.
    private func returnToSimilar(_ proxy: ScrollViewProxy) {
        guard let target = model.focusTarget, target.hasPrefix("tv.item.") else { return }
        let id = String(target.dropFirst("tv.item.".count))
        guard !((children ?? []) + model.episodeQueue).contains(where: { TVMedia.id($0) == id }),
              model.similar[TVMedia.id(item)]?.contains(where: { TVMedia.id($0) == id }) == true else { return }
        proxy.scrollTo("tv.detail.similar.section", anchor: .center)
        TVCardReturn.go(to: target, card: id, proxy) { focused == nil } focus: { focused = $0 }
    }

    private func similar(_ works: [JSONValue]) -> some View {
        informationSection("相似作品", identifier: "tv.detail.similar") {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 26) {
                    ForEach(works, id: \.selfID) { work in
                        let card = TVLibraryCards.card(work, sort: .name, wide: false) { model.wallImage($0, of: work, wide: false) }
                        Button { Task { await model.openSimilar(work) } } label: { TVAnimeCardLabel(card: card).frame(width: 220) }
                            .buttonStyle(.borderless).id(card.id)
                            // Focus comes back to it as to any other card.
                            .focused($focused, equals: "tv.item." + card.id).accessibilityIdentifier("tv.item." + card.id)
                            .accessibilityLabel([card.title, card.line, card.status].filter { !$0.isEmpty }.joined(separator: "，"))
                            .contextMenu {
                                Button("打开") { Task { await model.openSimilar(work) } }
                                TVWorkMarks(item: work, app: model, confirming: $confirming)
                            }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 20)
            }
            .scrollClipDisabled().focusSection()
        }
    }

    /// The first button of the page: what 返回 from the player comes back to.
    private var playTarget: String? {
        if TVMedia.isContainer(item) { return model.pageNextEpisode == nil && !model.pageReplay ? nil : "tv.detail.nextUp" }
        return TVMedia.resumeSeconds(model.selectedItem ?? item) > 0 ? "tv.resume" : "tv.play"
    }

    /// An episode or a season leads to its series.
    private var hasWork: Bool { (type == "Episode" || type == "Season") && item["SeriesId"].string?.isEmpty == false }
    private var hasMoreChoices: Bool { hasWork || hasComments || overviewText != nil || !factRows.isEmpty || !people.isEmpty }

    private func primaryLabel(_ title: String, detail: String?) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "play.fill").font(.system(size: 24, weight: .bold))
            Text(title).font(.system(size: 27, weight: .bold))
            if let detail {
                Rectangle().frame(width: 1.5, height: 26).opacity(0.22)
                Text(detail).font(.system(size: 24, weight: .medium)).monospacedDigit().opacity(0.68)
            }
        }
        .lineLimit(1)
    }

    /// What the focused round button does, or why a change did not happen.
    private var hint: some View {
        let text: String? = if let error = model.userDataError { error } else {
            switch focused {
            case "tv.play" where TVMedia.resumeSeconds(item) > 0: "从头播放"
            case "tv.detail.favorite": favorite ? "已收藏，按下取消收藏" : "收藏"
            case "tv.detail.played": played ? (TVMedia.isContainer(item) ? "已全部看完，按下标为未看" : "已看完，按下标为未看") : "标为已看"
            case "tv.detail.version": version.map { "版本：" + $0.name + ($0.note.isEmpty ? "" : "　" + $0.note) }
            case "tv.detail.more": "评论、剧情简介、作品信息与演职员"
            default: nil
            }
        }
        return Text(text ?? " ").font(.system(size: 21, weight: .medium))
            .foregroundStyle(model.userDataError == nil ? TVDetailPalette.muted : Color.orange)
            .lineLimit(1).frame(height: 28).accessibilityIdentifier("tv.detail.hint")
    }

    // MARK: Seasons and episodes

    private var episodePicker: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                sectionTitle("选集").accessibilityIdentifier("tv.detail.episodes")
                if let watched = watchedCount(model.episodeQueue, complete: !model.episodeHasMore) { watched }
                Spacer()
                if model.episodeLoading { ProgressView().accessibilityLabel("正在载入剧集") }
            }
            if !model.episodeSeasons.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 300), spacing: 22)], alignment: .leading, spacing: 22) {
                    ForEach(model.episodeSeasons, id: \.selfID) { season in
                        let selected = model.episodeSeasonID == TVMedia.id(season)
                        Button { Task { await model.selectEpisodeSeason(season) } } label: {
                            HStack(spacing: 10) {
                                if selected { Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)) }
                                Text(TVMedia.title(season)).lineLimit(1)
                            }
                            .font(.system(size: 24, weight: .semibold)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TVSeasonChipStyle(selected: selected)).focusEffectDisabled()
                        // Not disabled while a season loads: the focus would leave
                        // the chip for the header. A press then is ignored by the model.
                        .focused($focused, equals: "tv.detail.season." + TVMedia.id(season))
                        .accessibilityIdentifier("tv.detail.season." + TVMedia.id(season))
                        .accessibilityValue(selected ? "当前季" : "")
                    }
                }.focusSection().accessibilityIdentifier("tv.detail.seasons")
            }
            if model.episodeSeasonsHaveMore {
                Button("更多季") { Task { await model.loadMoreEpisodeSeasons() } }
                    .disabled(model.episodeLoading).accessibilityIdentifier("tv.detail.moreSeasons")
            }
            if let error = model.episodeError {
                HStack {
                    Text(error).font(.callout).foregroundStyle(.secondary)
                    Button("重试选集") { Task { await model.reloadEpisodeContext() } }
                        .disabled(model.episodeLoading).accessibilityIdentifier("tv.detail.retryEpisodes")
                }
            }
            episodes(model.episodeQueue, replacingDetail: true)
            if model.episodeQueue.isEmpty, !model.episodeLoading, !model.busy, model.episodeError == nil {
                Text("这个季暂时没有可观看的剧集。").font(.title3).foregroundStyle(.secondary)
            }
            if model.episodeHasMore {
                Button("更多剧集") { Task { await model.loadMoreEpisodes() } }
                    .disabled(model.episodeLoading).accessibilityIdentifier("tv.detail.moreEpisodes")
            }
        }
    }

    private func childPicker(_ children: [JSONValue]) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                sectionTitle(type == "Series" ? "分季" : "剧集")
                if type == "Season", let watched = watchedCount(children, complete: !hasMore) { watched }
            }
            .padding(.leading, 8)
            if children.isEmpty, read, !model.busy, model.error == nil {
                Text("这里还没有可观看的剧集").font(.title3).foregroundStyle(.secondary).padding(20)
            }
            if type == "Series" { seasons(children) }
            else { episodes(children) }
            if hasMore {
                Button("加载更多") { Task { await model.loadMore() } }
                    .disabled(model.busy).accessibilityIdentifier("tv.loadMore")
                    .focused($focused, equals: "tv.loadMore")
            }
        }
    }

    /// "3 / 12 集已看", once the whole season is here.
    private func watchedCount(_ episodes: [JSONValue], complete: Bool) -> Text? {
        let playable = episodes.filter { $0["LocationType"].string != "Virtual" }
        guard complete, !playable.isEmpty else { return nil }
        let watched = playable.filter { TVMedia.watchState($0) == .played }.count
        return Text("\(watched) / \(playable.count) 集已看").font(.system(size: 22, weight: .medium)).foregroundStyle(TVDetailPalette.muted)
    }

    private func seasons(_ items: [JSONValue]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 206, maximum: 250), spacing: 36, alignment: .top)], alignment: .leading, spacing: 40) {
            ForEach(items, id: \.selfID) { child in
                let target = "tv.item." + TVMedia.id(child)
                Button { Task { await model.open(child) } } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        TVArtwork(url: model.artworkURL(for: child, purpose: .poster), symbol: "rectangle.stack")
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                            .overlay(alignment: .topTrailing) { TVWatchBadge(state: TVMedia.watchState(child)).padding(10) }
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused == target ? accent.color : .white.opacity(0.08),
                                                                               lineWidth: focused == target ? 4 : 1).padding(focused == target ? -6 : 0))
                            .scaleEffect(focused == target ? 1.05 : 1)
                            .shadow(color: .black.opacity(focused == target ? 0.5 : 0), radius: 20, y: 10)
                            .animation(.easeOut(duration: 0.16), value: focused == target)
                        Text(TVMedia.title(child)).font(.system(size: 24, weight: .bold)).foregroundStyle(TVDetailPalette.text).lineLimit(1)
                    }
                }
                .buttonStyle(TVGalleryButtonStyle()).focusEffectDisabled()
                .focused($focused, equals: target)
                .accessibilityIdentifier(target)
                .contextMenu { menu(child) { Task { await model.open(child) } } }
            }
        }.padding(12).focusSection()
    }

    private func episodes(_ items: [JSONValue], replacingDetail: Bool = false) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 312, maximum: 400), spacing: 34, alignment: .top)], alignment: .leading, spacing: 44) {
            ForEach(items, id: \.selfID) { child in
                let current = type == "Episode" && TVMedia.id(child) == TVMedia.id(item)
                let target = "tv.item." + TVMedia.id(child)
                Button {
                    guard !current else { return }
                    Task {
                        if replacingDetail { await model.openEpisode(child) }
                        else { await model.open(child) }
                    }
                } label: {
                    TVEpisodeCard(item: child, imageURL: model.artworkURL(for: child, purpose: .cover), current: current, focused: focused == target)
                }
                .buttonStyle(TVGalleryButtonStyle()).focusEffectDisabled()
                .disabled(model.busy)
                .focused($focused, equals: target)
                .accessibilityIdentifier(target)
                .accessibilityLabel([TVMedia.episodeLabel(child), TVMedia.title(child), TVEpisodeCard.progress(child)].compactMap { $0 }.joined(separator: "，"))
                .accessibilityValue(current ? "当前集" : "")
                .contextMenu { menu(child) { if !current { Task { if replacingDetail { await model.openEpisode(child) } else { await model.open(child) } } } } }
            }
        }.padding(12).focusSection()
    }

    // MARK: Below

    private var overviewText: String? {
        item["Overview"].string.map(TVMedia.plainText).flatMap { $0.isEmpty ? nil : $0 }
    }

    @ViewBuilder private var about: some View {
        if let overview = overviewText {
            informationSection("剧情简介", identifier: "tv.detail.overview") {
                TVDetailReadingText(text: overview, focus: $focused, key: "tv.detail.overview")
            }
        }
        if !factRows.isEmpty {
            informationSection("作品信息", identifier: "tv.detail.facts") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 28, alignment: .top)], alignment: .leading, spacing: 22) {
                    ForEach(factRows, id: \.id) { fact in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(fact.label).font(.system(size: 19, weight: .medium)).foregroundStyle(TVDetailPalette.muted)
                            Text(fact.value).font(.system(size: 24)).foregroundStyle(TVDetailPalette.text).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .focusable().focused($focused, equals: "tv.detail.fact." + fact.id)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("tv.detail." + fact.id)
                    }
                }
            }
        }
    }

    private var factRows: [(id: String, label: String, value: String)] {
        var result: [(String, String, String)] = []
        if let year = details.productionYear { result.append(("year", "年份", String(year))) }
        if let seconds = details.runtimeSeconds, seconds > 0 {
            result.append(("runtime", "时长", TVMedia.time(seconds)))
        }
        if !details.genres.isEmpty { result.append(("genres", "类型", details.genres.joined(separator: " / "))) }
        if let date = item["PremiereDate"].string, date.count >= 10 { result.append(("premiere", "首播 / 上映", String(date.prefix(10)))) }
        let studios = (item["Studios"].array ?? []).compactMap { $0["Name"].string }.filter { !$0.isEmpty }
        if !studios.isEmpty { result.append(("studios", "出品", studios.joined(separator: " / "))) }
        let locations = (item["ProductionLocations"].array ?? []).compactMap(\.string).filter { !$0.isEmpty }
        if !locations.isEmpty { result.append(("locations", "地区", locations.joined(separator: " / "))) }
        return result
    }

    private var people: [EmbyMediaPerson] { details.people }

    private var credits: some View {
        informationSection("演职员", identifier: "tv.detail.credits") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 28)], alignment: .leading, spacing: 24) {
                ForEach(Array((showAllPeople ? people : Array(people.prefix(12))).enumerated()), id: \.offset) { index, person in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(person.name).font(.system(size: 23, weight: .semibold)).foregroundStyle(TVDetailPalette.text)
                        let role = person.role ?? ["Director": "导演", "Writer": "编剧", "Actor": "演员", "GuestStar": "客串", "Producer": "制片人"][person.type ?? ""] ?? person.type ?? ""
                        if !role.isEmpty { Text(role).font(.system(size: 19)).foregroundStyle(TVDetailPalette.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).focusable()
                    .focused($focused, equals: "tv.detail.person.\(index)")
                    .accessibilityElement(children: .combine)
                }
            }
            if people.count > 12 {
                Button(showAllPeople ? "收起演职员" : "查看全部 \(people.count) 位演职员") { showAllPeople.toggle() }
                    .accessibilityIdentifier("tv.detail.morePeople")
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 32, weight: .bold)).foregroundStyle(TVDetailPalette.text)
    }

    private func informationSection<Content: View>(_ title: String, identifier: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            sectionTitle(title).accessibilityIdentifier(identifier)
            content()
        }
        .padding(30).frame(maxWidth: .infinity, alignment: .leading)
        .background(TVDetailPalette.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
    }
}

/// Small reading targets let the remote traverse long descriptions without
/// introducing an inner scroll view or truncating the information.
private struct TVDetailReadingText: View {
    let text: String
    var focus: FocusState<String?>.Binding
    /// The first piece is "<key>.0", the next "<key>.1".
    let key: String
    private var segments: [String] {
        var result: [String] = [], segment = "", lineBreaks = 0
        for character in text {
            segment.append(character)
            if character.isNewline { lineBreaks += 1 }
            if segment.count >= 180 || lineBreaks >= 3 {
                result.append(segment); segment = ""; lineBreaks = 0
            }
        }
        if !segment.isEmpty { result.append(segment) }
        return result
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                Text(segment).font(.system(size: 24)).lineSpacing(7).foregroundStyle(TVDetailPalette.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .focusable().focused(focus, equals: key + ".\(index)")
            }
        }
    }
}

extension JSONValue {
    var selfID: String { self["Id"].string ?? "" }
}
