import CryptoKit
import Foundation

// What can be asked of a library that the server lists: its orders, its
// filters, and what of that is kept. The Android television edition asks the
// same (core/Library.kt).

/// Order of a library's wall. Emby and Jellyfin accept the same sort fields; ties fall back to the name.
public enum LibrarySort: String, CaseIterable, Sendable {
    case name, recent, release, rating, played, length
    public var title: String {
        switch self {
        case .name: "名称"
        case .recent: "最近添加"
        case .release: "发行时间"
        case .rating: "评分"
        case .played: "最近观看"
        case .length: "时长"
        }
    }
    var sortBy: String {
        switch self {
        case .name: "SortName"
        case .recent: "DateCreated,SortName"
        case .release: "PremiereDate,ProductionYear,SortName"
        case .rating: "CommunityRating,SortName"
        case .played: "DatePlayed,SortName"
        case .length: "Runtime,SortName"
        }
    }
    /// Its own way.
    public var descending: Bool { self != .name }
    /// The orders that say something about a library's works: recordings have no score, and a series no length.
    public static func of(_ library: JSONValue) -> [LibrarySort] {
        switch library["CollectionType"].string {
        case "homevideos", "photos": allCases.filter { $0 != .rating }
        case "tvshows": allCases.filter { $0 != .length }
        case "boxsets", "playlists", "music", "books", "audiobooks", "games": [.name, .recent, .release, .rating]
        default: allCases
        }
    }
}

/// What the viewer has asked a library for. `filters`: 「state.unseen」「year.2024」「genre.动作」, a group's key before the dot.
public struct LibraryQuery: Sendable, Equatable {
    public var sort: LibrarySort, direction: SortDirection, filters: Set<String>, search: String
    public init(sort: LibrarySort = .name, direction: SortDirection = .own, filters: Set<String> = [], search: String = "") {
        self.sort = sort; self.direction = direction; self.filters = filters; self.search = search
    }
    /// The way in force.
    public var way: SortDirection { direction.inForce(descending: sort.descending) }
    /// Another year or genre joins the ones chosen; of the three states of watching only one holds at a time.
    public func toggled(_ id: String) -> LibraryQuery {
        var next = self
        if filters.contains(id) { next.filters.remove(id); return next }
        if LibraryFilters.watching.contains(id) { next.filters.subtract(LibraryFilters.watching) }
        next.filters.insert(id)
        return next
    }
}

/// The filters of a library, as the server is asked for them. A group is any of its choices, and all groups hold together.
public enum LibraryFilters {
    public static let state = "state", year = "year", genre = "genre"
    public enum State: String, CaseIterable, Sendable {
        case unseen = "state.unseen", part = "state.part", done = "state.done", favorite = "state.fav"
        public var title: String {
            switch self { case .unseen: "没看过"; case .part: "在看"; case .done: "看过"; case .favorite: "收藏" }
        }
        /// ItemFilter of both servers.
        var filter: String {
            switch self { case .unseen: "IsUnplayed"; case .part: "IsResumable"; case .done: "IsPlayed"; case .favorite: "IsFavorite" }
        }
    }
    public static let watching: Set<String> = [State.unseen.rawValue, State.part.rawValue, State.done.rawValue]
    /// What a mark can move in or out of the list.
    public static func marks(_ query: LibraryQuery) -> Bool { query.sort == .played || query.filters.contains { $0.hasPrefix(state + ".") } }

    static func values(_ filters: Set<String>, _ group: String) -> [String] {
        filters.filter { $0.hasPrefix(group + ".") }.map { String($0.dropFirst(group.count + 1)) }.sorted()
    }
    /// The request's fields. `years`: the years the library has, for a choice that stands for several.
    public static func parameters(_ filters: Set<String>, years: [Int] = []) -> [String: String] {
        var asked: [String: String] = [:]
        let states = State.allCases.filter { filters.contains($0.rawValue) }
        if !states.isEmpty { asked["Filters"] = states.map(\.filter).joined(separator: ",") }
        let wanted = Set(values(filters, year).flatMap { value -> [Int] in
            guard let span = span(value) else { return [] }
            let held = years.filter(span.contains)
            return held.isEmpty ? Array(span.prefix(100)) : held
        }).sorted(by: >)
        if !wanted.isEmpty { asked["Years"] = wanted.map(String.init).joined(separator: ",") }
        let genres = values(filters, genre)
        if !genres.isEmpty { asked["Genres"] = genres.joined(separator: "|") }
        return asked
    }
    /// 2024, or 2010-2016.
    public static func span(_ value: String) -> ClosedRange<Int>? {
        let ends = value.split(separator: "-", maxSplits: 1).map { Int($0) }
        guard let first = ends.first, let from = first else { return nil }
        let to = ends.count > 1 ? ends[1] ?? from : from
        return from <= to ? from...to : nil
    }
    /// The latest years one by one, the others by decade: a film library has sixty of them.
    public static func years(_ all: [Int]) -> [(value: String, title: String)] {
        let known = Set(all.filter { (1870...2200).contains($0) }).sorted(by: >)
        func one(_ year: Int) -> (value: String, title: String) { (String(year), String(year)) }
        if known.count <= 12 { return known.map(one) }
        var decades: [(key: Int, years: [Int])] = []
        for year in known.dropFirst(8) {
            let key = max(year / 10, known[8] / 10 - 4)
            if decades.last?.key == key { decades[decades.count - 1].years.append(year) } else { decades.append((key, [year])) }
        }
        return known.prefix(8).map(one) + decades.map { $0.years.count == 1 ? one($0.years[0]) : ("\($0.years.last!)-\($0.years[0])", "\($0.years.last!)–\($0.years[0])") }
    }
}

