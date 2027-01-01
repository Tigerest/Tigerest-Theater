package top.tigerest.tv.ui.login

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Typeface
import android.os.SystemClock
import android.text.InputType
import android.text.method.PasswordTransformationMethod
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import top.tigerest.theater.DiagnosticsLog
import top.tigerest.theater.Repeats
import top.tigerest.theater.ServerCheck
import top.tigerest.tv.core.ServerRecord
import top.tigerest.tv.core.Session
import top.tigerest.tv.ui.*

/**
 * The servers this television knows, and signing in to one. [canLeave]: a user is signed in and only looks at the
 * servers; back returns to that user's home page. [again]: opens at the form of the server in use, whose sign-in ended.
 */
class LoginScreen(host: Host, private val canLeave: Boolean, private val again: Boolean = false) : Screen(host) {
    private val signIn by lazy { SignIn(model.prefs.deviceId) { model.fixture ?: ServerCheck.dedicated() } }
    private lateinit var place: FrameLayout
    private lateinit var hint: TextView
    /** The one attempt under way: a sign-in or a change of server. */
    private var job: Job? = null
    /** Looks at an address while the name and the password are still being typed. */
    private var look: Job? = null
    private var form: Form? = null
    /** The form this page opened with: back leaves the page. */
    private var first = again
    /** The server of the list that is being connected to. */
    private var connecting: String? = null
    private val busy get() = job?.isActive == true
    /** A server that did not answer: how it is asked, where words about it go, and what follows when it is there. */
    private class Away(val mode: String, val address: String, val say: (String) -> Unit, val load: () -> Unit)
    private var away: Away? = null
    /** Asks that server again by itself. Only questions: a password is sent when 登录 is pressed, and never again. */
    private val repeats = Repeats(scope, { model.schedule(away?.address.orEmpty()) }, { limit -> away?.let { signIn.answers(it.mode, it.address, limit) } == true }, { away?.load?.invoke() }, { away?.say?.invoke(it.text) },
        { withContext(Dispatchers.IO) { away?.let { ServerCheck.online(it.address) } != false } }, SystemClock::elapsedRealtime, { DiagnosticsLog.app.record("info", it) })
    private fun repeat(away: Away) { this.away = away; repeats.failed() }
    private fun forgetAway() { repeats.stop(); away = null }

