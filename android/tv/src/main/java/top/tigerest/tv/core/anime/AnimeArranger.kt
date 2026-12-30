package top.tigerest.tv.core.anime

import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.tv.core.SortDirection
import top.tigerest.tv.core.WallChoice
import kotlin.math.roundToInt

// The index's answers in the words and shapes the pages draw, the way native/animeWall.js does for the other clients and
// apple/TV/TVAnimeIndexSource.swift for Apple TV. Everything a page gets here is finished and never changes; a newer
// library, or another choice, is a new arrangement.

/** One choice: a filter option, a preset, a sort order, a way the tags go together. [count]: how many works are left with it chosen; null where no number is shown. */
data class AnimeOption(val id: String, val title: String, val count: Int? = null, val selected: Boolean = false)

data class AnimeFilterGroup(
    val id: String, val title: String, /** One option at a time: choosing another lets go of the first. */ val single: Boolean, val options: List<AnimeOption>,
    /** The tags' switch, 单选 / 同时满足 / 满足其一 (each id an [AnimeTagMode.id]); empty for the other groups. */ val modes: List<AnimeOption> = emptyList(),
    /** How many options stand in a row; 0 leaves it to the page. */ val columns: Int = 0,
)

/** How the tags go together: one at a time, or several, a work then holding all of them or any. */
enum class AnimeTagMode(val id: String, val title: String) {
    ONE("one", "单选"), ALL("all", "同时满足"), ANY("any", "满足其一");
    companion object { /** The group it is about: 标签, or 类型 where Emby alone names a film's genres. */ const val GROUP = "tag" }
}

/** What the viewer has asked the wall for. [sort]: null is the library's own order, 最近更新. [direction]: a [SortDirection], the order's own where it is empty. */
data class AnimeQuery(val filters: Set<String> = emptySet(), val tagMode: AnimeTagMode = AnimeTagMode.ONE, val sort: String? = null, val direction: String = SortDirection.OWN, val search: String = "")

/** What stands on and under a poster. Two faces that are equal look the same. */
data class AnimeCardFace(
    val title: String, val poster: AnimePoster?, val score: String?, /** "TMDB" where the score is not Bangumi's. */ val scoreSource: String?, /** 8 and above is gold. */ val scoreHigh: Boolean,
    /** Shown only for a work watched in part. */ val unwatched: Int?, /** 有新集: the count is red. */ val hasNew: Boolean, /** A tick, and the poster a little darker. */ val finished: Boolean,
    /** 「更新至 08 / 12」「全 12 集」「片库 8 / 12 集」「12/25 开播」; empty for none. */ val ribbon: String, /** 放送中: the ribbon is gold. */ val airing: Boolean, val progress: Double?,
    /** 「2026 秋 · 周五 23:30」, a quarter, or a range of years. */ val line: String, val tags: List<String>,
)
/** The columns of the list view, beside the title and the score of the face. */
data class AnimeCardColumns(val quarter: String, val episodes: String, val rank: String?, val studio: String?, /** The day. */ val added: String, val status: String)

/** A line of the info bar whose entries can become filters: 标签, 原作, 动画制作, 监督. Each option's id is the filter it turns on; empty where it is none. */
data class AnimeLinks(val id: String, val title: String, val links: List<AnimeOption>)
/** A season of the work that the library holds. [missing]: fewer episodes than the season has. */
data class AnimeSeasonChip(val number: Int, val title: String, val note: String, val missing: Boolean)
data class AnimeCardInfo(
    val original: String?, /** 「8.4 Bangumi · 1.2 万人评分」, or TMDB's number with [votesSource] "TMDB". */ val votes: String?, val votesSource: String?, /** 「#77」 */ val rank: String?,
    val links: List<AnimeLinks>, val overview: String, /** 「看了 8 / 10 集 · 还有 2 集没看」 */ val watched: String, /** 「继续看 第 9 集」; null when there is nothing to go on with. */ val next: String?, val seasons: List<AnimeSeasonChip>,
)

