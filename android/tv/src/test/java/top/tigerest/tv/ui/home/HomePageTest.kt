package top.tigerest.tv.ui.home

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.*

class HomePageTest {
    private fun data(played: Boolean, seconds: Int = 0) = JSONObject().put("Played", played).put("PlaybackPositionTicks", seconds * 10_000_000L)
    private fun episode(number: Int, played: Boolean = false, seconds: Int = 0) = JSONObject("""{"Id":"e$number","Type":"Episode","Name":"潮声","ParentIndexNumber":1,"IndexNumber":$number,"RunTimeTicks":14400000000,"SeriesId":"s"}""").put("UserData", data(played, seconds))
    private fun series(played: Boolean = false) = JSONObject("""{"Id":"s","Type":"Series","Name":"星尘邮差","ProductionYear":2025,"CommunityRating":6.72,"Genres":["科幻","悬疑","冒险","日常"]}""").put("UserData", data(played))
    private fun film(played: Boolean = false, seconds: Int = 0) = JSONObject("""{"Id":"f","Type":"Movie","Name":"潮汐档案","ProductionYear":2023,"RunTimeTicks":60000000000}""").put("UserData", data(played, seconds))
    private val library = JSONObject("""{"Id":"lib","Name":"番剧"}""")

    @Test fun `a work under way says how far it is, and offers to go on`() {
        val card = HomeCard(series(), addedAt = "2026-12-01T00:00:00Z", resumeItem = episode(5, seconds = 65), latestEpisode = episode(6), watchState = WatchState(true, 4, 13))
        assertEquals("2025 · 评分 6.7 · 科幻 / 悬疑 / 冒险 · 观看进度：4/13", HomeText.facts(card))
        assertTrue(HomeText.news(card).startsWith("看到 S01E05 ") && HomeText.news(card).contains("1:05 / 24:00")); assertFalse(HomeText.news(card).contains("入库"))
        assertEquals(true, HomeText.note(card).second); assertEquals("看到 S01E05", HomeText.note(card).first)
        assertEquals("继续观看 S01E05" to "e5", HomeText.play(card)!!.let { it.first to it.second.itemId }); assertEquals(65f / 1440, HomeText.part(card)!!, .0001f)
        val paused = film(seconds = 1500).let { HomeCard(it, resumeItem = it) }
        assertEquals("看到 25%" to true, HomeText.note(paused)); assertEquals("继续观看", HomeText.play(paused)!!.first)
    }
    @Test fun `a new episode is named, a work never watched only has its year`() {
        val new = HomeCard(series(), addedAt = "2026-12-01T00:00:00Z", newEpisode = episode(6), latestEpisode = episode(6))
        assertEquals("新集 S01E06" to true, HomeText.note(new)); assertEquals("看新一集 S01E06", HomeText.play(new)!!.first)
        assertTrue(HomeText.news(new).startsWith("新一集未看 S01E06")); assertTrue(HomeText.news(new).endsWith("入库 2026-12-01"))
        assertNull(HomeText.play(HomeCard(film()))); assertNull(HomeText.part(HomeCard(film()))); assertEquals("2023" to false, HomeText.note(HomeCard(film())))
        // The badge says none and all already.
        for ((played, words) in listOf(0 to "2025", 4 to "看过 4/13", 13 to "2025")) assertEquals(words, HomeText.note(HomeCard(series(), watchState = WatchState(true, played, 13))).first)
        assertEquals("", HomeText.facts(HomeCard(JSONObject("""{"Id":"x","CommunityRating":0}"""))))
    }
    @Test fun `where the row comes from`() {
        assertEquals("番剧 / 继续观看", HomeText.place(library, HomeOrder.RESUME)); assertEquals("继续观看", HomeText.place(HomeSummary.CONTINUE.library, HomeOrder.RESUME))
        assertEquals("继续观看 / 评分", HomeText.place(HomeSummary.CONTINUE.library, HomeOrder.RATING)); assertEquals("收藏 / 继续观看", HomeText.place(HomeSummary.FAVORITES.library, HomeOrder.RESUME))
        assertEquals("03 / 24", HomeText.counter(2, 24))
        assertEquals(3, (HomeSummary.entries.map { it.library } + library).map(HomeText::empty).toSet().size)
    }

