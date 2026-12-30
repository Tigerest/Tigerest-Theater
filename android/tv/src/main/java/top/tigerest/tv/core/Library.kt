package top.tigerest.tv.core

import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.tv.core.anime.AnimeCardFace
import top.tigerest.tv.core.anime.AnimeCardInfo
import top.tigerest.tv.core.anime.AnimeFilterGroup
import top.tigerest.tv.core.anime.AnimeLinks
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.anime.AnimePoster
import java.text.Collator
import java.util.Locale

// What can be asked of a library that the server lists: its orders, its filters, and what of that is kept.

/**
 * Which way an order runs, the same on every client (native/animeIndex.js): "" is the order's own way. Works without the
 * value come last both ways, and equal ones follow their names.
 */
object SortDirection {
    const val OWN = ""; const val UP = "asc"; const val DOWN = "desc"
    /** The way in force. [descending] is the order's own. */
    fun inForce(asked: String, descending: Boolean) = if (asked == UP || asked == DOWN) asked else if (descending) DOWN else UP
    /** What is kept of a choice: the order's own way needs no word. */
    fun kept(asked: String?, descending: Boolean) = if ((asked == UP || asked == DOWN) && asked != inForce(OWN, descending)) asked else OWN
    fun title(way: String) = if (way == UP) "升序" else "降序"
    fun arrow(way: String?) = when (way) { UP -> " ↑"; DOWN -> " ↓"; else -> "" }
}

/** Order of a library's wall. Emby and Jellyfin accept the same sort fields; ties fall back to the name. */
enum class LibrarySort(val id: String, val title: String, val sortBy: String, /** Its own way. */ val descending: Boolean = true) {
    NAME("name", "名称", "SortName", descending = false), RECENT("recent", "最近添加", "DateCreated,SortName"), RELEASE("release", "发行时间", "PremiereDate,ProductionYear,SortName"),
    RATING("rating", "评分", "CommunityRating,SortName"), PLAYED("played", "最近观看", "DatePlayed,SortName"), LENGTH("length", "时长", "Runtime,SortName");
    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id }
        /** The orders that say something about a library's works: recordings have no score, and a series no length. */
        fun of(library: JSONObject): List<LibrarySort> = when (library.text("CollectionType")) {
            "homevideos", "photos" -> entries - RATING; "tvshows" -> entries - LENGTH
            "boxsets", "playlists", "music", "books", "audiobooks", "games" -> listOf(NAME, RECENT, RELEASE, RATING)
            else -> entries
        }
    }
}

/** What the viewer has asked a library for. [filters]: 「state.unseen」「year.2024」「genre.动作」, a group's key before the dot. */
data class LibraryQuery(val sort: LibrarySort = LibrarySort.NAME, val direction: String = SortDirection.OWN, val filters: Set<String> = emptySet(), val search: String = "") {
    /** The way in force. */
    val way get() = SortDirection.inForce(direction, sort.descending)
    fun ordered(sort: LibrarySort) = if (sort == this.sort) this else copy(sort = sort, direction = SortDirection.OWN)
    fun turned(way: String) = copy(direction = SortDirection.kept(way, sort.descending))
    /** Another year or genre joins the ones chosen; of the three states of watching only one holds at a time. */
    fun toggled(id: String) = copy(filters = if (id in filters) filters - id else (if (id in LibraryFilters.WATCHING) filters - LibraryFilters.WATCHING else filters) + id)
}

/** The filters of a library, as the server is asked for them. A group is any of its choices, and all groups hold together. */
object LibraryFilters {
    const val STATE = "state"; const val YEAR = "year"; const val GENRE = "genre"
    enum class State(val id: String, val title: String, /** ItemFilter of both servers. */ val filter: String) {
        UNSEEN("$STATE.unseen", "没看过", "IsUnplayed"), PART("$STATE.part", "在看", "IsResumable"), DONE("$STATE.done", "看过", "IsPlayed"), FAVORITE("$STATE.fav", "收藏", "IsFavorite")
    }
    val WATCHING = setOf(State.UNSEEN.id, State.PART.id, State.DONE.id)
    /** What a mark can move in or out of the list. */
    fun marks(query: LibraryQuery) = query.sort == LibrarySort.PLAYED || query.filters.any { it.startsWith("$STATE.") }

