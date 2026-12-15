package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class DanmakuLanesTest {
    private fun at(time: Double,mode: Int) = DanmakuComment(time,"弹幕",mode,0xffffff) to time
    @Test fun bottomCommentsScrollInTheScrollingLanesInsteadOfCoveringSubtitles() {
        assertTrue(DanmakuLanes.scrolls(4)); assertTrue(DanmakuLanes.scrolls(1)); assertFalse(DanmakuLanes.scrolls(5))
        // A scrolling comment, a bottom one and a top one at the same moment: the bottom one takes the
        // next scrolling lane (no lanes of its own at the bottom of the picture), the top one its own first lane.
        assertArrayEquals(intArrayOf(0,1,0),DanmakuLanes.assign(listOf(at(0.0,1),at(0.0,4),at(0.0,5)),rows = 3,duration = 10.0))
    }
    @Test fun aBottomCommentStaysAsLongAsAScrollingOne() {
        // With one lane, a bottom comment at 0 holds it for the whole scroll time, not the 5 s of a fixed one.
        assertArrayEquals(intArrayOf(0,-1,0),DanmakuLanes.assign(listOf(at(0.0,4),at(6.0,1),at(10.0,1)),rows = 1,duration = 10.0))
        // Top comments still free their lane after 5 s.
        assertArrayEquals(intArrayOf(0,0),DanmakuLanes.assign(listOf(at(0.0,5),at(5.0,5)),rows = 1,duration = 10.0))
    }
}
