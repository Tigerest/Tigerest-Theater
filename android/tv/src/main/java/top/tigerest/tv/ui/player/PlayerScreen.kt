package top.tigerest.tv.ui.player

import `is`.xyz.mpv.MPVLib
import android.app.ActivityManager
import android.os.SystemClock
import android.view.Gravity
import android.view.KeyEvent
import android.view.SurfaceHolder
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import top.tigerest.theater.DanmakuOverlay
import top.tigerest.theater.DiagnosticsLog
import top.tigerest.theater.MpvSurface
import top.tigerest.theater.StartCurtain
import top.tigerest.theater.StartSign
import top.tigerest.theater.SubtitleOverlay
import top.tigerest.tv.core.*
import top.tigerest.tv.core.community.FaultSubject
import top.tigerest.tv.core.playback.*
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.comments.Community
import top.tigerest.tv.ui.report.ReportFlow
import kotlin.concurrent.thread

/**
 * The player. What happens to a film is PlayerDriver's; this page shows it and turns the remote's keys into it.
 *
 * Without the bar: OK pauses and plays, LEFT and RIGHT seek, UP and DOWN show the bar. With it: the line at first, where
 * the same keys do the same, the controls below. BACK takes away what lies on top, and at last the player.
 *
 * It comes over the page it was opened from, which goes dark below it ([StartCurtain]); a film's first picture comes out
 * of that dark. Black is only ever there together with the sign: both follow from what is waited for.
 */
class PlayerScreen(host: Host, private val request: PlayRequest) : Screen(host) {
    // The first film of the day makes the player, which takes a slow box a second or more: that comes when all is dark, for nothing moves meanwhile.
    private val player by lazy { model.player }; private val settings = model.settings; private val danmaku = model.danmaku
    private val client = model.client.value!!
    private val emby = EmbyPlayback(client)
    /** Asked at once; the answer waits for the player. */
    private val made = CompletableDeferred<Unit>()
    private val server = object : PlaybackApi by emby { override suspend fun playback(item: org.json.JSONObject, resume: Boolean, sourceId: String?) = emby.playback(item, resume, sourceId).also { made.await() } }
    private val engine by lazy { MpvEngine(player, settings, ActivityManager.MemoryInfo().also { context.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }.totalMem shr 20) }
    private val display = DisplayMatch(context)
    private val driver by lazy { PlayerDriver(lazy { engine }, server, scope, model.scope, SystemClock::elapsedRealtime, { model.prefs.autoNext }, model::userDataChanged, ::render) }
    private val sign = WaitSign()
    /** For a fault report: what the film is and how it runs on this box. */
    private val notes = PlaybackNotes({ MPVLib.getPropertyString(it) }, DiagnosticsLog.app::record)
    private val gesture = SeekGesture(); private val gate = DanmakuGate()

    private lateinit var root: FrameLayout
    private lateinit var surface: MpvSurface
    private lateinit var lines: SubtitleOverlay
    private lateinit var overlay: DanmakuOverlay
    private lateinit var comments: DanmakuLayer
    /** Over the page and the picture until the film is where it was left: the player opens a file at its beginning and jumps then. */
    private lateinit var curtain: StartCurtain
    /** In mid-film: what a picture that stands still waits for. */
    private lateinit var busy: View
    private lateinit var busyText: TextView
    private lateinit var busyNote: TextView
    private lateinit var notice: TextView
    private lateinit var skip: TvButton
    private lateinit var card: NextCard
    private lateinit var bar: PlayerBar
    private lateinit var panel: SidePanel
    private lateinit var message: MessageBox
    private lateinit var panels: PlayerPanels

