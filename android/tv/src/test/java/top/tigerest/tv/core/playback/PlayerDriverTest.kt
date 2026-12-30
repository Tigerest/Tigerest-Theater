package top.tigerest.tv.core.playback

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.tv.core.*

/** The driver with a player and a server made of nothing: what is played, stopped and reported, and in which order. */
@OptIn(ExperimentalCoroutinesApi::class)
class PlayerDriverTest {
    private class Box(val test: TestScope) : Engine, PlaybackApi {
        val log = mutableListOf<String>()
        override var position = 0.0; override var duration = 0.0; override var rate = 1.0; override var cutShort: String? = null
        private var sub: Int? = null; private var sound: Int? = null
        var slow = 0L; var refuse: String? = null; var automatic = false; var episodes = 5; var marker: JSONObject? = null
        /** The player says nothing to a press: its file is not open. */
        var quiet = false; var page = 1000; var slowList = 0L; var brokenAt = -1
        /** How often the player itself was made. */
        var made = 0
        val shown = mutableListOf<Pair<String, Long>>(); val said = mutableListOf<String>()
        val driver = PlayerDriver(lazy { made++; this }, this, test.backgroundScope, test.backgroundScope, { test.currentTime }, { automatic }, { item, data -> shown += item.itemId to data.number("PlaybackPositionTicks")!!.toLong() }, {}).also { it.say = said::add }

        override fun load(playback: Playback, startSeconds: Double, play: Boolean, subtitle: SubtitleTrack?, audio: AudioTrack?) {
            log += "load ${playback.item.itemId} ${startSeconds.toInt()}" + if (play) "" else " paused"; position = 0.0; duration = 0.0; rate = 1.0; sub = subtitle?.index ?: -1; sound = audio?.index
        }
        override fun stop(source: String) { log += "stop" }
        override fun pause(on: Boolean) { log += if (on) "pause" else "play"; if (!quiet) driver.signal(if (on) "paused" else "playing") }
        override fun seek(seconds: Double) { log += "seek ${seconds.toInt()}"; position = seconds }
        override fun speed(rate: Double) { this.rate = rate; log += "speed $rate" }
        override fun subtitle(track: SubtitleTrack?) { sub = track?.index ?: -1; chosen += sub!! }
        override fun audio(track: AudioTrack) { sound = track.index }
        override fun intro(marker: JSONObject) { log += "intro" }
        override fun stream(subtitle: Boolean) = if (subtitle) sub else sound
        fun lostSubtitle() { sub = -1 }
        /** What was asked of the player after the file was open. */
        val chosen = mutableListOf<Int>()

        override suspend fun playback(item: JSONObject, resume: Boolean, sourceId: String?): Playback {
            log += "ask ${item.itemId}"; if (slow > 0) delay(slow); refuse?.let { throw ServerException(it) }
            val tracks = listOf(SubtitleTrack(3, 1, null, "中文", "chi", "srt", true, false, false), SubtitleTrack(5, null, "http://127.0.0.1/${item.itemId}.srt", "外挂", "chi", "srt", false, false, true))
            return Playback("http://127.0.0.1/${item.itemId}", item, JSONObject().put("RunTimeTicks", LENGTH * 10_000_000L), item.itemId, "p", if (resume) item.resumeTicks / 1.0e7 else 0.0, tracks, listOf(AudioTrack(1, 1, "日语", "jpn", null, 2, true), AudioTrack(2, 2, "国语", "chi", null, 2, false)), 3, 1)
        }
        override suspend fun report(event: PlaybackEvent, playback: Playback, moment: Moment) { log += "$event ${playback.item.itemId} ${moment.position.toInt()}" + if (moment.paused) " paused" else "" }
        override suspend fun introSkip(playback: Playback) = marker
        override suspend fun episodes(seriesId: String, seasonId: String, start: Int, adjacentTo: String?): ItemPage {
            if (slowList > 0) delay(slowList); if (start == brokenAt) throw ServerException("x")
            return ItemPage((start + 1..minOf(episodes, start + page)).map { episode(it) }, episodes)
        }
        override suspend fun seasons(seriesId: String) = emptyList<JSONObject>()
        override suspend fun item(id: String) = throw ServerException("x")

        /** The file is open and has got to its place. */
        fun opened(at: Double = driver.film!!.playback.startSeconds, paused: Boolean = false) { duration = LENGTH.toDouble(); driver.signal(if (paused) "paused" else "playing"); play(at) }
        fun play(to: Double) { position = to; driver.signal("positionUpdate", (to * 1000).toLong()); test.runCurrent() }
        fun pass(ms: Long) { test.advanceTimeBy(ms); test.runCurrent() }
        fun taken(): List<String> = log.toList().also { log.clear() }
    }
    companion object {
        const val LENGTH = 1440
        fun episode(number: Int, seconds: Int = 0, played: Boolean = false) = JSONObject().put("Id", "e$number").put("Type", "Episode").put("SeriesId", "show").put("SeasonId", "s1").put("ParentIndexNumber", 1).put("IndexNumber", number)
            .put("UserData", JSONObject().put("Played", played).put("PlaybackPositionTicks", seconds * 10_000_000L))
    }
    private fun run(body: Box.() -> Unit) = runTest { Box(this).body() }

