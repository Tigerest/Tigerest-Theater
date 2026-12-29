package top.tigerest.tv.ui.home

import org.json.JSONObject
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.HomeCard
import top.tigerest.tv.core.HomeOrder
import top.tigerest.tv.core.HomeSummary
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.WatchState
import top.tigerest.tv.core.Watched
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.number
import top.tigerest.tv.core.played
import top.tigerest.tv.core.resumeTicks
import top.tigerest.tv.core.runTimeTicks
import top.tigerest.tv.core.text
import top.tigerest.tv.core.texts
import top.tigerest.tv.core.userData
import top.tigerest.tv.withUserData
import java.util.Locale

/** The words of the home page. */
object HomeText {
    /** 番剧 / 继续观看. The continue entry in its own order needs no second name. */
    fun place(library: JSONObject, order: HomeOrder) = if (namesItsOrder(library, order)) order.title else ItemText.title(library) + " / " + order.title
    fun namesItsOrder(library: JSONObject, order: HomeOrder) = HomeSummary.kind(library) == HomeSummary.CONTINUE && order == HomeOrder.RESUME
    fun empty(library: JSONObject) = when (HomeSummary.kind(library)) {
        HomeSummary.FAVORITES -> "还没有收藏作品。"; HomeSummary.CONTINUE -> "还没有看了一半的作品。"; null -> "这个媒体库还没有可展示的作品。"
    }
    fun counter(index: Int, count: Int) = String.format(Locale.ROOT, "%02d / %02d", index + 1, count)

    fun progress(state: WatchState): String? = if (state.played != null && state.total != null && state.total > 0) "观看进度：${state.played}/${state.total}" else null
    /** S01E05 第5夜 潮声. */
    private fun episode(item: JSONObject) = listOfNotNull(ItemText.episodeLabel(item), ItemText.title(item)).joinToString(" ")

    /** Under the title of the large picture: about the work itself. */
    fun facts(card: HomeCard): String = listOfNotNull(
        ItemText.whole(card.item, "ProductionYear")?.toString(),
        card.item.number("CommunityRating")?.takeIf { it > 0 && it <= 10 }?.let { String.format(Locale.ROOT, "评分 %.1f", it) },
        card.item.texts("Genres").take(3).joinToString(" / ").ifEmpty { null }, progress(card.watchState),
    ).joinToString(" · ")
    /** The line under it: what was watched last, or came in. */
    fun news(card: HomeCard): String {
        val resume = card.resumeItem; val new = card.newEpisode; val latest = card.latestEpisode
        return listOfNotNull(
            when {
                resume != null -> listOfNotNull("看到", if (resume.itemType == "Episode") episode(resume) + " ·" else null, clock(resume)).joinToString(" ")
                new != null -> "新一集未看 " + episode(new)
                latest != null -> "最新入库 " + episode(latest)
                else -> null
            },
            card.addedAt.take(10).takeIf { it.length == 10 && resume == null }?.let { "入库 $it" },
        ).joinToString(" · ")
    }
    private fun clock(item: JSONObject): String {
        val at = ItemText.clock(item.resumeTicks / 1e7)
        return if (item.runTimeTicks > 0) at + " / " + ItemText.clock(item.runTimeTicks / 1e7) else at
    }
    /** Under a poster, a few letters wide; true when it is something to go on with. */
    fun note(card: HomeCard): Pair<String, Boolean> {
        val resume = card.resumeItem; val new = card.newEpisode
        return when {
            resume != null -> (if (resume.itemType == "Episode") "看到 " + (ItemText.episodeLabel(resume) ?: "一半") else "看到 ${((part(card) ?: 0f) * 100).toInt()}%") to true
            new != null -> "新集 ${ItemText.episodeLabel(new) ?: "未看"}" to true
            // None and all of them are said by the badge already.
            card.watchState.played != null && card.watchState.total != null && card.watchState.played in 1 until card.watchState.total -> "看过 ${card.watchState.played}/${card.watchState.total}" to false
            else -> ItemText.whole(card.item, "ProductionYear")?.toString().orEmpty() to false
        }
    }
    /** How far the film or the episode under way was watched. */
    fun part(card: HomeCard): Float? = card.resumeItem?.let { (ItemText.watched(it) as? Watched.Part)?.fraction?.toFloat() }
    /** The button that plays, and what it plays; null when there is nothing to go on with. */
    fun play(card: HomeCard): Pair<String, JSONObject>? {
        card.resumeItem?.let { return listOfNotNull("继续观看", ItemText.episodeLabel(it)).joinToString(" ") to it }
        card.newEpisode?.let { return listOfNotNull("看新一集", ItemText.episodeLabel(it)).joinToString(" ") to it }
        return null
    }
}

/** The card after an item's user data changed somewhere in the app; the same card when it is not about it. */
fun HomeCard.following(change: UserDataChange): HomeCard {
    fun JSONObject.now() = if (itemId == change.itemId) withUserData(change.userData) else this
    fun JSONObject.underWay() = !played && resumeTicks > 0
    if (id == change.itemId) {
        val work = item.now(); val film = work.itemType != "Series"
        val total = watchState.total
        return copy(item = work,
            resumeItem = if (film) work.takeIf { it.underWay() } else resumeItem?.takeIf { !work.played && work.played == item.played },
            newEpisode = newEpisode?.takeIf { !work.played },
            // Marked as a whole, every episode of it is watched, or none.
            watchState = if (work.played == item.played) watchState else WatchState(!work.played, total?.let { if (work.played) it else 0 }, total))
    }
    val about = listOfNotNull(resumeItem, newEpisode, latestEpisode).firstOrNull { it.itemId == change.itemId }
    if (about == null && id !in change.parents) return this
    val episode = about?.now()
    // How many were watched is counted again by the server.
    val counts = if (episode != null && episode.played == about.played) watchState else watchState.copy(played = null, total = null)
    return copy(
        resumeItem = if (episode?.underWay() == true) episode else resumeItem?.takeIf { it.itemId != change.itemId },
        newEpisode = newEpisode?.takeIf { it.itemId != change.itemId || episode?.played == false && !episode.underWay() }?.now(),
        latestEpisode = latestEpisode?.now(), watchState = counts)
}
/** What is known of the episodes watched stays with a card that was read again and says the same: each count costs two requests. */
fun List<HomeCard>.keepingCounts(old: List<HomeCard>): List<HomeCard> {
    val known = old.associateBy { it.id }
    fun HomeCard.says() = listOf(item.played, item.userData?.number("UnplayedItemCount"), latestEpisode?.itemId, latestEpisode?.text("DateCreated"))
    return map { card -> known[card.id]?.takeIf { card.watchState.total == null && it.watchState.total != null && it.says() == card.says() }?.let { card.copy(watchState = card.watchState.copy(played = it.watchState.played, total = it.watchState.total)) } ?: card }
}
