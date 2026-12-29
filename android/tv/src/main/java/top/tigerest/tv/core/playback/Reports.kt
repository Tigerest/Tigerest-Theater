package top.tigerest.tv.core.playback

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.tigerest.tv.core.PlaybackEvent

/** A playback at one moment, as the server is told of it. */
data class Moment(val position: Double, val paused: Boolean = false, val rate: Double = 1.0, /** The server's number of the sound track. */ val audio: Int? = null, /** -1: none. */ val subtitle: Int? = null)

/**
 * What the server hears of one playback: that it began (once the file is open: before that the place is 0, and the
 * server would take that for the place left at), every ten seconds and at every change where it stands, and that it is
 * over. One request at a time and in this order, so that no late report follows the end; [scope] outlives the page.
 * All calls come from the scope's own thread.
 */
class Reports(private val scope: CoroutineScope, private val now: () -> Long, private val send: suspend (PlaybackEvent, Moment) -> Unit) {
    private class Entry(val event: PlaybackEvent, val moment: Moment, val done: () -> Unit = {})
    private val waiting = ArrayDeque<Entry>()
    private var worker: Job? = null; private var underway: Job? = null
    private var last = 0L
    var open = false; private set
    private var ended = false
    /** The last report did not arrive. */
    var failing = false; private set
    var onChange: () -> Unit = {}

    fun begin(moment: Moment) { if (open || ended) return; open = true; last = now(); add(Entry(PlaybackEvent.START, moment)) }
    /** Called several times a second. */
    fun tick(moment: Moment) { if (now() - last >= INTERVAL_MS) changed(moment) }
    /** Paused, played, jumped, another speed or track. */
    fun changed(moment: Moment) {
        if (!open) return
        last = now()
        // Only where it stands now matters, not the places of a moment ago that did not get away.
        if (waiting.lastOrNull()?.event == PlaybackEvent.PROGRESS) waiting.removeLast()
        add(Entry(PlaybackEvent.PROGRESS, moment))
    }
    /** The end, once; [done] when the server has it. A playback that never began ends without a word. */
    fun end(moment: Moment, done: () -> Unit = {}) {
        if (!open) { ended = true; return }
        open = false; ended = true
        waiting.removeAll { it.event == PlaybackEvent.PROGRESS }
        add(Entry(PlaybackEvent.STOP, moment, done))
        // A server that does not answer must not keep the end waiting for as long as a request may take.
        underway?.let { slow -> scope.launch { delay(PATIENCE_MS); slow.cancel() } }
    }

    private fun add(entry: Entry) {
        waiting.addLast(entry)
        if (worker?.isActive == true) return
        worker = scope.launch { while (waiting.isNotEmpty()) deliver(waiting.removeFirst()) }
    }
    private suspend fun deliver(entry: Entry) {
        // The place left at is worth another try, the others are followed by newer ones.
        val tries = if (entry.event == PlaybackEvent.STOP) listOf(0L, 2000L, 6000L) else listOf(0L)
        for (pause in tries) {
            if (pause > 0) delay(pause)
            var arrived = false
            val request = scope.launch { try { send(entry.event, entry.moment); arrived = true } catch (error: CancellationException) { throw error } catch (_: Exception) {} }
            if (entry.event != PlaybackEvent.STOP) underway = request
            request.join(); underway = null
            if (failing == arrived) { failing = !arrived; onChange() }
            if (arrived) { entry.done(); return }
        }
    }
    companion object { const val INTERVAL_MS = 10_000L; const val PATIENCE_MS = 3000L }
}
