package top.tigerest.tv.ui.login

import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import top.tigerest.theater.Repeats
import top.tigerest.tv.core.ServerRecord
import top.tigerest.tv.core.Session

class SignInTest {
    private val server = MockWebServer(); private val paths = mutableListOf<String>(); private val keys = mutableListOf<String?>()
    private var serverId = "s1"; private var good = "tok"; private var broken = false; private var cut = false
    private val address get() = server.url("/").toString()
    private val signIn = SignIn("dev-1") { address }

    @Before fun start() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath; synchronized(paths) { paths += path; keys += request.getHeader("X-Emby-Token") }
                return when {
                    path.endsWith("/System/Info/Public") -> MockResponse().setBody("""{"ServerName":"测试影院","Id":"$serverId","Version":"4.9.1.80"}""")
                    path.endsWith("/Users/AuthenticateByName") && cut -> MockResponse().setBody("{".repeat(100_000)).setSocketPolicy(SocketPolicy.DISCONNECT_DURING_RESPONSE_BODY)
                    path.endsWith("/Users/AuthenticateByName") -> if (JSONObject(request.body.readUtf8()).getString("Pw") == "1234") MockResponse().setBody("""{"User":{"Id":"u1","Name":"河"},"AccessToken":"tok","ServerId":"s1"}""") else MockResponse().setResponseCode(401)
                    path.endsWith("/Users/u1/Views") -> if (broken) MockResponse().setResponseCode(500) else if (request.getHeader("X-Emby-Token") == good) MockResponse().setBody("""{"Items":[]}""") else MockResponse().setResponseCode(401)
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
    }
    @After fun stop() = server.shutdown()

    private suspend fun problem(work: suspend () -> Unit): SignInProblem = try { work(); throw AssertionError("nothing went wrong") } catch (problem: SignInProblem) { problem }
    private fun kept(token: String = "tok") = Session(address, "u1", token, "dev-1", "s1", userName = "河")
    private val record get() = ServerRecord(ServerRecord.CUSTOM, address, "测试影院", "emby", "s1")

    @Test fun `a session is handed out once the server showed its libraries for it`() = runTest {
        val (session, info) = signIn.signIn(ServerRecord.CUSTOM, " ${address.removePrefix("http://").removeSuffix("/")}/web/index.html ", " 河 ", "1234")
        assertEquals(listOf(address, "u1", "tok", "s1", "河"), listOf(session.address, session.userId, session.token, session.serverId, session.userName)); assertEquals("测试影院", info.name)
        assertEquals("/Users/u1/Views", paths.last())
        assertEquals(address, signIn.signIn(ServerRecord.DEDICATED, "", "河", "1234").first.address)
        broken = true; assertEquals(SignInProblem.Field.NONE, problem { signIn.signIn(ServerRecord.CUSTOM, address, "河", "1234") }.field)
    }
    @Test fun `what is wrong is said about its field`() = runTest {
        assertEquals(SignInProblem.Field.ADDRESS, problem { signIn.signIn(ServerRecord.CUSTOM, "", "河", "1234") }.field)
        assertEquals(SignInProblem.Field.ADDRESS, problem { signIn.signIn(ServerRecord.CUSTOM, "ftp://a.example", "河", "1234") }.field)
        assertEquals(SignInProblem.Field.USER, problem { signIn.signIn(ServerRecord.CUSTOM, address, " ", "1234") }.field)
        assertTrue("nothing was asked before the form was right", paths.isEmpty())
        problem { signIn.signIn(ServerRecord.CUSTOM, address, "河", "wrong-secret") }.let { assertEquals(SignInProblem.Field.PASSWORD, it.field); assertFalse(it.stackTraceToString().contains("wrong-secret")) }
        assertFalse(paths.any { it.endsWith("Views") })
        val gone = MockWebServer().run { start(); url("/").toString().also { shutdown() } }
        assertEquals(SignInProblem.Field.ADDRESS, problem { signIn.find(ServerRecord.CUSTOM, gone) }.field)
        assertEquals("the viewer did not type that address", SignInProblem.Field.NONE, problem { SignIn("dev-1") { gone }.find(ServerRecord.DEDICATED, "") }.field)
    }
    @Test fun `going back to a server that is still signed in`() = runTest {
        val (session, info) = signIn.resume(record, kept())
        assertEquals("tok", session.token); assertEquals("4.9.1.80", session.version); assertEquals("测试影院", info.name)
        broken = true; assertEquals(SignInProblem.Field.NONE, problem { signIn.resume(record, kept()) }.field)
        broken = false; good = "other"
        assertThrows(PasswordNeeded::class.java) { kotlinx.coroutines.runBlocking { signIn.resume(record, kept()) } }
    }
    @Test fun `only a question that got no answer may be asked again`() = runTest {
        val gone = MockWebServer().run { start(); url("/").toString().also { shutdown() } }
        for (away in listOf(problem { signIn.find(ServerRecord.CUSTOM, gone) }, problem { signIn.signIn(ServerRecord.CUSTOM, gone, "河", "1234") }, problem { signIn.resume(record.copy(address = gone), kept()) })) { assertTrue(away.unanswered); assertEquals(Repeats.NO_ANSWER, away.message) }
        assertFalse(signIn.answers(ServerRecord.CUSTOM, gone, 2000)); assertTrue(paths.isEmpty())
        // The password is on its way: whatever comes of that, it is not sent again.
        cut = true; val sent = problem { signIn.signIn(ServerRecord.CUSTOM, address, "河", "1234") }; assertFalse(sent.unanswered); assertEquals(1, paths.count { it.endsWith("AuthenticateByName") }); cut = false
        // Somebody speaks.
        broken = true; assertFalse(problem { signIn.resume(record, kept()) }.unanswered); assertFalse(problem { signIn.signIn(ServerRecord.CUSTOM, address, "河", "wrong") }.unanswered)
        MockWebServer().use { proxy -> proxy.enqueue(MockResponse().setResponseCode(502)); proxy.start(); assertFalse(problem { signIn.find(ServerRecord.CUSTOM, proxy.url("/").toString()) }.unanswered) }
        assertTrue(signIn.answers(ServerRecord.CUSTOM, address, 2000)); assertTrue(signIn.answers(ServerRecord.DEDICATED, "", 2000)); assertNull("without a key", keys.last())
    }
    @Test fun `another server at the address never sees the key`() = runTest {
        serverId = "s2"
        assertThrows(PasswordNeeded::class.java) { kotlinx.coroutines.runBlocking { signIn.resume(record, kept("secret")) } }
        assertTrue(keys.all { it == null })
    }
}
