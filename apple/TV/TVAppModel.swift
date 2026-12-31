import AppleCore
import Combine
import Foundation

enum TVServerMode {
    case dedicated, selfHosted
}

enum TVWatchState: Equatable {
    case unplayed, partial(Double), played, remaining(Int)
}

/// 继续观看 on the page of a series, or of a season too long to be read whole: asked of the server.
struct TVSeriesNext: Equatable {
    /// The series or the season.
    let seriesID: String
    /// The signed-in session the answer came from: another server may have a
    /// series with the same id.
    let session: UUID
    let choice: EmbyNextEpisode.Choice
}

struct TVBrowsePage: Identifiable {
    /// library, folder (also a box set or a playlist) and favorites are walls; work is the page of a series or season;
    /// search looks through the whole server (TVSearch); film is the page of a film that lies under one like it.
    enum Kind { case library, folder, favorites, work, search, film }
    let id = UUID()
    var kind = Kind.work
    var item: JSONValue
    var items: [JSONValue] = []
    /// How many the server has sent: a work that comes twice, the library having grown meanwhile, shows once.
    var received = 0
    var hasMore = false
    /// Every favorite; `items` are those the query leaves, a page at a time.
    var favoriteWorks: [JSONValue]?
    /// A mark changed on the server since this page was read, which may bring
    /// works in or take them out: it is read again when it shows next.
    var stale = false
    var pendingFocusItemID: String?
    /// What a wall is asked for, and the number of works the server has of it.
    var query = LibraryQuery()
    var total: Int?
    /// The items shown answer the question before; the new answer is on its way.
    var asking = false
    /// What there is to filter by, nil until it was read, and whether a mark has changed its numbers.
    var offers: LibraryOffers?
    var offersStale = false
    /// How the works are drawn: as the viewer chose, or as their pictures are.
    var look: LibraryLook?
    var fitting = LibraryLook.posters
    /// When the server last answered; nil while the page still waits for its first answer, or one was cut short.
    var readAt: Date?
    /// Of a film's page that lies under another: the card it was opened from.
    var openedFrom: String?
    var shownLook: LibraryLook { look ?? fitting }
    var search: String { query.search }
    var sorts: [LibrarySort] { kind == .favorites ? LibrarySort.allCases.filter { $0 != .length } : LibrarySort.of(item) }
    var title: String { TVMedia.title(item) }
    private var unit: String { kind == .favorites || ["tvshows", "movies"].contains(item["CollectionType"].string ?? "") ? "部" : "项" }
    /// 「36 / 1456 部」 once anything is chosen, 「1456 部」 before; of a search what was found so far.
    var countText: String {
        guard readAt != nil else { return "" }
        let count = total ?? items.count, all = offers?.total
        if !query.search.isEmpty { return hasMore ? "找到 \(max(count, items.count)) \(unit)以上" : "找到 \(items.count) \(unit)" }
        guard !query.filters.isEmpty, let all, all >= count else { return "\(count) \(unit)" }
        return "\(count) / \(all) \(unit)"
    }
    var presets: [LibraryPreset] { LibraryPreset.of(offers ?? LibraryOffers(), sorts: sorts, size: total ?? items.count) }
}

@MainActor
final class TVAppModel: ObservableObject {
    @Published private(set) var session: EmbySession? { didSet { diagnostics.setScope(session?.storageIdentity ?? "") } }
    /// What happened in the last ten minutes, for a fault report; it goes with the signed-in user.
    let diagnostics = DiagnosticsLog(client: "Apple TV")
    var deviceFacts: () -> [String] = { [] }
    /// 上报问题 over a film, or after one that broke off. The settings show theirs themselves.
    @Published private(set) var report: TVReport?
    private var reportFixture: TVReportFixture?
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
    /// What the sign-in form is to be corrected in: the focus goes there.
    @Published private(set) var loginFault: TVLoginFault?
    /// The server that answers at the typed address, before anything is sent to it.
    @Published private(set) var foundServer: String?
    private var finding: Task<Void, Never>?
    @Published private(set) var pages: [TVBrowsePage] = [] { didSet { followAnimeWalls() } }
    /// The anime wall of each open library page that has one; the others are walls the server lists.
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
    /// A long season is being read to its end behind the open list; what is there can be chosen meanwhile.
    @Published private(set) var episodeReading = false
    @Published private(set) var episodeSeasonsHaveMore = false
    @Published private var fixtureActive = false
    @Published private(set) var seriesNext: TVSeriesNext?
    /// The series whose 继续观看 is being asked of the server.
    @Published private(set) var seriesNextLoading: String?
    /// Favorite and watched changes still waiting for the server, by item id.
    @Published private(set) var userDataPending: Set<String> = []
    /// Why the last favorite or watched change did not happen.
    @Published private(set) var userDataError: String?
    /// Said for a moment over whatever shows: what came of a mark or a report.
    @Published private(set) var notice: String?
    private var noticeTask: Task<Void, Never>?
    /// The work each wall's focus was on last. Not published: it changes with every step of the remote.
    private var pointed: [UUID: String] = [:]
    /// What was chosen for each library's wall, kept on this Apple TV.
    private var wallChoices = WallChoices()
    /// The order of a library nothing was chosen for: the one choice of earlier versions for all of them.
    private let ownSort: LibrarySort
    /// Chooses among so many works, for 随机一部.
    var pick: (Int) -> Int = { Int.random(in: 0..<$0) }

    let player = TVPlaybackController()
    let fixtureMode: Bool
    private let store: TVSessionStore
    private var started = false
    private var requestID = UUID()
    private let batchSize = 80
    private var retryAction: RetryAction = .home
    /// A server that could not be reached is asked again by itself, for the page that did not come and for the row of
    /// works on the home page. Only what reads is done once more then: no film, no sign-in, no mark.
    let rounds: RetryRounds, homeRounds: RetryRounds
    /// The request that begins next is one of those, and no choice of the viewer's.
    private var goingAgain = false
    private var homeTask: Task<Void, Never>?
    private var homeRequestID = UUID()
    private var homeCache: [String: (Date, [EmbyHomeCard])] = [:]
    private var homeDirty = false
    private var pendingStopReports = 0
    /// When another app took the screen.
    private var leftAt: Date?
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
    /// The list has titles in it; until then a search knows only what the server finds.
    private var titlesReady = false
    /// These choices stay on this Apple TV; the fixture mode neither reads nor writes them.
    private let defaults: UserDefaults
    /// Where the anime wall keeps what it has read, one folder for each user of each server.
    private let animeRoot: URL
    /// In the fixture the anime wall is drawn on invented works, and only
    /// when started with --tv-anime-wall: the other fixture tests are of the
    /// walls the server lists.
    private let animeWallPreview: Bool
    /// What the backend answered for the signed-in user, shared by that user's walls.
    private var animeBackend: (scope: String, backend: AnimeBackend)?
    /// The character tables every client matches titles with.
    nonisolated static let bundledSearchTables = Bundle.main.resourceURL
        .flatMap { try? Data(contentsOf: $0.appending(path: "Web/library_search_tables.json")) }.flatMap { try? SearchTables(json: $0) }

    private enum RetryAction {
        case home, page, more, again, detail(JSONValue), playback(JSONValue, Bool), work(JSONValue, Bool)
    }
    /// The work whose page still shows what its card knew: the reading of it was not answered yet, or was cut short.
    private var detailUnread: String?

    init(fixtureMode: Bool = ProcessInfo.processInfo.arguments.contains("--tv-fixture"),
         store: TVSessionStore = TVSessionStore(), searchTables: SearchTables? = TVAppModel.bundledSearchTables,
         searchRoot: URL = URL.cachesDirectory.appending(path: "TigerestTV/LibrarySearch"),
         animeRoot: URL = URL.cachesDirectory.appending(path: "TigerestTV/AnimeIndex"), defaults: UserDefaults = .standard,
         animeWallPreview: Bool = ProcessInfo.processInfo.arguments.contains("--tv-anime-wall"),
         rounds: RetryRounds? = nil, homeRounds: RetryRounds? = nil) {
        self.rounds = rounds ?? RetryRounds(); self.homeRounds = homeRounds ?? RetryRounds()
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
        serverNames = fixtureMode ? [:] : (defaults.dictionary(forKey: Self.namesKey) as? [String: String]) ?? [:]
        ownSort = fixtureMode ? .name : LibrarySort(rawValue: defaults.string(forKey: "tv.library.sort") ?? "") ?? .name
        if !fixtureMode { wallChoices = WallChoices(data: defaults.data(forKey: Self.wallChoicesKey)) }
        animeWall = fixtureMode || defaults.object(forKey: "tv.library.animeWall") as? Bool ?? true
        animeMetadata = fixtureMode || defaults.object(forKey: "tv.library.animeMetadata") as? Bool ?? true
        // A fixture run starts from the default or from --tv-fixture-accent, and keeps nothing.
        accentChoice = AccentPalette(fixtureMode ? Self.launchValue("--tv-fixture-accent") : defaults.string(forKey: "tv.appearance.accent")).chosen
        player.onStopped = { [weak self] item, position, duration in
            self?.updateProgress(item: item, position: position, duration: duration)
        }
        player.log = { [weak self] in self?.diagnostics.record($0, $1) }
        player.successorAsked = { [weak self] in self?.busy == true }
        player.hasSuccessor = { [weak self] in self?.nextEpisode != nil }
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
            self.refreshShownWall()
            // (Played from a card of it: the wall was under the player all the while and does not appear anew.)
            if self.pendingStopReports == 0, self.selectedItem == nil { self.currentAnimeWall?.source.marked() }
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
            diagnostics.setScope("fixture")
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
        error = nil; loginFault = nil; forgetFound()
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
        error = nil; loginFault = nil; forgetFound()
        serverURL = ""
    }
    private func forgetFound() { finding?.cancel(); finding = nil; foundServer = nil }

