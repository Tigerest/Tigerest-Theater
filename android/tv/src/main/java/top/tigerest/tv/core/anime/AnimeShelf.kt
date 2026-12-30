package top.tigerest.tv.core.anime

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.tv.core.ServerException
import java.io.IOException
import java.time.ZoneId
import kotlin.coroutines.coroutineContext

// Reading a library and keeping it. The order and the rules are those of the second half of native/animeIndex.js (`Shelf`
// and `AnimeStore`), by way of AppleCore/Anime/AnimeShelf.swift; where that is an actor, everything here runs on one lane:
// a dispatcher that does one thing at a time, off the main thread.

/** One thing at a time, on a thread of the pool. */
internal fun animeLane(): CoroutineDispatcher = Dispatchers.IO.limitedParallelism(1)

/** What [AnimeBackend] asks for: [AnimeMetadataClient], or what a test answers. */
internal interface AnimeDetailsApi { suspend fun works(request: AnimeWorksRequest): AnimeWorks; suspend fun schedule(quarter: String): AnimeSchedule; fun imageUrl(path: String?): String? }

/**
 * What the backend knows of the works in the user's libraries: asked for by TMDB id and season number only, kept on the
 * device, asked again when it has been known for long enough. Every failure leaves the wall with what it had; the backend
 * may not exist at all.
 */
internal class AnimeBackend(private val client: AnimeDetailsApi, private val store: AnimeIndexStore?, private val now: () -> Long = System::currentTimeMillis, private val lane: CoroutineDispatcher = animeLane()) {
    private var record = AnimeWorksRecord(); private var loaded = false
    private val schedules = HashMap<String, AnimeScheduleRecord>()

    private fun load() { if (!loaded) { loaded = true; store?.read(AnimeWorksRecord, AnimeIndexStore.Part.Metadata)?.let { record = it.record } } }
    suspend fun works(): AnimeWorks = withContext(lane) { load(); record.works }
    /** The address of a cover the schedule named, for a show the library does not hold. */
    fun imageUrl(path: String?): String? = client.imageUrl(path)

    /** Ask about what this library holds and the device does not know yet, or has known for long enough. true when the backend answered: the index is then worth building again. */
    suspend fun learn(index: AnimeIndex): Boolean = withContext(lane) {
        load()
        val asked = now().toDouble(); val batches = questions(index, asked)
        var answered = false
        try {
            for (batch in batches) {
                val answer = client.works(batch)
                // An id the backend has nothing for is remembered too, and not asked about again for a week, unless the backend says it is
                // still finding out (`again`, in seconds): then once more after that, and no more than three times over.
                val retry = answer.again?.let { asked + it.coerceIn(60.0, 3600.0) * 1000 }
                fun tries(before: Int?) = (before ?: 0) + 1
                val tv = HashMap(record.tv); val movie = HashMap(record.movie)
                for (one in batch.tv) {
                    val got = answer.tv[one.id].orEmpty(); val tried = tries(tv[one.id]?.tries); val lacks = one.seasons.any { number -> number > 0 && got.none { it.season == number } }; val again = retry?.takeIf { lacks && tried <= RETRIES }
                    tv[one.id] = AnimeWorksRecord.Series(asked, one.seasons, got, answer.others[one.id].orEmpty(), again, if (again != null) tried else 0)
                }
                for (id in batch.movie) {
                    val got = answer.movie[id]; val tried = tries(movie[id]?.tries); val again = retry?.takeIf { got == null && tried <= RETRIES }
                    movie[id] = AnimeWorksRecord.Movie(asked, got, again, if (again != null) tried else 0)
                }
                // New maps, not the old ones changed: an index may be reading those on another thread.
                record = AnimeWorksRecord(tv, movie, record.subjects + answer.subjects); answered = true
            }
        } catch (error: CancellationException) { throw error }
        // What was answered before a later batch failed is kept: a library of thousands is not begun again from its first.
        catch (error: AnimeMetadataException) {}
        if (answered) save()
        answered
    }

