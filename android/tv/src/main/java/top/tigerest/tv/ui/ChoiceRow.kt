package top.tigerest.tv.ui

import android.content.Context
import android.graphics.Color
import android.view.Gravity
import android.widget.LinearLayout

/** A line of a list to choose from: title, a note under it, a mark in front of the one in use. */
class ChoiceRow(context: Context) : LinearLayout(context) {
    private val mark = context.label("✓", 14, Look.accent, bold = true)
    private val title = context.label(size = 15)
    private val note = context.label(size = 12, color = Look.MUTED)
    private var usable = true
    init {
        orientation = HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; isFocusable = true; isClickable = true; setPadding(dp(10), dp(9), dp(14), dp(9)); layoutParams = android.view.ViewGroup.LayoutParams(MATCH, WRAP)
        addView(mark, linear(dp(24))); addView(context.column(3) { addView(title); addView(note) }, linear(0, WRAP, 1f)); paint()
    }
    fun show(option: Option, selected: Boolean, onClick: () -> Unit) {
        title.text = option.title; note.text = option.note; note.visible(option.note != null); mark.visibility = if (selected) VISIBLE else INVISIBLE
        usable = option.enabled; isEnabled = usable; setOnClickListener { if (usable) onClick() }; contentDescription = option.title; paint()
    }
    override fun onFocusChanged(on: Boolean, direction: Int, previous: android.graphics.Rect?) { super.onFocusChanged(on, direction, previous); paint() }
    private fun paint() {
        background = if (isFocused) round(Color.WHITE, dp(8).toFloat()) else null
        title.setTextColor(if (isFocused) Look.INK else if (usable) Look.TEXT else Look.FAINT); note.setTextColor(if (isFocused) 0xFF4A5160.toInt() else Look.MUTED); mark.setTextColor(if (isFocused) Look.INK else Look.accent)
    }
}
