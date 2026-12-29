package top.tigerest.tv.ui.home

import android.content.Context
import android.graphics.Bitmap
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.AppModel
import top.tigerest.tv.core.HomeCard
import top.tigerest.tv.core.HomeData
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.itemId
import top.tigerest.tv.ui.*

/** A library at the home page's left edge. */
class LibraryCard(context: Context, width: Int, height: Int) : FocusCard(context, grow = 1.04f) {
    val picture = ImageView(context).apply { setBackgroundColor(Look.SURFACE) }
    private val name = context.label(size = 16, bold = true, lines = 2)
    private val note = context.label(size = 9.5).apply { letterSpacing = .12f }
    private val bar = View(context).apply { setBackgroundColor(Look.accent) }
    init {
        // Not RecyclerView.LayoutParams: leanback takes those for its own and fails.
        layoutParams = ViewGroup.LayoutParams(width, height)
        content.addView(picture, frame()); content.addView(bar, frame(dp(2.5), height - dp(40), Gravity.CENTER_VERTICAL))
        content.addView(context.column(6) { addView(name); addView(note) }, frame(width - dp(24), WRAP, Gravity.CENTER_VERTICAL).apply { leftMargin = dp(14) })
    }
    fun show(library: JSONObject, index: Int) {
        name.text = ItemText.title(library); contentDescription = name.text
        note.text = when (HomeSummary.kind(library)) { HomeSummary.FAVORITES -> "FAVORITES"; HomeSummary.CONTINUE -> "CONTINUE"; null -> "LIBRARY %02d".format(java.util.Locale.ROOT, index + 1) }
    }
    /** The library whose works are shown. */
    fun mark(on: Boolean) { picture.imageAlpha = if (on) 255 else 150; bar.visible(on); note.setTextColor(if (on) Look.accent else 0xFFB4B9C4.toInt()) }
}

class LibraryAdapter(private val scope: CoroutineScope, private val width: Int, private val height: Int, private val onFocus: (JSONObject) -> Unit, private val onLong: (JSONObject) -> Unit, private val onClick: (JSONObject) -> Unit) : RecyclerView.Adapter<LibraryAdapter.Holder>() {
    class Holder(val card: LibraryCard) : RecyclerView.ViewHolder(card)
    var items: List<JSONObject> = emptyList(); private set
    private var list: RecyclerView? = null
    private var selected: String? = null
    private val pictures = HashMap<String, Deferred<Bitmap?>>()
    override fun getItemCount() = items.size
    fun submit(next: List<JSONObject>) {
        val old = items; items = next
        DiffUtil.calculateDiff(object : DiffUtil.Callback() {
            override fun getOldListSize() = old.size
            override fun getNewListSize() = next.size
            override fun areItemsTheSame(a: Int, b: Int) = old[a].itemId == next[b].itemId
            override fun areContentsTheSame(a: Int, b: Int) = a == b && ItemText.title(old[a]) == ItemText.title(next[b])
            override fun getChangePayload(a: Int, b: Int) = Unit
        }).dispatchUpdatesTo(this)
    }
    /** Marks one library without binding or laying out anything. */
    fun select(id: String) { selected = id; items.forEachIndexed { index, item -> (list?.findViewHolderForAdapterPosition(index) as? Holder)?.card?.mark(item.itemId == id) } }
    override fun onAttachedToRecyclerView(view: RecyclerView) { list = view }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        val holder = Holder(LibraryCard(parent.context, width, height))
        fun current() = items.getOrNull(holder.bindingAdapterPosition)
        holder.card.setOnClickListener { current()?.let(onClick) }
        holder.card.setOnLongClickListener { current()?.let(onLong); true }
        holder.card.onFocused = { on -> if (on) current()?.let(onFocus) }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val library = items[position]; val art = HomeData.libraryArt(library)
        holder.card.show(library, position); holder.card.mark(library.itemId == selected)
        if (holder.card.picture.tag == art) return
        holder.card.picture.tag = art; holder.card.picture.setImageDrawable(null)
        val picture = pictures.getOrPut(art) { scope.async { HomeArt.card(holder.card.context.assets, art, width, height) } }
        scope.launch { picture.await().let { if (holder.card.picture.tag == art) holder.card.picture.setImageBitmap(it) } }
    }
}

/** The posters of a library's works. A list that was read again moves its cards; the focus goes with its work. */
class RailAdapter(private val model: AppModel, private val pictureWidth: Int, private val onClick: (HomeCard) -> Unit) : RecyclerView.Adapter<RailAdapter.Holder>() {
    class Holder(val view: WorkCard) : RecyclerView.ViewHolder(view)
    var cards: List<HomeCard> = emptyList(); private set
    override fun getItemCount() = cards.size
    fun submit(next: List<HomeCard>) {
        val old = cards; cards = next
        DiffUtil.calculateDiff(object : DiffUtil.Callback() {
            override fun getOldListSize() = old.size
            override fun getNewListSize() = next.size
            override fun areItemsTheSame(a: Int, b: Int) = old[a].id == next[b].id
            override fun areContentsTheSame(a: Int, b: Int) = old[a] == next[b]
            // With a payload the card keeps its view, and the view its focus.
            override fun getChangePayload(a: Int, b: Int) = Unit
        }).dispatchUpdatesTo(this)
    }
    override fun onCreateViewHolder(parent: ViewGroup, type: Int): Holder {
        val holder = Holder(WorkCard(parent.context, pictureWidth))
        holder.view.card.setOnClickListener { cards.getOrNull(holder.bindingAdapterPosition)?.let(onClick) }
        return holder
    }
    override fun onBindViewHolder(holder: Holder, position: Int) {
        val card = cards[position]; val (note, goesOn) = HomeText.note(card)
        holder.view.show(model, card.item)
        holder.view.subtitle.text = note; holder.view.subtitle.setTextColor(if (goesOn) Look.accent else Look.MUTED)
        HomeText.part(card)?.let { holder.view.line.part = it }
        holder.view.card.contentDescription = listOf(ItemText.title(card.item), note).filter { it.isNotEmpty() }.joinToString("，")
    }
    override fun onViewRecycled(holder: Holder) = model.images.clear(holder.view.picture)
}
