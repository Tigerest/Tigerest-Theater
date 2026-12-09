import Foundation

/// The request the anime index reads a library with: one page of the user's
/// items, decoded into the fields named by `Entry`.
public protocol AnimeLibraryAPI: Sendable {
    func entries<Entry: Decodable & Sendable>(_ type: Entry.Type, query: [String: String]) async throws -> EmbyEntryPage<Entry>
}
extension EmbyClient: AnimeLibraryAPI {}

/// The two kinds of library the anime wall shows.
public enum AnimeLibraryKind: String, Codable, Sendable {
    case series, movies
    /// From a library's CollectionType; nil for the kinds the wall leaves to the plain list.
    public init?(collectionType: String?) {
        switch collectionType {
        case "tvshows": self = .series
        case "movies": self = .movies
        default: return nil
        }
    }
    var itemType: String { self == .series ? "Series" : "Movie" }
}

/// What the signed-in user has done with a series or a film.
public struct AnimeUserState: Codable, Sendable, Equatable {
    public var played: Bool
    /// Episodes of a series not watched yet, by the server's count.
    public var unplayed: Int?
    public var favorite: Bool
    /// Dates are kept as the server wrote them; see AnimeWork.premiere.
    public var lastPlayed: String?
    public var positionTicks: Double?
    public init(played: Bool = false, unplayed: Int? = nil, favorite: Bool = false, lastPlayed: String? = nil, positionTicks: Double? = nil) {
        self.played = played; self.unplayed = unplayed; self.favorite = favorite; self.lastPlayed = lastPlayed; self.positionTicks = positionTicks
    }
}

/// A series or a film as the index keeps it. The overview and the cast stay
/// on the server and are read for the card in focus.
public struct AnimeWork: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var originalTitle: String?
    public var sortName: String?
    public var year: Int?
    /// Dates are the server's own text. Emby writes an air date as midnight
    /// UTC for some items and as the server's local midnight for others; the
    /// index turns them into days, the reader does not.
    public var premiere: String?
    public var end: String?
    /// TMDB's rating, as Emby holds it.
    public var rating: Double?
    public var tmdb: String?
    public var created: String?
    /// Image tags, for a poster URL the server can cache.
    public var poster: String?
    public var backdrop: String?
    /// Films only: Emby's own studios and directors, for a film the backend has no anime details for.
    public var studios: [String]?
    public var directors: [String]?
    public var runTimeTicks: Double?
    /// nil when the read did not ask for the user's state.
    public var state: AnimeUserState?
}

public struct AnimeWorkState: Codable, Sendable, Equatable {
    public var id: String
    public var state: AnimeUserState
}

public struct AnimeSeason: Codable, Sendable, Equatable {
    public var id: String
    /// The series entry the season hangs under. One series can be several
    /// entries on the server, and only one of them is in the library's list.
    public var seriesID: String?
    public var number: Int?
    public var premiere: String?
    public var year: Int?
    public var poster: String?
}

public struct AnimeEpisode: Codable, Sendable, Equatable {
    public var id: String
    public var seriesID: String?
    public var seasonID: String?
    public var seriesName: String?
    public var season: Int?
    public var number: Int?
    /// The last episode of a file that holds several.
    public var numberEnd: Int?
    public var premiere: String?
    public var created: String?
    /// nil when the read did not ask for the user's state.
    public var played: Bool?
    public var lastPlayed: String?
}

/// A series entry that is not in the library's list, with what places it under one that is.
public struct AnimeSeriesIdentity: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var tmdb: String?
}

/// Everything one read returned, and the server's clock when it began.
public struct AnimeRead<Entry: Sendable>: Sendable {
    public let items: [Entry]
    public let date: Date?
}

/// Which episodes of a library to read.
public enum AnimeEpisodeScope: Sendable, Equatable {
    /// All of them, with the user's state: the first read, and again every 30 days.
    case all
    /// Those added or changed since a check.
    case changed(since: Date)
    /// Those first aired on or after a date: enough to tell what is airing now.
    case aired(since: Date)
    /// Those the signed-in user has watched.
    case played
}

