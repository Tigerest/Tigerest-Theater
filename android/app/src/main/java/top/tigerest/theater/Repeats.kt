package top.tigerest.theater

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Call
import okhttp3.ConnectionPool
import okhttp3.EventListener
import okhttp3.OkHttpClient
import java.io.EOFException
import java.io.IOException
import java.io.InterruptedIOException
import java.net.ProtocolException
import java.net.SocketException
import java.net.UnknownServiceException
import javax.net.ssl.SSLException

/**
 * When a server that did not answer may be asked again: ever less often while it stays away. One for each server, used by
 * every page that notices. The rules are shared with the desktop; the times and the cases are in
 * tests/fixtures/address_cases.json ("limits", "schedules"). Every time here is in milliseconds.
 */
class Schedule {
    /** [VIEWER]: 重试, or another server chosen. [NETWORK]: another network, or the viewer is back at the app. [FAILURE]: a question got no answer. [TIMER]: the wait is over. */
    enum class Cause { VIEWER, NETWORK, FAILURE, TIMER }
    enum class May { START, JOIN, WAIT }
    enum class End { SILENT, OFFLINE, SERVER_THERE }
    private var fails = 0; private var began: Long? = null; private var running = false; private var last: End? = null
    /** From when on it may be asked again. */
    var next = 0L; private set

    /** [watched]: somebody is looking at the words that the server does not answer. */
    fun start(cause: Cause, now: Long, watched: Boolean = true): May {
        if (running) return May.JOIN
        if (cause == Cause.VIEWER || cause == Cause.NETWORK && began.let { it == null || now - it >= WAITS[0] }) { fails = 0; next = now }
        else if (now < next || cause == Cause.TIMER && !watched) return May.WAIT
        running = true; began = now
        return May.START
    }
    fun end(how: End, now: Long) {
        running = false; last = how
        val wait = WAITS[minOf(fails, WAITS.lastIndex)]
        next = now + if (how == End.SERVER_THERE) maxOf(wait, SERVER_THERE_MS) else wait
        if (how != End.OFFLINE) fails++
    }
    /** What was wanted of the server has come. */
    fun through(now: Long) { fails = 0; if (last != End.SERVER_THERE) next = minOf(next, now) }

    companion object {
        val WAITS = longArrayOf(15, 15, 15, 30, 30, 60, 60, 120, 300).map { it * 1000 }
        /** The server speaks and yet its page fails: that is not tried again sooner. */
        const val SERVER_THERE_MS = 60_000L
        /** After so long without an answer a server is asked a second time: what a router keeps past its time is gone by then. */
        const val ASK_AGAIN_MS = 3000L
        const val ROUND_MS = 10_000L
        const val CONNECT_MS = 2500L
    }
}

/**
 * Asks a server again by itself while a page says that it does not answer. A round is two short questions, at once and
 * after three seconds; [load] is called when one of them is answered, once, and never for a page that is there. Only
 * questions are repeated, and nothing is asked while nobody looks. Everything here runs on the main thread, that of [scope].
 */
