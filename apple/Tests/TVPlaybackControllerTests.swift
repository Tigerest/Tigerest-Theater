import XCTest
import Combine
import AppleCore
@testable import SharedTVPlayback

/// Production controller with engine/platform doubles; real rendering and
/// production networking remain separate device checks.
@MainActor final class TVPlaybackControllerTests: XCTestCase {
    private let native = ["scale": "bilinear", "cscale": "bilinear", "dscale": "bilinear", "glsl-shaders": "", "deband": "no", "sigmoid-upscaling": "no"]
    private var desktop: [String: String] {
        var settings = TVQualityPreset().options
        settings["glsl-shaders"] = TVQualityPreset.shaderPaths.joined(separator: ":")
        return settings
    }
    private func withPreference(_ preference: String?, body: () throws -> Void) rethrows {
        let previous = UserDefaults.standard.object(forKey: "tv.qualityPreset")
        defer { UserDefaults.standard.set(previous, forKey: "tv.qualityPreset") }
        UserDefaults.standard.set(preference, forKey: "tv.qualityPreset")
        try body()
    }
    private func playFixture(_ player: TVPlaybackController) throws {
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let media = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object([:]), mediaSourceID: "source", playSessionID: "session", startSeconds: 0)
        try player.play(media, client: EmbyClient(session: session))
    }

    func testEveryLookOfDanmakuThatCanBeChosenIsOneTheHostKeeps() throws {
        let settings = TVPlaybackSettings(fixtureMode: true)
        let defaults: [String: [String: JSONValue]] = ["danmaku": ["bold": .bool(true), "fontsize": .number(50), "outline": .number(1), "scrolltime": .number(15), "opacity": .number(0.7), "displayarea": .number(0.2)]]
        XCTAssertEqual(settings.danmaku, defaults["danmaku"], "What was shown before the settings were there")
        let policy = SettingsPolicy(defaults: defaults), section = try XCTUnwrap(TVPlaybackSettings.sections.first { $0.title == "弹幕" })
        for definition in section.settings {
            for choice in definition.choices {
                settings.set(definition.key, choice.value)
                let key = String(definition.key.dropFirst("danmaku.".count))
                XCTAssertNoThrow(try policy.validate(section: "danmaku", key: key, value: settings.danmaku[key] ?? .null), definition.key + " " + choice.value)
            }
        }
        XCTAssertEqual(settings.danmaku["bold"], .bool(true)); XCTAssertEqual(settings.danmaku["opacity"], .number(1))
        settings.reset()
        XCTAssertEqual(settings.danmaku, defaults["danmaku"])
    }

    func testIntroWaitsForTheClockAndStopsAtEpisodeBoundaries() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture", "--tv-fixture-intro"])
        try playFixture(player); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        engine.pendingEvents = [.loaded]; player.tick()
        XCTAssertFalse(player.introOffered)
        engine.properties["time-pos"] = .string("1.5")
        engine.properties["duration"] = .string("45")
        player.tick()
        XCTAssertTrue(player.introOffered)
        player.skipIntro(); player.skipIntro()
        player.tick()
        XCTAssertFalse(player.introOffered)
        XCTAssertEqual(engine.commands.filter { $0.first == "seek" }, [["seek", "25.0", "absolute+exact"]])
        engine.properties["time-pos"] = .string("24.5")
        engine.pendingEvents = [.restarted]; player.tick()
        XCTAssertFalse(player.introOffered)
        engine.properties["time-pos"] = .string("5")
        engine.pendingEvents = [.restarted]; player.tick()
        XCTAssertTrue(player.introOffered)
        engine.properties["time-pos"] = .string("35")
        player.skipIntro()
        XCTAssertFalse(player.introOffered)
        XCTAssertEqual(engine.commands.filter { $0.first == "seek" }.count, 1, "A stale offer cannot seek backwards")
        try playFixture(player)
        XCTAssertFalse(player.introOffered)
        player.skipIntro()
        XCTAssertFalse(player.engine!.commands.contains { $0.first == "seek" })
    }

    func testResumeOutsideTheIntroDoesNotSkipAnInitialZeroClock() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture", "--tv-fixture-intro"])
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let media = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object([:]),
                                 mediaSourceID: "source", playSessionID: "session", startSeconds: 35)
        try player.play(media, client: EmbyClient(session: session)); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        engine.properties["time-pos"] = .string("0")
        engine.pendingEvents = [.loaded, .restarted]; player.tick(); player.tick()
        XCTAssertFalse(player.introOffered)
        XCTAssertEqual(player.position, 35)
        engine.properties["time-pos"] = .string("35.2")
        engine.pendingEvents = [.restarted]; player.tick()
        XCTAssertFalse(player.introOffered)
        XCTAssertEqual(engine.commands.filter { $0.first == "seek" }, [["seek", "35.0", "absolute+exact"]])
    }

    private func playEpisode(_ player: TVPlaybackController, from start: Double = 0) throws -> MPVEngine {
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let media = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object(["Type": .string("Episode")]),
                                 mediaSourceID: "source", playSessionID: "session", startSeconds: start)
        try player.play(media, client: EmbyClient(session: session))
        return try XCTUnwrap(player.engine)
    }

    func testAFilmStartsInBlackAndSaysAllTheWhileWhatIsWaitedFor() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"]), begin = ProcessInfo.processInfo.systemUptime
        XCTAssertFalse(player.curtain.shown)
        let id = player.expect {}
        XCTAssertTrue(player.curtain.black, "Black falls before the server has answered")
        XCTAssertFalse(player.active)
        let line = player.waiting?.text
        XCTAssertEqual(player.waiting?.label, "正在加载")
        player.tick(now: begin + 5)
        XCTAssertEqual(player.waiting?.note, "服务器还没有回应，妹抖酱再去敲敲门~")
        let engine = try playEpisode(player, from: 754)
        player.endExpecting(id)
        XCTAssertTrue(player.curtain.black, "The film has begun: what was expected has nothing to end any more")
        engine.properties["cache-speed"] = .number(12_340_000)
        player.tick(now: begin + 10); player.tick(now: begin + 11.2)
        XCTAssertEqual(player.waiting, .init(text: line ?? "", label: "正在加载", speed: "12.3 MB/s", note: "影片来啦，让妹抖酱先帮你瞅一眼~", turn: 0), "The line stays, the speed has its own")
        engine.properties["time-pos"] = .string("0"); engine.properties["track-list"] = .array([.object(["type": .string("video"), "id": .number(1)])])
        engine.pendingEvents = [.loaded]; player.tick(now: begin + 12)
        XCTAssertEqual(player.waiting?.note, "正在翻回 12:34，妹抖酱偷偷夹了书签~")
        engine.properties["time-pos"] = .string("754"); player.tick(now: begin + 13)
        XCTAssertEqual(player.waiting?.note, "影片打开了，画面还在路上，妹抖酱去接~", "Without data it is not the decoder")
        engine.properties["demuxer-cache-duration"] = .number(8); player.tick(now: begin + 14)
        XCTAssertEqual(player.waiting?.note, "影片打开了，妹抖酱先偷看第一眼~")
        XCTAssertTrue(player.curtain.black)
        engine.pendingEvents = [.restarted]; player.tick(now: begin + 15)
        XCTAssertEqual(player.curtain.stage, .film)
        XCTAssertNil(player.waiting)
        player.stop()
        XCTAssertEqual(player.curtain.stage, .leaving)
    }

    func testBlackNeverOutlivesTheStart() async throws {
        // A clock that runs is as good as the player's word for the first picture.
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        var engine = try playEpisode(player)
        engine.properties["track-list"] = .array([.object(["type": .string("video"), "id": .number(1)])])
        engine.properties["time-pos"] = .string("0"); engine.pendingEvents = [.loaded]; player.tick(now: 100)
        XCTAssertTrue(player.curtain.black)
        engine.properties["time-pos"] = .string("0.2"); player.tick(now: 100.2)
        XCTAssertEqual(player.curtain.stage, .film)
        // Sound alone has no picture to wait for.
        engine = try playEpisode(player)
        XCTAssertTrue(player.curtain.black && player.curtain.film, "The next one falls over the one before")
        engine.properties["track-list"] = .array([.object(["type": .string("audio"), "id": .number(1)])])
        engine.properties["time-pos"] = .string("0"); engine.pendingEvents = [.loaded]; player.tick()
        XCTAssertEqual(player.curtain.stage, .film)
        // A film that fails, one the viewer leaves and an answer that is no film: the page comes back each time.
        engine = try playEpisode(player); engine.pendingEvents = [.failed]; player.tick()
        XCTAssertEqual(player.curtain.stage, .leaving); XCTAssertNotNil(player.error)
        try await Task.sleep(for: .milliseconds(350)); XCTAssertFalse(player.curtain.shown)
        var cancelled = 0
        _ = player.expect { cancelled += 1 }; player.leave()
        XCTAssertEqual(cancelled, 1); XCTAssertEqual(player.curtain.stage, .leaving)
        let id = player.expect { cancelled += 1 }
        XCTAssertTrue(player.curtain.black, "Asked for again while the page was coming back")
        try await Task.sleep(for: .milliseconds(350)); XCTAssertTrue(player.curtain.black)
        player.endExpecting(id); XCTAssertEqual(player.curtain.stage, .leaving); XCTAssertEqual(cancelled, 1)
        try await Task.sleep(for: .milliseconds(350)); XCTAssertFalse(player.curtain.shown)
        // The app goes to the background.
        _ = player.expect { cancelled += 1 }; player.stop(); XCTAssertEqual(cancelled, 2)
        try await Task.sleep(for: .milliseconds(350)); XCTAssertFalse(player.curtain.shown)
    }

    func testAFilmThatBreaksOffCanBeAskedForAgainOrReported() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        var lines: [String] = []
        player.log = { lines.append($0 + " " + $1) }
        let engine = try playEpisode(player, from: 754)
        XCTAssertEqual(player.subject.position, 754, "Not open yet: where it is to go on")
        engine.properties["time-pos"] = .string("0"); engine.pendingEvents = [.loaded]; player.tick(now: 100)
        engine.properties["time-pos"] = .string("760"); player.tick(now: 101)
        engine.pendingEvents = [.failed]; player.tick(now: 102)
        XCTAssertFalse(player.active)
        XCTAssertNotNil(player.error)
        XCTAssertEqual(player.failed?.position, 760)
        XCTAssertEqual(player.failed?.subtitle, -1)
        XCTAssertEqual(player.failed?.item?["Id"], player.subject.item?["Id"] ?? player.failed?.item?["Id"])
        XCTAssertTrue(lines.contains("error Playback broke off: at 760 s"), "\(lines)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("info At the end: ") || $0.hasPrefix("warning No picture ") })
        player.dismissError()
        XCTAssertNil(player.failed)
        // One the viewer closes is no failure.
        _ = try playEpisode(player); player.stop()
        XCTAssertNil(player.failed); XCTAssertNil(player.error)
    }

    func testAFilmHeldForAReportGoesOnUnlessTheViewerHadPausedIt() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        engine.properties["time-pos"] = .string("1"); engine.pendingEvents = [.loaded]; player.tick(now: 100)
        player.hold(); XCTAssertTrue(player.paused); player.release(); XCTAssertFalse(player.paused)
        player.togglePause(); player.hold(); player.release()
        XCTAssertTrue(player.paused, "It was the viewer's pause")
        player.selectAspect("zoom")
        XCTAssertEqual(player.aspect, "zoom"); XCTAssertEqual(engine.string("panscan"), "1")
        XCTAssertEqual(player.settings.value("video.aspect"), "normal", "Only for this film")
        engine.properties["video-params/w"] = .string("1920"); engine.properties["video-params/h"] = .string("1080"); engine.properties["hwdec-current"] = .string("videotoolbox")
        let facts = Dictionary(uniqueKeysWithValues: player.facts.map { ($0.title, $0.text) })
        XCTAssertEqual(facts["画面"], "1920 × 1080"); XCTAssertEqual(facts["解码"], "硬件解码（videotoolbox）")
        XCTAssertNil(facts["声音"], "What is not known is left out")
    }

    func testAHeldKeyMovesAPreviewAndTheFilmJumpsOnce() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        func seeks() -> [[String]] { engine.commands.filter { $0.first == "seek" } }
        player.pressSeek(forward: true)
        XCTAssertNil(player.seekTarget, "Nothing to move through before the file is open")
        engine.properties["duration"] = .string("7200"); engine.properties["time-pos"] = .string("100"); engine.pendingEvents = [.loaded, .restarted]
        player.tick(); player.tick()
        let before = seeks().count, now = ProcessInfo.processInfo.systemUptime
        player.pressSeek(forward: true)
        XCTAssertEqual(player.seekTarget, 110)
        for step in 1...20 { XCTAssertTrue(player.followKey(forward: true, now: now + Double(step) * 0.11)) }
        XCTAssertGreaterThan(player.seekTarget ?? 0, 310, "Faster the longer it is held")
        XCTAssertEqual(seeks().count, before, "The film waits for the end of it")
        player.releaseSeek()
        let target = try XCTUnwrap(player.seekTarget)
        XCTAssertFalse(player.followKey(forward: true, now: now + 30))
        XCTAssertEqual(seeks().dropFirst(before), [["seek", String(target), "absolute+exact"]])
        XCTAssertNil(player.seekTarget)
        // Taken back, or cut short by the end of the film.
        player.stepSeek(forward: false); player.cancelSeek()
        XCTAssertNil(player.seekTarget)
        player.stepSeek(forward: false); player.finishSeek()
        XCTAssertEqual(seeks().count, before + 2)
        player.stepSeek(forward: true); player.stop()
        XCTAssertNil(player.seekTarget)
        XCTAssertFalse(player.followKey(forward: true, now: now + 60))
    }

    func testTheLineStandsAtTheNewPlaceBeforeTheFilmHasGoneThere() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        engine.properties["duration"] = .string("7200"); engine.properties["time-pos"] = .string("100"); engine.pendingEvents = [.loaded, .restarted]
        player.tick(); player.tick()
        player.stepSeek(forward: true); player.finishSeek()
        XCTAssertEqual(player.position, 110)
        // The player has not looked at the command yet.
        player.tick(); XCTAssertEqual(player.position, 110)
        player.stepSeek(forward: true); XCTAssertEqual(player.seekTarget, 120, "counted from where the film goes to"); player.finishSeek()
        engine.properties["seeking"] = .bool(true); engine.properties["time-pos"] = .string("120"); player.tick(); XCTAssertEqual(player.position, 120)
        engine.properties["seeking"] = .bool(false); engine.pendingEvents = [.restarted]; engine.properties["time-pos"] = .string("121"); player.tick(); XCTAssertEqual(player.position, 121)
        // The same after a key that was held, and for a jump the stream refuses.
        player.pressSeek(forward: false); player.releaseSeek()
        let later = ProcessInfo.processInfo.systemUptime + 30
        XCTAssertFalse(player.followKey(forward: false, now: later)); XCTAssertEqual(player.position, 111)
        player.tick(); XCTAssertEqual(player.position, 111)
        engine.properties["time-pos"] = .string("122"); player.tick(now: later); XCTAssertEqual(player.position, 122)
    }

    func testAFilmThatRunsOutUnderAKeyThatGoesBackIsNotOver() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        engine.properties["duration"] = .string("1000"); engine.properties["time-pos"] = .string("998"); engine.pendingEvents = [.loaded, .restarted]
        player.tick(); player.tick()
        player.pressSeek(forward: false)
        // As keep-open leaves it.
        engine.properties["eof-reached"] = .bool(true); engine.properties["pause"] = .bool(true); engine.properties["time-pos"] = .string("1000")
        player.tick(); XCTAssertTrue(player.active); XCTAssertFalse(player.paused, "The viewer has not paused it")
        player.releaseSeek(); player.finishSeek()
        XCTAssertEqual(engine.commands.last, ["seek", "988.0", "absolute+exact"]); XCTAssertEqual(engine.string("pause"), "no")
        player.tick(); XCTAssertTrue(player.active, "The jump has not begun yet")
        engine.properties["eof-reached"] = .bool(false); engine.properties["pause"] = .bool(false); engine.properties["time-pos"] = .string("988"); engine.pendingEvents = [.restarted]
        player.tick(); XCTAssertTrue(player.active); XCTAssertEqual(player.position, 988)
        // Taken back, it is over as ever.
        player.pressSeek(forward: false); engine.properties["eof-reached"] = .bool(true); engine.properties["time-pos"] = .string("1000")
        player.tick(); XCTAssertTrue(player.active); player.cancelSeek(); player.tick(); XCTAssertFalse(player.active)
    }

    func testTheFilesOwnBeginningIsNotTheFirstPictureOfAFilmThatGoesOn() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player, from: 754); defer { player.stop() }
        engine.properties["time-pos"] = .string("0"); engine.pendingEvents = [.loaded]; player.tick(now: 10)
        engine.properties["seeking"] = .bool(true); engine.pendingEvents = [.restarted]; player.tick(now: 10.2)
        XCTAssertTrue(player.curtain.black, "It would open on the picture of the beginning")
        engine.properties["seeking"] = .bool(false); engine.properties["time-pos"] = .string("754"); engine.pendingEvents = [.restarted]; player.tick(now: 10.8)
        XCTAssertEqual(player.curtain.stage, .film)
    }

    func testTheNextStartWaitsAnew() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let first = player.expect {}, begin = ProcessInfo.processInfo.systemUptime
        let line = player.waiting?.text
        player.endExpecting(first)
        try await Task.sleep(for: .milliseconds(600))
        let second = player.expect {}
        XCTAssertEqual(player.waiting?.label, "正在加载"); XCTAssertNotEqual(player.waiting?.text, line, "Every start has the next line")
        player.tick(now: begin + 4.2)
        XCTAssertNil(player.waiting?.note, "This one has waited for less than four seconds")
        player.tick(now: begin + 5)
        XCTAssertNotNil(player.waiting?.note)
        player.endExpecting(second)
    }

    func testAnEpisodeTakenBackLetsTheOneBeforeGoOn() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        engine.properties["time-pos"] = .string("9"); engine.pendingEvents = [.loaded, .restarted]; player.tick()
        XCTAssertEqual(player.curtain.stage, .film)
        var cancelled = 0
        _ = player.expect { cancelled += 1 }
        XCTAssertEqual(engine.string("pause"), "yes"); XCTAssertTrue(player.curtain.black)
        player.leave()
        XCTAssertEqual(cancelled, 1); XCTAssertEqual(engine.string("pause"), "no")
        XCTAssertTrue(player.active); XCTAssertEqual(player.curtain.stage, .film)
        // One that had been paused stays so.
        engine.properties["pause"] = .bool(true); player.tick()
        let id = player.expect {}; engine.properties["pause"] = .string("yes"); player.endExpecting(id)
        XCTAssertEqual(engine.string("pause"), "yes"); XCTAssertTrue(player.active)
    }

    func testWaitingInTheMiddleOfAFilmIsSaidWithoutBlack() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        engine.properties["time-pos"] = .string("9"); engine.pendingEvents = [.loaded, .restarted]; player.tick(now: 10)
        engine.properties["paused-for-cache"] = .bool(true); engine.properties["cache-buffering-state"] = .number(30)
        player.tick(now: 10.2); XCTAssertNil(player.waiting, "A moment is nothing to speak of")
        player.tick(now: 10.8); XCTAssertEqual(player.waiting?.text, "正在缓冲 30%，妹抖酱在想办法~")
        player.tick(now: 15); XCTAssertEqual(player.waiting?.note, "影片送得有点慢，妹抖酱在后面悄悄推~")
        engine.properties["paused-for-cache"] = .bool(false); engine.properties["time-pos"] = .string("9.2"); player.tick(now: 15.2)
        XCTAssertNil(player.waiting)
        // The picture stands still and the player says nothing of it.
        player.tick(now: 16.8); player.tick(now: 17.4); XCTAssertEqual(player.waiting?.text, "正在缓冲，妹抖酱在想办法~")
        engine.properties["pause"] = .bool(true); player.tick(now: 17.6); XCTAssertNil(player.waiting)
        engine.properties["pause"] = .bool(false); engine.properties["seeking"] = .bool(true)
        player.tick(now: 18); player.tick(now: 18.6); XCTAssertEqual(player.waiting?.text, "正在跳过去，抓稳啦~")
        XCTAssertEqual(player.curtain.stage, .film)
        // A jump in a pause is one as well.
        engine.properties["seeking"] = .bool(false); engine.properties["time-pos"] = .string("20"); player.tick(now: 19)
        engine.properties["pause"] = .bool(true); player.tick(now: 19.2); XCTAssertNil(player.waiting)
        engine.properties["seeking"] = .bool(true); player.tick(now: 20); player.tick(now: 20.6); XCTAssertEqual(player.waiting?.text, "正在跳过去，抓稳啦~")
    }

    func testWhatStillComesOfOneFilmIsNotTheSpeedOfTheNext() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let engine = try playEpisode(player); defer { player.stop() }
        engine.properties["cache-speed"] = .number(12_300_000)
        engine.properties["time-pos"] = .string("9"); engine.pendingEvents = [.loaded, .restarted]; player.tick()
        let next = player.expect {}, begin = ProcessInfo.processInfo.systemUptime
        for seconds in [0.2, 1.4, 2.8] { player.tick(now: begin + seconds); XCTAssertEqual(player.waiting?.label, "正在加载"); XCTAssertNil(player.waiting?.speed) }
        player.endExpecting(next)
    }

    func testASlowOrFailedSubtitleFileIsSaidOverThePicture() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let subtitle = EmbySubtitleTrack(index: 5, externalURL: URL(string: "https://fixture.example/5.srt"), title: "外挂", isExternal: true)
        let media = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object([:]), mediaSourceID: "source",
                                 playSessionID: "session", startSeconds: 0, subtitleTracks: [subtitle], defaultSubtitleStreamIndex: 5)
        try player.play(media, client: EmbyClient(session: session)); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine), begin = ProcessInfo.processInfo.systemUptime
        engine.properties["time-pos"] = .string("1"); engine.pendingEvents = [.loaded, .restarted]; player.tick(now: begin)
        XCTAssertEqual(player.curtain.stage, .film, "The film does not wait for it")
        for (after, said) in [(0.2, nil), (1.0, nil), (2.4, "妹抖酱正在翻找字幕~"), (9, "妹抖酱正在翻找字幕~")] as [(Double, String?)] {
            engine.properties["time-pos"] = .string(String(1 + after)); player.tick(now: begin + after)
            XCTAssertEqual(player.message, said, "after \(after)")
        }
        // The controller's own clock ends the wait; here the server refuses.
        engine.failCommands = ["sub-add"]; player.subtitles.select(nil); player.subtitles.select(player.subtitles.options.first)
        player.subtitles.select(nil); player.tick(now: begin + 10); XCTAssertNil(player.message)
    }

    /// Whoever leaves a video before the jump to where it was left has happened finds that place again.
    func testLeavingBeforeTheResumeSeekKeepsThePlace() throws {
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        func leave(at clock: String, events: [MPVEngine.Event]) throws -> [Double] {
            let player = TVPlaybackController(arguments: ["--tv-fixture"])
            var stopped: [Double] = []
            player.onStopped = { _, position, _ in stopped.append(position) }
            let media = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object([:]),
                                     mediaSourceID: "source", playSessionID: "session", startSeconds: 100)
            try player.play(media, client: EmbyClient(session: session))
            let engine = try XCTUnwrap(player.engine)
            engine.properties["time-pos"] = .string(clock)
            engine.pendingEvents = events; player.tick()
            player.stop()
            return stopped
        }
        XCTAssertEqual(try leave(at: "0", events: []), [], "a file that has not opened is no visit")
        XCTAssertEqual(try leave(at: "0", events: [.loaded]), [100])
        XCTAssertEqual(try leave(at: "0.04", events: [.loaded, .restarted]), [100])
        XCTAssertEqual(try leave(at: "101.5", events: [.loaded]), [101.5], "the jump has happened since the last look")
    }

    /// As on iPhone: a slow server is waited for, and the 30 seconds without progress begin once its file is open.
    func testASlowServerIsWaitedForUntilItsFileOpens() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        try playFixture(player); defer { player.stop() }
        for second in [0.0, 31, 200] { player.tick(now: second); XCTAssertTrue(player.active, "second \(second)"); XCTAssertNil(player.error) }
        let engine = try XCTUnwrap(player.engine)
        engine.properties["time-pos"] = .string("0")
        engine.pendingEvents = [.loaded]; player.tick(now: 201)
        player.tick(now: 229); XCTAssertTrue(player.active)
        player.tick(now: 232); XCTAssertFalse(player.active)
        XCTAssertEqual(player.error, "播放长时间没有进展，请检查网络后重试。")
        // The wait has an end, but not for a viewer who has paused.
        try playFixture(player)
        let late = ProcessInfo.processInfo.systemUptime + 361
        try XCTUnwrap(player.engine).properties["pause"] = .bool(true); player.tick(now: late); XCTAssertTrue(player.active)
        try XCTUnwrap(player.engine).properties["pause"] = .bool(false); player.tick(now: late); XCTAssertFalse(player.active)
        XCTAssertEqual(player.error, "视频一直没有打开，请检查网络和服务器后重试。")
    }

    func testARefusedResumeSeekNeitherFreezesThePositionNorStopsPlayback() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let media = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object([:]),
                                 mediaSourceID: "source", playSessionID: "session", startSeconds: 100)
        try player.play(media, client: EmbyClient(session: session)); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        engine.properties["time-pos"] = .string("0")
        // The only restart arrives with the file itself; none follows the seek.
        engine.pendingEvents = [.loaded, .restarted]; player.tick(now: 0)
        for second in 1...40 {
            engine.properties["time-pos"] = .string(String(second)); player.tick(now: Double(second))
            // The clock that runs on from the beginning shows it: no film is heard for long under the black.
            XCTAssertEqual(player.position, second <= 2 ? 100 : Double(second), "second \(second)")
            if second == 4 { XCTAssertEqual(player.curtain.stage, .film) }
        }
        XCTAssertTrue(player.active)
        XCTAssertNil(player.error)
    }

    func testAStreamCutShortStopsInsteadOfAdvancing() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        defer { player.stop() }
        player.settings.set("video.autoNextEpisode", "yes")
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        var starts = 0, stopped: [Double] = []
        player.onAutoNext = { _ in starts += 1 }
        player.onStopped = { _, position, _ in stopped.append(position) }
        func end(at position: String) throws {
            let episode = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object(["Type": .string("Episode")]),
                                       mediaSourceID: "source", playSessionID: "session", startSeconds: 0)
            try player.play(episode, client: EmbyClient(session: session))
            let engine = try XCTUnwrap(player.engine)
            engine.properties = ["duration": .string("1440"), "time-pos": .string(position)]
            engine.pendingEvents = [.loaded]; player.tick()
            engine.properties["eof-reached"] = .bool(true); player.tick()
        }
        try end(at: "700")
        XCTAssertFalse(player.active || player.advancing)
        XCTAssertNotNil(player.error)
        try end(at: "1400")
        XCTAssertFalse(player.active || player.advancing)
        XCTAssertNil(player.error, "A header that promises a little too much says nothing")
        XCTAssertEqual(stopped, [700, 1400], "The place to go on from is kept")
        try end(at: "1438.5")
        XCTAssertTrue(player.advancing)
        for _ in 0..<100 where player.advancing { await Task.yield() }
        XCTAssertEqual(starts, 1)
        XCTAssertNil(player.error)
    }

    func testAFileReadToItsEndWasNotCutShort() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        defer { player.stop() }
        player.settings.set("video.autoNextEpisode", "yes")
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        var starts = 0
        player.onAutoNext = { _ in starts += 1 }
        // A subtitle later than the end of picture and sound makes the file "longer".
        for (read, goesOn) in [("900000000", true), ("400000000", false)] {
            let episode = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object(["Type": .string("Episode")]),
                                       mediaSourceID: "source", playSessionID: "session", startSeconds: 0)
            try player.play(episode, client: EmbyClient(session: session))
            let engine = try XCTUnwrap(player.engine)
            engine.properties = ["duration": .string("1540"), "time-pos": .string("1440"), "file-size": .string("900010000"), "stream-pos": .string(read)]
            engine.pendingEvents = [.loaded]; player.tick()
            engine.properties["eof-reached"] = .bool(true); player.tick()
            XCTAssertEqual(player.advancing, goesOn)
            XCTAssertEqual(player.error == nil, goesOn)
            for _ in 0..<100 where player.advancing { await Task.yield() }
        }
        XCTAssertEqual(starts, 1)
    }

    func testAnEpisodeAskedForAtTheEndIsWaitedForWithoutAutoNext() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        defer { player.stop() }
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let client = try EmbyClient(session: session)
        let episode = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object(["Type": .string("Episode")]),
                                   mediaSourceID: "source", playSessionID: "session", startSeconds: 0)
        var asked = false, handed = 0
        player.successorAsked = { asked }
        player.onAutoNext = { [weak player] _ in handed += 1; try? player?.play(episode, client: client) }
        try player.play(episode, client: client)
        player.engine!.pendingEvents = [.loaded, .ended]; player.tick()
        XCTAssertFalse(player.active || player.advancing, "Nothing was asked for, and none follows by itself")
        asked = true
        try player.play(episode, client: client)
        player.engine!.pendingEvents = [.loaded, .ended]; player.tick()
        XCTAssertTrue(player.advancing)
        for _ in 0..<100 where player.advancing { await Task.yield() }
        XCTAssertEqual(handed, 1)
        XCTAssertTrue(player.active)
    }

    func testOnlyNaturalEpisodeCompletionCanAutoAdvanceAndOnlyOnce() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        defer { player.stop() }
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let client = try EmbyClient(session: session)
        let episode = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:],
                                   item: .object(["Type": .string("Episode")]),
                                   mediaSourceID: "source", playSessionID: "session", startSeconds: 0)
        var starts: [UUID] = []
        player.onAutoNext = { [weak player] id in
            starts.append(id)
            try? player?.play(episode, client: client)
        }
        try player.play(episode, client: client)
        player.engine!.pendingEvents = [.loaded, .ended]; player.tick()
        XCTAssertFalse(player.active, "The existing default stops after this episode")
        player.settings.set("video.autoNextEpisode", "yes")
        try playFixture(player)
        player.engine!.pendingEvents = [.loaded, .ended]; player.tick()
        XCTAssertFalse(player.active, "Movies have no automatic successor")
        try player.play(episode, client: client)
        player.engine!.pendingEvents = [.loaded, .failed]; player.tick()
        XCTAssertFalse(player.active)
        try player.play(episode, client: client)
        player.engine!.pendingEvents = [.loaded, .ended]; player.tick()
        XCTAssertTrue(player.advancing)
        player.stop()
        await Task.yield()
        XCTAssertTrue(starts.isEmpty, "Leaving cancels a queued handoff")
        try player.play(episode, client: client)
        let id = player.playbackGeneration
        player.engine!.pendingEvents = [.loaded]
        player.engine!.properties["eof-reached"] = .bool(true)
        player.tick(); player.tick()
        for _ in 0..<100 where player.advancing { await Task.yield() }
        XCTAssertEqual(starts, [id])
        XCTAssertTrue(player.active)
        XCTAssertNotEqual(player.playbackGeneration, id)
        player.onAutoNext = { _ in }
        player.engine!.pendingEvents = [.loaded, .ended]; player.tick()
        for _ in 0..<100 where player.advancing { await Task.yield() }
        XCTAssertFalse(player.active, "The last episode closes playback")
    }

    func testWhatWasChosenHoldsForTheEpisodesThatFollow() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        defer { player.stop() }
        let client = try EmbyClient(session: EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device"))
        // The server chooses the Chinese subtitles, mpv the first sound; the tracks lie elsewhere in every file.
        func episode(_ id: String, series: String, swapped: Bool = false) throws {
            let tracks = [EmbySubtitleTrack(index: 3, embeddedIndex: swapped ? 2 : 1, title: "简体中文", language: "chi", codec: "ass"),
                          EmbySubtitleTrack(index: 4, embeddedIndex: swapped ? 1 : 2, title: "English", language: "eng", codec: "ass")]
            try player.play(EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:],
                item: .object(["Type": .string("Episode"), "Id": .string(id), "SeriesId": .string(series)]), mediaSourceID: "source", playSessionID: "session",
                startSeconds: 0, subtitleTracks: tracks, defaultSubtitleStreamIndex: 3), client: client)
            func track(_ kind: String, _ id: Int, _ title: String, _ language: String, selected: Bool = false) -> JSONValue {
                .object(["type": .string(kind), "id": .number(Double(id)), "title": .string(title), "lang": .string(language), "codec": .string(kind == "sub" ? "ass" : "aac"), "selected": .bool(selected)])
            }
            player.engine!.properties["track-list"] = .array([track("audio", swapped ? 2 : 1, "国语", "chi", selected: !swapped), track("audio", swapped ? 1 : 2, "日语原声", "jpn", selected: swapped),
                track("sub", swapped ? 2 : 1, "简体中文", "chi"), track("sub", swapped ? 1 : 2, "English", "eng")])
            player.engine!.pendingEvents = [.loaded]; player.tick()
        }
        try episode("1", series: "a")
        XCTAssertEqual(player.engine!.string("sid"), "1"); XCTAssertEqual(player.engine!.string("aid"), "", "Nothing was chosen: mpv's own")
        player.subtitles.select(player.subtitles.options.last); player.selectAudio(player.audioTracks[1]); player.selectRate(1.25); player.selectAspect("zoom")
        try episode("2", series: "a", swapped: true)
        XCTAssertEqual(player.engine!.string("sid"), "1", "English, wherever it lies now")
        XCTAssertEqual(player.engine!.string("aid"), "", "The Japanese sound plays already")
        XCTAssertEqual(player.engine!.string("speed"), "1.25"); XCTAssertEqual(player.rate, 1.25)
        XCTAssertEqual(player.engine!.string("panscan"), "1"); XCTAssertEqual(player.aspect, "zoom")
        try episode("3", series: "a")
        XCTAssertEqual(player.engine!.string("aid"), "2"); XCTAssertEqual(player.engine!.string("sid"), "2")
        player.subtitles.select(nil)
        try episode("4", series: "a")
        XCTAssertEqual(player.engine!.string("sid"), "no", "Turned off is a choice as well")
        // Broken off: 重试 goes on with it.
        player.engine!.pendingEvents = [.failed]; player.tick()
        XCTAssertFalse(player.active)
        try episode("4", series: "a")
        XCTAssertEqual(player.engine!.string("sid"), "no"); XCTAssertEqual(player.rate, 1.25)
        // Another series, and a film chosen anew, begin with the settings.
        try episode("9", series: "b")
        XCTAssertEqual(player.engine!.string("sid"), "1"); XCTAssertEqual(player.rate, 1); XCTAssertEqual(player.aspect, player.settings.value("video.aspect"))
        player.selectRate(2); player.stop()
        try episode("10", series: "b")
        XCTAssertEqual(player.rate, 1)
    }

    func testTheNextEpisodeIsOfferedNearTheEndAndCanBeDeclined() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        defer { player.stop() }
        player.settings.set("video.autoNextEpisode", "yes")
        let client = try EmbyClient(session: EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device"))
        var follows = true, starts = 0
        player.hasSuccessor = { follows }
        player.onAutoNext = { _ in starts += 1 }
        func open(chapters: [JSONValue]? = nil) throws {
            try player.play(EmbyPlayback(url: URL(fileURLWithPath: "/tmp/fixture.mp4"), headers: [:], item: .object(["Type": .string("Episode"), "Id": .string("1")]),
                                         mediaSourceID: "source", playSessionID: "session", startSeconds: 0, chapters: chapters), client: client)
            player.engine!.properties["duration"] = .string("1440")
            player.engine!.pendingEvents = [.loaded]; player.tick()
        }
        func at(_ seconds: Double) { player.engine!.properties["time-pos"] = .string(String(seconds)); player.tick() }
        try open()
        at(1400); XCTAssertNil(player.offer)
        at(1415); XCTAssertEqual(player.offer, .init(seconds: 25))
        follows = false; at(1416); XCTAssertNil(player.offer, "Nothing follows the last episode")
        follows = true; player.settings.set("video.autoNextEpisode", "no")
        at(1417); XCTAssertEqual(player.offer, .init(seconds: nil), "It waits for the viewer")
        player.settings.set("video.autoNextEpisode", "yes")
        at(1418); player.declineOffer(); XCTAssertNil(player.offer)
        at(1430); XCTAssertNil(player.offer)
        player.engine!.properties["time-pos"] = .string("1440"); player.engine!.properties["eof-reached"] = .bool(true); player.tick()
        XCTAssertFalse(player.active || player.advancing, "Declined: the film ends and nothing follows")
        // The server's mark for the credits goes first, and a new film knows nothing of the refusal.
        try open(chapters: [.object(["MarkerType": .string("CreditsStart"), "StartPositionTicks": .number(13_300_000_000)])])
        at(1335); XCTAssertEqual(player.offer, .init(seconds: 105))
        XCTAssertEqual(player.marks, [1330])
        player.engine!.properties["time-pos"] = .string("1440"); player.engine!.properties["eof-reached"] = .bool(true); player.tick()
        XCTAssertTrue(player.advancing); XCTAssertNil(player.offer)
        for _ in 0..<100 where player.advancing { await Task.yield() }
        XCTAssertEqual(starts, 1)
    }

    func testAudioConfirmsMPVSelectionAndRejectsStaleTracks() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        try playFixture(player); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        func tracks(_ selected: Double) -> JSONValue {
            .array([.object(["type": .string("sub"), "id": .number(5)]),
                    .object(["type": .string("audio"), "id": .number(2), "selected": .bool(selected == 2)]),
                    .object(["type": .string("audio"), "id": .number(7), "title": .string("原声"), "codec": .string("aac"),
                             "demux-channel-count": .number(6), "ff-index": .number(22), "selected": .bool(selected == 7)]),
                    .object(["type": .string("audio"), "id": .number(7)]),
                    .object(["type": .string("audio"), "id": .number(2.5)])])
        }
        engine.properties["track-list"] = tracks(2)
        engine.pendingEvents = [.loaded]; player.tick()
        XCTAssertEqual(player.audioTracks.map(\.id), [2, 7])
        let track = try XCTUnwrap(player.audioTracks.last)
        XCTAssertEqual(track.title, "原声")
        XCTAssertEqual(track.detail, "AAC · 6 声道")
        player.selectAudio(track); player.tick()
        XCTAssertEqual(engine.string("aid"), "7")
        XCTAssertEqual(player.pendingAudioID, 7)
        XCTAssertEqual(player.audioTracks.first(where: \.selected)?.id, 2)
        engine.properties["track-list"] = tracks(7); player.tick()
        XCTAssertEqual(player.audioTracks.first(where: \.selected)?.id, 7)
        XCTAssertNil(player.pendingAudioID)
        let now = ProcessInfo.processInfo.systemUptime
        player.selectAudio(player.audioTracks[0]); player.tick(now: now + 6)
        XCTAssertNil(player.pendingAudioID)
        XCTAssertNotNil(player.mediaError)
        XCTAssertTrue(player.active)
        try playFixture(player)
        let next = try XCTUnwrap(player.engine)
        next.properties["track-list"] = tracks(2)
        next.pendingEvents = [.loaded]; player.tick()
        player.selectAudio(track)
        XCTAssertEqual(next.string("aid"), "")
        XCTAssertNil(player.mediaError)
    }

    func testTheSizeOfSubtitlesIsSeenAtOnceAndKept() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        try playFixture(player); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        engine.pendingEvents = [.loaded]; player.tick()
        XCTAssertEqual(engine.string("sub-scale"), "1.15")
        player.setSubtitleSize("60")
        XCTAssertEqual(Double(engine.string("sub-scale")) ?? 0, 60 / 32 * 1.15, accuracy: 0.0001)
        player.setSubtitleSize("999")
        XCTAssertEqual(player.settings.value("subtitles.size"), "60", "Only one of the sizes on offer")
        try playFixture(player)
        XCTAssertEqual(Double(try XCTUnwrap(player.engine).string("sub-scale")) ?? 0, 60 / 32 * 1.15, accuracy: 0.0001, "The next film too")
    }
    func testRateDelayAndChaptersApplyOnlyToOneVideo() throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        player.settings.set("video.audio_delay.normal", "150")
        player.settings.set("video.default_playback_speed", "1.5")
        try playFixture(player); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        engine.properties["duration"] = .string("45")
        engine.properties["chapter-list"] = .array([
            .object(["time": .number(0)]), .object(["time": .number(-1)]),
            .object(["time": .number(21.75), "title": .string("第二章")]), .object(["time": .number(21.75)])
        ])
        engine.pendingEvents = [.loaded]; player.tick()
        XCTAssertEqual(player.chapters.count, 2)
        let rows = TVAudioTrack.read([.object(["type": .string("audio"), "id": .number(1)])], generation: player.playbackGeneration).map(\.row) + player.chapters.map(\.row)
        XCTAssertEqual(Set(rows).count, rows.count, "tracks and chapters stand in one list")
        XCTAssertEqual(player.marks, [21.75], "The line shows where a chapter begins, and nothing at its own beginning")
        XCTAssertEqual(player.rate, 1.5)
        XCTAssertEqual(player.audioDelayMS, 150)
        let chapter = try XCTUnwrap(player.chapters.last)
        player.jump(to: chapter)
        XCTAssertEqual(engine.commands.last, ["seek", "21.75", "absolute+exact"])
        let epoch = player.danmakuEpoch
        player.selectRate(1.25); player.selectRate(.infinity); player.selectRate(9)
        XCTAssertEqual(engine.string("speed"), "1.25")
        XCTAssertEqual(player.rate, 1.25)
        XCTAssertGreaterThan(player.danmakuEpoch, epoch)
        player.setAudioDelay(milliseconds: -100); player.setAudioDelay(milliseconds: 5001)
        XCTAssertEqual(engine.string("audio-delay"), "-0.1")
        XCTAssertEqual(player.audioDelayMS, -100)
        try playFixture(player)
        let next = try XCTUnwrap(player.engine)
        next.pendingEvents = [.loaded]; player.tick()
        XCTAssertEqual(player.rate, 1.5)
        XCTAssertEqual(player.audioDelayMS, 150)
        XCTAssertTrue(player.chapters.isEmpty)
        player.jump(to: chapter)
        XCTAssertFalse(next.commands.contains { $0.first == "seek" })
    }
    func testMultichannelOutputIsRequestedAndRenegotiatedOnRouteChange() async throws {
        let audio = AVAudioSession.sharedInstance()
        audio.supportsMultichannelContent = false; audio.preferredOutputChannels = 0; audio.maximumOutputNumberOfChannels = 6
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        try playFixture(player); defer { player.stop() }
        XCTAssertTrue(audio.supportsMultichannelContent, "5.1/7.1 must reach the route for spatial audio")
        XCTAssertEqual(audio.preferredOutputChannels, 6)
        audio.preferredOutputChannels = 0; audio.maximumOutputNumberOfChannels = 2
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
                                        userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue])
        for _ in 0..<50 where player.engine?.commands.contains(["ao-reload"]) != true { await Task.yield() }
        XCTAssertEqual(player.engine?.commands.filter { $0 == ["ao-reload"] }.count, 1, "a new route reopens the audio output")
        XCTAssertEqual(audio.preferredOutputChannels, 2)
    }
    /// All the sound is decoded in a film's last seconds: a new output gets some only from a film read again.
    func testANewRouteInTheLastSecondsReadsTheFilmAgain() async throws {
        let player = TVPlaybackController(arguments: ["--tv-fixture"])
        try playFixture(player); defer { player.stop() }
        let engine = try XCTUnwrap(player.engine)
        engine.properties.merge(["current-ao": .string("avfoundation"), "seekable": .bool(true), "audio-pts": .string("12.5")]) { $1 }
        func newRoute() async -> [[String]] {
            engine.commands = []
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
                                            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
            for _ in 0..<50 where engine.commands.isEmpty { await Task.yield() }
            return engine.commands
        }
        var asked = await newRoute(); XCTAssertEqual(asked, [["ao-reload"]], "in the middle the sound goes on by itself")
        engine.properties["audio-pts"] = nil
        asked = await newRoute(); XCTAssertEqual(asked, [["ao-reload"], ["seek", "0", "relative+exact"]])
        engine.properties["eof-reached"] = .bool(true)
        asked = await newRoute(); XCTAssertEqual(asked, [["ao-reload"]], "a film that is over stays there")
    }
    func testFreshDefaultIsNativeWithoutPersistingOrReducingDrawable() throws {
        try withPreference(nil) {
            let player = TVPlaybackController(arguments: [])
            XCTAssertEqual(player.qualityPreset, "native")
            player.surface.metal.drawableSize = CGSize(width: 3840, height: 2160)
            try playFixture(player); defer { player.stop() }
            XCTAssertEqual(player.engine?.appliedQuality, native)
            XCTAssertNil(UserDefaults.standard.object(forKey: "tv.qualityPreset"))
            XCTAssertEqual(player.playbackProbe()["drawableSize"], .object(["width": .number(3840), "height": .number(2160)]))
            XCTAssertEqual(player.playbackProbe()["scalers"], .object(["scale": .string("bilinear"), "cscale": .string("bilinear"), "dscale": .string("bilinear")]))
        }
    }
    func testFixtureQualityDoesNotReadOrOverwriteInstalledPreference() throws {
        try withPreference("tigerest-default") {
            let player = TVPlaybackController(arguments: ["--tv-fixture"])
            XCTAssertEqual(player.qualityPreset, "native")
            player.selectQuality("tv-balanced")
            XCTAssertEqual(player.qualityPreset, "tv-balanced")
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "tigerest-default")
        }
    }
    func testLightweightSelectionSurvivesRelaunchAndKeepsFourKOutput() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            player.surface.metal.drawableSize = CGSize(width: 3840, height: 2160)
            try playFixture(player); defer { player.stop() }
            XCTAssertEqual(player.qualityPreset, "tv-balanced")
            XCTAssertEqual(player.engine?.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
            XCTAssertEqual(player.engine?.appliedQuality["deband"], "no")
            XCTAssertEqual(player.surface.metal.drawableSize, CGSize(width: 3840, height: 2160))
        }
    }
    func testDesktopLightweightNativeRoundTripClearsHeavyProcessing() throws {
        try withPreference("tigerest-default") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            let engine = try XCTUnwrap(player.engine)
            player.selectQuality("tv-balanced")
            XCTAssertEqual(player.qualityPreset, "tv-balanced")
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "tv-balanced")
            XCTAssertEqual(engine.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
            XCTAssertEqual(engine.appliedQuality["cscale"], "bilinear")
            player.selectQuality("native")
            XCTAssertEqual(engine.appliedQuality, native)
            player.selectQuality("tigerest-default")
            XCTAssertEqual(engine.appliedQuality, desktop)
        }
    }
    private func sample(_ player: TVPlaybackController, at time: Double, position: Double? = nil,
                        drops: Double = 0, decoderDrops: Double = 0, fps: Double = 24,
                        paused: Bool = false, buffering: Bool = false) {
        let engine = player.engine!
        engine.properties["time-pos"] = .string(String(position ?? time))
        engine.properties["estimated-vf-fps"] = .string(String(fps))
        engine.properties["frame-drop-count"] = .string(String(drops))
        engine.properties["decoder-frame-drop-count"] = .string(String(decoderDrops))
        engine.properties["pause"] = .bool(paused)
        engine.properties["paused-for-cache"] = .bool(buffering)
        player.tick(now: time)
    }
    func testHighFrameRateAutomaticallyReducesOnlyEffectiveLightweightQuality() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.surface.metal.drawableSize = CGSize(width: 3840, height: 2160)
            player.engine!.pendingEvents = [.loaded]
            for second in 0...4 { sample(player, at: Double(second), fps: 60) }
            XCTAssertEqual(player.engine!.appliedQuality, native)
            XCTAssertEqual(player.qualityPreset, "tv-balanced")
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "tv-balanced")
            XCTAssertEqual(player.playbackProbe()["effectiveQualityPreset"].string, "native")
            XCTAssertEqual(player.surface.metal.drawableSize, CGSize(width: 3840, height: 2160))
            XCTAssertTrue(player.qualityMessage.contains("流畅"))
            let resets = player.engine!.resets
            for second in 5...20 { sample(player, at: Double(second), fps: 24) }
            XCTAssertEqual(player.engine!.resets, resets, "Do not oscillate back into the expensive shader")
        }
    }
    func testSustainedRenderDropsReduceLightweightAndNewEpisodeRetriesIt() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.engine!.pendingEvents = [.loaded]
            for second in 0...15 { sample(player, at: Double(second), drops: Double(second * 3)) }
            XCTAssertEqual(player.engine!.appliedQuality, native)
            XCTAssertEqual(player.qualityPreset, "tv-balanced")
            try playFixture(player)
            XCTAssertEqual(player.engine!.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
            XCTAssertEqual(player.playbackProbe()["effectiveQualityPreset"].string, "tv-balanced")
        }
    }
    func testFramesDroppedForSpeedAloneKeepLightweight() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            defer { player.stop() }
            for (rate, fps, kept) in [(3.0, 24.0, true), (4.0, 24.0, true), (1.5, 24.0, false), (1.25, 60.0, false)] {
                try playFixture(player)
                let engine = try XCTUnwrap(player.engine)
                engine.pendingEvents = [.loaded]; player.tick(now: 0)
                player.selectRate(rate)
                for second in 0...20 { sample(player, at: Double(second), position: Double(second) * rate, drops: Double(second * 12), fps: fps) }
                XCTAssertEqual(engine.appliedQuality != native, kept, "\(rate) × \(fps)")
                // Back at normal speed the guard still works.
                player.selectRate(1)
                for second in 21...40 { sample(player, at: Double(second), position: Double(second + 60), drops: Double(second * 12), fps: fps) }
                XCTAssertEqual(engine.appliedQuality, native, "\(rate) × \(fps)")
            }
        }
    }
    func testStartupPauseCacheSeekAndDecoderDropsDoNotTriggerReduction() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.engine!.pendingEvents = [.loaded]
            for second in 0...4 { sample(player, at: Double(second), drops: Double(second * 20)) }
            for second in 5...10 { sample(player, at: Double(second), position: 4, drops: 200, paused: true) }
            for second in 11...16 { sample(player, at: Double(second), position: 4, drops: 300, buffering: true) }
            player.seek(by: 60)
            player.engine!.pendingEvents = [.restarted]
            for second in 17...25 { sample(player, at: Double(second), position: Double(second + 60), drops: 400) }
            for second in 26...40 { sample(player, at: Double(second), position: Double(second + 60), drops: Double(second * 30), decoderDrops: Double(second)) }
            XCTAssertEqual(player.engine!.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
        }
    }
    func testOneBadWindowCounterResetAndUnknownFPSKeepLightweight() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.engine!.pendingEvents = [.loaded]
            for second in 0...8 { sample(player, at: Double(second), drops: second >= 7 ? 12 : 0, fps: 0) }
            for second in 9...20 { sample(player, at: Double(second), drops: 12, fps: 0) }
            for second in 21...35 { sample(player, at: Double(second), drops: 0, fps: 24) }
            XCTAssertEqual(player.engine!.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
        }
    }
    func testExplicitFullPresetIsNeverAutomaticallyChanged() throws {
        try withPreference("tigerest-default") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.engine!.pendingEvents = [.loaded]
            for second in 0...20 { sample(player, at: Double(second), drops: Double(second * 30), fps: 60) }
            XCTAssertEqual(player.engine!.appliedQuality, desktop)
        }
    }
    func testFailedManualChangeAfterAutomaticReductionRestoresEffectiveNative() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.engine!.pendingEvents = [.loaded]
            for second in 0...4 { sample(player, at: Double(second), fps: 60) }
            player.engine!.failingQualityValues = ["scale=ewa_lanczos"]
            player.selectQuality("tigerest-default")
            XCTAssertEqual(player.engine!.appliedQuality, native)
            XCTAssertEqual(player.qualityPreset, "tv-balanced")
            XCTAssertEqual(player.playbackProbe()["effectiveQualityPreset"].string, "native")
        }
    }
    func testAutomaticReductionFailureRestoresLightweightWithoutClaimingSuccess() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            let engine = player.engine!
            engine.pendingEvents = [.loaded]
            engine.failResetCalls = [engine.resets + 1]
            for second in 0...20 { sample(player, at: Double(second), fps: 60) }
            XCTAssertEqual(engine.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
            XCTAssertEqual(player.playbackProbe()["effectiveQualityPreset"].string, "tv-balanced")
            XCTAssertTrue(player.qualityMessage.contains("未能"))
            XCTAssertFalse(engine.closed)
        }
    }
    func testFailedAutomaticReductionAndRestoreStopPlayback() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            let engine = player.engine!
            engine.pendingEvents = [.loaded]
            engine.failQuality = true
            sample(player, at: 0, fps: 60)
            sample(player, at: 1, fps: 60)
            XCTAssertTrue(engine.closed)
            XCTAssertFalse(player.active)
            XCTAssertNotNil(player.error)
            XCTAssertFalse(player.qualityMessage.contains("已降低"))
        }
    }
    func testSingleHighFPSReadingAfterSeekDoesNotReduceQuality() throws {
        try withPreference("tv-balanced") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            player.engine!.pendingEvents = [.loaded]
            for second in 0...10 { sample(player, at: Double(second)) }
            player.seek(by: 60)
            player.engine!.pendingEvents = [.restarted]
            sample(player, at: 11, position: 71, drops: 100, fps: 90)
            for second in 12...25 { sample(player, at: Double(second), position: Double(second + 60), drops: 100) }
            XCTAssertEqual(player.engine!.appliedQuality["glsl-shaders"], "/app/shaders/ravu_lite_ar_r3.glsl")
        }
    }
    func testUnknownStoredPreferenceUsesNative() throws {
        try withPreference("obsolete-preset") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            XCTAssertEqual(player.qualityPreset, "native")
            XCTAssertEqual(player.engine?.appliedQuality, native)
        }
    }
    func testExplicitDesktopPreferenceRetainsEveryOptionAndAllThreeShaders() throws {
        try withPreference("tigerest-default") {
            let player = TVPlaybackController(arguments: [])
            XCTAssertEqual(player.qualityPreset, "tigerest-default")
            try playFixture(player); defer { player.stop() }
            XCTAssertEqual(player.engine?.appliedQuality, desktop)
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "tigerest-default")
        }
    }
    func testDesktopNativeRoundTripRestoresCompleteNativeBaseline() throws {
        try withPreference("tigerest-default") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            let engine = try XCTUnwrap(player.engine)
            player.selectQuality("native")
            XCTAssertEqual(engine.appliedQuality, native)
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "native")
            player.selectQuality("tigerest-default")
            XCTAssertEqual(engine.appliedQuality, desktop)
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "tigerest-default")
            player.selectQuality("native")
            XCTAssertEqual(engine.appliedQuality, native)
        }
    }
    func testStartupDesktopFailureAppliesActualNativeBeforeLoad() throws {
        try withPreference("tigerest-default") {
            MPVEngine.failingNewQualityValues = ["scale=ewa_lanczos"]
            defer { MPVEngine.failingNewQualityValues = [] }
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            XCTAssertEqual(player.qualityPreset, "native")
            XCTAssertEqual(player.engine?.appliedQuality, native)
            XCTAssertEqual(player.engine?.actions.last, "loadfile")
            XCTAssertTrue(player.qualityMessage.contains("原生"))
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "tigerest-default")
        }
    }
    func testNativeStartupFailureDoesNotStartWithFalseNativeLabel() throws {
        try withPreference("native") {
            MPVEngine.failNewQuality = true
            defer { MPVEngine.failNewQuality = false }
            let player = TVPlaybackController(arguments: [])
            XCTAssertThrowsError(try playFixture(player))
            XCTAssertFalse(player.active)
            XCTAssertNil(player.engine)
        }
    }
    func testFailedDesktopSelectionRestoresAllNativeSettings() throws {
        try withPreference("native") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            let engine = try XCTUnwrap(player.engine)
            engine.failingQualityValues = ["scale=ewa_lanczos"]
            player.selectQuality("tigerest-default")
            XCTAssertEqual(player.qualityPreset, "native")
            XCTAssertEqual(engine.appliedQuality, native)
            XCTAssertTrue(player.qualityMessage.contains("已恢复"))
            XCTAssertEqual(UserDefaults.standard.string(forKey: "tv.qualityPreset"), "native")
        }
    }
    func testFailedDesktopRestoreFallsBackToActualNative() throws {
        try withPreference("tigerest-default") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player); defer { player.stop() }
            let engine = try XCTUnwrap(player.engine)
            engine.failResetCalls = [engine.resets + 1]
            engine.failingQualityValues = ["scale=ewa_lanczos"]
            player.selectQuality("native")
            XCTAssertEqual(player.qualityPreset, "native")
            XCTAssertEqual(engine.appliedQuality, native)
            XCTAssertFalse(engine.closed)
            XCTAssertTrue(player.qualityMessage.contains("已切换原生"))
        }
    }
    func testFailedNativeRecoveryStopsRatherThanClaimingSuccess() throws {
        try withPreference("native") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player)
            let engine = try XCTUnwrap(player.engine)
            engine.failQuality = true
            player.selectQuality("tigerest-default")
            XCTAssertTrue(engine.closed)
            XCTAssertFalse(player.active)
            XCTAssertNotNil(player.error)
            XCTAssertFalse(player.qualityMessage.contains("已恢复"))
        }
    }
    func testProbeContainsPerformanceEvidenceWithoutMediaOrPaths() throws {
        let player = TVPlaybackController(arguments: ["--tv-playback-probe"]), engine = try MPVEngine()
        engine.properties = [
            "video-params/w": .string("3840"), "video-params/h": .string("2160"), "video-codec": .string("hevc"),
            "frame-drop-count": .string("2"), "decoder-frame-drop-count": .string("0"),
            "path": .string("https://secret.example/movie?token=credential"), "media-title": .string("SECRET TITLE"),
            "glsl-shaders": .array([.string("/app/shaders/ravu.glsl")]),
            "vo-passes": .object(["fresh": .array([
                .object(["desc": .string("[KrigBilateral] Upscaling UV")]),
                .object(["desc": .string("https://secret.example/shader?token=credential /private/app/shader")])
            ])])
        ]
        player.engine = engine
        player.surface.metal.drawableSize = CGSize(width: 3840, height: 2160)
        let probe = player.playbackProbe()
        XCTAssertEqual(probe["videoParams"]["width"].number, 3840)
        XCTAssertEqual(probe["frame-drop-count"].number, 2)
        XCTAssertEqual(probe["cache"]["percent"], .null)
        XCTAssertEqual(probe["variant"], .null)
        XCTAssertEqual(probe["glsl-shaders"].array, [.string("ravu.glsl")])
        XCTAssertEqual(probe["vo-passes"]["fresh"].array?.first, .string("[KrigBilateral] Upscaling UV"))
        let encoded = String(decoding: try JSONEncoder().encode(probe), as: UTF8.self)
        for secret in ["secret.example", "credential", "SECRET TITLE", "/private", "/app"] { XCTAssertFalse(encoded.contains(secret)) }
    }
    /// The title on screen is cleaned of a file name; danmaku, reports and the
    /// way back still get the item as the server named it.
    func testAFileNameIsOnlyCleanedOnTheScreen() throws {
        let player = TVPlaybackController(arguments: [])
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        func item(_ name: String, type: String = "Episode") -> JSONValue {
            .object(["Type": .string(type), "Name": .string(name), "SeriesName": .string("灯火之海"), "ParentIndexNumber": .number(1), "IndexNumber": .number(2)])
        }
        // The local fixture loads and stops without a server to report to.
        let local = TVPlaybackController(arguments: ["--tv-fixture"])
        var stopped: [JSONValue] = []
        local.onStopped = { item, _, _ in stopped.append(item) }
        for (name, title) in [("灯火之海 (2023) [tmdbid=100001] S01E02 第02集 - 冬日的约定 1080p.mkv", "S01E02 · 冬日的约定"),
                              ("Sea.of.Lamps.S01E02.1080p.WEB-DL.x265-GROUP.mkv", "S01E02 · 第 2 集"), ("冬日  的约定", "S01E02 · 冬日  的约定")] {
            let playback = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/second.mp4"), headers: [:], item: item(name), mediaSourceID: "next", playSessionID: "next", startSeconds: 0)
            try player.play(playback, client: EmbyClient(session: session), session: session)
            XCTAssertEqual(player.title, title)
            XCTAssertEqual(player.danmaku?.matched, item(name), "Danmaku are matched by the server's own name")
            try local.play(playback, client: EmbyClient(session: session))
            XCTAssertEqual(local.title, title)
            local.engine!.pendingEvents = [.loaded]; local.tick(); local.stop()
            XCTAssertEqual(stopped.last, item(name), "What was played is handed back with the server's own name")
        }
    }
    func testEpisodeReplacementClosesOldEngineAndDiscardsPendingSubtitles() throws {
        let player = TVPlaybackController(arguments: [])
        let session = EmbySession(serverURL: "https://fixture.example", userID: "user", accessToken: "fixture", deviceID: "device")
        let client = try EmbyClient(session: session)
        let subtitle = EmbySubtitleTrack(index: 5, externalURL: URL(string: "https://fixture.example/first.srt"), title: "旧集字幕", isExternal: true)
        let first = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/first.mp4"), headers: [:],
            item: .object(["Name": .string("第一集"), "ParentIndexNumber": .number(1), "IndexNumber": .number(1)]),
            mediaSourceID: "first", playSessionID: "first", startSeconds: 0, subtitleTracks: [subtitle])
        try player.play(first, client: client)
        let oldEngine = try XCTUnwrap(player.engine), oldGeneration = player.playbackGeneration, oldDanmakuEpoch = player.danmakuEpoch
        player.subtitles.fileLoaded()
        let stale = try XCTUnwrap(player.subtitles.options.first)
        player.subtitles.select(stale)
        XCTAssertTrue(player.subtitles.isLoading)
        let next = EmbyPlayback(url: URL(fileURLWithPath: "/tmp/second.mp4"), headers: [:],
            item: .object(["Name": .string("第二集"), "ParentIndexNumber": .number(1), "IndexNumber": .number(2)]),
            mediaSourceID: "next", playSessionID: "next", startSeconds: 0)
        var activeChanges: [Bool] = []
        let observation = player.$active.dropFirst().sink { activeChanges.append($0) }
        defer { observation.cancel() }
        try player.play(next, client: client)
        defer { player.stop() }
        let newEngine = try XCTUnwrap(player.engine)
        XCTAssertTrue(oldEngine.closed)
        XCTAssertFalse(newEngine === oldEngine)
        XCTAssertNotEqual(player.playbackGeneration, oldGeneration)
        XCTAssertGreaterThan(player.danmakuEpoch, oldDanmakuEpoch)
        XCTAssertEqual(player.title, "S01E02 · 第二集")
        XCTAssertTrue(player.active)
        XCTAssertFalse(activeChanges.contains(false), "Replacing an episode must keep the full-screen player presented")
        XCTAssertFalse(player.subtitles.isReady)
        XCTAssertFalse(player.subtitles.isLoading)
        XCTAssertTrue(player.subtitles.options.isEmpty)
        player.subtitles.fileLoaded(); player.subtitles.select(stale); player.subtitles.update()
        XCTAssertEqual(newEngine.string("sid"), "no")
        XCTAssertFalse(newEngine.commands.contains { $0.first == "sub-add" })
    }
    func testExplicitStopInvalidatesPendingEpisodeGeneration() throws {
        let player = TVPlaybackController(arguments: [])
        try playFixture(player)
        let requestGeneration = player.playbackGeneration
        player.stop()
        XCTAssertNotEqual(player.playbackGeneration, requestGeneration)
        XCTAssertFalse(player.active)
        XCTAssertNil(player.engine)
        XCTAssertFalse(player.subtitles.isReady)
    }
    func testFailedEpisodeReplacementDoesNotLeaveAnEmptyPlayerPresented() throws {
        try withPreference("native") {
            let player = TVPlaybackController(arguments: [])
            try playFixture(player)
            let oldEngine = try XCTUnwrap(player.engine)
            MPVEngine.failNewQuality = true
            defer { MPVEngine.failNewQuality = false }
            XCTAssertThrowsError(try playFixture(player))
            XCTAssertTrue(oldEngine.closed)
            XCTAssertFalse(player.active)
            XCTAssertNil(player.engine)
            XCTAssertFalse(player.subtitles.isReady)
        }
    }
}
