package top.tigerest.tv.ui.anime

import android.content.Context
import android.graphics.Canvas
import android.text.StaticLayout
import android.text.TextPaint
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.tigerest.tv.core.anime.AnimeCardFace
import top.tigerest.tv.core.anime.AnimeCardInfo
import top.tigerest.tv.core.anime.AnimeScheduleEntry
import top.tigerest.tv.core.anime.AnimeWall
import top.tigerest.tv.core.anime.AnimeWallCard
import top.tigerest.tv.ui.*

/**
 * What the wall knows of the work the focus is on. It only shows: the focus stays among the cards, and a long press on one
 * offers its entries. It is one drawing, so another work changes no layout of the page.
 */
internal class InfoBar(private val ink: Ink) : View(ink.context) {
    private class Word(val text: String, val x: Float, val top: Float, val paint: TextPaint, val color: Int)
    private class Chip(val top: Float, val left: Float, val right: Float)
    private val words = ArrayList<Word>(); private val chips = ArrayList<Chip>(); private var overview: StaticLayout? = null; private var overviewTop = 0f
    private val name = ink.paint(14.5, bold = true); private val plain = ink.paint(11); private val strong = ink.paint(11, bold = true)
    private var asked: (() -> Unit)? = null; private var laid = 0
    init { background = round(Look.SURFACE, ink.px(8).toFloat()); importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES }

    /** Nothing has the focus. */
    fun none() { visibility = INVISIBLE }
    fun show(card: AnimeWallCard?) { if (card == null) none() else show(card.face, card.info) }
    fun show(face: AnimeCardFace, info: AnimeCardInfo) { visibility = VISIBLE; compose { work(face, info, null) } }
    /** In the week's table: when it is broadcast and where this week's episode stands. */
    fun show(entry: AnimeScheduleEntry?) {
        visibility = if (entry == null) INVISIBLE else VISIBLE; if (entry == null) return
        val note = listOfNotNull(entry.time, entry.timeNote?.let { "（$it）" }, entry.episode, entry.state).joinToString(" · ").replace(" · （", "（")
        compose { if (entry.card != null) work(entry.card.face, entry.card.info, note) else { put(entry.title, SIDE, 9f, name, width - ink.px(SIDE * 2), Look.TEXT); put(note, SIDE, 31f, plain, width - ink.px(SIDE * 2), Look.accent); contentDescription = entry.title + "，" + note } }
    }
    private fun compose(work: () -> Unit) { asked = work; laid = 0; invalidate(); if (width > 0) lay() }
    private fun lay() { laid = width; words.clear(); chips.clear(); overview = null; asked?.invoke() }
    /** Left and top in dp; answers where the words end, in pixels. */
    private fun put(text: String, left: Number, top: Float, paint: TextPaint, room: Int, color: Int): Float { val x = ink.px(left).toFloat(); val fits = paint.fit(text, room); if (fits.isNotEmpty()) words += Word(fits, x, ink.px(top).toFloat(), paint, color); return x + paint.measureText(fits) }
    private fun after(text: String, x: Float, top: Float, paint: TextPaint, end: Float, color: Int): Float { val fits = paint.fit(text, (end - x).toInt()); if (fits.isNotEmpty()) words += Word(fits, x, ink.px(top).toFloat(), paint, color); return x + paint.measureText(fits) }

    private fun work(face: AnimeCardFace, info: AnimeCardInfo, note: String?) {
        val room = ink.px(LEFT); val end = ink.px(SIDE + LEFT).toFloat(); var top = 9f
        put(face.title, SIDE, top, name, room, Look.TEXT); top += 19
        info.original?.let { put(it, SIDE, top, ink.note, room, Look.FAINT); top += 14 }
        var x = put(info.votes?.let { "★ " + it + (info.votesSource?.let { source -> " · $source" } ?: "") }.orEmpty(), SIDE, top, strong, room, if (face.scoreHigh) Look.accent else Look.TEXT)
        if (info.rank != null) x = after("排名 " + info.rank, if (info.votes == null) x else x + ink.px(8), top, plain, end, Look.MUTED)
        if (info.votes != null || info.rank != null) top += 15
        if (note != null) put(note, SIDE, top, plain, room, Look.accent) else {
            // 「看了 8 / 10 集 · 还有 2 集没看」 gives way to what to go on with; the poster says how many are left.
            val next = info.next?.let { "▶ $it" }.orEmpty(); val gap = ink.px(8); val whole = next.isEmpty() || plain.measureText(info.watched + next) + gap <= room
            x = put(if (whole) info.watched else info.watched.substringBefore(" · "), SIDE, top, plain, room, Look.MUTED); after(next, x + gap, top, plain, end, Look.accent)
        }

        val seasons = info.seasons.take(3); val inner = ink.px(7)
        // As wide as the longest of the seasons, so that the text beside them keeps what they do not need.
        val chip = (seasons.maxOfOrNull { ink.slot.measureText(it.title) + ink.note.measureText(it.note) + inner * 3 } ?: 0f).toInt().coerceAtMost(ink.px(RIGHT)); val right = width - ink.px(SIDE) - if (seasons.isEmpty()) 0 else chip + ink.px(14); val middle = ink.px(SIDE + LEFT + 14).toFloat()
        // The tags alone can fill the line: what does not fit beside them goes under them, and the text has a line less.
        val facts = info.links.mapTo(ArrayList()) { group -> group.title to group.links.joinToString(" · ") { it.title } }
        if (face.airing && note == null) facts.add(minOf(1, facts.size), "放送" to face.line)
        x = middle; var line = 0
        for ((title, text) in facts) {
            if (x > middle && x + plain.measureText("$title $text") > right) { if (++line > 1) break; x = middle }
            x = after("$title ", x, 10f + line * 15, plain, right.toFloat(), Look.FAINT); x = after(text, x, 10f + line * 15, plain, right.toFloat(), Look.TEXT) + ink.px(12)
        }
        val used = if (facts.isEmpty()) 0 else minOf(line, 1) + 1; overviewTop = ink.px(10 + used * 16).toFloat()
        if (info.overview.isNotEmpty() && right > middle) overview = plain.lines(info.overview, (right - middle).toInt(), 4 - used, 1.2f)
        seasons.forEachIndexed { at, season ->
            val y = 9f + at * 22; val left = width - ink.px(SIDE) - chip.toFloat(); val end = width - ink.px(SIDE) - inner.toFloat(); chips += Chip(ink.px(y).toFloat(), left, width - ink.px(SIDE).toFloat())
            x = after(season.title, left + inner, y + 3.5f, ink.slot, end, Look.TEXT)
            after(season.note, x + inner, y + 4f, ink.note, end, if (season.missing) RED else Look.MUTED)
        }
        contentDescription = listOfNotNull(face.title, info.votes, note ?: info.watched, if (note == null) info.next else null).joinToString("，")
    }
    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) { if (laid != w) lay() }
    override fun onDraw(canvas: Canvas) {
        for (chip in chips) ink.box(canvas, chip.left, chip.top, chip.right, chip.top + ink.px(20), 3, Look.RAISED)
        for (word in words) canvas.write(word.text, word.x, word.top, word.paint, word.color)
        overview?.let { canvas.write(it, ink.px(SIDE + LEFT + 14).toFloat(), overviewTop, 0xFFC4CAD6.toInt()) }
    }
    companion object { const val HEIGHT = 82; private const val SIDE = 12; private const val LEFT = 222; private const val RIGHT = 214 }
}

