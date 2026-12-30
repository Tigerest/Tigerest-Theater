package top.tigerest.tv.core.community

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.core.*
import java.util.UUID
import kotlin.coroutines.coroutineContext

/** The kinds of trouble the service knows, each with what is most often wrong: a remote control is no keyboard. */
enum class FaultKind(val id: String, val title: String, val texts: List<String>) {
    PLAYBACK("playback_error", "播放错误", listOf("视频打不开，提示无法播放", "一直在加载，很久没有画面", "有声音，没有画面", "有画面，没有声音", "画面卡顿、掉帧", "声音和画面对不上", "颜色不对：发灰、太暗或太亮", "播放中途自己停了")),
    MISSING("subtitle_missing", "字幕缺失", listOf("选了字幕，画面上不显示", "没有中文字幕", "缺少需要的字幕")),
    WRONG("subtitle_error", "字幕错误", listOf("字幕和声音对不上", "字幕不是这部作品的", "字幕乱码或缺字", "字幕的大小或位置不对")),
    OTHER("other", "其他问题", listOf("弹幕不对，或者没有弹幕", "片名、海报或简介不对", "遥控器的按键没有反应", "应用卡住或自己退出"));
    companion object { fun title(id: String?) = entries.firstOrNull { it.id == id }?.title ?: OTHER.title }
}

/** What a report is about. Without an [item] the viewer has to say. */
data class FaultSubject(val item: JSONObject?, /** Seconds. */ val position: Double? = null, val sourceId: String? = null, val subtitle: Int? = null)

/**
 * One report on its way to the people who run the known server: private, tied to a work and to the media server's own
 * sign-in; the public comment accounts cannot make one. The log goes after it as a file of its own: that it did not get
 * there never makes the report look lost. [snapshot] is the log of the moment the viewer asked for this page; a slow box takes a while to put it together.
 */
class FaultReport(private val community: CommunityClient, subject: FaultSubject, private val snapshot: Deferred<JSONObject?>, private val version: String, private val platform: String, private val scope: CoroutineScope) {
    enum class Stage { WRITING, SENDING, SENT }
    enum class Log { NONE, SENDING, SENT, /** Can be tried again. */ FAILED, LOST }
    var changed: () -> Unit = {}
    var subject = subject; private set
    var kind: FaultKind? = null; private set
    private var text = ""
    var more = ""; private set
    var withLog = true; private set
    /** Still being put together; null when there is none. */
    var gathering = true; private set
    var logText: String? = null; private set
    var stage = Stage.WRITING; private set
    var log = Log.NONE; private set
    /** Why it was not sent, or why the log was not. */
    var problem: String? = null; private set
    /** The media server's sign-in is not taken any more: the viewer has to sign in there again. */
    var needsLogin = false; private set
    /** The viewer named no work: the service wants one all the same, so another one carries the report and the words say so. */
    var general = false; private set

    /** An unanswered attempt sent again with the same words is the same report. */
    private var attempt: Pair<String, String>? = null
    private var reportId: String? = null
    private var file: JSONObject? = null

    init { scope.launch { logText = gathered()?.words("logText"); gathering = false; if (logText == null) withLog = false; changed() } }
    private suspend fun gathered() = try { snapshot.await() } catch (_: Exception) { coroutineContext.ensureActive(); null }

    val description: String get() = listOf(if (general) GENERAL else "", text, more).filter { it.isNotBlank() }.joinToString("\n").trim()
    val ready get() = stage == Stage.WRITING && kind != null && subject.item != null && description.codePointCount(0, description.length) >= 3

    /** What became of it, for a viewer who has left its page; null as long as that is open. */
    val outcome: String? get() = when {
        stage == Stage.WRITING -> problem?.let { "刚才的报错没有提交成功，请从「上报问题」再报一次。" }
        stage == Stage.SENDING || log == Log.SENDING || withLog && log == Log.NONE -> null
        problem != null -> "报错已提交，但诊断日志没有附上。"
        else -> "报错已提交。"
    }
    /** The one to write now: this one until it goes out, then another about the same; what was sent goes its own way. */
    fun current(snapshot: () -> Deferred<JSONObject?>): FaultReport =
        if (stage == Stage.WRITING) this else FaultReport(community, subject, snapshot(), version, platform, scope).also { it.general = general }

    fun choose(kind: FaultKind, text: String) { if (stage != Stage.WRITING) return; this.kind = kind; this.text = text; problem = null; changed() }
    fun write(words: String) { if (stage != Stage.WRITING) return; more = words.trim().take(MAX_WORDS); problem = null; changed() }
    fun attach(on: Boolean) { if (stage != Stage.WRITING) return; withLog = on && (gathering || logText != null); changed() }
    fun about(item: JSONObject, general: Boolean = false) { if (stage != Stage.WRITING) return; subject = FaultSubject(item); this.general = general; problem = null; changed() }