    /** The request's fields. [years]: the years the library has, for a choice that stands for several. */
    fun parameters(filters: Set<String>, years: List<Int> = emptyList()): Map<String, String> {
        fun of(group: String) = filters.filter { it.startsWith("$group.") }.map { it.substringAfter('.') }
        val asked = LinkedHashMap<String, String>()
        State.entries.filter { it.id in filters }.takeIf { it.isNotEmpty() }?.let { asked["Filters"] = it.joinToString(",") { one -> one.filter } }
        of(YEAR).flatMap { span(it).let { span -> years.filter { year -> year in span }.ifEmpty { span.take(100) } } }.distinct().sortedDescending().takeIf { it.isNotEmpty() }?.let { asked["Years"] = it.joinToString(",") }
        of(GENRE).sorted().takeIf { it.isNotEmpty() }?.let { asked["Genres"] = it.joinToString("|") }
        return asked
    }
    /** 2024, or 2010-2016. */
    fun span(value: String): IntRange { val from = value.substringBefore('-').toIntOrNull() ?: return IntRange.EMPTY; return from..(value.substringAfter('-', "").toIntOrNull() ?: from) }
    /** The latest years one by one, the others by decade: a film library has sixty of them. */
    fun years(all: List<Int>): List<Pair<String, String>> {
        val known = all.filter { it in 1870..2200 }.distinct().sortedDescending()
        if (known.size <= 12) return known.map { "$it" to "$it" }
        return known.take(8).map { "$it" to "$it" } + known.drop(8).groupBy { maxOf(it / 10, known[8] / 10 - 4) }.values.map { decade -> if (decade.size == 1) "${decade[0]}" to "${decade[0]}" else "${decade.last()}-${decade.first()}" to "${decade.last()}–${decade.first()}" }
    }
}

/** What a library has to filter by. A number that could not be read is null, and its choice is offered all the same. */
data class LibraryOffers(val total: Int?, val states: Map<LibraryFilters.State, Int?>, val years: List<Int> = emptyList(), val genres: List<String> = emptyList(), /** The lists that could not be read, by their groups. */ val unread: Set<String> = emptySet()) {
    /** What could not be read this time stays as it was [before]. */
    fun over(before: LibraryOffers?) = if (before == null) this else LibraryOffers(total ?: before.total, states.mapValues { (state, count) -> count ?: before.states[state] },
        if (LibraryFilters.YEAR in unread) before.years else years, if (LibraryFilters.GENRE in unread) before.genres else genres)
    /** The groups of the rail; what no work has is left out, unless it is chosen. */
    fun groups(query: LibraryQuery): List<AnimeFilterGroup> {
        fun options(all: List<Triple<String, String, Int?>>) = all.map { (id, title, count) -> AnimeOption(id, title, count.takeIf { query.search.isEmpty() && (query.filters - id).isEmpty() }, id in query.filters) }
        val states = LibraryFilters.State.entries.filter { states[it] != 0 || it.id in query.filters }.map { Triple(it.id, it.title, states[it]) }
        return listOf(AnimeFilterGroup(LibraryFilters.STATE, "我的状态", false, options(states)), AnimeFilterGroup(LibraryFilters.YEAR, "年份", false, options(LibraryFilters.years(years).map { (value, title) -> Triple("${LibraryFilters.YEAR}.$value", title, null) })),
            AnimeFilterGroup(LibraryFilters.GENRE, "类型", false, options(genres.map { Triple("${LibraryFilters.GENRE}.$it", it, null) }))).filter { it.options.isNotEmpty() }
    }
    /** The conditions in force, for the line above the cards. */
    fun chosen(query: LibraryQuery): List<AnimeOption> {
        val names = groups(query).flatMap { it.options }.filter { it.selected }.map { AnimeOption(it.id, it.title, selected = true) }
        // A choice made on a card may be one that the rail does not list.
        val others = query.filters.filter { id -> names.none { it.id == id } }.map { AnimeOption(it, it.substringAfter('.'), selected = true) }
        return names + others + if (query.search.isEmpty()) emptyList() else listOf(AnimeOption(SEARCH, "搜索：" + query.search, selected = true))
    }
    companion object { /** The searched text among the conditions. */ const val SEARCH = "search"
        val UNKNOWN = LibraryOffers(null, LibraryFilters.State.entries.associateWith { null }); val NOTHING = LibraryOffers(null, LibraryFilters.State.entries.associateWith { 0 })
    }
}

