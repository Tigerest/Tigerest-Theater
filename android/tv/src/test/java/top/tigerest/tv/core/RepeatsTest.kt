package top.tigerest.tv.core

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.theater.Repeats
import top.tigerest.theater.Repeats.Say
import top.tigerest.theater.Schedule
import java.io.IOException
import java.net.ConnectException
import java.net.ProtocolException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLHandshakeException

@OptIn(ExperimentalCoroutinesApi::class)
class RepeatsTest {
    /** A page that shows one thing of a server, and the server. */
    private class Page(private val test: TestScope, private val plan: Schedule = Schedule()) {
        var there = false; var refuses = true; var network = true; var loads = 0; var gets = true
        val asked = ArrayList<Long>(); val said = ArrayList<Pair<Long, Say>>()
        private val scope = CoroutineScope(test.backgroundScope.coroutineContext + UnconfinedTestDispatcher(test.testScheduler) + Job(test.backgroundScope.coroutineContext[Job]))
        val now get() = test.testScheduler.currentTime / 1000
        val repeats = Repeats(scope, { plan }, { asked += now; if (there) true else if (refuses) false else awaitCancellation() }, { loads++; load() }, { said += now to it }, { network }, { test.testScheduler.currentTime })
        fun load() { if (!there) repeats.failed() else if (gets) repeats.through() else repeats.failed() }
        /** What stands on the page. */
        val words get() = said.last().second
    }
    private fun TestScope.pass(seconds: Int) { advanceTimeBy(seconds * 1000L); runCurrent() }

