package top.tigerest.tv.ui.browse

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.core.DetailText
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.Marks
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.favorite
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.played
import top.tigerest.tv.core.resumeTicks
import top.tigerest.tv.core.userData
import top.tigerest.tv.ui.*

/** What can be done with a work on a wall beyond opening it. */
internal class ItemActions(private val screen: Screen) {
    private var asking: Job? = null; private val changing = HashSet<String>()
    private val client get() = screen.model.client.value

    /** Plays a film or a recording from where it was stopped, or a series from its next episode or its first; what has nothing to play opens. */
    fun play(item: JSONObject, resume: Boolean = true) {
        if (item.itemType !in FILMS && item.itemType != "Series") return screen.openItem(item)
        if (asking?.isActive == true) return
        asking = screen.scope.launch {
            // The list was read a while ago: the place it was stopped at is the server's to say.
            val whole = try { client?.let { if (item.itemType == "Series") it.nextEpisode(item.itemId) ?: it.firstEpisode(item.itemId) else it.item(item.itemId) } } catch (error: CancellationException) { throw error } catch (error: ServerException) { screen.host.notice(error.message.orEmpty()); return@launch }
            if (screen.view.isShown) if (whole != null) Pages.play(screen.host, PlayRequest(whole, resume)) else screen.openItem(item)
        }
    }
    /** The entries for this work, to be shown with those of the page. */
    fun offers(item: JSONObject): List<Pair<Option, () -> Unit>> = buildList {
        val begun = item.itemType in FILMS && item.resumeTicks > 0
        if (item.itemType in FILMS) add(Option(if (begun) "继续观看" else "播放", if (begun) DetailText.progress(item) else null) to { play(item) })
        if (begun) add(Option("从头播放") to { play(item, resume = false) })
        if (item.itemType == "Series") add(Option("播放下一集") to { play(item) })
        add(Option(if (item.itemType in FILMS || item.itemType == "Series") "打开作品" else "打开") to { screen.openItem(item) })
        addAll(marks(item))
    }
    /** Watched and favourite, for what the server keeps them of. */
    fun marks(item: JSONObject): List<Pair<Option, () -> Unit>> = buildList {
        if (item.userData == null) return@buildList
        if (item.itemType in FILMS || item.itemType in SERIES) add(Option(if (item.played) "标为未看" else "标为已看") to {
            if (item.itemType !in SERIES) mark(item, played = !item.played)
            // Every episode in it changes: that is asked first.
            else DetailText.playedQuestion(item.itemType == "Season", item.played).let { screen.host.confirm(it.title, it.text, it.yes) { mark(item, played = !item.played) } }
        })
        if (item.itemType != "Folder") add(Option(if (item.favorite) "取消收藏" else "收藏") to { mark(item, favorite = !item.favorite) })
    }
    private fun mark(item: JSONObject, played: Boolean? = null, favorite: Boolean? = null) {
        val client = client ?: return; if (!changing.add(item.itemId)) return
        // Not in the page's own scope: a mark that was asked for is made and told even when the viewer goes back at once.
        screen.model.scope.launch {
            try {
                val reply = if (played != null) client.setPlayed(item.itemId, played) else client.setFavorite(item.itemId, favorite == true)
                screen.model.userDataChanged(item, if (played != null) Marks.played(item.userData, reply, played, ItemText.isContainer(item)) else Marks.favorite(item.userData, favorite == true))
                screen.host.notice(if (played != null) (if (played) "已标为已看" else "已标为未看") else if (favorite == true) "已收藏" else "已取消收藏")
            } catch (error: ServerException) { screen.host.notice((if (played == null) "没能更改收藏：" else "没能更改观看记录：") + error.message) }
            finally { changing -= item.itemId }
        }
    }
    private companion object { val FILMS = setOf("Movie", "Video", "MusicVideo", "Episode"); val SERIES = setOf("Series", "Season") }
}
