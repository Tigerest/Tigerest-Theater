package top.tigerest.tv.ui.home

import android.graphics.BitmapFactory
import android.os.SystemClock
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.SoundEffectConstants
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.leanback.widget.BaseGridView
import androidx.leanback.widget.HorizontalGridView
import androidx.leanback.widget.OnChildViewHolderSelectedListener
import androidx.leanback.widget.VerticalGridView
import androidx.recyclerview.widget.RecyclerView
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.theater.Repeats
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.Artwork
import top.tigerest.tv.core.HomeCard
import top.tigerest.tv.core.HomeData
import top.tigerest.tv.core.HomeOrder
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.words
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.login.LoginScreen

/**
 * The libraries at the left, the work in focus large at the top, the posters of the library below (TVHomeView.swift).
 * The focus moves between five places by rules of this page: header, libraries, the large work, the row's tools, posters.
 */
class HomeScreen(host: Host) : Screen(host) {
    // This page lives as long as the sign-in: the activity makes another one for another user.
    private val client = model.client.value!!
    private val data = HomeData(client)
    private var libraries: List<JSONObject>? = null
    /** The library whose works are shown, or being read. */
    private var library: JSONObject? = null
    private var order = model.prefs.homeOrder
    private var summary = model.prefs.homeSummary
    private var cards: List<HomeCard> = emptyList()
    /** The work in the large picture. */
    private var selected: String? = null
    private class Kept(val cards: List<HomeCard>, val at: Long)
    private val kept = HashMap<String, Kept>()
    private var librariesJob: Job? = null
    private var railJob: Job? = null
    /** Which library in which order the posters are of. */
    private var showing: String? = null
    /** Nothing takes the focus while another page is on top. */
    private var onTop = false
    private var away = false
    private val server get() = model.servers.records.firstOrNull { it.key == model.servers.currentKey }?.title

    private lateinit var header: LinearLayout
    private lateinit var refreshing: View
    private lateinit var column: VerticalGridView
    private lateinit var rail: HorizontalGridView
    private lateinit var tools: LinearLayout
    private lateinit var hero: LinearLayout
    private lateinit var status: LinearLayout
    private lateinit var backdrop: Backdrop
    private lateinit var libraryAdapter: LibraryAdapter
    private lateinit var railAdapter: RailAdapter

    // The large work
    private val place by lazy { context.label(size = 12, color = Look.accent, bold = true) }
    private val title by lazy { context.label(bold = true, lines = 2).apply { setLineSpacing(0f, 1.05f); isFallbackLineSpacing = false } }
    private val facts by lazy { context.label(size = 13, color = 0xFFD5DAE4.toInt()) }
    private val news by lazy { context.label(size = 13, color = 0xFFD5DAE4.toInt()) }
    private val progress by lazy { WatchedLine(context) }
    private val overview by lazy { context.label(size = 12.5, color = Look.MUTED, lines = 3) }
    private val playButton by lazy { TvButton(context, "继续观看", primary = true) { card()?.let(::play) } }
    private val openButton by lazy { TvButton(context, "查看作品") { card()?.let { Pages.open(host, it.item) } } }
    // The line over the posters
    private val rowName by lazy { context.label(size = 14, bold = true) }
    private val orderButton by lazy { small("") { chooseOrder() } }
    private val summaryButton by lazy { small("换栏目 ▾") { chooseSummary() } }
    private val moreButton by lazy { small("查看更多 →") { library?.let { Pages.open(host, it) } } }
    // As wide while it is empty: the button before it stays where it is.
    private val counter by lazy { context.label(size = 12, color = Look.MUTED).apply { minWidth = dp(46); gravity = Gravity.END } }
    // Instead of a work
    private val spinner by lazy { context.spinner(26) }
    private val nothing by lazy { ImageView(context) }
    private val message by lazy { context.label(size = 15, color = Look.MUTED, lines = 3).apply { gravity = Gravity.CENTER } }
    private val retry by lazy { TvButton(context, "重试", primary = true) { repeats.viewer(); again() } }
    /** What is missing again by itself while the page says that the server does not answer: the television was on before the server. */
    private val repeats: Repeats = repeats({ message.text = it }) { again() }
    private val signIn by lazy { TvButton(context, "重新登录") { host.open(LoginScreen(host, canLeave = true, again = true)) } }

