package top.tigerest.tv.core.playback

/** How much of the film mpv may keep in memory. The setting speaks for a phone or a computer; a box with one gigabyte ends the app long before it has kept that much. */
object CacheBudget {
    data class Bytes(val ahead: Long, val behind: Long)
    fun of(settingMb: Double, memoryMb: Long): Bytes {
        val most = when { memoryMb <= 1300 -> 40L; memoryMb <= 2300 -> 90L; memoryMb <= 3300 -> 200L; else -> 500L }
        val ahead = minOf(settingMb.toLong().coerceAtLeast(10), most)
        // Enough to go back ten seconds without asking the server again.
        return Bytes(ahead shl 20, (ahead / 3).coerceIn(8, 50) shl 20)
    }
}
