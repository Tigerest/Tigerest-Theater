package top.tigerest.tv.core

import org.json.JSONObject

/**
 * What the screen calls an episode. One the server has not identified is called by its file name; its title, if it has
 * one, stands behind the number and before the release. A port of `episodeTitle` in native/homeGallery.js: change one
 * side only together with the other, then run apple/tools/episode_title_cases.cjs again (EpisodeTitleTest reads its cases).
 */
object EpisodeTitle {
    /** An item's name for showing only; danmaku, reports and searches read its own Name. An unnamed episode is 第 N 集. */
    fun displayName(item: JSONObject): String? {
        val name = item.text("Name")
        val number = small(item, "IndexNumber")
        if (item.itemType != "Episode" || number == null) return name
        val title = of(item)
        if (title.isEmpty()) return "第 $number${small(item, "IndexNumberEnd")?.takeIf { it > number }?.let { "–$it" } ?: ""} 集"
        return if (title == spaces.replace(outerSpace.replace(name.orEmpty(), ""), " ")) name else title
    }
    private fun small(item: JSONObject, field: String) = item.whole(field)?.takeIf { it in 0..9999 }

    /** Empty when the name holds nothing but the number. */
    fun of(item: JSONObject): String {
        val name = outerSpace.replace(databaseId.replace(item.text("Name").orEmpty(), " "), "")
        val file = numbered.find(name); val number = item.number("IndexNumber")
        if (file == null || number == null || file.groupValues[2].toDouble() != number || !sameSeason(file.groupValues[1], item.number("ParentIndexNumber"))) return spaces.replace(name, " ")
        var rest = bracketed.replace(extension.replace(file.groupValues[3], ""), " ")
        if (!space.containsMatchIn(outerSpace.replace(rest, ""))) rest = dots.replace(rest, " ")
        release.find(rest)?.let { rest = rest.substring(0, it.range.first) }
        rest = edges.replace(rest, "")
        counted.find(rest)?.takeIf { it.groupValues[1].toDouble() == number }?.let { rest = edges.replace(rest.substring(it.value.length), "") }
        return spaces.replace(rest, " ")
    }
    /** An episode whose season is not known goes by its number alone. */
    private fun sameSeason(named: String, season: Double?) = season == null || season != Math.rint(season) || named.toDouble() == season

    // \s of JavaScript also takes the wide spaces; Java's does not without this class.
    private const val S = "[\\s\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000\\ufeff]"
    private const val IN = "\\s\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000\\ufeff"
    private fun pattern(text: String) = Regex(text, RegexOption.IGNORE_CASE)
    private val databaseId = pattern("[\\[{(]$S*(?:tmdb|tvdb|imdb)(?:id)?$S*[=-][^\\]})]*[\\]})]")
    private val numbered = pattern("(?:^|[^a-z0-9])S([0-9]{1,3})[ ._-]*E([0-9]{1,4})(?![0-9])(.*)\\z")
    private val extension = pattern("\\.(?:mkv|mp4|m4v|avi|ts|m2ts|mov|wmv|flv|webm|strm|iso)\\z")
    private val bracketed = pattern("\\[[^\\]]*\\]|\\{[^}]*\\}")
    private val release = pattern("(?:^|[^a-z0-9])(?:[0-9]{3,4}[pi]|[248]k|uhd|web[ .-]?(?:dl|rip)|blu-?ray|bd(?:rip|remux)?|dvd(?:rip)?|hdtv|remux|[xh][ .]?26[45]|hevc|avc|av1|aac|flac|hdr(?:10)?|(?:8|10)bit)(?![a-z0-9])")
    private val counted = pattern("^第$S*([0-9]+)$S*[集话話]")
    private val edges = pattern("^[$IN._–—-]+|[$IN._–—-]+\\z")
    private val outerSpace = pattern("^$S+|$S+\\z")
    private val dots = Regex("[._]"); private val space = Regex(S); private val spaces = Regex("$S{2,}")
}
