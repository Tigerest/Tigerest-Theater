package top.tigerest.tv.core.anime

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.tv.core.SortDirection
import top.tigerest.tv.core.WallChoice
import kotlin.random.Random

/** Whether there is a library to show yet. */
sealed interface AnimeWallLoad {
    data object Loading : AnimeWallLoad
    data object Ready : AnimeWallLoad
    /** The library could not be read and there is nothing to show: the page gives way to the plain poster wall. */
    data class Failed(val message: String, /** The server did not answer. */ val unanswered: Boolean = false) : AnimeWallLoad
}
enum class AnimeWallLayout(val id: String) { POSTERS("posters"), LIST("list") }

/**
 * One library's wall: what is chosen, what is shown, and which card the info bar is about. [AnimeWalls.open] makes it, and
 * it ends with the scope of the page.
 *
 * Everything here is called and collected on the main thread, and nothing here works there: a choice is noted at once and
 * its answer comes with the flows, a moment later. Choices made faster than they can be answered are answered once.
 */
class AnimeWall internal constructor(
    val libraryName: String, private val kind: AnimeLibraryKind, /** What was chosen here the last time. */ private var kept: WallChoice, private val scope: CoroutineScope,
    /** The library's shelf; another one after the first was given up. null in tests, which hand an index over with [show]. */ private val source: () -> AnimeShelf?, private val backend: () -> AnimeBackend?,
    private val finder: (List<AnimeTitle>) -> AnimeFinder, private val image: (AnimePoster, Int) -> String?, /** The user watched or marked something here. */ watched: Flow<*> = emptyFlow<Unit>(),
    /** Told of what is chosen for the library as a whole, for its next wall: the order, the view, how the tags go together. */ private val keep: (WallChoice) -> Unit = {}, private val compute: CoroutineDispatcher = Dispatchers.Default, private val pick: (Int) -> Int = Random::nextInt,
) {
    private val loads = MutableStateFlow<AnimeWallLoad>(AnimeWallLoad.Loading); private val notes = MutableStateFlow<String?>(null)
    private val queries = MutableStateFlow(AnimeQuery(tagMode = AnimeTagMode.entries.firstOrNull { it.id == kept.tags } ?: AnimeTagMode.ONE, sort = kept.sort.ifEmpty { null }, direction = kept.direction)); private val arrangements = MutableStateFlow(AnimeArrangement.EMPTY); private val selection = MutableStateFlow<AnimeWallCard?>(null)
    private val layouts = MutableStateFlow(AnimeWallLayout.entries.firstOrNull { it.id == kept.look } ?: AnimeWallLayout.POSTERS); private val opened = MutableStateFlow<Set<String>>(emptySet())
    private val tables = MutableStateFlow<AnimeSchedulePage?>(null); private val tableSelection = MutableStateFlow<AnimeScheduleEntry?>(null)
    val load: StateFlow<AnimeWallLoad> = loads
    /** Beside the count while the library is still being read: 「正在读取集数」. */
    val note: StateFlow<String?> = notes
    val query: StateFlow<AnimeQuery> = queries
    /** What to draw. Empty until [load] is ready. */
    val arrangement: StateFlow<AnimeArrangement> = arrangements
    /** The card the info bar is about: the last one the focus was on, as long as it is shown. */
    val selected: StateFlow<AnimeWallCard?> = selection
    val layout: StateFlow<AnimeWallLayout> = layouts
    /** The filter groups shown open: the first three to begin with. */
    val expanded: StateFlow<Set<String>> = opened
    /** The week's table; null while it is closed. */
    val schedule: StateFlow<AnimeSchedulePage?> = tables
    val scheduleSelected: StateFlow<AnimeScheduleEntry?> = tableSelection

    private var shelf: AnimeShelf? = null; private var following: Job? = null
    private var arranger: AnimeArranger? = null
    /** The order chosen before a search put its own in its place, and its direction. */
    private var sortBeforeSearch: String? = null; private var directionBeforeSearch = SortDirection.OWN
    /** The tags chosen, in the order they were: from several back to one, the last stays. */
    private val tagsChosen = ArrayList<String>()
    private var scheduleQuery = AnimeScheduleQuery(); private var scheduleOpen = false; private var answer: AnimeSchedule? = null

    /** Does [work] once for all that was asked since it last began. */
    private fun worker(work: suspend () -> Unit): () -> Unit { val asked = Channel<Unit>(Channel.CONFLATED); scope.launch { for (one in asked) work() }; return { asked.trySend(Unit) } }
    private val rearrange = worker {
        val by = arranger ?: return@worker; val query = queries.value
        // Looking a card up makes the table of their places: that too belongs off the main thread.
        val fresh = withContext(compute) { by.arrange(query).also { it.indexOf(null) } }; val first = arrangements.value.by == null
        arrangements.value = fresh
        if (first) opened.value = fresh.groups.take(3).mapTo(HashSet()) { it.id }
        // The info bar stays on its card while the card is still shown.
        selection.value = fresh.cards.getOrNull(fresh.indexOf(selection.value?.id)) ?: fresh.cards.firstOrNull()
        loads.value = AnimeWallLoad.Ready
    }
    private val retable = worker {
        val by = arranger; if (by == null || !scheduleOpen) return@worker
        val listed = answer; val query = scheduleQuery; val fresh = withContext(compute) { by.schedule(listed, query) }
        if (!scheduleOpen) return@worker
        val kept = tableSelection.value?.id; tables.value = fresh
        // Today's first show, or the first of the week on a day nothing airs.
        tableSelection.value = fresh?.entries?.firstOrNull { it.id == kept } ?: fresh?.days?.firstOrNull { it.today }?.entries?.firstOrNull() ?: fresh?.days?.firstNotNullOfOrNull { it.entries.firstOrNull() }
    }

    init {
        follow(source())
        scope.launch { watched.collectLatest { delay(SETTLE); shelf?.refresh(force = true) } }
        // The page may stay open for days. A television that slept meanwhile looks as soon as it is awake: the wait is over by then.
        // While there is nothing to show because the server does not answer, the page asks again in its own time.
        scope.launch { while (true) { delay(LOOK); shelf?.let { it.turned(); if (it.state.value.error != null && (loads.value as? AnimeWallLoad.Failed)?.unanswered != true) it.refresh() } } }
    }
    private fun follow(shelf: AnimeShelf?) {
        if (shelf === this.shelf) return
        this.shelf = shelf; following?.cancel()
        following = shelf?.let { scope.launch { it.state.collect { state -> show(state.index, state.error, state.unanswered) } } }
    }
    /** A newer index, or word that the library could not be read. */
    internal fun show(index: AnimeIndex?, error: String? = null, unanswered: Boolean = false) {
        val before = arranger?.index
        if (index != null && index !== before) {
            arranger = AnimeArranger(index, finder)
            if (scheduleOpen && before?.clock?.isSameDay(index.clock) == false) {
                // The list of the quarter before does not belong under the new one's name.
                if (answer?.quarter != index.clock.quarter) answer = null
                prepareSchedule()
            }
            rearrange(); retable()
        } else if (index == null && before == null && error != null) loads.value = AnimeWallLoad.Failed(error, unanswered)
        else if (index == null && before == null) loads.value = AnimeWallLoad.Loading
        notes.value = if (index == null || index.complete) null else if (error == null) "正在读取集数" else "集数没有读完，稍后再试"
    }

    /** The wall is on screen again: what was watched or added in the meantime shows. */
    fun revisit() { follow(source()); val shelf = shelf ?: return; scope.launch { shelf.turned(); shelf.refresh() } }
    /** 重试, after the library could not be read. */
    fun retry() { loads.value = AnimeWallLoad.Loading; follow(source()); val shelf = shelf ?: return; scope.launch { shelf.refresh(force = true) } }

    /** The address of a poster at a width; it holds the server's key, so it belongs into [top.tigerest.tv.Images] and nowhere else. */
    fun imageUrl(poster: AnimePoster?, width: Int = 320): String? = poster?.let { image(it, width) }

    private fun remember(choice: WallChoice) { if (choice != kept) { kept = choice; keep(choice) } }
    private fun ask(query: AnimeQuery) { queries.value = query; tagsChosen.retainAll(query.filters); rearrange() }

    /** An option in the rail, or a name in the info bar pressed into a filter. */
    fun toggle(filter: String) {
        val now = queries.value; val key = AnimeArranger.groupOf(filter); if (filter.isEmpty()) return
        if (filter in now.filters) return ask(now.copy(filters = now.filters - filter))
        // Another score, or another tag while they go one at a time, takes the first one's place.
        val single = arranger?.isSingle(key, now) == true
        val kept = if (single) now.filters.filterTo(LinkedHashSet()) { AnimeArranger.groupOf(it) != key } else now.filters
        if (key == AnimeTagMode.GROUP) tagsChosen += filter
        ask(now.copy(filters = kept + filter))
    }
    /** 单选 / 同时满足 / 满足其一. Back to one at a time, the tag chosen last stays. */
    fun setTagMode(mode: AnimeTagMode) { val now = queries.value; if (now.tagMode == mode) return; remember(kept.copy(tags = mode.id)); ask(narrowed(now.copy(tagMode = mode))) }
    private fun narrowed(query: AnimeQuery): AnimeQuery {
        val tags = query.filters.filter { AnimeArranger.groupOf(it) == AnimeTagMode.GROUP }
        if (query.tagMode != AnimeTagMode.ONE || tags.size < 2) return query
        val keep = tagsChosen.lastOrNull { it in tags } ?: tags.max()
        return query.copy(filters = query.filters - (tags - keep).toSet())
    }
    fun clearFilters() { val now = queries.value; if (now.filters.isNotEmpty() || now.search.isNotEmpty()) ask(searching(now.copy(filters = emptySet()), "")) }
    /** One of the conditions listed above the cards is taken back. */
    fun remove(condition: String) { if (condition == AnimeArranger.SEARCH) search("") else if (condition in queries.value.filters) toggle(condition) }
    /** A preset is chosen by a press and dropped by the next. 随机一部 picks a card among those shown and answers with it, for the page to move the focus there; every other answers null. */
    fun choose(preset: String): AnimeWallCard? {
        val shown = arrangements.value; val chosen = shown.by?.presets?.firstOrNull { it.key == preset } ?: return null
        if (chosen.random) return shown.cards.takeIf { it.isNotEmpty() }?.let { it[pick(it.size)] }?.also(::select)
        ask(narrowed(shown.by.applying(chosen, queries.value, kept))); return null
    }
    /** Another order begins in its own direction. */
    fun setSort(id: String) { if (arrangements.value.sorts.none { it.id == id && it.selected } || queries.value != arrangements.value.query) order(id, SortDirection.OWN) }
    /** 升序 or 降序 for the order in force. */
    fun setDirection(way: String) { val now = queries.value; val sort = if (now == arrangements.value.query) arrangements.value.sorts.firstOrNull { it.selected }?.id else now.sort; if (sort != AnimeArranger.MATCH) order(sort, AnimeArranger.keptDirection(sort, way)) }
    private fun order(sort: String?, direction: String) {
        val now = queries.value; if (now.sort == sort && now.direction == direction) return
        // How well a title matches is an order of the search, not of the library.
        if (sort != AnimeArranger.MATCH) remember(kept.copy(sort = sort.orEmpty(), direction = direction))
        ask(now.copy(sort = sort, direction = direction))
    }
    fun search(text: String) { val now = queries.value; val words = text.trim(); if (now.search != words) ask(searching(now, words)) }
    /** A search begins in the order of the matches and gives the earlier order back when it ends. */
    private fun searching(query: AnimeQuery, text: String): AnimeQuery {
        if (query.search.isEmpty() && text.isNotEmpty() && query.sort != AnimeArranger.MATCH) { sortBeforeSearch = query.sort; directionBeforeSearch = query.direction; return query.copy(sort = AnimeArranger.MATCH, direction = SortDirection.OWN, search = text) }
        return if (text.isEmpty() && query.sort == AnimeArranger.MATCH) query.copy(sort = sortBeforeSearch, direction = directionBeforeSearch, search = "") else query.copy(search = text)
    }
    fun setLayout(layout: AnimeWallLayout) { layouts.value = layout; remember(kept.copy(look = layout.id)) }
    fun toggleGroup(id: String) { opened.value = opened.value.let { if (id in it) it - id else it + id } }
    /** The focus is on this card: the info bar follows. */
    fun select(card: AnimeWallCard) { selection.value = card }

    /** The episode 「继续看」 names, as an item the player opens; null when it cannot be told, and the work is opened instead. */
    suspend fun nextItem(card: AnimeWallCard): JSONObject? {
        val id = card.card.id; val next = card.card.next ?: return null; val episode = shelf?.episodeId(id, next.season, next.episode) ?: return null
        return JSONObject().put("Id", episode).put("Type", "Episode").put("SeriesId", id).put("SeriesName", card.title).put("ParentIndexNumber", next.season).put("IndexNumber", next.episode)
    }

    // The schedule

    /** The table comes with [schedule]; what it needs from the backend arrives after it is up. */
    fun openSchedule() { if (kind != AnimeLibraryKind.SERIES || scheduleOpen) return; scheduleOpen = true; retable(); prepareSchedule() }
    fun closeSchedule() { scheduleOpen = false; tables.value = null }
    fun setScheduleFollowing(on: Boolean) { if (scheduleQuery.following != on) { scheduleQuery = scheduleQuery.copy(following = on); retable() } }
    fun setScheduleEverything(on: Boolean) { if (scheduleQuery.everything != on) { scheduleQuery = scheduleQuery.copy(everything = on); retable() } }
    fun selectSchedule(entry: AnimeScheduleEntry) { tableSelection.value = entry }
    private fun prepareSchedule() {
        val backend = backend() ?: return; val index = arranger?.index ?: return; if (!index.enriched) return
        scope.launch {
            val fresh = backend.schedule(index.clock)
            // The day turned while the answer was under way: that one is asked for by itself.
            if (arranger?.index?.clock?.quarter == index.clock.quarter && fresh != answer) { answer = fresh; retable() }
        }
    }

    companion object {
        /** The preset that picks a card rather than a set of cards. */
        const val RANDOM = "random"
        // The server has to have taken in what was just reported to it, and a day or a failed reading is looked after this often.
        private const val SETTLE = 1500L; private const val LOOK = 60_000L
    }
}
