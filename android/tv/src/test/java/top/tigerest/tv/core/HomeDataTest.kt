package top.tigerest.tv.core

import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.time.Instant

/** The cases of EmbyHomeContinueTests.swift and EmbyHomeDataTests.swift: the same answers of a server must give the same row on every platform. */
class HomeDataTest {
    private class Api(private val answer: (resume: Boolean, query: Map<String, String>) -> ItemPage) : HomeApi {
        val asked = mutableListOf<Pair<Boolean, Map<String, String>>>()
        /** Everything but the lookups of series by their ids. */
        val lists get() = asked.map { it.second }.filter { it["Ids"] == null }
        override suspend fun items(query: Map<String, String>) = answer(false, query).also { asked += false to query }
        override suspend fun resumableItems(query: Map<String, String>) = answer(true, query).also { asked += true to query }
    }
    private fun page(vararg items: JSONObject, total: Int? = items.size) = ItemPage(items.toList(), total)
    private fun page(items: List<JSONObject>, total: Int? = items.size) = ItemPage(items, total)
    private fun json(vararg values: Pair<String, Any?>) = JSONObject().apply { values.forEach { (key, value) -> put(key, value) } }

    private fun item(id: String, type: String = "Movie", series: String? = null, added: String = "2026-01-01", played: Boolean? = null, midway: Boolean = false, last: String? = null, vararg more: Pair<String, Any?>) =
        json("Id" to id, "Type" to if (series != null) "Episode" else type, "Name" to id, "DateCreated" to added, "SeriesId" to series, "SeriesName" to series,
            "UserData" to json("Played" to played, "LastPlayedDate" to last, "PlaybackPositionTicks" to if (midway) 100 else null), *more)
    private fun paused(id: String, last: String, vararg more: Pair<String, Any?>) = item(id, midway = true, last = last, more = more)
    private fun stopped(id: String, series: String, last: String) = item(id, series = series, midway = true, last = last)
    private fun watched(id: String, series: String?, last: String) = item(id, series = series, played = true, last = last)
    private fun fresh(id: String, series: String?, added: String) = item(id, series = series, added = added, played = false)
    private val neverPlayed = item("film-new", added = "2026-10-12", played = false, more = arrayOf("CommunityRating" to 9.9))

    /** Answers history, recent additions and lookups of series apart, as Emby does; asked for one series it has nothing. */
    private fun server(resume: List<JSONObject> = emptyList(), history: List<JSONObject> = emptyList(), recent: List<JSONObject> = emptyList(), library: String? = null, lookupFails: Boolean = false, series: (String) -> List<Pair<String, Any?>> = { emptyList() }) = Api { resumable, query ->
        fun slice(items: List<JSONObject>) = page(items.drop(query["StartIndex"]?.toInt() ?: 0).take(query["Limit"]?.toInt() ?: items.size), items.size)
        val ids = query["Ids"]; val parent = query["ParentId"]
        when {
            resumable -> slice(resume)
            ids != null -> if (lookupFails) throw ServerException("no") else page(ids.split(',').map { json("Id" to it, "Type" to "Series", "Name" to "Series $it", "UserData" to json("Played" to false), *series(it).toTypedArray()) })
            parent != null && parent != library -> page()
            else -> slice(if (query["IsPlayed"] == "true") history else recent)
        }
    }
    private val over = listOf("UserData" to JSONObject().put("Played", true))
    private val continuing = HomeSummary.CONTINUE.library
    private val shows = json("Id" to "library", "CollectionType" to "tvshows")
    private suspend fun Api.row(library: JSONObject = shows, order: HomeOrder = HomeOrder.RESUME) = HomeData(this).load(library, order)
    private fun List<HomeCard>.ids() = map { it.id }

