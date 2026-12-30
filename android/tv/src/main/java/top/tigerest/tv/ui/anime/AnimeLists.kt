package top.tigerest.tv.ui.anime

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.util.TypedValue
import android.view.FocusFinder
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.leanback.widget.HorizontalGridView
import androidx.leanback.widget.VerticalGridView
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.RecyclerView
import top.tigerest.tv.Images
import top.tigerest.tv.core.SortDirection
import top.tigerest.tv.core.anime.AnimeArrangement
import top.tigerest.tv.core.anime.AnimeFilterGroup
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.anime.AnimePoster
import top.tigerest.tv.core.anime.AnimeWallCard
import top.tigerest.tv.core.anime.AnimeWallLayout
import top.tigerest.tv.ui.*

/** A page cut into parts. Out of one of them the focus goes where [beyond] says, not to whatever lies nearest. */
internal class Parts(context: Context) : FrameLayout(context) {
    /** The remote's key is held down. */
    var held = false
    var beyond: (Int) -> View? = { null }
    /** Where the focus goes when the page gets it as a whole. */
    var entry: () -> View? = { null }
    /** The controls at the top. A button with the focus grows, so the bar itself reaches out to the edges: a view is cut off at its own. */
    fun addBar(bar: LinearLayout) { val room = dp(6); bar.setPadding(dp(Look.EDGE_X), room, dp(Look.EDGE_X), room); addView(bar, frame(MATCH, dp(34) + 2 * room).apply { topMargin = dp(Look.EDGE_Y) - room }) }
    override fun focusSearch(focused: View?, direction: Int): View? = beyond(direction) ?: focused
    override fun onRequestFocusInDescendants(direction: Int, previous: Rect?): Boolean = entry()?.requestFocus() == true || super.onRequestFocusInDescendants(direction, previous)
}
/** The next one along this row of controls. A field that is typed in counts as its cursor, so it is not left to the whole page. */
internal fun ViewGroup.beside(direction: Int): View? = findFocus()?.let { FocusFinder.getInstance().findNextFocus(this, it, direction) }
/** The control of this row above or below the focused view. */
internal fun ViewGroup.nearest(from: View?): View? {
    val all = ArrayList<View>().also { addFocusables(it, View.FOCUS_DOWN) }; val place = IntArray(2)
    fun middle(view: View): Int { view.getLocationInWindow(place); return place[0] + view.width / 2 }
    val wanted = from?.let(::middle) ?: 0; return all.minByOrNull { Math.abs(middle(it) - wanted) }
}

/**
 * A list the focus can leave over its first line; leanback by itself holds it there. [first]: the first line that takes the
 * focus. [ahead]: so far the list goes on under the lower edge of its [stage], where the next line is made before the focus wants it.
 */
internal class PartList(context: Context, private val ahead: Int = 0, private val first: () -> Int = { 0 }) : VerticalGridView(context) {
    init { clipChildren = false; clipToPadding = false; setHasFixedSize(true); itemAnimator = null; windowAlignment = WINDOW_ALIGN_BOTH_EDGE; windowAlignmentOffsetPercent = WINDOW_ALIGN_OFFSET_PERCENT_DISABLED }
    /** The part of the page the list is seen in, with what may stand in its place. */
    fun stage(instead: View) = FrameLayout(context).apply {
        outlineProvider = ViewOutlineProvider.BOUNDS; clipToOutline = true
        this@PartList.run { setPadding(paddingLeft, paddingTop, paddingRight, paddingBottom + ahead) }; addView(this@PartList, frame().apply { bottomMargin = -ahead }); addView(instead, frame())
    }
    override fun onMeasure(width: Int, height: Int) { val line = (MeasureSpec.getSize(height) - ahead) * 45 / 100; if (windowAlignmentOffset != line) windowAlignmentOffset = line; super.onMeasure(width, height) }
    override fun focusSearch(focused: View, direction: Int): View? {
        val next = super.focusSearch(focused, direction)
        return if (next === focused && direction == FOCUS_UP && scrollState == SCROLL_STATE_IDLE && selectedPosition <= first()) parent.focusSearch(focused, direction) else next
    }
}
/** A row of small buttons, left over its first one. */
internal class PartRow(context: Context, high: Int) : HorizontalGridView(context) {
    init { clipChildren = false; clipToPadding = false; setHasFixedSize(true); itemAnimator = null; setRowHeight(high); setItemSpacing(dp(7)); windowAlignment = WINDOW_ALIGN_BOTH_EDGE }
    override fun focusSearch(focused: View, direction: Int): View? {
        val next = super.focusSearch(focused, direction)
        return if (next === focused && direction == FOCUS_LEFT && selectedPosition <= 0) parent.focusSearch(focused, direction) else next
    }
}

