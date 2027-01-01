package top.tigerest.tv.ui.report

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.theater.BuildConfig
import top.tigerest.tv.core.*
import top.tigerest.tv.core.community.*
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.comments.Community
import top.tigerest.tv.ui.player.PanelPage
import top.tigerest.tv.ui.player.Row
import top.tigerest.tv.ui.player.SidePanel
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * 上报问题 as pages of a panel, over a film or on a page of its own: what is wrong, chosen from ready words; what will be
 * sent; that it was. [subject] is what plays; without it the viewer says first what it is about.
 */
class ReportFlow(private val host: Host, private val panel: SidePanel, subject: FaultSubject) {
    private val model = host.model
    private val community = Community.client(model)
    // Sent to its end, also when the viewer leaves the page the moment after.
    private var report = community?.let { FaultReport(it, subject, snapshot(), BuildConfig.VERSION_NAME, BuildConfig.CLIENT_PLATFORM, model.scope).also(::follow) }
    /** The page that shows how far [report] is. */
    private var checking: PanelPage? = null
    private fun snapshot() = model.scope.async(Dispatchers.Default) { DeviceFacts.snapshot(host.activity.applicationContext) }
    private fun follow(report: FaultReport) {
        var step: Any? = null; var told: FaultReport.Stage? = null; var said: String? = null
        fun say() { report.outcome?.takeIf { it != said }?.let { said = it; host.notice(it) } }
        report.changed = {
            val now = report.stage to report.log; val turned = now != step; step = now
            if (report === this.report && checking != null && panel.top === checking) {
                told = report.stage; said = null
                if (turned) panel.restart() else panel.refresh()
                // An answer that came the very moment the viewer left was not read.
                if (turned) model.scope.launch { delay(READ_MS); if (!panel.holds(checking)) { told = null; say() } }
            } else {
                panel.refresh()
                // The viewer is somewhere else by now. That it was sent is said once, here or on its page.
                if (turned && !(told == FaultReport.Stage.SENT && report.problem == null)) say()
            }
        }
    }
    /** What is chosen after a report went out is another one. */
    private fun writing(): FaultReport? { report = report?.let { old -> old.current(::snapshot).also { if (it !== old) follow(it) } }; return report }
    /** null while it is asked. */
    private var possible: Boolean? = if (community == null) false else null
    private var problem: String? = null

    init { ask() }
    private fun ask() {
        val community = community ?: return
        possible = null; problem = null; panel.refresh()
        model.scope.launch {
            try { possible = community.privateAvailable() } catch (error: CancellationException) { throw error } catch (_: Exception) { problem = "连不上报错服务，请检查网络后重试。" }
            panel.refresh()
        }
    }
    /** What stands in the way of a report, as the lines of a page; null when nothing does. */
    private fun obstacle(): List<Row>? = when {
        problem != null -> listOf(Row("problem", problem!!, kind = Row.Kind.READ), Row("again", "重试") { ask() })
        possible == null -> listOf(Row("busy", "正在连接报错服务…", kind = Row.Kind.BUSY))
        possible == false -> listOf(Row("closed", FaultReport.UNAVAILABLE, kind = Row.Kind.READ))
        else -> null
    }

    fun start(): PanelPage = if (report?.subject?.item?.itemType in WORKS) kinds() else works()

    private fun works(): PanelPage {
        var items: List<JSONObject>? = null; var failed: String? = null
        val client = model.client.value
        fun load() {
            failed = null; items = null
            model.scope.launch {
                try {
                    val recent = lastPlayed(client!!)
                    // The service wants a work of the library for every report; without a history any will do.
                    items = recent.ifEmpty { client.items(mapOf("Recursive" to "true", "IncludeItemTypes" to "Movie,Series", "Limit" to "1")).items }
                } catch (error: CancellationException) { throw error } catch (error: Exception) { failed = (error as? ServerException)?.message ?: "暂时读不到最近看过的作品。" }
                panel.refresh()
            }
        }
        if (client != null) load()
        return PanelPage(TITLE) {
            obstacle()?.let { return@PanelPage it }
            failed?.let { return@PanelPage listOf(Row("failed", it, kind = Row.Kind.READ), Row("reload", "重试") { load(); panel.refresh() }) }
            val list = items ?: return@PanelPage listOf(Row("busy", "正在读取最近看过的作品…", kind = Row.Kind.BUSY))
            if (list.isEmpty()) return@PanelPage listOf(Row("empty", "媒体库里还没有作品，暂时不能上报。", kind = Row.Kind.READ))
            buildList {
                add(Row("which", "哪部作品出了问题？", kind = Row.Kind.HEAD))
                add(Row("general", "和具体作品无关", "应用、遥控器、整个媒体库的问题") { writing()?.about(list.first(), general = true); panel.push(kinds()) })
                add(Row("recent", "最近看过", kind = Row.Kind.HEAD))
                list.forEach { item -> add(Row("w${item.itemId}", workName(item), item.words("SeriesName")?.let { label(item) }) { writing()?.about(item); panel.push(kinds()) }) }
                add(Row("other", "别的作品：播放它，按下键打开菜单，再选「上报问题」。", kind = Row.Kind.TEXT))
            }
        }
    }

