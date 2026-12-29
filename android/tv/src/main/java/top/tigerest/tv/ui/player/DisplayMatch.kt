package top.tigerest.tv.ui.player

import android.app.Activity
import android.os.Build
import android.view.Display
import android.view.Surface
import top.tigerest.tv.core.playback.RefreshRate
import kotlin.math.abs

/** The television's picture rate for a film, and what the television can show. */
class DisplayMatch(private val activity: Activity) {
    private var fps = 0.0; private var surface: Surface? = null
    private val display: Display? get() = if (Build.VERSION.SDK_INT >= 30) activity.display else @Suppress("DEPRECATION") activity.windowManager.defaultDisplay
    val isHdr: Boolean get() = display?.isHdr == true
    /** 1920 × 1080 · 60 Hz. */
    val mode: String? get() = display?.mode?.let { "${it.physicalWidth} × ${it.physicalHeight} · ${"%.2f".format(it.refreshRate).trimEnd('0').trimEnd('.')} Hz" }

    /** [fps] pictures a second; 0 gives the display back. */
    fun follow(fps: Double) { if (abs(fps - this.fps) < .01) return; this.fps = fps; apply() }
    /** The film's surface, a new one each time the app comes back. */
    fun surface(surface: Surface?) { this.surface = surface; if (Build.VERSION.SDK_INT >= 30) apply() }
    private fun apply() {
        if (Build.VERSION.SDK_INT >= 30) {
            val surface = surface?.takeIf { it.isValid } ?: return
            // The viewer's own choice about a dark moment at the change (the system's 匹配内容帧速率) still decides.
            if (Build.VERSION.SDK_INT >= 31) surface.setFrameRate(fps.toFloat(), Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE, Surface.CHANGE_FRAME_RATE_ALWAYS)
            else surface.setFrameRate(fps.toFloat(), Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)
            return
        }
        val display = display ?: return
        fun mode(mode: Display.Mode) = RefreshRate.Mode(mode.modeId, mode.physicalWidth, mode.physicalHeight, mode.refreshRate)
        val window = activity.window; val own = window.attributes.preferredDisplayModeId
        val wanted = when {
            fps <= 0 -> 0
            else -> RefreshRate.choose(display.supportedModes.map(::mode), mode(display.mode), fps)?.id ?: own
        }
        if (wanted != own) window.attributes = window.attributes.apply { preferredDisplayModeId = wanted }
    }
}
