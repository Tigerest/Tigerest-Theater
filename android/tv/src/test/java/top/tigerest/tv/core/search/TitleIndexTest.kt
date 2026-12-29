package top.tigerest.tv.core.search

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.tv.core.fixture
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.text
import top.tigerest.tv.core.texts
import java.io.File

/** The tables the other clients load, read from the repository's own copy. */
internal val tables by lazy { SearchTables.of(File("../../native/librarySearchData.js").readText()) }
internal fun work(id: String, type: String, name: String, original: String = "") = TitleIndex.Item(id, type, name, original)
internal val works = listOf(
    work("1", "Series", "进击的巨人", "進撃の巨人"), work("2", "Movie", "进击的巨人 剧场版 前篇", "劇場版 進撃の巨人 前編"), work("3", "Movie", "长安三万里"), work("4", "Series", "長安十二時辰"),
    work("5", "Series", "乾隆王朝"), work("6", "Series", "芸汐传"), work("7", "Movie", "重庆森林", "重慶森林"), work("8", "Series", "Re:从零开始的异世界生活", "Re:ゼロから始める異世界生活"),
    work("9", "Movie", "巨人"), work("10", "Movie", "绿皮书", "Green Book"), work("11", "Series", "航海王", "ONE PIECE"), work("12", "Movie", "The Dark Knight"),
    work("13", "Movie", "女神异闻录3 剧场版", "PERSONA3 THE MOVIE"), work("14", "BoxSet", "巨人收藏集"), work("15", "Movie", "Pokémon: The First Movie"), work("16", "Movie", "Ａ計劃", "Project A"),
    work("17", "Series", "反叛的鲁路修", "コードギアス 反逆のルルーシュ"),
)
internal fun ids(index: TitleIndex, term: String, types: List<String>? = null, limit: Int = 200) = index.match(term, types, limit).positions.map { index.ids[it] }

/** The first tests are those of tests/test_library_search.js and LibrarySearchTests.swift: every client finds the same titles in the same order. */
class TitleIndexTest {
    private val index = TitleIndex.of(works, tables)
    private fun found(term: String, types: List<String>? = null, limit: Int = 200) = ids(index, term, types, limit).map { id -> works.first { it.id == id }.name }
    private fun expect(vararg cases: Pair<String, List<String>>) = cases.forEach { (term, names) -> assertEquals(term, names, found(term)) }
    private fun movies(vararg titles: Pair<String, String>) = TitleIndex.of(titles.map { (id, name) -> work(id, "Movie", name) }, tables)
    private val giants = listOf("进击的巨人", "进击的巨人 剧场版 前篇"); private val changan = listOf("长安三万里", "長安十二時辰")

