package top.tigerest.tv.ui.anime

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.ImageView
import top.tigerest.tv.Images
import top.tigerest.tv.core.anime.AnimeCardColumns
import top.tigerest.tv.core.anime.AnimeCardFace
import top.tigerest.tv.core.anime.AnimeScheduleEntry
import top.tigerest.tv.core.anime.AnimeScheduleKind
import top.tigerest.tv.ui.*
import kotlin.math.abs

// The cells of the anime pages and the line of a list they stand in. A cell writes its words itself: with a text view for
// each of them, a row of posters that comes into sight would cost a slow box several times as much.

internal const val RED = 0xFFEB5752.toInt()
/** Two solid colours mixed, so that nothing has to be blended while a list moves. */
internal fun mix(under: Int, over: Int, part: Float): Int {
    fun one(from: (Int) -> Int) = (from(under) * (1 - part) + from(over) * part).toInt()
    return Color.rgb(one(Color::red), one(Color::green), one(Color::blue))
}

/** The paints of a page's cells. All drawing is on the main thread, so a cell may set a colour before it draws. */
internal class Ink(val context: Context) {
    private val unit = context.resources.displayMetrics.density // Not "density": a TextPaint has a field of that name.
    fun px(dp: Number): Int = Math.round(dp.toFloat() * unit)
    fun paint(size: Number, bold: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = size.toFloat() * unit; if (bold) typeface = Typeface.DEFAULT_BOLD }
    val title = paint(12, bold = true); val note = paint(10.5); val mark = paint(10, bold = true); val tight = paint(9, bold = true); val tiny = paint(7.5, bold = true); val slot = paint(11, bold = true); val row = paint(12); val initial = paint(42, bold = true)
    val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private var shades = 0 to Paint()
    /** Dark enough behind the words at a poster's foot that white can be read over a light picture. */
    fun shade(height: Int): Paint {
        if (shades.first != height) shades = height to Paint().apply { shader = LinearGradient(0f, height - px(30).toFloat(), 0f, height.toFloat(), intArrayOf(0, 0x9E000000.toInt(), 0xE6000000.toInt()), floatArrayOf(0f, .45f, 1f), Shader.TileMode.CLAMP) }
        return shades.second
    }
    fun box(canvas: Canvas, left: Float, top: Float, right: Float, bottom: Float, radius: Number, color: Int) { fill.color = color; val round = radius.toFloat() * unit; canvas.drawRoundRect(left, top, right, bottom, round, round, fill) }
}
/** The text as far as it fits into [width]. */
internal fun TextPaint.fit(text: String, width: Int): String = if (text.isEmpty() || width <= 0) "" else TextUtils.ellipsize(text, this, width.toFloat(), TextUtils.TruncateAt.END).toString()
internal fun TextPaint.lines(text: String, width: Int, lines: Int, spacing: Float = 1f): StaticLayout =
    StaticLayout.Builder.obtain(text, 0, text.length, this, width).setMaxLines(lines).setEllipsize(TextUtils.TruncateAt.END).setIncludePad(false).setLineSpacing(0f, spacing).setAlignment(Layout.Alignment.ALIGN_NORMAL).build()
/** Writes [text] with its line beginning at [top]; answers how far it reached. */
internal fun Canvas.write(text: String, x: Float, top: Float, paint: TextPaint, color: Int): Float { if (text.isEmpty()) return x; paint.color = color; drawText(text, x, top - paint.ascent(), paint); return x + paint.measureText(text) }
internal fun Canvas.write(text: StaticLayout, x: Float, top: Float, color: Int) { text.paint.color = color; save(); translate(x, top); text.draw(this); restore() }
internal val TextPaint.line get() = descent() - ascent()

