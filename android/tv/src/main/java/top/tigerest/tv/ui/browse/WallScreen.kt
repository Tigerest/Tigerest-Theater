package top.tigerest.tv.ui.browse

import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.widget.FrameLayout
import androidx.leanback.widget.OnChildViewHolderSelectedListener
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.itemId
import top.tigerest.tv.ui.*

/**
 * A wall of posters read page by page, under a title and a line of tools that scroll away with the first row. It keeps
 * the focus on the same poster whatever happens to the list, and always has something to put it on.
 */
abstract class WallScreen(host: Host) : Screen(host) {
    protected abstract val heading: String
    /** How many there are, under the title. */
    protected open fun count(shown: Int, total: Int) = "共 $total 项"
    /** The controls at the right of the title. */
    protected open fun tools(row: ToolRow) {}
    protected abstract suspend fun read(start: Int): ItemPage
    protected open val empty get() = "这里还没有媒体"
    /** Where the focus goes when there are neither posters nor a button. */
    protected open val refuge: View get() = row

    protected val client: EmbyClient get() = model.client.value ?: throw ServerException("登录已失效，请重新登录")
    protected val adapter = WorkAdapter(model, context.gridCardWidth(COLUMNS, GAP), near = ::readMore, bind = { card, item -> card.showIn(model, item) }) { openItem(it) }
    private val marks = FreshMarks(this) { listOf(adapter) }
    protected val wall = RowGrid(context, COLUMNS).apply { setItemSpacing(dp(GAP)) }
    protected val middle = Middle(context)
    private val counted = context.label(size = 13, color = Look.MUTED)
    private val wheel = context.spinner(18).apply { visible(false) }
    private val row = ToolRow(context) { if (adapter.itemCount > 0) wall else middle.offer }
    private lateinit var head: ScrollingHead
    private var reading: Job? = null
    protected val busy get() = reading?.isActive == true
    private var received = 0
    private var more = false
    private var retryAt = 0L

    override fun create(): View = FrameLayout(context).apply {
        clipChildren = false
        wall.setPadding(dp(Look.EDGE_X), dp(TOP), dp(Look.EDGE_X), dp(Look.EDGE_Y)); wall.adapter = adapter
        wall.addOnChildViewHolderSelectedListener(object : OnChildViewHolderSelectedListener() {
            // A whole page ahead: a held key passes twenty posters in the time of one answer.
            override fun onChildViewHolderSelected(parent: RecyclerView, child: RecyclerView.ViewHolder?, position: Int, subposition: Int) { if (position >= adapter.itemCount - PAGE) readMore() }
        })
        val line = context.row(12) { addView(context.label(heading, 22, bold = true).apply { maxWidth = dp(380) }); addView(counted); addView(wheel, linear(dp(18), dp(18))) }
        row.addView(line, linear(0, WRAP, 1f)); tools(row)
        addView(wall, frame()); addView(middle, frame()); addView(row, frame(MATCH, dp(40), Gravity.TOP).apply { setMargins(dp(Look.EDGE_X), dp(Look.EDGE_Y), dp(Look.EDGE_X), 0) })
        // The empty wall that waits for its posters fills the page: the tools are not "above" it by measure.
        wall.nextFocusUpId = refuge.apply { if (id == View.NO_ID) id = View.generateViewId() }.id
        head = ScrollingHead(wall, row)
    }
    override fun shown(first: Boolean) {
        head.follow(true); marks.shown(true)
        if (first) reload() else { settleFocus(); if (middle.says && adapter.itemCount == 0) reload() }
    }
    override fun hidden() { head.follow(false); marks.shown(false); calm() }

    /** Reads the wall from the start. [keep]: a quiet look for changes, the focus stays on its work; otherwise it begins at the top, and what is shown stays until the answer is there. */
    protected fun reload(keep: Boolean = false, then: () -> Unit = {}) {
        reading?.cancel()
        reading = scope.launch {
            // The wall itself holds the focus until it has posters.
            if (middle.button.hasFocus()) wall.requestFocus()
            middle.clear()
            val waiting = launch { delay(300); if (adapter.itemCount == 0) middle.wait(true) else wheel.visible(true) }
            try {
                val page = read(0)
                val place = wall.selectedPosition; val work = adapter.items.getOrNull(place)?.itemId
                received = page.items.size; take(page); adapter.submit(page.items)
                wall.selectedPosition = if (!keep) 0 else adapter.items.indexOfFirst { it.itemId == work }.takeIf { it >= 0 } ?: place.coerceIn(0, maxOf(0, adapter.itemCount - 1))
                if (adapter.itemCount == 0) nothing()
            } catch (error: CancellationException) { throw error } catch (error: Exception) {
                if (!keep) { adapter.submit(emptyList()); more = false; counted.text = ""; middle.say(words(error), "重试") { reload() } }
            } finally { waiting.cancel(); middle.wait(false); wheel.visible(false) }
            settleFocus(); then()
        }
    }
    /** Says that there is nothing. */
    protected open fun nothing() = middle.say(empty, "刷新") { reload() }