    override fun create(): View = FrameLayout(context).apply {
        val sky = ImageView(context).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
        addView(sky, frame(MATCH, dp(320)))
        scope.launch { withContext(Dispatchers.Default) { picture("sky", 1) }?.let(sky::setImageBitmap) }
        addView(context.column(14) {
            val mark = ImageView(context); addView(mark, linear(dp(58), dp(58)))
            scope.launch { withContext(Dispatchers.Default) { picture("tigerest", 2) }?.let(mark::setImageBitmap) }
            addView(context.label("大河影院", 15, Look.MUTED, bold = true))
            addView(context.label("让好电影\n回到大屏幕", 34, bold = true, lines = 2).apply { setLineSpacing(0f, 1.08f) })
            hint = context.label(size = 14, color = Look.MUTED, lines = 3); addView(hint)
        }, frame(dp(330), WRAP, Gravity.CENTER_VERTICAL).apply { leftMargin = dp(Look.EDGE_X + 24) })
        place = FrameLayout(context)
        addView(place, frame(dp(480), MATCH, Gravity.END).apply { rightMargin = dp(Look.EDGE_X - 12) })
    }
    private fun picture(name: String, sample: Int) = runCatching { context.assets.open("shared/home-art/$name.png").use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) } }.getOrNull()

    override fun shown(first: Boolean) {
        repeats.watch(true)
        if (!first) return
        val current = model.servers.records.firstOrNull { it.key == model.servers.currentKey }
        if (again && current != null) form(current, "登录已失效，请重新输入密码") else servers()
    }
    override fun back(): Boolean {
        val form = form
        forgetAway()
        if (busy) { stop(); if (form != null) form.say(null) else servers(connecting); return true }
        if (form == null || first) return false
        servers(form.record?.key); return true
    }
    override fun closed() = stop()
    override fun hidden() = repeats.watch(false)
    override fun background(on: Boolean) = repeats.watch(!on)
    /** Any key: the viewer turns to something else, and nothing this page does by itself may get in the way. */
    override fun key(event: KeyEvent): Boolean {
        val left = away ?: return false
        if (event.action == KeyEvent.ACTION_DOWN) { if (form == null) job?.cancel(); look?.cancel(); forgetAway(); left.say(Repeats.NO_ANSWER) }
        return false
    }
    private fun stop() { job?.cancel(); look?.cancel() }

    private fun show(content: View, focus: View?) {
        // In this order: the view that goes takes the keyboard's connection along, even when another one has the focus already.
        place.removeAllViews(); place.addView(content, frame()); focus?.requestFocus()
    }

    // The servers

    private class Row(val card: FocusCard, val note: TextView, val state: TextView)
    private val rows = HashMap<String, Row>()

    /** [focus]: the key of the server to stand on, else the one in use or the first. */
    private fun servers(focus: String? = null, problem: String? = null) {
        look?.cancel(); forgetAway(); form = null; first = false; rows.clear()
        hint.text = if (canLeave) "切换、添加或管理服务器。\n按返回键回到首页。" else "选择服务器，开始观看你的媒体库。"
        val records = model.servers.records
        val list = context.column(12) {
            setPadding(dp(12), dp(40), dp(12), dp(30))
            if (records.isNotEmpty()) addView(context.label("已连接的服务器", 17, bold = true))
            for (record in records) addView(context.row(12) {
                val card = card(record.title, if (record.key == model.servers.currentKey) "当前" else null) { forgetAway(); repeats.viewer(); connect(record) }
                rows[record.key] = card
                addView(card.card, linear(0, WRAP, 1f)); addView(TvButton(context, "管理") { manage(record) }.apply { contentDescription = "管理 " + record.title })
            }, linear(MATCH))
            addView(context.label("连接服务器", 17, bold = true).apply { if (records.isNotEmpty()) setPadding(0, dp(12), 0, 0) })
            addView(card("专用服务器", null) { form(ServerRecord.DEDICATED) }.also { it.note.text = "自动选择可用线路"; rows[DEDICATED] = it }.card, linear(MATCH))
            addView(card("自己的 Emby / Jellyfin 服务器", null) { form(ServerRecord.CUSTOM) }.also { it.note.text = "输入你的 Emby 或 Jellyfin 服务器地址"; rows[CUSTOM] = it }.card, linear(MATCH))
        }
        records.forEach(::rest)
        if (problem != null) rows[focus]?.state?.say(problem, Look.WARN)
        val target = rows[focus] ?: rows[model.servers.currentKey] ?: rows[records.firstOrNull()?.key] ?: rows[DEDICATED]
        show(ScrollView(context).apply { isVerticalScrollBarEnabled = false; clipChildren = false; isFocusable = false; addView(list) }, target?.card)
    }
    /** A server's card with nothing going on. */
    private fun rest(record: ServerRecord) {
        val row = rows[record.key] ?: return
        row.note.text = listOfNotNull(record.kind?.replaceFirstChar { it.uppercase() }, record.address.takeUnless { record.dedicated }, record.user).joinToString(" · ")
        row.state.say(if (model.servers.session(record.key) == null) "需要重新登录" else null, Look.MUTED)
    }
    private fun card(title: String, mark: String?, onClick: () -> Unit): Row {
        val note = context.label(size = 12, color = Look.MUTED); val state = context.label(size = 12, lines = 2).apply { visible(false) }
        val card = FocusCard(context, grow = 1.02f).apply {
            content.setBackgroundColor(Look.SURFACE); contentDescription = title; setOnClickListener { onClick() }
            content.addView(context.column(5) {
                setPadding(dp(16), dp(12), dp(16), dp(12))
                addView(context.row(10) { addView(context.label(title, 15, bold = true)); if (mark != null) addView(context.label(mark, 11, Look.accent, bold = true)) })
                addView(note); addView(state)
            }, frame(MATCH, WRAP))
        }
        return Row(card, note, state)
    }
    private fun TextView.say(text: String?, color: Int) { this.text = text; setTextColor(color); visible(text != null) }

    /** To a server that is still signed in, without its password. */
    private fun connect(record: ServerRecord) {
        if (busy) return
        if (canLeave && record.key == model.servers.currentKey) { host.close(); return }
        val session = model.servers.session(record.key) ?: return form(record, null)
        connecting = record.key; rows[record.key]?.state?.say("正在连接…", Look.TEXT)
        attempt({ problem ->
            servers(record.key, problem.message)
            if (problem.unanswered) repeat(Away(record.mode, record.address, { rows[record.key]?.state?.say(it, Look.WARN) }) { connect(record) })
        }) {
            try {
                val (found, info) = signIn.resume(record, session)
                enter(found, record.mode, info.name, record.key)
            } catch (needed: PasswordNeeded) { model.setServers(model.servers.expired(record.key)); form(record, needed.message) }
        }
    }
    private fun manage(record: ServerRecord) {
        if (busy) return
        val current = record.key == model.servers.currentKey
        val actions = listOfNotNull(
            if (record.dedicated) null else "修改名称或地址" to { edit(record) },
            (if (model.servers.session(record.key) != null) "换一个用户登录" else "登录") to { form(record, null) },
            // The server in use stays: signing out comes first.
            if (current) null else "移除" to { host.confirm("移除「${record.title}」？", "这台电视会忘掉它的地址和登录。服务器上的账号和媒体不受影响。", "移除") { forget(record) } },
        )
        host.choose(record.title, actions.map { Option(it.first) }) { actions[it].second() }
    }
    private fun forget(record: ServerRecord) {
        val at = model.servers.records.indexOfFirst { it.key == record.key }
        model.forget(record)
        servers(model.servers.records.let { it.getOrNull(at) ?: it.lastOrNull() }?.key)
    }

    // The forms

    /** The fields of a form with a line under them for what goes on and what went wrong. */
    private inner class Form(val record: ServerRecord?, val title: String, val note: String?) {
        val address = context.field("例如 192.168.1.5:8096", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI, EditorInfo.IME_ACTION_NEXT)
        val name = context.field("", InputType.TYPE_CLASS_TEXT, EditorInfo.IME_ACTION_NEXT)
        val password = context.field("", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD, EditorInfo.IME_ACTION_DONE).apply { hide(true) }
        private val spinner = context.spinner(18).apply { visible(false) }
        private val line = context.label(size = 13, lines = 3)
        private lateinit var buttons: LinearLayout
        fun build(fields: List<Pair<String, EditText>>, vararg actions: View): View = context.column(10) {
            setPadding(dp(12), dp(44), dp(12), 0)
            addView(context.label(title, 21, bold = true)); if (note != null) addView(context.label(note, 13, Look.MUTED))
            for ((label, field) in fields) addView(context.row(10) { addView(context.label(label, 14, Look.MUTED), linear(dp(56))); addView(field, linear(0, WRAP, 1f)) }, linear(MATCH))
            buttons = context.row(12) { setPadding(dp(66), dp(6), 0, 0); actions.forEach(::addView) }; addView(buttons)
            addView(context.row(8) { setPadding(dp(66), dp(4), 0, 0); addView(spinner, linear(dp(18), dp(18))); addView(line, linear(0, WRAP, 1f)) }, linear(MATCH))
            fields.forEachIndexed { index, (_, field) -> field.chain(fields.getOrNull(index - 1)?.second, fields.getOrNull(index + 1)?.second ?: actions[0]) }
        }
        fun say(text: String?, problem: Boolean = false, working: Boolean = false) { line.text = text; line.setTextColor(if (problem) Look.WARN else Look.MUTED); spinner.visible(working) }
        fun viewOf(field: SignInProblem.Field) = when (field) { SignInProblem.Field.ADDRESS -> address; SignInProblem.Field.USER -> name; SignInProblem.Field.PASSWORD -> password; SignInProblem.Field.NONE -> null }
            ?.takeIf { it.isAttachedToWindow } ?: buttons.getChildAt(0)
        /** An address that was just typed is the first thing to look at. */
        fun away(mode: String, address: String, load: () -> Unit) = Away(mode, address, { say(if (this.address.isAttachedToWindow) it.replace(Repeats.NO_ANSWER, NO_ANSWER_TYPED) else it, problem = true) }, load)
        fun fail(problem: SignInProblem) { say(problem.message, problem = true); viewOf(problem.field).requestFocus() }
    }
    /** Up and down always leave a field (its own cursor would take the first press), and the keyboard's button goes the same way. */
    private fun EditText.chain(before: View?, next: View) {
        // With the keyboard closed the field asks the focus search. Only the button gets an id: the system would keep the text of a field that has one.
        if (next !is EditText) { if (next.id == View.NO_ID) next.id = View.generateViewId(); nextFocusDownId = next.id }
        setOnKeyListener { _, code, event ->
            val to = when (code) { KeyEvent.KEYCODE_DPAD_UP -> before; KeyEvent.KEYCODE_DPAD_DOWN -> next; else -> return@setOnKeyListener false }
            if (event.action == KeyEvent.ACTION_DOWN) to?.requestFocus()
            true
        }
        setOnEditorActionListener { _, action, event ->
            // A real keyboard's Enter comes with its key. The next field must not have the focus before the key is let go: it would pass it on.
            if (event == null || event.action == KeyEvent.ACTION_UP) { if (next is EditText) next.requestFocus() else { closeKeyboard(); next.requestFocus(); next.performClick() } }
            action != EditorInfo.IME_ACTION_UNSPECIFIED || event != null
        }
    }
    private val EditText.hidden get() = transformationMethod is PasswordTransformationMethod
    /** A field for a password shows it until it is told not to: being one line long takes the dots away. */
    private fun EditText.hide(on: Boolean) {
        val at = selectionStart
        transformationMethod = if (on) PasswordTransformationMethod.getInstance() else null; typeface = Typeface.DEFAULT; setSelection(at.coerceIn(0, length()))
    }
    private fun closeKeyboard() { (context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(view.windowToken, 0) }

    private fun form(mode: String) = signInForm(mode, null, null, null)
    private fun form(record: ServerRecord, message: String?) = signInForm(record.mode, record, null, message)

    /** [record]: a server from the list, whose address is known. [moved]: the new address of that server. */
    private fun signInForm(mode: String, record: ServerRecord?, moved: String?, message: String?) {
        forgetAway()
        val asks = mode == ServerRecord.CUSTOM && record == null
        val form = Form(record, record?.title ?: if (asks) "自己的服务器" else "专用服务器", if (asks) "Emby 或 Jellyfin" else moved ?: record?.address?.takeUnless { record.dedicated } ?: "自动选择可用线路")
        fun address() = moved ?: record?.address ?: form.address.text.toString()
        fun submit() {
            if (busy) return
            look?.cancel(); forgetAway(); repeats.viewer(); closeKeyboard(); form.say("正在登录…", working = true)
            // What was typed at this moment: the fields can be changed while the server is asked.
            val address = address(); val user = form.name.text.toString(); val password = form.password.text.toString()
            attempt({ problem ->
                form.fail(problem)
                // Who is there is all that is asked for again.
                if (problem.unanswered) repeat(form.away(mode, address) { look(form, mode, address, "，请再按一次「登录」") })
            }) { signIn.signIn(mode, address, user, password).let { (session, info) -> enter(session, mode, info.name, record?.key) } }
        }
        val reveal = TvButton(context, "显示密码") {}
        reveal.setOnClickListener { val hide = !form.password.hidden; form.password.hide(hide); reveal.text = if (hide) "显示密码" else "隐藏密码" }
        val fields = listOfNotNull(if (asks) "地址" to form.address else null, "用户名" to form.name, "密码" to form.password)
        val content = form.build(fields, TvButton(context, "登录", primary = true, onClick = ::submit), reveal, TvButton(context, if (first) "其他服务器" else "更换服务器") { stop(); servers(record?.key) })
        form.name.setText(record?.user); form.name.setSelection(form.name.length()); form.say(message, problem = message != null)
        if (asks) {
            var seen = ""
            form.address.onFocusChangeListener = View.OnFocusChangeListener { _, on ->
                val typed = form.address.text.toString().trim()
                if (!on && typed.isNotEmpty() && typed != seen && !busy) { seen = typed; repeats.viewer(); look(form, ServerRecord.CUSTOM, typed) }
            }
        }
        hint.text = "使用 Emby 或 Jellyfin 账户登录。\n在输入框上按确定键打开键盘。"
        this.form = form
        show(content, if (asks) form.address else if (form.name.length() > 0) form.password else form.name)
    }
    /** Says who is at the address as soon as it is typed: a mistake in it is found before the password is typed too. [then]: that 登录 was pressed already and has to be pressed again, which one press does. */
    private fun look(form: Form, mode: String, address: String, then: String = "") {
        look?.cancel(); forgetAway(); form.say("正在查找服务器…", working = true)
        look = scope.launch {
            try { signIn.find(mode, address).info.let { model.schedule(address).through(SystemClock.elapsedRealtime()); form.say("已找到「${it.name}」（${it.kind.name.lowercase().replaceFirstChar(Char::uppercase)}${it.version?.let { version -> " $version" } ?: ""}）$then") }; if (then.isNotEmpty()) form.viewOf(SignInProblem.Field.NONE).requestFocus() }
            catch (problem: SignInProblem) { form.say(problem.message, problem = true); if (problem.unanswered) repeat(form.away(mode, address) { look(form, mode, address, then) }) }
        }
    }

    private fun edit(record: ServerRecord) {
        forgetAway()
        val form = Form(record, "修改服务器", record.title)
        fun save() {
            val address = try { SignIn.checked(form.address.text.toString()) } catch (problem: SignInProblem) { form.fail(problem); return }
            model.setServers(model.servers.renamed(record.key, form.name.text.toString()))
            val named = model.servers.records.firstOrNull { it.key == record.key } ?: return
            // Another address may be another server: the kept sign-in is not sent there.
            if (address != record.address) signInForm(record.mode, named, address, null) else servers(record.key)
        }
        form.name.hint = record.name ?: "名称"; form.name.setText(record.alias ?: record.name); form.name.setSelection(form.name.length()); form.address.setText(record.address); form.address.setSelection(form.address.length())
        val content = form.build(listOf("名称" to form.name, "地址" to form.address), TvButton(context, "保存", primary = true, onClick = ::save), TvButton(context, "取消") { servers(record.key) })
        form.address.imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI
        hint.text = "名称只在这台电视上显示。\n换了地址要重新登录。"
        this.form = form; show(content, form.name)
    }

    // One attempt at a time

    private fun attempt(failed: (SignInProblem) -> Unit, work: suspend () -> Unit) {
        job = scope.launch {
            try { work() } catch (problem: SignInProblem) { failed(problem) } catch (error: CancellationException) { throw error }
            catch (error: Exception) { failed(SignInProblem("没有连接成功，请重试", SignInProblem.Field.NONE, error)) }
        }
    }
    /** The activity opens the home page of the new user, or leaves this page when the sign-in is the one in use. */
    private fun enter(session: Session, mode: String, name: String, replacing: String?) {
        val before = model.client.value
        model.stopPlayer(); model.signIn(session, mode, name, replacing)
        if (before != null && model.client.value === before) host.close()
    }
    private companion object {
        const val DEDICATED = "+dedicated"; const val CUSTOM = "+custom"
        const val NO_ANSWER_TYPED = "连不上服务器。请检查地址，也可能没有开机，或者网络断了。"
    }
}