/** In the place of a picture that the server does not have: a colour of the work's own, and its whole name in it. */
private class NamePlate(private val ink: Ink, id: String, private val title: String) : Drawable() {
    private val paint = Paint(); private val colour = hue(id); private var words: StaticLayout? = null
    override fun onBoundsChange(bounds: Rect) {
        paint.shader = LinearGradient(0f, 0f, bounds.width().toFloat(), bounds.height().toFloat(), Color.HSVToColor(floatArrayOf(colour, .38f, .34f)), Color.HSVToColor(floatArrayOf((colour + 24) % 360, .5f, .15f)), Shader.TileMode.CLAMP)
        val room = bounds.width() - 2 * ink.px(SIDE); words = if (room <= 0) null else ink.title.lines(title, room, ((bounds.height() - ink.px(34)) / ink.title.line).toInt().coerceIn(1, 5))
    }
    override fun draw(canvas: Canvas) {
        canvas.drawRect(bounds, paint); val words = words ?: return
        ink.fill.color = 0x40FFFFFF; val x = ink.px(SIDE).toFloat(); val y = (bounds.height() - words.height) / 2f
        canvas.drawRect(x, y - ink.px(7), x + ink.px(16), y - ink.px(5), ink.fill); canvas.write(words, x, y, 0xD9FFFFFF.toInt())
    }
    override fun setAlpha(alpha: Int) {}
    override fun setColorFilter(filter: ColorFilter?) {}
    @Deprecated("Deprecated in Java") override fun getOpacity() = PixelFormat.OPAQUE
    private companion object { const val SIDE = 10 }
}
/** A colour that stays with the work. By the golden ratio, so that works with ids one after the other, neighbours on a wall, are far apart. */
private fun hue(id: String) = id.toByteArray().fold(0) { sum, byte -> (sum * 31 + (byte.toInt() and 255)) % 1000 } * .618034f % 1 * 360

/** Until a work has a poster: its own colour and the first character of its name. */
private class Blank(private val ink: Ink, id: String, title: String) : Drawable() {
    private val letter = title.take(if (title.isNotEmpty() && Character.isHighSurrogate(title[0])) 2 else 1); private val paint = Paint()
    private val hue = hue(id)
    override fun onBoundsChange(bounds: Rect) {
        paint.shader = LinearGradient(0f, 0f, bounds.width().toFloat(), bounds.height().toFloat(), Color.HSVToColor(floatArrayOf(hue, .55f, .5f)), Color.HSVToColor(floatArrayOf((hue + 29) % 360, .7f, .18f)), Shader.TileMode.CLAMP)
    }
    override fun draw(canvas: Canvas) {
        canvas.drawRect(bounds, paint)
        if (bounds.width() > ink.px(60)) canvas.write(letter, (bounds.width() - ink.initial.measureText(letter)) / 2, (bounds.height() - ink.initial.line) / 2, ink.initial, 0x38FFFFFF)
    }
    override fun setAlpha(alpha: Int) {}
    override fun setColorFilter(filter: ColorFilter?) {}
    @Deprecated("Deprecated in Java") override fun getOpacity() = PixelFormat.OPAQUE
}