    @Test fun `the player is made for the first film that can be loaded and for nothing before`() = run {
        slow = 6000; driver.open(episode(1)); pass(5000); driver.tick(); driver.leave(); pass(5000); assertEquals("left while the server was asked", 0, made)
        slow = 0; refuse = "x"; driver.open(episode(1)); pass(0); assertTrue(driver.stage is PlayerDriver.Stage.Failed); driver.tick(); driver.away(); assertEquals(0, made)
        refuse = null; driver.retry(); pass(0); assertEquals(1, made); assertEquals("load e1 0", taken().last())
    }
    @Test fun `a film is resumed, reported and left`() = run {
        driver.open(episode(2, 600)); pass(0); assertEquals(listOf("ask e2", "load e2 600"), taken()); assertTrue(driver.opening)
        opened(); assertEquals(listOf("START e2 600"), taken()); assertFalse(driver.opening)
        pass(10_000); play(610.0); driver.tick(); pass(0); assertEquals(listOf("PROGRESS e2 610"), taken())
        driver.pause(true); pass(0); assertEquals(listOf("pause", "PROGRESS e2 610 paused"), taken())
        driver.leave(); pass(0); assertEquals(listOf("stop", "STOP e2 610 paused"), taken()); assertEquals(PlayerDriver.Stage.Closed, driver.stage); assertEquals("e2" to 6_100_000_000L, shown.last())
    }
    @Test fun `leaving before the jump to the old place reports the old place`() = run { driver.open(episode(2, 600)); pass(0); opened(at = 0.0); driver.leave(); pass(0); assertTrue(taken().containsAll(listOf("START e2 600", "STOP e2 600"))) }
    @Test fun `leaving while the server is asked plays and reports nothing`() = run { slow = 5000; driver.open(episode(2)); pass(1000); driver.leave(); pass(20_000); assertEquals(listOf("ask e2"), taken()); assertTrue(shown.isEmpty()) }
    @Test fun `leaving while the file opens stops it without a report`() = run { driver.open(episode(2, 600)); pass(0); driver.leave(); pass(0); assertEquals(listOf("ask e2", "load e2 600", "stop"), taken()); driver.signal("playing"); pass(0); assertTrue(log.isEmpty()) }
    @Test fun `only the last of several episodes loads`() = run {
        driver.open(episode(1)); pass(0); opened(at = 100.0); taken(); slow = 500
        driver.step(1); pass(100); driver.step(1); pass(100); driver.step(1); pass(2000)
        assertEquals(listOf("stop", "ask e2", "STOP e1 100", "ask e3", "ask e4", "load e4 0"), taken().sortedBy { order.indexOf(it) }); assertEquals("e4", driver.item.itemId)
    }
    private val order = listOf("stop", "ask e2", "STOP e1 100", "ask e3", "ask e4", "load e4 0")
    @Test fun `an old episode's word does not end the new one`() = run {
        driver.open(episode(1)); pass(0); opened(); driver.step(1); driver.signal("canceled"); driver.signal("finished"); pass(0)
        assertTrue(driver.stage is PlayerDriver.Stage.Playing); assertEquals("e2", driver.film!!.item.itemId)
    }
    @Test fun `a jump while the file opens happens when it is open`() = run {
        driver.open(episode(2)); pass(0); driver.seek(300.0); assertFalse("seek 300" in log); opened(at = 0.0); assertTrue("seek 300" in log); driver.leave(); pass(0); assertTrue("STOP e2 300" in log)
    }
    @Test fun `a place left at is found again in the same visit`() = run {
        driver.open(episode(1)); pass(0); opened(at = 500.0); driver.step(1); pass(0); opened(at = 20.0); taken()
        driver.step(-1); pass(0); assertTrue("load e1 500" in taken())
    }
    @Test fun `errors say what happened and go on where the film stood`() = run {
        refuse = "服务器没有响应"; driver.open(episode(2, 600)); pass(0); assertEquals("服务器没有响应", (driver.stage as PlayerDriver.Stage.Failed).text)
        refuse = null; driver.retry(); pass(0); opened(); play(700.0); taken(); driver.signal("error", "mpv …"); pass(0)
        assertEquals(listOf("stop", "STOP e2 700"), taken()); assertEquals("无法播放此媒体，请检查服务器连接后重试。", (driver.stage as PlayerDriver.Stage.Failed).text)
        driver.retry(); pass(0); assertEquals(listOf("ask e2", "load e2 700"), taken())
    }
    @Test fun `a film that stands still is given up after half a minute`() = run {
        driver.open(episode(2)); pass(0); opened(at = 50.0)
        repeat(58) { pass(500); driver.tick() }; assertTrue(driver.stage is PlayerDriver.Stage.Playing)
        repeat(6) { pass(500); driver.tick() }; assertEquals("播放长时间没有进展，请检查网络后重试。", (driver.stage as PlayerDriver.Stage.Failed).text); assertTrue("STOP e2 50" in log)
    }
    @Test fun `a stream cut short is not a film watched`() = run {
        automatic = true; driver.open(episode(2)); pass(0); opened(at = 600.0); cutShort = "视频提前结束了"; driver.signal("canceled"); pass(0)
        assertEquals("视频提前结束了", (driver.stage as PlayerDriver.Stage.Failed).text); assertTrue("STOP e2 600" in log)
    }
    @Test fun `stopped from outside, the page closes`() = run { driver.open(episode(2)); pass(0); opened(at = 600.0); driver.signal("canceled"); pass(0); assertEquals(PlayerDriver.Stage.Closed, driver.stage); assertTrue("STOP e2 600" in log) }
    @Test fun `the next episode plays by itself after the countdown, once`() = run {
        automatic = true; driver.open(episode(1)); pass(0); opened(at = 1300.0); driver.tick(); assertEquals(NextOffer.NOTHING, driver.offered)
        play(1420.0); driver.tick(); assertEquals(NextOffer.State(NextOffer.Kind.NEAR_END, 20), driver.offered)
        pass(20_000); play(1439.5); driver.signal("finished"); pass(0)
        assertTrue("STOP e1 1440" in log); assertEquals(1, log.count { it.startsWith("load e2") }); assertEquals("e1" to 0L, shown.first())
        driver.signal("finished"); assertEquals("e2", driver.item.itemId)
    }
    @Test fun `after a jump to the end there is time to say no`() = run {
        automatic = true; driver.open(episode(1)); pass(0); opened(at = 100.0); driver.signal("finished"); pass(0); assertEquals(NextOffer.State(NextOffer.Kind.AT_END, 5), driver.offered); assertEquals(PlayerDriver.Stage.Over, driver.stage)
        pass(2000); driver.refuseOffer(); assertEquals(PlayerDriver.Stage.Closed, driver.stage); pass(9000); driver.tick(); assertFalse(log.any { it.startsWith("load e2") })
    }
    @Test fun `without automatic play the next episode is only offered`() = run {
        driver.open(episode(1)); pass(0); opened(at = 1438.0); driver.signal("finished"); pass(60_000); driver.tick(); assertEquals(NextOffer.State(NextOffer.Kind.AT_END, null), driver.offered)
        driver.takeOffer(); pass(0); assertTrue("load e2 0" in log)
    }
    @Test fun `a refused card ends the visit with the film`() = run {
        automatic = true; driver.open(episode(1)); pass(0); opened(at = 1420.0); driver.tick(); driver.refuseOffer(); assertEquals(NextOffer.NOTHING, driver.offered)
        driver.signal("finished"); pass(0); assertEquals(PlayerDriver.Stage.Closed, driver.stage)
    }
    @Test fun `after the last episode the page closes`() = run { automatic = true; driver.open(episode(5)); pass(0); opened(at = 1439.0); driver.signal("finished"); pass(0); assertEquals(PlayerDriver.Stage.Closed, driver.stage) }
    @Test fun `another app takes everything and the film waits`() = run {
        driver.open(episode(2)); pass(0); opened(at = 700.0); taken(); driver.away(); pass(0); assertEquals(listOf("stop", "STOP e2 700"), taken()); assertNull(driver.film)
        driver.back(); pass(0); assertEquals(listOf("ask e2", "load e2 700 paused"), taken()); opened(paused = true); assertTrue(driver.paused)
    }
    @Test fun `another app while the server is asked`() = run { slow = 500; driver.open(episode(2, 600)); pass(100); driver.away(); pass(5000); assertEquals(listOf("ask e2"), taken()); driver.back(); pass(600); assertEquals(listOf("ask e2", "load e2 600"), taken()) }
    @Test fun `play pressed on the way back is not lost`() = run {
        slow = 500; driver.open(episode(2)); pass(600); opened(at = 700.0); driver.away(); driver.back(); taken(); assertTrue(driver.paused)
        driver.pause(false); assertFalse(driver.paused); pass(600); assertTrue("load e2 700" in taken())
    }
    @Test fun `a second press while the file opens takes the first back`() = run {
        driver.open(episode(2)); pass(0); taken(); quiet = true
        driver.pause(!driver.paused); driver.pause(!driver.paused); assertEquals(listOf("pause", "play"), taken()); assertFalse(driver.paused)
    }
    @Test fun `away again before the film is open it still waits for the viewer`() = run {
        driver.open(episode(2)); pass(0); opened(at = 700.0); driver.away(); driver.back(); pass(0); taken()
        driver.away(); driver.back(); pass(0); assertEquals(listOf("stop", "ask e2", "load e2 700 paused"), taken())
        driver.leave(); driver.open(episode(3)); pass(0); driver.away(); taken(); driver.back(); pass(0); assertTrue("load e3 0" in taken())
    }
    @Test fun `the countdown nobody saw begins again`() = run {
        automatic = true; driver.open(episode(1)); pass(0); opened(at = 100.0); driver.signal("finished"); pass(3000); driver.tick(); assertEquals(2, driver.offered.seconds)
        driver.away(); assertEquals(PlayerDriver.Stage.Over, driver.stage); pass(60_000); driver.back(); driver.tick(); assertEquals(5, driver.offered.seconds)
        pass(5000); driver.tick(); pass(0); assertTrue("load e2 0" in log)
    }
    @Test fun `a long season opened early is read to its end`() = run {
        episodes = 250; page = 100; slowList = 500; driver.open(episode(3)); pass(100); driver.shelf.complete(); pass(5000)
        assertEquals(250, driver.shelf.list.size); assertFalse(driver.shelf.loading)
    }
    @Test fun `asked again after an error a long season is read to its end`() = run {
        episodes = 250; page = 100; driver.open(episode(3)); pass(0); brokenAt = 100; driver.shelf.complete(); pass(100); assertNotNull(driver.shelf.error); assertEquals(100, driver.shelf.list.size)
        brokenAt = -1; driver.shelf.retry(); pass(5000); assertEquals(250, driver.shelf.list.size); assertNull(driver.shelf.error)
    }
    @Test fun `the marker of the opening waits for the real clock`() = run {
        marker = JSONObject().put("start", 0).put("end", 90); driver.open(episode(2, 600)); pass(0); opened(at = 0.0); driver.tick(); assertFalse("intro" in log); play(600.0); driver.tick(); driver.tick(); assertEquals(1, log.count { it == "intro" })
    }
    @Test fun `choices go on to the next episode`() = run {
        driver.open(episode(1)); pass(0); opened(); driver.subtitle(driver.film!!.playback.subtitles[1]); driver.audio(driver.film!!.playback.audio[1]); driver.speed(1.5)
        driver.step(1); pass(0); assertEquals(5, stream(true)); assertEquals(2, stream(false)); assertEquals(1.5, rate, 0.0)
        driver.subtitle(null); driver.step(1); pass(0); assertEquals(-1, stream(true))
    }
    @Test fun `a subtitle the file does not have is said once`() = run {
        driver.open(episode(1)); pass(0); opened(); driver.tick(); assertTrue(said.isEmpty()); lostSubtitle(); driver.tick(); driver.tick(); assertEquals(1, said.size)
    }
    @Test fun `of a separate file the player speaks, and the next episode does not ask for it again`() = run {
        driver.open(episode(1)); pass(0); opened(); driver.subtitle(driver.film!!.playback.subtitles[1]); driver.tick(); lostSubtitle(); driver.tick(); assertTrue(said.isEmpty())
        driver.step(1); pass(0); assertEquals("the server's word", 3, stream(true))
    }
    @Test fun `a subtitle in the file is looked for again once the file is open`() = run {
        driver.open(episode(1)); pass(0); assertTrue(chosen.isEmpty()); opened(); assertEquals(listOf(3), chosen)
        driver.subtitle(driver.film!!.playback.subtitles[1]); driver.step(1); pass(0); chosen.clear(); opened(); assertTrue("a separate file is asked for once", chosen.isEmpty())
    }
    @Test fun `only the episode after the last one follows`() = run {
        driver.open(episode(1)); pass(0); opened(); assertFalse(driver.follows)
        driver.step(1); assertTrue("at once, for the black says it", driver.follows); pass(0); opened(); assertTrue(driver.follows)
        driver.step(-1); assertFalse(driver.follows); pass(0); opened(); driver.open(episode(3)); assertFalse("chosen in the list", driver.follows)
    }
    @Test fun `a film has no neighbours`() = run { driver.open(JSONObject().put("Id", "m1").put("Type", "Movie")); pass(0); opened(); assertNull(driver.neighbour(1)); assertFalse(driver.step(1)); assertFalse(driver.shelf.loading) }
}
