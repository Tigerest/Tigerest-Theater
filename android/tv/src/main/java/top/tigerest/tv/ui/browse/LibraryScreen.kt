package top.tigerest.tv.ui.browse

import android.view.View
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.theater.Repeats
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.HomeData
import top.tigerest.tv.core.HomeOrder
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.LibraryCard
import top.tigerest.tv.core.LibraryLook
import top.tigerest.tv.core.LibraryOffers
import top.tigerest.tv.core.LibrarySort
import top.tigerest.tv.core.LibrarySource
import top.tigerest.tv.core.LibraryWall
import top.tigerest.tv.core.LibraryWorks
import top.tigerest.tv.core.LocalLibrary
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.ServerLibrary
import top.tigerest.tv.core.SortDirection
import top.tigerest.tv.core.WallChoices
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.anime.AnimePoster
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.text
import top.tigerest.tv.core.with
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.anime.RailItem
import top.tigerest.tv.ui.anime.WallPage
import top.tigerest.tv.ui.anime.chooseSort

private fun Host.server(): EmbyClient = model.client.value ?: throw ServerException("登录已失效，请重新登录")

/** The works of a library whose lists the server keeps: any library that has no anime wall, or the anime wall switched off. */
internal class LibraryScreen(host: Host, private val library: JSONObject) : ListedScreen(host, library, library, ServerLibrary(library, false, host::server, host.model.search::items)) {
    /** Recordings lie in folders of their own as often as not. */
    override val folders get() = library.takeIf { it.text("CollectionType").let { type -> type == null || type == "homevideos" || type == "mixed" || type == "musicvideos" } }
    override fun create(): View = super.create().also {
        // A search made before the list of titles was there is made again with it.
        scope.launch { var late = false; model.search.ready.collect { ready -> if (ready && late && wall.query.value.search.isNotEmpty()) wall.retry(); late = !ready } }
    }
}

/** What a folder, a collection or a playlist holds, by name until another order is chosen; folders in it open the same way. */
internal class FolderScreen(host: Host, folder: JSONObject) : ListedScreen(host, null, folder, ServerLibrary(folder, true, host::server), LibrarySort.NAME)

/** Everything marked as a favorite, an episode under its series as on the home page. */
internal class FavoritesScreen(host: Host) : ListedScreen(host, null, HomeSummary.FAVORITES.library, LocalLibrary("部") {
    // The day a work came in is that of its newest episode.
    HomeData(host.server()).ordered(HomeSummary.FAVORITES.library, HomeOrder.RECENT, Int.MAX_VALUE).map { card -> if (card.addedAt.isEmpty()) card.item else card.item.with("DateCreated" to card.addedAt) }
}, LibrarySort.RECENT) {
    override val empty get() = "还没有收藏"
    override fun moves(change: UserDataChange) = change.userData.flag("IsFavorite") != wall.works.value?.cards.orEmpty().any { it.id == change.itemId || it.id in change.parents }
}

/**
 * A wall like that of the anime libraries for works the server lists and sorts. The filters are what the server knows of
 * the library, the cards follow the shape of its pictures, and what is chosen is kept for each library.
 */
internal abstract class ListedScreen(host: Host, library: JSONObject?, private val shown: JSONObject, source: LibrarySource, sort: LibrarySort = host.model.prefs.librarySort) : WallPage(host, library) {
    protected val wall = model.client.value?.session?.address.let { address ->
        val key = WallChoices.key(address.orEmpty(), if (library == null) "folder" else "list", shown.itemId)
        LibraryWall(source, shown, model.prefs.walls[key], sort, scope, { model.prefs.walls[key] = it })
    }
    override val name get() = ItemText.title(shown)
    /** Can be opened as the folders it is on the disk; null where that shows nothing else. */
    protected open val folders: JSONObject? get() = null
    protected open val empty get() = "这里还没有媒体"
    /** This change brings a work in or takes one out. */
    protected open fun moves(change: UserDataChange) = false

