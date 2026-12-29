package top.tigerest.tv.ui.player

import android.content.Context
import android.view.View
import android.view.ViewGroup
import top.tigerest.theater.DanmakuOverlay
import top.tigerest.tv.ui.dp

/**
 * The phone's danmaku over the picture, held still while there is nothing to move. Its view asks for a new picture at
 * every beat of the screen as long as a film is open; this layer passes that on only when a comment is on its way over
 * the picture. So a pause, an empty stretch or danmaku switched off cost nothing.
 */
class DanmakuLayer(context: Context, private val overlay: DanmakuOverlay) : ViewGroup(context) {
    private var shown = false; private var moving = false
    /** A picture of the state it stops in. */
    private var last = false

    init { isFocusable = false; importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS }

    /** Switched on. Off, the view leaves the window: it does not even count the beats then. */
    fun show(on: Boolean) { if (on == shown) return; shown = on; if (on) { addView(overlay); redraw() } else removeView(overlay) }
    fun move(on: Boolean) { if (on == moving) return; moving = on; redraw() }
    /** Other comments, another look or another place in the film while it stands. */
    fun redraw() {
        last = true; overlay.invalidate()
        // A view whose request was held back takes itself for asked and asks no more until it is drawn.
        invalidate()
    }

    override fun onDescendantInvalidated(child: View, target: View) {
        if (!moving && !last) return
        last = false; super.onDescendantInvalidated(child, target)
    }
    /** The view keeps 200 dp of a phone's screen clear for its bars. Given that much more height, 显示范围 is a share of the whole screen here. */
    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        setMeasuredDimension(MeasureSpec.getSize(widthSpec), MeasureSpec.getSize(heightSpec))
        for (index in 0 until childCount) getChildAt(index).measure(MeasureSpec.makeMeasureSpec(measuredWidth, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(measuredHeight + dp(ROOM), MeasureSpec.EXACTLY))
    }
    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) { for (index in 0 until childCount) getChildAt(index).let { it.layout(0, -dp(LIFT), it.measuredWidth, it.measuredHeight - dp(LIFT)) } }
    private companion object { const val LIFT = 52; const val ROOM = 200 }
}
