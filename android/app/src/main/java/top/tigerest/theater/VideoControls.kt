package top.tigerest.theater

import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.MotionEvent
import android.widget.*
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

class VideoControls(private val activity: MainActivity,private val player: PlaybackController,private val repository: DanmakuRepository) : FrameLayout(activity) {
    // The accent (Settings > 主题色, see PlayerAccent) marks progress and presses; labels stay
    // white on the neutral panels, as on the desktop player.
    private var accent = PlayerAccent.DEFAULT
    private val ripples = mutableListOf<RippleDrawable>()
    private val title = TextView(activity).apply { setTextColor(Color.WHITE); textSize = 16f; maxLines = 1; ellipsize = TextUtils.TruncateAt.END; gravity = Gravity.CENTER_VERTICAL }
    private val time = TextView(activity).apply { setTextColor(Color.WHITE); textSize = 13f }
    private val pause = button("暂停") { player.dispatch(if(player.state.paused) "play" else "pause",JSONArray()) }
    private val seek = SeekBar(activity).apply { contentDescription = "播放进度"; minimumHeight = dp(48) }
    private var dragging = false
    private val controls = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,intArrayOf(0x10101010,0xe0101010.toInt())) }
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())
    private lateinit var header: LinearLayout
    private var lastPaused = true
    private var touching = false
    private var safeInsets = EdgeInsets()
    private var menuOpen = false
    private var unlockingTouch = false
    private val previous = button("上一集") { episodeQueue().previousId?.let(activity::selectPlaylistItem) }
    private val next = button("下一集") { episodeQueue().nextId?.let(activity::selectPlaylistItem) }
    private val episodes = button("选集") { episodeMenu() }
    private val unlock = button("长按解锁") { showUnlock() }.apply {
        visibility = View.GONE
        contentDescription = "长按解除防误触锁"
        setOnLongClickListener { unlockTouch(); true }
    }
    // Names the way it turns the screen to.
    private val turn = button("竖屏") { activity.turnPlayback() }
    private val smallWindow = button("小窗") { activity.enterSmallWindow() }.apply { contentDescription = "小窗播放"; visibility = if(activity.smallWindowSupported) View.VISIBLE else View.GONE }
    private val loadingLabel = TextView(activity).apply {
        setTextColor(Color.WHITE); textSize = 14f; gravity = Gravity.CENTER; maxWidth = dp(280)
    }
    private val spinner = ProgressBar(activity).apply {
        isIndeterminate = true; indeterminateTintList = ColorStateList.valueOf(accent)
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private val loadingIndicator = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
        setPadding(dp(24),dp(20),dp(24),dp(18))
        background = GradientDrawable().apply { setColor(0xc0101010.toInt()); cornerRadius = dp(16).toFloat() }
        visibility = View.GONE; importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
        addView(spinner,LinearLayout.LayoutParams(dp(44),dp(44)))
        addView(loadingLabel,LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT,LayoutParams.WRAP_CONTENT).apply { topMargin = dp(12) })
    }
    private val gestureFeedback = TextView(activity).apply {
        setTextColor(Color.WHITE); textSize=20f; gravity=Gravity.CENTER; setPadding(dp(20),dp(14),dp(20),dp(14))
        background=GradientDrawable().apply { setColor(0xdc101010.toInt());cornerRadius=dp(14).toFloat() };visibility=View.GONE
        importantForAccessibility=View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private val hideFeedback = Runnable { gestureFeedback.visibility=View.GONE }
    private val danmakuStatus = TextView(activity).apply {
        setTextColor(Color.WHITE);textSize=14f;gravity=Gravity.CENTER
        setPadding(dp(16),dp(12),dp(16),dp(12));visibility=View.GONE
        background=GradientDrawable().apply { setColor(0xdc101010.toInt());cornerRadius=dp(12).toFloat() }
        accessibilityLiveRegion=View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    private val hideDanmakuStatus = Runnable { danmakuStatus.visibility=View.GONE }
    // Watch-together messages and the player's own notices. A native label rather than
    // mpv's OSD, which HDR output (MediaCodec straight to the surface) does not draw.
    private val notice = TextView(activity).apply {
        setTextColor(Color.WHITE);textSize=14f;gravity=Gravity.CENTER
        setPadding(dp(16),dp(10),dp(16),dp(10));visibility=View.GONE
        background=GradientDrawable().apply { setColor(0xdc101010.toInt());cornerRadius=dp(12).toFloat() }
        accessibilityLiveRegion=View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    private val hideNotice = Runnable { notice.visibility=View.GONE }
    private val messages = LinearLayout(activity).apply { orientation=LinearLayout.VERTICAL;gravity=Gravity.CENTER_HORIZONTAL }
    private val skipOutline = GradientDrawable().apply { cornerRadius=dp(12).toFloat();setColor(0xb8101010.toInt());setStroke(dp(1),accent) }
    // Emby's intro marker: offered while the video is inside the intro (PlaybackController).
    private val skipIntro = button("跳过片头") { player.skipIntro() }.apply {
        visibility=View.GONE;setTypeface(typeface,android.graphics.Typeface.BOLD)
        // Over the picture rather than on the bar: a backing and an outline, as on the desktop.
        background=RippleDrawable(ColorStateList.valueOf(PlayerAccent.ripple(accent)),skipOutline,null).also { ripples += it }
    }
    private val gestures = PlayerGestures(activity,player,{ performClick() },{ text ->
        handler.removeCallbacks(hideFeedback);gestureFeedback.text=text;gestureFeedback.visibility=if(text.isEmpty()) View.GONE else View.VISIBLE
        if(text.isNotEmpty() && !touching) handler.postDelayed(hideFeedback,1000)
    })
    private val hide = Runnable { if(!dragging && !touching && !menuOpen && hasWindowFocus() && !player.state.paused) setControlsVisible(false) }
    private fun setControlsVisible(shown: Boolean) { header.visibility = if(shown && !activity.playbackTouchLocked) View.VISIBLE else View.GONE; controls.visibility = if(activity.starting) View.GONE else header.visibility; placeSkipIntro() }
    /** A film was asked for: nothing lies over the black but the sign, until a touch brings the way back. */
    fun darken() { heldStatus = null; handler.removeCallbacks(hide); setControlsVisible(false); loadingIndicator.visibility = View.GONE; skipIntro.visibility = View.GONE }
    /** Its first picture is there. */
    fun filmStarted() { showControls(); refreshIntroSkip(); playbackStarted(); heldStatus?.let(::showDanmakuStatus) }
    /** Said of the danmaku while all was dark; it comes with the picture. */
    private var heldStatus: String? = null
    private fun scheduleHide() { handler.removeCallbacks(hide); if(!player.state.paused && !dragging && !touching && !menuOpen) handler.postDelayed(hide,3500) }
    fun showControls() { if(activity.playbackTouchLocked) { setControlsVisible(false); showUnlock() } else { setControlsVisible(true); updateLoadingIndicator(); scheduleHide() } }
    // The way out of the lock leaves the picture like the controls do; any touch or the Back key brings it again.
    private val hideUnlock = Runnable { if(!unlockingTouch) unlock.visibility = View.GONE }
    fun showUnlock() {
        handler.removeCallbacks(hideUnlock)
        unlock.visibility = if(activity.playbackTouchLocked) View.VISIBLE else View.GONE
        if(!activity.playbackTouchLocked) return
        if(!isInTouchMode) unlock.requestFocus()
        handler.postDelayed(hideUnlock,3500)
    }
    private fun lockTouch() {
        unlockingTouch = false; cancelGesture(); handler.removeCallbacks(hide); handler.removeCallbacks(hideFeedback); gestureFeedback.visibility = View.GONE
        activity.playbackTouchLocked = true; setControlsVisible(false); showUnlock(); refreshIntroSkip()
        unlock.announceForAccessibility("防误触已开启，长按解锁")
    }
    fun unlockTouch() { activity.playbackTouchLocked = false; showUnlock(); if(player.state.active) showControls(); refreshIntroSkip() }
    fun controlsVisible() = controls.visibility == View.VISIBLE
    /** The gesture guide lies over the video. */
    val teaching get() = gestures.teaching
    fun playbackStarted() { gestures.cancelTouch(); post { if(!activity.starting && player.state.active && player.isVideo()) gestures.playbackStarted() } }
    fun cancelGesture() { touching = false; gestures.cancelTouch() }
    fun playbackHidden() { touching = false; gestures.suspend();gestureFeedback.visibility=View.GONE;loadingIndicator.visibility=View.GONE;handler.removeCallbacks(hideDanmakuStatus);danmakuStatus.visibility=View.GONE;handler.removeCallbacks(hideNotice);notice.visibility=View.GONE;skipIntro.visibility=View.GONE }
    fun showDanmakuStatus(text: String): Boolean {
        if(!player.state.active || !player.isVideo() || visibility!=View.VISIBLE) return false
        heldStatus = if(activity.starting) text else null
        if(heldStatus != null) return true
        handler.removeCallbacks(hideDanmakuStatus);danmakuStatus.text=text;danmakuStatus.visibility=View.VISIBLE
        handler.postDelayed(hideDanmakuStatus,5000)
        return true
    }
    /** A message over the video for [ms]. Like mpv's OSD it belongs to the video: none while the page is shown instead. */
    fun showNotice(text: String,ms: Long) {
        if(!player.state.active || !player.isVideo() || !isShown) return
        handler.removeCallbacks(hideNotice);notice.text=text;notice.visibility=View.VISIBLE
        handler.postDelayed(hideNotice,ms)
    }
    /** Where the messages end, for what stands below them; 0 while there is none. */
    fun messagesBottom() = if(danmakuStatus.visibility == View.VISIBLE || notice.visibility == View.VISIBLE) messages.bottom else 0
    var messagesMoved: () -> Unit = {}
    /** The "跳过片头" button, while the player offers it; a keyboard or remote gets its focus. */
    fun refreshIntroSkip() {
        val shown = player.introSkipOffered() && !activity.playbackTouchLocked && !activity.starting
        if(shown) placeSkipIntro()
        if((skipIntro.visibility == View.VISIBLE) == shown) return
        skipIntro.visibility = if(shown) View.VISIBLE else View.GONE
        if(shown && !isInTouchMode) skipIntro.requestFocus()
    }
    // Bottom right, above the controls while they are shown.
    private fun placeSkipIntro() {
        val params = skipIntro.layoutParams as? LayoutParams ?: return
        val bottom = (if(controlsVisible()) controls.height else safeInsets.bottom) + dp(20)
        val right = safeInsets.right + dp(20)
        if(params.bottomMargin != bottom || params.rightMargin != right) skipIntro.layoutParams = params.apply { bottomMargin = bottom; rightMargin = right }
    }
    private fun updateLoadingIndicator() {
        val shown = player.isVideo() && player.state.loading && !activity.starting
        loadingIndicator.visibility = if(shown) View.VISIBLE else View.GONE
        if(shown) {
            // Another quality of the same film is opened without the black.
            val label = if(player.state.opening && !player.fileOpen) WaitWords.SERVER else if(player.state.jumping) WaitWords.JUMPING else WaitWords.buffering()
            loadingLabel.text = label; loadingIndicator.contentDescription = label
        }
    }
    fun windowBrightness() = gestures.brightness()
    fun effectiveBrightness() = gestures.effectiveBrightness()
    fun mediaVolume() = gestures.volume()
    private fun refreshTurn() {
        turn.visibility = if(activity.isInMultiWindowMode) View.GONE else View.VISIBLE
        turn.text = if(activity.landscape) "竖屏" else "横屏"; turn.contentDescription = "切换到${turn.text}播放"
    }
    fun refreshMetrics() {
        gestures.cancelTouch(); refreshTurn()
        applySafeInsets(safeInsets)
        seek.minimumHeight = dp(48)
        seek.layoutParams = seek.layoutParams.apply { height = dp(48) }
        title.textSize = 16f; time.textSize = 13f;gestureFeedback.textSize=20f
        pause.layoutParams = (pause.layoutParams as LinearLayout.LayoutParams).apply { width = dp(96); height = dp(48); leftMargin = dp(12); rightMargin = dp(12) }
        fun visit(view: View) { if(view is Button) { view.textSize = 14f; view.minWidth = dp(64); view.minimumWidth = dp(64); view.minHeight = dp(48); view.minimumHeight = dp(48); view.setPadding(dp(10),0,dp(10),0); view.layoutParams?.takeIf { it.height>0 }?.let { view.layoutParams = it.apply { height = dp(48) } } }; if(view is android.view.ViewGroup) for(index in 0 until view.childCount) visit(view.getChildAt(index)) }
        visit(this)
    }
    fun applySafeInsets(value: EdgeInsets) {
        safeInsets = value
        // Every layout comes through here. Asking for another one without a change would go on for as long as the controls are shown.
        val headerHeight = dp(64)+value.top
        if(header.layoutParams.height != headerHeight) header.layoutParams = header.layoutParams.apply { height = headerHeight }
        header.setPadding(value.left+dp(8),value.top+dp(8),value.right+dp(8),dp(8))
        // Messages stand below the bar, shown or not: it comes and goes under them.
        (messages.layoutParams as? LayoutParams)?.let { if(it.topMargin != headerHeight+dp(12)) messages.layoutParams = it.apply { topMargin = headerHeight+dp(12) } }
        controls.setPadding(value.left+dp(12),dp(8),value.right+dp(12),value.bottom+dp(8))
        (unlock.layoutParams as? LayoutParams)?.let { if(it.leftMargin != value.left+dp(8) || it.topMargin != value.top || it.bottomMargin != value.bottom) unlock.layoutParams = it.apply { leftMargin=value.left+dp(8); topMargin=value.top; bottomMargin=value.bottom } }
        placeSkipIntro()
    }
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if(activity.playbackTouchLocked) {
            if(event.actionMasked == MotionEvent.ACTION_DOWN) unlockingTouch = unlock.visibility == View.VISIBLE && event.x >= unlock.left && event.x <= unlock.right && event.y >= unlock.top && event.y <= unlock.bottom
            val handled = !unlockingTouch || super.dispatchTouchEvent(event)
            if(event.actionMasked in listOf(MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL)) unlockingTouch = false
            showUnlock()
            return handled
        }
        if(event.actionMasked == MotionEvent.ACTION_DOWN) { touching = true; handler.removeCallbacks(hide) }
        val handled = super.dispatchTouchEvent(event)
        if(event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) { touching = false; scheduleHide(); if(gestureFeedback.visibility==View.VISIBLE) handler.postDelayed(hideFeedback,1000) }
        return handled
    }
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if(activity.playbackTouchLocked) { showUnlock(); return true }
        val edge=dp(24)
        val allowed=event.x>safeInsets.left+edge && event.x<width-safeInsets.right-edge && event.y>safeInsets.top+edge && event.y<height-safeInsets.bottom-edge &&
            (!controlsVisible() || event.y>header.bottom && event.y<controls.top)
        return gestures.touch(event,width,height,allowed)
    }
    override fun performClick(): Boolean { super.performClick();return true }
    private val update = object: Runnable { override fun run() {
        if(!isAttachedToWindow) return
        updateLoadingIndicator()
        refreshIntroSkip()
        gestures.refreshPlayback()
        if(lastPaused != player.state.paused) { lastPaused = player.state.paused; if(!activity.starting) showControls() }
        val duration = player.dispatch("getDuration",JSONArray()) as Long
        val position = player.state.positionMs
        if(!dragging) { seek.max = (duration/1000).toInt().coerceAtLeast(1); seek.progress = (position/1000).toInt() }
        if(!dragging) time.text = "${format(position)} / ${format(duration)}   ${player.state.speed}×"
        pause.text = if(player.state.paused) "播放" else "暂停"
        val queue = episodeQueue()
        previous.isEnabled = queue.previousId != null; next.isEnabled = queue.nextId != null; episodes.isEnabled = queue.items.isNotEmpty()
        previous.alpha = if(previous.isEnabled) 1f else .35f; next.alpha = if(next.isEnabled) 1f else .35f; episodes.alpha = if(episodes.isEnabled) 1f else .35f
        handler.postDelayed(this,400)
    } }
    init {
        isClickable = true
        setOnClickListener { if(activity.playbackTouchLocked) showUnlock() else if(controls.visibility == View.VISIBLE) { handler.removeCallbacks(hide); setControlsVisible(false) } else showControls() }
        header = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL; background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,intArrayOf(0xd0101010.toInt(),0x10101010)) }
        header.addView(button("返回") { activity.leavePlayer("player back button") })
        header.addView(title,LinearLayout.LayoutParams(0,LayoutParams.MATCH_PARENT,1f))
        header.addView(smallWindow); header.addView(turn); refreshTurn()
        header.addView(button("防误触") { lockTouch() })
        addView(header,LayoutParams(LayoutParams.MATCH_PARENT,dp(64),Gravity.TOP))
        controls.addView(time); controls.addView(seek,LinearLayout.LayoutParams(-1,dp(48)))
        seek.setOnSeekBarChangeListener(object: SeekBar.OnSeekBarChangeListener {
            override fun onStartTrackingTouch(bar: SeekBar) { gestures.cancelTouch(); dragging = true; handler.removeCallbacks(hide) }
            override fun onStopTrackingTouch(bar: SeekBar) { dragging = false; player.dispatch("seekTo",JSONArray().put(bar.progress*1000L)); scheduleHide() }
            override fun onProgressChanged(bar: SeekBar,progress: Int,fromUser: Boolean) { if(fromUser) time.text = "${format(progress*1000L)} / ${format(bar.max*1000L)}" }
        })
        val transport = LinearLayout(activity).apply { gravity = Gravity.CENTER }
        transport.addView(button("−10 秒") { skip(-10000) })
        transport.addView(pause,LinearLayout.LayoutParams(dp(96),dp(48)).apply { leftMargin = dp(12); rightMargin = dp(12) })
        transport.addView(button("+10 秒") { skip(10000) })
        controls.addView(transport)
        val episodeActions = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL }
        for(action in listOf(previous,episodes,next)) episodeActions.addView(action,LinearLayout.LayoutParams(0,dp(48),1f))
        controls.addView(episodeActions)
        val actions = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL }
        for(action in listOf(button("弹幕") { danmakuMenu() },button("倍速") { speedMenu() },button("更多") { moreMenu() })) actions.addView(action,LinearLayout.LayoutParams(0,dp(48),1f))
        controls.addView(actions); addView(controls,LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT,Gravity.BOTTOM))
        addView(loadingIndicator,LayoutParams(LayoutParams.WRAP_CONTENT,LayoutParams.WRAP_CONTENT,Gravity.CENTER))
        addView(gestureFeedback,LayoutParams(LayoutParams.WRAP_CONTENT,LayoutParams.WRAP_CONTENT,Gravity.CENTER))
        messages.addView(danmakuStatus,LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT))
        messages.addView(notice,LinearLayout.LayoutParams(LayoutParams.WRAP_CONTENT,LayoutParams.WRAP_CONTENT).apply { topMargin=dp(8) })
        addView(messages,LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT,Gravity.TOP).apply { topMargin=dp(76);leftMargin=dp(16);rightMargin=dp(16) })
        messages.addOnLayoutChangeListener { _,_,_,_,bottom,_,_,_,before -> if(bottom != before) post { messagesMoved() } }
        addView(skipIntro,LayoutParams(LayoutParams.WRAP_CONTENT,dp(48),Gravity.BOTTOM or Gravity.END))
        // The controls' height is known after their layout; the button sits above them.
        controls.addOnLayoutChangeListener { _,_,_,_,_,_,_,_,_ -> if(skipIntro.visibility == View.VISIBLE) post { placeSkipIntro() } }
        addView(unlock,LayoutParams(LayoutParams.WRAP_CONTENT,dp(48),Gravity.START or Gravity.CENTER_VERTICAL).apply { leftMargin=dp(8) })
        setControlsVisible(!activity.playbackTouchLocked)
        showUnlock()
        applySafeInsets(safeInsets)
    }
    fun hasNextEpisode() = nextEpisode() != null
    fun nextEpisode() = episodeQueue().nextId
    fun skip(delta: Long) { val duration = player.dispatch("getDuration",JSONArray()) as Long; player.dispatch("seekTo",JSONArray().put((player.state.positionMs+delta).coerceIn(0,duration.coerceAtLeast(0)))) }
    // The player's menus, newest last: the small window would show one that is open.
    private val menus = mutableListOf<AlertDialog>()
    private fun AlertDialog.Builder.open() { if(visibility != View.VISIBLE) return; menus.removeAll { !it.isShowing }; menus += show() }
    fun closeMenus() { menus.forEach { it.dismiss() }; menus.clear() }
    private fun speedMenu() { val values = doubleArrayOf(.5,.75,1.0,1.25,1.5,1.75,2.0,2.5,3.0,4.0); AlertDialog.Builder(activity).setTitle("播放速度").setSingleChoiceItems(values.map { "$it×" }.toTypedArray(),values.indexOfFirst { kotlin.math.abs(it-player.state.speed)<.01 }) { dialog,index -> player.dispatch("setPlaybackRate",JSONArray().put(values[index]*1000)); dialog.dismiss() }.open() }
    private fun moreMenu() {
        AlertDialog.Builder(activity).setTitle("播放选项").setItems(arrayOf("音轨","字幕","字幕偏移","画质","播放器设置","手势教程")) { _,index -> when(index) {
            0 -> tracks("audio"); 1 -> tracks("sub"); 2 -> subtitleOffset()
            3 -> { val rates = longArrayOf(0,4000000,8000000,15000000,25000000,40000000); AlertDialog.Builder(activity).setTitle("播放画质").setItems(arrayOf("自动","4 Mbps","8 Mbps","15 Mbps","25 Mbps","40 Mbps")) { _,choice -> activity.bitrate(rates[choice]) }.open() }
            4 -> activity.showWebSettings()
            5 -> gestures.showTutorial()
        } }.open()
    }
    private fun episodeQueue() = EpisodeQueue.from(player.dispatch("getWebPlaylist",JSONArray()) as JSONArray,player.dispatch("getCurrentWebPlaylistItemId",JSONArray()) as String)
    private fun episodeMenu() {
        val queue = episodeQueue()
        if(queue.items.isEmpty()) { activity.notify("当前播放队列没有可选剧集"); return }
        menuOpen = true; handler.removeCallbacks(hide)
        AlertDialog.Builder(activity).setTitle("选集").setSingleChoiceItems(queue.items.map { it.label }.toTypedArray(),queue.currentIndex) { dialog,index ->
            if(queue.items[index].id != episodeQueue().items.getOrNull(episodeQueue().currentIndex)?.id) activity.selectPlaylistItem(queue.items[index].id)
            dialog.dismiss()
        }.setNegativeButton("取消",null).create().apply { setOnDismissListener { menuOpen=false; scheduleHide() }; menus += this; show() }
    }
    private fun dp(value: Int) = (value*resources.displayMetrics.density).toInt()
    fun applyAccent(value: String?) {
        accent = PlayerAccent.of(value)
        val tint = ColorStateList.valueOf(accent)
        seek.progressTintList = tint; seek.thumbTintList = tint; spinner.indeterminateTintList = tint
        skipOutline.setStroke(dp(1),accent)
        ripples.forEach { it.setColor(ColorStateList.valueOf(PlayerAccent.ripple(accent))) }
    }
    private fun button(label: String,action: () -> Unit) = Button(activity).apply {
        text = label; textSize = 14f; isAllCaps = false; setSingleLine(); setTextColor(0xFFF4F6FA.toInt()); minWidth = dp(64); minimumWidth = dp(64); minHeight = dp(48); minimumHeight = dp(48); setPadding(dp(10),0,dp(10),0)
        val shape = GradientDrawable().apply { cornerRadius = dp(12).toFloat(); setColor(0x18181818) }
        background = RippleDrawable(ColorStateList.valueOf(PlayerAccent.ripple(accent)),shape,null).also { ripples += it }
        setOnClickListener { runCatching(action).onFailure { activity.notify(it.message ?: "操作失败") } }
    }
    fun diagnostics(x: Int,y: Int): JSONObject {
        fun rect(view: View): JSONObject { val r = Rect(); view.getDrawingRect(r); offsetDescendantRectToMyCoords(view,r); r.offset(x,y); return JSONObject().put("left",r.left).put("top",r.top).put("right",r.right).put("bottom",r.bottom).put("width",r.width()).put("height",r.height()) }
        val buttons = JSONArray()
        fun visit(view: View) { if(view is Button && view.isShown) buttons.put(rect(view).put("label",view.text)); if(view is android.view.ViewGroup) for(i in 0 until view.childCount) visit(view.getChildAt(i)) }
        visit(this)
        return JSONObject().put("header",rect(header)).put("bottom",rect(controls)).put("seek",rect(seek)).put("buttons",buttons).put("dragging",dragging).put("time",time.text).put("gesture",if(gestureFeedback.isShown) gestureFeedback.text else "").put("touchLocked",activity.playbackTouchLocked)
            .put("loading",loadingIndicator.isShown || activity.starting).put("opening",player.state.opening).put("speed",player.state.speed).put("temporarySpeed",player.temporarySpeedActive)
            .put("loadingLabel",if(loadingIndicator.isShown) loadingLabel.text.toString() else activity.startWords()).put("notice",if(notice.isShown) notice.text.toString() else "")
            .put("introSkip",if(skipIntro.isShown) rect(skipIntro) else JSONObject.NULL)
    }
    fun setTitle(value: String) { title.text = value }
    private fun tracks(type: String) {
        // The server's own list, when the page gave one: a choice from it counts for the next episode as well.
        // Without its page the player switches the tracks of the file itself.
        val streams = if(activity.webHost.gone) JSONArray() else player.dispatch(if(type == "sub") "getSubtitleStreams" else "getAudioStreams",JSONArray()) as JSONArray
        if(streams.length() > 0) {
            val names = (0 until streams.length()).map { streams.getJSONObject(it).optString("title",if(type == "sub") "字幕" else "音轨") }
            fun number(index: Int) = streams.getJSONObject(index).getInt("index")
            val used = PlaybackContract.usedLine(streams,player.chosenStream(type),type == "sub")
            if(type == "sub") AlertDialog.Builder(activity).setTitle("字幕").setSingleChoiceItems((listOf("关闭字幕")+names).toTypedArray(),used) { dialog,index -> dialog.dismiss(); activity.subtitle(if(index == 0) -1 else number(index-1)) }.open()
            else AlertDialog.Builder(activity).setTitle("音轨").setSingleChoiceItems(names.toTypedArray(),used) { dialog,index -> dialog.dismiss(); activity.audio(number(index),index+1) }.open()
            return
        }
        val raw = player.tracks(); val tracks = (0 until raw.length()).map { raw.getJSONObject(it) }.filter { it.optString("type") == type }
        val labels = tracks.map { "${it.optString("title",if(type == "audio") "音轨" else "字幕")} · ${it.optString("lang","未标注语言")} #${it.optInt("id")}" }.toMutableList()
        if(type == "sub") labels.add(0,"关闭字幕")
        if(labels.isEmpty()) { activity.notify("没有可用音轨"); return }
        val used = tracks.indexOfFirst { it.optBoolean("selected") }
        AlertDialog.Builder(activity).setTitle(if(type == "audio") "音轨" else "字幕").setSingleChoiceItems(labels.toTypedArray(),if(type == "sub") used+1 else used) { dialog,index ->
            dialog.dismiss()
            val id = if(type == "sub" && index == 0) -1 else tracks[index-if(type == "sub") 1 else 0].getInt("id")
            player.dispatch(if(type == "audio") "setAudioStream" else "setSubtitleStream",JSONArray().put(id))
        }.open()
    }
    private fun subtitleOffset() {
        val info = player.dispatch("mpvDiagnostics",JSONArray()) as org.json.JSONObject
        val input = EditText(activity).apply { inputType = android.text.InputType.TYPE_CLASS_NUMBER or android.text.InputType.TYPE_NUMBER_FLAG_DECIMAL or android.text.InputType.TYPE_NUMBER_FLAG_SIGNED; setText(info.optDouble("subtitleDelay").toString()) }
        AlertDialog.Builder(activity).setTitle("字幕偏移（秒，正值延后）").setView(input).setPositiveButton("保存") { _,_ ->
            val seconds = input.text.toString().toDoubleOrNull()
            if(seconds != null && seconds.isFinite() && seconds in -600.0..600.0) player.dispatch("setSubtitleDelay",JSONArray().put(seconds*1000)) else activity.notify("请输入 -600 到 600 秒")
        }.setNeutralButton("重置") { _,_ -> player.dispatch("setSubtitleDelay",JSONArray().put(0)) }.setNegativeButton("取消",null).open()
    }
    // The open danmaku menu's switch and the line under it, kept true while the menu is shown.
    private var describeDanmaku: (() -> Unit)? = null
    fun danmakuChanged() { describeDanmaku?.invoke() }
    private fun danmakuMenu() {
        val builder = AlertDialog.Builder(activity); val context = builder.context
        // The title of the menu is the switch, and under it what there is to show: a video with
        // few comments looks the same as one with danmaku switched off.
        val toggle = Switch(context).apply { text = "弹幕"; setTextAppearance(android.R.style.TextAppearance_DeviceDefault_DialogWindowTitle); minHeight = dp(48); contentDescription = "显示弹幕" }
        val state = TextView(context).apply { setTextAppearance(android.R.style.TextAppearance_DeviceDefault_Small); maxLines = 3; ellipsize = TextUtils.TruncateAt.END }
        val describe = { val enabled = activity.danmakuEnabled(); toggle.isChecked = enabled; state.text = danmakuSummary(enabled,repository.matching,repository.sources,repository.said) }
        describe(); toggle.setOnCheckedChangeListener { _,checked -> if(checked != activity.danmakuEnabled()) activity.setDanmaku(checked); describe() }
        val head = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(24),dp(12),dp(24),dp(8)) }
        for(view in listOf(toggle,state)) head.addView(view,LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT,LayoutParams.WRAP_CONTENT))
        describeDanmaku = describe
        builder.setCustomTitle(head).setOnDismissListener { if(describeDanmaku === describe) describeDanmaku = null }.setItems(arrayOf("搜索弹幕","来源、屏蔽与时间偏移","导入 XML / JSON / ASS","弹幕样式","添加视频网站来源")) { _,index -> when(index) {
            0 -> searchDialog(); 1 -> sourceDialog(); 2 -> activity.chooseDanmakuFile(); 3 -> activity.showWebSettings("danmaku")
            4 -> { val url = EditText(activity).apply { hint = "HTTP(S) 视频页面网址"; inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_URI }; AlertDialog.Builder(activity).setTitle("添加弹幕来源").setView(url).setPositiveButton("加载") { _,_ -> network { repository.loadUrl(url.text.toString().trim()) } }.setNegativeButton("取消",null).open() }
        } }.open()
    }
    private fun searchDialog() {
        val token = repository.currentToken()
        val input = EditText(activity).apply { hint = "作品名称"; setSingleLine() }
        AlertDialog.Builder(activity).setTitle("搜索弹幕").setView(input).setPositiveButton("搜索") { _,_ -> network {
            val result = repository.search(input.text.toString())
            activity.runOnUiThread { if(!repository.isCurrent(token)) return@runOnUiThread; selectArray("选择作品",result,"animeTitle") chooseAnime@ { index ->
                if(!repository.isCurrent(token)) return@chooseAnime
                val anime = result.getJSONObject(index); val id = anime.get("bangumiId").toString()
                network fetchEpisodes@ { if(!repository.isCurrent(token)) return@fetchEpisodes; val episodes = repository.episodes(id); activity.runOnUiThread episodeUi@ { if(!repository.isCurrent(token)) return@episodeUi; selectArray("选择集数",episodes,"episodeTitle") chooseEpisode@ { episode ->
                    if(!repository.isCurrent(token)) return@chooseEpisode
                    val selected = episodes.getJSONObject(episode)
                    network { repository.selectEpisode(id,selected.get("episodeId").toString(),selected.optString("episodeTitle"),token) }
                } } }
            } }
        } }.setNegativeButton("取消",null).open()
    }
    private fun selectArray(title: String,array: JSONArray,key: String,selected: (Int) -> Unit) {
        if(array.length() == 0) { activity.notify("没有搜索结果"); return }
        if(activity.isFinishing) return
        AlertDialog.Builder(activity).setTitle(title).setItems((0 until array.length()).map { array.getJSONObject(it).optString(key,"未命名") }.toTypedArray()) { _,index -> selected(index) }.open()
    }
    private fun sourceDialog() {
        val sources = repository.sources
        if(sources.isEmpty()) { activity.notify("尚未加载弹幕，请先搜索或导入"); return }
        // The list belongs to this item's danmaku. A dialog still open when the episode ends acts on
        // sources that are gone: it says so instead (sourceSetting throws for an unknown source).
        val token = repository.currentToken()
        fun change(id: String,enabled: Boolean,delay: Double) {
            if(!repository.isCurrent(token) || runCatching { repository.sourceSetting(id,enabled,delay) }.isFailure)
                activity.notify("弹幕已随播放内容更新，请重新打开弹幕来源")
        }
        AlertDialog.Builder(activity).setTitle("弹幕来源").setItems(sources.map { "${if(it.enabled) "显示" else "屏蔽"} · ${it.title} · 偏移 ${it.delay}s" }.toTypedArray()) { _,index ->
            if(!repository.isCurrent(token)) { activity.notify("弹幕已随播放内容更新，请重新打开弹幕来源"); return@setItems }
            val source = sources[index]; val input = EditText(activity).apply { inputType = android.text.InputType.TYPE_CLASS_NUMBER or android.text.InputType.TYPE_NUMBER_FLAG_DECIMAL or android.text.InputType.TYPE_NUMBER_FLAG_SIGNED; setText(source.delay.toString()) }
            AlertDialog.Builder(activity).setTitle("时间偏移（秒）").setView(input).setPositiveButton("保存") { _,_ ->
                val delay = input.text.toString().toDoubleOrNull()?.takeIf { it.isFinite() && it in -3600.0..3600.0 }
                if(delay == null) activity.notify("请输入 -3600 到 3600 秒") else change(source.id,source.enabled,delay)
            }.setNeutralButton(if(source.enabled) "屏蔽此源" else "显示此源") { _,_ -> change(source.id,!source.enabled,source.delay) }.setNegativeButton("取消",null).open()
        }.open()
    }
    private fun network(action: () -> Unit) { thread { runCatching(action).onFailure { danmakuProblem(it,"弹幕服务暂不可用","连不上弹幕服务，请检查网络后再试")?.let { text -> activity.runOnUiThread { activity.notify(text) } } } } }
    override fun onAttachedToWindow() { super.onAttachedToWindow(); handler.post(update) }
    override fun onWindowFocusChanged(hasWindowFocus: Boolean) { super.onWindowFocusChanged(hasWindowFocus); menuOpen = !hasWindowFocus; if(hasWindowFocus && visibility == View.VISIBLE) { if(!activity.starting) showControls() } else { cancelGesture(); handler.removeCallbacks(hide) } }
    override fun onDetachedFromWindow() { handler.removeCallbacks(update); handler.removeCallbacks(hide);handler.removeCallbacks(hideFeedback);handler.removeCallbacks(hideDanmakuStatus);handler.removeCallbacks(hideNotice);handler.removeCallbacks(hideUnlock);gestures.suspend(); super.onDetachedFromWindow() }
    private fun format(ms: Long): String { val seconds = ms/1000; return "%d:%02d".format(seconds/60,seconds%60) }
}
