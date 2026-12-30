package top.tigerest.theater

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.view.Choreographer
import android.view.View

/**
 * Lanes for the player's danmaku. Bottom comments (type 4) scroll like types 1-3, so they never sit
 * on the subtitles, as on Windows, Mac and the Apple clients; only top comments (5) stay fixed, in
 * their own lanes from the top.
 */
object DanmakuLanes {
    const val FIXED_SECONDS = 5.0
    fun scrolls(mode: Int) = mode != 5
    /** The lane of each comment, in the order given (sorted by start), or -1 when every lane is taken. */
    fun assign(comments: List<Pair<DanmakuComment,Double>>,rows: Int,duration: Double): IntArray {
        val free = Array(2) { DoubleArray(maxOf(rows,1)) { Double.NEGATIVE_INFINITY } }
        return IntArray(comments.size) { index ->
            val (comment,start) = comments[index]
            val group = if(scrolls(comment.mode)) 0 else 1
            val lane = free[group].indexOfFirst { it <= start }
            if(lane >= 0) free[group][lane] = start + if(group == 0) duration else FIXED_SECONDS
            lane
        }
    }
    /**
     * The same as the Apple clients do it (DanmakuLayout.swift), so that a lane carries one comment after another: free once
     * the comment before has let go of the edge by [gap] and the next one, which may be faster, does not catch up with it.
     * [width] is asked only of a comment that may find a place.
     */
    fun assign(comments: List<Pair<DanmakuComment,Double>>,rows: Int,duration: Double,screen: Double,gap: Double,width: (Int) -> Double): IntArray {
        class Last(val start: Double,val width: Double,val speed: Double)
        val moving = arrayOfNulls<Last>(maxOf(rows,1)); val fixed = DoubleArray(maxOf(rows,1)) { Double.NEGATIVE_INFINITY }
        return IntArray(comments.size) { index ->
            val (comment,start) = comments[index]
            if(!scrolls(comment.mode)) return@IntArray fixed.indexOfFirst { it <= start }.also { if(it >= 0) fixed[it] = start+FIXED_SECONDS }
            var own = Double.NaN
            fun speed(): Double { if(own.isNaN()) own = width(index); return (screen+own)/duration }
            val lane = moving.indexOfFirst { last ->
                last == null || last.start+duration <= start || (start-last.start)*last.speed >= last.width+gap &&
                    (speed() <= last.speed || screen-(last.start+duration-start)*speed() >= gap)
            }
            if(lane >= 0) { val quick = speed(); moving[lane] = Last(start,own,quick) }
            lane
        }
    }
}
class DanmakuOverlay(context: Context,private val settings: SettingsStore,private val player: PlaybackController,private val repository: DanmakuRepository): View(context),Choreographer.FrameCallback {
    private data class Glyph(val comment: DanmakuComment,val lane: Int,val width: Float,val start: Double)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var glyphs = emptyList<Glyph>()
    private var size = 0f
    private var rowHeight = 0f
    private var duration = 15.0
    private var frameTime = 0L
    var drawnFrames = 0L; private set
    var motionFrames = 0L; private set
    var renderedPosition = 0.0; private set
    fun rebuild() {
        size = (settings.number("danmaku","fontsize") * resources.displayMetrics.density * 0.52).toFloat().coerceIn(12f,120f)
        duration = settings.number("danmaku","scrolltime").coerceIn(2.0,40.0)
        paint.textSize = size; paint.typeface = if(settings.bool("danmaku","bold")) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        rowHeight = size*1.35f
        val contentHeight = (height-200*resources.displayMetrics.density).coerceAtLeast(rowHeight)
        val rows = (contentHeight*settings.number("danmaku","displayarea")/rowHeight).toInt().coerceAtLeast(1)
        val scheduled = mutableListOf<Glyph>()
        val merged = repository.sources.filter { it.enabled }.flatMap { source -> source.comments.map { it to (it.time+source.delay) } }.sortedBy { it.second }.take(50000)
        val widths = FloatArray(merged.size) { Float.NaN }
        fun measured(index: Int): Float { if(widths[index].isNaN()) widths[index] = paint.measureText(merged[index].first.text); return widths[index] }
        // The phone keeps its sparser lanes until its own next version.
        val lanes = if(BuildConfig.CLIENT_PLATFORM == "Android TV") DanmakuLanes.assign(merged,rows,duration,width.toDouble(),20.0*resources.displayMetrics.density) { measured(it).toDouble() } else DanmakuLanes.assign(merged,rows,duration)
        for((index,pair) in merged.withIndex()) {
                val (comment,start) = pair
                if(lanes[index] >= 0) scheduled += Glyph(comment,lanes[index],measured(index),start)
        }
        glyphs = scheduled; invalidate()
    }
    override fun onSizeChanged(w: Int,h: Int,oldw: Int,oldh: Int) { rebuild() }
    override fun onAttachedToWindow() { super.onAttachedToWindow(); Choreographer.getInstance().postFrameCallback(this) }
    override fun onDetachedFromWindow() { Choreographer.getInstance().removeFrameCallback(this); super.onDetachedFromWindow() }
    override fun doFrame(frameTimeNanos: Long) { if(isAttachedToWindow){ frameTime = frameTimeNanos; if(isShown && player.state.active && !player.state.opening && settings.bool("mpv","enableDanmaku")) invalidate(); Choreographer.getInstance().postFrameCallback(this) } }
    override fun onDraw(canvas: Canvas) {
        if(!settings.bool("mpv","enableDanmaku")) return
        // Until the picture is there nothing moves, and mpv answers only once its decoder is open: every key would wait for that.
        val position = if(player.state.opening) renderedPosition else player.danmakuPosition(if(frameTime>0) frameTime else System.nanoTime()); var count = 0; var scrolling = false
        paint.alpha = (settings.number("danmaku","opacity")*255).toInt().coerceIn(0,255)
        var lo = 0; var hi = glyphs.size
        val oldest = position-maxOf(duration,5.0)
        while(lo<hi) { val mid = (lo+hi)/2; if(glyphs[mid].start<oldest) lo=mid+1 else hi=mid }
        for(index in lo until glyphs.size) {
            val glyph = glyphs[index]; if(glyph.start>position) break
            val comment = glyph.comment; val elapsed = position-glyph.start
            val moving = DanmakuLanes.scrolls(comment.mode)
            val lifetime = if(moving) duration else DanmakuLanes.FIXED_SECONDS
            if(elapsed < 0 || elapsed >= lifetime) continue
            if(count++ >= 180) break
            if(moving) scrolling = true
            val x = if(moving) (width-(width+glyph.width)*elapsed/duration).toFloat() else (width-glyph.width)/2
            val y = (glyph.lane+1)*rowHeight+64*resources.displayMetrics.density
            paint.style = Paint.Style.STROKE; paint.strokeWidth = (settings.number("danmaku","outline")*resources.displayMetrics.density).toFloat(); paint.color = android.graphics.Color.BLACK
            val opacity = (settings.number("danmaku","opacity")*255).toInt().coerceIn(0,255); paint.alpha = opacity
            val shadow = settings.number("danmaku","shadow").toFloat(); if(shadow > 0) paint.setShadowLayer(shadow,1f,1f,android.graphics.Color.BLACK) else paint.clearShadowLayer()
            canvas.drawText(comment.text,x,y,paint); paint.style = Paint.Style.FILL; paint.color = comment.color or (0xff shl 24); paint.alpha = opacity; canvas.drawText(comment.text,x,y,paint)
        }
        if(scrolling && kotlin.math.abs(position-renderedPosition)>.00001) motionFrames++
        renderedPosition = position; drawnFrames++
    }
}
