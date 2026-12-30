package top.tigerest.theater

import android.content.Intent
import android.net.Uri
import androidx.webkit.JavaScriptReplyProxy
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

class BridgeDispatcher(private val activity: MainActivity, private val settings: SettingsStore, private val player: PlaybackController) {
    private val worker = Executors.newSingleThreadExecutor()
    private val ui = android.os.Handler(android.os.Looper.getMainLooper())
    private val network = Executors.newCachedThreadPool()
    private var proxy: JavaScriptReplyProxy? = null
    @Volatile private var epoch = 0L
    private var leaving = false
    @Volatile private var connection = 0L
    private val community=CommunityBridge(activity,{id,result->emit("system","communityResponse",JSONArray().put(id).put(result))},{headers,legacyEligible->activity.danmaku.setMappingSession(headers,legacyEligible)})
    init { DiagnosticsLog.app.setScope("") }
    fun pageStarted() { leaving = false; epoch++; proxy = null; community.clear(); activity.danmaku.setUser("",0); DiagnosticsLog.app.setScope("") }
    /**
     * The page's listener gives way to one for another server. Until that server's page starts, the page
     * still shown asks through the new listener, which has nobody to answer to: an answer crashes the WebView.
     */
    fun listenerReplaced() { leaving = true; epoch++; proxy = null }
    fun emit(component: String, signal: String, args: JSONArray = JSONArray()) {
        val target = proxy ?: return
        val generation = epoch
        activity.runOnUiThread { if(generation == epoch && proxy === target) target.postMessage(JSONObject().put("component",component).put("signal",signal).put("args",args).toString()) }
    }
    /** [fromAssets]: the page is one of the app's own (the server chooser), not a server's. */
    fun request(text: String, reply: JavaScriptReplyProxy, fromAssets: Boolean = false) {
        if(leaving || text.length > 1024*1024) return
        proxy = reply; val generation = epoch
        val request = runCatching { JSONObject(text) }.getOrNull() ?: return
        val component = request.optString("component")
        val method = request.optString("method")
        val executor = if(component == "danmaku" && method in setOf("search","episodes","load","loadUrl")) network else worker
        val operation = Runnable {
            if(generation != epoch) return@Runnable
            val id = request.optLong("id"); if(id <= 0) return@Runnable
            val response = JSONObject().put("id",id)
            try { response.put("result",call(request.getString("component"),request.getString("method"),request.optJSONArray("args") ?: JSONArray(),fromAssets) ?: JSONObject.NULL) }
            catch(error: Exception) { DiagnosticsLog.app.record("error","Bridge operation failed: ${error.javaClass.simpleName}"); response.put("error",if(error is IllegalArgumentException || error is IllegalStateException) error.message?.take(180) ?: "操作无效" else "客户端操作失败，请重试") }
            // Preserve signal-before-reply ordering even when the operation ran
            // on main; callers may start a new session immediately after stop.
            ui.post { if(generation == epoch) reply.postMessage(response.toString()) }
        }
        // Playback commands share the owner thread with Surface callbacks, MPV
        // event processing and gestures. A worker load must not interleave an old
        // file's finish/stop, and diagnostics must never read Views off-thread.
        val onUi = component in setOf("player","settings","window") ||
            component == "system" && method in setOf("systemInformation","debugInformation","finishServerSelection","takeServerSelectionError")
        if(onUi) activity.runOnUiThread(operation) else executor.execute(operation)
    }
    private fun call(component: String, method: String, args: JSONArray, fromAssets: Boolean): Any? = when(component) {
        "player" -> when {
            method == "expectPlayback" -> { activity.expectPlayback(args.getBoolean(0),args.optBoolean(1)); true }
            // Whoever has gone back while the server was asked does not want the film any more. The page hears of it as of any stop.
            // A video behind a page is not that film.
            method == "load" && PlaybackContract.isVideo(args.optJSONObject(2)?.optString("type","video") ?: "video") && args.optJSONObject(2)?.optBoolean("background") != true && !activity.filmLoads() ->
                player.dispatch(method,args.apply { optJSONObject(1)?.put("autoplay",false) }).also { player.dispatch("stop",JSONArray(),"viewer, before the film was there") }
            else -> player.dispatch(method,args)
        }
        "settings" -> when(method) {
            "setValue" -> settings.setFromPage(args.getString(0),args.getString(1),args.get(2),fromAssets)
            "resetToDefault" -> settings.reset(args.getString(0))
            "value" -> settings.get(args.getString(0),args.getString(1))
            else -> throw IllegalArgumentException("设置操作无效")
        }
        "system" -> when(method) {
            "finishServerSelection" -> activity.webHost.finishServerSelection(args.getString(0),args.getString(1),args.getString(2),args.optString(3,""))
            "takeServerSelectionError" -> activity.webHost.takeServerSelectionError()
            "communityRequest" -> { community.request(args.getString(0),args.getJSONObject(1)); true }
            "communitySourceAvatar" -> { community.sourceAvatar(args.getString(0),args.getJSONObject(1)); true }
            "communityCancel" -> { community.cancel(args.getString(0)); true }
            "communityCredential" -> community.credential(args.getString(0),args.getString(1),args.getString(2))
            "communitySetEmbySession" -> community.setSession(args.getJSONObject(0))
            "communitySetUser" -> { activity.danmaku.setUser(args.getString(0),args.getDouble(1).toLong()); true }
            "setReportDiagnosticsScope" -> { require(args.length() == 1 && args.get(0) is String && args.getString(0).length <= 256); DiagnosticsLog.app.setScope(args.getString(0)); true }
            "collectReportDiagnostics" -> { require(args.length() == 0); DiagnosticsLog.app.collect() }
            "checkForUpdates" -> { require(args.length() <= 1 && (args.length() == 0 || args.get(0) is Boolean)); activity.updates.engine.check(args.optBoolean(0,false)) }
            "appUpdateState" -> { require(args.length() == 0); activity.updates.engine.snapshot() }
            "downloadAppUpdate" -> { require(args.length() == 0); activity.updates.engine.download() }
            "installAppUpdate" -> { require(args.length() <= 1 && (args.length() == 0 || args.get(0) is Boolean)); activity.updates.install(args.optBoolean(0,false)) }
            "cancelAppUpdate" -> { require(args.length() == 0); activity.updates.engine.cancel() }
            "skipAppUpdate" -> { require(args.length() == 0); activity.updates.engine.skip() }
            "deferAppUpdate" -> { require(args.length() == 0); activity.updates.engine.defer() }
            "openAppUpdateMirror" -> { require(args.length() == 1 && args.get(0) is String); activity.updates.openMirror(args.getString(0)) }
            "hello" -> true
            "getUserAgent" -> "Tigerest Theater Android/${BuildConfig.VERSION_NAME}"
            "systemInformation", "debugInformation" -> activity.diagnostics()
            "isAddressOnLocalSubnet" -> ServerCheck.atHome()
            "checkServerConnectivity" -> { val address = args.getString(0); val token = ++connection; val generation = epoch
                network.execute {
                    // trouble: nobody has answered, so the chooser may ask again by itself. The same words as on the desktop.
                    var success = false; var web = ""; var error = "无法连接 Emby 或 Jellyfin 服务器"; var trouble = ""
                    runCatching { web = ServerCheck.find(address) { token == connection && generation == epoch }+"web/index.html"; success = true }.onFailure {
                        if(it is IllegalArgumentException) error = it.message ?: error
                        if(Repeats.unanswered(it)) trouble = if(ServerCheck.online(address)) "no-answer" else "offline"
                    }
                    activity.runOnUiThread { if(token == connection && generation == epoch) emit("system","serverConnectivityResult",JSONArray().put(address).put(success).put(web).put(error).put(trouble)) }
                }; true
            }
            "cancelServerConnectivity" -> { connection++; true }
            "openExternalUrl" -> { val uri = Uri.parse(args.getString(0)); require(uri.scheme in listOf("http","https")); activity.runOnUiThread { activity.openExternal(uri.toString()) }; true }
            "exit" -> { activity.runOnUiThread { activity.finish() }; true }
            "restart" -> { activity.runOnUiThread { activity.webHost.openSaved() }; true }
            else -> throw IllegalArgumentException("安卓不支持此系统操作")
        }
        "window" -> when(method) {
            "isFullScreen" -> activity.fullscreen
            "setFullScreen" -> { activity.runOnUiThread { activity.setFullscreen(args.getBoolean(0)) }; true }
            "requestPlaybackFullScreen" -> { activity.runOnUiThread { activity.requestFullscreen() }; true }
            "beginPlaybackSession", "endPlaybackSession" -> { activity.runOnUiThread { if(method == "beginPlaybackSession") activity.beginPlaybackSession() else activity.pageEndsSession() }; true }
            "setCursorVisibility" -> true // Android keeps a pointer visible when a pointer device is present.
            else -> throw IllegalArgumentException("窗口操作无效")
        }
        "danmaku" -> if(method == "importFile") { activity.runOnUiThread { activity.chooseDanmakuFile() }; true } else activity.danmaku.dispatch(method,args)
        else -> throw IllegalArgumentException("客户端组件无效")
    }
    fun close() { epoch++; proxy = null; community.clear(); activity.danmaku.setUser("",0); DiagnosticsLog.app.setScope(""); worker.shutdownNow(); network.shutdownNow() }
}
