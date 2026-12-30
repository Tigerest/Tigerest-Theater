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

    fun waiting(now: Long) = now < until
    private fun declined(now: Long) = declinedAt != NEVER && now - declinedAt < LIMIT_MS

    /** The viewer went back, and the page may still be on its way with the film. */
    fun givenUp(now: Long) = declined(now)

    fun sessionBegins() { session = true }
    fun sessionEnds() { session = false }
    /** The page's word that a film comes. */
    fun asked(now: Long) { if (session && declined(now)) return; declinedAt = NEVER; until = now + LIMIT_MS }
    /** The next episode of the queue: the page asks for it once the last one has stopped. [replaces]: the viewer chose it in mid-film. */
    fun next(now: Long, ms: Long, replaces: Boolean = false) { declinedAt = NEVER; until = now + ms; this.replaces = replaces }
    /** The last film has stopped. */
    fun stopped() { replaces = false }
    /** It does not come: an error, or the page itself called it off. */
    fun cancelled() { until = 0; declinedAt = NEVER; replaces = false }
    /** The page is opened anew or is gone, and with it whatever it had asked for and the session it was in. */
    fun pageLost() { cancelled(); session = false }
    /** The viewer went back. True when there was something to give up. */
    fun decline(now: Long): Boolean { if (!waiting(now)) return false; until = 0; declinedAt = now; replaces = false; return true }
    /** It is loaded. False: nobody waits for it any more. */
    fun loaded(now: Long): Boolean { val wanted = !declined(now); cancelled(); return wanted }

    companion object {
        /** A page that has said nothing more by then has lost the film. */
        const val LIMIT_MS = 45_000L
        /** After the end of an episode, until the page asks for the next one. */
        const val NEXT_MS = 1000L
        /** After a choice in the list of episodes, until the page has stopped this one and asks for that. */
        const val CHOSEN_MS = 4000L
        private const val NEVER = Long.MIN_VALUE
    }
}

/** What the phone says below the dots when a start takes long: what is waited for, and the way out. */
class StartWords {
    enum class Step(val soon: String, val long: String) {
        /** The server is asked for the film. */
        SERVER("正在等服务器回应，不想等可以返回", "服务器很久没有回应。可以再等等，或者返回后重试"),
        /** The player reads the beginning of the file. */
        FILE("正在等服务器送来影片的开头，不想等可以返回", "影片的数据来得很慢，请检查网络和服务器。可以再等等，或者返回"),
        /** The file is open. */
        PICTURE("影片已经打开，正在等第一个画面，不想等可以返回", "第一个画面还没有出来，可能是数据来得慢，也可能是这台设备解码这个视频很吃力"),
    }
    private var step: Step? = null
    private var since = 0L; private var stepSince = 0L
    /** Null while it is too early to say anything, and for a film that is not waited for. */
    fun note(now: Long, step: Step?): String? {
        if (this.step == null) since = now
        if (this.step != step) { this.step = step; stepSince = now }
        return if (step == null || now - since < SOON_MS) null else if (now - stepSince >= LONG_MS) step.long else step.soon
    }
    companion object { const val SOON_MS = 4000L; const val LONG_MS = 15_000L }
}
