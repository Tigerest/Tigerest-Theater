package top.tigerest.tv.core.anime

import top.tigerest.tv.core.SortDirection
import java.text.Collator
import java.util.Locale
import kotlin.math.abs

// The poster wall's own picture of a library: cards, every filter, count and sort. A port of native/animeIndex.js.

/** A group of filters. */
internal class AnimeFacet(
    val key: String, val label: String, /** A season-level group holds for one and the same season of a card. */ val season: Boolean, val options: List<Option>,
    /** Open-ended: tags, studios, people. [shown] of them are listed. */ val open: Boolean = false, /** Every chosen option has to hold (tags), not any. */ val all: Boolean = false,
    /** One option at a time (the score). */ val single: Boolean = false, val shown: Int = 0, val columns: Int = 0, val note: String = "",
) {
    data class Option(val value: String, val label: String, val hint: String = "")
    private val places = HashMap<String, Int>(options.size * 2).apply { options.forEachIndexed { at, option -> put(option.value, at) } }
    fun position(value: String): Int? = places[value]
    fun numbers(values: List<String>): IntArray = IntArray(values.size).let { all -> var count = 0; for (value in values) places[value]?.let { all[count++] = it }; if (count == all.size) all else all.copyOf(count) }
}

/** A card that passed a query, and the season that made it pass when a season-level group is in use. Both are places: [card] in the index's cards, [season] in that card's seasons, -1 for none. */
internal class AnimeEntry(val card: Int, val season: Int = -1, /** The day it started airing: set by the order by start. */ val premiere: String = "")

internal class AnimeSort(val value: String, val label: String, /** The way it runs by itself. */ val descending: Boolean = false, /** Only with the backend's data. */ val enriched: Boolean = false)

/** A shortcut above the wall. */
internal class AnimePreset(val key: String, val label: String, val selection: Map<String, List<String>>? = null, val sort: String? = null, /** How many cards it leaves. */ val count: Int? = null) { val random get() = selection == null }

/** Whose picture a card shows: an item of the media server and the picture's tag, or a cover the backend named. */
data class AnimePoster(val itemId: String, val tag: String, val cover: String? = null, /** Which of the item's pictures it is. */ val type: String = "Primary")

/** The texts and marks of a card. */
internal class AnimeCardView(val title: String, val poster: AnimePoster?) {
    var score: String? = null; var tmdb = false; var top = false
    var ribbon = ""; /** soon, airing, gap */ var kind = ""
    var unwatched = 0; var fresh = false; var progress = 0.0; var done = false
    var meta = ""; var tags: List<String> = emptyList()
}

/** Immutable once made: it is built on one thread and read on another. */
internal class AnimeIndex(library: AnimeLibrary, works: AnimeWorks?, val clock: AnimeClock) {
    val isSeries = library.isSeries; val complete = library.complete
    val cards: List<AnimeCard>
    /** Shown with the backend's data. A library the backend knows almost nothing of (live action, or before its first answer) is shown from the media server alone. */
    val enriched: Boolean
    val facets: List<AnimeFacet>
    private val byId = HashMap<String, Int>()
    fun position(id: String): Int? = byId[id]
    fun card(entry: AnimeEntry) = cards[entry.card]
    fun season(entry: AnimeEntry): AnimeSeasonCard? = if (entry.season < 0) null else cards[entry.card].seasons[entry.season]

    init {
        fun make(from: AnimeWorks?): List<AnimeCard> = if (isSeries) library.series.map { AnimeCard.of(it, from, clock, complete) }.filter { it.seasons.isNotEmpty() || it.specials != 0 } else library.movies.map { AnimeCard.of(it, from) }
        var made = make(works); var enriched = works != null
        if (enriched && made.count { it.matched } < made.size * MATCHED_SHARE) { enriched = false; made = make(null) }
        cards = made; this.enriched = enriched
        made.forEachIndexed { at, card -> byId[card.id] = at }
        facets = describe()
    }

    // What can be filtered by

