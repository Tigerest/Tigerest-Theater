package top.tigerest.tv.core.anime

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.theater.readAtMost
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.EmbyClient.Companion.await
import top.tigerest.tv.core.child
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.list
import top.tigerest.tv.core.number
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.text
import top.tigerest.tv.core.texts
import top.tigerest.tv.core.words
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext
import kotlin.math.ceil

/** One Bangumi entry as the backend describes it. Any of it can be missing. Its cast and relations are not kept: nothing here shows them. */
internal data class AnimeSubject(
    val name: String? = null, val nameCn: String? = null, val aliases: List<String> = emptyList(), val date: String? = null,
    /** Episodes of the main story, without specials: what a season in the library is counted against. */ val episodes: Int? = null,
    val score: Double? = null, val votes: Int? = null, val rank: Int? = null, val collects: Int? = null,
    val tags: List<String> = emptyList(), val source: String? = null, val studios: List<String> = emptyList(), val directors: List<String> = emptyList(),
    /** When the first episode airs (UTC). */ val broadcastStart: String? = null, val end: String? = null, val summary: String? = null,
)

/** One Bangumi entry a season of a TMDB series corresponds to. A season aired in two parts has two, each with its range of episodes. */
internal data class AnimeSeasonMatch(
    val season: Int, val subject: String, val firstEpisode: Int? = null, val lastEpisode: Int? = null,
    /** The first and last air dates of the range, to check against the library's own episodes. */ val firstAired: String? = null, val lastAired: String? = null,
    /** How the match was made: manual (an administrator's), medium (bangumi-data), guess (found through TMDB by name and date); low is never used. */ val confidence: String? = null,
)
internal data class AnimeMovieMatch(val subject: String, val confidence: String? = null)

/** The backend's answer for a batch of works. Works it could not place are absent. */
internal data class AnimeWorks(
    /** By TMDB series id. */ val tv: Map<String, List<AnimeSeasonMatch>> = emptyMap(),
    /** By TMDB series id: the show's entries the backend put at no season. Their season is -1 and they have no episodes. */ val others: Map<String, List<AnimeSeasonMatch>> = emptyMap(),
    /** By TMDB film id. */ val movie: Map<String, AnimeMovieMatch> = emptyMap(), /** By Bangumi entry id. */ val subjects: Map<String, AnimeSubject> = emptyMap(),
    /** The backend is still finding out about some of what was asked: seconds until it is worth asking again. */ val again: Double? = null,
)

internal data class AnimeScheduleItem(
    val subject: String, val details: AnimeSubject, val episodes: List<Episode> = emptyList(),
    /** The cover's path on the backend, as the backend wrote it: [AnimeMetadataClient.imageUrl] decides whether it is one of its covers. */ val image: String? = null,
    /** Still airing from an earlier quarter. */ val carried: Boolean = false,
) {
    /** [sort]: Bangumi's number. A show numbered on across seasons does not match the library's. */
    data class Episode(val sort: Double, val aired: String)
}
internal data class AnimeSchedule(/** The quarter's first month ("2026-10"). */ val quarter: String, val items: List<AnimeScheduleItem> = emptyList())

/**
 * What one request for anime details asks about: the TMDB ids of works in the library, and for a series the seasons the
 * library holds. Nothing else of the library, the account or the server is sent.
 */
internal data class AnimeWorksRequest(val tv: List<Series> = emptyList(), val movie: List<String> = emptyList()) {
    data class Series(val id: String, val seasons: List<Int>)
    fun json(): String = JSONObject().put("tv", JSONArray().apply { tv.forEach { put(JSONObject().put("id", it.id).put("seasons", JSONArray(it.seasons))) } }).put("movie", JSONArray(movie)).toString()

    companion object {
        /** Works in one request, and the size of its body. */
        const val MAX_WORKS = 500; const val MAX_BYTES = 64 * 1024
        // Room for the braces and keys around the lists.
        private const val OVERHEAD = 32
        /** The season numbers the backend takes. */
        val SEASONS = 0..999
        private val number = Regex("[1-9][0-9]{0,9}")
        /** An id is whatever the library's owner typed into the server; only a TMDB number is worth asking about. */
        fun isId(id: String) = number.matches(id)

        /**
         * The requests that ask about all of these works, each within the backend's limits. Ids that are not TMDB numbers and
         * seasons out of range are left out; a work named twice is asked about once.
         */
        fun batches(tv: List<Series>, movie: List<String>): List<AnimeWorksRequest> {
            val batches = ArrayList<AnimeWorksRequest>(); var shows = ArrayList<Series>(); var films = ArrayList<String>(); var bytes = OVERHEAD
            fun close() { if (shows.isNotEmpty() || films.isNotEmpty()) batches += AnimeWorksRequest(shows, films); shows = ArrayList(); films = ArrayList(); bytes = OVERHEAD }
            fun room(size: Int) { if (shows.size + films.size >= MAX_WORKS || bytes + size > MAX_BYTES) close(); bytes += size }
            val seasons = LinkedHashMap<String, MutableSet<Int>>()
            for (one in tv) if (isId(one.id)) seasons.getOrPut(one.id) { sortedSetOf() } += one.seasons.filter { it in SEASONS }
            for ((id, numbers) in seasons) {
                // {"id":"…","seasons":[…]}, and a comma
                val size = 22 + id.length + numbers.sumOf { it.toString().length + 1 }
                room(size); shows += Series(id, numbers.toList())
            }
            for (id in movie.distinct()) if (isId(id)) { room(id.length + 3); films += id }
            close()
            return batches
        }
    }
}