    @Test fun `a server that comes back is found without a key`() = runTest {
        val page = Page(this); page.load(); assertEquals(Say.ASKING, page.words); assertEquals(listOf(0L), page.asked)
        pass(3); assertEquals("a second time after three seconds", listOf(0L, 3L), page.asked); assertEquals(Say.AWAY, page.words)
        pass(14); assertEquals(2, page.asked.size); assertEquals(0, page.loads)
        page.there = true; pass(1); assertEquals(listOf(0L, 3L, 18L), page.asked); assertEquals("loaded once", 1, page.loads); assertFalse(page.repeats.needed)
        pass(3600); assertEquals("and never again", 1, page.loads); assertEquals(3, page.asked.size)
    }
    @Test fun `a server that comes back within three seconds is found in the same round`() = runTest {
        val page = Page(this); page.load(); pass(1); page.there = true; pass(2); assertEquals(1, page.loads); assertEquals(listOf(Say.ASKING), page.said.map { it.second })
    }
    @Test fun `a round ends after ten seconds though nobody says anything`() = runTest {
        val page = Page(this); page.refuses = false; page.load(); pass(9); assertEquals(listOf(0L, 3L), page.asked); assertEquals(Say.ASKING, page.words)
        pass(1); assertEquals(10L to Say.AWAY, page.said.last()); pass(15); assertEquals(25L, page.asked.last())
    }
    @Test fun `half a day away is few questions`() = runTest {
        val page = Page(this); page.load(); pass(12 * 3600); assertEquals(0, page.loads); assertTrue("${page.asked.size}", page.asked.size in 280..310)
        assertEquals(listOf(0L, 18L, 36L, 54L, 87L), page.asked.filterIndexed { at, _ -> at % 2 == 0 }.take(5))
    }
    @Test fun `nothing is asked while nobody looks`() = runTest {
        val page = Page(this); page.load(); pass(1); page.repeats.watch(false); pass(3600); assertEquals(listOf(0L), page.asked)
        // Back at the page it is asked at once.
        page.there = true; page.repeats.watch(true); assertEquals(1, page.loads); assertEquals(listOf(0L, 3601L), page.asked)
        // A question that fails under another page is asked again when the page is seen.
        page.there = false; page.repeats.watch(false); page.load(); assertEquals(Say.AWAY, page.words); pass(600); assertEquals(2, page.asked.size); page.there = true; page.repeats.watch(true); assertEquals(2, page.loads)
        // A page that has what it wants asks nothing when it is seen again.
        page.repeats.watch(false); page.repeats.watch(true); pass(600); assertEquals(2, page.loads); assertEquals(3, page.asked.size)
    }
    @Test fun `coming and going in a hurry asks no more often`() = runTest {
        val page = Page(this); page.load(); pass(4); val asked = page.asked.size
        repeat(5) { page.repeats.watch(false); pass(1); page.repeats.watch(true); pass(1) }; assertEquals(asked, page.asked.size); assertEquals(Say.AWAY, page.words)
        pass(4); assertEquals(asked + 1, page.asked.size)
    }
    @Test fun `the viewer turns to something else`() = runTest {
        val page = Page(this); page.load(); pass(5); assertTrue(page.repeats.stop()); assertFalse(page.repeats.stop()); page.there = true; pass(3600); assertEquals(2, page.asked.size); assertEquals(0, page.loads)
    }
    @Test fun `a press on 重试 begins at once and the waits start anew`() = runTest {
        val page = Page(this); page.load(); pass(300); val asked = page.asked.size
        // The page asks itself; what follows its failure does not wait.
        page.repeats.viewer(); pass(1); assertEquals(asked, page.asked.size); page.load(); assertEquals(asked + 1, page.asked.size); assertEquals(Say.ASKING, page.words)
        pass(3); pass(14); assertEquals(asked + 2, page.asked.size); pass(1); assertEquals("15 seconds again", asked + 3, page.asked.size)
    }
    @Test fun `an answer ends the repeats, whatever it says`() = runTest {
        val page = Page(this); page.load(); pass(5); page.repeats.failed(unanswered = false); page.there = true; pass(3600); assertEquals(2, page.asked.size); assertEquals(0, page.loads)
    }
    @Test fun `a server that answers while its page never comes is looked at once a minute, then less often`() = runTest {
        val page = Page(this); page.there = true; page.gets = false; page.repeats.failed()
        assertEquals(1, page.loads); assertEquals(Say.AWAY, page.words); pass(59); assertEquals(1, page.loads); pass(1); assertEquals(2, page.loads)
        pass(3600); assertTrue("${page.loads}", page.loads in 15..20)
    }
    @Test fun `without a network nothing is asked, and it is seen when there is one`() = runTest {
        val page = Page(this); page.network = false; page.load(); assertEquals(listOf(0L to Say.OFFLINE), page.said); pass(7200); assertEquals(0, page.asked.size)
        page.network = true; page.there = true; pass(15); assertEquals(1, page.loads); assertEquals(1, page.asked.size)
    }
    @Test fun `pages of one server share the waits`() = runTest {
        val plan = Schedule(); val first = Page(this, plan); val second = Page(this, plan); first.load(); pass(3); first.repeats.watch(false)
        second.load(); assertEquals("one was just asked for", Say.AWAY, second.words); assertEquals(0, second.asked.size); pass(15); assertEquals(1, second.asked.size); assertEquals(2, first.asked.size)
    }
    @Test fun `the first question of a round may have been the page's own`() = runTest {
        val page = Page(this); page.refuses = false; page.repeats.failed(asked = true); assertEquals(listOf(0L), page.asked); pass(6); assertEquals(Say.ASKING, page.words); pass(1); assertEquals(Say.AWAY, page.words); assertEquals(1, page.asked.size)
    }
    @Test fun `what counts as no answer`() {
        for (silence in listOf(ConnectException(), SocketTimeoutException(), UnknownHostException(), IOException("unexpected end of stream"))) assertTrue("$silence", Repeats.unanswered(silence))
        for (other in listOf(null, SSLHandshakeException("certificate"), ProtocolException("Unexpected status line"), IllegalStateException())) assertFalse("$other", Repeats.unanswered(other))
        assertTrue(Repeats.unanswered(IllegalArgumentException("x", ConnectException()))); assertTrue("hung up while it was being secured", Repeats.unanswered(IllegalArgumentException(SSLHandshakeException("x").apply { initCause(java.io.EOFException()) })))
        assertFalse(Repeats.unanswered(SSLHandshakeException("x").apply { initCause(java.security.cert.CertificateException()) }))
        assertTrue(ServerException("x", cause = ConnectException()).unanswered); assertFalse(ServerException("x", 502).unanswered)
    }
    @Test fun `the words`() {
        assertEquals(listOf("服务器没有回应，正在再试…", "连不上服务器。可能没有开机，或者网络断了。会自动再试。", "没有连上网络，连上以后会自动再试。"), Say.entries.map { it.text })
    }
}
