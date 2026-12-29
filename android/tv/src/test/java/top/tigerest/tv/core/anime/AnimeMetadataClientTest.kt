package top.tigerest.tv.core.anime

import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.theater.ClientIdentity

class AnimeMetadataClientTest {
    private val server = MockWebServer(); private var now = 1_796_810_400_000
    private val origin = server.url("").toString().trimEnd('/')
    private val client = AnimeMetadataClient(origin, ClientIdentity.headers("3.6.0"), now = { now })
    @After fun close() = server.shutdown()
    private fun answer(value: JSONObject, status: Int = 200) = MockResponse().setResponseCode(status).setBody(value.toString())
    /** The answer in the backend proposal's own example (docs/backend-anime-metadata.md). */
    private val example = JSONObject("""{"data":{"tv":{"1429":{"seasons":{
        "1":[{"subject":"55770","episodes":[1,25],"airs":["2013-04-07","2013-09-29"],"match":"high"}],
        "3":[{"subject":"265708","episodes":[13,22],"airs":["2019-04-29","2019-07-01"],"match":"high"},{"subject":"225604","episodes":[1,12],"airs":["2018-07-23","2018-10-15"],"match":"high"}]},
        "others":[{"subject":"115908","airs":["2015-01-10","2015-01-10"]},{"airs":["2016-01-01","2016-01-01"]}]}},
        "movie":{"568160":{"subject":"211567","match":"high"}},
        "subjects":{"55770":{"name":"進撃の巨人","nameCn":"进击的巨人","aliases":["进击的巨人 第一季","Attack on Titan"],"platform":"TV","date":"2013-04-07","eps":25,"score":8.1,"votes":21000,"rank":120,"collects":52000,
        "tags":["奇幻","战斗","热血"],"source":"漫画","studios":["WIT STUDIO"],"directors":["荒木哲郎"],"broadcast":{"start":"2013-04-06T17:58:00Z","period":"P7D"},"end":"2013-09-28T17:58:00Z","summary":"……","nsfw":false}},
        "again":120},"requestId":"r1"}""")
    private val film = AnimeWorksRequest(movie = listOf("568160"))
    /** The failure's words, and how long the backend is to be left alone. */
    private fun failure(ask: suspend () -> Unit) = (runCatching { runBlocking { ask() } }.exceptionOrNull() as AnimeMetadataException).let { it.message to it.seconds }

