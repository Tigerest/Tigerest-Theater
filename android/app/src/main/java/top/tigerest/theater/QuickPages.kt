package top.tigerest.theater

import android.graphics.Color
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
 * The stage stays attached behind the player, including during PiP transitions. */
class QuickPages(private val activity: MainActivity, parent: FrameLayout) {
    private val keys = HardwareKeys()
    private val layer: FrameLayout = object : FrameLayout(activity) {
        // The view with the focus comes first: Qt's text field ends what the screen keyboard has begun.
        override fun dispatchKeyEvent(event: KeyEvent): Boolean =
            super.dispatchKeyEvent(event) || ready && available && !paused && visibility == View.VISIBLE && key(event)
    }.apply {
        visibility = View.INVISIBLE
        isClickable = true // never pass a touch in the safe-area margin to the web page
        setBackgroundColor(Color.rgb(16, 16, 16))
    }
    private var quick: QtQuickView? = null
    private var ready = false
    private var failed = false
    private var closed = false
    private var paused = false
    private var sequence = 0L
    private var connection: JavaScriptReplyProxy? = null
    private var waiting: JSONObject? = null
    private var backPending = false
    private var bounds = Pane(0, 0, 0, 0)
    private var logicalWidth = 0.0
    val visible get() = layer.visibility == View.VISIBLE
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
            view.connectSignalListener("shown", Boolean::class.javaObjectType) { _, show ->
                showLayer(available && connection != null && show && !paused)
            },
            view.connectSignalListener("unhandledBack", Void::class.java) { _, _ ->
                if (available && backPending && !paused) activity.webHost.back()
                backPending = false
            }
        )
        if (signals.any { it < 0 }) return failure()
        ready = true
        view.setProperty("logicalWidth", logicalWidth)
        if (paused) control("pause")
        waiting?.let(::deliver)
        waiting = null
        if (BuildConfig.DEBUG) android.util.Log.i("TigerestQuick", "Qt Quick ready")
    }

    private fun failure() {
        if (!available) return
        failed = true
        showLayer(false)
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
        else if (waiting == null) waiting = packet
    }

    private fun deliver(packet: JSONObject) {
        quick?.setProperty("envelope", packet.put("seq", ++sequence).toString())
    }
    private fun control(action: String) {
        if (ready && available) deliver(JSONObject().put("control", action))
    }
    private fun showLayer(show: Boolean) {
        if (visible == show) return
        layer.visibility = if (show) View.VISIBLE else View.INVISIBLE
        if (show) quick?.requestFocus()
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
        if (active) {
            backPending = false
            showLayer(false)
        }
        control(if (active) "pause" else "resume")
    }
    fun reset() {
        connection = null
        waiting = null
        backPending = false
        showLayer(false)
        control("reset")
    }
    fun resize(pane: Pane) {
        val width = (pane.right - pane.left).coerceAtLeast(1) / activity.resources.displayMetrics.density.toDouble()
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