    private class Bucket(val value: String, val label: String, val from: Double, val to: Double)
    private fun yearBuckets(): List<Bucket> {
        val thisYear = AnimeText.number(clock.today.take(4)).let { if (it.isFinite()) it.toInt() else 0 }; val buckets = ArrayList<Bucket>()
        for (year in thisYear downTo thisYear - 7) buckets += Bucket("$year", "$year", year.toDouble(), year.toDouble())
        // The last of these starts at 2000, so that "older" is the same years whatever year it is (inBucket).
        for (to in thisYear - 8 downTo 2000 step 5) { val from = maxOf(2000, to - 4); buckets += Bucket("$from-$to", if (from == to) "$to" else "$from–$to", from.toDouble(), to.toDouble()) }
        val last = buckets.last().from
        return buckets + Bucket("older", "${last.toInt() - 1} 以前", 0.0, last - 1)
    }
    /** A Bangumi score counts once enough people voted; without Bangumi, TMDB's. */
    private fun score(card: AnimeCard) = if (enriched && card.score != 0.0) (if (card.votes >= VOTES) card.score else 0.0) else card.row.rating

    /** Each group of options, and for a card (or one of its seasons) which of them it has. */
    private fun describe(): List<AnimeFacet> {
        class Source(val facet: AnimeFacet, val card: ((AnimeCard) -> List<String>)? = null, val season: ((AnimeSeasonCard) -> List<String>)? = null)
        val sources = ArrayList<Source>()
        fun options(vararg list: Pair<String, String>) = list.map { AnimeFacet.Option(it.first, it.second) }
        sources += Source(AnimeFacet("my", "我的状态", false, options(*MY).filter { isSeries || it.value in setOf("unseen", "done", "fav") }), card = { it.my })
        if (isSeries) sources += Source(AnimeFacet("air", "放送", true, options("airing" to "放送中", "finished" to "已完结") + if (cards.any { card -> card.seasons.any { it.upcoming } }) options("upcoming" to "即将开播") else emptyList()),
            season = { listOf(if (it.upcoming) "upcoming" else if (it.airing) "airing" else "finished") })
        val years = yearBuckets(); val yearOptions = years.map { AnimeFacet.Option(it.value, it.label) }
        fun bucket(year: Double) = listOfNotNull(years.firstOrNull { year >= it.from && year <= it.to }?.value)
        if (isSeries) {
            sources += Source(AnimeFacet("year", "年份", true, yearOptions, columns = 4), season = { season -> season.quarters.flatMap { bucket(it.year.toDouble()) } })
            sources += Source(AnimeFacet("quarter", "季度", true, listOf(1, 4, 7, 10).map { AnimeFacet.Option("$it", "$it 月", AnimeQuarter.NAMES.getValue(it)) }, columns = 4), season = { season -> season.quarters.map { "${it.month}" } })
            sources += Source(AnimeFacet("weekday", "每周几", true, WEEK_ORDER.map { AnimeFacet.Option("$it", WEEKDAYS[it].drop(1)) }, columns = 7, note = "放送中的"), season = { listOfNotNull(if (it.airing) it.weekday?.toString() else null) })
        } else sources += Source(AnimeFacet("year", "年份", false, yearOptions, columns = 4), card = { bucket(it.row.year) })
        fun open(key: String, label: String, all: Boolean = false, shown: Int = 12, note: String = "", pick: (AnimeCard) -> List<String>) {
            val counts = HashMap<String, Int>()
            for (card in cards) for (value in pick(card)) counts[value] = (counts[value] ?: 0) + 1
            val found = counts.entries.sortedWith(compareBy({ -it.value }, { it.key })).map { AnimeFacet.Option(it.key, it.key) }
            if (found.isNotEmpty()) sources += Source(AnimeFacet(key, label, false, found, open = true, all = all, shown = shown, note = note), card = pick)
        }
        if (enriched) {
            open("tag", "标签", all = true, note = "同时满足") { it.tags }
            val found = SOURCES.filter { source -> cards.any { it.source == source } }
            if (found.isNotEmpty()) sources += Source(AnimeFacet("source", "原作", false, found.map { AnimeFacet.Option(it, it) }), card = { listOf(it.source) })
        } else if (!isSeries) open("tag", "类型") { it.row.genres.orEmpty() }
        if (enriched || !isSeries) {
            open("studio", if (isSeries) "动画制作" else "制作公司") { it.studios }
            open("director", if (isSeries) "监督" else "导演", shown = 8) { it.directors }
        }
        sources += Source(AnimeFacet("score", if (enriched) "评分" else "评分（TMDB）", false, options("8" to "8 分以上", "7" to "7 分以上", "6" to "6 分以上"), single = true), card = { card -> score(card).let { score -> listOf("8", "7", "6").filter { score >= it.toInt() } } })
        if (isSeries && complete) {
            sources += Source(AnimeFacet("length", "集数", true, listOf(AnimeFacet.Option("short", "短篇", "≤ 6"), AnimeFacet.Option("one", "1 季度", "≤ 13"), AnimeFacet.Option("two", "2 季度", "≤ 26"), AnimeFacet.Option("long", "长篇", "> 26"))),
                season = { one -> val total = maxOf(one.expected, one.count); listOf(if (total <= 6) "short" else if (total <= 13) "one" else if (total <= 26) "two" else "long") })
            if (enriched) sources += Source(AnimeFacet("gap", "片库", true, options("gap" to "缺集")), season = { if (it.missing != 0) listOf("gap") else emptyList() })
        }
        fun bits(numbers: IntArray) = numbers.fold(0) { bits, at -> bits or (1 shl at) }
        val year = sources.firstOrNull { it.facet.season && it.facet.key == "year" }?.facet; val quarter = sources.firstOrNull { it.facet.season && it.facet.key == "quarter" }?.facet
        for (card in cards) {
            card.bits = IntArray(sources.size); card.lists = arrayOfNulls(sources.size)
            sources.forEachIndexed { at, source -> source.card?.let { pick -> source.facet.numbers(pick(card)).let { if (source.facet.open) card.lists[at] = it else card.bits[at] = bits(it) } } }
            for (season in card.seasons) {
                season.bits = IntArray(sources.size) { at -> sources[at].let { source -> source.season?.let { bits(source.facet.numbers(it(season))) } ?: 0 } }
                season.years = IntArray(season.quarters.size) { bits(year!!.numbers(bucket(season.quarters[it].year.toDouble()))) }
                season.months = IntArray(season.quarters.size) { bits(quarter!!.numbers(listOf("${season.quarters[it].month}"))) }
            }
        }
        return sources.map { it.facet }
    }

