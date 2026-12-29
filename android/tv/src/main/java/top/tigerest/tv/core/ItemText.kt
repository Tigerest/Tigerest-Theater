package top.tigerest.tv.core

import org.json.JSONObject
import java.util.Locale

/** How far an item is watched, from the server's user data. */
sealed interface Watched {
    data object No : Watched
    data object Yes : Watched
    data class Part(val fraction: Double) : Watched
    /** A series or season with this many episodes left. */
    data class Left(val episodes: Int) : Watched
}

/** The words for an item on the screen; matching and reporting read the item's own Name. A port of TVMedia and TVDetailText of the Apple TV client. */
object ItemText {
    fun title(item: JSONObject): String = EpisodeTitle.displayName(item)?.takeIf { it.isNotBlank() } ?: "未命名媒体"
    fun plain(html: String): String = html.replace(Regex("<[^>]*>"), " ").replace("&nbsp;", " ").replace("&quot;", "\"").replace("&#39;", "'").replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&").replace(Regex("\\s+"), " ").trim()
    fun isContainer(item: JSONObject) = item.flag("IsFolder") == true || item.itemType in setOf("CollectionFolder", "UserView", "Folder", "BoxSet", "Series", "Season")
    /** S01E04. */
    fun episodeLabel(item: JSONObject): String? {
        if (item.itemType != "Episode") return null
        val season = whole(item, "ParentIndexNumber") ?: return null; val episode = whole(item, "IndexNumber") ?: return null
        return String.format(Locale.ROOT, "S%02dE%02d", season, episode)
    }
    /** Under a poster: the series and the episode, else the year and the length. */
    fun subtitle(item: JSONObject): String {
        episodeLabel(item)?.let { return listOfNotNull(item.words("SeriesName"), it).joinToString(" · ") }
        return listOfNotNull(whole(item, "ProductionYear")?.toString(), (item.runTimeTicks / 10_000_000L).takeIf { it >= 60 }?.let { "${it / 60} 分钟" }).joinToString(" · ")
    }
    fun watched(item: JSONObject): Watched {
        val data = item.userData
        if (data?.flag("Played") == true) return Watched.Yes
        if (isContainer(item)) return data?.number("UnplayedItemCount")?.toInt()?.coerceAtMost(99_999)?.takeIf { it > 0 }?.let { Watched.Left(it) } ?: Watched.No
        data?.number("PlayedPercentage")?.takeIf { it > 0 && it < 100 }?.let { return Watched.Part(it / 100) }
        if (item.resumeTicks > 0 && item.runTimeTicks > 0) return Watched.Part((item.resumeTicks.toDouble() / item.runTimeTicks).coerceAtMost(.99))
        return Watched.No
    }
    /** 24:00, 1:02:10. */
    fun clock(seconds: Double): String {
        val total = if (seconds.isFinite()) seconds.coerceIn(0.0, 600_000_000.0).toLong() else 0
        return if (total >= 3600) String.format(Locale.ROOT, "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) else String.format(Locale.ROOT, "%d:%02d", total / 60, total % 60)
    }
    /** 45 分钟, 1 小时 50 分钟. */
    fun duration(seconds: Double): String? {
        if (!seconds.isFinite() || seconds < 60) return null
        val minutes = (seconds.coerceAtMost(6_000_000.0) / 60).toInt()
        return if (minutes >= 60) "${minutes / 60} 小时" + (if (minutes % 60 > 0) " ${minutes % 60} 分钟" else "") else "$minutes 分钟"
    }
    /** 2023 年 9 月 29 日, from the date part of the server's timestamp. */
    fun date(value: String?): String? {
        val parts = Regex("^(\\d{4})-(\\d{2})-(\\d{2})").find(value.orEmpty())?.groupValues?.drop(1)?.map { it.toInt() } ?: return null
        return if (parts[0] > 0 && parts[1] in 1..12 && parts[2] in 1..31) "${parts[0]} 年 ${parts[1]} 月 ${parts[2]} 日" else null
    }
    fun whole(item: JSONObject, field: String): Int? = item.number(field)?.takeIf { it in 0.0..9999.0 && it == Math.rint(it) }?.toInt()
}
