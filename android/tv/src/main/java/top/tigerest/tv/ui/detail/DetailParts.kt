package top.tigerest.tv.ui.detail

import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.graphics.drawable.StateListDrawable
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.FocusFinder
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.leanback.widget.HorizontalGridView
import androidx.recyclerview.widget.RecyclerView
import org.json.JSONObject
import top.tigerest.tv.AppModel
import top.tigerest.tv.core.Artwork
import top.tigerest.tv.core.DetailText
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.MediaPerson
import top.tigerest.tv.core.Watched
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.played
import top.tigerest.tv.ui.*

/** The picture across the top right, fading into the page on its left and below. One texture: the fade is drawn into it once, after that it only moves with the page. */
internal class Backdrop(context: Context) : ImageView(context) {
    private val side = Paint(); private val foot = Paint()
    init { scaleType = ScaleType.CENTER_CROP; setLayerType(LAYER_TYPE_HARDWARE, null) }
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        super.onSizeChanged(width, height, oldWidth, oldHeight)
        val page = Look.GROUND; val clear = alpha(page, 0f)
        side.shader = LinearGradient(0f, 0f, width.toFloat(), 0f, intArrayOf(page, alpha(page, .8f), clear), floatArrayOf(0f, .16f, .52f), Shader.TileMode.CLAMP)
        foot.shader = LinearGradient(0f, 0f, 0f, height.toFloat(), intArrayOf(clear, alpha(page, .72f), page), floatArrayOf(.42f, .78f, 1f), Shader.TileMode.CLAMP)
    }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (drawable == null) return
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), side); canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), foot)
    }
}

/** Tells when it has a picture: a title in words stands in until then. */
internal class LogoView(context: Context, private val onPicture: (Boolean) -> Unit) : ImageView(context) {
    init { scaleType = ScaleType.FIT_START }
    override fun setImageDrawable(drawable: Drawable?) { super.setImageDrawable(drawable); onPicture(drawable != null) }
}

/**
 * The page: its parts below each other, moved as one so that the part with the focus stands in the middle. Up and down
 * go from part to part, into the view that had the focus there; inside a part the nearest view counts.
 */
internal class PageColumn(context: Context) : FrameLayout(context) {
    private class Part(val view: View, /** What is brought into view with it: a rail comes with its title. */ val whole: View, val top: Boolean)
    /** Moves; an unmoved picture may lie in it under the [column]. */
    val moving = FrameLayout(context)
    val column = context.column().apply { clipChildren = false; clipToPadding = false; setPadding(0, 0, 0, dp(34)) }
    /** Where the focus starts. */
    var first: () -> View? = { null }
    var onFocus: (View) -> Unit = {}
    private val parts = mutableListOf<Part>()
    private val left = HashMap<View, View>()
    private var place = 0
    private val box = Rect()
    init { clipChildren = false; moving.clipChildren = false; moving.addView(column, frame(MATCH, WRAP)); addView(moving, frame(MATCH, WRAP)) }

    /** Adds what up and down stop at. */
    fun part(view: View, whole: View = view, top: Boolean = false) { parts += Part(view, whole, top) }
    override fun measureChildWithMargins(child: View, parentWidth: Int, usedWidth: Int, parentHeight: Int, usedHeight: Int) =
        child.measure(getChildMeasureSpec(parentWidth, 0, MATCH), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) { super.onLayout(changed, left, top, right, bottom); findFocus()?.let(::bring) }

    private fun partOf(view: View): Part? {
        var at: View? = view
        while (at != null && at !== this) { parts.firstOrNull { it.view === at }?.let { return it }; at = at.parent as? View }
        return null
    }
    /** The view of a part to go to, null when it has none now. A list goes back to its chosen entry by itself. */
    private fun entry(part: Part, direction: Int): View? {
        if (!part.view.isShown) return null
        left[part.view]?.takeIf { it.isShown && it.isFocusable && part.view !is RecyclerView && partOf(it) === part }?.let { return it }
        return part.view.getFocusables(direction).firstOrNull { it !is RecyclerView }
    }
    override fun focusSearch(focused: View, direction: Int): View? {
        val part = partOf(focused) ?: return super.focusSearch(focused, direction)
        (part.view as? ViewGroup)?.let { FocusFinder.getInstance().findNextFocus(it, focused, direction) }?.let { return it }
        val step = when (direction) { View.FOCUS_DOWN -> 1; View.FOCUS_UP -> -1; else -> return null }
        var at = parts.indexOf(part) + step
        while (at in parts.indices) { entry(parts[at], direction)?.let { return it }; at += step }
        return null
    }
    override fun onRequestFocusInDescendants(direction: Int, previous: Rect?): Boolean = first()?.requestFocus() == true || super.onRequestFocusInDescendants(direction, previous)
    /** Puts the focus into the part [view], if it can take it. */
    fun enter(view: View): Boolean = parts.firstOrNull { it.view === view }?.let { entry(it, View.FOCUS_DOWN) }?.requestFocus() == true
    override fun requestChildFocus(child: View, focused: View) { super.requestChildFocus(child, focused); partOf(focused)?.let { left[it.view] = focused }; bring(focused); onFocus(focused) }

