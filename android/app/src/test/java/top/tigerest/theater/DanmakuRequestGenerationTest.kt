package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class DanmakuRequestGenerationTest {
    @Test fun anAccountChangeLeavesTheAutomaticMatchOfThePlayingVideoCurrent() {
        val generation = DanmakuRequestGeneration()
        val playing = generation.playbackChanged()
        val account = generation.accountToken()
        generation.accountChanged()
        assertTrue("the match of the video that is playing still counts",generation.isCurrent(playing))
        assertNotEquals("a choice made under the old account is told apart",account,generation.accountToken())
        // A choice by hand after the change still starts its own generation.
        val chosen = generation.manualSelection(playing)
        assertNotNull(chosen); assertFalse(generation.isCurrent(playing))
    }
    @Test fun anotherVideoStillVoidsTheMatchOfThePreviousOne() {
        val generation = DanmakuRequestGeneration()
        val first = generation.playbackChanged(); generation.playbackChanged()
        assertFalse(generation.isCurrent(first)); assertNull(generation.manualSelection(first))
    }
}