/** A work on the wall. What it says is worked out when it is first asked for: of three thousand cards a page shows twenty. */
class AnimeWallCard internal constructor(val id: String, private val by: AnimeArranger, internal val entry: AnimeEntry, private val selection: Map<String, List<String>>) {
    internal val card get() = by.index.card(entry)
    val title: String get() = card.name
    val face: AnimeCardFace by lazy { by.face(entry, selection) }
    val columns: AnimeCardColumns by lazy { by.columns(entry, face) }
    val info: AnimeCardInfo by lazy { by.info(entry) }
    /** The work as an item of the server, with what a page needs to open it. */
    val item: JSONObject by lazy { by.item(card) }
}
/** The cards under one heading; in the order by first broadcast, a quarter each. */
class AnimeSection(val id: String, /** 「2026 秋 · 36 部」; null for the only one. */ val title: String?, val cards: List<AnimeWallCard>)

/** The answer to a query: the cards, and every choice with its number and its tick. */
class AnimeArrangement internal constructor(
    internal val by: AnimeArranger?, val query: AnimeQuery, val sections: List<AnimeSection>, val groups: List<AnimeFilterGroup>, val presets: List<AnimeOption>, val sorts: List<AnimeOption>,
    /** The way the order runs, [SortDirection.UP] or [SortDirection.DOWN]; null for 匹配度, which has only the one. */ val way: String?,
    /** The conditions in force, in the order they are listed above the cards. */ val chosen: List<AnimeOption>,
) {
    /** The works of the library, whatever is chosen. */
    val total = by?.index?.cards?.size ?: 0
    val cards: List<AnimeWallCard> = sections.singleOrNull()?.cards ?: sections.flatMap { it.cards }
    private val places: Map<String, Int> by lazy { HashMap<String, Int>(cards.size * 2).apply { cards.forEachIndexed { at, card -> put(card.id, at) } } }
    /** Where in [cards] a card is; -1 when it is not shown. */
    fun indexOf(id: String?): Int = places[id] ?: -1
    /** 「36 / 729 部」 once anything is chosen, 「729 部」 before. */
    val countText get() = if (cards.size == total) "$total 部" else "${cards.size} / $total 部"
    val sortTitle get() = sorts.firstOrNull { it.selected }?.title.orEmpty()
    /** 「新番时间表」, or 「更新时间表」 with Emby's data alone; null where there is none (a film library). */
    val scheduleTitle: String? get() = by?.index?.takeIf { it.isSeries }?.let { if (it.enriched) "新番时间表" else "更新时间表" }
    /** What can be typed into the search, for its field. */
    val searchHint get() = "片名" + (if (by?.pinyin == true) "、拼音" else "") + if (by?.index?.enriched == true) "、别名" else ""
    companion object { internal val EMPTY = AnimeArrangement(null, AnimeQuery(), emptyList(), emptyList(), emptyList(), emptyList(), null, emptyList()) }
}

data class AnimeScheduleQuery(/** 只看我在追的. */ val following: Boolean = false, /** 展示全部当季新番: the works the library does not hold are listed too. */ val everything: Boolean = false)
/** Where a broadcast stands: in the library and nothing to do, in the library and not watched, broadcast but not there yet, still to come (or no episode this week), not in the library, over, not begun. */
enum class AnimeScheduleKind { IN, NEW, WAITING, LATER, ABSENT, ENDED, UPCOMING }
class AnimeScheduleEntry internal constructor(
    val id: String, val title: String, /** null for a work the library does not hold: there is nothing to open. */ val card: AnimeWallCard?, val poster: AnimePoster?,
    /** The device's own time; a day runs from 5:00, so 「25:30」 is 1:30 the next morning, and [timeNote] says so. */ val time: String?, val timeNote: String?,
    /** 「第 10 集」 */ val episode: String?, val kind: AnimeScheduleKind, /** In words: 「已入库 · 还有 2 集没看」. */ val state: String, val following: Boolean, /** Still airing from an earlier quarter. */ val carried: Boolean,
)
class AnimeScheduleDay internal constructor(/** 「周一」 */ val title: String, /** 「12/7」 */ val date: String, val today: Boolean, val past: Boolean, val entries: List<AnimeScheduleEntry>)
class AnimeSchedulePage internal constructor(
    val query: AnimeScheduleQuery, /** 「2026 秋」 where the backend lists the quarter; the shows the library does not hold can then be shown too. */ val quarter: String?,
    /** 「这一季在播 42 部 · 片库里有 18 部 · 我在追 6 部」 */ val summary: String, /** Monday to Sunday. */ val days: List<AnimeScheduleDay>, /** Finished this quarter, and not yet begun: under the table. */ val ended: List<AnimeScheduleEntry>, val upcoming: List<AnimeScheduleEntry>,
) { val entries: List<AnimeScheduleEntry> = days.flatMap { it.entries } + ended + upcoming }

