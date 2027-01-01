import XCTest

@MainActor
final class TVNavigationTests: XCTestCase {
    /// Runs only against an explicitly supplied isolated server/account.
    func testIsolatedJellyfinLoginAndPlayback() throws {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["TIGEREST_JELLYFIN_URL"],
              let user = env["TIGEREST_JELLYFIN_USER"],
              let password = env["TIGEREST_JELLYFIN_PASSWORD"],
              let bundle = env["TIGEREST_JELLYFIN_TEST_BUNDLE"],
              bundle.hasPrefix("top.tigerest.theater.tv."), !bundle.hasSuffix(".") else {
            throw XCTSkip("An isolated Jellyfin account and separately signed TV test bundle are required")
        }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: bundle); app.launch()
        if app.buttons["tv.logout"].waitForExistence(timeout: 3) {
            try signOut(app)
        }
        try select("tv.mode.selfHosted", in: app)
        func enter(_ element: XCUIElement, value: String) throws {
            XCTAssertTrue(element.waitForExistence(timeout: 10))
            for _ in 0..<12 {
                if element.hasFocus { break }
                let current = app.descendants(matching: .any).allElementsBoundByIndex.first { $0.hasFocus }
                XCUIRemote.shared.press((current?.frame.midY ?? 0) < element.frame.midY ? .down : .up)
            }
            XCTAssertTrue(element.hasFocus)
            XCUIRemote.shared.press(.select)
            element.typeText(value)
            XCUIRemote.shared.press(.menu)
        }
        try enter(app.textFields["tv.login.server"], value: url)
        try enter(app.textFields["tv.login.username"], value: user)
        try enter(app.secureTextFields["tv.login.password"], value: password)
        try select("tv.login.submit", in: app)
        let hero = app.buttons["tv.home.hero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 30), app.debugDescription)
        if let itemTitle = env["TIGEREST_JELLYFIN_TEST_ITEM_TITLE"] {
            if let libraryID = env["TIGEREST_JELLYFIN_TEST_LIBRARY_ID"] {
                try focus("tv.library." + libraryID, in: app)
            }
            if let itemID = env["TIGEREST_JELLYFIN_TEST_ITEM_ID"] {
                // Resume history can change the first hero between runs.
                // Focus the explicitly supplied media card before opening it.
                try focus("tv.item." + itemID, in: app)
                expect("The selected test card previews the intended item", timeout: 30) { hero.label.contains(itemTitle) }
                try select("tv.home.hero", in: app)
            } else {
                expect("The selected test library previews the intended item", timeout: 30) { hero.label.contains(itemTitle) }
                try select("tv.home.hero", in: app)
            }
        } else {
            XCTAssertTrue(hero.label.contains("同名验收作品"))
            let movies = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.library.' AND label CONTAINS 'Movies'")).firstMatch
            XCTAssertTrue(movies.exists)
            try select(movies.identifier, in: app)
            let movie = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv.item.' AND label CONTAINS %@", "同名验收作品")).firstMatch
            XCTAssertTrue(movie.waitForExistence(timeout: 10))
            try select(movie.identifier, in: app)
        }
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 10))
        try select("tv.play", in: app)
        expect("Real Jellyfin playback advances through MPV", timeout: 45) { self.position(in: app) >= 2 }
        XCUIRemote.shared.press(.playPause)
        expect("Remote pauses real server playback") { app.buttons["tv.player.pause"].label.contains("播放") }
        let paused = position(in: app)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertLessThanOrEqual(abs(position(in: app) - paused), 1)
        let frame = XCTAttachment(screenshot: app.screenshot()); frame.name = "isolated-jellyfin-tv-frame"; frame.lifetime = .keepAlways; add(frame)
        try select("tv.player.forward", in: app)
        expect("Seek advances the real player by ten seconds") { self.position(in: app) >= paused + 9 }
        let sought = position(in: app)
        try select("tv.player.subtitles", in: app)
        try select("tv.subtitles.off", in: app)
        expect("Real-server subtitles can be disabled") { (app.buttons["tv.subtitles.off"].value as? String) == "已选择" }
        XCUIRemote.shared.press(.menu)
        expect("Subtitle panel finishes dismissing before the next remote command") { !app.buttons["tv.subtitles.off"].exists && app.buttons["tv.player.pause"].exists }
        XCUIRemote.shared.press(.playPause)
        expect("Remote resumes real server playback", timeout: 10) { self.position(in: app) >= sought + 2 }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.resume"].waitForExistence(timeout: 10))
        try signOut(app)
        XCTAssertTrue(app.buttons["tv.mode.selfHosted"].waitForExistence(timeout: 5))
    }

    func testRememberedServersSwitchAndRetainSessions() throws {
        let env = ProcessInfo.processInfo.environment
        guard let bundle = env["TIGEREST_JELLYFIN_TEST_BUNDLE"], bundle.hasPrefix("top.tigerest.theater.tv."),
              let a = env["TIGEREST_JELLYFIN_URL"], let userA = env["TIGEREST_JELLYFIN_USER"], let passwordA = env["TIGEREST_JELLYFIN_PASSWORD"],
              let b = env["TIGEREST_SECOND_URL"], let userB = env["TIGEREST_SECOND_USER"], let passwordB = env["TIGEREST_SECOND_PASSWORD"] else {
            throw XCTSkip("Two isolated servers and an independent validation bundle are required")
        }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: bundle); app.launch()
        if app.buttons["tv.logout"].waitForExistence(timeout: 3) { try signOut(app) }
        func enter(_ field: XCUIElement, _ value: String) throws {
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            for _ in 0..<16 {
                if field.hasFocus { break }
                let current = app.descendants(matching: .any).allElementsBoundByIndex.first { $0.hasFocus }
                XCUIRemote.shared.press((current?.frame.midY ?? 0) < field.frame.midY ? .down : .up)
            }
            XCTAssertTrue(field.hasFocus); XCUIRemote.shared.press(.select)
            field.typeText(value); XCUIRemote.shared.press(.menu)
        }
        func login(_ url: String, _ user: String, _ password: String) throws {
            try enter(app.textFields["tv.login.server"], url)
            try enter(app.textFields["tv.login.username"], user)
            try enter(app.secureTextFields["tv.login.password"], password)
            try select("tv.login.submit", in: app)
            XCTAssertTrue(app.buttons["tv.home.hero"].waitForExistence(timeout: 30))
            expect("The server picker closes after successful login") { !app.buttons["tv.servers.cancel"].exists }
        }
        func key(_ url: String) -> String { "custom:" + (url.hasSuffix("/") ? url : url + "/") }
        try select("tv.mode.selfHosted", in: app); try login(a, userA, passwordA)
        try select("tv.servers", in: app)
        XCTAssertTrue(app.buttons["tv.server.connect." + key(a)].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["tv.server.remove." + key(a)].exists)
        try select("tv.servers.add", in: app); try login(b, userB, passwordB)
        try select("tv.servers", in: app)
        try select("tv.server.connect." + key(a), in: app)
        expect("A cached session returns without credentials", timeout: 30) { !app.buttons["tv.servers.cancel"].exists && app.buttons["tv.home.hero"].exists }
        try select("tv.servers", in: app)
        try select("tv.server.edit." + key(b), in: app)
        XCTAssertTrue(app.textFields["tv.login.server"].waitForExistence(timeout: 5))
        XCTAssertTrue((app.textFields["tv.login.server"].value as? String)?.hasPrefix(b) == true)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.server.connect." + key(a)].waitForExistence(timeout: 5))
        try select("tv.server.remove." + key(b), in: app)
        let confirm = app.buttons["确认移除"]; XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        try select("确认移除", in: app)
        expect("Removal only removes the remembered record") { !app.buttons["tv.server.connect." + key(b)].exists }
        try select("tv.servers.cancel", in: app)
        XCTAssertTrue(app.buttons["tv.home.hero"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["tv.home.hero"].waitForExistence(timeout: 30))
        try select("tv.servers", in: app)
        XCTAssertTrue(app.buttons["tv.server.connect." + key(a)].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tv.server.connect." + key(b)].exists)
        try select("tv.servers.cancel", in: app)
    }

    func testFixtureBrowseSeasonsAndEpisodes() throws {
        let app = launchFixture()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        let episode = app.buttons["tv.item.fixture.episode.1"]
        XCTAssertTrue(episode.waitForExistence(timeout: 5))
        XCTAssertTrue(episode.label.contains("S01E01"))
        try select("tv.item.fixture.episode.1", in: app)
        XCTAssertTrue(app.buttons["tv.resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(episode.waitForExistence(timeout: 5))
        expect("Returning from details restores focus to the selected episode") { episode.hasFocus }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.item.fixture.season"].waitForExistence(timeout: 5))
    }

    func testHomePreviewAndQualityPanel() throws {
        let app = launchFixture()
        let hero = app.buttons["tv.home.hero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(hero.label.contains("星海远航"))
        XCUIRemote.shared.press(.down)
        expect("Moving focus previews the next library without navigating") {
            app.buttons["tv.library.fixture.series"].hasFocus && hero.label.contains("星海纪事")
        }
        XCTAssertFalse(app.buttons["tv.back"].exists)
        try select("tv.home.hero", in: app)
        XCTAssertTrue(app.buttons["tv.item.fixture.season"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        let poster = app.buttons["tv.item.fixture.show"]
        XCTAssertTrue(poster.waitForExistence(timeout: 5), app.debugDescription)
        expect("Returning from a home recommendation restores the library poster wall") { poster.hasFocus }
        XCTAssertFalse(hero.exists)
        try select("tv.quality", in: app)
        XCTAssertTrue(app.buttons["tv.quality.default"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tv.quality.native"].exists)
        try select("tv.quality.balanced", in: app)
        XCTAssertTrue(app.staticTexts["已选择轻量增强"].exists)
        try select("tv.quality.native", in: app)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(poster.waitForExistence(timeout: 5), app.debugDescription)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(hero.waitForExistence(timeout: 5), app.debugDescription)
    }

    /// 播放设置 outside playback: a choice shows on its row, and native
    /// interpolation reaches the engine as the tvOS filter. Simulators have no
    /// frame processors and keep the video's frames, saying so; nothing may be
    /// refused by the engine.
    func testPlaybackSettingsReachTheEngine() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.quality", in: app)
        let row = app.buttons["tv.setting.video.nativeInterpolation"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("关闭"), row.label)
        try select("tv.setting.video.nativeInterpolation", in: app)
        XCTAssertTrue(app.buttons["tv.setting.choice.1"].waitForExistence(timeout: 5), app.debugDescription)
        try select("tv.setting.choice.1", in: app)
        expect("The choice shows on its row") { row.exists && row.label.contains("开启") }
        XCUIRemote.shared.press(.menu)
        try select("tv.play", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 20))
        expect("The local fixture must actually advance through MPV", timeout: 15) { self.position(in: app) >= 1 }
        let notice = app.staticTexts["tv.player.notice"]
        expect("The filter reports why it keeps the frames", timeout: 15) {
            if !notice.exists && app.buttons["tv.player.reveal"].exists { XCUIRemote.shared.press(.down) }
            return notice.exists
        }
        XCTAssertFalse(notice.label.contains("未能应用"), notice.label)
        XCTAssertTrue(notice.label.contains("保持原帧播放"), notice.label)
        XCUIRemote.shared.press(.menu)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
    }

    func testFixturePlaybackPauseAndBack() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.quality", in: app)
        try select("tv.quality.balanced", in: app)
        XCUIRemote.shared.press(.menu)
        try select("tv.play", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 20))
        expect("The local fixture must actually advance through MPV", timeout: 15) { self.position(in: app) >= 1 }
        XCUIRemote.shared.press(.playPause)
        expect("The remote pauses the player") { app.buttons["tv.player.pause"].label.contains("播放") }
        let pausedPosition = position(in: app)
        let advancesWhilePaused = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.position(in: app) > pausedPosition + 1
        }, object: nil)
        advancesWhilePaused.isInverted = true
        wait(for: [advancesWhilePaused], timeout: 2.5)
        XCUIRemote.shared.press(.playPause)
        expect("The remote resumes actual playback", timeout: 10) { self.position(in: app) > pausedPosition + 1 }
        let positionBeforeExit = position(in: app)
        // Back first hides visible controls (since 2.9.4), then leaves playback.
        XCUIRemote.shared.press(.menu)
        if app.buttons["tv.player.reveal"].waitForExistence(timeout: 2) { XCUIRemote.shared.press(.menu) }
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tv.player.pause"].exists)
        XCTAssertFalse(app.buttons["tv.player.reveal"].exists, "Back must leave playback once the controls are hidden")
        let resume = app.buttons["tv.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5), "Stopping playback must immediately expose the updated resume position")
        let resumeClock = resume.label.components(separatedBy: "·").last?.trimmingCharacters(in: .whitespaces) ?? ""
        XCTAssertGreaterThanOrEqual(clockSeconds(resumeClock), positionBeforeExit)
    }

    /// From pressing play the screen is black with a sign on it; the film comes out of it, and so does the page for who goes back.
    func testAFilmStartsInBlackAndTheViewerCanAlwaysLeave() throws {
        let app = launchFixture(media: true, wait: 6)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        let sign = app.descendants(matching: .any)["player.waiting"]
        XCTAssertTrue(sign.waitForExistence(timeout: 2), app.debugDescription)
        XCTAssertEqual(sign.label, "正在加载")
        XCTAssertFalse(app.buttons["tv.player.pause"].exists, "Nothing but the sign stands on the black")
        capture("start-black")
        expect("After some seconds it says what it waits for", timeout: 6) { sign.label.contains("服务器还没有回应") }
        capture("start-black-note")
        XCUIRemote.shared.press(.menu)
        expect("The page comes back") { !sign.exists && app.buttons["tv.play"].hasFocus }
        capture("start-left")
        try select("tv.play", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 15))
        expect("The sign is gone with the first picture") { !sign.exists }
        expect("The film runs", timeout: 10) { self.position(in: app) >= 1 }
        capture("start-film")
    }

    /// Left and right without the controls: a press is ten seconds, a held key goes on, and the film follows once it has rested.
    func testAHeldKeyMovesThroughTheFilm() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 20))
        expect("The film runs", timeout: 15) { self.position(in: app) >= 1 }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.player.reveal"].waitForExistence(timeout: 5), app.debugDescription)
        XCUIRemote.shared.press(.right)
        let line = app.buttons["tv.player.timeline"]
        expect("The line of the film has the focus") { line.exists && line.hasFocus }
        expect("One press is ten seconds and not two of them", timeout: 5) { (10...20).contains(self.position(in: app)) }
        capture("seek-line")
        XCUIRemote.shared.press(.left, forDuration: 2.5)
        expect("Held it goes back to the beginning, and the film goes on from there", timeout: 6) { (0...4).contains(self.position(in: app)) }
        let place = position(in: app)
        expect("It plays", timeout: 8) { self.position(in: app) > place }
        // Back takes the jump back before the film has made it.
        XCUIRemote.shared.press(.right); XCUIRemote.shared.press(.menu)
        XCTAssertTrue(line.waitForExistence(timeout: 3) || app.buttons["tv.player.reveal"].exists, "The film is not left")
        // Down from the line are the buttons.
        try select("tv.player.forward", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].exists)
        capture("seek-buttons")
    }

    func testFixtureLogoutExposesBothServerChoices() throws {
        let app = launchFixture()
        try signOut(app)
        try select("tv.mode.dedicated", in: app)
        XCTAssertTrue(app.textFields["tv.login.username"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["tv.login.password"].exists)
        XCTAssertFalse(app.textFields["tv.login.server"].exists)
        XCUIRemote.shared.press(.menu)
        try select("tv.mode.selfHosted", in: app)
        XCTAssertTrue(app.textFields["tv.login.server"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tv.login.submit"].exists)
    }

    func testIntroRemainsAOnePressActionWithoutTheControlBar() throws {
        let app = launchFixture(media: true, intro: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        let skip = app.buttons["tv.player.skipIntro"]
        XCTAssertTrue(skip.waitForExistence(timeout: 15))
        XCUIRemote.shared.press(.playPause)
        expect("Pause keeps the transport visible") { app.buttons["tv.player.pause"].label.contains("播放") }
        XCUIRemote.shared.press(.menu)
        expect("During the opening the sole action is skip") {
            !app.buttons["tv.player.pause"].exists && skip.exists && skip.hasFocus
        }
        XCUIRemote.shared.press(.select)
        expect("The player returns to a bare video") { !skip.exists && app.buttons["tv.player.reveal"].exists }
        expect("The seek landed in the second chapter") { self.position(in: app) >= 24 }
        try select("tv.player.back", in: app)
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        try select("tv.player.skipIntro", in: app)
        expect("The visible offer uses the same seek") { !skip.exists && self.position(in: app) >= 24 }
    }

    func testRateAudioDelayAndChapterPanel() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        expect("The first chapter is playing", timeout: 15) { self.position(in: app) >= 1 }
        XCUIRemote.shared.press(.playPause)
        expect("Pause keeps controls open") { app.buttons["tv.player.pause"].label.contains("播放") }
        capture("进度条-章节刻度")
        try select("tv.player.options", in: app)
        try select("tv.options.rate.125", in: app)
        expect("MPV reports the selected speed") { (app.buttons["tv.options.rate.125"].value as? String) == "已选择" }
        try select("tv.options.later", in: app)
        expect("Audio is delayed by 50 ms") { app.staticTexts["tv.options.delay"].label.contains("50") }
        try select("tv.options.resetDelay", in: app)
        let second = app.buttons["tv.options.audio.2"]
        XCTAssertTrue(second.waitForExistence(timeout: 5), "Regenerate the two-track fixture before running this test")
        try select("tv.options.audio.2", in: app)
        expect("The second MPV audio track is active") { (second.value as? String) == "已选择" }
        XCUIRemote.shared.press(.menu)
        let options = app.buttons["tv.player.options"]
        expect("Back from options keeps playback and focus") { options.exists && options.hasFocus && options.label.contains("1.25") }
        try select("tv.player.options", in: app)
        try focus("tv.options.audio.2", in: app)
        // The list makes its rows as the remote reaches them; the second chapter is below the screen.
        for _ in 0..<5 where !app.buttons["tv.options.chapter.1"].exists { XCUIRemote.shared.press(.down); Thread.sleep(forTimeInterval: 0.4) }
        try select("tv.options.chapter.1", in: app)
        expect("Chapter selection seeks and closes the panel") { options.exists && self.position(in: app) >= 24 }
    }

    func testEmbeddedSubtitleSelectionAndOff() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 20))
        expect("Subtitle fixture video advances", timeout: 15) { self.position(in: app) >= 1 }
        XCUIRemote.shared.press(.playPause)
        expect("Pause keeps subtitle controls visible") { app.buttons["tv.player.pause"].label.contains("播放") }
        try select("tv.player.subtitles", in: app)
        let track = app.buttons["tv.subtitles.track.1"]
        XCTAssertTrue(track.waitForExistence(timeout: 8), "MPV must expose the real embedded subtitle even without Emby metadata")
        try select("tv.subtitles.track.1", in: app)
        expect("The actual MPV subtitle track is selected") { (track.value as? String) == "已选择" }
        // The time in tenths, and the size, which the picture below shows at once.
        try select("tv.subtitles.later", in: app)
        expect("A tenth of a second later") { app.staticTexts["tv.subtitles.delay"].label.contains("+0.1") }
        try select("tv.subtitles.size.60", in: app)
        expect("The size is chosen") { (app.buttons["tv.subtitles.size.60"].value as? String) == "已选择" }
        capture("字幕面板-时间和字号")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.player.subtitles"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(app.buttons["tv.player.reveal"].waitForExistence(timeout: 10), "Hide the OSD so it cannot cover the rendered subtitle")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Chinese embedded subtitle rendering"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCUIRemote.shared.press(.playPause)
        expect("Pause reveals subtitle controls again") { app.buttons["tv.player.pause"].label.contains("播放") }
        try select("tv.player.subtitles", in: app)
        try select("tv.subtitles.off", in: app)
        expect("Subtitles can be disabled without stopping video") {
            (app.buttons["tv.subtitles.off"].value as? String) == "已选择"
        }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 5))
    }

    func testPlayerEpisodeNavigationKeepsPlaybackAndReturnContext() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.item.fixture.episode.1", in: app)
        try select("tv.play", in: app)
        expect("First episode starts with a real MPV clock", timeout: 20) { self.position(in: app) >= 1 }
        XCUIRemote.shared.press(.playPause)
        expect("Pause holds the controls for the episode action") { app.buttons["tv.player.pause"].label.contains("播放") }
        XCTAssertFalse(app.buttons["tv.player.previous"].isEnabled)
        try select("tv.player.next", in: app)
        expect("Next episode changes the actual playback title", timeout: 15) {
            app.staticTexts["tv.player.title"].label.contains("S01E02")
        }
        expect("The new episode actually advances", timeout: 15) { self.position(in: app) >= 1 }
        XCUIRemote.shared.press(.playPause)
        expect("Pause second episode") { app.buttons["tv.player.pause"].label.contains("播放") }
        XCTAssertFalse(app.buttons["tv.player.next"].isEnabled)
        try select("tv.player.episodes", in: app)
        try select("tv.episodes.item.fixture.episode.1", in: app)
        expect("The episode picker switches back to S01E01", timeout: 15) {
            app.staticTexts["tv.player.title"].label.contains("S01E01")
        }
        XCTAssertTrue(app.buttons["tv.player.pause"].exists)
        // Back first hides visible controls (since 2.9.4), then leaves playback.
        XCUIRemote.shared.press(.menu)
        if app.buttons["tv.player.reveal"].waitForExistence(timeout: 2) { XCUIRemote.shared.press(.menu) }
        expect("Back leaves playback for the episode's details") { !app.buttons["tv.player.reveal"].exists && !app.buttons["tv.player.pause"].exists }
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        expect("Its details are of the episode playing last") { app.staticTexts["tv.detail.title"].label == "启程" }
        XCUIRemote.shared.press(.menu)
        // 3.3.6: the episode list sits under the title of the details, so the
        // card is checked on the season page, where Back lands on it.
        let card = app.buttons["tv.item.fixture.episode.1"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        expect("Back lands on the episode's card in its season") { card.hasFocus }
    }

    /// 选集 over the film opens at the episode that plays, says what was watched, and reads a long season to its end.
    func testTheListOfEpisodesOpensAtTheOneThatPlays() throws {
        let app = launchFixture(media: true, more: ["--tv-fixture-long-season"])
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.detail.nextUp", in: app)
        expect("The episode left half way plays", timeout: 20) { self.position(in: app) >= 1 && app.staticTexts["tv.player.title"].label.contains("S01E200") }
        XCUIRemote.shared.press(.playPause)
        try select("tv.player.episodes", in: app)
        let row = app.buttons["tv.episodes.item.fixture.episode.200"]
        expect("Its row has the focus") { row.exists && row.hasFocus }
        XCTAssertTrue(row.label.contains("正在播放"), row.label)
        capture("episodes-open")
        XCTAssertFalse(app.buttons["tv.episodes.more"].exists)
        XCUIRemote.shared.press(.up)
        let before = app.buttons["tv.episodes.item.fixture.episode.199"]
        expect("The one before it stands above it, though it was read later") { before.exists && before.hasFocus }
        XCTAssertTrue(before.label.contains("已看完"), before.label)
        XCUIRemote.shared.press(.down); XCUIRemote.shared.press(.down)
        expect("And the one after it below") { app.buttons["tv.episodes.item.fixture.episode.201"].hasFocus }
        XCUIRemote.shared.press(.up); XCUIRemote.shared.press(.select)
        expect("The one that plays goes on") { !row.exists && app.staticTexts["tv.player.title"].label.contains("S01E200") }
    }

    /// The clip is 45 seconds long: the card comes at 33.
    func testTheNextEpisodeIsOfferedNearTheEndWithoutTakingTheFocus() throws {
        let app = launchFixture(media: true)
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.item.fixture.episode.1", in: app)
        try select("tv.play", in: app)
        expect("The film runs", timeout: 20) { self.position(in: app) >= 1 }
        let offer = app.buttons["tv.player.offer"], line = app.buttons["tv.player.timeline"]
        XCTAssertFalse(offer.exists)
        XCTAssertTrue(app.buttons["tv.player.reveal"].waitForExistence(timeout: 12), "The controls go by themselves")
        for _ in 0..<3 { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(offer.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(line.hasFocus, "Whoever seeks keeps the line")
        capture("The next episode over the controls")
        XCUIRemote.shared.press(.menu)
        expect("Without the controls the card has the focus") { offer.hasFocus && !line.exists }
        capture("The next episode over the film")
        XCUIRemote.shared.press(.menu)
        expect("Back sends the card away and stays in the film") { !offer.exists && app.buttons["tv.player.reveal"].exists }
        for _ in 0..<2 { XCUIRemote.shared.press(.left) }
        XCTAssertTrue(offer.waitForExistence(timeout: 25), "Going back takes the refusal back")
        if !offer.hasFocus { XCUIRemote.shared.press(.menu) }
        expect("The card has the focus again") { offer.hasFocus }
        XCUIRemote.shared.press(.select)
        expect("The next episode plays", timeout: 20) { self.position(in: app) >= 1 && app.staticTexts["tv.player.title"].label.contains("S01E02") }
        XCTAssertFalse(offer.exists)
    }

    /// The episode that plays stands first among those of a found work, with the focus, however far down the list has it.
    func testTheDanmakuOfALongSeasonAreChosenAtTheEpisodeThatPlays() throws {
        let app = launchFixture(media: true, danmaku: true, more: ["--tv-fixture-long-season"])
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.detail.nextUp", in: app)
        expect("The episode runs", timeout: 20) { self.position(in: app) >= 2 }
        let number = Int(app.staticTexts["tv.player.title"].label.firstMatch(of: /E(\d+)/)?.1 ?? "") ?? 0
        XCTAssertTrue((150...230).contains(number), app.staticTexts["tv.player.title"].label)
        XCUIRemote.shared.press(.down)
        try select("tv.player.danmaku", in: app)
        func row(_ id: String) -> XCUIElement { app.cells.containing(.button, identifier: id).firstMatch }
        let search = row("tv.danmaku.search"), work = row("tv.danmaku.work.0"), episode = row("tv.danmaku.playing")
        XCTAssertTrue(search.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<10 where !search.hasFocus { XCUIRemote.shared.press(.down); Thread.sleep(forTimeInterval: 0.3) }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(work.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where !work.hasFocus { XCUIRemote.shared.press(.down); Thread.sleep(forTimeInterval: 0.3) }
        XCUIRemote.shared.press(.select)
        expect("The row of the playing episode has the focus") { episode.exists && episode.hasFocus }
        Thread.sleep(forTimeInterval: 1.5)
        capture("弹幕选集停在正在播放的一集")
        XCTAssertTrue(episode.hasFocus, "And keeps it")
        XCTAssertTrue(app.buttons["tv.danmaku.playing"].label.contains("第\(number)话"), app.buttons["tv.danmaku.playing"].label)
        XCUIRemote.shared.press(.down)
        expect("All of them follow") { row("tv.danmaku.episode.0").hasFocus }
    }

    func testTheLookOfDanmakuChangesOverTheRunningFilm() throws {
        let app = launchFixture(media: true, danmaku: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.play", in: app)
        expect("The film runs", timeout: 20) { self.position(in: app) >= 3 }
        XCUIRemote.shared.press(.down)
        try select("tv.player.danmaku", in: app)
        let look = app.buttons["tv.danmaku.look"]
        XCTAssertTrue(look.waitForExistence(timeout: 5), app.debugDescription)
        // In a list the row has the focus, not the button in it.
        let row = app.cells.containing(.button, identifier: "tv.danmaku.look").firstMatch
        for _ in 0..<6 where !look.hasFocus && !row.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(look.hasFocus || row.hasFocus, app.debugDescription)
        capture("The danmaku panel")
        XCUIRemote.shared.press(.select)
        let area = app.buttons["tv.danmaku.look.danmaku.displayarea"], size = app.buttons["tv.danmaku.look.danmaku.fontsize"]
        XCTAssertTrue(area.waitForExistence(timeout: 5))
        expect("The first row has the focus") { area.hasFocus }
        XCTAssertEqual(area.value as? String, "20%（默认）")
        capture("Danmaku as they are set")
        for _ in 0..<3 { XCUIRemote.shared.press(.right) }
        expect("Three steps to the right") { (area.value as? String) == "50%" }
        XCUIRemote.shared.press(.down)
        expect("The next row") { size.hasFocus }
        for _ in 0..<8 { XCUIRemote.shared.press(.right) }
        expect("It stops at the last choice") { (size.value as? String) == "80（大）" }
        Thread.sleep(forTimeInterval: 1.5)
        capture("More danmaku, and larger")
        XCUIRemote.shared.press(.select)
        expect("The key goes round") { (size.value as? String) == "30（小）" }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 5), "Back returns to the film with its controls")
        XCTAssertFalse(area.exists)
    }

    func testEpisodeDetailsOfferOtherSeasonsWithoutGrowingBackStack() throws {
        let app = launchFixture()
        try select("tv.library.fixture.series", in: app)
        try select("tv.item.fixture.show", in: app)
        try select("tv.item.fixture.season", in: app)
        try select("tv.item.fixture.episode.1", in: app)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
        try select("tv.detail.season.fixture.season.2", in: app)
        // 3.3.6: the seasons sit under the title; choosing one brings its episodes up.
        let nextSeason = app.buttons["tv.item.fixture.episode.s2.2"]
        XCTAssertTrue(nextSeason.waitForExistence(timeout: 5))
        XCTAssertTrue(nextSeason.label.contains("S02E02"))
        try select("tv.item.fixture.episode.s2.2", in: app)
        // 3.3.6: the page shows the chosen episode from its title down, and
        // 返回 still names the season it came from.
        expect("Choosing a sibling updates the selected episode in place") {
            app.staticTexts["tv.detail.title"].label == "新的航线" && app.staticTexts["tv.header.trail"].label == "返回到 第 1 季"
        }
        expect("Its play button takes the focus") { app.buttons["tv.play"].hasFocus }
        XCUIRemote.shared.press(.down)
        expect("Its card in the list is the current one") { (nextSeason.value as? String) == "当前集" }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Episode details and season selection"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCUIRemote.shared.press(.menu)
        let original = app.buttons["tv.item.fixture.episode.1"]
        XCTAssertTrue(original.waitForExistence(timeout: 5), app.debugDescription)
        expect("One back restores the original episode list and focus") { original.hasFocus }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.item.fixture.season"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.item.fixture.show"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tv.home.hero"].exists)
    }

    #if TV_PERFORMANCE_TEST
    /// Opt-in physical-device load check; never reads Keychain or reports progress.
    func testLightweightSustainedPlayback() throws {
        let app = launchFixture(media: true, probe: true)
        try select("tv.library.fixture.movies", in: app)
        try select("tv.item.fixture.movie", in: app)
        try select("tv.quality", in: app)
        try select("tv.quality.balanced", in: app)
        XCUIRemote.shared.press(.menu)
        try select("tv.play", in: app)
        expect("Fixture starts through the actual TV renderer", timeout: 20) { self.position(in: app) >= 1 }
        for checkpoint in 1...6 {
            Thread.sleep(forTimeInterval: 30)
            XCUIRemote.shared.press(.down)
            XCTAssertTrue(app.buttons["tv.player.pause"].waitForExistence(timeout: 5))
            XCTAssertGreaterThan(position(in: app), checkpoint * 20)
            print("TV lightweight playback checkpoint \(checkpoint) / 6")
            if checkpoint == 3 {
                XCUIRemote.shared.press(.playPause)
                Thread.sleep(forTimeInterval: 2)
                XCUIRemote.shared.press(.playPause)
                try select("tv.player.forward", in: app)
            }
        }
        // A prior physical run disconnected during capture. Keep this timing
        // probe free of captures; visual verification is a separate check.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tv.play"].waitForExistence(timeout: 5))
    }
    #endif

    private func launchFixture(media: Bool = false, probe: Bool = false, intro: Bool = false, danmaku: Bool = false, wait: Int = 0, more: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tv-fixture"] + (media ? ["--tv-fixture-media", "bundled"] : []) + (probe ? ["--tv-playback-probe"] : [])
        if intro { app.launchArguments.append("--tv-fixture-intro") }
        if danmaku { app.launchArguments.append("--tv-fixture-danmaku") }
        if wait > 0 { app.launchArguments += ["--tv-fixture-wait", String(wait)] }
        app.launchArguments += more
        app.launch()
        XCTAssertTrue(app.buttons["tv.library.fixture.movies"].waitForExistence(timeout: 15))
        return app
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    /// Exercise the focus engine and remote, including scrolling to offscreen rows.
    /// It is asked first, with 取消 under the focus.
    private func signOut(_ app: XCUIApplication) throws {
        try select("tv.logout", in: app)
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), app.debugDescription)
        expect("The way back has the focus") { cancel.hasFocus }
        XCUIRemote.shared.press(.down); XCUIRemote.shared.press(.select)
    }

    private func select(_ identifier: String, in app: XCUIApplication) throws {
        try focus(identifier, in: app)
        XCUIRemote.shared.press(.select)
    }

    private func focus(_ identifier: String, in app: XCUIApplication) throws {
        let target = app.buttons[identifier].firstMatch
        if identifier.hasPrefix("tv.item."), !target.exists, app.buttons["tv.home.hero"].waitForExistence(timeout: 30) {
            // The home rail is lazy: offscreen cards acquire accessibility
            // elements only as the remote scrolls them into view.
            try focus("tv.home.hero", in: app)
            for _ in 0..<3 {
                if app.buttons.allElementsBoundByIndex.contains(where: { $0.identifier.hasPrefix("tv.item.") && $0.hasFocus }) { break }
                XCUIRemote.shared.press(.down)
            }
            // Entering the rail can focus its middle and unload the first
            // cards. Search toward the beginning before scanning forward.
            for direction in [XCUIRemote.Button.left, .right] {
                for _ in 0..<40 {
                    if target.exists { break }
                    XCUIRemote.shared.press(direction)
                }
                if target.exists { break }
            }
        }
        XCTAssertTrue(target.waitForExistence(timeout: 8), "Missing button: \(identifier)")
        for _ in 0..<24 {
            if target.hasFocus {
                return
            }
            // Where no button has the focus the search field of a wall does.
            let current = app.buttons.allElementsBoundByIndex.first { $0.hasFocus } ?? app.textFields.firstMatch
            guard current.exists else {
                XCUIRemote.shared.press(.down)
                continue
            }
            let targetFrame = target.frame
            let currentFrame = current.frame
            let vertical = targetFrame.midY - currentFrame.midY
            let horizontal = targetFrame.midX - currentFrame.midX
            let direction: XCUIRemote.Button
            if identifier == "tv.home.hero", current.identifier.hasPrefix("tv.library.") {
                // Stay in the selected library: moving vertically here previews
                // another library before the rail navigation has even begun.
                direction = .right
            } else if abs(vertical) > max(50, min(currentFrame.height, targetFrame.height) * 0.6) {
                direction = vertical > 0 ? .down : .up
            } else {
                direction = horizontal > 0 ? .right : .left
            }
            XCUIRemote.shared.press(direction)
        }
        XCTFail("Remote could not focus \(identifier). UI: \(app.debugDescription)")
        throw NavigationFailure.focusUnavailable
    }

    private func position(in app: XCUIApplication) -> Int {
        let element = app.staticTexts["tv.player.position"]
        if !element.exists && app.buttons["tv.player.reveal"].exists {
            XCUIRemote.shared.press(.down)
        }
        guard element.exists, let elapsed = element.label.components(separatedBy: " / ").first else { return -1 }
        return clockSeconds(elapsed)
    }

    private func clockSeconds(_ clock: String) -> Int {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return -1 }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    private func expect(_ description: String, timeout: TimeInterval = 5, condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        expectation.expectationDescription = description
        wait(for: [expectation], timeout: timeout)
    }

    private enum NavigationFailure: Error { case focusUnavailable }
}
