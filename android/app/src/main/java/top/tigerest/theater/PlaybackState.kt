package top.tigerest.theater

class PlaybackState {
    /** Until the first picture of a film, or the first sound of one without; that is where it was left, not the beginning it opens at. */
    var opening = false; private set
    private var jumpToCome = false
    private var waitingForCache = false
    // A paused video has no buffering to show, but a jump asked for while paused still has its picture to come.
    private var waitingForSeek = false
    /** A jump has not brought its picture yet, for longer than most take. */
    val jumping: Boolean get() = active && waitingForSeek
    val loading: Boolean get() = active && (opening || waitingForSeek || waitingForCache && !paused)
    /** There is a picture. False when it is the file's beginning, with the jump to the place it was left at still to come. */
    fun ready(generation: Long): Boolean { if (generation != this.generation || !active || jumpToCome) return false; opening = false; return true }
    /** The file is open and was asked to jump to where it was left; and that jump has begun, or was refused. */
    fun startJump(generation: Long, toCome: Boolean) { if (generation == this.generation && active) jumpToCome = toCome }
    /** That jump has not begun for so long that the stream must have refused it: then what it shows is the picture. One that has begun brings its own, however late. */
    fun startRefused(): Boolean { if (!jumpToCome) return false; jumpToCome = false; return ready(generation) }
    fun buffering(generation: Long, waiting: Boolean) { if (generation == this.generation && active) waitingForCache = waiting }
    /** A jump has shown no picture for a while (see PlaybackController.setSeeking), or its picture is there. */
    fun seeking(generation: Long, waiting: Boolean) { if (generation == this.generation && active) waitingForSeek = waiting }
    var active = false; private set
    var paused = false; private set
    var positionMs = 0L; private set
    var generation = 0L; private set
    var url = ""; private set
    var speed = 1.0; private set
    fun begin(url: String): Long { this.url = url; generation++; active = true; opening = true; jumpToCome = false; waitingForCache = false; waitingForSeek = false; positionMs = 0; paused = false; return generation }
    fun end(generation: Long): Boolean { if (generation != this.generation || !active) return false; active = false; opening = false; waitingForCache = false; waitingForSeek = false; return true }
    fun update(generation: Long, seconds: Double, paused: Boolean, speed: Double) {
        if (generation != this.generation || !active) return
        positionMs = (seconds.coerceAtLeast(0.0) * 1000).toLong()
        this.paused = paused; this.speed = speed
    }
}
