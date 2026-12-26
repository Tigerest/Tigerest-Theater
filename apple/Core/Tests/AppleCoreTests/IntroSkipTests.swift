import Testing
@testable import AppleCore

struct IntroSkipTests {
    let marker = JSONValue.object(["start": .number(10), "end": .number(100), "auto": .bool(false)])

    @Test func absentFileEdgesAndManualSeek() {
        var skip = IntroSkip()
        #expect(skip.set(marker, time: nil) == nil)
        #expect(!skip.button)
        #expect(skip.decide(9.9) == nil)
        #expect(!skip.button)
        #expect(skip.decide(10) == nil)
        #expect(skip.button)
        #expect(skip.decide(98) == nil)
        #expect(!skip.button)
        #expect(skip.decide(97.9) == nil)
        #expect(skip.skip(now: 0) == 100)
        #expect(skip.skip(now: 1) == nil)
        #expect(skip.decide(40, now: 2) == nil)
        #expect(!skip.button)
        #expect(skip.restarted(96) == nil)
        #expect(!skip.button)
        #expect(skip.restarted(94) == nil)
        #expect(skip.button)
        #expect(skip.decide(3) == nil)
        #expect(skip.decide(96.5) == nil)
        #expect(skip.button)
    }

    @Test func automaticSkipCannotLoopOnAStalledSeek() {
        var skip = IntroSkip()
        let automatic = JSONValue.object(["start": .string("10"), "end": .number(100), "auto": .bool(true)])
        #expect(skip.set(automatic, time: 0) == nil)
        #expect(skip.decide(15, now: 0) == 100)
        #expect(!skip.button)
        #expect(skip.decide(18, now: 2.9) == nil)
        #expect(!skip.button)
        #expect(skip.decide(18, now: 3) == nil)
        #expect(skip.button)
        #expect(skip.set(automatic, time: 20) == 100)
        skip.clear()
        #expect(skip.restarted(20) == nil)
        #expect(!skip.button)
    }

    @Test func malformedMarkerCannotRetainOrTriggerAnOffer() {
        var skip = IntroSkip()
        for invalid in [JSONValue.null, .object(["start": .number(-1), "end": .number(100)]),
                        .object(["start": .number(90), "end": .number(90)]),
                        .object(["start": .number(0), "end": .string("inf")]),
                        .object(["start": .bool(false), "end": .number(100)])] {
            #expect(skip.set(marker, time: 30) == nil)
            #expect(skip.button)
            #expect(skip.set(invalid, time: 30) == nil)
            #expect(!skip.button)
        }
        #expect(skip.set(.object(["start": .number(0), "end": .number(30), "auto": .string("true")]), time: 0) == nil)
        #expect(skip.button)
    }

    @Test func explicitEndBeatsNextChapterAndNeverSeeksToEOF() {
        func chapter(_ name: String, _ seconds: Double) -> JSONValue {
            .object(["MarkerType": .string(name), "StartPositionTicks": .number(seconds * 10_000_000)])
        }
        let list = [chapter("IntroStart", 10), chapter("Chapter", 45), chapter("IntroEnd", 100)]
        #expect(IntroSkip.marker(chapters: list, durationTicks: nil, automatic: false) == marker)
        #expect(IntroSkip.marker(chapters: Array(list.prefix(2)), durationTicks: nil, automatic: false)?["end"].number == 45)
        #expect(IntroSkip.marker(chapters: [list[0]], durationTicks: nil, automatic: false) == nil)
        #expect(IntroSkip.marker(chapters: list, durationTicks: 100 * 10_000_000, automatic: true) == nil)
    }
}