/// What a library has to filter by. A number that could not be read is missing from `counts`, and its choice is offered all the same.
public struct LibraryOffers: Sendable, Equatable {
    public var total: Int?, counts: [LibraryFilters.State: Int], years: [Int], genres: [String]
    /// The lists that could not be read, by their groups.
    public var unread: Set<String>
    /// Nothing to filter by at all: a folder of nothing but folders.
    public var nothing: Bool
    public init(total: Int? = nil, counts: [LibraryFilters.State: Int] = [:], years: [Int] = [], genres: [String] = [], unread: Set<String> = [], nothing: Bool = false) {
        self.total = total; self.counts = counts; self.years = years; self.genres = genres; self.unread = unread; self.nothing = nothing
    }
    /// What could not be read this time stays as it was `before`.
    public func over(_ before: LibraryOffers?) -> LibraryOffers {
        guard let before else { return self }
        return LibraryOffers(total: total ?? before.total, counts: before.counts.merging(counts) { $1 }, years: unread.contains(LibraryFilters.year) ? before.years : years,
                             genres: unread.contains(LibraryFilters.genre) ? before.genres : genres, nothing: nothing)
    }
    public struct Option: Sendable, Equatable { public let id: String, title: String, count: Int?, selected: Bool }
    public struct Group: Sendable, Equatable { public let id: String, title: String, options: [Option] }
    /// The groups of the rail; what no work has is left out, unless it is chosen.
    public func groups(_ query: LibraryQuery) -> [Group] {
        guard !nothing else { return [] }
        func option(_ id: String, _ title: String, _ count: Int? = nil) -> Option {
            // The numbers are those of the whole library: beside another choice they would say something else.
            Option(id: id, title: title, count: query.search.isEmpty && query.filters.subtracting([id]).isEmpty ? count : nil, selected: query.filters.contains(id))
        }
        return [Group(id: LibraryFilters.state, title: "我的状态", options: LibraryFilters.State.allCases.filter { counts[$0] != 0 || query.filters.contains($0.rawValue) }.map { option($0.rawValue, $0.title, counts[$0]) }),
                Group(id: LibraryFilters.year, title: "年份", options: LibraryFilters.years(years).map { option(LibraryFilters.year + "." + $0.value, $0.title) }),
                Group(id: LibraryFilters.genre, title: "类型", options: genres.map { option(LibraryFilters.genre + "." + $0, $0) })].filter { !$0.options.isEmpty }
    }
    /// The conditions in force, for the line above the cards.
    public func chosen(_ query: LibraryQuery) -> [Option] {
        let named = groups(query).flatMap(\.options).filter(\.selected)
        // A choice made on a card may be one that the rail does not list.
        let others = query.filters.filter { id in !named.contains { $0.id == id } }.sorted()
        return named + others.map { id in Option(id: id, title: id.split(separator: ".", maxSplits: 1).last.map(String.init) ?? id, count: nil, selected: true) }
    }
}

/// A shortcut above the wall: filters and an order, or a work picked at random.
public struct LibraryPreset: Sendable, Equatable {
    public static let random = "random"
    public let id: String, title: String, filters: Set<String>, sort: LibrarySort
    public func isOn(_ query: LibraryQuery) -> Bool {
        id != Self.random && query.search.isEmpty && query.filters == filters && query.sort == sort && query.direction == .own
    }
    public static func of(_ offers: LibraryOffers, sorts: [LibrarySort], size: Int) -> [LibraryPreset] {
        var list: [LibraryPreset] = []
        if (offers.counts[.part] ?? 0) > 0, sorts.contains(.played) { list.append(.init(id: "part", title: "接着看", filters: [LibraryFilters.State.part.rawValue], sort: .played)) }
        if let unseen = offers.counts[.unseen], unseen > 0, unseen != offers.total { list.append(.init(id: "unseen", title: "没看过的", filters: [LibraryFilters.State.unseen.rawValue], sort: .recent)) }
        list.append(.init(id: "recent", title: "最近添加", filters: [], sort: .recent))
        if size > 1 { list.append(.init(id: random, title: "随机一部", filters: [], sort: .name)) }
        return list
    }
}

