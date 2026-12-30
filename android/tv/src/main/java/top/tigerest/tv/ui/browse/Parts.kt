package top.tigerest.tv.ui.browse

import android.content.Context
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.drawable.Drawable
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.view.FocusFinder
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewTreeObserver
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.leanback.widget.BaseGridView
import androidx.leanback.widget.VerticalGridView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.AppModel
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.Artwork
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.text
import top.tigerest.tv.ui.*
import top.tigerest.tv.withUserData

/** The words for a failure; what is no ServerException is a fault of ours and says only that. */
internal fun words(error: Exception) = (error as? ServerException)?.message ?: "读取失败，请重试"

/** Opens what a poster stands for: a page of its own, a folder, or the player for a video that has no page. */
internal fun Screen.openItem(item: JSONObject) {
    val known = item.itemType in setOf("Movie", "Episode", "Video", "MusicVideo") || item.flag("IsFolder") == true || ItemText.isContainer(item) || item.text("CollectionType") != null
    if (known) Pages.open(host, item) else if (item.text("MediaType") == "Video") Pages.play(host, PlayRequest(item)) else host.notice("电视版还不能打开音乐、图片和书")
}

/** Binds a poster, with a sign where the server has no picture and a word for what is no work. */
internal fun WorkCard.showIn(model: AppModel, item: JSONObject, wide: Boolean = false) {
    val url = model.client.value?.artworkUrl(item, if (wide) Artwork.Purpose.COVER else Artwork.Purpose.POSTER)
    show(model, item, url)
    val folder = item.flag("IsFolder") == true
    if (url != null) picture.foreground = null else if ((picture.foreground as? Sign)?.folder != folder) picture.foreground = Sign(context, folder)
    if (subtitle.text.isEmpty()) subtitle.text = when (item.itemType) { "BoxSet" -> "合集"; "Playlist" -> "播放列表"; "Folder", "CollectionFolder", "UserView", "PhotoAlbum" -> "文件夹"; else -> "" }
}

/** A plain outline in the middle of a card without a picture: a folder, or the arrow of a video. */
private class Sign(context: Context, val folder: Boolean) : Drawable() {
    private val unit = context.dp(1).toFloat()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Look.FAINT; style = Paint.Style.STROKE; strokeWidth = 2 * unit; strokeJoin = Paint.Join.ROUND }
    private val shape = Path().apply {
        if (folder) { moveTo(-20f, -14f); lineTo(-6f, -14f); lineTo(-2f, -9f); lineTo(20f, -9f); lineTo(20f, 15f); lineTo(-20f, 15f) } else { moveTo(-10f, -15f); lineTo(16f, 0f); lineTo(-10f, 15f) }
        close(); transform(Matrix().apply { setScale(unit, unit) })
    }
    override fun draw(canvas: Canvas) { canvas.save(); canvas.translate(bounds.exactCenterX(), bounds.exactCenterY()); canvas.drawPath(shape, paint); canvas.restore() }
    override fun setAlpha(alpha: Int) {}
    override fun setColorFilter(filter: ColorFilter?) {}
    @Deprecated("Deprecated in Java") override fun getOpacity() = PixelFormat.TRANSLUCENT
}

/**
 * A list of rows, [columns] cards in each, that the focus leaves over the first row and nowhere else: leanback keeps it in
 * there on every side but the ones where something else on the page may lie.
 */
class RowGrid(context: Context, private val columns: Int = 1) : VerticalGridView(context) {
    init {
        setNumColumns(columns); clipChildren = false; clipToPadding = false; setHasFixedSize(true); itemAnimator = null; setItemViewCacheSize(columns * 2)
        recycledViewPool.setMaxRecycledViews(0, columns * 3) // The usual five would build new cards all the way down.
        windowAlignment = WINDOW_ALIGN_BOTH_EDGE; windowAlignmentOffsetPercent = 45f
    }
    override fun focusSearch(focused: View, direction: Int): View? {
        val next = super.focusSearch(focused, direction)
        return when (direction) {
            // Not while it still moves: a held key stops at the first row.
            FOCUS_UP -> if (next === focused && scrollState == SCROLL_STATE_IDLE && selectedPosition < columns) parent.focusSearch(focused, direction) ?: focused else next
            FOCUS_LEFT, FOCUS_RIGHT -> if (next != null && findContainingItemView(next) == null) focused else next
            else -> next
        }
    }
}

/**
 * The line of controls over a list; [below] is where down goes. Not left to the measures of the views: a text field counts
 * as its cursor, which lies lower than the button beside it, and the posters lie to the left of the first button too.
 */
class ToolRow(context: Context, private val below: () -> View?) : LinearLayout(context) {
    init { orientation = HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; clipChildren = false; clipToPadding = false }
    override fun focusSearch(focused: View?, direction: Int): View? = when (direction) {
        FOCUS_LEFT, FOCUS_RIGHT -> FocusFinder.getInstance().findNextFocus(this, focused, direction) ?: focused
        FOCUS_DOWN -> below() ?: focused
        FOCUS_UP -> focused
        else -> super.focusSearch(focused, direction)
    }
}

