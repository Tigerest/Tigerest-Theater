package top.tigerest.tv.core.community

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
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
import top.tigerest.tv.core.*
import java.util.Collections

class FaultReportTest {
    private val known = "62526c3bf747439c99327ddec5fed4a8"
    private val server = MockWebServer()
    private class Asked(request: RecordedRequest) { val method = request.method; val path = request.path!!.substringAfter("/community"); val json = request.body.readUtf8().let { if (it.isEmpty()) JSONObject() else JSONObject(it) }; val token = request.getHeader("X-Emby-Token") }
    private val asked: MutableList<Asked> = Collections.synchronizedList(mutableListOf())
    private fun asked(part: String) = asked.toList().filter { part in it.path }
    @After fun stop() = server.shutdown()

    private fun data(text: String) = MockResponse().setBody("""{"data":$text}""")
    private fun refusal(status: Int, code: String) = MockResponse().setResponseCode(status).setBody("""{"error":{"code":"$code"}}""")
    private val lost = MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)
    private val made = """{"report":{"id":"report1"},"replayed":false}"""
    private val film = JSONObject().put("Id", "film1").put("Type", "Movie").put("Name", "片子")
    private fun log(text: String = "2026-12-30T12:00:00Z [info] Android TV - Video: decoder software\n") = CompletableDeferred<JSONObject?>(JSONObject().put("capturedAt", "2026-12-30T12:00:00Z").put("truncated", false).put("logText", text))

    private fun TestScope.report(log: Deferred<JSONObject?> = log(), subject: FaultSubject = FaultSubject(film, 754.26, "version1", -1), serverId: String = known, answer: (Asked) -> MockResponse = { data(if ("diagnostics" in it.path) "{}" else made) }): FaultReport {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse { val it = Asked(request); asked += it; return if (it.path.endsWith("/capabilities")) data("""{"enabled":true,"auth":["emby-exchange"],"mediaIdentity":"tmdb-aired","embyExchangeServerId":"$known"}""") else answer(it) }
        }
        val scope = CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler)); val origin = server.url("/").toString().trimEnd('/')
        return FaultReport(CommunityClient(Session("https://emby.example/", "user1", "PRIVATE-EMBY", "tv", serverId), origin, origin, null, scope), subject, log, "3.5.1", "Android TV", scope)
    }
    private suspend fun TestScope.until(done: () -> Boolean) { withContext(Dispatchers.IO) { repeat(500) { delay(10); if (withContext(StandardTestDispatcher(testScheduler)) { runCatching { runCurrent() }; done() }) return@withContext } }; assertTrue("It never came to that", done()) }

    @Test fun `the words, the place and then the log go to the known server`() = runTest {
        val report = report(); report.choose(FaultKind.PLAYBACK, "有声音，没有画面"); report.write(" 每次都这样 ")
        assertTrue(report.ready); report.send(); until { report.log == FaultReport.Log.SENT }
        assertEquals(FaultReport.Stage.SENT, report.stage); assertNull(report.problem)
        val sent = asked("/reports").first(); val body = sent.json
        assertEquals("POST" to "/v1/reports", sent.method to sent.path); assertEquals("PRIVATE-EMBY", sent.token)
        assertEquals(setOf("itemId", "category", "description", "context", "clientRequestId"), body.keys().asSequence().toSet())
        assertEquals(listOf("film1", "playback_error", "有声音，没有画面\n每次都这样"), listOf(body.text("itemId"), body.text("category"), body.text("description")))
        val context = body.child("context")!!
        assertEquals(754.3, context.getDouble("positionSeconds"), 0.0); assertEquals(listOf("Android TV", "3.5.1", "version1", -1), listOf("platform", "clientVersion", "mediaSourceId", "subtitleStreamIndex").map(context::get))
        val file = asked("/reports")[1]
        assertEquals("PUT" to "/v1/reports/report1/diagnostics", file.method to file.path); assertEquals(setOf("clientRequestId", "capturedAt", "truncated", "logText"), file.json.keys().asSequence().toSet())
        assertTrue(file.json.getString("logText").contains("decoder software"))
    }
    @Test fun `a report that got no answer is sent again as the same one, and other words are another`() = runTest {
        var fails = true
        val report = report { if (fails) lost else data(made) }; report.attach(false); report.choose(FaultKind.MISSING, "没有中文字幕"); report.send()
        until { report.problem != null }
        assertEquals("连不上报错服务，报错没有提交。请检查网络后重试。", report.problem); assertEquals(FaultReport.Stage.WRITING, report.stage)
        report.send(); until { asked("/reports").size >= 2 && report.stage == FaultReport.Stage.WRITING }
        report.write("还是没有"); fails = false; report.send(); until { report.stage == FaultReport.Stage.SENT }
        val ids = asked("/reports").map { it.json.text("clientRequestId") }
        assertEquals(ids[0], ids[1]); assertNotEquals(ids[0], ids.last()); assertEquals(FaultReport.Log.NONE, report.log); assertTrue(asked("diagnostics").isEmpty())
    }
    @Test fun `a log that does not arrive leaves the report sent, and can be sent alone`() = runTest {
        var fails = true
        val report = report { if ("diagnostics" !in it.path) data(made) else if (fails) refusal(503, "DIAGNOSTICS_STORAGE_UNAVAILABLE") else data("{}") }
        report.choose(FaultKind.OTHER, "应用卡住或自己退出"); report.send(); until { report.log == FaultReport.Log.FAILED }
        assertEquals(FaultReport.Stage.SENT, report.stage); assertEquals("日志没有送到。", report.problem)
        fails = false; report.retryLog(); until { report.log == FaultReport.Log.SENT }
        assertEquals(1, asked("/reports").count { it.method == "POST" }); assertEquals(1, asked("diagnostics").map { it.json.text("clientRequestId") }.toSet().size); assertNull(report.problem)
    }
    @Test fun `a second report after the first is one of its own`() = runTest {
        val first = report(subject = FaultSubject(null)); first.about(film, general = true); first.choose(FaultKind.OTHER, "遥控器的按键没有反应"); first.write("每次")
        assertSame(first, first.current { fail("It is still being written"); log() })
        // On its way it is not changed any more: neither what the page says nor what goes out.
        first.send(); first.choose(FaultKind.WRONG, "字幕乱码或缺字"); assertEquals(FaultKind.OTHER, first.kind)
        val second = first.current { log("another moment\n") }; assertNotSame(first, second); assertTrue(second.general); assertEquals("film1", second.subject.item?.text("Id"))
        second.choose(FaultKind.PLAYBACK, "画面卡顿、掉帧"); assertEquals("（和具体作品无关）\n画面卡顿、掉帧", second.description); assertTrue(second.ready)
        until { first.log == FaultReport.Log.SENT }; assertEquals(FaultReport.Stage.WRITING, second.stage)
        second.send(); until { second.log == FaultReport.Log.SENT }
        val sent = asked("/reports").filter { it.method == "POST" }.map { it.json }
        assertEquals(listOf("（和具体作品无关）\n遥控器的按键没有反应\n每次", "（和具体作品无关）\n画面卡顿、掉帧"), sent.map { it.text("description") }); assertEquals(2, sent.map { it.text("clientRequestId") }.toSet().size)
        assertEquals("another moment\n", asked("diagnostics").last().json.text("logText"))
    }
    @Test fun `who has left the page hears what became of the report`() = runTest {
        suspend fun outcomes(withLog: Boolean = true, answer: (Asked) -> MockResponse): List<String?> {
            val report = report(answer = answer); val heard = mutableListOf<String?>(); report.attach(withLog); report.choose(FaultKind.PLAYBACK, "画面卡顿、掉帧"); assertNull(report.outcome)
            report.changed = { report.outcome.let { if (heard.lastOrNull() != it || heard.isEmpty()) heard += it } }; report.send()
            until { report.stage != FaultReport.Stage.SENDING && (report.problem != null || !withLog || report.log == FaultReport.Log.SENT) }; return heard
        }
        assertEquals(listOf(null, "报错已提交。"), outcomes { data(if ("diagnostics" in it.path) "{}" else made) })
        assertEquals(listOf(null, "报错已提交。"), outcomes(withLog = false) { data(made) })
        assertEquals(listOf(null, "报错已提交，但诊断日志没有附上。"), outcomes { if ("diagnostics" in it.path) refusal(503, "DIAGNOSTICS_STORAGE_UNAVAILABLE") else data(made) })
        assertEquals(listOf(null, "刚才的报错没有提交成功，请从「上报问题」再报一次。"), outcomes { refusal(503, "NETWORK_UNAVAILABLE") })
    }
    @Test fun `a log too large for the service is cut to its newer half`() = runTest {
        val report = report(log((0 until 2000).joinToString("") { "line $it\n" })) { if ("diagnostics" !in it.path) data(made) else if (it.json.getString("logText").length > 10_000) refusal(413, "DIAGNOSTICS_TOO_LARGE") else data("{}") }
        report.choose(FaultKind.OTHER, "遥控器的按键没有反应"); report.send(); until { report.log == FaultReport.Log.SENT }
        val last = asked("diagnostics").last().json
        assertEquals(2, asked("diagnostics").size); assertTrue(last.getBoolean("truncated")); assertTrue(last.getString("logText").endsWith("line 1999\n")); assertTrue(last.getString("logText").startsWith("line "))
    }
    @Test fun `a log of half a megabyte passes the client's own gate`() = runTest {
        val report = report(log("x".repeat(99).plus("\n").repeat(5000))); report.choose(FaultKind.OTHER, "应用卡住或自己退出"); report.send(); until { report.log != FaultReport.Log.NONE && report.log != FaultReport.Log.SENDING }
        assertEquals(FaultReport.Log.SENT, report.log); assertEquals(500_000, asked("diagnostics").single().json.getString("logText").length)
    }
    @Test fun `without a log the report goes all the same`() = runTest {
        val report = report(CompletableDeferred(null as JSONObject?)); runCurrent()
        assertFalse(report.withLog); report.attach(true); assertFalse(report.withLog)
        report.choose(FaultKind.WRONG, "字幕乱码或缺字"); report.send(); until { report.stage == FaultReport.Stage.SENT }
        assertTrue(asked("diagnostics").isEmpty())
    }
    @Test fun `what stands in the way is said in words`() = runTest {
        suspend fun problem(answer: MockResponse, serverId: String = known): FaultReport { val report = report(serverId = serverId) { answer }; report.choose(FaultKind.PLAYBACK, "颜色不对"); report.send(); until { report.problem != null }; return report }
        problem(refusal(401, "AUTH_INVALID")).let { assertTrue(it.needsLogin); assertEquals("媒体服务器的登录已经失效，请重新登录服务器后再上报。", it.problem) }
        problem(refusal(404, "NOT_FOUND")).let { assertFalse(it.needsLogin); assertEquals("服务器上找不到这部作品，或者当前用户不能访问它。", it.problem) }
        assertEquals("操作过于频繁，请等待 12 秒后重试。", problem(refusal(429, "RATE_LIMITED").setHeader("Retry-After", "12")).problem)
        asked.clear(); assertEquals(FaultReport.UNAVAILABLE, problem(lost, "11111111111111111111111111111111").problem); assertTrue(asked("/reports").isEmpty())
    }
    @Test fun `nothing is sent before there is something to say, and a report about nothing in particular says so`() = runTest {
        val report = report(subject = FaultSubject(null)); assertFalse(report.ready)
        report.choose(FaultKind.OTHER, ""); report.about(film, general = true); assertTrue(report.ready)
        assertTrue(report.context().keys().asSequence().toSet() == setOf("platform", "clientVersion")); assertEquals("（和具体作品无关）", report.description)
        report.about(film); assertFalse(report.ready); report.send(); runCurrent(); assertTrue(asked.isEmpty())
        report.write("x".repeat(5000)); assertEquals(FaultReport.MAX_WORDS, report.more.length)
    }
    @Test fun `the ready words fit the service's limits`() {
        for (kind in FaultKind.entries) for (text in kind.texts) assertTrue(text, text.length in 3..60)
        assertEquals(setOf("playback_error", "subtitle_missing", "subtitle_error", "other"), FaultKind.entries.map { it.id }.toSet())
        assertEquals("字幕错误", FaultKind.title("subtitle_error")); assertEquals("其他问题", FaultKind.title("something new"))
        val report = JSONObject("""{"status":"resolved","location":{"workTitle":"某剧","title":"开始","seasonNumber":2,"episodeNumber":3}}""")
        assertEquals("某剧 第 2 季 第 3 集", FaultReport.work(report)); assertEquals("已修复", FaultReport.state(report)); assertEquals("作品已不可访问", FaultReport.work(JSONObject()))
        val general = report.with("description" to "（和具体作品无关）\n应用卡住或自己退出"); assertEquals("和具体作品无关" to "应用卡住或自己退出", FaultReport.work(general) to FaultReport.text(general))
    }
}
