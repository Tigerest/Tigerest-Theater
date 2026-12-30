package top.tigerest.tv.ui.search

import android.os.SystemClock
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.leanback.widget.HorizontalGridView
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import top.tigerest.theater.Repeats
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.ServerKind
import top.tigerest.tv.core.itemType
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.browse.FreshMarks
import top.tigerest.tv.ui.browse.Middle
import top.tigerest.tv.ui.browse.RowGrid
import top.tigerest.tv.ui.browse.ScrollingHead
import top.tigerest.tv.ui.browse.SearchField
import top.tigerest.tv.ui.browse.ToolRow
import top.tigerest.tv.ui.browse.openItem
import top.tigerest.tv.ui.browse.showIn
import top.tigerest.tv.ui.browse.words

/**
 * The works of the whole server by name: what the server finds and what the list of titles on the device finds, in a row
 * for each kind, so that one press down reaches the next kind however many works the first one has.
 */
class SearchScreen(host: Host) : Screen(host) {
    private enum class Kind(val title: String, vararg val types: String) { SERIES("剧集", "Series"), MOVIE("电影", "Movie"), SET("合集", "BoxSet"), VIDEO("视频", "Video", "MusicVideo"), EPISODE("单集", "Episode") }
    /** One request of a search, read page by page: the works, or the episodes. */
    private inner class Source(val types: String, val limit: Int) {
        var received = 0; var more = false
        private var reading: Job? = null
        private var retryAt = 0L
        fun reset() { reading?.cancel(); received = 0; more = false; retryAt = 0 }
        fun readMore() {
            if (!more || searching?.isActive == true || reading?.isActive == true || SystemClock.uptimeMillis() < retryAt) return
            reading = scope.launch {
                try { add(read().items) } catch (error: CancellationException) { throw error }
                catch (error: Exception) { retryAt = SystemClock.uptimeMillis() + 3000; host.notice(words(error)) }
            }
        }
        suspend fun read(): ItemPage {
            val client = model.client.value ?: throw ServerException("登录已失效，请重新登录")
            val query = mapOf("SearchTerm" to input.term, "Recursive" to "true", "IncludeItemTypes" to types, "StartIndex" to "$received", "Limit" to "$limit", "SortBy" to "SortName", "SortOrder" to "Ascending",
                "EnableTotalRecordCount" to "true", "Fields" to EmbyClient.LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true")
            val page = model.search.items(query) ?: client.items(query)
            received += page.items.size; more = page.items.isNotEmpty() && (page.total?.let { received < it } ?: (page.items.size >= limit))
            return page
        }
    }
    private inner class Row(val kind: Kind) {
        val wide = kind == Kind.EPISODE
        val source = if (kind == Kind.EPISODE) episodes else works
        val adapter = WorkAdapter(model, context.dp(if (wide) 196 else 112), wide, near = source::readMore, bind = { card, item -> card.showIn(model, item, wide) }) { open(it) }
        var grid: HorizontalGridView? = null
        fun view(): View = context.column {
            clipChildren = false
            addView(context.label(kind.title, 16, bold = true).apply { setPadding(dp(Look.EDGE_X), 0, 0, dp(12)) })
            addView(HorizontalGridView(context).apply {
                grid = this; setItemSpacing(dp(16)); setPadding(dp(Look.EDGE_X), 0, dp(Look.EDGE_X), 0); clipChildren = false; clipToPadding = false; setHasFixedSize(true); itemAnimator = null; adapter = this@Row.adapter
            }, linear(MATCH, dp(if (wide) 196 * 9 / 16 + 46 else 168 + 46)))
            layoutParams = ViewGroup.LayoutParams(MATCH, WRAP)
        }
    }
    private class Holder(view: View) : RecyclerView.ViewHolder(view)

    private var toResults = false
    private val input: SearchField = SearchField(this, "搜索片名", 350, ::search) { if (searching?.isActive == true) toResults = true else toResult(); remember() }.apply { typed = { toResults = false } }
    private val works = Source("Series,Movie,BoxSet,Video,MusicVideo", 100)
    private val episodes = Source("Episode", 40)
    private val rows = Kind.entries.map(::Row)
    private var shown = emptyList<Row>()
    private var searching: Job? = null
    private val middle = Middle(context)
    private val wheel = context.spinner(20).apply { visible(false) }
    /** The search again by itself while there is only word that the server does not answer. */
    private val repeats: Repeats = repeats({ middle.tell(it) }) { search(input.term) }
    private val marks = FreshMarks(this) { rows.map { it.adapter } }
    private val list = RowGrid(context).apply { setItemSpacing(dp(14)); setPadding(0, dp(88), 0, dp(Look.EDGE_Y)); setItemViewCacheSize(Kind.entries.size) }
    private val kinds = object : RecyclerView.Adapter<Holder>() {
        init { setHasStableIds(true) }
        override fun getItemCount() = shown.size
        override fun getItemId(position: Int) = shown[position].kind.ordinal.toLong()
        // Every kind has a view of its own, which keeps its place in the row.
        override fun getItemViewType(position: Int) = shown[position].kind.ordinal
        override fun onCreateViewHolder(parent: ViewGroup, type: Int) = Holder(rows[type].view())
        override fun onBindViewHolder(holder: Holder, position: Int) {}
    }
    private val recent = HorizontalGridView(context).apply { setItemSpacing(dp(10)); setPadding(dp(Look.EDGE_X), dp(6), dp(Look.EDGE_X), dp(6)); clipToPadding = false; clipChildren = false; setRowHeight(WRAP); itemAnimator = null }
    private val before = context.column(8) {
        addView(context.label("最近搜索", 13, Look.MUTED).apply { setPadding(dp(Look.EDGE_X), 0, 0, 0) }); addView(recent, linear(MATCH, dp(50))); visible(false)
    }
    private val row = ToolRow(context) { if (shown.isNotEmpty()) list else if (before.visibility == View.VISIBLE) recent else middle.offer }
    private val head = ScrollingHead(list, row)

    override fun create(): View = FrameLayout(context).apply {
        clipChildren = false; list.adapter = kinds
        addView(list, frame()); addView(middle, frame()); addView(before, frame(MATCH, WRAP).apply { topMargin = dp(84) })
        row.addView(input.view, linear(dp(560), dp(44))); row.addView(wheel, linear(dp(20), dp(20)).apply { leftMargin = dp(16) })
        addView(row, frame(MATCH, WRAP, Gravity.TOP).apply { setMargins(dp(Look.EDGE_X), dp(Look.EDGE_Y), dp(Look.EDGE_X), 0) })
        // The first search may be older than the list of titles.
        scope.launch { model.search.ready.collect { ready -> if (ready && input.term.isNotEmpty() && searching?.isActive != true && list.isShown && !list.hasFocus()) search(input.term) } }
    }
    override fun shown(first: Boolean) {
        head.follow(true); marks.shown(true)
        if (first) { input.view.requestFocus(); input.showKeyboard(); showBefore() }
        repeats.watch(true)
    }
    override fun hidden() { head.follow(false); marks.shown(false); input.hideKeyboard(); repeats.watch(false) }
    override fun background(on: Boolean) = repeats.watch(!on)

    private fun open(item: JSONObject) { remember(); openItem(item) }
    private fun remember() { val term = input.term; if (term.isNotEmpty()) model.scope.launch { model.search.remember(term) } }
    private fun showBefore() = scope.launch {
        val terms = model.search.recent()
        if (input.term.isNotEmpty()) return@launch
        recent.adapter = object : RecyclerView.Adapter<Holder>() {
            override fun getItemCount() = terms.size + 1
            override fun getItemViewType(position: Int) = if (position < terms.size) 0 else 1
            override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder { lateinit var holder: Holder; holder = Holder(TvButton(context, "清除记录") { pick(terms.getOrNull(holder.bindingAdapterPosition)) }); return holder }
            override fun onBindViewHolder(holder: Holder, position: Int) { if (position < terms.size) (holder.itemView as TextView).text = terms[position] }
        }
        before.visible(terms.isNotEmpty())
        if (terms.isEmpty()) middle.say(if (model.client.value?.session?.kind == ServerKind.EMBY) "片名的任何一段都可以，也可以输入拼音或首字母" else "输入片名开始搜索", null)
    }
    private fun pick(term: String?) {
        input.view.requestFocus()
        if (term != null) { toResults = true; input.set(term) } else scope.launch { model.search.remember(null); before.visible(false); showBefore() }
    }

    private fun search(term: String) {
        searching?.cancel(); works.reset(); episodes.reset(); repeats.stop()
        searching = scope.launch {
            if (term.isEmpty()) { show(emptyList(), emptyList()); wheel.visible(false); middle.clear(); showBefore(); return@launch }
            before.visible(false)
            val waiting = launch { delay(300); wheel.visible(true) }
            try {
                supervisorScope {
                    // The episodes are the smaller help: without them the works show all the same.
                    val late = async { try { episodes.read().items } catch (error: CancellationException) { throw error } catch (_: Exception) { episodes.more = false; emptyList() } }
                    val found = works.read().items
                    val soon = withTimeoutOrNull(400) { late.await() }
                    if (middle.button.hasFocus()) input.view.requestFocus()
                    middle.clear(); repeats.through(); show(found, soon.orEmpty())
                    if (soon == null) add(late.await())
                }
                if (shown.isEmpty()) middle.say("没有找到「$term」", null)
            } catch (error: CancellationException) { throw error } catch (error: Exception) {
                show(emptyList(), emptyList()); middle.say(words(error), "重试") { repeats.viewer(); search(input.term) }; repeats.failed((error as? ServerException)?.unanswered == true)
            } finally { waiting.cancel(); wheel.visible(false) }
            if (toResults) { toResults = false; toResult() }
        }
    }
    private fun toResult() { if (shown.isNotEmpty()) list.requestFocus() }
    /** New results, from the first of every row. */
    private fun show(found: List<JSONObject>, episodes: List<JSONObject>) {
        val byKind = (found + episodes).groupBy { item -> Kind.entries.firstOrNull { item.itemType in it.types } }
        for (row in rows) { row.adapter.submit(byKind[row.kind].orEmpty()); row.grid?.selectedPosition = 0 }
        shown = rows.filter { it.adapter.itemCount > 0 }; kinds.notifyDataSetChanged(); list.selectedPosition = 0
    }
    /** More of the same search; a kind that was not there gets its row. */
    private fun add(found: List<JSONObject>) {
        for ((kind, items) in found.groupBy { item -> Kind.entries.firstOrNull { item.itemType in it.types } }) {
            val row = rows.firstOrNull { it.kind == kind } ?: continue; val fresh = row.adapter.itemCount == 0
            row.adapter.submit(row.adapter.items + items)
            if (fresh) { shown = rows.filter { it.adapter.itemCount > 0 }; kinds.notifyItemInserted(shown.indexOf(row)) }
        }
    }

    /** At the end of a row after a failure nothing but this key asks for the rest. */
    override fun key(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.keyCode == KeyEvent.KEYCODE_DPAD_RIGHT) rows.firstOrNull { it.grid?.hasFocus() == true }?.let { if (it.grid!!.selectedPosition == it.adapter.itemCount - 1) it.source.readMore() }
        return false
    }
}
