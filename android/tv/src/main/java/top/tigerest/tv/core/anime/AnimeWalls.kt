package top.tigerest.tv.core.anime

import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.theater.ClientIdentity
import top.tigerest.tv.AppModel
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.EmbyRules
import top.tigerest.tv.core.ServerKind
import top.tigerest.tv.core.WallChoices
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemName
import top.tigerest.tv.core.text
import java.io.File

/**
 * The anime walls of the signed-in user, one for the app. It keeps the library read last in memory, for ten minutes after
 * its page was left: a reading that takes a minute the first time goes on, and coming back finds the wall as it was.
 * Main thread only.
 */
class AnimeWalls(private val model: AppModel) {
    private val root = File(model.getApplication<Application>().cacheDir, "anime")
    private val prefs = model.getApplication<Application>().getSharedPreferences("tv", Context.MODE_PRIVATE)
    /** All that is read for one user with one pair of settings. */
    private class Reading(val client: EmbyClient, val scope: CoroutineScope, val store: AnimeIndexStore, val backend: AnimeBackend?) { var shelf: AnimeShelf? = null; var pages = 0; var idle: Job? = null }
    private var reading: Reading? = null
    /** Finds a library's titles by a text. A finder that knows pinyin takes this one's place. */
    var finder: (List<AnimeTitle>) -> AnimeFinder = AnimeArranger.PLAIN

    // Held here: the preferences keep no reference of their own to who listens.
    private val settings = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == "animeWall" || key == "animeMetadata") {
            val ended = end(); val wall = model.prefs.animeWall; val metadata = model.prefs.animeMetadata
            // Off is off: 新海报墙 keeps no index, of this user or of any other, and 获取番剧资料 nothing the backend sent.
            if (!wall || !metadata) model.scope.launch(Dispatchers.IO) { ended?.join(); if (!wall) AnimeIndexStore.removeAll(root) else AnimeIndexStore.removeMetadata(root) }
        }
    }
    init {
        prefs.registerOnSharedPreferenceChangeListener(settings)
        model.scope.launch {
            model.client.collect { client ->
                tidy(if (same(reading?.client, client)) null else end())
            }
        }
    }
    /** Who signed out leaves nothing behind. */
    fun tidy(ended: Job? = null) {
        val servers = model.servers; val here = (servers.records.mapNotNull { servers.session(it.key) } + listOfNotNull(servers.current)).mapTo(HashSet(), AnimeIndexStore::folder)
        model.scope.launch(Dispatchers.IO) { ended?.join(); root.listFiles()?.forEach { if (it.name !in here) it.deleteRecursively() } }
    }
    /** One user's sign-in; the client of it is made anew when the server's version is learnt. */
    private fun same(one: EmbyClient?, other: EmbyClient?) = one?.session?.run { Triple(address, userId, token) } == other?.session?.run { Triple(address, userId, token) }
    private fun end(): Job? { val job = reading?.scope?.coroutineContext?.job; reading?.shelf?.stop(); reading?.scope?.cancel(); reading = null; return job }

    private fun reading(client: EmbyClient): Reading? = reading?.takeIf { same(it.client, client) } ?: if (!same(model.client.value, client) || !model.prefs.animeWall) null else {
        val store = AnimeIndexStore(root, client.session)
        Reading(client, CoroutineScope(SupervisorJob(model.scope.coroutineContext.job) + Dispatchers.Main.immediate), store,
            if (model.prefs.animeMetadata) AnimeBackend(AnimeMetadataClient(model.serviceOrigin, ClientIdentity.headers()), store) else null).also { reading = it }
    }
    private fun shelf(client: EmbyClient, view: AnimeShelf.View, kind: AnimeLibraryKind): AnimeShelf? {
        val reading = reading(client) ?: return null
        reading.shelf?.let { if (it.view.id == view.id) return it else it.stop() }
        return AnimeShelf(view, kind, AnimeLibraryReader(client::bulk), reading.store, reading.backend, reading.scope).also { shelf -> reading.shelf = shelf; reading.scope.launch { shelf.start() } }
    }

    /**
     * The wall of a library for a page, whose [scope] ends it. null where there is none, and the page is the plain poster wall:
     * 新海报墙 is off, the server is no Emby, or the library holds neither shows nor films alone.
     */
    fun open(library: JSONObject, scope: CoroutineScope): AnimeWall? {
        val client = model.client.value?.takeIf { it.session.kind == ServerKind.EMBY } ?: return null; val id = library.itemId; val type = library.text("CollectionType")
        val kind = AnimeLibraryKind.of(type)?.takeIf { EmbyRules.isId(id) } ?: return null; val reading = reading(client) ?: return null
        reading.pages++; reading.idle?.cancel()
        scope.launch {
            try { awaitCancellation() } finally { if (--reading.pages == 0) reading.idle = reading.scope.launch { delay(KEPT); reading.shelf?.stop(); reading.shelf = null } }
        }
        val key = WallChoices.key(client.session.address, "anime", id)
        return AnimeWall(library.itemName, kind, model.prefs.walls[key], scope, { shelf(client, AnimeShelf.View(id, library.itemName, type!!), kind) }, { reading(client)?.backend }, finder,
            { poster, width -> if (poster.cover != null) reading(client)?.backend?.imageUrl(poster.cover) else client.imageUrl(poster.itemId, "Primary", poster.tag, maxWidth = width) }, model.userData, { model.prefs.walls[key] = it })
    }
    private companion object { const val KEPT = 10 * 60_000L }
}