/** The middle of a page with nothing to show: a wheel, or words with a button. */
class Middle(context: Context) : FrameLayout(context) {
    private val wheel = context.spinner(34).apply { visible(false) }
    private val text = context.label(size = 16, color = Look.MUTED, lines = 4).apply { gravity = Gravity.CENTER }
    private var act = {}
    val button = TvButton(context, "") { act() }
    private val words = context.column(18) { gravity = Gravity.CENTER_HORIZONTAL; addView(text); addView(button, linear()); visible(false) }
    init { clipChildren = false; addView(wheel, frame(dp(34), dp(34), Gravity.CENTER)); addView(words, frame(dp(560), WRAP, Gravity.CENTER)) }
    fun wait(on: Boolean) = wheel.visible(on)
    val says get() = words.visibility == VISIBLE
    /** The button while it can be pressed. */
    val offer: View? get() = button.takeIf { says && it.visibility == VISIBLE }
    fun say(message: String, action: String?, onAction: () -> Unit = {}) { text.text = message; button.visible(action != null); button.text = action; act = onAction; words.visible(true) }
    /** Other words, and nothing else changes. */
    fun tell(message: String) { text.text = message }
    /** Take the focus off the button first. */
    fun clear() = words.visible(false)
}

/** Lets [head] scroll away with the first row of [list], so that a long wall has the whole screen. Looked at before every frame: a list also moves without a scroll event. */
internal class ScrollingHead(private val list: BaseGridView, private val head: View) : ViewTreeObserver.OnPreDrawListener {
    private var on = false
    fun follow(on: Boolean) { if (this.on == on) return; this.on = on; list.viewTreeObserver.let { if (on) it.addOnPreDrawListener(this) else it.removeOnPreDrawListener(this) } }
    override fun onPreDraw(): Boolean {
        val first = list.layoutManager?.findViewByPosition(0)
        val shift = if (list.adapter?.itemCount == 0) 0f else first?.let { (it.top - list.paddingTop).coerceIn(-head.bottom, 0).toFloat() } ?: -head.bottom.toFloat()
        if (head.translationY != shift) head.translationY = shift
        return true
    }
}

/**
 * Keeps the marks of the [works] on a page current: what was watched, marked or made a favorite on another page is there
 * on the way back. How many episodes of a series are left only the server knows, so those are asked for once the page shows.
 */
internal class FreshMarks(private val screen: Screen, private val works: () -> List<JSONObject>, private val update: (JSONObject) -> Unit) {
    constructor(screen: Screen, lists: () -> List<WorkAdapter>) : this(screen, { lists().flatMap { it.items } }, { item -> for (list in lists()) list.update(item) })
    private val stale = LinkedHashSet<String>(); private var reading: Job? = null; private var shown = false
    init { screen.scope.launch { screen.model.userData.collect(::changed) } }
    fun shown(on: Boolean) { shown = on; if (on) read() }
    private fun changed(change: UserDataChange) {
        for (item in works()) when (item.itemId) {
            change.itemId -> { update(item.withUserData(change.userData)); if (ItemText.isContainer(item)) stale += item.itemId }
            in change.parents -> stale += item.itemId
        }
        if (shown) read()
    }
    private fun read() {
        if (stale.isEmpty() || reading?.isActive == true) return
        reading = screen.scope.launch {
            try {
                while (stale.isNotEmpty()) {
                    delay(300) // One change comes in several parts.
                    val asked = stale.take(100)
                    val fresh = screen.model.client.value?.items(mapOf("Ids" to asked.joinToString(","), "Limit" to "100", "Fields" to EmbyClient.LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true")) ?: return@launch
                    stale -= asked.toSet()
                    fresh.items.forEach(update)
                }
            } catch (error: CancellationException) { throw error } catch (_: Exception) {} // Asked again the next time the page shows.
        }
    }
}

/** One line to search with: says what is typed [pause] ms after the last letter, and at once when the keyboard is done. */
internal class SearchField(private val screen: Screen, hint: String, private val pause: Long, private val onTerm: (String) -> Unit, private val onDone: () -> Unit) {
    val view: EditText = screen.context.field(hint, InputType.TYPE_CLASS_TEXT, EditorInfo.IME_ACTION_SEARCH)
    private var waiting: Job? = null
    private var silent = false
    var term = ""; private set
    /** A key was typed: what the search key asked for before is over. */
    var typed: () -> Unit = {}
    private val keyboard get() = screen.context.getSystemService(InputMethodManager::class.java)
    init {
        view.filters = arrayOf(InputFilter.LengthFilter(100))
        view.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: Editable?) { if (!silent) { typed(); waiting?.cancel(); waiting = screen.scope.launch { delay(pause); settle() } } }
        })
        view.setOnEditorActionListener { _, _, event ->
            // A real keyboard sends its Enter twice, down and up.
            if (event == null || event.action == KeyEvent.ACTION_DOWN) { settle(); hideKeyboard(); onDone() }
            true
        }
    }
    private fun settle() { waiting?.cancel(); val next = view.text.trim().toString(); if (next != term) { term = next; onTerm(next) } }
    /** Puts [text] there as if it had been typed and finished. */
    fun set(text: String) { silent = true; view.setText(text); view.setSelection(view.length()); silent = false; settle() }
    fun showKeyboard() { view.post { if (view.hasFocus()) keyboard.showSoftInput(view, 0) } }
    fun hideKeyboard() { keyboard.hideSoftInputFromWindow(view.windowToken, 0) }
}