    // Filters and counts

    class Result(val list: List<AnimeEntry>, /** For every option of a group, how many cards there would be with it chosen. */ val counts: Map<String, IntArray>)

    /**
     * [selection]: the values chosen in each group. [allowed]: null, or the ids of the cards a search found. [modes]: "all" or
     * "any" for a group the person switches between wanting all its choices and any of them (the tags); a group left out keeps
     * its own rule. Season-level choices have to hold for one and the same season, a year and a quarter for one and the same
     * cour of it: autumn 2023 and winter 2026 are no autumn 2026.
     */
    fun query(selection: Map<String, List<String>> = emptyMap(), allowed: Set<String>? = null, modes: Map<String, String> = emptyMap()): Result {
        val size = facets.size; val counts = Array(size) { IntArray(facets[it].options.size) }
        /** Of the small groups the chosen bits, of the open ones the chosen numbers. */
        val want = IntArray(size); val wanted = arrayOfNulls<IntArray>(size); val all = BooleanArray(size) { at -> modes[facets[at].key]?.ifEmpty { null }?.let { it == "all" } ?: facets[at].all }
        facets.forEachIndexed { at, facet -> facet.numbers(selection[facet.key].orEmpty()).takeIf { it.isNotEmpty() }?.let { if (facet.open) wanted[at] = it else want[at] = it.fold(0) { bits, one -> bits or (1 shl one) } } }
        val ofCards = facets.indices.filter { !facets[it].season }.toIntArray(); val ofSeasons = facets.indices.filter { facets[it].season }.toIntArray()
        val year = ofSeasons.firstOrNull { facets[it].key == "year" } ?: -1; val quarter = ofSeasons.firstOrNull { facets[it].key == "quarter" } ?: -1
        val active = ofSeasons.filter { want[it] != 0 }.toIntArray()
        // What a season has of a group; of the years only those of the chosen quarters, and the other way round.
        fun held(season: AnimeSeasonCard, at: Int): Int {
            val other = if (at == year) quarter else if (at == quarter) year else -1
            if (other < 0 || want[other] == 0) return season.bits[at]
            val mine = if (at == year) season.years else season.months; val beside = if (at == year) season.months else season.years
            var found = 0
            for (cour in mine.indices) if (beside[cour] and want[other] != 0) found = found or mine[cour]
            return found
        }
        fun holds(has: IntArray, one: Int): Boolean { for (value in has) if (value == one) return true; return false }
        fun holdsAll(has: IntArray, some: IntArray): Boolean { for (one in some) if (!holds(has, one)) return false; return true }
        fun passes(at: Int, card: AnimeCard): Boolean {
            val some = wanted[at] ?: return want[at] == 0 || card.bits[at] and want[at] != 0
            val has = card.lists[at]!!
            return if (all[at]) holdsAll(has, some) else some.any { holds(has, it) }
        }
        fun count(at: Int, bits: Int) { var left = bits; while (left != 0) { counts[at][Integer.numberOfTrailingZeros(left)]++; left = left and (left - 1) } }

        val list = ArrayList<AnimeEntry>(); var misses = IntArray(16)
        for ((place, card) in cards.withIndex()) {
            if (allowed != null && card.id !in allowed) continue
            var failed = -1; var failures = 0
            for (at in ofCards) if (!passes(at, card)) { failed = at; if (++failures > 1) break }
            if (failures > 1) continue
            // Seasons: which pass every season-level choice, and which fail just one group of it (the year and the quarter are one).
            var shown = -1; val seasons = card.seasons
            if (misses.size < seasons.size) misses = IntArray(seasons.size * 2)
            for (index in seasons.indices.reversed()) {
                var miss = PASSES
                for (at in active) if (held(seasons[index], at) and want[at] == 0) { val group = if (at == quarter) year else at; if (miss == PASSES || miss == group) miss = group else { miss = FAILS; break } }
                misses[index] = miss
                if (miss == PASSES && shown < 0) shown = index
            }
            val passed = active.isEmpty() || shown >= 0
            if (failures == 0) {
                if (passed) list += AnimeEntry(place, if (active.isEmpty()) -1 else shown)
                for (at in ofSeasons) {
                    val group = if (at == quarter) year else at; var bits = 0
                    for (index in seasons.indices) if (misses[index] == PASSES || misses[index] == group) bits = bits or held(seasons[index], at)
                    count(at, bits)
                }
            }
            if (!passed) continue
            for (at in ofCards) {
                if (failed >= 0 && failed != at) continue
                if (!facets[at].open) { count(at, card.bits[at]); continue }
                val has = card.lists[at]!!
                // With "all of these", a further option only counts for cards that hold the chosen ones.
                if (all[at] && wanted[at]?.let { holdsAll(has, it) } == false) continue
                for (one in has) counts[at][one]++
            }
        }
        return Result(list, facets.indices.associate { facets[it].key to counts[it] })
    }

