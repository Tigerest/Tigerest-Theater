package top.tigerest.tv.core

import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** The rules of the page of a work, a season, an episode or a film; the first ones are the Apple TV client's own tests. */
class DetailRulesTest {
    private fun json(text: String) = JSONObject(text.trimIndent())
    private fun data(played: Boolean = false, ticks: Long = 0, date: String? = null) = JSONObject().put("Played", played).put("PlaybackPositionTicks", ticks).also { if (date != null) it.put("LastPlayedDate", date) }
    private fun episode(number: Int, played: Boolean = false, ticks: Long = 0, virtual: Boolean = false, season: Int = 1, id: String = "e$number", date: String? = null) =
        JSONObject().put("Id", id).put("Type", "Episode").put("IndexNumber", number).put("ParentIndexNumber", season).put("UserData", data(played, ticks, date)).also { if (virtual) it.put("LocationType", "Virtual") }
    private fun JSONObject.fields() = keys().asSequence().associateWith { get(it) }
    private fun ids(items: List<JSONObject>?) = items?.map { it.itemId }

    // EmbyMediaDetailsTests.swift

    @Test fun `only documented metadata, and the cast keeps its roles`() {
        val details = MediaDetails(json("""{"ProductionYear":2026,"RunTimeTicks":2700000000,"Genres":[" 科幻 ","剧情","科幻",""],
            "People":[{"Name":"演员","Type":"Actor","Role":"船长"},{"Name":"导演","Type":"Director"},{"Name":""}],
            "MediaSources":[{"Container":"mkv","Bitrate":8000000,"MediaStreams":[{"Type":"Video","Codec":"hevc","Width":3840,"Height":2160},{"Type":"Audio","Codec":"aac","Channels":6,"Language":"zho"}]}]}"""))
        assertEquals(2026, details.productionYear); assertEquals(270.0, details.runtimeSeconds!!, 0.0); assertEquals(listOf("科幻", "剧情"), details.genres)
        assertEquals(listOf("船长", "导演"), details.people.map { it.job }); assertEquals("Director", details.people.last().type)
        assertEquals(listOf("MKV", "视频 · HEVC · 3840×2160", "音频 · AAC · 6 声道 · zho", "8.0 Mbps"), details.media)
        assertNull(details.versions.single().range)
    }
    @Test fun `absent and malformed metadata invents nothing`() {
        val details = MediaDetails(json("""{"ProductionYear":0,"RunTimeTicks":-1,"Genres":["","  "],"People":[{"Role":"unknown"}],"MediaStreams":[{"Type":"Video","Width":-1,"Height":0}]}"""))
        assertNull(details.productionYear); assertNull(details.runtimeSeconds)
        assertTrue(details.people.isEmpty() && details.genres.isEmpty() && details.media.isEmpty() && details.versions.isEmpty())
        assertTrue(MediaDetails(JSONObject()).media.isEmpty())
    }
    @Test fun `the files of a work`() {
        val (large, small, bare) = MediaDetails(json("""{"MediaSources":[
            {"Id":"a","Name":"4K HDR","Container":"mkv","Bitrate":42000000,"Size":38000000000,"MediaStreams":[{"Type":"Video","Codec":"hevc","Width":3840,"Height":1600,"VideoRange":"HDR","ExtendedVideoType":"DolbyVision"},
              {"Type":"Audio","DisplayTitle":"日语 TrueHD 7.1"},{"Type":"Subtitle","Language":"chi"},{"Type":"Subtitle","DisplayTitle":"简体","IsExternal":true},{"Type":"Subtitle","DisplayTitle":"外挂字幕","IsExternal":true}]},
            {"Id":"b","Size":45000000,"MediaStreams":[{"Type":"Video","Codec":"h264","Width":1920,"Height":800,"VideoRange":"SDR"}]},{"Id":"c"}]}""")).versions
        assertEquals("4K · 杜比视界 · HEVC · 42.0 Mbps · 35.39 GB", large.note)
        assertEquals(listOf("视频" to "HEVC · 3840×1600", "动态范围" to "杜比视界", "音频" to "日语 TrueHD 7.1", "字幕" to "chi / 简体（外挂） / 外挂字幕", "文件" to "MKV · 42.0 Mbps · 35.39 GB"), large.rows)
        assertEquals("1080p", small.name); assertEquals("1080p · H264 · 42.9 MB", small.note); assertEquals("SDR", small.range)
        assertEquals("版本 3", bare.name); assertTrue(bare.rows.isEmpty())
    }
    @Test fun `the dynamic range by the names both servers use`() {
        fun range(vararg fields: Pair<String, String>) = MediaDetails.range(JSONObject(fields.toMap()))
        assertEquals("杜比视界", range("VideoRange" to "HDR", "VideoRangeType" to "DOVIWithHDR10")); assertEquals("HDR10+", range("VideoRangeType" to "HDR10Plus"))
        assertEquals("HDR10", range("ExtendedVideoType" to "Hdr10")); assertEquals("HLG", range("ExtendedVideoType" to "HyperLogGamma")); assertEquals("HLG", range("ColorTransfer" to "arib-std-b67"))
        assertEquals("HDR", range("VideoRange" to "HDR")); assertEquals("HDR", range("ColorTransfer" to "smpte2084")); assertEquals("SDR", range("VideoRange" to "SDR"))
        assertNull(range("Codec" to "hevc", "ColorTransfer" to "bt709"))
    }