/// How the works are drawn. The shape of the cards follows the pictures unless the viewer chose one.
public enum LibraryLook: String, CaseIterable, Sendable {
    case posters, wide, list
    public var title: String { switch self { case .posters: "海报"; case .wide: "宽图"; case .list: "列表" } }
    /// By the pictures of the first works; where they have none, by what they are.
    public static func fitting(_ library: JSONValue, _ items: [JSONValue]) -> LibraryLook {
        let shapes = items.compactMap(LibraryArt.shape)
        let wide = shapes.isEmpty
            ? ["homevideos", "musicvideos"].contains(library["CollectionType"].string ?? "") || items.filter { LibraryArt.filmed.contains($0["Type"].string ?? "") }.count * 2 > items.count
            : shapes.filter { $0 > LibraryArt.wide }.count * 2 > shapes.count
        return wide ? .wide : .posters
    }
}

/// Which of an item's pictures a card of a library shows.
public enum LibraryArt {
    /// Wider than this in proportion to its height is no poster any more.
    public static let wide = 1.2
    /// What somebody filmed: its own picture is a frame of it.
    public static let filmed: Set<String> = ["Video", "MusicVideo", "Episode"]
    public struct Picture: Sendable, Equatable {
        public let itemID: String, type: String, tag: String
        /// It has another shape than the card and is shown in full rather than cut to fit.
        public var whole = false
    }
    private static func words(_ value: JSONValue) -> String? { value.string.flatMap { $0.isEmpty ? nil : $0 } }
    private static func own(_ item: JSONValue, _ type: String) -> Picture? {
        guard let id = words(item["Id"]), let tag = words(item["ImageTags"][type]) else { return nil }
        return Picture(itemID: id, type: type, tag: tag)
    }
    private static func of(_ item: JSONValue, _ owner: String, _ tag: String, _ type: String) -> Picture? {
        guard let id = words(item[owner]), let tag = words(item[tag]) ?? item[tag + "s"].array?.compactMap(words).first else { return nil }
        return Picture(itemID: id, type: type, tag: tag)
    }
    private static func backdrop(_ item: JSONValue) -> Picture? {
        if let id = words(item["Id"]), let tag = item["BackdropImageTags"].array?.compactMap(words).first { return Picture(itemID: id, type: "Backdrop", tag: tag) }
        return of(item, "ParentBackdropItemId", "ParentBackdropImageTag", "Backdrop")
    }
    /// The server may name the picture of another item for one without its own.
    private static func primary(_ item: JSONValue) -> Picture? {
        own(item, "Primary") ?? of(item, "PrimaryImageItemId", "PrimaryImageTag", "Primary") ?? of(item, "SeriesId", "SeriesPrimaryImageTag", "Primary") ?? of(item, "ParentPrimaryImageItemId", "ParentPrimaryImageTag", "Primary")
    }
    /// Width by height of the item's own picture, as far as the server says it.
    public static func shape(_ item: JSONValue) -> Double? {
        guard let ratio = item["PrimaryImageAspectRatio"].number, (0.05...20).contains(ratio), own(item, "Primary") != nil else { return nil }
        return ratio
    }
    /// nil when the server has no picture of any kind.
    public static func choose(_ item: JSONValue, wide: Bool) -> Picture? {
        let primary = primary(item), thumb = own(item, "Thumb") ?? of(item, "ParentThumbItemId", "ParentThumbImageTag", "Thumb"), shape = shape(item)
        // Without a word about its shape a recording's picture is taken for a frame, that of anything else for a poster.
        let lies = primary != nil && (shape.map { $0 > Self.wide } ?? (filmed.contains(item["Type"].string ?? "") && own(item, "Primary") != nil))
        func whole(_ picture: Picture?, _ on: Bool) -> Picture? { picture.map { Picture(itemID: $0.itemID, type: $0.type, tag: $0.tag, whole: on) } }
        if wide { return (lies ? primary : nil) ?? thumb ?? backdrop(item) ?? whole(primary, true) }
        return whole(primary, lies) ?? backdrop(item) ?? thumb
    }
}

