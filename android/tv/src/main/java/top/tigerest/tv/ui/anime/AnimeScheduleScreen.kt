package top.tigerest.tv.ui.anime

import android.graphics.Canvas
import android.view.KeyEvent
import android.view.View
import android.view.View.FOCUS_DOWN
import android.view.View.FOCUS_LEFT
import android.view.View.FOCUS_RIGHT
import android.view.View.FOCUS_UP
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.doOnNextLayout
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import top.tigerest.tv.Images
import top.tigerest.tv.core.anime.AnimePoster
import top.tigerest.tv.core.anime.AnimeScheduleDay
import top.tigerest.tv.core.anime.AnimeScheduleEntry
import top.tigerest.tv.core.anime.AnimeScheduleKind
import top.tigerest.tv.core.anime.AnimeSchedulePage
import top.tigerest.tv.core.anime.AnimeWall
import top.tigerest.tv.ui.*
import kotlin.math.abs

/**
 * 新番时间表: Monday to Sunday in seven columns, in the device's own time, and it opens on today's. Left and right change
 * the day, up and down walk the day's works; the focus brings up the info bar. The columns are not seven lists but one, of
 * lines across the week, so a quarter with eighty shows makes no more views than a small one. What has no day this week, for
 * it has finished or not begun, is behind a button of its own below the days: at the end of a season that is nearly all of it.
 */
internal class AnimeScheduleScreen(host: Host, private val wall: AnimeWall) : Screen(host) {
    private val ink = Ink(context); private val column = Column(); private val actions = CardActions(this, wall)
    private lateinit var parts: Parts; private lateinit var bar: LinearLayout; private lateinit var head: WeekHead; private lateinit var grid: PartList; private lateinit var instead: Instead; private lateinit var info: InfoBar
    private lateinit var title: TextView; private lateinit var summary: TextView; private lateinit var following: TvButton; private lateinit var everything: TvButton
    private lateinit var table: WeekAdapter
    private var shown: AnimeSchedulePage? = null
    private var id: String? = null
    /** The viewer has moved in the table. Until then it stays on today's first show, also when the backend's list brings an earlier one. */
    private var touched = false
    private var onTop = false
    /** The focus is on one of the buttons below the days, and the info bar is empty. */
    private var bare = false
    private fun dp(value: Number) = context.dp(value)

    override fun create(): View {
        title = context.label(size = 17, bold = true); summary = context.label(size = 11, color = Look.MUTED).apply { setPadding(dp(4), 0, dp(4), 0) }
        following = context.pill(FOLLOWING) { shown?.let { wall.setScheduleFollowing(!it.query.following) } }
        everything = context.pill(EVERYTHING) { shown?.let { wall.setScheduleEverything(!it.query.everything) } }
        bar = context.row(8) {
            addView(View(context).apply { setBackgroundColor(Look.accent) }, linear(dp(2), dp(17))); addView(title); addView(summary, linear(0, WRAP, 1f)); addView(following); addView(everything); addView(context.pill("海报墙") { host.close() })
        }
        val gap = dp(6); val wide = (context.resources.displayMetrics.widthPixels - 2 * dp(Look.EDGE_X) - 6 * gap) / 7
        head = WeekHead(ink, wide, gap)
        table = WeekAdapter(ink, wide, gap, model.images, column, wall::imageUrl, ::focused, ::pressed, ::step) { bare = true; info.show(null as AnimeScheduleEntry?) }
        grid = PartList(context, dp(62)).apply { setPadding(dp(Look.EDGE_X), dp(4), dp(Look.EDGE_X), dp(10)); setItemViewCacheSize(4); recycledViewPool.setMaxRecycledViews(WeekAdapter.WORKS, 10); adapter = table; visible(false) }
        grid.addOnScrollListener(object : RecyclerView.OnScrollListener() { override fun onScrolled(view: RecyclerView, dx: Int, dy: Int) = heading() })
        instead = Instead(context, scope); info = InfoBar(ink)
        val body = context.column {
            addView(head, linear(MATCH, dp(28)).apply { setMargins(dp(Look.EDGE_X), 0, dp(Look.EDGE_X), 0) })
            addView(grid.stage(instead), linear(MATCH, 0, 1f))
            addView(info, linear(MATCH, dp(InfoBar.HEIGHT)).apply { setMargins(dp(Look.EDGE_X), dp(6), dp(Look.EDGE_X), 0) })
        }
        parts = Parts(context).apply {
            addBar(bar); addView(body, frame().apply { setMargins(0, dp(62), 0, dp(Look.EDGE_Y)) })
            beyond = ::beyond; entry = ::content
        }
        title.text = wall.arrangement.value.scheduleTitle; info.show(null as AnimeScheduleEntry?)
        wall.openSchedule()
        scope.launch { wall.schedule.collect(::listed) }
        scope.launch { var first = true; wall.scheduleSelected.collectLatest { entry -> if (!first) delay(80); if (entry != null) first = false; if (!bare) info.show(entry) } }
        return parts
    }