    private fun kinds() = PanelPage(TITLE) {
        obstacle()?.let { return@PanelPage it }
        buildList {
            for (kind in FaultKind.entries) {
                add(Row("h${kind.id}", kind.title, kind = Row.Kind.HEAD))
                kind.texts.forEachIndexed { at, text -> add(Row("${kind.id}$at", text) { writing()?.choose(kind, text); panel.push(check()) }) }
            }
            add(Row("own", "都不是，自己写") { writing()?.choose(FaultKind.OTHER, ""); panel.push(check()); panel.push(words()) })
        }
    }

    /** What will be sent, before it is; the same page says afterwards what became of it. */
    private fun check() = PanelPage("确认内容", start = { val report = report; when { report?.needsLogin == true -> "login"; report?.stage != FaultReport.Stage.SENT -> "send"; report.log == FaultReport.Log.FAILED -> "retry"; else -> "done" } }) {
        val report = report ?: return@PanelPage emptyList()
        when (report.stage) {
            FaultReport.Stage.SENDING -> listOf(Row("busy", "正在提交…", kind = Row.Kind.BUSY))
            FaultReport.Stage.SENT -> sent(report)
            FaultReport.Stage.WRITING -> buildList {
                val item = report.subject.item
                add(Row("what", "将发送给服务器的管理员", kind = Row.Kind.HEAD))
                if (!report.general && item != null) add(Row("work", listOfNotNull(workName(item), item.words("SeriesName")?.let { label(item) }, report.subject.position?.takeIf { it >= 1 }?.let { "播放到 ${ItemText.clock(it)}" }).joinToString("\n"), kind = Row.Kind.TEXT))
                add(Row("words", "${report.kind?.title}：${report.description.ifEmpty { "还没有写" }}", kind = Row.Kind.TEXT))
                add(Row("device", "设备：${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}，应用版本 ${BuildConfig.VERSION_NAME}", kind = Row.Kind.TEXT))
                add(Row("more", if (report.more.isEmpty()) "补充说明" else "修改补充说明", if (report.more.isEmpty()) "可以不写" else null) { panel.push(words()) })
                val log = report.logText
                add(Row("log", "附带诊断日志", when { report.gathering -> "正在整理…"; log == null -> "现在没有可用的日志"; else -> "最近 10 分钟的播放记录和设备能力，已去掉服务器地址和登录信息，只有你和管理员能看" }, mark = report.withLog) { report.attach(!report.withLog) })
                if (log != null && report.withLog) add(Row("read", "查看日志内容") { panel.push(logPage(log)) })
                report.problem?.let { add(Row("problem", it, kind = Row.Kind.READ)) }
                if (report.needsLogin) add(Row("login", "重新登录服务器") { host.open(Pages.login(host, canLeave = true)) })
                add(Row("send", if (report.problem == null) "发送" else "重新发送", if (report.ready) null else "请先写一句说明") { if (report.ready) report.send() else panel.push(words()) })
            }
        }
    }.also { checking = it }
    private fun sent(report: FaultReport) = buildList {
        add(Row("sent", "报错已提交。", kind = Row.Kind.READ))
        when (report.log) {
            FaultReport.Log.SENDING -> add(Row("busy", "正在附带日志…", kind = Row.Kind.BUSY))
            FaultReport.Log.SENT -> add(Row("logged", "诊断日志已附带。", kind = Row.Kind.TEXT))
            FaultReport.Log.FAILED -> { add(Row("problem", "${report.problem.orEmpty()}报错本身已经提交，可以只重试日志。", kind = Row.Kind.TEXT)); add(Row("retry", "重试日志附件") { report.retryLog() }) }
            FaultReport.Log.LOST -> add(Row("problem", "${report.problem.orEmpty()}报错本身已经提交。", kind = Row.Kind.TEXT))
            FaultReport.Log.NONE -> {}
        }
        add(Row("reply", "管理员的处理结果在「设置 → 诊断与关于 → 我的报错」里查看。", kind = Row.Kind.TEXT))
        add(Row("done", "完成") { panel.popTo(1); panel.pop() })
    }

    /** At the top of the panel: the keyboard takes the lower half. */
    private fun words(): PanelPage {
        // What is typed is kept at once, also when the viewer leaves with BACK; the field itself is not written to while it is typed in.
        val before = report?.more.orEmpty()
        return PanelPage("补充说明", start = { "field" }) {
            val report = report ?: return@PanelPage emptyList()
            listOf(Row("field", before, "什么时候发生、怎样重现", kind = Row.Kind.FIELD, typed = report::write, edited = report::write),
                Row("ok", "写好了") { panel.pop() }, Row("clear", "不写了") { report.write(""); panel.pop() })
        }
    }

