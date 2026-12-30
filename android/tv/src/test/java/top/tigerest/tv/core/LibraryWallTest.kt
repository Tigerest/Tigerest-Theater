package top.tigerest.tv.core

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.anime.json

/** A library of any length, of which the server gives a part at a time. */
@OptIn(ExperimentalCoroutinesApi::class)
class LibraryWallTest {
    private class Server(var items: List<JSONObject>) : LibrarySource {
        val asked = ArrayList<Pair<LibraryQuery, Int>>(); var failing = false; var renewed = 0; var offered = 0
        override val unit = "项"; override val sorts = LibrarySort.entries - LibrarySort.RATING; override val searchable = true
        override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int): ItemPage {
            asked += query to start; delay(100); if (failing) throw ServerException("连不上服务器")
            return LibraryLocal.select(items, query).let { ItemPage(it.drop(start).take(limit), it.size) }
        }
        override suspend fun offers(): LibraryOffers { offered++; delay(50); return LibraryLocal.offers(items) }
        override fun renew() { renewed++ }
    }
    private fun video(at: Int, played: Boolean = false) = json("Id" to "v$at", "Type" to "Video", "Name" to "回放 %04d".format(at), "SortName" to "%04d".format(at), "DateCreated" to "2026-01-01T00:%02d:%02dZ".format(at / 60 % 60, at % 60), "UserData" to json("Played" to played))
    private fun library(count: Int) = Server(List(count) { video(it, it % 10 == 0) })
    private class Made(val wall: LibraryWall, val kept: ArrayList<WallChoice>, val places: ArrayList<IntRange>, val troubles: ArrayList<String>)
    private fun TestScope.wall(source: LibrarySource, kept: WallChoice = WallChoice(), sort: LibrarySort = LibrarySort.NAME, pick: (Int) -> Int = { it / 2 }): Made {
        val told = ArrayList<WallChoice>(); val lane = StandardTestDispatcher(testScheduler); val wall = LibraryWall(source, json("Id" to "5", "CollectionType" to "homevideos"), kept, sort, backgroundScope, { told += it }, lane, { testScheduler.currentTime }, pick)
        val made = Made(wall, told, ArrayList(), ArrayList()); val now = UnconfinedTestDispatcher(testScheduler)
        backgroundScope.launch(now) { wall.changed.collect { made.places += it } }; backgroundScope.launch(now) { wall.trouble.collect { made.troubles += it } }; return made
    }
    private fun TestScope.settle(ms: Long = 1000) { advanceTimeBy(ms); runCurrent() }

    @Test fun `every work has its place and is read when the viewer comes near`() = runTest {
        val server = library(1456); val made = wall(server); val wall = made.wall; assertEquals(LibraryWall.Load.Loading, wall.load.value); settle()
        val works = wall.works.value!!; assertEquals(LibraryWall.Load.Ready, wall.load.value); assertEquals(1456, works.size); assertEquals("1456 项", wall.countText()); assertEquals("回放 0000", works[0]?.title); assertEquals(LibraryLook.WIDE, wall.look.value)
        // The part the viewer is in and the one on either side of it, and no more.
        assertEquals(listOf(0, 48), server.asked.map { it.second }); assertNull(works[96]); assertEquals(listOf(48..95), made.places); wall.near(30); settle(); assertEquals(2, server.asked.size); wall.near(50); settle(); assertEquals(listOf(0, 48, 96), server.asked.map { it.second })
        // The end of the list at one press.
        wall.near(1455); assertNull(works[1455]); settle(); assertEquals("回放 1455", works[1455]?.title); assertEquals(setOf(1440, 1392), server.asked.drop(3).map { it.second }.toSet()); assertEquals(1440..1455, made.places.last { it.last > 1440 })
        assertEquals(1455, works.indexOf("v1455")); assertEquals(-1, works.indexOf("v700")); assertSame(works, wall.works.value)
        // What lies far away is let go of, and read again when it is wanted.
        for (at in 0..1455 step 24) { wall.near(at); settle(300) }; assertTrue(works.cards.size <= 14 * 48); assertNull(works[0]); wall.near(0); settle(); assertEquals("回放 0000", works[0]?.title)
    }
    @Test fun `a question is asked of the server and the last one counts`() = runTest {
        val server = library(200); val made = wall(server); val wall = made.wall; settle(); val first = wall.works.value
        wall.toggle("state.done"); assertTrue(wall.busy.value); assertSame("what was there stays until the answer is", first, wall.works.value); settle()
        assertEquals(20, wall.works.value!!.size); assertEquals("20 / 200 项", wall.countText()); assertFalse(wall.busy.value)
        wall.setDirection("desc"); wall.setSort(LibrarySort.RECENT); wall.setDirection("asc"); settle(); assertEquals(LibraryQuery(LibrarySort.RECENT, "asc", setOf("state.done")), wall.works.value!!.query); assertEquals("v0", wall.works.value!![0]?.id)
        // Kept are the order and its direction, not the filters.
        assertEquals(WallChoice("recent", "asc"), made.kept.last()); wall.setLook(LibraryLook.LIST); assertEquals(WallChoice("recent", "asc", "list"), made.kept.last())
        wall.clear(); settle(); assertEquals("200 项", wall.countText()); assertEquals(LibraryQuery(LibrarySort.RECENT, "asc"), wall.query.value)
        // The next wall of the library begins as this one was left; an order the library does not have falls back to the usual one.
        assertEquals(LibraryQuery(LibrarySort.RECENT, "asc"), wall(server, made.kept.last()).wall.query.value); assertEquals(LibraryQuery(LibrarySort.RELEASE), wall(server, WallChoice("rating"), LibrarySort.RELEASE).wall.query.value); assertEquals(LibraryQuery(), wall(server, sort = LibrarySort.RATING).wall.query.value)
    }
    @Test fun `the shortcuts`() = runTest {
        val server = library(200); server.items = server.items.map { if (it.itemId == "v7") it.with("RunTimeTicks" to 1000, "UserData" to json("PlaybackPositionTicks" to 500)) else it }
        val made = wall(server); val wall = made.wall; settle(); assertEquals(listOf("part", "unseen", "recent", "random"), wall.presets().map { it.id }); fun preset(id: String) = wall.presets().first { it.id == id }
        wall.setSort(LibrarySort.LENGTH); settle(); val kept = made.kept.last(); assertNull(wall.choose(preset("part"))); settle(); assertEquals(1, wall.works.value!!.size); assertEquals(LibrarySort.PLAYED, wall.query.value.sort); assertTrue(preset("part").isOn(wall.query.value))
        // Pressed again it lets go, and the order kept for the library is back.
        wall.choose(preset("part")); settle(); assertEquals(LibraryQuery(LibrarySort.LENGTH), wall.query.value); assertEquals(kept, made.kept.last())
        assertEquals(100, wall.choose(preset("random"))); assertEquals(LibraryQuery(LibrarySort.LENGTH), wall.query.value)
        wall.setSort(LibrarySort.RECENT); assertTrue(preset("recent").isOn(wall.query.value)); wall.setDirection("asc"); assertFalse(preset("recent").isOn(wall.query.value))
    }
    @Test fun `a search grows at its end`() = runTest {
        val server = library(200); val wall = wall(server).wall; settle(); wall.search(" 回放 "); settle(); val works = wall.works.value!!
        assertEquals(96, works.size.also { assertEquals(it, works.read) }); assertEquals("找到 200 项以上", wall.countText()); assertFalse(works.whole)
        for (at in listOf(90, 140, 190, 199)) { wall.near(at); settle() }; assertEquals(200, works.size); assertEquals("找到 200 项", wall.countText()); assertTrue(works.whole)
        wall.search("没有这样的"); settle(); assertEquals(0, wall.works.value!!.size); assertEquals("找到 0 项", wall.countText()); wall.remove(LibraryOffers.SEARCH); settle(); assertEquals("200 项", wall.countText())
        // Works that a second part names again have one card.
        val twice = object : LibrarySource by server { override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int) = ItemPage(server.items.drop(maxOf(0, start - 5)).take(limit), null) }
        val other = wall(twice).wall; settle(); for (at in 0..220 step 20) { other.near(at); settle() }; other.works.value!!.let { assertEquals(200, it.size); assertEquals(200, it.cards.map { card -> card.id }.toSet().size) }
    }
    @Test fun `a failure is said once and tried again`() = runTest {
        val server = library(300); server.failing = true; val made = wall(server); val wall = made.wall; settle(); assertEquals(LibraryWall.Load.Failed("连不上服务器"), wall.load.value); assertNull(wall.works.value)
        server.failing = false; wall.retry(); assertEquals(LibraryWall.Load.Loading, wall.load.value); settle(); assertEquals(LibraryWall.Load.Ready, wall.load.value); assertEquals(1, server.renewed)
        // A part that does not come leaves the wall as it is.
        server.failing = true; wall.near(150); settle(12_000); assertEquals(listOf("连不上服务器"), made.troubles); assertEquals(LibraryWall.Load.Ready, wall.load.value); assertNull(wall.works.value!![150])
        val asked = server.asked.size; wall.active(false); settle(60_000); assertTrue("nothing is asked for under another page", server.asked.size - asked <= 2); server.failing = false; wall.active(true); settle(31_000); assertEquals("v150", wall.works.value!![150]?.id)
        // Another question that fails says so, and the filter can be let go of.
        server.failing = true; wall.toggle("state.done"); settle(); assertEquals(LibraryWall.Load.Failed("连不上服务器"), wall.load.value); server.failing = false; wall.clear(); settle(); assertEquals("300 项", wall.countText())
    }
    @Test fun `a server that does not answer is told from one that refuses`() = runTest {
        var error: ServerException? = ServerException("没有回应", cause = java.net.SocketTimeoutException()); val server = library(10)
        val wall = wall(object : LibrarySource by server { override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int): ItemPage { error?.let { throw it }; return server.read(query, years, start, limit) } }).wall
        settle(); assertEquals(LibraryWall.Load.Failed("没有回应", unanswered = true), wall.load.value)
        error = ServerException("服务器请求失败（HTTP 502），请重试", 502); wall.retry(); settle(); assertEquals(LibraryWall.Load.Failed(error!!.message!!, unanswered = false), wall.load.value); error = null; wall.retry(); settle(); assertEquals(LibraryWall.Load.Ready, wall.load.value)
    }
    @Test fun `a mark shows at once and moves the work when the list is about marks`() = runTest {
        val server = library(300); val made = wall(server); val wall = made.wall; settle(); wall.near(100); settle(); val works = wall.works.value!!; made.places.clear()
        fun mark(at: Int) { server.items = server.items.map { if (it.itemId == "v$at") video(at, true) else it }; wall.update(video(at, true)) }
        mark(101); assertEquals(listOf(101..101), made.places); assertEquals("看过", works[101]?.status); val asked = server.asked.size; wall.revisit(true); settle(); assertEquals(asked, server.asked.size); assertSame(works, wall.works.value)
        // Among the works not watched it goes, and the viewer stays where they were; the places around are there at once.
        wall.toggle("state.unseen"); settle(); wall.near(100); settle(); val unseen = wall.works.value!!; val here = unseen[100]!!.id; mark(here.drop(1).toInt()); wall.revisit(true); settle(2000)
        val next = wall.works.value!!; assertNotSame(unseen, next); assertEquals(unseen.size - 1, next.size); assertEquals(-1, next.indexOf(here)); assertEquals(unseen[101]!!.id, next[100]!!.id); assertTrue((48 until 144).all { next[it] != null })
        assertEquals(268, wall.offers.value!!.states[LibraryFilters.State.UNSEEN])
    }
    @Test fun `after a while the library is looked at again`() = runTest {
        val server = library(300); val wall = wall(server).wall; settle(); wall.near(200); settle(); val asked = server.asked.size; wall.revisit(false); settle(); assertEquals(asked, server.asked.size)
        settle(6 * 60_000L); server.items = List(100) { video(it) }; wall.revisit(false); settle(2000); assertEquals("100 项", wall.countText()); assertEquals("v99", wall.works.value!![99]?.id); assertEquals(1, server.renewed)
        // Away: what is shown stays.
        settle(6 * 60_000L); server.failing = true; wall.revisit(false); settle(); assertEquals(LibraryWall.Load.Ready, wall.load.value); assertEquals(100, wall.works.value!!.size)
    }
    @Test fun `the favourites are asked on the device`() = runTest {
        var reads = 0; var all = List(120) { video(it, it % 2 == 0) }; val source = LocalLibrary("部", StandardTestDispatcher(testScheduler)) { reads++; all }; val wall = wall(source, sort = LibrarySort.RECENT).wall; settle()
        assertEquals("v119", wall.works.value!![0]?.id); assertEquals("120 部", wall.countText()); wall.toggle("state.unseen"); settle(); assertEquals("60 / 120 部", wall.countText()); wall.near(59); settle(); assertEquals("v1", wall.works.value!![59]?.id); assertEquals(1, reads)
        // Everything here is a favourite, itself or by an episode: that is nothing to filter by.
        assertEquals(listOf("state.unseen", "state.done"), wall.offers.value!!.groups(wall.query.value).flatMap { it.options }.map { it.id })
        // Marked here: the copy on the device knows it too, and nothing is read again.
        wall.update(video(119, true)); wall.revisit(true); settle(); assertEquals("59 / 120 部", wall.countText()); assertEquals(1, reads)
        all = all.drop(20); wall.revisit(true, moved = true); settle(); assertEquals(2, reads); assertEquals("50 / 100 部", wall.countText())
    }

    // What comes at a bad moment

    @Test fun `a mark that comes while the works are being read is looked at afterwards`() = runTest {
        // A slow server answers with what it knew when it was asked.
        val server = library(300); val slow = object : LibrarySource by server { override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int): ItemPage { val known = server.items; delay(1500); return LibraryLocal.select(known, query).let { ItemPage(it.drop(start).take(limit), it.size) } } }
        val wall = wall(slow).wall; settle(5000); wall.toggle("state.unseen"); settle(5000); val here = wall.works.value!![3]!!.id
        // Back from the player the works are read again at once, before the server has heard that this one was watched to its end; that it has is told in the middle of it.
        wall.revisit(true); settle(100); server.items = server.items.map { if (it.itemId == here) video(here.drop(1).toInt(), true) else it }; settle(1200); wall.revisit(true)
        settle(20_000); assertEquals("it is gone from the works not watched", -1, wall.works.value!!.indexOf(here)); assertEquals("269 / 300 项", wall.countText())
        // The same while the page is read for the first time.
        val early = wall(slow).wall; early.toggle("state.unseen"); settle(100); server.items = server.items.map { if (it.itemId == "v1") video(1, true) else it }; early.revisit(true); settle(20_000); assertEquals(-1, early.works.value!!.indexOf("v1"))
    }
    @Test fun `a look for changes that fails leaves no holes`() = runTest {
        val server = library(1456); val wall = wall(server).wall; settle(); wall.toggle("state.unseen"); settle()
        // The viewer goes on while it runs.
        server.failing = true; wall.revisit(true); settle(50); wall.near(600); settle(100); server.failing = false; assertNull(wall.works.value!![600]); settle(10_000); assertEquals("v667", wall.works.value!![600]?.id)
    }
    @Test fun `a server that does not count its works loses none of them`() = runTest {
        val server = library(200); val shy = object : LibrarySource by server { override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int) = server.read(query, years, start, limit).copy(total = null) }
        val wall = wall(shy, sort = LibrarySort.NAME).wall; settle(); for (at in listOf(40, 90, 140)) { wall.near(at); settle() }; val here = wall.works.value!![140]!!.id
        settle(6 * 60_000L); wall.revisit(false); settle(3000); wall.works.value!!.let { assertEquals("v0", it[0]?.id); assertEquals(140, it.indexOf(here)) }
    }
    @Test fun `what there is to filter by stays when it cannot be asked again`() = runTest {
        val server = library(100); var away = false
        val flaky = object : LibrarySource by server { override suspend fun offers() = if (away) LibraryOffers.UNKNOWN.copy(unread = setOf(LibraryFilters.YEAR, LibraryFilters.GENRE)) else server.offers().copy(years = listOf(2024), genres = listOf("杂谈")) }
        val wall = wall(flaky).wall; settle(); fun groups() = wall.offers.value!!.groups(wall.query.value).map { it.id }
        assertEquals(listOf("state", "year", "genre"), groups())
        away = true; wall.revisit(true); settle(); assertEquals(listOf("state", "year", "genre"), groups()); assertEquals(100, wall.offers.value!!.total); assertEquals(90, wall.offers.value!!.states[LibraryFilters.State.UNSEEN])
    }
    @Test fun `the favourites are read once for the works and their filters`() = runTest {
        var reads = 0; val source = LocalLibrary("部", StandardTestDispatcher(testScheduler)) { reads++; delay(500); List(60) { video(it) } }; val wall = wall(source, sort = LibrarySort.RECENT).wall; settle(3000); assertEquals(1, reads)
        wall.revisit(true, moved = true); settle(3000); assertEquals(2, reads)
    }
    @Test fun `a favourite keeps the day of its newest episode`() = runTest {
        // The list says when the newest episode came in; the server's own record of the series says when the series did.
        val old = json("Id" to "old", "Type" to "Series", "Name" to "旧剧新季", "DateCreated" to "2020-01-01T00:00:00Z", "UserData" to json("Played" to false, "UnplayedItemCount" to 2, "IsFavorite" to true))
        val source = LocalLibrary("部", StandardTestDispatcher(testScheduler)) { listOf(old.with("DateCreated" to "2026-05-01T00:00:00Z"), video(1)) }; val wall = wall(source, sort = LibrarySort.RECENT).wall; settle(); assertEquals("2026-05-01 入库", wall.works.value!![0]?.face(false)?.line)
        wall.update(old.with("UserData" to json("Played" to true, "IsFavorite" to true))); assertEquals("2026-05-01 入库", wall.works.value!![0]?.face(false)?.line); assertEquals("看完", wall.works.value!![0]?.status)
        wall.toggle("state.unseen"); settle(); wall.toggle("state.unseen"); settle(); assertEquals("old", wall.works.value!![0]?.id)
    }
    @Test fun `a search that was read to its end counts what it shows`() = runTest {
        // The titles kept on the device name one that the server leaves out by now: it was watched under 没看过.
        val server = library(20); val wall = wall(object : LibrarySource by server { override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int) = server.read(query, years, start, limit).let { it.copy(total = it.total!! + if (query.search.isEmpty()) 0 else 1) } }).wall
        settle(); wall.search("回放"); settle(3000); assertTrue(wall.works.value!!.whole); assertEquals("找到 20 项", wall.countText())
    }
}
