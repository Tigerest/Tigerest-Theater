package top.tigerest.tv.core.playback

import org.json.JSONObject
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.number
import top.tigerest.tv.core.text
import top.tigerest.tv.core.with
import java.time.Instant
import kotlin.math.abs
import kotlin.math.ceil

/** What remains of a playback in the lists. */
object Ending {
    /**
     * An item's user data after it was stopped at [position], by the limits both servers have when nobody changed them:
     * the first twentieth is not worth coming back to, the last tenth counts as watched. The server's own answer follows.
     */
    fun userData(before: JSONObject?, position: Double, duration: Double, now: Instant): JSONObject {
        val part = if (duration > 0) position / duration else 0.0
        val watched = duration > 0 && part > .9; val kept = !watched && (duration <= 0 || part >= .05)
        val played = watched || before?.flag("Played") == true
        return (before ?: JSONObject()).with("Played" to played, "PlaybackPositionTicks" to if (kept) (position * 10_000_000).toLong() else 0L,
            "PlayedPercentage" to if (kept && duration > 0) part * 100 else null, "LastPlayedDate" to now.toString())
    }
    /**
     * Whether the server's [server] user data already know of the playback that ended with [local] at [reportedAt]: an
     * answer right after the report can still be the old one. As AppleCore/EpisodeProgress.swift.
     */
    fun serverCaughtUp(server: JSONObject, local: JSONObject, reportedAt: Instant): Boolean {
        fun ticks(value: JSONObject) = value.number("PlaybackPositionTicks") ?: 0.0
        fun played(value: JSONObject) = value.flag("Played") == true
        if (abs(ticks(server) - ticks(local)) < 10_000_000 && played(server) == played(local)) return true
        return lastPlayed(server.text("LastPlayedDate"))?.isAfter(reportedAt) == true
    }
    /** The servers' dates are UTC, with up to seven digits of a second: the second is enough. */
    fun lastPlayed(value: String?): Instant? = value?.takeIf { it.length >= 19 }?.let { runCatching { Instant.parse(it.take(19) + "Z") }.getOrNull() }
}

/** The card that offers the next episode: near the end, and when the film is over. */
class NextOffer {
    enum class Kind { NONE, NEAR_END, AT_END }
    /** What the card says: [seconds] until the next episode starts by itself, null when it waits for the viewer. */
    data class State(val kind: Kind, val seconds: Int? = null)
    /** The viewer does not want the next episode of this film. */
    var dismissed = false; private set
    private var endedAt: Long? = null; private var nearSince: Long? = null; private var wait = 0L

    /**
     * While the film runs. [credits]: where its closing credits begin, when the server knows. Going back to before the
     * card takes a refusal back.
     */
    fun during(position: Double, duration: Double, credits: Double?, rate: Double, hasNext: Boolean, automatic: Boolean, now: Long): State {
        endedAt = null
        val at = showAt(duration, credits)
        if (at == null || !hasNext || position < at) { nearSince = null; if (at != null && position < at - 1) dismissed = false; return NOTHING }
        if (dismissed) return NOTHING
        if (nearSince == null) nearSince = now
        return State(Kind.NEAR_END, if (automatic) ceil((duration - position).coerceAtLeast(0.0) / rate.coerceAtLeast(.1)).toInt() else null)
    }
    /** After the last picture. A countdown that ran during the credits is over; without one the viewer gets [COUNTDOWN_MS] to say no. */
    fun ended(hasNext: Boolean, automatic: Boolean, now: Long): State {
        if (!hasNext || dismissed) return NOTHING
        val since = endedAt ?: now.also { endedAt = it; wait = if (nearSince?.let { seen -> now - seen >= COUNTDOWN_MS } == true) 0 else COUNTDOWN_MS }
        return State(Kind.AT_END, if (automatic) ceil((wait - (now - since)).coerceAtLeast(0L) / 1000.0).toInt() else null)
    }
    fun dismiss() { dismissed = true }
    /** Another film. */
    fun reset() { dismissed = false; endedAt = null; nearSince = null }

    companion object {
        val NOTHING = State(Kind.NONE)
        const val COUNTDOWN_MS = 5000L
        /** Where in the film the card appears; null in one too short for it. */
        fun showAt(duration: Double, credits: Double?): Double? = when {
            duration < 45 -> null
            credits != null && credits > duration / 2 && credits < duration - 5 -> credits
            else -> duration - when { duration >= 600 -> 30; duration >= 120 -> 20; else -> 12 }
        }
    }
}
