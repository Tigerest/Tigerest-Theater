package top.tigerest.tv.core

import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

/** The files of the Apple and web clients both sides are checked against. */
internal fun fixture(name: String): String = File("../../apple/Core/Tests/AppleCoreTests/Fixtures/$name").readText()

class EmbyRulesTest {
    private val base = "https://media.example:8920/emby/"
    private fun url(value: String) = EmbyRules.mediaUrl(value, base, "api_key", "SECRET")
    private fun refused(value: String) = assertThrows(ServerException::class.java) { url(value) }

    @Test fun `an address on the server gets its key once`() {
        assertEquals("https://media.example:8920/emby/videos/1/stream.mkv?Static=true&api_key=SECRET", url("/videos/1/stream.mkv?Static=true&api_key=old"))
        assertEquals("https://media.example:8920/emby/Videos/1/a.srt?api_key=SECRET", url("/emby/Videos/1/a.srt"))
        assertEquals("https://media.example:8920/Videos/1/a.srt?api_key=SECRET", url("https://media.example:8920/Videos/1/a.srt?X-Emby-Token=SECRET"))
    }
    @Test fun `another host keeps its signature and never sees the key`() {
        assertEquals("https://cdn.example/a.mkv?token=signed", url("https://cdn.example/a.mkv?token=signed&api_key=SECRET"))
        refused("https://cdn.example/SECRET/a.mkv")
    }
    @Test fun `addresses that lead elsewhere are refused`() {
        listOf("", "file:///etc/hosts", "\\\\nas\\film.mkv", "D:\\film.mkv", "/videos/../../admin", "/videos/%252e%252e/x", "//evil.example/a", "https://user:pw@media.example/a", "ftp://media.example/a", "/a#b").forEach { refused(it) }
    }
    @Test fun `jellyfin gets only names its enums have`() {
        val query = mapOf("Fields" to "Overview,PremiereDate,PresentationUniqueKey", "IncludeItemTypes" to "Movie,Game")
        assertEquals(mapOf("Fields" to "Overview", "IncludeItemTypes" to "Movie"), EmbyRules.jellyfinQuery(query, "12.2.0"))
        assertEquals("Overview,PresentationUniqueKey", EmbyRules.jellyfinQuery(query, "10.9.11")["Fields"])
    }
    @Test fun `episode names as the other clients show them`() {
        val cases = JSONObject(fixture("episode-title-cases.json").let { if (it.trimStart().startsWith("[")) "{\"cases\":$it}" else it }).getJSONArray("cases").objects()
        assertTrue(cases.size > 20)
        for (case in cases) {
            val item = case.child("item") ?: error("no item")
            case.text("title")?.let { assertEquals(item.toString(), it, EpisodeTitle.of(item)) }
            if (case.has("shown") || case.has("display")) assertEquals(item.toString(), case.text("shown") ?: case.text("display"), EpisodeTitle.displayName(item))
        }
    }
    @Test fun `the next episode`() {
        fun episode(id: Int, played: Boolean = false, ticks: Long = 0, virtual: Boolean = false) = JSONObject().put("Id", "e$id").put("Type", "Episode").put("LocationType", if (virtual) "Virtual" else "FileSystem").put("UserData", JSONObject().put("Played", played).put("PlaybackPositionTicks", ticks))
        assertEquals("e3" to true, NextEpisode.pick(listOf(episode(1, true), episode(2, true), episode(3), episode(4)))!!.let { it.episode.itemId to it.started })
        assertEquals("e4", NextEpisode.pick(listOf(episode(1, true), episode(2), episode(4, ticks = 5)))!!.episode.itemId)
        assertEquals("e1" to false, NextEpisode.pick(listOf(episode(0, virtual = true), episode(1)))!!.let { it.episode.itemId to it.started })
        assertNull(NextEpisode.pick(listOf(episode(1, true))))
    }
    @Test fun `the opening's marker`() {
        fun chapter(kind: String?, seconds: Int) = JSONObject().put("StartPositionTicks", seconds * 10_000_000L).also { if (kind != null) it.put("MarkerType", kind) }
        val marker = EmbyClient.introMarker(listOf(chapter(null, 0), chapter("IntroStart", 60), chapter(null, 90), chapter("IntroEnd", 150)), 14_400_000_000, true)!!
        assertEquals(60.0, marker.getDouble("start"), 0.0); assertEquals(150.0, marker.getDouble("end"), 0.0); assertTrue(marker.getBoolean("auto"))
        assertEquals(90.0, EmbyClient.introMarker(listOf(chapter("IntroStart", 60), chapter("Chapter", 90)), 0, false)!!.getDouble("end"), 0.0)
        assertNull(EmbyClient.introMarker(listOf(chapter("IntroStart", 60)), 0, false))
    }
    @Test fun `a history of servers survives being written and read`() {
        val home = Session("http://192.168.1.2:8096/", "u1", "t1", "d1", "s1", ServerKind.EMBY, "4.9.1", "河")
        val away = Session("https://jf.example/jellyfin/", "u2", "t2", "d1", "s2", ServerKind.JELLYFIN, "12.2.0")
        val history = ServerHistory().signedIn(home, "custom", "家", 10).signedIn(away, "custom", null, 20)
        val read = ServerHistory.parse(history.serialize())
        assertEquals(history, read); assertEquals(listOf("jf.example", "家"), read.records.map { it.title }); assertEquals(home, read.session("custom:http://192.168.1.2:8096/"))
        assertNull(read.signedOut().current); assertNull(read.signedOut().session(read.currentKey!!)); assertEquals(2, read.signedOut().records.size)
        assertEquals(2, read.forgotten(read.currentKey!!).records.size); assertEquals(1, read.forgotten("custom:http://192.168.1.2:8096/").records.size)
        assertEquals(ServerHistory(), ServerHistory.parse("{broken")); assertFalse(home.toString().contains("t1"))
    }
}
class EmbyClientTest {
    private fun server(vararg answers: String) = MockWebServer().apply { answers.forEach { enqueue(MockResponse().setBody(it)) }; start() }
    @Test fun `signing in and asking for the libraries of each kind of server`() = runTest {
        for (kind in ServerKind.entries) server("""{"User":{"Id":"u1","Name":"河"},"AccessToken":"tok","ServerId":"s1"}""", """{"Items":[{"Id":"1","Name":"番剧"}],"TotalRecordCount":1}""").use { server ->
            val session = EmbyClient.login(server.url("/").toString(), " 河 ", "pw", "dev-1", ServerInfo("家", "s1", kind, if (kind == ServerKind.JELLYFIN) "12.2.0" else "4.9.1"))
            val login = server.takeRequest(); assertEquals("/Users/AuthenticateByName", login.path); assertEquals("河", JSONObject(login.body.readUtf8()).getString("Username"))
            assertEquals(1, EmbyClient(session).libraries().size)
            val views = server.takeRequest()
            if (kind == ServerKind.EMBY) { assertTrue(views.path!!.startsWith("/Users/u1/Views")); assertEquals("tok", views.getHeader("X-Emby-Token")); assertNull(views.getHeader("Authorization")) }
            else { assertTrue(views.path!!.startsWith("/UserViews")); assertTrue(views.path!!.contains("userId=u1")); assertTrue(views.getHeader("Authorization")!!.contains("Token=\"tok\"")); assertNull(views.getHeader("X-Emby-Token")) }
        }
    }
    @Test fun `what went wrong is said in words`() = runTest {
        suspend fun said(response: MockResponse): String = MockWebServer().use { server -> server.enqueue(response); server.start(); runCatching { EmbyClient(Session(server.url("/").toString(), "u", "t", "d")).libraries() }.exceptionOrNull()!!.message!! }
        assertTrue(said(MockResponse().setResponseCode(401)).contains("重新登录")); assertTrue(said(MockResponse().setResponseCode(500)).contains("HTTP 500"))
        assertTrue(said(MockResponse().setBody("<html>")).contains("无效")); assertTrue(said(MockResponse().setResponseCode(302).setHeader("Location", "https://evil.example/")).contains("转到别处"))
    }
    @Test fun `what to play, with its tracks`() = runTest {
        server("""{"PlaySessionId":"p1","MediaSources":[{"Id":"m1","SupportsDirectPlay":true,"DefaultSubtitleStreamIndex":3,"DirectStreamUrl":"/videos/7/stream.mkv?MediaSourceId=m1","MediaStreams":[
            {"Type":"Video","Index":0,"VideoRange":"HDR10"},{"Type":"Audio","Index":1,"DisplayTitle":"日语 AAC","Channels":2},{"Type":"Audio","Index":2,"Language":"chi"},
            {"Type":"Subtitle","Index":3,"DisplayTitle":"简体","Codec":"ass"},{"Type":"Subtitle","Index":4,"IsExternal":true,"DeliveryUrl":"/Videos/7/m1/Subtitles/4/Stream.ass","Codec":"ass"},{"Type":"Subtitle","Index":5,"IsExternal":true,"DeliveryUrl":"D:\\x.ass"}]}]}""").use { server ->
            val address = server.url("/").toString()
            val play = EmbyClient(Session(address, "u", "tok", "d")).playback(JSONObject("""{"Id":"7","Type":"Movie","RunTimeTicks":1000000000,"UserData":{"PlaybackPositionTicks":300000000}}"""), resume = true)
            assertEquals("${address}videos/7/stream.mkv?MediaSourceId=m1&api_key=tok", play.url); assertEquals(30.0, play.startSeconds, 0.0); assertTrue(play.isHdr)
            assertEquals(listOf(3 to 1, 4 to null), play.subtitles.map { it.index to it.embedded }); assertEquals("${address}Videos/7/m1/Subtitles/4/Stream.ass?api_key=tok", play.subtitles[1].url)
            assertEquals(listOf("日语 AAC", "chi"), play.audio.map { it.title }); assertEquals(3, play.defaultSubtitle)
        }
    }
    @Test fun `a subtitle in the original file is taken from the file, whatever the server offers`() = runTest {
        // As a server answers for a big film: every text in it would be extracted, and handed out on its own.
        fun stream(index: Int, more: String) = """{"Type":"Subtitle","Index":$index,"Codec":"subrip","IsTextSubtitleStream":true,"SupportsExternalStream":true,"DeliveryMethod":"External","DeliveryUrl":"/Videos/7/m1/Subtitles/$index/0/Stream.srt","Language":"chi"$more}"""
        server("""{"PlaySessionId":"p1","MediaSources":[{"Id":"m1","SupportsDirectPlay":false,"SupportsDirectStream":true,"DirectStreamUrl":"/videos/7/stream.mkv?MediaSourceId=m1","MediaStreams":[{"Type":"Video","Index":0},{"Type":"Audio","Index":1},
            ${(2..10).joinToString(",") { stream(it, if (it % 2 == 0) ",\"IsExternal\":false" else "") + if (it == 5) "," + stream(11, ",\"IsExternal\":true") else "" }}]}]}""").use { server ->
            val tracks = EmbyClient(Session(server.url("/").toString(), "u", "tok", "d")).playback(JSONObject("""{"Id":"7","Type":"Movie"}"""), resume = false).subtitles
            // A file beside it may stand between them in the list: it is not counted.
            assertEquals((1..4).toList() + null + (5..9), tracks.map { it.embedded }); val (beside, inside) = tracks.partition { it.isExternal }; assertTrue(inside.size == 9 && inside.all { it.url == null }); assertTrue(beside.single().url!!.endsWith("/Videos/7/m1/Subtitles/11/0/Stream.srt?api_key=tok"))
        }
    }
    @Test fun `the home page puts what is being watched first`() = runTest {
        fun series(id: String, played: Boolean = false) = """{"Id":"$id","Type":"Series","Name":"$id","UserData":{"Played":$played}}"""
        fun episode(id: String, series: String, added: String, watched: String? = null, played: Boolean = false) = """{"Id":"$id","Type":"Episode","Name":"$id","SeriesId":"$series","SeriesName":"$series","DateCreated":"$added","UserData":{"Played":$played,"PlaybackPositionTicks":${if (watched != null && !played) 5 else 0}${if (watched == null) "" else ",\"LastPlayedDate\":\"$watched\""}}}"""
        fun page(vararg items: String) = JSONObject("""{"Items":[${items.joinToString(",")}]}""").objects("Items").let { ItemPage(it, it.size) }
        val asked = mutableListOf<Map<String, String>>()
        val api = object : HomeApi {
            override suspend fun items(query: Map<String, String>): ItemPage { asked += query; return when {
                query["Ids"] != null -> page(*query["Ids"]!!.split(',').map { series(it) }.toTypedArray())
                query["IsPlayed"] == "true" -> page(episode("b1", "B", "2026-12-01T00:00:00.0000000Z", "2026-12-20T00:00:00.0000000Z", true))
                else -> page(episode("c1", "C", "2026-12-28T00:00:00.0000000Z"), episode("b2", "B", "2026-12-27T00:00:00.0000000Z"), episode("a1", "A", "2026-12-02T00:00:00.0000000Z"))
            } }
            override suspend fun resumableItems(query: Map<String, String>) = page(episode("a1", "A", "2026-12-02T00:00:00.0000000Z", "2026-12-25T00:00:00.0000000Z"))
        }
        val cards = HomeData(api).load(JSONObject("""{"Id":"lib","CollectionType":"tvshows"}"""))
        // B has a new episode of the 27th, A was stopped on the 25th, C was never watched.
        assertEquals(listOf("B", "A", "C"), cards.map { it.id }); assertEquals("b2", cards[0].newEpisode?.itemId); assertEquals("a1", cards[1].resumeItem?.itemId)
        assertEquals(listOf("B", "A"), HomeData(api).load(HomeSummary.CONTINUE.library).map { it.id })
        assertTrue(asked.all { it["ParentId"] == null || it["ParentId"] == "lib" })
    }
}