/** A small button of these pages. */
internal fun Context.pill(text: CharSequence, size: Number = 12.5, side: Number = 12, onClick: () -> Unit) = TvButton(this, text, onClick = onClick).apply { setTextSize(TypedValue.COMPLEX_UNIT_DIP, size.toFloat()); setPadding(dp(side), dp(6), dp(side), dp(6)); minimumWidth = 0 }

/** The orders with 升序 and 降序 after them, each kind with its mark. [way]: the direction in force; an order with only one (null) shows none. */
internal fun Host.chooseSort(orders: List<String>, selected: Int, way: String?, order: (Int) -> Unit, turn: (String) -> Unit) {
    val ways = if (way == null) emptyList() else listOf(SortDirection.UP, SortDirection.DOWN)
    choose("排序", orders.map { Option(it) } + ways.map { Option(SortDirection.title(it), marked = it == way) }, selected) { if (it < orders.size) order(it) else turn(ways[it - orders.size]) }
}

/** Tells a list what changed, entry by entry, so that the focus stays on the entry it is on. */
internal fun <T : Any> RecyclerView.Adapter<*>.follow(old: List<T>, next: List<T>, key: (T) -> String) = DiffUtil.calculateDiff(object : DiffUtil.Callback() {
    override fun getOldListSize() = old.size
    override fun getNewListSize() = next.size
    override fun areItemsTheSame(from: Int, to: Int) = key(old[from]) == key(next[to])
    override fun areContentsTheSame(from: Int, to: Int) = old[from] == next[to]
    override fun getChangePayload(from: Int, to: Int): Any = Unit // The view stays.
}).dispatchUpdatesTo(this)

/** The shortcuts, or the conditions in force. */
internal class PillAdapter(private val words: (AnimeOption) -> String, private val press: (AnimeOption) -> Unit) : RecyclerView.Adapter<PillAdapter.Holder>() {
    class Holder(val button: TvButton) : RecyclerView.ViewHolder(button)
    var items: List<AnimeOption> = emptyList(); private set
    fun submit(next: List<AnimeOption>) { val old = items; items = next; follow(old, next) { it.id } }
    override fun getItemCount() = items.size
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        lateinit var holder: Holder
        val button = parent.context.pill("") { items.getOrNull(holder.bindingAdapterPosition)?.let(press) }.apply { maxWidth = dp(220); layoutParams = ViewGroup.LayoutParams(WRAP, MATCH) }
        return Holder(button).also { holder = it }
    }
    override fun onBindViewHolder(holder: Holder, position: Int) { val item = items[position]; holder.button.text = words(item); holder.button.isSelected = item.selected }
}

// The rail of filters

