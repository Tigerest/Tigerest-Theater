package top.tigerest.tv.ui.comments

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.StateListDrawable
import android.text.InputType
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextUtils
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.widget.LinearLayout
import android.widget.TextView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.tv.core.*
import top.tigerest.tv.core.community.CommunityChannel
import top.tigerest.tv.core.community.CommunityClient
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.settings.FormScreen
import top.tigerest.tv.ui.settings.TextScreen
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * The comments under a work or an episode, as a part of the page that shows it. It has no list of its own that scrolls:
 * ten comments at a time, the rest behind 更多评论, so that the page around it goes on scrolling as one. Nothing is asked
 * for before it comes near the screen.
 */
class CommentsPanel private constructor(private val host: Host, item: JSONObject, emby: EmbyClient, community: CommunityClient) : Panel {
    private val context = host.activity
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val model = CommentsModel(item, emby, community, scope)
    private var started = false

    private val title = context.label(size = 13, color = Look.MUTED)
    private val spinner = context.spinner(18)
    private val refresh = TvButton(context, "刷新") { model.refresh() }
    private val episode = TvButton(context, "本集评论") { model.select(scopeName = CommentsModel.EPISODE) }
    private val work = TvButton(context, "作品评论") { model.select(scopeName = CommentsModel.WORK) }
    private val everybody = TvButton(context, "公共评论") { model.select(CommunityChannel.PUBLIC) }
    private val own = TvButton(context, "专属评论（只读）") { model.select(CommunityChannel.PRIVATE) }

    // What can be done above the list: exactly one of these is shown.
    private val who = context.label(size = 13, color = Look.MUTED)
    private val write = TvButton(context, "写评论", primary = true) { write(null) }
    private val accountButton = TvButton(context, "评论账号") { account() }
    private val writing = context.row(12) { addView(write); addView(accountButton); addView(who) }
    private val signIn = box("登录评论账号后可以查看和发表公共评论。自建服务器的媒体账号密码不会发送给公共评论服务。", TvButton(context, "登录评论账号", primary = true) { signIn() })
    private val rejoin = box("你已注销评论身份，不会自动重新加入。", TvButton(context, "重新加入公共评论") { act { model.rejoin() } })
    private val agree = box(TERMS, TvButton(context, "阅读使用条款") { readTerms() }, TvButton(context, "同意并继续", primary = true) { act { model.acceptTerms() } })
    private val old = box("旧的专属评论只能查看。想发言请到「公共评论」。")
    private val unnamed = box("这部作品缺少可靠的 TMDB 信息，暂时不能发表评论。")
    private val boxes = listOf(writing, signIn, rejoin, agree, old, unnamed)
    private var shownBox: View? = null

