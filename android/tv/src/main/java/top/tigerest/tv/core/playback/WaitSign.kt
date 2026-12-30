package top.tigerest.tv.core.playback

/**
 * What the viewer reads while no picture is there, or none that moves: at first only that it is on its way, after some
 * seconds what it waits for, and at last what to do about it. A wait for data or for a jump that is over in a moment
 * shows nothing.
 */
class WaitSign {
    enum class What(val text: String, val first: Boolean = false) {
        /** The server is asked for the file. */
        SERVER("正在加载", true),
        /** The player reads the beginning of the file. */
        FILE("正在加载", true),
        /** The file is open and goes to where it was left. */
        PLACE("正在加载", true),
        /** Everything is there but the first picture. */
        PICTURE("正在加载", true),
        JUMP("正在跳转…"), DATA("正在缓冲…"), NEXT("正在准备下一集…"),
    }
    data class Words(val text: String, val note: String?)

    private var what: What? = null
    /** Since when there is something to wait for at all, and since when for this. */
    private var since = 0L; private var stepSince = 0L
    private val took = LinkedHashMap<What, Long>()
    /** How long the steps of the last opening took, for the diagnostics. */
    val steps: List<Pair<String, Long>> get() = took.map { it.key.name.lowercase() to it.value }
    /** The same with the step it is still at. */
    fun steps(now: Long) = steps + listOfNotNull(what?.takeIf { it.first }?.let { it.name.lowercase() to now - stepSince })

    /** [place]: where the film goes to, in words. [percent]: how much of the data it needs is there. [dry]: next to nothing is, so that it cannot be the decoder; asked only when it is said, for the player answers slowly while it opens the decoder. */
    fun look(now: Long, what: What?, place: String? = null, percent: Int? = null, dry: () -> Boolean = { false }): Words? {
        val before = this.what; this.what = what
        if (before != null && before.first && before != what) took[before] = (took[before] ?: 0) + now - stepSince
        if (what?.first == true && before?.first != true) took.clear()
        if (what == null) return null
        // The steps of opening a film are one wait; whatever comes before or after them is another one.
        if (before == null || what.first != before.first) since = now
        if (before != what) stepSince = now
        val waited = now - since
        if (!what.first && waited < MOMENT_MS) return null
        val note = when { now - stepSince >= LONG_MS -> long(what, dry); waited >= SOON_MS -> soon(what, place, dry); else -> null }
        return Words(if (what == What.DATA && percent != null && percent in 1..99) "${what.text} $percent%" else what.text, note)
    }
    private fun soon(what: What, place: String?, dry: () -> Boolean) = when (what) {
        What.SERVER -> "正在等服务器回应"
        What.FILE -> "正在等服务器送来影片的开头"
        What.PLACE -> if (place == null) "正在跳到上次看到的地方" else "正在跳到上次看到的 $place"
        What.PICTURE -> if (dry()) "影片已经打开，正在等服务器送来画面的数据" else "影片已经打开，正在等第一个画面"
        What.JUMP -> "正在等这个位置的数据"
        What.DATA -> "影片的数据来得比播放慢"
        What.NEXT -> null
    }
    private fun long(what: What, dry: () -> Boolean) = when (what) {
        What.SERVER -> "服务器很久没有回应。可以再等等，或者按返回键退出"
        What.FILE -> "影片的数据来得很慢，请检查网络和服务器。可以再等等，或者按返回键退出"
        What.PLACE, What.JUMP -> "这个位置的数据来得很慢，请检查网络和服务器"
        What.PICTURE -> if (dry()) "画面的数据来得很慢，请检查网络和服务器" else "第一个画面还没有出来，这台设备解码这个视频可能很吃力"
        What.DATA -> "数据来得很慢，请检查网络和服务器"
        What.NEXT -> null
    }
    companion object {
        const val MOMENT_MS = 400L; const val SOON_MS = 4000L; const val LONG_MS = 15_000L
        /** A film that should run and has not moved for so long waits for something, whether the player says so or not. */
        const val STILL_MS = 1500L
        /** Less than so many seconds of the film in memory is next to nothing. */
        const val DRY_SECONDS = 1.0
    }
}
