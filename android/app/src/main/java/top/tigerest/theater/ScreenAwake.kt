package top.tigerest.theater

/** Whether the player keeps the screen on. */
enum class ScreenAwake {
    /** The phone's own screen timeout counts. */
    OFF,
    /** Paused on the full screen: on for [PAUSED_MS], then as long as a room keeps this viewer waiting. */
    PAUSED,
    ON;
    companion object {
        const val PAUSED_MS = 120_000L
        /** [player]: the player has the screen. A paused small window lies over something else, which decides for itself. */
        fun of(player: Boolean, small: Boolean, playing: Boolean) = if (!player) OFF else if (playing) ON else if (small) OFF else PAUSED
    }
}
