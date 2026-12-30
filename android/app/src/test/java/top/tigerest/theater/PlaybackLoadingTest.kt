package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class PlaybackLoadingTest {
    @Test fun openingWaitsForPlaybackReadyEvenWhenInitialCacheIsEmptyOrPauseChanges() {
        val state = PlaybackState()
        assertFalse(state.loading)
        val generation = state.begin("video")
        assertTrue(state.loading)
        state.buffering(generation, false)
        state.update(generation, 0.0, true, 1.0)
        assertTrue("a pause or initial cache event is not the first rendered frame", state.loading)
        state.ready(generation)
        assertFalse(state.loading)
    }

    @Test fun theBeginningOfAFilmThatGoesOnElsewhereIsNotItsFirstPicture() {
        val state = PlaybackState()
        val generation = state.begin("video")
        state.startJump(generation, true)
        assertFalse("the picture of the file's beginning", state.ready(generation)); assertTrue(state.opening)
        state.startJump(generation, false)
        assertTrue(state.ready(generation)); assertFalse(state.opening)
        // Another film starts without what the last one left.
        state.startJump(generation, true); val next = state.begin("next")
        assertFalse(state.ready(generation)); assertTrue(state.opening); assertTrue(state.ready(next)); assertFalse(state.opening)
    }

    @Test fun aRefusedJumpEndsTheWaitAndASlowOneDoesNot() {
        val state = PlaybackState(); var generation = state.begin("a stream that cannot jump"); state.startJump(generation, true); state.ready(generation)
        assertTrue("nothing has begun for a while", state.startRefused()); assertFalse(state.opening); assertFalse("only once", state.startRefused())
        generation = state.begin("a slow server"); state.startJump(generation, true); assertFalse(state.ready(generation))
        // The jump has begun after all; its picture is still on the way when the time is up.
        state.startJump(generation, false); assertFalse("the picture of the beginning is still not the one", state.startRefused()); assertTrue(state.opening)
        assertTrue(state.ready(generation)); assertFalse(state.opening)
        state.startJump(generation, true); state.end(generation); assertFalse("it was stopped meanwhile", state.startRefused())
    }

    @Test fun realBufferingShowsAfterReadyButUserPauseHidesIt() {
        val state = PlaybackState()
        val generation = state.begin("video")
        state.ready(generation)
        state.buffering(generation, true)
        assertTrue(state.loading)
        state.update(generation, 12.0, true, 1.0)
        assertFalse("paused playback must not look stalled", state.loading)
        state.update(generation, 12.0, false, 1.0)
        assertTrue(state.loading)
        state.buffering(generation, false)
        assertFalse(state.loading)
    }

    @Test fun aSlowJumpShowsLoadingUntilItsPictureIsThereEvenWhilePaused() {
        val state = PlaybackState()
        val generation = state.begin("video")
        state.ready(generation)
        // mpv reports no paused-for-cache for a video its viewer has paused.
        state.update(generation, 12.0, true, 1.0)
        assertFalse(state.loading)
        state.seeking(generation, true)
        assertTrue(state.loading)
        state.seeking(generation - 1, false); assertTrue("another item's jump ends nothing", state.loading)
        state.seeking(generation, false); assertFalse(state.loading)
        state.seeking(generation, true)
        val next = state.begin("next"); state.ready(next); assertFalse("a new item starts without a jump", state.loading)
        state.seeking(next, true); assertTrue(state.end(next)); assertFalse(state.loading)
        state.seeking(next, true); assertFalse("a stopped player waits for nothing", state.loading)
    }

    @Test fun stoppedOrFailedSessionHidesLoadingAndIgnoresLateEvents() {
        val state = PlaybackState()
        val generation = state.begin("unreachable")
        assertTrue(state.loading)
        assertTrue(state.end(generation))
        state.buffering(generation, true)
        state.ready(generation)
        assertFalse(state.loading)
    }

    @Test fun replacingVideoRejectsOldReadinessAndCacheEvents() {
        val state = PlaybackState()
        val old = state.begin("old")
        val current = state.begin("new")
        state.ready(old)
        state.buffering(old, false)
        assertTrue(state.loading)
        state.ready(current)
        state.buffering(old, true)
        assertFalse(state.loading)
    }
}
