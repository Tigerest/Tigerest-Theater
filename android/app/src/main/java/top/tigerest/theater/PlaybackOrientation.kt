package top.tigerest.theater

import android.content.pm.ActivityInfo

/**
 * Which way the screen is turned while a video plays. A phone turns to landscape by itself;
 * the player's button turns it either way on any screen. Both go before the system's rotation
 * lock, and tilting the phone only picks which landscape side is up.
 */
class PlaybackOrientation {
    private var playing = false
    private var portraitPicture = false
    private var chosenLandscape: Boolean? = null

    fun begin() { playing = true }
    /** The next playback starts in landscape again. */
    fun end() { playing = false; portraitPicture = false; chosenLandscape = null }
    /** The shape of the playing video: one filmed upright stays upright unless the viewer turned it. */
    fun picture(portrait: Boolean) { if(playing) portraitPicture = portrait }
    /** The button; the choice lasts through the following episodes. */
    fun turn(landscape: Boolean) { if(playing) chosenLandscape = landscape }
    /** What to request from Android, or null while the system decides. A tablet or an unfolded phone is left alone until the button is used. */
    fun requested(smallestWidthDp: Int): Int? {
        if(!playing) return null
        val landscape = chosenLandscape ?: if(smallestWidthDp < TABLET_DP) !portraitPicture else return null
        return if(landscape) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
    }
    private companion object { const val TABLET_DP = 600 }
}