/** A shortcut above the wall: filters and an order, or a work picked at random. */
data class LibraryPreset(val id: String, val title: String, val filters: Set<String>, val sort: LibrarySort) {
    fun isOn(query: LibraryQuery) = id != RANDOM && query.search.isEmpty() && query.filters == filters && query.sort == sort && query.direction == SortDirection.OWN
    companion object {
        const val RANDOM = "random"
        fun of(offers: LibraryOffers, sorts: List<LibrarySort>, size: Int): List<LibraryPreset> = listOfNotNull(
            LibraryPreset("part", "接着看", setOf(LibraryFilters.State.PART.id), LibrarySort.PLAYED).takeIf { (offers.states[LibraryFilters.State.PART] ?: 0) > 0 && it.sort in sorts },
            LibraryPreset("unseen", "没看过的", setOf(LibraryFilters.State.UNSEEN.id), LibrarySort.RECENT).takeIf { offers.states[LibraryFilters.State.UNSEEN].let { it != null && it > 0 && it != offers.total } },
            LibraryPreset("recent", "最近添加", emptySet(), LibrarySort.RECENT), LibraryPreset(RANDOM, "随机一部", emptySet(), LibrarySort.NAME).takeIf { size > 1 })
    }
}

/** How the works are drawn. The shape of the cards follows the pictures unless the viewer chose one. */
enum class LibraryLook(val id: String, val title: String, val note: String? = null) {
    POSTERS("posters", "海报"), WIDE("wide", "宽图", "横的画面，适合录像和直播回放"), LIST("list", "列表", "一行一部，带日期、时长和入库日期");
    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id }
        /** By the pictures of the first works; where they have none, by what they are. */
        fun fitting(library: JSONObject?, items: List<JSONObject>): LibraryLook {
            val shapes = items.mapNotNull(LibraryArt::shape)
            val wide = if (shapes.isNotEmpty()) shapes.count { it > LibraryArt.WIDE } * 2 > shapes.size else library?.text("CollectionType") in setOf("homevideos", "musicvideos") || items.count { it.itemType in LibraryArt.FILMED } * 2 > items.size
            return if (wide) WIDE else POSTERS
        }
    }
}