    @Test fun `the home ends with continue watching unless the viewer chose favorites`() {
        val views = listOf(json("Id" to "tv", "CollectionType" to "tvshows"), json("Id" to "films", "CollectionType" to "movies"))
        fun last(setting: String?) = HomeData.libraries(views, "server", HomeSummary.of(setting)).also { assertEquals(listOf("tv", "films"), it.dropLast(1).map { view -> view.itemId }) }.last().let { listOf(it.itemId, it.itemName, it.text("kind")) }
        val expected = listOf("tigerest-continue", "继续观看", "continue")
        assertEquals(expected, last(null)); assertEquals(expected, last("continue")); assertEquals(expected, last("something else"))
        assertEquals(listOf("tigerest-favorites", "收藏", "favorites"), last("favorites"))
        assertEquals(HomeSummary.CONTINUE, HomeSummary.kind(continuing)); assertNull(HomeSummary.kind(views[0]))
    }
    @Test fun `continue watching gathers works watched in part from every library, newest play first`() = runTest {
        val api = server(listOf(paused("film-midway", "2026-10-05"), stopped("a-3", "show-a", "2026-10-10")), listOf(watched("b-1", "show-b", "2026-10-08"), watched("c-12", "show-c", "2026-10-09"), watched("film-done", null, "2026-10-11")), listOf(neverPlayed)) { if (it == "show-c") over else emptyList() }
        val cards = api.row(continuing)
        assertEquals("a finished series, a finished film and a work never played stay out", listOf("show-a", "show-b", "film-midway"), cards.ids())
        assertEquals("Series", cards[0].item.itemType); assertEquals("a-3", cards[0].resumeItem?.itemId); assertEquals("film-midway", cards[2].resumeItem?.itemId)
        assertTrue(api.lists.size >= 3 && api.lists.all { it["ParentId"] == null && it["Recursive"] == "true" && it["IncludeItemTypes"] == "Episode,Movie,Video" && it["IsFavorite"] == null })
    }
    @Test fun `an episode that arrived after the last play brings its series to the front`() = runTest {
        val cards = server(listOf(paused("film-midway", "2026-10-05")), listOf(watched("d-1", "show-d", "2026-09-01")), listOf(fresh("d-2", "show-d", "2026-10-12"))).row(continuing)
        assertEquals(listOf("show-d", "film-midway"), cards.ids()); assertEquals("d-2", cards[0].newEpisode?.itemId)
    }
    @Test fun `another order sorts the same works and adds none`() = runTest {
        val api = server(listOf(paused("film-midway", "2026-10-05", "CommunityRating" to 6.5, "PremiereDate" to "2020-05-01"), stopped("a-3", "show-a", "2026-10-10")), listOf(watched("b-1", "show-b", "2026-10-08"), watched("film-done", null, "2026-10-11")), listOf(neverPlayed)) {
            if (it == "show-a") listOf("CommunityRating" to 7.2, "PremiereDate" to "2026-10-01") else listOf("CommunityRating" to 8.8, "PremiereDate" to "2019-01-01")
        }
        assertEquals(listOf("show-b", "show-a", "film-midway"), api.row(continuing, HomeOrder.RATING).ids())
        assertEquals(listOf("show-a", "film-midway", "show-b"), api.row(continuing, HomeOrder.RELEASE).ids())
        assertEquals(listOf("film-midway", "show-a", "show-b"), api.row(continuing, HomeOrder.RECENT).ids().sorted())
    }
    @Test fun `reading goes on past finished shows until the row is full or the history ends`() = runTest {
        val start = Instant.parse("2026-10-01T00:00:00Z")
        val finished = (0 until 100).map { watched("f-$it", "done-$it", start.minusSeconds(3600L * it).toString()) }
        val state = { id: String -> if (id.startsWith("done-")) over else emptyList() }
        val api = server(history = finished + watched("g-1", "show-g", "2026-08-01") + watched("h-1", "show-h", "2026-07-01"), series = state)
        assertEquals(listOf("show-g", "show-h"), api.row(continuing).ids())
        assertTrue(api.lists.any { it["IsPlayed"] == "true" && it["StartIndex"] == "100" })
        // A library's row may stop there: finished works belong in it.
        val library = server(history = finished + watched("g-1", "show-g", "2026-08-01"), library = "library", series = state)
        assertEquals(24, library.row().size); assertFalse(library.lists.any { it["IsPlayed"] == "true" && it["StartIndex"] == "100" })
    }
    @Test fun `a series whose own state cannot be read is kept, an empty account gets an empty row`() = runTest {
        assertEquals(listOf("show-x"), server(history = listOf(watched("x-1", "show-x", "2026-10-01")), lookupFails = true).row(continuing).ids())
        assertTrue(server().row(continuing).isEmpty())
        val favorites = server(); favorites.row(HomeSummary.FAVORITES.library)
        assertTrue(favorites.lists.any { it["IsFavorite"] == "true" } && favorites.lists.all { it["ParentId"] == null })
    }

