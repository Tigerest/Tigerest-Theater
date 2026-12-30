package top.tigerest.tv.ui.anime

import android.view.View
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.theater.Repeats
import top.tigerest.tv.core.SortDirection
import top.tigerest.tv.core.anime.AnimeArrangement
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.anime.AnimeTagMode
import top.tigerest.tv.core.anime.AnimeWallLayout
import top.tigerest.tv.core.anime.AnimeWallLoad
import top.tigerest.tv.core.anime.AnimeWallCard
import top.tigerest.tv.core.with
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.browse.ItemActions
import top.tigerest.tv.ui.browse.LibraryScreen

/**
 * The anime wall of one library. It draws what [top.tigerest.tv.core.anime.AnimeWall] holds: the whole library is on the
 * device, so every choice has its number and is answered at once.
 */
internal class AnimeWallScreen(host: Host, private val library: JSONObject) : WallPage(host, library) {
    private val opened = model.anime.open(library, scope)
    private val wall get() = opened!!
    private val actions by lazy { CardActions(this, wall) }; private val marks = ItemActions(this)
    override val name get() = wall.libraryName.ifEmpty { "片库" }
    override lateinit var cards: WallAdapter; private set
    private val week: TvButton by lazy { context.pill("") { host.open(AnimeScheduleScreen(host, wall)) } }

    /** What is drawn now. */
    private var shown: AnimeArrangement? = null
    /** The card the focus is on, or comes back to. */
    private var id: String? = null

    /** The library again by itself while there is only word that the server does not answer. */
    private val repeats: Repeats = repeats({ instead.tell(it) }) { wall.retry() }

    override fun create(): View {
        if (opened == null) return View(context)
        return super.create().also { tools(false); follow() }
    }
    override fun list(width: Int, gap: Int): RecyclerView.Adapter<*> =
        WallAdapter(ink, (width - (WallAdapter.COLUMNS - 1) * gap) / WallAdapter.COLUMNS, gap, model.images, column, wall::imageUrl, ::focused, actions::open, ::offer).also { cards = it }
    override fun more() = listOf(week)

    private fun follow() {
        scope.launch { wall.load.collect { load ->
            if (load is AnimeWallLoad.Loading) { repeats.stop(); instead(true) { wait("正在读取片库…") } }
            else if (load is AnimeWallLoad.Failed) { instead(true) { say(load.message, "重试" to { repeats.viewer(); wall.retry() }) }; repeats.failed(load.unanswered) }
            else repeats.through()
        } }
        scope.launch { wall.arrangement.collect(::arranged) }
        scope.launch { wall.note.collect { counted() } }
        scope.launch { wall.expanded.collect { shown?.let(::railed) } }
        scope.launch { wall.layout.collect { layout -> look.text = if (layout == AnimeWallLayout.LIST) "视图：列表" else "视图：海报"; grid.setItemSpacing(dp(if (layout == AnimeWallLayout.LIST) 3 else 12)); shown?.let { now -> if (now.cards.isNotEmpty()) { cards.submit(now, layout); goTo(place) } } } }
        // While a key is held the bar waits: what passes by is not read.
        scope.launch { var first = true; wall.selected.collectLatest { card -> if (!first) delay(80); if (card != null) first = false; info.show(card) } }
    }

    // What the library answers

    private fun tools(on: Boolean) { for (tool in listOf(rail, search, sort, look, week)) tool.visible(on) }
    private fun counted() { val now = shown; count.text = if (now == null) wall.note.value.orEmpty() else now.countText + (wall.note.value?.let { " · $it" } ?: "") }
    private fun railed(now: AnimeArrangement) = railAdapter.submit(RailItem.of(now.groups, wall.expanded.value))
    private fun arranged(fresh: AnimeArrangement) {
        if (fresh.sorts.isEmpty()) return // Nothing was read yet.
        val before = shown; shown = fresh
        if (before == null) tools(true)
        counted(); sort.text = "排序：" + fresh.sortTitle + SortDirection.arrow(fresh.way); search.hint = fresh.searchHint
        fresh.scheduleTitle.let { title -> if (title == null && week.hasFocus()) sort.requestFocus(); week.visible(title != null); week.text = title }
        searchFor(fresh.query.search); railed(fresh); presetAdapter.submit(fresh.presets)
        arrange(fresh.cards.size, before != null && before.query != fresh.query, fresh.indexOf(id), fresh.chosen,
            { if (fresh.total == 0) say("这个片库里还没有作品。") else say("没有符合这些条件的作品", "清除筛选" to { wall.clearFilters() }) }) { cards.submit(fresh, wall.layout.value) }
    }
    override fun arrived() { val card = shown?.cards?.getOrNull(place); id = card?.id; cards.marked = id; if (card != null) wall.select(card) }

    // What is pressed

    override val searched get() = shown?.query?.search
    override fun seek(text: String) = wall.search(text)
    override fun toggleGroup(id: String) = wall.toggleGroup(id)
    override fun toggle(id: String) = wall.toggle(id)
    override fun tagMode(id: String) { AnimeTagMode.entries.firstOrNull { it.id == id }?.let(wall::setTagMode) }
    override fun preset(preset: AnimeOption) { val card = wall.choose(preset.id) ?: return; shown?.indexOf(card.id)?.takeIf { it >= 0 }?.let(::jump) }
    override fun remove(condition: String) = wall.remove(condition)
    override fun clearFilters() = wall.clearFilters()
    override fun chooseSort() { val now = shown ?: return; host.chooseSort(now.sorts.map { it.title }, now.sorts.indexOfFirst { it.selected }, now.way, { wall.setSort(now.sorts[it].id) }, wall::setDirection) }
    override fun chooseLook() = host.choose("视图", listOf(Option("海报"), Option("列表", "一行一部，带集数、排名和入库日期")), wall.layout.value.ordinal) { wall.setLayout(AnimeWallLayout.entries[it]) }
    override fun offer(card: Int) { shown?.cards?.getOrNull(card)?.let(::offer) }
    private fun offer(card: AnimeWallCard) = actions.offer(card, marks.marks(card.item.with("UserData" to JSONObject().put("Played", "done" in card.card.my).put("IsFavorite", card.card.favorite))))
    override fun play(card: Int) { shown?.cards?.getOrNull(card)?.let(actions::play) }

    override fun key(event: android.view.KeyEvent) = opened != null && super.key(event)
    override fun shown(first: Boolean) {
        // Switched off in the settings meanwhile, or a library that has no such wall.
        if (opened == null || !model.prefs.animeWall) { host.replace(LibraryScreen(host, library)); return }
        super.shown(first); if (!first) wall.revisit(); repeats.watch(true)
    }
    override fun hidden() { if (opened != null) super.hidden(); repeats.watch(false) }
    override fun background(on: Boolean) { if (!on && opened != null) wall.revisit(); repeats.watch(!on) }
}