/** A list that is all on the device, asked as the server would be. The order is the one every client keeps (SortDirection). */
object LibraryLocal {
    fun select(items: List<JSONObject>, query: LibraryQuery): List<JSONObject> {
        val states = LibraryFilters.State.entries.filter { it.id in query.filters }; val years = query.filters.filter { it.startsWith("${LibraryFilters.YEAR}.") }.map { LibraryFilters.span(it.substringAfter('.')) }
        val genres = query.filters.filter { it.startsWith("${LibraryFilters.GENRE}.") }.mapTo(HashSet()) { it.substringAfter('.') }
        val left = items.filter { item ->
            states.all { has(item, it) } && (years.isEmpty() || item.whole("ProductionYear").let { year -> year != null && years.any { year in it } }) && (genres.isEmpty() || item.texts("Genres").any { it in genres }) && (query.search.isEmpty() || item.itemName.contains(query.search, true))
        }
        val collator = Collator.getInstance(Locale.CHINA); val names = HashMap<JSONObject, java.text.CollationKey>(); fun name(item: JSONObject) = names.getOrPut(item) { collator.getCollationKey(item.words("SortName") ?: item.itemName) }
        val turn = if (query.way == SortDirection.DOWN) -1 else 1; val keys = HashMap<JSONObject, Double?>(); for (item in left) keys[item] = value(item, query.sort)
        return left.sortedWith(Comparator { a, b ->
            val one = keys[a]; val other = keys[b]
            val order = if (query.sort == LibrarySort.NAME) turn * name(a).compareTo(name(b)) else if (one == null || other == null) (if (one == null) 1 else 0) - (if (other == null) 1 else 0) else turn * one.compareTo(other)
            if (order != 0) order else name(a).compareTo(name(b)).let { if (it != 0) it else a.itemId.compareTo(b.itemId) }
        })
    }
    fun has(item: JSONObject, state: LibraryFilters.State) = when (state) { LibraryFilters.State.UNSEEN -> !item.played; LibraryFilters.State.PART -> item.watchedPart != null; LibraryFilters.State.DONE -> item.played; LibraryFilters.State.FAVORITE -> item.favorite }
    private fun value(item: JSONObject, sort: LibrarySort): Double? = when (sort) {
        LibrarySort.NAME -> null; LibrarySort.RATING -> item.number("CommunityRating"); LibrarySort.LENGTH -> item.runTimeTicks.toDouble()
        LibrarySort.RECENT -> HomeData.stamp(item.text("DateCreated")).toDouble(); LibrarySort.PLAYED -> HomeData.stamp(item.userData?.text("LastPlayedDate")).toDouble()
        LibrarySort.RELEASE -> HomeData.stamp(item.text("PremiereDate") ?: item.whole("ProductionYear")?.let { "%04d-01-01".format(Locale.ROOT, it.coerceIn(0, 9999)) }).toDouble()
    }.takeIf { it != 0.0 }
    fun offers(items: List<JSONObject>) = LibraryOffers(items.size, LibraryFilters.State.entries.associateWith { state -> items.count { has(it, state) } }, items.mapNotNull { it.whole("ProductionYear") }.filter { it > 0 }.distinct(), items.flatMap { it.texts("Genres") }.filter { it.isNotBlank() }.groupingBy { it }.eachCount().entries.sortedWith(compareBy({ -it.value }, { it.key })).map { it.key })
}

/** What was chosen for one library's wall: the order, the way it runs, how the works are drawn, how tags go together. Empty is the wall's own. */
data class WallChoice(val sort: String = "", val direction: String = SortDirection.OWN, val look: String = "", val tags: String = "")
/** The choices of every library, kept as one text, the latest first. A key begins with its server, which is not named in it. */
class WallChoices(private val read: () -> String?, private val write: (String) -> Unit) {
    private fun all(): LinkedHashMap<String, WallChoice> = LinkedHashMap<String, WallChoice>().also { all ->
        runCatching { val rows = JSONArray(read() ?: return@also); for (at in 0 until rows.length()) (rows.opt(at) as? JSONArray)?.texts()?.takeIf { it.size == 5 }?.let { all.putIfAbsent(it[0], WallChoice(it[1], it[2], it[3], it[4])) } }
    }
    private fun keep(all: Map<String, WallChoice>) = write(JSONArray().apply { all.entries.take(MOST).forEach { (key, choice) -> put(JSONArray(listOf(key, choice.sort, choice.direction, choice.look, choice.tags))) } }.toString())
    operator fun get(key: String): WallChoice = all()[key] ?: WallChoice()
    operator fun set(key: String, choice: WallChoice) { val before = all(); if (before.remove(key) != choice) keep(linkedMapOf(key to choice) + before) }
    /** A server that was taken off the list takes its choices along: only those of these [addresses] stay. */
    fun retain(addresses: List<String>) { val known = addresses.mapTo(HashSet(), ::server); val before = all(); val left = before.filterKeys { it.substringBefore('.') in known }; if (left.size != before.size) keep(left) }
    companion object {
        private const val MOST = 100
        private fun server(address: String) = java.security.MessageDigest.getInstance("SHA-256").digest(address.toByteArray()).take(8).joinToString("") { "%02x".format(it) }
        /** [wall]: a library has other orders on the anime wall than on the ordinary one. */
        fun key(address: String, wall: String, library: String) = "${server(address)}.$wall.$library"
    }
}