internal sealed interface RailItem {
    val key: String
    data class Group(val id: String, val title: String, val picked: Int, val open: Boolean) : RailItem { override val key get() = "group $id" }
    /** The tags' switch, between their heading and the options. */
    data class Modes(val title: String, val modes: List<AnimeOption>) : RailItem { override val key get() = "modes" }
    data class Choice(val option: AnimeOption) : RailItem { override val key get() = option.id }
    companion object {
        fun of(groups: List<AnimeFilterGroup>, open: Set<String>): List<RailItem> = groups.flatMap { group ->
            val on = group.id in open; val head = listOf(Group(group.id, group.title, group.options.count { it.selected }, on))
            if (!on) head else head + (if (group.modes.isEmpty()) emptyList() else listOf(Modes(group.title, group.modes))) + group.options.map(::Choice)
        }
    }
}
/** A line of the rail: a group's heading, or an option with its box and how many works it leaves. */
internal class RailCell(ink: Ink) : PlainCell(ink) {
    private var item: RailItem? = null; private var words = ""; private var count = ""
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = ink.px(1.3).toFloat(); strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }
    private val path = Path()
    fun show(item: RailItem, width: Int) {
        this.item = item
        when (item) {
            is RailItem.Group -> { count = if (item.picked > 0) "${item.picked}" else ""; words = ink.title.fit(item.title, width - ink.px(36) - ink.title.measureText(count).toInt()); contentDescription = item.title + if (item.open) "，展开" else "，收起" }
            is RailItem.Choice -> { count = item.option.count?.toString().orEmpty(); words = ink.row.fit(item.option.title, width - ink.px(36) - ink.note.measureText(count).toInt()); contentDescription = item.option.title + (if (item.option.selected) "，已选" else "") + if (count.isEmpty()) "" else "，$count" }
            is RailItem.Modes -> {}
        }
        invalidate()
    }
    private fun mark(canvas: Canvas, color: Int, vararg points: Float) { path.rewind(); for (at in points.indices step 2) if (at == 0) path.moveTo(points[0], points[1]) else path.lineTo(points[at], points[at + 1]); stroke.color = color; canvas.drawPath(path, stroke) }
    override fun onDraw(canvas: Canvas) {
        ground(canvas); val middle = height / 2f; val side = ink.px(8).toFloat(); val unit = ink.px(1).toFloat()
        when (val item = item) {
            is RailItem.Group -> {
                val end = canvas.write(words, side, middle - ink.title.line / 2, ink.title, on(Look.TEXT)); canvas.write(count, end + unit * 6, middle - ink.title.line / 2, ink.title, on(Look.accent))
                val x = width - side - unit * 4; val rise = if (item.open) -unit * 2 else unit * 2; mark(canvas, on(Look.MUTED), x - unit * 4, middle - rise, x, middle + rise, x + unit * 4, middle - rise)
            }
            is RailItem.Choice -> {
                val option = item.option; val none = option.count == 0 && !option.selected; val color = on(if (option.selected) Look.accent else if (none) 0xFF565E6D.toInt() else Look.TEXT); val half = unit * 5; val x = side + half
                if (option.selected) { ink.box(canvas, x - half, middle - half, x + half, middle + half, 2, if (isFocused) Look.INK else Look.accent); mark(canvas, if (isFocused) Color.WHITE else Look.INK, x - unit * 2.5f, middle, x - unit * .5f, middle + unit * 2, x + unit * 2.8f, middle - unit * 2.2f) }
                else { stroke.color = on(if (none) 0xFF565E6D.toInt() else Look.MUTED); val round = unit * 2; canvas.drawRoundRect(x - half + unit / 2, middle - half + unit / 2, x + half - unit / 2, middle + half - unit / 2, round, round, stroke) }
                canvas.write(words, side + unit * 16, middle - ink.row.line / 2, ink.row, color)
                canvas.write(count, width - side - ink.note.measureText(count), middle - ink.note.line / 2, ink.note, on(if (none) 0xFF565E6D.toInt() else Look.MUTED))
            }
            else -> {}
        }
    }
}
internal class RailAdapter(private val ink: Ink, private val width: Int, private val toggleGroup: (String) -> Unit, private val toggle: (String) -> Unit, private val mode: (String) -> Unit) : RecyclerView.Adapter<RailAdapter.Holder>() {
    class Holder(view: View) : RecyclerView.ViewHolder(view)
    var items: List<RailItem> = emptyList(); private set
    fun submit(next: List<RailItem>) { val old = items; items = next; follow(old, next) { it.key } }
    override fun getItemCount() = items.size
    override fun getItemViewType(position: Int) = when (items[position]) { is RailItem.Group -> 0; is RailItem.Modes -> 1; is RailItem.Choice -> 2 }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        if (type == 1) return Holder(LinearLayout(ink.context).apply {
            clipChildren = false; layoutParams = ViewGroup.LayoutParams(this@RailAdapter.width, ink.px(30)); setPadding(0, ink.px(2), 0, ink.px(2))
            // The words of the three differ in length: 单选, 同时满足, 满足其一.
            for (at in 0..2) addView(context.pill("", 10.5, 0) { (tag as? RailItem.Modes)?.modes?.getOrNull(at)?.let { mode(it.id) } }, LinearLayout.LayoutParams(0, MATCH, if (at == 0) 2f else 3f).apply { if (at > 0) leftMargin = ink.px(4) })
        })
        return RailCell(ink).run {
            layoutParams = ViewGroup.LayoutParams(this@RailAdapter.width, ink.px(if (type == 0) 28 else 25))
            Holder(this).also { holder -> setOnClickListener { when (val item = items.getOrNull(holder.bindingAdapterPosition)) { is RailItem.Group -> toggleGroup(item.id); is RailItem.Choice -> toggle(item.option.id); else -> {} } } }
        }
    }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val item = items[position]
        if (item is RailItem.Modes) (holder.itemView as LinearLayout).run { tag = item; item.modes.forEachIndexed { at, mode -> (getChildAt(at) as TvButton).run { text = mode.title; isSelected = mode.selected; contentDescription = "${item.title}的选法：${mode.title}" + if (mode.selected) "，已选" else "" } } }
        else (holder.itemView as RailCell).show(item, width)
    }
}

