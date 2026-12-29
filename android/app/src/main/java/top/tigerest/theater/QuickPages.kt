package top.tigerest.theater

import android.graphics.Color
import android.os.Build
import android.view.KeyEvent
import android.view.View
import android.widget.FrameLayout
import androidx.webkit.JavaScriptReplyProxy
import org.json.JSONArray
import org.json.JSONObject
import org.qtproject.qt.android.HardwareKeys
import org.qtproject.qt.android.QtQmlStatus
import org.qtproject.qt.android.QtQmlStatusChangeListener
import org.qtproject.qt.android.QtQuickView

/** The WebView owns login, browsing history and playback. Only the current main
 * document can feed this view, via the same origin-checked channel as the player.
 * The stage stays attached behind the player, including during PiP transitions.
 * It lies over the WebView. A window of the web page lies over the stage: then the
 * WebView, whose ground is clear, comes to the front and has the touches and keys. */
class QuickPages(private val activity: MainActivity, parent: FrameLayout) {
    private val keys = HardwareKeys()
    private val layer: FrameLayout = object : FrameLayout(activity) {
        // The view with the focus comes first: Qt's text field ends what the screen keyboard has begun.
        override fun dispatchKeyEvent(event: KeyEvent): Boolean =
            super.dispatchKeyEvent(event) || ready && available && !paused && visibility == View.VISIBLE && key(event)
    }.apply {
        visibility = View.INVISIBLE
        isClickable = true // never pass a touch to the web page below
        setBackgroundColor(Color.rgb(16, 19, 26))
    }
    private var quick: QtQuickView? = null
    private var ready = false
    private var failed = false
    private var closed = false
    private var paused = false
    private var drawing = false
    private var leading = false
    private var sequence = 0L
    private var connection: JavaScriptReplyProxy? = null
    private var waiting: JSONObject? = null
    private var backPending = false
    private var bounds = Pane(0, 0, 0, 0)
    private var logicalWidth = 0.0
    private var insets = "0,0,0,0"
    // The web view follows the font size of the system too. Beyond this a phone has no room for the pages.
    private val textScale = activity.resources.configuration.fontScale.toDouble().coerceIn(1.0, 1.3)
    /** A native page is on show and nothing lies over it. */
    var visible = false; private set
    /** It is to be seen, also under a window of the web page. */
    val drawn get() = layer.visibility == View.VISIBLE
    val available get() = !failed && !closed
    /** Qt runs in this process and has a view in this activity. */
    val started get() = quick != null

    init { parent.addView(layer, FrameLayout.LayoutParams(-1, -1)) }

    /** Only before the activity's first resume. That is what tells Qt that the app is in front: a view made
     * later gets no window until the user leaves the app and comes back. */
    fun prepare() {
        if (!available || quick != null) return
        try {
            val view = QtQuickView(activity, "qrc:/mobile/MobileStage.qml", "tigerestquick")
            quick = view
            view.setStatusChangeListener(object : QtQmlStatusChangeListener {
                override fun onStatusChanged(status: QtQmlStatus) {
                    if (!available) return
                    when (status) {
                        QtQmlStatus.READY -> connect(view)
                        QtQmlStatus.ERROR -> failure()
                        else -> Unit
                    }
                }
            })
            // What moves on the pages, at all the screen can do. Before Android 16 the system decides.
            if (Build.VERSION.SDK_INT >= 36) view.propagateRequestedFrameRate(View.REQUESTED_FRAME_RATE_CATEGORY_HIGH, true)
            view.defaultFocusHighlightEnabled = false // the pages mark what has the focus; Android would tint all of them
            layer.addView(view, layout())
        } catch (_: LinkageError) {
            failure()
        } catch (_: RuntimeException) {
            failure()
        }
    }

    private fun connect(view: QtQuickView) {
        if (ready) return
        val signals = listOf(
            view.connectSignalListener("outbound", String::class.java) { _, text ->
                if (available) connection?.postMessage(PREFIX + text)
            },
            view.connectSignalListener("drawn", Boolean::class.javaObjectType) { _, on -> drawing = on; arrange() },
            view.connectSignalListener("shown", Boolean::class.javaObjectType) { _, on -> leading = on; arrange() },
            view.connectSignalListener("unhandledBack", Void::class.java) { _, _ ->
                if (available && backPending && !paused) activity.webHost.back()
                backPending = false
            }
        )
        if (signals.any { it < 0 }) return failure()
        ready = true
        view.setProperty("webAbove", true)
        view.setProperty("textScale", textScale)
        view.setProperty("logicalWidth", logicalWidth)
        view.setProperty("insets", insets)
        // Qt (6.9.3) hears of no change of size while it is making its window: a phone turned or unfolded in that
        // moment would keep the pages of the size before. The window is there now, so it is told once more.
        val (left, top, right, bottom) = listOf(view.left, view.top, view.right, view.bottom)
        if (bottom - top > 1) {
            view.layout(left, top, right, bottom - 1)
            view.layout(left, top, right, bottom)
        }
        if (paused) control("pause")
        waiting?.let(::deliver)
        waiting = null
        if (BuildConfig.DEBUG) android.util.Log.i("TigerestQuick", "Qt Quick ready")
    }

