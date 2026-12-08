package top.tigerest.theater

import kotlin.math.abs

/**
 * What the system last heard of playback. Its own clock runs on from there (the lock screen, a headset, a watch),
 * so it only needs to hear what that clock cannot know: playing, paused or stopped, another speed, a jump, a stall.
 */
class SessionClock {
    data class Report(val status: Int, val positionMs: Long, val speed: Double)
    private var last: Report? = null
    private var at = 0L
    /** Whether the system has to hear [next], which then counts as heard; [running] is whether its clock runs in that status. */
    fun news(next: Report, running: Boolean, now: Long): Boolean {
        val known = last
        if(known != null && known.status == next.status && known.speed == next.speed) {
            val shown = known.positionMs + if(running) ((now-at)*known.speed).toLong() else 0L
            if(abs(next.positionMs-shown) <= if(running) TOLERANCE_MS else 0L) return false
        }
        last = next; at = now
        return true
    }
    companion object { const val TOLERANCE_MS = 500L }
}