    private fun questions(index: AnimeIndex, asked: Double): List<AnimeWorksRequest> {
        class Show { val seasons = sortedSetOf<Int>(); var current = false }
        // One TMDB id can be on two cards (Emby holds the show twice, each with seasons of its own): it is asked about once, for the
        // seasons of both and those asked before, so that neither answer replaces the other and the next look finds nothing missing.
        val shows = LinkedHashMap<String, Show>(); val films = LinkedHashSet<String>()
        // An id is whatever the library's owner typed into Emby; only a TMDB number is worth asking about.
        for (card in index.cards) {
            val id = card.row.tmdb; if (!AnimeWorksRequest.isId(id)) continue
            if (card.movie) { films += id; continue }
            val seasons = card.seasons.map { it.number }.filter { it in AnimeWorksRequest.SEASONS }; if (seasons.isEmpty()) continue
            shows.getOrPut(id) { Show() }.let { it.seasons += seasons; if (card.airing || card.seasons.any { season -> season.upcoming }) it.current = true }
        }
        /** Long enough ago, or the backend was still finding out and it is time. */
        fun due(at: Double, retry: Double?, stands: Double) = retry != null && asked >= retry || asked - at > stands
        val tv = shows.mapNotNull { (id, show) ->
            val known = record.tv[id]
            if (known != null && !due(known.at, known.retry, if (show.current) AIRING_TTL else WORKS_TTL) && known.asked.containsAll(show.seasons)) null
            else AnimeWorksRequest.Series(id, (show.seasons + known?.asked.orEmpty()).toSortedSet().toList())
        }
        return AnimeWorksRequest.batches(tv, films.filter { id -> record.movie[id]?.let { due(it.at, it.retry, WORKS_TTL) } ?: true })
    }

    /** Milliseconds until the first of the ids the backend is still finding out about is worth asking again; null when there is none. */
    suspend fun retryDelay(): Long? = withContext(lane) { load(); (record.tv.values.mapNotNull { it.retry } + record.movie.values.mapNotNull { it.retry }).minOrNull()?.let { maxOf(0L, it.toLong() - now()) } }

    /** This quarter's broadcasts as the backend lists them; the kept answer while it is fresh or the backend does not answer, else null. */
    suspend fun schedule(clock: AnimeClock): AnimeSchedule? = withContext(lane) {
        val quarter = clock.quarter; val part = AnimeIndexStore.Part.Schedule(quarter)
        val kept = schedules[quarter] ?: store?.read(AnimeScheduleRecord, part)?.record?.also { schedules[quarter] = it }
        if (kept != null && now() - kept.at < SCHEDULE_TTL) return@withContext kept.schedule
        val answer = try { client.schedule(quarter) } catch (error: AnimeMetadataException) { return@withContext kept?.schedule }
        val fresh = AnimeScheduleRecord(now().toDouble(), answer); schedules[quarter] = fresh
        keep { store?.write(AnimeScheduleRecord, part, fresh, now()) }
        answer
    }

    private fun save() {
        // What no library has asked about for a month goes, and with it the subjects only it used.
        val at = now(); val tv = record.tv.filterValues { at - it.at <= FORGET }; val movie = record.movie.filterValues { at - it.at <= FORGET }; val used = HashSet<String>()
        for (one in tv.values) { one.matches.mapTo(used) { it.subject }; one.others.mapTo(used) { it.subject } }
        for (one in movie.values) one.match?.let { used += it.subject }
        record = AnimeWorksRecord(tv, movie, record.subjects.filterKeys { it in used })
        keep { store?.write(AnimeWorksRecord, AnimeIndexStore.Part.Metadata, record, at) }
    }