    // Order

    /** The day an entry started airing, for the order by start and its groups. */
    fun premiere(entry: AnimeEntry, selection: Map<String, List<String>> = emptyMap()): String {
        val card = card(entry); val season = season(entry) ?: card.latest ?: return card.row.premiere.ifEmpty { if (card.row.year != 0.0) AnimeText.string(card.row.year) else "" }
        val quarter = quarterShown(season, selection)
        return season.parts.firstOrNull { it.first.isNotEmpty() && AnimeQuarter.of(it.first).key == quarter?.key }?.first ?: season.first
    }
    /** Each card's place by its sort name and then its id: what equal keys fall back to, so the order is the same everywhere. */
    private val places: IntArray by lazy { ranks(cards.indices.sortedWith(compareBy({ cards[it].sortName }, { cards[it].id }))) }
    /** Each card's place by name in the platform's own Chinese collation. */
    private val names: IntArray by lazy {
        val collator = Collator.getInstance(Locale.CHINA); val keys = cards.map { collator.getCollationKey(it.sortName) }
        val order = cards.indices.sortedWith(compareBy { keys[it] }); val ranks = ranks(order)
        for (at in 1 until order.size) if (keys[order[at]].compareTo(keys[order[at - 1]]) == 0) ranks[order[at]] = ranks[order[at - 1]]
        ranks
    }
    private fun ranks(order: List<Int>) = IntArray(order.size).also { ranks -> order.forEachIndexed { place, at -> ranks[at] = place } }