    @Test fun `copies of a work share one card with the latest playback`() = runTest {
        val cards = Api { resume, query ->
            val ids = query["Ids"]
            when {
                ids != null -> page(ids.split(',').let { all -> if (query["GroupByPresentationUniqueKey"] == "false") all else all.filter { it != "alias" || "show" !in all } }.map { json("Id" to it, "Type" to "Series", "PresentationUniqueKey" to if (it == "other") "different" else "same-work") })
                resume -> page(stopped("current", "show", "2026-10-16"))
                query["IsPlayed"] == "true" -> page(watched("old", "alias", "2026-10-15"))
                else -> page(fresh("new", "alias", "2026-10-17"), item("different", series = "other"))
            }
        }.row()
        assertEquals(2, cards.size); assertTrue("other" in cards.ids())
        val card = cards.single { it.item.text("PresentationUniqueKey") == "same-work" }
        assertEquals("current", card.resumeItem?.itemId); assertEquals("new", card.latestEpisode?.itemId)
        val ordered = Api { _, _ -> page((0 until 25).map { json("Id" to "alias-$it", "Type" to "Series", "PresentationUniqueKey" to "same-work", "CommunityRating" to 9) } + item("other", "Series")) }.row(order = HomeOrder.RATING)
        assertEquals(listOf("alias-0", "other"), ordered.ids())
    }
    @Test fun `copies on one page do not end the reading before there are 24 works`() = runTest {
        for (order in listOf(HomeOrder.RECENT, HomeOrder.RESUME)) assertEquals(24, Api { resume, query ->
            val ids = query["Ids"]
            when {
                ids != null -> page(ids.split(',').map { json("Id" to it, "Type" to "Series", "PresentationUniqueKey" to if (it.startsWith("alias-")) "work-${it.drop(6).toInt() / 2}" else it) })
                query["IsPlayed"] == "true" || resume != (order == HomeOrder.RESUME) -> page()
                query["StartIndex"] == "0" -> page((0 until 100).map { item("ep-$it", series = "alias-${it % 24}", added = "2026-10-16", midway = true, last = "2026-10-16") }, 112)
                else -> page((0 until 12).map { item("next-$it", series = "distinct-$it", added = "2026-10-15", midway = true, last = "2026-10-15") }, 112)
            }
        }.row(order = order).size)
    }
    @Test fun `libraries keep their names and get the picture that fits them`() {
        val source = (0 until 7).map { json("Id" to "lib$it", "Name" to "自建库$it") }
        assertEquals("自建库6", HomeData.libraries(source, "another-server", HomeSummary.CONTINUE).also { assertEquals(8, it.size) }[6].itemName)
        assertEquals(4, HomeData.libraries(source, "62526c3bf747439c99327ddec5fed4a8", HomeSummary.CONTINUE).size)
        fun art(name: String?, type: String) = HomeData.libraryArt(json("Name" to name, "CollectionType" to type))
        for (name in listOf("番剧", "本季新番", "动画电影", "啊你妹", "阿你妹", "ANIME", "Anime 2026", "アニメ")) assertEquals(name, "anime", art(name, "movies"))
        assertEquals("movies", art(null, "movies")); assertEquals("series", art("电视剧", "tvshows")); assertEquals("movies", art("番外", "movies")); assertEquals("favorites", HomeData.libraryArt(continuing))
    }
    @Test fun `a new episode puts a watched series before works never watched`() = runTest {
        val api = server(listOf(paused("paused", "2026-10-07")), listOf(watched("old-episode", "show", "2026-10-04")), listOf(item("fresh", added = "2026-10-12"), fresh("new-episode", "show", "2026-10-09")), "library")
        val cards = api.row()
        assertEquals(listOf("show", "paused", "fresh"), cards.ids()); assertEquals("new-episode", cards[0].newEpisode?.itemId); assertEquals("paused", cards[1].resumeItem?.itemId)
        assertTrue(api.asked.all { it.second["Fields"]!!.contains("UserDataLastPlayedDate") })
    }
    @Test fun `an episode finished later takes the older one's progress away`() = runTest {
        val card = server(listOf(stopped("old", "show", "2026-10-02")), listOf(watched("done", "show", "2026-10-08")), library = "library").row().single()
        assertEquals("show", card.id); assertNull(card.resumeItem)
    }
    @Test fun `a favorite series shows its episode under way, other works do not join it`() = runTest {
        val api = Api { resume, query ->
            when {
                query["Ids"] != null || query["IsFavorite"] == "true" -> page(item("favorite", "Series"))
                resume -> page(paused("unrelated", "2026-10-12"), stopped("episode", "favorite", "2026-10-09"))
                else -> page()
            }
        }
        val card = api.row(HomeSummary.FAVORITES.library).single()
        assertEquals("favorite", card.id); assertEquals("episode", card.resumeItem?.itemId)
        assertTrue(api.asked.filter { it.first }.all { it.second["IsFavorite"] == null && it.second["ParentId"] == null })
    }
    @Test fun `favorites are all read before the newest episode sorts them`() = runTest {
        val cards = Api { _, query ->
            if (query["IsFavorite"] == "true") { val from = query["StartIndex"]!!.toInt(); page((from until minOf(from + 100, 101)).map { item("favorite-$it", "Series", added = "2020-01-01") }, 101) }
            else query["ParentId"]!!.let { page(item("latest-$it", series = it, added = if (it == "favorite-100") "2026-10-09" else "2026-10-01")) }
        }.row(HomeSummary.FAVORITES.library, HomeOrder.RECENT)
        assertEquals(24, cards.size); assertEquals("favorite-100", cards[0].id)
    }
    @Test fun `a hundred new episodes of one work do not fill the row`() = runTest {
        val cards = Api { _, query ->
            val ids = query["Ids"]
            if (ids != null) page(ids.split(',').map { json("Id" to it, "Type" to "Series", "Overview" to "Work synopsis") })
            else if (query["StartIndex"] == "0") page((0 until 100).map { item("ep$it", series = "first", added = "2026-10-01") }, 101) else page(listOf(item("second", added = "2026-09-01")), 101)
        }.row(order = HomeOrder.RECENT)
        assertEquals(listOf("first", "second"), cards.ids()); assertEquals("Work synopsis", cards[0].item.text("Overview"))
    }
    @Test fun `the rating order asks for series, not for episodes`() = runTest {
        val api = Api { _, _ -> page(json("Id" to "low", "CommunityRating" to 6), json("Id" to "high", "CommunityRating" to 9)) }
        assertEquals(listOf("high", "low"), api.row(order = HomeOrder.RATING).ids())
        assertTrue(api.asked.all { !it.first && it.second["IncludeItemTypes"] == "Series" && it.second["SortBy"] == "CommunityRating,SortName" })
    }
    @Test fun `counts that are missing or make no sense are not turned into numbers`() = runTest {
        val api = Api { _, query -> page(total = when (query["ParentId"]) { "good" -> if (query["IsPlayed"] == "true") 3 else 10; "bad" -> if (query["IsPlayed"] == "true") 4 else 2; else -> null }) }
        val (good, bad, unknown) = HomeData(api).watchProgress(listOf("good", "bad", "unknown").map { HomeCard(item(it, "Series")) })
        assertEquals(WatchState(true, 3, 10), good.watchState); assertNull(bad.watchState.total); assertNull(unknown.watchState.unwatched)
        assertTrue(api.lists.all { it["Limit"] == "0" && it["ExcludeLocationTypes"] == "Virtual" && it["IsMissing"] == "false" })
    }
    @Test fun `a series watched long ago is known again when an episode arrives`() = runTest {
        val api = Api { resume, query ->
            val ids = query["Ids"]
            when {
                ids != null -> page(ids.split(',').map { item(it, "Series") })
                resume || query["ParentId"] == "stranger" -> page()
                query["ParentId"] == "returning" -> page(watched("old-episode", "returning", "2026-03-01"))
                query["IsPlayed"] == "true" -> page((0 until 100).map { watched("film-$it", null, "2026-10-09") }, 150)
                else -> page(fresh("returning-new", "returning", "2026-10-12"), fresh("stranger-new", "stranger", "2026-10-11"))
            }
        }
        val cards = api.row()
        assertEquals(24, cards.size); assertEquals("returning", cards[0].id); assertEquals("returning-new", cards[0].newEpisode?.itemId); assertFalse("stranger" in cards.ids())
        api.lists.single { it["ParentId"] == "returning" }.let { assertEquals("1", it["Limit"]); assertEquals("true", it["IsPlayed"]) }
    }
    @Test fun `a watched series outside the newest additions is asked for its newest episode`() = runTest {
        val api = Api { resume, query ->
            val ids = query["Ids"]
            when {
                ids != null -> page(ids.split(',').map { item(it, "Series") })
                resume -> page()
                query["ParentId"] == "watched" -> page(fresh("watched-new", "watched", "2026-09-25"))
                query["IsPlayed"] == "true" -> page(watched("film", null, "2026-09-20"), watched("old-episode", "watched", "2026-09-01"))
                else -> page((0 until 100).map { item("new-$it", added = "2026-10-10") }, 200)
            }
        }
        val cards = api.row()
        assertEquals(listOf("watched", "film", "new-0"), cards.take(3).ids()); assertEquals("watched-new", cards[0].newEpisode?.itemId)
        api.lists.single { it["ParentId"] == "watched" }.let { assertEquals("Virtual", it["ExcludeLocationTypes"]); assertEquals("DateCreated,SortName", it["SortBy"]) }
    }
}
class ServerListTest {
    private fun session(address: String, token: String, user: String = "河", id: String? = "s1") = Session(address, "u1", token, "d1", id, ServerKind.JELLYFIN, "12.2.0", user)
    private val a = "https://same.test/a/"; private val b = "https://same.test/b/"

