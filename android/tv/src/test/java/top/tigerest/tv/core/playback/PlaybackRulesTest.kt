package top.tigerest.tv.core.playback

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.tv.core.*
import java.time.Instant

@OptIn(ExperimentalCoroutinesApi::class)
class PlaybackRulesTest {
    // Seeking

    @Test fun `short presses add up to one jump`() {
        val seek = SeekGesture()
        assertEquals(110.0, seek.press(true, false, 100.0, 1440.0, 0), 0.0); seek.release(50)
        assertEquals(120.0, seek.press(true, false, 100.5, 1440.0, 300), 0.0); seek.release(350)
        assertNull(seek.due(700)); assertEquals(120.0, seek.due(801)!!, 0.0)
        assertNull("one jump", seek.due(5000)); assertNull(seek.target)
    }
    @Test fun `the other way starts from the place shown`() {
        val seek = SeekGesture()
        seek.press(true, false, 100.0, 1440.0, 0); seek.release(10)
        assertEquals(100.0, seek.press(false, false, 101.0, 1440.0, 200), 0.0)
    }
    @Test fun `held keys go faster, but not across a short film`() {
        fun held(duration: Double, ms: Long): Double { val seek = SeekGesture(); var at = seek.press(true, false, 0.0, duration, 0); for (now in 50..ms step 50) at = seek.press(true, true, 0.0, duration, now); return at }
        assertEquals("a repeat every 100 ms counts", 60.0, held(7200.0, 500), 0.0)
        assertTrue(held(7200.0, 6000) > 1200)
        assertEquals("a film of 90 s keeps to ten seconds a step", 10.0, SeekGesture.step(9000, 90.0), 0.0)
        assertEquals(24.0, SeekGesture.step(9000, 1440.0), 0.0); assertEquals(60.0, SeekGesture.step(9000, 7200.0), 0.0)
    }
    @Test fun `a jump stays inside the film`() {
        val seek = SeekGesture()
        assertEquals(0.0, seek.press(false, false, 4.0, 90.0, 0), 0.0); seek.cancel()
        assertEquals(89.0, seek.press(true, false, 85.0, 90.0, 0), 0.0); seek.cancel()
        assertEquals("the length is not known", 95.0, seek.press(true, false, 85.0, 0.0, 0), 0.0)
    }
    @Test fun `a lost release does not hold the jump back for ever`() {
        val seek = SeekGesture(); seek.press(true, false, 0.0, 90.0, 0)
        assertNull(seek.due(1000)); assertEquals(10.0, seek.due(1500)!!, 0.0)
    }
    @Test fun `a cancelled jump never happens`() { val seek = SeekGesture(); seek.press(true, false, 0.0, 90.0, 0); seek.cancel(); seek.release(10); assertNull(seek.due(9999)) }

    // The clock

    @Test fun `leaving before the jump to the old place keeps that place`() {
        val clock = PlaceClock(1200.0)
        clock.heard(0.0, 100); assertEquals("not open", 1200.0, clock.place, 0.0)
        assertTrue(clock.arriving); clock.opened(1000); clock.heard(0.04, 1100); assertEquals(1200.0, clock.place, 0.0); assertFalse(clock.settled); assertTrue(clock.arriving)
        clock.heard(1199.8, 1500); assertTrue(clock.settled); assertFalse(clock.arriving); assertEquals(1199.8, clock.place, 0.0)
        clock.heard(1201.0, 2700); assertEquals(1201.0, clock.place, 0.0)
    }
    @Test fun `a refused jump does not freeze the place`() {
        val clock = PlaceClock(1200.0); clock.opened(0); clock.heard(3.0, 3000); assertEquals(1200.0, clock.place, 0.0)
        clock.heard(6.0, 6000); assertEquals(6.0, clock.place, 0.0)
    }
    @Test fun `after a jump the old place is not shown again`() {
        val clock = PlaceClock(0.0); clock.opened(0); clock.heard(100.0, 1000); clock.jumped(300.0, 1100); assertFalse("a jump keeps the picture", clock.arriving); clock.heard(100.2, 1200); assertEquals(300.0, clock.place, 0.0)
        clock.heard(300.1, 1500); assertEquals(300.1, clock.place, 0.0)
        clock.jumped(10.0, 2000); clock.heard(300.4, 2100); clock.landed(); clock.heard(30.0, 2300); assertEquals("the opening was skipped at once", 30.0, clock.place, 0.0)
    }
    @Test fun `the picture that comes with the file is not yet the old place`() { val clock = PlaceClock(1200.0); clock.opened(0); clock.landed(); clock.heard(0.0, 100); assertEquals(1200.0, clock.place, 0.0) }
    @Test fun `from the beginning there is nothing to wait for`() { val clock = PlaceClock(0.0); clock.opened(0); assertTrue(clock.settled); clock.heard(Double.NaN, 5); assertEquals(0.0, clock.place, 0.0) }

