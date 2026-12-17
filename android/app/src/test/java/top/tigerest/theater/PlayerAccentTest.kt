package top.tigerest.theater

import org.junit.Assert.assertEquals
import org.junit.Test

class PlayerAccentTest {
    private fun hex(color: Int) = "#%06X".format(color and 0xFFFFFF)

    // Expected values come from native/nativeshell.js tigerestAccentTone, so the player
    // and the pages draw one colour.
    @Test fun liftsAsThePagesDo() {
        val cases = mapOf(
            "#FFB638" to "#FFB638", "#5cdec6" to "#5CDEC6", "#000000" to "#A2A2A2", "#1A1A40" to "#A4A4CA",
            "#800000" to "#FE7E7E", "#336699" to "#75A8DB", "#FFFFFF" to "#FFFFFF", "#0000FF" to "#9C9CFF")
        for ((chosen, drawn) in cases) assertEquals(chosen, drawn, hex(PlayerAccent.of(chosen)))
    }

    @Test fun anythingElseIsTheDefault() {
        for (value in listOf(null, "", "#123", "not a colour", "#FFB638;x", "url(#a)", " #12345G"))
            assertEquals(value.toString(), PlayerAccent.DEFAULT, PlayerAccent.of(value))
        assertEquals(0xFF, PlayerAccent.of("#5CDEC6") ushr 24)
    }

    @Test fun rippleKeepsTheColourAtAQuarter() {
        assertEquals(0x40FFB638, PlayerAccent.ripple(PlayerAccent.DEFAULT))
    }
}