    /// Where a typed address leads (`EmbyClient.locate`), and in words what is wrong with it.
    private func located(_ typed: String) async throws -> (address: String, info: EmbyServerInfo) {
        let value = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw TVError.message("请输入服务器地址。") }
        guard let canonical = ServerHistory.canonicalAddress(value.contains("://") ? value : "http://" + value) else { throw CoreError.invalidAddress }
        do { return try await EmbyClient.locate(server: canonical) }
        catch let error as URLError { throw TVError.connection(error) }
        catch let error as ServerCheck.Problem { throw TVError.message(ServerCheck.words(error)) }
    }
    /// The address was typed: which server is there is said at once, before the password is typed with the remote.
    func findServer() {
        forgetFound()
        let typed = serverURL
        guard serverMode == .selfHosted, !busy, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        error = nil; loginFault = nil
        finding = Task { [weak self] in
            guard let self else { return }
            do {
                let found = try await self.located(typed)
                guard !Task.isCancelled, self.serverURL == typed else { return }
                self.foundServer = "已找到 " + found.info.name + " · " + ([found.info.kind.rawValue.capitalized, found.info.version].compactMap { $0 }.joined(separator: " "))
            } catch {
                guard !Task.isCancelled, self.serverURL == typed, !self.busy else { return }
                self.error = error.localizedDescription; self.loginFault = TVLoginFault(.server)
            }
        }
    }

    func login(username: String, password: String) async {
        guard !fixtureMode else {
            error = "此启动为隔离测试模式。请正常启动应用后登录服务器。"
            return
        }
        guard serverMode != nil, !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = "请输入用户名。"; loginFault = TVLoginFault(.username)
            return
        }
        let submittedURL = serverURL
        // TestFlight builds list no dedicated server; its typed address still connects as one.
        let mode: TVServerMode = Distribution.testFlight && serverMode == .selfHosted && ServerPresets.bundled.contains(typed: submittedURL) ? .dedicated : serverMode!
        var replacing = editingServerKey
        forgetFound(); loginFault = nil
        let id = beginRequest()
        var fault = TVLoginFault.Field.server
        do {
            let server: String
            // The public info says whether a self-hosted server is Emby or Jellyfin.
            var info: EmbyServerInfo?
            if mode == .dedicated {
                server = try await dedicatedServer()
                info = try await EmbyClient.serverInfo(server: server)
            } else {
                let found = try await located(submittedURL)
                server = found.address; info = found.info
                // Sent on from http to https of its host, a server stands in the list once, under its name.
                let typed = submittedURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if replacing == nil, let asked = ServerHistory.key(mode: "custom", address: typed.contains("://") ? typed : "http://" + typed),
                   asked != ServerHistory.key(mode: "custom", address: server), rememberedServers.contains(where: { $0.key == asked }) { replacing = asked }
            }
            guard isCurrent(id) else { return }
            fault = .password
            let deviceID = try store.deviceID()
            let saved: EmbySession
            do {
                saved = try await EmbyClient.login(server: server, username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                                                   password: password, deviceID: deviceID, serverInfo: info)
            } catch EmbyClientError.unauthorized { throw TVError.message("用户名或密码不对") }
            guard isCurrent(id) else { return }
            let authenticatedClient = try EmbyClient(session: saved)
            let loadedLibraries = try await authenticatedClient.libraries()
            guard isCurrent(id) else { return }
            try commitServer(saved, client: authenticatedClient, libraries: loadedLibraries,
                             mode: mode == .dedicated ? "tigerest" : "custom", replacing: replacing, name: info?.name)
        } catch {
            guard isCurrent(id) else { return }
            fail(error, request: id)
            loginFault = TVLoginFault(mode == .dedicated && fault == .server ? .username : fault)
        }
    }

    var rememberedServers: [ServerHistory.Record] { savedServers.records }
    var currentServerKey: String? { savedServers.currentKey }
    func openServerSettings() {
        invalidateRequest(); cancelHome(); resetServerSelection(); showServerPicker = true
    }
    /// The server does not know this sign-in any more (or refuses it this once). What is said then is the same everywhere.
    nonisolated static func signInExpired(_ words: String?) -> Bool { words != nil && words == EmbyClientError.unauthorized.errorDescription }
    /// The form of the server that is open, with its address. The sign-in there is stays until the new one has been accepted.
    func signInAgain() {
        guard let session else { return }
        let record = rememberedServers.first { $0.key == currentServerKey }
        openServerSettings()
        selectServer(record?.mode == "tigerest" ? .dedicated : .selfHosted)
        if serverMode == .selfHosted { serverURL = record?.address ?? session.serverURL }
    }
    /// Its sign-in was given up, or never kept: connecting leads to the form.
    func needsSignIn(_ record: ServerHistory.Record) -> Bool { savedServers.cached(key: record.key) == nil }
    func closeServerSettings() {
        resetServerSelection(); showServerPicker = false; refreshShownWall()
        // The home page never came, and what was said of that went with the list.
        if isAuthenticated, !fixtureMode, libraries.isEmpty, !canGoBack { Task { await refresh() } }
    }
    func editServer(_ record: ServerHistory.Record) {
        selectServer(.selfHosted); serverURL = record.address; editingServerKey = record.key
    }
    func forgetServer(_ key: String) {
        invalidateRequest()
        let forgotten = savedServers.cached(key: key)
        do {
            try store.forget(key); savedServers = try store.loadState(); error = nil
            renameServer(key, to: nil)
            if let forgotten, !fixtureMode {
                LibraryTitles.remove(root: searchRoot, session: forgotten); keepSearches([], of: forgotten.storageIdentity)
                AnimeIndexStore.remove(root: animeRoot, session: forgotten)
                // Another user of the same server keeps the choices.
                wallChoices.retain(savedServers.records.compactMap { savedServers.cached(key: $0.key)?.serverURL } + [session?.serverURL].compactMap { $0 })
                defaults.set(wallChoices.data, forKey: Self.wallChoicesKey)
            }
        } catch { self.error = error.localizedDescription }
    }
    func connectRememberedServer(_ record: ServerHistory.Record) async {
        invalidateRequest(); serverMode = nil; editingServerKey = nil; connectingServerKey = record.key
        let id = beginRequest()
        do {
            let address: String, info: EmbyServerInfo
            if record.mode == "tigerest" {
                address = try await dedicatedServer(); info = try await EmbyClient.serverInfo(server: address)
            } else { (address, info) = try await located(record.address) }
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
            try commitServer(candidate, client: candidateClient, libraries: loadedLibraries, mode: record.mode,
                             // It has moved to https of its host meanwhile: the same entry, at its new address.
                             replacing: ServerHistory.key(mode: record.mode, address: address) == record.key ? nil : record.key, name: info.name)
        } catch {
            guard isCurrent(id) else { return }
            busy = false; self.error = error.localizedDescription
            if (error as? EmbyClientError) == .unauthorized {
                serverMode = record.mode == "tigerest" ? .dedicated : .selfHosted
                serverURL = record.address
            }
            askAgain(error, request: id, at: record.mode == "tigerest" ? Self.dedicatedAddresses : [record.address]) { [weak self] in await self?.connectRememberedServer(record) }
        }
    }
    private func commitServer(_ candidate: EmbySession, client candidateClient: EmbyClient, libraries loaded: [JSONValue],
                              mode: String, replacing: String?, name: String?) throws {
        // A failed/cancelled candidate never changes the active session or its history.
        try store.commit(candidate, mode: mode, replacing: replacing, name: name)
        // The same entry at another address keeps the name the viewer gave it.
        if let replacing, let name = serverNames[replacing], let key = ServerHistory.key(mode: mode, address: candidate.serverURL), key != replacing { renameServer(replacing, to: nil); renameServer(key, to: name) }
        cancelHome(); player.stop(); clearEpisodeContext()
        detailReturnItemID = nil; localEpisodeUserData = [:]
        forgetSessionAnswers()
        pages = []; search = nil; selectedItem = nil; resume = []; homeCards = []; homeLibraryID = nil; homeCardID = nil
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
        titles = nil; titlesTask = nil; titlesScope = scope; titlesReady = false
        guard scope != nil, let session, let client, let searchTables else { return }
        let list = LibraryTitles(api: client, tables: searchTables, file: LibraryTitles.file(root: searchRoot, session: session))
        titles = list
        titlesTask = Task { [weak self] in
            await list.load(); await self?.titlesCame(list)
            await list.start(); await self?.titlesCame(list)
        }
    }
    private func titlesCame(_ list: LibraryTitles) async {
        guard await list.count != nil, titles === list, !titlesReady else { return }
        titlesReady = true; search?.titlesCame()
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
            pages = []; search = nil
            selectedItem = nil
            serverMode = nil
            serverURL = ""
            error = nil
            focusTarget = nil
            // Signing out removes the user's list of titles and anime index from the device.
            if let signedOut, !fixtureMode { AnimeIndexStore.remove(root: animeRoot, session: signedOut) }
            if let signedOut { keepSearches([], of: signedOut.storageIdentity) }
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
        if goingAgain { goingAgain = false } else { homeRounds.stop() }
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
                homeCards = cards; homeRounds.through()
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
                guard ServerCheck.unreachable(error), let server = session?.serverURL else { homeRounds.stop(); return }
                homeRounds.failed(error, ask: { await Self.answers([server]) },
                                  say: { [weak self] in if self?.homeError != nil { self?.homeError = $0 } }) { [weak self] in
                    guard let self, homeLibraryID == libraryID, homeError != nil else { return }
                    goingAgain = true; previewLibrary(libraryID, refresh: true); goingAgain = false
                }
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
    /// season picks from its episodes, a series asks the server, and so does
    /// a season of which only the beginning has been read.
    var pageNextEpisode: EmbyNextEpisode.Choice? {
        guard selectedItem == nil, let page = currentPage else { return nil }
        switch page.item["Type"].string {
        case "Season" where !page.hasMore: return EmbyNextEpisode.pick(page.items, playable: fixtureActive ? EmbyNextEpisode.isFixturePlayable : EmbyNextEpisode.isPlayable)
        case "Series", "Season":
            guard let next = seriesNext, next.seriesID == TVMedia.id(page.item), next.session == sessionGeneration else { return nil }
            return next.choice
        default: return nil
        }
    }

    /// The page showing now is of a series or a season watched to its end: 重播 plays it from the beginning.
    var pageReplay: Bool {
        guard selectedItem == nil, let page = currentPage, page.kind == .work, page.readAt != nil, !page.items.isEmpty, ["Series", "Season"].contains(page.item["Type"].string ?? ""),
              !pageNextPending, pageNextEpisode == nil else { return false }
        if page.item["UserData"]["Played"].bool == true { return true }
        return page.item["Type"].string == "Season" && !page.hasMore && page.items.contains(where: canPlayEpisode)
    }

    /// 继续观看 on the series page showing now is waiting for the server.
    var pageNextPending: Bool {
        guard selectedItem == nil, let page = currentPage, Self.asksForNext(page) else { return false }
        return seriesNextLoading == TVMedia.id(page.item)
    }

    private static func asksForNext(_ page: TVBrowsePage) -> Bool {
        page.item["Type"].string == "Series" || page.item["Type"].string == "Season" && page.hasMore
    }
    /// What 继续观看 plays of a season of which `known` is the beginning.
    private func nextChoice(ofSeason season: JSONValue, known: [JSONValue]) async -> EmbyNextEpisode.Choice? {
        if fixtureActive { return EmbyNextEpisode.pick(TVFixtures.children(of: season).map(withLocalEpisodeProgress), playable: EmbyNextEpisode.isFixturePlayable) }
        guard let episode = try? await client?.nextEpisode(season: season) else { return nil }
        let begun = known.contains { TVMedia.watchState($0) != .unplayed }
        return .init(episode: episode, started: begun || TVMedia.resumeSeconds(episode) > 0)
    }

    /// What 继续观看 plays of a series; `seasons` where they are already known.
    private func nextChoice(of series: JSONValue, seasons: [JSONValue]? = nil) async -> EmbyNextEpisode.Choice? {
        let seriesID = TVMedia.id(series)
        if fixtureActive {
            let episodes = TVFixtures.children(of: series).filter { ($0["IndexNumber"].number ?? 0) > 0 }.flatMap { TVFixtures.children(of: $0) }
            return EmbyNextEpisode.pick(episodes.map(withLocalEpisodeProgress), playable: EmbyNextEpisode.isFixturePlayable)
        }
        guard let client else { return nil }
        if let episode = try? await client.nextEpisode(seriesID: seriesID) {
            let first = episode["ParentIndexNumber"].number == 1 && episode["IndexNumber"].number == 1
            return .init(episode: episode, started: !first || TVMedia.resumeSeconds(episode) > 0)
        }
        // Nothing watched yet: the first episode of the first season. Of a series watched to its end the page names none.
        guard seasons == nil || series["UserData"]["Played"].bool != true else { return nil }
        var known = seasons ?? []
        if seasons == nil { known = (try? await client.children(of: series)) ?? [] }
        guard let season = known.first(where: { ($0["IndexNumber"].number ?? 0) > 0 }) ?? known.first,
              let episodes = try? await client.episodes(seriesID: seriesID, seasonID: TVMedia.id(season), limit: 5) else { return nil }
        return EmbyNextEpisode.pick(episodes.items)
    }

    /// Asks again what 继续观看 plays on the series page showing now. The old
    /// target is dropped at once: the button waits in place and plays nothing
    /// until the new answer. Without one the button is left out; the seasons stay.
    private func loadSeriesNext() {
        guard selectedItem == nil, let page = currentPage, Self.asksForNext(page) else { return }
        let seriesID = TVMedia.id(page.item)
        let request = UUID(), generation = sessionGeneration
        seriesNextTask?.cancel()
        seriesNextRequest = request
        seriesNext = nil
        seriesNextLoading = seriesID
        seriesNextTask = Task { [weak self] in
            guard let self else { return }
            let choice = page.item["Type"].string == "Season" ? await self.nextChoice(ofSeason: page.item, known: page.items)
                : await self.nextChoice(of: page.item, seasons: page.items)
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

    /// Whether the change was carried out: not while another of the same work is on its way.
    @discardableResult private func changeUserData(_ item: JSONValue, played: Bool?, favorite: Bool?) async -> Bool {
        let id = TVMedia.id(item)
        guard isAuthenticated, !userDataPending.contains(id) else { return false }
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
            guard let client else { return false }
            do {
                let reply = if let played { try await client.setPlayed(id, played) } else { try await client.setFavorite(id, favorite ?? false) }
                guard userDataRequests[id] == request else { return false }
                for (key, value) in reply.object ?? [:] where own.contains(key) { answer[key] = value }
            } catch {
                guard userDataRequests[id] == request else { return false }
                userDataError = (played == nil ? "没能更改收藏：" : "没能更改观看记录：") + error.localizedDescription
                return false
            }
            homeDirty = true
            // 我的收藏 is read again when it shows: an unfavorited work may still
            // belong there through a favorite episode.
            if favorite != nil {
                favoriteChanges += 1
                for index in pages.indices where pages[index].kind == .favorites { pages[index].stale = true; pages[index].favoriteWorks = nil }
            }
            markedWalls()
            // The answer may come after Back: what shows by then is read again now.
            refreshShownWall()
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
        return true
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
        search?.change(updated); similar = similar.mapValues { $0.map(updated) }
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
    /// A library that cannot be read keeps its wall, which says so and offers to try again.
    private func followAnimeWalls(rebuild: Bool = false) {
        guard animeWallPreview || !animeWalls.isEmpty || animeIndex != nil else { return }
        var walls = rebuild ? [:] : animeWalls.filter { id, _ in pages.contains { $0.id == id } }
        // A wall that goes stops reading its library.
        for (id, wall) in animeWalls where walls[id] == nil { (wall.source as? TVAnimeIndexSource)?.stop() }
        if animeWall {
            for page in pages where walls[page.id] == nil && page.kind == .library {
                guard let kind = AnimeLibraryKind(collectionType: page.item["CollectionType"].string) else { continue }
                let source: any TVAnimeWallSource
                if fixtureActive {
                    guard animeWallPreview else { continue }
                    let opens = kind == .series ? TVFixtures.children(of: page.item).first : TVFixtures.movie
                    source = TVAnimeWallFixture(name: page.title, kind: kind, backend: animeMetadata, item: opens ?? .null,
                                                poster: { [weak self] in self?.fixturePicture($0, "poster") }, showcase: TVFixtures.showcase,
                                                fails: Self.launchValue("--tv-fixture-wall-fails").flatMap(Int.init) ?? 0)
                } else if let index = animeSource(for: page, kind) { source = index } else { continue }
                let key = wallKey("anime", page.item), wall = TVAnimeWallModel(source: source, choice: wallChoices[key])
                wall.kept = { [weak self] in self?.keepWallChoice($0, for: key) }
                // Back from a work opened on the home page leads to its card.
                if let work = page.pendingFocusItemID { wall.opening(work) }
                walls[page.id] = wall
                (source as? TVAnimeIndexSource)?.start()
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

    /// The index of the signed-in user, for the anime wall to read and fill.
    /// None while 新海报墙 is off, and none for a server that is not Emby:
    /// the wall is built on what Emby's own requests answer.
    var animeIndex: AnimeIndexStore? {
        guard !fixtureMode, animeWall, let session, session.serverKind == .emby else { return nil }
        return AnimeIndexStore(root: animeRoot, session: session)
    }
    /// Whether the anime wall may send the library's TMDB ids to the backend.
    var animeBackendAllowed: Bool { animeWall && animeMetadata }

    /// 新海报墙. Off, the libraries open as the server lists them and the device
    /// keeps no anime index, of this user or of any other.
    func setAnimeWall(_ on: Bool) {
        guard animeWall != on else { return }
        animeWall = on
        if !on { animeBackend = nil }
        followAnimeWalls(rebuild: true)
        // The page open becomes a wall the server lists.
        if !on, currentWall.map({ $0.readAt == nil }) == true { Task { await loadPage(append: false) } }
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

    // MARK: 相似作品, 版本

    /// By the work they are like, as far as they were read.
    @Published private(set) var similar: [String: [JSONValue]] = [:]
    func readSimilar(to item: JSONValue) async {
        let id = TVMedia.id(item)
        guard similar[id] == nil, ["Series", "Movie"].contains(item["Type"].string ?? "") else { return }
        if fixtureActive { similar[id] = TVFixtures.children(of: .object(["Id": .string("fixture.movies")])).filter { TVMedia.id($0) != id }.prefix(6).map { $0 }; return }
        guard let client, let works = try? await client.similar(to: id), self.client === client else { return }
        similar[id] = works
    }
    /// The page of a film or an episode is no page of its own (`selectedItem`): it lies under the next one as one, to come back to.
    private func layDetailUnder() {
        guard let work = selectedItem else { return }
        var page = TVBrowsePage(item: work); page.kind = .film
        page.openedFrom = detailReturnItemID; page.readAt = detailUnread == TVMedia.id(work) ? nil : Date()
        pages.append(page); selectedItem = nil; clearEpisodeContext(); detailReturnItemID = nil
    }
    /// Back on it: it shows as it was, an episode with the others of its season.
    private func liftDetail() {
        guard selectedItem == nil, let page = currentPage, page.kind == .film else { return }
        pages.removeLast()
        selectedItem = page.item; detailReturnItemID = page.openedFrom; detailUnread = page.readAt == nil ? TVMedia.id(page.item) : nil
        guard page.readAt != nil, page.item["Type"].string == "Episode" else { return }
        returnPageTask = Task { [weak self] in await self?.prepareEpisodeContext(page.item) }
    }
    /// The page of the series an episode or a season belongs to: the one that lies below, or a new one with the way back here.
    func openWork(of item: JSONValue) async {
        guard let id = item["SeriesId"].string, !id.isEmpty else { return }
        if let below = pages.last(where: { $0.kind == .work && TVMedia.id($0.item) == id })?.id {
            while selectedItem != nil || currentPage?.id != below, canGoBack { goBack() }
            return
        }
        await openSimilar(.object(["Id": .string(id), "Type": .string("Series"), "Name": item["SeriesName"]]))
    }
    func openSimilar(_ item: JSONValue) async {
        layDetailUnder()
        await open(item)
    }
    /// The file to play of a work the server has several of, by the work; for as long as the app runs.
    @Published private(set) var versions: [String: String] = [:]
    func chooseVersion(_ source: String, of item: JSONValue) { versions[TVMedia.id(item)] = source }

    // MARK: Names of servers

    private static let namesKey = "tv.server.names"
    @Published private(set) var serverNames = [String: String]()
    func serverTitle(_ record: ServerHistory.Record) -> String { serverNames[record.key] ?? record.title }
    /// Only on this Apple TV; nothing gives back the server's own name.
    func renameServer(_ key: String, to name: String?) {
        let name = String((name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        serverNames[key] = name.isEmpty ? nil : name
        if !fixtureMode { defaults.set(serverNames, forKey: Self.namesKey) }
    }

    // MARK: 搜索

    /// The page that looks through the whole server, while it is open or lies under another.
    @Published private(set) var search: TVSearch?
    private static let recentKey = "tv.search.recent"
    private var recentSearches: [String: [String]] { (defaults.dictionary(forKey: Self.recentKey) as? [String: [String]]) ?? [:] }
    private func keepSearches(_ terms: [String], of scope: String) {
        guard !fixtureMode, !scope.isEmpty else { return }
        var all = recentSearches; all[scope] = terms.isEmpty ? nil : terms
        defaults.set(all, forKey: Self.recentKey)
    }
    func openSearch() async {
        guard isAuthenticated, search == nil else { return }
        let scope = session?.storageIdentity ?? "", client = client, titles = titles
        var page = newPage(.object(["Id": .string("tigerest-search"), "Name": .string("搜索"), "Type": .string("Search")]))
        page.kind = .search
        if fixtureActive {
            search = TVSearch(recent: ["星海", "号航线"], keep: { _ in }) { term, types, start, limit in
                try? await Task.sleep(for: .milliseconds(150))
                let found = TVFixtures.everything.filter { types.split(separator: ",").contains(Substring($0["Type"].string ?? "")) && TVMedia.title($0).localizedCaseInsensitiveContains(term) }
                return EmbyItemPage(items: Array(found.dropFirst(start).prefix(limit)), totalRecordCount: found.count)
            }
        } else if let client {
            search = TVSearch(recent: recentSearches[scope] ?? [], preparing: titles != nil && !titlesReady, keep: { [weak self] in self?.keepSearches($0, of: scope) }) { term, types, start, limit in
                try await client.search(term, types: types, start: start, limit: limit, titles: titles)
            }
        } else { return }
        layDetailUnder()
        await show(page)
        focusTarget = "tv.search.field"
    }

    // MARK: The walls the server lists

    private static let wallChoicesKey = "tv.wall.choices"
    /// `wall`: a library has other orders on the anime wall, and a folder may be the library itself.
    private func wallKey(_ wall: String, _ item: JSONValue) -> String { WallChoices.key(server: session?.serverURL ?? "", wall: wall, library: TVMedia.id(item)) }
    private func keepWallChoice(_ choice: WallChoice, for key: String) {
        wallChoices[key] = choice
        if !fixtureMode { defaults.set(wallChoices.data, forKey: Self.wallChoicesKey) }
    }
    private func wallKey(_ page: TVBrowsePage) -> String { wallKey(page.kind == .library ? "list" : "folder", page.item) }

    /// A page for the item, with what was chosen for its wall before.
    private func newPage(_ item: JSONValue, asFolder: Bool = false, focusing pending: String? = nil) -> TVBrowsePage {
        var page = TVBrowsePage(item: item, pendingFocusItemID: pending)
        page.kind = item["kind"].string == "favorites" ? .favorites : ["Series", "Season"].contains(item["Type"].string ?? "") ? .work
            : !asFolder && libraries.contains { TVMedia.id($0) == TVMedia.id(item) } ? .library : .folder
        guard page.kind != .work else { return page }
        page.look = LibraryLook(rawValue: wallChoices[wallKey(page)].look)
        page.query = keptOrder(of: page)
        return page
    }
    /// The order kept for the wall, else its own: the latest favorites first, what a folder holds by name.
    private func keptOrder(of page: TVBrowsePage) -> LibraryQuery {
        let kept = wallChoices[wallKey(page)]
        if let sort = LibrarySort(rawValue: kept.sort), page.sorts.contains(sort) { return LibraryQuery(sort: sort, direction: kept.way.kept(descending: sort.descending)) }
        return LibraryQuery(sort: page.kind == .favorites ? .recent : page.kind == .library && page.sorts.contains(ownSort) ? ownSort : .name)
    }

    /// The wall showing now, unless the anime wall stands in for it.
    var currentWall: TVBrowsePage? { currentPage.flatMap { [.work, .search, .film].contains($0.kind) || animeWalls[$0.id] != nil ? nil : $0 } }
    /// Another question for the wall. `focusFirst`: the focus goes to the first work of the answer; it stays where it is
    /// for a filter chosen in the rail.
    private func ask(_ query: LibraryQuery, focusFirst: Bool = false) async {
        guard let page = currentWall, page.query != query || error != nil else { return }
        invalidateRequest()
        let index = pages.count - 1
        pages[index].query = query; pages[index].asking = true; pages[index].pendingFocusItemID = nil
        await loadPage(append: false, focusFirst: focusFirst)
    }
    private func order(_ sort: LibrarySort, _ direction: SortDirection) async {
        guard let page = currentWall else { return }
        var choice = wallChoices[wallKey(page)]
        choice.sort = sort.rawValue; choice.direction = direction.rawValue
        keepWallChoice(choice, for: wallKey(page))
        var query = page.query
        query.sort = sort; query.direction = direction
        await ask(query)
    }
    /// Another order begins in its own way.
    func setWallSort(_ sort: LibrarySort) async { if currentWall?.query.sort != sort { await order(sort, .own) } }
    func setWallDirection(_ direction: SortDirection) async {
        guard let query = currentWall?.query, query.way != direction else { return }
        await order(query.sort, direction.kept(descending: query.sort.descending))
    }
    func setWallLook(_ look: LibraryLook) {
        guard let page = currentWall else { return }
        pages[pages.count - 1].look = look
        var choice = wallChoices[wallKey(page)]; choice.look = look.rawValue
        keepWallChoice(choice, for: wallKey(page))
    }
    func toggleWallFilter(_ id: String, focusFirst: Bool = false) async { if let page = currentWall { await ask(page.query.toggled(id), focusFirst: focusFirst) } }
    /// The cross on one of the conditions listed above the cards.
    func removeWallCondition(_ id: String) async {
        if id == TVAnimeWallModel.searchCondition { await searchWall("") } else if currentWall?.query.filters.contains(id) == true { await toggleWallFilter(id) }
    }
    func clearWallConditions() async {
        guard var query = currentWall?.query else { return }
        query.filters = []; query.search = ""
        await ask(query)
    }
    /// The works a search finds stand by how well they match: a search has no order to choose.
    func searchWall(_ text: String) async {
        guard var query = currentWall?.query else { return }
        query.search = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        await ask(query, focusFirst: true)
    }
    /// A shortcut is chosen by a press and dropped by the next, which gives back the order kept for the library.
    func chooseWallPreset(_ id: String) async {
        guard let page = currentWall, let preset = page.presets.first(where: { $0.id == id }) else { return }
        guard id == LibraryPreset.random else { return await ask(preset.isOn(page.query) ? keptOrder(of: page) : LibraryQuery(sort: preset.sort, filters: preset.filters)) }
        // Most of a long library is not on the device: the work picked opens, wherever it stands.
        let count = page.total ?? page.items.count
        guard count > 0 else { return }
        let place = min(max(0, pick(count)), count - 1)
        // Of the favorites all are.
        let held = page.kind == .favorites ? LibraryLocal.select(page.favoriteWorks ?? page.items, page.query) : page.items
        if place < held.count { return await open(held[place]) }
        guard page.kind != .favorites, let client else { return }
        let request = beginRequest()
        defer { if requestID == request { busy = false } }
        do {
            let found = try await client.wall(page.item, page.query, folder: page.kind == .folder, years: page.offers?.years ?? [], start: place, limit: 1, titles: titles)
            guard isCurrent(request), pages.last?.id == page.id, let item = found.items.first else { return }
            await open(item)
        } catch { if isCurrent(request) { say("没能选出一部：" + error.localizedDescription) } }
    }
    /// 按文件夹打开: recordings lie in folders of their own as often as not.
    var wallOpensAsFolders: Bool {
        guard let page = currentWall, page.kind == .library else { return false }
        return ["", "homevideos", "mixed", "musicvideos"].contains(page.item["CollectionType"].string ?? "")
    }
    func openWallFolders() async {
        guard wallOpensAsFolders, let page = currentWall else { return }
        await show(newPage(page.item, asFolder: true))
    }
    /// The libraries of films and series, to change over to from a wall.
    var wallLibraries: [JSONValue] {
        libraries.filter { EmbyHomeData.summary($0) == nil && !["music", "books", "photos", "livetv", "playlists", "audiobooks", "games"].contains($0["CollectionType"].string ?? "") }
    }
    func switchLibrary(_ id: String) async {
        guard selectedItem == nil, let page = currentPage, page.kind != .work, TVMedia.id(page.item) != id || page.kind == .folder, let library = wallLibraries.first(where: { TVMedia.id($0) == id }) else { return }
        pages.removeLast()
        await open(library)
    }
    func wallImage(_ picture: LibraryArt.Picture, of item: JSONValue, wide: Bool) -> URL? {
        if fixtureActive { return fixturePicture(TVMedia.id(item), wide ? "cover" : "poster") }
        return client?.imageURL(itemID: picture.itemID, type: picture.type, index: picture.type == "Backdrop" ? 0 : nil, tag: picture.tag, maxWidth: wide ? 640 : 400)
    }
    /// The focus is on this work.
    func point(at id: String, on page: UUID) { pointed[page] = id }
    func pointedID(on page: UUID) -> String? { pointed[page] }

    /// What the wall can be filtered by, read beside its works.
    private func readOffers(_ id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let page = pages[index]
        pages[index].offersStale = false
        if page.kind == .favorites || fixtureActive {
            guard var offers = (page.kind == .favorites ? page.favoriteWorks : TVFixtures.children(of: page.item)).map(LibraryLocal.offers) else { return }
            // Everything here is a favorite, by itself or through an episode of its own.
            if page.kind == .favorites { offers.counts[.favorite] = 0 }
            pages[index].offers = offers
            return
        }
        guard let client else { return }
        Task { [weak self] in
            guard let fresh = try? await client.offers(page.item, folder: page.kind == .folder), let self, self.client === client,
                  let index = self.pages.firstIndex(where: { $0.id == id }) else { return }
            self.pages[index].offers = fresh.over(self.pages[index].offers)
        }
    }

    /// Something was watched or marked: the numbers of the walls are others now, and a wall sorted or filtered by marks holds other works.
    private func markedWalls() {
        for index in pages.indices where [.library, .folder].contains(pages[index].kind) {
            pages[index].offersStale = true
            if LibraryFilters.marks(pages[index].query) { pages[index].stale = true }
        }
    }

    // MARK: 上报问题

    func logSnapshot() -> JSONValue {
        player.noteState()
        for line in deviceFacts() { diagnostics.record("info", "Device: " + line) }
        return diagnostics.collect()
    }
    func makeReport(_ subject: FaultSubject = FaultSubject(), own: Bool = false) -> TVReport {
        var service: (any FaultService)?, library: (any TVReportLibrary)?
        if fixtureActive {
            let fixture = reportFixture ?? TVReportFixture(items: [TVFixtures.episode(1), TVFixtures.movie], failures: Self.launchValue("--tv-fixture-report-fails").flatMap(Int.init) ?? 0)
            reportFixture = fixture; service = fixture; library = fixture
        } else if let session, let client { service = CommunityClient(emby: session, clientHeaders: TVClient.headers); library = client }
        return TVReport(service: service, client: library, subject: subject, own: own, version: AppVersion.current, platform: "tvOS",
                        snapshot: { [weak self] in await self?.logSnapshot() }, say: { [weak self] in self?.say($0) })
    }
    func openReport(_ subject: FaultSubject) {
        report = makeReport(subject)
        // A fixture's film is over while the page is open, as one the server breaks off.
        if fixtureActive, let seconds = Self.launchValue("--tv-fixture-report-outlives-film").flatMap(Double.init) {
            Task { try? await Task.sleep(for: .seconds(seconds)); player.stop() }
        }
    }
    func closeReport() { report?.close(); report = nil }
    /// 重试 after a film broke off: from where that was, which the server may not have been told yet.
    func playAgain(_ what: FaultSubject) async {
        guard let item = what.item else { return }
        var fields = item.object ?? [:], data = item["UserData"].object ?? [:]
        data["PlaybackPositionTicks"] = .number(((what.position ?? 0) * 10_000_000).rounded())
        fields["UserData"] = .object(data)
        await play(.object(fields), resume: true)
    }

    func say(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }
    /// A mark set on a wall's card: there is no page of the work to show what came of it.
    func mark(_ item: JSONValue, played: Bool? = nil, favorite: Bool? = nil) async {
        guard await changeUserData(item, played: played, favorite: favorite) else { return say(userDataError ?? "上一个操作还没有完成，请稍后再试") }
        say(played.map { $0 ? "已标为已看" : "已标为未看" } ?? (favorite == true ? "已收藏" : "已取消收藏"))
        currentAnimeWall?.source.marked()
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
            pages.append(newPage(library, focusing: TVMedia.id(item)))
        }
        await open(item)
    }

    func handleExit(from context: String) {
        guard navigationContext == context else { return }
        // Back from a search shows the library again.
        if selectedItem == nil, let wall = currentWall, !wall.search.isEmpty { Task { await searchWall("") }; return }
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
        if TVMedia.isContainer(item) || item["kind"].string == "favorites" { await show(newPage(item)) } else { await loadDetail(item) }
    }
    private func show(_ page: TVBrowsePage) async {
        invalidateRequest()
        // What went wrong on the page before is not said over this one, nor tried again from it.
        error = nil
        selectedItem = nil
        clearEpisodeContext(); detailReturnItemID = nil
        // The next page's target may repeat this one's: let it arrive as a change.
        focusTarget = nil
        pages.append(page)
        await loadPage(append: false)
    }

    func goBack() {
        invalidateRequest()
        error = nil
        if let selectedItem {
            focusTarget = "tv.item." + shownID(detailReturnItemID ?? TVMedia.id(selectedItem))
            self.selectedItem = nil
            clearEpisodeContext(); detailReturnItemID = nil
        } else if let page = pages.popLast() {
            if page.kind == .search { search = nil }
            // The favorites page returns to the summary entry, whichever it is by now.
            let id = TVMedia.id(EmbyHomeData.summary(page.item) == nil ? page.item : homeSummary.library)
            focusTarget = page.kind == .search ? "tv.search" : pages.isEmpty && libraries.contains(where: { TVMedia.id($0) == id }) ? "tv.library.\(id)" : "tv.item." + shownID(id)
            pointed[page.id] = nil
        }
        // A film's page was only laid aside.
        liftDetail()
        // (An anime wall reads its library itself, and knows the work it was opened with.)
        if selectedItem == nil, let page = currentPage, page.pendingFocusItemID != nil, animeWalls[page.id] == nil {
            let generation = beginRequest()
            retryAction = page.items.isEmpty ? .page : .more
            focusTarget = "tv.back"
            returnPageTask = Task { [weak self] in
                guard let self, self.isCurrent(generation), self.currentPage?.id == page.id else { return }
                await self.loadPage(append: !page.items.isEmpty)
            }
        }
        refreshShownWall()
        userDataError = nil
        loadSeriesNext()
        if pages.isEmpty, selectedItem == nil {
            if homeDirty { refreshDirtyHome() }
            else if homeCards.isEmpty, let homeLibraryID { previewLibrary(homeLibraryID) }
        }
    }

    /// The work to go back to on the page showing: one opened by 随机一部 may not be among those read, and the focus then
    /// returns to where it was.
    private func shownID(_ id: String) -> String {
        guard let page = currentWall, !page.items.contains(where: { TVMedia.id($0) == id }), let last = pointed[page.id],
              page.items.contains(where: { TVMedia.id($0) == last }) else { return id }
        return last
    }

    /// A film was asked for and has not come yet. No reading of a page may take its place.
    private var filmAsked: Bool {
        guard busy else { return false }
        switch retryAction { case .playback, .work: return true; default: return false }
    }
    /// The page showing was never answered: it was left, or something else was asked for, while its reading was out.
    private var shownUnread: Bool {
        if let selectedItem { return detailUnread == TVMedia.id(selectedItem) }
        guard let page = currentPage, animeWalls[page.id] == nil, page.kind != .search else { return false }
        return page.readAt == nil || page.asking
    }
    /// The page showing is read when it still waits for its answer. A wall is read again when a mark changed what it
    /// holds since it was read, or that was a while ago.
    private func refreshShownWall() {
        guard isAuthenticated, !filmAsked else { return }
        if shownUnread {
            guard !busy else { return }
            // From now on: the page is not to say that it is empty before it was read.
            let generation = beginRequest(), detail = selectedItem, kept = currentPage.flatMap(shownTarget)
            returnPageTask = Task { [weak self] in
                guard let self, self.isCurrent(generation) else { return }
                if let detail { await self.loadDetail(detail) } else { await self.loadPage(append: false, keeping: kept) }
            }
            return
        }
        guard selectedItem == nil, let page = currentWall, page.pendingFocusItemID == nil, !fixtureActive else { return }
        // What was watched counts once the server has been told.
        guard page.kind == .favorites || pendingStopReports == 0 else { return }
        let old = page.kind != .favorites && Date().timeIntervalSince(page.readAt ?? .now) > 300
        guard page.stale || old else {
            if page.offersStale { readOffers(page.id) }
            return
        }
        // (The page stays due until a reading of it is shown: one cut short, by a
        // card opened while it was out, is begun again on the next return.)
        returnPageTask = Task { [weak self] in await self?.refreshWall() }
    }
    /// The work the focus is on, or is to go to.
    private func shownTarget(_ page: TVBrowsePage) -> String? {
        pointed[page.id] ?? focusTarget.flatMap { $0.hasPrefix("tv.item.") ? String($0.dropFirst("tv.item.".count)) : nil }
    }

    /// Reads a wall again: as many works as were showing, the focus kept on the
    /// work it was on, else on the one now in its place. A viewer who went on
    /// meanwhile stays where they are.
    private func refreshWall() async {
        guard let page = currentWall, let client, !fixtureActive else { return }
        let id = beginRequest(), changes = favoriteChanges, before = pointed[page.id]
        retryAction = .again
        do {
            var shown: [JSONValue] = [], received = 0, total: Int?, all: [JSONValue]?
            if page.kind == .favorites {
                let works = try await favorites(client), chosen = LibraryLocal.select(works, page.query)
                all = works; total = chosen.count
                shown = Array(chosen.prefix(max(batchSize, page.items.count))); received = shown.count
            } else {
                repeat {
                    let part = try await client.wall(page.item, page.query, folder: page.kind == .folder, years: page.offers?.years ?? [], start: received, limit: 100, titles: titles)
                    guard isCurrent(id) else { return }
                    received += part.items.count; total = part.totalRecordCount
                    shown = Self.joined(shown, part.items)
                    if part.items.isEmpty { break }
                } while received < page.received && total.map { received < $0 } != false
            }
            guard isCurrent(id), pages.last?.id == page.id, selectedItem == nil else { return }
            let index = pages.count - 1
            // A change answered while this was out may not be in it: still due, and its next page reads whole.
            let settled = page.kind != .favorites || changes == favoriteChanges
            pages[index].stale = !settled
            pages[index].favoriteWorks = settled ? all : nil
            pages[index].items = shown; pages[index].received = received; pages[index].total = total
            pages[index].hasMore = received > 0 && total.map { received < $0 } == true
            pages[index].readAt = Date(); pages[index].asking = false
            readOffers(page.id)
            busy = false
            let target = shownTarget(page), here = target.map { id in shown.contains { TVMedia.id($0) == id } } == true
            if here, pointed[page.id] != before { return }
            if let target, here { focusTarget = "tv.item." + target }
            else if !shown.isEmpty {
                let place = target.flatMap { id in page.items.firstIndex { TVMedia.id($0) == id } } ?? 0
                focusTarget = "tv.item." + TVMedia.id(shown[min(place, shown.count - 1)])
            } else { focusTarget = "tv.back" }
        } catch {
            guard isCurrent(id) else { return }
            // The works still show: the focus stays on them, and the page stays due.
            if pages.last?.id == page.id, !page.items.isEmpty { pages[pages.count - 1].stale = true; busy = false; self.error = error.localizedDescription }
            else { fail(error, request: id) }
        }
    }
    /// Every favorite, episodes under their series as on the home page. The day a work came in is that of its newest episode.
    private func favorites(_ client: EmbyClient) async throws -> [JSONValue] {
        try await EmbyHomeData(api: client).ordered(library: EmbyHomeData.favorites, order: .recent, limit: .max).map { card in
            guard !card.addedAt.isEmpty, var item = card.item.object else { return card.item }
            item["DateCreated"] = .string(card.addedAt)
            return .object(item)
        }
    }
    private static func joined(_ old: [JSONValue], _ new: [JSONValue]) -> [JSONValue] {
        var known = Set(old.map(TVMedia.id))
        return old + new.filter { known.insert(TVMedia.id($0)).inserted }
    }

    /// Back to the home page from any page under it (the usage tour starts there).
    func goHome() { while canGoBack { goBack() } }

    func loadMore() async { await loadPage(append: true) }
    /// The viewer comes near the end of what was read: the rest arrives without the focus moving.
    func loadMoreAhead() async {
        guard !busy, error == nil, currentWall?.hasMore == true, currentWall?.asking == false else { return }
        await loadPage(append: true, focusFirst: false)
    }

    /// A response that arrives after backgrounding must not open a new player.
    func suspend(now: Date = Date()) {
        leftAt = now
        guard busy else { return }
        // `work`: started from a card, where the server is first asked which episode it is.
        switch retryAction {
        case .playback, .work:
            invalidateRequest()
            error = "播放准备已暂停，请重试。"
            focusTarget = "tv.retry"
        default: break
        }
    }

    /// Another app was in front, or the Apple TV slept, and more than a moment has gone by: something may have been
    /// watched elsewhere, or have arrived. What shows is read again in its place; what lies under it, on the way back.
    func cameBack(now: Date = Date()) {
        guard let left = leftAt else { return }
        leftAt = nil
        guard now.timeIntervalSince(left) > 60, isAuthenticated, !fixtureActive else { return }
        homeDirty = true; homeCache = [:]
        for index in pages.indices where [.library, .folder, .favorites].contains(pages[index].kind) { pages[index].stale = true; pages[index].offersStale = true }
        guard !busy else { return }
        if libraries.isEmpty, !canGoBack { Task { await refresh() }; return }
        refreshDirtyHome()
        refreshShownWall()
        if selectedItem == nil { currentAnimeWall?.source.marked() }
        rereadShownWork()
    }
    /// The page of a work or a film, without its loading sign and without moving the focus. A mark set meanwhile is newer.
    private func rereadShownWork() {
        guard let client else { return }
        if let shown = selectedItem {
            let id = TVMedia.id(shown)
            Task { [weak self] in
                guard let fresh = try? await client.item(id: id), let self, self.client === client, !self.busy, let now = self.selectedItem, now == shown else { return }
                self.selectedItem = self.withLocalEpisodeProgress(fresh)
            }
        } else if let page = currentPage, page.kind == .work, page.readAt != nil {
            Task { [weak self] in
                // A long season comes in parts: of those the first is read, and the rest stays as it is.
                async let children = client.children(of: page.item, startIndex: 0, limit: 100)
                guard let fresh = try? await client.item(id: TVMedia.id(page.item)), let items = try? await children, let self, self.client === client, !self.busy,
                      let index = self.pages.firstIndex(where: { $0.id == page.id }), self.pages[index].items == page.items, self.pages[index].item == page.item else { return }
                self.pages[index].item = fresh; self.pages[index].readAt = Date()
                if page.hasMore || items.count == 100 {
                    let known = Dictionary(items.map { (TVMedia.id($0), $0) }, uniquingKeysWith: { first, _ in first })
                    self.pages[index].items = page.items.map { known[TVMedia.id($0)] ?? $0 }
                } else { self.pages[index].items = items; self.pages[index].received = items.count }
                self.loadSeriesNext()
            }
        }
    }

    func retry() async {
        switch retryAction {
        case .home: await refresh()
        case .page: await loadPage(append: false)
        case .more: await loadPage(append: true)
        case .again: await refreshWall()
        case .detail(let item): await loadDetail(item)
        case .playback(let item, let resume): await play(item, resume: resume)
        case .work(let item, let resume): await playWork(item, resume: resume)
        }
    }

    /// What a play key pressed on a work plays: a film from where it was left, of a series the next episode.
    /// Anything else opens.
    func playWork(_ item: JSONValue, resume: Bool = true) async {
        guard ["Movie", "Video", "MusicVideo", "Episode", "Series", "Season"].contains(item["Type"].string ?? "") else { return await open(item) }
        await play(item, resume: resume, finding: true)
    }
    /// The list was read a while ago: how far a film was watched, or which episode comes next, is the server's to say.
    /// `beginning`: one watched to its end is played from its first episode.
    private func found(_ item: JSONValue, beginning: Bool = false) async throws -> JSONValue? {
        if let next = try await nextOf(item) { return next }
        guard beginning else { return nil }
        var seasons = [item]
        if item["Type"].string == "Series" {
            seasons = fixtureActive ? TVFixtures.children(of: item) : try await client?.children(of: item) ?? []
            seasons = seasons.filter { ($0["IndexNumber"].number ?? 0) > 0 } + seasons.filter { ($0["IndexNumber"].number ?? 0) <= 0 }
        }
        for season in seasons {
            let episodes = fixtureActive ? TVFixtures.children(of: season) : try await client?.children(of: season, limit: 20) ?? []
            if let first = episodes.first(where: canPlayEpisode) { return first }
        }
        return nil
    }
    private func nextOf(_ item: JSONValue) async throws -> JSONValue? {
        switch item["Type"].string {
        case "Series": return await nextChoice(of: item)?.episode
        case "Season":
            let episodes = fixtureActive ? TVFixtures.children(of: item).map(withLocalEpisodeProgress) : try await client?.children(of: item, limit: 100) ?? []
            if !fixtureActive, episodes.count == 100, let next = try? await client?.nextEpisode(season: item) { return next }
            return EmbyNextEpisode.pick(episodes, playable: fixtureActive ? EmbyNextEpisode.isFixturePlayable : EmbyNextEpisode.isPlayable)?.episode
        default: return fixtureActive ? item : try await client?.item(id: TVMedia.id(item))
        }
    }

    /// `finding`: the item is what a card shows; what of it is played is asked first, on the black.
    func play(_ item: JSONValue, resume shouldResume: Bool, playbackGeneration: UUID? = nil, finding: Bool = false) async {
        let id = beginRequest()
        // Black falls now, not when the server has answered. Going back before
        // that takes the request back.
        let expected = player.expect { [weak self] in
            guard let self, self.requestID == id else { return }
            self.invalidateRequest()
            // The page was still being read when the film was asked for.
            self.refreshShownWall()
        }
        defer { player.endExpecting(expected); if requestID == id { busy = false } }
        retryAction = finding ? .work(item, shouldResume) : .playback(item, shouldResume)
        var item = item
        if finding {
            do {
                let what = try await found(item, beginning: !shouldResume)
                guard isCurrent(id) else { return }
                guard let what else {
                    // Nothing in it to play: its page says what there is.
                    player.endExpecting(expected); busy = false
                    return await open(item)
                }
                item = what
            } catch { return fail(error, request: id) }
        }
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
            let playback = try await client.playback(item: requestedItem, source: versions[TVMedia.id(item)])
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

    /// `focusFirst`: the focus goes to the first of the works that arrive, or to the one `keeping` names if it is among them.
    private func loadPage(append: Bool, focusFirst: Bool = true, keeping: String? = nil) async {
        guard let page = currentPage, !append || page.hasMore else { return }
        // The anime wall reads its library itself, and says itself what goes wrong.
        guard animeWalls[page.id] == nil, page.kind != .search, page.kind != .film else { busy = false; return }
        let id = beginRequest(), changes = favoriteChanges
        retryAction = append ? .more : .page
        do {
            let result: [JSONValue]
            var total: Int?, whole = false
            var favoriteWorks = page.favoriteWorks
            let start = append ? page.received : 0
            if fixtureActive {
                let all = TVFixtures.children(of: page.item), chosen = page.kind == .work ? all : LibraryLocal.select(all, page.query)
                total = chosen.count
                result = page.kind == .work ? all : Array(chosen.dropFirst(start).prefix(batchSize))
            } else if let client {
                switch page.kind {
                case .favorites:
                    // Keep episode favorites collapsed to their parent work, as
                    // on home, but expose a bounded page of posters at a time.
                    let all: [JSONValue]
                    if let favoriteWorks, append || !page.stale, page.readAt != nil { all = favoriteWorks } else { all = try await favorites(client) }
                    favoriteWorks = all
                    let chosen = LibraryLocal.select(all, page.query)
                    total = chosen.count
                    if append, page.favoriteWorks == nil {
                        // The favorites changed since the works shown were read: those are
                        // replaced with the new reading, never joined to it at an old count.
                        whole = true
                        result = Array(chosen.prefix(page.items.count + batchSize))
                    } else {
                        result = Array(chosen.dropFirst(start).prefix(batchSize))
                    }
                case .library, .folder:
                    let works = try await client.wall(page.item, page.query, folder: page.kind == .folder, years: page.offers?.years ?? [], start: start, limit: batchSize, titles: titles)
                    result = works.items
                    total = works.totalRecordCount
                case .work:
                    async let children = client.children(of: page.item, startIndex: start, limit: batchSize)
                    if !append, let detail = try? await client.item(id: TVMedia.id(page.item)), isCurrent(id), pages.last?.id == page.id {
                        pages[pages.count - 1].item = detail
                    }
                    result = try await children
                // It asks for itself (TVSearch).
                case .search, .film: result = []
                }
            } else {
                busy = false
                return
            }
            guard isCurrent(id), pages.last?.id == page.id else { return }
            let index = pages.count - 1
            pages[index].items = append && !whole ? page.kind == .work ? page.items + result : Self.joined(page.items, result) : result
            pages[index].received = append && !whole ? page.received + result.count : result.count
            // A favorite change answered while this was out may not be in it.
            let settled = changes == favoriteChanges
            pages[index].favoriteWorks = settled ? favoriteWorks : nil
            if settled, page.kind != .work, whole || !append { pages[index].stale = false }
            pages[index].hasMore = !result.isEmpty && (total.map { pages[index].received < $0 } ?? (!fixtureActive && result.count == batchSize))
            if !append { loadSeriesNext() }
            pages[index].total = total; pages[index].asking = false
            if !append { pages[index].readAt = Date() }
            if page.kind != .work {
                // The first works show what shape the pictures of the library have.
                if page.readAt == nil { pages[index].fitting = LibraryLook.fitting(page.item, result) }
                if page.offers == nil || page.offersStale { readOffers(page.id) }
            }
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
            if !append, page.kind == .work, pageNextEpisode != nil || pageNextPending || pageReplay {
                // The page opens on its title and 继续观看, as the other clients do.
                focusTarget = "tv.detail.nextUp"
            } else if focusFirst, let first = result.first(where: { TVMedia.id($0) == keeping }) ?? result.first {
                let target = "tv.item.\(TVMedia.id(first))"
                // The same work may lead the new answer too.
                if focusTarget == target, page.asking { focusTarget = nil }
                focusTarget = target
            }
        } catch {
            guard isCurrent(id) else { return }
            // What shows answers another question than the one that failed.
            if page.asking, pages.last?.id == page.id { pages[pages.count - 1].items = []; pages[pages.count - 1].received = 0; pages[pages.count - 1].hasMore = false }
            if focusFirst { fail(error, request: id) } else { busy = false; self.error = error.localizedDescription }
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
        selectedItem = item; detailUnread = TVMedia.id(item)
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
            selectedItem = withLocalEpisodeProgress(shown); detailUnread = nil
            busy = false
            focusTarget = TVMedia.resumeSeconds(withLocalEpisodeProgress(shown)) > 0 ? "tv.resume" : "tv.play"
            await prepareEpisodeContext(withLocalEpisodeProgress(shown))
        } catch {
            fail(error, request: id)
        }
    }

    var canPlayPreviousEpisode: Bool { adjacentEpisode(offset: -1) != nil }
    var canPlayNextEpisode: Bool { nextEpisode != nil }
    var nextEpisode: JSONValue? { adjacentEpisode(offset: 1) }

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
    /// While the list is open over the film a long season is read to its end, quietly: nothing in it waits for that,
    /// and it grows once and not with every page, since each time moves what the viewer stands on.
    func readEpisodesOn() async {
        guard !episodeReading else { return }
        let generation = episodeRequestID
        episodeReading = true
        defer { episodeReading = false }
        guard !episodeLoading, let seriesID = episodeSeriesID, let seasonID = episodeSeasonID else { return }
        var read: [JSONValue] = [], offset = episodeOffset, more = episodeHasMore, failure: Error?
        while more, offset < 5000 {
            do {
                let page = try await episodePage(seriesID: seriesID, seasonID: seasonID, from: offset)
                guard episodeCurrent(generation), !episodeLoading else { return }
                offset += page.items.count; read += page.items
                more = hasMoreEpisodes(page, offset: offset)
            } catch { failure = error; break }
        }
        guard episodeCurrent(generation), !episodeLoading else { return }
        // After a failure 加载更多剧集 stands at the end of what there is.
        if let failure { episodeError = failure.localizedDescription }
        guard !read.isEmpty else { return }
        episodeOffset = offset; episodeHasMore = more
        episodeQueue = mergedEpisodes(episodeQueue, read)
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
                episodes = sameSeason ? nil : try await episodePage(seriesID: seriesID, seasonID: seasonID, from: 0)
                let at = all.firstIndex { TVMedia.id($0) == TVMedia.id(item) }
                adjacent = at.map { Array(all[max(0, $0 - 1)...min(all.count - 1, $0 + 1)]) } ?? all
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
            guard fixtureActive || client != nil else { clearEpisodeContext(); return }
            let page = try await episodePage(seriesID: seriesID, seasonID: seasonID, from: append ? episodeOffset : 0)
            guard episodeCurrent(generation) else { return }
            episodeOffset = (append ? episodeOffset : 0) + page.items.count
            episodeQueue = mergedEpisodes(append ? episodeQueue : [], page.items)
            episodeHasMore = hasMoreEpisodes(page, offset: episodeOffset)
            episodeLoading = false
        } catch { episodeFailed(error, generation: generation) }
    }
    private func episodePage(seriesID: String, seasonID: String, from start: Int) async throws -> EmbyItemPage {
        if fixtureActive {
            let all = TVFixtures.children(of: .object(["Id": .string(seasonID)]))
            return EmbyItemPage(items: Array(all.dropFirst(start).prefix(batchSize)), totalRecordCount: all.count)
        }
        guard let client else { throw TVError.message("请先登录。") }
        return try await client.episodes(seriesID: seriesID, seasonID: seasonID, startIndex: start, limit: batchSize)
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

    private static var dedicatedAddresses: [String] {
        let presets = ServerPresets.bundled
        return ServerPresets.onLocalSubnet(presets.localIP) ? [presets.local, presets.remote] : [presets.remote]
    }
    private func dedicatedServer() async throws -> String {
        var lastError: Error = TVError.message("暂时无法连接专属服务器。")
        for candidate in Self.dedicatedAddresses {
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
        markedWalls()
        if let selectedItem { self.selectedItem = updated(selectedItem) }
        if item["Type"].string == "Episode" { localEpisodeUserData[id] = (updated(item)["UserData"], Date()) }
        episodeQueue = episodeQueue.map(updated)
        episodeAdjacent = episodeAdjacent.map(updated)
        for index in pages.indices {
            pages[index].items = pages[index].items.map(updated)
            if pages[index].kind == .film { pages[index].item = updated(pages[index].item) }
        }
        search?.change(updated); similar = similar.mapValues { $0.map(updated) }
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
        if goingAgain { goingAgain = false } else { rounds.stop() }
        requestID = UUID()
        busy = true
        error = nil
        return requestID
    }

    private func invalidateRequest() {
        returnPageTask?.cancel(); returnPageTask = nil
        if !goingAgain { rounds.stop() }
        requestID = UUID()
        busy = false
    }

    /// Who is there: the public question, which carries no sign-in.
    private static func answers(_ addresses: [String]) async -> RetrySchedule.End {
        await RetryRounds.ask(addresses) { _ = try await EmbyClient.publicInfo(server: $0, timeout: 8) }
    }
    /// `error` of the request `id` stands on the screen: when nothing had answered, the server is asked again until it
    /// does, and `again` follows. Anything the viewer does meanwhile ends that.
    private func askAgain(_ error: Error, request id: UUID, at addresses: [String], again: @escaping () async -> Void) {
        let cause: Error = if case .connection(let cause)? = error as? TVError { cause } else { error }
        guard ServerCheck.unreachable(cause) else { rounds.stop(); return }
        rounds.failed(cause, ask: { await Self.answers(addresses) },
                      say: { [weak self] in if self?.requestID == id { self?.error = $0 } }) { [weak self] in
            Task { @MainActor in
                guard let self, self.requestID == id, self.error != nil else { return }
                self.goingAgain = true
                await again()
                self.goingAgain = false
                if self.error == nil { self.rounds.through() }
            }
        }
    }
    /// A page that is open stays as it is, and a film begins only when it is asked for.
    private var readsAgain: Bool {
        switch retryAction {
        case .home: libraries.isEmpty
        case .page: currentPage?.items.isEmpty == true
        case .detail(let item): detailUnread == TVMedia.id(item)
        case .more, .again, .playback, .work: false
        }
    }

    private func isCurrent(_ id: UUID) -> Bool { requestID == id && !Task.isCancelled }

    private func fail(_ error: Error, request id: UUID) {
        guard isCurrent(id) else { return }
        busy = false
        self.error = error.localizedDescription
        let cause = error as NSError
        diagnostics.record("warning", "Request failed: \(cause.domain) \(cause.code)")
        if isAuthenticated { focusTarget = "tv.retry" }
        if isAuthenticated, !showServerPicker, readsAgain, let server = session?.serverURL { askAgain(error, request: id, at: [server]) { [weak self] in await self?.retry() } }
    }
}

/// A new one with every fault: the same field twice in a row is told twice.
struct TVLoginFault: Equatable {
    enum Field: String { case server, username, password }
    let field: Field
    private let id = UUID()
    init(_ field: Field) { self.field = field }
}

private enum TVError: LocalizedError {
    case message(String), connection(URLError)
    var errorDescription: String? {
        switch self { case .message(let message): message; case .connection(let error): ServerCheck.words(error) }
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
    ] + (long ? [.object(["Id": .string("fixture.recordings"), "Name": .string("录像"), "Type": .string("CollectionFolder"), "CollectionType": .string("homevideos")])] : [])
    /// --tv-fixture-long-library: 200 invented films, enough to be read in parts, and a library of recordings.
    static let long = ProcessInfo.processInfo.arguments.contains("--tv-fixture-long-library")
    /// --tv-fixture-long-season: the first season has 230 episodes, watched up to the 199th.
    static let longSeason = ProcessInfo.processInfo.arguments.contains("--tv-fixture-long-season")
    private static let films: [JSONValue] = (1...200).map { number in
        let genres = ["剧情", "动作", "科幻", "喜剧", "悬疑"], done = number % 5 == 0, begun = number % 7 == 3
        var fields: [String: JSONValue] = [
            "Id": .string(String(format: "fixture.film.%03d", number)), "Name": .string("第 \(number) 号航线"), "SortName": .string(String(format: "%03d", number)), "Type": .string("Movie"),
            "ProductionYear": .number(Double(2026 - number % 30)), "PremiereDate": .string("\(2026 - number % 30)-0\(1 + number % 9)-1\(number % 10)T00:00:00Z"),
            "DateCreated": .string(String(format: "2026-%02d-%02dT00:00:00Z", 1 + number % 12, 1 + number % 28)), "RunTimeTicks": .number(Double(4_800 + number * 30) * 10_000_000),
            "Genres": .array([.string(genres[number % 5]), .string(genres[(number + 2) % 5])]), "Overview": .string("隔离测试的第 \(number) 部影片，用来检查分批读取、筛选和排序。"),
            "ImageTags": .object(["Primary": .string("fixture")]), "PrimaryImageAspectRatio": .number(0.667),
            "UserData": .object(["Played": .bool(done), "IsFavorite": .bool(number % 40 == 1), "PlaybackPositionTicks": .number(begun && !done ? 18_000_000_000 : 0),
                                 "PlayedPercentage": .number(begun && !done ? 35 : 0)])]
        // Some have no score: they stand last whichever way the scores run.
        if number % 9 != 0 { fields["CommunityRating"] = .number(5 + Double(number % 45) / 10) }
        return .object(fields)
    }
    private static let recordings: [JSONValue] = (1...7).map { number in
        .object(["Id": .string("fixture.recording.\(number)"), "Name": .string("海边 \(number)"), "Type": .string("Video"), "DateCreated": .string("2026-08-0\(number)T00:00:00Z"),
                 "RunTimeTicks": .number(Double(number * 47) * 10_000_000), "PrimaryImageAspectRatio": .number(1.78), "ImageTags": .object(["Primary": .string("fixture")]),
                 "UserData": .object(["Played": .bool(false), "IsFavorite": .bool(false)])])
    }
    /// --tv-fixture-showcase adds what the detail pages must also lay out:
    /// a specials season, a long title and a long description, and episodes
    /// the server calls by their file names, with a title in it and without;
    /// on the anime wall, a first row of cards with every mark at once.
    static let showcase = ProcessInfo.processInfo.arguments.contains("--tv-fixture-showcase")
    static let movie: JSONValue = .object(metadata.merging([
        "Id": .string("fixture.movie"), "Name": .string("星海远航"), "Type": .string("Movie"),
        "ProductionYear": .number(2026), "RunTimeTicks": .number(6_600.0 * 10_000_000),
        "Overview": .string("隔离测试内容：检验遥控器焦点、影片详情和返回导航。此内容未连接真实媒体服务器。"),
    ].merging(long ? ["DateCreated": .string("2026-12-30T00:00:00Z"), "MediaSources": .array([version("影院版", width: 1920, height: 1080), version("导演剪辑版", width: 3840, height: 2160)])] : [:]) { $1 },
        uniquingKeysWith: { _, new in new }))
    private static func version(_ name: String, width: Double, height: Double) -> JSONValue {
        .object(["Id": .string("fixture.source.\(Int(width))"), "Name": .string(name), "Container": .string("mkv"), "Bitrate": .number(width * 6_000), "Size": .number(width * 5_000_000),
                 "MediaStreams": .array([.object(["Type": .string("Video"), "Codec": .string("hevc"), "Width": .number(width), "Height": .number(height)])])])
    }
    private static func episodeName(_ number: Int, season: Int) -> String {
        switch season {
        case 1 where showcase && number == 2: "星海纪事 (2026) [tmdbid=100001] S01E02 第02集 - 群星之间 1080p WEB-DL.mkv"
        case 2 where showcase && number == 1: "Xinghai.Jishi.S02E01.1080p.WEB-DL.x265-GROUP.mkv"
        case 0: "特别篇：在群星尽头写给下一位旅人的长信，以及那些没有来得及说出口的话"
        case 1: number == 1 ? "启程" : number > 2 ? "第 \(number) 座灯塔" : "群星之间"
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
            "UserData": .object(["PlaybackPositionTicks": .number(season == 1 && number == (longSeason ? 200 : 1) ? 40_000_000 : 0),
                                 "Played": .bool(showcase && season == 2 && number == 1 || longSeason && season == 1 && number < 200)]),
        ], uniquingKeysWith: { _, new in new })
        return .object(fields)
    }
    /// What a search looks through.
    static var everything: [JSONValue] {
        libraries.flatMap(children) + [container(id: "fixture.set", name: "星海合集", type: "BoxSet")] + ["fixture.season", "fixture.season.2"].flatMap { children(of: .object(["Id": .string($0)])) }
    }
    static func children(of item: JSONValue) -> [JSONValue] {
        switch TVMedia.id(item) {
        case "fixture.movies": long ? [movie] + films : [movie]
        case "fixture.recordings": recordings
        case "fixture.series": [container(id: "fixture.show", name: "星海纪事", type: "Series")]
        case "fixture.show": (showcase ? [season(0)] : []) + [season(1), season(2)]
        case "fixture.season": (1...(longSeason ? 230 : 2)).map { episode($0) }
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
        if TVMedia.id(library) == "tigerest-favorites" { return [series, EmbyHomeCard(item: movie)] }
        // With the anime wall also a work that stands far down on it.
        return ProcessInfo.processInfo.arguments.contains("--tv-anime-wall") ? [series, EmbyHomeCard(item: container(id: "fixture.anime.13", name: "风铃与夏", type: "Series"))] : [series]
    }
    private static func container(id: String, name: String, type: String) -> JSONValue {
        var item = metadata
        item.merge(["Id": .string(id), "Name": .string(name), "Type": .string(type), "IsFolder": .bool(true),
                    "Overview": .string(showcase ? "星海纪事：隔离测试的剧集资料。一艘小小的测绘船离开港口，沿着旧航图去寻找失联的灯塔。船员们在每一站停留，修好坏掉的信标，也听见了各自留在岸上的故事。这段简介故意写得很长，用来检查详情页只显示两行、其余内容留到下方剧情简介的排版。" : "星海纪事：隔离测试的剧集资料。")],
                   uniquingKeysWith: { _, new in new })
        return .object(item)
    }
}
