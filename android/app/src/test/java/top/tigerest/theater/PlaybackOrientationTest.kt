package top.tigerest.theater

import android.content.pm.ActivityInfo.*
import org.junit.Assert.*
import org.junit.Test

class PlaybackOrientationTest {
    private val phone = 411
    private val unfolded = 847
    @Test fun phoneTurnsToLandscapeWhileAVideoPlays() {
        val orientation = PlaybackOrientation()
        assertNull(orientation.requested(phone))
        orientation.begin()
        // The sensor variant: not bound by the rotation lock, and it only swaps the landscape side.
        assertEquals(SCREEN_ORIENTATION_SENSOR_LANDSCAPE,orientation.requested(phone))
        orientation.end()
        assertNull(orientation.requested(phone))
    }
    @Test fun buttonTurnsBothWaysAndLastsThroughTheNextEpisode() {
        val orientation = PlaybackOrientation()
        orientation.begin(); orientation.turn(false)
        assertEquals(SCREEN_ORIENTATION_PORTRAIT,orientation.requested(phone))
        orientation.begin(); orientation.picture(false)
        assertEquals(SCREEN_ORIENTATION_PORTRAIT,orientation.requested(phone))
        orientation.turn(true)
        assertEquals(SCREEN_ORIENTATION_SENSOR_LANDSCAPE,orientation.requested(phone))
    }
    @Test fun nextPlaybackForgetsTheChoice() {
        val orientation = PlaybackOrientation()
        orientation.begin(); orientation.turn(false); orientation.end(); orientation.begin()
        assertEquals(SCREEN_ORIENTATION_SENSOR_LANDSCAPE,orientation.requested(phone))
    }
    @Test fun uprightVideoStaysUprightUnlessTheViewerTurnsIt() {
        val orientation = PlaybackOrientation()
        orientation.begin(); orientation.picture(true)
        assertEquals(SCREEN_ORIENTATION_PORTRAIT,orientation.requested(phone))
        orientation.turn(true)
        assertEquals(SCREEN_ORIENTATION_SENSOR_LANDSCAPE,orientation.requested(phone))
    }
    @Test fun largeScreenIsLeftToTheSystemUntilTheButtonIsUsed() {
        val orientation = PlaybackOrientation()
        orientation.begin()
        assertNull(orientation.requested(unfolded))
        // Folding the phone mid-video makes it a phone again.
        assertEquals(SCREEN_ORIENTATION_SENSOR_LANDSCAPE,orientation.requested(phone))
        orientation.turn(false)
        assertEquals(SCREEN_ORIENTATION_PORTRAIT,orientation.requested(unfolded))
    }
    @Test fun nothingOutsidePlaybackCounts() {
        val orientation = PlaybackOrientation()
        // A song's cover art has a shape, too.
        orientation.turn(false); orientation.picture(true); orientation.begin()
        assertEquals(SCREEN_ORIENTATION_SENSOR_LANDSCAPE,orientation.requested(phone))
    }
    @Test fun pictureShapeCountsTheRotationInTheFile() {
        assertFalse(PlaybackContract.isPortrait(16.0/9,0))
        assertTrue(PlaybackContract.isPortrait(9.0/16,0))
        // A phone clip: stored sideways with a quarter turn.
        assertTrue(PlaybackContract.isPortrait(16.0/9,90)); assertTrue(PlaybackContract.isPortrait(16.0/9,270))
        assertFalse(PlaybackContract.isPortrait(16.0/9,180))
        assertFalse(PlaybackContract.isPortrait(1.0,0)); assertFalse(PlaybackContract.isPortrait(0.0,0)); assertFalse(PlaybackContract.isPortrait(0.0,90))
    }
}
