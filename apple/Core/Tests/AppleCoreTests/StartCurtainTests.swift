import Testing
@testable import AppleCore

@Suite struct StartCurtainTests {
    @Test func aStartGoesFromThePageThroughBlackToTheFilm() {
        var curtain = StartCurtain()
        #expect(!curtain.shown)
        curtain.fall(now: 0)
        #expect(curtain.black && curtain.shown && !curtain.film)
        #expect(curtain.move == .init(from: nil, to: 1, seconds: 0.35, turn: 1))
        curtain.fall(now: 0.1)
        #expect(curtain.move.turn == 1, "The black that falls already goes on")
        curtain.look(now: 5, starting: true, alive: true)
        #expect(curtain.black)
        curtain.look(now: 6, starting: false, alive: true)
        #expect(curtain.stage == .film && curtain.film)
        #expect(curtain.move == .init(from: nil, to: 0, seconds: 0.4, turn: 2))
        curtain.look(now: 7, starting: false, alive: true)
        #expect(curtain.move.turn == 2)
    }

    @Test func aQuickStartTurnsBackFromTheDarknessReached() {
        var curtain = StartCurtain()
        curtain.fall(now: 0); curtain.look(now: 0.1, starting: false, alive: true)
        #expect(curtain.stage == .film && curtain.move.from == nil)
    }

    @Test func leavingGivesThePageBackAndThenGoesAway() {
        var curtain = StartCurtain()
        curtain.fall(now: 0); curtain.leave(now: 0.2)
        #expect(curtain.stage == .leaving && !curtain.film && curtain.move == .init(from: nil, to: 0, seconds: 0.2, turn: 2))
        curtain.look(now: 0.3, starting: false, alive: false); #expect(curtain.shown)
        curtain.look(now: 0.41, starting: false, alive: false); #expect(!curtain.shown)
        curtain.leave(now: 1); #expect(!curtain.shown)
        // A film that runs is gone at once: the page comes out of full black.
        curtain.fall(now: 2); curtain.look(now: 3, starting: false, alive: true); curtain.leave(now: 9)
        #expect(curtain.move.from == 1 && !curtain.film)
    }

    @Test func blackEndsWhenThereIsNothingLeftToWaitFor() {
        // Whatever forgot to say so: no player any more, or one that no longer starts.
        var curtain = StartCurtain()
        curtain.fall(now: 0); curtain.look(now: 1, starting: true, alive: false)
        #expect(curtain.stage == .leaving)
        curtain.look(now: 2, starting: true, alive: false)
        #expect(!curtain.shown)
    }

    @Test func theNextFilmFallsOverTheOneBefore() {
        var curtain = StartCurtain()
        curtain.fall(now: 0); curtain.look(now: 1, starting: false, alive: true); curtain.fall(now: 100)
        #expect(curtain.black && curtain.film && curtain.move.to == 1)
        // A film asked for while the player before it is leaving.
        curtain.leave(now: 101); curtain.fall(now: 101.1)
        #expect(curtain.black && !curtain.film)
        // Or after that one has ended: no page in between.
        curtain.look(now: 102, starting: false, alive: true); curtain.fall(now: 200, gone: true)
        #expect(curtain.black && !curtain.film && curtain.move.from == 1)
    }

    @Test func speedIsToldAfterASecondAndOnceASecond() {
        var speed = TransferSpeed()
        #expect(speed.look(now: 0, bytesPerSecond: nil) == nil && speed.look(now: 0.2, bytesPerSecond: 0) == nil)
        #expect(speed.look(now: 1, bytesPerSecond: 4_000_000) == nil && speed.look(now: 1.8, bytesPerSecond: 4_000_000) == nil)
        #expect(speed.look(now: 2, bytesPerSecond: 4_260_000) == "4.3 MB/s")
        #expect(speed.look(now: 2.6, bytesPerSecond: 9_000_000) == "4.3 MB/s")
        #expect(speed.look(now: 3, bytesPerSecond: 9_000_000) == "9.0 MB/s")
        #expect(speed.look(now: 3.4, bytesPerSecond: 0) == "9.0 MB/s")
        #expect(speed.look(now: 4.9, bytesPerSecond: 0) == "9.0 MB/s" && speed.look(now: 5.1, bytesPerSecond: 0) == nil)
        #expect(TransferSpeed.words(1000) == "1 KB/s" && TransferSpeed.words(940_000) == "940 KB/s" && TransferSpeed.words(960_000) == "1.0 MB/s")
    }
}
