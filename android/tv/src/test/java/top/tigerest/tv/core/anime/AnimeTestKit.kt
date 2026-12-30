package top.tigerest.tv.core.anime

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.yield
import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.Session
import top.tigerest.tv.core.child
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.text
import top.tigerest.tv.core.texts
import top.tigerest.tv.core.with
import java.io.File
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneId

/** An object with these fields; null is JSON's null. */
internal fun json(vararg fields: Pair<String, Any?>) = JSONObject().apply { fields.forEach { (name, value) -> put(name, when (value) { null -> JSONObject.NULL; is Collection<*> -> JSONArray(value); else -> value }) } }

/** A clock the test moves. */
internal class TestClock(time: String) { var ms = Instant.parse(time).toEpochMilli(); fun advance(seconds: Int) { ms += seconds * 1000L } }

/** An invented Emby: it answers the reader's queries from a list of items the test edits. */
internal class FakeEmby(private val clock: TestClock) : AnimeLibraryApi {
    private val items = sortedMapOf<String, JSONObject>()
    val queries = ArrayList<Map<String, String>>()
    /** A server that ignores MinDateLastSaved, or MinDateLastSavedForUser. */
    var ignoresChanges = false; var ignoresUserChanges = false
    var failing: (Map<String, String>) -> Boolean = { false }
    /** Nobody is there at all; how often that was found out. */
    var gone = false; var missed = 0
    private val stamp get() = AnimeLibraryReader.stamp(clock.ms.toDouble())

    /** Adds or replaces an item, saved now. */
    fun put(vararg fields: Pair<String, Any?>) { val item = json(*fields).put("_saved", stamp); items[item.text("Id")!!] = item }
    fun remove(id: String) { items -= id }
    /** The user watched it (or took that back), now. */
    fun watch(id: String, played: Boolean = true, tellsTheServer: Boolean = true) {
        val item = items.getValue(id).with("UserData" to json("Played" to played, "LastPlayedDate" to if (played) stamp else null))
        items[id] = if (tellsTheServer) item.put("_userSaved", stamp) else item
    }
    fun series(id: String, name: String, tmdb: String) = put("Id" to id, "Type" to "Series", "Name" to name, "SortName" to name, "ProductionYear" to 2026, "PremiereDate" to "2026-10-07T00:00:00.0000000Z", "ProviderIds" to json("Tmdb" to tmdb),
        "DateCreated" to "2026-10-07T10:00:00.0000000Z", "ImageTags" to json("Primary" to "p$id"), "UserData" to json("IsFavorite" to false, "Played" to false))
    fun season(id: String, of: String, number: Int) = put("Id" to id, "Type" to "Season", "SeriesId" to of, "IndexNumber" to number, "PremiereDate" to "2026-10-07T00:00:00.0000000Z")
    fun episode(id: String, of: String, season: String, number: Int, aired: String, played: Boolean = false) = put("Id" to id, "Type" to "Episode", "SeriesId" to of, "SeasonId" to season, "ParentIndexNumber" to 1, "IndexNumber" to number,
        "PremiereDate" to "${aired}T00:00:00.0000000Z", "DateCreated" to "${aired}T15:00:00.0000000Z", "UserData" to json("Played" to played, "LastPlayedDate" to if (played) "${aired}T16:00:00.0000000Z" else null))
    fun movie(id: String, name: String, tmdb: String, played: Boolean = false) = put("Id" to id, "Type" to "Movie", "Name" to name, "SortName" to name, "ProductionYear" to 2020, "PremiereDate" to "2020-05-05T00:00:00.0000000Z", "ProviderIds" to json("Tmdb" to tmdb),
        "DateCreated" to "2024-01-01T09:00:00.0000000Z", "RunTimeTicks" to 60_000_000_000, "Genres" to listOf("动画"), "UserData" to json("Played" to played, "IsFavorite" to false))

    override suspend fun page(query: Map<String, String>): EmbyClient.BulkPage {
        queries += HashMap(query)
        // An answer takes time: whoever waits for something else goes on meanwhile.
        yield()
        if (gone) { missed++; throw ServerException("连不上服务器", cause = java.net.ConnectException()) }
        if (failing(query)) throw ServerException("连不上服务器")
        fun since(field: String, name: String, list: List<JSONObject>) = query[name]?.let { from -> list.filter { it.text(field).orEmpty() >= from } } ?: list
        val ids = query["Ids"]?.split(","); val types = query["IncludeItemTypes"].orEmpty().split(",")
        var list = items.values.filter { if (ids != null) it.text("Id") in ids else it.text("Type") in types }
        list = since("PremiereDate", "MinPremiereDate", list)
        if (!ignoresChanges) list = since("_saved", "MinDateLastSaved", list)
        if (!ignoresUserChanges) list = since("_userSaved", "MinDateLastSavedForUser", list)
        if (query["IsPlayed"] == "true") list = list.filter { it.child("UserData")?.flag("Played") == true }
        return EmbyClient.BulkPage(list.drop(query["StartIndex"]?.toInt() ?: 0).take(query["Limit"]?.toInt() ?: 100), if (query["EnableTotalRecordCount"] == "true") list.size else null, clock.ms)
    }
}