    // Words

    @Test fun `where an episode is`() {
        assertEquals("第 1 季 · 第 4 集", DetailText.position(episode(4))); assertEquals("特别篇 · 第 2 集", DetailText.position(episode(2, season = 0)))
        assertEquals("第 1 季 · 第 4–5 集", DetailText.position(episode(4).put("IndexNumberEnd", 5))); assertNull(DetailText.position(JSONObject().put("Type", "Movie").put("IndexNumber", 4)))
        assertEquals("第 4 集", DetailText.short(episode(4))); assertEquals("第 1 季 第 4 集", DetailText.short(episode(4), everySeason = true)); assertEquals("第 2 季 第 4 集", DetailText.short(episode(4, season = 2)))
        assertEquals("第 4 集", DetailText.short(episode(4, season = 2), naming = false)); assertEquals("特别篇 第 1 集", DetailText.short(episode(1, season = 0)))
        assertEquals("04", DetailText.number(episode(4))); assertEquals("04–05", DetailText.number(episode(4).put("IndexNumberEnd", 5))); assertEquals("1120", DetailText.number(episode(1120))); assertNull(DetailText.number(JSONObject()))
    }
    @Test fun `what was watched of an episode`() {
        assertEquals("未观看", DetailText.progress(episode(1))); assertEquals("已看完", DetailText.progress(episode(1, played = true)))
        assertEquals("已看到 12:05", DetailText.progress(episode(1, ticks = 7_250_000_000).put("RunTimeTicks", 14_400_000_000)))
        assertEquals("24:00", DetailText.runtime(JSONObject().put("RunTimeTicks", 14_400_000_000))); assertNull(DetailText.runtime(JSONObject()))
        assertEquals("1 / 2 集已看", DetailText.watchedCount(listOf(episode(1, played = true), episode(2)))); assertNull(DetailText.watchedCount(emptyList()))
        val season = json("""{"UserData":{"UnplayedItemCount":361}}""")
        assertEquals("639 / 1000 集已看", DetailText.watchedCount(1000, season)); assertNull(DetailText.watchedCount(300, season)); assertNull(DetailText.watchedCount(null, season)); assertNull(DetailText.watchedCount(1000, JSONObject()))
    }
    @Test fun `the line under the title`() {
        val series = json("""{"Type":"Series","ProductionYear":2026,"CommunityRating":8.25,"OfficialRating":"TV-14","RunTimeTicks":14400000000,"Genres":["奇幻","日常","冒险","第四"],"Studios":[{"Name":"北岸动画"},{"Name":"另一家"}],"PremiereDate":"2026-01-05T00:00:00Z","UserData":{"UnplayedItemCount":3}}""")
        val facts = DetailText.facts(series, count = "2 季")
        assertEquals("2026|TV-14|2 季|奇幻 · 日常 · 冒险|北岸动画", facts.filter { it.kind == DetailText.Kind.PLAIN }.joinToString("|") { it.text })
        assertEquals(DetailText.Fact("3 集未看", DetailText.Kind.LEFT), facts.last()); assertEquals(DetailText.Kind.RATING, facts.first().kind)
        assertEquals(listOf("第 1 季 · 第 4 集", "24 分钟", "2026 年 1 月 5 日", "已看完"), DetailText.facts(episode(4, played = true).put("RunTimeTicks", 14_400_000_000).put("PremiereDate", "2026-01-05T00:00:00Z").put("ProductionYear", 2026)).map { it.text })
        assertEquals(listOf("年份" to "2026", "类型" to "奇幻 / 日常 / 冒险 / 第四", "首播 / 上映" to "2026-01-05", "出品" to "北岸动画 / 另一家"), DetailText.rows(series))
        // From a list with few fields: nothing is made up.
        assertTrue(DetailText.facts(JSONObject().put("Id", "a").put("Type", "Movie")).isEmpty()); assertTrue(DetailText.rows(JSONObject()).isEmpty())
    }
    @Test fun `marking a whole season or work is asked first`() {
        assertEquals("将这一季标为已看？", DetailText.playedQuestion(season = true, played = false).title); assertEquals("全部标为未看", DetailText.playedQuestion(season = false, played = true).yes)
        assertTrue("整部作品" in DetailText.playedQuestion(season = false, played = true).title)
    }