    @Test fun `the watchdog does not count paused time`() {
        val watch = Watchdog(); fun look(at: Double, second: Int, paused: Boolean = false) = watch.look(at, second * 1000L, paused, false)
        assertNull(look(0.0, 0)); assertEquals(Watchdog.Fault.STALLED, look(0.0, 31)); assertNull(look(0.0, 60, true)); assertNull(look(0.0, 61)); assertNull(look(5.0, 90))
    }
    @Test fun `a file still opening is not stalled`() {
        val watch = Watchdog()
        for (second in listOf(0, 31, 200)) assertNull(watch.look(0.0, second * 1000L, false, true))
        assertNull(watch.look(0.0, 201_000, false, false)); assertNull(watch.look(0.0, 229_000, false, false)); assertEquals(Watchdog.Fault.STALLED, watch.look(0.0, 231_000, false, false))
    }
    @Test fun `waiting for a file has an end, but not for a viewer who paused`() {
        val watch = Watchdog(); assertNull(watch.look(0.0, 0, false, true)); assertNull(watch.look(0.0, 361_000, true, true)); assertEquals(Watchdog.Fault.NEVER_OPENED, watch.look(0.0, 361_000, false, true))
    }

    // Reports

    @Test fun `a playback is reported in order and every ten seconds`() = runTest {
        val sent = mutableListOf<Pair<PlaybackEvent, Double>>()
        val reports = Reports(backgroundScope, { currentTime }) { event, moment -> sent += event to moment.position }
        reports.changed(Moment(1.0)); runCurrent(); assertTrue("not open yet", sent.isEmpty())
        reports.begin(Moment(2.0)); reports.begin(Moment(3.0)); runCurrent()
        for (second in 1..25) { advanceTimeBy(1000); reports.tick(Moment(2.0 + second)) }
        reports.changed(Moment(27.5, paused = true)); reports.end(Moment(28.0)); reports.end(Moment(29.0)); reports.changed(Moment(30.0)); runCurrent()
        assertEquals(listOf(PlaybackEvent.START to 2.0, PlaybackEvent.PROGRESS to 12.0, PlaybackEvent.PROGRESS to 22.0, PlaybackEvent.STOP to 28.0), sent)
    }
    @Test fun `a slow server hears the newest place and then the end`() = runTest {
        val sent = mutableListOf<Pair<PlaybackEvent, Double>>(); val gate = CompletableDeferred<Unit>()
        val reports = Reports(backgroundScope, { currentTime }) { event, moment -> if (event == PlaybackEvent.START) gate.await(); sent += event to moment.position }
        reports.begin(Moment(0.0)); runCurrent()
        for (place in 1..5) reports.changed(Moment(place.toDouble()))
        gate.complete(Unit); runCurrent(); reports.end(Moment(9.0)); runCurrent()
        assertEquals(listOf(PlaybackEvent.START to 0.0, PlaybackEvent.PROGRESS to 5.0, PlaybackEvent.STOP to 9.0), sent)
    }
    @Test fun `an answer that never comes does not hold back the end`() = runTest {
        val sent = mutableListOf<PlaybackEvent>(); var done = false
        val reports = Reports(backgroundScope, { currentTime }) { event, _ -> if (event == PlaybackEvent.START) awaitCancellation(); sent += event }
        reports.begin(Moment(0.0)); runCurrent(); reports.end(Moment(5.0)) { done = true }
        advanceTimeBy(2900); assertFalse(done); advanceTimeBy(200); assertTrue(done); assertEquals(listOf(PlaybackEvent.STOP), sent)
    }
    @Test fun `the end is tried again, the rest is not`() = runTest {
        val sent = mutableListOf<PlaybackEvent>(); var refuse = 2; var done = false
        val reports = Reports(backgroundScope, { currentTime }) { event, _ -> sent += event; if (event != PlaybackEvent.START && refuse-- > 0) throw ServerException("x") }
        reports.begin(Moment(0.0)); runCurrent(); assertFalse(reports.failing)
        reports.changed(Moment(1.0)); runCurrent(); assertTrue(reports.failing)
        reports.end(Moment(2.0)) { done = true }; runCurrent(); assertFalse(done); advanceTimeBy(2100); assertTrue(done); assertFalse(reports.failing)
        assertEquals(listOf(PlaybackEvent.START, PlaybackEvent.PROGRESS, PlaybackEvent.STOP, PlaybackEvent.STOP), sent)
    }
    @Test fun `a film that never opened is not reported`() = runTest {
        val sent = mutableListOf<PlaybackEvent>(); val reports = Reports(backgroundScope, { currentTime }) { event, _ -> sent += event }
        reports.end(Moment(3.0)); reports.begin(Moment(3.0)); runCurrent(); assertTrue(sent.isEmpty())
    }

