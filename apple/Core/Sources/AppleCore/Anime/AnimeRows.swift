import Foundation

// What the index keeps of Emby's items, and how the lists of a library become
// one library. A port of native/animeIndex.js (see AnimeDays.swift): the field
// names are the script's, so a record reads the same on every platform.

/// What the signed-in user has done with a series or a film.
public struct AnimeUserRow: Codable, Sendable, Equatable {
    public var played: Int
    /// Episodes not watched, where the server counts them.
    public var unplayed: Int?
    public var fav: Int
    /// The minute it was last watched, as the server writes it ('2026-12-03T13:05').
    public var last: String
    public init(played: Int = 0, unplayed: Int? = nil, fav: Int = 0, last: String = "") {
        self.played = played; self.unplayed = unplayed; self.fav = fav; self.last = last
    }
}

/// A series or a film: n name, o original title, s sort name, y year, p the
/// day it first aired, r TMDB's rating, dc the minute it entered the library,
/// img and bd the tags of its poster and backdrop, ud the user's state.
public struct AnimeWorkRow: Codable, Sendable, Equatable {
    public var id: String
    public var n: String, o: String, s: String
    public var y: Double
    public var p: String
    public var r: Double
    public var tmdb: String, dc: String, img: String, bd: String
    public var ud: AnimeUserRow?
    /// A series: the day it ended.
    public var e: String?
    /// A film: its length in minutes, its genres, studios and directors.
    public var min: Int?
    public var g: [String]?
    public var studios: [String]?
    public var directors: [String]?
}

public struct AnimeSeasonRow: Codable, Sendable, Equatable {
    public var id: String
    /// The Series item it sits under, and that item's name.
    public var sid: String, sn: String
    /// Its number; -1 without one.
    public var i: Int
    public var p: String, img: String
}

/// An episode as the index counts it. In a record it is the script's list:
/// [number, air day, minute it entered the library, watched, minute last watched, last number it covers].
public struct AnimeEpisodeValue: Codable, Sendable, Equatable {
    /// -1 without a number.
    public var number: Int
    public var aired: String
    public var created: String
    public var played: Bool
    public var lastPlayed: String
    /// The last number of a file that holds several episodes; 0 for one.
    public var end: Int

    public init(number: Int, aired: String = "", created: String = "", played: Bool = false, lastPlayed: String = "", end: Int = 0) {
        self.number = number; self.aired = aired; self.created = created; self.played = played; self.lastPlayed = lastPlayed; self.end = end
    }
    public init(from decoder: any Decoder) throws {
        var list = try decoder.unkeyedContainer()
        number = try list.decode(Int.self); aired = try list.decode(String.self); created = try list.decode(String.self)
        played = try list.decode(Int.self) != 0; lastPlayed = try list.decode(String.self); end = try list.decode(Int.self)
    }
    public func encode(to encoder: any Encoder) throws {
        var list = encoder.unkeyedContainer()
        try list.encode(number); try list.encode(aired); try list.encode(created)
        try list.encode(played ? 1 : 0); try list.encode(lastPlayed); try list.encode(end)
    }
    /// How many episodes the file is.
    var span: Int { end > number ? end - number + 1 : 1 }
}

public struct AnimeEpisodeRow: Codable, Sendable, Equatable {
    public var id: String
    public var sid: String, sn: String
    /// The Season item it sits under, and the season number the episode itself names.
    public var season: String
    public var si: Int
    public var v: AnimeEpisodeValue
}

/// The lists a library is assembled from, in no particular order.
public struct AnimeLists: Codable, Sendable, Equatable {
    public var series: [AnimeWorkRow] = []
    public var seasons: [AnimeSeasonRow] = []
    public var episodes: [AnimeEpisodeRow] = []
    public var movies: [AnimeWorkRow] = []
    /// The TMDB ids of the Series items the library's list does not show.
    public var strayTmdb: [String: String] = [:]
    /// false while the episodes are still being read.
    public var complete = true

