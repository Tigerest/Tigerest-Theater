import Foundation
import Testing
@testable import AppleCore

struct RetryScheduleTests {
    private static let shared: JSONValue = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../tests/fixtures/address_cases.json").standardizedFileURL
        return try! JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
    }()

    @Test func theTimesAreThoseOfTheOtherClients() throws {
        let limits = Self.shared["limits"]
        #expect(limits["retryAfterS"].array?.compactMap(\.number) == RetrySchedule.waits)
        #expect(limits["serverThereS"].number == RetrySchedule.there)
        let cases = try #require(Self.shared["schedules"].array)
        #expect(cases.count == 8)
        for one in cases {
            var schedule = RetrySchedule()
            for step in try #require(one["steps"].array) {
                let parts = try #require(step.array), at = try #require(parts[0].number), what = try #require(parts[1].string)
                let place = "\(one["id"].string ?? "") at \(at): \(what)"
                switch what {
                case "through": schedule.through()
                case "ended":
                    let end: RetrySchedule.End = switch parts[2].string { case "silent": .silent; case "offline": .offline; case "server-there": .there; default: try #require(nil, "\(place)") }
                    schedule.ended(end, at: at)
                default:
                    let cause: RetrySchedule.Cause = switch what { case "failure": .failure; case "viewer": .viewer; case "network": .network; case "timer", "timer unwatched": .timer; default: try #require(nil, "\(place)") }
                    let answer = schedule.ask(cause, at: at, watched: what != "timer unwatched")
                    #expect("\(answer)" == parts[2].string, "\(place)")
                }
            }
        }
    }

    @Test func onlySilenceIsAskedAgain() {
        for code: URLError.Code in [.timedOut, .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet] { #expect(ServerCheck.unreachable(URLError(code))) }
        for code: URLError.Code in [.badServerResponse, .serverCertificateUntrusted, .secureConnectionFailed, .cancelled, .appTransportSecurityRequiresSecureConnection] { #expect(!ServerCheck.unreachable(URLError(code))) }
        #expect(!ServerCheck.unreachable(EmbyClientError.unauthorized)); #expect(!ServerCheck.unreachable(ServerCheck.Problem("x")))
    }

    @MainActor @Test func anyAnswerIsAnAnswer() async {
        #expect(await RetryRounds.ask(["a", "b"]) { if $0 == "a" { throw URLError(.timedOut) } } == .there)
        #expect(await RetryRounds.ask(["a"]) { _ in throw URLError(.timedOut) } == .silent)
        #expect(await RetryRounds.ask(["a"]) { _ in throw URLError(.notConnectedToInternet) } == .offline)
        #expect(await RetryRounds.ask(["a"]) { _ in throw URLError(.serverCertificateUntrusted) } == .there)
        #expect(await RetryRounds.ask(["a"]) { _ in throw ServerCheck.Problem("服务器暂时出错（502）") } == .there)
    }
}

@MainActor struct RetryRoundsTests {
    /// A clock that stands still until the test moves it.
    @MainActor private final class Clock {
        var now = 0.0
        private var sleepers: [(until: Double, wake: CheckedContinuation<Void, Never>)] = []
        func sleep(_ seconds: Double) async throws {
            let until = now + seconds
            await withCheckedContinuation { sleepers.append((until, $0)) }
            try Task.checkCancellation()
        }
        func go(to time: Double) async {
            now = time
            let due = sleepers.filter { $0.until <= time }; sleepers.removeAll { $0.until <= time }
            due.forEach { $0.wake.resume() }
            for _ in 0..<50 { await Task.yield() }
        }
        func end() { sleepers.forEach { $0.wake.resume() }; sleepers = [] }
    }
    @MainActor private final class Log { var said: [String] = [], asked: [Double] = [], again = 0, answer = RetrySchedule.End.silent }

    private func rounds(_ clock: Clock) -> RetryRounds { RetryRounds(watchesNetwork: false, now: { clock.now }, sleep: { try await clock.sleep($0) }) }
    private func fail(_ rounds: RetryRounds, _ clock: Clock, _ log: Log, _ code: URLError.Code = .timedOut) {
        rounds.failed(URLError(code), ask: { log.asked.append(clock.now); return log.answer }, say: { log.said.append($0) }, again: { log.again += 1 })
    }

    @Test func aServerThatIsOffIsAskedLessAndLessOften() async {
        let clock = Clock(), log = Log(), rounds = rounds(clock)
        rounds.watched = true; fail(rounds, clock, log)
        #expect(log.said == [RetryRounds.words(.waiting)] && log.asked.isEmpty, "What failed was a question itself")
        for second in 1...600 { await clock.go(to: Double(second)) }
        #expect(log.asked == [15, 30, 45, 75, 105, 165, 225, 345])
        #expect(log.again == 0 && log.said.last == RetryRounds.words(.waiting) && log.said[1] == RetryRounds.words(.asking))
        rounds.stop(); clock.end()
    }

    @Test func whatFailedIsDoneOnceMoreWhenItAnswers() async {
        let clock = Clock(), log = Log(), rounds = rounds(clock)
        rounds.watched = true; fail(rounds, clock, log)
        await clock.go(to: 15); log.answer = .there; await clock.go(to: 30)
        #expect(log.asked == [15, 30] && log.again == 1 && !rounds.active)
        // It answers, and still the page does not come: once a minute at first.
        fail(rounds, clock, log)
        for second in 31...300 { await clock.go(to: Double(second)); if log.again > 1, !rounds.active { fail(rounds, clock, log) } }
        #expect(log.asked == [15, 30, 90, 150, 210, 270])
        rounds.stop(); clock.end()
    }

    @Test func nobodyLooksAndNothingIsAsked() async {
        let clock = Clock(), log = Log(), rounds = rounds(clock)
        fail(rounds, clock, log)
        await clock.go(to: 500); #expect(log.asked.isEmpty)
        rounds.watched = true; await clock.go(to: 501); #expect(log.asked == [501], "At once when somebody looks again")
        rounds.watched = false
        for second in 502...700 { await clock.go(to: Double(second)) }
        #expect(log.asked == [501])
        rounds.stop(); rounds.watched = true; await clock.go(to: 2000); #expect(log.asked == [501], "The viewer went another way")
        clock.end()
    }

    @Test func anotherNetworkIsTriedAtOnce() async {
        let clock = Clock(), log = Log(), rounds = rounds(clock)
        rounds.watched = true; fail(rounds, clock, log, .notConnectedToInternet)
        #expect(log.said == [RetryRounds.words(.offline)])
        await clock.go(to: 5); rounds.networkChanged(); await clock.go(to: 5)
        #expect(log.asked.isEmpty, "A Wi-Fi that comes and goes: not more often than every 15 s")
        await clock.go(to: 15); #expect(log.asked == [15])
        await clock.go(to: 29); rounds.networkChanged(); await clock.go(to: 29); #expect(log.asked == [15])
        await clock.go(to: 30); #expect(log.asked == [15, 30])
        rounds.stop(); clock.end()
    }
}
