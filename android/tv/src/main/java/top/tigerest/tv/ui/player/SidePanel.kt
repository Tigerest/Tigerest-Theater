package top.tigerest.tv.ui.player

import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.StateListDrawable
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.leanback.widget.VerticalGridView
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.RecyclerView
import top.tigerest.tv.ui.*

/** A line of a panel. Two lines with the same [key] are the same line in another state: the focus stays on it. */
class Row(
    val key: String, val title: String, val note: String? = null, val value: String? = null,
    /** In use or not; null for a line that is no choice. */
    val mark: Boolean? = null, val kind: Kind = Kind.LINE,
    /** LEFT and RIGHT change the value: the direction, and whether the key has been held for a while. */
    val step: ((Int, Boolean) -> Unit)? = null,
    /** For a FIELD: what was confirmed on the keyboard, and every change, so that nothing is lost of what was not. */
    val typed: ((String) -> Unit)? = null, val edited: ((String) -> Unit)? = null,
    /** The last one: a line is written with what OK does behind it. */
    val click: (() -> Unit)? = null,
) {
    /** READ: a paragraph to read, which can have the focus so that a long text scrolls. */
    enum class Kind { LINE, HEAD, TEXT, BUSY, FIELD, READ }
    fun looksLike(other: Row) = title == other.title && note == other.note && value == other.value && mark == other.mark && kind == other.kind && (step == null) == (other.step == null)
}
/** What a panel shows. [rows] is asked again at every refresh; [start] is the line that has the focus first. */
class PanelPage(
    val title: String, /** Its values change while the film runs. */ val live: Boolean = false, val start: () -> String? = { null },
    /** What RIGHT does from every line, and its words beside the title: a long list has its other choices out of reach. */
    val right: () -> Pair<String, () -> Unit>? = { null }, val rows: () -> List<Row>,
)

/** The panel at the right edge. Pages lie on each other; one below keeps its place. */
class SidePanel(context: Context, private val onClosed: () -> Unit) : FrameLayout(context) {
    private class Shown(val page: PanelPage, val view: View, val grid: VerticalGridView, val hint: TextView, val rows: Rows) { var placed = false; /** The line the next page was opened from. */ var from: String? = null }
    private val stack = ArrayDeque<Shown>()
    val open get() = stack.isNotEmpty()
    val top: PanelPage? get() = stack.lastOrNull()?.page
    /** On top or below; gone however the panel lost it. */
    fun holds(page: PanelPage?) = stack.any { it.page === page }

    init { visible(false); setBackgroundColor(Look.SURFACE); isClickable = true; isFocusable = false }
    /** Instead of whatever is open. */
    fun show(page: PanelPage) { while (stack.isNotEmpty()) removeView(stack.removeLast().view); push(page) }
    fun push(page: PanelPage) {
        val rows = Rows()
        val grid = VerticalGridView(context).apply { setPadding(dp(12), 0, dp(12), dp(Look.EDGE_Y)); clipToPadding = false; setItemSpacing(dp(2)); itemAnimator = null; adapter = rows }
        val hint = context.label(size = 13, color = Look.MUTED)
        val head = LinearLayout(context).apply { gravity = Gravity.CENTER_VERTICAL; setPadding(dp(24), dp(Look.EDGE_Y + 6), dp(24), dp(12)); addView(context.label(page.title, 19, bold = true), linear(0, WRAP, 1f)); addView(hint) }
        val view = context.column { addView(head); addView(grid, linear(MATCH, 0, 1f)) }
        val under = stack.lastOrNull(); val shown = Shown(page, view, grid, hint, rows)
        under?.let { it.from = it.rows.list.getOrNull(it.grid.selectedPosition)?.key }
        stack.addLast(shown); addView(view, frame()); visible(true); update(shown); grid.requestFocus(); under?.view?.visible(false)
    }
    /** One page back; closes the panel at the last one. */
    fun pop() {
        val gone = stack.removeLastOrNull() ?: return
        hideKeyboard()
        val under = stack.lastOrNull()
        if (under == null) { visible(false); removeView(gone.view); onClosed(); return }
        // From the start: a grid that hears of new lines while it is given the focus counts them twice.
        under.rows.reset(under.page.rows()); under.grid.adapter = under.rows; under.grid.selectedPosition = under.rows.list.indexOfFirst { it.key == under.from }.coerceAtLeast(0)
        under.view.visible(true); under.grid.requestFocus(); removeView(gone.view)
    }
    fun popTo(depth: Int) { while (stack.size > maxOf(depth, 1)) pop() }
    /** Without a word to the owner: the page is replaced by something else or ends. */
    fun drop() { if (!open) return; hideKeyboard(); while (stack.isNotEmpty()) removeView(stack.removeLast().view); visible(false) }
    fun refresh() { stack.lastOrNull()?.let(::update) }
    /** The page is about something else now: its [PanelPage.start] has the focus, wherever it was. */
    fun restart() { stack.lastOrNull()?.placed = false; refresh() }
    private fun update(shown: Shown) {
        shown.rows.show(shown.page.rows()); shown.page.right()?.first.let { shown.hint.text = it; shown.hint.visible(it != null) }
        if (shown.placed) return
        val start = shown.page.start(); val at = shown.rows.list.indexOfFirst { if (start != null) it.key == start else it.mark == true }
        if (at < 0 && (start != null || shown.rows.list.any { it.kind == Row.Kind.BUSY })) return
        shown.placed = true; shown.grid.selectedPosition = if (at >= 0) at else shown.rows.list.indexOfFirst { it.kind == Row.Kind.LINE || it.kind == Row.Kind.FIELD }.coerceAtLeast(0)
    }
    /** LEFT goes back a step where it changes no value; RIGHT must not leave the panel, whether the page has a use for it or not. */
    fun key(event: KeyEvent): Boolean {
        val code = event.keyCode; if (code != KeyEvent.KEYCODE_DPAD_LEFT && code != KeyEvent.KEYCODE_DPAD_RIGHT) return false
        val focus = findFocus(); if (focus is EditText || (focus as? PanelRow)?.steps == true) return false
        if (event.repeatCount == 0) { if (code == KeyEvent.KEYCODE_DPAD_LEFT) pop() else top?.right?.invoke()?.second?.invoke() }
        return true
    }
    override fun focusSearch(focused: View?, direction: Int): View? = super.focusSearch(focused, direction)?.takeIf { next -> generateSequence(next as Any?) { (it as? View)?.parent }.any { it === this } } ?: focused
    private fun hideKeyboard() { context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(windowToken, 0) }

