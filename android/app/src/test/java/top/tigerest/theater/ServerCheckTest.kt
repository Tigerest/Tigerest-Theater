package top.tigerest.theater

import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.Assert.*
import org.junit.Test
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class ServerCheckTest {
    private fun <T> serve(vararg responses: MockResponse,use: (MockWebServer,String) -> T): T = MockWebServer().use { server ->
        responses.forEach(server::enqueue); server.start(); use(server,server.url("/emby/").toString())
    }
    private fun refused(address: String) = assertThrows(IllegalArgumentException::class.java) { ServerCheck.address(address) }.message.orEmpty()

    @Test fun aServerThatSaysWhoItIsIsOpenedAtTheAddressGiven() = serve(MockResponse().setBody("""{"Id":"a","ServerName":"Home"}""")) { server,address ->
        assertEquals(address,ServerCheck.address(address.removeSuffix("/")+"/web/index.html"))
        assertEquals("/emby/System/Info/Public",server.takeRequest().path)
    }
    @Test fun everyRefusalIsAChineseSentence() {
        for((code,text) in listOf(401 to "服务器不允许访问（401）",403 to "服务器不允许访问（403）",404 to "这个地址上没有 Emby 或 Jellyfin 服务器（404）",502 to "服务器暂时出错（502）",418 to "服务器的回应不对（418）"))
            serve(MockResponse().setResponseCode(code)) { _,address -> assertEquals(text,refused(address)) }
        for(body in listOf("<html>","","{}","[]")) serve(MockResponse().setBody(body)) { _,address -> assertEquals("这个地址上没有 Emby 或 Jellyfin 服务器",refused(address)) }
        val closed = serve { _,address -> address }
        assertEquals("无法连接 Emby 或 Jellyfin 服务器",refused(closed))
    }
    @Test fun aHostThatSendsHttpToHttpsIsAskedThere() {
        // The second one only looks at how it is spoken to: 22 is the start of a secure connection.
        ServerSocket(0,1,InetAddress.getByName("localhost")).use { second ->
            val first = CompletableFuture.supplyAsync { second.accept().use { it.getInputStream().read() } }
            serve { server,address ->
                server.enqueue(MockResponse().setResponseCode(301).setHeader("Location","https://${server.hostName}:${second.localPort}/emby/System/Info/Public"))
                assertTrue(refused(address).isNotEmpty()); assertEquals(1,server.requestCount)
            }
            assertEquals(22,first.get(5,TimeUnit.SECONDS))
        }
        val asked = "http://media.example/emby/System/Info/Public".toHttpUrl()
        assertEquals("https://media.example/emby/",ServerCheck.secured(asked,"https://media.example/emby/System/Info/Public?x=1"))
        assertEquals("https://media.example:8920/",ServerCheck.secured(asked,"https://media.example:8920/system/info/public"))
        for(other in listOf(null,"https://other.example/emby/System/Info/Public","http://media.example/System/Info/Public","https://media.example/login","ftp://media.example/")) assertNull(other,ServerCheck.secured(asked,other))
        assertNull("never back to http",ServerCheck.secured("https://media.example/System/Info/Public".toHttpUrl(),"http://media.example/System/Info/Public"))
    }
    @Test fun otherRedirectsAreNotFollowed() = serve(MockResponse().setResponseCode(302).setHeader("Location","/login")) { server,address ->
        assertEquals("这个地址会转到别处，请填写服务器自己的地址",refused(address)); assertEquals(1,server.requestCount)
        // Where the server is behind the front page of the https host is not known, only how its address begins.
        server.enqueue(MockResponse().setResponseCode(301).setHeader("Location","https://${server.hostName}/"))
        assertEquals("这个服务器要用 https:// 开头的地址",refused(address)); assertEquals(2,server.requestCount)
    }
    @Test fun onlyAnAddressWhereNobodyAnswersIsOutOfReach() {
        val closed = serve { _,address -> address }
        assertFalse(ServerCheck.reaches(closed,2000)); assertFalse(ServerCheck.reaches(closed.replace("http:","https:"),2000))
        val began = System.nanoTime()
        serve(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE)) { _,address -> assertTrue("a slow server is there",ServerCheck.reaches(address,2000)) }
        assertTrue("and is not waited for",System.nanoTime()-began < 5_000_000_000)
        serve(MockResponse().setResponseCode(500)) { _,address -> assertTrue(ServerCheck.reaches(address,2000)); assertTrue(ServerCheck.reaches(address.replace("http:","https:"),2000)) }
    }
    @Test fun askedAgainOnlyWhereNobodyAnswered() {
        fun problem(work: () -> Unit) = assertThrows(IllegalArgumentException::class.java) { work() }
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)); server.enqueue(MockResponse().setBody("{\"Id\":\"a\"}")); server.start()
            val address = "http://127.0.0.1:${server.port}/"; val began = System.nanoTime()
            assertEquals(address,ServerCheck.find(address)); assertEquals(2,server.requestCount); assertTrue("three seconds after the first",System.nanoTime()-began in 2_900_000_000..5_000_000_000)
        }
        serve(MockResponse().setResponseCode(502),MockResponse().setBody("{\"Id\":\"a\"}")) { server,address -> assertFalse(Repeats.unanswered(problem { ServerCheck.find(address) })); assertEquals(1,server.requestCount) }
        MockWebServer().use { server ->
            repeat(2) { server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)) }; server.start()
            assertTrue(Repeats.unanswered(problem { ServerCheck.find("http://127.0.0.1:${server.port}/") { false } })); assertEquals("nobody waits any more",1,server.requestCount)
        }
    }
    /** Gone without a word: the connection of the last question looks as good as ever. */
    @Test fun aKeptConnectionIsNoAnswer() {
        ServerSocket(0,50,InetAddress.getByName("127.0.0.1")).use { socket ->
            val guests = java.util.concurrent.CopyOnWriteArrayList<java.net.Socket>()
            thread(isDaemon = true) { runCatching { while(true) socket.accept().let { guest -> guests += guest; thread(isDaemon = true) { runCatching {
                val input = guest.getInputStream().bufferedReader()
                while(input.readLine() != null) { while(!input.readLine().isNullOrEmpty()) { }; guest.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n{\"Id\":\"a\"}".toByteArray()) }
            } } } } }
            val address = "http://127.0.0.1:${socket.localPort}/"
            assertEquals(address,ServerCheck.address(address)); ServerCheck.address(address); assertEquals("one connection, kept",1,guests.size)
            socket.close(); assertFalse("the kept one is not taken for the server",ServerCheck.reaches(address,1000)); assertFalse(runBlocking { ServerCheck.answers(address,1000) })
            guests.forEach { it.close() }
        }
    }
    @Test fun anyWordFromTheServerIsAnAnswer() = runBlocking {
        for(code in listOf(200,302,404,502)) serve(MockResponse().setResponseCode(code)) { server,address -> assertTrue("$code",runBlocking { ServerCheck.answers(address,2000) }); assertEquals("/emby/System/Info/Public",server.takeRequest().path) }
        // Whoever talks in the clear where the connection should be secured, and whoever hangs up there: a tunnel without its server.
        for(speaks in listOf(true,false)) ServerSocket(0,50,InetAddress.getByName("127.0.0.1")).use { socket ->
            thread(isDaemon = true) { runCatching { while(true) socket.accept().use { guest -> guest.getInputStream().read(ByteArray(4096)); if(speaks) guest.getOutputStream().write("HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n".toByteArray()) } } }
            assertEquals(speaks,ServerCheck.answers("https://127.0.0.1:${socket.localPort}/",2000))
        }
        serve(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE)) { _,address -> val began = System.nanoTime(); assertFalse("silence is none",runBlocking { ServerCheck.answers(address,500) }); assertTrue(System.nanoTime()-began < 2_000_000_000) }
        assertTrue(ServerCheck.online("http://127.0.0.1:8096/")); assertTrue(ServerCheck.online("http://localhost/"))
    }
}