    /**
     * [direction] ([SortDirection]) turns only what has a value: works without one come last both ways, and before them those
     * whose score has too few votes. Equal ones follow their sort name and then their id, ascending both ways.
     */
    fun sorted(list: List<AnimeEntry>, by: String, selection: Map<String, List<String>> = emptyMap(), direction: String = SortDirection.OWN): List<AnimeEntry> {
        val rule = SORTS.firstOrNull { it.value == by } ?: SORTS[0]; val turn = if (SortDirection.inForce(direction, rule.descending) == SortDirection.DOWN) -1 else 1
        /** [group]: 0 with a value, 1 with too few votes, 2 without. */
        class Keyed(val entry: AnimeEntry, val group: Int, val text: String, val number: Double)
        fun text(entry: AnimeEntry, key: String) = Keyed(entry, if (key.isEmpty()) 2 else 0, key, 0.0)
        fun number(entry: AnimeEntry, key: Double) = Keyed(entry, if (key == 0.0) 2 else 0, "", key)
        val keyed = list.map { entry ->
            val card = card(entry); val season = season(entry)
            when (rule.value) {
                "premiere" -> premiere(entry, selection).let { text(AnimeEntry(entry.card, entry.season, it), it) }
                "rank" -> number(entry, ((season?.rank ?: 0).takeIf { it != 0 } ?: card.rank).toDouble())
                "score" -> if (enriched && card.score != 0.0 && card.votes < VOTES) Keyed(entry, 1, "", 0.0) else number(entry, if (!enriched) card.row.rating else (season?.score ?: 0.0).takeIf { it != 0.0 && card.score != 0.0 } ?: card.score)
                "collects" -> number(entry, card.collects.toDouble())
                "played" -> text(entry, card.lastPlayed)
                "added" -> text(entry, card.row.created)
                "name" -> Keyed(entry, if (card.sortName.isEmpty()) 2 else 0, "", names[entry.card].toDouble())
                else -> text(entry, card.lastAdded)
            }
        }
        val order = Comparator<Keyed> { a, b -> if (a.group != b.group) a.group - b.group else if (a.group != 0) 0 else turn * a.number.compareTo(b.number).let { if (it != 0) it else a.text.compareTo(b.text) } }
        return keyed.sortedWith(order.thenComparingInt { places[it.entry.card] }).map { it.entry }
    }

    /** The shortcuts above the wall, each with how many cards it leaves. */
    val presets: List<AnimePreset> by lazy {
        fun preset(key: String, label: String, sort: String, vararg selection: Pair<String, List<String>>) = mapOf(*selection).let { AnimePreset(key, label, it, sort, query(it).list.size) }
        val month = clock.today.substring(5, 7).toInt()
        listOfNotNull(
            if (isSeries) preset("new", "追番更新", "recent", "my" to listOf("new")) else null,
            if (isSeries) preset("quarter", "本季新番", "recent", "year" to listOf(clock.today.take(4)), "quarter" to listOf("${(month - 1) / 3 * 3 + 1}")) else null,
            if (isSeries) preset("following", "在追", "played", "my" to listOf("following")) else null,
            if (isSeries) preset("partly", "没看完的", "played", "my" to listOf("following", "shelved")) else null,
            preset("unseen", "没看过的高分", "score", "my" to listOf("unseen"), "score" to listOf("7")),
            AnimePreset("added", "最近入库", emptyMap(), "added"), AnimePreset("random", "随机一部"),
        )
    }

    // What a card shows

    /** The texts and marks of an entry's card. An index whose episodes are not all read leaves out what is counted from them. */
    fun view(entry: AnimeEntry, selection: Map<String, List<String>> = emptyMap()): AnimeCardView {
        val card = card(entry); val asked = season(entry); val out = AnimeCardView(card.name, poster(card, asked))
        // A Bangumi score needs its votes to be shown; a card Bangumi does not know falls back to TMDB.
        val seasonScored = enriched && (asked?.score ?: 0.0) != 0.0; val score = if (seasonScored) asked!!.score else card.score; val votes = if (seasonScored) asked!!.votes else card.votes
        if (enriched && card.matched) { if (score != 0.0 && votes >= VOTES) { out.score = one(score); out.top = score >= 8 } }
        else if (card.row.rating != 0.0) { out.score = one(card.row.rating); out.tmdb = true }
        out.done = if (complete) card.watched > 0 && card.unwatched == 0 else "done" in card.my
        if (complete && card.watched != 0 && card.unwatched != 0) { out.unwatched = card.unwatched; out.fresh = "new" in card.my; out.progress = card.watched.toDouble() / card.files }
        val year = if (card.row.year != 0.0) AnimeText.string(card.row.year) else ""
        val season = asked ?: card.latest
        if (card.movie) out.meta = listOfNotNull(year.ifEmpty { null }, card.row.minutes?.takeIf { it != 0 }?.let { "$it 分钟" }).joinToString(" · ")
        else if (season != null) {
            val many = card.seasons.size > 1; val lead = if (asked != null || season.airing && many) "第 ${season.number} 季 · " else ""
            if (season.upcoming) { out.ribbon = lead + dayTitle(season.first) + " 开播"; out.kind = "soon" }
            else if (season.airing) { out.ribbon = lead + "更新至 " + AnimeText.pad(season.maxIndex) + if (season.lastNumber >= season.maxIndex) " / ${season.lastNumber}" else ""; out.kind = "airing" }
            else if (!complete) out.ribbon = if (many && asked == null) "${card.seasons.size} 季" else if (asked != null) "第 ${season.number} 季" else ""
            else if (season.missing != 0 && (asked != null || !many)) { out.ribbon = lead + "片库 ${season.count} / ${season.expected} 集"; out.kind = "gap" }
            else if (many && asked == null) out.ribbon = "${card.seasons.size} 季 · ${card.count} 集"
            else out.ribbon = lead + "全 ${season.count} 集"
            val quarter = quarterShown(season, selection)
            out.meta = if (season.airing) listOfNotNull(quarter?.label, season.weekday?.let { WEEKDAYS[it] + (season.slot?.let { slot -> " " + slot.label } ?: "") }).joinToString(" · ")
            else if (many && asked == null) {
                val first = card.seasons[0].quarters.firstOrNull()?.year ?: 0; val last = season.quarters.lastOrNull()?.year ?: 0
                if (first != 0 && last != 0 && first != last) "$first–$last" else if (first != 0) "$first" else year
            } else quarter?.label ?: year
        }
        if (enriched) out.tags = card.tags.take(2).ifEmpty { card.studios.take(1) }
        return out
    }

