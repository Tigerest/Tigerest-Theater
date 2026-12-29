package top.tigerest.tv.ui

import android.animation.TimeInterpolator
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.os.Build
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.WindowInsets
import android.view.animation.DecelerateInterpolator
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

/**
 * The look of the television client: the colours of the v3 design, sizes for a screen three metres away. A 1080p
 * television is 960 × 540 dp, so an Apple TV measure is halved here.
 *
 * Rules that keep a box with four slow cores fluent: no blur and no shadow, nothing translucent over a moving list, a
 * focused view changes only its scale and its ring (both drawn by the graphics chip), pictures only through Images.
 */
object Look {
    const val GROUND = 0xFF10131A.toInt()
    const val SURFACE = 0xFF191E28.toInt()
    const val RAISED = 0xFF262D3A.toInt()
    const val TEXT = 0xFFF6F8FC.toInt()
    const val MUTED = 0xFFA6AEBD.toInt()
    const val FAINT = 0xFF6D7687.toInt()
    /** Text on the accent colour or on white. */
    const val INK = 0xFF14161C.toInt()
    const val WARN = 0xFFFF9F5A.toInt()
    /** The viewer's colour, set by the activity from the settings. */
    var accent = 0xFFFFB638.toInt()
    /** The page's own edge: televisions may cut off the outermost part of the picture. */
    const val EDGE_X = 40
    const val EDGE_Y = 22
    val ease: TimeInterpolator = DecelerateInterpolator(1.6f)
}
fun Context.dp(value: Number): Int = Math.round(value.toFloat() * resources.displayMetrics.density)
fun View.dp(value: Number): Int = context.dp(value)

const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT

fun Context.label(text: CharSequence = "", size: Number = 14, color: Int = Look.TEXT, bold: Boolean = false, lines: Int = 1): TextView = TextView(this).apply {
    this.text = text; setTextSize(TypedValue.COMPLEX_UNIT_DIP, size.toFloat()); setTextColor(color); includeFontPadding = false
    if (bold) typeface = Typeface.DEFAULT_BOLD
    maxLines = lines; ellipsize = TextUtils.TruncateAt.END; if (lines > 1) setLineSpacing(0f, 1.25f)
}
fun round(color: Int, radius: Float, stroke: Int = 0, strokeColor: Int = 0): GradientDrawable = GradientDrawable().apply { setColor(color); cornerRadius = radius; if (stroke > 0) setStroke(stroke, strokeColor) }
fun View.visible(on: Boolean) { visibility = if (on) View.VISIBLE else View.GONE }
fun Context.column(gap: Number = 0, build: LinearLayout.() -> Unit = {}) = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gapped(gap); build() }
fun Context.row(gap: Number = 0, build: LinearLayout.() -> Unit = {}) = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; gapped(gap); build() }
private fun LinearLayout.gapped(gap: Number) {
    if (gap.toFloat() <= 0) return
    showDividers = LinearLayout.SHOW_DIVIDER_MIDDLE
    dividerDrawable = GradientDrawable().apply { setColor(0); setSize(context.dp(gap), context.dp(gap)) }
    // A row or column that lets a focused child grow over its edge.
    clipChildren = false; clipToPadding = false
}
fun linear(width: Int = WRAP, height: Int = WRAP, weight: Float = 0f) = LinearLayout.LayoutParams(width, height, weight)
fun frame(width: Int = MATCH, height: Int = MATCH, gravity: Int = Gravity.NO_GRAVITY) = FrameLayout.LayoutParams(width, height, gravity)

/** A button. Focused it is white with dark text; [primary] stands out before that, [selected] marks the choice in use. */
class TvButton(context: Context, text: CharSequence, private val primary: Boolean = false, onClick: () -> Unit) : TextView(context) {
    private var painted = 0
    init {
        this.text = text; isFocusable = true; isClickable = true; gravity = Gravity.CENTER; includeFontPadding = false; maxLines = 1; ellipsize = TextUtils.TruncateAt.END
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, 14f); setPadding(dp(16), dp(9), dp(16), dp(9)); minimumWidth = dp(44); typeface = Typeface.DEFAULT_BOLD
        paintStates(); setOnClickListener { onClick() }
        onFocusChangeListener = OnFocusChangeListener { view, on -> view.animate().scaleX(if (on) 1.06f else 1f).scaleY(if (on) 1.06f else 1f).setDuration(130).setInterpolator(Look.ease).start() }
    }
    private fun paintStates() {
        painted = Look.accent
        val radius = dp(20).toFloat()
        val rest = if (primary) round(0xFF343C4C.toInt(), radius) else round(Look.SURFACE, radius)
        background = StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_focused), round(Color.WHITE, radius))
            addState(intArrayOf(android.R.attr.state_selected), round(Look.SURFACE, radius, dp(1.5), Look.accent))
            addState(intArrayOf(), rest)
        }
        setTextColor(ColorStateList(arrayOf(intArrayOf(android.R.attr.state_focused), intArrayOf(-android.R.attr.state_enabled), intArrayOf(android.R.attr.state_selected), intArrayOf()), intArrayOf(Look.INK, Look.FAINT, Look.accent, Look.TEXT)))
    }
    override fun setEnabled(enabled: Boolean) { super.setEnabled(enabled); isFocusable = enabled }
    /** A page comes back after another one changed the viewer's colour. */
    override fun onVisibilityAggregated(visible: Boolean) { super.onVisibilityAggregated(visible); if (visible && painted != Look.accent) paintStates() }
}

