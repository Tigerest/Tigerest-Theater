package top.tigerest.tv.ui.browse

import android.view.View
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.HomeData
import top.tigerest.tv.core.HomeOrder
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.LibrarySort
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.text
import top.tigerest.tv.ui.*

/** A library as a wall of its works, in the order chosen, with a search of its own. */
class LibraryScreen(host: Host, private val library: JSONObject) : WallScreen(host) {
    override val heading get() = ItemText.title(library)
    private var sort = model.prefs.librarySort
    private val sorting: TvButton = TvButton(context, "") { chooseSort() }
    private val clearing: TvButton = TvButton(context, "清除搜索") { input.set("") }
    /** The keyboard's search key was pressed: the first poster gets the focus once it is there. */
    private var toResults = false
    private val input: SearchField = SearchField(this, "搜索这个媒体库", 450, ::search) { if (busy) toResults = true else toWall() }.apply { typed = { toResults = false } }
    override val refuge: View get() = input.view

    override fun tools(row: ToolRow) {
        sorting.text = "排序：" + sort.title; clearing.visible(false)
        row.addView(sorting, linear()); row.addView(input.view, linear(dp(236), dp(40)).apply { leftMargin = dp(12) }); row.addView(clearing, linear().apply { leftMargin = dp(12) })
        // A search made before the list of titles was there is made again with it.
        scope.launch { model.search.ready.collect { ready -> if (ready && input.term.isNotEmpty()) reload(keep = true) } }
    }
    private fun dp(value: Int) = context.dp(value)
    private fun search(term: String) {
        if (term.isEmpty() && clearing.hasFocus()) input.view.requestFocus()
        clearing.visible(term.isNotEmpty()); reload { if (toResults) { toResults = false; toWall() } }
    }
    private fun chooseSort() = host.choose("排序", LibrarySort.entries.map { Option(it.title) }, sort.ordinal) { at ->
        val next = LibrarySort.entries[at]
        if (next != sort) { sort = next; model.prefs.librarySort = next; sorting.text = "排序：" + next.title; reload() }
    }
    override suspend fun read(start: Int): ItemPage {
        val query = client.libraryQuery(library, start, PAGE, sort, input.term)
        return (if (input.term.isEmpty()) null else model.search.items(query)) ?: client.items(query)
    }
    override fun count(shown: Int, total: Int): String {
        val unit = if (library.text("CollectionType") in setOf("tvshows", "movies")) "部" else "项"
        // The count of a search grows until everything the server has was read.
        return if (input.term.isEmpty()) "共 $total $unit" else if (shown >= total) "找到 $total $unit" else "找到 $total $unit 以上"
    }
    override fun nothing() { if (input.term.isEmpty()) super.nothing() else middle.say("没有找到「${input.term}」", null) }
    override fun hidden() { super.hidden(); input.hideKeyboard() }
    /** Back from a search shows the library again. */
    override fun back(): Boolean { if (input.term.isEmpty()) return false; input.set(""); return true }
}

/** What a folder, a collection or a playlist holds; folders in it open the same way. */
class FolderScreen(host: Host, private val folder: JSONObject) : WallScreen(host) {
    override val heading get() = ItemText.title(folder)
    override suspend fun read(start: Int) = client.children(folder.itemId, start, PAGE)
}

/** Everything marked as a favorite, an episode under its series as on the home page. */
class FavoritesScreen(host: Host) : WallScreen(host) {
    override val heading get() = HomeSummary.FAVORITES.title
    override val empty get() = "还没有收藏"
    override fun count(shown: Int, total: Int) = "共 $total 部"
    private var changed = false
    init { scope.launch { model.userData.collect { change -> if (concerns(change)) changed = true } } }
    private fun concerns(change: UserDataChange) = change.userData.flag("IsFavorite") != adapter.items.any { it.itemId == change.itemId || it.itemId in change.parents }
    override fun shown(first: Boolean) { super.shown(first); if (changed) { changed = false; if (!first) reload(keep = true) } }
    override suspend fun read(start: Int): ItemPage { val all = HomeData(client).ordered(HomeSummary.FAVORITES.library, HomeOrder.RECENT, Int.MAX_VALUE).map { it.item }; return ItemPage(all, all.size) }
}