    private fun listed(page: AnimeSchedulePage?) {
        if (page == null) { if (shown == null) { summary.text = ""; everything.visible(false); instead.visible(true); instead.wait("正在排时间表…") }; return }
        shown = page; title.text = wall.arrangement.value.scheduleTitle
        summary.text = listOfNotNull(page.quarter, page.summary.ifEmpty { null }).joinToString(" · ")
        following.isSelected = page.query.following; following.text = (if (page.query.following) "✓ " else "") + FOLLOWING
        // Only the backend knows of this quarter's works that the library does not hold.
        if (page.quarter == null && everything.hasFocus()) following.requestFocus()
        everything.visible(page.quarter != null); everything.isSelected = page.query.everything; everything.text = (if (page.query.everything) "✓ " else "") + EVERYTHING
        head.show(page.days); val moved = table.submit(page)
        // The one looked at, else today's first show, else the first of the week. What is folded away is not looked at, and on its button nothing is.
        val folds = table.shelf; val entry = if (folds != null && onFold()) null else page.entries.firstOrNull { it.id == id && touched && table.placeOf(it.id) != null }
            ?: page.days.firstOrNull { it.today }?.entries?.firstOrNull() ?: page.days.firstNotNullOfOrNull { it.entries.firstOrNull() }; id = entry?.id
        val lost = onTop && parts.findFocus() == null
        if (entry == null && folds == null) {
            instead.visible(true); instead.say(if (page.query.following) "这一周没有在追的作品" else "这个季度没有可列出的作品"); if (grid.hasFocus() || lost) following.requestFocus(); grid.visible(false); info.show(null as AnimeScheduleEntry?)
        } else {
            // The wall puts its own choice behind this page in a moment.
            if (entry == null) info.show(null as AnimeScheduleEntry?) else parts.post { if (id == entry.id && !bare) wall.selectSchedule(entry) }; grid.visible(true); if (instead.hasFocus() || lost) grid.requestFocus(); instead.done(); instead.visible(false)
            if (moved) { val at = entry?.let { table.placeOf(it.id) } ?: (folds!! to column.at); goTo(at.first, at.second) }
        }
    }

    private fun content(): View? = if (grid.visibility == View.VISIBLE) grid else instead.takeIf { it.hasFocusable() } ?: following
    private fun beyond(direction: Int): View? = when {
        bar.hasFocus() -> when (direction) { FOCUS_DOWN -> content().takeIf { it !== following }; FOCUS_LEFT, FOCUS_RIGHT -> bar.beside(direction); else -> null }
        direction == FOCUS_UP && !parts.held -> bar.nearest(parts.findFocus())
        else -> null
    }
    private fun onFold() = grid.findFocus() is FoldCell
    /** The names of the days are not those of what has no day: when it comes up to them, its own name takes their place. */
    private fun heading() {
        val shelf = table.shelf; val line = shelf?.let { grid.findViewHolderForAdapterPosition(it)?.itemView }
        val first = grid.getChildAt(0)?.let(grid::getChildAdapterPosition) ?: 0
        head.past(when { shelf == null || table.lines == 0 -> 0f; line != null -> 1 - line.top / dp(40).toFloat(); else -> if (first > shelf) 1f else 0f }, table.heading)
    }
    /** A step inside the week. null leaves it to the list: to the line above or below, in the same column. */
    private fun step(line: Int, from: Int, direction: Int): View? {
        val days = shown?.days ?: return null; val here = grid.findFocus()
        if (line >= table.lines) {
            // From the first of the unfolded works up to the button they are under, whichever is nearer.
            if (line == table.lines + 1 && direction == FOCUS_UP) return (grid.findViewHolderForAdapterPosition(line - 1)?.itemView as? CellRow<*>)?.cells?.getOrNull(table.unfolded)
            if (line != table.shelf) return null
            // Under the buttons stand the works of the one that is unfolded.
            if (direction == FOCUS_DOWN && table.itemCount == line + 1) return here
            // From them up to the last show of the day one came from, or of the nearest day that has one.
            if (direction != FOCUS_UP) return null
            val day = days.indices.filter { days[it].entries.isNotEmpty() }.minByOrNull { abs(it - column.at) } ?: return null
            return goTo(days[day].entries.size - 1, day) ?: here
        }
        when (direction) {
            FOCUS_LEFT, FOCUS_RIGHT -> {
                var day = from; do day += if (direction == FOCUS_LEFT) -1 else 1 while (day in 0..6 && days[day].entries.isEmpty())
                if (day !in 0..6) return here
                return goTo(minOf(line, days[day].entries.size - 1), day) ?: here
            }
            // Under a day's last show come the buttons, not another day's.
            FOCUS_DOWN -> if (line >= days[from].entries.size - 1) return table.shelf?.let { goTo(it, from) } ?: here
        }
        return null
    }
    /** Puts the list on a cell. Answers it when it is there already, for the focus to go to; one that is not made yet gets the focus when the list arrives. */
    private fun goTo(line: Int, day: Int): View? {
        fun cell() = (grid.findViewHolderForAdapterPosition(line)?.itemView as? CellRow<*>)?.cell(day)
        column.at = day
        if (grid.hasPendingAdapterUpdates()) { grid.selectedPosition = line; grid.doOnNextLayout { if (onTop && grid.hasFocus()) cell()?.requestFocus() }; return null }
        cell()?.let { return it }
        grid.setSelectedPositionSmooth(line); return null
    }
    private fun focused(entry: AnimeScheduleEntry) { id = entry.id; if (bare) { bare = false; info.show(entry) }; wall.selectSchedule(entry) }
    private fun pressed(entry: AnimeScheduleEntry) { if (entry.card != null) actions.open(entry.card) else if (entry.kind == AnimeScheduleKind.ABSENT) host.notice("片库里没有《${entry.title}》") }

