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

/// The item types the index counts.
public enum AnimeItemType: String, Sendable, CaseIterable {
    case series = "Series", season = "Season", episode = "Episode", movie = "Movie"

    /// The types a library of a kind is made of, in the order the index reads and counts them.
    public static func types(of kind: AnimeLibraryKind) -> [AnimeItemType] { kind == .series ? [.series, .season, .episode] : [.movie] }
}

/// The Emby requests the anime index is built from, the same as the shared
/// script's (native/animeIndex.js, `LISTS` and `STATE`). Each asks for
/// thousands of items a page and a handful of fields of each, so a library of
/// fifteen thousand episodes is a few requests of about a megabyte.
///
/// The reader only reads. An item comes back as the server wrote it;
/// `AnimeRows` keeps what the index needs of it.
public struct AnimeLibraryReader: Sendable {
    /// Every item one read returned, and the server's clock when it began.
    public struct Read: Sendable {
        public var items: [JSONValue]
        public var date: Date?
    }

    /// Items asked for in one request.
    public static let page = 5000
    /// Ids named in one request for the Series items a library's list leaves out.
    public static let idBatch = 40
    // A list longer than this is not a library the index can hold.
    static let pageLimit = 200

    /// What is asked of each type. Emby 4.10 gives the time of the last play
    /// only when it is asked for by name, and a film's genres, studios and
    /// people only as fields.
    public static func list(_ type: AnimeItemType) -> [String: String] {
        switch type {
        case .series:
            ["IncludeItemTypes": "Series", "EnableUserData": "true", "ImageTypeLimit": "1", "EnableImageTypes": "Primary,Backdrop",
             "Fields": "OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated"]
        case .season:
            ["IncludeItemTypes": "Season", "EnableUserData": "false", "ImageTypeLimit": "1", "EnableImageTypes": "Primary", "Fields": "PremiereDate"]
        case .episode:
            ["IncludeItemTypes": "Episode", "EnableUserData": "true", "EnableImages": "false", "Fields": "PremiereDate,DateCreated,UserDataLastPlayedDate"]
        case .movie:
            ["IncludeItemTypes": "Movie", "EnableUserData": "true", "ImageTypeLimit": "1", "EnableImageTypes": "Primary,Backdrop",
             "Fields": "OriginalTitle,SortName,ProductionYear,PremiereDate,CommunityRating,ProviderIds,DateCreated,Genres,Studios,People,UserDataLastPlayedDate"]
        }
    }
    /// Only what this user has watched or marked: no images, and of the fields
    /// the one without which the time of watching is left out.
    public static let state = ["EnableUserData": "true", "EnableImages": "false", "Fields": "UserDataLastPlayedDate"]

    private let api: any AnimeLibraryAPI
    public init(api: any AnimeLibraryAPI) { self.api = api }

    /// Every item of one type under a library; `query` narrows the list
    /// (MinPremiereDate, MinDateLastSaved, IsPlayed) or replaces what is asked of each item (`state`).
    public func items(library: String, type: AnimeItemType, query: [String: String] = [:]) async throws -> Read {
        var request = ["ParentId": try EmbyClient.identifier(library), "Recursive": "true", "EnableTotalRecordCount": "false", "SortBy": "SortName", "SortOrder": "Ascending"]
        request.merge(Self.list(type)) { _, new in new }
        request.merge(query) { _, new in new }
        var read = Read(items: [], date: nil)
        for index in 0..<Self.pageLimit {
            request["StartIndex"] = String(index * Self.page); request["Limit"] = String(Self.page)
            let page = try await api.entries(JSONValue.self, query: request)
            if index == 0 { read.date = page.date }
            read.items.append(contentsOf: page.items.filter { $0.object != nil })
            if page.items.count < Self.page { return read }
        }
        throw EmbyClientError.responseTooLarge
    }

    /// How many items of these types the library holds, by the server's own count.
    public func total(library: String, types: [AnimeItemType], query: [String: String] = [:]) async throws -> Int {
        var request = ["ParentId": try EmbyClient.identifier(library), "Recursive": "true", "IncludeItemTypes": types.map(\.rawValue).joined(separator: ","),
                       "EnableImages": "false", "EnableUserData": "false"]
        request.merge(query) { _, new in new }
        request["EnableTotalRecordCount"] = "true"; request["Limit"] = "0"
        guard let total = try await api.entries(JSONValue.self, query: request).totalRecordCount else { throw EmbyClientError.invalidResponse }
        return total
    }

    /// The TMDB ids of the Series items with these ids, wherever they are: the
    /// items a library's list leaves out when one show is spread over several
    /// folders. An id that was asked about and has no TMDB id answers with an
    /// empty text, so it is not asked about again: its name decides. Ids that
    /// cannot be sent are left out.
    public func strayTmdb(ids: [String]) async throws -> [String: String] {
        var seen = Set<String>(), found: [String: String] = [:]
        let wanted = ids.compactMap { try? EmbyClient.identifier($0) }.filter { seen.insert($0).inserted }
        for start in stride(from: 0, to: wanted.count, by: Self.idBatch) {
            let batch = wanted[start..<min(start + Self.idBatch, wanted.count)], asked = Set(batch)
            let page = try await api.entries(JSONValue.self, query: [
                "Ids": batch.joined(separator: ","), "Fields": "ProviderIds", "EnableImages": "false", "EnableUserData": "false"])
            for id in batch { found[id] = "" }
            // Only what was asked for: a server that ignored Ids would answer with its whole list.
            for item in page.items where asked.contains(AnimeRows.id(item["Id"])) { found[AnimeRows.id(item["Id"])] = AnimeRows.tmdb(item) }
        }
        return found
    }

    /// A time as the script writes it into a query: `Date.prototype.toISOString`.
    public static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
