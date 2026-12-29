package top.tigerest.tv

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.TransitionDrawable
import android.util.LruCache
import android.widget.ImageView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Cache
import okhttp3.Request
import top.tigerest.theater.R
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.EmbyClient.Companion.await
import java.io.File

/**
 * Pictures from the server, for a box with one or two gigabytes of memory: decoded at the size they are shown at, two at
 * a time, kept as hardware bitmaps in a small cache and on the disk. A view that moves on to another picture ends its request.
 */
class Images(context: Context) {
    private val resources = context.resources
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    @OptIn(ExperimentalCoroutinesApi::class) private val decoding = Dispatchers.IO.limitedParallelism(2)
    private val http = EmbyClient.shared.newBuilder().followRedirects(true).followSslRedirects(true)
        .cache(Cache(File(context.cacheDir, "pictures"), 160L * 1024 * 1024))
        // The servers name no lifetime, but every address carries the picture's tag: another picture has another address.
        .addNetworkInterceptor { chain -> chain.proceed(chain.request()).let { if (it.isSuccessful) it.newBuilder().removeHeader("Pragma").header("Cache-Control", "private, max-age=2592000").build() else it } }.build()
    private val memory: LruCache<String, Bitmap> = context.getSystemService(ActivityManager::class.java).let { manager ->
        object : LruCache<String, Bitmap>(if (manager.isLowRamDevice) 24 shl 20 else (manager.memoryClass shl 20) / 3) { override fun sizeOf(key: String, value: Bitmap) = value.byteCount }
    }

    /** While a list rushes by under a held key only pictures in the memory are shown; the others are asked for when it ends. */
    val rushing = MutableStateFlow(false)

    /** Shows [url] in [view], [width] pixels wide (its own width when 0). null empties it. */
    fun load(view: ImageView, url: String?, width: Int = 0, fade: Boolean = true) {
        if (view.getTag(R.id.picture_url) == url && url != null) return
        (view.getTag(R.id.picture_job) as? Job)?.cancel(); view.setTag(R.id.picture_url, url); view.setTag(R.id.picture_job, null)
        if (url == null) { view.setImageDrawable(null); return }
        val target = if (width > 0) width else view.width.takeIf { it > 0 } ?: view.layoutParams?.width?.takeIf { it > 0 } ?: 480
        val key = "$target|$url"
        memory.get(key)?.let { view.setImageBitmap(it); return }
        view.setImageDrawable(null)
        view.setTag(R.id.picture_job, scope.launch {
            rushing.first { !it }
            val picture = fetch(url, target) ?: return@launch
            memory.put(key, picture)
            if (view.getTag(R.id.picture_url) != url) return@launch
            if (!fade) view.setImageBitmap(picture)
            else view.setImageDrawable(TransitionDrawable(arrayOf(ColorDrawable(0), BitmapDrawable(resources, picture))).apply { isCrossFadeEnabled = false; startTransition(160) })
        })
    }
    fun clear(view: ImageView) = load(view, null)
    /** Reads a picture into the caches before it is shown. */
    fun prepare(url: String?, width: Int) {
        if (url == null || memory.get("$width|$url") != null) return
        scope.launch { fetch(url, width)?.let { memory.put("$width|$url", it) } }
    }

    private suspend fun fetch(url: String, width: Int): Bitmap? = withContext(decoding) {
        runCatching {
            http.newCall(Request.Builder().url(url).build()).await().use { response ->
                val body = response.body
                if (!response.isSuccessful || body == null || body.contentLength() > 24 shl 20) null else decode(body.bytes(), width)
            }
        }.getOrNull()
    }
    private fun decode(bytes: ByteArray, width: Int): Bitmap? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        if (options.outWidth <= 0) return null
        var sample = 1; while (options.outWidth / (sample * 2) >= width) sample *= 2
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample; inPreferredConfig = Bitmap.Config.HARDWARE })
            // Some boxes cannot upload a hardware bitmap while the player has the graphics memory.
            ?: BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample; inPreferredConfig = Bitmap.Config.RGB_565 })
    }
    /** The system is short of memory, or the player starts. */
    fun trim() = memory.evictAll()
    fun close() { scope.cancel(); memory.evictAll() }
}
