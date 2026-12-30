import AppleCore
import Combine
import Foundation

enum TVServerMode {
    case dedicated, selfHosted
}

enum TVWatchState: Equatable {
    case unplayed, partial(Double), played, remaining(Int)
}

/// 继续观看 on a series page: asked of the server for that series.
struct TVSeriesNext: Equatable {
    let seriesID: String
    /// The signed-in session the answer came from: another server may have a
    /// series with the same id.
    let session: UUID
    let choice: EmbyNextEpisode.Choice
}

struct TVBrowsePage: Identifiable {
    let id = UUID()
    var item: JSONValue
    var items: [JSONValue] = []
    var hasMore = false
    var favoriteWorks: [JSONValue]?
    /// A favorite changed on the server since this 我的收藏 page was read: it
    /// is read again when it shows next.
    var favoritesStale = false
    var pendingFocusItemID: String?
    /// Poster-wall search inside a library; empty shows the whole library.
    var search = ""
    var title: String { TVMedia.title(item) }
}

@MainActor
final class TVAppModel: ObservableObject {
    @Published private(set) var session: EmbySession?
    @Published private(set) var client: EmbyClient?
    @Published private(set) var libraries: [JSONValue] = []
    @Published private(set) var resume: [JSONValue] = []
    @Published private(set) var homeCards: [EmbyHomeCard] = []
    @Published private(set) var homeLibraryID: String?
    @Published private(set) var homeCardID: String?
    @Published private(set) var homeLoading = false
    @Published private(set) var homeError: String?
    @Published private(set) var homeOrder: EmbyHomeOrder
    /// The home's last entry: the works watched in part, or the favorites.
    @Published private(set) var homeSummary: EmbyHomeSummary
    @Published private(set) var librarySort: EmbyLibrarySort
    /// 新海报墙: the anime wall stands in for the plain poster wall of an anime library.
    @Published private(set) var animeWall: Bool
    /// 获取番剧资料: the anime wall may ask the backend about the works of the library.
    @Published private(set) var animeMetadata: Bool
    /// 主题色: the colour chosen on this Apple TV, #RRGGBB in capitals. The
    /// interface paints `accent`, which lightens a colour too dark to read.
    @Published private(set) var accentChoice: String
    var accent: AccentPalette { AccentPalette(accentChoice) }
    @Published var error: String?
    @Published private(set) var busy = false
    @Published private(set) var serverMode: TVServerMode?
    @Published var serverURL = ""
    @Published var showServerPicker = false
    @Published private(set) var savedServers = ServerSessionHistory()
    @Published private(set) var connectingServerKey: String?
    private var editingServerKey: String?
    @Published private(set) var pages: [TVBrowsePage] = [] { didSet { followAnimeWalls() } }
    /// The anime wall of each open library page that has one; the others are the plain poster wall.
    @Published private(set) var animeWalls: [UUID: TVAnimeWallModel] = [:]
    @Published private(set) var selectedItem: JSONValue?
    @Published private(set) var focusTarget: String?
    @Published private(set) var episodeQueue: [JSONValue] = []
    @Published private(set) var episodeSeasons: [JSONValue] = []
    @Published private(set) var episodeSeasonID: String?
    @Published private(set) var currentEpisodeID: String?
    @Published private(set) var episodeLoading = false
    @Published private(set) var episodeError: String?
    @Published private(set) var episodeHasMore = false
    @Published private(set) var episodeSeasonsHaveMore = false
    @Published private var fixtureActive = false
    @Published private(set) var seriesNext: TVSeriesNext?
    /// The series whose 继续观看 is being asked of the server.
    @Published private(set) var seriesNextLoading: String?
    /// Favorite and watched changes still waiting for the server, by item id.
    @Published private(set) var userDataPending: Set<String> = []
    /// Why the last favorite or watched change did not happen.
    @Published private(set) var userDataError: String?

    let player = TVPlaybackController()
    let fixtureMode: Bool
    private let store: TVSessionStore
    private var started = false
    private var requestID = UUID()
    private let batchSize = 80
    private var retryAction: RetryAction = .home
    private var homeTask: Task<Void, Never>?
    private var homeRequestID = UUID()
    private var homeCache: [String: (Date, [EmbyHomeCard])] = [:]
    private var homeDirty = false
    private var pendingStopReports = 0
    private var returnPageTask: Task<Void, Never>?
    private var detailReturnItemID: String?
    private var seriesNextTask: Task<Void, Never>?
    /// The 继续观看 question being asked now; an older answer is dropped.
    private var seriesNextRequest = UUID()
    /// Changes with every sign-in and sign-out, so a late answer from the
    /// previous session never lands in this one.
    private var sessionGeneration = UUID()
    /// Which favorite or watched change owns each waiting item.
    private var userDataRequests: [String: UUID] = [:]
    /// Favorite changes answered so far: a reading of 我的收藏 settles the page
    /// only if none was answered while it was out.
    private var favoriteChanges = 0
    /// Watched marks in the order they were asked for, and for each item the
    /// latest one that has reached it, its own or a series' or season's: an
    /// answer to an older one does not undo it.
    private var playedMarks = 0, playedOrder: [String: Int] = [:]
    /// Fixture runs may draw local pictures from --tv-fixture-art (an absolute
    /// folder of <item id>.<poster|cover|detail>.jpg); nothing else reads it.
    private let fixtureArt: URL?
    private var episodeRequestID = UUID()
    private var episodeSeriesID: String?
    private var episodeOffset = 0
    private var episodeSeasonOffset = 0
    private var episodeAdjacent: [JSONValue] = []
    /// What this TV reported for an episode, shown until the server has it (EpisodeProgress).
    private var localEpisodeUserData: [String: (userData: JSONValue, reportedAt: Date)] = [:]
    // Emby's own search matches a title only from its start. The titles the
    // signed-in user can see are kept on the device, one list for each user
    // of each server, and a library's search adds what it finds in them.
    private let searchTables: SearchTables?
    private let searchRoot: URL
    private var titles: LibraryTitles?
    private var titlesTask: Task<Void, Never>?
    private var titlesScope: String?
    /// These choices stay on this Apple TV; the fixture mode neither reads nor writes them.
    private let defaults: UserDefaults
    /// Where the anime wall keeps what it has read, one folder for each user of each server.
    private let animeRoot: URL
    /// In the fixture the anime wall is drawn on invented works, and only
    /// when started with --tv-anime-wall: the other fixture tests are of the
    /// plain poster wall.
    private let animeWallPreview: Bool
    /// What the backend answered for the signed-in user, shared by that user's walls.
    private var animeBackend: (scope: String, backend: AnimeBackend)?
    /// Pages whose library could not be read for a wall: they stay the plain poster wall.
    private var animeWallFailed: Set<UUID> = []
    /// The tags' 选法 each library's wall had last (server, user, library), for as long as the app runs:
    /// the other clients remember it with the library, Apple TV keeps no preferences of the wall.
    private var animeTagModes: [String: TVAnimeTagMode] = [:]
    /// The character tables every client matches titles with.
    nonisolated static let bundledSearchTables = Bundle.main.resourceURL
        .flatMap { try? Data(contentsOf: $0.appending(path: "Web/library_search_tables.json")) }.flatMap { try? SearchTables(json: $0) }

    private enum RetryAction {
        case home, page, more, detail(JSONValue), playback(JSONValue, Bool)
    }

    init(fixtureMode: Bool = ProcessInfo.processInfo.arguments.contains("--tv-fixture"),
         store: TVSessionStore = TVSessionStore(), searchTables: SearchTables? = TVAppModel.bundledSearchTables,
         searchRoot: URL = URL.cachesDirectory.appending(path: "TigerestTV/LibrarySearch"),
         animeRoot: URL = URL.cachesDirectory.appending(path: "TigerestTV/AnimeIndex"), defaults: UserDefaults = .standard,
         animeWallPreview: Bool = ProcessInfo.processInfo.arguments.contains("--tv-anime-wall")) {
        self.fixtureMode = fixtureMode
        self.animeWallPreview = fixtureMode && animeWallPreview
        self.store = store
        self.searchTables = searchTables
        self.searchRoot = searchRoot
        self.animeRoot = animeRoot
        self.defaults = defaults
        fixtureArt = fixtureMode ? Self.launchValue("--tv-fixture-art").flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil } : nil
        if !fixtureMode { savedServers = (try? store.loadState()) ?? ServerSessionHistory() }
        homeOrder = fixtureMode ? .resume : EmbyHomeOrder(rawValue: defaults.string(forKey: "tv.home.displayOrder") ?? "") ?? .resume
        homeSummary = EmbyHomeSummary(setting: fixtureMode ? nil : defaults.string(forKey: "tv.home.summaryEntry"))
        librarySort = fixtureMode ? .name : EmbyLibrarySort(rawValue: defaults.string(forKey: "tv.library.sort") ?? "") ?? .name
        animeWall = fixtureMode || defaults.object(forKey: "tv.library.animeWall") as? Bool ?? true
        animeMetadata = fixtureMode || defaults.object(forKey: "tv.library.animeMetadata") as? Bool ?? true
        // A fixture run starts from the default or from --tv-fixture-accent, and keeps nothing.
        accentChoice = AccentPalette(fixtureMode ? Self.launchValue("--tv-fixture-accent") : defaults.string(forKey: "tv.appearance.accent")).chosen
        player.onStopped = { [weak self] item, position, duration in
            self?.updateProgress(item: item, position: position, duration: duration)
        }
        player.successorAsked = { [weak self] in self?.busy == true }
        player.onAutoNext = { [weak self] generation in
            guard let self else { return }
            // An episode the viewer has already asked for goes first, and the
            // neighbours may still be on their way.
            while self.busy || self.episodeLoading, !Task.isCancelled, self.player.playbackGeneration == generation {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled, self.player.playbackGeneration == generation, self.player.autoNext,
                  let next = self.adjacentEpisode(offset: 1) else { return }
            await self.play(next, resume: false, playbackGeneration: generation)
        }
        player.onStopReported = { [weak self] _, client in
            guard let self, self.client === client else { return }
            self.pendingStopReports = max(0, self.pendingStopReports - 1)
            self.refreshDirtyHome()
        }
    }