    final override lateinit var cards: LibraryCells; private set
    private val actions = ItemActions(this); private val searchable = source.searchable
    private val marks = FreshMarks(this, { wall.works.value?.cards.orEmpty().map { it.item } }, wall::update)
    /** What is drawn now, and the id of the card the focus is on. */
    private var works: LibraryWorks? = null; private var id: String? = null
    private val pointed = MutableStateFlow<LibraryCard?>(null)
    /** An answer lets itself be waited for; something was marked, or came in or went, since the works were read. */
    private var waiting = false; private var marked = false; private var moved = false
    /** The works again by themselves while there is only word that the server does not answer. */
    private val repeats: Repeats = repeats({ instead.tell(it) }) { wall.retry() }

    override fun create(): View = super.create().also { search.hint = "搜索片名"; tools(); follow() }
    override fun list(width: Int, gap: Int): RecyclerView.Adapter<*> = LibraryCells(ink, LibrarySort.RATING in wall.sorts, width, gap, model.images, column, ::address, ::focused, ::open, ::offer).also { cards = it }
    private fun address(picture: AnimePoster?, width: Int) = picture?.let { model.client.value?.imageUrl(it.itemId, it.type, it.tag, if (it.type == "Backdrop") 0 else null, width) }

    private fun follow() {
        scope.launch { wall.load.collect { load ->
            if (load is LibraryWall.Load.Loading) { repeats.stop(); instead(true) { wait("正在读取…") } }
            else if (load is LibraryWall.Load.Failed) { works = null; instead(true) { val again = "重试" to { repeats.viewer(); wall.retry() }; if (wall.query.value.filters.isEmpty()) say(load.message, again) else say(load.message, again, "清除筛选" to { wall.clear() }) }; tools(); repeats.failed(load.unanswered) }
            else repeats.through()
        } }
        scope.launch { wall.works.collect { if (it != null) arranged(it) } }
        scope.launch { wall.changed.collect { places -> cards.changed(places); counted(); if (place in places) arrived() } }
        scope.launch { wall.offers.collect { railed(); tools(); counted() } }
        scope.launch { wall.expanded.collect { railed() } }
        scope.launch { wall.look.collect { look -> if (look != null) { this@ListedScreen.look.text = "视图：" + look.title; grid.setItemSpacing(dp(if (look == LibraryLook.LIST) 3 else 12)); works?.takeIf { it.size > 0 }?.let { cards.submit(it, look); goTo(place) } } } }
        scope.launch { wall.busy.collectLatest { busy -> if (busy) delay(300); waiting = busy; counted() } }
        scope.launch { wall.trouble.collect(host::notice) }
        scope.launch { model.userData.collect { change -> marked = true; if (moves(change)) moved = true; if (onTop) { delay(SETTLE); revisit() } } }
        // While a key is held the bar waits: what passes by is not read. Nor does it blink on a card that is still on its way.
        scope.launch { pointed.collectLatest { card -> delay(if (card == null) 500 else 80); if (card == null) info.none() else info.show(card.face(false), card.info) } }
    }
    private fun revisit() { if (marked || moved) { val moved = moved; marked = false; this.moved = false; wall.revisit(true, moved) } else wall.revisit(false) }

    // What the server answers