/** [seconds]: null when the backend did not answer, or not in a form that can be used; else how long it is to be left alone. */
internal class AnimeMetadataException(message: String, val seconds: Double? = null) : Exception(message)

/**
 * The backend's anime details: Bangumi scores, tags, studios and air times, matched to TMDB ids. The interface is public
 * and needs no sign-in; a request carries no token, server id or user id.
 *
 * The wall works without it. Every failure is one error the caller answers by showing what the media server holds, and
 * after a failure the client stays quiet for a while instead of asking again for each batch.
 */
internal class AnimeMetadataClient(private val origin: String, private val headers: Map<String, String> = emptyMap(), http: OkHttpClient = EmbyClient.shared, private val now: () -> Long = System::currentTimeMillis) : AnimeDetailsApi {
    private val http = http.newBuilder().readTimeout(TIMEOUT, TimeUnit.SECONDS).callTimeout(35, TimeUnit.SECONDS).retryOnConnectionFailure(false).build()
    @Volatile private var quietUntil = 0L

    /** The anime details for one batch of works ([AnimeWorksRequest.batches]). */
    override suspend fun works(request: AnimeWorksRequest): AnimeWorks {
        require(request.tv.size + request.movie.size in 1..AnimeWorksRequest.MAX_WORKS && request.tv.all { AnimeWorksRequest.isId(it.id) } && request.movie.all(AnimeWorksRequest::isId))
        val body = request.json(); require(body.length <= AnimeWorksRequest.MAX_BYTES)
        return send("/works", body) { works(it) }
    }
    /** The shows airing in a quarter, named by its first month. */
    override suspend fun schedule(quarter: String): AnimeSchedule { require(isQuarter(quarter)); return send("/schedule?quarter=$quarter") { schedule(it) } }

    /** The address of a cover the schedule named; null for anything that is not one of the backend's covers. */
    override fun imageUrl(path: String?): String? = path?.takeIf { it.startsWith(IMAGES) && id.matches(it.substring(IMAGES.length)) }?.let { origin + it }

    private suspend fun <T> send(path: String, body: String? = null, read: (JSONObject) -> T?): T {
        val wait = quietUntil - now()
        if (wait > 0) throw AnimeMetadataException("paused", ceil(wait / 1000.0))
        val request = Request.Builder().url("$origin/community/v1/anime$path").header("Accept", "application/json").apply { headers.forEach { (name, value) -> header(name, value) } }
        if (body != null) request.post(body.toRequestBody(JSON))
        fun quiet(seconds: Double) { quietUntil = maxOf(quietUntil, now() + (seconds * 1000).toLong()) }
        try {
            return withContext(Dispatchers.IO) {
                http.newCall(request.build()).await().use { response ->
                    if (response.code == 429) {
                        val seconds = (response.header("Retry-After")?.toDoubleOrNull()?.takeIf { it.isFinite() } ?: PAUSE).coerceIn(1.0, 86_400.0)
                        quiet(seconds); throw AnimeMetadataException("busy", seconds)
                    }
                    val answer = response.body?.takeIf { response.isSuccessful && it.contentLength() <= MAX_ANSWER } ?: throw IOException("HTTP ${response.code}")
                    val bytes = answer.byteStream().readAtMost(MAX_ANSWER + 1)
                    if (bytes.size > MAX_ANSWER) throw IOException("too large")
                    JSONObject(String(bytes, Charsets.UTF_8)).child("data")?.let(read) ?: throw IOException("no data")
                }
            }
        } catch (error: CancellationException) { throw error }
        catch (error: AnimeMetadataException) { throw error }
        catch (error: Exception) { coroutineContext.ensureActive(); quiet(PAUSE); throw AnimeMetadataException("unavailable") }
    }