// The wall

/** One line of the wall's list: a quarter's heading, or cards: a row of posters, a single work of the list view, or none for the names of its columns. */
internal class WallLine(val title: String?, val cards: List<AnimeWallCard>)

internal class WallAdapter(
    private val ink: Ink, private val picture: Int, private val gap: Int, private val images: Images, private val column: Column, private val url: (AnimePoster?, Int) -> String?,
    /** The focus is on the card at this place. */ private val focused: (Int) -> Unit, private val open: (AnimeWallCard) -> Unit, private val more: (AnimeWallCard) -> Unit,
) : RecyclerView.Adapter<WallAdapter.Holder>(), WallCards {
    class Holder(view: View) : RecyclerView.ViewHolder(view) { var line: WallLine? = null }
    private var lines: List<WallLine> = emptyList(); private var layout = AnimeWallLayout.POSTERS; private var shown: AnimeArrangement? = null
    /** For every card the line it is in, and for every line the place of its first card. */
    private var lineOf = IntArray(0); private var firstOf = IntArray(0)
    private val ids = HashMap<String, Long>()
    /** The card the info bar is about. */
    var marked: String? = null; set(id) { if (field == id) return; field = id; for (cell in bound) mark(cell) }
    private val bound = HashSet<Holder>()
    init { setHasStableIds(true) }

    override val size get() = lineOf.size
    override val first get() = if (lines.firstOrNull()?.cards?.isEmpty() == true) 1 else 0
    override fun lineOf(card: Int) = lineOf[card]
    override fun columnOf(card: Int) = card - firstOf[lineOf[card]]
    override val leap get() = if (layout == AnimeWallLayout.LIST) 10 else COLUMNS * 4
    override val ahead get() = PosterCell.height(ink, picture)
    /** Answers whether other cards stand in other places now. A card that only says something new is drawn again where it is. */
    fun submit(next: AnimeArrangement, layout: AnimeWallLayout): Boolean {
        val same = shown.let { it != null && this.layout == layout && it.sections.size == next.sections.size && it.sections.indices.all { at -> it.sections[at].title == next.sections[at].title } && it.cards.size == next.cards.size && it.cards.indices.all { at -> it.cards[at].id == next.cards[at].id } }
        shown = next; this.layout = layout
        lines = if (next.cards.isEmpty()) emptyList() else if (layout == AnimeWallLayout.LIST) listOf(WallLine(null, emptyList())) + next.cards.map { WallLine(null, listOf(it)) }
            else next.sections.flatMap { section -> (if (section.title == null) emptyList() else listOf(WallLine(section.title, emptyList()))) + section.cards.chunked(COLUMNS) { WallLine(null, it.toList()) } }
        if (same) { notifyItemRangeChanged(0, lines.size, Unit); return false }
        lineOf = IntArray(next.cards.size); firstOf = IntArray(lines.size); var card = 0
        lines.forEachIndexed { at, line -> firstOf[at] = card; repeat(line.cards.size) { lineOf[card++] = at } }
        notifyDataSetChanged(); return true
    }
    override fun onAttachedToRecyclerView(view: RecyclerView) = view.recycledViewPool.setMaxRecycledViews(WORK, 24)
    override fun getItemCount() = lines.size
    override fun getItemViewType(position: Int) = if (lines[position].cards.isEmpty()) (if (layout == AnimeWallLayout.LIST) NAMES else HEADING) else if (layout == AnimeWallLayout.LIST) WORK else POSTERS
    override fun getItemId(position: Int): Long { val line = lines[position]; val key = "${getItemViewType(position)} " + (line.cards.firstOrNull()?.id ?: line.title); return ids.getOrPut(key) { ids.size.toLong() } }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder = when (type) {
        HEADING -> Holder(HeadingCell(ink))
        NAMES -> Holder(LineCell(ink).apply { isFocusable = false; isClickable = false; layoutParams = ViewGroup.LayoutParams(MATCH, ink.px(20)) })
        WORK -> LineCell(ink).let { cell -> cell.layoutParams = ViewGroup.LayoutParams(MATCH, ink.px(30)); Holder(cell).also { holder -> listen(cell, holder, 0); cell.onFocused = { on -> if (on) report(holder, 0) } } }
        else -> {
            val cells = List(COLUMNS) { PosterCell(ink, picture) }; val holder = Holder(CellRow(ink.context, cells, picture, gap, PosterCell.height(ink, picture), column))
            cells.forEachIndexed { at, cell -> listen(cell.card, holder, at); cell.card.onFocused = { on -> if (on) report(holder, at) } }
            holder
        }
    }
    private fun listen(view: View, holder: Holder, at: Int) { view.setOnClickListener { holder.line?.cards?.getOrNull(at)?.let(open) }; view.setOnLongClickListener { holder.line?.cards?.getOrNull(at)?.let(more); true } }
    /** A line whose place is not settled yet says nothing: its card may be another one after the next layout. */
    private fun report(holder: Holder, at: Int) { val position = holder.bindingAdapterPosition; if (position != RecyclerView.NO_POSITION && holder.line?.cards?.firstOrNull()?.id == lines.getOrNull(position)?.cards?.firstOrNull()?.id) focused(firstOf[position] + at) }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val line = lines[position]; holder.line = line; bound += holder
        when (val view = holder.itemView) {
            is HeadingCell -> view.show(line.title.orEmpty())
            is LineCell -> line.cards.firstOrNull()?.let { view.show(it.face, it.columns) }
            is CellRow<*> -> view.cells.forEachIndexed { at, cell ->
                val card = line.cards.getOrNull(at); cell as PosterCell; cell.visibility = if (card == null) View.INVISIBLE else View.VISIBLE
                if (card == null) cell.clear(images) else card.face.let { face -> cell.show(card.id, face, card.columns.status, images) { url(face.poster, picture) } }
            }
        }
        mark(holder)
    }
    private fun mark(holder: Holder) { when (val view = holder.itemView) { is LineCell -> view.marked = holder.line?.cards?.firstOrNull()?.id.let { it != null && it == marked }; is CellRow<*> -> view.cells.forEachIndexed { at, cell -> (cell as PosterCell).marked = holder.line?.cards?.getOrNull(at)?.id.let { it != null && it == marked } } } }
    override fun onViewRecycled(holder: Holder) { bound -= holder; holder.line = null; (holder.itemView as? CellRow<*>)?.cells?.forEach { (it as PosterCell).clear(images) } }
    companion object { const val COLUMNS = 6; private const val POSTERS = 0; private const val HEADING = 1; private const val NAMES = 2; const val WORK = 3 }
}
/** A quarter's name over its rows, or a shelf's under the week. */
internal class HeadingCell(private val ink: Ink) : View(ink.context) {
    private val words = ink.paint(13, bold = true); private var title = ""
    init { layoutParams = ViewGroup.LayoutParams(MATCH, ink.px(24)) }
    fun show(title: String) { this.title = title; contentDescription = title; invalidate() }
    override fun onDraw(canvas: Canvas) {
        val top = (height - words.line) / 2; ink.fill.color = Look.accent; canvas.drawRect(ink.px(1).toFloat(), top + ink.px(2), ink.px(3).toFloat(), top + words.line - ink.px(2), ink.fill)
        canvas.write(title, ink.px(9).toFloat(), top, words, Look.TEXT)
    }
}
