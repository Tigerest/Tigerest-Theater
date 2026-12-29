package top.tigerest.tv.ui.settings

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.media.MediaCodecList
import android.os.Build
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.leanback.widget.BaseGridView
import androidx.leanback.widget.OnChildViewHolderSelectedListener
import androidx.leanback.widget.VerticalGridView
import androidx.recyclerview.widget.RecyclerView
import top.tigerest.theater.BuildConfig
import top.tigerest.theater.DiagnosticsLog
import top.tigerest.theater.PlayerAccent
import top.tigerest.tv.core.HomeOrder
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.ui.*
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** The settings: what they are about at the left, one line for each at the right. Every one is kept and used at once. */
class SettingsScreen(host: Host) : Screen(host) {
    /** One line at the right. [ok] is what the OK button does. */
    private open class Line(val title: String, val help: String = "", val value: () -> String = { "" }, val ok: () -> Unit = {})
    /** The colours, side by side. */
    private class Colours(title: String, help: String, value: () -> String) : Line(title, help, value)
    private class Section(val title: String, val lines: List<Line>)

    private val settings by lazy { TvSettings(model.settings) }
    private val prefs get() = model.prefs
    private lateinit var sections: List<Section>
    private var current = 0
    private lateinit var names: VerticalGridView
    private lateinit var lines: VerticalGridView

    private fun line(setting: TvSettings.Setting): Line = if (setting.isSwitch) Line(setting.title, setting.help, setting::shown) { set(setting, !setting.on) }
        else Line(setting.title, setting.help, setting::shown) { host.choose(setting.title, setting.choices.map { Option(it.title) }, setting.at) { set(setting, setting.choices[it].value) } }
    private fun set(setting: TvSettings.Setting, value: Any) { setting.set(value); changed() }
    private fun switch(title: String, help: String, on: () -> Boolean, set: (Boolean) -> Unit) = Line(title, help, { if (on()) "开" else "关" }) { set(!on()); changed() }
    private fun <T> choice(title: String, help: String, options: List<T>, name: (T) -> String, now: () -> T, set: (T) -> Unit) =
        Line(title, help, { name(now()) }) { host.choose(title, options.map { Option(name(it)) }, options.indexOf(now())) { set(options[it]); changed() } }

    private fun sections() = listOf(
        Section("画面", settings.picture.map(::line)),
        Section("声音", settings.sound.map(::line)),
        Section("字幕", settings.subtitles.map(::line)),
        Section("弹幕", settings.danmaku.map(::line) + Line("弹幕服务地址", "留空使用大河弹幕服务；也可以填写兼容弹弹play API 的服务地址。", { settings.apiServer.ifEmpty { "大河弹幕服务" } }, ::typeApiServer)),
        Section("播放", listOf(
            switch("自动播放下一集", "一集播完后，从头播放同一季的下一集。按返回退出、播放失败或没有下一集时停止。只影响这台电视。", prefs::autoNext) { prefs.autoNext = it },
            line(settings.speed),
            Line("跳过片头", "按媒体服务器里这个用户的「片头跳过」设置执行：自动跳过、显示跳过按钮，或不跳过。服务器识别过片头的剧集才有。请在服务器的网页里修改。", { "跟随服务器" }) { host.notice("片头跳过在媒体服务器的网页里设置。") },
            Line("恢复默认播放设置", "画面、声音、字幕、弹幕和播放的选择回到最初的样子，弹幕服务地址不变。") { host.confirm("恢复默认播放设置？", "界面的设置和登录的服务器不受影响。", "恢复默认") { settings.reset(); prefs.autoNext = false; changed(); host.notice("已恢复默认播放设置。") } },
        )),
        Section("界面", listOf(
            Colours("主题色", "标出焦点、选中和进度，播放键保持白色。", ::accentName),
            choice("首页排序", "首页每个媒体库里的作品按什么排列。", HomeOrder.entries.toList(), HomeOrder::title, prefs::homeOrder) { prefs.homeOrder = it },
            choice("首页最后一项", "首页左侧媒体库之外的那一项。继续观看：汇总所有媒体库里看了一部分的作品；收藏：汇总你收藏的作品。", HomeSummary.entries.toList(), HomeSummary::title, prefs::homeSummary) { prefs.homeSummary = it },
            switch("新海报墙", "番剧媒体库按季展示，带放送状态、筛选和新番时间表。关掉后用原来的海报墙。", prefs::animeWall) { prefs.animeWall = it },
            switch("获取番剧资料", "向大河后端发送片库里作品的 TMDB 编号和季号，取回中文标签、评分、制作和播出时间；不发送账号和观看记录。关掉后只用媒体服务器的数据。", prefs::animeMetadata) { prefs.animeMetadata = it },
        )),
        Section("诊断与关于", listOf(
            Line("版本", "大河影院 TV 测试版", { BuildConfig.VERSION_NAME + if (BuildConfig.GIT_REVISION.isEmpty()) "" else "（${BuildConfig.GIT_REVISION}）" }) { host.open(TextScreen(host, "测试版说明") { BETA }) },
            Line("测试版说明", "哪些地方还没有试过，遇到问题怎样反馈。") { host.open(TextScreen(host, "测试版说明") { BETA }) },
            Line("诊断日志", "这台电视的解码能力和最近 10 分钟的播放记录，不含服务器地址和账号。只显示在屏幕上，不会发送。") { host.open(TextScreen(host, "诊断日志", fixed = true) { diagnostics(context) }) },
            Line("开源许可", "这个应用使用的开源软件和它们的许可证。", ok = ::licences),
        )),
    )

