package top.tigerest.tv.core.search

import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.Session
import top.tigerest.tv.core.itemId
import java.io.File
import java.time.Instant

/** The tests of LibrarySearchTests.swift for the kept list; the expected lists are what native/librarySearch.js returns for the same requests against the same server. */
class LibraryTitlesTest {
    @get:Rule val folder = TemporaryFolder()
    private class Clock { @Volatile var now = Instant.parse("2026-12-01T00:00:00Z").toEpochMilli(); fun advance(minutes: Int) { now += minutes * 60_000L } }
    /** An Emby server as far as the search needs it: ids, types, libraries, paging, changes since a date, and a search that matches a title only from its start. */
    private class FakeLibrary(items: List<TitleIndex.Item> = works, val clock: Clock = Clock()) : LibraryTitleApi {
        class Work(val id: String, val type: String, var name: String, val original: String, var saved: Long, val library: String)
        val all = items.map { Work(it.id, it.type, it.name, it.originalTitle, 0, if (it.type == "Series") "tv" else "movies") }.toMutableList()
        val titleCalls = java.util.concurrent.CopyOnWriteArrayList<Map<String, String>>(); val itemCalls = java.util.concurrent.CopyOnWriteArrayList<Map<String, String>>()
        @Volatile var fail = false; @Volatile var failIds = false; @Volatile var ignoresDates = false
        fun add(id: String, type: String, name: String, saved: Long = 0) { all += Work(id, type, name, "", saved, "movies") }
        fun rename(id: String, name: String, saved: Long) { all.first { it.id == id }.let { it.name = name; it.saved = saved } }
        fun remove(id: String) { all.removeAll { it.id == id } }
        fun forgetCalls() { titleCalls.clear(); itemCalls.clear() }
        private fun run(query: Map<String, String>): Pair<List<Work>, Int> {
            var list: List<Work> = all.toList()
            query["Ids"]?.takeIf { it.isNotEmpty() }?.let { ids -> list = ids.split(',').mapNotNull { id -> all.firstOrNull { it.id == id } } }
            query["IncludeItemTypes"]?.takeIf { it.isNotEmpty() }?.let { types -> list = list.filter { it.type in types.split(',') } }
            query["ParentId"]?.let { parent -> list = list.filter { it.library == parent } }
            query["SearchTerm"]?.let { term -> list = list.filter { it.name.startsWith(term) } }
            query["MinDateLastSaved"]?.takeIf { !ignoresDates }?.let { since -> list = list.filter { it.saved >= Instant.parse(since).toEpochMilli() } }
            val rest = list.drop(query["StartIndex"]?.toInt() ?: 0)
            return (query["Limit"]?.let { rest.take(it.toInt()) } ?: rest) to list.size
        }
        override suspend fun bulk(query: Map<String, String>): EmbyClient.BulkPage {
            titleCalls += query; if (fail) error("offline")
            val (items, total) = run(query)
            return EmbyClient.BulkPage(items.map { JSONObject().put("Id", it.id).put("Type", it.type).put("Name", it.name).put("OriginalTitle", it.original) }, total, clock.now)
        }
        override suspend fun items(query: Map<String, String>): ItemPage {
            itemCalls += query; if (fail || failIds && query["Ids"] != null) error("offline")
            val (items, total) = run(query)
            return ItemPage(items.map { JSONObject().put("Id", it.id).put("Type", it.type).put("Name", it.name) }, total)
        }
    }
    private fun list(server: FakeLibrary, file: File? = null) = LibraryTitles(server, file, { server.clock.now }) { tables }
    /** A list that has read all of the server's titles. */
    private suspend fun started(server: FakeLibrary, file: File? = null) = list(server, file).also { it.load(); it.sync() }
    /** What a library's poster wall asks for. */
    private fun wall(library: String, types: String, term: String, start: Int = 0, limit: Int = 80, sort: String = "SortName") = mapOf("ParentId" to library, "Recursive" to "true", "IncludeItemTypes" to types, "StartIndex" to "$start",
        "Limit" to "$limit", "SortBy" to sort, "SortOrder" to "Ascending", "EnableTotalRecordCount" to "true", "Fields" to "Overview", "EnableUserData" to "true", "EnableImages" to "true", "SearchTerm" to term)
    private val ItemPage?.ids get() = this?.items?.map { it.itemId }

