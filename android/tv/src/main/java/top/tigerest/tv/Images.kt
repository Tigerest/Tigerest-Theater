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
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Cache
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Dispatcher
import okhttp3.Request
import okhttp3.Response
import top.tigerest.theater.R
import top.tigerest.theater.readAtMost
import top.tigerest.tv.core.EmbyClient
import java.io.File
import java.io.IOException
import kotlin.coroutines.resume

/**
 * Pictures from the server, for a box with one or two gigabytes of memory: decoded at the size they are shown at, two at
 * a time, kept as hardware bitmaps in a small cache and on the disk. A view that moves on to another picture ends its request.
 */
class Images(context: Context) {
    private val resources = context.resources
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    @OptIn(ExperimentalCoroutinesApi::class) private val decoding = Dispatchers.IO.limitedParallelism(2)
    // A queue of their own: a page and the start of a film do not wait behind the pictures of the page before.
    private val http = EmbyClient.shared.newBuilder().dispatcher(Dispatcher().apply { maxRequestsPerHost = 4 }).followRedirects(true).followSslRedirects(true)
        .cache(Cache(File(context.cacheDir, "pictures"), 160L * 1024 * 1024))
        // The servers name no lifetime, but every address carries the picture's tag: another picture has another address.
        .addNetworkInterceptor { chain -> chain.proceed(chain.request()).let { if (it.isSuccessful) it.newBuilder().removeHeader("Pragma").header("Cache-Control", if (it.body?.contentType()?.type == "image") "private, max-age=2592000" else "no-store").build() else it } }.build()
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
            var answer = fetch(url, target)
            // A disk that wakes up, a moment without a network: asked once more, and after that whenever the view is filled again.
            if (answer.again) { delay(5000); answer = fetch(url, target) }
            val picture = answer.picture ?: run { if (answer.again && view.getTag(R.id.picture_url) == url) view.setTag(R.id.picture_url, null); return@launch }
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
        scope.launch { fetch(url, width).picture?.let { memory.put("$width|$url", it) } }
    }

    private class Answer(val picture: Bitmap?, /** Worth another try: the server did not say that there is none. */ val again: Boolean)
    private suspend fun fetch(url: String, width: Int): Answer {
        val request = runCatching { Request.Builder().url(url).build() }.getOrNull() ?: return Answer(null, false)
        // Read to the end where OkHttp hands it over: a view that moves on ends the transfer, and four at a time are four.
        val (bytes, again) = suspendCancellableCoroutine<Pair<ByteArray?, Boolean>> { waiting ->
            val call = http.newCall(request); waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) { waiting.resume(null to true) }
                override fun onResponse(call: Call, response: Response) = waiting.resume(runCatching {
                    response.use { if (it.isSuccessful) it.body?.byteStream()?.readAtMost(MOST + 1)?.takeIf { bytes -> bytes.size <= MOST } to false else null to (it.code !in 400..499) }
                }.getOrDefault(null to true))
            })
        }
        return if (bytes == null) Answer(null, again) else withContext(decoding) { runCatching { decode(bytes, width) }.getOrNull() }.let { Answer(it, false) }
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
    /** Somebody signed out: the addresses the pictures are kept under carry the sign-in. */
    fun forget() { memory.evictAll(); scope.launch(Dispatchers.IO) { runCatching { http.cache?.evictAll() } } }
    fun close() { scope.cancel(); memory.evictAll() }
    private companion object { const val MOST = 24 shl 20 }
}
