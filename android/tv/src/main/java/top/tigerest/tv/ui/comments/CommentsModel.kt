package top.tigerest.tv.ui.comments

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.tv.core.*
import top.tigerest.tv.core.community.CommunityChannel
import top.tigerest.tv.core.community.CommunityClient
import top.tigerest.tv.core.community.CommunityException
import java.util.UUID
import kotlin.coroutines.coroutineContext

/**
 * What the comments under one work or episode show, without a view (TVCommentsModel of the Apple TV). Reading may be
 * overtaken by another reading; one change at a time is sent, and none is given up for a reading.
 */
class CommentsModel(private var item: JSONObject, private val emby: EmbyClient, private val community: CommunityClient, private val scope: CoroutineScope) {
    /** Something to draw anew. */
    var changed: () -> Unit = {}
    /** How a change went, in words: the viewer may be far from the line at the top. */
    var said: (String) -> Unit = {}

    val isEpisode = item.itemType == "Episode"
    var channel = CommunityChannel.PUBLIC; private set
    var scopeName = if (isEpisode) EPISODE else WORK; private set
    var privateAvailable = false; private set
    /** The public discussion can name this work, so there is a place to write. Known once the work's identity is. */
    var publicPossible = true; private set
    /** The public discussion can name this episode by itself, too. */
    var episodePossible = isEpisode; private set
    /** Under which of the names the known server's old discussion holds any comment; null until somebody looked. */
    private var old: Set<String>? = null
    /** The old discussion is worth a tab: there is something in it to read, and another one to come back to. */
    val oldOffered get() = publicPossible && (channel == CommunityChannel.PRIVATE || !old.isNullOrEmpty())
    internal val lookingAtOld get() = looking?.isActive == true
    /** The episode has comments of its own in the discussion shown, or can have. */
    val episodeOffered get() = isEpisode && (episodePossible || channel == CommunityChannel.PRIVATE)
    var comments: List<JSONObject> = emptyList(); private set
    var nextCursor: String? = null; private set
    var title = ""; private set
    /** Why there is nothing, or nothing new. */
    var problem: String? = null; private set
    var loading = false; private set
    var sending = false; private set
    var loadedComments = false; private set
    var loginRequired = false; private set
    var termsRequired = false; private set
    var left = false; private set
    var me = JSONObject(); private set
    var moderation = JSONObject(); private set
    var terms: JSONObject? = null; private set
    var blocked: List<JSONObject> = emptyList(); private set
    var blockedCursor: String? = null; private set

    private val drafts = HashMap<String, String>()
    private val targets = HashMap<String, JSONObject?>()
    private val place get() = "$channel:$scopeName"
    private val written get() = place + ":" + reply?.text("id").orEmpty()
    /** The comment that is answered; null for a comment of its own. */
    var reply: JSONObject? get() = targets[place]; set(value) { targets[place] = value }
    /** What is being written; every channel, topic and answered comment keeps its own. */
    var draft: String get() = drafts[written].orEmpty(); set(value) { drafts[written] = value }

    /** The viewer's own comment that was sent last, until somebody looked at it. */
    var landed: String? = null
    private var answered: String? = null
    private var discovered = false
    private var selected = false
    private var series: JSONObject? = null
    private var topic: JSONObject? = null
    private var reading: Job? = null
    private var looking: Job? = null
    private val reports = HashMap<String, String>()
    private val itemId = item.itemId

    /** The service takes no more posts to the known server's own discussion: it is only read. */
    val readOnly get() = channel == CommunityChannel.PRIVATE
    val muted get() = me.flag("muted") == true
    val canWrite get() = !readOnly && !loginRequired && !left && !termsRequired && !muted && topic?.text("id") != null
    val hasPassword get() = me.child("account")?.text("authKind") == "password"
    val canDeleteAccount get() = me.child("account")?.text("authKind")?.let { it in moderation.child("accountDeletion")?.texts("authKinds").orEmpty() } == true
    val name get() = me.child("author")?.words("name")

