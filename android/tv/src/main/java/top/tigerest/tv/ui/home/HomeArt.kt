package top.tigerest.tv.ui.home

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import top.tigerest.tv.ui.alpha

/** The app's own pictures for the libraries (native/home-art), cut to a card. */
object HomeArt {
    /** Where a picture lies in a box that it fills. */
    data class Frame(val x: Float, val y: Float, val width: Float, val height: Float)

    /** Where across a banner its subject is: the album's bookmark sits far right, the other pictures hold theirs at 73 %. */
    fun focus(name: String) = if (name == "favorites") .92f else .73f
    /** Filling the box with the picture's focus point placed as CSS object-position places it. */
    fun fill(width: Float, height: Float, boxWidth: Float, boxHeight: Float, focusX: Float, focusY: Float = .5f): Frame {
        if (width <= 0 || height <= 0) return Frame(0f, 0f, boxWidth, boxHeight)
        val scale = maxOf(boxWidth / width, boxHeight / height)
        return Frame((boxWidth - width * scale) * focusX, (boxHeight - height * scale) * focusY, width * scale, height * scale)
    }
    /** The card's whole ground in one opaque picture: the shade under the name is painted in, not laid over it in every frame. */
    suspend fun card(assets: AssetManager, name: String, width: Int, height: Int): Bitmap? = withContext(Dispatchers.Default) {
        runCatching {
            // 1500 × 500, needed at some 600 across.
            val banner = assets.open("shared/home-art/$name.png").use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = 2 }) }!!
            val card = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val at = fill(banner.width.toFloat(), banner.height.toFloat(), width.toFloat(), height.toFloat(), focus(name))
            Canvas(card).apply {
                drawBitmap(banner, null, RectF(at.x, at.y, at.x + at.width, at.y + at.height), Paint(Paint.FILTER_BITMAP_FLAG))
                val shade = LinearGradient(0f, 0f, width.toFloat(), 0f, intArrayOf(alpha(SHADE, .74f), alpha(SHADE, .4f), alpha(SHADE, 0f)), floatArrayOf(0f, .5f, .84f), Shader.TileMode.CLAMP)
                drawRect(0f, 0f, width.toFloat(), height.toFloat(), Paint().apply { shader = shade })
            }
            banner.recycle(); card
        }.getOrNull()
    }
    private const val SHADE = 0xFF10131D.toInt()
}