/** What lies on a poster: the score, the episodes left or the tick, the ribbon, the line of progress. */
private class Marks(private val ink: Ink) : View(ink.context) {
    private var face: AnimeCardFace? = null; private var score = ""; private var ribbon = ""; private var small = false
    fun show(face: AnimeCardFace?, width: Int) {
        this.face = face; if (face == null) return invalidate()
        score = face.score?.let { "★ $it" }.orEmpty()
        val room = width - ink.px(if (face.airing) 17 else 10); small = ink.mark.measureText(face.ribbon) > room
        // 「第 2 季 · 更新至 07 / 12」 is a little long for a poster: closer and smaller rather than cut off.
        ribbon = if (small) ink.tight.fit(face.ribbon.replace(" / ", "/").replace("第 ", "第").replace(" 季", "季"), room) else face.ribbon; invalidate()
    }
    override fun onDraw(canvas: Canvas) {
        val face = face ?: return; val gap = ink.px(4).toFloat(); val high = ink.px(15).toFloat(); val inset = (high - ink.mark.line) / 2; val dark = 0xB8000000.toInt()
        if (score.isNotEmpty()) {
            val source = face.scoreSource.orEmpty(); val words = ink.mark.measureText(score)
            ink.box(canvas, gap, gap, gap * 3 + words + if (source.isEmpty()) 0f else ink.tiny.measureText(source) + gap / 2, gap + high, 3, dark)
            canvas.write(score, gap * 2, gap + inset, ink.mark, if (face.scoreHigh) Look.accent else Color.WHITE)
            canvas.write(source, gap * 2.5f + words, gap + high - inset - ink.tiny.line, ink.tiny, 0xB3FFFFFF.toInt())
        }
        val right = width - gap; val left = face.unwatched ?: 0
        if (face.finished || left > 0) {
            // Red is for an episode that has just arrived; the rest are plain.
            val text = if (face.finished) "✓" else "$left"; val words = ink.mark.measureText(text); val wide = maxOf(high, words + gap * 2)
            ink.box(canvas, right - wide, gap, right, gap + high, 7.5, if (face.hasNew && !face.finished) RED else dark)
            canvas.write(text, right - (wide + words) / 2, gap + inset, ink.mark, Color.WHITE)
        }
        val done = face.progress; val foot = height - if (done == null) 0f else ink.px(2).toFloat()
        if (ribbon.isNotEmpty()) {
            canvas.drawRect(0f, height - ink.px(30).toFloat(), width.toFloat(), height.toFloat(), ink.shade(height)); var x = ink.px(5).toFloat(); val top = foot - ink.px(4) - ink.mark.line
            if (face.airing) { ink.fill.color = Look.accent; canvas.drawCircle(x + gap / 2, top + ink.mark.line / 2, gap / 2, ink.fill); x += ink.px(7) }
            canvas.write(ribbon, x, if (small) top + (ink.mark.line - ink.tight.line) / 2 else top, if (small) ink.tight else ink.mark, Color.WHITE)
        }
        if (done != null) {
            ink.fill.color = 0xFF50545C.toInt(); canvas.drawRect(0f, foot, width.toFloat(), height.toFloat(), ink.fill)
            ink.fill.color = Look.accent; canvas.drawRect(0f, foot, width * done.toFloat().coerceIn(.02f, 1f), height.toFloat(), ink.fill)
        }
    }
}

/** A work on the wall: the picture with its marks, and under it the title and [notes] lines. [named]: a work without a picture shows its name in the picture's place. */
internal class PosterCell(private val ink: Ink, private val picture: Int, private val tall: Int = picture * 3 / 2, private val notes: Int = 2, private val named: Boolean = false) : FrameLayout(ink.context) {
    val card = FocusCard(context, ink.px(6).toFloat())
    private val image = ImageView(context).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
    private val marks = Marks(ink)
    private var face: AnimeCardFace? = null; private var id: String? = null; private var title: StaticLayout? = null; private var line = ""; private var tags = ""
    /** The info bar is about this one. */
    var marked = false; set(on) { if (field != on) { field = on; invalidate() } }
    init {
        setWillNotDraw(false); clipChildren = false; clipToPadding = false
        card.content.addView(image, frame()); card.content.addView(marks, frame()); addView(card, LayoutParams(picture, tall))
    }
    /** Nothing is done for a card that looks as it did. [whole]: the picture has another shape than its place and is shown in full. */
    fun show(id: String, face: AnimeCardFace, status: String, images: Images, whole: Boolean = false, url: () -> String?) {
        if (this.id == id && this.face == face) return
        image.scaleType = if (whole) ImageView.ScaleType.FIT_CENTER else ImageView.ScaleType.CENTER_CROP
        val before = this.face; this.id = id; this.face = face; val width = picture - ink.px(2)
        title = ink.title.lines(face.title, width, 2); line = ink.note.fit(face.line, width); tags = ink.note.fit(face.tags.joinToString(" · "), width)
        marks.show(face, picture); card.contentDescription = listOf(face.title, face.ribbon, status).filter { it.isNotEmpty() }.joinToString("，")
        if (face.poster == null) image.background = if (named) NamePlate(ink, id, face.title) else Blank(ink, id, face.title) else if (before?.poster == null) image.setBackgroundColor(Look.SURFACE)
        images.load(image, url(), picture); invalidate()
    }
    fun clear(images: Images) { id = null; face = null; images.clear(image) }
    /** The place of a work that was not read yet. */
    fun wait(images: Images) { if (id == null && title == null && image.background != null) return; clear(images); title = null; image.setBackgroundColor(Look.SURFACE); marks.show(null, picture); card.contentDescription = "正在读取"; invalidate() }
    override fun onDraw(canvas: Canvas) {
        val title = title ?: return; val x = ink.px(1).toFloat(); var y = tall + ink.px(10).toFloat()
        canvas.write(title, x, y, if (marked) Look.accent else Look.TEXT); y += title.height + ink.px(2)
        if (line.isNotEmpty()) { canvas.write(line, x, y, ink.note, Look.MUTED); y += ink.note.line }
        if (notes > 1) canvas.write(tags, x, y, ink.note, Look.FAINT)
    }
    companion object { /** The picture, and its words when the title takes two lines. */ fun height(ink: Ink, picture: Int, tall: Int = picture * 3 / 2, notes: Int = 2) = tall + ink.px(12) + (ink.title.line * 2 + ink.note.line * notes).toInt() + ink.px(2) }
}