    // The list of a season

    /** A season the way a server hands it out. */
    private class Shelf(val all: List<JSONObject>, val total: Boolean = true) {
        val asked = mutableListOf<Int>()
        fun page(start: Int) = ItemPage(all.drop(start).take(EpisodeWindow.PAGE), all.size.takeIf { total }).also { asked += start }
    }
    private fun season(numbers: Iterable<Int>) = numbers.map { episode(it) }
    @Test fun `the page of an episode in a long season`() = runTest {
        val long = Shelf(season(1..1000)); val window = EpisodeWindow.around(long.all[699], long::page)
        assertEquals(650 to 700, window.start to window.end); assertTrue(window.holds("e700") && window.before && window.after && !window.whole); assertEquals(listOf(650), long.asked)
        assertEquals(0, EpisodeWindow.around(null, long::page).start)
        // Numbers that run on from the seasons before: 1101 is the first one here.
        val late = Shelf(season(1101..1230)); assertEquals(50, EpisodeWindow.around(late.all[70], late::page).start)
        // A gap of forty numbers puts it on the page before.
        val gap = Shelf(season((1..60) + (101..160))); assertTrue(EpisodeWindow.around(gap.all[62], gap::page).holds("e103"))
        // Not in this season at all: the beginning, after a few looks.
        val other = Shelf(season(1..1000)); assertEquals(0, EpisodeWindow.around(episode(500, id = "x"), other::page).start); assertTrue(other.asked.size <= 7)
    }
    @Test fun `the list grows at both ends`() {
        val shelf = Shelf(season(1..130)); val middle = EpisodeWindow.of(50, shelf.page(50))
        assertTrue(middle.before && middle.after)
        val front = middle.joined(0, shelf.page(0)); assertEquals(100, front.items.size); assertFalse(front.before); assertTrue(front.after)
        val whole = front.joined(100, shelf.page(100)); assertTrue(whole.whole); assertEquals(ids(shelf.all), ids(whole.items))
        // Without a count from the server a full page means there may be more, a short one that there is not.
        val unknown = Shelf(season(1..70), total = false); val first = EpisodeWindow.of(0, unknown.page(0)); assertTrue(first.after); assertFalse(first.joined(50, unknown.page(50)).after)
    }
    @Test fun `a page read again brings the newer records`() {
        val shelf = Shelf(season(1..130)); val window = EpisodeWindow.of(0, shelf.page(0)).joined(50, shelf.page(50))
        val again = ItemPage(shelf.all.take(50).map { if (it.itemId == "e3") episode(3, played = true) else it }, 130)
        val next = window.joined(0, again); assertEquals(100, next.items.size); assertTrue(next.items[2].played); assertTrue(next.after)
        assertSame(window.items[60], next.items[60])
        // One that is gone from a season that is here in one page goes; a new one comes.
        val short = EpisodeWindow.of(0, ItemPage(season(1..12), 12)); assertEquals(ids(season(2..13)), ids(short.joined(0, ItemPage(season(2..13), 12)).items))
        assertTrue(short.updated(episode(5, played = true)).items[4].played)
    }
    @Test fun `what cannot be played is not in the list, but counts for its places`() {
        val window = EpisodeWindow.of(0, ItemPage(listOf(episode(2), episode(1), episode(3, virtual = true), episode(4, id = "a/b")), 4))
        assertEquals(listOf("e1", "e2"), ids(window.items)); assertEquals(4, window.end); assertTrue(window.whole)
        assertTrue(EpisodeWindow.of(0, ItemPage(emptyList(), 0)).whole)
    }
    @Test fun `jumping inside a long season`() {
        assertTrue(EpisodeWindow.jumps(39).isEmpty()); assertTrue(EpisodeWindow.jumps(100).isEmpty()); assertTrue(EpisodeWindow.jumps(null).isEmpty())
        assertEquals(listOf("1–50", "51–100", "101–120"), EpisodeWindow.jumps(120).map { EpisodeWindow.jumpTitle(it, 120) }); assertEquals(20, EpisodeWindow.jumps(1000).size)
    }
    @Test fun `the seasons of a series`() {
        fun season(id: String, number: Int) = JSONObject().put("Id", id).put("Type", "Season").put("IndexNumber", number)
        val seasons = Seasons.of(listOf(season("s2", 2), season("s0", 0), season("s1", 1), season("s1", 1), season("a/b", 3)))
        assertEquals(listOf("s0", "s1", "s2"), ids(seasons)); assertEquals("s1", Seasons.first(seasons)!!.itemId); assertEquals("2 季", Seasons.count(seasons)); assertNull(Seasons.count(emptyList()))
        // The season of an episode is there although the server's list leaves it out.
        val own = Seasons.of(seasons, episode(4, season = 3).put("SeasonId", "s3").put("SeriesId", "s")); assertEquals("s3", own.last().itemId); assertEquals("第 3 季", own.last().text("Name"))
        assertEquals("folder", Seasons.idOf(JSONObject().put("ParentId", "folder"))); assertNull(Seasons.idOf(JSONObject().put("SeasonId", "../x")))
    }

