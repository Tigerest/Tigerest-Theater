package top.tigerest.theater

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionClockTest {
    private val clock = SessionClock()
    private fun heard(status: Int, positionMs: Long, now: Long, speed: Double = 1.0) = clock.news(SessionClock.Report(status,positionMs,speed),status == PLAYING,now)
    @Test fun playingOnIsNoNews() {
        assertTrue(heard(PLAYING,0,1000))
        // Two hours at 30 frames a second, each up to 60 ms late.
        assertEquals(0,(1..216_000).count { frame -> val time = frame*1000L/30; heard(PLAYING,time,1000+time+frame%7*10) })
    }
    @Test fun aFasterVideoRunsOnAtItsSpeed() {
        assertTrue(heard(PLAYING,0,0)); assertTrue(heard(PLAYING,10_000,10_000,2.0))
        assertFalse(heard(PLAYING,30_000,20_000,2.0))
        assertTrue("the old speed again",heard(PLAYING,30_000,20_000))
    }
    @Test fun aJumpIsNews() {
        assertTrue(heard(PLAYING,0,0)); assertTrue(heard(PLAYING,90_000,1000)); assertFalse(heard(PLAYING,91_000,2000))
        assertTrue("back",heard(PLAYING,81_000,2000))
    }
    @Test fun aStallIsNewsOnceItShows() {
        assertTrue(heard(PLAYING,0,0))
        assertFalse(heard(PLAYING,1000,1400)); assertTrue(heard(PLAYING,2000,2700)); assertFalse(heard(PLAYING,3000,3700))
    }
    @Test fun aPausedVideoStandsStill() {
        assertTrue(heard(PLAYING,0,0)); assertTrue(heard(PAUSED,5000,5000))
        assertFalse(heard(PAUSED,5000,600_000))
        assertTrue("a small step while paused",heard(PAUSED,5040,600_000))
        assertTrue(heard(PLAYING,5040,700_000)); assertTrue(heard(STOPPED,5040,700_000)); assertFalse(heard(STOPPED,5040,900_000))
    }
    private companion object { const val STOPPED = 1; const val PAUSED = 2; const val PLAYING = 3 }
}