/** A cell that fills with white under the focus. */
internal abstract class PlainCell(protected val ink: Ink) : FrameLayout(ink.context) {
    var onFocused: ((Boolean) -> Unit)? = null
    init { isFocusable = true; isClickable = true; setWillNotDraw(false) }
    override fun onFocusChanged(on: Boolean, direction: Int, previous: Rect?) { super.onFocusChanged(on, direction, previous); invalidate(); onFocused?.invoke(on) }
    protected fun ground(canvas: Canvas) { if (isFocused) ink.box(canvas, 0f, 0f, width.toFloat(), height.toFloat(), 6, Color.WHITE) }
    /** A colour of the page, or its counterpart on the white. */
    protected fun on(color: Int) = if (!isFocused) color else if (color == Look.TEXT) Look.INK else INK_SOFT
    companion object { const val INK_SOFT = 0xFF4A5160.toInt() }
}

/** The columns of a list view: their names, and how wide each after the first is in dp. */
internal class LineColumns(val names: List<String>, val widths: List<Int>) { companion object { val ANIME = LineColumns(listOf("片名", "季度", "集数", "评分", "排名", "动画制作", "入库", "状态"), listOf(108, 58, 52, 38, 84, 62, 36)) } }
/** A work as a line of the list view; without a work it names the columns. */
internal class LineCell(ink: Ink, private val columns: LineColumns = LineColumns.ANIME) : PlainCell(ink) {
    private var asked: List<String> = columns.names; private var words = asked; private var shown = 0
    var marked = false; set(on) { if (field != on) { field = on; invalidate() } }
    fun show(face: AnimeCardFace, columns: AnimeCardColumns) = show(listOf(face.title, columns.quarter, columns.episodes, listOfNotNull(face.score, face.scoreSource).joinToString(" "), columns.rank.orEmpty(), columns.studio.orEmpty(), columns.added, columns.status), listOf(face.title, columns.episodes, columns.status))
    /** What stands in the columns, and what is said of the line. */
    fun show(next: List<String>, said: List<String>) {
        if (next == asked) return
        asked = next; shown = 0; contentDescription = said.filter { it.isNotEmpty() }.joinToString("，"); invalidate()
    }
    private fun name(width: Int) = width - ink.px(SIDE * 2) - columns.widths.sumOf { ink.px(it + GAP) }
    override fun onDraw(canvas: Canvas) {
        if (shown != width) { shown = width; words = asked.mapIndexed { at, text -> if (at == 0) ink.row.fit(text, name(width)) else ink.note.fit(text, ink.px(columns.widths[at - 1])) } }
        ground(canvas); val head = asked === columns.names; var x = ink.px(SIDE).toFloat()
        words.forEachIndexed { at, text ->
            val paint = if (at == 0 && !head) ink.row else ink.note
            canvas.write(text, x, (height - paint.line) / 2, paint, if (head) Look.FAINT else if (marked && !isFocused) Look.accent else on(if (at == 0) Look.TEXT else Look.MUTED))
            x += (if (at == 0) name(width) else ink.px(columns.widths[at - 1])) + ink.px(GAP)
        }
    }
    private companion object { const val GAP = 8; const val SIDE = 10 }
}

