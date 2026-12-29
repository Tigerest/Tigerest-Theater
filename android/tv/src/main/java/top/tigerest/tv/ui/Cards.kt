package top.tigerest.tv.ui

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import androidx.leanback.widget.VerticalGridView
import androidx.recyclerview.widget.RecyclerView
import org.json.JSONObject
import top.tigerest.tv.AppModel
import top.tigerest.tv.core.Artwork
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.Watched
import top.tigerest.tv.core.itemId

/** A thin line along a picture's lower edge: how much of it was watched. */
class WatchedLine(context: Context) : View(context) {
    private val paint = Paint()
    var part = 0f; set(value) { field = value; visible(value > 0); invalidate() }
    init { visible(false) }
    override fun onDraw(canvas: Canvas) {
        paint.color = 0x8C000000.toInt(); canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
        paint.color = Look.accent; canvas.drawRect(0f, 0f, width * part.coerceIn(.02f, 1f), height.toFloat(), paint)
    }
}
/** The small mark in a picture's corner. */
fun Context.badge(): TextView = label(size = 10.5, bold = true).apply { setPadding(dp(6), dp(3), dp(6), dp(3)); visible(false) }
fun TextView.showBadge(text: String?, background: Int, foreground: Int = 0xFFFFFFFF.toInt()) { visible(text != null); if (text != null) { this.text = text; setTextColor(foreground); this.background = round(background, dp(9).toFloat()) } }
/** The badge of a poster: episodes left, watched, or nothing. */
fun TextView.showWatched(state: Watched, marksUnplayed: Boolean = false) = when (state) {
    is Watched.Left -> showBadge("${state.episodes} 集未看", Look.accent, Look.INK)
    Watched.Yes -> showBadge("✓ 已看", 0xFF298C54.toInt())
    Watched.No -> if (marksUnplayed) showBadge("未看", 0xFF1F6ED1.toInt()) else showBadge(null, 0)
    is Watched.Part -> showBadge(null, 0)
}

/**
 * A picture with a title and a line under it, for every poster wall and row. Fixed size, so that a list never measures
 * its cards again. [wide] is for stills and backdrops (16:9), otherwise a poster (2:3). The words lie under the
 * picture outside the ring; nothing else is inside.
 */
class WorkCard(context: Context, pictureWidth: Int, private val wide: Boolean = false) : FrameLayout(context) {
    private val pictureHeight = if (wide) pictureWidth * 9 / 16 else pictureWidth * 3 / 2
    val picture = ImageView(context).apply { scaleType = ImageView.ScaleType.CENTER_CROP; setBackgroundColor(Look.SURFACE) }
    val badge = context.badge()
    val line = WatchedLine(context)
    val card = FocusCard(context)
    // The three dots come from another font, whose taller line would push a shortened title down.
    val title = context.label(size = 13, bold = true).apply { isFallbackLineSpacing = false }
    val subtitle = context.label(size = 11, color = Look.MUTED)
    private val pictureWidthPx = pictureWidth
    init {
        clipChildren = false; clipToPadding = false
        card.content.addView(picture, frame()); card.content.addView(line, frame(MATCH, dp(3), Gravity.BOTTOM)); card.content.addView(badge, frame(WRAP, WRAP, Gravity.TOP or Gravity.END).apply { setMargins(0, dp(5), dp(5), 0) })
        addView(card, FrameLayout.LayoutParams(pictureWidth, pictureHeight))
        addView(title, FrameLayout.LayoutParams(pictureWidth, WRAP).apply { topMargin = pictureHeight + dp(9) })
        addView(subtitle, FrameLayout.LayoutParams(pictureWidth, WRAP).apply { topMargin = pictureHeight + dp(27) })
        layoutParams = ViewGroup.LayoutParams(pictureWidth, pictureHeight + dp(46))
    }
    /** What the server says of [item]; [url] overrides the picture. */
    fun show(model: AppModel, item: JSONObject, url: String? = model.client.value?.artworkUrl(item, if (wide) Artwork.Purpose.COVER else Artwork.Purpose.POSTER), marksUnplayed: Boolean = false) {
        title.text = ItemText.title(item); subtitle.text = ItemText.subtitle(item); card.contentDescription = title.text
        val state = ItemText.watched(item); badge.showWatched(state, marksUnplayed); line.part = (state as? Watched.Part)?.fraction?.toFloat() ?: 0f
        model.images.load(picture, url, pictureWidthPx)
    }
}