/** A title to search: a card's name and its original one, or one of its other names. */
class AnimeTitle(val name: String, val original: String = "")
/** Finds titles by a text: the places of those that match in the list it was made of, the best match first. */
typealias AnimeFinder = (text: String) -> IntArray

/** One index and its answers. Used off the main thread; what [arrange] has worked out may be read from it. */
internal class AnimeArranger(val index: AnimeIndex, private val finder: (List<AnimeTitle>) -> AnimeFinder) {
    val pinyin get() = finder !== PLAIN
    private inner class Titles {
        val owners = ArrayList<Int>(); val find: AnimeFinder
        init {
            val lines = ArrayList<AnimeTitle>()
            index.cards.forEachIndexed { at, card ->
                owners += at; lines += AnimeTitle(card.name, card.row.original)
                // The backend's other names find the card too: each is one more line.
                if (index.enriched) for (alias in card.aliases) if (alias != card.name && alias != card.row.original) { owners += at; lines += AnimeTitle(alias) }
            }
            find = finder(lines)
        }
    }
    private val titles by lazy { Titles() }
    private val facets = index.facets.associateBy { it.key }
    val presets: List<AnimePreset> by lazy { /* Until every episode is read nobody knows what is being followed: those shortcuts wait. */ index.presets.filter { index.complete || it.selection?.contains("my") != true } }

    /** What is chosen in each group, in the order the group lists it, and only what the index has an option for. */
    private fun selection(query: AnimeQuery): Map<String, List<String>> {
        val chosen = sortedMapOf<Int, MutableList<Int>>()
        for (id in query.filters) { val at = index.facets.indexOf(facets[groupOf(id)] ?: continue); index.facets[at].position(id.substringAfter('.'))?.let { chosen.getOrPut(at) { ArrayList() } += it } }
        return chosen.entries.associate { (at, places) -> val facet = index.facets[at]; facet.key to places.sorted().let { if (single(facet, query)) it.takeLast(1) else it }.map { facet.options[it].value } }
    }
    private fun single(facet: AnimeFacet, query: AnimeQuery) = facet.single || facet.key == AnimeTagMode.GROUP && query.tagMode == AnimeTagMode.ONE
    /** Whether another choice in this group takes the first one's place. */
    fun isSingle(group: String, query: AnimeQuery) = facets[group]?.let { single(it, query) } ?: (group == AnimeTagMode.GROUP && query.tagMode == AnimeTagMode.ONE)

    private fun sorts(searching: Boolean): List<AnimeOption> = (if (searching) listOf(AnimeOption(MATCH, "匹配度")) else emptyList()) + AnimeIndex.SORTS.filter { !it.enriched || index.enriched }.map { rule ->
        AnimeOption(rule.value, if (rule.value == "premiere" && !index.isSeries) "上映时间" else if (rule.value == "score" && !index.enriched) "评分（TMDB）" else rule.label)
    }
    private fun order(query: AnimeQuery): String { val known = sorts(query.search.isNotEmpty()); val wanted = query.sort ?: RECENT; return if (known.any { it.id == wanted }) wanted else if (known[0].id == MATCH) MATCH else RECENT }
    /** The direction asked for, as long as it is about the order in force. */
    private fun direction(query: AnimeQuery, order: String) = if (order == (query.sort ?: RECENT)) keptDirection(order, query.direction) else SortDirection.OWN
    /** The query is this preset's: its filters, its order in the order's own direction, and no search. */
    fun isOn(preset: AnimePreset, query: AnimeQuery, chosen: Map<String, List<String>> = selection(query)) =
        !preset.random && query.search.isEmpty() && order(query).let { it == preset.sort && direction(query, it) == SortDirection.OWN } && preset.selection.orEmpty().mapValues { it.value.toSet() } == chosen.mapValues { it.value.toSet() }
    /** A preset is a set of filters and an order; pressed again it lets go of both, and the order [kept] for the library is back. */
    fun applying(preset: AnimePreset, query: AnimeQuery, kept: WallChoice = WallChoice()): AnimeQuery =
        if (isOn(preset, query)) query.copy(filters = emptySet(), sort = kept.sort.ifEmpty { null }, direction = kept.direction, search = "") else query.copy(filters = preset.selection.orEmpty().flatMapTo(LinkedHashSet()) { (key, values) -> values.map { "$key.$it" } }, sort = preset.sort, direction = SortDirection.OWN, search = "")