/** A broadcast in the week's table, or a title of the shelves under it, which is only words. */
internal class SlotCell(ink: Ink, private val wide: Int) : PlainCell(ink) {
    private val image = ImageView(context).apply {
        scaleType = ImageView.ScaleType.CENTER_CROP; clipToOutline = true
        outlineProvider = object : ViewOutlineProvider() { override fun getOutline(view: View, outline: Outline) = outline.setRoundRect(0, 0, view.width, view.height, ink.px(3).toFloat()) }
    }
    private val pictureWidth = ink.px(30); private var title: StaticLayout? = null; private var time = ""; private var state = ""; private var following = false; private var kind = AnimeScheduleKind.IN
    init { addView(image, LayoutParams(pictureWidth, ink.px(45)).apply { leftMargin = ink.px(6); topMargin = ink.px(6) }) }
    /** Nothing is broadcast on this day. */
    fun showNone() { isFocusable = false; title = null; image.visible(false); contentDescription = null; invalidate() }
    fun show(entry: AnimeScheduleEntry, images: Images, url: () -> String?) {
        isFocusable = true; following = entry.following; kind = entry.kind; val room = wide - left() - ink.px(4)
        title = ink.slot.lines(entry.title, room, 2); time = ink.note.fit(listOfNotNull(entry.time, entry.episode).joinToString(" · "), room)
        // 「已入库 · 还有 2 集没看」: the column has room for what is to do; the info bar says all of it.
        state = ink.note.fit(entry.state.substringAfter(" · "), room)
        contentDescription = listOfNotNull(entry.title, if (following) "在追" else null, entry.time, entry.episode, entry.state).joinToString("，")
        image.visible(true); image.setBackgroundColor(Look.RAISED); image.imageAlpha = if (kind == AnimeScheduleKind.ABSENT) 110 else 255; images.load(image, url(), pictureWidth)
        invalidate()
    }
    fun clear(images: Images) = images.clear(image)
    private fun left() = ink.px(42)
    override fun onDraw(canvas: Canvas) {
        val title = title ?: run { canvas.write("—", (width - ink.note.measureText("—")) / 2, ink.px(16).toFloat(), ink.note, Look.FAINT); return }
        ground(canvas); val x = left().toFloat(); val absent = kind == AnimeScheduleKind.ABSENT
        if (following) ink.box(canvas, 0f, ink.px(8).toFloat(), ink.px(2).toFloat(), height - ink.px(8).toFloat(), 1, on(Look.accent))
        var y = ink.px(5).toFloat()
        canvas.write(title, x, y, on(if (absent) Look.FAINT else Look.TEXT))
        y += title.height + ink.px(1)
        if (time.isNotEmpty()) { canvas.write(time, x, y, ink.note, on(if (absent) Look.FAINT else Look.MUTED)); y += ink.note.line }
        canvas.write(state, x, y, ink.note, on(when (kind) { AnimeScheduleKind.NEW -> Look.accent; AnimeScheduleKind.WAITING -> Look.WARN; AnimeScheduleKind.IN -> Look.MUTED; else -> Look.FAINT }))
    }
}