    // The end

    @Test fun `what is left of a playback`() {
        val now = Instant.parse("2027-01-15T08:00:00Z"); val before = JSONObject().put("Played", false).put("IsFavorite", true)
        val middle = Ending.userData(before, 600.0, 1440.0, now)
        assertEquals(6_000_000_000L, middle.getLong("PlaybackPositionTicks")); assertFalse(middle.getBoolean("Played")); assertTrue(middle.getBoolean("IsFavorite")); assertEquals(41.67, middle.getDouble("PlayedPercentage"), .01)
        val start = Ending.userData(before, 30.0, 1440.0, now); assertEquals(0L, start.getLong("PlaybackPositionTicks")); assertFalse(start.getBoolean("Played"))
        val end = Ending.userData(null, 1400.0, 1440.0, now); assertEquals(0L, end.getLong("PlaybackPositionTicks")); assertTrue(end.getBoolean("Played")); assertFalse(end.has("PlayedPercentage"))
        val again = Ending.userData(JSONObject().put("Played", true), 600.0, 1440.0, now); assertTrue("watched before", again.getBoolean("Played"))
        assertFalse(before.has("PlaybackPositionTicks"))
    }
    @Test fun `the own report is shown until the server has it`() {
        fun data(ticks: Long, played: Boolean, last: String? = null) = JSONObject().put("PlaybackPositionTicks", ticks).put("Played", played).also { if (last != null) it.put("LastPlayedDate", last) }
        val reported = Instant.ofEpochSecond(1_800_000_000); val local = data(12_000_000_000, false)
        assertFalse(Ending.serverCaughtUp(data(3_000_000_000, false, "2027-01-15T08:00:00.0000000Z"), local, reported))
        assertTrue(Ending.serverCaughtUp(data(12_005_000_000, false), local, reported))
        assertTrue(Ending.serverCaughtUp(data(1_000_000_000, false, "2027-01-15T09:00:00.1234567Z"), local, reported))
        val finished = data(0, true)
        assertFalse(Ending.serverCaughtUp(data(0, false), finished, reported)); assertTrue(Ending.serverCaughtUp(finished, finished, reported))
        assertEquals(reported, Ending.lastPlayed("2027-01-15T08:00:00.0000000Z")); assertNull(Ending.lastPlayed("bad"))
    }
    @Test fun `the card for the next episode`() {
        assertEquals(1410.0, NextOffer.showAt(1440.0, null)!!, 0.0); assertEquals(1300.0, NextOffer.showAt(1440.0, 1300.0)!!, 0.0)
        assertEquals("credits in the first half are no credits", 1410.0, NextOffer.showAt(1440.0, 100.0)!!, 0.0); assertEquals(78.0, NextOffer.showAt(90.0, null)!!, 0.0); assertNull(NextOffer.showAt(20.0, null))
        val offer = NextOffer(); fun at(place: Double, automatic: Boolean = true, next: Boolean = true, rate: Double = 1.0) = offer.during(place, 1440.0, null, rate, next, automatic, (place * 1000).toLong())
        assertEquals(NextOffer.Kind.NONE, at(1409.0).kind); assertEquals(NextOffer.State(NextOffer.Kind.NEAR_END, 30), at(1410.0)); assertEquals(10, at(1420.0, rate = 2.0).seconds)
        assertEquals(NextOffer.State(NextOffer.Kind.NEAR_END, null), at(1411.0, automatic = false)); assertEquals(NextOffer.Kind.NONE, at(1411.0, next = false).kind)
        offer.dismiss(); assertEquals(NextOffer.Kind.NONE, at(1420.0).kind); assertEquals(NextOffer.Kind.NONE, offer.ended(true, true, 1_440_000).kind)
        at(1300.0); assertEquals("back before the card: a new offer", NextOffer.Kind.NEAR_END, at(1415.0).kind)
    }
    @Test fun `at the end the next episode starts at once or after a moment to say no`() {
        val seen = NextOffer(); seen.during(1410.0, 1440.0, null, 1.0, true, true, 0); assertEquals(NextOffer.State(NextOffer.Kind.AT_END, 0), seen.ended(true, true, 30_000))
        val jumped = NextOffer(); assertEquals(5, jumped.ended(true, true, 0).seconds); assertEquals(2, jumped.ended(true, true, 3100).seconds); assertEquals(0, jumped.ended(true, true, 5000).seconds)
        val waits = NextOffer(); assertEquals(NextOffer.State(NextOffer.Kind.AT_END, null), waits.ended(true, false, 0)); assertEquals(NextOffer.NOTHING, waits.ended(false, true, 0))
    }