/** Which of an item's pictures a card of a library shows. */
object LibraryArt {
    /** Wider than this in proportion to its height is no poster any more. */
    const val WIDE = 1.2
    /** What somebody filmed: its own picture is a frame of it. */
    val FILMED = setOf("Video", "MusicVideo", "Episode")
    /** [whole]: it has another shape than the card and is shown in full rather than cut to fit. */
    data class Choice(val poster: AnimePoster, val whole: Boolean)

    private fun own(item: JSONObject, type: String) = item.child("ImageTags")?.words(type)?.let { AnimePoster(item.itemId, it, type = type) }
    private fun of(item: JSONObject, owner: String, tag: String, type: String): AnimePoster? { val id = item.words(owner) ?: return null; return (item.words(tag) ?: item.texts(tag + "s").firstOrNull { it.isNotEmpty() })?.let { AnimePoster(id, it, type = type) } }
    private fun backdrop(item: JSONObject) = item.texts("BackdropImageTags").firstOrNull { it.isNotEmpty() }?.let { AnimePoster(item.itemId, it, type = "Backdrop") } ?: of(item, "ParentBackdropItemId", "ParentBackdropImageTag", "Backdrop")
    /** The server may name the picture of another item for one without its own. */
    private fun primary(item: JSONObject) = own(item, "Primary") ?: of(item, "PrimaryImageItemId", "PrimaryImageTag", "Primary") ?: of(item, "SeriesId", "SeriesPrimaryImageTag", "Primary") ?: of(item, "ParentPrimaryImageItemId", "ParentPrimaryImageTag", "Primary")
    /** Width by height of the item's own picture, as far as the server says it. */
    fun shape(item: JSONObject): Double? = item.number("PrimaryImageAspectRatio")?.takeIf { it in .05..20.0 && own(item, "Primary") != null }

    /** null when the server has no picture of any kind. */
    fun choose(item: JSONObject, wide: Boolean): Choice? {
        val primary = primary(item); val thumb = own(item, "Thumb") ?: of(item, "ParentThumbItemId", "ParentThumbImageTag", "Thumb"); val shape = shape(item)
        // Without a word about its shape a recording's picture is taken for a frame, that of anything else for a poster.
        val lies = primary != null && if (shape != null) shape > WIDE else item.itemType in FILMED && own(item, "Primary") != null
        return if (wide) (primary.takeIf { lies } ?: thumb ?: backdrop(item))?.let { Choice(it, false) } ?: primary?.let { Choice(it, true) }
        else primary?.let { Choice(it, lies) } ?: (backdrop(item) ?: thumb)?.let { Choice(it, false) }
    }
}

