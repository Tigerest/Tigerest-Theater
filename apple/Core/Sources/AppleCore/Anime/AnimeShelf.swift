import Foundation

// Reading a library and keeping it, for the client that does not load the
// shared scripts. The order and the rules are those of the second half of
// native/animeIndex.js (`Shelf` and `AnimeStore`); what differs is where the
// record lives (files in the Caches folder, AnimeIndexStore) and that an
// actor stands where the script has a page's single thread.

/// A library's record on the device: its rows, and how the last reads went.
/// Times are milliseconds since 1970, as in the other clients' records.
public struct AnimeShelfRecord: Codable, Sendable, Equatable {
    public var type: String
    public var name: String
    /// When all of it was last read.
    public var full: Double
    /// The server's time of the last check.
    public var synced: Double
    /// Whether the server answers a request for what changed since a time,
    /// and for what this user watched since a time.
    public var delta: Bool
    public var userDelta: Bool
    /// How far the server's own counts were from what its lists gave, by type.
    public var skew: [Int]
    public var series: [AnimeWorkRow] = []
    public var seasons: [AnimeSeasonRow] = []
    public var episodes: [AnimeEpisodeRow] = []
    public var movies: [AnimeWorkRow] = []
    public var strayTmdb: [String: String] = [:]
}

/// What the backend has answered, by TMDB id, with when it was asked.
public struct AnimeWorksRecord: Codable, Sendable, Equatable {
    public struct Series: Codable, Sendable, Equatable {
        public var at: Double
        /// The seasons that were asked about.
        public var asked: [Int]
        public var matches: [AnimeSeasonMatch]
        /// The show's entries the backend put at no season.
        public var others: [AnimeSeasonMatch]?
        /// The backend was still finding out and said when to ask again; how often that has been tried.
        public var retry: Double?
        public var tries: Int?
    }
    public struct Movie: Codable, Sendable, Equatable {
        public var at: Double
        public var match: AnimeMovieMatch?
        public var retry: Double?
        public var tries: Int?
    }
    public var tv: [String: Series] = [:]
    public var movie: [String: Movie] = [:]
    public var subjects: [String: AnimeSubject] = [:]
    public var names: [String: [String]] = [:]
    public init() {}

    /// The answers as the index reads them. An id the backend had nothing for is absent.
    public var works: AnimeWorks {
        var works = AnimeWorks()
        works.tv = tv.compactMapValues { $0.matches.isEmpty ? nil : $0.matches }
        works.others = tv.compactMapValues { ($0.others ?? []).isEmpty ? nil : $0.others }
        works.movie = movie.compactMapValues(\.match)
        works.subjects = subjects; works.names = names
        return works
    }
}

public struct AnimeScheduleRecord: Codable, Sendable, Equatable {
    public var at: Double
    public var schedule: AnimeSchedule
}