    fun arrange(query: AnimeQuery): AnimeArrangement {
        val selection = selection(query); val order = order(query); val direction = direction(query, order)
        /** The cards a search finds, each with its place among the hits. */
        val found = if (query.search.isEmpty()) null else HashMap<Int, Int>().also { all -> for (line in titles.find(query.search)) all.putIfAbsent(titles.owners[line], all.size) }
        // One tag at a time asks for "any": a tag's number is then what is left with it in the chosen one's place.
        val result = index.query(selection, found?.keys?.mapTo(HashSet()) { index.cards[it].id }, mapOf(AnimeTagMode.GROUP to if (query.tagMode == AnimeTagMode.ALL) "all" else "any"))
        val list = if (order == MATCH && found != null) result.list.sortedBy { found[it.card] } else index.sorted(result.list, order, selection, direction)
        val cards = list.map { AnimeWallCard(index.card(it).id, this, it, selection) }
        val sections = if (order == "premiere") {
            // By first broadcast the wall is in quarters, each under its name.
            val quarters = LinkedHashMap<String, ArrayList<AnimeWallCard>>()
            for (card in cards) quarters.getOrPut(AnimeIndex.group(card.entry.premiere)) { ArrayList() } += card
            quarters.map { (name, under) -> AnimeSection(name, "$name · ${under.size} 部", under) }
        } else if (cards.isEmpty()) emptyList() else listOf(AnimeSection("all", null, cards))
        val chosen = selection.flatMap { (key, values) -> values.map { value -> val facet = facets.getValue(key); val option = facet.options[facet.position(value)!!]; AnimeOption("$key.$value", option.label + if (option.hint.isNotEmpty() && key == "quarter") " " + option.hint else "", selected = true) } }
        return AnimeArrangement(this, query, sections, index.facets.map { group(it, query, selection[it.key].orEmpty(), result.counts.getValue(it.key)) },
            presets.map { AnimeOption(it.key, it.label, it.count, isOn(it, query, selection)) }, sorts(query.search.isNotEmpty()).map { it.copy(selected = it.id == order) }, AnimeIndex.SORTS.firstOrNull { it.value == order }?.let { SortDirection.inForce(direction, it.descending) },
            if (query.search.isEmpty()) chosen else chosen + AnimeOption(SEARCH, "搜索：" + query.search, selected = true))
    }
    private fun group(facet: AnimeFacet, query: AnimeQuery, chosen: List<String>, counts: IntArray): AnimeFilterGroup {
        var shown: Iterable<Int> = facet.options.indices
        if (facet.open) {
            // The busiest ones under the current filters first, the chosen ones always.
            val kept = chosen.mapNotNull(facet::position); val rest = shown.filter { it !in kept }.sortedByDescending { counts[it] }
            shown = kept + rest.take(maxOf(0, facet.shown - kept.size))
        }
        val options = shown.map { at -> facet.options[at].let { AnimeOption("${facet.key}.${it.value}", it.label + if (it.hint.isEmpty() || facet.columns >= 4) "" else " " + it.hint, counts[at], it.value in chosen) } }
        // The tags say how they go together with their switch, not with a note.
        return if (facet.key == AnimeTagMode.GROUP) AnimeFilterGroup(facet.key, facet.label, query.tagMode == AnimeTagMode.ONE, options, AnimeTagMode.entries.map { AnimeOption(it.id, it.title, selected = it == query.tagMode) })
        else AnimeFilterGroup(facet.key, facet.label + if (facet.note.isEmpty()) "" else "（${facet.note}）", facet.single, options, columns = facet.columns)
    }

    // A card

