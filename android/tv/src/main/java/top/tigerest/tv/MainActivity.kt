package top.tigerest.tv

import android.app.Activity
import android.content.ComponentCallbacks2
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.viewModels
import androidx.leanback.widget.VerticalGridView
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.launch
import top.tigerest.theater.BuildConfig
import top.tigerest.theater.PlayerAccent
import top.tigerest.theater.StartCurtain
import top.tigerest.tv.ui.*

/** The one activity: a stack of pages, a line of notice, and the dialog over them. */
class MainActivity : ComponentActivity(), Host {
    override val model: AppModel by viewModels()
    override val activity: Activity get() = this
    private lateinit var root: FrameLayout
    private lateinit var pages: FrameLayout
    private lateinit var notice: android.widget.TextView
    /** What a page that was left in the dark leaves behind: the page below comes out of it. */
    private lateinit var dusk: StartCurtain
    private class Entry(val screen: Screen, var focus: View? = null)
    private val stack = ArrayDeque<Entry>()
    private var dialog: View? = null
    private var dialogReturn: View? = null
    private val hideNotice = Runnable { notice.animate().alpha(0f).setDuration(200).withEndAction { notice.visible(false) }.start() }
    /** The page on top, for the device tests. */
    val top: Screen? get() = stack.lastOrNull()?.screen

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Look.accent = PlayerAccent.of(model.settings.string("appearance", "accent"))
        pages = FrameLayout(this); dusk = StartCurtain(this)
        notice = label(size = 14).apply { setPadding(dp(20), dp(11), dp(20), dp(11)); background = round(0xF0262D3A.toInt(), dp(20).toFloat()); maxLines = 3; visible(false) }
        root = FrameLayout(this).apply { addView(pages, frame()); addView(dusk, frame()); addView(notice, frame(WRAP, WRAP, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = dp(34) }) }
        setContentView(root)
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) { override fun handleOnBackPressed() = goBack() })
        // adb shell am start -n …/top.tigerest.tv.MainActivity --es fixture http://127.0.0.1:18900
        if (BuildConfig.FIXTURE) intent.getStringExtra("fixture")?.let(model::openFixture)
        // Which user is signed in decides what lies at the bottom of the stack.
        model.scope.launch(start = kotlinx.coroutines.CoroutineStart.UNDISPATCHED) { model.client.collect { client -> if (!isDestroyed) { clear(); open(if (client == null) Pages.login(this@MainActivity, false) else Pages.home(this@MainActivity)) } } }.also { job -> closing += { job.cancel() } }
    }
    private val closing = mutableListOf<() -> Unit>()
    override fun onDestroy() { closing.forEach { it() }; clear(); super.onDestroy() }
    override fun onStart() { super.onStart(); top?.background(false) }
    override fun onStop() { dusk.cut(); top?.background(true); super.onStop() }
    override fun onTrimMemory(level: Int) { super.onTrimMemory(level); if (level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND || level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL) model.images.trim() }

    private fun clear() { closeDialog(); while (stack.isNotEmpty()) stack.removeLast().let { pages.removeView(it.screen.view); it.screen.end() } }
    override fun open(screen: Screen) {
        closeDialog()
        dusk.cut()
        stack.lastOrNull()?.let {
            it.focus = pages.findFocus(); it.screen.hidden(); reachable(it.screen, false); if (it.screen.comesOver) covered(it.screen)
            // Drawn once and kept for as long as it is only darkened. It keeps the focus too: losing it, its card would move.
            if (screen.comesOver) it.screen.view.setLayerType(View.LAYER_TYPE_HARDWARE, null) else it.screen.view.visibility = View.GONE
        }
        stack.addLast(Entry(screen)); pages.addView(screen.view, frame())
        if (pages.findFocus() == null) screen.view.requestFocus()
        screen.shown(true)
    }
    override fun covered(screen: Screen) {
        val below = stack.getOrNull(stack.indexOfFirst { it.screen === screen } - 1)?.screen ?: return
        if (below.view.visibility == View.GONE) return
        below.view.visibility = View.GONE; below.view.setLayerType(View.LAYER_TYPE_NONE, null)
        if (pages.findFocus() == null) screen.view.requestFocus()
    }
    override fun replace(screen: Screen) {
        closeDialog()
        stack.removeLastOrNull()?.let { it.screen.hidden(); pages.removeView(it.screen.view); it.screen.end() }
        stack.addLast(Entry(screen)); pages.addView(screen.view, frame()); if (pages.findFocus() == null) screen.view.requestFocus(); screen.shown(true)
    }
    override fun close() {
        closeDialog()
        if (stack.size <= 1) return
        val dark = stack.last().screen.darkness
        stack.removeLast().let { it.screen.hidden(); pages.removeView(it.screen.view); it.screen.end() }
        reveal(); dusk.leftAt(dark)
    }
    override fun home() { closeDialog(); if (stack.size <= 1) return; while (stack.size > 1) stack.removeLast().let { if (stack.size == 1 || it.screen === top) it.screen.hidden(); pages.removeView(it.screen.view); it.screen.end() }; reveal() }
    /** A covered page may not take the focus: an answer that comes late would draw it away from the page on top. */
    private fun reachable(screen: Screen, on: Boolean) { (screen.view as? ViewGroup)?.descendantFocusability = if (on) ViewGroup.FOCUS_BEFORE_DESCENDANTS else ViewGroup.FOCUS_BLOCK_DESCENDANTS }
    private fun reveal() {
        val entry = stack.last()
        reachable(entry.screen, true); entry.screen.view.setLayerType(View.LAYER_TYPE_NONE, null); entry.screen.view.visibility = View.VISIBLE
        if (entry.focus?.let { it.isAttachedToWindow && it.requestFocus() } != true) entry.screen.view.requestFocus()
        entry.screen.shown(false)
    }
    private fun goBack() {
        if (dialog != null) { closeDialog(); return }
        val entry = stack.lastOrNull() ?: return finish()
        if (entry.screen.back()) return
        if (stack.size > 1) close() else moveTaskToBack(true)
    }
    @android.annotation.SuppressLint("RestrictedApi") // An activity's own method; lint takes it for androidx.core's.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (dialog == null && event.keyCode != KeyEvent.KEYCODE_BACK && top?.key(event) == true) return true
        return super.dispatchKeyEvent(event)
    }
    override fun notice(text: String) {
        if (text.isBlank()) return
        notice.text = text; notice.animate().cancel(); notice.alpha = 1f; notice.visible(true); notice.bringToFront()
        notice.removeCallbacks(hideNotice); notice.postDelayed(hideNotice, (2500L + text.length * 60).coerceAtMost(7000))
    }

    // The dialog

    private fun showDialog(content: View, width: Int) {
        closeDialog(); dialogReturn = pages.findFocus()
        dialog = FrameLayout(this).apply {
            setBackgroundColor(0xB0080A0E.toInt()); isClickable = true; addView(content, frame(dp(width), WRAP, Gravity.CENTER)); isFocusable = false
        }
        pages.descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
        root.addView(dialog, frame()); content.requestFocus(); notice.bringToFront()
    }
    private fun closeDialog() {
        val shown = dialog ?: return
        dialog = null; pages.descendantFocusability = ViewGroup.FOCUS_AFTER_DESCENDANTS; root.removeView(shown)
        dialogReturn?.takeIf { it.isAttachedToWindow }?.requestFocus(); dialogReturn = null
    }
    override fun choose(title: String, options: List<Option>, selected: Int, onPick: (Int) -> Unit) {
        // The orders and the two directions of a wall are ten: closer together all of them are seen at once.
        val gap = if (options.size > 8) 0 else 4
        val list = VerticalGridView(this).apply {
            setPadding(dp(14), dp(6), dp(14), dp(14)); clipToPadding = false; setItemSpacing(dp(gap)); setHasFixedSize(true)
            adapter = object : RecyclerView.Adapter<RecyclerView.ViewHolder>() {
                override fun getItemCount() = options.size
                override fun onCreateViewHolder(parent: ViewGroup, type: Int) = object : RecyclerView.ViewHolder(ChoiceRow(this@MainActivity)) {}
                override fun onBindViewHolder(holder: RecyclerView.ViewHolder, position: Int) = (holder.itemView as ChoiceRow).show(options[position], position == selected || options[position].marked) { closeDialog(); onPick(position) }
            }
            selectedPosition = selected.coerceAtLeast(0)
        }
        val height = minOf(options.sumOf { (if (it.note != null) 61 else 40) + gap } + 24, 424)
        showDialog(column {
            background = round(Look.SURFACE, dp(14).toFloat())
            addView(label(title, 17, bold = true).apply { setPadding(dp(24), dp(20), dp(24), dp(10)) }); addView(list, linear(MATCH, dp(height)))
        }, 440)
        list.requestFocus()
    }
    override fun confirm(title: String, text: String, yes: String, no: String, onYes: () -> Unit) {
        val stay = TvButton(this, no) { closeDialog() }
        showDialog(column(16) {
            background = round(Look.SURFACE, dp(14).toFloat()); setPadding(dp(26), dp(24), dp(26), dp(22))
            addView(label(title, 17, bold = true)); addView(label(text, 14, Look.MUTED, lines = 8))
            addView(row(12) { addView(TvButton(this@MainActivity, yes, primary = true) { closeDialog(); onYes() }); addView(stay) })
        }, 460)
        stay.requestFocus()
    }
}
