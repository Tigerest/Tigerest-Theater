package top.tigerest.tv.core.anime

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.WallChoice
import top.tigerest.tv.core.text
import java.time.Instant
import java.time.ZoneId

/**
 * The wall of a library: how the index's answers reach the page, and what is kept of the viewer's choices. The index's own
 * rules are compared with the shared script (AnimeIndexCasesTest); here an invented library of three shows is asked.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class AnimeWallTest {
    private val zone = ZoneId.of("Asia/Shanghai")
    /** Thursday 2026-12-10, noon in Shanghai. */
    private val now = 1_796_875_200_000.0

    /**
     * 「星海旅人」 airs on Wednesdays since October and is watched up to episode 8 of 10; 「白夜书店」 ended in 2024 and is watched
     * through; 「风之庭」 has two seasons and is untouched.
     */
    private fun index(works: AnimeWorks? = null, complete: Boolean = true, at: Double = now): AnimeIndex {
        val rows = AnimeRows(); val series = ArrayList<AnimeWorkRow>(); val seasons = ArrayList<AnimeSeasonRow>(); val episodes = ArrayList<AnimeEpisodeRow>()
        fun series(id: String, name: String, original: String, year: Int, premiere: String, tmdb: String) { series += rows.series(json("Id" to id, "Type" to "Series", "Name" to name, "OriginalTitle" to original, "SortName" to name, "ProductionYear" to year,
            "PremiereDate" to "${premiere}T00:00:00.0000000Z", "ProviderIds" to json("Tmdb" to tmdb), "CommunityRating" to 7.6, "DateCreated" to "${premiere}T10:00:00.0000000Z", "ImageTags" to json("Primary" to "p$id"), "UserData" to json("IsFavorite" to false, "Played" to false))) }
        fun season(id: String, of: String, number: Int, premiere: String, count: Int, watched: Int) {
            seasons += rows.season(json("Id" to id, "Type" to "Season", "SeriesId" to of, "IndexNumber" to number, "PremiereDate" to "${premiere}T00:00:00.0000000Z"))
            for (one in 1..count) { val aired = AnimeDays.add(premiere, (one - 1) * 7)
                episodes += rows.episode(json("Id" to "${id}e$one", "Type" to "Episode", "SeriesId" to of, "SeasonId" to id, "ParentIndexNumber" to number, "IndexNumber" to one, "PremiereDate" to "${aired}T00:00:00.0000000Z", "DateCreated" to "${aired}T15:00:00.0000000Z",
                    "UserData" to json("Played" to (one <= watched), "LastPlayedDate" to if (one <= watched) "${aired}T16:00:00.0000000Z" else null))) }
        }
        series("a", "星海旅人", "Hoshi no Tabibito", 2026, "2026-10-07", "1"); season("as1", "a", 1, "2026-10-07", 10, 8)
        series("b", "白夜书店", "Byakuya Shoten", 2024, "2024-01-05", "2"); season("bs1", "b", 1, "2024-01-05", 12, 12)
        series("c", "风之庭", "Kaze no Niwa", 2025, "2025-04-03", "3"); season("cs1", "c", 1, "2025-04-03", 12, 0); season("cs2", "c", 2, "2025-10-02", 12, 0)
        return AnimeIndex(AnimeLibrary.of("lib", "番剧", "tvshows", AnimeLists(series, seasons, episodes, complete = complete)), works, AnimeClock(at, zone))
    }
    /** What the backend says of 「星海旅人」. */
    private val works = AnimeWorks(tv = mapOf("1" to listOf(AnimeSeasonMatch(1, "900", 1, 12))), subjects = mapOf("900" to AnimeSubject("星の旅人", "星海旅人", listOf("Star Voyager"), "2026-10-07", 12, 8.4, 12345, 77, null, listOf("科幻", "冒险"), "漫画", listOf("晨光动画"), listOf("林一"),
        "2026-10-07T15:30:00.000Z", summary = "一艘旧船和它的三个乘客。")))
    /** Tags for all three shows. */
    private val tagged = listOf(listOf("1", "900", "科幻", "冒险"), listOf("2", "901", "日常", "冒险"), listOf("3", "902", "日常", "治愈")).let { all ->
        AnimeWorks(all.associate { it[0] to listOf(AnimeSeasonMatch(1, it[1])) }, subjects = all.associate { it[1] to AnimeSubject(nameCn = "名 ${it[1]}", tags = it.drop(2), score = 7.5) }) }

    private fun TestScope.wall(kept: WallChoice = WallChoice(), backend: AnimeBackend? = null, told: (WallChoice) -> Unit = {}, pick: (Int) -> Int = { 0 }) = AnimeWall("番剧", AnimeLibraryKind.SERIES, kept, backgroundScope, { null }, { backend }, AnimeArranger.PLAIN,
        { poster, width -> "https://emby.example/Items/${poster.itemId}/Images/Primary?tag=${poster.tag}&w=$width" }, keep = told, compute = StandardTestDispatcher(testScheduler), pick = pick)
    /** The wall after [change], when its answer is there. */
    private fun TestScope.after(wall: AnimeWall, change: AnimeWall.() -> Unit): AnimeArrangement { wall.change(); runCurrent(); return wall.arrangement.value }
    private val AnimeArrangement.ids get() = cards.map { it.id }
    private fun AnimeArrangement.card(id: String) = cards[indexOf(id)]
    private fun List<AnimeOption>.on() = filter { it.selected }.map { it.id }

    @Test fun `the wall waits for the library and then shows it`() = runTest {
        val wall = wall(); runCurrent(); assertEquals(AnimeWallLoad.Loading, wall.load.value); assertTrue(wall.arrangement.value.cards.isEmpty() && wall.arrangement.value.groups.isEmpty()); assertNull(wall.selected.value)
        var shown = after(wall) { show(index(complete = false)) }
        assertEquals(AnimeWallLoad.Ready, wall.load.value); assertEquals("3 部", shown.countText); assertEquals("正在读取集数", wall.note.value); assertSame(shown.cards[0], wall.selected.value); assertEquals(shown.groups.take(3).map { it.id }.toSet(), wall.expanded.value)
        // Who is following what is not known until every episode is read.
        assertTrue(shown.presets.none { it.id == "following" }); assertEquals("正在读取集数和观看进度…", shown.card("a").info.watched)
        shown = after(wall) { show(index()) }; assertNull(wall.note.value); assertTrue(shown.presets.any { it.id == "following" })
    }
    @Test fun `a card says what the index knows of it`() = runTest {
        val wall = wall(); val shown = after(wall) { show(index()) }; val card = shown.card("a")
        assertEquals("星海旅人", card.title); assertEquals("https://emby.example/Items/a/Images/Primary?tag=pa&w=320", wall.imageUrl(card.face.poster)); assertNull(wall.imageUrl(null))
        assertEquals(listOf("Series", true, "pa", 2026), card.item.let { listOf(it["Type"], it["IsFolder"], it.getJSONObject("ImageTags")["Primary"], it["ProductionYear"]) })
        card.face.let { assertEquals(listOf(2, true, true, "7.6", "TMDB", false, 0.8, "更新至 10"), listOf(it.unwatched, it.hasNew, it.airing, it.score, it.scoreSource, it.finished, it.progress, it.ribbon)) }
        card.columns.let { assertEquals(listOf("更新至 10", null, null, "2026-12-09", "有新集"), listOf(it.episodes, it.rank, it.studio, it.added, it.status)) }
        // Emby alone names no tags, studio or rank of a show.
        card.info.let { assertEquals(listOf("Hoshi no Tabibito", "看了 8 / 10 集 · 还有 2 集没看", "继续看 第 9 集", "7.6", "TMDB", null), listOf(it.original, it.watched, it.next, it.votes, it.votesSource, it.rank)); assertTrue(it.links.isEmpty()) }
        shown.card("b").let { assertEquals("看完", it.columns.status); assertTrue(it.face.finished); assertEquals("12 集 · 全部看完", it.info.watched); assertNull(it.info.next); assertNull(it.face.unwatched) }
        shown.card("c").let { assertEquals("没看过", it.columns.status); assertEquals("从第 1 集开始", it.info.next); assertEquals(listOf("第 1 季 · 2025 春", "第 2 季 · 2025 秋"), it.info.seasons.map { one -> one.title }); assertEquals(listOf("12 集", "12 集"), it.info.seasons.map { one -> one.note }) }
        // A card that says the same is the same to look at, whichever index it comes from.
        assertEquals(card.face, AnimeArranger(index(), AnimeArranger.PLAIN).arrange(AnimeQuery()).card("a").face)
    }
    @Test fun `filters are the index's groups and count their cards`() = runTest {
        val wall = wall(); var shown = after(wall) { show(index()) }; assertEquals(index().facets.map { it.key }, shown.groups.map { it.id })
        fun option(group: String, id: String) = shown.groups.first { it.id == group }.options.first { it.id == id }
        assertEquals(1, option("my", "my.done").count)
        shown = after(wall) { toggle("my.done") }; assertEquals(listOf("b"), shown.ids); assertEquals("1 / 3 部", shown.countText); assertEquals(listOf("看完"), shown.chosen.map { it.title }); assertTrue(option("my", "my.done").selected)
        shown = after(wall) { toggle("my.unseen") }; assertEquals(setOf("b", "c"), shown.ids.toSet())
        // The conditions follow the group's order, and one is taken back by itself.
        assertEquals(listOf("my.unseen", "my.done"), shown.chosen.map { it.id }); shown = after(wall) { remove("my.done") }; assertEquals(listOf("c"), shown.ids)
        // The score is one line at a time: a second choice takes the first one's place.
        shown = after(wall) { clearFilters() }; assertTrue(shown.groups.first { it.id == "score" }.single); after(wall) { toggle("score.8") }
        shown = after(wall) { toggle("score.7") }; assertEquals(setOf("score.7"), wall.query.value.filters); assertEquals(3, shown.cards.size)
        // A choice the index has no option for asks nothing.
        after(wall) { clearFilters() }; shown = after(wall) { toggle("my.nothing"); toggle("nothing.at.all"); toggle("") }; assertEquals(3, shown.cards.size); assertTrue(shown.chosen.isEmpty())
    }
    @Test fun `a preset is its filters and its order and lets go of both`() = runTest {
        val wall = wall(); val index = index(); var shown = after(wall) { show(index) }; assertEquals(index.presets.first { it.key == "following" }.count, shown.presets.first { it.id == "following" }.count)
        after(wall) { search("白夜") }; shown = after(wall) { assertNull(choose("following")) }
        assertEquals(AnimeQuery(setOf("my.following"), sort = "played"), wall.query.value); assertEquals(listOf("a"), shown.ids); assertEquals(listOf("following"), shown.presets.on()); assertEquals("最近观看", shown.sortTitle)
        // Another filter by hand, and it is no longer the preset.
        shown = after(wall) { toggle("my.done") }; assertEquals(emptyList<String>(), shown.presets.on()); after(wall) { toggle("my.done") }
        shown = after(wall) { choose("following") }; assertEquals(AnimeQuery(), wall.query.value); assertEquals(3, shown.cards.size)
        // Two values of one group, whatever order the group lists them in. Pressed twice at once it is as if it had not been.
        shown = after(wall) { choose("partly") }; assertEquals(setOf("my.following", "my.shelved"), wall.query.value.filters); assertEquals(listOf("partly"), shown.presets.on())
        after(wall) { choose("partly"); choose("partly"); choose("partly") }; assertEquals(AnimeQuery(), wall.query.value)
    }
    @Test fun `a search starts by match and gives the order back`() = runTest {
        val wall = wall(); var shown = after(wall) { show(index()) }; assertEquals(listOf("recent", "premiere", "score", "played", "added", "name"), shown.sorts.map { it.id }); assertEquals("评分（TMDB）", shown.sorts.first { it.id == "score" }.title)
        after(wall) { setSort("name") }; shown = after(wall) { search("  KAZE ") }
        assertEquals(listOf("c"), shown.ids); assertEquals("match", shown.sorts[0].id); assertEquals("匹配度", shown.sortTitle); assertEquals(listOf("搜索：KAZE"), shown.chosen.map { it.title })
        shown = after(wall) { remove("search") }; assertEquals("name", wall.query.value.sort); assertEquals(listOf("name"), shown.sorts.on()); assertTrue(shown.sorts.none { it.id == "match" }); assertEquals(3, shown.cards.size)
        // Nothing found: the info bar has no card, and gets one back.
        shown = after(wall) { search("没有这样的片名") }; assertTrue(shown.cards.isEmpty() && shown.sections.isEmpty()); assertNull(wall.selected.value); assertEquals("0 / 3 部", shown.countText)
        shown = after(wall) { clearFilters() }; assertSame(shown.cards[0], wall.selected.value)
        // The backend's other names find the card too.
        after(wall) { show(index(works)) }; assertEquals(listOf("a"), after(wall) { search("voyager") }.ids); assertEquals("片名、别名", wall.arrangement.value.searchHint)
        // A finder that knows pinyin takes the plain one's place; the best match comes first, and a card found by two of its titles is there once.
        val asked = ArrayList<List<AnimeTitle>>(); val by = AnimeArranger(index(works)) { titles -> asked += titles; { text -> if (text == "xh") titles.indices.reversed().filter { titles[it].name != "白夜书店" }.toIntArray() else intArrayOf() } }
        by.arrange(AnimeQuery()).let { assertEquals("片名、拼音、别名", it.searchHint); assertTrue(asked.isEmpty()) }
        assertEquals(listOf("c", "a"), by.arrange(AnimeQuery(search = "xh", sort = "match")).ids.also { by.arrange(AnimeQuery(search = "x")) }); assertEquals(listOf(5), asked.map { it.size })
    }
    @Test fun `an order runs its own way until it is turned, and is kept for the library`() = runTest {
        val told = ArrayList<WallChoice>(); val wall = wall(told = { told += it }); var shown = after(wall) { show(index()) }
        assertEquals("desc", shown.way); shown = after(wall) { setSort("name") }; assertEquals("asc", shown.way); val names = shown.ids
        shown = after(wall) { setDirection("desc") }; assertEquals("desc", shown.way); assertEquals(names.reversed(), shown.ids); assertEquals("片名", shown.sortTitle)
        // The way it runs by itself needs no word; another order begins in its own.
        after(wall) { setDirection("asc") }; assertEquals("", wall.query.value.direction); after(wall) { setDirection("desc") }; shown = after(wall) { setSort("premiere") }; assertEquals(listOf("a", "c", "b"), shown.ids); assertEquals("desc", shown.way)
        shown = after(wall) { setDirection("asc") }; assertEquals(listOf("b", "c", "a"), shown.ids); assertEquals(listOf("2024 冬 · 1 部", "2025 秋 · 1 部", "2026 秋 · 1 部"), shown.sections.map { it.title })
        after(wall) { setLayout(AnimeWallLayout.LIST) }; assertEquals(WallChoice("premiere", "asc", "list"), told.last()); val times = told.size
        // A shortcut stands in its order's own way and is not kept; pressed again it brings back what is.
        shown = after(wall) { choose("following") }; assertEquals("desc", shown.way); assertEquals(listOf("following"), shown.presets.on())
        shown = after(wall) { setDirection("asc") }; assertEquals(emptyList<String>(), shown.presets.on()); after(wall) { setSort("premiere"); setDirection("asc"); choose("following") }; shown = after(wall) { choose("following") }
        assertEquals(AnimeQuery(sort = "premiere", direction = "asc"), wall.query.value); assertEquals("asc", shown.way); assertTrue(told.size > times)
        // How well a title matches has no other way round, and the search gives order and direction back.
        val before = told.size; shown = after(wall) { search("KAZE") }; assertEquals("匹配度", shown.sortTitle); assertNull(shown.way); after(wall) { setDirection("asc") }; assertEquals("", wall.query.value.direction)
        shown = after(wall) { search("") }; assertEquals(AnimeQuery(sort = "premiere", direction = "asc"), wall.query.value); assertEquals("asc", shown.way); assertEquals(before, told.size)
        // The next wall of the library begins as this one was left; an order it does not have falls back, without the direction.
        val next = wall(told.last()); shown = after(next) { show(index()) }; assertEquals(listOf("b", "c", "a"), shown.ids); assertEquals(AnimeWallLayout.LIST, next.layout.value)
        shown = after(wall(WallChoice("rank", "desc"))) { show(index()) }; assertEquals("最近更新", shown.sortTitle); assertEquals("desc", shown.way)
    }
    @Test fun `by first broadcast the wall is in quarters`() = runTest {
        val wall = wall(); var shown = after(wall) { show(index()) }; assertEquals(listOf<String?>(null), shown.sections.map { it.title })
        shown = after(wall) { setSort("premiere") }; assertEquals(listOf("2026 秋 · 1 部", "2025 秋 · 1 部", "2024 冬 · 1 部"), shown.sections.map { it.title }); assertEquals(listOf("a", "c", "b"), shown.ids); assertEquals(listOf(0, 1, 2, -1), listOf("a", "c", "b", "x").map(shown::indexOf))
    }
    @Test fun `with the backend a card names its Bangumi entry`() = runTest {
        val wall = wall(); var shown = after(wall) { show(index(works)) }; assertEquals("新番时间表", shown.scheduleTitle); assertTrue(shown.sorts.any { it.id == "rank" }); val card = shown.card("a")
        card.info.let { assertEquals(listOf("8.4 Bangumi · 1.2 万人评分", null, "#77", "一艘旧船和它的三个乘客。"), listOf(it.votes, it.votesSource, it.rank, it.overview)); assertEquals(listOf("标签", "原作", "动画制作", "监督"), it.links.map { line -> line.title })
            assertEquals(listOf("tag.科幻", "tag.冒险"), it.links[0].links.map { one -> one.id }); assertEquals(listOf("更新至 10 · 看到 8"), it.seasons.map { one -> one.note }) }
        card.face.let { assertEquals(listOf("8.4", null, true, "更新至 10 / 12", "2026 秋 · 周三 23:30", listOf("科幻", "冒险")), listOf(it.score, it.scoreSource, it.scoreHigh, it.ribbon, it.line, it.tags)) }; assertEquals(listOf("#77", "晨光动画"), card.columns.let { listOf(it.rank, it.studio) })
        // What the info bar names is a filter.
        shown = after(wall) { toggle("tag.科幻") }; assertEquals(listOf("a"), shown.ids)
    }
    @Test fun `tags go one at a time unless several are asked for`() = runTest {
        val told = ArrayList<AnimeTagMode>(); val wall = wall(told = { told += AnimeTagMode.entries.first { mode -> mode.id == it.tags } }); var shown = after(wall) { show(index(tagged)) }
        fun tags() = shown.groups.first { it.id == "tag" }
        fun count(tag: String) = tags().options.first { it.id == "tag.$tag" }.count
        fun chosen() = wall.query.value.filters
        // One at a time by default, with the switch in place of the note.
        tags().let { assertEquals("标签", it.title); assertTrue(it.single); assertEquals(listOf("单选", "同时满足", "满足其一"), it.modes.map { one -> one.title }); assertEquals(listOf("one"), it.modes.on()) }
        shown = after(wall) { toggle("tag.冒险") }; assertEquals(setOf("a", "b"), shown.ids.toSet())
        // Another tag takes the first one's place, and a tag's number is what is left with it instead.
        shown = after(wall) { toggle("tag.日常") }; assertEquals(setOf("tag.日常"), chosen()); assertEquals(setOf("b", "c"), shown.ids.toSet()); assertEquals(listOf(2, 1), listOf(count("冒险"), count("科幻")))
        shown = after(wall) { toggle("tag.科幻") }; assertEquals(listOf("a"), shown.ids)
        // 同时满足: works that hold every tag chosen, and a further tag counts among them.
        shown = after(wall) { setTagMode(AnimeTagMode.ALL) }; assertFalse(tags().single); assertEquals(listOf("all"), tags().modes.on())
        shown = after(wall) { toggle("tag.冒险") }; assertEquals(setOf("tag.科幻", "tag.冒险"), chosen()); assertEquals(listOf("a"), shown.ids); assertEquals(listOf(0, 1), listOf(count("日常"), count("冒险")))
        // 满足其一: works that hold any of them.
        after(wall) { setTagMode(AnimeTagMode.ANY) }; shown = after(wall) { toggle("tag.治愈") }; assertEquals(setOf("a", "b", "c"), shown.ids.toSet()); assertEquals(2, count("日常"))
        // Back to one at a time: the tag chosen last stays, wherever the group lists it.
        shown = after(wall) { setTagMode(AnimeTagMode.ONE) }; assertEquals(setOf("tag.治愈"), chosen()); assertEquals(listOf("c"), shown.ids)
        after(wall) { setTagMode(AnimeTagMode.ALL); toggle("tag.冒险"); toggle("tag.治愈"); toggle("tag.日常") }; assertEquals(setOf("tag.冒险", "tag.日常"), chosen())
        after(wall) { setTagMode(AnimeTagMode.ONE) }; assertEquals(setOf("tag.日常"), chosen()); assertEquals(listOf(AnimeTagMode.ALL, AnimeTagMode.ANY, AnimeTagMode.ONE, AnimeTagMode.ALL, AnimeTagMode.ONE), told)
        // Clearing keeps the 选法; the library's next wall starts with the one it had.
        after(wall) { setTagMode(AnimeTagMode.ANY); clearFilters() }; assertEquals(AnimeQuery(tagMode = AnimeTagMode.ANY), wall.query.value)
        val next = wall(WallChoice(tags = "any")); after(next) { show(index(tagged)) }; shown = after(next) { toggle("tag.科幻"); toggle("tag.治愈") }; assertEquals(setOf("a", "c"), shown.ids.toSet()); assertEquals(listOf("any"), tags().modes.on())
    }
    @Test fun `the info bar stays on its card and a random one is picked among those shown`() = runTest {
        val asked = ArrayList<Int>(); val wall = wall(pick = { asked += it; it - 1 }); var shown = after(wall) { show(index()) }; val second = shown.cards[1]
        shown = after(wall) { select(second); setSort("name") }; assertEquals(second.id, wall.selected.value?.id); assertSame(shown.card(second.id), wall.selected.value)
        shown = after(wall) { toggle("my.unseen"); }; assertEquals("c", wall.selected.value?.id)
        shown = after(wall) { clearFilters() }; val picked = wall.choose(AnimeWall.RANDOM); assertEquals(listOf(3), asked); assertSame(shown.cards[2], picked); assertSame(picked, wall.selected.value); assertEquals(AnimeQuery(sort = "name"), wall.query.value)
        wall.toggleGroup("tag"); wall.toggleGroup("my"); assertTrue("tag" in wall.expanded.value && "my" !in wall.expanded.value); wall.setLayout(AnimeWallLayout.LIST); assertEquals(AnimeWallLayout.LIST, wall.layout.value)
    }
    @Test fun `the schedule is the week the index makes`() = runTest {
        val wall = wall(); assertEquals("更新时间表", after(wall) { show(index()) }.scheduleTitle); assertNull(wall.schedule.value)
        after(wall) { openSchedule() }; var page = wall.schedule.value!!
        assertEquals(listOf("周一", "周二", "周三", "周四", "周五", "周六", "周日"), page.days.map { it.title }); assertEquals(listOf("12/7", "12/8", "12/9", "12/10", "12/11", "12/12", "12/13"), page.days.map { it.date }); assertEquals(3, page.days.indexOfFirst { it.today })
        assertNull(page.quarter); assertEquals("片库里正在放送 1 部 · 我在追 1 部", page.summary)
        val entry = page.days[2].entries.single(); assertEquals(listOf("星海旅人", "a.1", true, "第 10 集", AnimeScheduleKind.NEW, "已入库 · 还有 2 集没看", null), listOf(entry.title, entry.id, entry.following, entry.episode, entry.kind, entry.state, entry.time)); assertEquals("a", entry.card!!.item.text("Id"))
        // Nothing airs today: the info bar is about the first show of the week.
        assertSame(entry, wall.scheduleSelected.value)
        // A newer library is a newer table while the table is open; the quarter's list has not been asked for, so it is still the library's own.
        after(wall) { show(index(works)) }; page = wall.schedule.value!!; assertEquals("片库里正在放送 1 部 · 我在追 1 部", page.summary); assertEquals(entry.id, wall.scheduleSelected.value?.id)
        after(wall) { closeSchedule(); show(index()) }; assertNull(wall.schedule.value)
        // A film library has none.
        val films = AnimeWall("电影", AnimeLibraryKind.MOVIES, WallChoice(), backgroundScope, { null }, { null }, AnimeArranger.PLAIN, { _, _ -> null }, compute = StandardTestDispatcher(testScheduler))
        val index = AnimeIndex(AnimeLibrary.of("m", "电影", "movies", AnimeLists(movies = listOf(AnimeRows().movie(json("Id" to "f", "Name" to "风之城", "RunTimeTicks" to 60_000_000_000, "ProductionYear" to 2020, "Genres" to listOf("动画"), "UserData" to json("Played" to false)))))), null, AnimeClock(now, zone))
        val shown = after(films) { show(index); openSchedule() }; assertNull(films.schedule.value); assertNull(shown.scheduleTitle); assertEquals(listOf("unseen", "added", "random"), shown.presets.map { it.id })
        shown.cards[0].let { assertEquals(listOf("100 分", "没看", "还没看", "2020 · 100 分钟"), listOf(it.columns.episodes, it.columns.status, it.info.watched, it.face.line)); assertEquals(listOf("类型"), it.info.links.map { line -> line.title }); assertEquals("Movie", it.item.text("Type")) }
    }
    /** The table stays open over the last night of the quarter: at five the new quarter's list is asked for, and the old one is gone. */
    @Test fun `the table of the new quarter is asked for when the day turns`() = runTest {
        val clock = TestClock("2026-12-31T14:00:00Z"); val asked = ArrayList<String>()
        val item = """{"subject":"%s","nameCn":"%s","broadcast":{"start":"2026-10-07T%s:00Z"},"episodes":[{"sort":13,"airdate":"2026-12-30"},{"sort":14,"airdate":"2027-01-06"}],"image":"/community/v1/anime/images/%s"}"""
        val details = FakeDetails(clock) { path, _ -> val quarter = path.substringAfter('='); asked += quarter; JSONObject("""{"quarter":"$quarter","items":[${item.format("900", "星海旅人", "15:30", "900")},${item.format("77", "不在片库", "17:30", "77")}]}""") }
        val backend = AnimeBackend(details, null, { clock.ms }, StandardTestDispatcher(testScheduler)); val wall = wall(backend = backend)
        fun show(time: String) { after(wall) { show(index(works, at = Instant.parse(time).toEpochMilli().toDouble())) } }
        fun today() = wall.schedule.value!!.days.single { it.today }.date
        show("2026-12-31T14:00:00Z"); after(wall) { openSchedule() }; assertEquals(listOf("2026-10"), asked); assertEquals("2026 秋", wall.schedule.value!!.quarter); assertEquals("12/31", today()); assertEquals("这一季在播 2 部 · 片库里有 1 部 · 我在追 1 部", wall.schedule.value!!.summary)
        // 展示全部当季新番: a show the library does not hold has the backend's name and cover, and nothing to open.
        assertEquals(1, wall.schedule.value!!.entries.size); after(wall) { setScheduleEverything(true) }; val other = wall.schedule.value!!.entries.first { it.card == null }
        assertEquals(listOf("subject.77", "不在片库", "25:30", "次日 01:30", "第 13 集", AnimeScheduleKind.ABSENT, "片库里没有", "/community/v1/anime/images/77"), listOf(other.id, other.title, other.time, other.timeNote, other.episode, other.kind, other.state, other.poster?.cover))
        after(wall) { selectSchedule(other); setScheduleFollowing(true) }; assertEquals(listOf("a.1"), wall.schedule.value!!.entries.map { it.id }); assertEquals("a.1", wall.scheduleSelected.value?.id); after(wall) { setScheduleFollowing(false); setScheduleEverything(false) }
        // 00:30: the evening goes on. 05:00: another day, another quarter.
        show("2026-12-31T16:30:00Z"); assertEquals(listOf("2026-10"), asked); assertEquals("12/31", today())
        show("2026-12-31T21:00:00Z"); assertEquals("1/1", today()); assertEquals(listOf("2026-10", "2027-01"), asked); assertEquals("2027 冬", wall.schedule.value!!.quarter)
    }
    @Test fun `a library that cannot be read gives the page back, and a failed look for news leaves the wall`() = runTest {
        val wall = wall(); after(wall) { show(null, "服务器没有回答") }; assertEquals(AnimeWallLoad.Failed("服务器没有回答"), wall.load.value)
        val kept = wall(); after(kept) { show(index()) }; after(kept) { show(null, "服务器没有回答") }; assertEquals(AnimeWallLoad.Ready, kept.load.value); assertEquals(3, kept.arrangement.value.cards.size)
    }

    @Test fun `a server that does not answer is left to the page, and asked by nobody else`() = runTest {
        val world = TestWorld(this); val shelf = world.shelf(); world.emby.gone = true
        val wall = AnimeWall("番剧", AnimeLibraryKind.SERIES, WallChoice(), backgroundScope, { shelf }, { null }, AnimeArranger.PLAIN, { _, _ -> null }, compute = world.lane)
        shelf.start(); runCurrent(); assertEquals(AnimeWallLoad.Failed("连不上服务器", unanswered = true), wall.load.value); val missed = world.emby.missed
        advanceTimeBy(600_000); runCurrent(); assertEquals(missed, world.emby.missed)
        world.emby.gone = false; wall.retry(); runCurrent(); assertEquals(AnimeWallLoad.Ready, wall.load.value); world.root.deleteRecursively()
    }

    /** The page over a real shelf, and an invented server. */
    @Test fun `the wall follows the shelf, and what is watched here is looked for`() = runTest {
        val world = TestWorld(this); val watched = MutableSharedFlow<Unit>(extraBufferCapacity = 4); var shelf = world.shelf(); world.emby.failing = { true }
        val wall = AnimeWall("番剧", AnimeLibraryKind.SERIES, WallChoice(), backgroundScope, { shelf }, { null }, AnimeArranger.PLAIN, { _, _ -> null }, watched, compute = world.lane)
        shelf.start(); runCurrent(); assertEquals(AnimeWallLoad.Failed("连不上服务器"), wall.load.value)
        world.emby.failing = { false }; wall.retry(); assertEquals(AnimeWallLoad.Loading, wall.load.value); runCurrent(); assertEquals(AnimeWallLoad.Ready, wall.load.value)
        fun card() = wall.arrangement.value.card("s1")
        assertEquals("继续看 第 8 集", card().info.next)
        assertEquals(mapOf("Id" to "e1-8", "Type" to "Episode", "SeriesId" to "s1", "SeriesName" to "星海旅团", "ParentIndexNumber" to 1, "IndexNumber" to 8), wall.nextItem(card())!!.let { item -> item.keys().asSequence().associateWith { item[it] } })
        // Watched here, right after the last look: it shows without waiting for the next one.
        world.clock.advance(2); world.emby.watch("e1-8"); watched.emit(Unit); advanceTimeBy(1_600); runCurrent(); assertEquals("继续看 第 9 集", card().info.next)
        // Watched elsewhere: it shows when the page is seen again.
        world.clock.advance(60); world.emby.watch("e1-9"); wall.revisit(); runCurrent(); assertEquals("9 集 · 全部看完", card().info.watched); assertNull(wall.nextItem(card()))
        // The shelf was given up for another library's; the page goes on with a new one.
        shelf.stop(); shelf = world.shelf(); backgroundScope.launch { shelf.start() }; world.emby.episode("e1-10", "s1", "a1", 10, "2026-12-09"); wall.revisit(); runCurrent(); assertEquals("看了 9 / 10 集 · 还有 1 集没看", card().info.watched); assertNotNull(wall.nextItem(card()))
        world.root.deleteRecursively()
    }
}
