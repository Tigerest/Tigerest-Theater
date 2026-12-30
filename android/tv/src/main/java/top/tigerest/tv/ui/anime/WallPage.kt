package top.tigerest.tv.ui.anime

import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextUtils
import android.text.TextWatcher
import android.util.TypedValue
import android.view.KeyEvent
import android.view.View
import android.view.View.FOCUS_DOWN
import android.view.View.FOCUS_LEFT
import android.view.View.FOCUS_RIGHT
import android.view.View.FOCUS_UP
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.doOnNextLayout
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemName
import top.tigerest.tv.core.text
import top.tigerest.tv.ui.*

/** What the page asks of the list of its cards: how many places it has, and in which line and column one of them is. */
internal interface WallCards {
    val size: Int
    /** The first line that takes the focus. */ val first: Int
    fun lineOf(card: Int): Int
    fun columnOf(card: Int): Int
    /** So many cards further is a leap of the fast keys. */ val leap: Int
    /** The height in pixels of the tallest line: as much of the list is made under its lower edge. */ val ahead: Int
}

/**
 * A wall of works drawn for the remote: a bar of controls, the filters as a rail on the left, shortcuts and the conditions
 * in force over the cards, and under them what is known of the card with the focus. Here is where the focus goes and what
 * the keys do; what is shown, and what a choice means, is the business of the page made from it.
 */
internal abstract class WallPage(host: Host, /** The library shown; null for a page that is none, and has no other to change to. */ private val library: JSONObject?) : Screen(host) {
    protected val ink = Ink(context); protected val column = Column()
    protected lateinit var parts: Parts; private set
    protected lateinit var bar: LinearLayout; private set
    private lateinit var body: View
    protected lateinit var rail: PartList; private set
    protected lateinit var presets: PartRow; private set
    protected lateinit var chosen: PartRow; private set
    protected lateinit var grid: PartList; private set
    protected lateinit var instead: Instead; private set
    protected lateinit var info: InfoBar; private set
    protected lateinit var count: TextView; private set
    protected lateinit var search: EditText; private set
    protected lateinit var sort: TvButton; private set
    protected lateinit var look: TvButton; private set
    protected lateinit var railAdapter: RailAdapter; private set
    protected lateinit var presetAdapter: PillAdapter; private set
    protected lateinit var chosenAdapter: PillAdapter; private set

    /** The place of the card the focus is on, or comes back to. */
    protected var place = 0
    /** The viewer has moved among the cards: a wall that grows then stays on the card, before that at its beginning. */
    protected var touched = false
    protected var onTop = false; private set
    /** A search just sent off: its first hit gets the focus. */
    private var sought: String? = null
    private var typing: Job? = null; private var switching: Job? = null
    protected fun dp(value: Number) = context.dp(value)

    protected abstract val name: String
    protected abstract val cards: WallCards
    /** Makes the list of cards for this width in pixels, with [gap] between two of them. */
    protected abstract fun list(width: Int, gap: Int): RecyclerView.Adapter<*>
    /** The buttons behind that of the view. */
    protected open fun more(): List<View> = emptyList()
    protected abstract fun toggleGroup(id: String)
    protected abstract fun toggle(id: String)
    protected open fun tagMode(id: String) {}
    protected abstract fun preset(preset: AnimeOption)
    protected abstract fun remove(condition: String)
    protected abstract fun clearFilters()
    protected abstract fun seek(text: String)
    /** What the cards shown were searched for. */
    protected abstract val searched: String?
    protected abstract fun chooseSort()
    protected abstract fun chooseLook()
    /** The focus came to the card at [place]. */
    protected abstract fun arrived()
    /** The menu key, or a long press. */
    protected abstract fun offer(card: Int)
    protected abstract fun play(card: Int)

