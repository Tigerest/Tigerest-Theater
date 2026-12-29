package top.tigerest.tv.core

import org.json.JSONObject

/** Favorite and watched marks, and what they do to the series and seasons above. As TVAppModel.changeUserData and applyUserData of the Apple TV client. */
object Marks {
    /**
     * An item's user data after the server answered [reply] to a mark. Only the fields the mark is about are taken: the
     * rest may have changed while the request was out. A count of unwatched episodes that is no longer known goes.
     */
    fun played(before: JSONObject?, reply: JSONObject?, played: Boolean, container: Boolean): JSONObject = (before ?: JSONObject()).with(
        "PlayCount" to (reply?.opt("PlayCount") ?: before?.opt("PlayCount")), "LastPlayedDate" to (reply?.opt("LastPlayedDate") ?: before?.opt("LastPlayedDate")),
        "Played" to played, "PlaybackPositionTicks" to 0, "PlayedPercentage" to null, "UnplayedItemCount" to if (container && played) 0 else null)
    fun favorite(before: JSONObject?, favorite: Boolean): JSONObject = (before ?: JSONObject()).with("IsFavorite" to favorite)

    /** How many episodes more are unwatched when an item's record goes from [before] to [after]; for a season by its count. */
    fun difference(item: JSONObject, after: JSONObject): Int {
        if (!ItemText.isContainer(item)) return (if (item.played) 1 else 0) - (if (after.flag("Played") == true) 1 else 0)
        val before = unwatched(item.userData); val now = unwatched(after)
        return if (before == null || now == null) 0 else now - before
    }
    private fun unwatched(data: JSONObject?) = data?.whole("UnplayedItemCount") ?: 0.takeIf { data?.flag("Played") == true }
    /** The series or season above, with [difference] more episodes unwatched. An unknown count stays unknown. */
    fun counted(parent: JSONObject, difference: Int): JSONObject {
        if (difference == 0) return parent
        val left = ((unwatched(parent.userData) ?: return parent) + difference).coerceAtLeast(0)
        return parent.with("UserData" to (parent.userData ?: JSONObject()).with("UnplayedItemCount" to left, "Played" to (left == 0)))
    }
}

/** Whether the server knows what this television reported. A port of AppleCore/Emby/EpisodeProgress.swift. */
object EpisodeProgress {
    fun serverCaughtUp(server: JSONObject?, local: JSONObject?, reportedAt: Long): Boolean {
        fun ticks(value: JSONObject?) = value?.number("PlaybackPositionTicks") ?: 0.0
        fun played(value: JSONObject?) = value?.flag("Played") == true
        if (Math.abs(ticks(server) - ticks(local)) < 10_000_000 && played(server) == played(local)) return true
        return (lastPlayed(server?.text("LastPlayedDate")) ?: return false) > reportedAt
    }
    /** Emby's dates are UTC with up to seven digits of a second: the second is enough. */
    fun lastPlayed(value: String?): Long? = value?.takeIf { it.length >= 19 }?.let { HomeData.stamp(it.take(19) + "Z") }?.takeIf { it > 0 }
}

/**
 * What changed on this television and may not be in the server's next answer: a reading that was out meanwhile, or one
 * right after the player's last report, still has the old state. Shown until the server has caught up.
 */
class LocalMarks(private val now: () -> Long = System::currentTimeMillis) {
    private class Mark(val data: JSONObject, val at: Long)
    private val marks = HashMap<String, Mark>()
    /** Something was not seen on the server yet. */
    val waiting get() = marks.isNotEmpty()
    fun put(id: String, userData: JSONObject) { marks[id] = Mark(userData, now()) }
    fun settled(item: JSONObject): JSONObject {
        val mark = marks[item.itemId] ?: return item
        // A favorite has no date to compare: after a while the server is right about it.
        val favorite = item.favorite == (mark.data.flag("IsFavorite") == true) || now() - mark.at > FAVORITE
        val caughtUp = EpisodeProgress.serverCaughtUp(item.userData, mark.data, mark.at)
        if (caughtUp && favorite) { marks.remove(item.itemId); return item }
        return item.with("UserData" to if (caughtUp) (item.userData ?: JSONObject()).with("IsFavorite" to mark.data.flag("IsFavorite")) else mark.data)
    }
    private companion object { const val FAVORITE = 15_000L }
}