    // After the player

    @Test fun `an episode's page names the next one after the player went on`() {
        val list = listOf(episode(1, played = true), episode(2, played = true), episode(3, ticks = 5_000_000_000), episode(4))
        assertEquals("e3", AfterPlaying.next("e1", list, setOf("e1", "e2", "e3"))?.itemId); assertEquals("e3", AfterPlaying.next("e1", list, setOf("e1", "e2"))?.itemId)
        assertNull("nothing was played", AfterPlaying.next("e1", list, emptySet())); assertNull("the page's own", AfterPlaying.next("e3", list, setOf("e3")))
        assertNull("one before it", AfterPlaying.next("e4", list, setOf("e2"))); assertNull("the last one", AfterPlaying.next("e1", list.map { it.with("UserData" to data(played = true)) }, setOf("e4")))
        val after = listOf(list[0], list[1], episode(3, played = true), episode(4, date = "2027-01-15T08:00:00.0000000Z"))
        assertEquals(setOf("e3", "e4"), AfterPlaying.changed(list, after)); assertTrue(AfterPlaying.changed(list, list).isEmpty()); assertTrue("one that was not here before", AfterPlaying.changed(list, list + episode(5)).isEmpty())
    }

    // Marks

    @Test fun `a mark takes only what it is about`() {
        val before = json("""{"IsFavorite":true,"Played":false,"PlaybackPositionTicks":50,"PlayedPercentage":12,"UnplayedItemCount":7,"PlayCount":1}""")
        val watched = Marks.played(before, json("""{"Played":true,"PlayCount":2,"LastPlayedDate":"2027-01-15T08:00:00Z","IsFavorite":false}"""), played = true, container = true)
        assertEquals(json("""{"IsFavorite":true,"Played":true,"PlaybackPositionTicks":0,"UnplayedItemCount":0,"PlayCount":2,"LastPlayedDate":"2027-01-15T08:00:00Z"}""").fields(), watched.fields())
        assertFalse("how many are left is not known then", Marks.played(before, null, played = false, container = true).has("UnplayedItemCount"))
        assertFalse(Marks.favorite(before, false).getBoolean("IsFavorite")); assertEquals(7, Marks.favorite(before, false).getInt("UnplayedItemCount")); assertTrue("the record itself stays", before.getBoolean("IsFavorite"))
    }
    @Test fun `the counts above follow a mark`() {
        fun season(left: Int?, played: Boolean = left == 0) = JSONObject().put("Id", "s").put("Type", "Season").put("UserData", JSONObject().put("Played", played).also { if (left != null) it.put("UnplayedItemCount", left) })
        assertEquals(-1, Marks.difference(episode(1), data(played = true))); assertEquals(1, Marks.difference(episode(1, played = true), data())); assertEquals(0, Marks.difference(episode(1), data(ticks = 5)))
        assertEquals(-7, Marks.difference(season(7), season(0).userData!!)); assertEquals("unknown", 0, Marks.difference(season(null), season(0).userData!!))
        val last = Marks.counted(season(1), -1); assertTrue(last.played); assertEquals(0, last.userData!!.getInt("UnplayedItemCount"))
        val more = Marks.counted(season(0), 1); assertFalse(more.played); assertEquals(1, more.userData!!.getInt("UnplayedItemCount"))
        season(null).let { assertSame(it, Marks.counted(it, -1)) }; assertEquals(0, Marks.counted(season(1), -5).userData!!.getInt("UnplayedItemCount"))
    }
    /** EpisodeProgressTests.swift */
    @Test fun `the own report is shown until the server has it`() {
        val reported = 1_800_000_000_000; val local = data(ticks = 12_000_000_000)
        assertFalse(EpisodeProgress.serverCaughtUp(data(ticks = 3_000_000_000, date = "2027-01-15T08:00:00.0000000Z"), local, reported))
        assertTrue(EpisodeProgress.serverCaughtUp(data(ticks = 12_005_000_000), local, reported))
        assertTrue("on a phone, an hour later", EpisodeProgress.serverCaughtUp(data(ticks = 1_000_000_000, date = "2027-01-15T09:00:00.1234567Z"), local, reported))
        val finished = data(played = true)
        assertFalse(EpisodeProgress.serverCaughtUp(data(), finished, reported)); assertTrue(EpisodeProgress.serverCaughtUp(finished, finished, reported))
        assertEquals(reported, EpisodeProgress.lastPlayed("2027-01-15T08:00:00.0000000Z")); assertNull(EpisodeProgress.lastPlayed("bad"))
    }
    @Test fun `an answer that is older than a mark does not take it back`() {
        var now = 1_800_000_000_000; val marks = LocalMarks { now }
        marks.put("e1", data(played = true)); assertTrue(marks.waiting)
        assertTrue(marks.settled(episode(1)).played); assertTrue("still", marks.waiting); assertSame("another one", 2, marks.settled(episode(2)).getInt("IndexNumber"))
        val caughtUp = episode(1, played = true); assertSame(caughtUp, marks.settled(caughtUp)); assertFalse(marks.waiting)
        marks.put("e1", data().put("IsFavorite", true)); assertTrue(marks.settled(episode(1)).favorite)
        now += 16_000; assertFalse("the server had its time", marks.settled(episode(1)).favorite); assertFalse(marks.waiting)
    }