    private fun small(text: String, onClick: () -> Unit) = TvButton(context, text, onClick = onClick).apply { setTextSize(TypedValue.COMPLEX_UNIT_DIP, 12.5f); setPadding(dp(13), dp(6), dp(13), dp(6)) }

    override fun create(): View = FrameLayout(context).apply {
        val cardWidth = dp(180); val cardHeight = dp(97); val poster = dp(80); val left = dp(Look.EDGE_X); val right = left + cardWidth + dp(20)
        backdrop = Backdrop(context, model.images)
        addView(backdrop, frame(resources.displayMetrics.widthPixels - right + dp(12), dp(322), Gravity.END))

        // The lists reach 12 dp further than their cards: room for a card to grow, and where the cards are cut off.
        libraryAdapter = LibraryAdapter(scope, cardWidth, cardHeight, ::libraryFocused, { if (HomeSummary.kind(it) != null) chooseSummary() }, ::openLibrary)
        column = VerticalGridView(context).apply {
            setNumColumns(1); setItemSpacing(dp(10)); setPadding(dp(12), dp(10), dp(12), dp(Look.EDGE_Y)); calm(this)
            windowAlignment = BaseGridView.WINDOW_ALIGN_BOTH_EDGE; adapter = libraryAdapter
        }
        addView(column, frame(cardWidth + dp(24), MATCH).apply { leftMargin = left - dp(12); topMargin = dp(64) })

        railAdapter = RailAdapter(model, poster) { Pages.open(host, it.item) }
        rail = HorizontalGridView(context).apply {
            setRowHeight(dp(166)); setItemSpacing(dp(14)); setPadding(dp(12), dp(8), left, 0); calm(this); setItemViewCacheSize(6)
            windowAlignment = BaseGridView.WINDOW_ALIGN_BOTH_EDGE; windowAlignmentOffsetPercent = 40f; adapter = railAdapter; visible(false)
            setOnChildViewHolderSelectedListener(object : OnChildViewHolderSelectedListener() {
                override fun onChildViewHolderSelected(parent: RecyclerView, child: RecyclerView.ViewHolder?, position: Int, subposition: Int) { cards.getOrNull(position)?.id?.takeIf { it != selected && child != null }?.let(::select) }
            })
        }
        addView(rail, frame(MATCH, MATCH).apply { leftMargin = right - dp(12); topMargin = dp(350) })

        // Rows of buttons have some room around them too: this page cuts its parts off at their edges.
        hero = context.column(6) {
            gravity = Gravity.BOTTOM; visible(false); setPadding(dp(8), 0, 0, dp(4)); addView(place); addView(title); addView(facts); addView(news); addView(progress, linear(dp(230), dp(3))); addView(overview)
            addView(context.row(12) { setPadding(0, dp(6), 0, 0); addView(playButton); addView(openButton) })
        }
        addView(hero, frame(dp(438), dp(254)).apply { leftMargin = right - dp(8); topMargin = dp(62) })

        tools = context.row(10) {
            visible(false); addView(rowName); addView(orderButton); addView(summaryButton); addView(View(context), linear(0, 1, 1f)); addView(moreButton); addView(counter)
        }
        addView(tools, frame(MATCH, dp(30)).apply { leftMargin = right; topMargin = dp(320); rightMargin = left })

        status = context.column(14) {
            gravity = Gravity.CENTER; isFocusable = true; visible(false)
            addView(nothing, linear(dp(110), dp(110))); addView(spinner, linear(dp(26), dp(26))); addView(message)
            addView(context.row(12) { gravity = Gravity.CENTER; setPadding(dp(8), dp(4), dp(8), dp(4)); addView(retry); addView(signIn) }, linear(WRAP, WRAP))
        }
        addView(status, frame(MATCH, dp(250)).apply { leftMargin = right; topMargin = dp(66); rightMargin = left })

        header = context.row(10) {
            setPadding(dp(8), dp(6), dp(8), dp(6))
            refreshing = context.spinner(20).apply { visibility = View.INVISIBLE }; addView(refreshing, linear(dp(20), dp(20)))
            addView(TvButton(context, "搜索") { host.open(Pages.search(host)) }); addView(TvButton(context, "服务器") { host.open(Pages.login(host, true)) })
            addView(TvButton(context, "播放设置") { host.open(Pages.settings(host)) }); addView(TvButton(context, "刷新") { refresh() }); addView(TvButton(context, "退出登录") { signOut() })
        }
        addView(header, frame(WRAP, WRAP, Gravity.END).apply { topMargin = dp(Look.EDGE_Y - 6); rightMargin = left - dp(8) })
        addView(context.column(3) { addView(context.label("大河影院", 17, bold = true)); addView(context.label(listOfNotNull(server, client.session.userName.ifEmpty { null }).joinToString(" · "), 11, Look.MUTED)) },
            frame(cardWidth, WRAP).apply { leftMargin = left; topMargin = dp(Look.EDGE_Y) })
    }
    private fun calm(list: BaseGridView) = list.run { clipToPadding = false; clipChildren = false; setHasFixedSize(true); itemAnimator = null; isVerticalScrollBarEnabled = false }