    private inner class Rows : RecyclerView.Adapter<RecyclerView.ViewHolder>() {
        var list: List<Row> = emptyList(); private set
        private val ids = HashMap<String, Long>()
        init { setHasStableIds(true) }
        fun reset(next: List<Row>) { list = next }
        fun show(next: List<Row>) {
            val old = list; list = next
            DiffUtil.calculateDiff(object : DiffUtil.Callback() {
                override fun getOldListSize() = old.size
                override fun getNewListSize() = next.size
                override fun areItemsTheSame(a: Int, b: Int) = old[a].key == next[b].key && old[a].kind == next[b].kind
                override fun areContentsTheSame(a: Int, b: Int) = old[a].looksLike(next[b])
                override fun getChangePayload(a: Int, b: Int) = next[b]
            }).dispatchUpdatesTo(this)
        }
        override fun getItemCount() = list.size
        override fun getItemId(position: Int) = ids.getOrPut(list[position].key + list[position].kind.name) { ids.size.toLong() }
        override fun getItemViewType(position: Int) = list[position].kind.ordinal
        override fun onCreateViewHolder(parent: ViewGroup, type: Int) = object : RecyclerView.ViewHolder(when (Row.Kind.entries[type]) {
            Row.Kind.HEAD -> context.label(size = 13, color = Look.MUTED, bold = true).apply { setPadding(dp(12), dp(16), dp(12), dp(6)) }
            Row.Kind.TEXT -> context.label(size = 13, color = Look.MUTED, lines = 12).apply { setPadding(dp(12), dp(8), dp(12), dp(8)) }
            Row.Kind.READ -> context.label(size = 14, lines = Int.MAX_VALUE).apply {
                setPadding(dp(12), dp(9), dp(12), dp(9)); setLineSpacing(0f, 1.3f); isFocusable = true; defaultFocusHighlightEnabled = false; ellipsize = null
                background = StateListDrawable().apply { addState(intArrayOf(android.R.attr.state_focused), round(Look.RAISED, dp(8).toFloat())); addState(intArrayOf(), round(Color.TRANSPARENT, 0f)) }
            }
            Row.Kind.BUSY -> BusyRow(context)
            Row.Kind.FIELD -> context.field("", InputType.TYPE_CLASS_TEXT, EditorInfo.IME_ACTION_SEARCH).apply {
                background = StateListDrawable().apply { addState(intArrayOf(android.R.attr.state_focused), round(Look.GROUND, dp(8).toFloat(), dp(2), Look.accent)); addState(intArrayOf(), round(Look.RAISED, dp(8).toFloat())) }
            }
            Row.Kind.LINE -> PanelRow(context)
        }.apply { layoutParams = ViewGroup.LayoutParams(MATCH, WRAP) }) {}
        override fun onBindViewHolder(holder: RecyclerView.ViewHolder, position: Int) {
            val row = list[position]
            // The line as it is when the key comes, not as it was when it was drawn.
            fun now() = list.getOrNull(holder.bindingAdapterPosition)
            when (val view = holder.itemView) {
                is PanelRow -> view.show(row, { now()?.click?.invoke() }, { direction, held -> now()?.step?.invoke(direction, held) })
                is BusyRow -> view.text.text = row.title
                is EditText -> {
                    (view.tag as? TextWatcher)?.let(view::removeTextChangedListener)
                    view.hint = row.note; if (view.text.toString() != row.title) { view.setText(row.title); view.setSelection(view.text.length) }
                    view.tag = row.edited?.let { edited -> object : TextWatcher {
                        override fun beforeTextChanged(text: CharSequence?, start: Int, count: Int, after: Int) {}
                        override fun onTextChanged(text: CharSequence?, start: Int, before: Int, count: Int) {}
                        override fun afterTextChanged(text: Editable) = edited(text.toString())
                    }.also(view::addTextChangedListener) }
                    view.setOnEditorActionListener { _, _, event -> if (event == null || event.action == KeyEvent.ACTION_DOWN) {
                        hideKeyboard(); now()?.typed?.invoke(view.text.toString())
                        // On to the answers.
                        (view.parent as? VerticalGridView)?.selectedPosition = holder.bindingAdapterPosition + 1
                    }; true }
                }
                is TextView -> view.text = row.title
            }
        }
        override fun onBindViewHolder(holder: RecyclerView.ViewHolder, position: Int, changes: List<Any>) = onBindViewHolder(holder, position)
    }
}
/** Something is on its way. It can have the focus: a panel without one would let the keys through to the film. */
private class BusyRow(context: Context) : LinearLayout(context) {
    val text = context.label(size = 14, color = Look.MUTED, lines = 2)
    init { orientation = HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; isFocusable = true; setPadding(dp(12), dp(12), dp(12), dp(12)); addView(context.spinner(22), linear(dp(22), dp(22)).apply { marginEnd = dp(12) }); addView(text) }
}
/** A choice, a switch or a value of a panel. */
class PanelRow(context: Context) : LinearLayout(context) {
    private val mark = context.label("✓", 14, Look.accent, bold = true)
    private val title = context.label(size = 15, lines = 2)
    private val note = context.label(size = 12, color = Look.MUTED, lines = 3)
    private val value = context.label(size = 14, color = Look.MUTED)
    private var shown: Row? = null; private var onStep: (Int, Boolean) -> Unit = { _, _ -> }
    val steps get() = shown?.step != null