    private fun tools() {
        val there = works != null; rail.visible(there && railAdapter.itemCount > 0); search.visible(searchable && (there || search.hasFocus())); look.visible(there); sorted()
        presetAdapter.submit(if (!there || works?.size == 0 && wall.query.value.run { filters.isEmpty() && search.isEmpty() }) emptyList() else wall.presets().map { AnimeOption(it.id, it.title, selected = it.isOn(wall.query.value)) })
    }
    /** What is found stands by how well it matches: a search has no order to choose. */
    private fun sorted() { val on = works != null && wall.query.value.search.isEmpty(); if (!on && sort.hasFocus()) look.requestFocus(); sort.visible(on); sort.text = "排序：" + wall.query.value.sort.title + SortDirection.arrow(wall.query.value.way) }
    private fun counted() { count.text = if (waiting && works != null) wall.countText() + " · 正在读取" else wall.countText() }
    private fun railed() {
        val works = works ?: return; val groups = wall.offers.value?.groups(wall.query.value); if (groups != null) railAdapter.submit(RailItem.of(groups, wall.expanded.value))
        // Folders have nothing to filter by; that is seen before the server has said so, and the page does not change under the viewer.
        val whole = groups?.isEmpty() ?: works.cards.let { cards -> cards.isNotEmpty() && cards.all { it.item.itemType == "Folder" } }
        spread(whole)?.let { cards.spread(it, whole); if (cards.size > 0) goTo(place) }
    }
    private fun arranged(fresh: LibraryWorks) {
        val before = works; works = fresh; searchFor(fresh.query.search); railed(); tools(); counted()
        val look = wall.look.value ?: LibraryLook.POSTERS; val chosen = (wall.offers.value ?: LibraryOffers.UNKNOWN).chosen(fresh.query)
        arrange(fresh.size, before?.query != fresh.query, fresh.indexOf(id), chosen,
            { if (chosen.isEmpty()) say(empty, "刷新" to { wall.retry() }) else if (fresh.query.filters.isEmpty()) say("没有找到「${fresh.query.search}」", "清除搜索" to { wall.clear() }) else say("没有符合这些条件的内容", "清除筛选" to { wall.clear() }) }) { cards.submit(fresh, look); true }
    }
    override fun arrived() { val card = works?.get(place); id = card?.id; cards.marked = place; pointed.value = card; wall.near(place) }

    // What is pressed

    override val searched get() = works?.query?.search
    override fun seek(text: String) = wall.search(text)
    override fun toggleGroup(id: String) = wall.toggleGroup(id)
    override fun toggle(id: String) = wall.toggle(id)
    override fun preset(preset: AnimeOption) { wall.presets().firstOrNull { it.id == preset.id }?.let(wall::choose)?.let(::jump) }
    override fun remove(condition: String) = wall.remove(condition)
    override fun clearFilters() = wall.clear()
    override fun chooseSort() { val now = wall.query.value; host.chooseSort(wall.sorts.map { it.title }, wall.sorts.indexOf(now.sort), now.way, { wall.setSort(wall.sorts[it]) }, wall::setDirection) }
    override fun chooseLook() {
        val folders = folders; val looks = LibraryLook.entries.map { Option(it.title, it.note) }
        host.choose("视图", if (folders == null) looks else looks + Option("按文件夹打开", "照硬盘上的文件夹一层一层看"), wall.look.value?.ordinal ?: 0) { if (it < looks.size) wall.setLook(LibraryLook.entries[it]) else if (folders != null) host.open(FolderScreen(host, folders)) }
    }
    private fun open(card: Int) { works?.get(card)?.let { openItem(it.item) } }
    override fun play(card: Int) { works?.get(card)?.let { actions.play(it.item) } }
    override fun offer(card: Int) {
        val work = works?.get(card) ?: return; val chosen = wall.query.value.filters
        val only = work.info.links.flatMap { group -> group.links.filter { it.id.isNotEmpty() && (it.id in chosen || it.title in wall.offers.value?.genres.orEmpty()) }.map { Option((if (it.id in chosen) "不再只看" else "只看") + group.title + "：" + it.title) to { wall.toggle(it.id) } } }
        val options = actions.offers(work.item) + only; host.choose(work.title, options.map { it.first }) { options[it].second() }
    }

    override fun shown(first: Boolean) { super.shown(first); marks.shown(true); wall.active(true); if (!first) revisit(); repeats.watch(true) }
    override fun hidden() { super.hidden(); marks.shown(false); wall.active(false); repeats.watch(false) }
    override fun background(on: Boolean) { wall.active(!on); if (!on) revisit(); repeats.watch(!on) }
    /** Back from a search shows the library again. */
    override fun back(): Boolean { if (wall.query.value.search.isEmpty()) return false; search.text.clear(); wall.search(""); return true }

    private companion object { /** The server has to have taken in what was just reported to it. */ const val SETTLE = 1200L }
}
