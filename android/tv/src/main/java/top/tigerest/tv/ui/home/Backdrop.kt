package top.tigerest.tv.ui.home

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import top.tigerest.tv.Images
import top.tigerest.tv.ui.*

/**
 * The wide picture of the work in focus, fading into the ground at its left and lower edge. Another picture replaces
 * it in one cross-fade once it is there; until then the old one stays, but not for long: it is of another work.
 */
@SuppressLint("ViewConstructor")
class Backdrop(context: Context, private val images: Images) : FrameLayout(context) {
    private inner class Slot : ImageView(context) {
        init { scaleType = ScaleType.CENTER_CROP; alpha = 0f }
        // Images hands a picture over whenever it is read; there is no other word of it.
        override fun setImageDrawable(drawable: Drawable?) { super.setImageDrawable(drawable); if (drawable != null) arrived(this) }
    }
    private val lower = Slot(); private val upper = Slot()
    /** What is seen, or fading in. */
    private var front: Slot? = null
    private var wanted: String? = null
    private var shown: String? = null
    private val giveUp = Runnable { fadeOut() }

    init {
        addView(lower, frame()); addView(upper, frame())
        addView(View(context).apply { background = gradient(GradientDrawable.Orientation.LEFT_RIGHT, Look.GROUND, alpha(Look.GROUND, .82f), alpha(Look.GROUND, .5f), alpha(Look.GROUND, 0f)) }, frame(dp(560), MATCH))
        addView(View(context).apply { background = gradient(GradientDrawable.Orientation.BOTTOM_TOP, Look.GROUND, alpha(Look.GROUND, .55f), alpha(Look.GROUND, 0f)) }, frame(MATCH, dp(150), Gravity.BOTTOM))
    }
    fun show(url: String?) {
        if (url == wanted) return
        wanted = url; removeCallbacks(giveUp); settle()
        // Given up on, the picture before may still be on its way: it belongs to another work now.
        if (front == null) images.clear(lower)
        val next = if (front === upper) lower else upper
        if (url == null || url == shown) { images.clear(next); if (url == null) fadeOut(); return }
        postDelayed(giveUp, 1200)
        images.load(next, url, WIDTH, fade = false)
    }
    private fun arrived(slot: Slot) {
        removeCallbacks(giveUp); settle()
        val old = front; front = slot; shown = wanted
        // The upper one always does the fading, so that the ground never shines through both.
        if (slot === upper || old == null) { slot.alpha = 0f; fade(slot, 1f, old) } else { slot.alpha = 1f; fade(old, 0f, old) }
    }
    private fun fadeOut() { front?.let { front = null; shown = null; fade(it, 0f, it) } }
    private var leaving: Slot? = null
    private fun fade(slot: Slot, to: Float, leaves: Slot?) { leaving = leaves; slot.animate().alpha(to).setDuration(FADE).withEndAction(::settle).start() }
    /** Ends a fade that is still going on, and lets go of the picture that left. */
    private fun settle() {
        lower.animate().cancel(); upper.animate().cancel()
        leaving?.let { it.alpha = 0f; images.clear(it) }; leaving = null
        front?.alpha = 1f
    }
    private companion object { const val WIDTH = 1280; const val FADE = 260L }
}
