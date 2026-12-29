package top.tigerest.tv.core.anime

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.text
import java.time.Instant

@OptIn(ExperimentalCoroutinesApi::class)
class AnimeShelfTest {
    private val opened = 1_796_820_000_000.0
    private fun world(test: suspend TestScope.(TestWorld) -> Unit) = runTest { val world = TestWorld(this); try { test(world) } finally { world.root.deleteRecursively() } }
    private fun Map<String, String>.whole() = this["Limit"] == "2500"
    private val AnimeShelf.index get() = state.value.index!!

    @Test fun `the first time a wall opens before every episode is read`() = world { world ->
        val shelf = world.shelf(); val told = ArrayList<AnimeShelf.Snapshot>(); backgroundScope.launch(world.lane) { shelf.state.collect { told += it } }; runCurrent()
        shelf.start(); runCurrent()
        // First what makes a wall: the shows, their seasons, and what aired in the last 120 days.
        val queries = world.emby.queries; assertEquals(setOf("Series", "Season", "Episode"), queries.take(3).map { it["IncludeItemTypes"] }.toSet())
        assertEquals("2026-08-11T12:40:00.000Z", queries.take(3).first { it["IncludeItemTypes"] == "Episode" }["MinPremiereDate"])
        // Then every episode, whether the server reports changes, and its own counts.
        val later = queries.drop(3); assertEquals("Episode", later.first()["IncludeItemTypes"]); assertNull(later.first()["MinPremiereDate"])
        assertTrue(later.any { it["MinDateLastSaved"] == "2027-12-09T12:40:00.000Z" && it["Limit"] == "0" && it["IncludeItemTypes"] == "Series,Season,Episode" })
        assertTrue(later.any { it["MinDateLastSavedForUser"] == "2027-12-09T12:40:00.000Z" && it["IncludeItemTypes"] == "Episode" })

        // Until then the wall knows what aired lately: the old show has its season and no episodes yet, and nothing is said of what was watched.
        val early = told.first { it.index != null }; assertTrue(early.busy)
        early.index!!.let { index -> assertFalse(index.complete); assertEquals(2, index.cards.size); assertTrue(index.cards[0].airing); assertEquals(1, index.cards[1].seasons.size); assertEquals(0, index.cards[1].count); assertTrue(index.cards.all { it.my.isEmpty() && it.next == null }) }
        val done = shelf.state.value; assertTrue(done.index!!.complete && !done.busy && done.error == null); assertEquals(listOf("s1", "s2"), done.index!!.cards.map { it.id })
        done.index!!.cards.let { assertEquals(listOf(7, 2), listOf(it[0].watched, it[0].unwatched)); assertTrue("following" in it[0].my); assertEquals(3, it[1].count); assertEquals(listOf("unseen"), it[1].my) }
        val record = world.record()!!
        assertEquals(listOf("tvshows", 2, 2, 12, true, true, listOf(0, 0, 0), opened, opened), listOf(record.type, record.lists.series.size, record.lists.seasons.size, record.lists.episodes.size, record.delta, record.userDelta, record.skew, record.synced, record.full))
    }
    @Test fun `afterwards the record opens the wall and only changes are read`() = world { world ->
        world.shelf().start(); assertNotNull(world.record())
        // Two hours later: a new episode is in, and the user watched one on another device.
        world.clock.advance(2 * 3600); world.emby.episode("e1-10", "s1", "a1", 10, "2026-12-09"); world.emby.watch("e1-8"); world.emby.queries.clear()
        val shelf = world.shelf(); shelf.start(); val queries = world.emby.queries
        // Nothing is read whole: every list asks for what changed, or for the user's state alone.
        assertTrue(queries.none { it.whole() && it["MinDateLastSaved"] == null && it["Fields"] != "UserDataLastPlayedDate" })
        val changes = queries.filter { it["MinDateLastSaved"] != null }; assertEquals(listOf("Series", "Season", "Episode"), changes.map { it["IncludeItemTypes"] }); assertTrue(changes.all { it["MinDateLastSaved"] == "2026-12-09T12:30:00.000Z" })
        assertTrue(queries.any { it["IncludeItemTypes"] == "Series" && it["Fields"] == "UserDataLastPlayedDate" && it["EnableImages"] == "false" })
        assertTrue(queries.any { it["MinDateLastSavedForUser"] == "2026-12-09T12:30:00.000Z" && it["Fields"] == "UserDataLastPlayedDate" })
        // The count of watched episodes agrees, so the watched ones are not read whole.
        assertTrue(queries.any { it["IsPlayed"] == "true" && it["Limit"] == "0" } && queries.none { it["IsPlayed"] == "true" && it.whole() })
        shelf.index.let { index -> assertTrue(index.complete); assertEquals(listOf(10, 8, 2), listOf(index.cards[0].count, index.cards[0].watched, index.cards[0].unwatched)) }
        val record = world.record()!!; assertEquals(listOf(13, opened + 2 * 3_600_000, opened), listOf(record.lists.episodes.size, record.synced, record.full))
    }
    @Test fun `what was watched without the server saying so is found by its count`() = world { world ->
        world.shelf().start(); world.clock.advance(3600)
        // One more watched and one taken back, neither reported as changed for the user.
        world.emby.watch("e1-8", tellsTheServer = false); world.emby.watch("e1-9", tellsTheServer = false); world.emby.watch("e1-1", false, false); world.emby.queries.clear()
        val shelf = world.shelf(); shelf.start()
        assertTrue(world.emby.queries.any { it["IsPlayed"] == "true" && it.whole() && it["Fields"] == "UserDataLastPlayedDate" })
        // Nothing is left to watch after the last one watched, so there is no next episode to offer.
        shelf.index.cards[0].let { assertEquals(listOf(8, 1), listOf(it.watched, it.unwatched)); assertNull(it.next) }
    }
    @Test fun `a server that does not report changes is checked by its counts`() = world { world ->
        world.emby.ignoresChanges = true; world.emby.ignoresUserChanges = true; world.shelf().start()
        world.record()!!.let { assertFalse(it.delta); assertFalse(it.userDelta) }
        fun whole(query: Map<String, String>) = query["IncludeItemTypes"] == "Episode" && query["Fields"] == "PremiereDate,DateCreated,UserDataLastPlayedDate" && query["MinPremiereDate"] == null
        world.clock.advance(3600); world.emby.queries.clear(); world.shelf().start()
        // No list of changes is asked for; the user's state is read whole, and the counts agree.
        assertTrue(world.emby.queries.none { it["MinDateLastSaved"] != null || it["MinDateLastSavedForUser"] != null }); assertTrue(world.emby.queries.any { it["IsPlayed"] == "true" && it.whole() }); assertTrue(world.emby.queries.none(::whole))
        // An episode is gone: the counts no longer agree, and the library is read again.
        world.clock.advance(3600); world.emby.remove("e2-3"); world.emby.queries.clear(); world.shelf().start()
        assertTrue(world.emby.queries.any(::whole)); world.record()!!.let { assertEquals(listOf(11, opened + 2 * 3_600_000), listOf(it.lists.episodes.size, it.full)) }
    }
    @Test fun `a library is read in full again after thirty days`() = world { world ->
        world.shelf().start(); world.clock.advance(31 * 86_400); world.emby.queries.clear(); world.shelf().start()
        assertTrue(world.emby.queries.any { it["IncludeItemTypes"] == "Series" && it.whole() && it["MinDateLastSaved"] == null && it["Fields"] != "UserDataLastPlayedDate" })
        // Not the first time: the wall keeps what it has until all of it is read, so nothing is asked by air date.
        assertTrue(world.emby.queries.none { it["MinPremiereDate"] != null }); assertEquals(opened + 31 * 86_400_000.0, world.record()!!.full, 0.0)
    }
    @Test fun `two checks are twenty seconds apart unless forced`() = world { world ->
        val shelf = world.shelf(); shelf.start(); assertFalse(shelf.refresh()); world.emby.queries.clear()
        world.clock.advance(5); assertFalse(shelf.refresh()); assertTrue(world.emby.queries.isEmpty())
        world.clock.advance(20); world.emby.watch("e1-8"); assertTrue(shelf.refresh()); assertTrue(world.emby.queries.isNotEmpty())
        world.emby.watch("e1-9"); assertFalse(shelf.refresh()); assertTrue(shelf.refresh(force = true)); assertFalse(shelf.refresh(force = true))
    }
    @Test fun `a film library is one list and its marks`() = world { world ->
        val shelf = world.shelf("movies"); shelf.start()
        assertEquals("Movie", world.emby.queries.first()["IncludeItemTypes"]); assertTrue(world.emby.queries.none { it["MinDateLastSavedForUser"] != null || it["IncludeItemTypes"] == "Episode" })
        shelf.index.cards.let { assertEquals(listOf("m1", "m2"), it.map { card -> card.id }); assertEquals(listOf(listOf("done"), listOf("unseen")), it.map { card -> card.my }); assertEquals(100, it[0].row.minutes) }
        world.clock.advance(60); world.emby.watch("m2"); assertTrue(shelf.refresh()); assertEquals(listOf("done"), shelf.index.cards[1].my)
    }
    @Test fun `a library that cannot be read says so and is read on the next look`() = world { world ->
        val shelf = world.shelf(); world.emby.failing = { true }; shelf.start()
        shelf.state.value.let { assertEquals("连不上服务器", it.error); assertNull(it.index); assertFalse(it.busy) }; assertNull(world.record())
        // Once the server answers again, the library is read from the start, instead of staying where the first read stopped.
        world.emby.failing = { false }; assertTrue(shelf.refresh()); assertNull(shelf.state.value.error); assertEquals(2, shelf.index.cards.size); assertNotNull(world.record())
    }
    @Test fun `when the episodes cannot be read the wall stays and they are read later`() = world { world ->
        val shelf = world.shelf(); world.emby.failing = { it["IncludeItemTypes"] == "Episode" && it["MinPremiereDate"] == null }; shelf.start()
        shelf.state.value.let { assertEquals("连不上服务器", it.error); assertFalse(it.index!!.complete || it.busy) }
        world.emby.failing = { false }; assertTrue(shelf.refresh()); assertTrue(shelf.index.complete && shelf.state.value.error == null)
    }
    @Test fun `the episode to play is the copy not watched yet`() = world { world ->
        // The show is in a second folder too: another Series item the list does not show, with a copy of episode 8.
        world.emby.season("b1", "h1", 1); world.emby.episode("x-8", "h1", "b1", 8, "2026-11-25"); world.emby.watch("e1-8"); world.emby.put("Id" to "h1", "Type" to "Hidden", "Name" to "星海旅团", "ProviderIds" to json("Tmdb" to "9001"))
        val shelf = world.shelf(); shelf.start(); assertTrue(world.emby.queries.any { it["Ids"] == "h1" && it["Fields"] == "ProviderIds" })
        // One card, and the two copies of episode 8 count once, watched.
        shelf.index.cards.let { assertEquals(2, it.size); assertEquals(listOf(9, 8), listOf(it[0].count, it[0].watched)) }
        assertEquals(listOf("x-8", "e1-7", "e1-9", null, null), listOf(shelf.episodeId("s1", 1, 8), shelf.episodeId("s1", 1, 7), shelf.episodeId("s1", 1, 9), shelf.episodeId("s1", 2, 1), shelf.episodeId("s2", 1, 8)))
    }