    private var onTop = false; private var asleep = false
    /** The player is there, and its views. */
    private var ready = false; private var gone = false
    /** The film has its picture on the screen, or had it until just now. */
    private var pictured = false
    /** The page this one was opened from can still be seen. */
    private var below = true
    override val comesOver = true
    override val darkness get() = curtain.darkness
    /** The bar is wanted; it steps aside while a panel is open. */
    private var barOn = false; private var barFocus: View? = null
    private var touchedAt = 0L; private var askedAt = 0L
    private val eaten = HashSet<Int>()
    private var filmShown: PlayerDriver.Film? = null; private var opened: PlayerDriver.Film? = null; private var stageShown: PlayerDriver.Stage? = null
    /** Over the film, its end and its failure alike: what somebody writes there is not taken away by either. */
    private var reportPage: PanelPage? = null
    private val reporting get() = panel.holds(reportPage)
    private var softInput = 0; private var settingsChanged: (String, org.json.JSONObject) -> Unit = { _, _ -> }
    private val hideNotice = Runnable { notice.visible(false) }
    private val seekCheck = object : Runnable { override fun run() { gesture.due(now())?.let(::jump); if (gesture.target != null) root.postDelayed(this, 60) } }
    private fun now() = SystemClock.elapsedRealtime()

    override fun create(): View {
        // As wide as a line may be; a longer one breaks in two.
        fun text(size: Int, colour: Int, lines: Int) = context.label(size = size, color = colour, lines = lines).apply { maxWidth = dp(400) }
        val sign = StartSign(context, text(14, Look.TEXT, 2), text(12, Look.MUTED, 1), text(13, Look.MUTED, 5), context.dp(34), context.dp(12)).apply { colour(Look.accent) }
        curtain = StartCurtain(context, sign).also { it.covered = ::covered }
        busyText = context.label(size = 16, bold = true, lines = 2).apply { gravity = Gravity.CENTER; maxWidth = dp(400) }
        busyNote = context.label(size = 13, color = Look.MUTED, lines = 3).apply { gravity = Gravity.CENTER; maxWidth = dp(360) }
        busy = context.column(12) { gravity = Gravity.CENTER_HORIZONTAL; background = round(0xB0080A0E.toInt(), dp(14).toFloat()); minimumWidth = dp(320); setPadding(dp(26), dp(20), dp(26), dp(18)); addView(context.spinner(40), linear(dp(40), dp(40))); for (line in listOf(busyText, busyNote)) addView(line, linear()); visible(false) }
        root = FrameLayout(context).apply { isFocusable = true; clipChildren = false; keepScreenOn = true; addView(curtain, frame()); addView(busy, frame(WRAP, WRAP, Gravity.CENTER)) }
        if (model.playerMade) { build(); surface.open = false }
        return root
    }
    private fun build() {
        surface = MpvSurface(context, player); lines = SubtitleOverlay(context, settings); overlay = DanmakuOverlay(context, settings, player, danmaku); comments = DanmakuLayer(context, overlay)
        surface.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = display.surface(holder.surface)
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}
            override fun surfaceDestroyed(holder: SurfaceHolder) = display.surface(null)
        })
        notice = context.label(size = 14, lines = 4).apply { background = round(0xF0262D3A.toInt(), dp(12).toFloat()); setPadding(dp(18), dp(10), dp(18), dp(10)); visible(false) }
        skip = TvButton(context, "跳过片头", primary = true) { player.skipIntro(); touched() }.apply { visible(false) }
        card = NextCard(context) { driver.takeOffer() }.apply { visible(false) }
        bar = PlayerBar(context, ::control).apply { visible(false); addOnLayoutChangeListener { _, _, top, _, bottom, _, _, _, _ -> if (isShown) curtain.below(bottom - top) } }
        panel = SidePanel(context) { touched(); if (driver.stage == PlayerDriver.Stage.Closed) render() else { layout(); if (message.visibility == View.VISIBLE) message.focusReport() } }
        message = MessageBox(context)
        panels = PlayerPanels(panel, driver, engine, server, settings, danmaku, display, scope, ::say, ::report)
        root.apply {
            // Below the black and the sign, which are there already.
            addView(surface, 0, frame(gravity = Gravity.CENTER)); addView(lines, 1, frame()); addView(comments, 2, frame()); addView(bar, frame(MATCH, WRAP, Gravity.BOTTOM))
            addView(skip, frame(WRAP, WRAP, Gravity.END or Gravity.BOTTOM)); addView(card, frame(dp(NextCard.WIDTH), WRAP, Gravity.END or Gravity.BOTTOM))
            addView(message, frame()); addView(panel, frame(dp(PANEL), MATCH, Gravity.END)); addView(notice, frame(WRAP, WRAP, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = dp(Look.EDGE_Y + 6) })
        }
    }

    // The page's life

    override fun shown(first: Boolean) {
        onTop = true; if (!first) { resume(); return }
        if (model.playerMade) begin() else thread(name = "mpv library", isDaemon = true) { runCatching { Class.forName(MPVLib::class.java.name) } }
        driver.open(request.item, if (request.resume) null else 0.0, sourceId = request.sourceId); waiting()
        scope.launch { while (true) { delay(TICK_MS); if (onTop && !asleep) tick() } }
    }
    private fun begin() {
        ready = true
        softInput = context.window.attributes.softInputMode; context.window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING)
        listen(); engine.leaving = { notes.end(sign.steps(now())) }; driver.say = ::say
        made.complete(Unit)
    }
    /** All is black, or the picture comes already: the page below goes, and the player is made if there was none. */
    private fun covered() {
        if (below) { below = false; root.setBackgroundColor(0xFF000000.toInt()); host.covered(this); model.images.trim() }
        if (ready) { surface.open = true; layout() }
        // The last step of the fade has to reach the screen first.
        else root.postOnAnimation { root.post { if (!gone && !ready) { build(); begin(); render() } } }
    }
    /** Back from another app: the film waits where it was left, with the bar to say so. */
    private fun resume() { val was = driver.stage; if (was == PlayerDriver.Stage.Over || was is PlayerDriver.Stage.Away) driver.back(); if (ready && was is PlayerDriver.Stage.Away && !was.play) showBar() else waiting() }
    override fun hidden() { onTop = false; driver.away() }
    override fun background(on: Boolean) { asleep = on; if (on) { gesture.cancel(); curtain.cut(); driver.away() } else resume() }
    override fun closed() {
        gone = true; driver.leave(); if (!ready) return
        // A report on its way is not answered on a page nobody sees: what became of it is said where the viewer is now.
        panel.drop(); silence(); danmaku.clear(); display.follow(0.0)
        root.removeCallbacks(seekCheck); root.removeCallbacks(hideNotice); context.window.setSoftInputMode(softInput)
    }
    private fun listen() {
        player.signal = { name, values ->
            driver.signal(name, values.opt(0))
            if (name == "playbackRateChanged" || name == "buffering") render()
            // The comments of the place the film came to, also when it stands there.
            if (name == "seekingChanged") comments.redraw()
            if (curtain.waiting) waiting()
        }
        player.message = { engine.message = it; if (!player.endedEarly) say(it, 5000) }; player.notice = ::say; player.subtitleChanged = { panel.refresh() }; player.introSkipChanged = { layout() }
        player.subtitleText = { lines.text = it }; player.dynamicRange = { panels.range = it }; player.displayHdr = { display.isHdr && driver.film?.let { TenBit.inHardware(it.playback.videoCodec) } == true }
        player.videoLayout = { aspect, embedded -> surface.aspect = if (embedded) aspect else 0.0; lines.aspect = aspect }
        // The repository works on a thread of its own.
        danmaku.changed = { root.post { commentsChanged() } }; danmaku.status = { root.post { panel.refresh() } }
        settingsChanged = settings.changed
        settings.changed = { section, values ->
            settingsChanged(section, values)
            if (section == "danmaku") commentsChanged() else { engine.applySettings(); lines.invalidate() }
            if (section == "mpv") { danmaku.settingsChanged(driver.film != null); layout() }
        }
    }
    private fun silence() {
        player.signal = { _, _ -> }; player.message = {}; player.notice = { _, _ -> }; player.subtitleChanged = {}; player.introSkipChanged = {}; player.subtitleText = {}; player.dynamicRange = {}; player.displayHdr = { false }; player.videoLayout = { _, _ -> }
        danmaku.changed = {}; danmaku.status = {}; settings.changed = settingsChanged
    }

    /** The service is told who is asking first, so that shared matches are found; a comment service that does not answer holds up nothing. */
    private fun findComments(film: PlayerDriver.Film) {
        scope.launch { withTimeoutOrNull(3000) { Community.introduceToDanmaku(model) }; if (driver.film === film) { danmaku.autoMatch(film.item); panels.matched = film.item.itemId } }
    }

    // What is shown

    private fun render() {
        if (!ready) return
        val film = driver.film; val stage = driver.stage; val fresh = stage !== stageShown; stageShown = stage
        if (fresh) when (stage) { is PlayerDriver.Stage.Opening -> askedAt = now(); is PlayerDriver.Stage.Failed -> DiagnosticsLog.app.record("error", "Playback failed at ${stage.place?.toInt() ?: "the start"}: ${stage.text}"); else -> {} }
        if (film !== filmShown) {
            filmShown = film; gesture.cancel(); lines.text = ""; bar.timeline.chapters = emptyList()
            // The comments of the film before go now, not when the new ones come.
            if (film != null) {
                notes.file(film.playback.source, film.asked?.let { track -> track.embedded?.let { "number $it" } ?: "one beside it" } ?: "none", display.isHdr, TenBit.inHardware(film.playback.videoCodec), now() - askedAt)
                panels.range = ""; panels.matched = ""; surface.aspect = 0.0; danmaku.clear(); findComments(film); display.follow(RefreshRate.ofSource(film.playback.source))
            }
        }
        if (film != null && film.open && opened !== film) { opened = film; bar.timeline.chapters = panels.chapterList(); engine.fps.takeIf { it > 0 }?.let(display::follow) }
        // A report being written stays until it is done with.
        if (stage == PlayerDriver.Stage.Closed && !reporting) { if (onTop) host.close(); return }
        root.keepScreenOn = stage is PlayerDriver.Stage.Opening || film != null && !film.paused
        when (stage) {
            is PlayerDriver.Stage.Failed -> { if (fresh && !reporting) panel.drop(); message.show("无法继续播放", stage.text, "重试", driver::retry, host::close) { open(Control.REPORT) } }
            PlayerDriver.Stage.Over -> if (driver.offered.kind == NextOffer.Kind.AT_END) { if (!reporting) panel.drop(); message.show("接下来播放", label(driver.neighbour(1) ?: driver.item), driver.offered.seconds?.let { "播放下一集（$it）" } ?: "播放下一集", driver::takeOffer, driver::refuseOffer) }
            else -> message.hide()
        }
        layout(); panel.refresh()
    }
    /** Which of the layers can be seen, and which of them has the focus. */
    private fun layout() {
        val film = driver.film; val stage = driver.stage; val talking = message.visibility == View.VISIBLE
        if (film == null && stage !is PlayerDriver.Stage.Opening || talking) barOn = false
        val barShown = barOn && !panel.open; val item = driver.item
        if (barShown) {
            val name = item.words("SeriesName")
            bar.show(name ?: ItemText.title(item), if (name == null) "" else label(item))
            val episode = Season.isEpisode(item); val several = bar.timeline.chapters.size > 1
            for (control in listOf(Control.PREVIOUS, Control.NEXT, Control.EPISODES)) bar.offer(control, episode)
            bar.offer(Control.CHAPTERS, several); bar.dim(Control.PREVIOUS, driver.neighbour(-1) == null); bar.dim(Control.NEXT, driver.neighbour(1) == null)
            bar.word(Control.PLAY, if (driver.paused) "播放" else "暂停"); bar.word(Control.SPEED, engine.rate.let { if (kotlin.math.abs(it - 1) < .01) "倍速" else PlayerPanels.speedText(it) }); line()
        }
        val fresh = barShown && bar.visibility != View.VISIBLE
        bar.visible(barShown); if (!barShown) curtain.below(0) else if (!fresh) curtain.below(bar.height)
        val offer = driver.offered.kind == NextOffer.Kind.NEAR_END && !panel.open && !talking
        if (offer) driver.neighbour(1)?.let { next ->
            card.show(label(next), driver.offered.seconds)
            model.images.load(card.picture, client.artworkUrl(next, Artwork.Purpose.COVER), context.dp(NextCard.PICTURE))
        }
        // Above the bar, or in the corner without it.
        val bottom = if (barShown) context.dp(196) else context.dp(Look.EDGE_Y + 14)
        for (view in listOf(skip, card)) (view.layoutParams as FrameLayout.LayoutParams).let { if (it.bottomMargin != bottom) { it.marginEnd = context.dp(Look.EDGE_X); it.bottomMargin = bottom; view.layoutParams = it } }
        card.visible(offer); waiting(); skip.visible(!offer && !panel.open && !talking && film != null && !curtain.waiting && player.introSkipOffered()); drift()
        // The page below keeps the focus for as long as it is seen: its card would move without it.
        if (below) return
        val focus = root.findFocus()
        when {
            panel.open -> if (focus == null || !inside(focus, panel)) panel.requestFocus()
            talking -> if (focus == null || !inside(focus, message)) message.requestFocus()
            barShown -> if (fresh || focus == null || focus === root) (barFocus?.takeIf { it.isShown } ?: bar.timeline).requestFocus()
            card.visibility == View.VISIBLE -> card.requestFocus()
            skip.visibility == View.VISIBLE -> skip.requestFocus()
            else -> root.requestFocus()
        }
    }
    private fun inside(view: View, parent: View) = generateSequence(view as Any?) { (it as? View)?.parent }.any { it === parent }
    /** S01E05 · 名字, or the film's name. */
    private fun label(item: org.json.JSONObject) = listOfNotNull(ItemText.episodeLabel(item), ItemText.title(item)).joinToString(" · ")
    private fun line() { val film = driver.film; if (film == null) bar.timeline.show(0.0, driver.item.runTimeTicks / 1.0e7, 0.0, null) else bar.timeline.show(film.clock.place, film.duration, if (film.open) engine.buffered else 0.0, gesture.target) }
    private fun report(): PanelPage {
        val film = driver.film; val failed = driver.stage as? PlayerDriver.Stage.Failed
        if (film != null) notes.state(display.mode)
        return ReportFlow(host, panel, FaultSubject(driver.item, film?.clock?.place ?: failed?.place, film?.playback?.sourceId ?: failed?.sourceId, if (film?.open == true) engine.stream(true) else null)).start().also { reportPage = it }
    }
    /** What keeps the picture from the screen, or from going on; null when nothing does. */
    private fun waitsFor(): WaitSign.What? {
        val stage = driver.stage; val film = driver.film
        return when {
            stage is PlayerDriver.Stage.Opening -> WaitSign.What.SERVER
            stage == PlayerDriver.Stage.Over -> WaitSign.What.NEXT.takeIf { driver.offered.kind == NextOffer.Kind.NONE }
            film == null -> null
            !film.open -> WaitSign.What.FILE
            film.clock.arriving -> WaitSign.What.PLACE
            player.state.opening -> WaitSign.What.PICTURE
            player.state.jumping -> WaitSign.What.JUMP
            player.state.loading || driver.still(now()) >= WaitSign.STILL_MS -> WaitSign.What.DATA
            else -> null
        }
    }
    /** From OK to the first picture there is black and always the sign on it; later one appears when something takes longer than a moment. */
    private fun waiting() {
        val time = now(); val what = waitsFor(); val film = driver.film; val opening = what?.first == true
        val words = sign.look(time, what, film?.let { it.playback.startSeconds.takeIf { at -> at >= 1 }?.let(ItemText::clock) }, if (what == WaitSign.What.DATA) engine.whole("cache-buffering-state") else null,
            { engine.ahead < WaitSign.DRY_SECONDS })
        if (film != null && !opening) notes.picture(time, sign.steps, display.mode)
        notes.waiting(time, what == WaitSign.What.DATA && words != null, film?.clock?.place ?: 0.0)
        show(words.takeIf { !opening })
        val dark = curtain.waiting
        if (opening) {
            curtain.dark(film?.let { player.loadSpeed() }, words?.note, driver.follows)
            // The player lets go of the last picture at once: there is little left of it to fade.
            if (!dark && pictured) curtain.hurry(LAST_PICTURE_MS)
            pictured = false
        } else if (film != null) { curtain.picture(); pictured = true } else { curtain.over(); if (driver.stage != PlayerDriver.Stage.Playing) pictured = false }
        // What is offered over the film waits for its picture.
        if (dark && !curtain.waiting && ready) root.post { if (!gone) layout() }
    }
    private fun show(words: WaitSign.Words?) {
        fun line(view: TextView, text: String?) { if (view.text.toString() != text.orEmpty()) view.text = text; view.visible(!text.isNullOrEmpty()) }
        if (words != null) { line(busyText, words.text); line(busyNote, words.note) }
        busy.visible(words != null)
    }
    /** Lets the danmaku move only while a comment is on its way over the picture. */
    private fun drift() {
        val film = driver.film; val on = settings.bool("mpv", "enableDanmaku") && film != null
        comments.show(on); if (!on) { comments.move(false); return }
        comments.move(film!!.open && !film.paused && !player.state.loading && gate.moves(film.clock.place, maxOf(settings.number("danmaku", "scrolltime"), 5.0), 2 * TICK_MS / 1000.0 * engine.rate))
    }
    private fun commentsChanged() {
        gate.comments(danmaku.sources.filter { it.enabled }.flatMap { source -> source.comments.map { it.time + source.delay } }.toDoubleArray())
        overlay.rebuild(); comments.redraw(); drift(); panel.refresh()
    }
    private fun say(text: String, ms: Long = 3000) {
        if (text.isBlank()) return
        // Over the picture, not over the panel beside it.
        (notice.layoutParams as FrameLayout.LayoutParams).let { val aside = if (panel.open) context.dp(PANEL / 2) else 0; if (it.rightMargin != aside) { it.rightMargin = aside; notice.layoutParams = it } }
        notice.maxWidth = root.width - (if (panel.open) context.dp(PANEL) else 0) - context.dp(40); notice.text = text; notice.visible(true); root.removeCallbacks(hideNotice); root.postDelayed(hideNotice, ms)
    }
    private fun say(text: String) = say(text, 3000)

    private fun tick() {
        driver.tick(); if (!onTop) return
        if (!ready) { waiting(); return }
        if (barOn && !panel.open && !driver.paused && !driver.opening && gesture.target == null && now() - touchedAt >= BAR_MS) { barOn = false; layout(); return }
        if (barOn && !panel.open) line()
        if (panel.top?.live == true) panel.refresh()
        driver.film?.let { notes.tick(now(), it.paused) }
        waiting(); drift()
    }

    // Keys

    private fun touched() { touchedAt = now() }
    private fun showBar() { touched(); if (!barOn) { barOn = true; barFocus = null }; layout() }
    private fun hideBar() { barOn = false; layout() }

    override fun key(event: KeyEvent): Boolean {
        if (!ready || below) return event.keyCode !in LOUDNESS
        val code = event.keyCode
        if (event.action == KeyEvent.ACTION_UP) { gesture.release(now()); return eaten.remove(code) }
        if (event.action != KeyEvent.ACTION_DOWN) return false
        touched()
        val used = press(event, event.repeatCount == 0)
        if (used) eaten += code else eaten -= code
        return used
    }
    private fun press(event: KeyEvent, first: Boolean): Boolean {
        val code = event.keyCode
        fun once(act: () -> Unit): Boolean { if (first) act(); return true }
        when (code) {
            KeyEvent.KEYCODE_MEDIA_STOP -> return once(host::close)
            KeyEvent.KEYCODE_MEDIA_NEXT -> return once { step(1) }
            KeyEvent.KEYCODE_MEDIA_PREVIOUS -> return once { step(-1) }
        }
        if (message.visibility == View.VISIBLE) return panel.open && panel.key(event)
        when (code) {
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_HEADSETHOOK -> return once { toggle() }
            KeyEvent.KEYCODE_MEDIA_PLAY -> return once { driver.pause(false); if (!panel.open) showBar() }
            KeyEvent.KEYCODE_MEDIA_PAUSE -> return once { driver.pause(true); if (!panel.open) showBar() }
            KeyEvent.KEYCODE_MEDIA_FAST_FORWARD, KeyEvent.KEYCODE_MEDIA_SKIP_FORWARD, KeyEvent.KEYCODE_MEDIA_STEP_FORWARD -> { seek(true, !first); return true }
            KeyEvent.KEYCODE_MEDIA_REWIND, KeyEvent.KEYCODE_MEDIA_SKIP_BACKWARD, KeyEvent.KEYCODE_MEDIA_STEP_BACKWARD -> { seek(false, !first); return true }
            KeyEvent.KEYCODE_CAPTIONS -> return once { shortcut(Control.SUBTITLES) }
            KeyEvent.KEYCODE_MEDIA_AUDIO_TRACK -> return once { shortcut(Control.AUDIO) }
            KeyEvent.KEYCODE_INFO -> return once { shortcut(Control.INFO) }
        }
        if (panel.open) return panel.key(event)
        val focus = root.findFocus(); val onLine = !barOn || focus === bar.timeline; val floating = focus === card || focus === skip
        return when (code) {
            KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT -> if (onLine) { seek(code == KeyEvent.KEYCODE_DPAD_RIGHT, !first); true } else floating
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER, KeyEvent.KEYCODE_SPACE -> when {
                gesture.target != null && first -> { val to = gesture.target!!; gesture.cancel(); jump(to); true }
                floating || !onLine -> false
                else -> once { toggle() }
            }
            KeyEvent.KEYCODE_DPAD_UP -> { if (!barOn) showBar() else if (!onLine && !floating) bar.timeline.requestFocus() else if (card.visibility == View.VISIBLE) card.requestFocus() else if (skip.visibility == View.VISIBLE) skip.requestFocus(); true }
            KeyEvent.KEYCODE_DPAD_DOWN -> { if (!barOn) showBar() else if (floating) bar.timeline.requestFocus() else if (onLine) (barFocus?.takeIf { it.isShown && it !== bar.timeline } ?: bar.button(Control.PLAY)).requestFocus(); true }
            KeyEvent.KEYCODE_MENU -> once { if (barOn) hideBar() else showBar() }
            else -> false
        }
    }
    override fun back(): Boolean {
        if (!ready) return false
        touched()
        when {
            panel.open && message.visibility == View.VISIBLE -> panel.pop()
            message.visibility == View.VISIBLE -> { if (driver.stage == PlayerDriver.Stage.Over) driver.refuseOffer() else host.close() }
            gesture.target != null -> { gesture.cancel(); line() }
            panel.open -> panel.pop()
            barOn -> hideBar()
            card.visibility == View.VISIBLE -> driver.refuseOffer()
            else -> return false
        }
        return true
    }
    private fun toggle() { driver.pause(!driver.paused); if (!panel.open) showBar() }
    private fun step(offset: Int) { if (!Season.isEpisode(driver.item)) return; if (!driver.step(offset)) say(if (driver.shelf.loading) "正在读取这一季，请稍等" else if (offset > 0) "已经是最后一集" else "已经是第一集") else if (!panel.open) showBar() }
    private fun shortcut(control: Control) {
        // The film is over and only the report is still here: these would take its place, with nothing behind them.
        if (driver.stage == PlayerDriver.Stage.Closed) return
        if (panel.top?.title == panels.page(control)?.title) { panel.drop(); layout() } else open(control)
    }
    private fun open(control: Control) { val page = panels.page(control) ?: return; barFocus = if (barOn) bar.button(control) else null; panel.show(page); layout() }
    private fun control(control: Control) {
        touched(); barFocus = bar.button(control)
        when (control) { Control.PLAY -> driver.pause(!driver.paused); Control.PREVIOUS -> step(-1); Control.NEXT -> step(1); else -> open(control) }
    }
    private fun seek(forward: Boolean, repeat: Boolean) {
        val film = driver.film ?: return
        gesture.press(forward, repeat, film.clock.place, film.duration, now())
        if (panel.open) panel.drop()
        if (!barOn) showBar() else line()
        root.removeCallbacks(seekCheck); root.postDelayed(seekCheck, 60)
    }
    private fun jump(to: Double) { driver.seek(to); touched(); line() }

    private companion object { val LOUDNESS = setOf(KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_VOLUME_DOWN, KeyEvent.KEYCODE_VOLUME_MUTE); const val LAST_PICTURE_MS = 100L; const val TICK_MS = 500L; const val BAR_MS = 4000L; const val PANEL = 384 }
}