/// What the backend knows of the works in the user's libraries: asked for by
/// TMDB id and season number only, kept on the device, asked again when it
/// has been known for long enough. Every failure leaves the wall with what it
/// had; the backend may not exist at all.
public actor AnimeBackend {
    /// How long an answer stands: a week, a day for what is airing or about
    /// to, six hours for the schedule. What no library asked about for a month is dropped.
    public static let worksTTL = 7 * AnimeDays.day, airingTTL = AnimeDays.day, scheduleTTL = 6 * AnimeDays.hour, forget = 30 * AnimeDays.day
    /// How often an id the backend is still finding out about is asked again.
    public static let retries = 3

    private let client: AnimeMetadataClient
    private let store: AnimeIndexStore?
    private let now: @Sendable () -> Date
    private var record = AnimeWorksRecord()
    private var loaded = false
    private var schedules: [String: AnimeScheduleRecord] = [:]

    public init(client: AnimeMetadataClient, store: AnimeIndexStore?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client; self.store = store; self.now = now
    }

    private var ms: Double { (now().timeIntervalSince1970 * 1000).rounded() }
    private func load() {
        guard !loaded else { return }
        loaded = true
        if let kept = store?.read(AnimeWorksRecord.self, .metadata)?.record { record = kept }
    }

    public func works() -> AnimeWorks {
        load()
        return record.works
    }
    /// The address of a cover the schedule named, for a show the library does not hold.
    public nonisolated func imageURL(_ path: String?) -> URL? { client.imageURL(path) }

    /// Ask about what this library holds and the device does not know yet,
    /// or has known for long enough. true when the backend answered: the
    /// index is then worth building again.
    public func learn(_ index: AnimeIndex) async -> Bool {
        load()
        let asked = ms
        var tv: [AnimeWorksRequest.Series] = [], movie: [String] = []
        // The backend was still finding out about this one and said when to ask again.
        func due(_ retry: Double?) -> Bool { retry.map { $0 > 0 && asked >= $0 } ?? false }
        // One TMDB id can be on two cards (Emby holds the show twice, each with seasons of its own):
        // it is asked about once, for the seasons of both and those asked before, so that neither
        // answer replaces the other and the next look finds nothing missing (it asked without end).
        var shows: [String: (seasons: Set<Int>, current: Bool)] = [:], order: [String] = [], films = Set<String>()
        // An id is whatever the library's owner typed into Emby; only a TMDB number is worth asking about.
        for card in index.cards where AnimeWorksRequest.validID(card.tmdb) {
            if card.kind == .movie {
                if films.insert(card.tmdb).inserted,
                   record.movie[card.tmdb].map({ due($0.retry) || asked - $0.at > Self.worksTTL }) ?? true { movie.append(card.tmdb) }
                continue
            }
            let seasons = card.seasons.map(\.i).filter(AnimeWorksRequest.seasons.contains)
            guard !seasons.isEmpty else { continue }
            if shows[card.tmdb] == nil { order.append(card.tmdb) }
            shows[card.tmdb, default: ([], false)].seasons.formUnion(seasons)
            if card.airing || card.seasons.contains(where: \.upcoming) { shows[card.tmdb]?.current = true }
        }
        for id in order {
            guard let show = shows[id] else { continue }
            let known = record.tv[id]
            if known.map({ due($0.retry) || asked - $0.at > (show.current ? Self.airingTTL : Self.worksTTL) || !show.seasons.isSubset(of: Set($0.asked)) }) ?? true {
                tv.append(.init(id: id, seasons: show.seasons.union(known?.asked ?? []).sorted()))
            }
        }
        let batches = AnimeWorksRequest.batches(tv: tv, movie: movie)
        guard !batches.isEmpty else { return false }
        do {
            for batch in batches {
                let answer = try await client.works(batch)
                // An id the backend has nothing for is remembered too, and not asked about again for a week,
                // unless the backend says it is still finding out (`again`, in seconds): then once more after
                // that, and no more than three times over.
                let retry = answer.again.map { asked + min(3600, max(60, $0)) * 1000 }
                func marked(_ tries: Int?) -> (retry: Double?, tries: Int?) {
                    let tries = (tries ?? 0) + 1
                    guard let retry, tries <= Self.retries else { return (nil, nil) }
                    return (retry, tries)
                }
                for one in batch.tv {
                    let got = answer.tv[one.id] ?? [], lacks = one.seasons.contains { number in number > 0 && !got.contains { $0.season == number } }
                    let mark: (retry: Double?, tries: Int?) = lacks ? marked(record.tv[one.id]?.tries) : (nil, nil)
                    record.tv[one.id] = .init(at: asked, asked: one.seasons, matches: got, others: answer.others[one.id], retry: mark.retry, tries: mark.tries)
                }
                for id in batch.movie {
                    let got = answer.movie[id]
                    let mark: (retry: Double?, tries: Int?) = got == nil ? marked(record.movie[id]?.tries) : (nil, nil)
                    record.movie[id] = .init(at: asked, match: got, retry: mark.retry, tries: mark.tries)
                }
                record.subjects.merge(answer.subjects) { _, new in new }
                record.names.merge(answer.names) { _, new in new }
            }
        } catch {
            return false
        }
        save()
        return true
    }

    /// Seconds until the first of the ids the backend is still finding out about is worth asking again; nil when there is none.
    public func retryDelay() -> TimeInterval? {
        load()
        let times = record.tv.values.compactMap(\.retry) + record.movie.values.compactMap(\.retry)
        return times.min().map { max(0, ($0 - ms) / 1000) }
    }

    /// This quarter's broadcasts as the backend lists them; the kept answer
    /// while it is fresh or the backend does not answer, else nil.
    public func schedule(clock: AnimeClock) async -> AnimeSchedule? {
        let quarter = clock.quarter
        if schedules[quarter] == nil, let kept = store?.read(AnimeScheduleRecord.self, .schedule(quarter))?.record { schedules[quarter] = kept }
        let kept = schedules[quarter]
        if let kept, ms - kept.at < Self.scheduleTTL { return kept.schedule }
        guard let answer = try? await client.schedule(quarter: quarter) else { return kept?.schedule }
        let fresh = AnimeScheduleRecord(at: ms, schedule: answer)
        schedules[quarter] = fresh
        try? store?.write(fresh, .schedule(quarter), now: now())
        return answer
    }

    private func save() {
        // What no library has asked about for a month goes, and with it the subjects only it used.
        let at = ms
        record.tv = record.tv.filter { at - $0.value.at <= Self.forget }
        record.movie = record.movie.filter { at - $0.value.at <= Self.forget }
        var used = Set<String>()
        for one in record.tv.values { for match in one.matches + (one.others ?? []) { used.insert(match.subject) } }
        for one in record.movie.values { if let subject = one.match?.subject { used.insert(subject) } }
        record.subjects = record.subjects.filter { used.contains($0.key) }
        try? store?.write(record, .metadata, now: now())
    }
}