    private val message = context.label(size = 14, color = Look.MUTED, lines = 3)
    private val retry = TvButton(context, "重试") { model.refresh() }
    private val rows = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL; clipChildren = false; clipToPadding = false }
    private val shown = HashMap<String, View>()
    /** The keys of [shown] from top to bottom. */
    private var order = emptyList<String>()
    private val more = TvButton(context, "更多评论") { model.more() }
    private val showSpinner = Runnable { spinner.visibility = View.VISIBLE }

    override val view: View = @SuppressLint("ViewConstructor") object : LinearLayout(context) {
        private val near = object : ViewTreeObserver.OnPreDrawListener { override fun onPreDraw(): Boolean { if (isNear()) start(); if (started) viewTreeObserver.removeOnPreDrawListener(this); return true } }
        private val place = IntArray(2)
        private fun isNear(): Boolean { if (!isShown) return false; getLocationInWindow(place); val screen = rootView.height; return hasFocus() || place[1] < screen * 1.4f && place[1] + height > -screen * .4f }
        override fun onAttachedToWindow() { super.onAttachedToWindow(); if (!started) viewTreeObserver.addOnPreDrawListener(near) }
        override fun onDetachedFromWindow() { viewTreeObserver.removeOnPreDrawListener(near); super.onDetachedFromWindow() }
    }.apply {
        orientation = LinearLayout.VERTICAL; clipChildren = false; clipToPadding = false
        spinner.visibility = View.INVISIBLE
        addView(context.row(12) { addView(context.label("评论", 19, bold = true)); addView(title, linear(0, WRAP, 1f)); addView(spinner, linear(dp(18), dp(18))) }, linear(MATCH))
        // The old discussion is offered when it is known to hold something: behind the others, so that nothing moves for it.
        addView(context.row(10) { for (chip in listOf(episode, work, everybody, refresh, own)) addView(chip) }, linear(MATCH).below(12))
        for (box in boxes) addView(box, linear(MATCH).below(12))
        addView(context.row(12) { addView(message); addView(retry) }, linear(MATCH).below(12))
        addView(rows, linear(MATCH).below(4)); addView(more, linear().below(12))
    }
    init { model.changed = ::render; model.said = host::notice; boxes.forEach { it.visible(false) }; render() }

    /**
     * Up and down go line by line. By distance alone a narrow button between two wide comments would never be reached, and
     * a ScrollView around the panel asks nobody but the views' own links.
     */
    private fun link() {
        fun children(group: ViewGroup) = (0 until group.childCount).map(group::getChildAt).filter { it.visibility == View.VISIBLE }
        fun buttons(line: View): List<View> = if (line.isFocusable) listOf(line) else if (line is ViewGroup) children(line).flatMap(::buttons) else emptyList()
        val lines = children(view as ViewGroup).flatMap { if (it === rows) children(rows) else listOf(it) }.map(::buttons).filter { it.isNotEmpty() }
        for (line in lines) for (button in line) { if (button.id == View.NO_ID) button.id = View.generateViewId(); button.nextFocusUpId = View.NO_ID; button.nextFocusDownId = View.NO_ID }
        for ((above, below) in lines.zipWithNext()) { above.forEach { it.nextFocusDownId = below[0].id }; below.forEach { it.nextFocusUpId = above[0].id } }
    }
    private fun start() { if (started) return; started = true; model.refresh() }
    override fun close() { model.changed = {}; spinner.removeCallbacks(showSpinner); scope.cancel() }

    private fun LinearLayout.LayoutParams.below(gap: Int) = apply { topMargin = context.dp(gap) }
    private fun box(text: String, vararg buttons: View) = context.column(10) {
        addView(context.label(text, 14, Look.MUTED, lines = 4), linear(MATCH)); if (buttons.isNotEmpty()) addView(context.row(12) { buttons.forEach(::addView) })
    }

    // Drawing. Whatever is taken away gives the focus on before it goes: Android would send it to the top of the page.

    private fun render() {
        val tabs = model.privateAvailable && model.publicPossible
        for ((chip, there) in listOf(episode to model.episodeOffered, work to model.isEpisode, everybody to tabs, own to (tabs && model.oldOffered))) { if (!there && chip.hasFocus()) refresh.requestFocus(); chip.visible(there) }
        episode.isSelected = model.scopeName == CommentsModel.EPISODE; work.isSelected = model.scopeName == CommentsModel.WORK
        everybody.isSelected = model.channel == CommunityChannel.PUBLIC; own.isSelected = model.channel == CommunityChannel.PRIVATE
        title.text = model.title
        spinner.removeCallbacks(showSpinner); if (model.loading) spinner.postDelayed(showSpinner, 300) else spinner.visibility = View.INVISIBLE

        val first = !model.loadedComments
        val box = when {
            model.left -> rejoin
            model.loginRequired -> signIn
            first -> shownBox.takeIf { model.loading } // Until the answer is there.
            model.readOnly -> if (model.publicPossible) old else unnamed
            model.termsRequired -> agree
            else -> writing
        }
        if (model.muted && write.hasFocus()) accountButton.requestFocus()
        write.visible(!model.muted)
        who.text = if (model.muted) "你已被禁言，可浏览评论。" else "以 ${model.name ?: "当前账号"} 的身份发言"
        if (box !== shownBox) {
            box?.visible(true)
            if (shownBox?.hasFocus() == true) if (box?.requestFocus() != true) refresh.requestFocus()
            shownBox?.visible(false); shownBox = box
        }
        val refused = model.loginRequired || model.left
        val said = when {
            model.problem != null -> model.problem.takeUnless { refused }
            first && model.loading -> "正在读取评论…"
            !first && model.comments.isEmpty() -> if (model.canWrite) "还没有评论，来写第一条吧。" else "还没有评论"
            else -> null
        }
        message.text = said; message.setTextColor(if (model.problem != null) Look.WARN else Look.MUTED); message.visible(said != null)
        list()
        val again = model.problem != null && !refused || model.loading && retry.visibility == View.VISIBLE
        if (again) retry.visible(true) else hide(retry)
        more.text = if (model.loading && !first) "正在加载…" else "更多评论"
        if (model.nextCursor != null) more.visible(true) else hide(more)
        link()
    }
    private fun hide(button: View) {
        if (button.visibility == View.GONE) return
        if (button.hasFocus()) (order.lastOrNull()?.let(shown::get) ?: shownBox?.takeIf { it.hasFocusable() } ?: refresh).requestFocus()
        button.visible(false)
    }
    private class Line(val key: String, val comment: JSONObject? = null, val root: String = "", val reply: Boolean = false)
    private fun list() {
        val lines = model.comments.flatMap { root ->
            val id = root.text("id").orEmpty()
            listOf(Line(id, root)) + root.objects("replies").map { Line(it.text("id").orEmpty(), it, id, true) } + if (root.text("repliesNextCursor") != null) listOf(Line("more:$id", null, id)) else emptyList()
        }.distinctBy { it.key }
        val before = order; val focusedAt = before.indexOfFirst { shown[it]?.hasFocus() == true }; val moreFocused = more.hasFocus()
        val fresh = lines.firstOrNull { it.key !in shown }
        for ((at, line) in lines.withIndex()) {
            val view = shown.getOrPut(line.key) { if (line.comment == null) TvButton(context, "更多回复") { model.moreReplies(line.root) } else CommentRow(context, line.reply) }
            if (line.comment != null) (view as CommentRow).let { row -> row.show(line.comment); row.setOnClickListener { menu(line.comment, row) } }
            if (view.parent == null) rows.addView(view, minOf(at, rows.childCount), linear(if (line.comment == null) WRAP else MATCH).below(8).apply { if (line.comment == null || line.reply) marginStart = context.dp(28) })
        }
        val keys = lines.mapTo(HashSet()) { it.key }
        if (focusedAt >= 0 && before[focusedAt] !in keys) {
            // The first of the replies that 更多回复 made room for; for a comment that is gone the next one, or the last; without any what is above the list.
            val here = lines.getOrNull(minOf(focusedAt, lines.size - 1))?.key
            val next = if (before[focusedAt].startsWith("more:")) here else before.drop(focusedAt + 1).firstOrNull { it in keys } ?: here
            (next?.let(shown::get) ?: shownBox?.takeIf { it.hasFocusable() } ?: refresh).requestFocus()
        } else if (moreFocused && fresh != null && before.isNotEmpty()) shown[fresh.key]?.requestFocus()
        // The viewer's own comment, when it is there.
        model.landed?.takeIf { it in keys }?.let { if (rows.hasFocus() || boxes.any(View::hasFocus) || refresh.hasFocus()) shown[it]?.requestFocus(); model.landed = null }
        for (key in before) if (key !in keys) rows.removeView(shown.remove(key))
        order = lines.map { it.key }
        // An answer in another order than before: rare enough to lay the rows anew.
        if (lines.withIndex().any { (at, line) -> rows.getChildAt(at) !== shown[line.key] }) {
            val focused = lines.firstOrNull { shown[it.key]?.hasFocus() == true }?.key
            if (focused != null) refresh.requestFocus()
            val views = lines.map { shown.getValue(it.key) }; rows.removeAllViews(); views.forEach { rows.addView(it) }
            focused?.let { shown[it]?.requestFocus() }
        }
    }

    // What OK does

    private fun act(work: suspend () -> String?) { scope.launch { work()?.let(host::notice) } }
    private fun menu(comment: JSONObject, row: CommentRow) {
        val state = comment.text("state"); val author = comment.child("author"); val permissions = comment.child("permissions"); val id = author?.text("id")
        val choices = mutableListOf<Pair<String, () -> Unit>>()
        val read = { host.open(TextScreen(host, CommentsModel.author(comment) + "  " + time(comment)) { CommentsModel.text(comment) }) }
        if (row.cut) choices += "查看全文" to read
        if (permissions?.flag("canReply") == true && state == "visible" && model.canWrite) choices += "回复" to { write(comment) }
        if (permissions?.flag("canDelete") == true) choices += "删除" to { host.confirm("删除这条评论？", comment.text("body").orEmpty().take(120), "删除") { act { model.remove(comment) } } }
        if (!model.readOnly && id != null && id != model.me.child("author")?.text("id") && (state == "visible" || state == "pending_review")) {
            val reasons = model.moderation.texts("flagReasons")
            if (reasons.isNotEmpty() && comment.flag("viewerFlagged") != true) choices += "举报" to {
                host.choose("举报这条评论（不会告诉对方是谁举报的）", reasons.map { Option(REASONS[it] ?: it) }) { at -> act { model.report(comment, reasons[at]) } }
            }
            if (model.moderation.flag("blocks") == true) choices += "屏蔽 ${CommentsModel.author(comment)}" to {
                host.confirm("屏蔽 ${CommentsModel.author(comment)}？", "屏蔽后你将看不到 TA 的评论、回复和回复通知，对方不会收到提示。", "屏蔽") { act { model.block(author) } }
            }
        }
        if (choices.isEmpty()) return
        if (choices.size == 1 && row.cut) { read(); return }
        host.choose(CommentsModel.author(comment) + "：" + CommentsModel.text(comment).replace('\n', ' '), choices.map { Option(it.first) }) { choices[it].second() }
    }
    private fun write(target: JSONObject?) {
        model.reply = target
        lateinit var form: FormScreen
        form = FormScreen(host, if (target == null) "写评论" else "回复 @${CommentsModel.author(target)}", if (target == null) model.title else CommentsModel.text(target),
            listOf(FormScreen.Field("写下评论（最多 2000 字）", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES, model.draft, 5, CommunityClient.MAX_TEXT) { model.draft = it }), "发送") {
            val wrong = model.send()
            if (wrong != null && model.termsRequired) host.confirm("使用条款", TERMS, "同意并发送") { scope.launch { model.acceptTerms()?.let(host::notice) ?: form.submitted() } }
            wrong
        }
        host.open(form)
    }
    private fun signIn() = host.open(FormScreen(host, "登录评论账号", "自建服务器的媒体账号密码不会发送给公共评论服务。请使用已有的评论账号，电视上不能注册。",
        listOf(FormScreen.Field("评论账号", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS), FormScreen.Field("评论密码", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD, limit = 1024)), "登录") { (name, password) ->
        if (name.isBlank() || password.isEmpty()) "请输入评论账号和密码。" else model.login(name.trim(), password)
    })
    private fun readTerms() = host.open(TextScreen(host, "使用条款", "暂时无法读取使用条款，请稍后重试。") { withContext(Dispatchers.Main) { model.termsText() } })

    private fun account() {
        val choices = mutableListOf<Pair<Option, () -> Unit>>()
        if (model.moderation.flag("blocks") == true) choices += Option("已屏蔽的用户") to { blocked(true) }
        if (model.terms != null) choices += Option("使用条款", model.terms?.text("contact")?.removePrefix("mailto:")?.takeIf { it.isNotBlank() }?.let { "联系我们：$it" }) to ::readTerms
        if (model.hasPassword) choices += Option("退出评论账号") to { act { model.logout() } }
        if (model.canDeleteAccount) choices += Option("注销评论账号", "删除昵称、评论正文和屏蔽名单，不影响媒体服务器的账号") to ::deleteAccount
        if (choices.isEmpty()) { host.notice(who.text.toString()); return }
        host.choose("评论账号：${model.name ?: "当前账号"}", choices.map { it.first }) { choices[it].second() }
    }
    private fun blocked(first: Boolean) {
        scope.launch {
            model.loadBlocked(first)?.let { host.notice(it); return@launch }
            if (!view.isShown) return@launch
            val people = model.blocked.mapNotNull { it.child("author") }
            if (people.isEmpty()) { host.notice("没有屏蔽任何用户。"); return@launch }
            fun name(person: JSONObject) = person.words("name") ?: "已注销用户"
            host.choose("已屏蔽的用户", people.map { Option(name(it)) } + if (model.blockedCursor != null) listOf(Option("加载更多…")) else emptyList()) { at ->
                if (at == people.size) blocked(false) else host.confirm("解除屏蔽 ${name(people[at])}？", "解除后会重新看到 TA 的评论和回复。", "解除屏蔽") { act { model.unblock(people[at]) } }
            }
        }
    }
    private fun deleteAccount() {
        val text = "仅注销评论身份，不会删除媒体服务器的账号。将删除昵称、头像、屏蔽名单、消息以及你发表的评论正文；有他人回复的评论会显示为「已注销用户」。注销后无法恢复。"
        if (!model.hasPassword) host.confirm("注销评论账号？", text, "确认注销") { act { model.deleteAccount(null) } }
        else host.open(FormScreen(host, "注销评论账号", text, listOf(FormScreen.Field("当前评论密码", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD, limit = 1024)), "确认注销") { (password) ->
            if (password.isEmpty()) "请输入当前评论密码。" else model.deleteAccount(password)
        })
    }

    companion object {
        private const val TERMS = "发言前请阅读并同意使用条款：对不当内容和辱骂行为零容忍，违规内容会被删除，违规账号会被禁言或封禁。你可以举报评论或屏蔽用户，举报会在 24 小时内处理。"
        private val REASONS = mapOf("spam" to "垃圾广告", "harassment" to "辱骂骚扰", "sexual" to "色情低俗", "illegal" to "违法违规", "other" to "其他")
        private val TIME = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")
        internal fun time(comment: JSONObject): String = runCatching { OffsetDateTime.parse(comment.text("createdAt")).atZoneSameInstant(ZoneId.systemDefault()).format(TIME) }.getOrDefault("")
        /** null where there can be no comments: another kind of item, or a work that neither discussion could name. */
        fun of(host: Host, item: JSONObject): CommentsPanel? {
            val emby = host.model.client.value ?: return null
            return if (CommentsModel.possible(item, emby.session)) CommentsPanel(host, item, emby, Community.client(host.model) ?: return null) else null
        }
    }
}

