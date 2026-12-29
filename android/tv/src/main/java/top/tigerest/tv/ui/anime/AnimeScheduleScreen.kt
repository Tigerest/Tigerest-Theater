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
 * lines across the week, so a quarter with eighty shows makes no more views than a small one.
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
        table = WeekAdapter(ink, wide, gap, model.images, column, wall::imageUrl, ::focused, ::pressed, ::step)
        grid = PartList(context, dp(62)) { table.first }.apply { setPadding(dp(Look.EDGE_X), dp(4), dp(Look.EDGE_X), dp(10)); setItemViewCacheSize(4); recycledViewPool.setMaxRecycledViews(WeekAdapter.WORKS, 10); adapter = table; visible(false) }
        instead = Instead(context, scope); info = InfoBar(ink)
        val body = context.column {
            addView(head, linear(MATCH, dp(28)).apply { setMargins(dp(Look.EDGE_X), 0, dp(Look.EDGE_X), 0) })
            addView(grid.stage(instead), linear(MATCH, 0, 1f))
            addView(info, linear(MATCH, dp(InfoBar.HEIGHT)).apply { setMargins(dp(Look.EDGE_X), dp(6), dp(Look.EDGE_X), 0) })
        }
        parts = Parts(context).apply {
            addView(bar, frame(MATCH, dp(34)).apply { setMargins(dp(Look.EDGE_X), dp(Look.EDGE_Y), dp(Look.EDGE_X), 0) }); addView(body, frame().apply { setMargins(0, dp(62), 0, dp(Look.EDGE_Y)) })
            beyond = ::beyond; entry = ::content
        }
        title.text = wall.arrangement.value.scheduleTitle; info.show(null as AnimeScheduleEntry?)
        wall.openSchedule()
        scope.launch { wall.schedule.collect(::listed) }
        scope.launch { var first = true; wall.scheduleSelected.collectLatest { entry -> if (!first) delay(80); if (entry != null) first = false; info.show(entry) } }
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
        // The one looked at, else today's first show, else the first of the week.
        val entry = page.entries.firstOrNull { it.id == id && touched } ?: page.days.firstOrNull { it.today }?.entries?.firstOrNull() ?: page.entries.firstOrNull(); id = entry?.id
        val lost = onTop && parts.findFocus() == null
        if (entry == null) {
            instead.visible(true); instead.say(if (page.query.following) "这一周没有在追的作品" else "这个季度没有可列出的作品"); if (grid.hasFocus() || lost) following.requestFocus(); grid.visible(false); info.show(null as AnimeScheduleEntry?)
        } else {
            // The wall puts its own choice behind this page in a moment.
            parts.post { if (id == entry.id) wall.selectSchedule(entry) }; grid.visible(true); if (instead.hasFocus() || lost) grid.requestFocus(); instead.done(); instead.visible(false)
            if (moved) { val at = table.placeOf(entry.id)!!; goTo(at.first, at.second) }
        }
    }

    private fun content(): View? = if (grid.visibility == View.VISIBLE) grid else instead.takeIf { it.hasFocusable() } ?: following
    private fun beyond(direction: Int): View? = when {
        bar.hasFocus() -> when (direction) { FOCUS_DOWN -> content().takeIf { it !== following }; FOCUS_LEFT, FOCUS_RIGHT -> bar.beside(direction); else -> null }
        direction == FOCUS_UP && !parts.held -> bar.nearest(parts.findFocus())
        else -> null
    }
    /** A step inside the week. null leaves it to the list: to the line above or below, in the same column. */
    private fun step(line: Int, from: Int, direction: Int): View? {
        val days = shown?.days ?: return null; val here = grid.findFocus()
        if (line >= table.lines) {
            // From the shelves up to the last show of the day over them, or of the nearest day that has one.
            if (direction != FOCUS_UP || line != table.shelf) return null
            val day = days.indices.filter { days[it].entries.isNotEmpty() }.minByOrNull { abs(it - from) } ?: return null
            return goTo(days[day].entries.size - 1, day) ?: here
        }
        when (direction) {
            FOCUS_LEFT, FOCUS_RIGHT -> {
                var day = from; do day += if (direction == FOCUS_LEFT) -1 else 1 while (day in 0..6 && days[day].entries.isEmpty())
                if (day !in 0..6) return here
                return goTo(minOf(line, days[day].entries.size - 1), day) ?: here
            }
            // Under a day's last show come the shelves, not another day's.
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
    private fun focused(entry: AnimeScheduleEntry) { id = entry.id; wall.selectSchedule(entry) }
    private fun pressed(entry: AnimeScheduleEntry) { if (entry.card != null) actions.open(entry.card) else if (entry.kind == AnimeScheduleKind.ABSENT) host.notice("片库里没有《${entry.title}》") }

    override fun key(event: KeyEvent): Boolean {
        val down = event.action == KeyEvent.ACTION_DOWN; parts.held = down && event.repeatCount > 0; if (down && grid.hasFocus()) touched = true
        if (event.keyCode != KeyEvent.KEYCODE_MEDIA_PLAY && event.keyCode != KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) return false
        val card = shown?.entries?.firstOrNull { it.id == id && grid.hasFocus() }?.card ?: return false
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
    private val name = ink.paint(13, bold = true); private var days: List<AnimeScheduleDay> = emptyList()
    fun show(days: List<AnimeScheduleDay>) { this.days = days; contentDescription = days.firstOrNull { it.today }?.let { "今天${it.title} ${it.date}" }; invalidate() }
    override fun onDraw(canvas: Canvas) = days.forEachIndexed { at, day ->
        val left = at * (wide + gap).toFloat(); val foot = height - ink.px(if (day.today) 2 else 1).toFloat(); val top = ink.px(5).toFloat(); val low = top + name.line - ink.note.line - ink.px(.5)
        if (day.today) ink.box(canvas, left - gap / 2f, 0f, left + wide + gap / 2f, height.toFloat(), 0, mix(Look.GROUND, Look.accent, .09f))
        var x = canvas.write(day.title, left + ink.px(6), top, name, if (day.today) Look.accent else if (day.past) Look.MUTED else Look.TEXT)
        x = canvas.write(day.date, x + ink.px(6), low, ink.note, Look.FAINT); if (day.today) canvas.write("今天", x + ink.px(6), low, ink.note, Look.accent)
        ink.fill.color = if (day.today) Look.accent else 0xFF343A46.toInt(); canvas.drawRect(left, foot, left + wide, height.toFloat(), ink.fill)
    }
}

/** The week as lines: the first show of each day, then the second, and so on; under them what has finished this quarter and what has not begun. */
private class WeekAdapter(
    private val ink: Ink, private val wide: Int, private val gap: Int, private val images: Images, private val column: Column, private val url: (AnimePoster?, Int) -> String?,
    private val focused: (AnimeScheduleEntry) -> Unit, private val open: (AnimeScheduleEntry) -> Unit, private val step: (Int, Int, Int) -> View?,
) : RecyclerView.Adapter<WeekAdapter.Holder>() {
    class Holder(view: View) : RecyclerView.ViewHolder(view) { var entries: List<AnimeScheduleEntry?> = emptyList() }
    private class Line(val type: Int, val entries: List<AnimeScheduleEntry?>, val title: String = "")
    private var all: List<Line> = emptyList(); private var today = -1
    /** How many lines the week itself has. */
    var lines = 0; private set
    /** The first line of the shelves. */
    val shelf: Int? get() = all.indexOfFirst { it.type == SHELF }.takeIf { it >= 0 }
    val first get() = if (all.firstOrNull()?.type == HEADING) 1 else 0
    private var places: Map<String, Pair<Int, Int>> = emptyMap()
    fun placeOf(id: String) = places[id]
    /** Answers whether anything stands in another place now. */
    fun submit(page: AnimeSchedulePage): Boolean {
        lines = page.days.maxOf { it.entries.size }; today = page.days.indexOfFirst { it.today }
        fun shelf(title: String, entries: List<AnimeScheduleEntry>) = if (entries.isEmpty()) emptyList() else listOf(Line(HEADING, emptyList(), "$title · ${entries.size} 部")) + entries.chunked(7).map { Line(SHELF, it) }
        all = (0 until lines).map { at -> Line(WORKS, page.days.map { it.entries.getOrNull(at) }) } + shelf("已播完", page.ended) + shelf("还没开播", page.upcoming)
        val before = places; places = HashMap<String, Pair<Int, Int>>().apply { all.forEachIndexed { line, one -> one.entries.forEachIndexed { at, entry -> if (entry != null) put(entry.id, line to at) } } }
        if (before == places) { notifyItemRangeChanged(0, all.size, Unit); return false }
        notifyDataSetChanged(); return true
    }
    override fun getItemCount() = all.size
    override fun getItemViewType(position: Int) = all[position].type
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        if (type == HEADING) return Holder(HeadingCell(ink).apply { layoutParams = ViewGroup.LayoutParams(MATCH, ink.px(34)) })
        val cells = List(7) { SlotCell(ink, wide, type == SHELF) }; val high = if (type == SHELF) 36 else 58
        val row = CellRow(ink.context, cells, wide, gap, ink.px(high + 4), column, ink.px(high)); val holder = Holder(row)
        cells.forEachIndexed { at, cell -> cell.setOnClickListener { holder.entries.getOrNull(at)?.let(open) }; cell.onFocused = { on -> if (on && holder.bindingAdapterPosition != RecyclerView.NO_POSITION) holder.entries.getOrNull(at)?.let { column.at = at; focused(it) } } }
        row.step = { from, direction -> step(holder.bindingAdapterPosition, from, direction) }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val line = all[position]; holder.entries = line.entries
        when (val view = holder.itemView) {
            is HeadingCell -> view.show(line.title)
            is CellRow<*> -> {
                view.band = if (line.type == WORKS) today else -1
                view.cells.forEachIndexed { at, cell ->
                    val entry = line.entries.getOrNull(at); cell as SlotCell
                    // A day without any show says so in the first line.
                    cell.visibility = if (entry == null && !(line.type == WORKS && position == 0)) View.INVISIBLE else View.VISIBLE
                    if (entry != null) cell.show(entry, images) { url(entry.poster, ink.px(30)) } else { cell.clear(images); if (position == 0) cell.showNone() }
                }
            }
        }
    }
    override fun onViewRecycled(holder: Holder) { holder.entries = emptyList(); (holder.itemView as? CellRow<*>)?.cells?.forEach { (it as SlotCell).clear(images) } }
    companion object { const val WORKS = 0; const val SHELF = 1; const val HEADING = 2 }
}