    @Test fun `an episode watched elsewhere changes its series' card`() {
        val card = HomeCard(series(), resumeItem = episode(5, seconds = 65), latestEpisode = episode(6), newEpisode = episode(6), watchState = WatchState(true, 4, 13))
        val further = card.following(UserDataChange("e5", data(false, 300), listOf("s")))
        assertEquals(300f / 1440, HomeText.part(further)!!, .0001f); assertEquals(4, further.watchState.played)
        val done = card.following(UserDataChange("e5", data(true), listOf("s")))
        assertNull(done.resumeItem); assertNull("counted again", done.watchState.total); assertEquals("e6", done.newEpisode?.itemId)
        val started = card.copy(resumeItem = null).following(UserDataChange("e6", data(false, 60), listOf("s")))
        assertEquals("e6", started.resumeItem?.itemId); assertNull(started.newEpisode)
        // An episode the card does not name: only the counts are stale.
        val other = card.following(UserDataChange("e2", data(true), listOf("season", "s")))
        assertEquals("e5", other.resumeItem?.itemId); assertNull(other.watchState.played)
        assertSame(card, card.following(UserDataChange("e9", data(true), listOf("another"))))
    }
    @Test fun `a whole work marked elsewhere`() {
        val card = HomeCard(series(), resumeItem = episode(5, seconds = 65), newEpisode = episode(6), watchState = WatchState(true, 4, 13))
        val done = card.following(UserDataChange("s", data(true)))
        assertNull(done.resumeItem); assertNull(done.newEpisode); assertEquals(WatchState(false, 13, 13), done.watchState); assertTrue(done.item.played)
        assertEquals(WatchState(true, 0, 13), done.following(UserDataChange("s", data(false))).watchState)
        val liked = card.following(UserDataChange("s", data(false).put("IsFavorite", true)))
        assertEquals("e5", liked.resumeItem?.itemId); assertEquals(card.watchState, liked.watchState)
        val paused = HomeCard(film()).following(UserDataChange("f", data(false, 600)))
        assertEquals(.1f, HomeText.part(paused)!!, .0001f); assertNull(paused.following(UserDataChange("f", data(true))).resumeItem)
    }
    @Test fun `counts stay with a card that says the same`() {
        val old = listOf(HomeCard(series(), latestEpisode = episode(6), watchState = WatchState(true, 4, 13)))
        assertEquals(13, listOf(HomeCard(series(), latestEpisode = episode(6))).keepingCounts(old)[0].watchState.total)
        assertNull(listOf(HomeCard(series(), latestEpisode = episode(7))).keepingCounts(old)[0].watchState.total)
        assertNull(listOf(HomeCard(series(played = true), latestEpisode = episode(6))).keepingCounts(old)[0].watchState.total)
    }

    @Test fun `banners keep their subject in a crop`() {
        assertEquals(.92f, HomeArt.focus("favorites"), 0f); for (name in listOf("anime", "movies", "series")) assertEquals(.73f, HomeArt.focus(name), 0f)
        // A 3:1 picture in a 300×200 card: the subject at 73 % across lands at 73 % of the card.
        val wide = HomeArt.fill(1500f, 500f, 300f, 200f, .73f)
        assertEquals(600f, wide.width, .001f); assertEquals(200f, wide.height, .001f); assertEquals(-219f, wide.x, .001f); assertEquals(0f, wide.y, .001f)
        assertEquals(300 * .73f, wide.x + wide.width * .73f, .001f)
        val narrow = HomeArt.fill(1500f, 500f, 150f, 120f, .92f)
        assertTrue(narrow.x + narrow.width * .92f in 0f..150f)
        assertEquals(HomeArt.Frame(0f, -150f, 100f, 400f), HomeArt.fill(100f, 400f, 100f, 100f, .73f)); assertEquals(HomeArt.Frame(0f, 0f, 10f, 10f), HomeArt.fill(0f, 0f, 10f, 10f, .5f))
    }
}