    var isAuthenticated: Bool { session != nil || fixtureActive }
    var canGoBack: Bool { selectedItem != nil || !pages.isEmpty }
    var currentPage: TVBrowsePage? { pages.last }
    var currentAnimeWall: TVAnimeWallModel? { currentPage.flatMap { animeWalls[$0.id] } }
    var selectedHomeLibrary: JSONValue? { libraries.first { TVMedia.id($0) == homeLibraryID } }
    var selectedHomeCard: EmbyHomeCard? { homeCards.first { $0.id == homeCardID } ?? homeCards.first }
    var navigationContext: String {
        if let selectedItem { return "detail:" + TVMedia.id(selectedItem) }
        if let page = currentPage { return "page:" + page.id.uuidString }
        return serverMode.map { "login:\($0)" } ?? "home"
    }

    func start() async {
        guard !started else { return }
        started = true
        if fixtureMode {
            fixtureActive = true
            await refresh()
            return
        }
        do {
            if let saved = try store.load() {
                client = try EmbyClient(session: saved)
                session = saved
                serverURL = saved.serverURL
                await refresh()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func selectServer(_ mode: TVServerMode) {
        invalidateRequest()
        serverMode = mode
        editingServerKey = nil; connectingServerKey = nil
        error = nil
        if mode == .dedicated {
            let presets = ServerPresets.bundled
            serverURL = ServerPresets.onLocalSubnet(presets.localIP) ? presets.local : presets.remote
        } else {
            serverURL = ""
        }
    }

    func resetServerSelection() {
        invalidateRequest()
        serverMode = nil
        editingServerKey = nil; connectingServerKey = nil
        error = nil
        serverURL = ""
    }

    func login(username: String, password: String) async {
        guard !fixtureMode else {
            error = "此启动为隔离测试模式。请正常启动应用后登录服务器。"
            return
        }
        guard serverMode != nil, !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "请输入用户名。"
            return
        }
        let mode = serverMode!, submittedURL = serverURL, replacing = editingServerKey
        let id = beginRequest()
        do {
            let server: String
            // The public info says whether a self-hosted server is Emby or Jellyfin.
            var info: EmbyServerInfo?
            if mode == .dedicated {
                server = try await dedicatedServer()
                info = try await EmbyClient.serverInfo(server: server)
            } else {
                let value = submittedURL.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { throw TVError.message("请输入服务器地址。") }
                guard let canonical = ServerHistory.canonicalAddress(value.contains("://") ? value : "http://" + value) else { throw CoreError.invalidAddress }
                server = canonical
                info = try await EmbyClient.serverInfo(server: server)
            }
            guard isCurrent(id) else { return }
            let deviceID = try store.deviceID()
            let saved = try await EmbyClient.login(server: server, username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                                                   password: password, deviceID: deviceID, serverInfo: info)
            guard isCurrent(id) else { return }
            let authenticatedClient = try EmbyClient(session: saved)
            let loadedLibraries = try await authenticatedClient.libraries()
            guard isCurrent(id) else { return }
            try commitServer(saved, client: authenticatedClient, libraries: loadedLibraries,
                             mode: mode == .dedicated ? "tigerest" : "custom", replacing: replacing, name: info?.name)
        } catch {
            fail(error, request: id)
        }
    }

    var rememberedServers: [ServerHistory.Record] { savedServers.records }
    var currentServerKey: String? { savedServers.currentKey }
    func openServerSettings() {
        invalidateRequest(); cancelHome(); resetServerSelection(); showServerPicker = true
    }
    func closeServerSettings() { resetServerSelection(); showServerPicker = false }
    func editServer(_ record: ServerHistory.Record) {
        selectServer(.selfHosted); serverURL = record.address; editingServerKey = record.key
    }
    func forgetServer(_ key: String) {
        invalidateRequest()
        let forgotten = savedServers.cached(key: key)
        do {
            try store.forget(key); savedServers = try store.loadState(); error = nil
            if let forgotten, !fixtureMode {
                LibraryTitles.remove(root: searchRoot, session: forgotten)
                AnimeIndexStore.remove(root: animeRoot, session: forgotten)
            }
        } catch { self.error = error.localizedDescription }
    }
    func connectRememberedServer(_ record: ServerHistory.Record) async {
        invalidateRequest(); serverMode = nil; editingServerKey = nil; connectingServerKey = record.key
        let id = beginRequest()
        do {
            let address = record.mode == "tigerest" ? try await dedicatedServer() : record.address
            let info = try await EmbyClient.serverInfo(server: address)
            guard isCurrent(id) else { return }
            guard let previous = savedServers.cached(key: record.key),
                  previous.serverID == nil || info.id == nil || previous.serverID == info.id else {
                serverMode = record.mode == "tigerest" ? .dedicated : .selfHosted
                serverURL = address; busy = false; return
            }
            let candidate = EmbySession(serverURL: address, userID: previous.userID, accessToken: previous.accessToken,
                                        deviceID: previous.deviceID, serverID: info.id, serverKind: info.kind, serverVersion: info.version)
            let candidateClient = try EmbyClient(session: candidate)
            let loadedLibraries = try await candidateClient.libraries()
            guard isCurrent(id) else { return }
            try commitServer(candidate, client: candidateClient, libraries: loadedLibraries, mode: record.mode, replacing: nil, name: info.name)
        } catch {
            guard isCurrent(id) else { return }
            busy = false; self.error = error.localizedDescription
            if (error as? EmbyClientError) == .unauthorized {
                serverMode = record.mode == "tigerest" ? .dedicated : .selfHosted
                serverURL = record.address
            }
        }
    }
    private func commitServer(_ candidate: EmbySession, client candidateClient: EmbyClient, libraries loaded: [JSONValue],
                              mode: String, replacing: String?, name: String?) throws {
        // A failed/cancelled candidate never changes the active session or its history.
        try store.commit(candidate, mode: mode, replacing: replacing, name: name)
        cancelHome(); player.stop(); clearEpisodeContext()
        detailReturnItemID = nil; localEpisodeUserData = [:]
        forgetSessionAnswers()
        pages = []; selectedItem = nil; resume = []; homeCards = []; homeLibraryID = nil; homeCardID = nil
        homeCache = [:]; homeError = nil; homeDirty = false; pendingStopReports = 0
        session = candidate; client = candidateClient; serverURL = candidate.serverURL
        savedServers = try store.loadState()
        libraries = EmbyHomeData.libraries(loaded, serverID: candidate.serverID, summary: homeSummary)
        busy = false; error = nil; serverMode = nil; showServerPicker = false
        editingServerKey = nil; connectingServerKey = nil; focusTarget = nil
        followLibraryTitles()
        if let first = libraries.first {
            previewLibrary(TVMedia.id(first), refresh: true)
            focusTarget = "tv.library." + TVMedia.id(first)
        }
    }

    /// Keeps the list of titles of the signed-in user: read from the device,
    /// then brought up to date in the background. Only for a server known to
    /// be Emby; Jellyfin's own search already matches inside a title.
    private func followLibraryTitles() {
        let scope = session.flatMap { !fixtureMode && searchTables != nil && $0.serverKind == .emby ? $0.serverURL + "|" + $0.userID : nil }
        guard scope != titlesScope else { return }
        titlesTask?.cancel()
        if let old = titles { Task { await old.close() } }
        titles = nil; titlesTask = nil; titlesScope = scope
        guard scope != nil, let session, let client, let searchTables else { return }
        let list = LibraryTitles(api: client, tables: searchTables, file: LibraryTitles.file(root: searchRoot, session: session))
        titles = list
        titlesTask = Task { await list.start() }
    }

    /// What the previous session was asked or was changing is dropped: its late
    /// answers, its 继续观看 target and its waiting marks.
    private func forgetSessionAnswers() {
        sessionGeneration = UUID()
        seriesNextTask?.cancel(); seriesNextTask = nil; seriesNextRequest = UUID()
        seriesNext = nil; seriesNextLoading = nil
        userDataRequests = [:]; userDataPending = []; userDataError = nil; playedOrder = [:]
    }

    func logout() async {
        invalidateRequest()
        cancelHome()
        player.stop()
        clearEpisodeContext(); detailReturnItemID = nil; localEpisodeUserData = [:]
        forgetSessionAnswers()
        do {
            if !fixtureMode { try store.clear(); savedServers = try store.loadState() }
            let list = titles, signedOut = session
            titlesTask?.cancel(); titlesTask = nil; titles = nil; titlesScope = nil
            session = nil
            client = nil
            fixtureActive = false
            libraries = []
            resume = []
            homeCards = []; homeLibraryID = nil; homeCardID = nil; homeCache = [:]; homeError = nil
            homeDirty = false; pendingStopReports = 0
            pages = []
            selectedItem = nil
            serverMode = nil
            serverURL = ""
            error = nil
            focusTarget = nil
            // Signing out removes the user's list of titles and anime index from the device.
            if let signedOut, !fixtureMode { AnimeIndexStore.remove(root: animeRoot, session: signedOut) }
            if let list { await list.close(remove: true) }
            else if let signedOut, !fixtureMode { LibraryTitles.remove(root: searchRoot, session: signedOut) }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refresh() async {
        let id = beginRequest()
        retryAction = .home
        if fixtureActive {
            libraries = EmbyHomeData.libraries(TVFixtures.libraries, serverID: nil, summary: homeSummary)
            resume = [TVFixtures.episode(1)]
            busy = false
            previewLibrary(homeLibraryID ?? TVMedia.id(libraries[0]), refresh: true)
            focusTarget = "tv.library.\(homeLibraryID ?? TVMedia.id(libraries[0]))"
            return
        }
        guard var client else { busy = false; return }
        do {
            // Identify old sessions before account requests, including a visible
            // retry after an unavailable server. Persist only a successful answer.
            if let saved = session, saved.needsServerInfo,
               let info = try? await EmbyClient.serverInfo(server: saved.serverURL) {
                guard isCurrent(id) else { return }
                let completed = saved.completed(with: info)
                client = try EmbyClient(session: completed)
                try store.save(completed)
                session = completed
                self.client = client
            }
            guard isCurrent(id) else { return }
            followLibraryTitles()
            let newLibraries = try await client.libraries()
            guard isCurrent(id) else { return }
            libraries = EmbyHomeData.libraries(newLibraries, serverID: session?.serverID, summary: homeSummary)
            busy = false
            let selection = libraries.first { TVMedia.id($0) == homeLibraryID } ?? libraries.first
            if let selection {
                previewLibrary(TVMedia.id(selection), refresh: true)
                focusTarget = "tv.library.\(TVMedia.id(selection))"
            }
        } catch {
            fail(error, request: id)
        }
    }

    func previewLibrary(_ libraryID: String, refresh: Bool = false, preservingSelection: Bool = false) {
        let refresh = refresh || (homeDirty && pendingStopReports == 0 && !homeLoading)
        guard refresh || homeLibraryID != libraryID || !homeLoading else { return }
        guard let library = libraries.first(where: { TVMedia.id($0) == libraryID }),
              refresh || homeLibraryID != libraryID || homeCards.isEmpty else { return }
        let selectedID = preservingSelection && homeLibraryID == libraryID ? homeCardID : nil
        cancelHome()
        if selectedID == nil { homeCards = []; homeCardID = nil }
        homeLibraryID = libraryID; homeLoading = true; homeError = nil
        let generation = homeRequestID, order = homeOrder, key = libraryID + "|" + order.rawValue
        if fixtureActive {
            homeCards = TVFixtures.homeCards(library: library)
            homeCardID = homeCards.first?.id; homeLoading = false
            return
        }
        guard let client else { homeLoading = false; return }
        homeTask = Task { [weak self] in
            guard let self else { return }
            let data = EmbyHomeData(api: client)
            do {
                let cards: [EmbyHomeCard]
                if !refresh, let cache = homeCache[key], Date().timeIntervalSince(cache.0) < 60 { cards = cache.1 }
                else { cards = try await data.load(library: library, order: order) }
                guard homeCurrent(generation) else { return }
                homeCards = cards
                homeCardID = cards.contains(where: { $0.id == selectedID }) ? selectedID : cards.first?.id
                homeLoading = false
                if pendingStopReports == 0 { homeDirty = false }
                if let target = focusTarget, target.hasPrefix("tv.item."),
                   !cards.contains(where: { "tv.item." + $0.id == target }) {
                    focusTarget = homeCardID.map { "tv.item." + $0 } ?? "tv.library." + libraryID
                }
                homeCache[key] = (Date(), cards)
                let enriched = try await data.watchProgress(cards)
                guard homeCurrent(generation) else { return }
                homeCards = enriched; homeCache[key] = (Date(), enriched)
            } catch {
                guard homeCurrent(generation) else { return }
                homeLoading = false; homeError = error.localizedDescription
            }
        }
    }

    func selectHomeCard(_ id: String) {
        guard homeCards.contains(where: { $0.id == id }) else { return }
        homeCardID = id
    }

    func setHomeOrder(_ order: EmbyHomeOrder) {
        guard homeOrder != order else { return }
        homeOrder = order
        if !fixtureMode { defaults.set(order.rawValue, forKey: "tv.home.displayOrder") }
        if let homeLibraryID { previewLibrary(homeLibraryID, refresh: true) }
    }

    /// 主题色: a preset, or a colour typed as #RRGGBB. Other text is refused and
    /// changes nothing; the colour reaches the interface only as a colour.
    @discardableResult func setAccent(_ hex: String) -> Bool {
        let value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AccentPalette.isValid(value) else { return false }
        accentChoice = value.uppercased()
        if !fixtureMode { defaults.set(accentChoice, forKey: "tv.appearance.accent") }
        return true
    }

    private static func launchValue(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// A work's picture for a card, from the server (or the fixture's folder).
    func artworkURL(for item: JSONValue, purpose: EmbyHomeArtwork.Purpose) -> URL? {
        if fixtureArt != nil {
            return fixturePicture(TVMedia.id(item), purpose == .poster ? "poster" : purpose == .cover ? "cover" : "detail")
        }
        return client?.homeArtworkURL(for: item, purpose: purpose)
    }

    /// The wide picture across the top of a detail page (EmbyHomeArtwork.detail).
    func detailArtworkURL(for item: JSONValue) -> URL? {
        if fixtureArt != nil {
            let own = fixturePicture(TVMedia.id(item), item["Type"].string == "Episode" ? "cover" : "detail")
            return own ?? [item["SeasonId"].string, item["SeriesId"].string].compactMap { $0 }.lazy.compactMap { self.fixturePicture($0, "detail") }.first
        }
        return client?.detailArtworkURL(for: item)
    }

    private func fixturePicture(_ id: String, _ kind: String) -> URL? {
        guard let fixtureArt, !id.contains("/"), !id.hasPrefix(".") else { return nil }
        let url = fixtureArt.appending(path: id + "." + kind + ".jpg")
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }

    /// What 继续观看 plays from the series or season page showing now: a
    /// season picks from its episodes, a series asks the server.
    var pageNextEpisode: EmbyNextEpisode.Choice? {
        guard selectedItem == nil, let page = currentPage else { return nil }
        switch page.item["Type"].string {
        case "Season": return EmbyNextEpisode.pick(page.items, playable: fixtureActive ? EmbyNextEpisode.isFixturePlayable : EmbyNextEpisode.isPlayable)
        case "Series":
            guard let next = seriesNext, next.seriesID == TVMedia.id(page.item), next.session == sessionGeneration else { return nil }
            return next.choice
        default: return nil
        }
    }

    /// 继续观看 on the series page showing now is waiting for the server.
    var pageNextPending: Bool {
        guard selectedItem == nil, let page = currentPage, page.item["Type"].string == "Series" else { return false }
        return seriesNextLoading == TVMedia.id(page.item)
    }

    /// Asks again what 继续观看 plays on the series page showing now. The old
    /// target is dropped at once: the button waits in place and plays nothing
    /// until the new answer. Without one the button is left out; the seasons stay.
    private func loadSeriesNext() {
        guard selectedItem == nil, let page = currentPage, page.item["Type"].string == "Series" else { return }
        let seriesID = TVMedia.id(page.item)
        let request = UUID(), generation = sessionGeneration
        seriesNextTask?.cancel()
        seriesNextRequest = request
        seriesNext = nil
        seriesNextLoading = seriesID
        seriesNextTask = Task { [weak self] in
            guard let self else { return }
            var choice: EmbyNextEpisode.Choice?
            if self.fixtureActive {
                let episodes = TVFixtures.children(of: page.item).filter { ($0["IndexNumber"].number ?? 0) > 0 }.flatMap { TVFixtures.children(of: $0) }
                choice = EmbyNextEpisode.pick(episodes.map(self.withLocalEpisodeProgress), playable: EmbyNextEpisode.isFixturePlayable)
            } else if let client = self.client {
                if let episode = try? await client.nextEpisode(seriesID: seriesID) {
                    let first = episode["ParentIndexNumber"].number == 1 && episode["IndexNumber"].number == 1
                    choice = .init(episode: episode, started: !first || TVMedia.resumeSeconds(episode) > 0)
                } else if page.item["UserData"]["Played"].bool != true,
                          let season = page.items.first(where: { ($0["IndexNumber"].number ?? 0) > 0 }) ?? page.items.first,
                          let episodes = try? await client.episodes(seriesID: seriesID, seasonID: TVMedia.id(season), limit: 5) {
                    // Nothing watched yet: the first episode of the first season.
                    choice = EmbyNextEpisode.pick(episodes.items)
                }
            }
            guard !Task.isCancelled, self.seriesNextRequest == request, self.sessionGeneration == generation else { return }
            self.seriesNextLoading = nil
            guard self.selectedItem == nil, self.currentPage?.id == page.id else { return }
            self.seriesNext = choice.map { TVSeriesNext(seriesID: seriesID, session: generation, choice: $0) }
        }
    }

    func setFavorite(_ item: JSONValue, _ favorite: Bool) async {
        await changeUserData(item, played: nil, favorite: favorite)
    }

    /// Watched or not; a series or season changes every episode in it.
    func setPlayed(_ item: JSONValue, _ played: Bool) async {
        await changeUserData(item, played: played, favorite: nil)
    }

    private func changeUserData(_ item: JSONValue, played: Bool?, favorite: Bool?) async {
        let id = TVMedia.id(item)
        guard isAuthenticated, !userDataPending.contains(id) else { return }
        // The request owns its waiting mark: after a sign-in elsewhere neither
        // its answer nor its end may touch what the new session is doing.
        let request = UUID()
        userDataRequests[id] = request; userDataPending.insert(id); userDataError = nil
        let order: Int? = played == nil ? nil : { playedMarks += 1; return playedMarks }()
        defer { if userDataRequests[id] == request { userDataRequests[id] = nil; userDataPending.remove(id) } }
        // Only the fields this change is about: the rest of the item may have
        // changed while the request was out (a season marked watched), and an
        // answer that carries them has them as they were when the server read it.
        var answer: [String: JSONValue] = [:]
        let own: Set<String> = played == nil ? ["IsFavorite"] : ["Played", "PlaybackPositionTicks", "PlayCount", "LastPlayedDate", "UnplayedItemCount"]
        if !fixtureActive {
            guard let client else { return }
            do {
                let reply = if let played { try await client.setPlayed(id, played) } else { try await client.setFavorite(id, favorite ?? false) }
                guard userDataRequests[id] == request else { return }
                for (key, value) in reply.object ?? [:] where own.contains(key) { answer[key] = value }
            } catch {
                guard userDataRequests[id] == request else { return }
                userDataError = (played == nil ? "没能更改收藏：" : "没能更改观看记录：") + error.localizedDescription
                return
            }
            homeDirty = true
            // 我的收藏 is read again when it shows: an unfavorited work may still
            // belong there through a favorite episode.
            if favorite != nil {
                favoriteChanges += 1
                for index in pages.indices where pages[index].item["kind"].string == "favorites" { pages[index].favoritesStale = true; pages[index].favoriteWorks = nil }
            }
            // The answer may come after Back: what shows by then is read again now.
            refreshShownFavorites()
            if pages.isEmpty, selectedItem == nil { refreshDirtyHome() }
        }
        if let favorite { answer["IsFavorite"] = .bool(favorite) }
        if let played {
            answer["Played"] = .bool(played)
            answer["PlaybackPositionTicks"] = .number(0)
            if TVMedia.isContainer(item) { answer["UnplayedItemCount"] = played ? .number(0) : nil }
        }
        applyUserData(.object(answer), to: id, cascadePlayed: TVMedia.isContainer(item) ? played : nil, progressCleared: played != nil, order: order)
        if played != nil { loadSeriesNext() }
    }

    /// Puts an item's new user data everywhere it is shown. Marking a series
    /// or season also marks the seasons and episodes in it that are loaded.
    private func applyUserData(_ userData: JSONValue, to id: String, cascadePlayed: Bool?, progressCleared: Bool = false, order: Int? = nil) {
        // A watched mark asked for after this one has reached the item (its own,
        // or its season's): this answer is older than what shows, and leaves it.
        func later(_ item: String) -> Bool {
            guard let order else { return false }
            if (playedOrder[item] ?? 0) > order { return true }
            playedOrder[item] = order; return false
        }
        let own = !later(id)
        // Progress kept from a play this device reported stays unless the change is to watched or unwatched.
        if !own {}
        else if progressCleared { localEpisodeUserData[id] = nil }
        else if var local = localEpisodeUserData[id] {
            local.userData = .object((local.userData.object ?? [:]).merging(userData.object ?? [:]) { $1 })
            localEpisodeUserData[id] = local
        }
        func updated(_ value: JSONValue) -> JSONValue {
            guard var object = value.object else { return value }
            if TVMedia.id(value) == id {
                guard own else { return value }
                var data = (value["UserData"].object ?? [:]).merging(userData.object ?? [:]) { $1 }
                // Marked watched or not: no part-watched mark survives from before,
                // nor a count of unwatched episodes that is no longer known.
                if progressCleared {
                    data["PlayedPercentage"] = nil
                    if userData["UnplayedItemCount"] == .null { data["UnplayedItemCount"] = nil }
                }
                object["UserData"] = .object(data)
                return .object(object)
            }
            guard let played = cascadePlayed, [value["SeriesId"].string, value["SeasonId"].string, value["ParentId"].string].contains(id),
                  !later(TVMedia.id(value)) else { return value }
            var data = value["UserData"].object ?? [:]
            data["Played"] = .bool(played); data["PlaybackPositionTicks"] = .number(0); data["PlayedPercentage"] = nil
            data["UnplayedItemCount"] = played ? .number(0) : nil
            object["UserData"] = .object(data)
            localEpisodeUserData[TVMedia.id(value)] = nil
            return .object(object)
        }
        if let selectedItem { self.selectedItem = updated(selectedItem) }
        for index in pages.indices {
            pages[index].item = updated(pages[index].item)
            pages[index].items = pages[index].items.map(updated)
        }
        episodeQueue = episodeQueue.map(updated)
        episodeAdjacent = episodeAdjacent.map(updated)
        episodeSeasons = episodeSeasons.map(updated)
        homeCache.removeAll()
        for index in homeCards.indices { homeCards[index].item = updated(homeCards[index].item) }
        resume = resume.map(updated).filter { TVMedia.resumeSeconds($0) > 0 && $0["UserData"]["Played"].bool != true }
    }

    /// 汇总栏目: the entry after the libraries changes at once, and with it the
    /// row on the right when that entry was the one showing.
    func setHomeSummary(_ summary: EmbyHomeSummary) {
        guard homeSummary != summary else { return }
        let old = TVMedia.id(homeSummary.library), new = TVMedia.id(summary.library)
        homeSummary = summary
        if !fixtureMode { defaults.set(summary.rawValue, forKey: "tv.home.summaryEntry") }
        guard let index = libraries.firstIndex(where: { EmbyHomeData.summary($0) != nil }) else { return }
        libraries[index] = summary.library
        if focusTarget == "tv.library." + old { focusTarget = "tv.library." + new }
        if homeLibraryID == old { previewLibrary(new, refresh: true) }
    }

    /// A wall for each open page of a series or film library while 新海报墙 is on;
    /// a wall goes with its page, and all of them when the setting is turned off.
    private func followAnimeWalls(rebuild: Bool = false) {
        guard animeWallPreview || !animeWalls.isEmpty || animeIndex != nil else { return }
        var walls = rebuild ? [:] : animeWalls.filter { id, _ in pages.contains { $0.id == id } }
        // A wall that goes stops reading its library.
        for (id, wall) in animeWalls where walls[id] == nil { (wall.source as? TVAnimeIndexSource)?.stop() }
        animeWallFailed = rebuild ? [] : animeWallFailed.filter { id in pages.contains { $0.id == id } }
        if animeWall {
            for page in pages where walls[page.id] == nil && !animeWallFailed.contains(page.id) && EmbyHomeData.summary(page.item) == nil
                && libraries.contains(where: { TVMedia.id($0) == TVMedia.id(page.item) }) {
                guard let kind = AnimeLibraryKind(collectionType: page.item["CollectionType"].string) else { continue }
                let library = (session.map { $0.serverURL + "|" + $0.userID } ?? "") + "|" + TVMedia.id(page.item)
                if fixtureActive {
                    guard animeWallPreview else { continue }
                    let opens = kind == .series ? TVFixtures.children(of: page.item).first : TVFixtures.movie
                    let wall = TVAnimeWallModel(source: TVAnimeWallFixture(name: page.title, kind: kind, backend: animeMetadata, item: opens ?? .null,
                                                                           poster: { [weak self] in self?.fixturePicture($0, "poster") }, showcase: TVFixtures.showcase),
                                                tagMode: animeTagModes[library] ?? .one)
                    wall.tagModeChanged = { [weak self] in self?.animeTagModes[library] = $0 }
                    walls[page.id] = wall
                } else if let source = animeSource(for: page, kind) {
                    let wall = TVAnimeWallModel(source: source, tagMode: animeTagModes[library] ?? .one), id = page.id
                    wall.failed = { [weak self] in self?.dropAnimeWall(id) }
                    wall.tagModeChanged = { [weak self] in self?.animeTagModes[library] = $0 }
                    walls[id] = wall
                    source.start()
                }
            }
        }
        if rebuild || Set(walls.keys) != Set(animeWalls.keys) { animeWalls = walls }
    }

    /// The wall of a library on the signed-in Emby: read through the session's
    /// own client, kept in the user's folder, and with the backend's details
    /// only while 获取番剧资料 is on.
    private func animeSource(for page: TVBrowsePage, _ kind: AnimeLibraryKind) -> TVAnimeIndexSource? {
        guard let store = animeIndex, let session, let client else { return nil }
        let scope = session.serverURL + "|" + session.userID
        if !animeBackendAllowed { animeBackend = nil }
        else if animeBackend?.scope != scope {
            animeBackend = (scope, AnimeBackend(client: AnimeMetadataClient(embyAddress: session.serverURL, clientHeaders: TVClient.headers), store: store))
        }
        let view = AnimeShelf.View(id: TVMedia.id(page.item), name: page.title, type: page.item["CollectionType"].string ?? "")
        guard let shelf = AnimeShelf(view: view, reader: AnimeLibraryReader(api: client), store: store, backend: animeBackend?.backend) else { return nil }
        return TVAnimeIndexSource(name: page.title, kind: kind, shelf: shelf, backend: animeBackend?.backend, tables: searchTables) { id, tag, width in
            client.imageURL(itemID: id, type: "Primary", tag: tag, maxWidth: width)
        }
    }

    /// The library could not be read for a wall: its page shows the plain poster wall it already loaded.
    private func dropAnimeWall(_ id: UUID) {
        guard let wall = animeWalls[id] else { return }
        (wall.source as? TVAnimeIndexSource)?.stop()
        animeWallFailed.insert(id)
        animeWalls[id] = nil
    }

    /// The index of the signed-in user, for the anime wall to read and fill.
    /// None while 新海报墙 is off, and none for a server that is not Emby:
    /// the wall is built on what Emby's own requests answer.
    var animeIndex: AnimeIndexStore? {
        guard !fixtureMode, animeWall, let session, session.serverKind == .emby else { return nil }
        return AnimeIndexStore(root: animeRoot, session: session)
    }
    /// Whether the anime wall may send the library's TMDB ids to the backend.
    var animeBackendAllowed: Bool { animeWall && animeMetadata }

    /// 新海报墙. Off, the libraries open the plain poster wall and the device
    /// keeps no anime index, of this user or of any other.
    func setAnimeWall(_ on: Bool) {
        guard animeWall != on else { return }
        animeWall = on
        if !on { animeBackend = nil }
        followAnimeWalls(rebuild: true)
        guard !fixtureMode else { return }
        defaults.set(on, forKey: "tv.library.animeWall")
        if !on { AnimeIndexStore.removeAll(root: animeRoot) }
    }

    /// 获取番剧资料. Off, nothing is sent to the backend and what it answered
    /// before is removed; what Emby answered stays.
    func setAnimeMetadata(_ on: Bool) {
        guard animeMetadata != on else { return }
        animeMetadata = on
        animeBackend = nil
        followAnimeWalls(rebuild: true)
        guard !fixtureMode else { return }
        defaults.set(on, forKey: "tv.library.animeMetadata")
        if !on { AnimeIndexStore.removeMetadata(root: animeRoot) }
    }

    /// The current page is a library's poster wall, which can be sorted and searched.
    var currentPageIsLibrary: Bool {
        guard let page = currentPage else { return false }
        return libraries.contains { TVMedia.id($0) == TVMedia.id(page.item) }
    }

    func setLibrarySort(_ sort: EmbyLibrarySort) async {
        guard librarySort != sort else { return }
        librarySort = sort
        if !fixtureMode { defaults.set(sort.rawValue, forKey: "tv.library.sort") }
        await reloadLibraryPage()
    }

    func searchLibrary(_ text: String) async {
        guard currentPageIsLibrary else { return }
        let term = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard term != pages[pages.count - 1].search else { return }
        pages[pages.count - 1].search = term
        await reloadLibraryPage()
    }

    private func reloadLibraryPage() async {
        guard currentPageIsLibrary else { return }
        invalidateRequest()
        let index = pages.count - 1
        pages[index].items = []; pages[index].hasMore = false; pages[index].pendingFocusItemID = nil
        await loadPage(append: false)
    }

    private func cancelHome() {
        homeRequestID = UUID(); homeTask?.cancel(); homeTask = nil; homeLoading = false
    }

    private func homeCurrent(_ id: UUID) -> Bool {
        id == homeRequestID && !Task.isCancelled && selectedItem == nil && pages.isEmpty && isAuthenticated
    }

    private func refreshDirtyHome() {
        guard homeDirty, pendingStopReports == 0, !canGoBack, isAuthenticated,
              let homeLibraryID else { return }
        previewLibrary(homeLibraryID, refresh: true, preservingSelection: true)
    }

    func openHomeWork(_ item: JSONValue) async {
        // A callback from the disappearing home view must not stack the library
        // again. Its catalogue is loaded on return so it cannot delay the detail.
        guard pages.isEmpty, selectedItem == nil else { return }
        // Continue Watching has no page of its own; Back returns to the home row.
        if let library = selectedHomeLibrary, EmbyHomeData.summary(library) != .continue {
            pages.append(TVBrowsePage(item: library, pendingFocusItemID: TVMedia.id(item)))
        }
        await open(item)
    }

    func handleExit(from context: String) {
        guard navigationContext == context else { return }
        if canGoBack { goBack() } else if !isAuthenticated, serverMode != nil { resetServerSelection() }
    }

    func open(_ item: JSONValue) async {
        // Continue Watching has no page to open: its works are the row on the home.
        guard EmbyHomeData.summary(item) != .continue else { return }
        cancelHome()
        userDataError = nil
        if let page = currentPage, page.pendingFocusItemID != nil,
           page.items.contains(where: { TVMedia.id($0) == TVMedia.id(item) }) {
            pages[pages.count - 1].pendingFocusItemID = nil
        }
        if TVMedia.isContainer(item) || item["kind"].string == "favorites" {
            invalidateRequest()
            selectedItem = nil
            clearEpisodeContext(); detailReturnItemID = nil
            // The next page's target may repeat this one's: let it arrive as a change.
            focusTarget = nil
            pages.append(TVBrowsePage(item: item))
            await loadPage(append: false)
        } else {
            await loadDetail(item)
        }
    }

    func goBack() {
        invalidateRequest()
        error = nil
        if let selectedItem {
            focusTarget = "tv.item.\(detailReturnItemID ?? TVMedia.id(selectedItem))"
            self.selectedItem = nil
            clearEpisodeContext(); detailReturnItemID = nil
        } else if let page = pages.popLast() {
            // The favorites page returns to the summary entry, whichever it is by now.
            let id = TVMedia.id(EmbyHomeData.summary(page.item) == nil ? page.item : homeSummary.library)
            focusTarget = pages.isEmpty && libraries.contains(where: { TVMedia.id($0) == id }) ? "tv.library.\(id)" : "tv.item.\(id)"
        }
        if selectedItem == nil, let page = currentPage, page.pendingFocusItemID != nil {
            let generation = beginRequest()
            retryAction = page.items.isEmpty ? .page : .more
            focusTarget = "tv.back"
            returnPageTask = Task { [weak self] in
                guard let self, self.isCurrent(generation), self.currentPage?.id == page.id else { return }
                await self.loadPage(append: !page.items.isEmpty)
            }
        }
        refreshShownFavorites()
        userDataError = nil
        loadSeriesNext()
        if pages.isEmpty, selectedItem == nil {
            if homeDirty { refreshDirtyHome() }
            else if homeCards.isEmpty, let homeLibraryID { previewLibrary(homeLibraryID) }
        }
    }

    /// 我的收藏, when it is the page showing and a favorite changed since it was read.
    private func refreshShownFavorites() {
        guard selectedItem == nil, let page = currentPage, page.favoritesStale, page.pendingFocusItemID == nil else { return }
        // (The page stays due until a reading of it is shown: one cut short, by a
        // card opened while it was out, is begun again on the next return.)
        let target = focusTarget.flatMap { $0.hasPrefix("tv.item.") ? String($0.dropFirst("tv.item.".count)) : nil }
        let position = target.flatMap { id in page.items.firstIndex { TVMedia.id($0) == id } }
        returnPageTask = Task { [weak self] in await self?.refreshFavorites(keeping: target, near: position) }
    }

    /// 我的收藏 read again after a favorite changed: as many works as were showing,
    /// the focus kept on the work it returned to, else on the one now in its place.
    private func refreshFavorites(keeping target: String?, near position: Int?) async {
        guard let page = currentPage, page.item["kind"].string == "favorites", let client, !fixtureActive else { return }
        let id = beginRequest(), changes = favoriteChanges
        retryAction = .page
        do {
            let all = try await EmbyHomeData(api: client).ordered(library: page.item, order: .recent, limit: .max).map(\.item)
            guard isCurrent(id), pages.last?.id == page.id, selectedItem == nil else { return }
            let index = pages.count - 1, shown = Array(all.prefix(max(batchSize, page.items.count)))
            // A change answered while this was out may not be in it: still due, and its next page reads whole.
            let settled = changes == favoriteChanges
            pages[index].favoritesStale = !settled
            pages[index].favoriteWorks = settled ? all : nil
            pages[index].items = shown
            pages[index].hasMore = shown.count < all.count
            busy = false
            if let target, shown.contains(where: { TVMedia.id($0) == target }) { focusTarget = "tv.item." + target }
            else if !shown.isEmpty { focusTarget = "tv.item." + TVMedia.id(shown[min(position ?? 0, shown.count - 1)]) }
            else { focusTarget = "tv.back" }
        } catch {
            fail(error, request: id)
        }
    }

    /// Back to the home page from any page under it (the usage tour starts there).
    func goHome() { while canGoBack { goBack() } }

    func loadMore() async { await loadPage(append: true) }

    /// A response that arrives after backgrounding must not open a new player.
    func suspend() {
        if busy, case .playback = retryAction {
            invalidateRequest()
            error = "播放准备已暂停，请重试。"
            focusTarget = "tv.retry"
        }
    }

    func retry() async {
        switch retryAction {
        case .home: await refresh()
        case .page: await loadPage(append: false)
        case .more: await loadPage(append: true)
        case .detail(let item): await loadDetail(item)
        case .playback(let item, let resume): await play(item, resume: resume)
        }
    }

    func play(_ item: JSONValue, resume shouldResume: Bool, playbackGeneration: UUID? = nil) async {
        let id = beginRequest()
        // Black falls now, not when the server has answered. Going back before
        // that takes the request back.
        let expected = player.expect { [weak self] in
            guard let self, self.requestID == id else { return }
            self.invalidateRequest()
        }
        defer { player.endExpecting(expected); if requestID == id { busy = false } }
        retryAction = .playback(item, shouldResume)
        if fixtureActive {
            do {
                let arguments = ProcessInfo.processInfo.arguments
                guard let flag = arguments.firstIndex(of: "--tv-fixture-media"), arguments.indices.contains(flag + 1) else {
                    throw TVError.message("这是浏览测试样片。需要随隔离测试启动提供本地测试视频才能验证播放。")
                }
                let path = arguments[flag + 1]
                let url: URL?
                if path == "bundled" {
                    url = Bundle.main.url(forResource: "tv-fixture", withExtension: "mp4")
                } else {
                    url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil
                }
                guard let url, (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                    throw TVError.message("未找到本地测试视频，请检查隔离测试资源。")
                }
                // A server that takes its time, for the tests of the wait.
                if let wait = Self.launchValue("--tv-fixture-wait").flatMap(Double.init) {
                    try? await Task.sleep(for: .seconds(wait))
                    guard isCurrent(id) else { return }
                }
                let fixtureSession = EmbySession(serverURL: "http://127.0.0.1:9", userID: "tv-fixture",
                                                 accessToken: "tv-fixture", deviceID: "tv-fixture")
                let fixtureClient = try EmbyClient(session: fixtureSession)
                let playback = EmbyPlayback(url: url, headers: [:], item: item, mediaSourceID: "tv-fixture",
                                            playSessionID: "tv-fixture", startSeconds: shouldResume ? TVMedia.resumeSeconds(item) : 0)
                try player.play(playback, client: fixtureClient)
                busy = false
                if selectedItem != nil { selectedItem = item }
                await prepareEpisodeContext(item)
            } catch {
                fail(error, request: id)
            }
            return
        }
        guard let client else {
            fail(TVError.message("这是浏览测试样片，没有连接媒体服务器。请正常启动并登录后播放。"), request: id)
            return
        }
        var handedToPlayer = false
        do {
            var requestedItem = item
            if !shouldResume, var object = item.object {
                var userData = item["UserData"].object ?? [:]
                userData["PlaybackPositionTicks"] = .number(0)
                object["UserData"] = .object(userData)
                requestedItem = .object(object)
            }
            let playback = try await client.playback(item: requestedItem)
            guard isCurrent(id) else { return }
            if let playbackGeneration, player.playbackGeneration != playbackGeneration { busy = false; return }
            handedToPlayer = true
            try player.play(playback, client: client, session: session)
            busy = false
            if selectedItem != nil { selectedItem = item }
            await prepareEpisodeContext(item)
        } catch {
            guard isCurrent(id) else { return }
            if let playbackGeneration {
                guard handedToPlayer || player.playbackGeneration == playbackGeneration else { return }
                episodeError = error.localizedDescription
            }
            fail(error, request: id)
        }
    }

    private func loadPage(append: Bool) async {
        guard let page = currentPage, !append || page.hasMore else { return }
        let id = beginRequest(), changes = favoriteChanges
        retryAction = append ? .more : .page
        do {
            let result: [JSONValue]
            var totalCount: Int?, whole = false
            var favoriteWorks = page.favoriteWorks
            if fixtureActive {
                result = TVFixtures.children(of: page.item)
            } else if let client {
                if page.item["kind"].string == "favorites" {
                    // Keep episode favorites collapsed to their parent work, as
                    // on home, but expose a bounded page of posters at a time.
                    let all: [JSONValue]
                    if append, let favoriteWorks { all = favoriteWorks }
                    else { all = try await EmbyHomeData(api: client).ordered(library: page.item, order: .recent, limit: .max).map(\.item) }
                    favoriteWorks = all
                    totalCount = all.count
                    if append, page.favoriteWorks == nil {
                        // The favorites changed since the works shown were read: those are
                        // replaced with the new reading, never joined to it at an old count.
                        whole = true
                        result = Array(all.prefix(page.items.count + batchSize))
                    } else {
                        result = Array(all.dropFirst(append ? page.items.count : 0).prefix(batchSize))
                    }
                } else if libraries.contains(where: { TVMedia.id($0) == TVMedia.id(page.item) }) {
                    let works = try await client.libraryItems(in: page.item, startIndex: append ? page.items.count : 0, limit: batchSize,
                                                              sort: librarySort, search: page.search, titles: titles)
                    result = works.items
                    totalCount = works.totalRecordCount
                } else {
                    async let children = client.children(of: page.item, startIndex: append ? page.items.count : 0, limit: batchSize)
                    if !append, ["Series", "Season"].contains(page.item["Type"].string ?? ""), let detail = try? await client.item(id: TVMedia.id(page.item)), isCurrent(id), pages.last?.id == page.id {
                        pages[pages.count - 1].item = detail
                    }
                    result = try await children
                }
            } else {
                busy = false
                return
            }
            guard isCurrent(id), pages.last?.id == page.id else { return }
            let index = pages.count - 1
            pages[index].items = append && !whole ? page.items + result : result
            // A favorite change answered while this was out may not be in it.
            let settled = changes == favoriteChanges
            pages[index].favoriteWorks = settled ? favoriteWorks : nil
            if whole, settled { pages[index].favoritesStale = false }
            if !append { loadSeriesNext() }
            pages[index].hasMore = !fixtureActive && !result.isEmpty && (totalCount.map { pages[index].items.count < $0 } ?? (result.count == batchSize))
            if let target = page.pendingFocusItemID {
                if pages[index].items.contains(where: { TVMedia.id($0) == target }) {
                    pages[index].pendingFocusItemID = nil
                    busy = false
                    focusTarget = "tv.item." + target
                } else if pages[index].hasMore {
                    await loadPage(append: true)
                } else {
                    pages[index].pendingFocusItemID = nil
                    busy = false
                    focusTarget = pages[index].items.first.map { "tv.item." + TVMedia.id($0) } ?? "tv.back"
                }
                return
            }
            busy = false
            if !append, ["Series", "Season"].contains(page.item["Type"].string ?? ""), pageNextEpisode != nil || pageNextPending {
                // The page opens on its title and 继续观看, as the other clients do.
                focusTarget = "tv.detail.nextUp"
            } else if let first = result.first { focusTarget = "tv.item.\(TVMedia.id(first))" }
        } catch {
            fail(error, request: id)
        }
    }

    private func loadDetail(_ item: JSONValue) async {
        if selectedItem == nil { detailReturnItemID = TVMedia.id(item) }
        userDataError = nil
        // A previous detail's auxiliary request must not populate a new detail,
        // including when loading the new item itself fails.
        episodeRequestID = UUID(); episodeLoading = false
        if item["SeriesId"].string != episodeSeriesID || (item["SeasonId"].string ?? item["ParentId"].string) != episodeSeasonID {
            clearEpisodeContext()
        }
        currentEpisodeID = item["Type"].string == "Episode" ? TVMedia.id(item) : nil
        let id = beginRequest()
        defer { if requestID == id { busy = false } }
        retryAction = .detail(item)
        selectedItem = item
        do {
            let detail: JSONValue
            if fixtureActive {
                detail = item
            } else if let client {
                detail = try await client.item(id: TVMedia.id(item))
            } else {
                busy = false
                return
            }
            guard isCurrent(id) else { return }
            // Marks answered while the reading was out (the page showed the list's
            // copy, its buttons working) may be newer than it: those fields stay.
            var shown = detail
            if let current = selectedItem, TVMedia.id(current) == TVMedia.id(item), current["UserData"] != item["UserData"], case .object(var object) = detail {
                let before = item["UserData"].object ?? [:], now = current["UserData"].object ?? [:]
                var data = detail["UserData"].object ?? [:]
                for key in Set(before.keys).union(now.keys) where before[key] != now[key] { data[key] = now[key] }
                object["UserData"] = .object(data); shown = .object(object)
            }
            selectedItem = withLocalEpisodeProgress(shown)
            busy = false
            focusTarget = TVMedia.resumeSeconds(withLocalEpisodeProgress(shown)) > 0 ? "tv.resume" : "tv.play"
            await prepareEpisodeContext(withLocalEpisodeProgress(shown))
        } catch {
            fail(error, request: id)
        }
    }

    var canPlayPreviousEpisode: Bool { adjacentEpisode(offset: -1) != nil }
    var canPlayNextEpisode: Bool { adjacentEpisode(offset: 1) != nil }

    func playPreviousEpisode() async {
        if let item = adjacentEpisode(offset: -1) { await playEpisode(item) }
    }
    func playNextEpisode() async {
        if let item = adjacentEpisode(offset: 1) { await playEpisode(item) }
    }
    func playEpisode(_ item: JSONValue) async {
        guard !busy, !episodeLoading,
              let queued = (episodeQueue + episodeAdjacent).first(where: { TVMedia.id($0) == TVMedia.id(item) }), canPlayEpisode(queued) else { return }
        episodeError = nil
        await play(withLocalEpisodeProgress(queued), resume: true, playbackGeneration: player.playbackGeneration)
    }
    func openEpisode(_ item: JSONValue) async {
        guard selectedItem != nil, !busy, let queued = episodeQueue.first(where: { TVMedia.id($0) == TVMedia.id(item) }) else { return }
        await loadDetail(queued)
    }
    func reloadEpisodeContext() async {
        guard !episodeLoading else { return }
        if let selectedItem, let seasonID = episodeSeasonID,
           seasonID != (selectedItem["SeasonId"].string ?? selectedItem["ParentId"].string) {
            await fetchEpisodePage(append: !episodeQueue.isEmpty)
            return
        }
        if let item = selectedItem, item["Type"].string == "Episode" { await prepareEpisodeContext(item, refresh: true) }
        else if let item = episodeQueue.first(where: { TVMedia.id($0) == currentEpisodeID }) { await prepareEpisodeContext(item, refresh: true) }
    }
    func selectEpisodeSeason(_ season: JSONValue) async {
        guard !episodeLoading, episodeSeasons.contains(where: { TVMedia.id($0) == TVMedia.id(season) }) else { return }
        episodeRequestID = UUID()
        episodeSeasonID = TVMedia.id(season)
        episodeQueue = []; episodeOffset = 0; episodeHasMore = false
        await fetchEpisodePage(append: false)
    }
    func loadMoreEpisodes() async {
        guard !episodeLoading, episodeHasMore else { return }
        await fetchEpisodePage(append: true)
    }
    func loadMoreEpisodeSeasons() async {
        guard !episodeLoading, episodeSeasonsHaveMore, let seriesID = episodeSeriesID, let client else { return }
        let generation = episodeRequestID
        defer { if episodeRequestID == generation { episodeLoading = false } }
        episodeLoading = true; episodeError = nil
        do {
            let page = try await client.seasons(seriesID: seriesID, startIndex: episodeSeasonOffset, limit: batchSize)
            guard episodeCurrent(generation) else { return }
            episodeSeasonOffset += page.items.count
            episodeSeasons = mergedEpisodes(episodeSeasons, page.items, seasons: true)
            episodeSeasonsHaveMore = hasMoreEpisodes(page, offset: episodeSeasonOffset)
            episodeLoading = false
        } catch { episodeFailed(error, generation: generation) }
    }

    /// An episode this client can play: real, not virtual, with an id it will
    /// send (the fixtures' own dotted ids in fixture mode).
    private func canPlayEpisode(_ item: JSONValue) -> Bool {
        fixtureActive ? EmbyNextEpisode.isFixturePlayable(item) : EmbyNextEpisode.isPlayable(item)
    }
    private func adjacentEpisode(offset: Int) -> JSONValue? {
        guard !episodeLoading, let currentEpisodeID,
              let index = episodeAdjacent.firstIndex(where: { TVMedia.id($0) == currentEpisodeID }),
              episodeAdjacent.indices.contains(index + offset) else { return nil }
        let target = episodeAdjacent[index + offset]
        return withLocalEpisodeProgress(episodeQueue.first { TVMedia.id($0) == TVMedia.id(target) } ?? target)
    }
    private func prepareEpisodeContext(_ item: JSONValue, refresh: Bool = false) async {
        guard item["Type"].string == "Episode" else { clearEpisodeContext(); return }
        currentEpisodeID = TVMedia.id(item)
        guard let seriesID = item["SeriesId"].string, let seasonID = item["SeasonId"].string ?? item["ParentId"].string else {
            clearEpisodeContext(); currentEpisodeID = TVMedia.id(item)
            episodeError = "服务器没有提供此集的剧集或季信息。"
            return
        }
        let sameSeason = episodeSeriesID == seriesID && episodeSeasonID == seasonID && !refresh
        let sameSeries = episodeSeriesID == seriesID && !episodeSeasons.isEmpty && !refresh
        episodeRequestID = UUID(); let generation = episodeRequestID
        defer { if episodeRequestID == generation { episodeLoading = false } }
        episodeSeriesID = seriesID; episodeSeasonID = seasonID
        episodeLoading = true; episodeError = nil; episodeAdjacent = []
        if !sameSeason { episodeQueue = []; episodeOffset = 0; episodeHasMore = false }
        if !sameSeries { episodeSeasons = []; episodeSeasonOffset = 0; episodeSeasonsHaveMore = false }
        do {
            let seasons: EmbyItemPage?
            let episodes: EmbyItemPage?
            let adjacent: [JSONValue]
            if fixtureActive {
                seasons = sameSeries ? nil : EmbyItemPage(items: TVFixtures.children(of: .object(["Id": .string(seriesID)])))
                let all = TVFixtures.children(of: .object(["Id": .string(seasonID)]))
                episodes = sameSeason ? nil : EmbyItemPage(items: all, totalRecordCount: all.count)
                adjacent = all
            } else if let client {
                seasons = sameSeries ? nil : try await client.seasons(seriesID: seriesID, limit: batchSize)
                guard episodeCurrent(generation) else { return }
                episodes = sameSeason ? nil : try await client.episodes(seriesID: seriesID, seasonID: seasonID, limit: batchSize)
                guard episodeCurrent(generation) else { return }
                adjacent = try await client.episodes(seriesID: seriesID, seasonID: seasonID, adjacentTo: TVMedia.id(item)).items
            } else { clearEpisodeContext(); return }
            guard episodeCurrent(generation) else { return }
            if let seasons {
                episodeSeasons = seasons.items.filter { EmbyNextEpisode.hasUsableID($0, fixture: fixtureActive) }; episodeSeasonOffset = seasons.items.count
                episodeSeasonsHaveMore = hasMoreEpisodes(seasons, offset: episodeSeasonOffset)
            }
            // Keep the current season selectable even when it is beyond page 1.
            if !episodeSeasons.contains(where: { TVMedia.id($0) == seasonID }) {
                var season: [String: JSONValue] = ["Id": .string(seasonID), "Type": .string("Season"), "SeriesId": .string(seriesID)]
                if let name = item["SeasonName"].string { season["Name"] = .string(name) }
                else if let number = item["ParentIndexNumber"].number, number.isFinite, number >= 0, number <= 9999 {
                    season["Name"] = .string("第 \(Int(number)) 季")
                } else { season["Name"] = .string("当前季") }
                season["IndexNumber"] = item["ParentIndexNumber"]
                episodeSeasons = mergedEpisodes(episodeSeasons, [.object(season)], seasons: true)
            }
            if let episodes {
                episodeQueue = episodes.items; episodeOffset = episodes.items.count
                episodeHasMore = hasMoreEpisodes(episodes, offset: episodeOffset)
            }
            // Neighbours that cannot play (virtual, or an id the client will not send) are no previous or next episode.
            let sameSeasonAdjacent = adjacent.filter { canPlayEpisode($0) && ($0["SeasonId"].string ?? seasonID) == seasonID }
            episodeQueue = mergedEpisodes(episodeQueue, sameSeasonAdjacent + [item])
            // Once the season's list is whole, its numbers say what comes before and after: the server may list
            // specials by air date, or one between two episodes, where its three items hold no neighbour.
            // Not where some of the list has another numbering (a special in the season's own folder) or some of
            // the season another folder: the server's order knows where those belong.
            let number = item["ParentIndexNumber"].number
            let listed = episodeQueue.filter { ($0["SeasonId"].string ?? seasonID) == seasonID || $0["ParentIndexNumber"].number == number }
            let together = listed.allSatisfy { ($0["SeasonId"].string ?? seasonID) == seasonID && $0["ParentIndexNumber"].number == number }
            let numbers = listed.compactMap { $0["IndexNumber"].number }
            let whole = together && episodeOffset > 0 && !episodeHasMore && numbers.count == listed.count && Set(numbers).count == numbers.count
            episodeAdjacent = whole ? listed : sameSeasonAdjacent
            episodeLoading = false
        } catch { episodeFailed(error, generation: generation) }
    }
    private func fetchEpisodePage(append: Bool) async {
        guard let seriesID = episodeSeriesID, let seasonID = episodeSeasonID else { return }
        let generation = episodeRequestID
        defer { if episodeRequestID == generation { episodeLoading = false } }
        episodeLoading = true; episodeError = nil
        do {
            let page: EmbyItemPage
            if fixtureActive {
                let all = TVFixtures.children(of: .object(["Id": .string(seasonID)]))
                page = EmbyItemPage(items: Array(all.dropFirst(append ? episodeOffset : 0).prefix(batchSize)), totalRecordCount: all.count)
            } else if let client {
                page = try await client.episodes(seriesID: seriesID, seasonID: seasonID, startIndex: append ? episodeOffset : 0, limit: batchSize)
            } else { clearEpisodeContext(); return }
            guard episodeCurrent(generation) else { return }
            episodeOffset = (append ? episodeOffset : 0) + page.items.count
            episodeQueue = mergedEpisodes(append ? episodeQueue : [], page.items)
            episodeHasMore = hasMoreEpisodes(page, offset: episodeOffset)
            episodeLoading = false
        } catch { episodeFailed(error, generation: generation) }
    }
    private func hasMoreEpisodes(_ page: EmbyItemPage, offset: Int) -> Bool {
        !page.items.isEmpty && (page.totalRecordCount.map { offset < $0 } ?? (page.items.count == batchSize))
    }
    private func mergedEpisodes(_ old: [JSONValue], _ new: [JSONValue], seasons: Bool = false) -> [JSONValue] {
        var seen = Set<String>()
        // Prefer existing rows: they can contain a stop position not reported to
        // Emby yet. New page/adjacency responses must not erase that local state.
        // Missing (Virtual) episodes cannot play, so the season list leaves them out as the desktop does;
        // so are episodes and seasons with an id the client will not send. (The page offsets count what
        // the server sent, these too.)
        let usable: (JSONValue) -> Bool = seasons ? { EmbyNextEpisode.hasUsableID($0, fixture: self.fixtureActive) } : canPlayEpisode
        return (old + new).filter { usable($0) && seen.insert(TVMedia.id($0)).inserted }.map(withLocalEpisodeProgress).sorted {
            let firstSeason = seasons ? 0 : $0["ParentIndexNumber"].number ?? 0
            let secondSeason = seasons ? 0 : $1["ParentIndexNumber"].number ?? 0
            if firstSeason != secondSeason { return firstSeason < secondSeason }
            let first = $0["IndexNumber"].number ?? 0, second = $1["IndexNumber"].number ?? 0
            if first != second { return first < second }
            return TVMedia.id($0) < TVMedia.id($1)
        }
    }
    private func withLocalEpisodeProgress(_ item: JSONValue) -> JSONValue {
        let id = TVMedia.id(item)
        guard item["Type"].string == "Episode", let local = localEpisodeUserData[id], var object = item.object else { return item }
        // Once the server has the report, or a later play on another device, its own is shown.
        if EpisodeProgress.serverCaughtUp(server: item["UserData"], local: local.userData, reportedAt: local.reportedAt) {
            localEpisodeUserData[id] = nil
            return item
        }
        object["UserData"] = local.userData
        return .object(object)
    }
    private func episodeCurrent(_ generation: UUID) -> Bool {
        episodeRequestID == generation && isAuthenticated && !Task.isCancelled
    }
    private func episodeFailed(_ error: Error, generation: UUID) {
        guard episodeCurrent(generation) else { return }
        episodeLoading = false; episodeError = error.localizedDescription
    }
    private func clearEpisodeContext() {
        episodeRequestID = UUID(); episodeQueue = []; episodeSeasons = []; episodeAdjacent = []
        episodeSeriesID = nil; episodeSeasonID = nil; currentEpisodeID = nil
        episodeLoading = false; episodeError = nil; episodeHasMore = false; episodeSeasonsHaveMore = false
        episodeOffset = 0; episodeSeasonOffset = 0
    }

    private func dedicatedServer() async throws -> String {
        let presets = ServerPresets.bundled
        let candidates = ServerPresets.onLocalSubnet(presets.localIP) ? [presets.local, presets.remote] : [presets.remote]
        var lastError: Error = TVError.message("暂时无法连接专属服务器。")
        for candidate in candidates {
            do {
                _ = try await EmbyClient.publicInfo(server: candidate)
                return candidate
            } catch {
                try Task.checkCancellation()
                lastError = error
            }
        }
        throw lastError
    }

    private func updateProgress(item: JSONValue, position: Double, duration: Double) {
        guard position.isFinite, position >= 0 else { return }
        // The stop report follows any outstanding progress report. Keep the
        // local row visible until that sequence finishes, then fetch fresh work
        // ordering and episode counts when the user returns home.
        if client != nil, !fixtureActive { homeDirty = true; pendingStopReports += 1 }
        let completed = duration.isFinite && duration > 0 && position >= max(0, duration - 0.5)
        let seconds = completed ? 0 : min(position, 600_000_000)
        let id = TVMedia.id(item)
        func updated(_ value: JSONValue) -> JSONValue {
            guard TVMedia.id(value) == id, var object = value.object else { return value }
            var userData = value["UserData"].object ?? [:]
            userData["PlaybackPositionTicks"] = .number((seconds * 10_000_000).rounded(.down))
            if duration.isFinite, duration > 0 {
                userData["PlayedPercentage"] = .number(completed ? 100 : min(100, position / duration * 100))
            }
            if completed { userData["Played"] = .bool(true) }
            object["UserData"] = .object(userData)
            return .object(object)
        }
        if let selectedItem { self.selectedItem = updated(selectedItem) }
        if item["Type"].string == "Episode" { localEpisodeUserData[id] = (updated(item)["UserData"], Date()) }
        episodeQueue = episodeQueue.map(updated)
        episodeAdjacent = episodeAdjacent.map(updated)
        for index in pages.indices { pages[index].items = pages[index].items.map(updated) }
        homeCache.removeAll()
        let workID = item["Type"].string == "Episode" ? item["SeriesId"].string ?? id : id
        if let index = homeCards.firstIndex(where: { $0.id == workID }) {
            homeCards[index].item = updated(homeCards[index].item)
            homeCards[index].resumeItem = seconds > 0 ? updated(item) : nil
        }
        if seconds > 0 {
            if resume.contains(where: { TVMedia.id($0) == id }) {
                resume = resume.map(updated)
            } else {
                resume.insert(updated(item), at: 0)
            }
        } else {
            resume.removeAll { TVMedia.id($0) == id }
        }
        loadSeriesNext()
    }

    private func beginRequest() -> UUID {
        requestID = UUID()
        busy = true
        error = nil
        return requestID
    }

    private func invalidateRequest() {
        returnPageTask?.cancel(); returnPageTask = nil
        requestID = UUID()
        busy = false
    }

    private func isCurrent(_ id: UUID) -> Bool { requestID == id && !Task.isCancelled }

    private func fail(_ error: Error, request id: UUID) {
        guard isCurrent(id) else { return }
        busy = false
        self.error = error.localizedDescription
        if isAuthenticated { focusTarget = "tv.retry" }
    }
}

private enum TVError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let message): message }
    }
}

enum TVMedia {
    static func id(_ item: JSONValue) -> String { item["Id"].string ?? "unknown" }
    /// For the screen only; matching and reporting read the item's own Name.
    static func title(_ item: JSONValue) -> String { EmbyHomeData.displayName(item) ?? "未命名媒体" }
    static func plainText(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func isContainer(_ item: JSONValue) -> Bool {
        item["IsFolder"].bool == true || ["CollectionFolder", "UserView", "Folder", "BoxSet", "Series", "Season"].contains(item["Type"].string ?? "")
    }
    static func episodeLabel(_ item: JSONValue) -> String? {
        guard item["Type"].string == "Episode",
              let season = item["ParentIndexNumber"].number, let episode = item["IndexNumber"].number,
              season.isFinite, episode.isFinite, season >= 0, episode >= 0, season <= 9999, episode <= 9999,
              season.rounded() == season, episode.rounded() == episode else { return nil }
        return String(format: "S%02dE%02d", Int(season), Int(episode))
    }
    static func subtitle(_ item: JSONValue) -> String {
        if let episode = episodeLabel(item) {
            return [item["SeriesName"].string, episode].compactMap { $0 }.joined(separator: " · ")
        }
        let year = item["ProductionYear"].number.map { String(boundedInteger($0, maximum: 9999)) }
        let seconds = (item["RunTimeTicks"].number ?? 0) / 10_000_000
        let duration = seconds > 0 ? "\(boundedInteger(seconds / 60, maximum: 10_000_000)) 分钟" : nil
        return [year, duration].compactMap { $0 }.joined(separator: " · ")
    }
    /// Watched, partly watched or unwatched, from the server's user data.
    /// Series and seasons report how many of their episodes are still unwatched.
    static func watchState(_ item: JSONValue) -> TVWatchState {
        let data = item["UserData"]
        if data["Played"].bool == true { return .played }
        if isContainer(item) {
            let count = boundedInteger(data["UnplayedItemCount"].number, maximum: 99_999)
            return count > 0 ? .remaining(count) : .unplayed
        }
        if let percent = data["PlayedPercentage"].number, percent.isFinite, percent > 0, percent < 100 { return .partial(percent / 100) }
        let runtime = (item["RunTimeTicks"].number ?? 0) / 10_000_000
        if resumeSeconds(item) > 0, runtime.isFinite, runtime > 0 { return .partial(min(0.99, resumeSeconds(item) / runtime)) }
        return .unplayed
    }
    static func resumeSeconds(_ item: JSONValue) -> Double {
        let seconds = (item["UserData"]["PlaybackPositionTicks"].number ?? 0) / 10_000_000
        return seconds.isFinite ? min(max(0, seconds), 600_000_000) : 0
    }
    static func time(_ seconds: Double) -> String {
        let total = boundedInteger(seconds, maximum: 600_000_000)
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
    private static func boundedInteger(_ value: Double?, maximum: Double) -> Int {
        guard let value, value.isFinite else { return 0 }
        return Int(min(max(0, value), maximum))
    }
}

/// Explicit launch-only fixtures never read or mutate the production Keychain.
private enum TVFixtures {
    static let libraries: [JSONValue] = [
        .object(["Id": .string("fixture.movies"), "Name": .string("电影"), "Type": .string("CollectionFolder"), "CollectionType": .string("movies")]),
        .object(["Id": .string("fixture.series"), "Name": .string("剧集"), "Type": .string("CollectionFolder"), "CollectionType": .string("tvshows")]),
    ]
    /// --tv-fixture-showcase adds what the detail pages must also lay out:
    /// a specials season, a long title and a long description, and episodes
    /// the server calls by their file names, with a title in it and without;
    /// on the anime wall, a first row of cards with every mark at once.
    static let showcase = ProcessInfo.processInfo.arguments.contains("--tv-fixture-showcase")
    static let movie: JSONValue = .object(metadata.merging([
        "Id": .string("fixture.movie"), "Name": .string("星海远航"), "Type": .string("Movie"),
        "ProductionYear": .number(2026), "RunTimeTicks": .number(6_600.0 * 10_000_000),
        "Overview": .string("隔离测试内容：检验遥控器焦点、影片详情和返回导航。此内容未连接真实媒体服务器。"),
    ], uniquingKeysWith: { _, new in new }))
    private static func episodeName(_ number: Int, season: Int) -> String {
        switch season {
        case 1 where showcase && number == 2: "星海纪事 (2026) [tmdbid=100001] S01E02 第02集 - 群星之间 1080p WEB-DL.mkv"
        case 2 where showcase && number == 1: "Xinghai.Jishi.S02E01.1080p.WEB-DL.x265-GROUP.mkv"
        case 0: "特别篇：在群星尽头写给下一位旅人的长信，以及那些没有来得及说出口的话"
        case 1: number == 1 ? "启程" : "群星之间"
        default: number == 1 ? "归航" : "新的航线"
        }
    }
    static func episode(_ number: Int, season: Int = 1) -> JSONValue {
        var fields = metadata
        fields.merge([
            "Id": .string(season == 1 ? "fixture.episode.\(number)" : "fixture.episode.s\(season).\(number)"),
            "Name": .string(episodeName(number, season: season)),
            "Type": .string("Episode"), "SeriesName": .string("星海纪事"), "ParentIndexNumber": .number(Double(season)),
            "SeriesId": .string("fixture.show"), "SeasonId": .string(season == 1 ? "fixture.season" : "fixture.season.\(season)"),
            "SeasonName": .string(season == 0 ? "特别篇" : "第 \(season) 季"),
            "PremiereDate": .string(String(format: "2026-%02d-%02dT00:00:00.0000000Z", season == 2 ? 10 : 4, min(28, 3 + number * 7))),
            "IndexNumber": .number(Double(number)), "RunTimeTicks": .number(2_700.0 * 10_000_000),
            "Overview": .string("隔离测试剧集，用于检查 SXXEXX 集数标记、切季选集与继续播放入口。"),
            "UserData": .object(["PlaybackPositionTicks": .number(season == 1 && number == 1 ? 40_000_000 : 0),
                                 "Played": .bool(showcase && season == 2 && number == 1)]),
        ], uniquingKeysWith: { _, new in new })
        return .object(fields)
    }
    static func children(of item: JSONValue) -> [JSONValue] {
        switch TVMedia.id(item) {
        case "fixture.movies": [movie]
        case "fixture.series": [container(id: "fixture.show", name: "星海纪事", type: "Series")]
        case "fixture.show": (showcase ? [season(0)] : []) + [season(1), season(2)]
        case "fixture.season": [episode(1), episode(2)]
        case "fixture.season.2": [episode(1, season: 2), episode(2, season: 2)]
        case "fixture.season.0": showcase ? [episode(1, season: 0)] : []
        case "tigerest-favorites": [movie, container(id: "fixture.show", name: "星海纪事", type: "Series")]
        default: []
        }
    }
    private static let metadata: [String: JSONValue] = [
        "ProductionYear": .number(2026), "Genres": .array([.string("科幻"), .string("冒险")]),
        "CommunityRating": .number(8.6), "Studios": .array([.object(["Name": .string("测试工作室")])]),
        "People": .array([.object(["Name": .string("测试导演"), "Type": .string("Director")]),
                          .object(["Name": .string("测试演员"), "Type": .string("Actor"), "Role": .string("船长")])]),
        "MediaSources": .array([.object(["Container": .string("mp4"), "MediaStreams": .array([
            .object(["Type": .string("Video"), "Codec": .string("h264"), "Width": .number(1920), "Height": .number(1080)]),
            .object(["Type": .string("Audio"), "Codec": .string("aac"), "Channels": .number(2)])])])])
    ]
    private static func season(_ number: Int) -> JSONValue {
        var item = container(id: number == 1 ? "fixture.season" : "fixture.season.\(number)", name: number == 0 ? "特别篇" : "第 \(number) 季", type: "Season").object!
        item["SeriesId"] = .string("fixture.show"); item["IndexNumber"] = .number(Double(number)); item["SeriesName"] = .string("星海纪事")
        return .object(item)
    }
    static func homeCards(library: JSONValue) -> [EmbyHomeCard] {
        if TVMedia.id(library) == "fixture.movies" { return [EmbyHomeCard(item: movie)] }
        var series = EmbyHomeCard(item: container(id: "fixture.show", name: "星海纪事", type: "Series"), latestEpisode: episode(2), resumeItem: episode(1))
        series.watchState = .init(unwatched: true, played: 0, total: 2)
        return TVMedia.id(library) == "tigerest-favorites" ? [series, EmbyHomeCard(item: movie)] : [series]
    }
    private static func container(id: String, name: String, type: String) -> JSONValue {
        var item = metadata
        item.merge(["Id": .string(id), "Name": .string(name), "Type": .string(type), "IsFolder": .bool(true),
                    "Overview": .string(showcase ? "星海纪事：隔离测试的剧集资料。一艘小小的测绘船离开港口，沿着旧航图去寻找失联的灯塔。船员们在每一站停留，修好坏掉的信标，也听见了各自留在岸上的故事。这段简介故意写得很长，用来检查详情页只显示两行、其余内容留到下方剧情简介的排版。" : "星海纪事：隔离测试的剧集资料。")],
                   uniquingKeysWith: { _, new in new })
        return .object(item)
    }
}