    private fun logPage(log: String): PanelPage {
        // The newest first: that is where the fault is.
        val lines = log.trimEnd().lines().asReversed().mapIndexed { at, line -> Row("l$at", line, kind = Row.Kind.READ) }
        return PanelPage("诊断日志 · 新的在前") { lines }
    }

    companion object {
        const val TITLE = "上报问题"
        private const val READ_MS = 1000L
        /** What the service takes a report about. */
        private val WORKS = setOf("Movie", "Series", "Episode")
        /** Begun or watched to the end, the last one first. */
        private suspend fun lastPlayed(client: EmbyClient): List<JSONObject> {
            val query = mapOf("Recursive" to "true", "IncludeItemTypes" to "Movie,Episode", "Limit" to "8")
            val begun = client.resumableItems(query).items; val watched = client.items(query + mapOf("Filters" to "IsPlayed", "SortBy" to "DatePlayed", "SortOrder" to "Descending")).items
            return (begun + watched).filter { it.itemType in WORKS }.distinctBy { it.itemId }.sortedByDescending { it.userData?.text("LastPlayedDate").orEmpty() }.take(12)
        }
        private fun workName(item: JSONObject) = "《${item.words("SeriesName") ?: ItemText.title(item)}》"
        /** S01E05 · 名字 */
        private fun label(item: JSONObject) = listOfNotNull(ItemText.episodeLabel(item), ItemText.title(item)).joinToString(" · ")
        private val TIME = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")
        private fun time(value: String?): String? = runCatching { OffsetDateTime.parse(value).atZoneSameInstant(ZoneId.systemDefault()).format(TIME) }.getOrNull()

        /** 我的报错: what became of the reports made with this account, on whatever device. */
        fun own(host: Host, panel: SidePanel): PanelPage {
            val model = host.model; val community = Community.client(model)
            var items = emptyList<JSONObject>(); var next: String? = null; var loaded = false; var loading = false; var problem: String? = null
            fun load() {
                if (loading || community == null) return
                loading = true; problem = null
                model.scope.launch {
                    try {
                        if (!community.privateAvailable()) problem = FaultReport.UNAVAILABLE
                        else {
                            val page = community.ownReports(next); val known = items.mapTo(HashSet()) { it.text("id") }
                            items = items + page.objects("items").filter { it.text("id") !in known }; next = page.words("nextCursor")
                        }
                        loaded = true
                    } catch (error: CancellationException) { throw error }
                    catch (error: Exception) { problem = when ((error as? CommunityException)?.status) { 401 -> "媒体服务器的登录已经失效，请重新登录服务器。"; 429 -> error.message; else -> "暂时读不到报错记录，请检查网络后重试。" } }
                    loading = false; panel.refresh()
                }
            }
            load()
            return PanelPage("我的报错") {
                buildList {
                    items.forEach { report -> add(Row("r${report.text("id")}", FaultReport.work(report), listOfNotNull(FaultKind.title(report.text("category")), time(report.text("createdAt"))).joinToString(" · ") + "\n" + FaultReport.text(report), FaultReport.state(report)) { panel.push(one(report)) }) }
                    problem?.let { add(Row("problem", it, kind = Row.Kind.READ)); if (it != FaultReport.UNAVAILABLE) add(Row("again", "重试") { load(); panel.refresh() }) }
                    if (loading) add(Row("busy", "正在读取…", kind = Row.Kind.BUSY))
                    else if (problem == null && next != null) add(Row("next", "更早的报错") { load(); panel.refresh() })
                    else if (problem == null && loaded && items.isEmpty()) add(Row("none", "还没有提交报错。", kind = Row.Kind.READ))
                }
            }
        }
        private fun one(report: JSONObject) = PanelPage(FaultReport.state(report)) {
            val resolution = report.words("resolution")
            listOfNotNull(
                Row("head", FaultReport.work(report) + "\n" + listOfNotNull(FaultKind.title(report.text("category")), time(report.text("createdAt"))).joinToString(" · "), kind = Row.Kind.TEXT),
                Row("mine", "我写的", kind = Row.Kind.HEAD), Row("description", FaultReport.text(report), kind = Row.Kind.READ),
                Row("reply", "修复结果", kind = Row.Kind.HEAD),
                Row("resolution", resolution ?: if (report.text("status") == "resolved") "已修复，管理员没有留下说明。" else "管理员还没有处理。", kind = Row.Kind.READ),
                time(report.text("resolvedAt"))?.let { Row("when", "处理时间 $it", kind = Row.Kind.TEXT) },
            )
        }
    }
}