    override fun create(): View {
        val title = if (library == null) context.label(name, 15, bold = true).apply { setPadding(dp(4), 0, dp(4), 0) } else context.pill("$name ▾", 15) { chooseLibrary() }.apply { contentDescription = "片库：$name" }
        title.maxWidth = dp(190)
        count = context.label(size = 11, color = Look.MUTED).apply { setPadding(dp(4), 0, dp(4), 0) }
        search = context.field("", InputType.TYPE_CLASS_TEXT, EditorInfo.IME_ACTION_SEARCH).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_DIP, 12.5f); setPadding(dp(12), dp(6), dp(12), dp(6)); filters = arrayOf(InputFilter.LengthFilter(80)); ellipsize = TextUtils.TruncateAt.END
            setOnEditorActionListener { _, _, event -> if (event == null || event.action == KeyEvent.ACTION_DOWN) submit(); true }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable) { if (!hasFocus()) return; typing?.cancel(); typing = scope.launch { delay(TYPED); seek(s.toString().trim()) } }
            })
        }
        sort = context.pill("") { chooseSort() }; look = context.pill("") { chooseLook() }
        bar = context.row(8) { addView(title); addView(count, linear(0, WRAP, 1f)); addView(search, linear(dp(168), WRAP)); addView(sort); addView(look); more().forEach(::addView) }
        val railWidth = dp(RAIL) - 2 * dp(4)
        railAdapter = RailAdapter(ink, railWidth, ::toggleGroup, ::toggle, ::tagMode)
        rail = PartList(context).apply { setPadding(dp(4), dp(5), dp(4), dp(5)); setItemSpacing(dp(1)); background = round(0xFF151922.toInt(), dp(8).toFloat()); setItemViewCacheSize(8); recycledViewPool.setMaxRecycledViews(2, 24); adapter = railAdapter }
        presetAdapter = PillAdapter({ if (it.count == null) it.title else "${it.title}  ${it.count}" }, ::preset); chosenAdapter = PillAdapter({ if (it.id == CLEAR) it.title else it.title + "  ✕" }) { if (it.id == CLEAR) clearFilters() else remove(it.id) }
        presets = PartRow(context, dp(29)).apply { setPadding(dp(8), dp(3), dp(8), dp(3)); adapter = presetAdapter }
        chosen = PartRow(context, dp(28)).apply { setPadding(dp(8), dp(2), dp(8), dp(3)); adapter = chosenAdapter; visible(false) }

        val side = dp(SIDE); val gap = dp(12); val made = list(room(false), gap)
        grid = PartList(context, cards.ahead) { cards.first }.apply { setPadding(side, dp(12), side, dp(10)); setItemSpacing(gap); setItemViewCacheSize(3); adapter = made; visible(false) }
        instead = Instead(context, scope); info = InfoBar(ink)
        body = context.column {
            addView(presets, linear(MATCH, dp(35))); addView(chosen, linear(MATCH, dp(33))); addView(grid.stage(instead), linear(MATCH, 0, 1f)); addView(info, linear(MATCH, dp(InfoBar.HEIGHT)).apply { setMargins(side, dp(6), side, 0) })
        }
        parts = Parts(context).apply {
            addBar(bar)
            addView(rail, frame(dp(RAIL), MATCH).apply { setMargins(dp(Look.EDGE_X), dp(64), 0, dp(Look.EDGE_Y)) })
            addView(body, frame().apply { setMargins(left(false), dp(61), dp(Look.EDGE_X) - side, dp(Look.EDGE_Y)) })
            beyond = ::beyond; entry = ::content
        }
        info.none(); return parts
    }
    private fun left(whole: Boolean) = dp(if (whole) Look.EDGE_X - SIDE else Look.EDGE_X + RAIL + 6)
    private fun room(whole: Boolean) = context.resources.displayMetrics.widthPixels - left(whole) - dp(Look.EDGE_X + SIDE)
    /** Where there is nothing to filter by, the cards get the place of the rail too. Answers their new width when it changes. */
    protected fun spread(whole: Boolean): Int? {
        val now = body.layoutParams as FrameLayout.LayoutParams; if (now.leftMargin == left(whole)) return null
        now.leftMargin = left(whole); body.layoutParams = now; return room(whole)
    }

    // What is shown

    /** Sets the text of a search that was not typed here: a shortcut clears the search, and so does 清除. */
    protected fun searchFor(text: String) { if (!search.hasFocus() && search.text.toString().trim() != text) search.setText(text) }
    /**
     * Puts an answer on the page. Another question ([asked]) starts at the top of its answer, unless it was put on a card
     * that is still there ([found], else -1). What the library itself brings leaves the focus on its card, or in its place
     * when the card is gone. [submit] hands the cards to the list and says whether they stand in other places now.
     */
    protected fun arrange(size: Int, asked: Boolean, found: Int, conditions: List<AnimeOption>, nothing: Instead.() -> Unit, submit: () -> Boolean) {
        val all = if (conditions.isEmpty()) emptyList() else conditions + AnimeOption(CLEAR, "清除筛选"); val left = chosen.hasFocus() && all.isEmpty()
        if (asked && !grid.hasFocus()) touched = false
        val at = if (!touched) 0 else if (found >= 0) found else if (asked) 0 else place.coerceIn(0, maxOf(0, size - 1))
        if (size == 0) { place = 0; instead(true, nothing); submit(); arrived() }
        else { val moved = submit() || at != place; place = at; arrived(); instead(false); if (moved) goTo(at) }
        // The row goes when nothing is chosen any more; the focus leaves it first.
        if (left) (content() ?: presets.takeIf { presetAdapter.itemCount > 0 } ?: bar).requestFocus()
        chosenAdapter.submit(all); chosen.visible(all.isNotEmpty())
        if (sought != null && sought == searched) { sought = null; if (size > 0 && search.hasFocus()) grid.requestFocus() }
    }
    /** Puts the words in the place of the list, or the list in theirs, and hands the focus over. */
    protected fun instead(on: Boolean, say: Instead.() -> Unit = {}) {
        val lost = onTop && parts.findFocus() == null
        if (on) { instead.visible(true); instead.say(); if (grid.hasFocus() || lost) (content(true) ?: bar).requestFocus(); grid.visible(false); info.none() }
        else { grid.visible(true); if (instead.hasFocus() || lost) grid.requestFocus(); instead.done(); instead.visible(false) }
    }

    // Where the focus goes

    /** The list or what stands in its place, when it takes the focus. */
    private fun content(words: Boolean = instead.visibility == View.VISIBLE): View? = if (words) instead.takeIf { it.hasFocusable() } else grid
    private fun beyond(direction: Int): View? {
        val from = parts.findFocus() ?: return null; val filters = rail.takeIf { it.visibility == View.VISIBLE && railAdapter.itemCount > 0 }; val short = presets.takeIf { presetAdapter.itemCount > 0 }
        return when {
            bar.hasFocus() -> when (direction) { FOCUS_DOWN -> short ?: content(); FOCUS_LEFT, FOCUS_RIGHT -> bar.beside(direction); else -> null }
            // A held key stops at the end of a list instead of running on through the page.
            rail.hasFocus() -> when (direction) { FOCUS_RIGHT -> content() ?: presets; FOCUS_UP -> if (parts.held) null else bar.nearest(from); else -> null }
            presets.hasFocus() -> when (direction) { FOCUS_UP -> bar.nearest(from); FOCUS_DOWN -> if (chosen.visibility == View.VISIBLE) chosen else content(); FOCUS_LEFT -> filters; else -> null }
            chosen.hasFocus() -> when (direction) { FOCUS_UP -> short ?: bar.nearest(from); FOCUS_DOWN -> content(); FOCUS_LEFT -> filters; else -> null }
            instead.hasFocus() && instead.beside(direction) != null -> instead.beside(direction)
            parts.held -> null
            direction == FOCUS_UP -> if (chosen.visibility == View.VISIBLE) chosen else short ?: bar.nearest(from)
            direction == FOCUS_LEFT -> filters
            else -> null
        }
    }
    /** The list says that the focus is on this card. */
    protected fun focused(at: Int) { if (at !in 0 until cards.size) return; place = at; column.at = cards.columnOf(at); arrived() }
    /** Puts the list on a card, and the focus too when it is in there. */
    protected fun goTo(at: Int) {
        if (at !in 0 until cards.size) return
        column.at = cards.columnOf(at); grid.selectedPosition = cards.lineOf(at)
        if (grid.isLayoutRequested) grid.doOnNextLayout { settle() } else settle()
    }
    /** A line that stayed under the focus may hold another card in that column now. */
    private fun settle() {
        if (!onTop || !grid.hasFocus() || grid.hasPendingAdapterUpdates() || place !in 0 until cards.size) return
        val line = grid.findViewHolderForAdapterPosition(cards.lineOf(place))?.itemView ?: return
        val cell = if (line is CellRow<*>) line.cells[column.at.coerceIn(line.cells.indices)] else line
        if (!cell.hasFocus()) cell.requestFocus()
    }
    /** Brings a card and the focus together, wherever the focus was: 随机一部. */
    protected fun jump(at: Int) { touched = true; place = at; arrived(); goTo(at); grid.requestFocus() }

    // What is pressed

    private fun submit() {
        typing?.cancel(); val text = search.text.toString().trim()
        context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(search.windowToken, 0)
        if (text.isNotEmpty() && searched != text) sought = text else if (text.isNotEmpty() && cards.size > 0) grid.requestFocus()
        seek(text)
    }
    /** The other libraries of the server; one takes this page's place. */
    private fun chooseLibrary() {
        if (switching?.isActive == true) return
        switching = scope.launch {
            val all = try { model.client.value?.libraries().orEmpty().filter { it.itemId.isNotEmpty() && (it.text("CollectionType") !in UNSEEN || it.itemId == library?.itemId) } } catch (error: CancellationException) { throw error } catch (error: ServerException) { host.notice(error.message.orEmpty()); return@launch }
            if (onTop && all.isNotEmpty()) host.choose("片库", all.map { Option(it.itemName) }, all.indexOfFirst { it.itemId == library?.itemId }) { if (all[it].itemId != library?.itemId) host.replace(Pages.library(host, all[it])) }
        }
    }

    private var stepped = 0L
    private val calm = Runnable { calm() }
    private fun calm() { parts.removeCallbacks(calm); model.images.rushing.value = false }
    /** A held key goes from row to row no faster than a slow box can lay them out, and the pictures of what only rushes by are not asked for. */
    private fun tooSoon(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_UP) calm()
        if (event.action != KeyEvent.ACTION_DOWN || event.keyCode != KeyEvent.KEYCODE_DPAD_DOWN && event.keyCode != KeyEvent.KEYCODE_DPAD_UP || !grid.hasFocus()) return false
        if (event.repeatCount > 0 && event.eventTime - stepped < STEP) return true
        if (event.repeatCount > 4) { model.images.rushing.value = true; parts.removeCallbacks(calm); parts.postDelayed(calm, 250) }
        stepped = event.eventTime; return false
    }

    override fun key(event: KeyEvent): Boolean {
        if (tooSoon(event)) return true
        val down = event.action == KeyEvent.ACTION_DOWN; parts.held = down && event.repeatCount > 0
        val here = grid.hasFocus() && place in 0 until cards.size; if (here && down) touched = true
        val once = down && event.repeatCount == 0
        when (event.keyCode) {
            KeyEvent.KEYCODE_MENU -> { if (!here) return false; if (once) offer(place) }
            KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> { if (!here) return false; if (once) play(place) }
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD, KeyEvent.KEYCODE_CHANNEL_DOWN, KeyEvent.KEYCODE_PAGE_DOWN -> { if (!here) return false; if (once) jump(minOf(cards.size - 1, place + cards.leap)) }
            KeyEvent.KEYCODE_MEDIA_REWIND, KeyEvent.KEYCODE_CHANNEL_UP, KeyEvent.KEYCODE_PAGE_UP -> { if (!here) return false; if (once) jump(maxOf(0, place - cards.leap)) }
            else -> return false
        }
        return true
    }
    override fun shown(first: Boolean) { onTop = true; if (!first) { if (grid.isLayoutRequested) grid.doOnNextLayout { settle() } else settle() } }
    override fun hidden() { onTop = false; calm() }

    protected companion object {
        /** The rail's width in dp. */
        const val RAIL = 158; /** What a card with the focus grows by. */ private const val SIDE = 8
        private const val CLEAR = "clear"
        /** Milliseconds from row to row under a held key, and from the last letter to the search. */
        private const val STEP = 80L; private const val TYPED = 400L
        /** Libraries without works to watch. */
        val UNSEEN = setOf("music", "books", "photos", "livetv", "playlists", "audiobooks", "games")
    }
}