    // Episodes

    private fun episode(id: String, number: Int?, season: Int = 1, folder: String = "s1", virtual: Boolean = false) = JSONObject().put("Id", id).put("Type", "Episode").put("SeasonId", folder).put("SeriesId", "show").put("ParentIndexNumber", season)
        .also { if (number != null) it.put("IndexNumber", number); if (virtual) it.put("LocationType", "Virtual") }
    private fun around(id: String, list: List<JSONObject>, whole: Boolean = true, adjacent: List<JSONObject> = emptyList()): Pair<String?, String?> {
        val merged = Season.merge(emptyList(), list); val item = (list + adjacent).first { it.itemId == id }; val row = Season.around(item, merged, whole, adjacent)
        return Season.neighbour(row, id, -1)?.itemId to Season.neighbour(row, id, 1)?.itemId
    }
    @Test fun `the numbers of a whole season say what comes next`() {
        assertEquals("a" to "c", around("b", listOf(episode("c", 3), episode("a", 1), episode("b", 2))))
        assertEquals(null to "b", around("a", listOf(episode("a", 1), episode("b", 2)))); assertEquals("a" to null, around("b", listOf(episode("a", 1), episode("b", 2))))
    }
    @Test fun `an episode that cannot play is passed over`() = assertEquals("a" to "c", around("b", listOf(episode("a", 1), episode("b", 2), episode("missing", 3, virtual = true), episode("no.id", 4), episode("c", 5))))
    @Test fun `where the numbers are not to be trusted the server's order counts`() {
        val adjacent = listOf(episode("x", 7), episode("b", 2), episode("y", 9))
        assertEquals("not read to its end", "x" to "y", around("b", listOf(episode("a", 1), episode("b", 2), episode("c", 3)), whole = false, adjacent = adjacent))
        assertEquals("one without a number", "x" to "y", around("b", listOf(episode("a", 1), episode("b", 2), episode("c", null)), adjacent = adjacent))
        assertEquals("a special in the season's folder", "x" to "y", around("b", listOf(episode("a", 1), episode("b", 2), episode("sp", 1, season = 0)), adjacent = adjacent))
        assertEquals("one in another folder", "x" to "y", around("b", listOf(episode("a", 1), episode("b", 2), episode("far", 3, folder = "s9")), adjacent = adjacent))
    }
    @Test fun `a special of another season between two episodes is no neighbour`() = assertEquals(null to null, around("b", listOf(episode("b", 2)), whole = false, adjacent = listOf(episode("sp1", 1, 0, "s0"), episode("b", 2), episode("sp2", 2, 0, "s0"))))
    @Test fun `lists merge without doubles and keep the first copy`() {
        val old = episode("a", 1).put("Mark", true); val merged = Season.merge(listOf(old), listOf(episode("b", 2), episode("a", 1)))
        assertEquals(listOf("a", "b"), merged.map { it.itemId }); assertTrue(merged[0].getBoolean("Mark"))
    }
    @Test fun `the season that plays is always in the list`() {
        val seasons = listOf(JSONObject().put("Id", "s2").put("IndexNumber", 2))
        assertEquals(listOf("s1", "s2"), Season.seasons(seasons, episode("a", 1)).map { it.itemId }); assertEquals("第 1 季", Season.seasons(seasons, episode("a", 1))[0].itemName)
        val bare = JSONObject().put("Id", "a").put("SeasonId", "s7"); assertEquals("当前季", Season.seasons(emptyList(), bare)[0].itemName)
    }

