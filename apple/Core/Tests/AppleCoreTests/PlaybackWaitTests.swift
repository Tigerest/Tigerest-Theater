import Testing
@testable import AppleCore

@Suite struct PlaybackWaitTests {
    private func note(_ step: PlaybackWait.Step, after seconds: Double, place: String? = nil, dry: Bool = false) -> String? {
        var wait = PlaybackWait()
        _ = wait.look(now: 100, at: step, place: place, dry: dry)
        return wait.look(now: 100 + seconds, at: step, place: place, dry: dry)?.note
    }

    @Test func openingShowsAtOnceAndSaysLaterWhatItWaitsFor() {
        var wait = PlaybackWait()
        #expect(wait.look(now: 10, at: .server) == .init(text: "正在加载"))
        #expect(wait.look(now: 13.9, at: .server) == .init(text: "正在加载"))
        #expect(wait.look(now: 14, at: .server)?.note == "正在等服务器回应")
        // One wait: the next step says at once what it is about, but its own long time begins now.
        #expect(wait.look(now: 20, at: .file)?.note == "正在等服务器送来影片的开头")
        #expect(wait.look(now: 34.9, at: .file)?.note == "正在等服务器送来影片的开头")
        #expect(wait.look(now: 35, at: .file)?.note == "影片的数据来得很慢，请检查网络和服务器。可以再等等，或者按返回键退出")
        #expect(wait.look(now: 36, at: .place, place: "12:34")?.note == "正在跳到上次看到的 12:34")
        #expect(wait.look(now: 37, at: .picture)?.note == "影片已经打开，正在等第一个画面")
        #expect(wait.look(now: 38, at: nil) == nil)
        #expect(wait.steps.map(\.step) == [.server, .file, .place, .picture])
        #expect(wait.steps.map(\.milliseconds) == [10_000, 16_000, 1000, 1000])
    }

    @Test func aShortWaitForDataOrAJumpShowsNothing() {
        var wait = PlaybackWait()
        #expect(wait.look(now: 0, at: .data) == nil && wait.look(now: 0.3, at: .data) == nil)
        #expect(wait.look(now: 0.4, at: .data, percent: 40) == .init(text: "正在缓冲… 40%"))
        #expect(wait.look(now: 0.5, at: .data, percent: 100) == .init(text: "正在缓冲…"))
        #expect(wait.look(now: 1, at: nil) == nil)
        #expect(wait.look(now: 2, at: .jump) == nil, "A new wait begins anew")
        #expect(wait.look(now: 2.5, at: .jump) == .init(text: "正在跳转…"))
        // Nor is a wait right after the first picture part of the opening.
        _ = wait.look(now: 10, at: .picture)
        #expect(wait.look(now: 20, at: .data) == nil && wait.look(now: 20.5, at: .data) == .init(text: "正在缓冲…"))
    }

    @Test func missingDataIsNeverCalledASlowDecoder() {
        #expect(note(.picture, after: 5, dry: true) == "影片已经打开，正在等服务器送来画面的数据")
        #expect(note(.picture, after: 20, dry: true) == "画面的数据来得很慢，请检查网络和服务器")
        #expect(note(.picture, after: 20) == "第一个画面还没有出来，这台设备解码这个视频可能很吃力")
    }

    @Test func everyWaitButTheNextEpisodeIsExplained() {
        for step in PlaybackWait.Step.allCases {
            #expect((note(step, after: 5) == nil) == (step == .next))
            #expect((note(step, after: 16) == nil) == (step == .next))
        }
        #expect(note(.place, after: 5) == "正在跳到上次看到的地方")
        #expect(note(.jump, after: 5) == "正在等这个位置的数据" && note(.data, after: 5) == "影片的数据来得比播放慢")
    }

    @Test func theStepsOfANewOpeningReplaceTheOldOnes() {
        var wait = PlaybackWait()
        _ = wait.look(now: 0, at: .server); _ = wait.look(now: 1, at: .file)
        #expect(wait.steps(now: 3).map(\.milliseconds) == [1000, 2000])
        _ = wait.look(now: 4, at: nil); _ = wait.look(now: 9, at: .file)
        #expect(wait.steps.isEmpty && wait.steps(now: 9.5).map(\.milliseconds) == [500])
    }
}
