package top.tigerest.tv.core.anime

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.objects
import java.time.ZoneId

/**
 * What the wall costs for a library as large as they get: 3,000 series with 40,000 episodes, on a television with 1 GB.
 * The numbers are printed; the bounds are far above them and only catch a change of kind (a card made for every work, a text
 * kept for every episode). A Cortex-A53 takes some ten to twenty times as long as this PC.
 */
class AnimeSizeTest {
    private val series = 3000; private val episodes = 40_000
    // The test's own class path is Android's, which has no java.lang.management.
    private val threads = Class.forName("java.lang.management.ManagementFactory").getMethod("getThreadMXBean").invoke(null)
    private val allocated = Class.forName("com.sun.management.ThreadMXBean").getMethod("getThreadAllocatedBytes", Long::class.javaPrimitiveType)
    @Suppress("DEPRECATION") private fun bytes() = allocated.invoke(threads, Thread.currentThread().id) as Long
    private fun used(): Long { repeat(3) { System.gc(); Thread.sleep(30) }; return Runtime.getRuntime().run { totalMemory() - freeMemory() } }
    private var spent = 0L
    private fun <T> measured(name: String, times: Int = 5, work: () -> T): T {
        var result = work(); var best = Long.MAX_VALUE; var size = 0L
        repeat(times) { val bytes = bytes(); val start = System.nanoTime(); result = work(); best = minOf(best, System.nanoTime() - start); size = bytes() - bytes }
        println("anime wall, %d series, %d episodes: %-34s %7.1f ms, %7.2f MB allocated".format(series, episodes, name, best / 1e6, size / 1048576.0)); spent = size; return result
    }

    private val tags = listOf("奇幻", "战斗", "日常", "治愈", "科幻", "悬疑", "恋爱", "校园", "音乐", "运动", "历史", "美食", "机战", "百合", "搞笑", "励志")
    private fun day(at: Int, week: Int) = AnimeDays.add("2006-01-05", (at * 7) % 7600 + week * 7)
    /** The pages the server answers with, as texts: ids and tags as long as Emby's own. */
    private fun pages(): Triple<List<String>, List<String>, List<String>> {
        fun page(rows: List<String>) = rows.chunked(AnimeLibraryReader.PAGE).map { "{\"Items\":[${it.joinToString(",")}]}" }
        val shows = (0 until series).map { n -> """{"Name":"番剧之名 $n","OriginalTitle":"アニメの題名 $n","ServerId":"0123456789abcdef0123456789abcdef","Id":"${100_000 + n}","DateCreated":"${day(n, 0)}T10:00:00.0000000Z","SortName":"番剧之名 $n","PremiereDate":"${day(n, 0)}T00:00:00.0000000Z",
            "CommunityRating":7.${n % 10},"ProductionYear":${day(n, 0).take(4)},"ProviderIds":{"Tmdb":"${9000 + n}","Imdb":"tt$n"},"IsFolder":true,"Type":"Series","UserData":{"UnplayedItemCount":3,"PlaybackPositionTicks":0,"IsFavorite":${n % 50 == 0},"Played":false},"ImageTags":{"Primary":"00112233445566778899aabbccdd${1000 + n}"},"BackdropImageTags":["ffeeddccbbaa99887766554433${1000 + n}"]}""" }
        val seasons = (0 until series).map { n -> """{"Name":"季 1","ServerId":"0123456789abcdef0123456789abcdef","Id":"${200_000 + n}","PremiereDate":"${day(n, 0)}T00:00:00.0000000Z","IndexNumber":1,"IsFolder":true,"Type":"Season","SeriesName":"番剧之名 $n","SeriesId":"${100_000 + n}","ImageTags":{"Primary":"99112233445566778899aabbccdd${1000 + n}"}}""" }
        val all = (0 until episodes).map { e -> val n = e % series; val number = e / series + 1; val seen = n % 3 == 0 && number < 9
            """{"Name":"第 $number 集","ServerId":"0123456789abcdef0123456789abcdef","Id":"${300_000 + e}","DateCreated":"${day(n, number - 1)}T15:00:00.0000000Z","PremiereDate":"${day(n, number - 1)}T00:00:00.0000000Z","RunTimeTicks":14400000000,"IndexNumber":$number,"ParentIndexNumber":1,"IsFolder":false,"Type":"Episode",
            "UserData":{"PlaybackPositionTicks":0,"PlayCount":1,"IsFavorite":false,"Played":$seen${if (seen) ",\"LastPlayedDate\":\"${day(n, number)}T16:0${e % 10}:00.0000000Z\"" else ""}},"SeriesName":"番剧之名 $n","SeriesId":"${100_000 + n}","SeasonId":"${200_000 + n}","SeasonName":"季 1","MediaType":"Video"}""" }
        return Triple(page(shows), page(seasons), page(all))
    }
    private fun works() = AnimeWorks((0 until series).filter { it % 10 != 0 }.associate { n -> "${9000 + n}" to listOf(AnimeSeasonMatch(1, "$n", 1, 12, day(n, 0), day(n, 11), "medium")) }, subjects = (0 until series).associate { n ->
        "$n" to AnimeSubject("アニメの題名 $n", "番剧之名 $n", listOf("别名 $n", "Alias $n"), day(n, 0), 12, 6 + n % 30 / 10.0, 200 + n, n + 1, n * 3, (0 until 6).map { tags[(n + it * it) % tags.size] }, "漫画", listOf("工房 ${n % 160}"), listOf("监督 ${n % 700}"), "${day(n, 0)}T15:30:00Z", day(n, 11), "简介。".repeat(60)) })