    fun select(channel: CommunityChannel = this.channel, scopeName: String = this.scopeName) {
        selected = true
        // Another discussion opens where it has something, or takes something.
        val scopeName = if (channel == this.channel) scopeName else if (channel == CommunityChannel.PRIVATE) old?.let { if (scopeName in it) scopeName else it.firstOrNull() } ?: scopeName else if (scopeName == EPISODE && !episodePossible) WORK else scopeName
        if (channel == this.channel && scopeName == this.scopeName && loadedComments) return
        this.channel = channel; this.scopeName = scopeName; comments = emptyList(); nextCursor = null; topic = null; me = JSONObject(); loadedComments = false; title = ""
        refresh()
    }
    fun refresh() = read { load(0) }
    fun more() { if (nextCursor != null && !loading) read { append() } }

    /** Reads the first page anew, and as many more as it takes to have [atLeast] comments again. The answers under [open] are read to their end. */
    private suspend fun load(atLeast: Int, open: List<String> = emptyList()) {
        // A failed step before the comments is tried again by a refresh or another channel.
        if (!discovered) {
            privateAvailable = community.privateAvailable(); moderation = community.moderation(); terms = community.terms(); discovered = true
            // A card of a list may come without the work's identity.
            if (!item.has("ProviderIds")) item = emby.item(itemId)
        }
        if (channel == CommunityChannel.PUBLIC && series == null && item.itemType in PARTS) item.text("SeriesId")?.let { series = emby.item(it) }
        // Every new comment goes to the public discussion, to the work's when the episode has no number everybody agrees on.
        // Only a work without a reliable identity still shows the known server's old one.
        if (channel == CommunityChannel.PUBLIC) {
            publicPossible = named(WORK); episodePossible = isEpisode && named(EPISODE)
            if (!selected && !publicPossible && privateAvailable) channel = CommunityChannel.PRIVATE
            else if (!selected && publicPossible && scopeName == EPISODE && !episodePossible) scopeName = WORK
        }
        val me = community.me(channel); val topic = community.resolve(item, series, scopeName, channel)
        val id = topic.text("id") ?: throw CommunityException("NETWORK_UNAVAILABLE")
        var rows = emptyList<JSONObject>(); var cursor: String? = null
        for (page in 0 until 5) {
            val answer = community.comments(id, itemId, channel, cursor)
            rows = merged(rows, answer.objects("items")); cursor = answer.text("nextCursor")
            if (cursor == null || rows.size >= atLeast) break
        }
        for (root in open) for (page in 0 until 5) rows = withReplies(rows, root, rows.firstOrNull { it.text("id") == root }?.text("repliesNextCursor") ?: break)
        this.me = me; this.topic = topic; title = topic.words("title") ?: item.itemName; loginRequired = false; left = false
        termsRequired = channel == CommunityChannel.PUBLIC && terms.let { it != null && me.text("termsAcceptedVersion") != it.text("version") }
        comments = rows; nextCursor = cursor; loadedComments = true
    }
    private fun named(scopeName: String) = runCatching { CommunityClient.mediaIdentity(item, series, scopeName) }.isSuccess
    /** Whether the old discussion holds anything, asked quietly once the public one is there. Without an answer it is asked again with the next reading. */
    private fun lookAtOld() {
        if (!discovered || !privateAvailable || !publicPossible || old != null || channel != CommunityChannel.PUBLIC || looking?.isActive == true) return
        looking = scope.launch {
            val found = LinkedHashSet<String>()
            try {
                for (name in if (isEpisode) listOf(EPISODE, WORK) else listOf(WORK)) {
                    val id = community.resolve(item, series, name, CommunityChannel.PRIVATE).text("id") ?: return@launch
                    if (community.comments(id, itemId, CommunityChannel.PRIVATE).objects("items").isNotEmpty()) found += name
                }
            } catch (_: Exception) { coroutineContext.ensureActive(); return@launch }
            old = found; if (found.isNotEmpty()) changed()
        }
    }
    private suspend fun append() {
        val answer = community.comments(topic?.text("id") ?: return, itemId, channel, nextCursor)
        comments = merged(comments, answer.objects("items")); nextCursor = answer.text("nextCursor")
    }
    fun moreReplies(rootId: String) {
        val cursor = comments.firstOrNull { it.text("id") == rootId }?.text("repliesNextCursor") ?: return
        if (loading) return
        read { comments = withReplies(comments, rootId, cursor) }
    }
    private suspend fun withReplies(comments: List<JSONObject>, rootId: String, cursor: String): List<JSONObject> {
        val answer = community.replies(rootId, itemId, channel, cursor)
        return comments.map { if (it.text("id") != rootId) it else it.with("replies" to JSONArray(merged(it.objects("replies"), answer.objects("items"))), "repliesNextCursor" to answer.text("nextCursor")) }
    }
    private fun merged(before: List<JSONObject>, more: List<JSONObject>) = (before + more).distinctBy { it.text("id") }

