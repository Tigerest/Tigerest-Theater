import Foundation
import Testing
@testable import AppleCore

private final class AnimeBackendFixture: URLProtocol, @unchecked Sendable {
    struct Reply { var status = 200; var data: Data; var headers: [String: String] = [:] }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) throws -> Reply)?
    static func install(_ handler: @escaping @Sendable (URLRequest) throws -> Reply) -> URLSession {
        lock.withLock { self.handler = handler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AnimeBackendFixture.self]
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let handler = Self.lock.withLock { Self.handler }
            let reply = try handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

private final class Sent: @unchecked Sendable {
    private let lock = NSLock(); private var rows: [URLRequest] = []
    func add(_ request: URLRequest) { lock.withLock { rows.append(request) } }
    var all: [URLRequest] { lock.withLock { rows } }
}
/// A clock the test moves.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock(); private var value = Date(timeIntervalSince1970: 1_796_810_400)
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value.addTimeInterval(seconds) } }
}
private func body(_ request: URLRequest) -> Data {
    var data = request.httpBody ?? Data()
    if data.isEmpty, let stream = request.httpBodyStream {
        stream.open(); defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
    }
    return data
}
private func json(_ object: Any, status: Int = 200, headers: [String: String] = [:]) throws -> AnimeBackendFixture.Reply {
    .init(status: status, data: try JSONSerialization.data(withJSONObject: object), headers: headers)
}
private let headers = ClientIdentity.headers(platform: "tvOS", version: "3.3.0")
private func client(_ sent: Sent, clock: Clock = Clock(), emby: String = "https://emby.test/emby/",
                    _ answer: @escaping @Sendable (URLRequest) throws -> AnimeBackendFixture.Reply) -> AnimeMetadataClient {
    let transport = AnimeBackendFixture.install { request in sent.add(request); return try answer(request) }
    return AnimeMetadataClient(embyAddress: emby, urlSession: transport, clientHeaders: headers, now: { clock.now })
}

/// The answer in the backend proposal's own example (docs/backend-anime-metadata.md, 第五节).
private func worksExample() -> [String: Any] { [
    "data": [
        "tv": ["1429": ["seasons": [
            "1": [["subject": "55770", "episodes": [1, 25], "airs": ["2013-04-07", "2013-09-29"], "match": "high"]],
            "3": [["subject": "265708", "episodes": [13, 22], "airs": ["2019-04-29", "2019-07-01"], "match": "high"],
                  ["subject": "225604", "episodes": [1, 12], "airs": ["2018-07-23", "2018-10-15"], "match": "high"]],
        ], "others": [["subject": "115908", "airs": ["2015-01-10", "2015-01-10"]], ["airs": ["2016-01-01", "2016-01-01"]]]]],
        "movie": ["568160": ["subject": "211567", "match": "high"]],
        "subjects": ["55770": [
            "name": "進撃の巨人", "nameCn": "进击的巨人", "aliases": ["进击的巨人 第一季", "Attack on Titan"], "platform": "TV",
            "date": "2013-04-07", "eps": 25, "score": 8.1, "votes": 21000, "rank": 120, "collects": 52000,
            "tags": ["奇幻", "战斗", "热血"], "source": "漫画", "studios": ["WIT STUDIO"], "directors": ["荒木哲郎"],
            "cast": [["name": "梶裕貴", "nameCn": "梶裕贵", "character": "艾伦·耶格尔"]],
            "relations": [["type": "续集", "subject": "81004", "tmdb": ["type": "tv", "id": "1429", "season": 2]]],
            "broadcast": ["start": "2013-04-06T17:58:00Z", "period": "P7D"], "end": "2013-09-28T17:58:00Z",
            "summary": "……", "nsfw": false,
        ]],
        "names": ["WIT STUDIO": ["ウィットスタジオ"], "荒木哲郎": ["Tetsuro Araki"]],
        "checkedAt": "2026-12-04T06:00:00Z",
        "again": 120,
    ],
    "requestId": "r1",
] }

