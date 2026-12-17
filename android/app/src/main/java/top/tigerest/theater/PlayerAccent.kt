package top.tigerest.theater

// The accent the pages use (Settings > 主题色) for the native player: progress, the loading
// spinner, the press ripple and the skip-intro outline. A colour too dark for the dark
// panels is lifted as the pages lift it (native/nativeshell.js tigerestAccentTone), so the
// page and the player draw the same colour. Anything but #RRGGBB is the default orange.
object PlayerAccent {
    const val DEFAULT = 0xFFFFB638.toInt()
    private val HEX = Regex("^#[0-9A-Fa-f]{6}$")

    fun of(value: String?): Int {
        val text = value?.trim().orEmpty()
        if (!HEX.matches(text)) return DEFAULT
        var channels = IntArray(3) { text.substring(1 + it * 2, 3 + it * 2).toInt(16) }
        var step = 0
        while (step < 64 && luminance(channels) < .36) { channels = IntArray(3) { minOf(255, channels[it] + 6) }; step++ }
        return (0xFF shl 24) or (channels[0] shl 16) or (channels[1] shl 8) or channels[2]
    }

    // The same colour at a quarter strength, for a press ripple.
    fun ripple(color: Int) = (color and 0x00FFFFFF) or (0x40 shl 24)

    private fun luminance(channels: IntArray): Double {
        val weights = doubleArrayOf(.2126, .7152, .0722)
        return channels.indices.sumOf { index ->
            val c = channels[index] / 255.0
            (if (c <= .04045) c / 12.92 else Math.pow((c + .055) / 1.055, 2.4)) * weights[index]
        }
    }
}
