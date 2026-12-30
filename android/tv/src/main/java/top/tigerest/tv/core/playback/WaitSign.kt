package top.tigerest.tv.core.playback

import top.tigerest.theater.WaitWords
import top.tigerest.theater.WaitWords.Way.TELEVISION

/**
 * What the viewer reads while no picture is there, or none that moves: at first only that it is on its way, after some
 * seconds what it waits for, and at last what to do about it. A wait for data or for a jump that is over in a moment
 * shows nothing. The words themselves are in [WaitWords].
 */
class WaitSign {
    enum class What(/** On the way to the first picture: the black has a line of its own. */ val first: Boolean = false) {
        /** The server is asked for the file. */
        SERVER(true),
        /** The player reads the beginning of the file. */
        FILE(true),
        /** The file is open and goes to where it was left. */
        PLACE(true),
        /** Everything is there but the first picture. */
        PICTURE(true),
        JUMP, DATA, NEXT,
    }
    /** [text] is null as long as the line of the start is there. */
    data class Words(val text: String?, val note: String?)

    private var what: What? = null
    /** Since when there is something to wait for at all, and since when for this. */
    private var since = 0L; private var stepSince = 0L
    private val took = LinkedHashMap<What, Long>()
    /** How long the steps of the last opening took, for the diagnostics. */
    val steps: List<Pair<String, Long>> get() = took.map { it.key.name.lowercase() to it.value }
    /** The same with the step it is still at. */
    fun steps(now: Long) = steps + listOfNotNull(what?.takeIf { it.first }?.let { it.name.lowercase() to now - stepSince })

    /** [place]: where the film goes to, in words. [percent]: how much of the data it needs is there. [dry]: next to nothing is, so that it cannot be the decoder; asked only when it is said, for the player answers slowly while it opens the decoder. */
    fun look(now: Long, what: What?, place: String? = null, percent: Int? = null, dry: () -> Boolean = { false }): Words? {
        val before = this.what; this.what = what
        if (before != null && before.first && before != what) took[before] = (took[before] ?: 0) + now - stepSince
        if (what?.first == true && before?.first != true) took.clear()
        if (what == null) return null
        // The steps of opening a film are one wait; whatever comes before or after them is another one.
        if (before == null || what.first != before.first) since = now
        if (before != what) stepSince = now
        val waited = now - since
        if (!what.first && waited < MOMENT_MS) return null
        val note = when { now - stepSince >= LONG_MS -> long(what, dry); waited >= SOON_MS -> soon(what, place, dry); else -> null }
        val text = when (what) { What.JUMP -> WaitWords.JUMPING; What.DATA -> WaitWords.buffering(percent?.takeIf { it in 1..99 }); What.NEXT -> WaitWords.NEXT; else -> null }
        return Words(text, note)
    }
    private fun soon(what: What, place: String?, dry: () -> Boolean) = when (what) {
        What.SERVER -> TELEVISION.below(WaitWords.ASKED)
        What.FILE -> TELEVISION.below(WaitWords.SERVER)
        What.PLACE -> TELEVISION.below(WaitWords.place(place))
        What.PICTURE -> TELEVISION.below(if (dry()) WaitWords.PICTURE_DRY else WaitWords.PICTURE)
        What.JUMP -> WaitWords.JUMP
        What.DATA -> WaitWords.DATA
        What.NEXT -> null
    }
    private fun long(what: What, dry: () -> Boolean) = when (what) {
        What.SERVER -> WaitWords.longServer(TELEVISION)
        What.FILE -> WaitWords.longFile(TELEVISION)
        What.PLACE, What.JUMP -> WaitWords.LONG_PLACE
        What.PICTURE -> if (dry()) WaitWords.LONG_PICTURE_DRY else WaitWords.LONG_PICTURE
        What.DATA -> WaitWords.LONG_DATA
        What.NEXT -> null
    }
    companion object {
        const val MOMENT_MS = 400L; const val SOON_MS = 4000L; const val LONG_MS = 15_000L
        /** A film that should run and has not moved for so long waits for something, whether the player says so or not. */
        const val STILL_MS = 1500L
        /** Less than so many seconds of the film in memory is next to nothing. */
        const val DRY_SECONDS = 1.0
    }
}
