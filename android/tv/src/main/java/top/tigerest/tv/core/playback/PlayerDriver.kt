package top.tigerest.tv.core.playback

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.core.*
import java.time.Instant

/** The player as the driver needs it: the phone app's PlaybackController, or a double in the tests. */
interface Engine {
    fun load(playback: Playback, startSeconds: Double, play: Boolean, subtitle: SubtitleTrack?, audio: AudioTrack?)
    fun stop(source: String)
    fun pause(on: Boolean)
    fun seek(seconds: Double)
    fun speed(rate: Double)
    /** Shows it at once, a separate file as soon as it is here; one that is not to be had leaves [stream] at -1. */
    fun subtitle(track: SubtitleTrack?)
    fun audio(track: AudioTrack)
    /** The opening's marker, see EmbyClient.introSkip. */
    fun intro(marker: JSONObject)
    val position: Double
    /** 0 while it is not known. */
    val duration: Double
    val rate: Double
    /** The server's number of the track in use; -1 is none, null not known. */
    fun stream(subtitle: Boolean): Int?
    /** What to say of a film whose data ended long before the film. */
    val cutShort: String?
}
/** What the driver asks of the server; EmbyClient answers it. */
interface PlaybackApi {
    suspend fun playback(item: JSONObject, resume: Boolean, sourceId: String?): Playback
    suspend fun report(event: PlaybackEvent, playback: Playback, moment: Moment)
    suspend fun introSkip(playback: Playback): JSONObject?
    suspend fun episodes(seriesId: String, seasonId: String, start: Int, adjacentTo: String?): ItemPage
    suspend fun seasons(seriesId: String): List<JSONObject>
    suspend fun item(id: String): JSONObject
}

/**
 * One visit to the player: which film is asked for, which one plays, and what becomes of it. It knows no view.
 *
 * At any moment there is at most one [film]. Another episode, BACK or another app ends it first, at once and with its
 * place reported, and only then the next one is asked for: no sound of one film runs under the name of another, and an
 * answer that comes too late finds nobody. All calls come from one thread; [reporting] outlives the page. The player is
 * made for the first film that can be loaded, not sooner: a slow box needs a second for it.
 */
