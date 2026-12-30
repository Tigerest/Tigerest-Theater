package top.tigerest.tv.ui

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.tv.core.*
import top.tigerest.tv.core.community.CommunityChannel
import top.tigerest.tv.core.community.CommunityClient
import top.tigerest.tv.core.community.CommunityTokenStore
import top.tigerest.tv.ui.comments.CommentsModel
import java.util.Collections

/** The cases of apple/Tests/TVCommentsModelTests.swift, and the ones for what is written. */
class CommentsModelTest {
    private val known = "62526c3bf747439c99327ddec5fed4a8"
    private val server = MockWebServer()
    private val paths: MutableList<String> = Collections.synchronizedList(mutableListOf())
    private val bodies: MutableList<JSONObject> = Collections.synchronizedList(mutableListOf())
    private fun count(path: String) = paths.toList().count { it == path }
    /** The first request for one of these fails. */
    private val failFirst = mutableSetOf<String>()
    private var accepted = "v1"
    private var refuse: String? = null
    /** Ids of the old discussion's topics that hold comments. */
    private var old = setOf("work", "episode")
    private var order = "Aired"
    @After fun stop() = server.shutdown()

    private fun data(text: String) = MockResponse().setBody("""{"data":$text}""")
    private val signedIn = """{"accessToken":"fixture-access","refreshToken":"fixture-refresh","tokenType":"Bearer","expiresAt":"2099-01-01T00:00:00Z","refreshExpiresAt":"2099-02-01T00:00:00Z","author":{"id":"fixture","name":"Fixture"}}"""
    private val answers = object : Dispatcher() {
        override fun dispatch(request: RecordedRequest): MockResponse {
            val path = request.requestUrl!!.encodedPath; paths += path
            if (path in failFirst && count(path) == 1) return MockResponse().setResponseCode(503)
            return when {
                path == "/community/v2/capabilities" -> data("""{"enabled":true,"auth":["password","emby-exchange"],"mediaIdentity":"tmdb-aired","embyExchangeServerId":"$known","moderation":{"flagReasons":["spam"],"terms":{"version":"v1","url":"http://service.example/terms"}}}""")
                path == "/Users/user/Items/series" -> MockResponse().setBody("""{"Id":"series","Type":"Series","ProviderIds":{"Tmdb":"123"},"DisplayOrder":"$order"}""")
                path.endsWith("/auth/emby") -> data(signedIn)
                path.endsWith("/me") -> data("""{"author":{"id":"fixture","name":"Fixture"},"termsAcceptedVersion":"$accepted"}""")
                path.endsWith("/me/terms") -> { accepted = "v1"; data("{}") }
                path == "/community/v1/topics/resolve" -> data("""{"id":"old-${JSONObject(request.body.readUtf8()).getString("scope")}","title":"Old topic"}""")
                path.startsWith("/community/v1/topics/old-") -> data("""{"items":[${if (path.split('/')[4].removePrefix("old-") in old) """{"id":"past","body":"Old comment","state":"visible","replies":[]}""" else ""}],"nextCursor":null}""")
                path.endsWith("/topics/resolve") -> data("""{"id":"topic","title":"Fixture topic"}""")
                request.method == "GET" && path.endsWith("/replies") -> data("""{"items":[{"id":"r1","state":"visible"},{"id":"r2","state":"visible"}],"nextCursor":null}""")
                request.method == "POST" && (path.endsWith("/comments") || path.endsWith("/replies")) -> { bodies += JSONObject(request.body.readUtf8()); refuse?.let { MockResponse().setResponseCode(403).setBody("""{"error":{"code":"$it"}}""") } ?: data("""{"comment":{"id":"mine"},"replayed":false}""") }
                path.endsWith("/topics/topic/comments") -> {
                    val second = request.requestUrl!!.queryParameter("cursor") != null
                    data("""{"items":[{"id":"${if (second) "second" else "first"}","body":"Fixture comment","state":"visible","replies":[{"id":"r1","state":"visible"}],"repliesNextCursor":"more"}],"nextCursor":${if (second) "null" else "\"next\""}}""")
                }
                else -> MockResponse().setResponseCode(404)
            }
        }
    }
    private class Store(var text: String?) : CommunityTokenStore { override suspend fun read() = text; override suspend fun write(text: String?) { this.text = text } }
    private val episode = JSONObject("""{"Id":"episode","Type":"Episode","SeriesId":"series","ProviderIds":{},"ParentIndexNumber":1,"IndexNumber":2}""")
    /** New comments go to the public discussion; only this one, on the known server, still opens its old one, read only. */
    private val unnamed = JSONObject("""{"Id":"movie","Type":"Movie","Name":"Fixture movie","ProviderIds":{}}""")
    private fun TestScope.model(item: JSONObject = episode, trusted: Boolean = true): CommentsModel {
        server.dispatcher = answers; val origin = server.url("/").toString()
        val session = Session(origin, "user", "fixture-emby", "fixture-tv", if (trusted) known else "foreign"); val scope = CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler))
        val store = Store(JSONObject(signedIn).put("kind", if (trusted) "emby" else "password").toString())
        return CommentsModel(item, EmbyClient(session), CommunityClient(session, origin.trimEnd('/'), origin.trimEnd('/'), store, scope), scope)
    }
    private suspend fun CommentsModel.settled() = apply { withContext(kotlinx.coroutines.Dispatchers.IO) { repeat(500) { if (!loading && !sending && !lookingAtOld) return@withContext; delay(10) }; fail("still loading") } }
    private val CommentsModel.ids get() = comments.map { it.text("id") }

    @Test fun `a refresh recovers from a service that was away`() = runTest {
        failFirst += "/community/v2/capabilities"; val model = model()
        model.refresh(); model.settled()
        assertFalse(model.loadedComments); assertFalse(model.privateAvailable); assertEquals("评论服务暂不可用，请稍后重试。", model.problem)
        model.refresh(); model.settled()
        assertTrue(model.privateAvailable); assertEquals(CommunityChannel.PUBLIC, model.channel); assertFalse(model.readOnly); assertNull(model.problem); assertEquals(listOf("first"), model.ids)
        assertEquals(2, count("/community/v2/capabilities")); assertEquals(1, count("/community/v2/topics/topic/comments")); assertTrue(model.oldOffered)
    }
    @Test fun `a work nobody could name opens the known server's old discussion`() = runTest {
        val model = model(unnamed); model.refresh(); model.settled()
        assertEquals(CommunityChannel.PRIVATE, model.channel); assertTrue(model.loadedComments); assertTrue(model.readOnly); assertFalse("no other tab to come back to", model.oldOffered); assertFalse(model.publicPossible)
        model.draft = "Cannot be sent"; assertFalse(model.canWrite); assertNotNull(model.send())
        assertEquals(1, count("/community/v1/topics/old-work/comments")); assertEquals(0, count("/community/v2/topics/topic/comments"))
    }
    @Test fun `the old discussion is offered only where it holds a comment`() = runTest {
        old = emptySet(); val empty = model(); empty.refresh(); empty.settled()
        assertEquals(CommunityChannel.PUBLIC, empty.channel); assertTrue(empty.loadedComments); assertFalse(empty.oldOffered); assertTrue(empty.canWrite)
        old = setOf("work"); val some = model(); some.refresh(); some.settled()
        assertTrue(some.oldOffered); assertEquals("the tab shown stays", CommunityChannel.PUBLIC to "episode", some.channel to some.scopeName)
        some.select(CommunityChannel.PRIVATE); some.settled(); assertEquals("it opens where it holds something", "work", some.scopeName); assertTrue(some.readOnly); assertTrue(some.publicPossible); assertEquals(listOf("past"), some.ids)
        val foreign = model(trusted = false); paths.clear(); foreign.refresh(); foreign.settled(); assertFalse(foreign.oldOffered); assertTrue(paths.none { it.startsWith("/community/v1") })
    }
    @Test fun `the old discussion that does not answer is not offered, and holds up nothing`() = runTest {
        failFirst += "/community/v1/topics/resolve"; val model = model(); model.refresh(); model.settled()
        assertTrue(model.loadedComments); assertNull(model.problem); assertFalse(model.oldOffered)
        model.refresh(); model.settled(); assertTrue(model.oldOffered)
    }
    @Test fun `an episode without a number everybody agrees on opens the public comments of its work`() = runTest {
        order = "DVD"; val model = model(); model.refresh(); model.settled()
        assertEquals(CommunityChannel.PUBLIC to "work", model.channel to model.scopeName); assertTrue(model.canWrite); assertTrue(model.publicPossible); assertFalse(model.episodeOffered)
        model.select(CommunityChannel.PRIVATE); model.settled(); assertTrue(model.episodeOffered); model.select(scopeName = "episode"); model.settled(); assertTrue(model.readOnly)
        model.select(CommunityChannel.PUBLIC); model.settled(); assertEquals("work", model.scopeName); assertTrue(model.canWrite); assertNull(model.problem)
    }
    @Test fun `the series is asked for again when it failed`() = runTest {
        failFirst += "/Users/user/Items/series"; val model = model(trusted = false)
        model.refresh(); model.settled(); assertFalse(model.loadedComments)
        model.reply = JSONObject("""{"id":"target"}"""); model.draft = "Keep my draft"
        model.refresh(); model.settled()
        assertTrue(model.loadedComments); assertEquals("episode", model.scopeName); assertEquals("Keep my draft", model.draft); assertEquals("target", model.reply!!.text("id")); assertEquals(2, count("/Users/user/Items/series"))
    }
    @Test fun `every topic keeps its draft`() = runTest {
        val model = model(); model.refresh(); model.settled()
        model.draft = "Episode draft"; model.select(scopeName = "work"); model.settled()
        assertEquals("", model.draft); model.draft = "Work draft"
        model.more(); model.settled(); assertEquals(listOf("first", "second"), model.ids); assertNull(model.nextCursor)
        model.refresh(); model.settled(); assertEquals(listOf("first"), model.ids); assertEquals("next", model.nextCursor); assertEquals("Work draft", model.draft)
        model.select(CommunityChannel.PRIVATE, "episode"); model.settled(); assertEquals("", model.draft)
        model.select(CommunityChannel.PUBLIC, "episode"); model.settled(); assertEquals("Episode draft", model.draft)
        assertEquals(1, count("/community/v2/capabilities")); assertEquals(1, count("/Users/user/Items/series"))
    }
    @Test fun `a channel that was chosen stays`() = runTest {
        failFirst += "/community/v2/capabilities"; val model = model(unnamed)
        model.refresh(); model.settled(); model.select(CommunityChannel.PUBLIC); model.settled()
        assertEquals(CommunityChannel.PUBLIC, model.channel); assertTrue(model.privateAvailable); assertFalse(model.loadedComments); assertEquals("这部作品缺少可靠的 TMDB 信息，暂时不能发表评论。", model.problem)
    }
    @Test fun `more replies join the ones shown`() = runTest {
        val model = model(); model.refresh(); model.settled(); model.moreReplies("first"); model.settled()
        assertEquals(listOf("r1", "r2"), model.comments[0].objects("replies").map { it.text("id") }); assertNull(model.comments[0].text("repliesNextCursor"))
    }
    @Test fun `what was sent is gone from the draft, and as many comments as before are read again`() = runTest {
        val model = model(); val said = mutableListOf<String>(); model.said = said::add
        model.refresh(); model.settled(); model.more(); model.settled()
        model.draft = " Hello "; assertNull(model.send()); model.settled()
        assertEquals("Hello", bodies.single().getString("body")); assertEquals("", model.draft); assertEquals(listOf("已发送"), said); assertEquals(listOf("first", "second"), model.ids)
    }
    @Test fun `answers that were opened stay open after one's own`() = runTest {
        val model = model(); model.refresh(); model.settled()
        model.reply = model.comments[0].objects("replies")[0].with("rootId" to "first"); model.draft = "Yes"; assertNull(model.send()); model.settled()
        assertEquals("mine", model.landed); assertEquals("r1", bodies.single().getString("replyToId")); assertEquals(listOf("r1", "r2"), model.comments[0].objects("replies").map { it.text("id") })
        model.refresh(); model.settled(); assertEquals(1, model.comments[0].objects("replies").size)
    }
    @Test fun `a refused text stays, and the terms are asked for`() = runTest {
        val model = model(); model.refresh(); model.settled()
        refuse = "TERMS_NOT_ACCEPTED"; model.draft = "Hello"
        assertEquals("发言前请先阅读并同意使用条款。", model.send()); assertTrue(model.termsRequired); assertEquals("Hello", model.draft)
        refuse = null; assertNull(model.acceptTerms()); assertNull(model.send())
        assertEquals(bodies[0].getString("clientRequestId"), bodies[1].getString("clientRequestId")); assertEquals(1, count("/community/v2/me/terms"))
    }
    @Test fun `terms that were not agreed to come before the first post`() = runTest {
        accepted = ""; val model = model(); model.refresh(); model.settled()
        assertTrue(model.termsRequired); assertFalse(model.canWrite); assertTrue(model.loadedComments)
        assertNull(model.acceptTerms()); model.settled(); assertTrue(model.canWrite)
    }
    @Test fun `without a sign-in the comments ask for one`() = runTest {
        val model = model(trusted = false); model.refresh(); model.settled(); assertTrue(model.loadedComments); assertEquals("Fixture", model.name)
        assertNull(model.logout()); assertTrue(model.loginRequired); assertTrue(model.comments.isEmpty())
        model.refresh(); model.settled(); assertTrue(model.loginRequired); assertEquals("请先登录评论账号。", model.problem)
    }
    @Test fun `where comments are possible at all`() {
        fun session(id: String?, kind: ServerKind = ServerKind.EMBY) = Session("http://a/", "u", "t", "d", id, kind)
        val foreign = session("foreign"); val some = session("11111111111111111111111111111111")
        assertTrue(CommentsModel.possible(episode, foreign)); assertFalse(CommentsModel.possible(unnamed, foreign)); assertTrue(CommentsModel.possible(unnamed, some)); assertFalse(CommentsModel.possible(unnamed, session("11111111111111111111111111111111", ServerKind.JELLYFIN)))
        assertTrue(CommentsModel.possible(unnamed.with("ProviderIds" to null), foreign)); assertTrue(CommentsModel.possible(unnamed.with("ProviderIds" to JSONObject("""{"Tmdb":"7"}""")), foreign))
        assertFalse(CommentsModel.possible(JSONObject("""{"Id":"1","Type":"BoxSet"}"""), some)); assertFalse(CommentsModel.possible(JSONObject("""{"Id":"1","Type":"Episode"}"""), foreign))
    }
    @Test fun `withheld texts stay withheld`() {
        fun text(json: String) = CommentsModel.text(JSONObject(json))
        assertEquals("回复 @林晚：好", text("""{"state":"visible","body":"好","replyToAuthor":{"name":"林晚"}}""")); assertEquals("你已举报这条评论", text("""{"state":"visible","body":"好","viewerFlagged":true}"""))
        assertEquals("你已屏蔽此用户的评论", text("""{"state":"blocked_by_viewer","body":"好"}""")); assertEquals("评论已删除", text("""{"state":"deleted","body":"好"}""")); assertEquals("好\n（内容待审核，仅你可见）", text("""{"state":"pending_review","body":"好"}"""))
        assertEquals("已注销用户", CommentsModel.author(JSONObject("""{"author":null}"""))); assertEquals("已屏蔽的用户", CommentsModel.author(JSONObject("""{"state":"blocked_by_viewer"}""")))
    }
}