/** A work of a library the server lists, in the words and shapes the wall draws. What it says is worked out once, off the main thread. */
class LibraryCard(val item: JSONObject, private val sort: LibrarySort = LibrarySort.NAME) {
    val id get() = item.itemId
    val title: String = ItemText.title(item)
    private val series = item.itemType == "Series" || item.itemType == "Season"
    private val seconds = item.runTimeTicks / 10_000_000.0
    private val tall = LibraryArt.choose(item, false); private val wide = LibraryArt.choose(item, true)
    fun whole(wide: Boolean) = (if (wide) this.wide else tall)?.whole == true
    private val left = item.userData?.whole("UnplayedItemCount")?.takeIf { it > 0 && !item.played }
    /** What it is when it is nothing to watch by itself. */
    private val kind = when (item.itemType) { "BoxSet" -> "合集"; "Playlist" -> "播放列表"; "Series", "Season" -> ""; else -> if (item.flag("IsFolder") == true) "文件夹" else "" }
    /** The day a recording is of: its own, else that of the file. */
    private val day = (item.text("PremiereDate") ?: item.text("DateCreated").takeIf { item.itemType in LibraryArt.FILMED }).orEmpty().take(10)
    private val added = item.text("DateCreated").orEmpty().take(10); private val seen = item.userData?.text("LastPlayedDate").orEmpty().take(10)
    private val year = item.whole("ProductionYear")?.takeIf { it > 0 }?.toString().orEmpty()
    private val length = if (series || kind.isNotEmpty()) "" else ItemText.duration(seconds).orEmpty()
    private val genres = item.texts("Genres").filter { it.isNotBlank() }
    private val bare = AnimeCardFace(title, null, item.number("CommunityRating")?.takeIf { it > 0 }?.let { "%.1f".format(Locale.ROOT, it) }, null, (item.number("CommunityRating") ?: 0.0) >= 8, left, false, item.played,
        kind.ifEmpty { length }, false, item.watchedPart, ItemText.episodeLabel(item)?.let { listOfNotNull(item.words("SeriesName"), it).joinToString(" · ") }
            ?: when (sort) { LibrarySort.RECENT -> added.ifEmpty { null }?.let { "$it 入库" }; LibrarySort.PLAYED -> seen.ifEmpty { null }?.let { "$it 看过" }; else -> null } ?: if (item.itemType in LibraryArt.FILMED) day.ifEmpty { year } else year, genres.take(3))
    private val faces = arrayOf(bare.copy(poster = tall?.poster), bare.copy(poster = wide?.poster))
    fun face(wide: Boolean) = faces[if (wide) 1 else 0]
    /** Whether and how far it was watched. */
    val status = when { kind.isNotEmpty() -> if (item.played) "看完" else ""; item.played -> if (series) "看完" else "看过"; item.watchedPart != null -> "看到 ${(item.watchedPart!! * 100).toInt()}%"; left != null -> "剩 $left 集"; else -> "没看过" }
    /** The list view's columns, [COLUMNS]. */
    val columns = listOf(title, if (item.itemType in LibraryArt.FILMED) day.ifEmpty { year } else year, length, bare.score.orEmpty(), genres.take(3).joinToString("、"), added, status)
    val info: AnimeCardInfo by lazy {
        val facts = listOf("类型" to genres.take(4).map { AnimeOption("${LibraryFilters.GENRE}.$it", it) }, (if (item.itemType in LibraryArt.FILMED) "日期" else "首播") to listOf(AnimeOption("", day)).filter { day.isNotEmpty() },
            "时长" to listOf(AnimeOption("", length)).filter { length.isNotEmpty() }, "入库" to listOf(AnimeOption("", added)).filter { added.isNotEmpty() && added != day })
        val part = item.watchedPart
        AnimeCardInfo(null, bare.score, null, null, facts.filter { it.second.isNotEmpty() }.map { (title, links) -> AnimeLinks(title, title, links) }, item.words("Overview")?.let(ItemText::plain).orEmpty(),
            when { kind.isNotEmpty() -> kind; item.played -> if (series) "全部看完" else "看过了"; part != null -> "看到 ${ItemText.clock(item.resumeTicks / 10_000_000.0)} / ${ItemText.clock(seconds)}"; left != null -> "还有 $left 集没看"; else -> "还没看" },
            if (part != null && !item.played) "接着看" else null, emptyList())
    }
    companion object { val COLUMNS = listOf("名称", "日期", "时长", "评分", "类型", "入库", "状态") }
}