    fun item(card: AnimeCard): JSONObject = JSONObject().put("Id", card.id).put("Name", card.name).put("Type", if (card.movie) "Movie" else "Series").put("IsFolder", !card.movie).apply {
        if (card.row.poster.isNotEmpty()) put("ImageTags", JSONObject().put("Primary", card.row.poster))
        if (card.row.backdrop.isNotEmpty()) put("BackdropImageTags", JSONArray().put(card.row.backdrop))
        if (card.row.year != 0.0) put("ProductionYear", card.row.year.toInt())
    }
    fun face(entry: AnimeEntry, selection: Map<String, List<String>>): AnimeCardFace = index.view(entry, selection).let {
        AnimeCardFace(it.title, it.poster, it.score, if (it.score != null && it.tmdb) TMDB else null, it.top, it.unwatched.takeIf { count -> count != 0 }, it.fresh, it.done, it.ribbon, it.kind == "airing", it.progress.takeIf { part -> part != 0.0 }, it.meta, it.tags)
    }
    fun columns(entry: AnimeEntry, face: AnimeCardFace): AnimeCardColumns {
        val card = index.card(entry); val asked = index.season(entry); val season = asked ?: card.latest
        val episodes = when {
            card.movie -> card.row.minutes?.takeIf { it != 0 }?.let { "$it 分" }.orEmpty()
            season != null && season.airing -> "更新至 " + AnimeText.pad(season.maxIndex)
            !index.complete -> ""
            season != null && season.missing != 0 && (asked != null || card.seasons.size == 1) -> "${season.count}/${season.expected}"
            else -> "${asked?.count ?: card.count} 集"
        }
        val status = if (card.movie) (if (card.watched != 0) "看过" else "没看") else when { "new" in card.my -> "有新集"; "following" in card.my -> "在追"; "done" in card.my -> "看完"; "shelved" in card.my -> "搁置"; index.complete -> "没看过"; else -> "" }
        return AnimeCardColumns(face.line, episodes, if (index.enriched && card.rank != 0) "#${card.rank}" else null, card.studios.takeIf { (index.enriched || card.movie) && it.isNotEmpty() }?.joinToString("、"), card.lastAdded.take(10), status)
    }
    fun info(entry: AnimeEntry): AnimeCardInfo {
        val card = index.card(entry); val asked = index.season(entry); val enriched = index.enriched
        // A Bangumi score is the asked season's where it has one.
        val score = asked?.score?.takeIf { it != 0.0 } ?: card.score; val votes = asked?.votes?.takeIf { it != 0 } ?: card.votes; val rank = asked?.rank?.takeIf { it != 0 } ?: card.rank
        val scored = enriched && score != 0.0
        val links = ArrayList<AnimeLinks>()
        fun link(key: String, title: String, values: List<String>) { if (values.isNotEmpty()) links += AnimeLinks(key, title, values.map { AnimeOption(if (facets[key]?.position(it) == null) "" else "$key.$it", it) }) }
        link(AnimeTagMode.GROUP, if (enriched) "标签" else "类型", if (enriched) card.tags else card.row.genres.orEmpty())
        if (enriched && card.source.isNotEmpty()) link("source", "原作", listOf(card.source))
        if (enriched || card.movie) { link("studio", if (card.movie) "制作" else "动画制作", card.studios); link("director", if (card.movie) "导演" else "监督", card.directors) }
        val many = card.seasons.size > 1; val next = card.next
        val watched = when {
            card.movie -> if (card.watched != 0) "看过了" else "还没看"
            !index.complete -> "正在读取集数和观看进度…"
            next == null -> "${card.files} 集 · 全部看完"
            next.started -> "看了 ${card.watched} / ${card.files} 集 · 还有 ${card.unwatched} 集没看"
            else -> "${card.files} 集 · 还没开始看"
        }
        return AnimeCardInfo(card.row.original.takeIf { it.isNotEmpty() && it != card.name },
            if (scored) AnimeIndex.one(score) + " Bangumi" + (if (votes != 0) " · ${people(votes)}人评分" else "") else card.row.rating.takeIf { it != 0.0 }?.let(AnimeIndex::one), if (!scored && card.row.rating != 0.0) TMDB else null, if (enriched && rank != 0) "#$rank" else null,
            links, if (enriched) card.summary else "", watched, next?.let { if (it.started) "继续看 " + (if (many) "第 ${it.season} 季 " else "") + "第 ${it.episode} 集" else "从第 1 集开始" },
            card.seasons.map { one ->
                val note = if (!index.complete) "" else (if (one.airing) "更新至 " + AnimeText.pad(one.maxIndex) else if (one.missing != 0) "${one.count}/${one.expected} 集" else "${one.count} 集") + if (one.watched == 0) "" else if (one.unwatched == 0) " ✓" else " · 看到 ${one.watched}"
                AnimeSeasonChip(one.number, listOf(if (many) "第 ${one.number} 季" else "", one.quarters.joinToString(" / ") { it.label }).filter { it.isNotEmpty() }.joinToString(" · "), note, index.complete && !one.airing && one.missing != 0)
            })
    }
    /** What plays when a card's 「继续看」 is pressed, but for its id. */
    fun nextOf(id: String): AnimeCard.Next? = index.position(id)?.let { index.cards[it].next }

