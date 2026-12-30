package top.tigerest.tv.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONObject
import kotlin.random.Random

/** Where an ordinary wall gets its works from, a part at a time. */
interface LibrarySource {
    /** What one of them is called where they are counted. */ val unit: String
    val sorts: List<LibrarySort>
    val searchable: Boolean
    /** At most [limit] works from [start] on. [years]: those the library has. */
    suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int): ItemPage
    suspend fun offers(): LibraryOffers
    /** Another copy of a work, for a source that keeps them. Answers it as the list says it. */
    fun update(item: JSONObject): JSONObject = item
    /** What was read before is out of date. */
    fun renew() {}
}

/** A library, or what a folder, a box set or a playlist holds. [titles] finds works by pinyin; null where there is no such list. */
class ServerLibrary(private val library: JSONObject, private val folder: Boolean, private val client: () -> EmbyClient, private val titles: suspend (Map<String, String>) -> ItemPage? = { null }) : LibrarySource {
    override val unit = if (library.text("CollectionType") in setOf("tvshows", "movies")) "部" else "项"
    override val sorts = LibrarySort.of(library)
    // Within a folder the server would search its subfolders as well, and list what is no part of the page.
    override val searchable = !folder
    override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int): ItemPage {
        val client = client(); val asked = client.libraryQuery(library, start, limit, query, folder, years)
        return (if (query.search.isEmpty()) null else titles(asked)) ?: client.items(asked)
    }
    override suspend fun offers() = client().libraryOffers(library, folder)
}

/** A list that is read as a whole and asked on the device: the favourites, which the server only gives episode by episode. */
class LocalLibrary(override val unit: String, private val compute: CoroutineDispatcher = Dispatchers.Default, private val all: suspend () -> List<JSONObject>) : LibrarySource {
    private var known: List<JSONObject>? = null; private var answered: LibraryQuery? = null; private var answer: List<JSONObject> = emptyList()
    override val sorts = LibrarySort.entries - LibrarySort.LENGTH
    override val searchable = true
    private val reading = Mutex()
    /** The works and their filters are asked for side by side: one reading serves both. */
    private suspend fun items() = reading.withLock { known ?: all().also { known = it } }
    override suspend fun read(query: LibraryQuery, years: List<Int>, start: Int, limit: Int): ItemPage {
        val items = items()
        if (answered != query) { answer = withContext(compute) { LibraryLocal.select(items, query) }; answered = query }
        return ItemPage(answer.drop(start).take(limit), answer.size)
    }
    /** 收藏 is no filter here: everything is, itself or by an episode of its own. */
    override suspend fun offers() = items().let { withContext(compute) { LibraryLocal.offers(it) } }.let { it.copy(states = it.states + (LibraryFilters.State.FAVORITE to 0)) }
    /** The day it came in stays that of the list: for a series that is its newest episode's, of which its own record says nothing. */
    override fun update(item: JSONObject): JSONObject {
        val before = known?.firstOrNull { it.itemId == item.itemId } ?: return item; val day = before.text("DateCreated"); val copy = if (day.isNullOrEmpty()) item else item.with("DateCreated" to day)
        known = known?.map { if (it === before) copy else it }; answered = null; return copy
    }
    override fun renew() { known = null; answered = null }
}

/**
 * The answer to a question: a card for every place, of which only some have been read. A search has no fixed length until
 * all of it was read, so there the list grows at its end instead.
 */
class LibraryWorks internal constructor(val query: LibraryQuery, total: Int?) {
    /** How many the server says there are. */
    var total = total; private set
    private val grows = total == null || query.search.isNotEmpty()
    private val pages = HashMap<Int, List<LibraryCard>>(); private val row = ArrayList<LibraryCard>(); private val ids = HashSet<String>()
    private var received = 0; private var more = grows
    /** Places to show. */
    val size get() = if (grows) row.size else total ?: 0
    /** Every work was read, so that [total] is their number. */
    val whole get() = !grows || !more
    /** 0 until something was read. */
    val read get() = if (grows) row.size else pages.values.sumOf { it.size }

