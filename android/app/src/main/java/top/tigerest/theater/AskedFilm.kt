package top.tigerest.theater

/**
 * A film that was asked for and is not here yet. The page tells of it when 播放 is pressed (expectPlayback), asks the
 * server about it and then loads it: for all that time the phone waits in the dark ([BlackStart]). Whoever goes back
 * meanwhile has given the film up, and it is not to open when the server answers at last.
 */
class AskedFilm {
    private var until = 0L
    private var declinedAt = NEVER
    /** The page has begun a session for the film: what it asks for now is no new film, but the word of the player that is about to load it. */
    private var session = false
    /** It takes the place of the film that still runs. */
    var replaces = false; private set
    /** It is the episode after the one that was there. */
    var follows = false; private set
    /** The page has asked for it, and only the server's answer is missing. */
    private var asking = false

    fun waiting(now: Long) = now < until
    private fun declined(now: Long) = declinedAt != NEVER && now - declinedAt < LIMIT_MS

    /** The viewer went back, and the page may still be on its way with the film. */
    fun givenUp(now: Long) = declined(now)

    fun sessionBegins() { session = true }
    fun sessionEnds() { session = false }
    /** The page's word that a film comes. */
    fun asked(now: Long, follows: Boolean = false) { if (session && declined(now)) return; this.follows = follows || waiting(now) && this.follows; declinedAt = NEVER; until = now + LIMIT_MS; asking = true }
    /** True once when the server has not answered in all that time: the film is given up as if the viewer had gone back. */
    fun unanswered(now: Long): Boolean { if (!asking || now < until) return false; asking = false; until = 0; declinedAt = now; replaces = false; return true }
    /** An episode of the queue: the page asks for it once the last one has stopped. [replaces]: the viewer chose it in mid-film. [follows]: it is the one after that. */
    fun next(now: Long, ms: Long, replaces: Boolean = false, follows: Boolean = true) { declinedAt = NEVER; until = now + ms; this.replaces = replaces; this.follows = follows; asking = false }
    /** The last film has stopped. What was asked for beside it and never came is over with it. */
    fun stopped(now: Long) { replaces = false; if (!waiting(now)) asking = false }
    /** It does not come: an error, or the page itself called it off. */
    fun cancelled() { until = 0; declinedAt = NEVER; replaces = false; asking = false }
    /** The page is opened anew or is gone, and with it whatever it had asked for and the session it was in. */
    fun pageLost() { cancelled(); session = false }
    /** The viewer went back. True when there was something to give up. */
    fun decline(now: Long): Boolean { if (!waiting(now)) return false; until = 0; declinedAt = now; replaces = false; asking = false; return true }
    /** It is loaded. False: nobody waits for it any more. */
    fun loaded(now: Long): Boolean { val wanted = !declined(now); cancelled(); return wanted }

    companion object {
        /** A server that has not answered by then does not answer. The same on every client. */
        const val LIMIT_MS = 75_000L
        /** After the end of an episode, until the page asks for the next one. */
        const val NEXT_MS = 1000L
        /** After a choice in the list of episodes, until the page has stopped this one and asks for that. */
        const val CHOSEN_MS = 4000L
        private const val NEVER = Long.MIN_VALUE
    }
}

/** What the phone says below the opening line when a start takes long: what is waited for, and the way out. */
class StartWords {
    enum class Step {
        /** The server is asked for the film. */
        SERVER,
        /** The player reads the beginning of the file. */
        FILE,
        /** The file is open. */
        PICTURE;
        /** [dry]: next to nothing of the film is here, so that it cannot be the decoder. */
        fun soon(dry: Boolean = false) = PHONE.below(when (this) { SERVER -> WaitWords.ASKED; FILE -> WaitWords.SERVER; PICTURE -> if (dry) WaitWords.PICTURE_DRY else WaitWords.PICTURE })
        fun long(dry: Boolean = false) = when (this) { SERVER -> WaitWords.longServer(PHONE); FILE -> WaitWords.longFile(PHONE); PICTURE -> if (dry) WaitWords.LONG_PICTURE_DRY else WaitWords.LONG_PICTURE }
    }
    private var step: Step? = null
    private var since = 0L; private var stepSince = 0L
    /** Null while it is too early to say anything, and for a film that is not waited for. [dry] is asked only when it is said: the player answers slowly while it opens the decoder. */
    fun note(now: Long, step: Step?, dry: () -> Boolean = { false }): String? {
        if (this.step == null) since = now
        if (this.step != step) { this.step = step; stepSince = now }
        if (step == null || now - since < SOON_MS) return null
        val empty = step == Step.PICTURE && dry()
        return if (now - stepSince >= LONG_MS) step.long(empty) else step.soon(empty)
    }
    companion object { const val SOON_MS = 4000L; const val LONG_MS = 15_000L; private val PHONE = WaitWords.Way.PHONE }
}
