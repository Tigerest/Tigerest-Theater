package top.tigerest.tv.ui.browse

import android.view.View
import android.view.ViewGroup
import androidx.recyclerview.widget.RecyclerView
import top.tigerest.tv.Images
import top.tigerest.tv.core.LibraryCard
import top.tigerest.tv.core.LibraryLook
import top.tigerest.tv.core.LibraryWorks
import top.tigerest.tv.core.anime.AnimePoster
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.anime.CellRow
import top.tigerest.tv.ui.anime.Column
import top.tigerest.tv.ui.anime.Ink
import top.tigerest.tv.ui.anime.LineCell
import top.tigerest.tv.ui.anime.LineColumns
import top.tigerest.tv.ui.anime.PosterCell
import top.tigerest.tv.ui.anime.WallCards

/**
 * The cards of an ordinary library: posters, wide pictures or lines. Every work has its place from the start, and a place is
 * blank until the server's answer for it is there; so the line under the focus stays the same whatever arrives.
 */
internal class LibraryCells(
    private val ink: Ink, /** false for works that have no score: the list gives the room to the names. */ private val scores: Boolean, private var width: Int, private val gap: Int, private val images: Images, private val column: Column, private val url: (AnimePoster?, Int) -> String?,
    /** The focus is on the card at this place. */ private val focused: (Int) -> Unit, private val open: (Int) -> Unit, private val more: (Int) -> Unit,
) : RecyclerView.Adapter<LibraryCells.Holder>(), WallCards {
    class Holder(view: View) : RecyclerView.ViewHolder(view)
    private var works: LibraryWorks? = null; private var look = LibraryLook.POSTERS
    override var size = 0; private set
    private val listed get() = look == LibraryLook.LIST
    /** 1 where the cards have the whole page: a row is one card longer, and the cards stay about as large. */
    private var extra = 0
    private fun columns(look: LibraryLook) = when (look) { LibraryLook.LIST -> 1; LibraryLook.WIDE -> WIDE + extra; LibraryLook.POSTERS -> POSTERS + extra }
    private val columns get() = columns(look)
    /** The place of the card the info bar is about. */
    var marked = -1; set(at) { if (field == at) return; field = at; for (holder in bound) mark(holder) }
    private val bound = HashSet<Holder>()
    private fun <T> columns(all: List<T>, first: Int = 0) = if (scores) all else all.filterIndexed { at, _ -> at + first != SCORE }
    private val lines = LineColumns(columns(LibraryCard.COLUMNS), columns(WIDTHS, 1)); private val waiting = listOf("正在读取…") + List(lines.widths.size) { "" }
    init { setHasStableIds(true) }

    // The first line of the list view names its columns.
    override val first get() = if (listed && size > 0) 1 else 0
    override fun lineOf(card: Int) = card / columns + first
    override fun columnOf(card: Int) = card % columns
    override val leap get() = if (listed) 10 else columns * if (look == LibraryLook.WIDE) 5 else 4
    override val ahead get() = PosterCell.height(ink, picture(columns(LibraryLook.POSTERS)))
    private fun picture(columns: Int) = (width - (columns - 1) * gap) / columns

    /** Another answer, or another view of it. */
    fun submit(next: LibraryWorks, look: LibraryLook) { works = next; size = next.size; this.look = look; notifyDataSetChanged() }
    /** The page has another width for the cards. */
    fun spread(width: Int, whole: Boolean) { this.width = width; extra = if (whole) 1 else 0; notifyDataSetChanged() }
    /** The cards at these places say something else now, and there may be more of them. */
    fun changed(places: IntRange) {
        val before = itemCount; size = works?.size ?: 0; val grown = itemCount - before
        if (!places.isEmpty() && places.first < size) { val from = lineOf(places.first); val to = minOf(lineOf(minOf(places.last, size - 1)), before - 1); if (to >= from) notifyItemRangeChanged(from, to - from + 1, Unit) }
        if (grown > 0) notifyItemRangeInserted(before, grown)
    }
    override fun getItemCount() = if (size == 0) 0 else (size - 1) / columns + 1 + first
    override fun getItemViewType(position: Int) = if (listed && position == 0) NAMES else look.ordinal + if (listed) 0 else extra * SPREAD
    override fun getItemId(position: Int) = getItemViewType(position) * 1_000_000L + position
    override fun onAttachedToRecyclerView(view: RecyclerView) = view.recycledViewPool.setMaxRecycledViews(LibraryLook.LIST.ordinal, 24)

    private fun place(holder: Holder, at: Int): Int? = holder.bindingAdapterPosition.takeIf { it != RecyclerView.NO_POSITION }?.let { (it - first) * columns + at }?.takeIf { it in 0 until size }
    private fun listen(view: View, holder: Holder, at: Int) { view.setOnClickListener { place(holder, at)?.let(open) }; view.setOnLongClickListener { place(holder, at)?.let(more); true } }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder = when (type) {
        NAMES -> Holder(LineCell(ink, lines).apply { isFocusable = false; isClickable = false; layoutParams = ViewGroup.LayoutParams(MATCH, ink.px(20)) })
        LibraryLook.LIST.ordinal -> LineCell(ink, lines).let { cell -> cell.layoutParams = ViewGroup.LayoutParams(MATCH, ink.px(30)); Holder(cell).also { holder -> listen(cell, holder, 0); cell.onFocused = { on -> if (on) place(holder, 0)?.let(focused) } } }
        else -> {
            val wide = type % SPREAD == LibraryLook.WIDE.ordinal; val count = (if (wide) WIDE else POSTERS) + type / SPREAD; val picture = picture(count); val tall = if (wide) picture * 9 / 16 else picture * 3 / 2; val notes = if (wide) 1 else 2
            val cells = List(count) { PosterCell(ink, picture, tall, notes, named = true) }; val holder = Holder(CellRow(ink.context, cells, picture, gap, PosterCell.height(ink, picture, tall, notes), column))
            cells.forEachIndexed { at, cell -> listen(cell.card, holder, at); cell.card.onFocused = { on -> if (on) place(holder, at)?.let(focused) } }
            holder
        }
    }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val works = works ?: return; if (listed && position == 0) return
        bound += holder; val from = (position - first) * columns
        when (val view = holder.itemView) {
            is LineCell -> works[from].let { card -> if (card == null) view.show(waiting, waiting) else view.show(columns(card.columns), listOf(card.title, card.status)) }
            is CellRow<*> -> { val wide = look == LibraryLook.WIDE; view.cells.forEachIndexed { at, cell ->
                cell as PosterCell; cell.visibility = if (from + at < size) View.VISIBLE else View.INVISIBLE; val card = works[from + at]
                if (card == null) cell.wait(images) else card.face(wide).let { face -> cell.show(card.id, face, card.status, images, card.whole(wide)) { url(face.poster, picture(columns)) } }
            } }
        }
        mark(holder)
    }
    private fun mark(holder: Holder) { val from = (holder.bindingAdapterPosition - first) * columns; when (val view = holder.itemView) { is LineCell -> view.marked = from == marked; is CellRow<*> -> view.cells.forEachIndexed { at, cell -> (cell as PosterCell).marked = from + at == marked } } }
    override fun onViewRecycled(holder: Holder) { bound -= holder; (holder.itemView as? CellRow<*>)?.cells?.forEach { (it as PosterCell).clear(images) } }

    private companion object {
        /** As many as on the anime wall; of wide pictures, as many as can still be read under. */
        const val POSTERS = 6; const val WIDE = 4
        const val NAMES = 9; const val SPREAD = 10
        /** Of the columns after the name, in dp. */
        val WIDTHS = listOf(74, 92, 34, 116, 74, 62); val SCORE = LibraryCard.COLUMNS.indexOf("评分")
    }
}