/** One comment in one text view: who and when, then up to eight lines of it. */
@SuppressLint("ViewConstructor")
private class CommentRow(context: Context, reply: Boolean) : TextView(context) {
    private val hint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = context.dp(11).toFloat(); color = Look.MUTED; textAlign = Paint.Align.RIGHT }
    /** There is more of it than shown. */
    val cut: Boolean get() = layout?.let { it.lineCount > 0 && it.getEllipsisCount(it.lineCount - 1) > 0 } == true
    init {
        isFocusable = true; isClickable = true; defaultFocusHighlightEnabled = false; includeFontPadding = false; maxLines = 9; ellipsize = TextUtils.TruncateAt.END
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, if (reply) 13f else 14f); setTextColor(0xFFDDE2EC.toInt()); setLineSpacing(0f, 1.35f); setPadding(dp(14), dp(11), dp(14), dp(9))
        val radius = dp(8).toFloat()
        background = StateListDrawable().apply { addState(intArrayOf(android.R.attr.state_focused), round(Look.RAISED, radius, dp(2), Look.accent)); addState(intArrayOf(), round(if (reply) 0xFF151A23.toInt() else Look.SURFACE, radius)) }
    }
    fun show(comment: JSONObject) {
        val text = SpannableStringBuilder(CommentsModel.author(comment)); val name = text.length
        text.append("   ").append(CommentsPanel.time(comment)); val head = text.length
        text.setSpan(StyleSpan(Typeface.BOLD), 0, name, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE); text.setSpan(ForegroundColorSpan(Look.TEXT), 0, name, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        text.setSpan(ForegroundColorSpan(Look.FAINT), name, head, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        text.append('\n').append(CommentsModel.text(comment))
        if (comment.text("state") != "visible" || comment.flag("viewerFlagged") == true) text.setSpan(ForegroundColorSpan(Look.MUTED), head, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        // The same words again keep their layout.
        if (text.toString() != this.text?.toString()) this.text = text
    }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (isFocused && cut) canvas.drawText("按确定键看全文", (width - paddingRight).toFloat(), (paddingTop + layout.getLineBaseline(0)).toFloat(), hint)
    }
}