    public init(series: [AnimeWorkRow] = [], seasons: [AnimeSeasonRow] = [], episodes: [AnimeEpisodeRow] = [], movies: [AnimeWorkRow] = [],
                strayTmdb: [String: String] = [:], complete: Bool = true) {
        self.series = series; self.seasons = seasons; self.episodes = episodes; self.movies = movies; self.strayTmdb = strayTmdb; self.complete = complete
    }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        series = try values.decodeIfPresent([AnimeWorkRow].self, forKey: .series) ?? []
        seasons = try values.decodeIfPresent([AnimeSeasonRow].self, forKey: .seasons) ?? []
        episodes = try values.decodeIfPresent([AnimeEpisodeRow].self, forKey: .episodes) ?? []
        movies = try values.decodeIfPresent([AnimeWorkRow].self, forKey: .movies) ?? []
        strayTmdb = try values.decodeIfPresent([String: String].self, forKey: .strayTmdb) ?? [:]
        complete = try values.decodeIfPresent(Bool.self, forKey: .complete) ?? true
    }
}

/// From Emby's items to the rows kept of them.
public enum AnimeRows {
    private static func truthy(_ value: JSONValue) -> Bool {
        switch value {
        case .null: false
        case .bool(let flag): flag
        case .number(let number): number != 0 && !number.isNaN
        case .string(let text): !text.isEmpty
        case .array, .object: true
        }
    }
    private static func whole(_ value: JSONValue) -> Int? {
        guard let number = value.number, number == number.rounded(), abs(number) < 1e15 else { return nil }
        return Int(number)
    }
    /// String(value || '')
    private static func name(_ value: JSONValue) -> String {
        switch value {
        case .string(let text): text
        case .number(let number) where number != 0: AnimeText.string(number)
        case .bool(true): "true"
        default: ""
        }
    }
    /// String(value)
    static func id(_ value: JSONValue) -> String {
        switch value {
        case .string(let text): text
        case .number(let number): AnimeText.string(number)
        case .bool(let flag): flag ? "true" : "false"
        default: "undefined"
        }
    }
    private static func number(_ value: JSONValue) -> Double {
        switch value {
        case .number(let number): number.isNaN ? 0 : number
        case .string(let text): { $0.isNaN ? 0 : $0 }(AnimeText.number(text))
        case .bool(true): 1
        default: 0
        }
    }
    /// The work's TMDB id, the bridge to the backend's anime details.
    static func tmdb(_ item: JSONValue) -> String {
        let providers = item["ProviderIds"]
        return name(truthy(providers["Tmdb"]) ? providers["Tmdb"] : providers["tmdb"])
    }
    /// What an item's UserData says of the user and a series or film.
    public static func user(_ data: JSONValue) -> AnimeUserRow? {
        guard data.object != nil else { return nil }
        return AnimeUserRow(played: truthy(data["Played"]) ? 1 : 0, unplayed: whole(data["UnplayedItemCount"]), fav: truthy(data["IsFavorite"]) ? 1 : 0,
                            last: AnimeDays.minute(data["LastPlayedDate"].string))
    }
    private static func work(_ item: JSONValue) -> AnimeWorkRow {
        return AnimeWorkRow(id: id(item["Id"]), n: name(item["Name"]), o: name(item["OriginalTitle"]), s: name(item["SortName"]), y: number(item["ProductionYear"]),
                            p: AnimeDays.day(item["PremiereDate"].string), r: number(item["CommunityRating"]),
                            tmdb: tmdb(item), dc: AnimeDays.minute(item["DateCreated"].string),
                            img: name(item["ImageTags"]["Primary"]), bd: name(item["BackdropImageTags"].array?.first ?? .null), ud: user(item["UserData"]))
    }