    private fun bring(focused: View) {
        val part = partOf(focused) ?: return
        if (height == 0) return
        val edge = dp(Look.EDGE_Y)
        val wanted = if (part.top) 0 else {
            box.set(0, 0, part.whole.width, part.whole.height); moving.offsetDescendantRectToMyCoords(part.whole, box)
            if (box.height() <= height - 2 * edge) box.centerY() - height / 2
            else { val from = box.top - edge; val to = box.bottom + edge - height; box.set(0, 0, focused.width, focused.height); moving.offsetDescendantRectToMyCoords(focused, box); (box.centerY() - height / 2).coerceIn(from, to) }
        }.coerceIn(0, maxOf(0, moving.height - height))
        if (wanted == place) return
        place = wanted; moving.animate().translationY(-wanted.toFloat()).setDuration(240).setInterpolator(Look.ease).start()
    }
}

/** One line of cards or buttons across the page. */
internal fun Context.rail(height: Int, gap: Number, above: Number = 0): HorizontalGridView = HorizontalGridView(this).apply {
    setItemSpacing(dp(gap)); clipChildren = false; clipToPadding = false; setHasFixedSize(true); itemAnimator = null
    setPadding(dp(Look.EDGE_X), dp(above), dp(Look.EDGE_X), 0); windowAlignment = HorizontalGridView.WINDOW_ALIGN_BOTH_EDGE; windowAlignmentOffsetPercent = 38f
    layoutParams = linear(MATCH, height + dp(above))
}
internal fun Context.heading(text: String) = label(text, 17, bold = true)
/** Setting a text lays the page out again, and this is called with every step of the focus. */
internal fun TextView.say(text: String) { if (!text.contentEquals(this.text)) this.text = text }

/** An episode in the rail: its still, number and title, then what was watched of it. */
internal class EpisodeCard(context: Context, private val pictureWidth: Int) : FrameLayout(context) {
    private val picture = ImageView(context).apply { scaleType = ImageView.ScaleType.CENTER_CROP; setBackgroundColor(Look.SURFACE) }
    private val check = context.label("✓", 11, bold = true).apply { gravity = Gravity.CENTER; background = round(0x9E000000.toInt(), dp(9).toFloat()) }
    private val tag = context.badge()
    private val line = WatchedLine(context)
    private val title = context.label(size = 12.5, bold = true)
    private val state = context.label(size = 11, color = Look.MUTED)
    val card = FocusCard(context)
    init {
        val pictureHeight = pictureWidth * 9 / 16
        clipChildren = false; clipToPadding = false
        card.content.addView(picture, frame()); card.content.addView(check, frame(dp(18), dp(18), Gravity.TOP or Gravity.START).apply { setMargins(dp(5), dp(5), 0, 0) })
        card.content.addView(tag, frame(WRAP, WRAP, Gravity.BOTTOM or Gravity.END).apply { setMargins(0, 0, dp(5), dp(7)) }); card.content.addView(line, frame(MATCH, dp(3), Gravity.BOTTOM))
        addView(card, FrameLayout.LayoutParams(pictureWidth, pictureHeight))
        addView(title, FrameLayout.LayoutParams(pictureWidth, WRAP).apply { topMargin = pictureHeight + dp(9) }); addView(state, FrameLayout.LayoutParams(pictureWidth, WRAP).apply { topMargin = pictureHeight + dp(27) })
        layoutParams = ViewGroup.LayoutParams(pictureWidth, height(pictureWidth, context))
    }
    fun show(model: AppModel, item: JSONObject, current: Boolean) {
        val number = DetailText.number(item); val name = ItemText.title(item)
        title.text = if (number == null) name else SpannableStringBuilder(number).apply { setSpan(ForegroundColorSpan(Look.MUTED), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE); append("  ").append(name) }
        val watched = ItemText.watched(item)
        state.text = DetailText.progress(item); state.setTextColor(if (watched is Watched.Part) Look.accent else Look.MUTED); check.visible(item.played)
        line.part = (watched as? Watched.Part)?.fraction?.toFloat() ?: 0f
        if (current) tag.showBadge("当前集", Look.accent, Look.INK) else tag.showBadge(DetailText.runtime(item), 0xA8000000.toInt())
        card.contentDescription = listOfNotNull(DetailText.position(item), name, state.text, if (current) "当前集" else null).joinToString("，")
        model.images.load(picture, model.client.value?.artworkUrl(item, Artwork.Purpose.COVER), pictureWidth)
    }
    fun clear(model: AppModel) = model.images.clear(picture)
    companion object { fun height(pictureWidth: Int, context: Context) = pictureWidth * 9 / 16 + context.dp(44) }
}