    operator fun get(at: Int): LibraryCard? = if (grows) row.getOrNull(at) else pages[at / PAGE]?.getOrNull(at % PAGE)
    val cards: List<LibraryCard> get() = if (grows) row else pages.values.flatten()
    /** Where a card is, among those that were read; -1 for none. */
    fun indexOf(id: String?): Int = if (id == null) -1 else if (grows) row.indexOfFirst { it.id == id } else pages.entries.firstNotNullOfOrNull { (page, cards) -> cards.indexOfFirst { it.id == id }.takeIf { it >= 0 }?.let { page * PAGE + it } } ?: -1

    /** The part to read next for a viewer at [place], as the place it begins at; null when nothing is missing around it. [asked]: the parts under way. */
    internal fun missing(place: Int, asked: Set<Int>): Int? {
        if (grows) return received.takeIf { more && asked.isEmpty() && place >= row.size - PAGE }
        val here = place / PAGE; val last = (size - 1) / PAGE
        return listOf(here, here + (if (place % PAGE >= PAGE / 2) 1 else -1), here + (if (place % PAGE >= PAGE / 2) -1 else 1)).firstOrNull { it in 0..last && it !in pages && it * PAGE !in asked }?.times(PAGE)
    }
    /** Takes in a part; answers the places that say something else now. */
    internal fun put(start: Int, cards: List<LibraryCard>, total: Int?, place: Int): IntRange {
        if (grows) {
            val from = row.size; received += cards.size; this.total = total ?: this.total; more = cards.isNotEmpty() && (total?.let { received < it } ?: (cards.size >= PAGE))
            for (card in cards) if (ids.add(card.id)) row += card
            return from until row.size
        }
        pages[start / PAGE] = cards
        // Far from the viewer nothing has to be kept: a long library would fill a small box's memory.
        while (pages.size > KEPT) pages.remove(pages.keys.maxBy { Math.abs(it - place / PAGE) })
        return start until minOf(start + PAGE, size)
    }
    /** Another copy of a work; answers its places. */
    internal fun update(card: LibraryCard): List<Int> {
        if (grows) return row.indices.filter { row[it].id == card.id }.onEach { row[it] = card }
        return pages.entries.flatMap { entry -> entry.value.indices.filter { entry.value[it].id == card.id }.also { hits -> if (hits.isNotEmpty()) entry.setValue(entry.value.map { if (it.id == card.id) card else it }) }.map { entry.key * PAGE + it } }
    }
    companion object { /** Whole rows of six and of four. */ const val PAGE = 48; private const val KEPT = 14 }
}

/**
 * The wall of a library that the server lists: what is chosen, and the works around the card with the focus. The library may
 * hold thousands of works and only the server can sort them, so every place exists at once and is filled when the viewer
 * comes near. Everything here is called and collected on the main thread. [sort]: the order of a library without a choice.
 */
