package top.tigerest.tv.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.theater.Repeats
import top.tigerest.theater.Schedule
import top.tigerest.theater.ServerCheck
import top.tigerest.theater.trustingNoSilence
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** A server that is gone without closing its connections, as after a change of address or a cut line, and is there again for new ones. */
class SilentServerTest {
    /** Connections made before [silent] was set get no answer any more, and never hear why. */
    private class Server : AutoCloseable {
        private val socket = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1")); private val guests = CopyOnWriteArrayList<Socket>()
        val address = "http://127.0.0.1:${socket.localPort}/"; val paths = CopyOnWriteArrayList<String>(); val connections get() = guests.size
        @Volatile private var deafTo = 0; @Volatile var away = false
        fun fallSilent() { deafTo = guests.size }
        init { thread(isDaemon = true) { while (!socket.isClosed) { val guest = try { socket.accept() } catch (_: Exception) { break }; guests += guest; val number = guests.size; thread(isDaemon = true) { runCatching { serve(guest, number) } } } } }
        private fun serve(guest: Socket, number: Int) = guest.use {
            val input = it.getInputStream().bufferedReader()
            while (true) {
                val line = input.readLine() ?: break; var length = 0
                while (true) { val header = input.readLine().orEmpty(); if (header.isEmpty()) break; if (header.startsWith("Content-Length:", true)) length = header.substringAfter(':').trim().toInt() }
                repeat(length) { input.read() }; paths += line.substringBefore(" HTTP")
                if (away || number <= deafTo) { Thread.sleep(60_000); break }
                val body = if ("Info/Public" in line) """{"Id":"s1","ServerName":"测试影院","Version":"4.9.1"}""" else """{"Items":[{"Id":"1","Name":"电影"}],"TotalRecordCount":1}"""
                it.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ${body.toByteArray().size}\r\n\r\n$body".toByteArray())
            }
        }
        override fun close() { socket.close(); guests.forEach { runCatching { it.close() } } }
    }
    private val server = Server()
    @After fun end() = server.close()
    private fun client(http: OkHttpClient) = EmbyClient(Session(server.address, "u1", "token", "device"), http)
    private fun impatient(builder: OkHttpClient.Builder) = builder.readTimeout(1, TimeUnit.SECONDS).build()
    private fun failure(work: suspend () -> Unit) = runCatching { runBlocking { work() } }.exceptionOrNull() as ServerException

    @Test fun `after a request without an answer the next one makes a new connection`() = runBlocking {
        val client = client(impatient(OkHttpClient.Builder().trustingNoSilence()))
        // Three at a time leave three connections, each of them silent later on.
        coroutineScope { repeat(3) { launch(Dispatchers.IO) { client.libraries() } } }
        val before = server.connections; assertTrue(before in 1..3); assertEquals(1, client.libraries().size); assertEquals("kept and used again", before, server.connections)
        server.fallSilent(); val error = failure { client.libraries() }; assertTrue(error.unanswered); assertEquals(Repeats.NO_ANSWER, error.message)
        assertEquals("one failure is enough", 1, client.libraries().size); assertEquals(before + 1, server.connections)
    }
    @Test fun `an answer that is no good leaves the connections alone`() = runBlocking {
        val http = impatient(OkHttpClient.Builder().trustingNoSilence()); MockWebServer().use { mock ->
            mock.enqueue(MockResponse().setResponseCode(502)); mock.enqueue(MockResponse().setBody("""{"Items":[]}"""))
            val client = EmbyClient(Session(mock.url("/").toString(), "u1", "token", "device"), http); val error = failure { client.libraries() }; assertFalse(error.unanswered); assertEquals(502, error.status)
            client.libraries(); mock.takeRequest(); assertEquals("the same connection", 1, mock.takeRequest().sequenceNumber)
        }
    }
    @Test fun `the page's repeat is answered though the kept connections are silent`() = runBlocking {
        val client = client(impatient(OkHttpClient.Builder().trustingNoSilence())); client.libraries(); server.fallSilent()
        val scope = CoroutineScope(Dispatchers.Default.limitedParallelism(1)); val done = CountDownLatch(1); val said = CopyOnWriteArrayList<Repeats.Say>(); val plan = Schedule()
        lateinit var repeats: Repeats
        fun load() { scope.launch { try { client.libraries(); repeats.through(); done.countDown() } catch (error: ServerException) { repeats.failed(error.unanswered) } } }
        repeats = Repeats(scope, { plan }, { limit -> ServerCheck.answers(server.address, limit) }, ::load, { said += it }, { ServerCheck.online(server.address) })
        val began = System.nanoTime(); load(); assertTrue("found by itself", done.await(8, TimeUnit.SECONDS)); assertEquals(listOf(Repeats.Say.ASKING), said.toList())
        assertTrue("the second question was enough", System.nanoTime() - began < 3_000_000_000); assertEquals("asked without a word about the viewer", listOf("GET /Users/u1/Views?Limit=200", "GET /Users/u1/Views?Limit=200", "GET /System/Info/Public", "GET /Users/u1/Views?Limit=200"), server.paths.toList())
        scope.cancel()
    }
}