    public static func series(_ item: JSONValue) -> AnimeWorkRow {
        var row = work(item)
        row.e = AnimeDays.day(item["EndDate"].string)
        return row
    }
    public static func movie(_ item: JSONValue) -> AnimeWorkRow {
        var row = work(item)
        row.min = Int(AnimeDays.round(number(item["RunTimeTicks"]) / 6e8))
        row.g = (item["Genres"].array ?? []).compactMap(\.string)
        row.studios = (item["Studios"].array ?? []).map { name($0["Name"]) }.filter { !$0.isEmpty }
        row.directors = (item["People"].array ?? []).filter { $0["Type"].string == "Director" }.map { name($0["Name"]) }.filter { !$0.isEmpty }
        return row
    }
    public static func season(_ item: JSONValue) -> AnimeSeasonRow {
        AnimeSeasonRow(id: id(item["Id"]), sid: name(item["SeriesId"]), sn: name(item["SeriesName"]), i: whole(item["IndexNumber"]) ?? -1,
                       p: AnimeDays.day(item["PremiereDate"].string), img: name(item["ImageTags"]["Primary"]))
    }
    /// Whether an episode's item says it was watched, and the minute it last was.
    public static func watched(_ item: JSONValue) -> (played: Bool, last: String) {
        (truthy(item["UserData"]["Played"]), AnimeDays.minute(item["UserData"]["LastPlayedDate"].string))
    }
    public static func episode(_ item: JSONValue) -> AnimeEpisodeRow {
        let data = item["UserData"]
        return AnimeEpisodeRow(id: id(item["Id"]), sid: name(item["SeriesId"]), sn: name(item["SeriesName"]), season: name(item["SeasonId"]), si: whole(item["ParentIndexNumber"]) ?? -1,
                               v: AnimeEpisodeValue(number: whole(item["IndexNumber"]) ?? -1, aired: AnimeDays.day(item["PremiereDate"].string), created: AnimeDays.minute(item["DateCreated"].string),
                                                    played: truthy(data["Played"]), lastPlayed: AnimeDays.minute(data["LastPlayedDate"].string), end: whole(item["IndexNumberEnd"]) ?? 0))
    }
}

/// The library as the wall uses it.
public struct AnimeLibrary: Sendable, Equatable {
    public struct Season: Sendable, Equatable {
        public var i: Int
        public var id: String, p: String, img: String
        /// Those without a number first, then by number.
        public var eps: [AnimeEpisodeValue]
    }
    public struct Series: Sendable, Equatable {
        public var row: AnimeWorkRow
        public var seasons: [Season]
    }
    public var id: String, name: String
    /// Emby's collection type: 'tvshows' or 'movies'.
    public var type: String
    public var complete = true
    /// The listed series each unlisted Series item was filed under.
    public var hidden: [String: String] = [:]
    /// Episodes that belong to no listed series.
    public var unfiled = 0
    public var series: [Series] = []
    public var movies: [AnimeWorkRow] = []

    public var isSeries: Bool { type == "tvshows" }

    /// One show can be several Series items on the server (one for each
    /// folder). The library's list shows one of them, while seasons and
    /// episodes keep the id of the item they sit under. These are the ids the
    /// list does not show; their TMDB ids are then asked for, to find the
    /// listed item each belongs to.
    public static func strays(_ lists: AnimeLists) -> [String] {
        let listed = Set(lists.series.map(\.id))
        var out = Set<String>()
        for row in lists.seasons where !row.sid.isEmpty && !listed.contains(row.sid) { out.insert(row.sid) }
        for row in lists.episodes where !row.sid.isEmpty && !listed.contains(row.sid) { out.insert(row.sid) }
        return out.sorted(by: AnimeText.before)
    }

