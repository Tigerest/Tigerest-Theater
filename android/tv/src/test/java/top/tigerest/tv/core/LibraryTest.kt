package top.tigerest.tv.core

import kotlinx.coroutines.test.runTest
import okhttp3.HttpUrl
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.anime.json
import java.util.Collections

/** What can be asked of a library that the server lists, and what its cards say. */
class LibraryTest {
    private val recordings = json("Id" to "5", "Name" to "直播回放", "CollectionType" to "homevideos"); private val films = json("Id" to "2", "Name" to "电影", "CollectionType" to "movies")
    private val client = EmbyClient(Session("http://127.0.0.1:1/", "u1", "t", "d", "s"))
    private fun query(library: JSONObject, query: LibraryQuery, folder: Boolean = false, years: List<Int> = emptyList()) = client.libraryQuery(library, 48, 48, query, folder, years)

    @Test fun `an order runs its own way until it is turned`() {
        assertEquals(listOf("asc", "desc", "desc", "desc", "desc", "desc"), LibrarySort.entries.map { LibraryQuery(it).way })
        val name = LibraryQuery().turned("desc"); assertEquals("desc", name.way); assertEquals("", name.turned("asc").direction)
        // Another order begins in its own direction; the same one stays as it is.
        assertEquals(LibraryQuery(LibrarySort.RATING), name.ordered(LibrarySort.RATING)); assertEquals(name, name.ordered(LibrarySort.NAME)); assertEquals("asc", LibraryQuery(LibrarySort.RATING).turned("asc").way)
        assertEquals("", SortDirection.kept("sideways", true)); assertEquals("", SortDirection.kept(null, true)); assertEquals(listOf(" ↑", " ↓", ""), listOf("asc", "desc", null).map(SortDirection::arrow))
        fun sent(query: LibraryQuery) = query(films, query).let { it["SortBy"] to it["SortOrder"] }
        assertEquals("SortName" to "Ascending", sent(LibraryQuery())); assertEquals("SortName" to "Descending", sent(name)); assertEquals("CommunityRating,SortName" to "Descending", sent(LibraryQuery(LibrarySort.RATING))); assertEquals("DateCreated,SortName" to "Ascending", sent(LibraryQuery(LibrarySort.RECENT, "asc")))
    }
    @Test fun `a request asks for what is chosen`() {
        val asked = query(films, LibraryQuery(filters = setOf("state.unseen", "state.fav", "year.2024", "year.2010-2016", "genre.剧情", "genre.动作")), years = listOf(2024, 2020, 2016, 2011, 2009))
        assertEquals(listOf("IsUnplayed,IsFavorite", "2024,2016,2011", "剧情|动作"), listOf(asked["Filters"], asked["Years"], asked["Genres"])); assertEquals(listOf("2", "true", "Movie", "48", "48"), listOf("ParentId", "Recursive", "IncludeItemTypes", "StartIndex", "Limit").map(asked::get))
        assertTrue(query(films, LibraryQuery()).keys.none { it in setOf("Filters", "Years", "Genres", "SearchTerm") }); assertEquals("灯", query(films, LibraryQuery(search = " 灯 "))["SearchTerm"])
        // Until the library's own years are known every year of the span is asked for.
        assertEquals("2002,2001,2000", query(films, LibraryQuery(filters = setOf("year.2000-2002")))["Years"])
        // A folder is asked for what lies in it, whatever that is.
        query(recordings, LibraryQuery(), folder = true).let { assertEquals("false", it["Recursive"]); assertNull(it["IncludeItemTypes"]) }; assertEquals("Series,Movie,Video", query(recordings, LibraryQuery())["IncludeItemTypes"])
    }
    @Test fun `choices join or replace each other`() {
        var query = LibraryQuery().toggled("state.unseen").toggled("genre.剧情").toggled("genre.动作"); assertEquals(setOf("state.unseen", "genre.剧情", "genre.动作"), query.filters)
        // Nothing is watched and not watched at once; a favourite can be either.
        query = query.toggled("state.done"); assertEquals(setOf("state.done", "genre.剧情", "genre.动作"), query.filters); query = query.toggled("state.fav").toggled("genre.剧情"); assertEquals(setOf("state.done", "state.fav", "genre.动作"), query.filters)
        assertTrue(LibraryFilters.marks(query)); assertFalse(LibraryFilters.marks(LibraryQuery(filters = setOf("year.2020")))); assertTrue(LibraryFilters.marks(LibraryQuery(LibrarySort.PLAYED)))
    }
    @Test fun `the years of a long library go by the decade`() {
        assertEquals(listOf("2024", "2020"), LibraryFilters.years(listOf(2020, 2024, 2024, 0, 9999)).map { it.first })
        val years = LibraryFilters.years((1950..2026).toList()); assertEquals((2026 downTo 2019).map { "$it" } + listOf("2010-2018", "2000-2009", "1990-1999", "1980-1989", "1950-1979"), years.map { it.first }); assertEquals("2010–2018", years[8].second)
        assertEquals(2010..2018, LibraryFilters.span("2010-2018")); assertEquals(2024..2024, LibraryFilters.span("2024")); assertTrue(LibraryFilters.span("x").isEmpty())
        // The years between are the whole of the list again.
        assertEquals((1950..2026).toSet(), years.flatMap { LibraryFilters.span(it.first) }.toSet())
    }
    @Test fun `only what the library has is offered`() {
        val offers = LibraryOffers(1456, mapOf(LibraryFilters.State.UNSEEN to 1400, LibraryFilters.State.PART to 0, LibraryFilters.State.DONE to 56, LibraryFilters.State.FAVORITE to null), listOf(2024, 2025), listOf("杂谈"))
        fun shown(query: LibraryQuery) = offers.groups(query).associate { group -> group.id to group.options.map { Triple(it.title, it.count, it.selected) } }
        assertEquals(mapOf("state" to listOf(Triple("没看过", 1400, false), Triple("看过", 56, false), Triple("收藏", null, false)), "year" to listOf(Triple("2025", null, false), Triple("2024", null, false)), "genre" to listOf(Triple("杂谈", null, false))), shown(LibraryQuery()))
        // The numbers are of the whole library: with something else chosen they would be wrong. What is chosen stays to be let go of.
        val chosen = LibraryQuery(filters = setOf("state.part", "genre.歌回")); assertEquals(listOf(Triple("没看过", null, false), Triple("在看", null, true), Triple("看过", null, false), Triple("收藏", null, false)), shown(chosen)["state"])
        assertEquals(listOf("在看", "歌回", "搜索：灯"), offers.chosen(chosen.copy(search = "灯")).map { it.title }); assertEquals(56, shown(LibraryQuery(filters = setOf("state.done")))["state"]!!.first { it.first == "看过" }.second)
        assertTrue(LibraryOffers(0, LibraryFilters.State.entries.associateWith { 0 }).groups(LibraryQuery()).isEmpty())
        fun presets(offers: LibraryOffers, size: Int = 9) = LibraryPreset.of(offers, LibrarySort.entries, size).map { it.id }
        assertEquals(listOf("unseen", "recent", "random"), presets(offers)); assertEquals(listOf("part", "unseen", "recent", "random"), presets(offers.copy(states = offers.states + (LibraryFilters.State.PART to 3)))); assertEquals(listOf("recent"), presets(LibraryOffers.UNKNOWN, 1))
        // Nothing was watched yet: 没看过 would be the whole library.
        assertEquals(listOf("recent", "random"), presets(offers.copy(states = mapOf(LibraryFilters.State.UNSEEN to 1456))))
    }
    @Test fun `the server is asked what there is`() = runTest {
        var folders = false; var failing = ""; val asked = Collections.synchronizedList(ArrayList<HttpUrl>())
        MockWebServer().use { server ->
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    val url = request.requestUrl!!; asked += url; val route = url.pathSegments.last(); if (route == failing || url.queryParameter("Filters") == failing) return MockResponse().setResponseCode(500)
                    fun named(vararg names: String) = json("Items" to names.map { json("Name" to it) }, "TotalRecordCount" to names.size)
                    return MockResponse().setBody(when (route) { "Years" -> named("2024", "2025", "x"); "Genres" -> named("歌回", "", "杂谈", "歌回")
                        else -> json("Items" to emptyList<Any>(), "TotalRecordCount" to if (folders && url.queryParameter("IncludeItemTypes") != null) 0 else when (url.queryParameter("Filters")) { null -> 1456; "IsUnplayed" -> 1400; "IsPlayed" -> 56; else -> 0 }) }.toString())
                }
            }
            server.start(); val client = EmbyClient(Session(server.url("/").toString(), "u1", "t", "d", "s"))
            client.libraryOffers(recordings).let { assertEquals(1456, it.total); assertEquals(listOf(1400, 0, 56, 0), it.states.values.toList()); assertEquals(listOf(2024, 2025), it.years); assertEquals(listOf("歌回", "杂谈"), it.genres) }
            // The counts carry no works, and the lists are of what the wall shows.
            asked.forEach { url -> if (url.pathSegments.last() == "Items") assertEquals("0", url.queryParameter("Limit")) else assertEquals("u1", url.queryParameter("UserId")); assertEquals(listOf("5", "true", "Series,Movie,Video"), listOf("ParentId", "Recursive", "IncludeItemTypes").map(url::queryParameter)) }
            // What cannot be read is left out, and the rest is there.
            failing = "Genres"; client.libraryOffers(recordings).let { assertEquals(emptyList<String>(), it.genres); assertEquals(2, it.years.size); assertEquals(setOf(LibraryFilters.GENRE), it.unread) }; failing = "IsPlayed"; assertEquals(listOf(1400, 0, null, 0), client.libraryOffers(recordings).states.values.toList()); failing = ""
            // A folder's lists are of what lies in it; one of nothing but folders has nothing to filter by.
            asked.clear(); assertEquals(2, client.libraryOffers(recordings, folder = true).years.size); assertTrue(asked.all { it.queryParameter("Recursive") == "false" }); folders = true; assertTrue(client.libraryOffers(recordings, folder = true).groups(LibraryQuery()).isEmpty())
        }
    }
    @Test fun `a series begins with its first season and not with the specials`() = runTest {
        var seasons = listOf(json("Id" to "s0", "IndexNumber" to 0), json("Id" to "s1", "IndexNumber" to 1)); val asked = Collections.synchronizedList(ArrayList<String>())
        MockWebServer().use { server ->
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    val season = request.requestUrl!!.queryParameter("SeasonId"); asked += season.orEmpty()
                    return MockResponse().setBody(json("Items" to if (season == null) seasons else listOf(json("Id" to "$season-1", "Type" to "Episode", "LocationType" to "Virtual"), json("Id" to "$season-2", "Type" to "Episode", "LocationType" to "FileSystem"))).toString())
                }
            }
            server.start(); val client = EmbyClient(Session(server.url("/").toString(), "u1", "t", "d", "s"))
            // An episode that is missing on the disk cannot be played.
            assertEquals("s1-2", client.firstEpisode("series")?.itemId); seasons = seasons.take(1); assertEquals("s0-2", client.firstEpisode("series")?.itemId); seasons = emptyList(); assertNull(client.firstEpisode("series"))
            assertEquals(listOf("", "s1", "", "s0", ""), asked)
        }
    }
    @Test fun `the orders fit the library`() {
        assertEquals(listOf("名称", "最近添加", "发行时间", "最近观看", "时长"), LibrarySort.of(recordings).map { it.title }); assertTrue(LibrarySort.LENGTH !in LibrarySort.of(json("CollectionType" to "tvshows"))); assertEquals(LibrarySort.entries, LibrarySort.of(films)); assertTrue(LibrarySort.PLAYED !in LibrarySort.of(json("CollectionType" to "boxsets")))
    }

    // Pictures

    private fun video(vararg fields: Pair<String, Any?>) = json("Id" to "v", "Name" to "回放", "Type" to "Video", *fields)
    private fun choice(item: JSONObject, wide: Boolean) = LibraryArt.choose(item, wide)?.let { listOf(it.poster.itemId, it.poster.type, it.poster.tag, it.whole) }
    @Test fun `a card takes the picture that suits its shape`() {
        val frame = video("ImageTags" to json("Primary" to "p"), "PrimaryImageAspectRatio" to 1.78); assertEquals(listOf("v", "Primary", "p", false), choice(frame, true)); assertEquals(listOf("v", "Primary", "p", true), choice(frame, false))
        val poster = json("Id" to "m", "Type" to "Movie", "ImageTags" to json("Primary" to "p", "Thumb" to "t"), "BackdropImageTags" to listOf("b"), "PrimaryImageAspectRatio" to 0.67)
        assertEquals(listOf("m", "Primary", "p", false), choice(poster, false)); assertEquals(listOf("m", "Thumb", "t", false), choice(poster, true)); assertEquals(listOf("m", "Backdrop", "b", false), choice(poster.with("ImageTags" to json("Primary" to "p")), true))
        // A lone poster is shown in full on a wide card rather than cut to its middle.
        assertEquals(listOf("m", "Primary", "p", true), choice(poster.with("ImageTags" to json("Primary" to "p"), "BackdropImageTags" to null), true))
        // Without a word about the shape: a recording's picture is a frame, a film's a poster.
        assertEquals(listOf("v", "Primary", "p", false), choice(frame.with("PrimaryImageAspectRatio" to null), true)); assertEquals(false, LibraryArt.choose(poster.with("PrimaryImageAspectRatio" to null), false)!!.whole)
    }
    @Test fun `a picture of another item stands in, and none is none`() {
        assertEquals(listOf("f", "Primary", "x", false), choice(video("PrimaryImageItemId" to "f", "PrimaryImageTag" to "x"), false)); assertEquals(listOf("f", "Thumb", "x", false), choice(video("ParentThumbItemId" to "f", "ParentThumbImageTag" to "x"), true))
        assertEquals(listOf("f", "Backdrop", "x", false), choice(video("ParentBackdropItemId" to "f", "ParentBackdropImageTags" to listOf("x")), true))
        // What the server answers for a recording it never made a picture of.
        val bare = video("ImageTags" to JSONObject(), "BackdropImageTags" to JSONArray(), "PrimaryImageAspectRatio" to 1.78); assertNull(choice(bare, true)); assertNull(choice(bare, false)); assertNull(LibraryArt.shape(bare)); assertNull(LibraryCard(bare).face(true).poster)
    }
    @Test fun `the view follows the pictures`() {
        fun items(count: Int, ratio: Double?, type: String = "Movie") = List(count) { json("Id" to "$it", "Type" to type, "ImageTags" to if (ratio == null) JSONObject() else json("Primary" to "p"), "PrimaryImageAspectRatio" to ratio) }
        assertEquals(LibraryLook.WIDE, LibraryLook.fitting(recordings, items(20, 1.78, "Video") + items(20, null, "Video"))); assertEquals(LibraryLook.POSTERS, LibraryLook.fitting(films, items(30, .67)))
        // Home videos with covers of their own are a wall of posters; with no picture at all, what they are decides.
        assertEquals(LibraryLook.POSTERS, LibraryLook.fitting(recordings, items(9, .67, "Video"))); assertEquals(LibraryLook.WIDE, LibraryLook.fitting(recordings, items(9, null, "Video"))); assertEquals(LibraryLook.WIDE, LibraryLook.fitting(null, items(9, null, "Video"))); assertEquals(LibraryLook.POSTERS, LibraryLook.fitting(films, emptyList()))
    }

    // Cards

    @Test fun `a card says what the server knows`() {
        val begun = LibraryCard(video("DateCreated" to "2026-03-05T10:00:00.0000000Z", "RunTimeTicks" to 78_000_000_000, "UserData" to json("Played" to false, "PlaybackPositionTicks" to 19_500_000_000, "LastPlayedDate" to "2026-04-01T10:00:00Z")))
        begun.face(true).let { assertEquals(listOf("回放", "2 小时 10 分钟", "2026-03-05", .25, false, null), listOf(it.title, it.ribbon, it.line, it.progress, it.finished, it.unwatched)) }
        assertEquals("看到 25%", begun.status); assertEquals("看到 32:30 / 2:10:00", begun.info.watched); assertEquals("接着看", begun.info.next); assertEquals(listOf("回放", "2026-03-05", "2 小时 10 分钟", "", "", "2026-03-05", "看到 25%"), begun.columns)
        // By the day it came in, or was watched last, the card says that day.
        assertEquals("2026-03-05 入库", LibraryCard(begun.item, LibrarySort.RECENT).face(true).line); assertEquals("2026-04-01 看过", LibraryCard(begun.item, LibrarySort.PLAYED).face(true).line)
        val film = LibraryCard(json("Id" to "m", "Name" to "灯火之海", "Type" to "Movie", "ProductionYear" to 2024, "CommunityRating" to 8.04, "Genres" to listOf("剧情", "奇幻"), "UserData" to json("Played" to true)))
        film.face(false).let { assertEquals(listOf("8.0", true, "2024", listOf("剧情", "奇幻"), true), listOf(it.score, it.scoreHigh, it.line, it.tags, it.finished)) }; assertEquals("看过", film.status); assertNull(film.info.next); assertEquals(listOf("genre.剧情", "genre.奇幻"), film.info.links.first { it.id == "类型" }.links.map { it.id })
        val show = LibraryCard(json("Id" to "s", "Name" to "剧", "Type" to "Series", "IsFolder" to true, "UserData" to json("Played" to false, "UnplayedItemCount" to 4))); assertEquals(4, show.face(false).unwatched); assertEquals("剩 4 集", show.status); assertEquals("还有 4 集没看", show.info.watched)
        assertEquals("文件夹", LibraryCard(json("Id" to "d", "Name" to "2024", "Type" to "Folder", "IsFolder" to true)).face(false).ribbon); assertEquals("合集", LibraryCard(json("Id" to "b", "Name" to "全集", "Type" to "BoxSet", "IsFolder" to true)).info.watched)
        assertEquals("没看过", LibraryCard(video()).status)
    }

    // On the device

    @Test fun `a list on the device keeps the rule of every client`() {
        fun item(id: String, name: String, vararg fields: Pair<String, Any?>) = json("Id" to id, "Name" to name, "SortName" to name, "Type" to "Movie", *fields)
        val all = listOf(item("1", "alpha", "CommunityRating" to 7.0, "ProductionYear" to 2024, "Genres" to listOf("剧情"), "UserData" to json("Played" to true)), item("2", "bravo", "CommunityRating" to 9.0, "ProductionYear" to 2012), item("3", "charlie"), item("50", "same", "CommunityRating" to 7.0), item("6", "same", "CommunityRating" to 7.0, "RunTimeTicks" to 100, "UserData" to json("PlaybackPositionTicks" to 50, "IsFavorite" to true)))
        fun ids(query: LibraryQuery) = LibraryLocal.select(all, query).map { it.itemId }
        // Works without the value last both ways, equal ones by name and id, both ways alike.
        assertEquals(listOf("2", "1", "50", "6", "3"), ids(LibraryQuery(LibrarySort.RATING))); assertEquals(listOf("1", "50", "6", "2", "3"), ids(LibraryQuery(LibrarySort.RATING, "asc")))
        assertEquals(listOf("1", "2", "3", "50", "6"), ids(LibraryQuery())); assertEquals(listOf("50", "6", "3", "2", "1"), ids(LibraryQuery(direction = "desc"))); assertEquals(listOf("2", "1", "3", "50", "6"), ids(LibraryQuery(LibrarySort.RELEASE, "asc")))
        assertEquals(listOf("6"), ids(LibraryQuery(filters = setOf("state.part", "state.fav")))); assertEquals(listOf("2"), ids(LibraryQuery(filters = setOf("year.2010-2016")))); assertEquals(listOf("1"), ids(LibraryQuery(filters = setOf("genre.剧情", "genre.动作")))); assertEquals(listOf("2", "3", "50", "6"), ids(LibraryQuery(filters = setOf("state.unseen")))); assertEquals(listOf("3"), ids(LibraryQuery(search = "CHAR")))
        LibraryLocal.offers(all).let { assertEquals(5, it.total); assertEquals(listOf(4, 1, 1, 1), it.states.values.toList()); assertEquals(listOf("剧情"), it.genres); assertEquals(setOf(2024, 2012), it.years.toSet()) }
    }

    // What is kept

    @Test fun `every library keeps its own choice`() {
        var text: String? = null; val choices = WallChoices({ text }) { text = it }; val home = WallChoices.key("http://a/", "list", "5"); val anime = WallChoices.key("http://a/", "anime", "5"); val away = WallChoices.key("http://b/", "list", "5")
        assertEquals(WallChoice(), choices[home]); choices[home] = WallChoice("recent", "asc", "wide"); choices[anime] = WallChoice("rank", tags = "all"); choices[away] = WallChoice(look = "list")
        val again = WallChoices({ text }) { text = it }; assertEquals(WallChoice("recent", "asc", "wide"), again[home]); assertEquals(WallChoice("rank", tags = "all"), again[anime]); assertFalse("a server is not named", text!!.contains("http"))
        // The server b was taken off the list.
        again.retain(listOf("http://a/")); assertEquals(WallChoice(), again[away]); assertEquals("rank", again[anime].sort)
        // The text does not grow without end: what was chosen longest ago goes.
        repeat(120) { again[WallChoices.key("http://a/", "list", "x$it")] = WallChoice("name") }; assertEquals(100, JSONArray(text).length()); assertEquals(WallChoice(), again[home]); assertEquals("name", again[WallChoices.key("http://a/", "list", "x119")].sort)
        // A text that cannot be read is no choice, and is written anew.
        text = "[[1,2],{},[\"k\",\"name\",\"\",\"\",\"\"]"; assertEquals(WallChoice(), again["k"]); again["k"] = WallChoice("name"); assertEquals("name", again["k"].sort)
    }
}
