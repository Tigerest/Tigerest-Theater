package top.tigerest.tv.ui.player

import android.content.Context
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import top.tigerest.tv.ui.*

/** The controls of the bar, in their order. */
enum class Control(val title: String) { PLAY("暂停"), PREVIOUS("上一集"), NEXT("下一集"), EPISODES("选集"), SUBTITLES("字幕"), AUDIO("音轨"), DANMAKU("弹幕"), SPEED("倍速"), CHAPTERS("章节"), PICTURE("画面"), INFO("信息"), REPORT("上报问题") }

/** Title, timeline and controls at the lower edge of the picture. */
class PlayerBar(context: Context, private val onControl: (Control) -> Unit) : LinearLayout(context) {
    private val title = context.label(size = 21, bold = true)
    private val note = context.label(size = 14, color = 0xFFC9D0DC.toInt())
    val timeline = Timeline(context)
    private val buttons = Control.entries.associateWith { control -> TvButton(context, control.title) { onControl(control) }.apply { setPadding(dp(14), dp(9), dp(14), dp(9)) } }

    init {
        orientation = VERTICAL; setPadding(dp(Look.EDGE_X), dp(44), dp(Look.EDGE_X), dp(Look.EDGE_Y)); clipChildren = false; clipToPadding = false
        background = gradient(GradientDrawable.Orientation.BOTTOM_TOP, 0xF00A0C10.toInt(), 0xC80A0C10.toInt(), 0x000A0C10)
        addView(title); addView(note, linear().apply { topMargin = dp(5) }); addView(timeline, linear(MATCH))
        addView(context.row(8) { buttons.values.forEach { addView(it) } }, linear().apply { topMargin = dp(8) })
    }
    fun show(title: String, note: String) { if (this.title.text != title) this.title.text = title; if (this.note.text != note) this.note.text = note; this.note.visible(note.isNotEmpty()) }
    fun button(control: Control): TvButton = buttons.getValue(control)
    fun offer(control: Control, on: Boolean) = button(control).visible(on)
    /** One that leads nowhere now keeps its place, and the focus. */
    fun dim(control: Control, on: Boolean) { button(control).alpha = if (on) .45f else 1f }
    fun word(control: Control, text: String) { button(control).let { if (it.text != text) it.text = text } }
}

/** 下一集 near the end: one press plays it, BACK sends it away. */
class NextCard(context: Context, onClick: () -> Unit) : FocusCard(context, grow = 1.03f) {
    val picture = ImageView(context).apply { scaleType = ImageView.ScaleType.CENTER_CROP; setBackgroundColor(Look.RAISED) }
    private val head = context.label(size = 13, color = Look.accent, bold = true)
    private val name = context.label(size = 15, bold = true, lines = 2)
    init {
        content.setBackgroundColor(Look.SURFACE); setOnClickListener { onClick() }
        content.addView(context.row { addView(picture, linear(dp(PICTURE), dp(PICTURE * 9 / 16))); addView(context.column(5) { setPadding(dp(14), 0, dp(14), 0); addView(head); addView(name); addView(context.label("确定键播放 · 返回键关闭", 11, Look.MUTED)) }, linear(0, WRAP, 1f)) }, frame())
    }
    fun show(title: String, seconds: Int?) { val text = if (seconds == null) "下一集" else "$seconds 秒后播放下一集"; if (head.text != text) head.text = text; if (name.text != title) name.text = title; contentDescription = "下一集 $title" }
    companion object { const val PICTURE = 144; const val WIDTH = 360 }
}

/** Words in the middle with the ways on: an error, the end of a film. */
class MessageBox(context: Context) : FrameLayout(context) {
    private val title = context.label(size = 20, bold = true, lines = 2).apply { gravity = Gravity.CENTER }
    private val text = context.label(size = 15, color = Look.MUTED, lines = 5).apply { gravity = Gravity.CENTER }
    private var act: () -> Unit = {}; private var leave: () -> Unit = {}; private var report: (() -> Unit)? = null
    private val yes = TvButton(context, "", primary = true) { act() }; private val no = TvButton(context, "返回") { leave() }
    private val tell = TvButton(context, Control.REPORT.title) { report?.invoke() }
    init {
        visible(false); isClickable = true; isFocusable = false; setBackgroundColor(0xE6080A0E.toInt())
        addView(context.column(14) { gravity = Gravity.CENTER_HORIZONTAL; addView(title); addView(text); addView(context.row(12) { addView(yes); addView(tell); addView(no) }, linear().apply { topMargin = dp(6) }) }, frame(dp(560), WRAP, Gravity.CENTER))
    }
    fun show(title: String, text: String, yes: String, act: () -> Unit, leave: () -> Unit, report: (() -> Unit)? = null) {
        if (this.title.text != title) this.title.text = title; if (this.text.text != text) this.text.text = text; if (this.yes.text != yes) this.yes.text = yes
        this.act = act; this.leave = leave; this.report = report; tell.visible(report != null)
        if (visibility != View.VISIBLE) { visible(true); this.yes.requestFocus() }
    }
    fun hide() = visible(false)
    /** A page over it is gone: back to the button that opened it. */
    fun focusReport() = tell.requestFocus()
}