    // The page and what lies over it

    override fun shown(first: Boolean) {
        onTop = true
        if (first) {
            waiting("正在载入媒体库…"); status.requestFocus(); readLibraries()
            scope.launch { model.userData.collect(::follow) }
            return
        }
        // The settings page changes these too.
        if (summary != model.prefs.homeSummary) { summary = model.prefs.homeSummary; replaceSummary() }
        if (order != model.prefs.homeOrder) { order = model.prefs.homeOrder; library?.let { show(it) } }
        // The button pressed may be gone by now: the episode it played is watched.
        if (inHero && !hero.hasFocus()) heroButton()?.requestFocus()
        focusSomething(); rereadSoon(400); repeats.watch(true)
    }
    private var inHero = false
    override fun hidden() { inHero = hero.hasFocus(); onTop = false; repeats.watch(false); view.removeCallbacks(reread); view.removeCallbacks(rest); railJob?.cancel() }
    override fun background(on: Boolean) { if (on) { away = true; hidden() } else if (away) { away = false; onTop = true; rereadSoon(400); repeats.watch(true) } }
    override fun closed() { hidden(); view.removeCallbacks(drawHero); view.removeCallbacks(drawBackdrop) }
    /** From anywhere on the page to the libraries first: the next press leaves the app. */
    override fun back(): Boolean = libraries != null && !column.hasFocus() && column.requestFocus()

    private val reread = Runnable { if (repeats.needed) return@Runnable; if (libraries == null) readLibraries() else readRail(load = true) }
    /** Reads the row again without a sign of it: something was watched or marked elsewhere. */
    private fun rereadSoon(after: Long) { view.removeCallbacks(reread); view.postDelayed(reread, after) }
    private fun follow(change: UserDataChange) {
        kept.clear()
        cards.map { it.following(change) }.let { if (it != cards) put(it) }
        if (onTop) rereadSoon(1200)
    }

    // Reading

    private fun readLibraries(byHand: Boolean = false) {
        if (librariesJob?.isActive == true) return
        librariesJob = scope.launch {
            try {
                val read = HomeData.libraries(client.libraries(), client.session.serverId, summary); val first = libraries == null
                libraries = read; libraryAdapter.submit(read)
                val next = read.firstOrNull { it.itemId == library?.itemId } ?: read.first()
                column.selectedPosition = read.indexOf(next)
                if (first && onTop && (status.hasFocus() || view.findFocus() == null)) column.requestFocus()
                show(next, byHand)
            } catch (error: CancellationException) { throw error }
            catch (error: Exception) { refreshing.visibility = View.INVISIBLE; if (libraries == null) failed(error) else host.notice(words(error)) }
        }
    }
    private fun refresh() { if (refreshing.visibility == View.VISIBLE) return; kept.clear(); refreshing.visibility = View.VISIBLE; readLibraries(byHand = true) }
    private fun again() { if (libraries == null) { waiting("正在载入媒体库…"); readLibraries() } else readRail(load = true) }
    private fun words(error: Exception) = (error as? ServerException)?.message ?: "没有载入成功，请重试"