/**
 * Adapter of a list of works. A changed list is shown without losing the focus: ids are stable, and an item that only
 * changed its user data is bound again in place. [near] is called when the end comes close, to read the next page.
 */
class WorkAdapter(private val model: AppModel, private val pictureWidth: Int, private val wide: Boolean = false, private val near: () -> Unit = {}, private val bind: (WorkCard, JSONObject) -> Unit = { card, item -> card.show(model, item) },
                  private val onFocus: (JSONObject) -> Unit = {}, private val onLong: ((JSONObject) -> Unit)? = null, private val onClick: (JSONObject) -> Unit) : RecyclerView.Adapter<WorkAdapter.Holder>() {
    class Holder(val card: WorkCard) : RecyclerView.ViewHolder(card)
    var items: List<JSONObject> = emptyList(); private set
    private val ids = HashMap<String, Long>()
    init { setHasStableIds(true) }
    override fun getItemId(position: Int) = items[position].itemId.let { ids.getOrPut(it) { ids.size.toLong() } }
    override fun getItemCount() = items.size
    /** The whole list; [items] that begins with what is shown is only added to. Two entries must not have one id. */
    fun submit(next: List<JSONObject>) {
        val old = items; items = next.distinctBy { it.itemId }
        if (old.isNotEmpty() && items.size >= old.size && old.indices.all { old[it] === items[it] }) notifyItemRangeInserted(old.size, items.size - old.size) else notifyDataSetChanged()
    }
    /** Another copy of an item that is in the list. */
    fun update(item: JSONObject) { val at = items.indexOfFirst { it.itemId == item.itemId }; if (at >= 0) { items = items.toMutableList().also { it[at] = item }; notifyItemChanged(at, item) } }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        val card = WorkCard(parent.context, pictureWidth, wide); val holder = Holder(card)
        fun current() = items.getOrNull(holder.bindingAdapterPosition)
        card.card.setOnClickListener { current()?.let(onClick) }
        if (onLong != null) card.card.setOnLongClickListener { current()?.let(onLong); true }
        card.card.onFocused = { on -> if (on) current()?.let(onFocus) }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) { bind(holder.card, items[position]); if (position >= items.size - 14) holder.card.post(near) }
    /** The same view stays, so the focus does too. */
    override fun onBindViewHolder(holder: Holder, position: Int, payloads: MutableList<Any>) = onBindViewHolder(holder, position)
    override fun onViewRecycled(holder: Holder) = model.images.clear(holder.card.picture)
}

/**
 * A wall of posters for the whole width: [columns] in a row, the row with the focus kept in view, the next rows laid out
 * before they are needed. Up from the first row leaves it.
 */
fun Context.workGrid(columns: Int, gap: Number = 18): VerticalGridView = VerticalGridView(this).apply {
    setNumColumns(columns); setItemSpacing(dp(gap)); clipChildren = false; clipToPadding = false; setHasFixedSize(true); setItemViewCacheSize(columns * 2)
    setPadding(dp(Look.EDGE_X), dp(14), dp(Look.EDGE_X), dp(Look.EDGE_Y)); (itemAnimator as? androidx.recyclerview.widget.SimpleItemAnimator)?.supportsChangeAnimations = false; itemAnimator = null
    windowAlignment = VerticalGridView.WINDOW_ALIGN_BOTH_EDGE; windowAlignmentOffsetPercent = 45f
}
/** The width in pixels of a card when [columns] fill the page. */
fun Context.gridCardWidth(columns: Int, gap: Number = 18, outer: Int = resources.displayMetrics.widthPixels - 2 * dp(Look.EDGE_X)): Int = (outer - (columns - 1) * dp(gap)) / columns
