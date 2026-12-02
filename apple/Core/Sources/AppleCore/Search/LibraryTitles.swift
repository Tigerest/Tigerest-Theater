import CryptoKit
import Foundation

/// One page of the titles the search list is built from.
public struct LibraryTitlePage: Sendable {
    public let items: [TitleIndex.Item]
    /// How many items the server sent, whether or not each could be read.
    public let received: Int
    public let totalRecordCount: Int?
    /// The server's clock, from the response's Date header.
    public let date: Date?
    public init(items: [TitleIndex.Item], received: Int? = nil, totalRecordCount: Int? = nil, date: Date? = nil) {
        self.items = items; self.received = received ?? items.count; self.totalRecordCount = totalRecordCount; self.date = date
    }
}

/// The two requests the title search makes: the bare list of titles, and items as a poster wall shows them.
public protocol LibraryTitleAPI: Sendable {
    func titles(query: [String: String]) async throws -> LibraryTitlePage
    func items(query: [String: String]) async throws -> EmbyItemPage
}

/// The signed-in user's titles on one server, kept on the device, and the
/// search that adds what it finds in them to the server's own results. Emby's
/// search matches a title only from its start and knows nothing of
/// traditional and simplified forms or of pinyin. A port of LibrarySearch in
/// native/librarySearch.js for the native Apple TV app.
public actor LibraryTitles {
    private struct Record: Codable {
        var format: Int, tables: String, full: Double, synced: Double, delta: Bool
        var ids: [String], types: String, text: String
    }
    /// Times are milliseconds since 1970, as in the other clients' records.
    private struct Meta { var full: Double, synced: Double, delta: Bool }
    private final class Entry {
        let generation: Int, at: Double, plain: Bool
        var hits: [String], soft: Set<String>, settled = false
        var others: [String] = [], seen = 0, done = false
        init(generation: Int, at: Double, plain: Bool, hits: [String], soft: Set<String>) {
            self.generation = generation; self.at = at; self.plain = plain; self.hits = hits; self.soft = soft
        }
    }

    static let format = 1, page = 2000, hits = 200
    static let list = ["Recursive": "true", "IncludeItemTypes": TitleIndex.typeNames.dropFirst().joined(separator: ","),
                       "Fields": "OriginalTitle", "EnableImages": "false", "EnableUserData": "false",
                       "EnableTotalRecordCount": "false", "SortBy": "SortName", "SortOrder": "Ascending"]
    static let minute = 60_000.0, day = 24 * 60 * minute
    // Changed titles are asked for from a little before the last check, by the
    // server's clock where the response shows it.
    static let overlap = 10 * minute, recheck = 15 * minute, retry = 5 * minute, renew = 30 * day, entryLife = 2 * minute
    // Options that choose how results are returned, not which items match.
    // Unlike the web clients' search page, a poster wall can be sorted, and
    // the order of the server's own results follows the sort.
    static let shaping: Set<String> = ["StartIndex", "Limit", "Fields", "ImageTypeLimit", "EnableImageTypes", "EnableImages",
                                       "EnableUserData", "EnableTotalRecordCount", "userId", "IncludeSearchTypes"]
    static let ordering: Set<String> = ["SortBy", "SortOrder"]
    // Beyond these, an option is a filter only the server can apply.
    static let known: Set<String> = ["SearchTerm", "Recursive", "IncludeItemTypes", "GroupProgramsBySeries"]

    private let api: any LibraryTitleAPI
    private let tables: SearchTables
    private let file: URL?
    private let now: @Sendable () -> Date
    private(set) var index: TitleIndex?
    private var meta: Meta?
    private var generation = 0
    private var entries: [String: Entry] = [:]
    private var syncing: Task<Bool, Never>?
    private var next = 0.0, stored = 0.0
    private var loaded = false, closed = false

    /// `file` holds the list between launches; nil keeps it in memory only.
    public init(api: any LibraryTitleAPI, tables: SearchTables, file: URL?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api; self.tables = tables; self.file = file; self.now = now
    }

    /// Where one user's list of one server is kept under `root`.
    public static func file(root: URL, session: EmbySession) -> URL {
        let address = (try? ServerAddress(session.serverURL))?.baseURL.absoluteString ?? session.serverURL
        let identity = SHA256.hash(data: Data((address + "|" + session.userID).utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appending(path: identity).appending(path: "titles.json")
    }
    /// Signing out removes the list from the device.
    public static func remove(root: URL, session: EmbySession) {
        try? FileManager.default.removeItem(at: file(root: root, session: session).deletingLastPathComponent())
    }

    /// How many titles the list holds; nil until it has been read or downloaded.
    public var count: Int? { index?.count }
    /// Whether the server answers a request for the titles changed since a date.
    var asksForChanges: Bool? { meta?.delta }
    /// When the list was last checked against the server.
    public var checked: Date? { meta.map { Date(timeIntervalSince1970: $0.synced / 1000) } }

    private func clock() -> Double { (now().timeIntervalSince1970 * 1000).rounded() }
    private static func stamp(_ time: Double) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date(timeIntervalSince1970: time / 1000))
    }

    /// Reads the stored list; usable before any request.
    public func load() {
        guard !loaded else { return }
        loaded = true
        guard let file, let data = try? Data(contentsOf: file), let record = try? JSONDecoder().decode(Record.self, from: data),
              record.format == Self.format, record.tables == tables.version,
              let read = try? TitleIndex(ids: record.ids, types: record.types, text: record.text, tables: tables) else { return }
        index = read
        generation += 1
        meta = Meta(full: record.full, synced: record.synced, delta: record.delta)
        stored = record.synced
    }

    /// Reads the stored list, then brings it up to date. A first download
    /// starts at once; a check of a stored list lets the home screen load first.
    public func start() async {
        load()
        try? await Task.sleep(for: .milliseconds(index == nil ? 1500 : 5000))
        if !Task.isCancelled { await sync() }
    }

    /// Stops any request under way; with `remove`, the stored list is deleted as well.
    public func close(remove: Bool = false) {
        closed = true
        syncing?.cancel()
        index = nil; meta = nil; entries = [:]
        if remove, let file { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    private func pages(_ query: [String: String], each: ([TitleIndex.Item]) -> Void) async throws -> Double {
        var at = 0.0, start = 0
        while start < TitleIndex.itemBits {
            var request = Self.list.merging(query) { _, new in new }
            request["StartIndex"] = String(start); request["Limit"] = String(Self.page)
            let page = try await api.titles(query: request)
            if start == 0 { at = page.date.map { ($0.timeIntervalSince1970 * 1000).rounded() } ?? clock() }
            each(page.items)
            if page.received < Self.page { return at }
            start += Self.page
        }
        throw TitleIndex.Failure.partsDoNotMatch
    }
    private func total(_ query: [String: String] = [:]) async throws -> Int {
        var request = Self.list.merging(query) { _, new in new }
        request["EnableTotalRecordCount"] = "true"; request["Limit"] = "0"
        return try await api.titles(query: request).totalRecordCount ?? 0
    }
    private func download() async throws -> (index: TitleIndex, meta: Meta) {
        var items: [TitleIndex.Item] = [], seen = Set<String>()
        let synced = try await pages([:]) { page in items.append(contentsOf: page.filter { seen.insert($0.id).inserted }) }
        // A server that ignores MinDateLastSaved would answer every check with the whole list.
        let delta = try await total(["MinDateLastSaved": Self.stamp(synced + 365 * Self.day)]) == 0
        return (TitleIndex(items: items, tables: tables), Meta(full: clock(), synced: synced, delta: delta))
    }
    private func update(_ index: TitleIndex, _ meta: Meta) async throws -> (index: TitleIndex, meta: Meta, changed: Bool)? {
        var changed: [TitleIndex.Item] = []
        let synced = try await pages(["MinDateLastSaved": Self.stamp(meta.synced - Self.overlap)]) { changed.append(contentsOf: $0) }
        let next = index.merged(changed), total = try await total()
        // A title the server no longer has is left out of every search by
        // the server itself; the list is read again once enough of them have piled up.
        let surplus = next.count - total
        if surplus < 0 || (Double(surplus) > max(20, Double(total) / 50) && clock() - meta.full > Self.day) { return nil }
        return (next, Meta(full: meta.full, synced: synced, delta: meta.delta), !changed.isEmpty)
    }

    /// Brings the list up to date: all of it the first time, afterwards the
    /// titles added or changed since the last check. False when nothing was
    /// asked (checked a moment ago) or the server could not be reached.
    @discardableResult public func sync(force: Bool = false) async -> Bool {
        if closed { return false }
        if let syncing { return await syncing.value }
        if !force, clock() < next { return false }
        next = clock() + Self.recheck
        let work = Task { await self.refresh() }
        syncing = work
        let done = await work.value
        syncing = nil
        return done
    }
    private func refresh() async -> Bool {
        do {
            let age = meta.map { clock() - $0.full } ?? .infinity
            var result: (index: TitleIndex, meta: Meta, changed: Bool)?
            if let index, let meta, age < Self.renew, meta.delta { result = try await update(index, meta) }
            // Without a way to ask for changes, the count tells whether the list still holds.
            else if let index, let meta, age < Self.day, try await total() == index.count { result = (index, meta, false) }
            if result == nil {
                let fresh = try await download()
                result = (fresh.index, fresh.meta, true)
            }
            guard let result, !closed, !Task.isCancelled else { return false }
            index = result.index; meta = result.meta
            if result.changed { generation += 1; entries = [:] }
            // An unchanged list is written again only to move its date along.
            if result.changed || result.meta.synced - stored > Self.day / 4 { save() }
            return true
        } catch {
            if !closed { next = clock() + Self.retry }
            return false
        }
    }
    private func save() {
        guard let file, let index, let meta, !closed else { return }
        let record = Record(format: Self.format, tables: tables.version, full: meta.full, synced: meta.synced, delta: meta.delta,
                            ids: index.ids, types: index.typeCodes, text: index.titles)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
            stored = meta.synced
        } catch {}
    }
    /// Titles the server no longer returns leave the list.
    private func forget(_ ids: [String]) {
        guard let index, !ids.isEmpty else { return }
        self.index = index.without(Set(ids))
        generation += 1
        save()
    }

    private static func set(_ value: String?) -> Bool { !(value ?? "").isEmpty }
    private static func id(_ item: JSONValue) -> String { item["Id"].string ?? "" }

    /// What the list finds for one search, shared by the pages of one results list.
    private func found(_ query: [String: String], in index: TitleIndex) -> Entry {
        let names = query.keys.filter { Self.set(query[$0]) && !Self.shaping.contains($0) }.sorted()
        let key = names.map { $0 + "=" + query[$0]! }.joined(separator: "\u{0}")
        if let entry = entries[key], entry.generation == generation, clock() - entry.at < Self.entryLife { return entry }
        let types = Self.set(query["IncludeItemTypes"])
            ? query["IncludeItemTypes"]!.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } : nil
        let match = index.match(query["SearchTerm"], types: types, limit: Self.hits)
        let entry = Entry(generation: generation, at: clock(),
                          plain: names.allSatisfy { Self.known.contains($0) || Self.ordering.contains($0) },
                          hits: match.positions.map { index.ids[$0] }, soft: Set(match.positions.dropFirst(match.typed).map { index.ids[$0] }))
        if entries.count >= 16 { entries = [:] }
        entries[key] = entry
        Task { await self.sync() }
        return entry
    }
    /// The server's items for these ids, in their order. It applies the
    /// request's other options, so a filtered request drops what it excludes.
    private func byIds(_ query: [String: String], _ ids: [String], shape: [String: String] = [:]) async throws -> [JSONValue] {
        if ids.isEmpty { return [] }
        var request = query.merging(shape) { _, new in new }
        request["Ids"] = ids.joined(separator: ","); request["Limit"] = String(ids.count); request["EnableTotalRecordCount"] = "false"
        for name in ["SearchTerm", "StartIndex", "SortBy", "SortOrder", "userId"] { request[name] = nil }
        let found = Dictionary(try await api.items(query: request).items.map { (Self.id($0), $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { found[$0] }
    }
    /// With filters the list knows nothing of (a library, favourites), ask
    /// the server which of the titles found pass them.
    private func settle(_ query: [String: String], _ entry: Entry) async throws {
        if entry.plain || entry.settled { return }
        let hits = entry.hits
        var kept: [String] = []
        for at in stride(from: 0, to: hits.count, by: 100) {
            kept += try await byIds(query, Array(hits[at..<min(at + 100, hits.count)]),
                                    shape: ["Fields": "", "EnableImages": "false", "EnableUserData": "false"]).map(Self.id)
        }
        if !entry.settled { entry.hits = kept; entry.settled = true }
    }
    /// The server's own results that the list did not find, read as far as needed.
    private func fill(_ query: [String: String], _ entry: Entry, wanted: Int) async throws {
        let known = Set(entry.hits), typed = entry.hits.filter { !entry.soft.contains($0) }.count
        while !entry.done, typed + entry.others.count < wanted {
            let from = entry.seen
            var request = query
            request["StartIndex"] = String(from); request["Limit"] = "100"; request["Fields"] = ""
            request["EnableImages"] = "false"; request["EnableUserData"] = "false"; request["EnableTotalRecordCount"] = "false"
            let page = try await api.items(query: request).items
            // Another page of the same search read this part meanwhile.
            if entry.seen != from { continue }
            entry.seen += page.count
            for item in page where !known.contains(Self.id(item)) { entry.others.append(Self.id(item)) }
            if page.count < 100 { entry.done = true }
        }
    }

    /// A search's page of results with the titles found here added: titles
    /// that hold the search as typed, then the server's own results, then the
    /// titles reached by pinyin or by sound, which wait until the server's
    /// are all read. nil when the list has nothing to add or could not be
    /// used; the caller then asks the server as it did before.
    ///
    /// `query` is the request the caller would send: SearchTerm, Recursive,
    /// its filters, StartIndex and Limit. The count returned is exact once
    /// the server's results are all read and at least one more than the
    /// results shown before that.
    public func items(query: [String: String]) async -> EmbyItemPage? {
        guard !closed, let index, Self.set(query["SearchTerm"]), !Self.set(query["Ids"]), query["Recursive"] == "true",
              query["Limit"].flatMap({ Int($0) }) != 0 else { return nil }
        do {
            let entry = found(query, in: index)
            if !entry.hits.isEmpty { try await settle(query, entry) }
            if entry.hits.isEmpty { return nil }
            let start = max(0, query["StartIndex"].flatMap { Int($0) } ?? 0)
            let limit = query["Limit"].flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil } ?? 100
            let typed = entry.hits.filter { !entry.soft.contains($0) }, soft = entry.hits.filter { entry.soft.contains($0) }
            if start > 0 {
                try await fill(query, entry, wanted: start + limit)
                let all = typed + entry.others + (entry.done ? soft : [])
                let count = entry.hits.count + entry.others.count
                return EmbyItemPage(items: try await byIds(query, Array(all.dropFirst(start).prefix(limit))),
                                    totalRecordCount: entry.done ? count : max(count, start + limit + 1))
            }
            let wanted = Array((typed + soft).prefix(limit))
            async let asked = byIds(query, wanted)
            let theirs = typed.count < limit ? try await api.items(query: query) : nil
            let mine = try await asked
            if entry.plain, mine.count < wanted.count {
                let found = Set(mine.map(Self.id)), gone = wanted.filter { !found.contains($0) }
                entry.hits.removeAll { gone.contains($0) }
                forget(gone)
            }
            let known = Set(entry.hits), rest = (theirs?.items ?? []).filter { !known.contains(Self.id($0)) }
            if let theirs, entry.seen == 0 {
                entry.seen = theirs.items.count
                entry.others = rest.map(Self.id)
                entry.done = entry.seen < limit
            }
            let more = (theirs?.items.count ?? 0) >= limit
            let items = mine.filter { !entry.soft.contains(Self.id($0)) } + rest + (more ? [] : mine.filter { entry.soft.contains(Self.id($0)) })
            return EmbyItemPage(items: Array(items.prefix(limit)), totalRecordCount: max(entry.hits.count + rest.count, theirs?.totalRecordCount ?? 0))
        } catch {
            // The titles are a help; a failure here leaves the server's own answer.
            return nil
        }
    }
}