    /** Turns the page to [next]: at once with what is known of it, which is read again when it is older than a minute. */
    private fun show(next: JSONObject, byHand: Boolean = false) {
        view.removeCallbacks(reread)
        val key = next.itemId + "|" + order.id; val known = kept[key]
        library = next; libraryAdapter.select(next.itemId); drawTools()
        if (key != showing) { showing = key; selected = null; put(known?.cards.orEmpty()) }
        readRail(load = byHand || known == null || SystemClock.elapsedRealtime() - known.at > KEEP, byHand)
    }
    private fun readRail(load: Boolean, byHand: Boolean = false) {
        val library = library ?: return; val key = showing ?: return; val order = order
        railJob?.cancel()
        railJob = scope.launch {
            if (load) {
                if (cards.isEmpty()) waiting()
                try {
                    val old = cards
                    val read = withContext(Dispatchers.Default) { data.load(library, order).keepingCounts(old) }
                    kept[key] = Kept(read, SystemClock.elapsedRealtime()); put(read); repeats.through()
                    if (byHand) host.notice("已刷新")
                } catch (error: CancellationException) { throw error }
                // A row that is there stays: reading it again was this page's own idea.
                catch (error: Exception) { if (cards.isEmpty()) failed(error) else if (byHand) host.notice(words(error)); return@launch }
                finally { refreshing.visibility = View.INVISIBLE }
            }
            if (cards.isEmpty()) { instead(HomeText.empty(library), orderButton) { showNothing() }; return@launch }
            // Two requests for each series: not while the viewer only passes by.
            delay(500)
            val counted = withContext(Dispatchers.Default) { data.watchProgress(cards) }.associateBy { it.id }
            put(cards.map { card -> if (card.watchState.total != null) card else counted[card.id]?.let { card.copy(watchState = it.watchState) } ?: card })
            kept[key]?.let { kept[key] = Kept(cards, it.at) }
        }
    }

    // What is shown

    /** Another row, or the same one with other marks or in another order: the focus stays on its work, or goes to the next one. */
    private fun put(next: List<HomeCard>) {
        val was = cards.indexOfFirst { it.id == selected }; val inRow = rail.hasFocus(); val waited = status.hasFocus()
        cards = next
        val at = next.indexOfFirst { it.id == selected }.takeIf { it >= 0 } ?: was.coerceIn(0, maxOf(0, next.lastIndex))
        if (next.isEmpty()) {
            if (inRow || hero.hasFocus()) column.requestFocus()
            railAdapter.submit(next); rail.visible(false); hero.visible(false); selected = null; backdropSoon(0)
            counter.text = ""; return
        }
        railAdapter.submit(next); rail.visible(true); rail.selectedPosition = at
        val other = next[at].id != selected; selected = next[at].id
        status.visible(false); hero.visible(true); heroNow(); if (other) backdropSoon(if (was < 0) 0 else REST)
        if (onTop && (waited || inRow && !rail.hasFocus())) rail.requestFocus()
    }
    private fun card() = cards.firstOrNull { it.id == selected }
    /** The focus came to rest on a poster, or is passing: the large work follows a moment later, its picture later still. */
    private fun select(id: String) { selected = id; view.removeCallbacks(drawHero); view.postDelayed(drawHero, 90); backdropSoon(REST) }
    private val drawHero = Runnable { heroNow() }
    private val drawBackdrop = Runnable { backdrop.show(card()?.let { client.artworkUrl(it.item, Artwork.Purpose.HERO) }) }
    private fun backdropSoon(after: Long) { view.removeCallbacks(drawBackdrop); if (after > 0) view.postDelayed(drawBackdrop, after) else drawBackdrop.run() }
    /** A title of two lines is set smaller and takes the room of a line of the overview. */
    private fun name(text: String) {
        if (title.text.toString() == text) return
        fun size(dp: Number) = title.setTextSize(TypedValue.COMPLEX_UNIT_DIP, dp.toFloat())
        size(27); val long = title.paint.measureText(text) > context.dp(430)
        if (long) size(23)
        title.text = text; overview.maxLines = if (long) 2 else 3
    }
    private fun heroNow() {
        view.removeCallbacks(drawHero)
        val card = card() ?: return; val library = library ?: return
        fun TextView.say(text: String) { if (this.text.toString() != text) this.text = text; visible(text.isNotEmpty()) }
        place.say(HomeText.place(library, order)); name(ItemText.title(card.item)); facts.say(HomeText.facts(card)); news.say(HomeText.news(card))
        overview.say(card.item.words("Overview")?.let(ItemText::plain)?.take(300).orEmpty()); progress.part = HomeText.part(card) ?: 0f
        val play = HomeText.play(card)
        if (play != null) playButton.text = play.first else if (playButton.isFocused) openButton.requestFocus()
        playButton.visible(play != null); openButton.contentDescription = "查看作品：" + title.text
        counter.text = HomeText.counter(cards.indexOf(card), cards.size)
    }
    private fun drawTools() {
        val library = library ?: return; val kind = HomeSummary.kind(library)
        tools.visible(true); rowName.text = ItemText.title(library); orderButton.text = "排序：${order.title} ▾"
        if (summaryButton.isFocused && kind == null || moreButton.isFocused && kind == HomeSummary.CONTINUE) orderButton.requestFocus()
        summaryButton.visible(kind != null); moreButton.visible(kind != HomeSummary.CONTINUE)
    }

