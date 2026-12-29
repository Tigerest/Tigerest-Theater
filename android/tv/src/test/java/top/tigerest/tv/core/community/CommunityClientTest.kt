package top.tigerest.tv.core.community

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.theater.ClientIdentity
import top.tigerest.theater.CommunityBridgePolicy
import top.tigerest.theater.ReportLogSanitizer
import top.tigerest.tv.core.*
import java.util.Collections
import java.util.UUID
import java.util.concurrent.CountDownLatch

/** The cases of AppleCoreTests/CommunityClientTests.swift and CommunityPolicyTests.swift. */
class CommunityClientTest {
    private val known = "62526c3bf747439c99327ddec5fed4a8"
    private val server = MockWebServer()
    /** Every request, with its body read. */
    private class Asked(val request: RecordedRequest) { val path = request.requestUrl!!.encodedPath; val body: String = request.body.readUtf8(); val json get() = JSONObject(body); fun header(name: String) = request.getHeader(name) }
    private val asked: MutableList<Asked> = Collections.synchronizedList(mutableListOf())
    private fun asked(end: String) = asked.toList().filter { it.path.endsWith(end) }
    @After fun stop() = server.shutdown()

    private fun data(text: String) = MockResponse().setBody("""{"data":$text}""")
    private fun refusal(status: Int, code: String) = MockResponse().setResponseCode(status).setBody("""{"error":{"code":"$code"}}""")
    private val lost = MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)
    private val moderation = """,\"moderation\":{"flagReasons":["spam","harassment"],"blocks":true,"accountDeletion":{"authKinds":["password","emby"]},"terms":{"version":"2026-10-24","url":"https://service.example/terms"}}""".replace("\\\"", "\"")
    private fun capabilities(more: String = "") = data("""{"enabled":true,"auth":["password","emby-exchange"],"mediaIdentity":"tmdb-aired","embyExchangeServerId":"$known"$more}""")
    private fun credentials(name: String, expired: Boolean = false) = """{"accessToken":"$name-access","refreshToken":"$name-refresh","tokenType":"Bearer","expiresAt":"${if (expired) 2000 else 2099}-01-01T00:00:00Z","refreshExpiresAt":"2099-02-01T00:00:00Z","author":{"id":"$name","name":"$name"},"kind":"password"}"""
    private fun me(name: String) = data("""{"author":{"id":"$name","name":"$name"}}""")
    private fun answer(capabilities: MockResponse = capabilities(), handler: (Asked) -> MockResponse) {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse { val it = Asked(request); asked += it; return if (it.path.endsWith("/capabilities")) capabilities else handler(it) }
        }
    }
    private class Store(var text: String? = null, private val gate: CompletableDeferred<Unit>? = null, private val started: CompletableDeferred<Unit>? = null) : CommunityTokenStore {
        private var gated = gate != null
        override suspend fun read(): String? { val before = text; if (gated) { gated = false; started!!.complete(Unit); gate!!.await() }; return before }
        override suspend fun write(text: String?) { this.text = text }
    }
    private fun TestScope.client(serverId: String?, store: CommunityTokenStore? = null, headers: Map<String, String> = emptyMap()): CommunityClient {
        val origin = server.url("/").toString().trimEnd('/')
        return CommunityClient(Session("https://emby.example/", "user1", "PRIVATE-EMBY", "tv", serverId), "$origin/home", "$origin/all", store, CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler)), headers)
    }
    private suspend fun refused(code: String? = null, work: suspend () -> Unit) {
        val error = runCatching { work() }.exceptionOrNull()
        assertTrue("$error", error is CommunityException); if (code != null) assertEquals(code, (error as CommunityException).code)
    }
    private suspend fun awaited(latch: CountDownLatch) = withContext(Dispatchers.IO) { assertTrue(latch.await(10, java.util.concurrent.TimeUnit.SECONDS)) }

    @Test fun `the known server's own discussion gets its token, and only after the service named it`() = runTest {
        answer { data("""{"items":[],"nextCursor":null}""") }
        client(known).comments("topic", "episode", CommunityChannel.PRIVATE)
        assertEquals(listOf("/all/community/v2/capabilities", "/home/community/v1/topics/topic/comments"), asked.map { it.path })
        assertNull(asked[0].header("X-Emby-Token")); assertEquals("PRIVATE-EMBY", asked[1].header("X-Emby-Token")); assertEquals("episode", asked[1].header("X-Tigerest-Item-Id"))
    }
    @Test fun `a server the service does not know never has its token sent`() = runTest {
        answer { fail("${it.path} was asked"); lost }
        for (id in listOf("foreign", "11111111111111111111111111111111", null)) {
            refused("SERVER_NOT_ALLOWED") { client(id).comments("topic", "episode", CommunityChannel.PRIVATE) }
            refused("LOGIN_REQUIRED") { client(id).me(CommunityChannel.PUBLIC) }
            assertEquals(emptyMap<String, String>(), client(id).mappingHeaders())
        }
        assertTrue(asked.all { it.path.endsWith("/capabilities") && it.request.headers.none { header -> header.second.contains("PRIVATE-EMBY") } })
    }
    @Test fun `the public discussion sees the known server's session once, in exchange for its own`() = runTest {
        answer { if (it.path.endsWith("/auth/emby")) data(credentials("a").replace(",\"kind\":\"password\"", "")) else me("a") }
        val client = client(known); client.me(CommunityChannel.PUBLIC)
        assertEquals("PRIVATE-EMBY", asked("/auth/emby").single().header("X-Emby-Token"))
        val me = asked("/me").single(); assertNull(me.header("X-Emby-Token")); assertNull(me.header("X-Tigerest-Item-Id")); assertEquals("Bearer a-access", me.header("Authorization"))
        assertEquals("a-access", client.currentAccess()!!.accessToken); assertEquals(setOf("X-Emby-Token", "X-Emby-Server-Id", "X-Emby-User-Id"), client.mappingHeaders().keys)
    }
    @Test fun `a text whose answer was lost is sent again under the same id`() = runTest {
        answer { if (asked("/comments").size == 1) lost else data("""{"id":"accepted"}""") }
        val client = client(known)
        refused("NETWORK_UNAVAILABLE") { client.send("topic", "episode", CommunityChannel.PRIVATE, " hello ") }
        client.send("topic", "episode", CommunityChannel.PRIVATE, " hello ")
        val sent = asked("/comments").map { it.json }
        assertEquals(2, sent.size); assertEquals(sent[0].getString("clientRequestId"), sent[1].getString("clientRequestId")); assertEquals("hello", sent[1].getString("body"))
        // The service asks for three seconds between two.
        refused("RATE_LIMITED") { client.send("topic", "episode", CommunityChannel.PRIVATE, "again") }
    }
    @Test fun `a lost text keeps its id while others are written`() = runTest {
        answer { if (asked("/comments").size <= 2) lost else data("""{"id":"accepted"}""") }
        val client = client(known)
        refused { client.send("episode-topic", "episode", CommunityChannel.PRIVATE, "episode draft") }
        refused { client.send("work-topic", "episode", CommunityChannel.PRIVATE, "work draft") }
        client.send("episode-topic", "episode", CommunityChannel.PRIVATE, "episode draft")
        val ids = asked("/comments").map { it.json.getString("clientRequestId") }
        assertEquals(ids[0], ids[2]); assertNotEquals(ids[0], ids[1])
    }
    @Test fun `what everybody's discussion is found by`() {
        val item = JSONObject("""{"Type":"Episode","ProviderIds":{"Tmdb":"999"},"ParentIndexNumber":0,"IndexNumber":2}"""); val series = JSONObject("""{"Type":"Series","ProviderIds":{"Tmdb":"123"},"DisplayOrder":"Aired"}""")
        val identity = CommunityClient.mediaIdentity(item, series, "episode")
        assertEquals("123", identity.getString("tmdbId")); assertEquals(0, identity.getInt("season")); assertEquals("tv", identity.getString("mediaType")); assertEquals("aired", identity.getString("order"))
        assertEquals("movie", CommunityClient.mediaIdentity(JSONObject("""{"Type":"Movie","ProviderIds":{"tmdb":"5"}}"""), null, "work").getString("mediaType"))
        fun refused(code: String, item: JSONObject, series: JSONObject?, scope: String) = assertEquals(code, assertThrows(CommunityException::class.java) { CommunityClient.mediaIdentity(item, series, scope) }.code)
        refused("MEDIA_IDENTITY_UNAVAILABLE", item, null, "work"); refused("MEDIA_IDENTITY_UNAVAILABLE", item, JSONObject("""{"ProviderIds":{"Tmdb":"0"}}"""), "work")
        refused("MEDIA_ORDER_UNSUPPORTED", item, series.with("DisplayOrder" to "DVD"), "episode"); refused("MEDIA_ORDER_UNSUPPORTED", item.with("IndexNumberEnd" to 3), series, "episode")
    }
    @Test fun `names that lead elsewhere and texts that are too long never reach the network`() = runTest {
        answer { fail("asked"); lost }; val client = client(known)
        refused("INVALID_REQUEST") { client.comments("../secret", "item", CommunityChannel.PRIVATE) }
        refused("INVALID_REQUEST") { client.send("topic", "item", CommunityChannel.PRIVATE, "字".repeat(2001)) }
        assertTrue(asked.isEmpty())
    }
    @Test fun `a slow store cannot bring back who signed out`() = runTest {
        val gate = CompletableDeferred<Unit>(); val started = CompletableDeferred<Unit>(); val store = Store(credentials("A"), gate, started)
        answer { me("A") }; val client = client("foreign", store)
        val old = async { runCatching { client.me(CommunityChannel.PUBLIC) } }
        started.await(); client.logout(); gate.complete(Unit)
        assertTrue(old.await().exceptionOrNull() is CancellationException)
        refused("LOGIN_REQUIRED") { client.me(CommunityChannel.PUBLIC) }
        assertTrue(asked("/me").isEmpty()); assertNull(store.text)
    }
    @Test fun `answers for an earlier sign-in do not touch the new one`() = runTest {
        for (late in listOf(lost, refusal(401, "AUTH_INVALID"), refusal(429, "RATE_LIMITED"))) {
            asked.clear(); val started = CountDownLatch(1); val gate = CountDownLatch(1); val store = Store(credentials("A"))
            answer {
                when {
                    it.path.endsWith("/auth/login") -> data(credentials("B"))
                    it.header("Authorization") == "Bearer A-access" -> { started.countDown(); gate.await(); late }
                    else -> data("""{"id":"new-account-comment","author":{"id":"B","name":"B"}}""")
                }
            }
            val client = client("foreign", store)
            val old = async { runCatching { client.me(CommunityChannel.PUBLIC) } }
            awaited(started); client.login("B", "test-password"); gate.countDown()
            assertTrue("$late", old.await().exceptionOrNull() is CancellationException)
            assertEquals("new-account-comment", client.send("topic", "item", CommunityChannel.PUBLIC, "new account draft").getString("id"))
            assertEquals("Bearer B-access", asked("/comments").single().header("Authorization")); assertEquals("B", JSONObject(store.text!!).getJSONObject("author").getString("id"))
        }
    }
    @Test fun `a late refusal uses the sign-in that was renewed meanwhile`() = runTest {
        val started = CountDownLatch(1); val gate = CountDownLatch(1); var reads = 0
        answer {
            when {
                it.path.endsWith("/auth/refresh") -> data(credentials("rotated"))
                it.header("Authorization") == "Bearer A-access" -> { if (synchronized(this) { ++reads } == 1) { started.countDown(); gate.await() }; refusal(401, "AUTH_INVALID") }
                else -> me("A")
            }
        }
        val client = client("foreign", Store(credentials("A")))
        val delayed = async { client.me(CommunityChannel.PUBLIC) }
        awaited(started); client.me(CommunityChannel.PUBLIC); gate.countDown(); delayed.await()
        assertEquals("A-refresh", asked("/auth/refresh").single().json.getString("refreshToken"))
    }
    @Test fun `a renewal token is gone from the store before it is used, and used once`() = runTest {
        val store = Store(credentials("A", expired = true)); var kept: String? = "unread"
        answer { if (it.path.endsWith("/auth/refresh")) { kept = store.text; data(credentials("rotated")) } else me("A") }
        val client = client("foreign", store)
        val both = List(2) { async { client.me(CommunityChannel.PUBLIC) } }; both.forEach { it.await() }
        assertNull(kept); assertEquals("A-refresh", asked("/auth/refresh").single().json.getString("refreshToken")); assertEquals("rotated-refresh", JSONObject(store.text!!).getString("refreshToken"))
        assertEquals(listOf("Bearer rotated-access", "Bearer rotated-access"), asked("/me").map { it.header("Authorization") })
    }
    @Test fun `a renewal whose answer is lost is not tried twice`() = runTest {
        val store = Store(credentials("A", expired = true)); answer { if (it.path.endsWith("/auth/refresh")) lost else me("A") }
        val client = client("foreign", store)
        refused("NETWORK_UNAVAILABLE") { client.me(CommunityChannel.PUBLIC) }; refused("LOGIN_REQUIRED") { client.me(CommunityChannel.PUBLIC) }
        assertEquals(1, asked("/auth/refresh").size); assertNull(store.text)
    }
    @Test fun `a page that is left does not end the renewal it began`() = runTest {
        val started = CountDownLatch(1); val gate = CountDownLatch(1); val store = Store(credentials("A", expired = true))
        answer { if (it.path.endsWith("/auth/refresh")) { started.countDown(); gate.await(); data(credentials("rotated")) } else me("A") }
        val client = client("foreign", store); val page = async { client.me(CommunityChannel.PUBLIC) }
        awaited(started); page.cancel(); gate.countDown()
        client.me(CommunityChannel.PUBLIC)
        assertEquals(1, asked("/auth/refresh").size); assertEquals("rotated-refresh", JSONObject(store.text!!).getString("refreshToken"))
    }
    @Test fun `signing out during a renewal stays signed out`() = runTest {
        val started = CountDownLatch(1); val gate = CountDownLatch(1); val store = Store(credentials("A", expired = true))
        answer { if (it.path.endsWith("/auth/refresh")) { started.countDown(); gate.await(); data(credentials("late")) } else me("A") }
        val client = client("foreign", store); val old = async { runCatching { client.me(CommunityChannel.PUBLIC) } }
        awaited(started); client.logout(); gate.countDown()
        assertTrue(old.await().exceptionOrNull() is CancellationException)
        refused("LOGIN_REQUIRED") { client.me(CommunityChannel.PUBLIC) }
        assertNull(store.text); assertTrue(asked("/me").isEmpty())
    }
    @Test fun `a wrong password is said as one`() = runTest {
        answer { refusal(401, "AUTH_INVALID") }
        refused("LOGIN_REFUSED") { client("foreign").login("river", "wrong") }
        refused("PASSWORD_LOGIN_UNAVAILABLE") { client(known).login("river", "right") }
    }
    @Test fun `reports and blocks, with who is asking`() = runTest {
        answer(capabilities(moderation)) { if (it.path.endsWith("/auth/emby")) data(credentials("a")) else data("""{"ok":true}""") }
        val client = client(known, headers = ClientIdentity.headers()); val id = "11111111-1111-4111-8111-111111111111"
        client.block("author-2"); client.flag("comment-1", "spam", id)
        refused("INVALID_REQUEST") { client.flag("comment-1", "unknown", UUID.randomUUID().toString()) }
        val block = asked("/me/blocks/author-2").single(); assertEquals("PUT", block.request.method); assertEquals("", block.body)
        val flag = asked("/flags").single().json; assertEquals("spam", flag.getString("reason")); assertEquals(id, flag.getString("clientRequestId")); assertEquals(2, flag.length())
        assertTrue(asked.all { it.header("X-Tigerest-Client-Platform") == "Android TV" })
    }
    @Test fun `a deleted identity is not made anew until the viewer rejoins`() = runTest {
        answer(capabilities(moderation)) { when { it.path.endsWith("/auth/emby") -> data(credentials("a")); it.path.endsWith("/me/delete") -> data("""{"deleted":true}"""); else -> me("a") } }
        val store = Store(); val client = client(known, store)
        client.me(CommunityChannel.PUBLIC); client.deleteAccount(null)
        val deletion = asked("/me/delete").single(); assertEquals("""{"confirm":"DELETE"}""", deletion.body); assertNull(deletion.header("X-Emby-Token")); assertEquals("""{"left":true}""", store.text)
        val restarted = client(known, store)
        refused("COMMUNITY_LEFT") { restarted.me(CommunityChannel.PUBLIC) }; assertTrue(restarted.left); assertEquals(1, asked("/auth/emby").size)
        restarted.rejoin(); assertEquals(2, asked("/auth/emby").size); assertFalse(restarted.left)
    }
    @Test fun `a wrong password deletes nothing`() = runTest {
        answer(capabilities(moderation)) { if (it.path.endsWith("/me/delete")) refusal(401, "AUTH_INVALID") else me("saved") }
        val store = Store(credentials("saved")); val client = client("foreign", store)
        refused("DELETION_WRONG_PASSWORD") { client.deleteAccount("wrong") }
        assertEquals(1, asked("/me/delete").size); assertNotNull(store.text); assertEquals("saved-access", client.currentAccess()!!.accessToken)
    }
    @Test fun `the terms as plain text, and no secret in a text by accident`() {
        assertEquals("条款\n零容忍&举报\n24 小时", CommunityClient.plainText("<html><style>p{}</style><h1>条款</h1><p>零容忍&amp;举报<br>24 小时</p><script>x()</script></html>"))
        assertFalse(CommunityCredentials.parse(JSONObject(credentials("a"))).toString().contains("access"))
        assertNull(CommunityCredentials.parse(JSONObject(credentials("a")).put("tokenType", "Basic"))); assertNull(CommunityCredentials.parse(JSONObject(credentials("a")).put("expiresAt", "soon")))
    }
    @Test fun `the gate before the network`() {
        fun allowed(path: String, headers: Map<String, String> = emptyMap(), method: String = "GET", trusted: String = "") = CommunityBridgePolicy.allowed(JSONObject().put("path", path).put("method", method).put("headers", JSONObject(headers)).put("body", ""), trusted)
        assertTrue(allowed("/capabilities")); assertFalse(allowed("//evil.example/x")); assertFalse(allowed("/me", mapOf("Cookie" to "secret"))); assertFalse(allowed("/me", mapOf("Authorization" to "Bearer a\r\nx-secret: yes")))
        val emby = mapOf("X-Emby-Token" to "secret", "X-Emby-User-Id" to "user", "X-Emby-Server-Id" to "11111111111111111111111111111111")
        assertFalse(allowed("/auth/emby", emby, "POST", "22222222222222222222222222222222")); assertTrue(allowed("/auth/emby", emby, "POST", "11111111-1111-1111-1111-111111111111")); assertFalse(allowed("/me", emby, "GET", "11111111111111111111111111111111"))
    }
    @Test fun `the log on the screen keeps no secrets`() {
        val said = ReportLogSanitizer.sanitize("failed https://host/Video?api_key=SECRETA token=SECRETB password=SECRETC Authorization: Bearer SECRETD")
        for (secret in listOf("SECRETA", "SECRETB", "SECRETC", "SECRETD")) assertFalse(said.contains(secret))
    }
}
