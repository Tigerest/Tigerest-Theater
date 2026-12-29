package top.tigerest.tv.core.playback

/**
 * LEFT and RIGHT of the remote. Every press moves a preview by ten seconds; held, the steps grow with the time, but a
 * short film is never crossed in a moment. The film itself jumps once, when the key has rested: a jump for every repeat
 * would keep a slow box decoding pictures that nobody sees.
 */
class SeekGesture {
    /** The place shown while the key is at work; null when it is not. */
    var target: Double? = null; private set
    private var forward = true; private var down = false
    private var heldSince = 0L; private var steppedAt = 0L; private var heardAt = 0L

    /** A press, or its [repeat]s while it is held. [from] is the place in the film, [duration] 0 when it is not known. Returns the place to show. */
    fun press(forward: Boolean, repeat: Boolean, from: Double, duration: Double, now: Long): Double {
        val at = target; val held = repeat && down && at != null && forward == this.forward
        if (!held) { heldSince = now; this.forward = forward }
        down = true; heardAt = now
        // Remotes repeat between 10 and 40 times a second.
        if (held && now - steppedAt < REPEAT_MS) return at!!
        steppedAt = now
        val step = if (held) step(now - heldSince, duration) else STEP
        // The last second is left to play: a jump to the very end would end the film under the viewer's finger.
        val last = if (duration > 0) (duration - 1).coerceAtLeast(0.0) else Double.MAX_VALUE
        return ((at ?: from) + if (forward) step else -step).coerceIn(0.0, last).also { target = it }
    }
    fun release(now: Long) { if (down) { down = false; heardAt = now } }
    /** Where to jump to, once. A key whose release was lost (the keyboard opened, another app came) rests as well. */
    fun due(now: Long): Double? = target?.takeIf { now - heardAt >= if (down) LOST_MS else REST_MS }?.also { cancel() }
    fun cancel() { target = null; down = false }

    companion object {
        const val STEP = 10.0
        /** Several short presses are one jump. */
        const val REST_MS = 450L
        const val LOST_MS = 1500L
        const val REPEAT_MS = 100L
        fun step(heldMs: Long, duration: Double): Double {
            val wanted = when { heldMs < 1500 -> STEP; heldMs < 3000 -> 20.0; heldMs < 5000 -> 40.0; else -> 60.0 }
            return if (duration > 0) minOf(wanted, maxOf(STEP, duration / 60)) else wanted
        }
    }
}
