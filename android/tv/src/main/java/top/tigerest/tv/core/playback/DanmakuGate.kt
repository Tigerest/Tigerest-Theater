package top.tigerest.tv.core.playback

/**
 * Whether any comment moves over the picture now or before the next look. The danmaku layer asks for a new picture at
 * every beat of the screen as long as a film is open; on a box with four slow cores that work is only worth it while there is something to see.
 */
class DanmakuGate {
    private var starts = DoubleArray(0)
    /** The moments at which the comments of the sources in use appear, in any order. */
    fun comments(times: DoubleArray) { starts = times.copyOf().also { it.sort() } }
    /** [lifetime]: how long a comment stays; [ahead]: how far the film gets until the next look. */
    fun moves(position: Double, lifetime: Double, ahead: Double): Boolean {
        val from = position - lifetime; var low = 0; var high = starts.size
        while (low < high) { val middle = (low + high) / 2; if (starts[middle] < from) low = middle + 1 else high = middle }
        return low < starts.size && starts[low] <= position + ahead
    }
}