    private fun take(page: ItemPage) {
        more = page.items.isNotEmpty() && (page.total?.let { received < it } ?: (page.items.size >= PAGE))
        val total = page.total ?: received; counted.text = if (received == 0) "" else count(received, total)
    }
    private fun readMore() {
        if (!more || busy || android.os.SystemClock.uptimeMillis() < retryAt) return
        reading = scope.launch {
            val waiting = launch { delay(300); wheel.visible(true) }
            try {
                val page = read(received)
                received += page.items.size; take(page); adapter.submit(adapter.items + page.items)
                // Still close to the end, after a quick run or a page of works that were known already.
                wall.post { if (wall.selectedPosition >= adapter.itemCount - PAGE) readMore() }
            } catch (error: CancellationException) { throw error } catch (error: Exception) {
                // The posters read so far stay; the next step towards the end asks again.
                retryAt = android.os.SystemClock.uptimeMillis() + 3000; host.notice(words(error))
            } finally { waiting.cancel(); wheel.visible(false) }
        }
    }

    /** An empty wall can hold the focus but not show it. */
    private fun settleFocus() {
        if (adapter.itemCount == 0 && middle.says && (wall.hasFocus() || view.findFocus() == null)) (middle.offer ?: refuge).requestFocus()
    }
    protected fun toWall() { if (adapter.itemCount > 0) wall.requestFocus() }

    private var stepped = 0L
    private val calm = Runnable { calm() }
    private fun calm() { view.removeCallbacks(calm); model.images.rushing.value = false }

    override fun key(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_UP) calm()
        if (event.action != KeyEvent.ACTION_DOWN || !wall.hasFocus() || adapter.itemCount == 0) return false
        if (event.repeatCount > 0 && (event.keyCode == KeyEvent.KEYCODE_DPAD_DOWN || event.keyCode == KeyEvent.KEYCODE_DPAD_UP)) {
            // The system repeats a held key twenty times a second: too fast to read, and more than a slow box can lay out.
            if (event.eventTime - stepped < STEP) return true
            // A held key ends at the first row; the tools want a press of their own.
            if (event.keyCode == KeyEvent.KEYCODE_DPAD_UP && wall.selectedPosition < COLUMNS) return true
            if (event.repeatCount > 4) { model.images.rushing.value = true; view.removeCallbacks(calm); view.postDelayed(calm, 250) }
        }
        stepped = event.eventTime
        val at = wall.selectedPosition; val last = adapter.itemCount - 1
        when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_DOWN -> if (at + COLUMNS > last) {
                // At the end of what is there after a failure: nothing but this key asks again.
                if (more) readMore()
                // Over the gap of a last row that is not full: to its last poster.
                else if (at / COLUMNS < last / COLUMNS) { wall.setSelectedPositionSmooth(last); return true }
            }
            KeyEvent.KEYCODE_MENU -> { wall.selectedPosition = 0; if (!row.requestFocus()) wall.requestFocus(); return true }
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD, KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_PAGE_DOWN -> { wall.selectedPosition = minOf(last, at + JUMP); return true }
            KeyEvent.KEYCODE_MEDIA_REWIND, KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_PAGE_UP -> { wall.selectedPosition = maxOf(0, at - JUMP); return true }
        }
        return false
    }

    protected companion object {
        /** As many as on the Apple TV. A page is nine whole rows, so that a row is never waited for in part. */
        const val COLUMNS = 7; const val PAGE = COLUMNS * 9; const val GAP = 16
        private const val JUMP = COLUMNS * 4
        /** Milliseconds from row to row under a held key. */
        private const val STEP = 80L
        private const val TOP = 78
    }
}
