package top.tigerest.theater

/**
 * Playback changes and explicit choices both own a new request generation. A change of the signed-in
 * account is counted apart: it only voids answers to choices made by hand (they carry the account),
 * never the automatic match of the video that is playing, which carries none.
 */
class DanmakuRequestGeneration {
    @Volatile private var token = 0L
    @Volatile private var account = 0L
    @Synchronized fun playbackChanged(): Long = ++token
    @Synchronized fun manualSelection(expected: Long): Long? = if(expected == token) ++token else null
    fun currentToken(): Long = token
    fun isCurrent(expected: Long): Boolean = expected == token
    @Synchronized fun accountChanged(): Long = ++account
    fun accountToken(): Long = account
}