/// The Emby requests the anime index is built from. Each read asks for
/// thousands of items a page and keeps a handful of fields of each, so a
/// library of fifteen thousand episodes is a few requests of about a megabyte.
///
/// The reader only reads. Which entries are one series, what a season's
/// quarter is and who is following what are the index's rules, ported from
/// native/animeIndex.js.
public struct AnimeLibraryReader: Sendable {
    /// Items asked for in one request.
    public static let page = 2000
    /// Ids named in one request for the series entries a library's list leaves out.
    public static let idBatch = 40
    /// A read of changes asks from a little before the last check.
    public static let overlap: TimeInterval = 10 * 60
    // A list longer than this is not a library the index can hold.
    static let pageLimit = 500

    static let workFields = "OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated"
    // Emby 4.8 gives the date of the last play only when it is asked for by name.
    static let stateField = "UserDataLastPlayedDate"

    private let api: any AnimeLibraryAPI
    public init(api: any AnimeLibraryAPI) { self.api = api }

    // MARK: Reads

    /// The series or films of a library. `changedSince` is the last check; the
    /// request asks from ten minutes before it.
    public func works(library: String, kind: AnimeLibraryKind, userState: Bool = true, changedSince: Date? = nil) async throws -> AnimeRead<AnimeWork> {
        var query = try Self.list(library, type: kind.itemType, changedSince: changedSince)
        query["Fields"] = Self.workFields + (kind == .movies ? ",Studios,People,RunTimeTicks" : "") + (userState ? "," + Self.stateField : "")
        query["EnableUserData"] = userState ? "true" : "false"
        query["ImageTypeLimit"] = "1"; query["EnableImageTypes"] = "Primary,Backdrop"
        return try await all(RawItem.self, query) { $0.work(userState: userState) }
    }

    /// The user's state for every series or film of a library, without anything else of them.
    public func workStates(library: String, kind: AnimeLibraryKind) async throws -> AnimeRead<AnimeWorkState> {
        var query = try Self.list(library, type: kind.itemType)
        query["Fields"] = Self.stateField; query["EnableUserData"] = "true"; query["EnableImages"] = "false"
        return try await all(RawItem.self, query) { item in item.validID.map { AnimeWorkState(id: $0, state: item.state) } }
    }

    public func seasons(library: String, changedSince: Date? = nil) async throws -> AnimeRead<AnimeSeason> {
        var query = try Self.list(library, type: "Season", changedSince: changedSince)
        query["Fields"] = "PremiereDate,ProductionYear"; query["EnableUserData"] = "false"
        query["ImageTypeLimit"] = "1"; query["EnableImageTypes"] = "Primary"
        return try await all(RawItem.self, query) { $0.season }
    }

    public func episodes(library: String, _ scope: AnimeEpisodeScope = .all) async throws -> AnimeRead<AnimeEpisode> {
        var query = try Self.list(library, type: "Episode")
        query["Fields"] = "PremiereDate,DateCreated," + Self.stateField
        query["EnableUserData"] = "true"; query["EnableImages"] = "false"
        switch scope {
        case .all: break
        case .changed(let since): query["MinDateLastSaved"] = Self.stamp(since.addingTimeInterval(-Self.overlap))
        case .aired(let since): query["MinPremiereDate"] = Self.stamp(since)
        // IsMissing is left out on purpose: an item query ignores it.
        case .played: query["IsPlayed"] = "true"
        }
        return try await all(RawItem.self, query) { $0.episode }
    }

    /// The series entries with these ids, wherever they are: the entries a
    /// library's list leaves out when one series is spread over several
    /// folders. Ids that cannot be sent are left out.
    public func seriesIdentities(ids: [String]) async throws -> [AnimeSeriesIdentity] {
        var seen = Set<String>(), found: [AnimeSeriesIdentity] = []
        let wanted = ids.compactMap { try? EmbyClient.identifier($0) }.filter { seen.insert($0).inserted }
        for start in stride(from: 0, to: wanted.count, by: Self.idBatch) {
            let batch = wanted[start..<min(start + Self.idBatch, wanted.count)]
            let page = try await api.entries(Loose<RawItem>.self, query: [
                "Ids": batch.joined(separator: ","), "Fields": "ProviderIds", "EnableImages": "false", "EnableUserData": "false",
                "EnableTotalRecordCount": "false", "Limit": String(Self.idBatch)])
            let asked = Set(batch)
            for item in page.items.compactMap(\.value) {
                // Only what was asked for: a server that ignored Ids would answer with its whole list.
                guard let id = item.validID, asked.contains(id) else { continue }
                found.append(AnimeSeriesIdentity(id: id, name: item.Name?.value ?? "", tmdb: item.tmdb))
            }
        }
        return found
    }

