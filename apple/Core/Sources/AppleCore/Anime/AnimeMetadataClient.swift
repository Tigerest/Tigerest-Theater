import Foundation

/// One Bangumi entry as the backend describes it. Every field can be missing.
public struct AnimeSubject: Codable, Sendable, Equatable {
    public struct Voice: Codable, Sendable, Equatable {
        public var name: String
        public var nameCn: String?
        public var character: String?
    }
    public struct Relation: Codable, Sendable, Equatable {
        public var type: String
        public var subject: String
        /// Where the related entry is in TMDB, when the backend knows: what the library is searched for.
        public var tmdbType: String?
        public var tmdbID: String?
        public var tmdbSeason: Int?
    }
    public var name: String?
    public var nameCn: String?
    public var aliases: [String] = []
    public var platform: String?
    public var date: String?
    /// Episodes of the main story, without specials: what a season in the library is counted against.
    public var eps: Int?
    public var score: Double?
    public var votes: Int?
    public var rank: Int?
    public var collects: Int?
    public var tags: [String] = []
    public var source: String?
    public var studios: [String] = []
    public var directors: [String] = []
    public var cast: [Voice] = []
    public var relations: [Relation] = []
    /// When the first episode airs (UTC) and how often, as bangumi-data writes it ("P7D").
    public var broadcastStart: String?
    public var broadcastPeriod: String?
    public var end: String?
    public var summary: String?
    public var nsfw: Bool?
    public init() {}
}

/// One Bangumi entry a season of a TMDB series corresponds to. A season aired
/// in two parts has two, each with its range of episodes.
public struct AnimeSeasonMatch: Codable, Sendable, Equatable {
    public var season: Int
    public var subject: String
    public var firstEpisode: Int?
    public var lastEpisode: Int?
    /// The first and last air dates of the range, to check against the library's own episodes.
    public var firstAired: String?
    public var lastAired: String?
    /// How the match was made: manual (an administrator's), medium (bangumi-data),
    /// guess (found through TMDB by name and date); low is never used.
    public var confidence: String?
}

public struct AnimeMovieMatch: Codable, Sendable, Equatable {
    public var subject: String
    public var confidence: String?
}

/// The backend's answer for a batch of works. Works it could not place are absent.
public struct AnimeWorks: Codable, Sendable, Equatable {
    /// By TMDB series id.
    public var tv: [String: [AnimeSeasonMatch]] = [:]
    /// By TMDB series id: the entries bangumi-data names for the show that the
    /// backend put at no season. Their `season` is -1 and they have no episodes.
    public var others: [String: [AnimeSeasonMatch]] = [:]
    /// By TMDB film id.
    public var movie: [String: AnimeMovieMatch] = [:]
    /// By Bangumi entry id.
    public var subjects: [String: AnimeSubject] = [:]
    /// Other spellings of the studios and people named in `subjects`, to search by.
    public var names: [String: [String]] = [:]
    public var checkedAt: String?
    /// The backend is still finding out about some of what was asked: seconds until it is worth asking again.
    public var again: Double?
    public init() {}
}

public struct AnimeScheduleItem: Codable, Sendable, Equatable {
    public struct Episode: Codable, Sendable, Equatable {
        /// Bangumi's episode number. A show numbered on across seasons does not match the library's.
        public var sort: Double
        public var airdate: String
    }
    public var subject: String
    public var details: AnimeSubject
    public var episodes: [Episode] = []
    public var tmdbType: String?
    public var tmdbID: String?
    public var tmdbSeason: Int?
    public var firstEpisode: Int?
    public var lastEpisode: Int?
    /// The cover's path on the backend, for a show the library does not hold.
    /// As the backend wrote it: `AnimeMetadataClient.imageURL` decides whether it is one of its covers.
    public var image: String?
    /// Still airing from an earlier quarter.
    public var carried = false
}

public struct AnimeSchedule: Codable, Sendable, Equatable {
    /// The quarter's first month ("2026-10").
    public var quarter: String
    public var items: [AnimeScheduleItem] = []
    public var checkedAt: String?
}

/// What one request for anime details asks about: the TMDB ids of works in
/// the library, and for a series the seasons the library holds. Nothing else
/// of the library, the account or the server is sent.
public struct AnimeWorksRequest: Codable, Sendable, Equatable {
    public struct Series: Codable, Sendable, Equatable {
        public var id: String
        public var seasons: [Int]
        public init(id: String, seasons: [Int]) { self.id = id; self.seasons = seasons }
    }
    public var tv: [Series] = []
    public var movie: [String] = []
    public init(tv: [Series] = [], movie: [String] = []) { self.tv = tv; self.movie = movie }

    /// Works in one request, and the size of its body.
    public static let maxWorks = 500, maxBytes = 64 * 1024
    // Room for the braces and keys around the lists.
    private static let overhead = 32