    override fun key(event: KeyEvent): Boolean {
        val down = event.action == KeyEvent.ACTION_DOWN; parts.held = down && event.repeatCount > 0; if (down && grid.hasFocus()) touched = true
        if (event.keyCode != KeyEvent.KEYCODE_MEDIA_PLAY && event.keyCode != KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) return false
        val card = shown?.entries?.firstOrNull { it.id == id && grid.hasFocus() && !onFold() }?.card ?: return false
        if (down && event.repeatCount == 0) actions.play(card)
        return true
    }
    override fun shown(first: Boolean) { onTop = true; if (!first) wall.revisit() }
    override fun hidden() { onTop = false }
    override fun closed() = wall.closeSchedule()
    override fun background(on: Boolean) { if (!on) wall.revisit() }
    private companion object { const val FOLLOWING = "只看我在追的"; const val EVERYTHING = "展示全部当季新番" }
}

/** The names of the days over their columns. */
private class WeekHead(private val ink: Ink, private val wide: Int, private val gap: Int) : View(ink.context) {
    private val name = ink.paint(13, bold = true); private var days: List<AnimeScheduleDay> = emptyList(); private var instead: String? = null
    /** [share] of the way from the days to [title]: one goes, then the other comes. */
    fun past(share: Float, title: String?) {
        val at = if (title == null) 0f else share.coerceIn(0f, 1f); val now = title.takeIf { at > .5f }; alpha = abs(1 - 2 * at)
        if (now != instead) { instead = now; invalidate() }
    }
    fun show(days: List<AnimeScheduleDay>) { this.days = days; contentDescription = days.firstOrNull { it.today }?.let { "今天${it.title} ${it.date}" }; invalidate() }
    override fun onDraw(canvas: Canvas) = instead?.let { canvas.write(it, ink.px(6).toFloat(), ink.px(5).toFloat(), name, Look.accent); Unit } ?: days.forEachIndexed { at, day ->
        val left = at * (wide + gap).toFloat(); val foot = height - ink.px(if (day.today) 2 else 1).toFloat(); val top = ink.px(5).toFloat(); val low = top + name.line - ink.note.line - ink.px(.5)
        if (day.today) ink.box(canvas, left - gap / 2f, 0f, left + wide + gap / 2f, height.toFloat(), 0, mix(Look.GROUND, Look.accent, .09f))
        var x = canvas.write(day.title, left + ink.px(6), top, name, if (day.today) Look.accent else if (day.past) Look.MUTED else Look.TEXT)
        x = canvas.write(day.date, x + ink.px(6), low, ink.note, Look.FAINT); if (day.today) canvas.write("今天", x + ink.px(6), low, ink.note, Look.accent)
        ink.fill.color = if (day.today) Look.accent else 0xFF343A46.toInt(); canvas.drawRect(left, foot, left + wide, height.toFloat(), ink.fill)
    }
}