    @Test fun `a library of forty thousand episodes`() {
        val (shows, seasons, all) = pages(); val works = works(); val before = used()
        fun <T> each(pages: List<String>, of: (JSONObject) -> T) = pages.flatMap { page -> JSONObject(page).objects("Items").map(of) }
        fun read() = AnimeRows().let { AnimeLists(each(shows, it::series), each(seasons, it::season), each(all, it::episode)) }
        val lists = measured("pages parsed and read into rows", 2, ::read); val rows = used() - before
        val clock = AnimeClock(1_796_820_000_000.0, ZoneId.of("Asia/Shanghai"))
        val library = measured("library assembled") { AnimeLibrary.of("lib", "番剧", "tvshows", lists) }; assertEquals(series, library.series.size); assertEquals(episodes, library.series.sumOf { show -> show.seasons.sumOf { it.episodes.size } })
        measured("index built, Emby alone") { AnimeIndex(library, null, clock) }
        val index = measured("index built, with the backend") { AnimeIndex(library, works, clock) }; assertTrue(index.enriched); assertTrue("${spent shr 20} MB to build the index", spent < 80 shl 20)
        val held = used() - before
        val arranger = AnimeArranger(index, AnimeArranger.PLAIN); measured("first arrangement") { AnimeArranger(index, AnimeArranger.PLAIN).arrange(AnimeQuery()) }
        val arranged = measured("a choice of filters") { arranger.arrange(AnimeQuery(setOf("my.following", "score.7", "tag.奇幻"))) }; assertTrue(arranged.cards.isNotEmpty())
        measured("by first broadcast") { arranger.arrange(AnimeQuery(sort = "premiere")) }; measured("by name") { arranger.arrange(AnimeQuery(sort = "name")) }; measured("a search, plain") { arranger.arrange(AnimeQuery(search = "名 29")) }
        measured("the week") { arranger.schedule(null, AnimeScheduleQuery()) }
        val cards = arranger.arrange(AnimeQuery()).cards; measured("what 21 cards show") { cards.take(21).map { AnimeWallCard(it.id, arranger, it.entry, emptyMap()).run { face to info } } }

        val record = AnimeShelfRecord("tvshows", "番剧", 1.0, 2.0, true, true, listOf(0, 0, 0), lists); var file = ByteArray(0)
        measured("record written") { val out = RecordWriter().also { AnimeShelfRecord.write(it, record) }; file = java.io.ByteArrayOutputStream().also(out::writeTo).toByteArray() }
        val again = measured("record read") { AnimeShelfRecord.read(RecordReader(file)) }; assertEquals(lists.episodes.toList(), again.lists.episodes.toList()); assertEquals(lists.series.toList(), again.lists.series.toList()); assertEquals(lists.seasons.toList(), again.lists.seasons.toList())
        println("anime wall, %d series, %d episodes: rows kept %.1f MB, rows and index %.1f MB, record %.2f MB".format(series, episodes, rows / 1048576.0, held / 1048576.0, file.size / 1048576.0))
        assertTrue("$rows bytes of rows", rows < 25 shl 20); assertTrue("$held bytes in all", held < 60 shl 20); assertTrue("${file.size} bytes", file.size < 5 shl 20); assertEquals(series, cards.size)
    }
}
