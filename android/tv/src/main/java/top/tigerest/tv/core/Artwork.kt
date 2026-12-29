package top.tigerest.tv.core

import org.json.JSONObject

/** Which of an item's pictures to show where. */
data class Artwork(val itemId: String, val type: String, val index: Int?, val tag: String) {
    /** The widths are for a 1080p screen; a television box has little memory for pictures. */
    enum class Purpose(val maxWidth: Int) { HERO(1280), POSTER(320), COVER(480), DETAIL(1280) }
    companion object {
        fun select(item: JSONObject, purpose: Purpose): Artwork? {
            val id = item.text("Id") ?: return null
            fun image(type: String) = item.child("ImageTags")?.words(type)?.let { Artwork(id, type, null, it) }
            val own = item.texts("BackdropImageTags").firstOrNull()?.takeIf { it.isNotEmpty() }?.let { Artwork(id, "Backdrop", 0, it) }
            val parent = item.text("ParentBackdropItemId")?.let { owner -> item.texts("ParentBackdropImageTags").firstOrNull()?.takeIf { it.isNotEmpty() }?.let { Artwork(owner, "Backdrop", 0, it) } }
            return when (purpose) {
                Purpose.POSTER -> image("Primary") ?: own ?: parent ?: image("Thumb")
                Purpose.COVER -> image("Thumb") ?: image("Primary") ?: own ?: parent
                Purpose.HERO -> own ?: parent ?: image("Thumb") ?: image("Primary")
                // The top of a work's page: an episode's own still, a work's backdrop. A poster is never stretched across it.
                Purpose.DETAIL -> if (item.itemType == "Episode") image("Primary") ?: image("Thumb") ?: parent ?: own else own ?: parent ?: image("Thumb")
            }
        }
        /** The poster of the series an episode belongs to. */
        fun seriesPoster(item: JSONObject): Artwork? {
            val series = item.text("SeriesId") ?: return null
            return item.words("SeriesPrimaryImageTag")?.let { Artwork(series, "Primary", null, it) }
        }
    }
}

/** What 继续观看 on a series or season page plays, from its episodes in order. */
object NextEpisode {
    data class Choice(val episode: JSONObject, /** Something in the list was watched, in full or in part. */ val started: Boolean)
    /** A real (not virtual) episode with an id the server takes. */
    fun isPlayable(item: JSONObject) = item.itemType == "Episode" && item.text("LocationType") != "Virtual" && EmbyRules.isId(item.text("Id"))
    /** The first episode stopped midway; else the first unwatched one after the last watched; else the first unwatched; null once all are watched. */
    fun pick(episodes: List<JSONObject>): Choice? {
        val playable = episodes.filter(::isPlayable)
        playable.firstOrNull { !it.played && it.resumeTicks > 0 }?.let { return Choice(it, true) }
        val last = playable.indexOfLast { it.played }
        val next = playable.drop(last + 1).firstOrNull { !it.played } ?: playable.firstOrNull { !it.played } ?: return null
        return Choice(next, last >= 0)
    }
}
