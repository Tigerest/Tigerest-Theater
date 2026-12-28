package top.tigerest.theater

import android.os.Handler
import android.os.Looper
import android.view.Choreographer

/** Tells Qt when to draw: once a refresh of the screen, as soon as the window is done with it. By then the touches of
 * this refresh are with Qt, and the window has taken Qt's last picture; the next one has until the next refresh.
 * Runs only while something is drawn. android/quick/FramePacer.cpp */
internal object FramePacer : Runnable, Choreographer.FrameCallback {
    private val main = Handler.createAsync(Looper.getMainLooper())

    /** Qt asks here before it draws. */
    @Volatile var used = false; private set

    /** Called by Qt, from its own thread. */
    @JvmStatic fun wake() { used = true; main.post(this) }
    override fun run() { if (step()) Choreographer.getInstance().postFrameCallback(this) }
    override fun doFrame(frameTimeNanos: Long) { main.postAtFrontOfQueue(this) }
    @JvmStatic private external fun step(): Boolean
}