    companion object {
        const val VOTES = 50                        // a Bangumi score with fewer votes is not shown
        private const val MATCHED_SHARE = 0.2       // a library with a smaller share of matched works is shown from the media server alone
        private const val PASSES = -1; private const val FAILS = -2
        val WEEKDAYS = listOf("周日", "周一", "周二", "周三", "周四", "周五", "周六")
        val WEEK_ORDER = listOf(1, 2, 3, 4, 5, 6, 0)
        private val MY = arrayOf("following" to "在追", "new" to "有新集", "shelved" to "搁置", "unseen" to "没看过", "done" to "看完", "fav" to "收藏")
        private val SOURCES = listOf("漫画", "轻小说", "原创", "游戏", "小说")
        val SORTS = listOf(AnimeSort("recent", "最近更新", true), AnimeSort("premiere", "开播时间", true), AnimeSort("rank", "Bangumi 排名", enriched = true), AnimeSort("score", "评分", true),
            AnimeSort("collects", "收藏人数", true, enriched = true), AnimeSort("played", "最近观看", true), AnimeSort("added", "入库时间", true), AnimeSort("name", "片名"))

        private fun inBucket(year: Int, value: String): Boolean {
            if (value == "older") return year < 2000
            val from = value.take(4).toIntOrNull(); val to = if (value.length == 9 && value[4] == '-') value.drop(5).toIntOrNull() else if (value.length == 4) from else null
            return if (from == null || to == null) true else year in from..to
        }
        /** A season in two cours sits in two quarters: the one that was asked for. */
        private fun quarterShown(season: AnimeSeasonCard, selection: Map<String, List<String>>): AnimeQuarter? {
            val years = selection["year"].orEmpty(); val months = selection["quarter"].orEmpty()
            if (season.quarters.size > 1 && (years.isNotEmpty() || months.isNotEmpty()))
                season.quarters.firstOrNull { quarter -> (months.isEmpty() || "${quarter.month}" in months) && (years.isEmpty() || years.any { inBucket(quarter.year, it) }) }?.let { return it }
            return season.quarters.firstOrNull()
        }
        /** The heading a start falls under in the order by start. */
        fun group(premiere: String): String = if (premiere.length >= 10) AnimeQuarter.of(premiere).label else premiere.take(4).ifEmpty { "时间不明" }
        /** A score to one decimal, a half rounded up, the same on every platform. */
        fun one(value: Double): String {
            val tenths = AnimeDays.round(value * 10); if (!tenths.isFinite() || abs(tenths) >= 1e9) return "0.0"
            val whole = abs(tenths).toInt(); return (if (tenths < 0) "-" else "") + "${whole / 10}.${whole % 10}"
        }
        /** '2026-12-09' is 12/09. */
        fun dayTitle(day: String) = AnimeText.slice(day, 5).replaceFirst('-', '/')
        /** The show's own poster, the one the library and the page a card opens show, also when the card stands for one season. A season's poster stands in only for a show that has none. */
        fun poster(card: AnimeCard, season: AnimeSeasonCard?): AnimePoster? =
            if (card.row.poster.isNotEmpty()) AnimePoster(card.id, card.row.poster) else season?.takeIf { it.poster.isNotEmpty() && it.id.isNotEmpty() }?.let { AnimePoster(it.id, it.poster) }
    }
}