/**
 * Something with a picture or a surface to choose: grows a little and gets a ring in the accent colour. The content is
 * clipped to round corners by the graphics chip. Its parents must not clip their children.
 */
open class FocusCard(context: Context, private val radius: Float = context.dp(7).toFloat(), private val grow: Float = 1.07f) : FrameLayout(context) {
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = context.dp(2.5).toFloat() }
    /** Where children go; clipped, while the ring is drawn around it. */
    val content = FrameLayout(context).apply {
        outlineProvider = object : ViewOutlineProvider() { override fun getOutline(view: View, outline: Outline) = outline.setRoundRect(0, 0, view.width, view.height, radius) }
        clipToOutline = true
    }
    var onFocused: ((Boolean) -> Unit)? = null
    init {
        isFocusable = true; isClickable = true; clipChildren = false; clipToPadding = false; setWillNotDraw(false)
        super.addView(content, frame())
    }
    override fun onFocusChanged(on: Boolean, direction: Int, previous: android.graphics.Rect?) {
        super.onFocusChanged(on, direction, previous)
        animate().scaleX(if (on) grow else 1f).scaleY(if (on) grow else 1f).setDuration(140).setInterpolator(Look.ease).start()
        translationZ = if (on) 1f else 0f // Over its neighbours; without an outline of its own it casts no shadow.
        invalidate(); onFocused?.invoke(on)
    }
    override fun dispatchDraw(canvas: Canvas) {
        super.dispatchDraw(canvas)
        if (!isFocused) return
        val out = ring.strokeWidth * 0.9f; ring.color = Look.accent
        canvas.drawRoundRect(content.left - out, content.top - out, content.right + out, content.bottom + out, radius + out, radius + out, ring)
    }
}

/** One line to type into. The remote's OK opens the keyboard. */
fun Context.field(hint: String, type: Int, action: Int): EditText = Field(this).apply {
    this.hint = hint; inputType = type; imeOptions = action or android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI; isSingleLine = true
    setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15f); setTextColor(Look.TEXT); setHintTextColor(Look.FAINT); setPadding(dp(16), dp(11), dp(16), dp(11))
    background = StateListDrawable().apply {
        addState(intArrayOf(android.R.attr.state_focused), round(Look.RAISED, dp(8).toFloat(), dp(2), Look.accent)); addState(intArrayOf(), round(Look.SURFACE, dp(8).toFloat()))
    }
}
/**
 * Closed with BACK, the keyboard of some televisions (Google's own among them) still swallows the arrow keys, and Android 9
 * lets a field keep up and down for itself: it could never be left. While the keyboard is closed the keys are taken before it.
 */
private class Field(context: Context) : EditText(context) {
    override fun onKeyPreIme(code: Int, event: KeyEvent): Boolean {
        val open = keyboardOpen(); val up = code == KeyEvent.KEYCODE_DPAD_UP; val down = code == KeyEvent.KEYCODE_DPAD_DOWN
        if (open || !up && !down && code != KeyEvent.KEYCODE_DPAD_LEFT && code != KeyEvent.KEYCODE_DPAD_RIGHT) return super.onKeyPreIme(code, event)
        val line = layout?.getLineForOffset(selectionEnd.coerceAtLeast(0)) ?: 0
        // Within the text the cursor moves; from its first and last line the focus does.
        if (up && line == 0 || down && line >= lineCount - 1) { if (event.action == KeyEvent.ACTION_DOWN) (if (up) FOCUS_UP else FOCUS_DOWN).let { focusSearch(it)?.requestFocus(it) } }
        // At an end of the text the focus goes on within the field's row; a form has nothing else in it.
        else if (!up && !down && (if (code == KeyEvent.KEYCODE_DPAD_LEFT) selectionEnd <= 0 else selectionEnd >= length())) {
            if (event.action == KeyEvent.ACTION_DOWN) (parent as? ViewGroup)?.let { android.view.FocusFinder.getInstance().findNextFocus(it, this, if (code == KeyEvent.KEYCODE_DPAD_LEFT) FOCUS_LEFT else FOCUS_RIGHT) }?.requestFocus()
        } else if (event.action == KeyEvent.ACTION_DOWN) onKeyDown(code, event) else onKeyUp(code, event)
        return true
    }
    private fun keyboardOpen(): Boolean {
        if (Build.VERSION.SDK_INT >= 30) return rootWindowInsets?.isVisible(WindowInsets.Type.ime()) != false
        val frame = Rect(); getWindowVisibleDisplayFrame(frame); val open = rootView.height - frame.bottom > dp(60)
        // A keyboard that covers nothing cannot be told from none: only one that was seen can be missed.
        if (open) seen = true
        return open || !seen
    }
    private companion object { var seen = false }
}
fun Context.spinner(size: Number = 28): ProgressBar = ProgressBar(this).apply { isIndeterminate = true; indeterminateTintList = ColorStateList.valueOf(Look.accent); layoutParams = ViewGroup.LayoutParams(dp(size), dp(size)) }
/** A solid colour that fades to nothing, to lay over a picture. [stops]: colours from the first edge to the other. */
fun gradient(orientation: GradientDrawable.Orientation, vararg stops: Int): Drawable = GradientDrawable(orientation, stops)
fun alpha(color: Int, part: Float) = (color and 0xFFFFFF) or ((part * 255).toInt() shl 24)
