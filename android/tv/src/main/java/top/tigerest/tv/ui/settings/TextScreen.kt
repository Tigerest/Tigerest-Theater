package top.tigerest.tv.ui.settings

import android.graphics.Typeface
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import top.tigerest.tv.ui.*

/**
 * A page to read a long text on: the terms, a licence, the log, a long comment. Up and down move the text, by most of a page
 * with OK. It is cut into pieces that are laid out when they come near, so that a hundred pages open as fast as one.
 * [load] runs off the main thread; null shows [failed].
 */
class TextScreen(host: Host, private val title: String, private val failed: String = "暂时无法读取，请返回后重试。", private val fixed: Boolean = false, private val load: suspend () -> String?) : Screen(host) {
    private var pieces = emptyList<String>()
    private lateinit var list: RecyclerView
    private lateinit var place: View
    private val adapter = object : RecyclerView.Adapter<RecyclerView.ViewHolder>() {
        override fun getItemCount() = pieces.size
        override fun onCreateViewHolder(parent: ViewGroup, type: Int) = object : RecyclerView.ViewHolder(context.label(size = if (fixed) 12 else 16, lines = Int.MAX_VALUE).apply {
            setTextColor(0xFFDDE2EC.toInt()); layoutParams = RecyclerView.LayoutParams(MATCH, WRAP); ellipsize = null; if (fixed) typeface = Typeface.MONOSPACE else setLineSpacing(0f, 1.45f)
        }) {}
        override fun onBindViewHolder(holder: RecyclerView.ViewHolder, position: Int) { (holder.itemView as TextView).text = pieces[position] }
    }
    override fun create(): View {
        val spinner = context.spinner().apply { visible(false) }
        list = RecyclerView(context).apply {
            layoutManager = LinearLayoutManager(context); adapter = this@TextScreen.adapter; clipToPadding = false; setPadding(0, 0, dp(28), dp(Look.EDGE_Y)); itemAnimator = null
            isFocusable = true; defaultFocusHighlightEnabled = false; descendantFocusability = ViewGroup.FOCUS_BEFORE_DESCENDANTS
            addOnScrollListener(object : RecyclerView.OnScrollListener() { override fun onScrolled(view: RecyclerView, dx: Int, dy: Int) = showPlace() })
        }
        place = View(context).apply { background = round(Look.accent, dp(2).toFloat()); visible(false) }
        scope.launch {
            val wait = launch { kotlinx.coroutines.delay(300); spinner.visible(true) }
            val text = withContext(Dispatchers.Default) { runCatching { load() }.getOrNull()?.takeIf { it.isNotBlank() }?.let { it to pieces(it) } }
            wait.cancel(); spinner.visible(false)
            pieces = text?.second ?: listOf(failed); adapter.notifyDataSetChanged()
            list.post(::showPlace)
        }
        return FrameLayout(context).apply {
            setPadding(dp(Look.EDGE_X), dp(Look.EDGE_Y), dp(Look.EDGE_X), 0); setBackgroundColor(Look.GROUND)
            addView(context.label(title, 22, bold = true), frame(MATCH, dp(34)))
            addView(list, frame().apply { topMargin = dp(46) })
            addView(FrameLayout(context).apply { background = round(Look.SURFACE, dp(2).toFloat()); addView(place, frame(MATCH, dp(40))) }, frame(dp(4), MATCH, Gravity.END).apply { topMargin = dp(46); bottomMargin = dp(Look.EDGE_Y) })
            addView(spinner, frame(dp(28), dp(28), Gravity.CENTER))
        }
    }
    /** The bar at the edge: how much of the text is on the screen, and which part. It is the page's only sign of focus. */
    private fun showPlace() {
        // The list tells of its first text while it is laid out, before the bar has a size.
        if (list.isInLayout) { list.post(::showPlace); return }
        val range = list.computeVerticalScrollRange(); val shown = list.computeVerticalScrollExtent(); val room = (place.parent as View).height
        place.visible(range > shown && shown > 0)
        if (range <= shown || shown <= 0) return
        val height = (room.toLong() * shown / range).toInt().coerceAtLeast(dp(20)).coerceAtMost(room)
        if (place.layoutParams.height != height) place.layoutParams = place.layoutParams.apply { this.height = height }
        place.translationY = (room - height) * (list.computeVerticalScrollOffset().toFloat() / (range - shown)).coerceIn(0f, 1f)
    }
    private fun dp(value: Number) = context.dp(value)
    override fun key(event: KeyEvent): Boolean {
        val part = when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_DOWN -> .3f; KeyEvent.KEYCODE_DPAD_UP -> -.3f
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_CHANNEL_DOWN -> .85f; KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_CHANNEL_UP -> -.85f
            else -> return false
        }
        // A held key goes on without waiting for the last step to end.
        if (event.action == KeyEvent.ACTION_DOWN) if (event.repeatCount > 0) list.scrollBy(0, (list.height * part / 3).toInt()) else list.smoothScrollBy(0, (list.height * part).toInt(), Look.ease as android.view.animation.Interpolator)
        return true
    }
    private companion object {
        /** Whole lines, about [size] characters together. */
        fun pieces(text: String, size: Int = 1200): List<String> {
            val result = mutableListOf<String>(); val part = StringBuilder()
            for (line in text.lineSequence()) {
                if (part.isNotEmpty() && part.length + line.length > size) { result += part.toString(); part.clear() } else if (part.isNotEmpty()) part.append('\n')
                part.append(line)
            }
            return result + part.toString()
        }
    }
}