    // Tracks and chapters

    private val subtitles = listOf(SubtitleTrack(3, 1, null, "简体中文", "chi", "srt", true, false, false), SubtitleTrack(4, 2, null, "日本語", "jpn", "srt", false, false, false), SubtitleTrack(5, null, "http://127.0.0.1/a.srt", "繁体", "chi", "srt", false, false, true))
    private val audio = listOf(AudioTrack(1, 1, "日语", "jpn", "aac", 2, true), AudioTrack(2, 2, "国语", "chi", "ac3", 6, false))
    private fun playback(subtitle: Int?, sound: Int?) = Playback("http://127.0.0.1/a.mkv", JSONObject().put("Id", "a"), JSONObject(), "a", "p", 0.0, subtitles, audio, subtitle, sound)
    @Test fun `what the player takes for a track`() {
        assertEquals(-1, Tracks.argument(null as SubtitleTrack?)); assertEquals(2, Tracks.argument(subtitles[1])); assertEquals("#,http://127.0.0.1/a.srt", Tracks.argument(subtitles[2]))
        assertEquals(1, Tracks.argument(null as AudioTrack?)); assertEquals(2, Tracks.argument(audio[1]))
    }
    /** mpv's list of a file with [own] subtitles, whose streams come after a picture and two sounds, and with files fetched beside it. */
    private fun file(own: Int, vararg fetched: String, selected: Int = 0, firstStream: Int = 3) = JSONArray(listOf("""{"id":1,"type":"video","ff-index":0}""", """{"id":1,"type":"audio","ff-index":1}""", """{"id":2,"type":"audio","ff-index":2,"selected":true}""")
        .plus((1..own).map { """{"id":$it,"type":"sub","ff-index":${firstStream + it - 1},"selected":${it == selected}}""" })
        .plus(fetched.mapIndexed { index, url -> """{"id":${own + index + 1},"type":"sub","ff-index":0,"external":true,"external-filename":"$url","selected":${own + index + 1 == selected}}""" }).joinToString(",", "[", "]"))
    @Test fun `a subtitle in the file is found by its place in the file`() {
        val nine = (0 until 9).map { SubtitleTrack(it + 3, it + 1, null, "字幕 $it", "chi", "subrip", false, false, false) }
        assertEquals((1..9).toList(), nine.map { Tracks.place(file(9), it, 9) })
        assertEquals("files fetched beside it are not counted", 9, Tracks.place(file(9, "http://127.0.0.1/a.srt"), nine[8], 9))
        assertEquals("the server numbers its streams otherwise: the place decides", 2, Tracks.place(file(9, firstStream = 7), nine[1], 9))
        assertEquals("the server names one the player does not count: the stream decides", 3, Tracks.place(file(3, firstStream = 9), nine[8], 9)); assertNull(Tracks.place(file(3, firstStream = 40), nine[8], 9))
        assertNull("a separate file", Tracks.place(file(2), subtitles[2], 2)); assertNull("no subtitles at all", Tracks.place(file(0), nine[0], 9))
    }
    @Test fun `what is on the screen, by the player's list`() {
        assertEquals(-1, Tracks.shown(file(2), subtitles)); assertEquals(4, Tracks.shown(file(2, selected = 2), subtitles))
        assertEquals(5, Tracks.shown(file(2, "http://127.0.0.1/a.srt", selected = 3), subtitles)); assertEquals("not one of the server's", -1, Tracks.shown(file(2, "http://127.0.0.1/b.srt", selected = 3), subtitles))
    }
    @Test fun `the server's choice, unless the viewer made one`() {
        assertEquals(3, Tracks.subtitle(playback(3, 1), null)!!.index); assertNull(Tracks.subtitle(playback(-1, 1), null)); assertNull(Tracks.subtitle(playback(null, 1), null))
        assertNull("off stays off", Tracks.subtitle(playback(3, 1), SubtitleWish.of(null)))
        assertEquals("the separate file again", 5, Tracks.subtitle(playback(3, 1), SubtitleWish.of(subtitles[2]))!!.index)
        assertEquals("another title, the same language", 3, Tracks.subtitle(playback(4, 1), SubtitleWish(false, "chs", "chi", false))!!.index)
        assertEquals("no such language: the server's word", 4, Tracks.subtitle(playback(4, 1), SubtitleWish(false, "English", "eng", false))!!.index)
        assertEquals(2, Tracks.audio(playback(3, 1), AudioWish("国语 5.1", "chi"))!!.index); assertEquals(1, Tracks.audio(playback(3, 1), null)!!.index); assertNull(Tracks.audio(playback(3, null), null))
    }
    @Test fun `tracks in words`() {
        assertEquals("内嵌字幕 · 中文 · 默认", Tracks.note(subtitles[0])); assertEquals("外挂字幕 · 中文", Tracks.note(subtitles[2])); assertEquals("中文 · AC3 · 6 声道", Tracks.note(audio[1]))
        assertNull(Tracks.language("und")); assertEquals("英语", Tracks.language("en-US")); assertEquals("普通话", Tracks.language("cmn"))
        val file = Tracks.ofFile(JSONArray("""[{"id":1,"type":"video"},{"id":1,"type":"sub","lang":"jpn","selected":true},{"id":2,"type":"sub","title":"注释","lang":"chi","codec":"ass"},{"id":3,"type":"sub"}]"""), "sub")
        assertEquals(listOf("日语", "注释", "字幕 3"), file.map { it.title }); assertEquals("中文 · ASS", file[1].note); assertTrue(file[0].selected)
    }
    @Test fun `chapters are in order and have names`() {
        val file = Chapters.ofFile(JSONArray("""[{"time":0,"title":"开场"},{"time":60},{"time":50,"title":"back"},{"title":"nowhere"},{"time":90,"title":" "}]"""))
        assertEquals(listOf(Chapter("开场", 0.0), Chapter("章节 2", 60.0), Chapter("章节 3", 90.0)), file)
        assertEquals(-1, Chapters.at(emptyList(), 5.0)); assertEquals(1, Chapters.at(file, 60.0)); assertEquals(0, Chapters.at(file, 59.0))
        val marks = JSONArray("""[{"Name":"IntroStart","MarkerType":"IntroStart","StartPositionTicks":100000000},{"MarkerType":"IntroEnd","StartPositionTicks":300000000},{"Name":"片尾曲","MarkerType":"CreditsStart","StartPositionTicks":700000000}]""").objects()
        assertEquals(listOf("片头", "正片", "片尾曲"), Chapters.ofServer(marks).map { it.title }); assertEquals(70.0, Chapters.credits(marks)!!, 0.0); assertNull(Chapters.credits(emptyList()))
    }

