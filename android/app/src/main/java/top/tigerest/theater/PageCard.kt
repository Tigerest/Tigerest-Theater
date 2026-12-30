package top.tigerest.theater

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/** Stands where a page of a server is still to come, or does not come: what the client is at, and the two ways on. */
class PageCard(context: Context): LinearLayout(context) {
    private fun dp(value: Int) = (value*resources.displayMetrics.density).toInt()
    private val title = TextView(context).apply { setTextColor(Color.WHITE); textSize = 17f; typeface = Typeface.DEFAULT_BOLD; gravity = Gravity.CENTER }
    private val detail = TextView(context).apply { setTextColor(0xffb9b4aa.toInt()); textSize = 14f; gravity = Gravity.CENTER; maxLines = 3; ellipsize = TextUtils.TruncateAt.END }
    private val retry = button("重试")
    private val change = button("切换服务器")
    init {
        orientation = VERTICAL; gravity = Gravity.CENTER; visibility = View.GONE
        setPadding(dp(24),dp(22),dp(24),dp(18))
        background = GradientDrawable().apply { setColor(0xf0161513.toInt()); cornerRadius = dp(16).toFloat() }
        // A touch on the card is not one for the page under it.
        isClickable = true
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        for(text in listOf(title,detail)) { text.maxWidth = dp(280); text.minWidth = dp(200) }
        addView(title); addView(detail,LayoutParams(LayoutParams.WRAP_CONTENT,LayoutParams.WRAP_CONTENT).apply { topMargin = dp(6) })
        for((index,button) in listOf(retry,change).withIndex()) addView(button,LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT).apply { topMargin = dp(if(index == 0) 18 else 8) })
    }
    private fun button(label: String) = Button(context).apply {
        text = label; textSize = 15f; isAllCaps = false; stateListAnimator = null; minHeight = dp(48); minimumHeight = dp(48)
    }
    private fun dress(button: Button,accent: Int,filled: Boolean) {
        val shape = GradientDrawable().apply { cornerRadius = dp(12).toFloat(); if(filled) setColor(accent) else { setColor(0x14ffffff); setStroke(dp(1),0x33ffffff) } }
        button.background = RippleDrawable(ColorStateList.valueOf(if(filled) 0x33000000 else PlayerAccent.ripple(accent)),shape,null)
        button.setTextColor(if(filled) 0xff1b1610.toInt() else Color.WHITE)
    }
    fun show(heading: String,text: String,accent: Int,again: () -> Unit,other: () -> Unit) {
        title.text = heading; detail.text = text
        dress(retry,accent,true); dress(change,accent,false)
        retry.setOnClickListener { again() }; change.setOnClickListener { other() }
        visibility = View.VISIBLE
        alpha = 0f; animate().alpha(1f).setDuration(200)
        // Keys do not find their way out of a page that is not there.
        if(!isInTouchMode) retry.requestFocus()
    }
    /** Other words, and nothing else changes. */
    fun tell(text: String) { detail.text = text }
    fun hide() { animate().cancel(); visibility = View.GONE }
}
