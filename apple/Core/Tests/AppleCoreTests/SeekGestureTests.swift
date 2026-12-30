import Testing
@testable import AppleCore

@Suite struct SeekGestureTests {
    @Test func shortPressesAreOneJumpAfterTheKeyHasRested() {
        var gesture = SeekGesture()
        #expect(gesture.press(forward: true, from: 100, duration: 7200, now: 0) == 110)
        gesture.release(now: 0.05)
        #expect(gesture.due(now: 0.3) == nil)
        #expect(gesture.press(forward: true, from: 100, duration: 7200, now: 0.3) == 120)
        gesture.release(now: 0.35)
        #expect(gesture.press(forward: false, from: 100, duration: 7200, now: 0.6) == 110, "The other way takes a step back")
        gesture.release(now: 0.65)
        #expect(gesture.due(now: 1.0) == nil && gesture.due(now: 1.11) == 110 && gesture.due(now: 5) == nil, "It jumps once")
        #expect(gesture.target == nil)
    }
    @Test func aHeldKeyGoesFasterButNotThroughAShortFilm() {
        func crossed(_ duration: Double, _ seconds: Double) -> Double {
            var gesture = SeekGesture(), place = gesture.press(forward: true, from: 0, duration: duration, now: 0), now = 0.1
            while now <= seconds { place = gesture.press(forward: true, repeats: true, from: 0, duration: duration, now: now); now += 0.1 }
            return place
        }
        #expect((130...170).contains(crossed(7200, 1.4)))
        #expect(crossed(7200, 6) > 1500, "Six seconds go through a good part of a film")
        #expect(crossed(600, 2.9) <= 310, "ten seconds a step in ten minutes")
        #expect(crossed(60, 20) == 59, "The last second is left to play")
        var gesture = SeekGesture()
        #expect(gesture.press(forward: false, from: 4, duration: 60, now: 0) == 0)
    }
    @Test func aLostReleaseRestsAsWellAndACancelledOneNeverJumps() {
        var gesture = SeekGesture()
        gesture.press(forward: true, from: 0, duration: 0, now: 0)
        #expect(gesture.due(now: 1.4) == nil && gesture.due(now: 1.5) == 10)
        gesture.press(forward: true, from: 0, duration: 0, now: 2); gesture.cancel()
        #expect(gesture.due(now: 60) == nil && gesture.target == nil)
        #expect(SeekGesture.step(held: 10, duration: 0) == 60)
    }
}