    /** The place of the large work while there is none. It holds the focus until there is something better. */
    private fun waiting(text: String = "正在载入作品…") {
        repeats.stop()
        // Before its button goes, which would send the focus anywhere.
        status.isFocusable = true; if (status.hasFocus()) status.requestFocus()
        message.text = text; nothing.visible(false); retry.visible(false); signIn.visible(false); spinner.visible(true)
        if (status.visibility != View.VISIBLE) { status.visible(true); status.alpha = 0f; status.animate().alpha(1f).setStartDelay(300).setDuration(120).start() }
    }
    private fun failed(error: Exception) {
        val signedOut = (error as? ServerException)?.signedOut == true
        instead(words(error), if (signedOut) signIn else retry) { retry.visible(true); signIn.visible(signedOut) }
        repeats.failed((error as? ServerException)?.unanswered == true)
    }
    /** [focus] gets the focus if this place had it. */
    private fun instead(text: String, focus: View, more: () -> Unit) {
        val held = status.hasFocus()
        status.animate().cancel(); status.alpha = 1f; status.visible(true); message.text = text; spinner.visible(false); nothing.visible(false); retry.visible(false); signIn.visible(false); more()
        if (held) focus.requestFocus()
        status.isFocusable = false
        focusSomething()
    }

    private fun showNothing() {
        nothing.visible(true)
        if (nothing.drawable == null) scope.launch { withContext(Dispatchers.Default) { runCatching { context.assets.open("shared/home-art/empty.png").use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = 2 }) } }.getOrNull() }?.let(nothing::setImageBitmap) }
    }

    // Choices

    private fun libraryFocused(focused: JSONObject) { target = focused; view.removeCallbacks(rest); if (focused.itemId != library?.itemId) view.postDelayed(rest, PAUSE) }
    private var target: JSONObject? = null
    /** The focus stays on this library: its works are wanted. */
    private val rest = Runnable { target?.let { if (it.itemId != library?.itemId) show(it) } }
    private fun openLibrary(library: JSONObject) {
        // Continue Watching has no page: a press goes to its works.
        if (HomeSummary.kind(library) == HomeSummary.CONTINUE) enterRow() else Pages.open(host, library)
    }
    private fun chooseOrder() = host.choose("首页排序", HomeOrder.entries.map { Option(it.title) }, order.ordinal) { at ->
        val next = HomeOrder.entries[at]; if (next == order) return@choose
        order = next; model.prefs.homeOrder = next; library?.let { show(it) }
    }
    private fun chooseSummary() = host.choose("首页最后一栏", listOf(Option(HomeSummary.CONTINUE.title, "汇总所有媒体库里看了一部分的作品"), Option(HomeSummary.FAVORITES.title, "汇总你收藏的作品")), summary.ordinal) { at ->
        val next = HomeSummary.entries[at]; if (next == summary) return@choose
        summary = next; model.prefs.homeSummary = next; replaceSummary()
    }
    private fun replaceSummary() {
        val old = libraries ?: return; val was = library?.let(HomeSummary::kind) != null
        val next = old.map { if (HomeSummary.kind(it) != null) summary.library else it }
        libraries = next; libraryAdapter.submit(next)
        if (was) { column.selectedPosition = next.lastIndex; show(next.last()) }
    }
    private fun signOut() = host.confirm("退出登录？", "这台电视会忘掉「${server ?: "服务器"}」的登录，下次要重新输入密码。", "退出登录") { model.signOut() }

    private fun play(card: HomeCard) {
        val item = HomeText.play(card)?.second ?: card.item.takeIf { it.itemType != "Series" } ?: return Pages.open(host, card.item)
        Pages.play(host, PlayRequest(item))
    }

    // The focus

    private fun usable(place: View) = place.visibility == View.VISIBLE
    private fun first(row: ViewGroup): View? = (0 until row.childCount).map(row::getChildAt).firstOrNull { it.isFocusable && it.visibility == View.VISIBLE }
    private fun heroButton(): View? = if (usable(hero)) (if (usable(playButton)) playButton else openButton) else null
    /** What stands in for the large work. */
    private fun statusButton(): View? = if (!usable(status)) null else if (status.isFocusable) status else signIn.takeIf(::usable) ?: retry.takeIf(::usable)
    /** After something else took what had the focus away. */
    private fun focusSomething() {
        // The list of libraries takes the focus while it is empty too, where OK does nothing.
        if (!onTop || view.findFocus()?.let { it.isShown && (it !== column || libraries != null) } == true) return
        (if (libraries != null) column else statusButton() ?: first(header))?.requestFocus()
    }
    private fun enterRow(): Boolean {
        view.removeCallbacks(rest)
        // Not waiting for the pause: the works of the library in focus are what is wanted.
        target?.let { if (it.itemId != library?.itemId) show(it) }
        return (if (usable(rail)) rail else statusButton() ?: orderButton).requestFocus()
    }
    override fun key(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (code == KeyEvent.KEYCODE_MEDIA_PLAY || code == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 && (rail.hasFocus() || hero.hasFocus())) card()?.let(::play)
            return true
        }
        if (event.action != KeyEvent.ACTION_DOWN) return false
        if (code == KeyEvent.KEYCODE_SEARCH) { if (event.repeatCount == 0) host.open(Pages.search(host)); return true }
        if (code == KeyEvent.KEYCODE_MENU) return first(header)?.requestFocus() == true
        val direction = when (code) { KeyEvent.KEYCODE_DPAD_UP -> View.FOCUS_UP; KeyEvent.KEYCODE_DPAD_DOWN -> View.FOCUS_DOWN; KeyEvent.KEYCODE_DPAD_LEFT -> View.FOCUS_LEFT; KeyEvent.KEYCODE_DPAD_RIGHT -> View.FOCUS_RIGHT; else -> return false }
        val from = view.findFocus() ?: return false
        // Inside a list the list moves; at its edge a held key stops, only a new press leaves it.
        if (column.hasFocus()) {
            if (direction == View.FOCUS_DOWN || direction == View.FOCUS_UP && column.selectedPosition > 0) return false
            if (event.repeatCount > 0) return true
            return sound(direction, if (direction == View.FOCUS_RIGHT) enterRow() else direction == View.FOCUS_UP && first(header)?.requestFocus() == true)
        }
        if (rail.hasFocus()) {
            if (direction == View.FOCUS_RIGHT || direction == View.FOCUS_LEFT && rail.selectedPosition > 0) return false
            if (event.repeatCount > 0) return true
            return sound(direction, when (direction) { View.FOCUS_LEFT -> column.requestFocus(); View.FOCUS_UP -> orderButton.requestFocus(); else -> false })
        }
        if (direction == View.FOCUS_LEFT || direction == View.FOCUS_RIGHT) {
            val next = sideways(from, if (direction == View.FOCUS_LEFT) -1 else 1)
            if (next != null) return sound(direction, next.requestFocus())
            return if (event.repeatCount > 0 || direction == View.FOCUS_RIGHT || header.hasFocus() || libraries == null) true else sound(direction, column.requestFocus())
        }
        if (event.repeatCount > 0) return true
        // From top to bottom; what is not there is passed over.
        val floors = listOf(first(header), statusButton() ?: heroButton(), orderButton.takeIf { usable(tools) }, rail.takeIf(::usable))
        val at = when { header.hasFocus() -> 0; tools.hasFocus() -> 2; else -> 1 }
        val next = if (direction == View.FOCUS_UP) floors.take(at).lastOrNull { it != null } else floors.drop(at + 1).firstOrNull { it != null }
        return sound(direction, next?.requestFocus() == true)
    }
    /** The next button in the same row. */
    private fun sideways(from: View, step: Int): View? {
        val row = from.parent as? ViewGroup ?: return null; if (row === view) return null
        var at = row.indexOfChild(from) + step
        while (at in 0 until row.childCount) { row.getChildAt(at).let { if (it.isFocusable && it.visibility == View.VISIBLE) return it }; at += step }
        return null
    }
    private fun sound(direction: Int, moved: Boolean): Boolean { if (moved) view.playSoundEffect(SoundEffectConstants.getContantForFocusDirection(direction)); return true }

    private companion object {
        /** How long a library's works are taken as they are. */
        const val KEEP = 60_000L
        /** How long the focus rests on a library before its works are read, and on a work before the wide picture changes. */
        const val PAUSE = 220L
        const val REST = 250L
    }
}
