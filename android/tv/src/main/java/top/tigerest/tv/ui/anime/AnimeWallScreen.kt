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
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.doOnNextLayout
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.anime.AnimeArrangement
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.anime.AnimeTagMode
import top.tigerest.tv.core.anime.AnimeWallCard
import top.tigerest.tv.core.anime.AnimeWallLayout
import top.tigerest.tv.core.anime.AnimeWallLoad
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemName
import top.tigerest.tv.core.text
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.browse.LibraryScreen

/**
 * The anime wall of one library, drawn for the remote: the filters are a rail on the left, the focus on a card brings up
 * the info bar, and a long press on a card offers what the info bar names. It draws what [top.tigerest.tv.core.anime.AnimeWall]
 * holds and decides nothing itself but where the focus goes.
 */
class AnimeWallScreen(host: Host, private val library: JSONObject) : Screen(host) {
    private val opened = model.anime.open(library, scope)
    private val wall get() = opened!!
    private val ink = Ink(context); private val column = Column(); private val actions by lazy { CardActions(this, wall) }
    private lateinit var parts: Parts; private lateinit var bar: LinearLayout; private lateinit var rail: PartList; private lateinit var presets: PartRow; private lateinit var chosen: PartRow
    private lateinit var grid: PartList; private lateinit var instead: Instead; private lateinit var info: InfoBar
    private lateinit var count: TextView; private lateinit var search: EditText; private lateinit var sort: TvButton; private lateinit var look: TvButton; private lateinit var week: TvButton
    private lateinit var railAdapter: RailAdapter; private lateinit var presetAdapter: PillAdapter; private lateinit var chosenAdapter: PillAdapter; private lateinit var cards: WallAdapter

    /** What is drawn now. */
    private var shown: AnimeArrangement? = null
    /** The card the focus is on, or comes back to: its place in the list and its id. */
    private var place = 0; private var id: String? = null
    /** The viewer has moved among the cards: a wall that grows then stays on the card, before that at its beginning. */
    private var touched = false
    private var onTop = false
    private fun dp(value: Number) = context.dp(value)
    /** A search just sent off: its first hit gets the focus. */
    private var sought: String? = null
    private var typing: Job? = null; private var switching: Job? = null