    /// How many items of a type the library holds, to check a read of changes against.
    public func count(library: String, type: AnimeItemType, changedSince: Date? = nil) async throws -> Int {
        var query = try Self.list(library, type: type.rawValue)
        if let changedSince { query["MinDateLastSaved"] = Self.stamp(changedSince) }
        query["EnableTotalRecordCount"] = "true"; query["Limit"] = "0"; query["StartIndex"] = "0"
        query["EnableImages"] = "false"; query["EnableUserData"] = "false"
        guard let total = try await api.entries(Loose<RawItem>.self, query: query).totalRecordCount else { throw EmbyClientError.invalidResponse }
        return total
    }

    /// Whether the server answers a request for the items changed since a
    /// date. One that ignores the parameter would answer every check with the
    /// whole list, so nothing can have changed a year after `serverTime`.
    public func asksForChanges(library: String, type: AnimeItemType, serverTime: Date) async throws -> Bool {
        try await count(library: library, type: type, changedSince: serverTime.addingTimeInterval(365 * 24 * 3600)) == 0
    }

    // MARK: Requests

    private static func list(_ library: String, type: String, changedSince: Date? = nil) throws -> [String: String] {
        var query = ["ParentId": try EmbyClient.identifier(library), "Recursive": "true", "IncludeItemTypes": type,
                     "EnableTotalRecordCount": "false", "SortBy": "SortName", "SortOrder": "Ascending"]
        if let changedSince { query["MinDateLastSaved"] = stamp(changedSince.addingTimeInterval(-overlap)) }
        return query
    }

    static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private func all<Raw: Decodable & Sendable, Entry: Sendable>(_ type: Raw.Type, _ query: [String: String],
                                                                 _ entry: (Raw) -> Entry?) async throws -> AnimeRead<Entry> {
        var items: [Entry] = [], date: Date?
        for index in 0..<Self.pageLimit {
            var request = query
            request["StartIndex"] = String(index * Self.page); request["Limit"] = String(Self.page)
            let page = try await api.entries(Loose<Raw>.self, query: request)
            if index == 0 { date = page.date }
            items.append(contentsOf: page.items.compactMap { $0.value.flatMap(entry) })
            if page.items.count < Self.page { return AnimeRead(items: items, date: date) }
        }
        throw EmbyClientError.responseTooLarge
    }
}

/// The item types the index counts.
public enum AnimeItemType: String, Sendable { case series = "Series", movie = "Movie", season = "Season", episode = "Episode" }

// MARK: - What the server sends

/// A value of the expected type, or nothing when the server sent another: one
/// odd item, or one odd field of it, does not lose the page it came in.
struct Loose<Value: Decodable & Sendable>: Decodable, Sendable {
    let value: Value?
    init(from decoder: any Decoder) throws { value = try? decoder.singleValueContainer().decode(Value.self) }
}

private struct RawItem: Decodable, Sendable {
    struct State: Decodable, Sendable {
        let Played: Loose<Bool>?, UnplayedItemCount: Loose<Double>?, IsFavorite: Loose<Bool>?
        let LastPlayedDate: Loose<String>?, PlaybackPositionTicks: Loose<Double>?
    }
    struct Named: Decodable, Sendable { let Name: Loose<String>?, `Type`: Loose<String>? }

