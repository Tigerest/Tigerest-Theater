package top.tigerest.theater

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.os.Bundle
import android.os.SystemClock
import android.view.ViewGroup
import android.webkit.ConsoleMessage
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.lifecycleScope
import androidx.webkit.ScriptHandler
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import kotlin.concurrent.thread

/** Who asks a page that is gone is told so at once, instead of waiting for an answer that never comes. */
class PageView(context: Context): WebView(context) {
    var gone = false
    override fun evaluateJavascript(script: String,callback: ValueCallback<String>?) { if(gone) callback?.onReceiveValue("null") else super.evaluateJavascript(script,callback) }
}

@SuppressLint("SetJavaScriptEnabled")
class WebHost(private val activity: MainActivity, val view: PageView, private val settings: SettingsStore, private val bridge: BridgeDispatcher) {
    companion object { const val ASSET_ORIGIN = "https://appassets.androidplatform.net"; const val ONBOARDING = "$ASSET_ORIGIN/assets/shared/find-webclient.html"; private const val CHOOSE = "choose" }
    private val loader = WebViewAssetLoader.Builder().addPathHandler("/assets/",WebViewAssetLoader.AssetsPathHandler(activity)).build()
    private var script: ScriptHandler? = null
    private var configured = ""
    private var quickEnabled = false
    private val quick get() = activity.quickPages
    private data class Selection(val target: String, val previousAddress: String, val previousMode: String, val history: String, var started: Boolean = false, var mainUrl: String = target)
    private var selection: Selection? = null
    /** For the chooser: true when the server just chosen did not open, a text when it is the one in use, [CHOOSE] when the viewer gave it up, or a word of [ServerPage]. */
    private var problem: Any = false
    private var returning = false
    private var returnOrigin = ASSET_ORIGIN
    private var recovering = false
    /** A server's page is asked for and not there yet. Each time has its number: what is heard late about one is not said of the next. */
    private var awaiting = false
    private var turn = 0
    /** The page's process has ended and took the view with it. What to open in its place. */
    private var lost: Bundle? = null
    val gone get() = lost != null
    init {
        require(WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) && WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) { "请更新 Android System WebView 后重试" }
        WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG)
        view.setBackgroundColor(android.graphics.Color.TRANSPARENT) // the native page shows under its windows
        with(view.settings) { javaScriptEnabled = true; domStorageEnabled = true; mediaPlaybackRequiresUserGesture = false; allowFileAccess = false; allowContentAccess = true; mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE; setSupportMultipleWindows(false); userAgentString = WindowLayout.webUserAgent(userAgentString,BuildConfig.VERSION_NAME) }
        view.webViewClient = object: WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                // Also the way back from the chooser and a reload, which no call of ours starts.
                if(request.isForMainFrame) { val url = request.url.toString(); if(!url.startsWith(ASSET_ORIGIN)) activity.runOnUiThread { if(!awaiting && !recovering && ServerAddress.isStartPage(url,settings.string("main","userWebClient"))) await(url) } }
                return loader.shouldInterceptRequest(request.url)
            }
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if(!request.isForMainFrame) return false
                val address = request.url.toString()
                val origin = runCatching { ServerAddress.origin(address.substringBefore('?').substringBefore('#')) }.getOrNull() ?: return true
                val saved = settings.string("main","userWebClient")
                val allowed = origin == ASSET_ORIGIN || (saved.isNotBlank() && runCatching { ServerAddress.origin(saved) }.getOrNull() == origin)
                if(allowed) {
                    selection?.let { if(origin != ASSET_ORIGIN) it.mainUrl = address }
                    // A document-start script registered during this callback misses the already
                    // starting navigation. Restart it after registration when switching servers.
                    // The asset origin is already in the allowlist. Keep the
                    // current server registered so history Back/Cancel injects
                    // its bridge even when WebView skips this callback.
                    if(origin != ASSET_ORIGIN && configured != origin) { configure(origin); view.post { view.loadUrl(address) }; return true }
                    return false
                }
                // Its own page is somewhere else: a login in front of it, or an address that has changed.
                if(awaiting && request.isRedirect) { if(!recover(saved,"服务器把网页转到了别处，请重试，或者编辑它的地址。")) rollbackSelection(); return true }
                if(request.url.scheme in listOf("http","https")) activity.openExternal(address)
                return true
            }
            override fun onPageStarted(view: WebView,url: String,favicon: Bitmap?) {
                selection?.let { if(url == it.target) it.started = true; if(!url.startsWith(ASSET_ORIGIN)) it.mainUrl = url }
                quick.reset(); bridge.pageStarted(); activity.loading(true)
            }
            override fun onPageCommitVisible(view: WebView,url: String) { arrived() }
            override fun onPageFinished(view: WebView,url: String) {
                if (recovering && url.startsWith(ONBOARDING)) {
                    recovering = false
                    view.clearHistory()
                }
                if (url == view.url) arrived()
                if(returning && !url.startsWith(ONBOARDING)) { returning = false; returnToChooser() }
                val pending = selection
                if(pending != null) {
                    if(pending.started && url == view.url && runCatching { ServerAddress.origin(address(url)) == ServerAddress.origin(address(pending.target)) }.getOrDefault(false)) view.evaluateJavascript(ServerPage.ASK) { answer ->
                        if(selection !== pending) return@evaluateJavascript
                        if(ServerPage.empty(answer)) { DiagnosticsLog.app.record("error","The server has no web page"); rollbackSelection(ServerPage.NONE); return@evaluateJavascript }
                        // Only a loaded server page becomes a remembered server.
                        if(pending.history.isNotEmpty()) runCatching { settings.set("main","knownServers",pending.history) }
                        settings.selectionLoaded()
                        selection = null; view.clearHistory()
                    }
                }
                else if(url == view.url && configured != ASSET_ORIGIN && ServerAddress.isStartPage(url,settings.string("main","userWebClient"))) view.evaluateJavascript(ServerPage.ASK) { answer ->
                    if(ServerPage.empty(answer) && url == view.url) recover(url,ServerPage.NONE_HERE)
                }
                DiagnosticsLog.app.record("info","WebView main document loaded"); activity.loading(false); activity.updateWindowMetrics()
            }
            override fun onReceivedError(view: WebView,request: WebResourceRequest,error: android.webkit.WebResourceError) { if(request.isForMainFrame) {
                DiagnosticsLog.app.record("error","WebView main document load failed code=${error.errorCode}")
                if (!recover(request.url.toString(),noAnswer(request.url.toString()))) pageFailed(ServerPage.shut(error.description),"网页加载失败（${error.errorCode}），请检查连接后重试",errorPage = true)
            } }
            override fun onReceivedHttpError(view: WebView,request: WebResourceRequest,response: WebResourceResponse) {
                if(request.isForMainFrame && !recover(request.url.toString(),"服务器打不开网页（${response.statusCode}），请稍后重试或检查地址。")) pageFailed(ServerPage.shut(response.statusCode),"网页加载失败（HTTP ${response.statusCode}），请检查地址后重试")
            }
            override fun onReceivedSslError(view: WebView,handler: android.webkit.SslErrorHandler,error: android.net.http.SslError) {
                handler.cancel()
                val mainUrl = selection?.mainUrl ?: view.url
                if(error.url.substringBefore('#') == mainUrl?.substringBefore('#') && !recover(error.url,"服务器的证书无效，请检查地址。")) { rollbackSelection(); activity.webError("服务器证书无效，请检查地址后重试") }
            }
            override fun onRenderProcessGone(view: WebView,detail: RenderProcessGoneDetail): Boolean { pageGone(detail.didCrash()); return true }
        }
        view.webChromeClient = object: WebChromeClient() {
            override fun onJsPrompt(view: WebView, url: String, message: String, defaultValue: String?, result: android.webkit.JsPromptResult): Boolean {
                if(message != "Tigerest.ServerAddress") return super.onJsPrompt(view,url,message,defaultValue,result)
                if(url.substringBefore('?').substringBefore('#') != ONBOARDING) { result.cancel(); return true }
                activity.editServerAddress(defaultValue.orEmpty()) { value -> if(value == null) result.cancel() else result.confirm(value) }
                return true
            }
            override fun onConsoleMessage(message: ConsoleMessage): Boolean {
                if(BuildConfig.DEBUG && message.message().startsWith("TGS phase ")) android.util.Log.i("TigerestWeb",message.message())
                // Server scripts can include authenticated URLs in errors. Keep diagnostics structural.
                if(BuildConfig.DEBUG && message.messageLevel() == ConsoleMessage.MessageLevel.ERROR) android.util.Log.e("TigerestWeb","Web script error at line ${message.lineNumber()}")
                if(message.messageLevel() == ConsoleMessage.MessageLevel.ERROR) DiagnosticsLog.app.record("error","WebView script error at line ${message.lineNumber()}")
                return true
            }
            override fun onShowFileChooser(webView: WebView,callback: android.webkit.ValueCallback<Array<android.net.Uri>>,params: FileChooserParams): Boolean { activity.chooseWebFile(callback,params.createIntent()); return true }
        }
    }
    private fun configure(origin: String) {
        if(configured == origin) return
        quick.reset()
        script?.remove(); if(configured.isNotEmpty()) { bridge.listenerReplaced(); WebViewCompat.removeWebMessageListener(view,"tigerestNative") }
        val allowed = setOf(ASSET_ORIGIN,origin)
        WebViewCompat.addWebMessageListener(view,"tigerestNative",allowed) { _,message,source,isMain,reply ->
            val page = source.toString().trimEnd('/')
            if(isMain && page in allowed) message.data?.let { text ->
                if (text.startsWith(QuickPages.PREFIX)) {
                    // Use WebView's current document. The sender cannot supply the address,
                    // nor can the chooser, a subframe or a previous server publish a page.
                    val document = view.url.orEmpty().substringBefore('#').substringBefore('?')
                    if (quickEnabled && page != ASSET_ORIGIN && page == configured && page == origin &&
                        runCatching { ServerAddress.origin(document) }.getOrNull() == page)
                        quick.receive(text.substring(QuickPages.PREFIX.length), document, reply)
                } else bridge.request(text,reply,page == ASSET_ORIGIN)
            }
        }
        configured = origin
        inject(allowed)
    }
    private fun useQuick() = configured != ASSET_ORIGIN && quick.available && settings.bool("main", "nativePages")
    private fun inject(allowed: Set<String>) {
        quickEnabled = useQuick() && quick.started
        val bootstrap = JSONObject().put("quickPages", quickEnabled).put("version",BuildConfig.VERSION_NAME).put("buildNumber",listOf(BuildConfig.VERSION_CODE.toString(),BuildConfig.GIT_REVISION).filter { it.isNotEmpty() }.joinToString(" · ")).put("deviceName","${android.os.Build.MODEL} / Android").put("mode","desktop").put("userAgent",view.settings.userAgentString).put("scriptPath","$ASSET_ORIGIN/assets/shared").put("mpvConfigMode","embedded").put("mpvConfigDir","安卓应用内配置").put("settings",settings.values).put("sections",settings.sections).put("settingsDescriptions",settings.descriptions)
        val nativeFiles = listOf("serverKind.js","liveMotion.js","mpvVideoPlayer.js","mpvAudioPlayer.js","inputPlugin.js","sessionNavigationPlugin.js","communityClient.js","communityBridge.js","communitySession.js","communityAvatar.js","communityPublicClient.js","communityAccount.js","communityMessages.js","communityPlugin.js","watchTogetherClient.js","watchTogetherSync.js","watchTogether.js","jellyfinPlugin.js","connectivityHelper.js","serverHistory.js","nativeshell.js","offline.js","homeData.js","homeGallery.js","homeBackdrop.js","homeTransitions.js","homeMotion.js","detailPage.js","onboardingTour.js","librarySearchData.js","librarySearch.js","animeIndex.js","animeWall.js","nativePages.js","homeModel.js","wallModel.js","workModel.js","jellyfinPages.js","embySettings.js","embycompat.js","serverSkinFilter.js","webAppearance.js","ambientBackdrop.js","updatePlugin.js")
        val injected = StringBuilder("(()=>{if(window!==window.top)return;\nwindow.__tigerestBootstrap=${bootstrap};\n")
            .append(asset("shared/mobilePages.js")).append("\n").append(asset("androidBridge.js"))
        val quickFiles = setOf("nativePages.js", "homeModel.js", "workModel.js", "jellyfinPages.js")
        for(file in nativeFiles) {
            // wallModel is also used by the legacy wall. Keep the other models
            // and the native bridge out of the fallback and the server chooser.
            if (file in quickFiles) {
                if (!quickEnabled) continue
                injected.append("\nif (window.tigerestAndroidApi?.nativePages) {")
            }
            if(BuildConfig.DEBUG) injected.append("\nconsole.info('TGS phase start $file');")
            injected.append("\n;(function(){\n").append(asset("shared/$file")).append("\n}).call(window);\n")
            if(BuildConfig.DEBUG) injected.append("\nconsole.info('TGS phase done $file');")
            if (file in quickFiles) injected.append("\n}")
        }
        injected.append("\ndocument.addEventListener('DOMContentLoaded',()=>{const style=document.createElement('style');style.textContent=").append(JSONObject.quote(asset("androidResponsive.css"))).append(";document.head.appendChild(style);});")
        injected.append("\n").append(asset("androidResponsive.js"))
        injected.append("\n})();")
        script = WebViewCompat.addDocumentStartJavaScript(view,injected.toString(),allowed)
    }
    private fun asset(path: String) = activity.assets.open(path).bufferedReader().use { it.readText() }
    fun open(url: String) {
        returning = false
        recovering = false
        val origin = ServerAddress.origin(url.substringBefore('?').substringBefore('#'))
        if(origin == ASSET_ORIGIN) arrived() else await(url)
        configure(origin)
        view.loadUrl(url)
    }

    /** Asks the server whose page is awaited a second time: its name may lead elsewhere three seconds later. What comes of it in the end the chooser says, which has its own repeats. */
    private val plan = Schedule()
    private val repeats: Repeats = Repeats(activity.lifecycleScope,{ plan },{ limit -> ServerCheck.answers(address(asked),limit) },::answered,::said,
        { withContext(Dispatchers.IO) { ServerCheck.online(address(asked)) } },SystemClock::elapsedRealtime,{ DiagnosticsLog.app.record("info",it) })
    /** The page awaited, and whether it is still to come although the server answers. */
    private var asked = ""; private var hangs = false
    private fun address(url: String) = url.substringBefore('?').substringBefore('#')
    private fun said(what: Repeats.Say) {
        if(what == Repeats.Say.ASKING) activity.awaitedServer(what.text)
        else if(hangs) activity.awaitedServer(null)
        else if(!recover(asked,noAnswer(asked))) rollbackSelection()
    }
    /** The WebView goes to where the server was for a minute after it has moved. If the page is not there by then, 重试 presses itself, once. */
    private fun answered() { if(hangs) retry() else { hangs = true; repeats.failed() } }
    private fun noAnswer(url: String) = if(ServerCheck.online(address(url))) Repeats.NO_ANSWER else "没有连上网络。"
    init {
        activity.lifecycle.addObserver(LifecycleEventObserver { _,event ->
            if(event == Lifecycle.Event.ON_STOP) repeats.watch(false)
            // What was broken off when the app went is begun again.
            if(event == Lifecycle.Event.ON_START) { val again = repeats.needed; if(again) repeats.viewer(); repeats.watch(true); if(again) repeats.failed() }
        })
    }
    private fun await(url: String) {
        val mine = expect(); val began = SystemClock.elapsedRealtime(); asked = url
        // An address where nobody answers keeps the WebView waiting for minutes. Once somebody does, the page has its time.
        // What fails at once the WebView finds out itself, and goes to the chooser with it.
        thread { if(!ServerCheck.reaches(address(url),Schedule.ASK_AGAIN_MS)) activity.runOnUiThread { view.postDelayed({
            if(mine == turn) { DiagnosticsLog.app.record("error","Server does not answer"); repeats.failed(asked = true) }
        },maxOf(0,began+Schedule.ASK_AGAIN_MS-SystemClock.elapsedRealtime())) } }
    }
    private fun expect(): Int {
        awaiting = true; hangs = false; repeats.viewer()
        activity.awaitServer(ServerAddress.name(settings.string("main","userWebClient"),settings.string("main","serverConnectionMode"),settings.string("main","knownServers")))
        return ++turn
    }
    private fun arrived() { if(awaiting) { awaiting = false; turn++; repeats.stop(); activity.awaitServer(null) } }

    // The server in use can go away between launches, and while the client runs. Its address is kept
    // for another try, but nobody is left on Chromium's own error page, which has no way on: the
    // chooser says [reason] at the server, with 重试, and has the others.
    private fun recover(url: String,reason: String): Boolean {
        if (recovering) return true
        if (selection != null || configured == ASSET_ORIGIN || runCatching { ServerAddress.origin(url.substringBefore('?').substringBefore('#')) }.getOrNull() != configured ||
            !awaiting && !ServerAddress.isStartPage(url,settings.string("main","userWebClient"))) return false
        recovering = true
        problem = reason
        arrived()
        view.post {
            if (!recovering) return@post
            view.stopLoading()
            configure(ASSET_ORIGIN)
            view.loadUrl(ONBOARDING)
        }
        return true
    }
    /** [load] gets the address of the server in use. The dedicated one has two, and which it is depends on where the device is now. */
    private fun withAddress(load: (String) -> Unit) {
        val saved = settings.string("main","userWebClient")
        if(!ServerAddress.isDedicated(saved,settings.string("main","serverConnectionMode"))) { load(saved); return }
        val mine = expect()
        thread { val address = ServerCheck.dedicated(); activity.runOnUiThread { if(mine == turn) {
            if(address != saved) settings.set("main","userWebClient",address)
            load(address)
        } } }
    }
    fun openSaved() = withAddress { open(it.ifBlank { ONBOARDING }) }
    /** The card's 重试. */
    fun retry() {
        val pending = selection
        arrived(); view.stopLoading()
        // After what the stopped load still says of its end.
        view.post { if(pending == null) openSaved() else if(selection === pending) view.loadUrl(pending.target) }
    }
    /** The card's 切换服务器. */
    fun chooseServer() {
        if(gone) { lost = Bundle().apply { putBoolean(CHOOSE,true) }; activity.recreate(); return }
        if(giveUpSelection()) return
        arrived(); view.stopLoading()
        view.post { openChooser() }
    }
    private fun openChooser() { if(configured.isEmpty()) configure(ASSET_ORIGIN); view.loadUrl("$ONBOARDING?choose=1") }
    fun finishServerSelection(server: String, mode: String, target: String, history: String = ""): Boolean {
        if(selection != null || view.url?.substringBefore('?')?.substringBefore('#') != ONBOARDING) return false
        require(mode in setOf("custom","tigerest"))
        val origin = ServerAddress.origin(server)
        require(origin == ServerAddress.origin(target))
        if(history.isNotEmpty()) SettingsPolicy.validate("main","knownServers",history,"")
        returning = false
        val chosen = Selection(target,settings.string("main","userWebClient"),settings.string("main","serverConnectionMode"),history)
        selection = chosen
        settings.set("main","userWebClient",server); settings.set("main","serverConnectionMode",mode)
        // The dispatcher posts the chooser's answer right after this. It goes first: once the listener is replaced nothing reaches the chooser.
        view.post { view.post { if(selection === chosen) { configure(origin); view.loadUrl(target) } } }
        return true
    }
    /** [why] is what the chooser hears, see [problem]. [errorPage]: the WebView is about to put its own error page up, so the way back starts once that is there. */
    private fun rollbackSelection(why: Any = true,errorPage: Boolean = false): Boolean {
        val pending = selection ?: return false
        selection = null
        // Chosen once more, it is the server in use that has none: its own card says it.
        problem = if(why == ServerPage.NONE && ServerAddress.isStartPage(address(pending.target),pending.previousAddress)) ServerPage.NONE_HERE else why
        arrived()
        settings.set("main","userWebClient",pending.previousAddress); settings.set("main","serverConnectionMode",pending.previousMode)
        returnOrigin = if(pending.previousAddress.isBlank()) ASSET_ORIGIN else ServerAddress.origin(pending.previousAddress)
        returning = errorPage
        // Not from within the WebView's own callback: stopping the load there crashes it.
        if(!errorPage) view.post { view.stopLoading(); returnToChooser() }
        return true
    }
    /** Back from a server that is still opening. */
    fun giveUpSelection() = rollbackSelection(CHOOSE)
    /** [shut]: the server just chosen keeps its page shut. The chooser says so, and nothing about the address. */
    private fun pageFailed(shut: Boolean,message: String,errorPage: Boolean = false) {
        if(rollbackSelection(if(shut) ServerPage.NONE else true,errorPage) && shut) activity.loading(false) else activity.webError(message)
    }
    private fun returnToChooser() {
        configure(returnOrigin)
        val history = view.copyBackForwardList()
        val chooser = (history.currentIndex downTo 0).firstOrNull { history.getItemAtIndex(it).url.startsWith(ONBOARDING) }
        if(chooser != null && chooser < history.currentIndex) view.goBackOrForward(chooser - history.currentIndex)
        else if(chooser == history.currentIndex) view.reload()
        else view.loadUrl("$ONBOARDING?choose=1")
    }
    fun takeServerSelectionError(): Any = problem.also { problem = false }
    fun save(state: Bundle) { lost?.let(state::putAll) ?: view.saveState(state) }
    fun restore(state: Bundle) {
        if(state.getBoolean(CHOOSE)) { openChooser(); return }
        val saved = settings.string("main","userWebClient")
        withAddress { address ->
            // A page saved on another address of the server is not restored.
            if(address.isBlank() || address != saved) open(address.ifBlank { ONBOARDING })
            else {
                arrived()
                configure(ServerAddress.origin(address))
                if(view.restoreState(state) == null) open(address)
            }
        }
    }
    private fun pageGone(crashed: Boolean) {
        DiagnosticsLog.app.record("error","WebView process gone crashed=$crashed")
        val page = Bundle(); val pending = selection
        // A server that had not opened is not in use yet.
        if(pending == null) runCatching { view.saveState(page) }
        else { selection = null; settings.set("main","userWebClient",pending.previousAddress); settings.set("main","serverConnectionMode",pending.previousMode) }
        arrived(); recovering = false; returning = false
        quick.reset(); bridge.pageStarted()
        lost = page; script = null; view.gone = true
        (view.parent as? ViewGroup)?.removeView(view); view.destroy()
        activity.pageGone()
    }
    fun back() {
        view.evaluateJavascript("Boolean(window.tigerestServerSelectionBack?.() || window.tigerestClientMenuBack?.() || (window.TigerestHomeMotion && window.TigerestHomeMotion.handleNativeBack()) || window.TigerestNativePages?.stepBack?.())") { handled ->
            // Not finish(): Android itself only sends the app behind the others, and Qt does not survive a finish, see onDestroy.
            if(handled != "true") { if(view.canGoBack()) view.goBack() else activity.moveTaskToBack(true) }
        }
    }
    fun applySettings() {
        if(gone) { activity.renewPage(); return }
        view.settings.setSupportZoom(settings.bool("main","allowBrowserZoom"))
        view.settings.builtInZoomControls = settings.bool("main","allowBrowserZoom")
        view.settings.displayZoomControls = false
        // Preserve the player's queue. If changed during playback, reload after it ends.
        if (configured.isNotEmpty() && quickEnabled != useQuick()) view.post {
            if (!gone && activity.canReloadPage() && selection == null && quickEnabled != useQuick()) {
                // Switched on while the app runs: the view has to be there before a resume, and this gives it one.
                if (useQuick() && !quick.started) { activity.recreate(); return@post }
                quick.reset()
                script?.remove()
                inject(setOf(ASSET_ORIGIN, configured))
                view.reload()
            }
        }
    }
    /** [reload]: this document drew with the view. Otherwise it has the web pages already, and only the next ones must not wait for it. */
    fun quickFailed(reload: Boolean) {
        if (gone) return
        if (reload) applySettings()
        else if (quickEnabled) { script?.remove(); inject(setOf(ASSET_ORIGIN, configured)) }
    }
    fun close() { recovering = false; turn++; repeats.stop(); script?.remove(); view.destroy() }
}

/** Tells a page that was lost by chance from one that is lost again as soon as it is there. */
class PageLosses {
    private var last: Long? = null
    fun again(now: Long): Boolean { val before = last; last = now; return before != null && now - before < 60000 }
}