    private fun failure() {
        if (!available) return
        failed = true
        arrange()
        DiagnosticsLog.app.record("error", "Qt Quick unavailable, using web pages")
        connection?.postMessage(PREFIX + "failed")
        connection = null
        waiting = null
        // Defer until WebHost has finished registering the current document.
        layer.post { if (!closed) activity.webHost.quickFailed(reload = ready) }
    }

    fun receive(frame: String, address: String, reply: JavaScriptReplyProxy) {
        if (!available || frame.length !in 1..60 * 1024) return
        // Each main document has its own WebMessage proxy. Do not let a late
        // publish or answer from a previous page steal the new reply channel.
        if (connection == null) {
            if (!frame.startsWith("[\"attach\",")) return
            val attach = runCatching { JSONArray(frame) }.getOrNull() ?: return
            if (attach.length() != 3 || attach.opt(1) !is String || attach.optJSONObject(2) == null) return
            connection = reply
        } else if (connection !== reply) return
        val packet = JSONObject().put("json", frame).put("address", address)
        if (ready) deliver(packet)
        // No model data is requested until attach has been acknowledged.
        else if (waiting == null) {
            waiting = packet
            // It waits a little longer for a stage that is on its way.
            val document = runCatching { JSONArray(frame).getString(1) }.getOrNull() ?: return
            reply.postMessage(PREFIX + JSONArray().put("starting").put(document))
        }
    }

    private fun deliver(packet: JSONObject) {
        quick?.setProperty("envelope", packet.put("seq", ++sequence).toString())
    }
    private fun control(action: String) {
        if (ready && available) deliver(JSONObject().put("control", action))
    }
    private fun arrange() {
        val seen = drawing && available && connection != null && !paused
        val show = seen && leading
        layer.visibility = if (seen) View.VISIBLE else View.INVISIBLE
        layer.importantForAccessibility = if (show) View.IMPORTANT_FOR_ACCESSIBILITY_AUTO else View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        val web = activity.webHost.view
        web.translationZ = if (seen && !show) 1f else 0f
        if (visible == show) return
        visible = show
        if (show) quick?.requestFocus() else web.requestFocus()
        if (BuildConfig.DEBUG) android.util.Log.i("TigerestQuick", "Visible $show")
    }
    private fun key(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_ESCAPE) return quick?.let { keys.send(event, it) } == true
        // As on the desktop, Escape closes what is open and then leaves the page: what Back does here.
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) activity.onBackPressedDispatcher.onBackPressed()
        return true
    }
    fun back(): Boolean {
        if (!visible || !available || paused) return false
        backPending = true
        control("back")
        return true
    }
    fun playback(active: Boolean) {
        if (paused == active) return
        paused = active
        if (active) backPending = false
        arrange()
        control(if (active) "pause" else "resume")
    }
    fun reset() {
        connection = null
        waiting = null
        backPending = false
        arrange()
        control("reset")
    }
    /** The stage lies exactly over the web view: what one tells the other of places is true for both.
     * safe: what is left of the pane between the system's bars and the cut-outs. */
    fun resize(pane: Pane, safe: Pane) {
        val density = activity.resources.displayMetrics.density.toDouble()
        val sides = listOf(safe.left - pane.left, safe.top - pane.top, pane.right - safe.right, pane.bottom - safe.bottom)
            .joinToString(",") { (it.coerceAtLeast(0) / density).toString() }
        if (sides != insets) {
            insets = sides
            if (ready && available) quick?.setProperty("insets", insets)
        }
        val width = (pane.right - pane.left).coerceAtLeast(1) / density
        if (width != logicalWidth) {
            logicalWidth = width
            if (ready && available) quick?.setProperty("logicalWidth", logicalWidth)
        }
        if (bounds == pane) return
        bounds = pane
        quick?.layoutParams = layout()
    }
    private fun layout() = FrameLayout.LayoutParams(
        (bounds.right - bounds.left).coerceAtLeast(1),
        (bounds.bottom - bounds.top).coerceAtLeast(1)
    ).apply { leftMargin = bounds.left; topMargin = bounds.top }

    fun close() {
        reset()
        closed = true
        quick?.setStatusChangeListener(null)
    }

    companion object { const val PREFIX = "quick:" }
}