    /// An id is whatever the library's owner typed into Emby; only a TMDB number is worth asking about.
    public static func validID(_ id: String) -> Bool { id.range(of: "^[1-9][0-9]{0,9}$", options: .regularExpression) != nil }
    /// The season numbers the backend takes.
    public static let seasons = 0...999

    /// The requests that ask about all of these works, each within the
    /// backend's limits. Ids that are not TMDB numbers and seasons out of
    /// range are left out; a work named twice is asked about once.
    public static func batches(tv: [Series], movie: [String]) -> [AnimeWorksRequest] {
        var batches: [AnimeWorksRequest] = [], current = AnimeWorksRequest(), bytes = overhead
        func close() { if !current.tv.isEmpty || !current.movie.isEmpty { batches.append(current) }; current = AnimeWorksRequest(); bytes = overhead }
        func room(_ size: Int) { if current.tv.count + current.movie.count >= maxWorks || bytes + size > maxBytes { close() } }
        var seasons: [String: Set<Int>] = [:], order: [String] = []
        for series in tv where validID(series.id) {
            if seasons[series.id] == nil { order.append(series.id) }
            seasons[series.id, default: []].formUnion(series.seasons.filter(Self.seasons.contains))
        }
        for id in order {
            let list = seasons[id]!.sorted()
            // {"id":"…","seasons":[…]}, and a comma
            let size = 22 + id.utf8.count + list.reduce(0) { $0 + String($1).utf8.count + 1 }
            guard size + overhead <= maxBytes else { continue }
            room(size)
            current.tv.append(Series(id: id, seasons: list)); bytes += size
        }
        var seen = Set<String>()
        for id in movie where validID(id) && seen.insert(id).inserted {
            let size = id.utf8.count + 3
            room(size)
            current.movie.append(id); bytes += size
        }
        close()
        return batches
    }
}

public enum AnimeMetadataError: Error, Sendable, Equatable {
    /// The backend did not answer, or not in a form that can be used.
    case unavailable
    /// The backend asked for a pause (429), or one is still running after a failure.
    case paused(seconds: Double)
    case invalidRequest
}

private final class AnimeNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