    companion object {
        /** Seconds nothing is asked after a failure that named no pause of its own, and an answer is waited for: the script's BACKEND_RETRY and BACKEND_TIMEOUT. */
        const val PAUSE = 30 * 60.0; private const val TIMEOUT = 20L
        private const val MAX_ANSWER = 8 * 1024 * 1024
        private const val IMAGES = "/community/v1/anime/images/"
        private val JSON = "application/json".toMediaType()
        private val quarter = Regex("[0-9]{4}-(01|04|07|10)")
        private val id = Regex("[A-Za-z0-9_-]{1,64}")
        fun isQuarter(text: String) = quarter.matches(text)

        // The backend is the client's own, but what it relays was written by others: every text and list is bounded, and a
        // field of another type is read as missing.
        private fun JSONObject.short(name: String, limit: Int = 200) = words(name)?.take(limit)
        private fun whole(value: Any?, range: IntRange = 0..1_000_000_000) = (value as? Number)?.toDouble()?.takeIf { it == Math.rint(it) && it >= range.first && it <= range.last }?.toInt()
        private fun JSONObject.count(name: String, range: IntRange = 0..1_000_000_000) = whole(opt(name), range)
        /** An id written as text or as a number. */
        private fun JSONObject.key(name: String) = (text(name) ?: count(name)?.toString())?.takeIf(id::matches)
        private fun JSONObject.lines(name: String, limit: Int, pool: TextPool, length: Int = 80) = texts(name).mapNotNull { it.trim().take(length).ifEmpty { null } }.take(limit).map(pool::of)
        private fun JSONArray.day(at: Int) = (opt(at) as? String)?.trim()?.take(40)?.ifEmpty { null }
        private fun JSONObject.each(name: String, with: (String, JSONObject) -> Unit) { val all = child(name) ?: return; for (key in all.keys()) all.child(key)?.let { with(key, it) } }

        fun subject(value: JSONObject, pool: TextPool = TextPool()) = AnimeSubject(value.short("name"), value.short("nameCn"), value.lines("aliases", 12, pool), value.short("date", 40), value.count("eps", 0..100_000),
            value.number("score")?.takeIf { it in 0.0..10.0 }, value.count("votes"), value.count("rank", 1..1_000_000_000), value.count("collects"), value.lines("tags", 16, pool, 40), value.short("source", 40)?.let(pool::of),
            value.lines("studios", 8, pool), value.lines("directors", 8, pool), value.child("broadcast")?.short("start", 40), value.short("end", 40), value.short("summary", 4000))

        private fun match(season: Int, value: JSONObject, pool: TextPool): AnimeSeasonMatch? {
            val episodes = value.list("episodes")?.takeIf { it.length() == 2 }; val aired = value.list("airs")
            return AnimeSeasonMatch(season, value.key("subject") ?: return null, whole(episodes?.opt(0)), whole(episodes?.opt(1)), aired?.day(0), aired?.day(1), value.short("match", 16)?.let(pool::of))
        }
        fun works(data: JSONObject): AnimeWorks {
            val pool = TextPool()
            val tv = HashMap<String, List<AnimeSeasonMatch>>(); val others = HashMap<String, List<AnimeSeasonMatch>>(); val movie = HashMap<String, AnimeMovieMatch>(); val subjects = HashMap<String, AnimeSubject>()
            data.each("tv") { tmdb, entry ->
                if (!AnimeWorksRequest.isId(tmdb)) return@each
                // By season. The parts of a season stay in the order the backend wrote them; the index reads the last one as the latest.
                val seasons = entry.child("seasons"); val numbers = seasons?.keys()?.asSequence()?.mapNotNull { key -> key.toIntOrNull()?.takeIf { it in 0..1000 }?.let { it to key } }?.sortedBy { it.first }?.toList().orEmpty()
                numbers.flatMap { (number, key) -> seasons!!.objects(key).take(8).mapNotNull { match(number, it, pool) } }.takeIf { it.isNotEmpty() }?.let { tv[tmdb] = it }
                entry.objects("others").take(24).mapNotNull { match(-1, it, pool)?.copy(firstEpisode = null, lastEpisode = null) }.takeIf { it.isNotEmpty() }?.let { others[tmdb] = it }
            }
            data.each("movie") { tmdb, entry -> if (AnimeWorksRequest.isId(tmdb)) entry.key("subject")?.let { movie[tmdb] = AnimeMovieMatch(it, entry.short("match", 16)) } }
            data.each("subjects") { key, value -> if (id.matches(key)) subjects[key] = subject(value, pool) }
            return AnimeWorks(tv, others, movie, subjects, data.number("again")?.takeIf { it > 0 })
        }
        fun schedule(data: JSONObject): AnimeSchedule? {
            val quarter = data.text("quarter")?.takeIf(::isQuarter) ?: return null; val entries = data.list("items") ?: return null; val pool = TextPool()
            return AnimeSchedule(quarter, entries.objects().take(1000).mapNotNull { entry ->
                AnimeScheduleItem(entry.key("subject") ?: return@mapNotNull null, subject(entry, pool),
                    entry.objects("episodes").mapNotNull { one -> AnimeScheduleItem.Episode(one.number("sort") ?: return@mapNotNull null, one.short("airdate", 40) ?: return@mapNotNull null) }.take(2000), entry.short("image"), entry.flag("carried") == true)
            })
        }
    }
}