    /** Sends the draft. Answers null when it is there, else why it is not; sending the same text again cannot post it twice. */
    suspend fun send(): String? {
        val id = topic?.text("id"); val text = draft; val target = reply; val place = place; val written = written
        if (!canWrite || id == null || text.isBlank()) return "现在不能发送，请返回后刷新评论。"
        return change("已发送") {
            try { landed = community.send(id, itemId, channel, text, target).child("comment")?.text("id"); target?.run { answered = text("rootId") ?: text("id") } }
            catch (error: CommunityException) { if (error.needsTerms) termsRequired = true; throw error }
            drafts.remove(written); targets.remove(place)
        }
    }
    suspend fun remove(comment: JSONObject) = change("已删除") { community.remove(comment.text("id").orEmpty(), itemId, channel) }
    suspend fun acceptTerms(): String? {
        val version = terms?.text("version") ?: return null
        return change("已同意使用条款。") {
            try { community.acceptTerms(version) } catch (error: CommunityException) { terms = community.terms(); throw error }
            termsRequired = false
        }
    }
    suspend fun termsText(): String = community.termsText()
    suspend fun report(comment: JSONObject, reason: String): String? {
        val id = comment.text("id").orEmpty(); val key = "$id|$reason"
        // The same report sent again keeps its id.
        val request = reports.getOrPut(key) { UUID.randomUUID().toString() }
        return change("已收到举报，管理员会在 24 小时内处理。") { community.flag(id, reason, request); reports.remove(key) }
    }
    suspend fun block(author: JSONObject) = change("已屏蔽 ${author.words("name") ?: "该用户"}。") { community.block(author.text("id").orEmpty()) }
    suspend fun unblock(author: JSONObject) = change("已解除屏蔽。") { community.unblock(author.text("id").orEmpty()); blocked = blocked.filter { it.child("author")?.text("id") != author.text("id") } }
    /** The people whose comments are not shown, page by page. */
    suspend fun loadBlocked(first: Boolean): String? = change(null, reload = false) {
        val answer = community.blocks(if (first) null else blockedCursor)
        blocked = (if (first) emptyList() else blocked) + answer.objects("items"); blockedCursor = answer.text("nextCursor")
    }
    suspend fun login(username: String, password: String) = change("已登录评论账号。") { signedOut(); community.login(username, password); loginRequired = false }
    suspend fun logout() = change("已退出评论账号。", reload = false) { community.logout(); signedOut(); loginRequired = true }
    suspend fun rejoin() = change("已重新加入公共评论。") { community.rejoin(); left = false }
    suspend fun deleteAccount(password: String?) = change(null, reload = false) {
        community.deleteAccount(password); signedOut(); left = community.left; loginRequired = !left
        said("评论账号已注销。" + if (left) "不会自动重新加入。" else "")
    }
    private fun signedOut() { me = JSONObject(); topic = null; comments = emptyList(); nextCursor = null; loadedComments = false; drafts.clear(); targets.clear() }