/** The week as lines: the first show of each day, then the second, and so on; under them the buttons for what has finished this quarter and what has not begun, and the works of the one that is unfolded. */
private class WeekAdapter(
    private val ink: Ink, private val wide: Int, private val gap: Int, private val images: Images, private val column: Column, private val url: (AnimePoster?, Int) -> String?,
    private val focused: (AnimeScheduleEntry) -> Unit, private val pressed: (AnimeScheduleEntry) -> Unit, private val step: (Int, Int, Int) -> View?, private val folding: () -> Unit,
) : RecyclerView.Adapter<WeekAdapter.Holder>() {
    class Holder(view: View) : RecyclerView.ViewHolder(view) { var entries: List<AnimeScheduleEntry?> = emptyList() }
    private class Line(val type: Int, val entries: List<AnimeScheduleEntry?>, val week: Boolean = false)
    private class Fold(val title: String, val entries: List<AnimeScheduleEntry>)
    private var folds: List<Fold> = emptyList(); private var week: List<Line> = emptyList()
    /** The title of the one that is unfolded; it stays chosen while the week has nothing of the kind. */
    private var open = ""
    val unfolded get() = folds.indexOfFirst { it.title == open }
    val heading get() = folds.getOrNull(unfolded)?.let { "${it.title} ${it.entries.size} 部" }
    private var all: List<Line> = emptyList(); private var today = -1
    /** How many lines the week itself has. */
    var lines = 0; private set
    /** The line of the buttons. */
    val shelf: Int? get() = lines.takeIf { folds.isNotEmpty() }
    private var places: Map<String, Pair<Int, Int>> = emptyMap()
    fun placeOf(id: String) = places[id]
    /** Answers whether anything stands in another place now. */
    fun submit(page: AnimeSchedulePage): Boolean {
        lines = page.days.maxOf { it.entries.size }; today = page.days.indexOfFirst { it.today }
        week = (0 until lines).map { at -> Line(WORKS, page.days.map { it.entries.getOrNull(at) }, week = true) }
        folds = listOf(Fold("已播完", page.ended), Fold("还没开播", page.upcoming)).filter { it.entries.isNotEmpty() }
        val before = places; val had = all.size; arrange()
        if (before == places && had == all.size) { notifyItemRangeChanged(0, all.size, Unit); return false }
        notifyDataSetChanged(); return true
    }
    private fun arrange() {
        all = week + (if (folds.isEmpty()) emptyList() else listOf(Line(FOLDS, emptyList()))) + folds.firstOrNull { it.title == open }?.entries.orEmpty().chunked(7).map { Line(WORKS, it) }
        places = HashMap<String, Pair<Int, Int>>().apply { all.forEachIndexed { line, one -> one.entries.forEachIndexed { at, entry -> if (entry != null) put(entry.id, line to at) } } }
    }
    private fun toggle(fold: Fold) {
        val had = all.size; open = if (open == fold.title) "" else fold.title; arrange(); val from = lines + 1
        // The buttons' own line stays as it is, and with it the focus.
        if (had > from) notifyItemRangeRemoved(from, had - from); if (all.size > from) notifyItemRangeInserted(from, all.size - from); notifyItemChanged(lines, Unit)
    }
    override fun getItemCount() = all.size
    override fun getItemViewType(position: Int) = all[position].type
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        if (type == FOLDS) {
            val cells = List(2) { FoldCell(ink) }; val row = CellRow(ink.context, cells, wide, gap, ink.px(38), column, ink.px(32)); val holder = Holder(row)
            cells.forEachIndexed { at, cell -> cell.setOnClickListener { folds.getOrNull(at)?.let(::toggle) }; cell.onFocused = { on -> if (on) folding() } }
            row.step = { from, direction -> step(holder.bindingAdapterPosition, from, direction) }
            return holder
        }
        val cells = List(7) { SlotCell(ink, wide) }; val row = CellRow(ink.context, cells, wide, gap, ink.px(62), column, ink.px(58)); val holder = Holder(row)
        cells.forEachIndexed { at, cell -> cell.setOnClickListener { holder.entries.getOrNull(at)?.let(pressed) }; cell.onFocused = { on -> if (on && holder.bindingAdapterPosition != RecyclerView.NO_POSITION) holder.entries.getOrNull(at)?.let { column.at = at; focused(it) } } }
        row.step = { from, direction -> step(holder.bindingAdapterPosition, from, direction) }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val line = all[position]; holder.entries = line.entries
        val view = holder.itemView as CellRow<*>; view.band = if (line.week) today else -1; val none = line.week && position == 0
        view.cells.forEachIndexed { at, cell ->
            if (cell is FoldCell) { val fold = folds.getOrNull(at); cell.visible(fold != null); if (fold != null) cell.show(fold.title, fold.entries.size, fold.title == open); return@forEachIndexed }
            val entry = line.entries.getOrNull(at); cell as SlotCell
            // A day without any show says so in the first line.
            cell.visibility = if (entry == null && !none) View.INVISIBLE else View.VISIBLE
            if (entry != null) cell.show(entry, images) { url(entry.poster, ink.px(30)) } else { cell.clear(images); if (none) cell.showNone() }
        }
    }
    override fun onViewRecycled(holder: Holder) { holder.entries = emptyList(); (holder.itemView as CellRow<*>).cells.forEach { (it as? SlotCell)?.clear(images) } }
    companion object { const val WORKS = 0; const val FOLDS = 1 }
}
