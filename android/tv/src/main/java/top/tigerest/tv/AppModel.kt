package top.tigerest.tv

import android.app.Application
import android.content.Context
import android.os.Build
import android.provider.Settings
import androidx.lifecycle.AndroidViewModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.theater.BuildConfig
import top.tigerest.theater.DanmakuRepository
import top.tigerest.theater.DiagnosticsLog
import top.tigerest.theater.PlaybackController
import top.tigerest.theater.Schedule
import top.tigerest.theater.SettingsStore
import top.tigerest.theater.SharedDanmakuMapping
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.HomeOrder
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.LibrarySort
import top.tigerest.tv.core.ServerHistory
import top.tigerest.tv.core.ServerRecord
import top.tigerest.tv.core.Session
import top.tigerest.tv.core.WallChoices
import top.tigerest.tv.core.search.TitleIndex
import top.tigerest.tv.core.with
import top.tigerest.tv.ui.comments.Community
import java.util.UUID

/** Choices of the interface; what concerns the player is in [SettingsStore], shared with the phone. */
class TvPrefs(context: Context) {
    private val prefs = context.getSharedPreferences("tv", Context.MODE_PRIVATE)
    var homeOrder: HomeOrder get() = HomeOrder.of(prefs.getString("homeOrder", null)); set(value) = prefs.edit().putString("homeOrder", value.id).apply()
    var homeSummary: HomeSummary get() = HomeSummary.of(prefs.getString("homeSummary", null)); set(value) = prefs.edit().putString("homeSummary", value.id).apply()
    /** The one order 3.5.0 kept for all libraries: a library without a choice of its own begins with it. */
    val librarySort: LibrarySort get() = LibrarySort.of(prefs.getString("librarySort", null)) ?: LibrarySort.NAME
    /** The order, its direction and the view of each library's wall. */
    val walls = WallChoices({ prefs.getString("walls", null) }) { prefs.edit().putString("walls", it).apply() }
    /** 新海报墙: the anime wall stands in for the plain poster wall of an anime library. */
    var animeWall: Boolean get() = prefs.getBoolean("animeWall", true); set(value) = prefs.edit().putBoolean("animeWall", value).apply()
    /** 获取番剧资料: the anime wall may ask the backend about the works of the library. */
    var animeMetadata: Boolean get() = prefs.getBoolean("animeMetadata", true); set(value) = prefs.edit().putBoolean("animeMetadata", value).apply()
    var autoNext: Boolean get() = prefs.getBoolean("autoNext", false); set(value) = prefs.edit().putBoolean("autoNext", value).apply()
    /** This television's name for the servers, made once. */
    val deviceId: String get() = prefs.getString("deviceId", null) ?: UUID.randomUUID().toString().also { prefs.edit().putString("deviceId", it).commit() }
}

/** An item's user data changed here: watched, favorite or the place it was stopped at. Pages that show the item follow. */
data class UserDataChange(val itemId: String, val userData: JSONObject, /** The series and season above an episode: their counts changed as well. */ val parents: List<String> = emptyList())

