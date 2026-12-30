package top.tigerest.theater

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageDecoder
import android.graphics.drawable.AnimatedImageDrawable
import android.graphics.drawable.Drawable
import android.os.Handler
import android.os.Looper
import android.view.animation.OvershootInterpolator
import android.widget.ImageView
import java.util.concurrent.Executors

/**
 * 妹抖酱 on the black of a start. She never stands quite still, so that whoever waits sees that it goes on. Her movement
 * is in the pictures themselves (tools/wait_figures.py): the drawing thread plays them alone, as it turns the dots,
 * also while the main thread has to wait for the player. A client that really hangs is Android's to tell of.
 */
@SuppressLint("ViewConstructor")
class WaitFigure(context: Context) : ImageView(context) {
    private val main = Handler(Looper.getMainLooper())
    private class Reading { var done = false; var picture: Drawable? = null; val heard = ArrayList<() -> Unit>() }
    /** The next one is read before it is needed; more than two are never kept. */
    private val read = LinkedHashMap<Int, Reading>()
    private var wanted = 0
    init { importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO; visibility = INVISIBLE }

    /** Reads picture [id] beforehand. */
    fun prepare(id: Int, then: () -> Unit = {}) {
        read[id]?.let { if (it.done) then() else it.heard += then; return }
        val reading = Reading().also { it.heard += then; read[id] = it }; val resources = resources
        while (read.size > 2) read.remove(read.keys.first { it != wanted && it != id })
        reader.execute {
            val picture = try { ImageDecoder.decodeDrawable(ImageDecoder.createSource(resources, id)) } catch (_: Exception) { null } catch (_: OutOfMemoryError) { null }
            main.post { reading.done = true; reading.picture = picture; reading.heard.forEach { it() }; reading.heard.clear() }
        }
    }
    /** She comes with [id]; without [moves] she stands still. [there] hears whether there is a picture of her at all. */
    fun appear(id: Int, moves: Boolean, there: (Boolean) -> Unit) {
        stop(); wanted = id; visibility = INVISIBLE
        prepare(id) {
            if (wanted != id) return@prepare
            val picture = read[id]?.picture; there(picture != null); if (picture == null) return@prepare
            setImageDrawable(picture); visibility = VISIBLE; alpha = 1f; scaleX = 1f; scaleY = 1f
            if (!moves) return@prepare
            (picture as? AnimatedImageDrawable)?.start()
            alpha = .4f; scaleX = 1.10f; scaleY = .86f
            animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(PLOP_MS).setInterpolator(OvershootInterpolator()).start()
        }
    }
    /** Nobody sees her any more. */
    fun stop() { wanted = 0; animate().cancel(); (drawable as? AnimatedImageDrawable)?.stop(); setImageDrawable(null); visibility = INVISIBLE }
    /** The feet stay where they are. */
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) { super.onSizeChanged(width, height, oldWidth, oldHeight); pivotX = width / 2f; pivotY = height * GROUND }

    companion object {
        /** In the order of [WaitWords.OPENING]. */
        val OPENING = listOf(R.raw.wait_bbq, R.raw.wait_oven, R.raw.wait_carry, R.raw.wait_curtain, R.raw.wait_run, R.raw.wait_popcorn)
        /** She who carries the film brings the next episode, too. */
        val NEXT = R.raw.wait_run
        /** Where the feet stand in the pictures. */
        private const val GROUND = 474 / 480f
        private const val PLOP_MS = 320L
        private val reader = Executors.newSingleThreadExecutor { Thread(it, "wait-figure").apply { isDaemon = true } }
        /**
         * How high the picture is on a screen or window of [room]: more than a quarter of it, never so much that the words
         * below have no place. 0: she would be too small to be seen, and the dots do instead.
         */
        fun height(room: Int, density: Float): Int {
            val most = if (room < 360 * density) room * .36f else Float.MAX_VALUE
            return (room * .30f).coerceIn(140 * density, 270 * density).coerceAtMost(most).let { if (it < 56 * density) 0 else it.toInt() }
        }
    }
}