    companion object {
        /** How long an answer stands: a week, a day for what is airing or about to, six hours for the schedule. What no library asked about for a month is dropped. */
        const val WORKS_TTL = 7 * AnimeDays.DAY; const val AIRING_TTL = AnimeDays.DAY; const val SCHEDULE_TTL = 6 * AnimeDays.HOUR; const val FORGET = 30 * AnimeDays.DAY
        /** How often an id the backend is still finding out about is asked again. */
        const val RETRIES = 3
        /** A device without room keeps nothing; the wall stands all the same. true when it was kept. */
        fun keep(write: () -> Unit): Boolean = try { write(); true } catch (error: IOException) { false } catch (error: SecurityException) { false }
    }
}

/**
 * One library of the signed-in user: its rows, the index built from them, and whoever wants to know when it changes.
 *
 * The first time, what makes a wall comes first (the shows, their seasons, what aired in the last 120 days) and every
 * episode follows. Afterwards the wall opens from the device's record, and only what changed on the server and what the
 * user watched or marked is read.
 *
 * Any function may be called from the main thread. The reading goes on when the page that asked for it is left; it ends
 * with [stop] or with [scope]. [backend]: null when anime details are switched off; the wall then goes by Emby alone.
 */
internal class AnimeShelf(
    val view: View, private val kind: AnimeLibraryKind, private val reader: AnimeLibraryReader, private val store: AnimeIndexStore?, private val backend: AnimeBackend?, scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis, private val zone: () -> ZoneId = ZoneId::systemDefault, private val lane: CoroutineDispatcher = animeLane(),
) {
    class View(val id: String, val name: String, /** Emby's collection type: 'tvshows' or 'movies'. */ val type: String)
    class Snapshot(/** null until the first lists are in. */ val index: AnimeIndex? = null, /** Reading all of it, the first time or again. */ val busy: Boolean = false, /** Why the library was not read, in words for the viewer. */ val error: String? = null, /** The server did not answer. */ val unanswered: Boolean = false)

    private class Rows(
        val series: HashMap<String, AnimeWorkRow> = HashMap(), val seasons: HashMap<String, AnimeSeasonRow> = HashMap(), val episodes: HashMap<String, AnimeEpisodeRow> = HashMap(), val movies: HashMap<String, AnimeWorkRow> = HashMap(),
        val strayTmdb: HashMap<String, String> = HashMap(),
    ) {
        fun copy() = Rows(HashMap(series), HashMap(seasons), HashMap(episodes), HashMap(movies), HashMap(strayTmdb))
        fun count(type: AnimeItemType) = when (type) { AnimeItemType.SERIES -> series.size; AnimeItemType.SEASON -> seasons.size; AnimeItemType.EPISODE -> episodes.size; AnimeItemType.MOVIE -> movies.size }
        /** true when it is new or another than it was. */
        fun take(type: AnimeItemType, item: JSONObject, read: AnimeRows): Boolean = when (type) {
            AnimeItemType.SERIES -> read.series(item).let { put(series, it.id, it) }; AnimeItemType.SEASON -> read.season(item).let { put(seasons, it.id, it) }
            AnimeItemType.EPISODE -> read.episode(item).let { put(episodes, it.id, it) }; AnimeItemType.MOVIE -> read.movie(item).let { put(movies, it.id, it) }
        }
        fun <T> put(list: HashMap<String, T>, id: String, row: T): Boolean = if (list[id] == row) false else { list[id] = row; true }
        fun lists(complete: Boolean) = AnimeLists(series.values, seasons.values, episodes.values, movies.values, strayTmdb, complete)
    }
    private class Meta(val full: Double, val synced: Double, val delta: Boolean, val userDelta: Boolean, val skew: List<Int>)

    private val types = AnimeItemType.of(kind)
    private val own = CoroutineScope(scope.coroutineContext + SupervisorJob(scope.coroutineContext[Job]) + lane)
    private var rows: Rows? = null; private var complete = false; private var meta: Meta? = null
    private var stored = 0.0; private var checked = Double.NEGATIVE_INFINITY
    private var started = false; private var refreshing = false; private var askedMeanwhile = false
    @Volatile private var stopped = false
    private var index: AnimeIndex? = null; private var hidden: Map<String, String> = emptyMap()
    private var busy = false; private var error: String? = null; private var unanswered = false
    private var learning: Job? = null; private var again: Job? = null
    private val told = MutableStateFlow(Snapshot())
    /** The index as it is now, and again every time it is built. */
    val state: StateFlow<Snapshot> = told.asStateFlow()

    private val ms get() = now().toDouble()
    private fun tell() { if (!stopped) told.value = Snapshot(index, busy, error, error != null && unanswered) }
    /** Runs in the shelf's own scope, so that leaving the page does not cut a reading short. */
    private suspend fun <T> here(otherwise: T, work: suspend () -> T): T {
        if (stopped) return otherwise
        val job = own.async { work() }
        return try { job.await() } catch (error: CancellationException) { coroutineContext.ensureActive(); otherwise }
    }

    /** The signed-in user left, or the wall was switched off: nothing more is read or told. */
    fun stop() { stopped = true; own.cancel() }
    private suspend fun live() { coroutineContext.ensureActive(); if (stopped) throw CancellationException("stopped") }

    private fun fail(error: Exception) {
        busy = false
        if (error is CancellationException) throw error
        this.error = (error as? ServerException)?.message ?: "没有读到这个媒体库"; unanswered = (error as? ServerException)?.unanswered == true
        tell()
    }

    private suspend fun rebuild() {
        val works = backend?.works()
        val rows = rows ?: return; live()
        val library = AnimeLibrary.of(view.id, view.name, view.type, rows.lists(complete))
        hidden = library.hidden; index = AnimeIndex(library, works, AnimeClock(ms, zone())); error = null
        tell()
    }

    /**
     * The app stayed on a page over midnight, or over the hour at which the schedule's day begins: the index is built again, or
     * the table would show yesterday as today.
     */
    suspend fun turned(): Boolean = here(false) {
        val index = index
        if (index == null || rows == null || index.clock.isSameDay(AnimeClock(ms, zone()))) false else { rebuild(); true }
    }

    /** Ask the backend, off to the side: the wall does not wait for it. */
    private fun learn() {
        val backend = backend ?: return; val index = index ?: return
        if (learning != null || stopped) return
        learning = own.launch {
            val answered = try { backend.learn(index) } finally { learning = null }
            if (!answered) return@launch
            rebuild()
            // What the library came to hold while that was under way (the seasons only its episodes tell of).
            learn()
            // What the backend was still finding out about is asked for once more when it said to.
            if (again == null) backend.retryDelay()?.let { wait -> again = own.launch { delay(wait + 1000); again = null; learn() } }
        }
    }

    /** The Emby id of one episode of a card, for playing it: the copy not watched yet when the library holds the episode twice. */
    suspend fun episodeId(card: String, season: Int, number: Int): String? = here(null) {
        val rows = rows ?: return@here null
        var unseen: String? = null; var seen: String? = null
        for (row in rows.episodes.values) {
            if (row.episode.number != number) continue
            val under = rows.seasons[row.season]; if ((under?.number ?: row.seasonNumber) != season) continue
            val above = under?.series?.ifEmpty { null } ?: row.series
            if ((hidden[above] ?: above) != card && (hidden[row.series] ?: row.series) != card) continue
            // Of several, the one whose id comes first.
            if (!row.episode.played) { if (unseen == null || row.id < unseen) unseen = row.id } else if (seen == null || row.id < seen) seen = row.id
        }
        unseen ?: seen
    }

    /** From the device's record when there is one, else from the server. */
    suspend fun start() { here(Unit) { begin() } }
    private suspend fun begin() {
        if (started) return
        started = true
        try {
            val record = store?.read(AnimeShelfRecord, AnimeIndexStore.Part.Library(view.id))?.record?.takeIf { it.type == view.type } ?: return download()
            val held = Rows()
            for (row in record.lists.series) held.series[row.id] = row
            for (row in record.lists.seasons) held.seasons[row.id] = row
            for (row in record.lists.episodes) held.episodes[row.id] = row
            for (row in record.lists.movies) held.movies[row.id] = row
            held.strayTmdb += record.lists.strayTmdb
            rows = held; complete = true; stored = record.synced
            meta = Meta(record.full, record.synced, record.delta, record.userDelta, record.skew.takeIf { it.size == types.size } ?: types.map { 0 })
            rebuild(); learn(); look(true)
        } catch (error: Exception) { fail(error) }
    }

    /** The TMDB ids of Series items that hold seasons or episodes without being listed. */
    private suspend fun strays(into: Rows) {
        val unknown = AnimeLibrary.strays(into.lists(true)).filter { it !in into.strayTmdb }
        if (unknown.isNotEmpty()) into.strayTmdb += reader.strayTmdb(unknown)
    }

    /** All of it. */
    private suspend fun download() {
        val first = rows == null; val read = AnimeRows(); var fresh = Rows()
        busy = true; tell()
        val synced: Double
        suspend fun list(type: AnimeItemType, query: Map<String, String> = emptyMap()) = reader.items(view.id, type, query) { fresh.take(type, it, read) }
        if (kind == AnimeLibraryKind.MOVIES) synced = list(AnimeItemType.MOVIE)?.toDouble() ?: ms
        else {
            val since = AnimeLibraryReader.stamp(ms - RECENT)
            synced = coroutineScope {
                val series = async { list(AnimeItemType.SERIES) }; val seasons = async { list(AnimeItemType.SEASON) }
                val lately = if (first) async { list(AnimeItemType.EPISODE, mapOf("MinPremiereDate" to since)) } else null
                seasons.await(); lately?.await(); series.await()?.toDouble()
            } ?: ms
            strays(fresh); live()
            if (first) { rows = fresh; complete = false; rebuild(); learn() }
            // The wall is shown from those lists while every episode is read into one of its own.
            fresh = Rows(fresh.series, fresh.seasons, strayTmdb = HashMap(fresh.strayTmdb))
            list(AnimeItemType.EPISODE); strays(fresh)
        }
        // A server that ignores these two would answer every check with the whole list.
        val ahead = AnimeLibraryReader.stamp(synced + 365 * AnimeDays.DAY)
        val delta = reader.total(view.id, types, mapOf("MinDateLastSaved" to ahead)) == 0
        val userDelta = kind == AnimeLibraryKind.SERIES && reader.total(view.id, listOf(AnimeItemType.EPISODE), mapOf("MinDateLastSavedForUser" to ahead)) == 0
        // How far the server's own counts are from what its lists gave. Nothing, as a rule; a server where they differ is not read in full
        // again at every check because of it.
        val skew = types.map { reader.total(view.id, listOf(it)) - fresh.count(it) }
        live()
        rows = fresh; complete = true; busy = false; meta = Meta(ms, synced, delta, userDelta, skew)
        rebuild(); learn(); save()
    }

    /** What changed on the server since the last check, and what this user has watched or marked since. [force]: check now, even right after another. true when the index was built again. */
    suspend fun refresh(force: Boolean = false): Boolean = here(false) { look(force) }
    private suspend fun look(force: Boolean): Boolean {
        // A first read that failed part way is read again, not left where it stopped.
        if (started && !complete && error != null && !busy && !refreshing) { started = false; error = null; tell(); begin(); return complete }
        if (rows == null || !complete || meta == null || busy || !force && ms - checked < REFRESH_GAP) return false
        // Something was watched while the lists were being read: they may be from before it, so they are read once more.
        if (refreshing) { askedMeanwhile = force || askedMeanwhile; return false }
        checked = ms; refreshing = true
        val changed = try { check() } catch (error: Exception) { fail(error); false } finally { refreshing = false }
        return if (askedMeanwhile) { askedMeanwhile = false; look(true) || changed } else changed
    }

    private suspend fun check(): Boolean {
        val meta = meta ?: return false
        if (ms - meta.full > RENEW) { download(); return true }
        val held = rows?.copy() ?: return false; val read = AnimeRows()
        var changed = false; var synced = meta.synced; val since = AnimeLibraryReader.stamp(meta.synced - OVERLAP)
        if (meta.delta) types.forEachIndexed { at, type ->
            val date = reader.items(view.id, type, mapOf("MinDateLastSaved" to since)) { if (held.take(type, it, read)) changed = true }
            if (at == 0) synced = date?.toDouble() ?: ms
        }
        /** Favourites, and for a film whether it was watched. */
        suspend fun marks(type: AnimeItemType, list: HashMap<String, AnimeWorkRow>) = reader.items(view.id, type, AnimeLibraryReader.STATE) { item -> list[AnimeRows.id(item)]?.let { if (held.put(list, it.id, it.copy(user = read.user(item)))) changed = true } }
        suspend fun watched(query: Map<String, String>, with: (AnimeEpisodeRow, JSONObject) -> AnimeEpisodeRow) =
            reader.items(view.id, AnimeItemType.EPISODE, AnimeLibraryReader.STATE + query) { item -> held.episodes[AnimeRows.id(item)]?.let { if (held.put(held.episodes, it.id, with(it, item))) changed = true } }
        if (kind == AnimeLibraryKind.MOVIES) marks(AnimeItemType.MOVIE, held.movies)
        else {
            marks(AnimeItemType.SERIES, held.series)
            if (meta.userDelta) watched(mapOf("MinDateLastSavedForUser" to since)) { row, item -> read.watched(row, item) }
            // The count of watched episodes tells whether that was all of it.
            if (!meta.userDelta || reader.total(view.id, listOf(AnimeItemType.EPISODE), mapOf("IsPlayed" to "true")) != held.episodes.values.count { it.episode.played }) {
                val seen = HashSet<String>()
                watched(mapOf("IsPlayed" to "true")) { row, item -> seen += row.id; read.watched(row, item, true) }
                for (row in held.episodes.values.filter { it.episode.played && it.id !in seen }) { held.episodes[row.id] = row.copy(episode = row.episode.copy(played = false)); changed = true }
            }
        }
        // Items that are gone, or that the changes did not bring: the counts no longer agree.
        types.forEachIndexed { at, type -> if (reader.total(view.id, listOf(type)) - held.count(type) != meta.skew[at]) { download(); return true } }
        strays(held); live()
        rows = held; this.meta = Meta(meta.full, synced, meta.delta, meta.userDelta, meta.skew); error = null
        if (changed) rebuild() else tell()
        // An unchanged library is written again only to move its date along.
        if (changed || synced - stored > AnimeDays.DAY / 4) save()
        learn()
        return changed
    }

    private fun save() {
        val rows = rows ?: return; val meta = meta ?: return; val store = store ?: return
        if (!complete || stopped) return
        if (AnimeBackend.keep { store.write(AnimeShelfRecord, AnimeIndexStore.Part.Library(view.id), AnimeShelfRecord(view.type, view.name, meta.full, meta.synced, meta.delta, meta.userDelta, meta.skew, rows.lists(true)), now()) }) stored = meta.synced
    }

    companion object {
        /** What aired this lately is read first, so the wall can open. */
        const val RECENT = 120 * AnimeDays.DAY
        /** Changes are asked for from a little before the last check. */
        const val OVERLAP = 10 * AnimeDays.MINUTE
        /** A library is read in full again this often; two checks of one library are at least this far apart. */
        const val RENEW = 30 * AnimeDays.DAY; const val REFRESH_GAP = 20_000.0
    }
}