    // EmbyUserDataTests.swift

    @Test fun `the next episode of a list`() {
        fun picked(vararg list: JSONObject) = NextEpisode.pick(list.toList())?.episode?.itemId
        assertEquals("a watched episode's leftover position", "e2", picked(episode(1, played = true, ticks = 5_000_000), episode(2)))
        assertEquals("back to the first one not watched", "e1", picked(episode(1), episode(2, played = true))); assertFalse(NextEpisode.pick(listOf(episode(1, virtual = true), episode(2), episode(3)))!!.started)
        assertNull(picked(episode(1, played = true), episode(2, played = true))); assertNull(picked(episode(1, virtual = true))); assertNull(picked())
        for (bad in listOf("a/b", ".", "..", "e..1", ".e1", "e1.", "e.1")) { assertFalse(bad, NextEpisode.isPlayable(episode(1, id = bad))); assertEquals(bad, "e2", picked(episode(1, ticks = 9_000_000_000, id = bad), episode(2))) }
        assertEquals("e3", picked(episode(1).also { it.remove("Id") }, episode(3)))
    }
    @Test fun `a page has a wide picture, never a poster`() {
        fun shown(text: String) = Artwork.select(json(text), Artwork.Purpose.DETAIL)?.let { "${it.itemId}/${it.type}" }
        val parent = """"ParentBackdropItemId":"s","ParentBackdropImageTags":["b"]"""
        assertEquals("e1/Primary", shown("""{"Id":"e1","Type":"Episode","ImageTags":{"Primary":"still"},$parent}""")); assertEquals("s/Backdrop", shown("""{"Id":"e1","Type":"Episode",$parent}"""))
        assertEquals("s/Backdrop", shown("""{"Id":"s","Type":"Series","ImageTags":{"Primary":"poster"},"BackdropImageTags":["b"]}""")); assertEquals("s/Backdrop", shown("""{"Id":"season","Type":"Season","ImageTags":{"Primary":"poster"},$parent}"""))
        assertEquals("m/Thumb", shown("""{"Id":"m","Type":"Movie","ImageTags":{"Primary":"poster","Thumb":"wide"}}""")); assertNull(shown("""{"Id":"m","Type":"Movie","ImageTags":{"Primary":"poster"}}"""))
    }