    override fun create(): View {
        sections = sections()
        names = grid(dp(2)).apply {
            adapter = object : Adapter() {
                override fun getItemCount() = sections.size
                override fun onCreateViewHolder(parent: ViewGroup, type: Int) = Holder(TvButton(context, "") { lines.requestFocus() }.apply { gravity = Gravity.CENTER_VERTICAL or Gravity.START; layoutParams = ViewGroup.LayoutParams(MATCH, WRAP) })
                override fun onBindViewHolder(holder: Holder, position: Int) { (holder.itemView as TvButton).apply { text = sections[position].title; isSelected = position == current } }
            }
            setOnChildViewHolderSelectedListener(object : OnChildViewHolderSelectedListener() {
                override fun onChildViewHolderSelected(parent: RecyclerView, child: RecyclerView.ViewHolder?, position: Int, subposition: Int) { if (position >= 0) select(position) }
            })
            setPadding(dp(8), dp(4), dp(8), dp(Look.EDGE_Y)); clipToPadding = false // Room for the button that grows.
        }
        lines = grid(dp(4)).apply {
            adapter = object : Adapter() {
                override fun getItemCount() = sections[current].lines.size
                override fun getItemViewType(position: Int) = if (sections[current].lines[position] is Colours) 1 else 0
                override fun onCreateViewHolder(parent: ViewGroup, type: Int) = Holder(if (type == 1) ColourRow(context, ::accent, ::typeAccent) else SettingRow(context))
                override fun onBindViewHolder(holder: Holder, position: Int) { val line = sections[current].lines[position]; when (val view = holder.itemView) { is SettingRow -> view.show(line.title, line.value(), line.help, line.ok); is ColourRow -> view.show(line.title, line.value(), line.help, settings.accent) } }
            }
            setPadding(dp(6), 0, dp(6), dp(Look.EDGE_Y)); clipToPadding = false
        }
        return FrameLayout(context).apply {
            setBackgroundColor(Look.GROUND)
            addView(context.label("设置", 24, bold = true), frame(WRAP, WRAP).apply { leftMargin = dp(Look.EDGE_X); topMargin = dp(Look.EDGE_Y) })
            addView(names, frame(dp(188), MATCH).apply { leftMargin = dp(Look.EDGE_X - 8); topMargin = dp(TOP - 4) })
            addView(lines, frame().apply { leftMargin = dp(Look.EDGE_X + 172 + 22); rightMargin = dp(Look.EDGE_X); topMargin = dp(TOP) })
        }
    }
    private fun grid(gap: Int) = VerticalGridView(context).apply {
        setItemSpacing(gap); itemAnimator = null; clipChildren = false; setHasFixedSize(true)
        // Scrolls only when the next line would not be seen, like any list of settings.
        windowAlignment = BaseGridView.WINDOW_ALIGN_BOTH_EDGE; windowAlignmentOffsetPercent = 60f
    }
    private fun dp(value: Number) = context.dp(value)
    @SuppressLint("NotifyDataSetChanged") // Another section shares no line with the last one.
    private fun select(position: Int) {
        if (position == current) return
        val before = current; current = position
        names.post { for (at in listOf(before, position)) names.adapter?.notifyItemChanged(at, Unit) }
        lines.adapter?.notifyDataSetChanged(); lines.selectedPosition = 0
    }
    /** The values of the section shown; its views stay, and with them the focus. */
    private fun changed() { lines.adapter?.run { notifyItemRangeChanged(0, itemCount, Unit) } }
    override fun shown(first: Boolean) { if (!first) changed() }
    override fun back(): Boolean { if (!lines.hasFocus()) return false; names.requestFocus(); return true }

    // The colour

