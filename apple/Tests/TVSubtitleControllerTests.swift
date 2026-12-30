import XCTest
import AppleCore
@testable import SharedTVPlayback

@MainActor final class TVSubtitleControllerTests: XCTestCase {
    private func playback(_ tracks: [EmbySubtitleTrack] = [], defaultIndex: Int? = nil) -> EmbyPlayback {
        EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .null,
                     mediaSourceID: "source", playSessionID: "session", startSeconds: 0,
                     subtitleTracks: tracks, defaultSubtitleStreamIndex: defaultIndex)
    }
    private func track(_ id: Int, ff: Int? = nil, lang: String = "zho", external: URL? = nil) -> JSONValue {
        var value: [String: JSONValue] = ["id": .number(Double(id)), "type": .string("sub"), "lang": .string(lang),
            "title": .string("中文字幕"), "codec": .string("subrip"), "selected": .bool(false), "external": .bool(external != nil)]
        if let ff { value["ff-index"] = .number(Double(ff)) }
        if let external { value["external-filename"] = .string(external.absoluteString) }
        return .object(value)
    }
    func testEmbeddedServerIndexUsesActualSIDAndExplicitOffStaysOff() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let metadata = EmbySubtitleTrack(index: 7, embeddedIndex: 1, title: "中文字幕", language: "chi", codec: "srt")
        subtitles.begin(playback: playback([metadata], defaultIndex: 7), engine: engine)
        engine.properties["track-list"] = .array([track(2, ff: 7)])
        subtitles.fileLoaded(); subtitles.update()
        XCTAssertEqual(engine.string("sid"), "2")
        XCTAssertEqual(subtitles.selectedID, subtitles.options.first?.id)
        subtitles.select(nil)
        XCTAssertEqual(engine.string("sid"), "no")
        XCTAssertNil(subtitles.selectedID)
        for defaultIndex: Int? in [nil, -1] {
            subtitles.begin(playback: playback([metadata], defaultIndex: defaultIndex), engine: engine)
            subtitles.fileLoaded(); subtitles.update()
            XCTAssertEqual(engine.string("sid"), "no")
            XCTAssertNil(subtitles.selectedID)
        }
    }
    func testExternalWaitsForTrackListAndCanBeCancelledBeforeArrival() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let url = URL(string: "https://fixture.example/subtitles/7.srt?api_key=fixture")!
        let metadata = EmbySubtitleTrack(index: 7, externalURL: url, title: "外挂中文", language: "chi", codec: "srt", isExternal: true)
        subtitles.begin(playback: playback([metadata], defaultIndex: 7), engine: engine)
        subtitles.fileLoaded()
        XCTAssertTrue(subtitles.isLoading)
        XCTAssertNil(subtitles.selectedID)
        XCTAssertEqual(engine.commands.last?.prefix(3), ["sub-add", url.absoluteString, "auto"])
        engine.properties["track-list"] = .array([track(5, external: url)])
        subtitles.update(); subtitles.update()
        XCTAssertFalse(subtitles.isLoading)
        XCTAssertEqual(engine.string("sid"), "5")
        XCTAssertNotNil(subtitles.selectedID)
        subtitles.begin(playback: playback([metadata], defaultIndex: 7), engine: engine)
        engine.properties["track-list"] = .array([])
        subtitles.fileLoaded(); subtitles.select(nil)
        engine.properties["track-list"] = .array([track(9, external: url)])
        subtitles.update()
        XCTAssertEqual(engine.string("sid"), "no")
        XCTAssertNil(subtitles.selectedID)
    }
    func testMissingMetadataStillExposesRealEmbeddedTracks() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        subtitles.begin(playback: playback(), engine: engine)
        engine.properties["track-list"] = .array([track(1, ff: 2)])
        subtitles.fileLoaded()
        let option = try XCTUnwrap(subtitles.options.first)
        XCTAssertEqual(option.accessibilityID, "tv.subtitles.track.1")
        subtitles.select(option); subtitles.update()
        XCTAssertEqual(engine.string("sid"), "1")
        XCTAssertEqual(subtitles.selectedID, option.id)
    }
    func testPlaceInsideTheVideoDecidesWhateverTheServersNumbersCount() throws {
        // A file beside the video is number 0 on the server, so each number inside is one higher than the file's own.
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let beside = EmbySubtitleTrack(index: 0, externalURL: URL(string: "https://fixture.example/0.srt"), title: "外挂", isExternal: true)
        let first = EmbySubtitleTrack(index: 3, embeddedIndex: 1, title: "简体", language: "chi", codec: "srt")
        let second = EmbySubtitleTrack(index: 4, embeddedIndex: 2, title: "繁体", language: "chi", codec: "PGSSUB")
        subtitles.begin(playback: playback([beside, first, second], defaultIndex: 3), engine: engine)
        engine.properties["track-list"] = .array([track(1, ff: 2), track(2, ff: 3)])
        subtitles.fileLoaded(); subtitles.update()
        XCTAssertEqual(engine.string("sid"), "1", "Number 3 in the file is the other one")
        XCTAssertEqual(subtitles.selectedID, "emby.3")
        XCTAssertEqual(subtitles.options.map(\.mpvID), [nil, 1, 2])
        XCTAssertFalse(engine.commands.contains { $0.first == "sub-add" })
    }
    func testAFileThatHoldsOtherTracksThanTheServerKnowsIsNotGuessedAt() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let metadata = EmbySubtitleTrack(index: 7, embeddedIndex: 1, title: "中文", language: "zho", codec: "srt")
        subtitles.begin(playback: playback([metadata], defaultIndex: 7), engine: engine)
        engine.properties["track-list"] = .array([track(1, ff: 8, lang: "eng"), track(2, ff: 9, lang: "eng")])
        subtitles.fileLoaded(); XCTAssertTrue(subtitles.isLoading, "Some streams tell of a track only after they have begun")
        subtitles.update(now: ProcessInfo.processInfo.systemUptime + 1.6)
        XCTAssertFalse(subtitles.isLoading)
        XCTAssertEqual(engine.string("sid"), "no")
        XCTAssertEqual(subtitles.error, "视频文件里没有找到这个字幕，可以选择其他字幕。")
        XCTAssertFalse(engine.closed)
        engine.properties["track-list"] = .array([track(1, ff: 6, lang: "eng"), track(2, ff: 7)])
        subtitles.update(); subtitles.select(try XCTUnwrap(subtitles.options.first)); subtitles.update()
        XCTAssertEqual(engine.string("sid"), "2")
    }
    func testNewMediaDiscardsOldSelectionAndPendingExternalLoad() throws {
        let engine = try MPVEngine(), next = try MPVEngine(), subtitles = TVSubtitleController()
        let url = URL(string: "https://fixture.example/sub.srt")!
        let metadata = EmbySubtitleTrack(index: 7, externalURL: url, title: "外挂", isExternal: true)
        subtitles.begin(playback: playback([metadata]), engine: engine); subtitles.fileLoaded()
        let stale = try XCTUnwrap(subtitles.options.first)
        subtitles.select(stale)
        subtitles.begin(playback: playback(), engine: next); subtitles.fileLoaded()
        engine.properties["track-list"] = .array([track(4, external: url)])
        subtitles.select(stale); subtitles.update()
        XCTAssertEqual(next.string("sid"), "no")
        XCTAssertTrue(subtitles.options.isEmpty)
        XCTAssertFalse(subtitles.isLoading)
    }
    func testSubtitleFailureDoesNotStopVideo() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let metadata = EmbySubtitleTrack(index: 4, externalURL: URL(string: "https://fixture.example/sub.srt"), title: "外挂", isExternal: true)
        subtitles.begin(playback: playback([metadata], defaultIndex: 4), engine: engine)
        engine.failCommands = ["sub-add"]
        subtitles.fileLoaded()
        XCTAssertNotNil(subtitles.error)
        XCTAssertFalse(subtitles.isLoading)
        XCTAssertFalse(engine.closed)
    }
    func testAcceptedExternalCommandStillTimesOutWithoutARealTrack() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let metadata = EmbySubtitleTrack(index: 4, externalURL: URL(string: "https://fixture.example/sub.srt"), title: "外挂", isExternal: true)
        subtitles.begin(playback: playback([metadata], defaultIndex: 4), engine: engine)
        subtitles.fileLoaded()
        XCTAssertTrue(subtitles.isLoading)
        XCTAssertNil(subtitles.selectedID)
        subtitles.update(now: ProcessInfo.processInfo.systemUptime + 31)
        XCTAssertFalse(subtitles.isLoading)
        XCTAssertNotNil(subtitles.error)
        XCTAssertNil(subtitles.selectedID)
        XCTAssertFalse(engine.closed)
        subtitles.select(try XCTUnwrap(subtitles.options.first))
        XCTAssertEqual(engine.commands.filter { $0.first == "sub-add" }.count, 2, "A failed async load can be retried")
    }
    func testTracksWithTheSameWordsAreToldApartByTheirPlace() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        let first = EmbySubtitleTrack(index: 7, embeddedIndex: 1, title: "中文", language: "chi", codec: "srt")
        let second = EmbySubtitleTrack(index: 8, embeddedIndex: 2, title: "中文 2", language: "zho", codec: "srt")
        subtitles.begin(playback: playback([first, second], defaultIndex: 8), engine: engine)
        engine.properties["track-list"] = .array([track(1), track(2)])
        subtitles.fileLoaded(); subtitles.update()
        XCTAssertEqual(engine.string("sid"), "2")
        XCTAssertEqual(subtitles.selectedID, "emby.8")
        XCTAssertFalse(subtitles.options.contains { $0.id.hasPrefix("mpv.") })
    }
    func testDelayIsBoundedAndResetsBetweenMedia() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        subtitles.begin(playback: playback(), engine: engine); subtitles.fileLoaded()
        subtitles.adjustDelay(by: 0.5)
        XCTAssertEqual(subtitles.delay, 0.5)
        subtitles.adjustDelay(by: .infinity)
        XCTAssertEqual(subtitles.delay, 0.5)
        for _ in 0..<5 { subtitles.adjustDelay(by: -0.1) }
        XCTAssertEqual(subtitles.delay, 0, "Tenths do not leave a rest behind")
        subtitles.adjustDelay(by: 0.1)
        XCTAssertEqual(engine.string("sub-delay"), "0.1")
        subtitles.adjustDelay(by: 100)
        XCTAssertEqual(subtitles.delay, 60)
        subtitles.adjustDelay(by: -200)
        XCTAssertEqual(subtitles.delay, -60)
        subtitles.begin(playback: playback(), engine: engine)
        XCTAssertEqual(subtitles.delay, 0)
        XCTAssertEqual(engine.string("sub-delay"), "0")
    }
    func testBundledCJKFontIsConfiguredWithoutOverridingASSLayout() throws {
        let engine = try MPVEngine(), subtitles = TVSubtitleController()
        subtitles.begin(playback: playback(), engine: engine)
        XCTAssertEqual(engine.string("sub-font"), "Source Han Sans SC")
        XCTAssertEqual(engine.string("sub-scale"), "1.15")
        XCTAssertEqual(engine.string("sub-fonts-dir"), Bundle.main.resourceURL?.appending(path: "SubtitleFonts").path)
        XCTAssertEqual(engine.string("sub-ass-override"), "no")
        XCTAssertEqual(engine.string("sub-ass-style-overrides"), "")
        XCTAssertEqual(engine.string("sid"), "no", "Bundling a font must not enable a subtitle by itself")
        XCTAssertFalse(engine.closed)
    }
}