    override fun create(): View {
        if (opened == null) return View(context)
        val libraryName = context.pill(wall.libraryName.ifEmpty { "片库" } + " ▾", 15) { chooseLibrary() }.apply { maxWidth = dp(190); contentDescription = "片库：" + wall.libraryName }
        count = context.label(size = 11, color = Look.MUTED).apply { setPadding(dp(4), 0, dp(4), 0) }
        search = context.field("", InputType.TYPE_CLASS_TEXT, EditorInfo.IME_ACTION_SEARCH).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_DIP, 12.5f); setPadding(dp(12), dp(6), dp(12), dp(6)); filters = arrayOf(InputFilter.LengthFilter(80)); ellipsize = TextUtils.TruncateAt.END
            setOnEditorActionListener { _, _, event -> if (event == null || event.action == KeyEvent.ACTION_DOWN) submit(); true }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable) { if (!hasFocus()) return; typing?.cancel(); typing = scope.launch { delay(400); wall.search(s.toString()) } }
            })
        }
        sort = context.pill("") { chooseSort() }; look = context.pill("") { chooseLook() }; week = context.pill("") { host.open(AnimeScheduleScreen(host, wall)) }
        bar = context.row(8) {
            addView(libraryName); addView(count, linear(0, WRAP, 1f)); addView(search, linear(dp(168), WRAP)); addView(sort); addView(look); addView(week)
        }
        val railWidth = dp(RAIL) - 2 * dp(4)
        railAdapter = RailAdapter(ink, railWidth, { wall.toggleGroup(it) }, { wall.toggle(it) }) { mode -> AnimeTagMode.entries.firstOrNull { it.id == mode }?.let(wall::setTagMode) }
        rail = PartList(context).apply { setPadding(dp(4), dp(5), dp(4), dp(5)); setItemSpacing(dp(1)); background = round(0xFF151922.toInt(), dp(8).toFloat()); setItemViewCacheSize(8); recycledViewPool.setMaxRecycledViews(2, 24); adapter = railAdapter }
        presetAdapter = PillAdapter({ if (it.count == null) it.title else "${it.title}  ${it.count}" }, ::choosePreset); chosenAdapter = PillAdapter({ if (it.id == CLEAR) it.title else it.title + "  ✕" }) { if (it.id == CLEAR) wall.clearFilters() else wall.remove(it.id) }
        presets = PartRow(context, dp(29)).apply { setPadding(dp(8), dp(3), dp(8), dp(3)); adapter = presetAdapter }
        chosen = PartRow(context, dp(28)).apply { setPadding(dp(8), dp(2), dp(8), dp(3)); adapter = chosenAdapter; visible(false) }

        val side = dp(8); val gap = dp(12); val left = dp(Look.EDGE_X + RAIL + 6); val right = dp(Look.EDGE_X) - side
        val picture = (context.resources.displayMetrics.widthPixels - left - right - 2 * side - (WallAdapter.COLUMNS - 1) * gap) / WallAdapter.COLUMNS
        cards = WallAdapter(ink, picture, gap, model.images, column, wall::imageUrl, ::focused, actions::open, actions::offer)
        grid = PartList(context, PosterCell.height(ink, picture)) { cards.first }.apply {
            setPadding(side, dp(12), side, dp(10)); setItemSpacing(gap); setItemViewCacheSize(3); recycledViewPool.setMaxRecycledViews(WallAdapter.WORK, 24)
            adapter = cards; visible(false)
        }
        instead = Instead(context, scope); info = InfoBar(ink)
        val body = context.column {
            addView(presets, linear(MATCH, dp(35))); addView(chosen, linear(MATCH, dp(33))); addView(grid.stage(instead), linear(MATCH, 0, 1f)); addView(info, linear(MATCH, dp(InfoBar.HEIGHT)).apply { setMargins(side, dp(6), side, 0) })
        }
        parts = Parts(context).apply {
            addView(bar, frame(MATCH, dp(34)).apply { setMargins(dp(Look.EDGE_X), dp(Look.EDGE_Y), dp(Look.EDGE_X), 0) })
            addView(rail, frame(dp(RAIL), MATCH).apply { setMargins(dp(Look.EDGE_X), dp(64), 0, dp(Look.EDGE_Y)) })
            addView(body, frame().apply { setMargins(left, dp(61), right, dp(Look.EDGE_Y)) })
            beyond = ::beyond; entry = ::content
        }
        tools(false); info.show(null as AnimeWallCard?); follow()
        return parts
    }

    private fun follow() {
        scope.launch { wall.load.collect { load ->
            if (load is AnimeWallLoad.Loading) instead(true) { wait("正在读取片库…") }
            else if (load is AnimeWallLoad.Failed) instead(true) { say(load.message, "重试" to { wall.retry() }, "普通海报墙" to { host.replace(LibraryScreen(host, library)) }) }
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
    private fun railed(now: AnimeArrangement) = railAdapter.submit(RailItem.of(now, wall.expanded.value))
    private fun arranged(fresh: AnimeArrangement) {
        if (fresh.sorts.isEmpty()) return // Nothing was read yet.
        val before = shown; shown = fresh
        if (before == null) tools(true)
        counted(); sort.text = "排序：" + fresh.sortTitle; search.hint = fresh.searchHint
        fresh.scheduleTitle.let { title -> if (title == null && week.hasFocus()) sort.requestFocus(); week.visible(title != null); week.text = title }
        // A preset clears the search, and so does 清除.
        if (!search.hasFocus() && search.text.toString().trim() != fresh.query.search) search.setText(fresh.query.search)
        railed(fresh); presetAdapter.submit(fresh.presets)
        val conditions = if (fresh.chosen.isEmpty()) emptyList() else fresh.chosen + AnimeOption(CLEAR, "清除"); val left = chosen.hasFocus() && conditions.isEmpty()

        val inside = grid.hasFocus(); val asked = before != null && before.query != fresh.query; val found = fresh.indexOf(id)
        // Another question starts at the top of its answer, unless it was put on a card that is still there. What the library itself
        // brings leaves the focus on its card, or in its place when the card is gone.
        if (asked && !inside) touched = false
        val at = if (!touched) 0 else if (found >= 0) found else if (asked) 0 else place.coerceIn(0, maxOf(0, fresh.cards.size - 1))
        if (fresh.cards.isEmpty()) {
            place = 0; id = null
            instead(true) { if (fresh.total == 0) say("这个片库里还没有作品。") else say("没有符合这些条件的作品", "清除条件" to { wall.clearFilters() }) }
            cards.submit(fresh, wall.layout.value)
        } else {
            val moved = cards.submit(fresh, wall.layout.value) || at != place; place = at; val card = fresh.cards[at]; id = card.id; cards.marked = card.id; wall.select(card)
            instead(false); if (moved) goTo(at)
        }
        // The row goes when nothing is chosen any more; the focus leaves it first.
        if (left) (content() ?: presets).requestFocus()
        chosenAdapter.submit(conditions); chosen.visible(conditions.isNotEmpty())
        if (sought == fresh.query.search) { sought = null; if (fresh.cards.isNotEmpty() && search.hasFocus()) grid.requestFocus() }
    }

    /** Puts the words in the place of the list, or the list in theirs, and hands the focus over. */
    private fun instead(on: Boolean, say: Instead.() -> Unit = {}) {
        val lost = onTop && parts.findFocus() == null
        if (on) { instead.visible(true); instead.say(); if (grid.hasFocus() || lost) (content(true) ?: bar).requestFocus(); grid.visible(false); info.show(null as AnimeWallCard?) }
        else { grid.visible(true); if (instead.hasFocus() || lost) grid.requestFocus(); instead.done(); instead.visible(false) }
    }

    // Where the focus goes

    /** The list or what stands in its place, when it takes the focus. */
    private fun content(words: Boolean = instead.visibility == View.VISIBLE): View? = if (words) instead.takeIf { it.hasFocusable() } else grid
    private fun beyond(direction: Int): View? {
        val from = parts.findFocus() ?: return null
        return when {
            bar.hasFocus() -> when (direction) { FOCUS_DOWN -> if (presetAdapter.itemCount > 0) presets else content(); FOCUS_LEFT, FOCUS_RIGHT -> bar.beside(direction); else -> null }
            // A held key stops at the end of a list instead of running on through the page.
            rail.hasFocus() -> when (direction) { FOCUS_RIGHT -> content() ?: presets; FOCUS_UP -> if (parts.held) null else bar.nearest(from); else -> null }
            presets.hasFocus() -> when (direction) { FOCUS_UP -> bar.nearest(from); FOCUS_DOWN -> if (chosen.visibility == View.VISIBLE) chosen else content(); FOCUS_LEFT -> rail; else -> null }
            chosen.hasFocus() -> when (direction) { FOCUS_UP -> presets; FOCUS_DOWN -> content(); FOCUS_LEFT -> rail; else -> null }
            instead.hasFocus() && instead.beside(direction) != null -> instead.beside(direction)
            parts.held -> null
            direction == FOCUS_UP -> if (chosen.visibility == View.VISIBLE) chosen else if (presetAdapter.itemCount > 0) presets else bar.nearest(from)
            direction == FOCUS_LEFT -> rail.takeIf { railAdapter.itemCount > 0 }
            else -> null
        }
    }
    private fun focused(at: Int) { val card = shown?.cards?.getOrNull(at) ?: return; place = at; column.at = cards.columnOf(at); id = card.id; cards.marked = card.id; wall.select(card) }
    /** Puts the list on a card, and the focus too when it is in there. */
    private fun goTo(at: Int) {
        if (at !in (shown?.cards ?: return).indices) return
        column.at = cards.columnOf(at); grid.selectedPosition = cards.lineOf(at)
        if (grid.isLayoutRequested) grid.doOnNextLayout { settle() } else settle()
    }
    /** A line that stayed under the focus may hold another card in that column now. */
    private fun settle() {
        if (!onTop || !grid.hasFocus() || grid.hasPendingAdapterUpdates() || place !in (shown?.cards ?: return).indices) return
        val line = grid.findViewHolderForAdapterPosition(cards.lineOf(place))?.itemView ?: return
        val cell = if (line is CellRow<*>) line.cells[column.at.coerceIn(line.cells.indices)] else line
        if (!cell.hasFocus()) cell.requestFocus()
    }

    // What is pressed

    private fun choosePreset(preset: AnimeOption) { val card = wall.choose(preset.id) ?: return; touched = true; val at = shown?.indexOf(card.id) ?: -1; if (at < 0) return; place = at; id = card.id; cards.marked = card.id; goTo(at); grid.requestFocus() }
    private fun submit() {
        typing?.cancel(); val text = search.text.toString().trim()
        context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(search.windowToken, 0)
        if (text.isEmpty() || shown?.query?.search == text) { wall.search(text); if (text.isNotEmpty() && shown?.cards?.isNotEmpty() == true) grid.requestFocus() } else { sought = text; wall.search(text) }
    }
    private fun chooseSort() { val sorts = shown?.sorts ?: return; host.choose("排序", sorts.map { Option(it.title) }, sorts.indexOfFirst { it.selected }) { wall.setSort(sorts[it].id) } }
    private fun chooseLook() = host.choose("视图", listOf(Option("海报"), Option("列表", "一行一部，带集数、排名和入库日期"), Option("普通海报墙", "关掉新海报墙，可以在设置里再打开")), wall.layout.value.ordinal) {
        if (it < 2) wall.setLayout(AnimeWallLayout.entries[it]) else { host.replace(LibraryScreen(host, library)); model.prefs.animeWall = false }
    }
    /** The other libraries of the server; one takes this page's place. */
    private fun chooseLibrary() {
        if (switching?.isActive == true) return
        switching = scope.launch {
            val all = try { model.client.value?.libraries().orEmpty().filter { it.itemId.isNotEmpty() && it.text("CollectionType") !in UNSEEN } } catch (error: CancellationException) { throw error } catch (error: ServerException) { host.notice(error.message.orEmpty()); return@launch }
            if (onTop && all.isNotEmpty()) host.choose("片库", all.map { Option(it.itemName) }, all.indexOfFirst { it.itemId == library.itemId }) { if (all[it].itemId != library.itemId) host.replace(Pages.library(host, all[it])) }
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
        if (opened == null) return false
        if (tooSoon(event)) return true
        val down = event.action == KeyEvent.ACTION_DOWN; parts.held = down && event.repeatCount > 0
        val here = grid.hasFocus(); if (here && down) touched = true
        val card = if (here) shown?.cards?.getOrNull(place) else null
        when (event.keyCode) {
            KeyEvent.KEYCODE_MENU -> { if (card == null) return false; if (down && event.repeatCount == 0) actions.offer(card) }
            KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> { if (card == null) return false; if (down && event.repeatCount == 0) actions.play(card) }
            else -> return false
        }
        return true
    }
    override fun shown(first: Boolean) {
        onTop = true
        // Switched off in the settings meanwhile, or a library that has no such wall.
        if (opened == null || !model.prefs.animeWall) { host.replace(LibraryScreen(host, library)); return }
        if (!first) { wall.revisit(); if (grid.isLayoutRequested) grid.doOnNextLayout { settle() } else settle() }
    }
    override fun hidden() { onTop = false; if (opened != null) calm() }
    override fun background(on: Boolean) { if (!on && opened != null) wall.revisit() }

    private companion object {
        /** The rail's width in dp. */
        const val RAIL = 158
        const val CLEAR = "clear"
        /** Milliseconds from row to row under a held key. */
        const val STEP = 80L
        /** Libraries without works to watch. */
        val UNSEEN = setOf("music", "books", "photos", "livetv", "playlists", "audiobooks", "games")
    }
}