/** What outlives a page: the sign-in, the settings, the player. One for the activity. */
class AppModel(app: Application) : AndroidViewModel(app) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val prefs = TvPrefs(app)
    val secure = SecureStore(app)
    val settings = SettingsStore(app)
    val images = Images(app)
    /** Made at the first playback: mpv costs a tenth of a second and some twenty megabytes. */
    val player: PlaybackController by lazy { playerMade = true; PlaybackController(app, settings) }
    val danmaku: DanmakuRepository by lazy { danmakuMade = true; DanmakuRepository(app, settings).also { it.atHome = { serviceOrigin == SharedDanmakuMapping.LAN_ORIGIN } } }
    var playerMade = false; private set
    private var danmakuMade = false

    var servers: ServerHistory = ServerHistory.parse(secure.read(SERVERS)); private set
    private val signedIn = MutableStateFlow(servers.current?.let { session -> runCatching { EmbyClient(session) }.getOrNull() })
    /** The client of the signed-in user; null shows the server page. */
    val client: StateFlow<EmbyClient?> = signedIn
    /** The titles of the signed-in user's server, for the search. */
    val search = top.tigerest.tv.core.search.SearchKeeper(app, scope, client) { servers }
    private val userDataChanges = MutableSharedFlow<UserDataChange>(extraBufferCapacity = 64)
    val userData: SharedFlow<UserDataChange> = userDataChanges

    private val schedules = HashMap<String, Schedule>()
    /** When the server at [address] may be asked again by itself, for every page that finds it away. */
    fun schedule(address: String) = schedules.getOrPut(address) { Schedule() }

    /** A test build started on a made-up server (MainActivity.fixture): nothing of it may reach the real services. */
    var fixture: String? = null; private set
    /** The index of the anime libraries, and the walls made of it. */
    val anime = top.tigerest.tv.core.anime.AnimeWalls(this)
    /** The dedicated services (comments, anime metadata) for the server in use: at home the one there, otherwise the public one. Without "/" at the end. */
    val serviceOrigin: String get() = fixture ?: if (client.value?.session?.address?.contains("//192.168.5.150") == true) SharedDanmakuMapping.LAN_ORIGIN else SharedDanmakuMapping.REMOTE_ORIGIN
    /** Test builds only: signs in to tests/tv_server.py, and sends the danmaku, the comments and the metadata there as well. */
    fun openFixture(address: String) {
        check(BuildConfig.FIXTURE && android.net.Uri.parse(address).host == "127.0.0.1")
        // …?server=<id>: the server is one the comments and the reports know.
        val server = android.net.Uri.parse(address).getQueryParameter("server") ?: "fixture1"
        fixture = address.substringBefore('?').trimEnd('/')
        settings.set("danmaku", "apiServer", fixture!!)
        signIn(Session("$fixture/", "u1", "fixture-token", prefs.deviceId, server, userName = "河"), "custom", "测试影院")
    }

    init {
        EmbyClient.version = BuildConfig.VERSION_NAME
        EmbyClient.device = (Settings.Global.getString(app.contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL.orEmpty()).filter { it.code in 32..126 && it != '"' && it != '\\' }.trim().take(60).ifEmpty { "Android TV" }
        // A setting takes effect at once, whichever page changed it.
        settings.changed = { section, _ -> if (playerMade && section != "danmaku") player.applySettings(); if (danmakuMade) danmaku.settingsChanged(playerMade && player.state.active) }
        // The wall finds a title as the search does: by pinyin and by like sounds.
        anime.finder = { titles ->
            val index = TitleIndex.of(titles.mapIndexed { at, title -> TitleIndex.Item("$at", "Series", title.name, title.original) }, search.tables);
            { text -> index.match(text, limit = titles.size).positions }
        }
        // Who signed out is not named to the danmaku service any more.
        scope.launch { client.collect { if (danmakuMade) { danmaku.setMappingSession(emptyMap()); danmaku.setUser("", 0) } } }
        // Finding mpv's libraries takes a slow box a moment: done before the first film asks for them.
        scope.launch(Dispatchers.IO) { delay(5000); runCatching { Class.forName("is.xyz.mpv.MPVLib") } }
        // The log is kept for one signed-in user, in memory only.
        scope.launch { client.collect { DiagnosticsLog.app.setScope(it?.session?.run { "$address|$userId" }.orEmpty()) } }
    }

    /** Keeps [history], then acts on it. */
    fun setServers(history: ServerHistory) {
        secure.write(SERVERS, history.serialize()); servers = history
        val current = history.current
        if (signedIn.value?.session != current) signedIn.value = current?.let { EmbyClient(it) }
    }
    fun signIn(session: Session, mode: String, name: String?, replacing: String? = null) = setServers(servers.signedIn(session, mode, name, System.currentTimeMillis(), replacing))
    /** Nothing of the user stays: the sign-in, that of the comments, the lists (they follow the client) and the pictures, whose addresses carry the sign-in. */
    fun signOut() { stopPlayer(); servers.current?.let { Community.forget(this, it) }; setServers(servers.signedOut()); images.forget() }
    /** Takes a server off the list, with all that was kept of it. */
    fun forget(record: ServerRecord) {
        servers.session(record.key)?.let { Community.forget(this, it) }
        setServers(servers.forgotten(record.key)); prefs.walls.retain(servers.records.map { it.address }); images.forget(); scope.launch { search.tidy() }; anime.tidy()
    }
    fun stopPlayer() { if (playerMade && player.state.active) player.dispatch("stop", org.json.JSONArray(), "sign-out") }

    /** Tells every page what an item's user data is now. [item] is the item as it was. */
    fun userDataChanged(item: JSONObject, userData: JSONObject) {
        userDataChanges.tryEmit(UserDataChange(item.optString("Id"), userData, listOfNotNull(item.opt("SeasonId") as? String, item.opt("SeriesId") as? String)))
    }
    override fun onCleared() { scope.cancel(); images.close(); if (danmakuMade) danmaku.close(); if (playerMade) player.destroy() }
    private companion object { const val SERVERS = "servers" }
}
/** A copy of the item with this user data. */
fun JSONObject.withUserData(value: JSONObject) = with("UserData" to value)