/** 「已播完 37 部」: a press puts its works under it, another takes them away. */
internal class FoldCell(ink: Ink) : PlainCell(ink) {
    private val mark = android.graphics.Path(); private var title = ""; private var count = ""; private var open = false
    fun show(title: String, count: Int, open: Boolean) {
        this.title = title; this.count = "$count 部"; this.open = open
        contentDescription = "$title，$count 部，" + if (open) "已展开" else "已收起"; invalidate()
    }
    override fun onDraw(canvas: Canvas) {
        if (!isFocused) ink.box(canvas, 0f, 0f, width.toFloat(), height.toFloat(), 6, if (open) mix(Look.GROUND, Look.accent, .16f) else Look.SURFACE)
        ground(canvas); val top = (height - ink.slot.line) / 2; val low = top + ink.slot.line - ink.note.line - ink.px(.5)
        val x = canvas.write(title, ink.px(10).toFloat(), top, ink.slot, on(if (open) Look.accent else Look.TEXT)); canvas.write(count, x + ink.px(6), low, ink.note, on(Look.MUTED))
        val right = width - ink.px(10).toFloat(); val wide = ink.px(9).toFloat(); val half = ink.px(5) / 2f * if (open) -1 else 1; val middle = height / 2f
        mark.rewind(); mark.moveTo(right - wide, middle - half); mark.lineTo(right, middle - half); mark.lineTo(right - wide / 2, middle + half); mark.close()
        ink.fill.color = on(Look.MUTED); canvas.drawPath(mark, ink.fill)
    }
}

/** The column the focus is in, kept from line to line. */
internal class Column { var at = 0 }

/**
 * Cells side by side, as one line of a list that is recycled as a whole. The focus comes in at the column it had on the
 * line before, or at the cell nearest to it. [step] may send it elsewhere.
 */
internal class CellRow<C : View>(context: Context, val cells: List<C>, private val cellWidth: Int, private val gap: Int, private val high: Int, private val column: Column, private val cellHeight: Int = high) : ViewGroup(context) {
    var step: ((from: Int, direction: Int) -> View?)? = null
    /** A column with a colour of its own behind it: today's. */
    var band = -1; set(value) { if (field != value) { field = value; invalidate() } }
    private val paint = Paint().apply { color = mix(Look.GROUND, Look.accent, .09f) }
    init { cells.forEach(::addView); clipChildren = false; setWillNotDraw(false); layoutParams = LayoutParams(MATCH, high) }
    override fun onMeasure(width: Int, height: Int) {
        val wide = MeasureSpec.makeMeasureSpec(cellWidth, MeasureSpec.EXACTLY); val tall = MeasureSpec.makeMeasureSpec(cellHeight, MeasureSpec.EXACTLY)
        for (cell in cells) cell.measure(wide, tall)
        setMeasuredDimension(MeasureSpec.getSize(width), high)
    }
    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) = cells.forEachIndexed { at, cell -> val x = at * (cellWidth + gap); cell.layout(x, 0, x + cellWidth, cellHeight) }
    override fun onDraw(canvas: Canvas) { if (band >= 0) { val x = band * (cellWidth + gap).toFloat(); canvas.drawRect(x - gap / 2f, 0f, x + cellWidth + gap / 2f, height.toFloat(), paint) } }
    fun cell(at: Int): C? = cells.indices.filter { cells[it].visibility == VISIBLE && cells[it].hasFocusable() }.minByOrNull { abs(it - at) }?.let(cells::get)
    override fun addFocusables(views: ArrayList<View>, direction: Int, mode: Int) { if (hasFocus()) super.addFocusables(views, direction, mode) else cell(column.at)?.addFocusables(views, direction, mode) }
    override fun onRequestFocusInDescendants(direction: Int, previous: Rect?) = cell(column.at)?.requestFocus() == true
    override fun focusSearch(focused: View?, direction: Int): View? = step?.let { it(cells.indexOfFirst { cell -> cell.hasFocus() }, direction) } ?: super.focusSearch(focused, direction)
}