    private fun accentName(): String { val hex = settings.accent.uppercase(); return TvSettings.ACCENTS.firstOrNull { it.first == hex }?.second ?: "自定义 $hex" }
    private fun accent(hex: String): Boolean {
        if (!settings.setAccent(hex)) return false
        Look.accent = PlayerAccent.of(settings.accent)
        changed(); names.adapter?.run { notifyItemRangeChanged(0, itemCount, Unit) }; for (at in 0 until names.childCount) names.getChildAt(at).onVisibilityAggregated(true)
        return true
    }
    private fun typeAccent() = host.open(FormScreen(host, "自定义主题色", "现在是 ${settings.accent}。输入 # 加六位十六进制数，例如 #5CDEC6，# 可以不写。太暗的颜色会在界面里调亮。",
        listOf(FormScreen.Field("#RRGGBB", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, limit = 7)), "使用这个颜色") { (hex) ->
        if (accent(if (hex.startsWith("#")) hex else "#$hex")) null else "请输入 # 加六位十六进制数，例如 #5CDEC6。"
    })

    private fun typeApiServer() = host.open(FormScreen(host, "弹幕服务地址", "留空使用大河弹幕服务；也可以填写兼容弹弹play API 的 HTTP(S) 服务地址，地址可以带路径。",
        listOf(FormScreen.Field("留空使用大河弹幕服务", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI, settings.apiServer, limit = 1024)), "保存") { (address) -> settings.setApiServer(address) })

    private fun licences() {
        val files = runCatching { context.assets.list("licenses") }.getOrNull().orEmpty().filter { it.endsWith(".txt") }.sortedBy { if (it == "NOTICE.txt") "" else it.lowercase() }
        host.choose("开源许可", files.map { Option(if (it == "NOTICE.txt") "使用的软件一览" else it.removeSuffix(".txt")) }) { at ->
            host.open(TextScreen(host, if (files[at] == "NOTICE.txt") "使用的软件一览" else files[at].removeSuffix(".txt"), fixed = true) { context.assets.open("licenses/${files[at]}").bufferedReader().use { it.readText() } })
        }
    }

