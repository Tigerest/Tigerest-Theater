package top.tigerest.tv.core.anime

import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ServerException
import java.time.Instant
import java.util.Collections

class AnimeLibraryReaderTest {
    private val server = MockWebServer(); private val queries: MutableList<Map<String, String>> = Collections.synchronizedList(ArrayList()); private val paths = HashSet<String>()
    @After fun close() = server.shutdown()
    private fun items(rows: List<JSONObject>, total: Int? = null) = MockResponse().setBody(JSONObject().put("Items", JSONArray(rows)).apply { if (total != null) put("TotalRecordCount", total) }.toString())
    private fun reader(answer: (Map<String, String>) -> MockResponse): AnimeLibraryReader {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse { val url = request.requestUrl!!; paths += url.encodedPath; return answer(url.queryParameterNames.associateWith { url.queryParameter(it)!! }.also { queries += it }) }
        }
        val client = EmbyClient(testSession(server.url("/emby/").toString())); return AnimeLibraryReader(client::bulk)
    }
    private fun AnimeLibraryReader.all(type: AnimeItemType, query: Map<String, String> = emptyMap()) = runBlocking { ArrayList<JSONObject>().also { all -> items("lib1", type, query) { all += it } } }

    @Test fun `each list is asked for as the shared script asks for it`() {
        val reader = reader { items(listOf(json("Id" to "s1", "Name" to "星海旅团", "ProviderIds" to json("Tmdb" to "9001"), "UserData" to json("IsFavorite" to true)), json("Id" to "s2"))).setHeader("Date", "Wed, 09 Dec 2026 12:40:00 GMT") }
        val read = ArrayList<JSONObject>()
        assertEquals(Instant.parse("2026-12-09T12:40:00Z").toEpochMilli(), runBlocking { reader.items("lib1", AnimeItemType.SERIES) { read += it } })
        assertEquals(2, read.size); AnimeRows().series(read[0]).let { assertEquals("9001", it.tmdb); assertTrue(it.user!!.favorite) }
        for (type in listOf(AnimeItemType.SEASON, AnimeItemType.EPISODE, AnimeItemType.MOVIE)) reader.all(type)

        fun each(name: String) = queries.map { it[name] }
        assertEquals(listOf("Series", "Season", "Episode", "Movie"), each("IncludeItemTypes"))
        assertEquals(listOf("OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated", "PremiereDate", "PremiereDate,DateCreated,UserDataLastPlayedDate",
            "OriginalTitle,SortName,ProductionYear,PremiereDate,CommunityRating,ProviderIds,DateCreated,Genres,Studios,People,UserDataLastPlayedDate"), each("Fields"))
        assertEquals(listOf("true", "false", "true", "true"), each("EnableUserData")); assertEquals(listOf("Primary,Backdrop", "Primary", null, "Primary,Backdrop"), each("EnableImageTypes")); assertEquals("false", queries[2]["EnableImages"])
        val common = mapOf("ParentId" to "lib1", "Recursive" to "true", "EnableTotalRecordCount" to "false", "SortBy" to "SortName", "SortOrder" to "Ascending", "StartIndex" to "0", "Limit" to "2500", "MinDateLastSaved" to null, "MinPremiereDate" to null, "IsPlayed" to null)
        for (query in queries) assertEquals(common, common.keys.associateWith { query[it] })
        assertEquals(setOf("/emby/Users/user1/Items"), paths)
    }
    @Test fun `a long list is read page by page`() {
        val read = reader { query -> val start = query["StartIndex"]!!.toInt(); items((0 until if (start == 0) 2500 else 12).map { json("Id" to "e${start + it}") }) }.all(AnimeItemType.EPISODE)
        assertEquals(2512, read.size); assertEquals("e2511", AnimeRows.id(read.last())); assertEquals(listOf("0", "2500"), queries.map { it["StartIndex"] })
    }
    @Test fun `an entry that is no item does not lose its page`() {
        val read = reader { MockResponse().setBody("""{"Items":[{"Id":"a","IndexNumber":"x","UserData":7},null,3,"text",{"Id":"b","IndexNumber":2,"ParentIndexNumber":1}]}""") }.all(AnimeItemType.EPISODE)
        assertEquals(listOf(-1, 2), read.map { AnimeRows().episode(it).episode.number })
    }
    @Test fun `a query narrows the list or asks only for the user's state`() {
        val reader = reader { items(emptyList()) }
        reader.all(AnimeItemType.EPISODE, mapOf("MinPremiereDate" to "2026-08-11T12:40:00.000Z")); reader.all(AnimeItemType.SERIES, mapOf("MinDateLastSaved" to "2026-12-09T12:30:00.000Z")); reader.all(AnimeItemType.EPISODE, AnimeLibraryReader.STATE + ("IsPlayed" to "true"))
        assertEquals("2026-08-11T12:40:00.000Z", queries[0]["MinPremiereDate"]); assertEquals("PremiereDate,DateCreated,UserDataLastPlayedDate", queries[0]["Fields"])
        assertEquals("2026-12-09T12:30:00.000Z", queries[1]["MinDateLastSaved"]); assertEquals("Series", queries[1]["IncludeItemTypes"])
        // The user's state alone: no images, and of the fields only the time of the last play.
        assertEquals(listOf("true", "UserDataLastPlayedDate", "false"), listOf("IsPlayed", "Fields", "EnableImages").map { queries[2][it] })
        assertEquals("2026-12-09T12:40:00.000Z", AnimeLibraryReader.stamp(1_796_820_000_000.0))
    }
    @Test fun `a count asks for no items`() {
        val reader = reader { query -> items(emptyList(), if (query["IncludeItemTypes"] == "Movie") null else if (query["MinDateLastSaved"] == null) 731 else 0) }
        assertEquals(731, runBlocking { reader.total("lib1", listOf(AnimeItemType.SERIES, AnimeItemType.SEASON, AnimeItemType.EPISODE)) })
        assertEquals(0, runBlocking { reader.total("lib1", listOf(AnimeItemType.EPISODE), mapOf("MinDateLastSaved" to "2027-12-09T12:40:00.000Z")) })
        assertEquals(mapOf("IncludeItemTypes" to "Series,Season,Episode", "Limit" to "0", "EnableTotalRecordCount" to "true", "EnableImages" to "false", "EnableUserData" to "false", "ParentId" to "lib1"), queries[0].filterKeys { it != "Recursive" })
        assertEquals("2027-12-09T12:40:00.000Z", queries[1]["MinDateLastSaved"])
        // A server that sends no count cannot be checked against.
        assertTrue(runCatching { runBlocking { reader.total("lib1", listOf(AnimeItemType.MOVIE)) } }.exceptionOrNull() is ServerException)
    }
    @Test fun `items the list leaves out are identified forty at a time`() {
        val reader = reader { query ->
            // One of them has no TMDB id, one is not sent back, and the server adds one nobody asked about.
            items(query["Ids"]!!.split(",").filter { it != "h3" }.map { if (it == "h2") json("Id" to it, "ProviderIds" to json()) else json("Id" to it, "ProviderIds" to json("Tmdb" to "9" + it.drop(1))) } + json("Id" to "other", "ProviderIds" to json("Tmdb" to "1")))
        }
        val found = runBlocking { reader.strayTmdb((1..45).map { "h$it" } + listOf("h1", "bad id", "")) }
        assertEquals(listOf(40, 5), queries.map { it["Ids"]!!.split(",").size }); assertEquals("ProviderIds", queries[0]["Fields"]); assertEquals("false", queries[0]["EnableUserData"]); assertNull(queries[0]["ParentId"])
        // Every id that was asked about has an answer, so it is not asked about again; an empty one leaves it to the name.
        assertEquals(45, found.size); assertEquals(listOf("91", "", "", "945", null), listOf("h1", "h2", "h3", "h45", "other").map { found[it] })
    }
    @Test fun `a library id that cannot be sent is refused before any request`() {
        val reader = reader { items(emptyList()) }
        assertTrue(runCatching { runBlocking { reader.items("lib/../1", AnimeItemType.SERIES) {} } }.isFailure); assertTrue(runCatching { runBlocking { reader.total("", listOf(AnimeItemType.SERIES)) } }.isFailure)
        assertTrue(queries.isEmpty())
    }
    @Test fun `only the two kinds of library the wall shows have a kind`() {
        assertEquals(AnimeLibraryKind.SERIES, AnimeLibraryKind.of("tvshows")); assertEquals(AnimeLibraryKind.MOVIES, AnimeLibraryKind.of("movies"))
        for (other in listOf("music", "boxsets", "homevideos", "", null)) assertNull(AnimeLibraryKind.of(other))
        assertEquals(listOf(AnimeItemType.SERIES, AnimeItemType.SEASON, AnimeItemType.EPISODE), AnimeItemType.of(AnimeLibraryKind.SERIES)); assertEquals(listOf(AnimeItemType.MOVIE), AnimeItemType.of(AnimeLibraryKind.MOVIES))
    }
}