    // The box

    private fun mode(id: Int, rate: Float, height: Int = 1080) = RefreshRate.Mode(id, height * 16 / 9, height, rate)
    @Test fun `the picture rate that fits the film`() {
        val modes = listOf(mode(1, 60f), mode(2, 59.94006f), mode(3, 50f), mode(4, 24f), mode(5, 23.976025f), mode(6, 23.976025f, 2160))
        assertEquals("the exact one", 5, RefreshRate.choose(modes, modes[0], 24000 / 1001.0)!!.id); assertEquals(4, RefreshRate.choose(modes, modes[0], 24.0)!!.id)
        assertEquals("25 on 50 Hz", 3, RefreshRate.choose(modes, modes[0], 25.0)!!.id); assertNull("already right", RefreshRate.choose(modes, modes[0], 30.0)); assertNull(RefreshRate.choose(modes, modes[4], 24000 / 1001.0))
        assertEquals("24 Hz is close enough when there is no 23.976", 4, RefreshRate.choose(listOf(modes[0], modes[3]), modes[0], 24000 / 1001.0)!!.id)
        assertNull("another resolution is never chosen", RefreshRate.choose(listOf(modes[0], modes[5]), modes[0], 24000 / 1001.0)); assertNull(RefreshRate.choose(modes, modes[0], 0.0))
        assertEquals("the fastest of equal ones", 7, RefreshRate.choose(modes + mode(7, 119.88012f), modes[0], 24000 / 1001.0)!!.id)
    }
    @Test fun `the film's rate by the server`() {
        val source = JSONObject("""{"MediaStreams":[{"Type":"Audio"},{"Type":"Video","AverageFrameRate":23.976,"RealFrameRate":23.976}]}""")
        assertEquals(23.976, RefreshRate.ofSource(source), 0.0); assertEquals(0.0, RefreshRate.ofSource(JSONObject()), 0.0)
    }
    @Test fun `the danmaku layer sleeps where there is nothing to see`() {
        val gate = DanmakuGate(); assertFalse(gate.moves(10.0, 12.0, 1.0))
        gate.comments(doubleArrayOf(100.0, 5.0, 60.0))
        assertTrue(gate.moves(4.5, 12.0, 1.0)); assertTrue(gate.moves(16.0, 12.0, 1.0)); assertFalse(gate.moves(18.0, 12.0, 1.0)); assertFalse(gate.moves(58.0, 12.0, 1.0)); assertTrue(gate.moves(59.5, 12.0, 1.0)); assertFalse(gate.moves(113.0, 12.0, 1.0))
    }
    @Test fun `a small box keeps less of the film`() {
        assertEquals(40L shl 20, CacheBudget.of(75.0, 1024).ahead); assertEquals(75L shl 20, CacheBudget.of(75.0, 2048).ahead); assertEquals(90L shl 20, CacheBudget.of(500.0, 2048).ahead); assertEquals(10L shl 20, CacheBudget.of(10.0, 1024).ahead)
        assertEquals(13L shl 20, CacheBudget.of(75.0, 1024).behind); assertEquals(8L shl 20, CacheBudget.of(10.0, 4096).behind)
    }
}
