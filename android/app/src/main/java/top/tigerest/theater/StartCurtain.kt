package top.tigerest.theater

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.graphics.drawable.AnimatedVectorDrawable
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.view.animation.LinearInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView

/** What stands on the black: a small ring of dots, one line, and what is waited for when it takes long. */
@SuppressLint("ViewConstructor")
class StartSign(context: Context, private val line: TextView, private val note: TextView, size: Int, gap: Int) : LinearLayout(context) {
    private val ring = context.getDrawable(R.drawable.start_dots) as AnimatedVectorDrawable
    // One that was never started: a started one is back at its first moment, which is dark, when it stands still.
    private val stillRing = context.getDrawable(R.drawable.start_dots)!!
    private val dots = View(context)
    private val words = LinearLayout(context).apply { orientation = VERTICAL; gravity = Gravity.CENTER_HORIZONTAL }
    /** It stands there or is coming. One that is leaving is not there any more, however much of it can still be seen. */
    var there = false; private set
    init {
        orientation = VERTICAL; gravity = Gravity.CENTER_HORIZONTAL
        addView(dots, LayoutParams(size, size)); addView(words, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT))
        for (view in listOf(line, note)) { view.gravity = Gravity.CENTER; words.addView(view, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply { topMargin = gap }) }
        note.visibility = GONE; note.accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
    }
    override fun hasOverlappingRendering() = false
    /** The dots and the line stay where they are when the note comes below them. */
    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) { super.onLayout(changed, left, top, right, bottom); translationY = if (note.visibility == GONE) 0f else (words.height - line.bottom) / 2f }
    fun colour(accent: Int) { ring.setTint(accent); stillRing.setTint(accent) }
    /** Laid out again only when the words are others. */
    fun say(text: String, more: String?) {
        if (line.text.toString() != text) line.text = text
        if (note.text.toString() != more.orEmpty()) note.text = more.orEmpty()
        val shown = if (more.isNullOrEmpty()) GONE else VISIBLE; if (note.visibility != shown) note.visibility = shown
    }
    fun words() = listOf(line, note).filter { it.visibility == VISIBLE && it.text.isNotEmpty() }.joinToString("\n") { it.text }
    /** Comes with the black, the dots by themselves; without [moves] they stand still. */
    fun appear(moves: Boolean) {
        there = true; animate().cancel(); alpha = 1f; visibility = VISIBLE; ring.reset(); words.animate().cancel()
        dots.background = if (moves) ring else stillRing
        if (!moves) { words.alpha = 1f; return }
        ring.start(); words.alpha = .4f; words.animate().alpha(1f).setDuration(WORDS_MS).setInterpolator(EVEN).start()
    }
    fun leave(ms: Long) {
        there = false; animate().cancel()
        val gone = { alpha = 0f; visibility = INVISIBLE; ring.stop(); words.animate().cancel() }
        if (ms <= 0 || visibility != VISIBLE) gone() else animate().alpha(0f).setDuration(ms).setInterpolator(EVEN).withEndAction(gone).start()
    }
    /** The words are there at once and clear sooner than the black: the thread that shows them may have to wait for the player after that. */
    private companion object { val EVEN = LinearInterpolator(); const val WORDS_MS = 150L }
}

/**
 * The black of [BlackStart] over the views below it. Nothing is drawn or laid out again for a step of it.
 *
 * While the page goes dark the player opens its output and its decoder, and the main thread may have to wait for that:
 * from clear to black and from black to the picture it is therefore a drawable that the drawing thread moves alone
 * (start_dark.xml, start_light.xml), as it turns the dots. Every other fade is the alpha of one plain view.
 */
@SuppressLint("ViewConstructor")
class StartCurtain(context: Context, private val sign: StartSign? = null) : FrameLayout(context) {
    private val state = BlackStart { ValueAnimator.areAnimatorsEnabled() }
    // One colour over nothing of its own: no layer has to be made for its alpha.
    private val black = object : View(context) { override fun hasOverlappingRendering() = false }.apply { setBackgroundColor(Color.BLACK); alpha = 0f }
    // As small as can be, for every step of it is painted anew, and stretched over all.
    private val falling = context.getDrawable(R.drawable.start_dark) as AnimatedVectorDrawable
    private val rising = context.getDrawable(R.drawable.start_light) as AnimatedVectorDrawable
    private var moving: AnimatedVectorDrawable? = null; private var movingSince = 0L; private var movingMs = 0L
    private val alone = View(context).apply { visibility = INVISIBLE; pivotX = 0f; pivotY = 0f; translationX = -SMALL.toFloat(); translationY = -SMALL.toFloat() }
    private val main = Handler(Looper.getMainLooper())
    private val movedAlone = Runnable { arrived() }
    // From the picture on in which it is drawn first.
    private val moveBegins = Runnable { movingSince = now(); main.postDelayed(movedAlone, movingMs + FRAME_MS) }
    private val guard = Runnable { act(state::due); if (on && !state.full) watch(BlackStart.GUARD_MS) }
    /** What lies below is not seen any more, or is about to be: a page there makes room for the film now. Once for each start. */
    var covered: () -> Unit = {}
    /** The last of the black is gone. */
    var cleared: () -> Unit = {}
    private var telling = false
    private fun now() = SystemClock.elapsedRealtime()

