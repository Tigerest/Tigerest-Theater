package top.tigerest.tv.ui.settings

import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.text.method.PasswordTransformationMethod
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.TextView
import kotlinx.coroutines.launch
import top.tigerest.tv.ui.*

/**
 * A page to type on. The keyboard takes the lower half of a television, so nothing is typed inside a page that scrolls.
 * [submit] gets the texts and answers what is wrong with them, or null when it is done and the page may go.
 */
class FormScreen(host: Host, private val title: String, private val note: String?, private val fields: List<Field>, private val action: String, private val submit: suspend (List<String>) -> String?) : Screen(host) {
    class Field(val hint: String, val type: Int, val text: String = "", /** More than one: the text wraps. */ val lines: Int = 1, val limit: Int = 128, /** Every change, to keep a draft. */ val edited: (String) -> Unit = {})

    private lateinit var inputs: List<EditText>
    private lateinit var message: TextView
    private lateinit var send: TvButton
    private var busy = false
    private var onTop = false

    override fun create(): View {
        message = context.label(size = 14, color = Look.MUTED, lines = 3)
        send = TvButton(context, action, primary = true, ::submitted).apply { id = View.generateViewId() }
        inputs = fields.mapIndexed { index, field ->
            val last = index == fields.size - 1
            context.field(field.hint, field.type, if (last) EditorInfo.IME_ACTION_DONE else EditorInfo.IME_ACTION_NEXT).apply {
                if (field.lines > 1) {
                    // Wraps, and still has the key that ends the typing in place of one for a new line.
                    isSingleLine = false; setHorizontallyScrolling(false); setLines(field.lines); gravity = Gravity.TOP or Gravity.START; setRawInputType(field.type); setLineSpacing(0f, 1.25f)
                }
                // Being one line took the dots away again.
                if (field.type and InputType.TYPE_MASK_VARIATION == InputType.TYPE_TEXT_VARIATION_PASSWORD) transformationMethod = PasswordTransformationMethod.getInstance()
                if (last) nextFocusDownId = send.id
                filters = arrayOf(InputFilter.LengthFilter(field.limit)); setText(field.text); setSelection(text.length)
                addTextChangedListener(object : TextWatcher {
                    override fun beforeTextChanged(text: CharSequence?, start: Int, count: Int, after: Int) {}
                    override fun onTextChanged(text: CharSequence?, start: Int, before: Int, count: Int) {}
                    override fun afterTextChanged(text: Editable) { field.edited(text.toString()); if (!busy) say(if (field.lines > 1) "${text.codePoints().count()} / ${field.limit}" else "") }
                })
                setOnEditorActionListener { view, code, _ ->
                    if (code != EditorInfo.IME_ACTION_DONE) return@setOnEditorActionListener false
                    context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(view.windowToken, 0); send.requestFocus(); true
                }
            }
        }
        val form = context.column(14) {
            addView(context.label(title, 22, bold = true))
            if (note != null) addView(context.label(note, 14, Look.MUTED, lines = 4), linear(MATCH))
            inputs.forEach { addView(it, linear(MATCH)) }
            addView(context.row(12) { addView(send); addView(TvButton(context, "取消") { host.close() }); addView(message, linear(0, WRAP, 1f)) }, linear(MATCH))
        }
        return FrameLayout(context).apply { setBackgroundColor(Look.GROUND); clipChildren = false; addView(form, frame(context.dp(620), WRAP, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = context.dp(Look.EDGE_Y) }) }
    }
    override fun shown(first: Boolean) {
        onTop = true
        if (!first) return
        val input = inputs.firstOrNull { it.text.isEmpty() } ?: inputs.last()
        input.requestFocus(); input.postDelayed({ if (onTop && input.isFocused) context.getSystemService(InputMethodManager::class.java).showSoftInput(input, 0) }, 250)
    }
    override fun hidden() { onTop = false; view.windowToken?.let { context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(it, 0) } }
    /** Sends once more with the same texts, after a question over this page was answered. */
    fun submitted() {
        if (busy) return
        busy = true; say("请稍候…")
        scope.launch {
            val wrong = submit(inputs.map { it.text.toString() })
            busy = false
            if (wrong == null && onTop) host.close() else say(wrong.orEmpty(), Look.WARN)
        }
    }
    private fun say(text: String, color: Int = Look.MUTED) { message.text = text; message.setTextColor(color) }
}