class LibraryWall(
    private val source: LibrarySource, private val library: JSONObject?, private var kept: WallChoice, sort: LibrarySort, private val scope: CoroutineScope, private val keep: (WallChoice) -> Unit = {},
    private val compute: CoroutineDispatcher = Dispatchers.Default, private val now: () -> Long = { System.nanoTime() / 1_000_000 }, private val pick: (Int) -> Int = Random::nextInt,
) {
    sealed interface Load { data object Loading : Load; data object Ready : Load; data class Failed(val message: String, /** The server did not answer. */ val unanswered: Boolean = false) : Load }
    val sorts = source.sorts
    private val own = LibraryQuery(sort.takeIf { it in sorts } ?: LibrarySort.NAME)
    private fun ordered(query: LibraryQuery) = (LibrarySort.of(kept.sort)?.takeIf { it in sorts } ?: own.sort).let { query.copy(sort = it, direction = SortDirection.kept(kept.direction, it.descending)) }

    private val loads = MutableStateFlow<Load>(Load.Loading); private val queries = MutableStateFlow(ordered(own)); private val answers = MutableStateFlow<LibraryWorks?>(null)
    private val offered = MutableStateFlow<LibraryOffers?>(null); private val looks = MutableStateFlow(LibraryLook.of(kept.look)); private val opened = MutableStateFlow(setOf(LibraryFilters.STATE, LibraryFilters.YEAR, LibraryFilters.GENRE))
    private val busies = MutableStateFlow(false); private val changes = MutableSharedFlow<IntRange>(extraBufferCapacity = 64); private val troubles = MutableSharedFlow<String>(extraBufferCapacity = 4)
    val load: StateFlow<Load> = loads
    val query: StateFlow<LibraryQuery> = queries
    /** What to draw; another one for every question. */
    val works: StateFlow<LibraryWorks?> = answers
    /** Places of the works shown that were filled, or say something else. */
    val changed: SharedFlow<IntRange> = changes
    /** What there is to filter by; null until it was read. */
    val offers: StateFlow<LibraryOffers?> = offered
    /** null until the first works show what shape their pictures have. */
    val look: StateFlow<LibraryLook?> = looks
    val expanded: StateFlow<Set<String>> = opened
    /** The answer to the last question is not there yet. */
    val busy: StateFlow<Boolean> = busies
    /** A part that could not be read: said once, and asked for again. */
    val trouble: SharedFlow<String> = troubles

    private var first: Job? = null; private var asking: Job? = null; private val reading = HashMap<Int, Job>()
    private var place = 0; private var active = true; private var settled = false; private var readAt = 0L
    private var failures = 0; private var waiting: Job? = null
    /** Something was marked while the works were being read: they are looked at once more. Holds whether works came or went. */
    private var late: Boolean? = null

    init { read(0) }

    // Reading

    private suspend fun part(query: LibraryQuery, start: Int): Pair<List<LibraryCard>, Int?> {
        val page = source.read(query, offered.value?.years.orEmpty(), start, LibraryWorks.PAGE)
        // What a card says is worked out here, where no list is waiting for it.
        return withContext(compute) { page.items.filter { it.itemId.isNotEmpty() }.map { LibraryCard(it, query.sort) } } to page.total
    }
    /** Asks the question in force. [at]: the place the viewer is at in an answer that is only looked at again; the works shown stay until the new ones are there. */
    private fun read(at: Int, quiet: Boolean = false) {
        first?.cancel(); reading.values.forEach { it.cancel() }; reading.clear(); waiting?.cancel(); waiting = null; failures = 0; settled = false
        val query = queries.value; if (!quiet) busies.value = true
        first = scope.launch {
            try {
                var start = if (query.search.isEmpty()) at / LibraryWorks.PAGE * LibraryWorks.PAGE else 0
                var (cards, total) = part(query, start)
                // The library has become shorter than the place, or the server does not say how long it is: then the list grows from its beginning.
                if (start > 0 && (cards.isEmpty() || total == null)) { start = total?.let { maxOf(0, it - 1) / LibraryWorks.PAGE * LibraryWorks.PAGE } ?: 0; part(query, start).let { cards = it.first; total = it.second } }
                val fresh = LibraryWorks(query, total); fresh.put(start, cards, total, at)
                // What takes the place of works on the screen has all of theirs: no card turns blank for a moment.
                while (quiet) { val next = fresh.missing(at, emptySet()) ?: break; part(query, next).let { fresh.put(next, it.first, it.second, at) } }
                if (looks.value == null) looks.value = LibraryLook.fitting(library, cards.map { it.item })
                readAt = now(); place = minOf(at, maxOf(0, fresh.size - 1)); answers.value = fresh; loads.value = Load.Ready; busies.value = false; settled = true
                if (offered.value == null) readOffers()
                fill()
            } catch (error: CancellationException) { throw error } catch (error: Exception) {
                busies.value = false; settled = true
                // Looking again for changes found the server away: what is shown stays.
                if (!quiet || answers.value == null) { answers.value = null; loads.value = Load.Failed(words(error), (error as? ServerException)?.unanswered == true) } else fill() // The viewer may have gone on meanwhile.
            }
            late?.let { moved -> late = null; revisit(true, moved) }
        }
    }
    /** Reads what is missing around the viewer, two parts at a time. */
    private fun fill() {
        while (active && settled && waiting == null && reading.size < 2) {
            val works = answers.value ?: return; val start = works.missing(place, reading.keys) ?: return
            // It is taken down before it runs: the answer may be there at once.
            val job = scope.launch(start = CoroutineStart.LAZY) {
                var moved = false
                try {
                    val (cards, total) = part(works.query, start); failures = 0
                    // Another number than before: works came or went, and those after them have other places.
                    moved = works.query.search.isEmpty() && total != null && total != works.total && now() - readAt > SETTLED
                    changes.emit(works.put(start, cards, total, place))
                } catch (error: CancellationException) { throw error } catch (error: Exception) { failed(error) }
                reading.remove(start); if (moved) read(place, quiet = true) else fill()
            }
            reading[start] = job; job.start()
        }
    }
    private fun failed(error: Exception) {
        if (failures++ == 0) troubles.tryEmit(words(error))
        if (waiting == null) waiting = scope.launch { delay(minOf(30_000L, 3000L shl minOf(failures - 1, 4))); waiting = null; fill() }
    }
    private fun readOffers() { asking?.cancel(); asking = scope.launch { try { offered.value = source.offers().over(offered.value) } catch (error: CancellationException) { throw error } catch (_: Exception) { if (offered.value == null) offered.value = LibraryOffers.UNKNOWN } } }

    /** The focus is on this place. */
    fun near(at: Int) { place = at; fill() }
    /** Nothing is asked for under another page. */
    fun active(on: Boolean) { active = on; if (on) fill() }
    /** 重试, after a question could not be answered. */
    fun retry() { loads.value = Load.Loading; source.renew(); read(0) }
    /** The page is on screen again, or a work was marked on it. [marked]: something was watched or marked since the last time. [moved]: works joined the list or left it. */
    fun revisit(marked: Boolean, moved: Boolean = false) {
        // What is on its way was perhaps asked for before the server knew of the mark.
        if (!settled) { if (marked || moved) late = moved || late == true; return }
        val old = now() - readAt > STALE || moved; if (answers.value == null || !marked && !old) return
        if (old) source.renew()
        if (old || LibraryFilters.marks(queries.value)) read(place, quiet = true)
        readOffers()
    }
    /** Another copy of a work: its marks changed. */
    fun update(item: JSONObject) { val copy = source.update(item); val works = answers.value ?: return; for (at in works.update(LibraryCard(copy, works.query.sort))) changes.tryEmit(at..at) }

    // Choosing

    private fun ask(query: LibraryQuery) { if (query == queries.value && loads.value !is Load.Failed) return; queries.value = query; if (loads.value is Load.Failed) loads.value = Load.Loading; read(0) }
    private fun remember(choice: WallChoice) { if (choice != kept) { kept = choice; keep(choice) } }
    private fun order(query: LibraryQuery) { remember(kept.copy(sort = query.sort.id, direction = query.direction)); ask(query) }
    fun setSort(sort: LibrarySort) = order(queries.value.ordered(sort))
    fun setDirection(way: String) = order(queries.value.turned(way))
    fun setLook(look: LibraryLook) { looks.value = look; remember(kept.copy(look = look.id)) }
    fun toggle(filter: String) = ask(queries.value.toggled(filter))
    fun clear() = ask(queries.value.copy(filters = emptySet(), search = ""))
    fun search(text: String) = ask(queries.value.copy(search = text.trim()))
    fun remove(condition: String) = if (condition == LibraryOffers.SEARCH) search("") else if (condition in queries.value.filters) toggle(condition) else Unit
    fun toggleGroup(id: String) { opened.value = opened.value.let { if (id in it) it - id else it + id } }
    fun presets(): List<LibraryPreset> = LibraryPreset.of(offered.value ?: LibraryOffers.UNKNOWN, sorts, answers.value?.size ?: 0)
    /** A shortcut is chosen by a press and dropped by the next, which brings back the order kept for the library. 随机一部 answers the place of a work among those shown; every other null. */
    fun choose(preset: LibraryPreset): Int? {
        if (preset.id == LibraryPreset.RANDOM) return answers.value?.size?.takeIf { it > 0 }?.let(pick)
        val now = queries.value; ask(if (preset.isOn(now)) ordered(LibraryQuery()) else LibraryQuery(preset.sort, filters = preset.filters)); return null
    }
    /** 「36 / 1456 项」 once anything is chosen, 「1456 项」 before; of a search what was found so far. */
    fun countText(): String {
        val works = answers.value ?: return ""; val count = works.total ?: works.size; val all = offered.value?.total
        return if (works.query.search.isNotEmpty()) if (works.whole) "找到 ${works.size} ${source.unit}" else "找到 ${maxOf(count, works.size)} ${source.unit}以上" else if (works.query.filters.isEmpty() || all == null || all < count) "$count ${source.unit}" else "$count / $all ${source.unit}"
    }

    private companion object {
        /** After so long the works are looked at again when the page comes back; and no sooner than this after a reading because their number differs. */
        const val STALE = 5 * 60_000L; const val SETTLED = 20_000L
        fun words(error: Exception) = (error as? ServerException)?.message ?: "读取失败，请重试"
    }
}