    init {
        addView(black, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)); addView(alone, LayoutParams(SMALL, SMALL))
        sign?.let { it.visibility = INVISIBLE; addView(it, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT, Gravity.CENTER)) }
        visibility = GONE
    }
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) { alone.scaleX = width / SMALL.toFloat() + 2; alone.scaleY = height / SMALL.toFloat() + 2 }

    /** There is some of it, or there was a moment ago. */
    val on get() = state.stage != BlackStart.Stage.CLEAR
    /** Dark, or going dark: a film is waited for. */
    val waiting get() = state.stage == BlackStart.Stage.DARK
    val full get() = state.full
    val darkness: Float get() {
        val passed = if (movingSince == 0L) 0f else ((now() - movingSince).toFloat() / movingMs).coerceIn(0f, 1f)
        return if (!on) 0f else when (moving) { null -> black.alpha; falling -> passed; else -> 1 - passed }
    }

    /** A film is waited for, and this is said of it. */
    fun dark(text: String, more: String? = null) { sign?.say(text, more); if (!waiting) { telling = true; act(state::asked) } }
    fun hurry(ms: Long) = act { state.hurry(it, ms) }
    fun picture() = act(state::picture)
    fun over() = act(state::over)
    fun cut() = act { state.cut() }
    /** The page below comes out of the dark that another one has left. */
    fun leftAt(darkness: Float) = act { state.leftAt(darkness, it)?.also { black.alpha = darkness } }

    private fun act(step: (Long) -> BlackStart.Move?) {
        val time = now(); val reached = darkness
        val move = step(time) ?: return
        main.removeCallbacks(guard); black.animate().cancel(); visibility = VISIBLE
        if (!waiting || full) tell()
        if (moving != null) { black.alpha = reached; stopAlone() }
        if (move.sign == 0f) sign?.leave(move.signMs) else if (sign?.there == false) sign.appear(move.signMs > 0)
        if (move.ms <= 0) { black.alpha = move.black; after() }
        else if (reached == 0f && move.black == 1f && move.ms == BlackStart.DARKEN_MS) moveAlone(falling, move.ms)
        else if (reached == 1f && move.black == 0f && move.ms == BlackStart.REVEAL_MS) moveAlone(rising, move.ms)
        else black.animate().alpha(move.black).setDuration(move.ms).setInterpolator(EVEN).withEndAction(::arrived).start()
        if (move.ms > 0) watch(move.ms + BlackStart.GUARD_MS)
    }
    private fun moveAlone(drawable: AnimatedVectorDrawable, ms: Long) {
        moving = drawable; movingMs = ms; movingSince = 0; black.alpha = 0f
        alone.background = drawable; alone.visibility = VISIBLE; drawable.reset(); drawable.start(); postOnAnimation(moveBegins)
    }
    private fun stopAlone() { removeCallbacks(moveBegins); main.removeCallbacks(movedAlone); alone.visibility = INVISIBLE; moving?.reset(); moving = null }
    private fun arrived() { state.arrived(); after() }
    /** A fade is over. */
    private fun after() {
        if (full) { black.alpha = 1f; stopAlone(); tell() }
        if (!on) { black.alpha = 0f; stopAlone(); sign?.leave(0); visibility = GONE; main.removeCallbacks(guard); cleared() }
    }
    private fun tell() { if (telling) { telling = false; covered() } }
    private fun watch(ms: Long) { main.removeCallbacks(guard); main.postDelayed(guard, ms) }
    override fun onDetachedFromWindow() { main.removeCallbacks(guard); stopAlone(); super.onDetachedFromWindow() }
    private companion object { val EVEN = LinearInterpolator(); const val SMALL = 4; const val FRAME_MS = 16L }
}