@Suite(.serialized) struct AnimeMetadataClientTests {
    @Test func aRequestCarriesTMDBIdsAndSeasonsAndNothingOfTheAccount() async throws {
        let sent = Sent()
        let works = try await client(sent) { _ in try json(worksExample()) }
            .works(AnimeWorksRequest(tv: [.init(id: "1429", seasons: [1, 2, 3, 4])], movie: ["568160"]))

        let request = try #require(sent.all.first)
        #expect(sent.all.count == 1)
        #expect(request.url?.absoluteString == TigerestService.remoteOrigin + "/community/v1/anime/works")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(String(decoding: body(request), as: UTF8.self) == #"{"movie":["568160"],"tv":[{"id":"1429","seasons":[1,2,3,4]}]}"#)
        // The client's build, and nothing that names the account, the server or the device.
        let names = Set((request.allHTTPHeaderFields ?? [:]).keys.map { $0.lowercased() })
        #expect(names.isSubset(of: ["accept", "content-type", "content-length", "x-tigerest-client-name", "x-tigerest-client-version", "x-tigerest-client-platform"]))
        #expect(request.value(forHTTPHeaderField: "X-Tigerest-Client-Platform") == "tvOS")
        let text = request.url!.absoluteString + String(decoding: body(request), as: UTF8.self) + (request.allHTTPHeaderFields ?? [:]).description
        for secret in ["private-token", "user1", "tv-device", "emby.test"] { #expect(!text.contains(secret)) }

        // Seasons by number. A season aired in two parts has two entries, in the order the
        // backend wrote them: the index (as native/animeIndex.js does) takes the last as the latest.
        #expect(works.tv["1429"] == [
            AnimeSeasonMatch(season: 1, subject: "55770", firstEpisode: 1, lastEpisode: 25, firstAired: "2013-04-07", lastAired: "2013-09-29", confidence: "high"),
            AnimeSeasonMatch(season: 3, subject: "265708", firstEpisode: 13, lastEpisode: 22, firstAired: "2019-04-29", lastAired: "2019-07-01", confidence: "high"),
            AnimeSeasonMatch(season: 3, subject: "225604", firstEpisode: 1, lastEpisode: 12, firstAired: "2018-07-23", lastAired: "2018-10-15", confidence: "high"),
        ])
        // The show's entries the backend put at no season, for a season of the library that began when one of them did;
        // and how long until what it is still finding out about is worth asking for again.
        #expect(works.others["1429"] == [AnimeSeasonMatch(season: -1, subject: "115908", firstEpisode: nil, lastEpisode: nil, firstAired: "2015-01-10", lastAired: "2015-01-10", confidence: nil)])
        #expect(works.again == 120)
        #expect(works.movie == ["568160": AnimeMovieMatch(subject: "211567", confidence: "high")])
        let subject = try #require(works.subjects["55770"])
        #expect(subject.name == "進撃の巨人" && subject.nameCn == "进击的巨人")
        #expect(subject.aliases == ["进击的巨人 第一季", "Attack on Titan"])
        #expect(subject.eps == 25 && subject.score == 8.1 && subject.votes == 21000 && subject.rank == 120 && subject.collects == 52000)
        #expect(subject.tags == ["奇幻", "战斗", "热血"] && subject.source == "漫画")
        #expect(subject.studios == ["WIT STUDIO"] && subject.directors == ["荒木哲郎"])
        #expect(subject.cast == [.init(name: "梶裕貴", nameCn: "梶裕贵", character: "艾伦·耶格尔")])
        #expect(subject.relations == [.init(type: "续集", subject: "81004", tmdbType: "tv", tmdbID: "1429", tmdbSeason: 2)])
        #expect(subject.broadcastStart == "2013-04-06T17:58:00Z" && subject.broadcastPeriod == "P7D" && subject.end == "2013-09-28T17:58:00Z")
        #expect(subject.nsfw == false)
        #expect(works.names == ["WIT STUDIO": ["ウィットスタジオ"], "荒木哲郎": ["Tetsuro Araki"]])
        #expect(works.checkedAt == "2026-12-04T06:00:00Z")
        // What was read can be kept on the device and read back.
        #expect(try JSONDecoder().decode(AnimeWorks.self, from: JSONEncoder().encode(works)) == works)
    }

    @Test func theServiceIsChosenAsTheCommentServiceIs() async throws {
        let sent = Sent()
        _ = try await client(sent, emby: "http://\(TigerestService.lanHost):8096/") { _ in try json(worksExample()) }.works(AnimeWorksRequest(movie: ["1"]))
        _ = try await client(sent, emby: "https://my-own-emby.example/") { _ in try json(worksExample()) }.works(AnimeWorksRequest(movie: ["1"]))
        #expect(sent.all.map { $0.url!.absoluteString } == [TigerestService.localOrigin + "/community/v1/anime/works",
                                                             TigerestService.remoteOrigin + "/community/v1/anime/works"])
    }

    @Test func worksAreAskedAboutInBatchesWithinTheBackendsLimits() {
        let series = (1...1200).map { AnimeWorksRequest.Series(id: String($0), seasons: [2, 1, 1]) }
            + [.init(id: "7", seasons: [3, 5000, 1000, -1]), .init(id: "tt99", seasons: [1]), .init(id: "0", seasons: [1]), .init(id: "12345678901", seasons: [1])]
        let films = (1...300).map { String(900_000 + $0) } + ["900001", "", "abc"]
        let batches = AnimeWorksRequest.batches(tv: series, movie: films)
        #expect(batches.map { $0.tv.count + $0.movie.count } == [500, 500, 500])
        #expect(batches.flatMap(\.tv).count == 1200 && batches.flatMap(\.movie).count == 300)
        // Seasons are sorted, named once, and joined for a series named twice; ids that are not TMDB numbers are left out.
        #expect(batches[0].tv[0] == .init(id: "1", seasons: [1, 2]))
        #expect(batches[0].tv[6] == .init(id: "7", seasons: [1, 2, 3]))
        #expect(batches.last?.movie.last == "900300")
        // As the shared script asks: a number of up to ten digits, seasons 0 to 999.
        #expect(AnimeWorksRequest.validID("1234567890") && !AnimeWorksRequest.validID("12345678901") && !AnimeWorksRequest.validID("0123"))
        #expect(AnimeWorksRequest.batches(tv: [.init(id: "8", seasons: [0, 999, 1000])], movie: []).first?.tv == [.init(id: "8", seasons: [0, 999])])
        let encoder = JSONEncoder()
        #expect(batches.allSatisfy { (try? encoder.encode($0).count) ?? .max <= AnimeWorksRequest.maxBytes })
        #expect(AnimeWorksRequest.batches(tv: [], movie: []).isEmpty)

        // A body stays within 64 KiB even when every series has a great many seasons.
        let wide = (1...400).map { AnimeWorksRequest.Series(id: String(1_000_000 + $0), seasons: Array(0...200)) }
        let split = AnimeWorksRequest.batches(tv: wide, movie: [])
        #expect(split.count > 1)
        #expect(split.flatMap(\.tv).map(\.id) == wide.map(\.id))
        #expect(split.allSatisfy { (try? encoder.encode($0).count) ?? .max <= AnimeWorksRequest.maxBytes })
    }

    @Test func aRequestOutsideTheLimitsIsNeverSent() async throws {
        let sent = Sent()
        let backend = client(sent) { _ in try json(worksExample()) }
        await #expect(throws: AnimeMetadataError.invalidRequest) { try await backend.works(AnimeWorksRequest()) }
        await #expect(throws: AnimeMetadataError.invalidRequest) { try await backend.works(AnimeWorksRequest(movie: (1...501).map(String.init))) }
        await #expect(throws: AnimeMetadataError.invalidRequest) { try await backend.works(AnimeWorksRequest(tv: [.init(id: "1429; drop", seasons: [1])])) }
        await #expect(throws: AnimeMetadataError.invalidRequest) { try await backend.schedule(quarter: "2026-11") }
        await #expect(throws: AnimeMetadataError.invalidRequest) { try await backend.schedule(quarter: "2026-10&x=1") }
        #expect(sent.all.isEmpty)
    }

    @Test func theScheduleOfAQuarterListsItsShowsWithTheirEpisodes() async throws {
        let sent = Sent()
        let backend = client(sent) { _ in
            try json(["data": ["quarter": "2026-10", "checkedAt": "2026-12-04T06:00:00Z", "items": [
                ["subject": "412008", "nameCn": "转生成为魔剑 第二季", "score": 7.2, "votes": 800, "tags": ["奇幻"],
                 "broadcast": ["start": "2026-10-07T15:00:00Z", "period": "P7D"],
                 "episodes": [["sort": 1, "airdate": "2026-10-07"], ["sort": 2, "airdate": "2026-10-14"], ["sort": "x"]],
                 "tmdb": ["type": "tv", "id": "134667", "season": 2, "episodes": [1, 12]],
                 "image": "/community/v1/anime/images/412008"],
                // A show the backend could not place in TMDB, with a cover from somewhere it should not be.
                ["subject": 500001, "name": "オリジナル", "image": "https://elsewhere.example/cover.jpg"],
                ["nameCn": "没有编号"],
            ]], "requestId": "r2"])
        }
        let schedule = try await backend.schedule(quarter: "2026-10")
        let request = try #require(sent.all.first)
        #expect(request.url?.absoluteString == TigerestService.remoteOrigin + "/community/v1/anime/schedule?quarter=2026-10")
        #expect(request.httpMethod == "GET")
        #expect(body(request).isEmpty)

        #expect(schedule.quarter == "2026-10" && schedule.checkedAt == "2026-12-04T06:00:00Z")
        #expect(schedule.items.map(\.subject) == ["412008", "500001"])
        let first = schedule.items[0]
        // The entry's details come with it, as in the answer for works.
        #expect(first.details.nameCn == "转生成为魔剑 第二季" && first.details.score == 7.2 && first.details.votes == 800 && first.details.tags == ["奇幻"])
        #expect(first.details.broadcastStart == "2026-10-07T15:00:00Z")
        #expect(first.episodes == [.init(sort: 1, airdate: "2026-10-07"), .init(sort: 2, airdate: "2026-10-14")])
        #expect(first.tmdbType == "tv" && first.tmdbID == "134667" && first.tmdbSeason == 2 && first.firstEpisode == 1 && first.lastEpisode == 12)
        #expect(first.image == "/community/v1/anime/images/412008")
        #expect(schedule.items[1].details.name == "オリジナル" && schedule.items[1].tmdbID == nil)
        // A cover is kept as written; only one of the backend's own gets an address.
        #expect(schedule.items[1].image == "https://elsewhere.example/cover.jpg" && backend.imageURL(schedule.items[1].image) == nil)
        #expect(try JSONDecoder().decode(AnimeSchedule.self, from: JSONEncoder().encode(schedule)) == schedule)

        // Covers come from the backend only.
        #expect(backend.imageURL(first.image)?.absoluteString == TigerestService.remoteOrigin + "/community/v1/anime/images/412008")
        for path in [nil, "", "/community/v1/anime/images/", "/community/v1/anime/images/../works", "/community/v1/anime/images/1?x=1", "//elsewhere.example/a", "https://elsewhere.example/a"] {
            #expect(backend.imageURL(path) == nil)
        }
        // Without a quarter the backend answers for the current one.
        _ = try await backend.schedule()
        #expect(sent.all.last?.url?.absoluteString == TigerestService.remoteOrigin + "/community/v1/anime/schedule")
    }

    @Test func textAndListsFromTheBackendAreBoundedAndOtherTypesReadAsMissing() {
        let long = String(repeating: "长", count: 9000)
        let subject = AnimeMetadataClient.subject(try! JSONValue(any: [
            "name": 42, "nameCn": "  名字  ", "aliases": ((1...40).map { "别名 \($0)" } as [Any]) + [7], "eps": "24", "score": 11.5, "votes": -3, "rank": 0,
            "tags": Array(repeating: long, count: 40), "studios": "京都アニメーション", "cast": [["nameCn": "没有原名"], ["name": "花澤香菜"]],
            "relations": [["type": "续集"], ["type": "前传", "subject": 12, "tmdb": "tv/1"]], "broadcast": "weekly", "summary": long, "nsfw": "no",
        ] as [String: Any]))
        #expect(subject.name == nil && subject.nameCn == "名字")
        #expect(subject.aliases.count == 12)
        #expect(subject.eps == nil && subject.score == nil && subject.votes == nil && subject.rank == nil)
        #expect(subject.tags.count == 16 && subject.tags.allSatisfy { $0.count == 40 })
        #expect(subject.studios.isEmpty)
        #expect(subject.cast == [.init(name: "花澤香菜", nameCn: nil, character: nil)])
        #expect(subject.relations == [.init(type: "前传", subject: "12", tmdbType: nil, tmdbID: nil, tmdbSeason: nil)])
        #expect(subject.broadcastStart == nil && subject.nsfw == nil)
        #expect(subject.summary?.count == 4000)

        let works = AnimeMetadataClient.works(try! JSONValue(any: [
            "tv": ["1429": ["seasons": ["x": [["subject": "1"]], "2": "none", "4": [["match": "high"], ["subject": "9", "episodes": [1]]]]], "bad id": ["seasons": ["1": [["subject": "1"]]]]],
            "movie": ["1": "none", "2": ["subject": "a b"]], "subjects": ["3": "none", "a b": ["name": "x"]], "names": ["京都アニメーション": [], "": ["x"]],
        ] as [String: Any]))
        #expect(works.tv == ["1429": [AnimeSeasonMatch(season: 4, subject: "9")]])
        #expect(works.movie.isEmpty && works.subjects.isEmpty && works.names.isEmpty && works.checkedAt == nil)
    }

    @Test func afterAFailureNothingIsAskedForAWhile() async throws {
        for failure in ["status", "body", "envelope", "redirect", "network"] {
            let sent = Sent(), clock = Clock()
            let backend = client(sent, clock: clock) { request in
                if sent.all.count > 1 { return try json(worksExample()) }
                switch failure {
                case "status": return try json(["error": ["code": "INTERNAL"]], status: 500)
                case "body": return .init(data: Data("<html>".utf8))
                case "envelope": return try json(["requestId": "r"])
                case "redirect": return .init(status: 302, data: Data(), headers: ["Location": "https://elsewhere.example/works"])
                default: throw URLError(.timedOut)
                }
            }
            let request = AnimeWorksRequest(movie: ["568160"])
            await #expect(throws: AnimeMetadataError.unavailable, "\(failure)") { try await backend.works(request) }
            // The next batch is not sent, nor is the schedule: the wall shows what Emby holds.
            await #expect(throws: AnimeMetadataError.paused(seconds: AnimeMetadataClient.pause)) { try await backend.works(request) }
            clock.advance(AnimeMetadataClient.pause - 1)
            await #expect(throws: AnimeMetadataError.paused(seconds: 1)) { try await backend.schedule() }
            #expect(sent.all.count == 1, "\(failure)")
            #expect(sent.all.allSatisfy { $0.url?.host != "elsewhere.example" })
            clock.advance(1)
            #expect(try await backend.works(request).movie["568160"]?.subject == "211567")
            #expect(sent.all.count == 2)
        }
    }

    @Test func aBusyBackendIsLeftAloneForAsLongAsItAsks() async throws {
        let sent = Sent(), clock = Clock()
        let backend = client(sent, clock: clock) { _ in
            sent.all.count == 1 ? try json(["error": ["code": "RATE_LIMITED"]], status: 429, headers: ["Retry-After": "120"]) : try json(worksExample())
        }
        let request = AnimeWorksRequest(movie: ["568160"])
        await #expect(throws: AnimeMetadataError.paused(seconds: 120)) { try await backend.works(request) }
        clock.advance(60)
        await #expect(throws: AnimeMetadataError.paused(seconds: 60)) { try await backend.works(request) }
        #expect(sent.all.count == 1)
        clock.advance(60)
        _ = try await backend.works(request)
        #expect(sent.all.count == 2)
    }

    @Test func aScheduleThatCannotBeReadCountsAsAFailure() async throws {
        let sent = Sent()
        let backend = client(sent) { _ in try json(["data": ["quarter": "soon", "items": []]]) }
        await #expect(throws: AnimeMetadataError.unavailable) { try await backend.schedule() }
        await #expect(throws: AnimeMetadataError.paused(seconds: AnimeMetadataClient.pause)) { try await backend.schedule() }
        #expect(sent.all.count == 1)
    }

    /// The service itself, asked as the app asks it: the two works of the
    /// backend proposal's example and this quarter's schedule, read only.
    /// Run with TIGEREST_LIVE_ANIME=1; it tells whether what the service
    /// really answers is what this client reads.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TIGEREST_LIVE_ANIME"] == "1"))
    func theServiceAnswersWhatThisClientReads() async throws {
        let backend = AnimeMetadataClient(embyAddress: "https://emby.invalid/")
        var works = try await backend.works(AnimeWorksRequest(tv: [.init(id: "1429", seasons: [1, 2, 3, 4])], movie: ["568160"]))
        // The service may still be finding out: it says how long, and is asked once more.
        if let again = works.again, works.tv["1429"] == nil {
            try await Task.sleep(for: .seconds(min(again, 180) + 5))
            works = try await backend.works(AnimeWorksRequest(tv: [.init(id: "1429", seasons: [1, 2, 3, 4])], movie: ["568160"]))
        }
        let matches = works.tv["1429"] ?? []
        print("live works: \(matches.count) parts over seasons \(Set(matches.map(\.season)).sorted()), \(works.others["1429"]?.count ?? 0) others, film \(works.movie["568160"]?.subject ?? "-"), "
              + "\(works.subjects.count) subjects, \(works.names.count) names, again \(works.again.map { String($0) } ?? "-"), checked \(works.checkedAt ?? "-")")
        #expect(Set(matches.map(\.season)).isSuperset(of: [1, 2, 3]))
        // Every part names a subject that came with it, says how it was matched, and carries the days it aired.
        for match in matches {
            let subject = try #require(works.subjects[match.subject])
            #expect(!(subject.name ?? "").isEmpty && (subject.score ?? 0) > 0 && !subject.tags.isEmpty)
            #expect(["manual", "medium", "guess", "low"].contains(match.confidence ?? ""))
            #expect(AnimeDays.day(match.firstAired).count == 10 && (match.firstEpisode ?? 0) >= 1)
        }
        #expect(works.movie["568160"].map { works.subjects[$0.subject] != nil } ?? false)

        let schedule = try await backend.schedule()
        let placed = schedule.items.filter { $0.tmdbID != nil }, covers = schedule.items.filter { backend.imageURL($0.image) != nil }
        print("live schedule: quarter \(schedule.quarter), \(schedule.items.count) shows, \(placed.count) with a TMDB id, \(covers.count) with a cover, "
              + "\(schedule.items.filter(\.carried).count) carried, \(schedule.items.filter { $0.details.broadcastStart != nil }.count) with a broadcast time")
        #expect(AnimeMetadataClient.validQuarter(schedule.quarter) && schedule.items.count > 10)
        #expect(placed.count * 2 > schedule.items.count && covers.count * 2 > schedule.items.count)
        #expect(schedule.items.allSatisfy { !($0.details.name ?? "").isEmpty })
    }
}
