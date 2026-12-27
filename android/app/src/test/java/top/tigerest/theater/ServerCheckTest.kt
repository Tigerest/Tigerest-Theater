package top.tigerest.theater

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
}