    private suspend fun <T> served(answers: List<MockResponse>, kind: ServerKind = ServerKind.EMBY, work: suspend (EmbyClient, MockWebServer) -> T): T = MockWebServer().use { server ->
        answers.forEach(server::enqueue); server.start(); work(EmbyClient(Session(server.url("/base/").toString(), "user1", "private-token", "tv", kind = kind)), server)
    }
    private fun said(text: String, code: Int = 200) = MockResponse().setResponseCode(code).setBody(text)
    private fun MockWebServer.asked() = List(requestCount) { takeRequest().let { "${it.method} ${it.requestUrl!!.encodedPath}" } }
    @Test fun `marks go to the user's items of each server`() = runTest {
        served(List(4) { said("""{"Played":true,"IsFavorite":true}""") }) { client, server ->
            assertTrue(client.setFavorite("movie1", true)!!.getBoolean("IsFavorite")); client.setFavorite("movie1", false); client.setPlayed("series1", true); client.setPlayed("series1", false)
            assertEquals(listOf("POST /base/Users/user1/FavoriteItems/movie1", "DELETE /base/Users/user1/FavoriteItems/movie1", "POST /base/Users/user1/PlayedItems/series1", "DELETE /base/Users/user1/PlayedItems/series1"), server.asked())
        }
        served(listOf(said("{}"), said("{}")), ServerKind.JELLYFIN) { client, server ->
            client.setFavorite("movie1", true); client.setPlayed("episode1", false)
            val asked = List(2) { server.takeRequest() }; assertEquals(listOf("/base/UserFavoriteItems/movie1", "/base/UserPlayedItems/episode1"), asked.map { it.requestUrl!!.encodedPath }); assertTrue(asked.all { it.requestUrl!!.queryParameter("userId") == "user1" })
        }
        served(listOf(MockResponse().setResponseCode(204), said("{}", 403))) { client, server ->
            assertNull("an empty answer still counts as done", client.setPlayed("episode1", true))
            assertTrue("a refusal is an error", runCatching { client.setFavorite("movie1", true) }.exceptionOrNull() is ServerException)
            for (bad in listOf("../Users/other", "movie1/../../System", "", "movie 1")) assertTrue(bad, runCatching { client.setPlayed(bad, true) }.exceptionOrNull() is ServerException)
            assertEquals(2, server.requestCount)
        }
    }
    @Test fun `the server's next episode is one of this series that can be played`() = runTest {
        fun list(vararg items: String) = said("""{"Items":[${items.joinToString(",")}]}""")
        fun one(id: String, series: String = "series1", more: String = "", type: String = "Episode") = """{"Id":"$id","Type":"$type","SeriesId":"$series"$more}"""
        served(listOf(list(one("e4")))) { client, server -> assertEquals("e4", client.nextEpisode("series1")!!.itemId); assertEquals(1, server.requestCount); assertEquals("series1", server.takeRequest().requestUrl!!.queryParameter("ParentId")) }
        served(listOf(list(one("other", "series2")), list(one("e5")))) { client, server -> assertEquals("e5", client.nextEpisode("series1")!!.itemId); server.takeRequest(); assertEquals("series1", server.takeRequest().requestUrl!!.queryParameter("SeriesId")) }
        served(listOf(list(one("v1", more = ""","LocationType":"Virtual""""), one("../x")), list(one("s1", type = "Season"), one("e7")))) { client, _ -> assertEquals("e7", client.nextEpisode("series1")!!.itemId) }
        served(listOf(list(), list(one("x", "series9"))), ServerKind.JELLYFIN) { client, server -> assertNull(client.nextEpisode("series1")); assertEquals(listOf("GET /base/UserItems/Resume", "GET /base/Shows/NextUp"), server.asked()) }
    }
}
