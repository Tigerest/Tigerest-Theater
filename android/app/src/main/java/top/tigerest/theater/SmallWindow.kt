package top.tigerest.theater

import top.tigerest.theater.PlaybackContract.Size

/**
 * The small window (Android's picture in picture). The player's drawing surface keeps the size it had
 * and is scaled as a whole: mpv's output and the decoder go on undisturbed, and the picture, without
 * the black bars around it, fills the window.
 */
object SmallWindow {
    /** Subtitles are this much larger against the picture than on the full screen, to stay readable. */
    const val SUBTITLE_SCALE = 1.4
    /** The surface as it was when the window shrank, and the picture in the middle of it. */
    data class Frozen(val surface: Size, val picture: Size)
    /** Android accepts windows from 1:2.39 to 2.39:1; a wider or taller picture gets thin bars. */
    fun aspect(picture: Size): Size {
        val (width,height) = picture
        if(width <= 0 || height <= 0) return Size(16,9)
        return if(width*100L > height*239L) Size(239,100) else if(height*100L > width*239L) Size(100,239) else picture
    }
    /** The picture on a surface with mpv's margins; negative ones are picture cut off at the edge. */
    fun picture(width: Int, height: Int, left: Int, top: Int, right: Int, bottom: Int): Size? =
        Size(width-left.coerceAtLeast(0)-right.coerceAtLeast(0),height-top.coerceAtLeast(0)-bottom.coerceAtLeast(0)).takeIf { width > 0 && height > 0 && it.width > 0 && it.height > 0 }
    /** The size the whole surface is drawn at, centred, for its picture to fill [width] × [height]. */
    fun fill(frozen: Frozen, width: Int, height: Int): Size {
        val scale = minOf(width.toDouble()/frozen.picture.width,height.toDouble()/frozen.picture.height)
        return Size(Math.round(frozen.surface.width*scale).toInt(),Math.round(frozen.surface.height*scale).toInt())
    }
}