/** What stands in the place of a list that has nothing to show: a wheel, or words and what can be done about it. */
internal class Instead(context: Context, private val scope: CoroutineScope) : FrameLayout(context) {
    private val wheel = context.spinner(30); private val words = context.label(size = 15, color = Look.MUTED, lines = 4).apply { gravity = Gravity.CENTER }
    private val buttons = context.row(12) { gravity = Gravity.CENTER }; private var waiting: Job? = null
    init {
        clipChildren = false
        addView(context.column(16) { gravity = Gravity.CENTER_HORIZONTAL; addView(wheel, linear(dp(30), dp(30))); addView(words, linear(dp(480))); addView(buttons, linear()) }, frame(WRAP, WRAP, Gravity.CENTER))
    }
    /** It holds the focus meanwhile; the wheel only comes when it takes long enough to be seen. */
    fun wait(text: String) {
        if (waiting?.isActive == true) return
        isFocusable = true; if (buttons.hasFocus()) requestFocus(); buttons.removeAllViews(); wheel.visible(false); words.text = ""
        waiting = scope.launch { delay(300); wheel.visible(true); words.text = text; delay(Long.MAX_VALUE) }
    }
    fun say(text: String, vararg actions: Pair<String, () -> Unit>) {
        waiting?.cancel(); wheel.visible(false); words.text = text
        // The same buttons stay, and the focus on them.
        if (buttons.childCount != actions.size || actions.indices.any { (buttons.getChildAt(it) as TvButton).text != actions[it].first }) { val had = hasFocus(); isFocusable = true; if (had) requestFocus(); buttons.removeAllViews(); for ((title, act) in actions) buttons.addView(TvButton(context, title, onClick = act)); if (had && actions.isNotEmpty()) buttons.getChildAt(0).requestFocus() }
        isFocusable = actions.isEmpty()
    }
    /** Other words, and nothing else changes. */
    fun tell(text: String) { words.text = text }
    fun done() { waiting?.cancel() }
    override fun onRequestFocusInDescendants(direction: Int, previous: android.graphics.Rect?) = buttons.getChildAt(0)?.requestFocus() == true
}

/** What can be done with a work beyond opening it, on the wall and in the week. */
internal class CardActions(private val screen: Screen, private val wall: AnimeWall) {
    private var asking: Job? = null
    fun open(card: AnimeWallCard) = Pages.open(screen.host, card.item)
    /** Plays what 「继续看」 names; where the library cannot tell the episode, the work's page opens. */
    fun play(card: AnimeWallCard) {
        if (asking?.isActive == true) return
        asking = screen.scope.launch {
            val known = wall.nextItem(card)
            // The place it was stopped at is only in the server's own item.
            val episode = known?.let { runCatching { screen.model.client.value?.item(it.getString("Id")) }.getOrNull() ?: it }
            if (screen.view.isShown) { if (episode != null) Pages.play(screen.host, PlayRequest(episode)) else open(card) }
        }
    }
    /** What the info bar names is offered here: the focus cannot leave the cards for the bar. [more]: what else the page can do with it. */
    fun offer(card: AnimeWallCard, more: List<Pair<Option, () -> Unit>> = emptyList()) {
        val info = card.info; val chosen = wall.query.value.filters; val options = ArrayList<Pair<Option, () -> Unit>>()
        info.next?.let { options += Option(it) to { play(card) } }
        options += Option("打开作品") to { open(card) }; options += more
        // An entry that is no filter (a genre the library has no group for) is only shown.
        for (group in info.links) for (link in group.links) if (link.id.isNotEmpty()) options += Option((if (link.id in chosen) "不再只看" else "只看") + group.title + "：" + link.title) to { wall.toggle(link.id) }
        screen.host.choose(card.title, options.map { it.first }) { options[it].second() }
    }
}