    @Test fun `the tables read traditional and Japanese characters as simplified ones with every reading`() {
        for ((from, to) in listOf('進' to '进', '撃' to '击', '擊' to '击', '長' to '长', '乾' to '干', '芸' to '艺', '気' to '气', '竜' to '龙', '戦' to '战')) assertEquals(to, tables.variant(from))
        assertNull(tables.variant('进'))
        assertEquals(listOf("chang", "zhang"), tables.readings('长')); assertEquals(listOf("chong", "zhong"), tables.readings('重')); assertEquals(listOf("le", "yue"), tables.readings('乐'))
        // ü is typed as v, and as u after l and n.
        assertEquals(listOf("nu", "nv"), tables.readings('女'))
        // A character keeps the readings of the forms it stands for.
        assertTrue(tables.readings('干').containsAll(listOf("qian", "gan"))); assertTrue(tables.readings('艺').containsAll(listOf("yun", "yi")))
        assertEquals(listOf("ling"), tables.readings('〇'))
        assertEquals("a folded character has no entry of its own", emptyList<String>(), tables.readings('長'))
    }
    @Test fun `titles and searches are compared without case width accents punctuation or script variant`() {
        for ((text, folded) in listOf("進撃の巨人" to "进击の巨人", "Re:ゼロから始める異世界生活" to "reゼロから始める异世界生活", "２００１太空漫游" to "2001太空漫游", "Pokémon: The First Movie" to "pokemonthefirstmovie",
            "Ａ計劃" to "a计划", "你的名字。" to "你的名字", "  Dark—Knight!  " to "darkknight", "【推しの子】" to "推しの子", null to "", "…！？" to "")) assertEquals(folded, tables.fold(text))
    }
    @Test fun `a search matches anywhere in a title across scripts by pinyin and by initials`() {
        // Emby finds none of the first three.
        expect("巨人" to listOf("巨人", "巨人收藏集") + giants, "十二" to listOf("長安十二時辰"), "零开始" to listOf("Re:从零开始的异世界生活"), "長安" to changan, "长安" to changan, "進擊" to giants, "a计划" to listOf("Ａ計劃"), "pokemon" to listOf("Pokémon: The First Movie"),
            // Pinyin: whole syllables, initials, a mix, and a last syllable still being typed.
            "jinji" to giants, "jjdjr" to giants, "jinjdejr" to giants, "jinjidejur" to giants, "hhw" to listOf("航海王"),
            // Either reading of a character with several.
            "changan" to changan, "zhangan" to changan, "chongqing" to listOf("重庆森林"), "zhongqing" to listOf("重庆森林"), "lvpishu" to listOf("绿皮书"), "lupishu" to listOf("绿皮书"), "nvshen" to listOf("女神异闻录3 剧场版"),
            // 乾 and 芸 are read as 干 and 艺, which keep their readings.
            "qianlong" to listOf("乾隆王朝"), "乾隆" to listOf("乾隆王朝"), "yunxi" to listOf("芸汐传"),
            // zh, ch and sh count as initials too.
            "sheshch" to listOf("長安十二時辰"), "caseshch" to listOf("長安十二時辰"),
            // Letters and digits in a title are typed as they are, among the pinyin; the original title is searched as well.
            "recongling" to listOf("Re:从零开始的异世界生活"), "ywl3jcb" to listOf("女神异闻录3 剧场版"), "piece" to listOf("航海王"), "greenbook" to listOf("绿皮书"), "劇場版" to listOf("进击的巨人 剧场版 前篇", "女神异闻录3 剧场版"),
            // Words may be apart and in any order.
            "knight dark" to listOf("The Dark Knight"), "巨人  剧场" to giants.drop(1), "jinji qianpian" to giants.drop(1),
            // A letter alone is a syllable still being typed, not a word: the search is read as one. A digit alone is a word.
            "j j d j r" to giants, "jin ji de ju ren" to giants, "jin j d ju r" to giants, "h h w" to listOf("航海王"), "d k" to emptyList(), "剧场版 3" to listOf("女神异闻录3 剧场版"))
        // A match never runs from one title into the next, or from a title into its original title. Nothing matches nothing.
        for (term in listOf("巨人进击", "里长安", "王one", "hhwo", "q", "   ", "。")) assertEquals(term, emptyList<String>(), found(term))
        assertEquals(0, index.match(null).positions.size)
    }
    @Test fun `a search typed in Chinese also finds titles that only sound the same`() {
        val lelouch = listOf("反叛的鲁路修")
        expect("鲁鲁修" to lelouch, "卢录秀" to lelouch, "反判的鲁路修" to lelouch, "近击" to giants, "长按" to changan, "行海王" to listOf("航海王"), "re从领开始" to listOf("Re:从零开始的异世界生活"), "异闻路3" to listOf("女神异闻录3 剧场版"),
            // A different syllable is a different title; one character alone is matched as written only; never from one title into the next.
            "鲁路西" to emptyList(), "鲁路羞" to lelouch, "陆" to emptyList(), "修巨" to emptyList(), "鲁鲁修 反判" to lelouch)
        // The characters as typed come first, then the fewest that differ.
        assertEquals(listOf("d", "c", "b", "a"), ids(movies("a" to "事件", "b" to "时件", "c" to "时间旅行", "d" to "时间", "e" to "失联"), "时间"))
    }
    @Test fun `results are ranked by how and where they match and can be limited to item types`() {
        val mixed = movies("a" to "居人", "b" to "Juren", "c" to "机日")
        assertEquals(listOf("b", "a"), ids(mixed, "juren")); assertEquals(listOf("a", "c"), ids(mixed, "jr"))
        // Whole syllables before a syllable still being typed, and that before initials.
        val typing = movies("a" to "云霄", "b" to "芸汐传奇故事", "c" to "云溪", "d" to "月下")
        assertEquals(listOf("c", "b", "a"), ids(typing, "yunxi")); assertEquals(listOf("a", "c", "d", "b"), ids(typing, "yx"))
        // A title before an original title.
        assertEquals(listOf("b", "a"), ids(TitleIndex.of(listOf(work("a", "Movie", "甲", "森林"), work("b", "Movie", "森林")), tables), "森林"))
        assertEquals(listOf("巨人", "进击的巨人 剧场版 前篇"), found("巨人", listOf("Movie"))); assertEquals(listOf("巨人收藏集", "进击的巨人"), found("巨人", listOf("BoxSet", "Series")))
        assertEquals(emptyList<String>(), found("巨人", listOf("Episode"))); assertEquals(listOf("巨人", "巨人收藏集"), found("巨人", limit = 2))
        assertEquals("Series", index.typeName(index.match("hhw").positions[0]))
    }
    @Test fun `the list takes added renamed and removed titles without being read again`() {
        val next = index.merged(listOf(work("9", "Movie", "小人物"), work("20", "Series", "三体", "Three-Body")))
        assertEquals(works.size + 1, next.size); assertEquals(listOf("14", "1", "2"), ids(next, "巨人")); assertEquals(listOf("9"), ids(next, "xiaorenwu")); assertEquals(listOf("20"), ids(next, "threebody"))
        assertEquals(index.titles, index.merged(emptyList()).titles)
        val fewer = next.without(setOf("1", "20"))
        assertEquals(works.size - 1, fewer.size); assertEquals(listOf("14", "2"), ids(fewer, "巨人")); assertEquals(emptyList<String>(), ids(fewer, "santi")); assertSame(fewer, fewer.without(setOf("none")))
        // A stored list whose parts disagree is refused, not searched.
        assertThrows(IllegalArgumentException::class.java) { TitleIndex.of(listOf("1", "2"), "11", "one\u0000", tables) }
        assertThrows(IllegalArgumentException::class.java) { TitleIndex.of(listOf("1"), "1", "one\u0000two\u0000", tables) }
        // What is stored reads back as the same list.
        val stored = TitleIndex.of(next.ids.toList(), next.typeCodes, next.titles, tables)
        assertEquals(listOf("14", "1", "2"), ids(stored, "巨人")); assertEquals("Series", stored.typeName(stored.match("santi").positions[0]))
    }

