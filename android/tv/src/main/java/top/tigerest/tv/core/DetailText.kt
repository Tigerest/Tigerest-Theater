package top.tigerest.tv.core

import org.json.JSONObject
import java.util.Locale

/** The words of the page of a work, a season, an episode or a film. A port of TVDetailText, TVEpisodeCard and the texts of TVDetailView of the Apple TV client. */
object DetailText {
    enum class Kind { PLAIN, RATING, WATCHED, LEFT }
    data class Fact(val text: String, val kind: Kind = Kind.PLAIN)

    /** 第 1 季 · 第 4 集; a season of specials says 特别篇. */
    fun position(item: JSONObject): String? {
        if (item.itemType != "Episode") return null
        val number = ItemText.whole(item, "IndexNumber") ?: return null
        val episode = ItemText.whole(item, "IndexNumberEnd")?.takeIf { it > number }?.let { "第 $number–$it 集" } ?: "第 $number 集"
        val season = ItemText.whole(item, "ParentIndexNumber") ?: return episode
        return (if (season == 0) "特别篇" else "第 $season 季") + " · " + episode
    }
    /** The episode on the main button: 第 4 集, with its season when that is not the first and the page is not that season's. [everySeason] names season 1 too, for a series with more than one. */
    fun short(item: JSONObject, naming: Boolean = true, everySeason: Boolean = false): String? {
        val number = ItemText.whole(item, "IndexNumber") ?: return null
        val season = ItemText.whole(item, "ParentIndexNumber")
        return when { naming && season == 0 -> "特别篇 第 $number 集"; naming && season != null && (season > 1 || everySeason) -> "第 $season 季 第 $number 集"; else -> "第 $number 集" }
    }
    /** 04, or 04–05 for a file with two. */
    fun number(item: JSONObject): String? {
        val first = ItemText.whole(item, "IndexNumber") ?: return null
        val last = ItemText.whole(item, "IndexNumberEnd")?.takeIf { it > first } ?: return String.format(Locale.ROOT, "%02d", first)
        return String.format(Locale.ROOT, "%02d–%02d", first, last)
    }
    fun progress(item: JSONObject): String = when (val state = ItemText.watched(item)) {
        Watched.Yes -> "已看完"
        is Watched.Part -> if (item.resumeTicks > 0) "已看到 " + ItemText.clock(item.resumeTicks / 1.0e7) else "已看 ${Math.round(state.fraction * 100)}%"
        else -> "未观看"
    }
    /** The length as players show it: 24:00, 1:02:10. */
    fun runtime(item: JSONObject): String? = item.runTimeTicks.takeIf { it > 0 }?.let { ItemText.clock(it / 1.0e7) }

    /** The line under the title. [count]: 2 季 or 12 集, once the whole list is known. */
    fun facts(item: JSONObject, details: MediaDetails = MediaDetails(item), count: String? = null): List<Fact> = buildList {
        fun plain(text: String?) { if (!text.isNullOrBlank()) add(Fact(text)) }
        plain(position(item))
        item.number("CommunityRating")?.takeIf { it > 0 && it <= 10 }?.let { add(Fact(String.format(Locale.ROOT, "★ %.1f", it), Kind.RATING)) }
        val length = details.runtimeSeconds?.let(ItemText::duration)
        if (item.itemType == "Episode") { plain(length); plain(ItemText.date(item.text("PremiereDate"))) }
        else {
            plain(details.productionYear?.toString()); plain(item.words("OfficialRating")); plain(count)
            if (!ItemText.isContainer(item)) plain(length)
            plain(details.genres.take(3).joinToString(" · ")); plain(item.objects("Studios").firstNotNullOfOrNull { it.words("Name") })
        }
        when (val state = ItemText.watched(item)) {
            Watched.Yes -> add(Fact(if (ItemText.isContainer(item)) "已全部看完" else "已看完", Kind.WATCHED))
            is Watched.Left -> add(Fact("${state.episodes} 集未看", Kind.LEFT))
            else -> {}
        }
    }
    /** 作品信息: name and value of each line. */
    fun rows(item: JSONObject, details: MediaDetails = MediaDetails(item)): List<Pair<String, String>> = buildList {
        details.productionYear?.let { add("年份" to it.toString()) }
        details.runtimeSeconds?.takeIf { !ItemText.isContainer(item) }?.let { add("时长" to ItemText.clock(it)) }
        if (details.genres.isNotEmpty()) add("类型" to details.genres.joinToString(" / "))
        item.text("PremiereDate")?.takeIf { it.length >= 10 }?.let { add("首播 / 上映" to it.take(10)) }
        item.objects("Studios").mapNotNull { it.words("Name") }.takeIf { it.isNotEmpty() }?.let { add("出品" to it.joinToString(" / ")) }
        item.texts("ProductionLocations").filter { it.isNotBlank() }.takeIf { it.isNotEmpty() }?.let { add("地区" to it.joinToString(" / ")) }
    }
    /** 3 / 12 集已看, for a list that is whole. */
    fun watchedCount(episodes: List<JSONObject>): String? = episodes.takeIf { it.isNotEmpty() }?.let { list -> "${list.count { it.played }} / ${list.size} 集已看" }
    /** The same for one that is only here in part, by the server's count of its [season]. */
    fun watchedCount(total: Int?, season: JSONObject?): String? {
        val left = season?.userData?.whole("UnplayedItemCount") ?: return null
        return total?.takeIf { it >= left }?.let { "${it - left} / $it 集已看" }
    }

    /** Asked before every episode of a season or a work is marked. */
    data class Question(val title: String, val text: String, val yes: String)
    fun playedQuestion(season: Boolean, played: Boolean): Question {
        val scope = if (season) "这一季" else "整部作品"
        return if (played) Question("将${scope}标为未看？", "其中每一集的观看记录都会清除。", "全部标为未看") else Question("将${scope}标为已看？", "其中每一集都会记为已看，未看完的进度也会清除。", "全部标为已看")
    }
}
