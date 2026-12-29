package top.tigerest.tv.core.search

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.ServerHistory
import top.tigerest.tv.core.ServerKind
import top.tigerest.tv.core.Session
import java.io.File
import java.security.MessageDigest

/**
 * What the search keeps of the signed-in user: the list of the server's titles and the searches made before, in a folder
 * for each user of each server. It goes from the device with the sign-in. One for the app, made with the model.
 */
class SearchKeeper(app: Context, scope: CoroutineScope, client: StateFlow<EmbyClient?>, private val servers: () -> ServerHistory) {
    private val root = File(app.filesDir, "search")
    /** The tables for the pinyin and the variants of a character; the first use reads them, so not on the main thread. */
    val tables: SearchTables by lazy { SearchTables.of(app.assets.open("shared/librarySearchData.js").use { it.readBytes().decodeToString() }) }
    /** Only for a server known to be Emby: Jellyfin's own search already matches inside a title. */
    private val titles = MutableStateFlow<LibraryTitles?>(null)
    private var user: File? = null

    init { scope.launch { client.collect(::follow) } }
    private suspend fun follow(client: EmbyClient?) {
        val old = titles.value
        user = client?.let { folder(root, it.session) }
        titles.value = client?.takeIf { it.session.kind == ServerKind.EMBY }?.let { emby ->
            LibraryTitles(object : LibraryTitleApi { override suspend fun bulk(query: Map<String, String>) = emby.bulk(query); override suspend fun items(query: Map<String, String>) = emby.items(query) }, File(user, TITLES)) { tables }
        }?.also { it.start() }
        old?.close()?.join(); tidy()
    }
    /** Takes away what is kept of users who are not signed in any more. */
    suspend fun tidy() {
        val history = servers(); val signedIn = (history.records.mapNotNull { history.session(it.key) } + listOfNotNull(history.current)).toSet()
        withContext(Dispatchers.IO) { forgetOthers(root, signedIn) }
    }

    /** A page of a search with the titles of the list added; null when the server's own answer is all there is. */
    suspend fun items(query: Map<String, String>): ItemPage? = titles.value?.items(query)

    /** Whether the list of titles is there: a page that searched before it was asks again. */
    @OptIn(ExperimentalCoroutinesApi::class) val ready: Flow<Boolean> = titles.flatMapLatest { list -> list?.size?.map { it != null } ?: flowOf(false) }.distinctUntilChanged()

    /** The searches made before, the latest first. */
    suspend fun recent(): List<String> { val file = user?.let { File(it, RECENT) } ?: return emptyList(); return withContext(Dispatchers.IO) { readRecent(file) } }
    /** Keeps [term] as the latest; null forgets them all. */
    suspend fun remember(term: String?) { val file = user?.let { File(it, RECENT) } ?: return; withContext(Dispatchers.IO) { writeRecent(file, term) } }

    companion object {
        private const val TITLES = "titles"; private const val RECENT = "recent"; private const val RECENT_MOST = 8
        fun folder(root: File, session: Session) = File(root, MessageDigest.getInstance("SHA-256").digest("${session.address}|${session.userId}".toByteArray()).joinToString("") { "%02x".format(it) })
        internal fun forgetOthers(root: File, signedIn: Set<Session>) { val kept = signedIn.map { folder(root, it).name }.toSet(); root.listFiles()?.forEach { if (it.name !in kept) it.deleteRecursively() } }
        internal fun readRecent(file: File): List<String> = runCatching { file.readLines().filter { it.isNotBlank() }.take(RECENT_MOST) }.getOrDefault(emptyList())
        internal fun writeRecent(file: File, term: String?) {
            val word = term?.trim()?.replace('\n', ' ').orEmpty()
            runCatching {
                if (term == null) file.delete()
                // 灯 and 灯火 typed on the way to 灯火之海 are one search.
                else if (word.isNotEmpty()) { file.parentFile?.mkdirs(); file.writeText((listOf(word) + readRecent(file).filter { !word.startsWith(it, true) }).take(RECENT_MOST).joinToString("\n")) }
            }
        }
    }
}