/** The episodes of the rail. A list that only grew at its ends, or whose marks changed, keeps its views and the focus. */
internal class EpisodeAdapter(private val model: AppModel, private val pictureWidth: Int, private val onNear: (position: Int) -> Unit, private val onLong: (JSONObject) -> Unit, private val onClick: (JSONObject) -> Unit) : RecyclerView.Adapter<EpisodeAdapter.Holder>() {
    class Holder(val card: EpisodeCard) : RecyclerView.ViewHolder(card)
    var items: List<JSONObject> = emptyList(); private set
    /** The episode the page is about. */
    var current: String? = null; set(value) { if (field == value) return; val both = listOf(field, value); field = value; items.forEachIndexed { at, item -> if (item.itemId in both) notifyItemChanged(at, item) } }
    override fun getItemCount() = items.size
    fun submit(next: List<JSONObject>) {
        val old = items; items = next
        val at = if (old.isEmpty()) -1 else next.indexOfFirst { it.itemId == old[0].itemId }
        if (at < 0 || next.size - at < old.size || old.indices.any { old[it].itemId != next[at + it].itemId }) { notifyDataSetChanged(); return }
        if (at > 0) notifyItemRangeInserted(0, at)
        if (next.size > at + old.size) notifyItemRangeInserted(at + old.size, next.size - at - old.size)
        for (index in old.indices) if (old[index] !== next[at + index]) notifyItemChanged(at + index, next[at + index])
    }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        val holder = Holder(EpisodeCard(parent.context, pictureWidth)); fun current() = items.getOrNull(holder.bindingAdapterPosition)
        holder.card.card.apply { setOnClickListener { current()?.let(onClick) }; setOnLongClickListener { current()?.let(onLong); true }; onFocused = { on -> if (on) holder.bindingAdapterPosition.let { if (it >= 0) onNear(it) } } }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) = items[position].let { holder.card.show(model, it, it.itemId == current) }
    override fun onBindViewHolder(holder: Holder, position: Int, payloads: MutableList<Any>) = onBindViewHolder(holder, position)
    override fun onViewRecycled(holder: Holder) = holder.card.clear(model)
}

/** Seasons, or the parts of a long one, to choose from. The chosen one is marked; choosing keeps the focus where it is. */
internal class ChipAdapter(private val onLong: ((String) -> Unit)? = null, private val onClick: (String) -> Unit) : RecyclerView.Adapter<ChipAdapter.Holder>() {
    data class Chip(val id: String, val text: String)
    class Holder(val button: TvButton) : RecyclerView.ViewHolder(button)
    var chips: List<Chip> = emptyList(); private set
    var selected: String? = null; private set
    override fun getItemCount() = chips.size
    fun submit(next: List<Chip>, chosen: String?) {
        val old = chips; val before = selected; chips = next; selected = chosen
        if (old.map { it.id } != next.map { it.id }) notifyDataSetChanged()
        else for (at in next.indices) if (old[at] != next[at] || (next[at].id == before) != (next[at].id == chosen)) notifyItemChanged(at, next[at])
    }
    val place get() = chips.indexOfFirst { it.id == selected }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        lateinit var holder: Holder
        fun current() = chips.getOrNull(holder.bindingAdapterPosition)?.id
        holder = Holder(TvButton(parent.context, "") { current()?.let(onClick) }.apply { layoutParams = ViewGroup.LayoutParams(WRAP, WRAP) })
        if (onLong != null) holder.button.setOnLongClickListener { current()?.let(onLong); true }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) = chips[position].let { holder.button.text = it.text; holder.button.isSelected = it.id == selected }
    override fun onBindViewHolder(holder: Holder, position: Int, payloads: MutableList<Any>) = onBindViewHolder(holder, position)
}

