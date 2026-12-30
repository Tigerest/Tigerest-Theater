package top.tigerest.theater

import java.util.Locale

/**
 * The black a film starts from: at 播放 the page goes dark, and the first picture comes out of the dark. This only
 * decides; [StartCurtain] draws it, on the phone and on the television.
 *
 * Every call answers with the move to make, or null when there is none. Saying the same thing twice changes nothing, so
 * whoever looks at the player twice a second may say each time what he sees. The black never stays: a film that is not
 * waited for any more ends it, whatever became of the film, and [due] makes up for the end of a fade that never came.
 */
class BlackStart(private val moves: () -> Boolean = { true }) {
    enum class Stage {
        /** Nothing lies over the page or the picture. */
        CLEAR,
        /** A film was asked for: going dark, or dark with the sign on it. */
        DARK,
        /** The first picture comes out of the dark. */
        REVEALING,
        /** No picture comes: what is there without one does, the page or what is said of the failure. */
        GAVE_UP,
    }
    /** To this much black (1 is all of it) and this much of the sign, each in so many milliseconds; 0 is at once. */
    data class Move(val black: Float, val ms: Long, val sign: Float, val signMs: Long)

    var stage = Stage.CLEAR; private set
    /** All is black: what lies below cannot be seen, and may go or turn. */
    var full = false; private set
    private var since = 0L; private var from = 0f; private var move = GONE

    /** How dark it is by now. A fade is even, so that the next one can go on from there. */
    fun darkness(now: Long): Float = if (move.ms <= 0) move.black else from + (move.black - from) * ((now - since).toFloat() / move.ms).coerceIn(0f, 1f)

    /** A film is waited for. */
    fun asked(now: Long): Move? = if (stage == Stage.DARK) null else {
        val left = ((1 - darkness(now)) * DARKEN_MS).toLong(); begin(Stage.DARK, now, 1f, left, 1f, left)
    }
    /** What lies below is about to change its shape: what is left of the way to black takes [ms] at most. */
    fun hurry(now: Long, ms: Long): Move? = if (stage != Stage.DARK || full || since + move.ms - now <= ms) null else begin(Stage.DARK, now, 1f, ms, 1f, ms)
    /** The first picture is there, or the sound of a film without one. It never waits for the black. */
    fun picture(now: Long): Move? = if (stage != Stage.DARK) null else {
        begin(Stage.REVEALING, now, 0f, (darkness(now) * REVEAL_MS).toLong().coerceAtLeast(LEAVE_MS), 0f, SIGN_MS)
    }
    /** No film is waited for, and none is there: it was stopped or failed, the viewer went back or to another page. */
    fun over(now: Long): Move? = if (stage == Stage.CLEAR || stage == Stage.GAVE_UP) null else begin(Stage.GAVE_UP, now, 0f, LEAVE_MS, 0f, SIGN_MS)
    /** A page comes out of the dark another one left behind. One that left none changes nothing: what may still be fading here goes on. */
    fun leftAt(darkness: Float, now: Long): Move? { if (darkness <= 0) return null; cut(); move = Move(darkness, 0, 0f, 0); return begin(Stage.GAVE_UP, now, 0f, LEAVE_MS, 0f, 0) }
    /** Nobody sees it: the app is in the background. */
    fun cut(): Move? = if (stage == Stage.CLEAR) null else { stage = Stage.CLEAR; full = false; move = GONE; GONE }

    /** The fade has come to its end. */
    fun arrived() { if (stage == Stage.DARK) full = true else cut() }
    /** The guard: a fade whose end was not told in time is over. */
    fun due(now: Long): Move? {
        if (stage == Stage.CLEAR || full || now - since < move.ms + GUARD_MS) return null
        val end = move.copy(ms = 0, signMs = 0); arrived(); if (stage == Stage.DARK) move = end; return end
    }

    private fun begin(next: Stage, now: Long, black: Float, ms: Long, sign: Float, signMs: Long): Move {
        val still = !moves(); from = darkness(now); since = now; stage = next; full = false
        val made = Move(black, if (still) 0 else ms, sign, if (still) 0 else signMs); move = made
        if (made.ms <= 0) arrived()
        return made
    }

    companion object {
        const val DARKEN_MS = 350L; const val REVEAL_MS = 400L; const val SIGN_MS = 150L; const val LEAVE_MS = 200L
        /** So long after its time a fade is taken for one that stopped halfway. */
        const val GUARD_MS = 600L
        private val GONE = Move(0f, 0, 0f, 0)
    }
}

/** How fast the film comes, as the viewer reads it: known after the first second, another number once a second, and never "0.0". */
class LoadSpeed {
    private class Heard(val bytes: Double, val at: Long)
    @Volatile private var last: Heard? = null
    private var since = 0L; private var changedAt = 0L; private var knownAt = 0L
    private var text: String? = null
    /** Another film is loaded. */
    fun begin(now: Long) { since = now; changedAt = 0; knownAt = 0; text = null; last = null }
    /** mpv's word, on a thread of its own: so many bytes came within the last second. Nothing more is heard of a line that is dead. */
    fun heard(bytes: Double?, now: Long) { last = bytes?.let { Heard(it, now) } }
    fun look(now: Long): String? {
        if (now - since < SECOND_MS) return null
        val bytes = last?.takeIf { now - it.at < 2 * SECOND_MS }?.bytes ?: 0.0
        // For a moment nothing comes: the last number stays; a longer stop has no speed. At first mpv has only read the
        // head of the file and waits for the player: so little is believed when it stays like that.
        if (bytes < 1024 || text == null && bytes < LITTLE && now - since < 3 * SECOND_MS) { if (now - knownAt > 2 * SECOND_MS) text = null; return text }
        knownAt = now
        if (text == null || now - changedAt >= SECOND_MS) { changedAt = now; text = words(bytes) }
        return text
    }
    private fun words(bytes: Double) = if (bytes < LITTLE) "${(bytes / 1024).toInt()} KB/s" else "%.1f MB/s".format(Locale.ROOT, bytes / 1024 / 1024)
    private companion object { const val SECOND_MS = 1000L; const val LITTLE = 100 * 1024.0 }
}