    @Test fun `each server keeps its own sign-in until its user signs out`() {
        val state = ServerHistory().signedIn(session(a, "token-a"), "custom", "A", 1).signedIn(session(b, "token-b"), "custom", null, 2)
        assertEquals(listOf(b, a), state.records.map { it.address }); assertEquals("token-a", state.session("custom:$a")?.token)
        assertEquals("the one in use stays", state, state.forgotten("custom:$b")); assertNull(state.forgotten("custom:$a").session("custom:$a"))
        val out = ServerHistory.parse(state.signedOut().serialize())
        assertNull(out.current); assertNull(out.session("custom:$b")); assertEquals("token-a", out.session("custom:$a")?.token)
        assertEquals("who was signed in is still known", listOf("河", "河"), out.records.map { it.user })
        assertFalse(state.records.toString().contains("token-"))
    }
    @Test fun `a sign-in that ended goes, its server stays`() {
        val state = ServerHistory().signedIn(session(a, "token-a"), "custom", "A", 1).signedIn(session(b, "token-b"), "custom", null, 2)
        assertNull(state.expired("custom:$a").session("custom:$a")); assertEquals(2, state.expired("custom:$a").records.size); assertEquals(state, state.expired("custom:$b"))
    }
    @Test fun `the viewer's name for a server outlives signing in and moving`() {
        val named = ServerHistory().signedIn(session("http://home.test/", "t1"), "custom", "Server", 1).renamed("custom:http://home.test/", "\u202e 家里\n")
        assertEquals("家里", named.records.single().title); assertEquals("Server", named.records.single().name)
        assertEquals("家里", ServerHistory.parse(named.serialize()).records.single().title)
        assertEquals("家里", named.signedIn(session("http://home.test/", "t2"), "custom", "Server 2", 2).records.single().title)
        val moved = named.signedIn(session("https://home.test/", "t3"), "custom", "Server", 3, replacing = "custom:http://home.test/")
        assertEquals(listOf("https://home.test/" to "家里"), moved.records.map { it.address to it.title }); assertNull(moved.session("custom:http://home.test/"))
        assertNull(named.renamed("custom:http://home.test/", "  ").records.single().alias); assertNull(named.renamed("custom:http://home.test/", "Server").records.single().alias)
    }
    @Test fun `the dedicated server stands once and twenty servers are kept`() {
        var state = ServerHistory().signedIn(session("http://10.0.0.2:8096/", "t"), "tigerest", "Local", 1).signedIn(session("https://remote.test/", "t"), "tigerest", null, 2)
        assertEquals(1, state.records.size); assertNull(state.records[0].serverId); assertEquals("大河李斯特专属服务器", state.records[0].title)
        for (i in 0 until 25) state = state.signedIn(session("https://$i.test/base/", "t$i"), "custom", null, 3L + i)
        assertEquals(20, state.records.size); assertEquals("https://24.test/base/", state.records[0].address)
    }
}