    private companion object {
        const val TOP = 68
        val BETA = """
            这是大河影院的电视版，目前是测试版。

            已经试过的：在 Android 9 和 Android 14 的电视模拟器上浏览和播放。

            还没有试过的：真实的电视和电视盒子。不同芯片的硬件解码、HDR 输出、环绕声和遥控器的特殊按键都可能和模拟器不一样。

            没有的功能：把杜比或 DTS 音轨原样交给功放、画面增强滤镜、补帧。

            遇到问题时：先打开「设置 → 诊断与关于 → 诊断日志」拍一张照片，再到 GitHub 的 Tigerest/Tigerest-Theater 提交 Issue，写上电视或盒子的型号、片源的格式和当时的操作。
        """.trimIndent()

        fun diagnostics(context: Context): String {
            val memory = ActivityManager.MemoryInfo().also { context.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
            val display = context.getSystemService(android.hardware.display.DisplayManager::class.java).getDisplay(android.view.Display.DEFAULT_DISPLAY)
            val now = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss").withZone(ZoneId.systemDefault()).format(Instant.now())
            // The same decoder under two names is one; what Android runs on the processor itself is not hardware.
            val decoders = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { !it.isEncoder && !it.name.startsWith("OMX.google.") && !it.name.startsWith("c2.android.") && !it.name.startsWith("c2.google.") }
            val formats = listOf("H.264" to "video/avc", "HEVC" to "video/hevc", "VP9" to "video/x-vnd.on2.vp9", "AV1" to "video/av01", "杜比视界" to "video/dolby-vision").joinToString("\n") { (name, type) ->
                val found = decoders.filter { codec -> codec.supportedTypes.any { it.equals(type, true) } }
                val size = found.mapNotNull { codec -> runCatching { codec.getCapabilitiesForType(type).videoCapabilities?.run { "${supportedWidths.upper}×${supportedHeights.upper}" } }.getOrNull() }.firstOrNull()
                "  $name：${if (found.isEmpty()) "没有硬件解码器" else found.map { it.name }.distinct().joinToString() + (size?.let { "，最大 $it" } ?: "")}"
            }
            @Suppress("DEPRECATION") // The mode's own HDR types are Android 14's.
            val hdr = display?.hdrCapabilities?.supportedHdrTypes?.joinToString { mapOf(1 to "杜比视界", 2 to "HDR10", 3 to "HLG", 4 to "HDR10+")[it] ?: "$it" }.orEmpty().ifEmpty { "不支持" }
            val log = DiagnosticsLog.app.collect().optString("logText").ifBlank { "最近 10 分钟没有播放记录。" }
            return """
                时间：$now
                版本：${BuildConfig.VERSION_NAME} ${BuildConfig.GIT_REVISION}
                设备：${Build.MANUFACTURER} ${Build.MODEL}，Android ${Build.VERSION.RELEASE}（API ${Build.VERSION.SDK_INT}），${Build.SUPPORTED_ABIS.joinToString()}
                内存：${memory.totalMem shr 20} MB，可用 ${memory.availMem shr 20} MB
                画面：${display?.mode?.run { "$physicalWidth×$physicalHeight @ ${"%.2f".format(refreshRate)} Hz" }}，HDR：$hdr
                视频解码：
            """.trimIndent() + "\n$formats\n\n—— 播放记录（时间为 UTC）——\n$log"
        }
    }
}

private class Holder(view: View) : RecyclerView.ViewHolder(view)
private abstract class Adapter : RecyclerView.Adapter<Holder>()

/** Title and help at the left, what is chosen at the right. */
@SuppressLint("ViewConstructor")
private class SettingRow(context: Context) : LinearLayout(context) {
    private val title = context.label(size = 15)
    private val help = context.label(size = 12, lines = 3)
    private val value = context.label(size = 14, lines = 2).apply { gravity = Gravity.END; maxWidth = dp(230) }
    init {
        orientation = HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; isFocusable = true; isClickable = true; setPadding(dp(16), dp(11), dp(16), dp(11)); layoutParams = ViewGroup.LayoutParams(MATCH, WRAP)
        addView(context.column(4) { addView(title); addView(help) }, linear(0, WRAP, 1f)); addView(value, linear().apply { marginStart = dp(20) }); paint()
    }
    fun show(title: String, value: String, help: String, ok: () -> Unit) {
        this.title.text = title; this.value.text = value; this.help.text = help; this.help.visible(help.isNotEmpty()); contentDescription = "$title $value"; setOnClickListener { ok() }; paint()
    }
    override fun onFocusChanged(on: Boolean, direction: Int, previous: Rect?) { super.onFocusChanged(on, direction, previous); paint() }
    private fun paint() {
        background = if (isFocused) round(Color.WHITE, dp(8).toFloat()) else null
        title.setTextColor(if (isFocused) Look.INK else Look.TEXT); help.setTextColor(if (isFocused) 0xFF4A5160.toInt() else Look.MUTED); value.setTextColor(if (isFocused) Look.INK else Look.accent)
    }
}

/** The colours to choose from, and one to type. */
@SuppressLint("ViewConstructor")
private class ColourRow(context: Context, pick: (String) -> Unit, type: () -> Unit) : LinearLayout(context) {
    private val value = context.label(size = 14)
    private val title = context.label(size = 15)
    private val help = context.label(size = 12, color = Look.MUTED, lines = 2)
    private val dots = TvSettings.ACCENTS.map { (hex, name) -> Dot(context, Color.parseColor(hex)) { pick(hex) }.apply { contentDescription = name; tag = hex } }
    init {
        orientation = VERTICAL; setPadding(dp(16), dp(11), dp(16), dp(11)); layoutParams = ViewGroup.LayoutParams(MATCH, WRAP); clipChildren = false; clipToPadding = false
        addView(context.row { addView(title, linear(0, WRAP, 1f)); addView(value) }, linear(MATCH)); addView(help, linear().apply { topMargin = dp(4) })
        addView(context.row(12) { dots.forEach { addView(it, linear(dp(52), dp(34))) }; addView(TvButton(context, "自定义…", onClick = type)) }, linear().apply { topMargin = dp(10) })
    }
    fun show(title: String, value: String, help: String, chosen: String) { this.title.text = title; this.value.text = value; this.value.setTextColor(Look.accent); this.help.text = help; dots.forEach { it.isSelected = (it.tag as String).equals(chosen, true) } }
    private class Dot(context: Context, private val colour: Int, onClick: () -> Unit) : View(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        init { isFocusable = true; isClickable = true; defaultFocusHighlightEnabled = false; setOnClickListener { onClick() } }
        override fun onFocusChanged(on: Boolean, direction: Int, previous: Rect?) { super.onFocusChanged(on, direction, previous); invalidate() }
        override fun setSelected(selected: Boolean) { super.setSelected(selected); invalidate() }
        override fun onDraw(canvas: Canvas) {
            val gap = dp(4).toFloat(); val radius = dp(9).toFloat()
            if (isFocused) { paint.style = Paint.Style.STROKE; paint.strokeWidth = gap / 2; paint.color = Color.WHITE; canvas.drawRoundRect(gap / 4, gap / 4, width - gap / 4, height - gap / 4, radius, radius, paint) }
            paint.style = Paint.Style.FILL; paint.color = colour; canvas.drawRoundRect(gap, gap, width - gap, height - gap, radius - gap / 2, radius - gap / 2, paint)
            if (isSelected) { paint.color = Look.INK; canvas.drawCircle(width / 2f, height / 2f, dp(4).toFloat(), paint) }
        }
    }
}
