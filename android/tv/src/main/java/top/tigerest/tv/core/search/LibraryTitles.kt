package top.tigerest.tv.core.search

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.EmbyRules
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.number
import top.tigerest.tv.core.text
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/** The two requests the title search makes: the bare list of titles, and items as a poster wall shows them. */
interface LibraryTitleApi {
    suspend fun bulk(query: Map<String, String>): EmbyClient.BulkPage
    suspend fun items(query: Map<String, String>): ItemPage
}

/**
 * The signed-in user's titles on one server, kept on the device, and the search that adds what it finds in them to the
 * server's own results. Emby's search matches a title only from its start and knows nothing of traditional and
 * simplified forms or of pinyin. A port of LibrarySearch in native/librarySearch.js by way of
 * AppleCore/Search/LibraryTitles.swift. Everything here runs on one background lane, so nothing needs a lock; a call may
 * be made from the main thread. [file] holds the list between launches; null keeps it in memory only.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class LibraryTitles(private val api: LibraryTitleApi, private val file: File?, private val now: () -> Long = System::currentTimeMillis, tables: () -> SearchTables) {
    /** Milliseconds since 1970: when the list was read in full, when it was last checked, by the server's clock. [delta]: the server answers what changed since a date. */
    private class Meta(val full: Long, val synced: Long, val delta: Boolean)
    private class Entry(val generation: Int, val at: Long, val plain: Boolean, var hits: List<String>, val soft: Set<String>) {
        var settled = false; var done = false; var seen = 0
        /** The server's own results that the list did not find. */
        var others = emptyList<String>()
        val typed get() = hits.filter { it !in soft }
    }
    private class Reading(val index: TitleIndex, val meta: Meta, val changed: Boolean)

    private val lane = Dispatchers.Default.limitedParallelism(1)
    private val scope = CoroutineScope(SupervisorJob() + lane)
    private val tables by lazy(LazyThreadSafetyMode.NONE, tables)
    private val sizes = MutableStateFlow<Int?>(null)
    internal var index: TitleIndex? = null; private set(value) { field = value; sizes.value = value?.size }
    private var meta: Meta? = null
    private var generation = 0
    private val entries = HashMap<String, Entry>()
    private var syncing: Deferred<Boolean>? = null
    private var next = 0L; private var stored = 0L
    private var loaded = false; @Volatile private var closed = false

    /** How many titles the list holds; null until it was read or downloaded. */
    val size: StateFlow<Int?> get() = sizes
    internal val asksForChanges: Boolean? get() = meta?.delta
    internal val checked: Long? get() = meta?.synced

    /** Reads the stored list; usable before any request. */
    suspend fun load() = withContext(lane) { read() }
    private fun read() {
        if (loaded || closed) return
        loaded = true
        try {
            // One line about the list, one of ids, one of types, then the titles.
            val text = file?.takeIf { it.isFile }?.readText() ?: return
            val head = text.indexOf('\n'); val ids = text.indexOf('\n', head + 1); val types = text.indexOf('\n', ids + 1)
            val about = JSONObject(text.substring(0, head))
            if (about.number("format") != FORMAT.toDouble() || about.text("tables") != tables.version) return
            index = TitleIndex.of(text.substring(head + 1, ids).split(',').filter { it.isNotEmpty() }, text.substring(ids + 1, types), text.substring(types + 1), tables)
            generation++
            meta = Meta(about.getLong("full"), about.getLong("synced"), about.flag("delta") == true).also { stored = it.synced }
        } catch (_: Exception) {} // A list that cannot be read is downloaded again.
    }
    private fun save() {
        val file = file ?: return; val index = index ?: return; val meta = meta ?: return
        if (closed) return
        try {
            file.parentFile?.mkdirs()
            val about = JSONObject().put("format", FORMAT).put("tables", tables.version).put("full", meta.full).put("synced", meta.synced).put("delta", meta.delta)
            val fresh = File(file.path + ".new")
            fresh.bufferedWriter().use { out -> out.write(about.toString()); out.write("\n"); index.ids.joinTo(out, ","); out.write("\n"); out.write(index.typeCodes); out.write("\n"); out.write(index.titles) }
            if (fresh.renameTo(file) || file.delete() && fresh.renameTo(file)) stored = meta.synced
        } catch (_: Exception) {} // No room on the device: the list stays in memory.
    }

    /** Reads the stored list, then brings it up to date. A first download starts at once; a check of a stored list lets the home page load first. */
    fun start() { scope.launch { read(); delay(if (index == null) 1500 else 5000); sync() } }
    /** Stops any request under way; the stored list stays. Once the job is done nothing is written any more. */
    fun close(): Job { closed = true; scope.cancel(); return CoroutineScope(lane).launch { index = null; meta = null; entries.clear() } }

    private suspend fun pages(query: Map<String, String>, each: (List<TitleIndex.Item>) -> Unit): Long {
        var at = 0L
        for (start in 0 until TitleIndex.ITEM_BITS step PAGE) {
            val page = api.bulk(LIST + query + mapOf("StartIndex" to "$start", "Limit" to "$PAGE"))
            if (start == 0) at = page.date ?: now()
            each(page.items.filter { EmbyRules.isId(it.text("Id")) }.map { TitleIndex.Item(it.itemId, it.itemType, it.text("Name").orEmpty(), it.text("OriginalTitle").orEmpty()) })
            if (page.items.size < PAGE) return at
        }
        error("the list of titles does not end")
    }
    private suspend fun total(query: Map<String, String> = emptyMap()) = api.bulk(LIST + query + mapOf("EnableTotalRecordCount" to "true", "Limit" to "0")).total ?: 0
    private suspend fun download(): Reading {
        val build = TitleIndex.Builder(tables); val seen = HashSet<String>()
        val synced = pages(emptyMap()) { page -> for (item in page) if (seen.add(item.id)) build.add(item) }
        // A server that ignores MinDateLastSaved would answer every check with the whole list.
        val delta = total(mapOf("MinDateLastSaved" to stamp(synced + 365 * DAY))) == 0
        return Reading(build.index(), Meta(now(), synced, delta), true)
    }
    /** null: the list has to be read in full again. */
    private suspend fun update(index: TitleIndex, meta: Meta): Reading? {
        val changed = ArrayList<TitleIndex.Item>()
        val synced = pages(mapOf("MinDateLastSaved" to stamp(meta.synced - OVERLAP))) { changed += it }
        val next = index.merged(changed); val total = total()
        // A title the server no longer has is left out of every search by the server itself; the list is read again once
        // enough of them have piled up.
        val surplus = next.size - total
        if (surplus < 0 || surplus > maxOf(20.0, total / 50.0) && now() - meta.full > DAY) return null
        return Reading(next, Meta(meta.full, synced, meta.delta), changed.isNotEmpty())
    }

    /**
     * Brings the list up to date: all of it the first time, afterwards the titles added or changed since the last check.
     * False when nothing was asked (checked a moment ago) or the server could not be reached.
     */
    suspend fun sync(force: Boolean = false): Boolean = withContext(lane) {
        if (closed) return@withContext false
        val work = syncing ?: run {
            if (!force && now() < next) return@withContext false
            next = now() + RECHECK
            scope.async { refresh() }.also { syncing = it; it.invokeOnCompletion { syncing = null } }
        }
        try { work.await() } catch (_: CancellationException) { ensureActive(); false }
    }
    private suspend fun refresh(): Boolean = try {
        val index = index; val meta = meta; val age = if (meta == null) Long.MAX_VALUE else now() - meta.full
        val result = when {
            index == null || meta == null -> null
            meta.delta -> if (age < RENEW) update(index, meta) else null
            // Without a way to ask for changes, the count tells whether the list still holds.
            else -> if (age < DAY && total() == index.size) Reading(index, meta, false) else null
        } ?: download()
        if (closed) false else {
            this.index = result.index; this.meta = result.meta
            if (result.changed) { generation++; entries.clear() }
            // An unchanged list is written again only to move its date along.
            if (result.changed || result.meta.synced - stored > DAY / 4) save()
            true
        }
    } catch (error: CancellationException) { throw error } catch (_: Exception) { next = now() + RETRY; false }

    /** What the list finds for one search, shared by the pages of one results list. */
    private fun found(query: Map<String, String>, index: TitleIndex): Entry {
        val names = query.keys.filter { !query[it].isNullOrEmpty() && it !in SHAPING }.sorted()
        val key = names.joinToString("\u0000") { "$it=${query[it]}" }
        entries[key]?.let { if (it.generation == generation && now() - it.at < ENTRY_LIFE) return it }
        val match = index.match(query["SearchTerm"], query["IncludeItemTypes"]?.takeIf { it.isNotEmpty() }?.split(',')?.map { it.trim() }, HITS)
        val hits = match.positions.map { index.ids[it] }
        val entry = Entry(generation, now(), names.all { it in KNOWN || it in ORDERING }, hits, hits.drop(match.typed).toSet())
        if (entries.size >= 16) entries.clear()
        entries[key] = entry
        scope.launch { sync() }
        return entry
    }
    /** The server's items for these ids, in their order. It applies the request's other options, so a filtered request drops what it excludes. */
    private suspend fun byIds(query: Map<String, String>, ids: List<String>, shape: Map<String, String> = emptyMap()): List<JSONObject> {
        if (ids.isEmpty()) return emptyList()
        val found = api.items(query - NOT_BY_IDS + shape + mapOf("Ids" to ids.joinToString(","), "Limit" to "${ids.size}", "EnableTotalRecordCount" to "false")).items.associateBy { it.itemId }
        return ids.mapNotNull { found[it] }
    }
    /** With filters the list knows nothing of (a library, favourites), ask the server which of the titles found pass them. */
    private suspend fun settle(query: Map<String, String>, entry: Entry) {
        if (entry.plain || entry.settled) return
        val kept = entry.hits.chunked(100).flatMap { part -> byIds(query, part, BARE).map { it.itemId } }
        if (!entry.settled) { entry.hits = kept; entry.settled = true }
    }
    /** The server's own results that the list did not find, read as far as needed. */
    private suspend fun fill(query: Map<String, String>, entry: Entry, wanted: Int) {
        val known = entry.hits.toSet(); val typed = entry.typed.size
        while (!entry.done && typed + entry.others.size < wanted) {
            val from = entry.seen
            val page = api.items(query + BARE + mapOf("StartIndex" to "$from", "Limit" to "100", "EnableTotalRecordCount" to "false")).items
            // Another page of the same search read this part meanwhile.
            if (entry.seen != from) continue
            entry.seen += page.size; entry.others += page.map { it.itemId }.filter { it !in known }
            if (page.size < 100) entry.done = true
        }
    }

    /**
     * A search's page of results with the titles found here added: titles that hold the search as typed, then the
     * server's own results, then the titles reached by pinyin or by sound, which wait until the server's are all read.
     * null when the list has nothing to add or could not be used; the caller then asks the server as it did before.
     *
     * [query] is the request the caller would send: SearchTerm, Recursive, its filters, StartIndex and Limit. The count
     * returned is exact once the server's results are all read and at least one more than the results shown before that.
     */
    suspend fun items(query: Map<String, String>): ItemPage? = withContext(lane) {
        read()
        val index = index
        if (closed || index == null || query["SearchTerm"].isNullOrEmpty() || !query["Ids"].isNullOrEmpty() || query["Recursive"] != "true" || query["Limit"]?.toIntOrNull() == 0) return@withContext null
        try { answer(query, found(query, index)) } catch (error: CancellationException) { throw error }
        catch (_: Exception) { null } // The titles are a help; a failure here leaves the server's own answer.
    }
    private suspend fun answer(query: Map<String, String>, entry: Entry): ItemPage? {
        if (entry.hits.isNotEmpty()) settle(query, entry)
        if (entry.hits.isEmpty()) return null
        val start = maxOf(0, query["StartIndex"]?.toIntOrNull() ?: 0); val limit = query["Limit"]?.toIntOrNull()?.takeIf { it > 0 } ?: 100
        val typed = entry.typed; val soft = entry.hits.filter { it in entry.soft }
        if (start > 0) {
            fill(query, entry, start + limit)
            val all = typed + entry.others + if (entry.done) soft else emptyList(); val count = entry.hits.size + entry.others.size
            return ItemPage(byIds(query, all.drop(start).take(limit)), if (entry.done) count else maxOf(count, start + limit + 1))
        }
        val wanted = (typed + soft).take(limit)
        val (mine, theirs) = coroutineScope {
            val asked = async { byIds(query, wanted) }
            val theirs = if (typed.size < limit) api.items(query) else null
            asked.await() to theirs
        }
        if (entry.plain && mine.size < wanted.size) {
            val found = mine.mapTo(HashSet()) { it.itemId }; val gone = wanted.filterTo(HashSet()) { it !in found }
            entry.hits = entry.hits.filter { it !in gone }
            forget(gone)
        }
        val known = entry.hits.toSet(); val rest = theirs?.items.orEmpty().filter { it.itemId !in known }
        if (theirs != null && entry.seen == 0) { entry.seen = theirs.items.size; entry.others = rest.map { it.itemId }; entry.done = entry.seen < limit }
        val (late, first) = mine.partition { it.itemId in entry.soft }
        val more = theirs != null && theirs.items.size >= limit
        return ItemPage((first + rest + if (more) emptyList() else late).take(limit), maxOf(entry.hits.size + rest.size, theirs?.total ?: 0))
    }
    /** Titles the server no longer returns leave the list. */
    private fun forget(gone: Set<String>) { index = index?.without(gone) ?: return; generation++; save() }

    companion object {
        private const val FORMAT = 1; private const val PAGE = 2000; private const val HITS = 200
        private const val MINUTE = 60_000L; private const val DAY = 24 * 60 * MINUTE
        // Changed titles are asked for from a little before the last check, by the server's clock where the response shows it.
        private const val OVERLAP = 10 * MINUTE; private const val RECHECK = 15 * MINUTE; private const val RETRY = 5 * MINUTE; private const val RENEW = 30 * DAY; private const val ENTRY_LIFE = 2 * MINUTE
        private val LIST = mapOf("Recursive" to "true", "IncludeItemTypes" to TitleIndex.TYPES.drop(1).joinToString(","), "Fields" to "OriginalTitle", "EnableImages" to "false", "EnableUserData" to "false",
            "EnableTotalRecordCount" to "false", "SortBy" to "SortName", "SortOrder" to "Ascending")
        private val BARE = mapOf("Fields" to "", "EnableImages" to "false", "EnableUserData" to "false")
        // Options that choose how results are returned, not which items match. A poster wall can be sorted, and the order of the server's own results follows the sort.
        private val SHAPING = setOf("StartIndex", "Limit", "Fields", "ImageTypeLimit", "EnableImageTypes", "EnableImages", "EnableUserData", "EnableTotalRecordCount", "userId", "IncludeSearchTypes")
        private val ORDERING = setOf("SortBy", "SortOrder")
        // Beyond these, an option is a filter only the server can apply.
        private val KNOWN = setOf("SearchTerm", "Recursive", "IncludeItemTypes", "GroupProgramsBySeries")
        private val NOT_BY_IDS = setOf("SearchTerm", "StartIndex", "SortBy", "SortOrder", "userId")
        private val STAMP = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)
        internal fun stamp(time: Long): String = STAMP.format(Instant.ofEpochMilli(time))
    }
}
