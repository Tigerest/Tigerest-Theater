import AppleCore
import SwiftUI

struct TVRootView: View {
    @ObservedObject var model: TVAppModel
    @Environment(\.tvAccent) private var accent
    @FocusState private var focused: String?
    @State private var showQuality = false
    /// The player or its 播放提示 is on screen (the usage tour waits for the home page).
    var playing = false
    @StateObject private var tourStore = TVTourStore()
    @State private var tour: TVTour?
    @State private var tourFrames: [String: CGRect] = [:]
    @State private var homeDialog = false
    @State private var leavingAccount = false
    @State private var homeActivity = 0
    /// How far the detail page showing now has scrolled; its picture follows.
    @State private var detailScroll: CGFloat = 0

    var body: some View {
        let exitContext = model.navigationContext
        ZStack {
            if let work = detailWork {
                // An episode's still is narrower than a work's backdrop, as on the web pages.
                TVDetailBackdrop(url: model.detailArtworkURL(for: work), widthFraction: work["Type"].string == "Episode" ? 0.67 : 0.73,
                                 scroll: detailScroll)
            } else {
                LinearGradient(colors: [Color(red: 0.043, green: 0.051, blue: 0.071), .black],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
            }
            VStack(alignment: .leading, spacing: 30) {
                header.focusSection()
                if let error = model.error {
                    errorBanner(error)
                }
                if model.isAuthenticated {
                    if let item = model.selectedItem {
                        TVDetailView(model: model, item: item) { detailScroll = $0 }
                    } else if let page = model.currentPage, ["Series", "Season"].contains(page.item["Type"].string ?? "") {
                        TVDetailView(model: model, item: page.item, children: page.items, hasMore: page.hasMore, read: page.readAt != nil) { detailScroll = $0 }
                    } else if model.currentPage == nil {
                        TVHomeView(model: model) { dialogOpen in homeDialog = dialogOpen; homeActivity += 1 }
                    } else if let wall = model.currentAnimeWall {
                        TVAnimeWallView(app: model, wall: wall)
                    } else if model.currentPage?.kind == .search, let search = model.search {
                        TVSearchView(app: model, search: search)
                    } else if let page = model.currentWall {
                        TVLibraryWallView(app: model, page: page).id(page.id)
                    }
                } else {
                    TVLoginView(model: model)
                }
            }
            .padding(.horizontal, 64)
            .padding(.vertical, 32)
        }
        .overlay(alignment: .bottom) { TVNotice(text: model.notice) }
        .preferredColorScheme(.dark)
        .modifier(TVExitHandler(enabled: !showQuality && !model.showServerPicker && (model.canGoBack || (!model.isAuthenticated && model.serverMode != nil))) {
            model.handleExit(from: exitContext)
        })
        .fullScreenCover(isPresented: $model.showServerPicker, onDismiss: { model.closeServerSettings() }) { TVServerPickerView(model: model) }
        .fullScreenCover(isPresented: $showQuality) {
            TVQualitySettings(model: model) {
                // 重新打开引导: it starts once the home page is back and at rest.
                tourStore.set("replay"); showQuality = false; model.goHome()
            }
        }
        .fullScreenCover(isPresented: Binding(get: { tour != nil }, set: { if !$0 { tour = nil } })) {
            if let tour {
                TVTourView(tour: tour, frames: tourFrames) { change in changeTour(change) }
                    .presentationBackground(.clear)
            }
        }
        .fullScreenCover(isPresented: $leavingAccount) {
            TVPlayedConfirm(title: "退出登录？", message: "这台电视会忘掉这个服务器的登录，下次要重新输入密码。最近的搜索和存下的片名一并删除。",
                            action: "退出登录", destructive: true) { Task { await model.logout() } }
        }
        .onPreferenceChange(TVTourFrames.self) { tourFrames = $0 }
        .onChange(of: model.focusTarget) { _, target in focused = target }
        // The usage tour starts on the home page once its works are loaded and
        // nothing has changed for a second, the focus included: a press meant
        // for the home page must not land on the tour's first card.
        .task(id: TVTourTrigger(idle: homeIdle, progress: tourStore.progress, library: model.homeLibraryID, header: focused, activity: homeActivity)) {
            guard homeIdle, tour == nil, tourStore.mode != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, homeIdle, tour == nil, let mode = tourStore.mode else { return }
            let screen = UIScreen.main.bounds
            let onScreen = tourFrames.filter { $0.value.width > 1 && $0.value.height > 1 && $0.value.intersects(screen) }
            presentTour(TVTour(mode: mode, available: Set(onScreen.keys), summary: model.homeSummary))
        }
        // Playback or another page interrupts the tour without saving anything:
        // it starts again on the next visit to the home page.
        .onChange(of: onHome) { _, home in if !home, tour != nil { presentTour(nil) } }
    }

    /// The work whose detail page is showing, which the picture behind it is of.
    private var detailWork: JSONValue? {
        guard model.isAuthenticated else { return nil }
        if let item = model.selectedItem { return item }
        guard let page = model.currentPage, ["Series", "Season"].contains(page.item["Type"].string ?? "") else { return nil }
        return page.item
    }

    /// Under the app's name: where 返回 goes from a detail page, since the
    /// page itself names the work, its series and season; elsewhere the path.
    private var headerTrail: String? {
        if model.selectedItem != nil { return "返回到 " + (model.pages.last?.title ?? "首页") }
        if detailWork != nil { return "返回到 " + (model.pages.dropLast().last?.title ?? "首页") }
        return model.pages.isEmpty ? nil : model.pages.map(\.title).joined(separator: "  /  ")
    }

    /// The tour's clear cover comes and goes without the system's transition.
    private func presentTour(_ next: TVTour?) {
        var instantly = Transaction(); instantly.disablesAnimations = true
        withTransaction(instantly) { tour = next }
    }

    /// The home page is showing and nothing covers it.
    private var onHome: Bool {
        model.isAuthenticated && model.currentPage == nil && model.selectedItem == nil
            && !playing && !showQuality && !model.showServerPicker && !homeDialog && !leavingAccount
    }
    private var homeIdle: Bool {
        onHome && !model.libraries.isEmpty && !model.homeLoading && !model.busy && model.error == nil && model.homeError == nil
    }
    private func changeTour(_ change: (inout TVTour) -> Void) {
        guard var next = tour else { return }
        change(&next)
        if let result = next.result { tourStore.set(result); presentTour(nil) } else { tour = next }
    }

    private var header: some View {
        HStack(spacing: 24) {
            if model.canGoBack {
                Button { model.goBack() } label: { Label("返回", systemImage: "chevron.left") }
                    .accessibilityIdentifier("tv.back")
                    .focused($focused, equals: "tv.back")
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("大河影院").font(.system(size: model.isAuthenticated ? 29 : 42, weight: .bold, design: .rounded))
                if let trail = headerTrail {
                    Text(trail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        .accessibilityIdentifier("tv.header.trail")
                }
            }
            Spacer()
            // Never narrower than their words: a long name beside them gives way.
            HStack(spacing: 24) {
                if model.fixtureMode {
                    Label("隔离测试", systemImage: "testtube.2")
                        .font(.callout).foregroundStyle(.orange)
                        .accessibilityIdentifier("tv.fixture").accessibilityValue("引导 " + tourStore.progress)
                }
                if model.busy {
                    ProgressView().accessibilityLabel("正在加载")
                }
                if model.isAuthenticated {
                    if model.search == nil {
                        Button { Task { await model.openSearch() } } label: { Label("搜索", systemImage: "magnifyingglass") }
                            .accessibilityIdentifier("tv.search").focused($focused, equals: "tv.search")
                    }
                    Button { model.openServerSettings() } label: { Label("服务器", systemImage: "server.rack") }
                        .accessibilityIdentifier("tv.servers").focused($focused, equals: "tv.servers")
                        .tvTourTarget("tv.servers")
                    Button { showQuality = true } label: { Label("播放设置", systemImage: "slider.horizontal.3") }
                        .accessibilityIdentifier("tv.quality")
                        .focused($focused, equals: "tv.quality")
                        .tvTourTarget("tv.quality")
                    if !model.canGoBack {
                        Button { Task { await model.refresh() } } label: { Label("刷新", systemImage: "arrow.clockwise") }
                            .disabled(model.busy)
                            .accessibilityIdentifier("tv.refresh")
                            .focused($focused, equals: "tv.refresh")
                            .tvTourTarget("tv.refresh")
                    }
                    Button { leavingAccount = true } label: { Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right") }
                        .accessibilityIdentifier("tv.logout")
                        .focused($focused, equals: "tv.logout")
                        .tvTourTarget("tv.logout")
                }
            }
            .fixedSize()
        }
        .lineLimit(1)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.callout).lineLimit(3)
            Spacer(minLength: 16)
            if model.isAuthenticated {
                // Trying again is refused again: the way out stands first.
                if TVAppModel.signInExpired(message) { TVSignInAgain(model: model) }
                Button("重试") { Task { await model.retry() } }
                    .disabled(model.busy)
                    .accessibilityIdentifier("tv.retry")
                    .focused($focused, equals: "tv.retry")
            }
        }
        .padding(24)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityIdentifier("tv.error")
    }
}

/// The way out of a sign-in the server does not know any more.
struct TVSignInAgain: View {
    @ObservedObject var model: TVAppModel
    var body: some View { Button("重新登录") { model.signInAgain() }.accessibilityIdentifier("tv.signInAgain") }
}

struct TVLoginView: View {
    @ObservedObject var model: TVAppModel
    @State private var username = ""
    @State private var password = ""
    @State private var showsPassword = false
    @FocusState private var focused: String?

