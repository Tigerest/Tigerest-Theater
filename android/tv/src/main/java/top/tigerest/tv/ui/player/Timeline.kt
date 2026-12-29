package top.tigerest.tv.ui.player

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.view.View
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.playback.Chapter
import top.tigerest.tv.core.playback.Chapters
import top.tigerest.tv.ui.*

/** The film as a line: what is played, what is in memory, where the chapters begin, and the place the viewer is going to. One view without children, so that a second passing lays nothing out. */
class Timeline(context: Context) : View(context) {
    private val line = Paint(Paint.ANTI_ALIAS_FLAG)
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = dp(13).toFloat() }
    private val bubble = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = dp(15).toFloat(); typeface = Typeface.DEFAULT_BOLD }
    private var position = 0.0; private var duration = 0.0; private var buffered = 0.0; private var target: Double? = null
    private var played = ""; private var total = ""
    var chapters: List<Chapter> = emptyList(); set(value) { if (field != value) { field = value; invalidate() } }

    init { isFocusable = true; contentDescription = "播放进度" }
    fun show(position: Double, duration: Double, buffered: Double, target: Double?) {
        if (position == this.position && duration == this.duration && buffered == this.buffered && target == this.target) return
        this.position = position; this.duration = duration; this.buffered = buffered; this.target = target
        played = ItemText.clock(position); total = if (duration > 0) ItemText.clock(duration) else "--:--"; invalidate()
    }
    override fun onMeasure(widthSpec: Int, heightSpec: Int) = setMeasuredDimension(MeasureSpec.getSize(widthSpec), dp(52))
    override fun onFocusChanged(on: Boolean, direction: Int, previous: Rect?) { super.onFocusChanged(on, direction, previous); invalidate() }

    override fun onDraw(canvas: Canvas) {
        val middle = dp(38).toFloat(); val base = middle - (text.descent() + text.ascent()) / 2; val gap = dp(12)
        val widest = maxOf(text.measureText(played), text.measureText(total), dp(38).toFloat())
        text.color = Look.TEXT; canvas.drawText(played, widest - text.measureText(played), base, text)
        text.color = Look.MUTED; canvas.drawText(total, width - widest, base, text)
        val left = widest + gap; val right = width - widest - gap; val half = dp(if (isFocused) 3 else 2).toFloat(); val span = right - left
        fun x(seconds: Double) = if (duration > 0) left + span * (seconds / duration).coerceIn(0.0, 1.0).toFloat() else left
        fun bar(from: Float, to: Float, color: Int) { line.color = color; canvas.drawRoundRect(from, middle - half, to, middle + half, half, half, line) }
        bar(left, right, 0x40FFFFFF)
        if (buffered > position) bar(left, x(buffered), 0x66FFFFFF)
        val now = x(position); val aim = target
        bar(left, now, Look.accent)
        line.color = 0xE0101319.toInt()
        for (chapter in chapters) if (chapter.start > 1) x(chapter.start).let { canvas.drawRect(it - dp(1), middle - half, it + dp(1), middle + half, line) }
        val knob = aim?.let(::x) ?: now
        if (aim != null) bar(minOf(now, knob), maxOf(now, knob), Color.WHITE)
        if (isFocused || aim != null) { line.color = Color.WHITE; canvas.drawCircle(knob, middle, dp(8).toFloat(), line); if (isFocused) { line.color = Look.accent; canvas.drawCircle(knob, middle, dp(4.5).toFloat(), line) } }
        if (aim == null) return
        val words = ItemText.clock(aim) + (chapters.getOrNull(Chapters.at(chapters, aim))?.let { "  ${it.title.take(24)}" } ?: "")
        val wide = bubble.measureText(words) / 2 + dp(12); val centre = knob.coerceIn(wide, width - wide)
        line.color = Look.RAISED; canvas.drawRoundRect(centre - wide, 0f, centre + wide, dp(26).toFloat(), dp(13).toFloat(), dp(13).toFloat(), line)
        bubble.color = Look.TEXT; canvas.drawText(words, centre - wide + dp(12), dp(13) - (bubble.descent() + bubble.ascent()) / 2, bubble)
    }
}
