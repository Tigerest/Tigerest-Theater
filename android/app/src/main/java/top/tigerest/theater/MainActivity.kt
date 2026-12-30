package top.tigerest.theater

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.PictureInPictureUiState
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.database.ContentObserver
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.Icon
import android.hardware.display.DisplayManager
import android.net.Uri
import android.os.Bundle
import android.os.Process
import android.provider.Settings
import android.util.Rational
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.ValueCallback
import android.widget.*
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import kotlin.concurrent.thread

class MainActivity: ComponentActivity(),DisplayManager.DisplayListener {
    private val model: ClientModel by viewModels()
    val danmaku get() = model.danmaku
    val updates get() = model.updates
    private var updateListener: ((JSONObject) -> Unit)? = null
    lateinit var webHost: WebHost; private set
    lateinit var quickPages: QuickPages; private set
    private lateinit var bridge: BridgeDispatcher
    private lateinit var root: FrameLayout
    private lateinit var video: FrameLayout
    private lateinit var surface: MpvSurface
    private lateinit var overlay: DanmakuOverlay
    private lateinit var controls: VideoControls
    private lateinit var subtitles: SubtitleOverlay
    private lateinit var range: TextView
    private lateinit var progress: ProgressBar
    private lateinit var curtain: StartCurtain
    private lateinit var sign: StartSign
    private lateinit var card: PageCard
    private var pageLoading = false
    private var awaited: String? = null
    private var webFileCallback: ValueCallback<Array<Uri>>? = null
    private var serverAddressDialog: android.app.AlertDialog? = null
    private var importToken = 0L
    private var hinge = JSONObject()
    private var currentInsets: WindowInsets? = null
    private var currentPane = Pane(0,0,0,0)
    private var safeContent = Pane(0,0,0,0)
    var fullscreen = false; private set
    private var beforePlaybackFullscreen: Boolean? = null
    var playbackTouchLocked: Boolean
        get() = model.playbackTouchLocked
        set(value) { model.playbackTouchLocked = value }
    private val rotationObserver = object: ContentObserver(android.os.Handler(android.os.Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) { syncSystemRotation() }
    }
    private val rotationHandler = android.os.Handler(android.os.Looper.getMainLooper())
    // A theme song can start right after a video: music leaves the screen to the system.
    private val videoPlaying get() = model.player.state.active && model.player.isVideo()
    private val asked = AskedFilm()
    private val startNotes = StartWords()
    /** The player is on the screen, or comes out of the black. Not so while only the black of a film that was asked for lies over the page. */
    private var playerShown = false
    /** It is the page that lies below the black, and not the picture. */
    private var overPage = true
    /** The film whose picture was there last: in another quality it goes on without the black. */
    private var pictured = ""
    private var pageSize = 0 to 0
    private var loadedAt = 0L
    /** Somebody can see the app, if only as a small window. */
    private var onScreen = false
    /** All is dark, or on the way there: a film was asked for and has no picture yet. */
    val starting get() = ::curtain.isInitialized && curtain.waiting
    private val lookAgain = Runnable { startSign() }
    private fun now() = android.os.SystemClock.elapsedRealtime()
    private var turning = false
    private val showSurface = Runnable { turning = false; surface.visibility = View.VISIBLE }
    private val releaseOrientation = Runnable { if(!videoPlaying && !curtain.waiting) { model.orientation.end(); syncSystemRotation() } }
    val smallWindowSupported by lazy { packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE) }
    /** The player is a small window, from the moment the system starts shrinking it. */
    private var small = false
    private data class SmallParams(val aspect: PlaybackContract.Size,val hint: Rect?,val automatic: Boolean,val paused: Boolean)
    private var smallParams: SmallParams? = null
    private val releaseSurface = Runnable { if(!small) surface.frozen = null }
    // The last episode ended, or the next one did not come: the small window closes instead of showing the page.
    private val closeSmallWindow = Runnable { if(small && !videoPlaying) { playerShown = false; overPage = true; curtain.cut(); arrangePlayer(); moveTaskToBack(true) } }
    private val smallWindowActions = object: BroadcastReceiver() { override fun onReceive(context: Context,intent: Intent) {
        if(videoPlaying) when(intent.action) {
            SMALL_BACK -> controls.skip(-10000)
            SMALL_FORWARD -> controls.skip(10000)
            SMALL_PAUSE -> model.player.dispatch(if(model.player.state.paused) "play" else "pause",JSONArray())
        }
    } }
    private val webFile = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val uris = result.data?.let { data -> data.clipData?.let { clip -> Array(clip.itemCount) { clip.getItemAt(it).uri } } ?: data.data?.let { arrayOf(it) } }
        webFileCallback?.onReceiveValue(uris); webFileCallback = null
    }
    private val danmakuFile = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> if(uri != null) {
        val token = importToken
        thread {
        runCatching { contentResolver.openInputStream(uri)!!.use { input -> val bytes = input.readNBytes(16*1024*1024+1); require(bytes.size <= 16*1024*1024) { "弹幕文件过大" }; danmaku.importText(uri.toString(),"本地弹幕",bytes.toString(Charsets.UTF_8),token) } }.onFailure { danmakuProblem(it,"弹幕文件无法读取")?.let { text -> runOnUiThread { notify(text) } } }
    } } }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if(!videoPlaying) model.orientation.end()
        syncSystemRotation()
        contentResolver.registerContentObserver(Settings.System.getUriFor(Settings.System.ACCELEROMETER_ROTATION),false,rotationObserver)
        registerReceiver(smallWindowActions,IntentFilter().apply { addAction(SMALL_BACK); addAction(SMALL_PAUSE); addAction(SMALL_FORWARD) },Context.RECEIVER_NOT_EXPORTED)
        window.setDecorFitsSystemWindows(false)
        window.attributes = window.attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS }
        window.isNavigationBarContrastEnforced = false
        try {
            if(BuildConfig.DEBUG && intent.hasExtra("updateFixture")) updates.debugFixture(intent.getStringExtra("updateFixture")!!)
            root = object: FrameLayout(this) { override fun dispatchKeyEvent(event: KeyEvent) = keyInTheDark(event) || super.dispatchKeyEvent(event) }.apply { setBackgroundColor(Color.BLACK) }; setContentView(root)
            val web = PageView(this); root.addView(web,FrameLayout.LayoutParams(-1,-1))
            quickPages = QuickPages(this, root)
            card = PageCard(this); root.addView(card,FrameLayout.LayoutParams(-2,-2,Gravity.CENTER))
            video = FrameLayout(this).apply { setBackgroundColor(Color.BLACK); visibility = View.GONE }
            surface = MpvSurface(this,model.player); surface.visibility = View.GONE; video.addView(surface,FrameLayout.LayoutParams(-1,-1,Gravity.CENTER))
            overlay = DanmakuOverlay(this,model.settings,model.player,danmaku); video.addView(overlay,FrameLayout.LayoutParams(-1,-1))
            subtitles = SubtitleOverlay(this,model.settings); video.addView(subtitles,FrameLayout.LayoutParams(-1,-1))
            model.player.subtitleText = { text -> subtitles.text = text }
            range = TextView(this).apply {
                setTextColor(Color.WHITE); textSize = 13f; fontFeatureSettings = "tnum"; visibility = View.GONE
                val density = resources.displayMetrics.density; setPadding((14*density).toInt(),(10*density).toInt(),(14*density).toInt(),(10*density).toInt())
                background = GradientDrawable().apply { setColor(Color.argb(158,0,0,0)); cornerRadius = 12*density }
            }
            video.addView(range,FrameLayout.LayoutParams(-2,-2,Gravity.TOP or Gravity.START))
            var videoAspect = 0.0
            // Like the iPad: top left, clear of the top bar, inside the picture when it is letterboxed. Below a message
            // that is there; it stays where it is when the message goes.
            val placeRange = { from: Int ->
                val density = resources.displayMetrics.density; val box = PlaybackContract.fit(video.width,video.height,videoAspect)
                val left = ((video.width - box.width)/2 + 24*density).toInt()
                val top = maxOf(from,maxOf(124*density,(video.height - box.height)/2 + 16*density).toInt(),controls.messagesBottom() + (8*density).toInt())
                val params = range.layoutParams as FrameLayout.LayoutParams
                if(params.leftMargin != left || params.topMargin != top) range.layoutParams = params.apply { leftMargin = left; topMargin = top }
            }
            val hideRange = Runnable { range.animate().alpha(0f).setDuration(400).withEndAction { range.visibility = View.GONE } }
            model.player.dynamicRange = dynamicRange@ { text ->
                if(small) return@dynamicRange
                placeRange(0)
                range.text = text; range.removeCallbacks(hideRange); range.animate().cancel(); range.alpha = 1f; range.visibility = View.VISIBLE
                range.postDelayed(hideRange,4000)
            }
            model.player.displayHdr = { display?.isHdr == true }
            model.player.videoLayout = { aspect,embedded -> surface.aspect = if(embedded) aspect else 0.0; subtitles.aspect = aspect; videoAspect = aspect; updateSmallWindow(); if(range.visibility == View.VISIBLE) placeRange(0) }
            // It is said before the screen has turned.
            video.addOnLayoutChangeListener { _,left,top,right,bottom,wasLeft,wasTop,wasRight,wasBottom ->
                if((right-left != wasRight-wasLeft || bottom-top != wasBottom-wasTop) && range.visibility == View.VISIBLE) range.post { placeRange(0) }
            }
            sign = StartSign(this,signText(14f,Color.WHITE),signText(12f,0xFFA9B1BF.toInt()),signText(13f,0xFFA9B1BF.toInt()),dp(34),dp(12)).apply { colour(accent()) }
            // Above all that belongs to the picture, below the controls: the way back stays at hand.
            curtain = StartCurtain(this,sign).apply { isClickable = true }; video.addView(curtain,FrameLayout.LayoutParams(-1,-1))
            curtain.covered = { if(playerShown) coverPage() }
            curtain.cleared = { arrangePlayer(); updateWindowMetrics(); if(onScreen && playerShown && videoPlaying) controls.filmStarted() }
            controls = VideoControls(this,model.player,danmaku); controls.applyAccent(runCatching { model.settings.string("appearance","accent") }.getOrNull()); video.addView(controls,FrameLayout.LayoutParams(-1,-1))
            controls.messagesMoved = { if(range.visibility == View.VISIBLE) placeRange((range.layoutParams as FrameLayout.LayoutParams).topMargin) }
            root.addView(video,FrameLayout.LayoutParams(-1,-1))
            progress = ProgressBar(this).apply { visibility = View.GONE }; root.addView(progress,FrameLayout.LayoutParams(64,64,Gravity.CENTER))
            bridge = BridgeDispatcher(this,model.settings,model.player); webHost = WebHost(this,web,model.settings,bridge); webHost.applySettings()
            // Also when the server chooser comes first, as on a fresh install.
            if(model.settings.bool("main","nativePages")) quickPages.prepare()
            updateListener = { state -> bridge.emit("system","appUpdateChanged",JSONArray().put(state)) }
            updates.engine.changed = updateListener!!
            setFullscreen(false)
            model.player.signal = { name,args -> bridge.emit("player",name,args) }
            model.player.opened = ::startSign
            model.player.message = { text -> notify(text) }
            model.player.notice = { text,ms -> controls.showNotice(text,ms) }
            model.player.introSkipChanged = { controls.refreshIntroSkip() }
            model.player.pictureShape = { portrait -> model.orientation.picture(portrait); syncSystemRotation() }
            model.player.smallWindowChanged = { updateSmallWindow(); updateScreenAwake() }
            model.player.visible = { shown ->
                rotationHandler.removeCallbacks(closeSmallWindow)
                if(!videoPlaying) { asked.stopped(now()); if(!small && model.player.finished && controls.hasNextEpisode() && !asked.waiting(now())) asked.next(now(),AskedFilm.NEXT_MS) }
                // Between two episodes the screen stays dark.
                val next = !shown && !videoPlaying && !small && asked.waiting(now())
                // A small window stays black until the next episode; the page behind it is no use at that size.
                val waiting = !shown && small && !videoPlaying
                if(waiting) rotationHandler.postDelayed(closeSmallWindow,if(controls.hasNextEpisode() && !model.player.endedEarly) NEXT_IN_SMALL_WINDOW_MS else NEXT_VIDEO_MS)
                playerShown = shown || waiting
                if(shown) showFilm() else { if(!videoPlaying && !small && !next) pageReturns(); startSign() }
                setPlaybackScreenAwake(shown || next); setFullscreen(shown || next); updateSmallWindow()
                if(shown && !starting) controls.showControls()
                if(shown && !controls.teaching || !model.player.state.active) uncoverVideo()
                if(!shown) { controls.playbackHidden(); range.removeCallbacks(hideRange); range.visibility = View.GONE }
                if(!shown && !model.player.state.active) { webHost.applySettings(); danmaku.clear(); beforePlaybackFullscreen = null; controls.unlockTouch() }
            }
            model.player.itemChanged = { item ->
                val episode = if(item.has("IndexNumber")) "S${item.optInt("ParentIndexNumber",1)} E${item.optInt("IndexNumber")}" else ""
                controls.setTitle(listOf(item.optString("SeriesName"),episode,item.optString("Name")).filter { it.isNotBlank() }.joinToString(" · "))
                // Menus opened for the previous item (its subtitles, its danmaku sources) do not apply to this one.
                controls.closeMenus(); danmaku.autoMatch(item)
                controls.playbackStarted()
            }
            model.settings.changed = { section,values -> bridge.emit("settings","sectionValueUpdate",JSONArray().put(section).put(values)); runOnUiThread {
                // The accent only recolours the controls: no player, subtitle or danmaku work for a colour (set or reset).
                if(section == "appearance") { controls.applyAccent(runCatching { model.settings.string("appearance","accent") }.getOrNull()); sign.colour(accent()); return@runOnUiThread }
                model.player.applySettings(); updateSmallWindow(); overlay.rebuild(); subtitles.invalidate(); if(section == "main") webHost.applySettings(); if(section == "mpv") { danmaku.settingsChanged(model.player.state.active); controls.danmakuChanged() } } }
            danmaku.changed = { runOnUiThread { overlay.rebuild(); controls.danmakuChanged(); bridge.emit("danmaku","sourcesChanged",JSONArray().put(danmaku.sourceSnapshot())) } }
            danmaku.status = { text -> runOnUiThread { controls.danmakuChanged(); if(!controls.showDanmakuStatus(text) && model.player.state.active) notify(text); bridge.emit("danmaku","status",JSONArray().put(text)) } }
            root.setOnApplyWindowInsetsListener { _,insets -> currentInsets = insets; updateWindowMetrics(); insets }
            root.addOnLayoutChangeListener { _,_,_,_,_,_,_,_,_ ->
                updateWindowMetrics(); thawSurface(); if(!small) updateSmallWindow()
                // The screen has turned, and the player's views were just told their new size: made any sooner the surface
                // would have the old one, and the output would be built twice.
                if(turning && turned() && root.width > root.height == landscape) { rotationHandler.removeCallbacks(showSurface); rotationHandler.post(showSurface) }
            }
            lifecycleScope.launch { WindowInfoTracker.getOrCreate(this@MainActivity).windowLayoutInfo(this@MainActivity).collect { info ->
                val fold = info.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull { it.isSeparating }
                hinge = if(fold == null) JSONObject() else JSONObject().put("left",fold.bounds.left).put("top",fold.bounds.top).put("right",fold.bounds.right).put("bottom",fold.bounds.bottom)
                updateWindowMetrics()
            } }
            getSystemService(DisplayManager::class.java).registerDisplayListener(this,android.os.Handler(mainLooper))
            onBackPressedDispatcher.addCallback(this,object: OnBackPressedCallback(true) { override fun handleOnBackPressed() {
                // The film was only asked for: the page it was asked from comes back.
                if(starting && !playerShown) { asked.decline(now()); startSign(); releaseOrientationNow(); return }
                if(playerShown && playbackTouchLocked) { controls.showUnlock(); return }
                if(playerShown) leavePlayer("system back")
                else if(videoPlaying) {
                    // Also cancel a pending settings mount or reset before another player visit.
                    web.evaluateJavascript("window.tigerestClosePlayerSettings?.()",null)
                    restorePlayerView()
                }
                else if(webHost.rollbackSelection(false)) return
                else if(!quickPages.back()) webHost.back()
            } })
            val fixture = if (BuildConfig.DEBUG && intent.action != Intent.ACTION_MAIN) intent.getStringExtra("url") else null
            if (!fixture.isNullOrBlank()) {
                model.settings.openFixture(fixture)
                webHost.open(fixture)
            }
            else if(savedInstanceState != null) { webHost.restore(savedInstanceState) }
            else webHost.openSaved()
            if(model.player.state.active && model.player.isVideo()) {
                playerShown = true; if(!model.player.state.opening) pictured = model.player.currentItem().optString("Id")
                showSurface.run(); coverPage(); setPlaybackScreenAwake(true); setFullscreen(true)
                val item = model.player.currentItem()
                val episode = if(item.has("IndexNumber")) "S${item.optInt("ParentIndexNumber",1)} E${item.optInt("IndexNumber")}" else ""
                controls.setTitle(listOf(item.optString("SeriesName"),episode,item.optString("Name")).filter { it.isNotBlank() }.joinToString(" · "))
                controls.showControls()
            }
            // The system recreates the activity inside a small window, too, when the font size changes.
            if(isInPictureInPictureMode) shrink()
        } catch(error: Exception) {
            DiagnosticsLog.app.record("error","Activity initialization failed: ${error.javaClass.simpleName}")
            setContentView(TextView(this).apply { setTextColor(Color.WHITE); setBackgroundColor(Color.rgb(16,16,16)); textSize = 18f; gravity = Gravity.CENTER; text = "客户端初始化失败\n${error.message}" })
            android.util.Log.e("TigerestAndroid","Initialization failed",error)
        }
    }
    // Emby asks "are you still watching" once its page has had no input for hours, and stops a minute later. The
    // native player covers that question and takes every touch and key itself, so the page is told of them.
    // "unknown" is what the web players of Emby and Jellyfin send themselves for any input.
    override fun onUserInteraction() {
        super.onUserInteraction()
        val now = android.os.SystemClock.elapsedRealtime()
        if(!::bridge.isInitialized || !::video.isInitialized || !model.player.state.active || !playerShown || now-pageToldOfInput < 60000) return
        pageToldOfInput = now
        input("unknown")
    }
    private var pageToldOfInput = -60000L
    fun input(action: String) { bridge.emit("input","hostInput",JSONArray().put(JSONArray().put(action))) }
    fun selectPlaylistItem(id: String) { asked.next(now(),AskedFilm.CHOSEN_MS,replaces = true,follows = id == controls.nextEpisode()); startSign(); bridge.emit("input","playlistItemRequested",JSONArray().put(id)) }
    fun bitrate(value: Long) { bridge.emit("player","streamingBitrateRequested",JSONArray().put(value)) }
    /**
     * A sound track of the server's list: its number there, and mpv's for it in the file. The page switches it, so
     * that its server hears of the choice; mpv by itself only when the page has no player to do it with.
     */
    fun audio(index: Int,track: Int) {
        webHost.view.evaluateJavascript("Boolean(window.tigerestSelectTrack?.('Audio',$index))") { taken ->
            if(taken != "true" && videoPlaying && PlaybackContract.hasTrack(model.player.tracks(),"audio",track)) {
                model.player.chooseStream("audio",index); model.player.dispatch("setAudioStream",JSONArray().put(track))
            }
        }
    }
    fun subtitle(index: Int) { bridge.emit("player","subtitleStreamRequested",JSONArray().put(index)) }
    private fun bounds(value: Pane) = JSONObject().put("left",value.left).put("top",value.top).put("right",value.right).put("bottom",value.bottom)
    fun diagnostics(): JSONObject = JSONObject().put("platform","Android").put("version",android.os.Build.VERSION.RELEASE).put("sdk",android.os.Build.VERSION.SDK_INT).put("width",root.width).put("height",root.height).put("density",resources.displayMetrics.density).put("paused",model.player.state.paused).put("active",model.player.state.active).put("videoVisible",playerShown).put("start",JSONObject().put("waiting",starting).put("darkness",curtain.darkness.toDouble()).put("overPage",overPage)).put("controlsVisible",controls.controlsVisible()).put("danmakuFrames",overlay.drawnFrames).put("refreshRate",display?.refreshRate ?: 60f)
        .put("danmakuMotionFrames",overlay.motionFrames).put("danmakuPosition",overlay.renderedPosition)
        .put("windowBrightness",controls.windowBrightness()).put("effectiveBrightness",controls.effectiveBrightness()).put("mediaVolume",controls.mediaVolume())
        .put("nativePagesVisible", quickPages.visible).put("nativePagesDrawn", quickPages.drawn).put("nativePagesPaced", FramePacer.used)
        .put("fullscreen",fullscreen).put("pane",bounds(currentPane)).put("safeContent",bounds(safeContent)).put("videoBounds",bounds(Pane(video.left,video.top,video.right,video.bottom))).put("controls",controls.diagnostics(video.left,video.top))
        .put("smallWindow",JSONObject().put("supported",smallWindowSupported).put("active",small).put("automatic",smallParams?.automatic == true).put("aspect",smallParams?.aspect?.let { "${it.width}:${it.height}" } ?: JSONObject.NULL).put("surface",bounds(Pane(surface.left,surface.top,surface.right,surface.bottom))).put("danmaku",overlay.isShown).put("hint",smallParams?.hint?.let { bounds(Pane(it.left,it.top,it.right,it.bottom)) } ?: JSONObject.NULL))
        .put("requestedOrientation",requestedOrientation).put("displayRotation",display?.rotation ?: 0).put("automaticRotation",Settings.System.getInt(contentResolver,Settings.System.ACCELEROMETER_ROTATION,1) != 0)
    fun loading(active: Boolean) { if(active) { asked.pageLost(); startSign() }; pageLoading = active; if(::progress.isInitialized) progress.visibility = if(active && card.visibility != View.VISIBLE) View.VISIBLE else View.GONE }
    private fun accent() = PlayerAccent.of(runCatching { model.settings.string("appearance","accent") }.getOrNull())
    private val showAwaited = Runnable {
        card.show("正在连接",awaited ?: return@Runnable,accent(),webHost::retry,webHost::chooseServer)
        loading(pageLoading)
    }
    /** [name]: the server whose page is asked for. One that takes longer than a moment is named, with the ways on. Null: it is there, or no longer asked for. */
    fun awaitServer(name: String?) {
        if(name != null) loading(true)
        if(name == awaited) return
        awaited = name
        rotationHandler.removeCallbacks(showAwaited)
        if(name != null) rotationHandler.postDelayed(showAwaited,AWAIT_MS) else { card.hide(); loading(pageLoading) }
    }
    /** What there is to say of the awaited server besides its name. */
    fun awaitedServer(text: String?) { awaited?.let { card.tell(if(text == null) it else "$it\n$text") } }
    /** The page has lost its process. A video goes on without it; then, or at once, there is a new one. */
    fun pageGone() {
        repeatedLoss = lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) && pageLosses.again(android.os.SystemClock.elapsedRealtime())
        loading(false); asked.pageLost(); startSign()
        if(videoPlaying && !playerShown) restorePlayerView()
        renewPage()
    }
    private var repeatedLoss = false
    fun renewPage() {
        if(!webHost.gone || videoPlaying || small || isFinishing || isDestroyed || !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) return
        // Music has nothing left to stop it with. Its end comes back here.
        if(model.player.state.active) { model.player.dispatch("stop",JSONArray(),"page gone"); return }
        // A page that ends as soon as it is there is not opened over and over.
        if(repeatedLoss) { if(card.visibility != View.VISIBLE) card.show("页面意外关闭了","刚才连着发生了两次。可以重试，也可以换一个服务器。",accent(),::recreate,webHost::chooseServer) }
        else recreate()
    }
    fun webError(message: String) { loading(false); notify(message) }
    fun notify(message: String) { if(!isFinishing) Toast.makeText(this,message,Toast.LENGTH_LONG).show() }
    fun openExternal(url: String) { runCatching { startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(url))) }.onFailure { notify("没有可打开链接的浏览器") } }
    fun chooseWebFile(callback: ValueCallback<Array<Uri>>,intent: Intent) { webFileCallback?.onReceiveValue(null); webFileCallback = callback; webFile.launch(intent) }
    fun editServerAddress(initial: String, complete: (String?) -> Unit) {
        serverAddressDialog?.dismiss()
        val editor = EditText(this).apply {
            setSingleLine(true)
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_DONE
            hint = "https://example.org:8920/jellyfin/"
            setText(initial); setSelection(text.length)
        }
        val padding = (20 * resources.displayMetrics.density).toInt()
        val content = FrameLayout(this).apply { setPadding(padding,0,padding,0); addView(editor,FrameLayout.LayoutParams(-1,-2)) }
        var accepted = false
        val dialog = android.app.AlertDialog.Builder(this)
            .setTitle("服务器地址").setView(content)
            .setPositiveButton("使用此地址") { _,_ -> accepted = true }
            .setNegativeButton("取消",null).create()
        dialog.setOnDismissListener {
            if(serverAddressDialog === dialog) serverAddressDialog = null
            complete(if(accepted) editor.text.toString() else null)
        }
        editor.setOnEditorActionListener { _,action,_ ->
            if(action == android.view.inputmethod.EditorInfo.IME_ACTION_DONE) { accepted = true; dialog.dismiss(); true } else false
        }
        serverAddressDialog = dialog
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        dialog.show(); editor.requestFocus()
    }
    fun chooseDanmakuFile() { importToken = danmaku.currentToken(); danmakuFile.launch(arrayOf("text/*","application/json","application/xml","application/octet-stream")) }
    fun danmakuEnabled() = model.settings.bool("mpv","enableDanmaku")
    fun setDanmaku(enabled: Boolean) { model.settings.set("mpv","enableDanmaku",enabled); overlay.rebuild() }
    fun canReloadPage() = !model.player.state.active && !small && !isFinishing && !isDestroyed
    private fun dp(value: Int) = (value*resources.displayMetrics.density).toInt()
    private fun signText(size: Float,colour: Int) = TextView(this).apply { setTextColor(colour); textSize = size; fontFeatureSettings = "tnum"; maxWidth = dp(320) }

    // The start of a film. 播放 is pressed on the page, which then asks the server about the film and loads it. From the
    // press on the page goes dark, the player comes when all is black, and the first picture comes out of it.

    /** What stands on the black, for the diagnostics. */
    fun startWords() = if(starting) sign.words() else ""
    /** The page's word: a film comes, or does not come after all. [follows]: it is the episode after the last one. */
    fun expectPlayback(coming: Boolean,follows: Boolean) {
        if(coming) { if(!videoPlaying) pictured = ""; asked.asked(now(),follows) } else asked.cancelled()
        startSign()
    }
    /** The page loads a film. False when the viewer has gone back meanwhile. */
    fun filmLoads(): Boolean { loadedAt = now(); return asked.loaded(loadedAt) }
    /** Dark for as long as a film is waited for, whatever became of it; called whenever something may have changed, and twice a second in the dark. */
    private fun startSign() {
        if(!::controls.isInitialized) return
        rotationHandler.removeCallbacks(lookAgain)
        val time = now(); val state = model.player.state; val film = videoPlaying; val id = if(film) model.player.currentItem().optString("Id") else ""
        if(film && !state.opening) pictured = id
        if(!film && asked.unanswered(time)) notify(WaitWords.UNANSWERED)
        val coming = asked.waiting(time) && (!film || asked.replaces)
        val opening = film && playerShown && state.opening && (id.isEmpty() || id != pictured)
        val wait = coming || opening || small && playerShown && !film
        if(!onScreen) curtain.cut()
        else if(wait) {
            val note = startNotes.note(time,if(coming || !film) StartWords.Step.SERVER else if(model.player.fileOpen) StartWords.Step.PICTURE else StartWords.Step.FILE,model.player::dry)
            if(!curtain.waiting) { pageSize = root.width to root.height; controls.darken(); if(!small) windowBars(false) }
            curtain.dark(if(opening && !coming) model.player.loadSpeed() else null,if(small) null else note,asked.follows)
            rotationHandler.postDelayed(lookAgain,LOOK_MS)
        }
        // The film is loaded this moment, and the player is about to be shown.
        else if(film && !playerShown && curtain.waiting && time-loadedAt < LOOK_MS) rotationHandler.postDelayed(lookAgain,LOOK_MS)
        else if(film && !playerShown) curtain.cut()
        else if(film) { startNotes.note(time,null); curtain.picture() }
        else { startNotes.note(time,null); if(curtain.waiting && !playerShown) pageReturns(); curtain.over() }
        arrangePlayer()
    }
    /** What of the player is to be seen, and whether the page below it is. */
    private fun arrangePlayer() {
        val picture = playerShown || curtain.on && !overPage
        video.setBackgroundColor(if(overPage) Color.TRANSPARENT else Color.BLACK); surface.open = !overPage
        video.visibility = if(playerShown || curtain.on) View.VISIBLE else View.GONE
        if(!picture) surface.visibility = View.GONE
        subtitles.visibility = if(picture) View.VISIBLE else View.GONE; overlay.visibility = if(picture && !small) View.VISIBLE else View.GONE
        controls.visibility = if(playerShown && !small) View.VISIBLE else View.GONE
        quickPages.playback(!overPage && (picture || videoPlaying))
    }
    /** A film is loaded. Its surface is made at once, for the load waits for it; a screen that has to turn does so in the dark. */
    private fun showFilm() {
        rotationHandler.removeCallbacks(releaseOrientation); model.orientation.begin()
        startSign()
        if(!overPage || !curtain.waiting || curtain.full) coverPage()
        else if(isInMultiWindowMode || turned()) showSurface.run()
        else curtain.hurry(TURN_DARK_MS)
    }
    /** The page is not to be seen any more. */
    private fun coverPage() {
        overPage = false
        syncSystemRotation(); awaitTurn(); arrangePlayer(); if(root.width > 0) updateWindowMetrics()
    }
    /** No film is there, and none is waited for. */
    private fun pageReturns() { overPage = true; setPlaybackScreenAwake(false); setFullscreen(false); releaseOrientationSoon() }
    private fun restorePlayerView() {
        playerShown = true; startSign(); coverPage()
        setPlaybackScreenAwake(true)
        setFullscreen(true)
        controls.showControls()
        uncoverVideo()
    }
    private class Cover(val generation: Long,val pauseIntent: Long,val resume: Boolean)
    private var cover: Cover? = null
    /**
     * The settings or the gesture guide lie over the video: it stands still meanwhile. A room is told that this viewer
     * is away, as in the background; its video goes on for the others.
     */
    fun coverVideo() {
        if(cover != null || !videoPlaying) return
        val playing = !model.player.isPaused()
        webHost.view.evaluateJavascript("window.TigerestWatch?.covered?.(true)",null)
        model.player.background()
        cover = Cover(model.player.state.generation,model.player.pauseIntent,playing)
    }
    fun uncoverVideo(resume: Boolean = true) {
        val was = cover ?: return
        cover = null
        webHost.view.evaluateJavascript("Boolean(window.TigerestWatch?.covered?.(false))") { room ->
            // A room starts its player itself, at the place the others have reached.
            if(room != "true" && resume && was.resume && videoPlaying && model.player.state.generation == was.generation && model.player.pauseIntent == was.pauseIntent &&
                lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) model.player.dispatch("play",JSONArray())
        }
    }
    fun showWebSettings(section: String = "video") {
        if(webHost.gone) { notify("页面意外关闭了，播完后会重新打开，现在打不开设置"); return }
        coverVideo()
        playerShown = false; curtain.cut(); arrangePlayer()
        controls.playbackHidden()
        setFullscreen(false)
        // The web session handles Done, asynchronous mount failures and refreshes.
        // If the page isn't ready to accept a session, keep playback accessible.
        webHost.view.evaluateJavascript("Boolean(window.tigerestOpenPlayerSettings?.(${JSONObject.quote(section)}))") { accepted ->
            if(accepted != "true" && videoPlaying && !playerShown) restorePlayerView()
        }
    }
    private var playerOnScreen = false
    private var awake = ScreenAwake.OFF
    fun setPlaybackScreenAwake(active: Boolean) { playerOnScreen = active; updateScreenAwake() }
    private fun updateScreenAwake() {
        if(isDestroyed) return
        val next = ScreenAwake.of(playerOnScreen,small,videoPlaying && !model.player.state.paused)
        if(next == awake) return
        awake = next; rotationHandler.removeCallbacks(letScreenSleep)
        if(next == ScreenAwake.PAUSED) rotationHandler.postDelayed(letScreenSleep,ScreenAwake.PAUSED_MS)
        if(next == ScreenAwake.OFF) window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
    private val letScreenSleep = object: Runnable { override fun run() {
        webHost.view.evaluateJavascript("Boolean(window.TigerestWatch?.waiting?.())") { waiting ->
            if(isDestroyed || awake != ScreenAwake.PAUSED) return@evaluateJavascript
            rotationHandler.removeCallbacks(this)
            if(waiting == "true") rotationHandler.postDelayed(this,ScreenAwake.PAUSED_MS) else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    } }
    fun requestFullscreen() { if(!asked.givenUp(now())) setFullscreen(true) }
    fun beginPlaybackSession() { asked.sessionBegins(); if(asked.givenUp(now())) return; if(beforePlaybackFullscreen == null) beforePlaybackFullscreen = false; setPlaybackScreenAwake(true); setFullscreen(true) }
    fun pageEndsSession() { asked.sessionEnds(); endPlaybackSession() }
    private fun endPlaybackSession() { beforePlaybackFullscreen?.let { if(!starting) setFullscreen(it) }; beforePlaybackFullscreen = null; setPlaybackScreenAwake(starting); if(::controls.isInitialized) controls.unlockTouch() }
    /** The viewer leaves the player: the screen turns back at once. */
    fun leavePlayer(source: String) {
        asked.decline(now()); pictured = ""
        model.player.dispatch("stop",JSONArray(),source); endPlaybackSession()
        releaseOrientationNow()
    }
    private fun releaseOrientationNow() { rotationHandler.removeCallbacks(releaseOrientation); if(!videoPlaying) { model.orientation.end(); syncSystemRotation() } }
    // Between two episodes the page stops one and then asks the server for the next: the screen waits for it instead of turning twice.
    private fun releaseOrientationSoon() { rotationHandler.removeCallbacks(releaseOrientation); rotationHandler.postDelayed(releaseOrientation,NEXT_VIDEO_MS) }
    // The surface, and with it the load (VideoSurfaceGate), waits until the screen has turned: a surface that changes its size
    // right after the start would rebuild the output and the decoder.
    private fun awaitTurn() {
        rotationHandler.removeCallbacks(showSurface)
        if(surface.visibility == View.VISIBLE || isInMultiWindowMode || turned()) { showSurface.run(); return }
        turning = true; rotationHandler.postDelayed(showSurface,TURN_MS)
    }
    private fun turned() = model.orientation.requested(resources.configuration.smallestScreenWidthDp)?.let { (it == ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE) == landscape } ?: true
    val landscape get() = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    /** The player's 横屏／竖屏 button. Split screen and floating windows do not turn. */
    fun turnPlayback() { model.orientation.turn(!landscape); syncSystemRotation() }
    /** The player's 小窗 button. */
    fun enterSmallWindow() {
        updateSmallWindow()
        if(!enterPictureInPictureMode(smallWindowParams(smallParams ?: return))) notify("系统没有允许小窗播放，请在系统设置的应用信息里打开画中画")
    }
    // What the system needs to know beforehand: it shrinks the app by itself when the viewer leaves during a video.
    private fun updateSmallWindow() {
        if(!smallWindowSupported || isDestroyed) return
        val playing = videoPlaying && !model.player.state.paused
        // On HDR output the surface itself has the picture's shape (MpvSurface.aspect) and is never rebuilt: it just follows the window.
        val hdr = surface.aspect > 0
        val picture = if(!videoPlaying) null else if(hdr) PlaybackContract.Size((surface.aspect*1000).toInt(),1000) else model.player.picture()
        if(small) {
            surface.frozen = if(hdr) null else surface.frozen?.let { if(picture == null) it else it.copy(picture = picture) }
        }
        // The picture on the full screen: the system shrinks exactly this, and grows back into it.
        val hint = if(small) smallParams?.hint else if(picture == null || !playerShown) null else {
            val width = if(hdr) surface.width else picture.width; val height = if(hdr) surface.height else picture.height
            val left = video.left+surface.left+(surface.width-width)/2; val top = video.top+surface.top+(surface.height-height)/2
            Rect(left,top,left+width,top+height)
        }
        // Until the next episode has a picture the window keeps its shape.
        val shape = picture?.let(SmallWindow::aspect) ?: smallParams?.aspect ?: PlaybackContract.Size(16,9)
        val next = SmallParams(shape,hint,playing && playerShown && model.settings.bool("video","autoPictureInPicture"),!playing)
        if(next != smallParams) { smallParams = next; setPictureInPictureParams(smallWindowParams(next)) }
    }
    private fun smallWindowParams(value: SmallParams): PictureInPictureParams {
        fun action(name: String,icon: Int,title: String) = RemoteAction(Icon.createWithResource(this,icon),title,title,PendingIntent.getBroadcast(this,0,Intent(name).setPackage(packageName),PendingIntent.FLAG_IMMUTABLE))
        return PictureInPictureParams.Builder().setAspectRatio(Rational(value.aspect.width,value.aspect.height)).setSourceRectHint(value.hint).setAutoEnterEnabled(value.automatic)
            .setActions(listOf(action(SMALL_BACK,R.drawable.small_back,"后退 10 秒"),if(value.paused) action(SMALL_PAUSE,R.drawable.small_play,"播放") else action(SMALL_PAUSE,R.drawable.small_pause,"暂停"),action(SMALL_FORWARD,R.drawable.small_forward,"快进 10 秒"))).build()
    }
    private fun shrink() {
        if(small) return
        updateSmallWindow(); small = true
        DiagnosticsLog.app.record("info","Small window")
        rotationHandler.removeCallbacks(releaseSurface)
        val size = PlaybackContract.Size(surface.holder.surfaceFrame.width(),surface.holder.surfaceFrame.height())
        if(size.width > 0 && surface.aspect <= 0) surface.frozen = SmallWindow.Frozen(size,model.player.picture() ?: size)
        controls.cancelGesture(); controls.playbackHidden(); controls.closeMenus(); range.visibility = View.GONE; startSign()
        updateScreenAwake()
        updateWindowMetrics()
    }
    private fun grow() {
        if(!small) return
        small = false
        DiagnosticsLog.app.record("info","Small window ended")
        rotationHandler.removeCallbacks(closeSmallWindow)
        if(!videoPlaying) { playerShown = false; if(!asked.waiting(now())) pageReturns(); webHost.applySettings() }
        startSign()
        setPlaybackScreenAwake(videoPlaying || starting); if(videoPlaying && !starting) controls.showControls()
        // thawSurface() comes first unless the player returns in another size.
        rotationHandler.postDelayed(releaseSurface,TURN_MS); windowChanged()
    }
    // Back on the full screen the window is still small for a moment, and a surface that follows it rebuilds the output twice.
    // It is released once the player has the size the surface kept: nothing changes for mpv then.
    private fun thawSurface() {
        val size = surface.frozen?.surface ?: return
        if(!small && video.width == size.width && video.height == size.height) { rotationHandler.removeCallbacks(releaseSurface); rotationHandler.post(releaseSurface) }
    }
    override fun onPictureInPictureUiStateChanged(state: PictureInPictureUiState) {
        super.onPictureInPictureUiStateChanged(state)
        if(state.isTransitioningToPip) shrink() else if(!isInPictureInPictureMode) grow()
    }
    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean,newConfig: Configuration) { super.onPictureInPictureModeChanged(isInPictureInPictureMode,newConfig); if(isInPictureInPictureMode) shrink() else grow() }
    private fun syncSystemRotation() {
        // A small window's own shape and size say nothing about the screen.
        if(small || isInPictureInPictureMode) return
        val automatic = Settings.System.getInt(contentResolver,Settings.System.ACCELEROMETER_ROTATION,1) != 0
        val rotation = display?.rotation ?: 0
        val reverse = rotation >= 2
        val playback = model.orientation.requested(resources.configuration.smallestScreenWidthDp)
        val direction = if(playback != null) null else if(landscape) {
            if(reverse) ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        } else if(reverse) ActivityInfo.SCREEN_ORIENTATION_REVERSE_PORTRAIT else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        val system = model.rotation.update(automatic,direction)
        val requested = playback ?: system
        if(requestedOrientation != requested) requestedOrientation = requested
    }
    fun setFullscreen(enabled: Boolean) {
        fullscreen = enabled
        // The default rotation animation shows an SDR screenshot, which drops the panel out of HDR for a moment.
        window.attributes = window.attributes.apply { rotationAnimation = if(enabled) WindowManager.LayoutParams.ROTATION_ANIMATION_SEAMLESS else WindowManager.LayoutParams.ROTATION_ANIMATION_ROTATE }
        windowBars(!enabled)
        if(::bridge.isInitialized) bridge.emit("window","fullScreenSwitched",JSONArray().put(enabled))
    }
    private fun windowBars(shown: Boolean) { window.insetsController?.let { controller -> controller.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE; if(shown) controller.show(WindowInsets.Type.systemBars()) else controller.hide(WindowInsets.Type.systemBars()) } }
    fun updateWindowMetrics() {
        if(!::webHost.isInitialized) return
        // The system's bars go with the page: it keeps its places while it can be seen, and has them again when no film comes.
        if(overPage && starting && pageSize == root.width to root.height) return
        model.player.subtitleLayout(root.height > root.width,small); subtitles.scale = if(small) SmallWindow.SUBTITLE_SCALE else 1.0
        // The page keeps its size behind a small window: it would lay itself out again for nothing.
        if(small) { val old = video.layoutParams as FrameLayout.LayoutParams; if(old.width != -1 || old.height != -1 || old.leftMargin != 0 || old.topMargin != 0) video.layoutParams = FrameLayout.LayoutParams(-1,-1); return }
        val width = root.width
        val height = root.height
        val fold = if(hinge.has("left")) Pane(hinge.getInt("left"),hinge.getInt("top"),hinge.getInt("right"),hinge.getInt("bottom")) else null
        val pane = WindowLayout.pane(width,height,fold)
        currentPane = pane
        val insets = currentInsets ?: root.rootWindowInsets
        val safe = insets?.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()) ?: android.graphics.Insets.NONE
        val caption = insets?.getInsets(WindowInsets.Type.captionBar()) ?: android.graphics.Insets.NONE
        val ime = insets?.getInsets(WindowInsets.Type.ime()) ?: android.graphics.Insets.NONE
        safeContent = WindowLayout.safeContent(pane,width,height,EdgeInsets(safe.left,safe.top,safe.right,safe.bottom))
        // Surfaces fill the pane. Only interactive content avoids cutouts; IME/caption are real occlusion.
        for(child in listOf(webHost.view,video)) {
            val available = WindowLayout.safeContent(pane,width,height,EdgeInsets(caption.left,caption.top,caption.right,maxOf(caption.bottom,if(child === webHost.view) ime.bottom else 0)))
            val old = child.layoutParams as FrameLayout.LayoutParams
            val w = available.right-available.left; val h = available.bottom-available.top
            if(old.width != w || old.height != h || old.leftMargin != available.left || old.topMargin != available.top) child.layoutParams = FrameLayout.LayoutParams(w,h).apply { leftMargin = available.left; topMargin = available.top }
        }
        val videoPane = WindowLayout.safeContent(pane,width,height,EdgeInsets(caption.left,caption.top,caption.right,caption.bottom))
        controls.applySafeInsets(EdgeInsets((safeContent.left-videoPane.left).coerceAtLeast(0),(safeContent.top-videoPane.top).coerceAtLeast(0),(videoPane.right-safeContent.right).coerceAtLeast(0),(videoPane.bottom-safeContent.bottom).coerceAtLeast(0)))
        val density = resources.displayMetrics.density
        val metrics = windowManager.currentWindowMetrics
        val webPane = WindowLayout.safeContent(pane,width,height,EdgeInsets(caption.left,caption.top,caption.right,maxOf(caption.bottom,ime.bottom)))
        quickPages.resize(webPane, safeContent)
        val webSafe = JSONObject().put("left",(safeContent.left-webPane.left).coerceAtLeast(0)/density).put("top",(safeContent.top-webPane.top).coerceAtLeast(0)/density).put("right",(webPane.right-safeContent.right).coerceAtLeast(0)/density).put("bottom",(webPane.bottom-safeContent.bottom).coerceAtLeast(0)/density)
        val value = JSONObject().put("width",(webPane.right-webPane.left)/density).put("height",(webPane.bottom-webPane.top)/density).put("safeInsets",webSafe).put("density",density).put("displayId",display?.displayId ?: 0).put("refreshRate",display?.refreshRate ?: 60f).put("hinge",hinge).put("boundsWidth",metrics.bounds.width()).put("boundsHeight",metrics.bounds.height())
        val js = "window.tigerestWindowMetrics=$value;if(document.documentElement)document.documentElement.dataset.tigerestWindow=window.innerWidth<600?'compact':window.innerWidth<840?'medium':'expanded';window.dispatchEvent(new CustomEvent('tigerest-window-changed',{detail:window.tigerestWindowMetrics}));"
        webHost.view.evaluateJavascript(js,null)
    }
    override fun onConfigurationChanged(newConfig: Configuration) { super.onConfigurationChanged(newConfig); if(small) updateWindowMetrics() else windowChanged() }
    private fun windowChanged() {
        syncSystemRotation()
        root.requestApplyInsets(); updateWindowMetrics(); if(::overlay.isInitialized) overlay.rebuild(); if(::controls.isInitialized) controls.refreshMetrics()
    }
    override fun onDisplayAdded(displayId: Int) { updateWindowMetrics() }
    override fun onDisplayRemoved(displayId: Int) { updateWindowMetrics() }
    override fun onDisplayChanged(displayId: Int) { syncSystemRotation(); updateWindowMetrics() }
    override fun onResume() { super.onResume(); syncSystemRotation(); DiagnosticsLog.app.record("info","Activity resumed"); updates.resumed(this); if(::webHost.isInitialized) renewPage() }
    override fun onPause() { DiagnosticsLog.app.record("info","Activity paused"); if(::controls.isInitialized) controls.cancelGesture(); updates.paused(this); super.onPause() }
    // The page still has the focus while it goes dark: no key is meant for it any more.
    private fun keyInTheDark(event: KeyEvent): Boolean {
        if(!starting || playerShown || event.isSystem && event.keyCode != KeyEvent.KEYCODE_MENU) return false
        if(event.keyCode == KeyEvent.KEYCODE_ESCAPE && event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) onBackPressedDispatcher.onBackPressed()
        return true
    }
    override fun onStart() { super.onStart(); onScreen = true; startSign() }
    override fun onStop() { super.onStop(); onScreen = false; startSign(); DiagnosticsLog.app.record("info","Activity stopped"); if(::webHost.isInitialized) { controls.playbackHidden();if(!isChangingConfigurations) model.player.background() } }
    override fun onSaveInstanceState(outState: Bundle) { if(::webHost.isInitialized) webHost.save(outState); super.onSaveInstanceState(outState) }
    override fun onDestroy() { rotationHandler.removeCallbacksAndMessages(null); serverAddressDialog?.dismiss(); contentResolver.unregisterContentObserver(rotationObserver); unregisterReceiver(smallWindowActions); if(updates.engine.changed === updateListener) updates.engine.changed = {}; updates.paused(this); getSystemService(DisplayManager::class.java).unregisterDisplayListener(this); webFileCallback?.onReceiveValue(null); if(::quickPages.isInitialized) quickPages.close(); if(::bridge.isInitialized) bridge.close(); if(::webHost.isInitialized) webHost.close(); super.onDestroy()
        // Qt cannot end and start again in one process. The end it has just asked for runs at the next start and
        // waits there for a loop that never returns, on the UI thread. A recreated activity keeps Qt as it is; in
        // every other case (the menu's exit, a destroy by the system) the process ends with the activity.
        if(!isChangingConfigurations && ::quickPages.isInitialized && quickPages.started) { CookieManager.getInstance().flush(); Process.killProcess(Process.myPid()) }
    }
    private companion object {
        const val NEXT_VIDEO_MS = 3000L; const val TURN_MS = 1000L; const val AWAIT_MS = 1000L
        /** How long the page has to go dark when the screen is about to turn. */
        const val TURN_DARK_MS = 100L; const val LOOK_MS = 500L
        val pageLosses = PageLosses()
        /** How long a small window waits for the next episode of the queue: a slow server can take its time. */
        const val NEXT_IN_SMALL_WINDOW_MS = 15000L
        const val SMALL_BACK = "top.tigerest.theater.SMALL_BACK"; const val SMALL_PAUSE = "top.tigerest.theater.SMALL_PAUSE"; const val SMALL_FORWARD = "top.tigerest.theater.SMALL_FORWARD"
    }
}
