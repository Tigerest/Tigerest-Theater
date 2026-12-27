package top.tigerest.theater

import android.media.AudioManager
import org.junit.Assert.*
import org.junit.Test

class SoundFocusTest {
    @Test fun aCallPausesAndTheVideoGoesOnAfterIt() {
        for (change in listOf(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)) {
            val sound = SoundFocus()
            assertTrue(sound.lost(change, true))
            assertTrue(sound.gained())
            assertFalse("once", sound.gained())
        }
    }

    @Test fun aVideoThatWasPausedStaysPaused() {
        val sound = SoundFocus()
        assertFalse(sound.lost(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, false))
        assertFalse(sound.gained())
    }

    @Test fun anotherPlayerTakesTheSoundForGood() {
        val sound = SoundFocus()
        assertTrue(sound.lost(AudioManager.AUDIOFOCUS_LOSS, true))
        assertFalse(sound.gained())
        // A call first, then another app's film: that one is not over when the call is.
        assertTrue(sound.lost(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, true))
        assertFalse(sound.lost(AudioManager.AUDIOFOCUS_LOSS, false))
        assertFalse(sound.gained())
    }

    @Test fun nothingGoesOnByItselfAfterTheViewerDecidedOrLeft() {
        val sound = SoundFocus()
        sound.lost(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, true)
        sound.settled()
        assertFalse("the call ended while the app was in the background", sound.gained())
    }

    @Test fun aSecondInterruptionKeepsThePromiseOfTheFirst() {
        val sound = SoundFocus()
        sound.lost(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, true)
        assertFalse(sound.lost(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, false))
        assertTrue(sound.gained())
    }
}
