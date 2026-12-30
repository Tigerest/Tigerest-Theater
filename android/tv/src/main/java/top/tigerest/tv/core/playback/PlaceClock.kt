package top.tigerest.tv.core.playback

import kotlin.math.abs

/**
 * Where the film stands, also while the player's own clock does not say it: before the file is open and until the jump
 * to the place it was left at has happened that clock shows 0, and for a moment after every jump the old place. Whoever
 * leaves in between finds the right place again, and the bar does not spring back and forth.
 */
class PlaceClock(val start: Double) {
    private var openedAt: Long? = null; private var aimedAt = 0L
    /** The place the player is on its way to. */
    private var aim: Double? = start.takeIf { it > 0 }
    private var jumping = false
    var place = start; private set
    /** The player's clock says the truth. */
    val settled get() = openedAt != null && aim == null
    /** Not open yet, or not yet at the place it was left at. */
    val arriving get() = openedAt == null || aim != null && !jumping

    fun opened(now: Long) { if (openedAt == null) { openedAt = now; aimedAt = now } }
    fun heard(clock: Double, now: Long) {
        if (openedAt == null || !clock.isFinite() || clock < 0) return
        // A stream may refuse the jump, and nothing says so: the wait has an end.
        aim?.let { if (clock in it - 0.5..it + 2 || now - aimedAt > REFUSED_MS) aim = null }
        if (aim == null) place = clock
    }
    /** The viewer jumps: from here on that is the place. */
    fun jumped(to: Double, now: Long) { aim = to; aimedAt = now; jumping = true; place = to }
    /** The player has a picture after a jump. The one that comes with the file itself is not from the jump to the old place. */
    fun landed() { if (jumping) aim = null }
    private companion object { const val REFUSED_MS = 5000L }
}

/** A film that stands still although nobody paused it. A file still being opened is waited for: a slow server takes its time. */
class Watchdog {
    private var changedAt = 0L; private var place = -1.0; private var openingSince: Long? = null
    enum class Fault { NEVER_OPENED, STALLED }
    fun look(position: Double, now: Long, paused: Boolean, opening: Boolean): Fault? {
        val since = if (opening) openingSince ?: now.also { openingSince = it } else { openingSince = null; null }
        if (paused || opening || abs(position - place) > 0.01) { changedAt = now; place = position }
        return when {
            paused -> null
            since != null -> if (now - since >= OPENING_MS) Fault.NEVER_OPENED else null
            now - changedAt >= STALLED_MS -> Fault.STALLED
            else -> null
        }
    }
    fun still(now: Long) = now - changedAt
    /** A jump: what comes now is a new wait. */
    fun restart(now: Long) { changedAt = now; place = -1.0 }
    companion object {
        /** One that sends nothing at all ends sooner: mpv gives up after a minute without data. */
        const val OPENING_MS = 360_000L
        const val STALLED_MS = 30_000L
    }
}
