package top.tigerest.theater

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.webkit.ConsoleMessage
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ScriptHandler
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONObject

@SuppressLint("SetJavaScriptEnabled")
class WebHost(private val activity: MainActivity, val view: WebView, private val settings: SettingsStore, private val bridge: BridgeDispatcher) {
    companion object { const val ASSET_ORIGIN = "https://appassets.androidplatform.net"; const val ONBOARDING = "$ASSET_ORIGIN/assets/shared/find-webclient.html" }
    private val loader = WebViewAssetLoader.Builder().addPathHandler("/assets/",WebViewAssetLoader.AssetsPathHandler(activity)).build()
    private var script: ScriptHandler? = null
    private var configured = ""
    private var quickEnabled = false
    private val quick get() = activity.quickPages
    private data class Selection(val target: String, val previousAddress: String, val previousMode: String, val history: String, var started: Boolean = false, var mainUrl: String = target)
    private var selection: Selection? = null
    private var selectionError = false
    private var returning = false
    private var returnOrigin = ASSET_ORIGIN
    private var startingOrigin: String? = null
    private var recoveringStartup = false
    init {
        require(WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) && WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) { "请更新 Android System WebView 后重试" }
        WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG)
        view.setBackgroundColor(android.graphics.Color.TRANSPARENT) // the native page shows under its windows
        with(view.settings) { javaScriptEnabled = true; domStorageEnabled = true; mediaPlaybackRequiresUserGesture = false; allowFileAccess = false; allowContentAccess = true; mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE; setSupportMultipleWindows(false); userAgentString = WindowLayout.webUserAgent(userAgentString,BuildConfig.VERSION_NAME) }
        view.webViewClient = object: WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? = loader.shouldInterceptRequest(request.url)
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
                if(request.url.scheme in listOf("http","https")) activity.openExternal(address)
                return true
            }
            override fun onPageStarted(view: WebView,url: String,favicon: Bitmap?) {
                selection?.let { if(url == it.target) it.started = true; if(!url.startsWith(ASSET_ORIGIN)) it.mainUrl = url }
                quick.reset(); bridge.pageStarted(); activity.loading(true)
            }
            override fun onPageFinished(view: WebView,url: String) {
                if (recoveringStartup && url.startsWith(ONBOARDING)) {
                    recoveringStartup = false
                    view.clearHistory()
                }
                if (url == view.url && !recoveringStartup) startingOrigin = null
                if(returning && !url.startsWith(ONBOARDING)) { returning = false; returnToChooser() }
                selection?.let { pending ->
                    if(pending.started && url == view.url && runCatching { ServerAddress.origin(url.substringBefore('?').substringBefore('#')) == ServerAddress.origin(pending.target.substringBefore('?').substringBefore('#')) }.getOrDefault(false)) {
                        // Only a loaded server page becomes a remembered server.
                        if(pending.history.isNotEmpty()) runCatching { settings.set("main","knownServers",pending.history) }
                        settings.selectionLoaded()
                        selection = null; view.clearHistory()
                    }
                }
                DiagnosticsLog.app.record("info","WebView main document loaded"); activity.loading(false); activity.updateWindowMetrics()
            }
            override fun onReceivedError(view: WebView,request: WebResourceRequest,error: android.webkit.WebResourceError) { if(request.isForMainFrame) {
                DiagnosticsLog.app.record("error","WebView main document load failed code=${error.errorCode}")
                if (!recoverStartup(request.url.toString())) { rollbackSelection(errorPage = true); activity.webError("网页加载失败（${error.errorCode}），请检查连接后重试") }
            } }
            override fun onReceivedHttpError(view: WebView,request: WebResourceRequest,response: WebResourceResponse) {
                if(request.isForMainFrame && !recoverStartup(request.url.toString())) { rollbackSelection(); activity.webError("网页加载失败（HTTP ${response.statusCode}），请检查地址后重试") }
            }
            override fun onReceivedSslError(view: WebView,handler: android.webkit.SslErrorHandler,error: android.net.http.SslError) {
                handler.cancel()
                val mainUrl = selection?.mainUrl ?: view.url
                if(error.url.substringBefore('#') == mainUrl?.substringBefore('#') && !recoverStartup(error.url)) { rollbackSelection(); activity.webError("服务器证书无效，请检查地址后重试") }
            }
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
        recoveringStartup = false
        val origin = ServerAddress.origin(url.substringBefore('?').substringBefore('#'))
        startingOrigin = origin.takeUnless { it == ASSET_ORIGIN }
        configure(origin)
        view.loadUrl(url)
    }

    // A saved server can disappear between launches. There is no previous
    // chooser in this WebView's history to roll back to. Keep the address for
    // retry, but never leave the user on Chromium's dead-end error document.
    private fun recoverStartup(url: String): Boolean {
        if (recoveringStartup) return true
        val expected = startingOrigin ?: return false
        if (selection != null || runCatching { ServerAddress.origin(url.substringBefore('?').substringBefore('#')) }.getOrNull() != expected) return false
        startingOrigin = null
        recoveringStartup = true
        selectionError = true
        view.post {
            if (!recoveringStartup) return@post
            view.stopLoading()
            configure(ASSET_ORIGIN)
            view.loadUrl(ONBOARDING)
        }
        return true
    }
    private fun moveDedicatedAddress(): Boolean {
        val moved = ServerAddress.movedDedicated(settings.string("main","userWebClient"),settings.string("main","serverConnectionMode")) ?: return false
        settings.set("main","userWebClient",moved)
        return true
    }
    fun openSaved() { moveDedicatedAddress(); val saved = settings.string("main","userWebClient"); open(saved.ifBlank { ONBOARDING }) }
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
    /** [errorPage]: the WebView is about to put its own error page up, so the way back starts once that is there. */
    fun rollbackSelection(failed: Boolean = true,errorPage: Boolean = false): Boolean {
        val pending = selection ?: return false
        selection = null
        selectionError = failed
        settings.set("main","userWebClient",pending.previousAddress); settings.set("main","serverConnectionMode",pending.previousMode)
        returnOrigin = if(pending.previousAddress.isBlank()) ASSET_ORIGIN else ServerAddress.origin(pending.previousAddress)
        returning = errorPage
        // Not from within the WebView's own callback: stopping the load there crashes it.
        if(!errorPage) view.post { view.stopLoading(); returnToChooser() }
        return true
    }
    private fun returnToChooser() {
        configure(returnOrigin)
        val history = view.copyBackForwardList()
        val chooser = (history.currentIndex downTo 0).firstOrNull { history.getItemAtIndex(it).url.startsWith(ONBOARDING) }
        if(chooser != null && chooser < history.currentIndex) view.goBackOrForward(chooser - history.currentIndex)
        else if(chooser == history.currentIndex) view.reload()
        else view.loadUrl("$ONBOARDING?choose=1")
    }
    fun takeServerSelectionError(): Boolean = selectionError.also { selectionError = false }
    fun restore(state: android.os.Bundle) {
        // A page saved on the old address is not restored.
        if(moveDedicatedAddress()) { openSaved(); return }
        val saved = settings.string("main","userWebClient")
        if (saved.isBlank()) { openSaved(); return }
        startingOrigin = ServerAddress.origin(saved)
        configure(ServerAddress.origin(saved))
        if(view.restoreState(state) == null) openSaved()
    }
    fun back() {
        view.evaluateJavascript("Boolean(window.tigerestServerSelectionBack?.() || window.tigerestClientMenuBack?.() || (window.TigerestHomeMotion && window.TigerestHomeMotion.handleNativeBack()) || window.TigerestNativePages?.stepBack?.())") { handled ->
            // Not finish(): Android itself only sends the app behind the others, and Qt does not survive a finish, see onDestroy.
            if(handled != "true") { if(view.canGoBack()) view.goBack() else activity.moveTaskToBack(true) }
        }
    }
    fun applySettings() {
        view.settings.setSupportZoom(settings.bool("main","allowBrowserZoom"))
        view.settings.builtInZoomControls = settings.bool("main","allowBrowserZoom")
        view.settings.displayZoomControls = false
        // Preserve the player's queue. If changed during playback, reload after it ends.
        if (configured.isNotEmpty() && quickEnabled != useQuick()) view.post {
            if (activity.canReloadPage() && selection == null && quickEnabled != useQuick()) {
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
        if (reload) applySettings()
        else if (quickEnabled) { script?.remove(); inject(setOf(ASSET_ORIGIN, configured)) }
    }
    fun close() { recoveringStartup = false; script?.remove(); view.destroy() }
}
