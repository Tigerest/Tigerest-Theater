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
    // A picture 1000 wide, comments cross it in 10 s: one 200 wide has let go of the edge and 20 more after (200+20)/120 s.
    private fun dense(vararg starts: Double,width: (Int) -> Double = { 200.0 }) = DanmakuLanes.assign(starts.map { at(it,1) },rows = 1,duration = 10.0,screen = 1000.0,gap = 20.0,width = width)
    @Test fun aLaneTakesTheNextCommentAsSoonAsTheLastLeavesTheEdge() {
        assertArrayEquals(intArrayOf(0,-1,0,0),dense(0.0,1.8,1.9,3.8))
    }
    @Test fun aLongerAndSoFasterCommentDoesNotRunIntoTheOneBefore() {
        // 800 wide: 180 a second against 120. Started at 2 s it would catch up before the left edge; at 6 s it does not.
        assertArrayEquals(intArrayOf(0,-1,0),dense(0.0,2.0,6.0) { if(it == 0) 200.0 else 800.0 })
        for(start in listOf(4.7,5.0,8.0)) if(dense(0.0,start) { if(it == 0) 200.0 else 800.0 }[1] == 0) {
            // The tail of the first, when it goes, and the head of the second at that moment.
            assertTrue("$start",1000-(10.0-start)*180 >= 20)
        }
    }
    @Test fun onlyCommentsThatMayFindAPlaceAreMeasured() {
        val asked = mutableListOf<Int>()
        dense(*DoubleArray(100) { it*.01 }) { asked += it; 200.0 }
        assertEquals(listOf(0),asked)
    }
    @Test fun topCommentsKeepTheirFiveSecondsBesideTheScrollingOnes() {
        val both = listOf(at(0.0,5),at(0.0,1),at(3.0,5),at(5.0,5))
        assertArrayEquals(intArrayOf(0,0,-1,0),DanmakuLanes.assign(both,rows = 1,duration = 10.0,screen = 1000.0,gap = 20.0) { 200.0 })
    }
}