    /** LIBRARY_SEARCH_CASES names a larger file of the same kind for a one-off comparison. */
    private val cases = JSONObject(System.getenv("LIBRARY_SEARCH_CASES")?.let { File(it).readText() } ?: fixture("library-search-cases.json"))
    private fun titles(value: JSONObject) = value.getJSONArray("titles").let { rows -> (0 until rows.length()).map { rows.getJSONArray(it) }.map { work(it.getString(0), it.getString(1), it.getString(2), it.getString(3)) } }
    /** What native/librarySearch.js answers for a made-up library, written by apple/tools/library_search_cases.cjs. */
    @Test fun `every search of the shared cases gives what the script gives`() {
        assertEquals("made with other tables: run apple/tools/library_search_cases.cjs again", cases.text("tables"), tables.version)
        val folds = cases.getJSONArray("folds"); for (at in 0 until folds.length()) folds.getJSONArray(at).let { assertEquals("fold ${it.getString(0)}", it.getString(1), tables.fold(it.getString(0))) }
        val list = TitleIndex.of(titles(cases), tables); val searches = cases.objects("cases")
        assertTrue(searches.size >= 300 && searches.count { it.texts("ids").isNotEmpty() } >= 200)
        for (one in searches) {
            val match = list.match(one.text("term"), (one.opt("types") as? JSONArray)?.texts(), one.getInt("limit"))
            assertEquals("${one.text("term")} ${one.opt("types")}", one.texts("ids") to one.getInt("typed"), match.positions.map { list.ids[it] } to match.typed)
        }
    }

    /** A box with 1 GB gives an app some 128 MB: the list of a large library has to be a small part of it, and a search done between two letters. */
    @Test fun `ten thousand titles stay small and are searched quickly`() {
        fun used(): Long { val runtime = Runtime.getRuntime(); repeat(4) { System.gc(); Thread.sleep(40) }; return runtime.totalMemory() - runtime.freeMemory() }
        tables.fold("巨人"); val names = titles(cases); val size = 10_000
        val before = used(); val began = System.nanoTime()
        val build = TitleIndex.Builder(tables); for (at in 0 until size) names[at % names.size].let { build.add(it.copy(id = "${100_000 + at}", name = it.name + names[(at * 7 + at / names.size) % names.size].name)) }
        val large = build.index(); val building = (System.nanoTime() - began) / 1e6; val kept = (used() - before) / 1024
        assertEquals(size, large.size)
        val times = listOf("巨人", "juren", "jjdjr", "鲁鲁修", "进击 巨人", "changansanwanli", "de", "没有这部作品的名字").map { term -> large.match(term); val start = System.nanoTime(); repeat(5) { large.match(term) }; term to (System.nanoTime() - start) / 5e6 }
        val stored = large.titles.toByteArray().size + large.ids.sumOf { it.length + 1 } + size
        println("10,000 titles: built in %.0f ms, %d KB in memory, %d KB on the disk; a search takes %s".format(building, kept, stored / 1024, times.joinToString { "%s %.1f ms".format(it.first, it.second) }))
        assertTrue("$kept KB in memory", kept < 3 * 1024); assertTrue("$stored bytes stored", stored < 1_500_000)
        // The slowest boxes take some fifteen times as long as this computer.
        for ((term, time) in times) assertTrue("$term took $time ms", time < 60)
    }
}
