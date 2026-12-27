package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class ScreenAwakeTest {
    @Test fun theScreenStaysOnForAPlayingVideoOnly() {
        assertEquals(ScreenAwake.ON, ScreenAwake.of(player = true, small = false, playing = true))
        assertEquals(ScreenAwake.PAUSED, ScreenAwake.of(player = true, small = false, playing = false))
        assertEquals(ScreenAwake.OFF, ScreenAwake.of(player = false, small = false, playing = true))
        assertTrue("time to come back from the kitchen, not a whole night", ScreenAwake.PAUSED_MS in 60_000L..180_000L)
    }

    @Test fun aPausedSmallWindowLeavesTheScreenToWhatLiesBehindIt() {
        assertEquals(ScreenAwake.ON, ScreenAwake.of(player = true, small = true, playing = true))
        assertEquals(ScreenAwake.OFF, ScreenAwake.of(player = true, small = true, playing = false))
    }
}
