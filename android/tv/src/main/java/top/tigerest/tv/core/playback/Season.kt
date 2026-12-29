package top.tigerest.tv.core.playback

import org.json.JSONObject
import top.tigerest.tv.core.EmbyRules
import top.tigerest.tv.core.NextEpisode
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.itemType
import top.tigerest.tv.core.number
import top.tigerest.tv.core.text
import top.tigerest.tv.core.whole
import top.tigerest.tv.core.words

/** The episodes around the one that plays. A port of the rules in TVAppModel.swift of the Apple TV client. */
object Season {
    fun seriesOf(item: JSONObject): String? = item.text("SeriesId")?.takeIf(EmbyRules::isId)
    fun seasonOf(item: JSONObject): String? = (item.text("SeasonId") ?: item.text("ParentId"))?.takeIf(EmbyRules::isId)
    /** Both lists in the order of their numbers, every episode once ([old]'s copy: it can hold a place the server has not got yet). Ones that cannot play stay out. */
    fun merge(old: List<JSONObject>, new: List<JSONObject>): List<JSONObject> = (old + new).filter(NextEpisode::isPlayable).distinctBy { it.itemId }
        .sortedWith(compareBy({ it.number("ParentIndexNumber") ?: 0.0 }, { it.number("IndexNumber") ?: 0.0 }, { it.itemId }))
    fun seasons(items: List<JSONObject>, current: JSONObject): List<JSONObject> {
        val usable = items.filter { EmbyRules.isId(it.text("Id")) }.distinctBy { it.itemId }
        val id = seasonOf(current) ?: return usable
        if (usable.any { it.itemId == id }) return usable
        // The season that plays can be chosen even when the server did not list it.
        val number = current.whole("ParentIndexNumber")?.takeIf { it in 0..9999 }
        val own = JSONObject().put("Id", id).put("Type", "Season").put("Name", current.words("SeasonName") ?: number?.let { "第 $it 季" } ?: "当前季")
        if (number != null) own.put("IndexNumber", number)
        return (usable + own).sortedBy { it.number("IndexNumber") ?: 0.0 }
    }
    /**
     * The row in which [item] has its neighbours. Once the season's list is there as a whole, its numbers say what comes
     * before and after: the server may list specials by the day they were shown, or one between two episodes, where
     * [adjacent] (its three items) holds no neighbour. Not where some of the list has another numbering (a special in the
     * season's own folder) or some of the season another folder: there the server's order knows where those belong.
     */
    fun around(item: JSONObject, list: List<JSONObject>, whole: Boolean, adjacent: List<JSONObject>): List<JSONObject> {
        val season = seasonOf(item); val number = item.number("ParentIndexNumber")
        fun here(other: JSONObject) = (other.text("SeasonId") ?: season) == season
        val listed = list.filter { here(it) || it.number("ParentIndexNumber") == number }
        val numbers = listed.mapNotNull { it.number("IndexNumber") }
        val trusted = whole && listed.isNotEmpty() && listed.all { here(it) && it.number("ParentIndexNumber") == number } && numbers.size == listed.size && numbers.toSet().size == numbers.size
        return if (trusted) listed else adjacent.filter { NextEpisode.isPlayable(it) && here(it) }
    }
    fun neighbour(row: List<JSONObject>, id: String, offset: Int): JSONObject? = row.indexOfFirst { it.itemId == id }.takeIf { it >= 0 }?.let { row.getOrNull(it + offset) }
    fun isEpisode(item: JSONObject) = item.itemType == "Episode"
}
