package top.tigerest.theater
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

class DanmakuUserTest {
    private val server = MockWebServer()
    private var time = 1_000_000L
    private val user = DanmakuUser { time }
    private val client = OkHttpClient()
    private val asked get() = generateSequence { server.takeRequest(50,java.util.concurrent.TimeUnit.MILLISECONDS) }.map { it.getHeader(DanmakuUser.HEADER) }.toList()
    @Before fun start() = server.start()
    @After fun stop() = server.shutdown()
    private fun answers(vararg all: Pair<Int,String>) = all.forEach { (code,body) -> server.enqueue(MockResponse().setResponseCode(code).setBody(body)) }
    private fun ask() = user.execute(client,Request.Builder().url(server.url("/api/v2/comment/1")).header("X-Tigerest-Client-Name","x").build()).use { it.code to it.body!!.string() }

    @Test fun `names who has signed in, for as long as the session lasts`() {
        answers(200 to "a",200 to "b",200 to "c",200 to "d")
        assertEquals(200 to "a",ask())
        user.set("tga_one",time+1000); assertEquals(200 to "b",ask())
        time += 1000; assertEquals(200 to "c",ask())
        user.set("tga_two",time+1000); user.set("",0); assertEquals(200 to "d",ask())
        assertEquals(listOf(null,"tga_one",null,null),asked)
        user.set("tga_x\r\nX-Other: y",time+1000); assertNull(user.current())
    }
    @Test fun `a session that is refused costs no danmaku and is not shown again`() {
        user.set("tga_old",time+900_000)
        answers(401 to """{"success":false,"errorCode":"AUTH_INVALID"}""",200 to "comments",200 to "more",200 to "new")
        assertEquals(200 to "comments",ask()); assertEquals(200 to "more",ask())
        user.set("tga_new",time+900_000); assertEquals(200 to "new",ask())
        assertEquals(listOf("tga_old",null,null,"tga_new"),asked)
    }
    @Test fun `while the accounts are away it is asked without them for a minute`() {
        user.set("tga_one",time+900_000)
        answers(503 to """{"errorCode": "AUTH_UNAVAILABLE"}""",200 to "comments",200 to "more",200 to "again")
        assertEquals(200 to "comments",ask()); assertEquals(200 to "more",ask())
        time += 60_000; assertEquals(200 to "again",ask())
        assertEquals(listOf("tga_one",null,null,"tga_one"),asked)
    }
    @Test fun `other failures are not the user's`() {
        user.set("tga_one",time+900_000)
        answers(503 to "down",404 to """{"errorCode":"NOT_FOUND"}""",401 to "",401 to "",200 to "x")
        assertEquals(503,ask().first); assertEquals(404,ask().first); assertEquals(401,ask().first); assertEquals(200,ask().first)
        assertEquals(listOf("tga_one","tga_one","tga_one",null,"tga_one"),asked)
    }
    @Test fun `it does not follow to another address with the user`() {
        MockWebServer().use { other ->
            other.start(); other.enqueue(MockResponse().setBody("elsewhere"))
            user.set("tga_one",time+900_000)
            server.enqueue(MockResponse().setResponseCode(302).setHeader("Location",other.url("/").toString()))
            assertEquals(302,ask().first); assertEquals(0,other.requestCount)
        }
    }
}