    @Test fun `a request carries TMDB ids and seasons and nothing of the account`() {
        server.enqueue(answer(example))
        val works = runBlocking { client.works(AnimeWorksRequest(listOf(AnimeWorksRequest.Series("1429", listOf(1, 2, 3, 4))), listOf("568160"))) }
        val request = server.takeRequest(); val body = request.body.readUtf8()
        assertEquals("POST /community/v1/anime/works HTTP/1.1", request.requestLine); assertEquals("application/json", request.getHeader("Content-Type")?.substringBefore(";"))
        assertEquals(listOf("[\"568160\"]", "[{\"seasons\":[1,2,3,4],\"id\":\"1429\"}]", 2), JSONObject(body).let { listOf(it.getJSONArray("movie").toString(), it.getJSONArray("tv").toString(), it.length()) })
        // The client's build, and nothing that names the account, the server or the device.
        assertEquals(setOf("accept", "content-type", "content-length", "x-tigerest-client-name", "x-tigerest-client-version", "x-tigerest-client-platform", "host", "connection", "accept-encoding", "user-agent"), request.headers.names().map { it.lowercase() }.toSet())
        assertEquals("Android TV", request.getHeader("X-Tigerest-Client-Platform"))
        // Seasons by number. A season aired in two parts has two entries, in the order the backend wrote them.
        assertEquals(listOf(AnimeSeasonMatch(1, "55770", 1, 25, "2013-04-07", "2013-09-29", "high"), AnimeSeasonMatch(3, "265708", 13, 22, "2019-04-29", "2019-07-01", "high"), AnimeSeasonMatch(3, "225604", 1, 12, "2018-07-23", "2018-10-15", "high")), works.tv["1429"])
        // The show's entries the backend put at no season, and how long until what it is still finding out about is worth asking for again.
        assertEquals(listOf(AnimeSeasonMatch(-1, "115908", firstAired = "2015-01-10", lastAired = "2015-01-10")), works.others["1429"]); assertEquals(120.0, works.again!!, 0.0)
        assertEquals(mapOf("568160" to AnimeMovieMatch("211567", "high")), works.movie)
        assertEquals(AnimeSubject("進撃の巨人", "进击的巨人", listOf("进击的巨人 第一季", "Attack on Titan"), "2013-04-07", 25, 8.1, 21000, 120, 52000, listOf("奇幻", "战斗", "热血"), "漫画", listOf("WIT STUDIO"), listOf("荒木哲郎"),
            "2013-04-06T17:58:00Z", "2013-09-28T17:58:00Z", "……"), works.subjects["55770"])
        // What was read can be kept on the device and read back.
        val record = AnimeWorksRecord(works.tv.mapValues { AnimeWorksRecord.Series(5.0, listOf(1, 3), it.value, works.others.getValue(it.key), 9.0, 2) }, works.movie.mapValues { AnimeWorksRecord.Movie(5.0, it.value) } + ("7" to AnimeWorksRecord.Movie(6.0, null, 8.0, 1)), works.subjects)
        val out = RecordWriter().also { AnimeWorksRecord.write(it, record) }; val bytes = java.io.ByteArrayOutputStream().also(out::writeTo).toByteArray()
        assertEquals(record, AnimeWorksRecord.read(RecordReader(bytes)))
    }
    @Test fun `works are asked about in batches within the backend's limits`() {
        fun series(id: Any, vararg seasons: Int) = AnimeWorksRequest.Series("$id", seasons.toList())
        val batches = AnimeWorksRequest.batches((1..1200).map { series(it, 2, 1, 1) } + listOf(series(7, 3, 5000, 1000, -1), series("tt99", 1), series("0", 1), series("12345678901", 1)), (1..300).map { "${900_000 + it}" } + listOf("900001", "", "abc"))
        assertEquals(listOf(500, 500, 500), batches.map { it.tv.size + it.movie.size }); assertEquals(1200, batches.sumOf { it.tv.size }); assertEquals(300, batches.sumOf { it.movie.size })
        // Seasons are sorted, named once, and joined for a series named twice; ids that are not TMDB numbers are left out.
        assertEquals(series(1, 1, 2), batches[0].tv[0]); assertEquals(series(7, 1, 2, 3), batches[0].tv[6]); assertEquals("900300", batches.last().movie.last())
        assertTrue(AnimeWorksRequest.isId("1234567890") && !AnimeWorksRequest.isId("12345678901") && !AnimeWorksRequest.isId("0123"))
        assertEquals(listOf(series(8, 0, 999)), AnimeWorksRequest.batches(listOf(series(8, 0, 999, 1000)), emptyList()).single().tv); assertTrue(AnimeWorksRequest.batches(emptyList(), emptyList()).isEmpty())
        // A body stays within 64 KiB even when every series has a great many seasons.
        val wide = (1..400).map { AnimeWorksRequest.Series("${1_000_000 + it}", (0..200).toList()) }; val split = AnimeWorksRequest.batches(wide, emptyList())
        assertTrue(split.size > 1); assertEquals(wide.map { it.id }, split.flatMap { it.tv }.map { it.id }); assertTrue((batches + split).all { it.json().length <= AnimeWorksRequest.MAX_BYTES })
    }
    @Test fun `a request outside the limits is never sent`() {
        for (ask in listOf<suspend () -> Unit>({ client.works(AnimeWorksRequest()) }, { client.works(AnimeWorksRequest(movie = (1..501).map { "$it" })) }, { client.works(AnimeWorksRequest(listOf(AnimeWorksRequest.Series("1429; drop", listOf(1))))) }, { client.schedule("2026-11") }, { client.schedule("2026-10&x=1") }))
            assertTrue(runCatching { runBlocking { ask() } }.isFailure)
        assertEquals(0, server.requestCount)
    }
    @Test fun `the schedule of a quarter lists its shows with their episodes`() {
        server.enqueue(answer(JSONObject("""{"data":{"quarter":"2026-10","checkedAt":"2026-12-04T06:00:00Z","items":[
            {"subject":"412008","nameCn":"转生成为魔剑 第二季","score":7.2,"votes":800,"tags":["奇幻"],"broadcast":{"start":"2026-10-07T15:00:00Z","period":"P7D"},"episodes":[{"sort":1,"airdate":"2026-10-07"},{"sort":2,"airdate":"2026-10-14"},{"sort":"x"}],
             "tmdb":{"type":"tv","id":"134667","season":2,"episodes":[1,12]},"image":"/community/v1/anime/images/412008"},
            {"subject":500001,"name":"オリジナル","image":"https://elsewhere.example/cover.jpg","carried":true},{"nameCn":"没有编号"}]},"requestId":"r2"}""")))
        val schedule = runBlocking { client.schedule("2026-10") }; assertEquals("GET /community/v1/anime/schedule?quarter=2026-10 HTTP/1.1", server.takeRequest().requestLine)
        assertEquals(listOf("412008", "500001"), schedule.items.map { it.subject }); val first = schedule.items[0]
        assertEquals(listOf("转生成为魔剑 第二季", 7.2, 800, listOf("奇幻"), "2026-10-07T15:00:00Z"), first.details.let { listOf(it.nameCn, it.score, it.votes, it.tags, it.broadcastStart) })
        assertEquals(listOf(AnimeScheduleItem.Episode(1.0, "2026-10-07"), AnimeScheduleItem.Episode(2.0, "2026-10-14")), first.episodes); assertEquals(listOf(false, true), schedule.items.map { it.carried })
        val out = RecordWriter().also { AnimeScheduleRecord.write(it, AnimeScheduleRecord(4.0, schedule)) }; assertEquals(schedule, AnimeScheduleRecord.read(RecordReader(java.io.ByteArrayOutputStream().also(out::writeTo).toByteArray())).schedule)
        // A cover is kept as written; only one of the backend's own gets an address.
        assertEquals("$origin/community/v1/anime/images/412008", client.imageUrl(first.image))
        for (path in listOf(null, "", schedule.items[1].image, "/community/v1/anime/images/", "/community/v1/anime/images/../works", "/community/v1/anime/images/1?x=1", "//elsewhere.example/a")) assertNull(client.imageUrl(path))
    }
    @Test fun `text and lists from the backend are bounded and other types read as missing`() {
        val long = "长".repeat(9000)
        val subject = AnimeMetadataClient.subject(json("name" to 42, "nameCn" to "  名字  ", "aliases" to (1..40).map { "别名 $it" } + 7, "eps" to "24", "score" to 11.5, "votes" to -3, "rank" to 0, "tags" to List(40) { long }, "studios" to "京都アニメーション", "broadcast" to "weekly", "summary" to long))
        assertEquals(AnimeSubject(nameCn = "名字", aliases = (1..12).map { "别名 $it" }, tags = List(16) { "长".repeat(40) }, summary = "长".repeat(4000)), subject)
        val works = AnimeMetadataClient.works(JSONObject("""{"tv":{"1429":{"seasons":{"x":[{"subject":"1"}],"2":"none","4":[{"match":"high"},{"subject":"9","episodes":[1]}]}},"bad id":{"seasons":{"1":[{"subject":"1"}]}}},"movie":{"1":"none","2":{"subject":"a b"}},"subjects":{"3":"none","a b":{"name":"x"}}}"""))
        assertEquals(AnimeWorks(tv = mapOf("1429" to listOf(AnimeSeasonMatch(4, "9")))), works)
    }
    @Test fun `after a failure nothing is asked for a while`() {
        var asked = 0
        for ((name, bad) in listOf("status" to answer(json("error" to json("code" to "INTERNAL")), 500), "body" to MockResponse().setBody("<html>"), "envelope" to answer(json("requestId" to "r")), "redirect" to MockResponse().setResponseCode(302).setHeader("Location", "$origin/elsewhere"),
            "network" to MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST), "schedule" to answer(json("data" to json("quarter" to "soon", "items" to JSONArray()))))) {
            server.enqueue(bad)
            assertEquals(name, "unavailable" to null, failure { if (name == "schedule") client.schedule("2026-10") else client.works(film) })
            // The next batch is not sent, nor is the schedule: the wall shows what Emby holds.
            assertEquals("paused" to AnimeMetadataClient.PAUSE, failure { client.works(film) })
            now += (AnimeMetadataClient.PAUSE * 1000).toLong() - 1000; assertEquals("paused" to 1.0, failure { client.schedule("2026-10") })
            assertEquals(name, ++asked, server.requestCount)
            now += 1000; server.enqueue(answer(example)); assertEquals("211567", runBlocking { client.works(film) }.movie["568160"]?.subject); assertEquals(++asked, server.requestCount)
        }
    }
    @Test fun `a busy backend is left alone for as long as it asks`() {
        server.enqueue(answer(json("error" to json("code" to "RATE_LIMITED")), 429).setHeader("Retry-After", "120")); server.enqueue(answer(example))
        assertEquals("busy" to 120.0, failure { client.works(film) }); now += 60_000; assertEquals("paused" to 60.0, failure { client.works(film) }); assertEquals(1, server.requestCount)
        now += 60_000; runBlocking { client.works(film) }; assertEquals(2, server.requestCount)
    }
}