    /** What goes to the service besides the words and the log. */
    fun context(): JSONObject = JSONObject().put("platform", platform).put("clientVersion", version).also { context ->
        if (general) return@also
        subject.position?.takeIf { it.isFinite() && it >= 0 }?.let { context.put("positionSeconds", Math.round(it.coerceAtMost(MAX_SECONDS) * 10) / 10.0) }
        subject.sourceId?.takeIf { it.length in 1..128 }?.let { context.put("mediaSourceId", it) }
        subject.subtitle?.takeIf { it in -1..1000 }?.let { context.put("subtitleStreamIndex", it) }
    }

    fun send() {
        val item = subject.item; val kind = kind
        if (!ready || item == null || kind == null) return
        val body = JSONObject().put("itemId", item.itemId).put("category", kind.id).put("description", description).put("context", context())
        val id = attempt?.takeIf { it.first == body.toString() }?.second ?: UUID.randomUUID().toString().also { attempt = body.toString() to it }
        stage = Stage.SENDING; problem = null; needsLogin = false; changed()
        scope.launch {
            try {
                reportId = community.report(body.with("clientRequestId" to id)).child("report")?.text("id")
                stage = Stage.SENT
            } catch (error: Exception) { coroutineContext.ensureActive(); stage = Stage.WRITING; problem = words(error); needsLogin = (error as? CommunityException)?.status == 401 }
            changed()
            if (stage == Stage.SENT && withLog) { log = Log.SENDING; changed(); file = gathered()?.let(::attachment); upload() }
        }
    }
    fun retryLog() { if (log == Log.FAILED) scope.launch { upload() } }
    private fun attachment(from: JSONObject, text: String = from.text("logText").orEmpty(), truncated: Boolean = from.flag("truncated") == true): JSONObject? =
        if (text.isBlank()) null else JSONObject().put("clientRequestId", UUID.randomUUID().toString()).put("capturedAt", from.text("capturedAt")).put("truncated", truncated).put("logText", text)
    private suspend fun upload() {
        val report = reportId
        if (report == null || file == null) { log = Log.LOST; problem = "这次没有可用的日志。"; changed(); return }
        log = Log.SENDING; problem = null; changed()
        for (shorter in 0..3) {
            val sending = file ?: break
            try { community.attachLog(report, sending); log = Log.SENT; file = null; break }
            catch (error: Exception) {
                coroutineContext.ensureActive()
                val status = (error as? CommunityException)?.status ?: 0
                // The service measures it again after hiding what is private; its newer half goes instead.
                val half = if (status == 413 && shorter < 3) newerHalf(sending) else null
                if (half != null) { file = half; continue }
                problem = if (status == 429) words(error) else "日志没有送到。"
                log = if (status == 0 || status == 429 || status >= 500) Log.FAILED else Log.LOST
                break
            }
        }
        changed()
    }
    private fun newerHalf(sent: JSONObject): JSONObject? {
        val text = sent.text("logText").orEmpty(); val cut = text.indexOf('\n', text.length / 2)
        return if (text.length < 4096 || cut < 0 || cut >= text.length - 1) null else attachment(sent, text.substring(cut + 1), truncated = true)
    }

    companion object {
        /** Beside the ready words the service takes 2000 characters in all. */
        const val MAX_WORDS = 1900
        private const val MAX_SECONDS = 604_800.0
        fun words(error: Exception): String = when {
            error !is CommunityException -> "报错没有提交，请稍后重试。"
            error.status == 429 -> error.message!!
            error.status == 401 -> "媒体服务器的登录已经失效，请重新登录服务器后再上报。"
            error.code == "SERVER_NOT_ALLOWED" -> UNAVAILABLE
            error.status == 404 || error.status == 403 -> "服务器上找不到这部作品，或者当前用户不能访问它。"
            error.code == "IDEMPOTENCY_CONFLICT" -> "内容已经变更，请返回后重新填写。"
            error.code == "INVALID_REQUEST" -> "内容没有被接受，请换一种写法后重试。"
            else -> "连不上报错服务，报错没有提交。请检查网络后重试。"
        }
        const val UNAVAILABLE = "当前服务器不能直接上报。媒体的问题请告诉这个服务器的管理员；应用的问题请到 GitHub 的 Tigerest/Tigerest-Theater 提交 Issue，附上「设置 → 诊断与关于 → 诊断日志」的照片。"
        /** The state of one of the viewer's own reports, in words. */
        fun state(report: JSONObject) = if (report.text("status") == "resolved") "已修复" else "待处理"
        /** At the head of a report that is about no work in particular. */
        private const val GENERAL = "（和具体作品无关）"
        /** What the viewer wrote, without that. */
        fun text(report: JSONObject) = report.words("description").orEmpty().removePrefix(GENERAL).trim()
        /** 《名字》第 1 季 第 2 集, as far as it is known. */
        fun work(report: JSONObject): String {
            if (report.text("description")?.startsWith(GENERAL) == true) return "和具体作品无关"
            val place = report.child("location") ?: return "作品已不可访问"
            val name = place.words("workTitle") ?: place.words("title") ?: "未命名作品"
            return listOfNotNull(name, place.whole("seasonNumber")?.let { "第 $it 季" }, place.whole("episodeNumber")?.let { "第 $it 集" }).joinToString(" ")
        }
    }
}
