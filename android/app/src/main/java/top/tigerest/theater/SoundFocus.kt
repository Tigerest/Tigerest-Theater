package top.tigerest.theater

import android.media.AudioManager

/**
 * What another app's use of the sound does to the player. Android turns this app's sound down by itself for a
 * short voice (a navigation hint) without telling it, so everything that arrives here means: be quiet.
 */
class SoundFocus {
    // Paused for something that ends by itself, such as a call: the video goes on after it.
    private var resume = false

    /** The sound went to another app. True: pause. Taken for good, the video waits for its viewer. */
    fun lost(change: Int, playing: Boolean): Boolean {
        if (change == AudioManager.AUDIOFOCUS_LOSS) resume = false
        else if (playing) resume = true
        return playing
    }
    /** The sound is back. True: go on. */
    fun gained(): Boolean = resume.also { resume = false }
    /** The viewer played or paused, or left the player: nothing goes on by itself. */
    fun settled() { resume = false }
}
