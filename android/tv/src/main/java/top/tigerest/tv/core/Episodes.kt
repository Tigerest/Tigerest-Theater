package top.tigerest.tv.core

import org.json.JSONObject
import kotlin.math.abs

/**
 * The part of a season that was read. A season can have a thousand episodes: the list starts at the page with the
 * episode that is wanted and grows at both ends. [start] and [end] count what the server sent; missing (virtual)
 * episodes and ones without a usable id are in that count but not in [items].
 */
class EpisodeWindow private constructor(val start: Int, val end: Int, val total: Int?, /** The server has episodes behind the last one. */ val after: Boolean, val items: List<JSONObject>) {
    val before get() = start > 0
    val whole get() = start == 0 && !after
    fun holds(id: String) = items.any { it.itemId == id }
    /** With [page], read from [at] on: next to what is here, or over it. Its copies of an episode are the newer ones. */
    fun joined(at: Int, page: ItemPage): EpisodeWindow {
        val to = at + page.items.size
        // Read again from end to end: what is no longer in it is gone from the server.
        val list = if (at <= start && to >= end) page.items else if (at < start) page.items + items else items + page.items
        val newest = page.items.associateBy { it.itemId }
        return EpisodeWindow(minOf(start, at), maxOf(end, to), page.total ?: total, if (to >= end) more(at, page) else after, sorted(list.map { newest[it.itemId] ?: it }))
    }
    /** With another copy of an episode that is in it. */
    fun updated(item: JSONObject) = EpisodeWindow(start, end, total, after, items.map { if (it.itemId == item.itemId) item else it })

    companion object {
        const val PAGE = 50
        fun of(start: Int, page: ItemPage) = EpisodeWindow(start, start + page.items.size, page.total, more(start, page), sorted(page.items))
        private fun more(at: Int, page: ItemPage) = page.items.isNotEmpty() && (page.total?.let { at + page.items.size < it } ?: (page.items.size >= PAGE))
        /** By season and number as the Apple TV client; episodes without numbers stay as the server ordered them. */
        private fun sorted(items: List<JSONObject>) = items.filter(NextEpisode::isPlayable).distinctBy { it.itemId }.sortedWith(compareBy({ it.number("ParentIndexNumber") ?: 0.0 }, { it.number("IndexNumber") ?: 0.0 }))

        /**
         * The page of the season with [wanted] in it, else the first one. Its number says where it probably is; where
         * the numbers run on over the seasons or have gaps, the pages around that place are looked at, a few at most.
         */
        suspend fun around(wanted: JSONObject?, read: suspend (start: Int) -> ItemPage): EpisodeWindow {
            val guess = wanted?.whole("IndexNumber")?.takeIf { it > PAGE }?.let { (it - 1) / PAGE * PAGE } ?: 0
            val pages = HashMap<Int, EpisodeWindow>()
            suspend fun page(start: Int) = pages.getOrPut(start) { of(start, read(start)) }
            val first = page(guess)
            if (wanted == null || first.holds(wanted.itemId)) return first
            val last = first.total?.let { (it - 1).coerceAtLeast(0) / PAGE * PAGE } ?: guess
            for (start in (0..last step PAGE).sortedBy { abs(it - minOf(guess, last)) }.filter { it != guess }.take(5)) page(start).let { if (it.holds(wanted.itemId)) return it }
            return page(0)
        }
        /** Where the pages of a long season begin, to jump to; empty for one that is quickly walked through. */
        fun jumps(total: Int?): List<Int> = if (total == null || total <= PAGE * 2) emptyList() else (0 until total step PAGE).toList()
        fun jumpTitle(start: Int, total: Int) = "${start + 1}–${minOf(start + PAGE, total)}"
    }
}

object Seasons {
    /** The seasons that can be asked for, in order. The one [episode] belongs to is there in any case. */
    fun of(answer: List<JSONObject>, episode: JSONObject? = null): List<JSONObject> {
        val seasons = answer.filter { EmbyRules.isId(it.text("Id")) }.distinctBy { it.itemId }
        val own = idOf(episode)?.takeIf { id -> seasons.none { it.itemId == id } }
        return (if (own == null) seasons else seasons + JSONObject().put("Id", own).put("Type", "Season").put("SeriesId", episode?.text("SeriesId")).put("IndexNumber", episode?.whole("ParentIndexNumber"))
            .put("Name", episode?.words("SeasonName") ?: episode?.let { ItemText.whole(it, "ParentIndexNumber") }?.let { "第 $it 季" } ?: "当前季")).sortedBy { it.number("IndexNumber") ?: 0.0 }
    }
    /** Where an episode is; some servers name only the folder. */
    fun idOf(episode: JSONObject?): String? = (episode?.text("SeasonId") ?: episode?.text("ParentId"))?.takeIf(EmbyRules::isId)
    /** Where a series begins: not with its specials. */
    fun first(seasons: List<JSONObject>): JSONObject? = seasons.firstOrNull { (it.number("IndexNumber") ?: 0.0) > 0 } ?: seasons.firstOrNull()
    /** 2 季; specials are no season. */
    fun count(seasons: List<JSONObject>): String? = seasons.count { (it.number("IndexNumber") ?: 1.0) > 0 }.takeIf { it > 0 }?.let { "$it 季" }
}

/** What an episode's page offers after the player was open, which goes on to the following episodes by itself. */
object AfterPlaying {
    /** The first episode not watched from the last one that was [played] on; null when that is the page's own ([pageId]), or none. */
    fun next(pageId: String, episodes: List<JSONObject>, played: Set<String>): JSONObject? {
        val last = episodes.indexOfLast { it.itemId in played }
        if (last < 0 || last < episodes.indexOfFirst { it.itemId == pageId }) return null
        return episodes.drop(last).firstOrNull { NextEpisode.isPlayable(it) && !it.played }?.takeIf { it.itemId != pageId }
    }
    /** The episodes whose record is another one than [before]. */
    fun changed(before: List<JSONObject>, now: List<JSONObject>): Set<String> {
        fun record(item: JSONObject) = listOf(item.played, item.resumeTicks, item.userData?.text("LastPlayedDate"))
        val old = before.associate { it.itemId to record(it) }
        return now.filter { old[it.itemId]?.equals(record(it)) == false }.mapTo(HashSet()) { it.itemId }
    }
}