/** An invented backend: what it was asked, and [answer] read the way the client reads it. An answer of null is no answer. */
internal class FakeDetails(private val clock: TestClock, private val answer: (String, JSONObject) -> JSONObject?) : AnimeDetailsApi {
    val asked = ArrayList<Pair<String, JSONObject>>()
    /** The series asked about in one of the requests. */
    fun series(at: Int): List<JSONObject> = asked[at].second.let { body -> (0 until body.getJSONArray("tv").length()).map { body.getJSONArray("tv").getJSONObject(it) } }
    private var quietUntil = 0L
    private fun ask(path: String, body: JSONObject): JSONObject {
        if (clock.ms < quietUntil) throw AnimeMetadataException("paused")
        asked += path to body
        return answer(path, body) ?: run { quietUntil = clock.ms + (AnimeMetadataClient.PAUSE * 1000).toLong(); throw AnimeMetadataException("unavailable") }
    }
    override suspend fun works(request: AnimeWorksRequest) = AnimeMetadataClient.works(ask("works", JSONObject(request.json())))
    override suspend fun schedule(quarter: String) = AnimeMetadataClient.schedule(ask("schedule?quarter=$quarter", JSONObject()))!!
    override fun imageUrl(path: String?) = path?.let { "http://127.0.0.1$it" }
}

internal fun testSession(address: String = "https://emby.test/emby/", user: String = "user1") = Session(address, user, "private-token", "tv-device")
internal fun temporaryFolder(): File = Files.createTempDirectory("anime-index").toFile().apply { deleteOnExit() }

/** A library last touched a day before the wall first opens, on a clock the test moves; everything runs on the test's own scheduler. */
internal class TestWorld(private val test: TestScope) {
    val clock = TestClock("2026-12-08T12:40:00Z"); val emby = FakeEmby(clock); val root = temporaryFolder(); val zone: ZoneId = ZoneId.of("Asia/Shanghai")
    val store = AnimeIndexStore(root, testSession())
    val scope: CoroutineScope get() = test.backgroundScope
    val lane = StandardTestDispatcher(test.testScheduler)

    init {
        // A show airing on Wednesdays, nine episodes in, seven watched; an older one never opened.
        emby.series("s1", "星海旅团", "9001"); emby.season("a1", "s1", 1)
        for (number in 1..9) emby.episode("e1-$number", "s1", "a1", number, AnimeDays.add("2026-10-07", (number - 1) * 7), number <= 7)
        emby.series("s2", "旧日回声", "9002"); emby.season("a2", "s2", 1)
        for (number in 1..3) emby.episode("e2-$number", "s2", "a2", number, AnimeDays.add("2024-01-05", (number - 1) * 7))
        emby.movie("m1", "风之城", "9500", true); emby.movie("m2", "光物语", "9501")
        clock.advance(86_400)
    }
    fun shelf(type: String = "tvshows", backend: AnimeBackend? = null) = AnimeShelf(AnimeShelf.View(if (type == "tvshows") "lib1" else "lib2", "番剧", type), AnimeLibraryKind.of(type)!!, AnimeLibraryReader(emby), store, backend, scope, { clock.ms }, { zone }, lane)
    fun backend(details: AnimeDetailsApi) = AnimeBackend(details, store, { clock.ms }, lane)
    fun details(answer: (String, JSONObject) -> JSONObject?) = FakeDetails(clock, answer)
    fun record() = store.read(AnimeShelfRecord, AnimeIndexStore.Part.Library("lib1"))?.record
    fun works() = store.read(AnimeWorksRecord, AnimeIndexStore.Part.Metadata)?.record
}
/** An answer of the backend about works. */
internal fun worksAnswer(tv: JSONObject, subjects: JSONObject, again: Int? = null): JSONObject = json("tv" to tv, "subjects" to subjects).apply { if (again != null) put("again", again) }
internal fun seasons(vararg entries: Pair<Int, JSONObject>) = json("seasons" to json(*entries.map { (number, match) -> "$number" to listOf(match) }.toTypedArray()))
