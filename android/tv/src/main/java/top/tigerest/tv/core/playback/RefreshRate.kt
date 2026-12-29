package top.tigerest.tv.core.playback

import org.json.JSONObject
import top.tigerest.tv.core.number
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.words
import kotlin.math.abs

/** The picture rate of the television for a film: 24 pictures a second on a 60 Hz screen stand for two and three beats in turn, which shows in every slow pan. */
object RefreshRate {
    data class Mode(val id: Int, val width: Int, val height: Int, val rate: Float)
    /** 24 Hz for a film of 23.976: one picture in 42 seconds stands twice. More than that is no match. */
    private const val CLOSE = .0012
    private const val EXACT = .0002

    /** How far [rate] is from the nearest whole multiple of [fps], as a part of it. */
    fun error(rate: Double, fps: Double): Double { val times = Math.round(rate / fps).coerceAtLeast(1); return abs(rate / (fps * times) - 1) }

    /**
     * Android 9 and 10 have to be told the mode. Never another resolution: that would scale the whole interface. Among
     * equally exact ones the fastest, for the danmaku and the bar. null: stay with [current].
     */
    fun choose(modes: List<Mode>, current: Mode, fps: Double): Mode? {
        if (!fps.isFinite() || fps < 10 || fps > 130) return null
        fun rank(mode: Mode) = error(mode.rate.toDouble(), fps).let { if (it <= EXACT) 0 else if (it <= CLOSE) 1 else 2 }
        val best = modes.filter { it.width == current.width && it.height == current.height && rank(it) < 2 }.minWithOrNull(compareBy<Mode> { rank(it) }.thenByDescending { it.rate }) ?: return null
        return best.takeIf { rank(it) < rank(current) }
    }
    /** The film's pictures a second, by the server's description of the file; 0 when it does not say. */
    fun ofSource(source: JSONObject): Double {
        val video = source.objects("MediaStreams").firstOrNull { it.words("Type") == "Video" } ?: return 0.0
        return (video.number("RealFrameRate") ?: video.number("AverageFrameRate") ?: 0.0).takeIf { it in 10.0..130.0 } ?: 0.0
    }
}