    let Id: Loose<String>?, Name: Loose<String>?, OriginalTitle: Loose<String>?, SortName: Loose<String>?
    let ProductionYear: Loose<Double>?, PremiereDate: Loose<String>?, EndDate: Loose<String>?, DateCreated: Loose<String>?
    let CommunityRating: Loose<Double>?, RunTimeTicks: Loose<Double>?
    let ProviderIds: Loose<[String: Loose<String>]>?, ImageTags: Loose<[String: Loose<String>]>?, BackdropImageTags: Loose<[Loose<String>]>?
    let Studios: Loose<[Loose<Named>]>?, People: Loose<[Loose<Named>]>?
    let SeriesId: Loose<String>?, SeasonId: Loose<String>?, SeriesName: Loose<String>?
    let IndexNumber: Loose<Double>?, IndexNumberEnd: Loose<Double>?, ParentIndexNumber: Loose<Double>?
    let UserData: Loose<State>?

    /// An id that is safe in a URL and a file name; an item without one is left out.
    var validID: String? { try? EmbyClient.identifier(Id?.value) }
    private static func id(_ value: Loose<String>?) -> String? { try? EmbyClient.identifier(value?.value) }
    private static func text(_ value: Loose<String>?) -> String? { value?.value.flatMap { $0.isEmpty ? nil : $0 } }
    private static func int(_ value: Loose<Double>?, _ range: ClosedRange<Double>) -> Int? {
        guard let number = value?.value, number.isFinite, number.rounded() == number, range.contains(number) else { return nil }
        return Int(number)
    }
    private static func number(_ value: Loose<Double>?) -> Double? { value?.value.flatMap { $0.isFinite ? $0 : nil } }

    /// The work's TMDB id, the bridge to the backend's anime details.
    var tmdb: String? {
        guard let ids = ProviderIds?.value, let value = ids.first(where: { $0.key.lowercased() == "tmdb" })?.value.value,
              value.range(of: "^[1-9][0-9]{0,17}$", options: .regularExpression) != nil else { return nil }
        return value
    }
    var state: AnimeUserState {
        let data = UserData?.value
        return AnimeUserState(played: data?.Played?.value == true, unplayed: Self.int(data?.UnplayedItemCount, 0...9_999_999),
                              favorite: data?.IsFavorite?.value == true, lastPlayed: Self.text(data?.LastPlayedDate),
                              positionTicks: Self.number(data?.PlaybackPositionTicks))
    }
    private func names(_ list: Loose<[Loose<Named>]>?, type: String? = nil) -> [String]? {
        list?.value.map { $0.compactMap { entry in
            guard let entry = entry.value, type == nil || entry.Type?.value == type else { return nil }
            return Self.text(entry.Name)
        } }
    }

    func work(userState: Bool) -> AnimeWork? {
        guard let id = validID else { return nil }
        return AnimeWork(id: id, name: Name?.value ?? "", originalTitle: Self.text(OriginalTitle), sortName: Self.text(SortName),
                         year: Self.int(ProductionYear, 1...9999), premiere: Self.text(PremiereDate), end: Self.text(EndDate),
                         rating: Self.number(CommunityRating), tmdb: tmdb, created: Self.text(DateCreated),
                         poster: Self.text(ImageTags?.value?["Primary"]), backdrop: BackdropImageTags?.value?.first.flatMap { Self.text($0) },
                         studios: names(Studios), directors: names(People, type: "Director"),
                         runTimeTicks: Self.number(RunTimeTicks), state: userState ? state : nil)
    }
    var season: AnimeSeason? {
        guard let id = validID else { return nil }
        return AnimeSeason(id: id, seriesID: Self.id(SeriesId), number: Self.int(IndexNumber, 0...100_000),
                           premiere: Self.text(PremiereDate), year: Self.int(ProductionYear, 1...9999), poster: Self.text(ImageTags?.value?["Primary"]))
    }
    var episode: AnimeEpisode? {
        guard let id = validID else { return nil }
        let data = UserData?.value
        return AnimeEpisode(id: id, seriesID: Self.id(SeriesId), seasonID: Self.id(SeasonId), seriesName: Self.text(SeriesName),
                            season: Self.int(ParentIndexNumber, 0...100_000), number: Self.int(IndexNumber, 0...1_000_000),
                            numberEnd: Self.int(IndexNumberEnd, 0...1_000_000), premiere: Self.text(PremiereDate), created: Self.text(DateCreated),
                            played: data.map { $0.Played?.value == true }, lastPlayed: Self.text(data?.LastPlayedDate))
    }
}