/// One library of the signed-in user: its rows, the index built from them,
/// and whoever wants to hear when the index changes.
///
/// The first time, what makes a wall comes first (the shows, their seasons,
/// what aired in the last 120 days) and every episode follows. Afterwards
/// the wall opens from the device's record, and only what changed on the
/// server and what the user watched or marked is read.
public actor AnimeShelf {
    public struct View: Sendable, Equatable {
        public var id: String, name: String
        /// Emby's collection type: 'tvshows' or 'movies'.
        public var type: String
        public init(id: String, name: String, type: String) { self.id = id; self.name = name; self.type = type }
    }
    public struct Snapshot: Sendable {
        /// nil until the first lists are in.
        public var index: AnimeIndex?
        /// Reading all of it, the first time or again.
        public var busy: Bool
        /// Why the library was not read; empty when it was.
        public var error: String
    }

    /// What aired this lately is read first, so the wall can open.
    public static let recent = 120 * AnimeDays.day
    /// Changes are asked for from a little before the last check.
    public static let overlap = 10 * AnimeDays.minute
    /// A library is read in full again this often.
    public static let renew = 30 * AnimeDays.day
    /// Two checks of one library are at least this far apart.
    public static let refreshGap = 20_000.0

    private struct Rows {
        var series: [String: AnimeWorkRow] = [:], seasons: [String: AnimeSeasonRow] = [:], episodes: [String: AnimeEpisodeRow] = [:], movies: [String: AnimeWorkRow] = [:]
        var strayTmdb: [String: String] = [:]
        func count(_ type: AnimeItemType) -> Int {
            switch type {
            case .series: series.count
            case .season: seasons.count
            case .episode: episodes.count
            case .movie: movies.count
            }
        }
        mutating func take(_ type: AnimeItemType, _ items: [JSONValue]) {
            for item in items {
                switch type {
                case .series: let row = AnimeRows.series(item); series[row.id] = row
                case .season: let row = AnimeRows.season(item); seasons[row.id] = row
                case .episode: let row = AnimeRows.episode(item); episodes[row.id] = row
                case .movie: let row = AnimeRows.movie(item); movies[row.id] = row
                }
            }
        }
        var lists: AnimeLists {
            AnimeLists(series: Array(series.values), seasons: Array(seasons.values), episodes: Array(episodes.values), movies: Array(movies.values), strayTmdb: strayTmdb)
        }
    }
    private struct Meta { var full: Double, synced: Double, delta: Bool, userDelta: Bool, skew: [Int] }

    public nonisolated let view: View
    private let kind: AnimeLibraryKind
    private let types: [AnimeItemType]
    private let reader: AnimeLibraryReader
    private let store: AnimeIndexStore?
    private let backend: AnimeBackend?
    private let now: @Sendable () -> Date
    private let zone: TimeZone

    private var rows: Rows?
    private var complete = false
    private var meta: Meta?
    private var stored = 0.0, checked = -Double.infinity
    private var started = false, refreshing = false, stopped = false
    private var again: Task<Void, Never>?
    private var index: AnimeIndex?
    private var hidden: [String: String] = [:]
    private var busy = false, failed = false, error = ""
    private var listeners: [UUID: AsyncStream<Snapshot>.Continuation] = [:]
    private var learning: Task<Void, Never>?

    /// nil for a view that is no library of shows or films. `backend`: nil
    /// when anime details are switched off; the wall then goes by Emby alone.
    public init?(view: View, reader: AnimeLibraryReader, store: AnimeIndexStore?, backend: AnimeBackend?,
                 now: @escaping @Sendable () -> Date = { Date() }, zone: TimeZone = .current) {
        guard let kind = AnimeLibraryKind(collectionType: view.type) else { return nil }
        self.view = view; self.kind = kind; types = AnimeItemType.types(of: kind)
        self.reader = reader; self.store = store; self.backend = backend; self.now = now; self.zone = zone
    }

    private var ms: Double { (now().timeIntervalSince1970 * 1000).rounded() }
    private static func ms(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }
    private static func stamp(_ ms: Double) -> String { AnimeLibraryReader.stamp(Date(timeIntervalSince1970: ms / 1000)) }
    private var snapshot: Snapshot { Snapshot(index: index, busy: busy, error: error) }

    /// The index as it is now, and again every time it is built.
    public func updates() -> AsyncStream<Snapshot> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Snapshot>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.yield(snapshot)
        guard !stopped else { continuation.finish(); return stream }
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
        return stream
    }
    private func forget(_ id: UUID) { listeners[id] = nil }
    private func emit() { for listener in listeners.values { listener.yield(snapshot) } }

    /// The signed-in user left, or the wall was switched off: nothing more is read or told.
    public func stop() {
        stopped = true
        learning?.cancel(); learning = nil
        again?.cancel(); again = nil
        for listener in listeners.values { listener.finish() }
        listeners = [:]
    }
    private func live() throws { if stopped || Task.isCancelled { throw CancellationError() } }

    private func fail(_ error: any Error) {
        busy = false
        if stopped || error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        self.error = error.localizedDescription
        // Read part of the way: it stays so until it was read to the end, whatever builds the index again meanwhile.
        failed = !complete
        emit()
    }

    private func rebuild() async {
        let works = await backend?.works()
        guard let rows, !stopped else { return }
        var lists = rows.lists
        lists.complete = complete
        let library = AnimeLibrary(id: view.id, name: view.name, type: view.type, lists: lists)
        hidden = library.hidden
        index = AnimeIndex(library: library, works: works, clock: AnimeClock(now: now(), zone: zone))
        if complete { failed = false }
        if !failed { error = "" }
        emit()
    }

    /// The app stayed on a page over midnight, or over the hour at which the schedule's day begins: the index is built again,
    /// or the table would show yesterday as today. As turned() in wallModel.js.
    @discardableResult public func turned() async -> Bool {
        guard let index, rows != nil, !stopped, !index.clock.isSameDay(as: AnimeClock(now: now(), zone: zone)) else { return false }
        await rebuild()
        return true
    }

    /// Ask the backend, off to the side: the wall does not wait for it.
    private func learn() {
        guard let backend, learning == nil, let index, !stopped else { return }
        learning = Task { [weak self] in
            let answered = await backend.learn(index)
            await self?.learned(answered)
        }
    }
    private func learned(_ answered: Bool) async {
        learning = nil
        guard answered, !stopped else { return }
        await rebuild()
        // What the library came to hold while that was under way (the seasons only its episodes tell of).
        learn()
        // What the backend was still finding out about is asked for once more when it said to.
        if again == nil, let backend, let wait = await backend.retryDelay() {
            again = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait + 1))
                if !Task.isCancelled { await self?.askAgain() }
            }
        }
    }
    private func askAgain() {
        again = nil
        learn()
    }

    /// The Emby id of one episode of a card, for playing it: the copy not
    /// watched yet when the library holds the episode twice.
    public func episodeID(card: String, season: Int, number: Int) -> String? {
        guard let rows else { return nil }
        func owner(_ id: String) -> String { hidden[id] ?? id }
        var seen: String?
        for row in rows.episodes.values.sorted(by: { AnimeText.before($0.id, $1.id) }) where row.v.number == number {
            let under = rows.seasons[row.season]
            guard (under?.i ?? row.si) == season else { continue }
            let above = under.flatMap { $0.sid.isEmpty ? nil : $0.sid } ?? row.sid
            guard owner(above) == card || owner(row.sid) == card else { continue }
            if !row.v.played { return row.id }
            if seen == nil { seen = row.id }
        }
        return seen
    }

    /// From the device's record when there is one, else from the server.
    public func start() async {
        guard !started else { return }
        started = true
        do {
            if let record = store?.read(AnimeShelfRecord.self, .library(view.id))?.record, record.type == view.type {
                var held = Rows()
                for row in record.series { held.series[row.id] = row }
                for row in record.seasons { held.seasons[row.id] = row }
                for row in record.episodes { held.episodes[row.id] = row }
                for row in record.movies { held.movies[row.id] = row }
                held.strayTmdb = record.strayTmdb
                rows = held
                meta = Meta(full: record.full, synced: record.synced, delta: record.delta, userDelta: record.userDelta,
                            skew: record.skew.count == types.count ? record.skew : types.map { _ in 0 })
                stored = record.synced
                complete = true
                await rebuild()
                learn()
                _ = await refresh(force: true)
            } else {
                try await download()
            }
        } catch {
            fail(error)
        }
    }

    /// The TMDB ids of Series items that hold seasons or episodes without being listed.
    private func strays(_ into: inout Rows) async throws {
        let unknown = AnimeLibrary.strays(into.lists).filter { into.strayTmdb[$0] == nil }
        guard !unknown.isEmpty else { return }
        into.strayTmdb.merge(try await reader.strayTmdb(ids: unknown)) { _, new in new }
    }

    /// All of it.
    private func download() async throws {
        var fresh = Rows()
        let first = rows == nil, library = view.id, reader = reader
        busy = true
        if !first { emit() }
        var synced = ms
        if kind == .movies {
            let read = try await reader.items(library: library, type: .movie)
            fresh.take(.movie, read.items)
            synced = read.date.map(Self.ms) ?? ms
        } else {
            let since = Self.stamp(ms - Self.recent)
            async let series = reader.items(library: library, type: .series)
            async let seasons = reader.items(library: library, type: .season)
            async let lately = first ? reader.items(library: library, type: .episode, query: ["MinPremiereDate": since]) : AnimeLibraryReader.Read(items: [], date: nil)
            let (listed, under, aired) = try await (series, seasons, lately)
            fresh.take(.series, listed.items); fresh.take(.season, under.items); fresh.take(.episode, aired.items)
            synced = listed.date.map(Self.ms) ?? ms
            try await strays(&fresh)
            try live()
            if first {
                rows = fresh; complete = false
                await rebuild()
                learn()
            }
            let every = try await reader.items(library: library, type: .episode)
            fresh.episodes = [:]
            fresh.take(.episode, every.items)
            try await strays(&fresh)
        }
        // A server that ignores these two would answer every check with the whole list.
        let ahead = Self.stamp(synced + 365 * AnimeDays.day)
        let delta = try await reader.total(library: library, types: types, query: ["MinDateLastSaved": ahead]) == 0
        var userDelta = false
        if kind == .series { userDelta = try await reader.total(library: library, types: [.episode], query: ["MinDateLastSavedForUser": ahead]) == 0 }
        // How far the server's own counts are from what its lists gave. Nothing, as a rule;
        // a server where they differ is not read in full again at every check because of it.
        var skew: [Int] = []
        for type in types { skew.append(try await reader.total(library: library, types: [type]) - fresh.count(type)) }
        try live()
        rows = fresh; complete = true; busy = false
        meta = Meta(full: ms, synced: synced, delta: delta, userDelta: userDelta, skew: skew)
        await rebuild()
        learn()
        save()
    }

    /// What changed on the server since the last check, and what this user
    /// has watched or marked since. force: check now, even right after another.
    /// true when the index was built again.
    @discardableResult public func refresh(force: Bool = false) async -> Bool {
        // A first read that failed part way is read again, not left where it stopped.
        if started, failed, !busy, !stopped, !refreshing {
            started = false; failed = false; error = ""; emit()
            await start()
            return complete
        }
        guard rows != nil, complete, meta != nil, !stopped, !refreshing else { return false }
        if !force && ms - checked < Self.refreshGap { return false }
        checked = ms
        refreshing = true
        defer { refreshing = false }
        do {
            return try await check()
        } catch {
            fail(error)
            return false
        }
    }

    private static func put<Row: Equatable>(_ list: inout [String: Row], _ id: String, _ row: Row) -> Bool {
        guard list[id] != row else { return false }
        list[id] = row
        return true
    }
    /// Favourites, and for a film whether it was watched.
    private func marks(_ type: AnimeItemType, _ list: inout [String: AnimeWorkRow]) async throws -> Bool {
        var changed = false
        for item in try await reader.items(library: view.id, type: type, query: AnimeLibraryReader.state).items {
            guard var row = list[AnimeRows.id(item["Id"])] else { continue }
            row.ud = AnimeRows.user(item["UserData"])
            if Self.put(&list, row.id, row) { changed = true }
        }
        return changed
    }

    private func check() async throws -> Bool {
        guard var held = rows, let meta else { return false }
        let library = view.id
        if ms - meta.full > Self.renew { try await download(); return true }
        var changed = false, synced = meta.synced
        let since = Self.stamp(meta.synced - Self.overlap)
        if meta.delta {
            for (at, type) in types.enumerated() {
                let read = try await reader.items(library: library, type: type, query: ["MinDateLastSaved": since])
                if at == 0 { synced = read.date.map(Self.ms) ?? ms }
                for item in read.items {
                    switch type {
                    case .series: let row = AnimeRows.series(item); if Self.put(&held.series, row.id, row) { changed = true }
                    case .season: let row = AnimeRows.season(item); if Self.put(&held.seasons, row.id, row) { changed = true }
                    case .episode: let row = AnimeRows.episode(item); if Self.put(&held.episodes, row.id, row) { changed = true }
                    case .movie: let row = AnimeRows.movie(item); if Self.put(&held.movies, row.id, row) { changed = true }
                    }
                }
            }
        }
        if kind == .movies {
            if try await marks(.movie, &held.movies) { changed = true }
        } else {
            if try await marks(.series, &held.series) { changed = true }
            if meta.userDelta {
                var query = AnimeLibraryReader.state
                query["MinDateLastSavedForUser"] = since
                for item in try await reader.items(library: library, type: .episode, query: query).items {
                    guard var row = held.episodes[AnimeRows.id(item["Id"])] else { continue }
                    (row.v.played, row.v.lastPlayed) = AnimeRows.watched(item)
                    if Self.put(&held.episodes, row.id, row) { changed = true }
                }
            }
            // The count of watched episodes tells whether that was all of it.
            let played = held.episodes.values.reduce(0) { $0 + ($1.v.played ? 1 : 0) }
            var all = !meta.userDelta
            if !all { all = try await reader.total(library: library, types: [.episode], query: ["IsPlayed": "true"]) != played }
            if all {
                var query = AnimeLibraryReader.state, seen = Set<String>()
                query["IsPlayed"] = "true"
                for item in try await reader.items(library: library, type: .episode, query: query).items {
                    let id = AnimeRows.id(item["Id"])
                    seen.insert(id)
                    guard var row = held.episodes[id] else { continue }
                    row.v.played = true; row.v.lastPlayed = AnimeRows.watched(item).last
                    if Self.put(&held.episodes, id, row) { changed = true }
                }
                for var row in Array(held.episodes.values) where row.v.played && !seen.contains(row.id) {
                    row.v.played = false
                    if Self.put(&held.episodes, row.id, row) { changed = true }
                }
            }
        }
        // Items that are gone, or that the changes did not bring: the counts no longer agree.
        for (at, type) in types.enumerated() {
            let total = try await reader.total(library: library, types: [type])
            if total - held.count(type) != meta.skew[at] { try await download(); return true }
        }
        try await strays(&held)
        try live()
        rows = held
        self.meta = Meta(full: meta.full, synced: synced, delta: meta.delta, userDelta: meta.userDelta, skew: meta.skew)
        if changed { await rebuild() }
        // An unchanged library is written again only to move its date along.
        if changed || synced - stored > AnimeDays.day / 4 { save() }
        learn()
        return changed
    }

    private func save() {
        guard let rows, let meta, complete, !stopped, let store else { return }
        let record = AnimeShelfRecord(type: view.type, name: view.name, full: meta.full, synced: meta.synced, delta: meta.delta, userDelta: meta.userDelta, skew: meta.skew,
                                      series: Array(rows.series.values), seasons: Array(rows.seasons.values), episodes: Array(rows.episodes.values),
                                      movies: Array(rows.movies.values), strayTmdb: rows.strayTmdb)
        if (try? store.write(record, .library(view.id), now: now())) != nil { stored = meta.synced }
    }
}