/// The backend's anime details: Bangumi scores, tags, studios and air times,
/// matched to TMDB ids. The interface is public and needs no sign-in; a
/// request carries no Emby token, server id or user id.
///
/// The wall works without it. Every failure is one error the caller answers by
/// showing what Emby holds, and after a failure the client stays quiet for a
/// while instead of asking again for each batch.
public actor AnimeMetadataClient {
    /// How long nothing is asked after a failure that named no pause of its own,
    /// and how long an answer is waited for: the shared script's BACKEND_RETRY and BACKEND_TIMEOUT.
    public static let pause: TimeInterval = 30 * 60
    static let timeout: TimeInterval = 20
    static let maxResponseBytes = 8 * 1024 * 1024
    static let imagePath = "/community/v1/anime/images/"

    private let origin: String
    private let configuration: URLSessionConfiguration
    private let clientHeaders: [String: String]
    private let now: @Sendable () -> Date
    private var quietUntil = Date.distantPast

    /// `embyAddress` only chooses between the service inside the dedicated
    /// server's network and the public one, as the comment service does; it is
    /// never sent.
    public init(embyAddress: String, urlSession: URLSession = .shared, clientHeaders: [String: String] = [:],
                now: @escaping @Sendable () -> Date = { Date() }) {
        origin = TigerestService.origin(forEmby: embyAddress)
        configuration = urlSession.configuration; self.clientHeaders = clientHeaders; self.now = now
    }

    public static func validQuarter(_ quarter: String) -> Bool {
        quarter.range(of: "^[0-9]{4}-(01|04|07|10)$", options: .regularExpression) != nil
    }

    /// The anime details for one batch of works (AnimeWorksRequest.batches).
    public func works(_ request: AnimeWorksRequest) async throws -> AnimeWorks {
        guard request.tv.count + request.movie.count <= AnimeWorksRequest.maxWorks, !(request.tv.isEmpty && request.movie.isEmpty),
              request.tv.allSatisfy({ AnimeWorksRequest.validID($0.id) }), request.movie.allSatisfy(AnimeWorksRequest.validID) else {
            throw AnimeMetadataError.invalidRequest
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard let body = try? encoder.encode(request), body.count <= AnimeWorksRequest.maxBytes else { throw AnimeMetadataError.invalidRequest }
        return Self.works(try await send("/works", body: body))
    }

    /// The shows airing in a quarter, named by its first month; nil asks for the current one.
    public func schedule(quarter: String? = nil) async throws -> AnimeSchedule {
        if let quarter, !Self.validQuarter(quarter) { throw AnimeMetadataError.invalidRequest }
        let data = try await send("/schedule" + (quarter.map { "?quarter=" + $0 } ?? ""))
        guard let schedule = Self.schedule(data) else { fail(); throw AnimeMetadataError.unavailable }
        return schedule
    }

    /// The address of a cover the schedule named; nil for anything that is not one of the backend's covers.
    public nonisolated func imageURL(_ path: String?) -> URL? {
        guard let path, path.hasPrefix(Self.imagePath),
              path.dropFirst(Self.imagePath.count).range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else { return nil }
        return URL(string: origin + path)
    }

    private func fail() { quietUntil = max(quietUntil, now().addingTimeInterval(Self.pause)) }

    private func send(_ path: String, body: Data? = nil) async throws -> JSONValue {
        let wait = quietUntil.timeIntervalSince(now())
        guard wait <= 0 else { throw AnimeMetadataError.paused(seconds: wait.rounded(.up)) }
        guard let url = URL(string: origin + "/community/v1/anime" + path) else { throw AnimeMetadataError.invalidRequest }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.timeout)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in clientHeaders where !value.contains("\r") && !value.contains("\n") { request.setValue(value, forHTTPHeaderField: name) }
        if let body { request.httpBody = body; request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let config = configuration.copy() as! URLSessionConfiguration
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.timeoutIntervalForResource = 35
        let http = URLSession(configuration: config, delegate: AnimeNoRedirect(), delegateQueue: nil)
        defer { http.invalidateAndCancel() }
        do {
            let (bytes, response) = try await http.bytes(for: request)
            guard let response = response as? HTTPURLResponse else { throw AnimeMetadataError.unavailable }
            if response.statusCode == 429 {
                let seconds = min(86_400, max(1, Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? Self.pause))
                quietUntil = max(quietUntil, now().addingTimeInterval(seconds))
                throw AnimeMetadataError.paused(seconds: seconds)
            }
            guard (200..<300).contains(response.statusCode), response.expectedContentLength <= Int64(Self.maxResponseBytes) else { throw AnimeMetadataError.unavailable }
            var data = Data()
            for try await byte in bytes {
                guard data.count < Self.maxResponseBytes else { throw AnimeMetadataError.unavailable }
                data.append(byte)
            }
            guard let value = try? JSONDecoder().decode(JSONValue.self, from: data), value["data"].object != nil else { throw AnimeMetadataError.unavailable }
            return value["data"]
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if case .paused = error as? AnimeMetadataError { throw error }
            fail()
            throw AnimeMetadataError.unavailable
        }
    }

    // MARK: Reading the answers

    // The backend is the client's own, but what it relays was written by
    // others: every text and list is bounded, and a field of another type is
    // read as missing.
    private static func text(_ value: JSONValue, _ limit: Int = 200) -> String? {
        guard let text = value.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.prefix(limit))
    }
    private static func int(_ value: JSONValue, _ range: ClosedRange<Double> = 0...1_000_000_000) -> Int? {
        guard let number = value.number, number.rounded() == number, range.contains(number) else { return nil }
        return Int(number)
    }
    /// An id written as text or as a number.
    private static func id(_ value: JSONValue) -> String? {
        let text = value.string ?? int(value).map(String.init)
        return text.flatMap { $0.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil ? $0 : nil }
    }
    private static func list(_ value: JSONValue, _ limit: Int, _ length: Int = 80) -> [String] {
        Array((value.array ?? []).compactMap { text($0, length) }.prefix(limit))
    }
    private static func range(_ value: JSONValue) -> (Int?, Int?) {
        guard let pair = value.array, pair.count == 2 else { return (nil, nil) }
        return (int(pair[0]), int(pair[1]))
    }

    static func subject(_ value: JSONValue) -> AnimeSubject {
        var subject = AnimeSubject()
        subject.name = text(value["name"]); subject.nameCn = text(value["nameCn"])
        subject.aliases = list(value["aliases"], 12)
        subject.platform = text(value["platform"], 40); subject.date = text(value["date"], 40)
        subject.eps = int(value["eps"], 0...100_000)
        subject.score = value["score"].number.flatMap { (0...10).contains($0) ? $0 : nil }
        subject.votes = int(value["votes"]); subject.rank = int(value["rank"], 1...1_000_000_000); subject.collects = int(value["collects"])
        subject.tags = list(value["tags"], 16, 40)
        subject.source = text(value["source"], 40)
        subject.studios = list(value["studios"], 8); subject.directors = list(value["directors"], 8)
        subject.cast = Array((value["cast"].array ?? []).compactMap { entry in
            text(entry["name"]).map { AnimeSubject.Voice(name: $0, nameCn: text(entry["nameCn"]), character: text(entry["character"])) }
        }.prefix(16))
        subject.relations = Array((value["relations"].array ?? []).compactMap { entry in
            guard let type = text(entry["type"], 40), let other = id(entry["subject"]) else { return nil }
            let tmdb = entry["tmdb"]
            return AnimeSubject.Relation(type: type, subject: other, tmdbType: text(tmdb["type"], 8), tmdbID: id(tmdb["id"]), tmdbSeason: int(tmdb["season"], 0...1000))
        }.prefix(64))
        subject.broadcastStart = text(value["broadcast"]["start"], 40); subject.broadcastPeriod = text(value["broadcast"]["period"], 20)
        subject.end = text(value["end"], 40)
        subject.summary = text(value["summary"], 4000)
        subject.nsfw = value["nsfw"].bool
        return subject
    }

    static func works(_ data: JSONValue) -> AnimeWorks {
        var works = AnimeWorks()
        for (tmdb, entry) in data["tv"].object ?? [:] where AnimeWorksRequest.validID(tmdb) {
            var matches: [AnimeSeasonMatch] = []
            // A dictionary has no order: by season. The parts of a season stay in
            // the order the backend wrote them; the index reads the last one as the latest.
            let seasons = (entry["seasons"].object ?? [:]).compactMap { number, list in Int(number).flatMap { (0...1000).contains($0) ? ($0, list) : nil } }
            for (season, list) in seasons.sorted(by: { $0.0 < $1.0 }) {
                for match in (list.array ?? []).prefix(8) {
                    guard let subject = id(match["subject"]) else { continue }
                    let episodes = range(match["episodes"]), airs = match["airs"].array ?? []
                    matches.append(AnimeSeasonMatch(season: season, subject: subject, firstEpisode: episodes.0, lastEpisode: episodes.1,
                                                    firstAired: airs.first.flatMap { text($0, 40) }, lastAired: airs.count > 1 ? text(airs[1], 40) : nil,
                                                    confidence: text(match["match"], 16)))
                }
            }
            if !matches.isEmpty { works.tv[tmdb] = matches }
            let others: [AnimeSeasonMatch] = (entry["others"].array ?? []).prefix(24).compactMap { match in
                guard let subject = id(match["subject"]) else { return nil }
                let airs = match["airs"].array ?? []
                return AnimeSeasonMatch(season: -1, subject: subject, firstEpisode: nil, lastEpisode: nil,
                                        firstAired: airs.first.flatMap { text($0, 40) }, lastAired: airs.count > 1 ? text(airs[1], 40) : nil,
                                        confidence: text(match["match"], 16))
            }
            if !others.isEmpty { works.others[tmdb] = others }
        }
        for (tmdb, entry) in data["movie"].object ?? [:] where AnimeWorksRequest.validID(tmdb) {
            if let subject = id(entry["subject"]) { works.movie[tmdb] = AnimeMovieMatch(subject: subject, confidence: text(entry["match"], 16)) }
        }
        for (key, value) in data["subjects"].object ?? [:] where value.object != nil {
            if let key = id(.string(key)) { works.subjects[key] = subject(value) }
        }
        for (name, others) in data["names"].object ?? [:] {
            let spellings = list(others, 16)
            if let name = text(.string(name), 80), !spellings.isEmpty { works.names[name] = spellings }
        }
        works.checkedAt = text(data["checkedAt"], 40)
        works.again = data["again"].number.flatMap { $0 > 0 ? $0 : nil }
        return works
    }

    static func schedule(_ data: JSONValue) -> AnimeSchedule? {
        guard let quarter = data["quarter"].string, validQuarter(quarter), let entries = data["items"].array else { return nil }
        var schedule = AnimeSchedule(quarter: quarter, checkedAt: text(data["checkedAt"], 40))
        for entry in entries.prefix(1000) {
            guard let subject = id(entry["subject"]) else { continue }
            let tmdb = entry["tmdb"], episodes = range(tmdb["episodes"])
            schedule.items.append(AnimeScheduleItem(
                subject: subject, details: Self.subject(entry),
                episodes: Array((entry["episodes"].array ?? []).compactMap { episode in
                    guard let sort = episode["sort"].number, let airdate = text(episode["airdate"], 40) else { return nil }
                    return AnimeScheduleItem.Episode(sort: sort, airdate: airdate)
                }.prefix(2000)),
                tmdbType: text(tmdb["type"], 8), tmdbID: id(tmdb["id"]).flatMap { AnimeWorksRequest.validID($0) ? $0 : nil },
                tmdbSeason: int(tmdb["season"], 0...1000), firstEpisode: episodes.0, lastEpisode: episodes.1, image: text(entry["image"], 200), carried: entry["carried"].bool ?? false))
        }
        return schedule
    }
}