    /// Every listed series with its seasons, the seasons of its other Series
    /// items filed under it (by TMDB id, then by name), seasons of one number
    /// merged, and an episode that is in two folders counted once: watched if
    /// either was, in the library since the earlier one. Rows are taken in
    /// the order of their ids, so the result does not depend on the order the
    /// server answered in.
    ///
    /// complete: false while the episodes are still being read (the first
    /// time a library is opened): seasons are then kept without their
    /// episodes, and what is counted from episodes is left out further on.
    public init(id: String, name: String, type: String, lists: AnimeLists) {
        self.id = id; self.name = name; self.type = type
        func ordered<Row>(_ rows: [Row], _ id: (Row) -> String) -> [Row] {
            rows.enumerated().sorted { a, b in
                let order = AnimeText.order(id(a.element), id(b.element))
                return order != 0 ? order < 0 : a.offset < b.offset
            }.map(\.element)
        }
        guard type == "tvshows" else {
            movies = ordered(lists.movies, \.id)
            return
        }
        complete = lists.complete
        let listed = ordered(lists.series, \.id), known = Set(listed.map(\.id))
        var byTmdb: [String: String] = [:], byName: [AnimeTextKey: String] = [:], hidden: [String: String] = [:]
        for row in listed {
            if !row.tmdb.isEmpty, byTmdb[row.tmdb] == nil { byTmdb[row.tmdb] = row.id }
            if !row.n.isEmpty, byName[AnimeTextKey(row.n)] == nil { byName[AnimeTextKey(row.n)] = row.id }
        }
        func home(_ sid: String, _ name: String) -> String {
            if known.contains(sid) { return sid }
            if let found = hidden[sid] { return found }
            let found = byTmdb[lists.strayTmdb[sid] ?? ""] ?? byName[AnimeTextKey(name)] ?? ""
            if !found.isEmpty { hidden[sid] = found }
            return found
        }
        struct Merged { var i: Int; var id = "", p = "", img = ""; var eps: [Int: AnimeEpisodeValue] = [:]; var loose: [AnimeEpisodeValue] = [] }
        var shows: [String: [Int: Merged]] = [:], seasonRows: [String: AnimeSeasonRow] = [:], seasonOrder: [String] = []
        for row in ordered(lists.seasons, \.id) {
            if seasonRows[row.id] == nil { seasonOrder.append(row.id) }
            seasonRows[row.id] = row
        }
        for key in seasonOrder {
            guard let row = seasonRows[key] else { continue }
            let sid = home(row.sid, row.sn)
            guard !sid.isEmpty else { continue }
            var season = shows[sid]?[row.i] ?? Merged(i: row.i)
            if season.id.isEmpty || (season.img.isEmpty && !row.img.isEmpty) { season.id = row.id; season.img = row.img }
            if !row.p.isEmpty, season.p.isEmpty || AnimeText.before(row.p, season.p) { season.p = row.p }
            shows[sid, default: [:]][row.i] = season
        }
        var unfiled = 0
        for row in ordered(lists.episodes, \.id) {
            let under = seasonRows[row.season]
            var sid = under.map { home($0.sid, $0.sn) } ?? ""
            if sid.isEmpty { sid = home(row.sid, row.sn) }
            guard !sid.isEmpty else { unfiled += 1; continue }
            let number = under?.i ?? row.si, one = row.v
            var season = shows[sid]?[number] ?? Merged(i: number)
            if one.number < 0 {
                season.loose.append(one)
            } else if var had = season.eps[one.number] {
                had.played = had.played || one.played
                if AnimeText.before(had.lastPlayed, one.lastPlayed) { had.lastPlayed = one.lastPlayed }
                if !one.created.isEmpty, had.created.isEmpty || AnimeText.before(one.created, had.created) { had.created = one.created }
                if !one.aired.isEmpty, had.aired.isEmpty || AnimeText.before(one.aired, had.aired) { had.aired = one.aired }
                if one.end > had.end { had.end = one.end }
                season.eps[one.number] = had
            } else {
                season.eps[one.number] = one
            }
            shows[sid, default: [:]][number] = season
        }
        self.hidden = hidden
        self.unfiled = unfiled
        let complete = complete
        series = listed.map { row in
            Series(row: row, seasons: (shows[row.id] ?? [:]).values.sorted { $0.i < $1.i }
                .map { Season(i: $0.i, id: $0.id, p: $0.p, img: $0.img, eps: $0.loose + $0.eps.values.sorted { $0.number < $1.number }) }
                .filter { !$0.eps.isEmpty || !complete })
        }
    }
}