    private fun read(work: suspend () -> Unit) {
        reading?.cancel()
        loading = true; problem = null; changed()
        val own = scope.launch(start = kotlinx.coroutines.CoroutineStart.LAZY) {
            try { work() } catch (error: Exception) { coroutineContext.ensureActive(); problem = noted(error) }
        }
        reading = own
        own.invokeOnCompletion { ended -> if (reading === own) { reading = null; loading = false; changed(); if (ended == null) lookAtOld() } }
        own.start()
    }
    /** Runs in the panel's own scope: a page that asked for it and is left does not end it. */
    private suspend fun change(done: String?, reload: Boolean = true, work: suspend () -> Unit): String? {
        if (sending) return "上一项操作还没有完成，请稍候。"
        val answer = CompletableDeferred<String?>()
        sending = true; changed()
        scope.launch {
            val failed = try { work(); null } catch (error: Exception) { coroutineContext.ensureActive(); noted(error) }
            sending = false
            if (failed == null) done?.let(said)
            answer.complete(failed)
            // What was written is not made to look failed by the reading after it.
            if (failed == null && reload) { val count = comments.size; val open = unfolded(); read { load(count, open) } } else changed()
        }.invokeOnCompletion { ended -> if (ended != null) { sending = false; answer.complete("操作已中断。") } }
        return answer.await()
    }
    /** The comments whose answers were all asked for, and the one that was just answered: they stay open when the list is read anew. */
    private fun unfolded(): List<String> = (listOfNotNull(answered) + comments.filter { it.objects("replies").size > FOLDED }.mapNotNull { it.text("id") }).distinct().take(5).also { answered = null }
    private fun noted(error: Exception): String {
        if (error is CommunityException) {
            if (error.code == "COMMUNITY_LEFT") left = true
            if (error.needsLogin && channel == CommunityChannel.PUBLIC) { loginRequired = true; loadedComments = false; comments = emptyList(); nextCursor = null }
        }
        return when (error) {
            is CommunityException, is ServerException -> error.message!!
            is CancellationException -> "评论账号已经变更，请刷新评论。"
            else -> "评论操作失败，请稍后重试。"
        }
    }

    companion object {
        const val WORK = "work"; const val EPISODE = "episode"
        /** So many answers come with a comment. */
        private const val FOLDED = 3
        private val PARTS = setOf("Season", "Episode")
        /** Whether there can be comments under [item] at all, as far as that is known without asking anybody. */
        fun possible(item: JSONObject, session: Session): Boolean {
            if (item.itemId.isEmpty() || item.itemType !in setOf("Movie", "Series", "Season", "Episode")) return false
            // Only an Emby server has an id the service may know.
            if (session.kind == ServerKind.EMBY && top.tigerest.theater.CommunityBridgePolicy.guid(session.serverId.orEmpty()).isNotEmpty()) return true
            return if (item.itemType in PARTS) item.text("SeriesId") != null else !item.has("ProviderIds") || CommunityClient.tmdb(item) != null
        }
        /** What a comment says to this viewer. Withheld text stays withheld. */
        fun text(comment: JSONObject): String {
            val target = comment.child("replyToAuthor")?.words("name")?.let { "回复 @$it：" } ?: if (comment.text("replyToState") == "blocked_by_viewer") "回复已屏蔽用户：" else ""
            return when (comment.text("state")) {
                "visible" -> if (comment.flag("viewerFlagged") == true) "你已举报这条评论" else target + comment.text("body").orEmpty()
                "pending_review" -> comment.text("body")?.let { "$target$it\n（内容待审核，仅你可见）" } ?: "内容待审核"
                "blocked_by_viewer" -> "你已屏蔽此用户的评论"
                else -> "评论已删除"
            }
        }
        fun author(comment: JSONObject): String = comment.child("author")?.words("name") ?: if (comment.text("state") == "blocked_by_viewer") "已屏蔽的用户" else "已注销用户"
    }
}