    init {
        orientation = HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; isFocusable = true; setPadding(dp(12), dp(10), dp(14), dp(10)); minimumHeight = dp(42)
        addView(mark, linear(dp(24))); addView(context.column(3) { addView(title); addView(note) }, linear(0, WRAP, 1f)); addView(value, linear().apply { marginStart = dp(12) })
    }
    fun show(row: Row, onClick: () -> Unit, onStep: (Int, Boolean) -> Unit) {
        shown = row; this.onStep = onStep
        title.text = row.title; note.text = row.note; note.visible(row.note != null); mark.visibility = when (row.mark) { true -> VISIBLE; false -> INVISIBLE; null -> GONE }
        contentDescription = listOfNotNull(row.title, row.value).joinToString(" "); setOnClickListener { onClick() }; paint()
    }
    override fun onKeyDown(code: Int, event: KeyEvent): Boolean {
        if (steps && (code == KeyEvent.KEYCODE_DPAD_LEFT || code == KeyEvent.KEYCODE_DPAD_RIGHT)) { onStep(if (code == KeyEvent.KEYCODE_DPAD_RIGHT) 1 else -1, event.repeatCount > 12); return true }
        return super.onKeyDown(code, event)
    }
    override fun onFocusChanged(on: Boolean, direction: Int, previous: Rect?) { super.onFocusChanged(on, direction, previous); paint() }
    private fun paint() {
        background = if (isFocused) round(Color.WHITE, dp(8).toFloat()) else null
        title.setTextColor(if (isFocused) Look.INK else Look.TEXT); val quiet = if (isFocused) 0xFF4A5160.toInt() else Look.MUTED
        note.setTextColor(quiet); value.setTextColor(if (isFocused && steps) Look.INK else quiet); mark.setTextColor(if (isFocused) Look.INK else Look.accent)
        value.text = shown?.value?.let { if (steps && isFocused) "‹  $it  ›" else it }; value.visible(shown?.value != null)
    }
}