class PlayerDriver(
    player: Lazy<Engine>, private val server: PlaybackApi, private val scope: CoroutineScope, private val reporting: CoroutineScope,
    private val now: () -> Long, private val automatic: () -> Boolean,
    /** An item's user data after it was played: first by this device's reckoning, then the server's answer. */
    private val userData: (JSONObject, JSONObject) -> Unit,
    /** Something the screen shows is different. */
    private val changed: () -> Unit,
) {
    private val engine by player
    sealed interface Stage {
        /** The server is asked for the file. */
        class Opening(val start: Double?, var play: Boolean, val sourceId: String?) : Stage
        data object Playing : Stage
        /** The film is over and the next episode is offered. */
        data object Over : Stage
        class Failed(val text: String, /** Where 重试 goes on. */ val place: Double?, val sourceId: String?) : Stage
        /** Another app is on top; nothing of the film is kept in memory. */
        class Away(val place: Double?, val play: Boolean, val sourceId: String?) : Stage
        /** Nothing more to do here: the page closes. */
        data object Closed : Stage
    }
    inner class Film(val playback: Playback, val item: JSONObject, val sourceId: String?) {
        val clock = PlaceClock(playback.startSeconds)
        val reports = Reports(reporting, now) { event, moment -> server.report(event, playback, moment) }.also { it.onChange = changed }
        /** The file is open: the server knows of it, its tracks can be chosen. */
        var open = false
        var paused = false
        internal var marker: JSONObject? = null
        internal var wanted: Double? = null
        internal var asked: SubtitleTrack? = null
        val duration: Double get() = engine.duration.takeIf { it > 0 } ?: (playback.source.runTimeTicks.takeIf { it > 0 } ?: item.runTimeTicks) / 1.0e7
        val chapters: List<JSONObject> = playback.source.objects("Chapters").ifEmpty { item.objects("Chapters") }
        internal val credits = Chapters.credits(chapters)
    }

    var stage: Stage = Stage.Closed; private set
    /** What plays or is being opened. */
    var item = JSONObject(); private set
    var film: Film? = null; private set
    val shelf = Shelf()
    private val offer = NextOffer()
    var offered = NextOffer.NOTHING; private set
    /** What is there or on its way is the episode after the last one. */
    var follows = false; private set
    /** One line for the viewer, once. */
    var say: (String) -> Unit = {}
    private val watchdog = Watchdog()
    private var asking: Job? = null
    private var overSince = 0L
    private var subtitleWish: SubtitleWish? = null; private var audioWish: AudioWish? = null; private var rateWish: Double? = null
    /** Places left at in this visit, which the server may not have yet. */
    private val places = HashMap<String, JSONObject>()

    // Which film

    /** Ends what plays and opens [next]: from [start] in seconds, or from where it was left (null). */
    fun open(next: JSONObject, start: Double? = null, play: Boolean = true, sourceId: String? = null, follows: Boolean = false) {
        end("next"); this.follows = follows
        item = withPlace(next); offer.reset(); offered = NextOffer.NOTHING
        stage = Stage.Opening(start, play, sourceId)
        shelf.prepare(item)
        val asked = item.with("UserData" to (item.userData ?: JSONObject()).with("PlaybackPositionTicks" to (start?.let { (it * 1.0e7).toLong() } ?: item.resumeTicks)))
        asking = scope.launch {
            val playback = try { server.playback(asked, start == null || start > 0, sourceId) } catch (error: CancellationException) { throw error }
                catch (error: Exception) { fail((error as? ServerException)?.message ?: "无法播放此媒体，请检查服务器连接后重试。", start, sourceId); return@launch }
            begin(playback, (stage as? Stage.Opening)?.play ?: play, sourceId)
        }
        changed()
    }
    private fun begin(playback: Playback, play: Boolean, sourceId: String?) {
        val subtitle = Tracks.subtitle(playback, subtitleWish)
        val next = Film(playback, item, sourceId)
        next.paused = !play; next.asked = subtitle
        film = next; stage = Stage.Playing; watchdog.restart(now())
        engine.load(playback, playback.startSeconds, play, subtitle, Tracks.audio(playback, audioWish))
        rateWish?.let(engine::speed)
        scope.launch { val marker = try { server.introSkip(playback) } catch (error: CancellationException) { throw error } catch (_: Exception) { null }; if (film === next) next.marker = marker }
        changed()
    }
    private fun fail(text: String, place: Double?, sourceId: String?) { asking = null; stage = Stage.Failed(text, place, sourceId); changed() }
    /** Ends what plays or is asked for, with its place reported. */
    private fun end(source: String, at: Double? = null) {
        asking?.cancel(); asking = null
        val ended = film ?: return
        if (at != null) ended.clock.jumped(at, now()) else if (ended.open) ended.clock.heard(engine.position, now())
        val moment = moment(ended); val duration = ended.duration
        film = null
        engine.stop(source)
        if (!ended.open) { ended.reports.end(moment); return }
        val local = Ending.userData(ended.item.userData, moment.position, duration, Instant.now()); val at = Instant.now()
        keep(ended.item, local)
        ended.reports.end(moment) {
            reporting.launch {
                // Its own limits may be others, and only it counts the episodes left.
                val told = try { server.item(ended.item.itemId).userData } catch (error: CancellationException) { throw error } catch (_: Exception) { null } ?: return@launch
                if (places[ended.item.itemId] === local && Ending.serverCaughtUp(told, local, at)) keep(ended.item, told)
            }
        }
    }
    private fun keep(item: JSONObject, data: JSONObject) { places[item.itemId] = data; shelf.keep(item.itemId, data); userData(item, data); changed() }
    private fun withPlace(item: JSONObject) = places[item.itemId]?.let { item.with("UserData" to it) } ?: item

    fun retry() { val failed = stage as? Stage.Failed ?: return; open(item, failed.place, sourceId = failed.sourceId) }
    /** The page closes. */
    fun leave() { if (stage == Stage.Closed && film == null) return; end("player closed"); shelf.close(); offered = NextOffer.NOTHING; stage = Stage.Closed }
    /**
     * Another app comes to the front. The place is reported and everything given back: many boxes have one decoder for
     * 4K, and the app may be ended at any time. [back] opens the film again, waiting at the same picture.
     */
    fun away() {
        when (val was = stage) {
            is Stage.Opening -> { end("away"); stage = Stage.Away(was.start, was.play, was.sourceId) }
            Stage.Playing -> { val left = film ?: return; end("away"); stage = Stage.Away(left.clock.place, !left.open && !left.paused, left.sourceId) }
            else -> return
        }
        offered = NextOffer.NOTHING; changed()
    }
    fun back() {
        // Nobody saw the countdown to the next episode: it begins again.
        if (stage == Stage.Over) { offer.reset(); overSince = now(); return }
        val was = stage as? Stage.Away ?: return; open(item, was.place, was.play, was.sourceId)
    }

    // Episodes

    fun neighbour(offset: Int): JSONObject? = Season.neighbour(shelf.row(item), item.itemId, offset)?.let(::withPlace)
    /** Another episode by the viewer's hand: from where it was left. */
    fun choose(episode: JSONObject) { if (episode.itemId != item.itemId) open(episode) else if (stage is Stage.Failed) retry() }
    fun step(offset: Int): Boolean { val next = neighbour(offset) ?: return false; open(next, follows = offset == 1); return true }
    fun takeOffer() { val next = neighbour(1) ?: return; open(next, 0.0.takeIf { withPlace(next).played }, follows = true) }
    fun refuseOffer() { offer.dismiss(); offered = NextOffer.NOTHING; if (stage == Stage.Over) finishVisit() else changed() }
    private fun finishVisit() { leave(); changed() }

    // Controls

    /** For how long the film has not moved although nobody paused it. */
    fun still(now: Long): Long = if (film?.let { it.open && !it.paused } == true) watchdog.still(now) else 0
    val paused: Boolean get() = film?.paused ?: (stage as? Stage.Opening)?.play?.not() ?: true
    /** The server is asked, or the file is being opened. */
    val opening: Boolean get() = stage is Stage.Opening || film?.open == false
    /** Before the file is open the wish is kept: the player says nothing yet, and another press must know of this one. */
    fun pause(on: Boolean) {
        val film = film
        if (film == null) (stage as? Stage.Opening)?.play = !on else { if (!film.open) film.paused = on; engine.pause(on) }
        changed()
    }
    fun seek(to: Double) {
        val film = film ?: return
        if (!film.open) { film.wanted = to; return }
        film.clock.jumped(to, now()); watchdog.restart(now()); engine.seek(to); film.reports.changed(moment(film)); changed()
    }
    fun speed(rate: Double) { rateWish = rate; val film = film ?: return; engine.speed(rate); film.reports.changed(moment(film).copy(rate = rate)); changed() }
    fun subtitle(track: SubtitleTrack?) { val film = film ?: return; subtitleWish = SubtitleWish.of(track); film.asked = track; engine.subtitle(track); film.reports.changed(moment(film)); changed() }
    fun audio(track: AudioTrack) { val film = film ?: return; audioWish = AudioWish(track.title, track.language); engine.audio(track); film.reports.changed(moment(film)); changed() }
    private fun moment(film: Film) = Moment(film.clock.place, film.paused, engine.rate, engine.stream(false)?.takeIf { it >= 0 }, engine.stream(true))

    // What the player says

    /** Its own events; those of a film that is no longer here do not come (PlaybackController.emit). */
    fun signal(name: String, value: Any? = null) {
        val film = film ?: return
        when (name) {
            "playing", "paused" -> {
                film.paused = name == "paused"
                if (!film.open) {
                    film.open = true; film.clock.opened(now()); watchdog.restart(now())
                    // It was asked for by its place in the server's list; the file's own is known only now.
                    film.asked?.takeIf { it.embedded != null }?.let(engine::subtitle)
                    film.reports.begin(moment(film))
                    film.wanted?.let { film.wanted = null; seek(it) }
                } else film.reports.changed(moment(film))
                changed()
            }
            "positionUpdate" -> (value as? Number)?.let { film.clock.heard(it.toDouble() / 1000, now()) }
            "seekingChanged" -> { if (value == false) film.clock.landed(); watchdog.restart(now()); changed() }
            "finished" -> {
                val duration = film.duration; val place = film.clock.place
                end("finished", at = if (duration > 0 && duration - place <= 10) duration else place)
                stage = Stage.Over; overSince = now(); look(now())
            }
            "canceled" -> { val text = engine.cutShort; val place = film.clock.place; end("canceled"); if (text != null) fail(text, place, film.sourceId) else finishVisit() }
            "error" -> { val place = if (film.open) film.clock.place else (film.wanted ?: film.playback.startSeconds); end("error"); fail("无法播放此媒体，请检查服务器连接后重试。", place, film.sourceId) }
        }
    }
    /** Twice a second while the page is shown. */
    fun tick() {
        val time = now()
        film?.let { film ->
            if (film.open) {
                film.reports.tick(moment(film))
                // Before the jump to the old place has happened the clock is at 0: an opening there must not be skipped.
                if (film.clock.settled) film.marker?.let { film.marker = null; engine.intro(it) }
                // The player itself says so of a separate file.
                film.asked?.let { if (engine.stream(true) == -1) { film.asked = null; subtitleWish = null; if (it.url == null) say("视频文件里没有找到这个字幕，可以选择其他字幕") } }
            }
            when (watchdog.look(film.clock.place, time, film.paused, !film.open)) {
                Watchdog.Fault.NEVER_OPENED -> { end("never opened"); fail("视频一直没有打开，请检查网络和服务器后重试。", film.playback.startSeconds, film.sourceId) }
                Watchdog.Fault.STALLED -> { val place = film.clock.place; end("stalled"); fail("播放长时间没有进展，请检查网络后重试。", place, film.sourceId) }
                null -> {}
            }
        }
        look(time)
    }
    private fun look(time: Long) {
        val film = film; val before = offered
        if (film != null && film.open) offered = offer.during(film.clock.place, film.duration, film.credits, engine.rate, neighbour(1) != null, automatic(), time)
        else if (stage == Stage.Over) {
            offered = offer.ended(neighbour(1) != null, automatic(), time)
            // The season may still be on its way when a short film ends.
            if (offered.kind == NextOffer.Kind.NONE) { if (offer.dismissed || !shelf.loading || time - overSince > 10_000) finishVisit(); return }
            if (offered.seconds == 0) { open(neighbour(1)!!, 0.0); return }
        }
        if (offered != before) changed()
    }

    /** The season around the episode. Its first page comes with the film, the rest when the list is opened. */
    inner class Shelf {
        private var season: String? = null; private var series: String? = null
        var list: List<JSONObject> = emptyList(); private set
        private var adjacent: List<JSONObject> = emptyList(); private var offset = 0; private var whole = false
        private var job: Job? = null
        /** The list was opened: this season is wanted to its end. */
        private var toEnd = false
        var loading = false; private set
        var error: String? = null; private set
        val seasonId get() = season
        val seriesId get() = series

        fun row(item: JSONObject) = if (Season.isEpisode(item) && Season.seasonOf(item) == season) Season.around(item, list, whole, adjacent) else emptyList()
        internal fun prepare(item: JSONObject, again: Boolean = false) {
            job?.cancel(); job = null; error = null; loading = false
            val own = Season.seasonOf(item); val show = Season.seriesOf(item)
            if (!Season.isEpisode(item) || own == null || show == null) { clear(); return }
            if (own != season || show != series || again) { clear(); season = own; series = show; list = Season.merge(emptyList(), listOf(item)) }
            adjacent = emptyList()
            if (list.size > 1 && Season.around(item, list, whole, emptyList()).isNotEmpty()) { if (toEnd) complete(); return }
            loading = true
            job = scope.launch {
                try {
                    if (offset == 0) page(show, own)
                    if (Season.around(item, list, whole, emptyList()).isEmpty()) {
                        val near = server.episodes(show, own, 0, item.itemId).items
                        adjacent = near.map(::withPlace); list = Season.merge(list, adjacent.filter { (it.text("SeasonId") ?: own) == own })
                    }
                } catch (stopped: CancellationException) { throw stopped } catch (failed: Exception) { error = failed.message ?: "服务器没有响应" }
                loading = false; if (toEnd && error == null) complete(); changed()
            }
        }
        private suspend fun page(show: String, own: String) {
            val page = server.episodes(show, own, offset, null)
            offset += page.items.size; list = Season.merge(list, page.items.map(::withPlace))
            whole = page.items.isEmpty() || page.total?.let { offset >= it } ?: (page.items.size < 100)
        }
        /** The list is open: a long season is read to its end. */
        fun complete() {
            if (whole || season == null) return
            toEnd = true; if (loading) return
            error = null; loading = true
            job = scope.launch {
                try { while (!whole && offset < 5000) { page(series!!, season!!); changed() } } catch (stopped: CancellationException) { throw stopped } catch (failed: Exception) { error = failed.message ?: "服务器没有响应" }
                loading = false; changed()
            }
        }
        fun retry() { prepare(item, again = true); complete() }
        internal fun keep(id: String, data: JSONObject) { list = list.map { if (it.itemId == id) it.with("UserData" to data) else it } }
        private fun clear() { season = null; series = null; list = emptyList(); adjacent = emptyList(); offset = 0; whole = false; toEnd = false }
        internal fun close() { job?.cancel(); job = null; loading = false }
    }
}