    var body: some View {
        HStack(spacing: 100) {
            VStack(alignment: .leading, spacing: 28) {
                Image(systemName: "tv").font(.system(size: 110, weight: .light)).foregroundStyle(.cyan)
                Text("让好电影\n回到大屏幕").font(.system(size: 64, weight: .bold)).lineSpacing(12)
                Text(model.serverMode == nil ? "选择服务器，开始观看你的媒体库。" : "使用 Emby 或 Jellyfin 账户登录。\n可通过 iPhone 或 iPad 输入文字。")
                    .font(.title3).foregroundStyle(.secondary).lineSpacing(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let mode = model.serverMode {
                    Text(mode == .dedicated ? "专属服务器" : "自建服务器").font(.title.bold())
                    if let error = model.error { Text(error).font(.callout).foregroundStyle(.orange) }
                    if mode == .selfHosted {
                        TextField("服务器地址（含 http:// 或 https://）", text: $model.serverURL)
                            .accessibilityIdentifier("tv.login.server")
                            .focused($focused, equals: "server")
                            .onSubmit { model.findServer() }
                        if let found = model.foundServer {
                            Label(found, systemImage: "checkmark.circle").font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                .accessibilityIdentifier("tv.login.found")
                        }
                    }
                    TextField("用户名", text: $username)
                        .textContentType(.username)
                        .accessibilityIdentifier("tv.login.username")
                        .focused($focused, equals: "username")
                    Group {
                        if showsPassword { TextField("密码", text: $password).textInputAutocapitalization(.never).autocorrectionDisabled() }
                        else { SecureField("密码", text: $password) }
                    }
                        .textContentType(.password)
                        .accessibilityIdentifier("tv.login.password")
                        .focused($focused, equals: "password")
                    Button { showsPassword.toggle() } label: { Label("显示密码", systemImage: showsPassword ? "checkmark.square.fill" : "square").font(.callout) }
                        .accessibilityIdentifier("tv.login.showPassword").accessibilityValue(showsPassword ? "开" : "关")
                    HStack(spacing: 24) {
                        Button("登录") {
                            // Kept for another try; the form is gone once the server has accepted it.
                            Task { await model.login(username: username, password: password) }
                        }
                        .disabled(model.busy)
                        .accessibilityIdentifier("tv.login.submit")
                        .focused($focused, equals: "submit")
                        Button("更换服务器") {
                            password = ""
                            model.resetServerSelection()
                        }
                        .accessibilityIdentifier("tv.login.changeServer")
                    }
                    .padding(.top, 8)
                } else {
                    TVServerListView(model: model)
                    Text("连接服务器").font(.title.bold())
                    if !Distribution.testFlight {
                        modeButton("专属服务器", subtitle: "自动选择可用线路", symbol: "sparkles.tv", mode: .dedicated)
                            .accessibilityIdentifier("tv.mode.dedicated")
                            .focused($focused, equals: "dedicated")
                    }
                    modeButton("自建服务器", subtitle: "输入你的 Emby 或 Jellyfin 服务器地址", symbol: "server.rack", mode: .selfHosted)
                        .accessibilityIdentifier("tv.mode.selfHosted")
                        .focused($focused, equals: "selfHosted")
                }
            }
            }.frame(width: 650)
        }
        .padding(.horizontal, 30)
        .frame(maxHeight: .infinity)
        .onAppear { focused = first }
        .onChange(of: model.serverMode) { _, _ in password = ""; showsPassword = false; focused = first }
        .onChange(of: model.loginFault) { _, fault in if let fault { focused = fault.field.rawValue } }
    }