/// A list that is all on the device, asked as the server would be. The order is the one every client keeps (SortDirection).
public enum LibraryLocal {
    public static func has(_ item: JSONValue, _ state: LibraryFilters.State) -> Bool {
        let data = item["UserData"], played = data["Played"].bool == true
        switch state {
        case .unseen: return !played
        case .part: return !played && (data["PlaybackPositionTicks"].number ?? 0) > 0
        case .done: return played
        case .favorite: return data["IsFavorite"].bool == true
        }
    }
    private static func stamp(_ value: JSONValue) -> Double? { let time = EmbyHomeData.stamp(value.string); return time == 0 ? nil : time }
    private static func value(_ item: JSONValue, _ sort: LibrarySort) -> Double? {
        let value: Double? = switch sort {
        case .name: nil
        case .rating: item["CommunityRating"].number
        case .length: item["RunTimeTicks"].number
        case .recent: stamp(item["DateCreated"])
        case .played: stamp(item["UserData"]["LastPlayedDate"])
        case .release: stamp(item["PremiereDate"]) ?? item["ProductionYear"].number.flatMap { stamp(.string(String(format: "%04d-01-01T00:00:00Z", Int(min(9999, max(0, $0)))))) }
        }
        return value == 0 ? nil : value
    }
    public static func select(_ items: [JSONValue], _ query: LibraryQuery) -> [JSONValue] {
        let states = LibraryFilters.State.allCases.filter { query.filters.contains($0.rawValue) }
        let years = LibraryFilters.values(query.filters, LibraryFilters.year).compactMap(LibraryFilters.span), genres = Set(LibraryFilters.values(query.filters, LibraryFilters.genre))
        let left = items.filter { item in
            states.allSatisfy { has(item, $0) }
                && (years.isEmpty || item["ProductionYear"].number.map { year in years.contains { $0.contains(Int(year)) } } == true)
                && (genres.isEmpty || item["Genres"].array?.contains { genres.contains($0.string ?? "") } == true)
                && (query.search.isEmpty || (item["Name"].string ?? "").localizedCaseInsensitiveContains(query.search))
        }
        struct Row { let item: JSONValue, name: String, id: String, value: Double? }
        let locale = Locale(identifier: "zh_CN"), down = query.way == .descending
        let rows = left.map { Row(item: $0, name: $0["SortName"].string ?? $0["Name"].string ?? "", id: $0["Id"].string ?? "", value: value($0, query.sort)) }
        return rows.sorted { a, b in
            let names = a.name.compare(b.name, options: [], range: nil, locale: locale)
            if query.sort == .name { if names != .orderedSame { return (names == .orderedAscending) != down } }
            else if a.value != b.value {
                // Without the value last, both ways.
                guard let one = a.value else { return false }
                guard let other = b.value else { return true }
                return (one < other) != down
            }
            return names == .orderedSame ? a.id < b.id : names == .orderedAscending
        }.map(\.item)
    }
    public static func offers(_ items: [JSONValue]) -> LibraryOffers {
        var genres: [String: Int] = [:]
        for name in items.flatMap({ $0["Genres"].array ?? [] }).compactMap(\.string) where !name.isEmpty { genres[name, default: 0] += 1 }
        return LibraryOffers(total: items.count, counts: Dictionary(uniqueKeysWithValues: LibraryFilters.State.allCases.map { state in (state, items.filter { has($0, state) }.count) }),
                             years: items.compactMap { $0["ProductionYear"].number.map { Int($0) } }, genres: genres.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key))
    }
}

/// What was chosen for one library's wall: the order, the way it runs, how the works are drawn, how tags go together. Empty is the wall's own.
public struct WallChoice: Codable, Sendable, Equatable {
    public var sort = "", direction = SortDirection.own.rawValue, look = "", tags = ""
    public init(sort: String = "", direction: SortDirection = .own, look: String = "", tags: String = "") { self.sort = sort; self.direction = direction.rawValue; self.look = look; self.tags = tags }
    public var way: SortDirection { SortDirection(rawValue: direction) ?? .own }
}

/// The choices of every library, the latest first. A key begins with its server, which is not named in it.
public struct WallChoices: Codable, Sendable, Equatable {
    private struct Row: Codable, Sendable, Equatable { let key: String; var choice: WallChoice }
    private static let most = 100
    private var rows: [Row] = []
    public init() {}
    public init(data: Data?) { self = data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self() }
    public var data: Data? { try? JSONEncoder().encode(self) }
    public subscript(key: String) -> WallChoice {
        get { rows.first { $0.key == key }?.choice ?? WallChoice() }
        set {
            rows.removeAll { $0.key == key }
            if newValue != WallChoice() { rows.insert(Row(key: key, choice: newValue), at: 0) }
            rows = Array(rows.prefix(Self.most))
        }
    }
    /// A server that was taken off the list takes its choices along: only those of these addresses stay.
    public mutating func retain(_ addresses: [String]) {
        let known = Set(addresses.map(Self.server))
        rows.removeAll { !known.contains(String($0.key.prefix { $0 != "." })) }
    }
    /// `wall`: a library has other orders on the anime wall than on the ordinary one.
    public static func key(server: String, wall: String, library: String) -> String { Self.server(server) + "." + wall + "." + library }
    private static func server(_ address: String) -> String { SHA256.hash(data: Data(address.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
}
