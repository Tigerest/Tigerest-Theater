package top.tigerest.tv.ui

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.core.HomeData
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.text
import top.tigerest.tv.ui.anime.AnimeWallScreen
import top.tigerest.tv.ui.browse.FavoritesScreen
import top.tigerest.tv.ui.browse.FolderScreen
import top.tigerest.tv.ui.browse.LibraryScreen
import top.tigerest.tv.ui.comments.CommentsPanel
import top.tigerest.tv.ui.detail.DetailScreen
import top.tigerest.tv.ui.home.HomeScreen
import top.tigerest.tv.ui.login.LoginScreen
import top.tigerest.tv.ui.player.PlayerScreen
import top.tigerest.tv.ui.search.SearchScreen
import top.tigerest.tv.ui.settings.SettingsScreen

/** The one place that knows every page: pages open each other through it. */
object Pages {
    fun home(host: Host): Screen = HomeScreen(host)
    /** [canLeave]: a user is signed in and only looks at the servers. */
    fun login(host: Host, canLeave: Boolean): Screen = LoginScreen(host, canLeave)
    fun search(host: Host): Screen = SearchScreen(host)
    fun settings(host: Host): Screen = SettingsScreen(host)
    fun play(host: Host, request: PlayRequest) = host.open(PlayerScreen(host, request))
    /** The comments under a work or an episode; [season] and [series] are its parents when they are known. Null on a server they are not for. */
    fun comments(host: Host, item: JSONObject): CommentsPanel? = CommentsPanel.of(host, item)

    /** Opens whatever [item] is: a library, a work, a season, an episode, a folder. */
    fun open(host: Host, item: JSONObject) {
        when (HomeSummary.kind(item)) { HomeSummary.FAVORITES -> { host.open(FavoritesScreen(host)); return }; HomeSummary.CONTINUE -> return; null -> {} }
        if (item.itemId.isEmpty()) return
        host.open(when (item.itemType) {
            "CollectionFolder", "UserView" -> library(host, item)
            "Series", "Season", "Episode", "Movie", "Video", "MusicVideo" -> DetailScreen(host, item)
            else -> if (item.text("CollectionType") != null) library(host, item) else FolderScreen(host, item)
        })
    }
    fun library(host: Host, library: JSONObject): Screen =
        if (host.model.prefs.animeWall && HomeData.isAnime(library) && library.text("CollectionType").let { it == "tvshows" || it == null || it == "mixed" }) AnimeWallScreen(host, library) else LibraryScreen(host, library)
}
/** A part of a page that another part of the program makes. */
interface Panel { val view: View; fun close() }