    /// What is still missing: the address, unless it is known.
    private var first: String { model.serverMode == nil ? (Distribution.testFlight ? "selfHosted" : "dedicated") : model.serverMode == .selfHosted && model.serverURL.isEmpty ? "server" : "username" }

    private func modeButton(_ title: String, subtitle: String, symbol: String, mode: TVServerMode) -> some View {
        Button { model.selectServer(mode) } label: {
            HStack(spacing: 24) {
                Image(systemName: symbol).font(.title)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.title3.bold())
                    Text(subtitle).font(.callout).opacity(0.7)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct TVMediaCard: View {
    let item: JSONValue
    let imageURL: URL?
    var artworkAspectRatio: CGFloat = 16.0 / 9.0
    /// Episode lists also mark what has not been watched; poster walls only
    /// mark watched work and the unwatched episode count.
    var marksUnplayed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TVArtwork(url: imageURL, symbol: TVMedia.isContainer(item) ? "rectangle.stack.fill" : "play.rectangle.fill")
                .aspectRatio(artworkAspectRatio, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    if let episode = TVMedia.episodeLabel(item) {
                        Text(episode).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 7)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                            .padding(12)
                    }
                }
                .overlay(alignment: .topTrailing) { TVWatchBadge(state: TVMedia.watchState(item), marksUnplayed: marksUnplayed).padding(10) }
                .overlay(alignment: .bottom) { TVWatchProgress(state: TVMedia.watchState(item)) }
            VStack(alignment: .leading, spacing: 8) {
                Text(TVMedia.title(item)).font(.headline).lineLimit(1)
                let subtitle = TVMedia.subtitle(item)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if TVMedia.resumeSeconds(item) > 0 {
                    Text("已看到 \(TVMedia.time(TVMedia.resumeSeconds(item)))")
                        .font(.caption).foregroundStyle(.cyan)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 105, alignment: .topLeading)
            .background(Color(white: 0.11))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// Corner badge: unwatched episode count, watched, or (in episode lists) unwatched.
struct TVWatchBadge: View {
    let state: TVWatchState
    var marksUnplayed = false
    @Environment(\.tvAccent) private var accent
    var body: some View {
        switch state {
        case .remaining(let count):
            badge("\(count) 集未看", foreground: TVAccent.ink, background: accent.color).accessibilityLabel("\(count) 集未看")
        case .played:
            badge("✓ 已看", foreground: .white, background: Color(red: 0.16, green: 0.55, blue: 0.33)).accessibilityLabel("已看完")
        case .unplayed where marksUnplayed:
            badge("未看", foreground: .white, background: Color(red: 0.12, green: 0.43, blue: 0.82)).accessibilityLabel("未看")
        default:
            EmptyView()
        }
    }
    private func badge(_ text: String, foreground: Color, background: Color) -> some View {
        Text(text).font(.system(size: 18, weight: .bold)).foregroundStyle(foreground)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(background, in: Capsule())
            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
    }
}

/// Bar along the artwork's bottom edge for partly watched items.
struct TVWatchProgress: View {
    let state: TVWatchState
    @Environment(\.tvAccent) private var accent
    var body: some View {
        if case .partial(let fraction) = state {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.55))
                    Rectangle().fill(accent.color).frame(width: geometry.size.width * max(0.02, min(1, fraction)))
                }
            }
            .frame(height: 7)
            .accessibilityLabel("看到 \(Int((fraction * 100).rounded()))%")
        }
    }
}

struct TVArtwork: View {
    let url: URL?
    let symbol: String
    /// All of the picture, on itself out of focus, where its shape is not the frame's.
    var whole = false
    var body: some View {
        GeometryReader { geometry in
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    if whole {
                        image.resizable().scaledToFill().frame(width: geometry.size.width, height: geometry.size.height).clipped()
                            .blur(radius: 24, opaque: true).overlay(.black.opacity(0.45))
                            .overlay { image.resizable().scaledToFit() }
                    } else { image.resizable().scaledToFill() }
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.12, green: 0.27, blue: 0.39), Color(red: 0.06, green: 0.12, blue: 0.22)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        if !symbol.isEmpty {
                            Image(systemName: symbol).font(.system(size: 65, weight: .light)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// What the usage tour waits on before it starts by itself.
private struct TVTourTrigger: Equatable {
    let idle: Bool
    let progress: String
    let library: String?
    /// The focused header button, and a count of focus moves on the home page.
    let header: String?
    let activity: Int
}

private struct TVExitHandler: ViewModifier {
    let enabled: Bool
    let action: () -> Void
    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.onExitCommand(perform: action) } else { content }
    }
}