class Repeats(
    private val scope: CoroutineScope, private val plan: () -> Schedule,
    /** Whether the server says anything at all within so many milliseconds, be it an error. */ private val answers: suspend (Long) -> Boolean,
    /** Asks for what failed once more, and tells here how that went. */ private val load: () -> Unit,
    /** Puts words on the page, whose 重试 stays. */ private val tell: (Say) -> Unit,
    private val online: suspend () -> Boolean = { true }, private val now: () -> Long = { System.nanoTime() / 1_000_000 }, private val log: (String) -> Unit = {},
) {
    enum class Say(val text: String) {
        ASKING("服务器没有回应，正在再试…"), AWAY("$NO_ANSWER$BY_ITSELF"), OFFLINE("没有连上网络，连上以后$BY_ITSELF")
    }
    private var watched = true; private var byHand = false
    private var job: Job? = null
    /** The round this page has begun, so that it ends it whatever happens. */
    private var round: Any? = null
    /** The page shows that the server does not answer. */
    var needed = false; private set

    /** What the page wanted did not come. [unanswered]: the server said nothing; any other answer ends the repeats. [asked]: the round's first question was that one. */
    fun failed(unanswered: Boolean = true, asked: Boolean = false) {
        if (!unanswered) return through()
        needed = true
        val cause = if (byHand) Schedule.Cause.VIEWER else Schedule.Cause.FAILURE; byHand = false
        if (!watched) tell(Say.AWAY) else if (job == null) begin(cause, asked)
    }
    /** What the page wanted is there, or the server said why not. */
    fun through() { quit(); needed = false; byHand = false; plan().through(now()) }
    /** The viewer presses 重试 or asks for something else here: the page asks at once, and the waits begin anew. */
    fun viewer() { quit(); needed = false; byHand = true }
    /** The viewer has turned to something else. True when there was something to stop. */
    fun stop(): Boolean { quit(); return needed.also { needed = false } }
    /** The page can be seen, or not: covered by another one, or the app is in the background. */
    fun watch(on: Boolean) {
        if (on == watched) return
        watched = on
        if (!on) quit() else if (needed) begin(Schedule.Cause.NETWORK)
    }

    private fun quit() { job?.cancel(); job = null; if (round != null) end(Schedule.End.SILENT) }
    private fun end(how: Schedule.End) { round = null; plan().end(how, now()) }
    private fun begin(first: Schedule.Cause, asked: Boolean = false) {
        val made = scope.launch(start = CoroutineStart.LAZY) {
            var cause = first; var known = asked
            while (true) {
                when (plan().start(cause, now())) {
                    Schedule.May.START -> when (ask(known)) {
                        Schedule.End.SERVER_THERE -> { log("Server address: the server answers, asked for once more"); job = null; load(); return@launch }
                        Schedule.End.SILENT -> { log("Server address: no answer, next try in ${(plan().next - now()) / 1000} s"); tell(Say.AWAY) }
                        // Looks for a network until there is one, without a question; then it is as after a change of network.
                        Schedule.End.OFFLINE -> { tell(Say.OFFLINE); delay(Schedule.WAITS[0]); cause = Schedule.Cause.NETWORK; known = false; continue }
                    }
                    // Another page is at it, and about to leave.
                    Schedule.May.JOIN -> { delay(1000); continue }
                    Schedule.May.WAIT -> tell(Say.AWAY)
                }
                delay(maxOf(0, plan().next - now())); cause = Schedule.Cause.TIMER; known = false
            }
        }
        // Taken down before it runs: the answer may be there at once.
        job = made; made.start()
    }
    private suspend fun ask(known: Boolean): Schedule.End {
        val mine = Any(); round = mine; var how = Schedule.End.SILENT
        try {
            if (!online()) how = Schedule.End.OFFLINE
            else {
                tell(Say.ASKING); val began = now() - if (known) Schedule.ASK_AGAIN_MS else 0
                // Looking the name up can take longer than a question may, and cannot be broken off.
                suspend fun question(limit: Long) = withTimeoutOrNull(limit) { answers(limit) } == true
                var there = !known && question(Schedule.ASK_AGAIN_MS)
                if (!there) { delay(maxOf(0, began + Schedule.ASK_AGAIN_MS - now())); there = question(maxOf(1, began + Schedule.ROUND_MS - now())) }
                if (there) how = Schedule.End.SERVER_THERE
            }
        } finally { if (round === mine) end(how) }
        return how
    }

    companion object {
        const val NO_ANSWER = "连不上服务器。可能没有开机，或者网络断了。"
        const val BY_ITSELF = "会自动再试。"
        /**
         * Nobody answered, or the connection broke: also while it was being secured, as with a tunnel whose server is away.
         * Not so with a certificate, which the viewer has to decide about, and not when somebody speaks another language than
         * HTTP. [error] may be the network's own or have it as its cause.
         */
        fun unanswered(error: Throwable?): Boolean {
            val chain = generateSequence(error) { it.cause }.take(8).toList()
            return when (chain.firstOrNull { it is IOException }) {
                null, is ProtocolException, is UnknownServiceException -> false
                is SSLException -> chain.any { it is EOFException || it is SocketException }
                else -> true
            }
        }
    }
}

/**
 * After a request without an answer nothing that was kept open is used again: the next one makes a new connection, to where
 * the server is by then. A connection that has fallen silent looks as good as any, and every question over it waits in vain.
 */
fun OkHttpClient.Builder.trustingNoSilence(): OkHttpClient.Builder {
    val pool = ConnectionPool()
    return connectionPool(pool).eventListener(object : EventListener() {
        // A call that ran out of its time is cancelled as well, but its error says so.
        override fun callFailed(call: Call, ioe: IOException) { if (Repeats.unanswered(ioe) && (!call.isCanceled() || ioe is InterruptedIOException)) pool.evictAll() }
    })
}