    @Test fun `the list is read once in pages stored and then only asked for changes`() = runBlocking {
        val many = (0 until 4500).map { work("${it + 1}", if (it % 3 == 0) "Series" else "Movie", "片名$it") }; val file = File(folder.root, "user/titles")
        val first = FakeLibrary(many); val list = started(first, file)
        val pages = first.titleCalls.filter { it["Limit"] == "2000" }
        assertEquals(listOf("0", "2000", "4000"), pages.map { it["StartIndex"] })
        assertTrue(pages.all { it["Recursive"] == "true" && it["IncludeItemTypes"] == "Movie,Series,BoxSet,Video" && it["Fields"] == "OriginalTitle" && it["EnableImages"] == "false" && it["EnableUserData"] == "false" })
        assertEquals(4500, list.size.value); val synced = first.clock.now
        assertEquals("the server's clock dates the list", synced, list.checked); assertTrue(file.isFile); assertEquals(listOf("titles"), file.parentFile!!.list()!!.toList())

        // The next start reads the stored list and is usable before any request.
        val clock = Clock(); val second = FakeLibrary(many, clock); clock.advance(60)
        second.add("9001", "Movie", "新片", clock.now - 60_000); second.rename("1", "改名", clock.now - 30_000)
        val next = list(second, file); next.load()
        assertEquals(4500, next.size.value); assertTrue(second.titleCalls.isEmpty())
        assertTrue(next.sync())
        assertEquals("the changes, then the count", 2, second.titleCalls.size)
        // Ten minutes before the last check, by the server's clock.
        assertEquals(LibraryTitles.stamp(synced - 10 * 60_000), second.titleCalls.first()["MinDateLastSaved"]); assertEquals("2026-11-30T23:50:00.000Z", second.titleCalls.first()["MinDateLastSaved"])
        assertEquals("0", second.titleCalls.last()["Limit"]); assertEquals(4501, next.size.value)
        assertEquals(listOf("9001"), ids(next.index!!, "xinpian")); assertEquals(listOf("1"), ids(next.index!!, "改名"))
        // Checked a moment ago: a search does not ask again.
        assertFalse(next.sync()); assertEquals(2, second.titleCalls.size)
        // What was stored holds the change.
        assertEquals(4501, list(second, file).also { it.load() }.size.value)
        // A file cut short is read anew, not trusted.
        file.writeText(file.readText().dropLast(3)); assertNull(list(second, file).also { it.load() }.size.value)
    }
    @Test fun `a list the server has outgrown or cannot bring up to date is read again`() = runBlocking {
        val server = FakeLibrary(); val list = started(server); server.forgetCalls()
        server.add("50", "Movie", "漏掉的") // The change request misses it.
        assertTrue(list.sync(force = true)); assertTrue("read in full", server.titleCalls.any { it["Limit"] == "2000" && it["MinDateLastSaved"] == null }); assertEquals(works.size + 1, list.size.value)
        // A server that ignores MinDateLastSaved is asked for its count, not for the whole list every time.
        val old = FakeLibrary().apply { ignoresDates = true }; val plain = started(old)
        assertEquals(false, plain.asksForChanges); old.forgetCalls()
        assertTrue(plain.sync(force = true)); assertEquals(listOf("0"), old.titleCalls.map { it["Limit"] })
        old.add("51", "Movie", "又一部"); assertTrue(plain.sync(force = true)); assertEquals(works.size + 1, plain.size.value)
        // A failed request leaves the list as it was and is tried again in five minutes.
        server.fail = true; val before = list.size.value
        assertFalse(list.sync(force = true)); assertEquals(before, list.size.value)
        server.fail = false; server.clock.advance(4); assertFalse(list.sync()); server.clock.advance(2); assertTrue(list.sync())
    }
    @Test fun `a search in a library shows the titles found here that belong to it`() = runBlocking {
        val server = FakeLibrary(); val list = started(server); server.forgetCalls()
        assertEquals(listOf("9", "2"), list.items(wall("movies", "Movie", "巨人")).ids)
        // The library is the server's to know: a light request by ids says which titles are in it.
        assertTrue(server.itemCalls.any { it["Ids"] == "9,2" && it["ParentId"] == "movies" && it["Fields"] == "" && it["EnableImages"] == "false" && it["SearchTerm"] == null })
        // The titles shown come as the poster wall asked for them, and the server's own search is sent as before.
        assertTrue(server.itemCalls.any { it["Ids"] == "9,2" && it["Fields"] == "Overview" && it["EnableUserData"] == "true" && it["Limit"] == "2" && it["SortBy"] == null })
        assertTrue(wall("movies", "Movie", "巨人") in server.itemCalls); assertEquals(3, server.itemCalls.size)
        assertEquals(listOf("1"), list.items(wall("tv", "Series", "巨人")).ids); assertEquals(listOf("1"), list.items(wall("tv", "Series", "jjdjr")).ids)
        assertEquals(listOf("9", "2"), list.items(wall("movies", "Movie", "juren")).ids); assertEquals(listOf("9", "2"), list.items(wall("movies", "Series,Movie,Video", "巨人")).ids)
        assertEquals(2, list.items(wall("movies", "Movie", "巨人"))?.total)
        // Nothing found here: the caller asks the server as it always did. Nor for what is no search, a request by ids, or one for a count only.
        val search = wall("movies", "Movie", "巨人")
        for (query in listOf(wall("movies", "Movie", "没有这部"), wall("movies", "MusicAlbum", "巨人"), wall("empty", "Movie", "巨人"), search - "SearchTerm", search + ("Ids" to "9"), search + ("Limit" to "0"))) assertNull(list.items(query))
        assertEquals("what a library leaves out is not gone from the list", works.size, list.size.value)
    }
    @Test fun `titles typed come first then the server's own results then those reached by pinyin or sound on every page`() = runBlocking {
        suspend fun library(): Pair<FakeLibrary, LibraryTitles> {
            val server = FakeLibrary(works + work("40", "Movie", "剧人")); val list = started(server)
            // Added on the server since the list was read: only the server's search knows them.
            for (at in 0 until 8) server.add("${50 + at}", "Movie", "巨人第${at}集")
            return server to list
        }
        var (server, list) = library()
        var page = list.items(wall("movies", "Movie", "巨人", limit = 4))
        assertEquals(listOf("9", "2", "50", "51"), page.ids); assertEquals(9, page?.total); server.forgetCalls()
        page = list.items(wall("movies", "Movie", "巨人", 4, 4)); assertEquals(listOf("52", "53", "54", "55"), page.ids)
        // The server's results are read on as bare ids, a hundred at a time.
        assertTrue(server.itemCalls.any { it["SearchTerm"] == "巨人" && it["StartIndex"] == "4" && it["Limit"] == "100" && it["Fields"] == "" }); assertTrue("more to come", page!!.total!! > 8)
        // 剧人 is read the same as 巨人; it waits for the server's results to end.
        page = list.items(wall("movies", "Movie", "巨人", 8, 4)); assertEquals(listOf("56", "57", "40"), page.ids); assertEquals(11, page?.total)
        assertEquals(emptyList<String>(), list.items(wall("movies", "Movie", "巨人", 12, 4)).ids)

        library().let { (_, other) -> assertEquals(listOf(listOf("9", "2", "50"), listOf("51", "52", "53"), listOf("54", "55", "56"), listOf("57", "40"), emptyList()), (0 until 15 step 3).map { other.items(wall("movies", "Movie", "巨人", it, 3)).ids }) }
        library().let { (_, other) -> val all = other.items(wall("movies", "Movie", "巨人")); assertEquals(listOf("9", "2", "50", "51", "52", "53", "54", "55", "56", "57", "40"), all.ids); assertEquals(11, all?.total); assertEquals(emptyList<String>(), other.items(wall("movies", "Movie", "巨人", 80)).ids) }
        library().also { server = it.first; list = it.second }
        // Until the server's results are all read, the count says there is more than is shown.
        page = list.items(wall("movies", "Movie", "巨人", limit = 2)); assertEquals(listOf("9", "2"), page.ids); assertTrue(page!!.total!! > 2)
        assertEquals(listOf("50", "51"), list.items(wall("movies", "Movie", "巨人", 2, 2)).ids)
        // Sorted another way, the server's own results are read again in that order.
        server.forgetCalls(); assertEquals(listOf("9", "2", "50", "51"), list.items(wall("movies", "Movie", "巨人", limit = 4, sort = "CommunityRating")).ids)
        assertTrue(server.itemCalls.any { it["SearchTerm"] == "巨人" && it["SortBy"] == "CommunityRating" && it["StartIndex"] == "0" })
    }
    @Test fun `a search of the whole server shows the titles found first and forgets those the server no longer has`() = runBlocking {
        fun top(term: String, start: Int? = null, limit: Int = 16, types: String? = null) = mapOf("SearchTerm" to term, "Recursive" to "true", "Limit" to "$limit", "EnableTotalRecordCount" to "false", "Fields" to "BasicSyncInfo", "GroupProgramsBySeries" to "true") +
            listOfNotNull(start?.let { "StartIndex" to "$it" }, types?.let { "IncludeItemTypes" to it })
        val server = FakeLibrary(works + listOf(work("30", "Episode", "巨人来袭"), work("31", "Episode", "巨人之战"))); val list = started(server)
        assertEquals("episodes are not in the list", works.size, list.size.value); server.forgetCalls()
        // As typed (9, 14, 1, 2), then the episodes only the server finds.
        assertEquals(listOf("9", "14", "1", "2", "30", "31"), list.items(top("巨人")).ids)
        assertEquals("beside the server's own search, one request: nothing to check first", 2, server.itemCalls.size)
        assertTrue(server.itemCalls.any { it["Ids"] == "9,14,1,2" && it["SearchTerm"] == null && it["Fields"] == "BasicSyncInfo" && it["Limit"] == "4" })
        assertEquals(listOf("1", "2"), list.items(top("jjdjr")).ids); assertEquals(listOf("9", "14", "1", "2", "30"), list.items(top("巨人", limit = 5)).ids); assertEquals(listOf("9", "14", "1"), list.items(top("巨人", limit = 3)).ids)
        assertEquals(listOf("9", "2"), list.items(top("巨人", types = "Movie")).ids); assertNull("a kind the list does not hold is the server's alone", list.items(top("巨人", types = "Episode")))
        // Later pages continue the same order.
        assertEquals(listOf("1", "2"), list.items(top("巨人", 2, 2)).ids); assertEquals(listOf("30", "31"), list.items(top("巨人", 4, 2)).ids); assertEquals(emptyList<String>(), list.items(top("巨人", 6, 2)).ids)
        // A title the server no longer has leaves the list. The page it was meant for is a title short; the next search fills it.
        server.remove("14"); assertEquals(listOf("9", "1", "2"), list.items(top("巨人", limit = 4)).ids); assertEquals(works.size - 1, list.size.value)
        assertEquals(listOf("9", "1", "2", "30"), list.items(top("巨人", limit = 4)).ids)
    }
    @Test fun `when a request for the titles found fails the caller asks the server as before`() = runBlocking {
        val server = FakeLibrary(); val list = started(server)
        server.failIds = true; assertNull(list.items(wall("movies", "Movie", "巨人")))
        server.fail = true; server.failIds = false; assertNull(list.items(wall("tv", "Series", "jjdjr")))
        // Before the list has been read there is nothing to add.
        assertNull(list(FakeLibrary()).items(wall("movies", "Movie", "巨人")))
    }
    @Test fun `signing out removes what the search kept of that user only`() = runBlocking {
        fun session(user: String) = Session("https://emby.test/", user, "token", "device")
        val root = folder.root; val mine = SearchKeeper.folder(root, session("user1")); val other = SearchKeeper.folder(root, session("user2"))
        assertNotEquals("one list for each user of each server", mine, other); assertEquals(64, mine.name.length)
        val list = started(FakeLibrary(), File(mine, "titles")); started(FakeLibrary(), File(other, "titles")); SearchKeeper.writeRecent(File(mine, "recent"), "巨人")
        list.close().join(); SearchKeeper.forgetOthers(root, setOf(session("user2")))
        assertFalse(mine.exists()); assertTrue(File(other, "titles").isFile); assertNull(list.size.value)
        assertFalse("nothing is read again after signing out", list.sync(force = true)); assertNull(list.items(wall("movies", "Movie", "巨人"))); assertFalse(mine.exists())
    }
    @Test fun `the searches made before`() {
        val file = File(folder.root, "user/recent")
        assertEquals(emptyList<String>(), SearchKeeper.readRecent(file))
        for (word in listOf("灯", "灯火", "灯火之海", "巨人", " 巨人 ", "")) SearchKeeper.writeRecent(file, word)
        assertEquals(listOf("巨人", "灯火之海"), SearchKeeper.readRecent(file))
        for (n in 1..9) SearchKeeper.writeRecent(file, "词${n}号"); assertEquals((9 downTo 2).map { "词${it}号" }, SearchKeeper.readRecent(file))
        SearchKeeper.writeRecent(file, null); assertFalse(file.exists())
    }
}