    private val first = json("subject" to "701", "episodes" to listOf(1, 12), "match" to "high"); private val second = json("subject" to "702", "episodes" to listOf(1, 12), "match" to "high")
    private fun asked(id: String, vararg seasons: Int) = json("id" to id, "seasons" to seasons.toList()).toString()
    private fun FakeDetails.shows(at: Int) = series(at).map { json("id" to it.text("id"), "seasons" to it.getJSONArray("seasons")).toString() }

    @Test fun `the backend is asked by TMDB id and season and its answer kept`() = world { world ->
        val details = world.details { _, _ -> worksAnswer(json("9001" to seasons(1 to first)), json("701" to json("name" to "ほしうみ旅団", "nameCn" to "星海旅团", "eps" to 12, "score" to 7.8, "votes" to 900, "rank" to 640, "tags" to listOf("奇幻"), "studios" to listOf("工房甲"), "broadcast" to json("start" to "2026-10-07T14:00:00Z")))) }
        val shelf = world.shelf(backend = world.backend(details)); shelf.start(); runCurrent()
        val index = shelf.index; assertTrue(index.enriched && index.complete); assertEquals(listOf(7.8, 12, listOf("工房甲"), false), listOf(index.cards[0].score, index.cards[0].seasons[0].expected, index.cards[0].studios, index.cards[1].matched))
        // Only TMDB ids and season numbers were sent, once, and nothing of the Emby session.
        assertEquals(1, details.asked.size); assertEquals(listOf(asked("9001", 1), asked("9002", 1)), details.shows(0)); assertEquals(0, details.asked[0].second.getJSONArray("movie").length())
        world.works()!!.let { kept -> assertEquals(listOf(1), kept.tv["9001"]?.asked); assertEquals("701", kept.tv["9001"]?.matches?.single()?.subject); assertEquals(emptyList<AnimeSeasonMatch>(), kept.tv["9002"]?.matches); assertEquals(12, kept.subjects["701"]?.episodes) }
        // A later opening has the answer from the device. What is airing is asked about again after a day, the rest after a week.
        world.clock.advance(2 * 3600); val again = world.backend(details); val later = world.shelf(backend = again); later.start(); runCurrent()
        assertEquals(640, later.index.cards[0].rank); assertEquals(1, details.asked.size)
        world.clock.advance(23 * 3600); assertTrue(again.learn(index)); assertEquals(listOf(asked("9001", 1)), details.shows(1))
        world.clock.advance(7 * 86_400); assertTrue(again.learn(index)); assertEquals(2, details.shows(2).size)
    }
    /**
     * Emby can hold a show twice, each series with seasons of its own: its TMDB id is asked about once, for the seasons of both,
     * and nothing is missing the next time. Asked for the new season alone, the answer replaced the first one's and each look
     * found the other season missing, without end.
     */
    @Test fun `a show that gets a second card is asked about once for the seasons of both`() = world { world ->
        val details = world.details { _, _ -> worksAnswer(json("9001" to seasons(1 to first, 2 to second)), json("701" to json("name" to "ほしうみ旅団", "eps" to 12), "702" to json("name" to "ほしうみ旅団 2", "eps" to 12))) }
        val backend = world.backend(details); val shelf = world.shelf(backend = backend); shelf.start(); runCurrent()
        assertEquals(1, details.asked.size); assertEquals(listOf(1), world.works()!!.tv["9001"]?.asked)
        world.clock.advance(3600); world.emby.series("s4", "星海旅团 第二季", "9001"); world.emby.season("a4", "s4", 2); world.emby.episode("e4-1", "s4", "a4", 1, "2026-10-08")
        assertTrue(shelf.refresh(force = true)); runCurrent(); assertEquals(3, shelf.index.cards.size)
        assertEquals(2, details.asked.size); assertEquals(listOf(asked("9001", 1, 2)), details.shows(1)); assertEquals(listOf(1, 2), world.works()!!.tv["9001"]?.asked)
        assertFalse(backend.learn(shelf.index)); assertEquals(2, details.asked.size)
        // Both cards from the start: one question as well.
        world.store.removeMetadata(); val fresh = world.shelf(backend = world.backend(details)); fresh.start(); runCurrent()
        assertEquals(3, details.asked.size); assertEquals(1, details.shows(2).count { it == asked("9001", 1, 2) })
    }
    @Test fun `what the backend is still finding out is asked again when it says and three times at most`() = world { world ->
        // A show whose TMDB id is whatever its owner typed: nothing to ask the backend about.
        world.emby.series("s3", "手填的编号", "tt0123"); world.emby.season("a3", "s3", 1); world.emby.episode("e3-1", "s3", "a3", 1, "2025-04-03")
        // 9001 is answered with an entry the backend put at no season; 9002 it is still finding out about.
        val details = world.details { _, _ -> worksAnswer(json("9001" to seasons(1 to first).put("others", JSONArray().put(json("subject" to "702", "airs" to listOf("2025-01-10", "2025-01-10"))))), json("701" to json("name" to "ほしうみ旅団", "eps" to 12), "702" to json("name" to "ほしうみ旅団 OVA")), 120) }
        val backend = world.backend(details); val shelf = world.shelf(backend = backend); shelf.start(); runCurrent(); val index = shelf.index
        assertEquals(listOf(asked("9001", 1), asked("9002", 1)), details.shows(0)); assertEquals(1, details.asked.size)
        world.works()!!.let { kept -> assertNull(kept.tv["9001"]?.retry); assertEquals(listOf("702"), kept.tv["9001"]?.others?.map { it.subject }); assertTrue("702" in kept.subjects); assertEquals(listOf(opened + 120_000, 1), kept.tv["9002"].let { listOf(it?.retry, it?.tries) }) }
        assertEquals(120_000L, backend.retryDelay())
        // Not before the backend said, and then only what it was still finding out about.
        world.clock.advance(119); assertFalse(backend.learn(index)); assertEquals(1, details.asked.size)
        for (round in 2..3) { world.clock.advance(121); assertTrue(backend.learn(index)); assertEquals(round, details.asked.size); assertEquals(listOf(asked("9002", 1)), details.shows(round - 1)); assertEquals(round, world.works()!!.tv["9002"]?.tries) }
        // The fourth answer without it ends the asking: the id waits its week like any other the backend has nothing for.
        world.clock.advance(121); assertTrue(backend.learn(index)); assertEquals(4, details.asked.size); world.works()!!.tv["9002"].let { assertNull(it?.retry); assertEquals(0, it?.tries) }; assertNull(backend.retryDelay())
        world.clock.advance(3600); assertFalse(backend.learn(index)); assertEquals(4, details.asked.size); shelf.stop()
    }
    @Test fun `the shelf itself asks again when the backend said to`() = world { world ->
        val details = world.details { _, _ -> worksAnswer(json(), json(), 120) }; val shelf = world.shelf(backend = world.backend(details)); shelf.start(); runCurrent(); assertEquals(1, details.asked.size)
        world.clock.advance(121); testScheduler.advanceTimeBy(121_001); runCurrent(); assertEquals(2, details.asked.size); shelf.stop()
        world.clock.advance(600); runCurrent(); assertEquals(2, details.asked.size)
    }
    @Test fun `without a backend the wall shows what Emby holds`() = world { world ->
        val details = world.details { _, _ -> null }; val backend = world.backend(details); val shelf = world.shelf(backend = backend); shelf.start(); runCurrent()
        val index = shelf.index; assertFalse(index.enriched); assertEquals(2, index.cards.size); assertEquals(1, details.asked.size); assertNull(world.works())
        // One failure, and nothing more is asked for half an hour.
        world.clock.advance(29 * 60); assertFalse(backend.learn(index)); assertNull(backend.schedule(index.clock)); assertEquals(1, details.asked.size)
        world.clock.advance(2 * 60); assertFalse(backend.learn(index)); assertEquals(2, details.asked.size)
    }
    @Test fun `what was answered before a later batch failed is kept`() = world { world ->
        // Films fill the first request, and the second one fails: the next look asks only for the rest.
        for (at in 1..600) world.emby.movie("n$at", "片 $at", "${20_000 + at}")
        var answers = 0; val details = world.details { _, _ -> if (++answers == 2) null else worksAnswer(json(), json()) }
        val backend = world.backend(details); val shelf = world.shelf("movies", backend); shelf.start(); runCurrent(); assertEquals(2, details.asked.size); assertEquals(500, world.works()!!.movie.size)
        world.clock.advance(31 * 60); assertTrue(backend.learn(shelf.index)); assertEquals(102, details.asked[2].second.getJSONArray("movie").length()); assertEquals(602, world.works()!!.movie.size)
    }
    @Test fun `the schedule of the quarter is kept six hours`() = world { world ->
        val details = world.details { _, _ -> JSONObject("""{"quarter":"2026-10","items":[{"subject":"701","name":"ほしうみ旅団","broadcast":{"start":"2026-10-07T14:00:00Z"},"episodes":[{"sort":10,"airdate":"2026-12-09"}]}]}""") }
        val clock = AnimeClock(world.clock.ms.toDouble(), world.zone)
        assertEquals("701", world.backend(details).schedule(clock)?.items?.single()?.subject); assertEquals(listOf("schedule?quarter=2026-10"), details.asked.map { it.first })
        // Fresh enough, also for another start of the app.
        world.clock.advance(5 * 3600); assertNotNull(world.backend(details).schedule(clock)); assertEquals(1, details.asked.size)
        world.clock.advance(2 * 3600); assertNotNull(world.backend(details).schedule(clock)); assertEquals(2, details.asked.size)
        // Switching anime details off removes it with the rest of what the backend sent.
        world.store.removeMetadata(); assertNull(world.store.read(AnimeScheduleRecord, AnimeIndexStore.Part.Schedule("2026-10")))
    }
    /** Until five in the morning the schedule shows the evening before, so the list is still that quarter's. */
    @Test fun `the quarter begins with the day of the schedule`() = world { world ->
        val cases = listOf("2026-12-31T15:59:00Z" to "2026-10", "2026-12-31T16:01:00Z" to "2026-10", "2026-12-31T20:59:00Z" to "2026-10", "2026-12-31T21:00:00Z" to "2027-01")
        assertEquals(cases.map { it.second }, cases.map { AnimeClock(Instant.parse(it.first).toEpochMilli().toDouble(), world.zone).quarter })
    }
    /** The app stays on the page overnight: at midnight and at five the week is another one, and in between nothing is built. */
    @Test fun `the day turns while the page stays open`() = world { world ->
        fun today(shelf: AnimeShelf) = AnimeWeek.of(shelf.index, null).days.single { it.today }.day
        val shelf = world.shelf(); assertFalse(shelf.turned()); shelf.start()
        // Wednesday 9 December 2026, 20:40 in Shanghai; then 23:40, 00:40 (still the evening's broadcasts) and 05:40.
        assertEquals("2026-12-09", today(shelf)); assertFalse(shelf.turned()); world.clock.advance(3 * 3600); assertFalse(shelf.turned())
        world.clock.advance(3600); assertTrue(shelf.turned()); assertFalse(shelf.turned()); assertEquals("2026-12-10", shelf.index.clock.today); assertEquals("2026-12-09", today(shelf))
        world.clock.advance(5 * 3600); assertTrue(shelf.turned()); assertEquals("2026-12-10", today(shelf))
        shelf.stop(); world.clock.advance(86_400); assertFalse(shelf.turned())
    }
    @Test fun `a shelf that was stopped tells and reads nothing more`() = world { world ->
        val shelf = world.shelf(); shelf.stop(); shelf.start(); assertNull(shelf.state.value.index); assertTrue(world.emby.queries.isEmpty()); assertNull(world.record())
        // Stopped half way: nothing is kept of it, and whoever waited goes on.
        val half = world.shelf(); val waiting = launch { half.start() }; runCurrent(); half.stop(); waiting.join(); assertFalse(half.refresh()); assertNull(half.episodeId("s1", 1, 1))
    }
    @Test fun `leaving the page does not cut the reading short`() = world { world ->
        val shelf = world.shelf(); val page = launch(world.lane) { shelf.start() }; world.emby.failing = { page.cancel(); false }; runCurrent()
        assertTrue(page.isCancelled); assertTrue(shelf.index.complete); assertNotNull(world.record())
    }
}