    // The week

    fun schedule(answer: AnimeSchedule?, query: AnimeScheduleQuery): AnimeSchedulePage? {
        if (!index.isSeries) return null
        val week = AnimeWeek.of(index, answer.takeIf { index.enriched }, query.following, query.everything); val used = HashSet<String>()
        fun entry(one: AnimeWeek.Entry): AnimeScheduleEntry {
            val number = if (one.number == 0.0) null else "第 ${AnimeText.string(one.number)} 集"; val season = one.entry
            // Two seasons of one work can air in the same week: each entry is its own.
            val card = season?.let { AnimeWallCard("${index.card(it).id}.${index.season(it)?.number ?: 0}", this, it, emptyMap()) }; val id = card?.id ?: "subject.${one.subject}"
            val kind = if (card == null) AnimeScheduleKind.ABSENT else when (one.kind) { "in" -> AnimeScheduleKind.IN; "new" -> AnimeScheduleKind.NEW; "wait" -> AnimeScheduleKind.WAITING; else -> AnimeScheduleKind.LATER }
            return AnimeScheduleEntry(if (used.add(id)) id else "$id.${one.at}", one.title, card, one.poster, one.time.ifEmpty { null }, one.timeTitle.ifEmpty { null }, number, kind, if (card == null) "片库里没有" else one.state, one.mine, one.carried)
        }
        fun outside(titles: List<String>, name: String, kind: AnimeScheduleKind, words: String) = titles.mapIndexed { at, title -> AnimeScheduleEntry("$name.$at", title, null, null, null, null, null, kind, words, false, false) }
        return AnimeSchedulePage(query, week.quarter.takeIf { week.enriched && it.isNotEmpty() }?.let { AnimeQuarter.of("$it-01").label },
            if (week.enriched) "这一季在播 ${week.all} 部 · 片库里有 ${week.library} 部 · 我在追 ${week.mine} 部" else "片库里正在放送 ${week.all} 部 · 我在追 ${week.mine} 部",
            week.days.map { day -> AnimeScheduleDay(AnimeIndex.WEEKDAYS[day.weekday], day.day.split('-').let { "${it[1].toInt()}/${it[2].toInt()}" }, day.today, day.past, day.items.map(::entry)) },
            outside(week.finished, "finished", AnimeScheduleKind.ENDED, "这一季已经播完"), outside(week.later, "later", AnimeScheduleKind.UPCOMING, "还没开播"))
    }

    companion object {
        /** The order a search starts in, by how well a title matches; the order of the library; and the searched text among the conditions. */
        const val MATCH = "match"; const val RECENT = "recent"; const val SEARCH = "search"
        private const val TMDB = "TMDB"
        /** A filter's id is its group and its value: 「tag.奇幻」. A group's key has no dot in it. */
        fun groupOf(filter: String) = filter.substringBefore('.')
        /** What is kept of a direction asked for with this order; 匹配度 has none. */
        fun keptDirection(sort: String?, direction: String) = AnimeIndex.SORTS.firstOrNull { it.value == (sort ?: RECENT) }?.let { SortDirection.kept(direction, it.descending) } ?: SortDirection.OWN
        private fun people(count: Int): String { if (count < 10_000) return "$count"; val tenths = (count / 1000.0).roundToInt(); return (if (tenths % 10 == 0) "${tenths / 10}" else "${tenths / 10}.${tenths % 10}") + " 万" }
        /** Titles that contain the text, those that begin with it first: for a client without the pinyin tables. */
        val PLAIN: (List<AnimeTitle>) -> AnimeFinder = { titles -> { text ->
            val hits = titles.indices.filter { titles[it].name.contains(text, true) || titles[it].original.contains(text, true) }
            hits.sortedByDescending { titles[it].name.startsWith(text, true) || titles[it].original.startsWith(text, true) }.toIntArray()
        } }
    }
}