/** Somebody of the cast or the staff: a round portrait, the name and the part. */
internal class PersonAdapter(private val model: AppModel) : RecyclerView.Adapter<PersonAdapter.Holder>() {
    class Holder(context: Context) : RecyclerView.ViewHolder(FrameLayout(context)) {
        val face = ImageView(context).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
        val initial = context.label(size = 26, color = Look.FAINT, bold = true)
        val card = FocusCard(context, context.dp(FACE / 2).toFloat()).apply { isClickable = false }
        val name = context.label(size = 12.5, bold = true).apply { gravity = Gravity.CENTER_HORIZONTAL }
        val job = context.label(size = 11, color = Look.MUTED).apply { gravity = Gravity.CENTER_HORIZONTAL }
        init {
            card.content.setBackgroundColor(Look.SURFACE); card.content.addView(initial, frame(WRAP, WRAP, Gravity.CENTER)); card.content.addView(face, frame())
            (itemView as FrameLayout).apply {
                clipChildren = false; clipToPadding = false; layoutParams = ViewGroup.LayoutParams(dp(WIDTH), dp(HEIGHT)); addView(card, frame(dp(FACE), dp(FACE), Gravity.CENTER_HORIZONTAL))
                addView(name, frame(MATCH, WRAP).apply { topMargin = dp(FACE + 9) }); addView(job, frame(MATCH, WRAP).apply { topMargin = dp(FACE + 27) })
            }
        }
    }
    var people: List<MediaPerson> = emptyList(); private set
    fun submit(next: List<MediaPerson>) { if (next == people) return; people = next; notifyDataSetChanged() }
    override fun getItemCount() = people.size
    override fun onCreateViewHolder(parent: ViewGroup, type: Int) = Holder(parent.context)
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val person = people[position]; holder.name.text = person.name; holder.job.text = person.job; holder.initial.text = person.name.take(1)
        holder.card.contentDescription = listOfNotNull(person.name, person.job).joinToString("，")
        model.images.load(holder.face, if (person.id != null && person.imageTag != null) model.client.value?.imageUrl(person.id, "Primary", person.imageTag, maxWidth = 200) else null, holder.face.dp(FACE))
    }
    override fun onViewRecycled(holder: Holder) = model.images.clear(holder.face)
    companion object { const val FACE = 78; const val WIDTH = 96; const val HEIGHT = FACE + 44 }
}

/** A block of text the focus can stop at. OK opens all of it when it is cut off here. */
internal class TextPanel(context: Context, lines: Int, size: Number, rest: Drawable?, private val onOpen: () -> Unit) : TextView(context) {
    val cut get() = layout?.let { it.lineCount > 0 && (it.lineCount > maxLines || it.getEllipsisCount(it.lineCount - 1) > 0) } == true
    init {
        setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP, size.toFloat()); setTextColor(Look.TEXT); includeFontPadding = false; maxLines = lines; ellipsize = android.text.TextUtils.TruncateAt.END; setLineSpacing(0f, 1.3f)
        background = StateListDrawable().apply { addState(intArrayOf(android.R.attr.state_focused), round(Look.RAISED, dp(9).toFloat(), dp(2), Look.accent)); addState(intArrayOf(), rest ?: round(0, 0f)) }
        setOnClickListener { if (cut) onOpen() }
    }
}
/** Names in grey, values behind them. */
internal fun lines(rows: List<Pair<String, String>>): CharSequence = SpannableStringBuilder().apply {
    for ((name, value) in rows) { if (isNotEmpty()) append("\n"); val from = length; append(name); setSpan(ForegroundColorSpan(Look.MUTED), from, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE); append("　").append(value) }
}

/** A long text over the whole page; up and down move it, back closes it. */
internal class ReadingView(context: Context, title: String, text: CharSequence) : FrameLayout(context) {
    init {
        setBackgroundColor(Look.GROUND)
        val words = context.label(text, 16, lines = Int.MAX_VALUE).apply { setLineSpacing(0f, 1.45f); setPadding(0, 0, 0, dp(40)) }
        val scroll = object : ScrollView(context) {
            /** Three lines at a time: half a page at once, as the view does it by itself, loses the reader. */
            override fun executeKeyEvent(event: KeyEvent): Boolean {
                val step = when (event.keyCode) { KeyEvent.KEYCODE_DPAD_DOWN -> 1; KeyEvent.KEYCODE_DPAD_UP -> -1; else -> return super.executeKeyEvent(event) }
                if (event.action == KeyEvent.ACTION_DOWN) smoothScrollBy(0, step * words.lineHeight * 3)
                return true
            }
        }.apply { isFocusable = true; isVerticalScrollBarEnabled = true; isScrollbarFadingEnabled = false; addView(words, frame(MATCH, WRAP)) }
        addView(LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL; setPadding(0, dp(48), 0, 0)
            addView(context.label(title, 24, bold = true), linear(MATCH).apply { bottomMargin = dp(18) }); addView(scroll, linear(MATCH, 0, 1f))
        }, frame(dp(680), MATCH, Gravity.CENTER_HORIZONTAL))
    }
}
