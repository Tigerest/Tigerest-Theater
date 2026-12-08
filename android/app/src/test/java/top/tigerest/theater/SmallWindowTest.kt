package top.tigerest.theater

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import top.tigerest.theater.PlaybackContract.Size

class SmallWindowTest {
    @Test fun theWindowHasTheShapeOfThePictureWithinAndroidsLimits() {
        assertEquals(Size(1920,1080),SmallWindow.aspect(Size(1920,1080)))
        assertEquals(Size(1440,1080),SmallWindow.aspect(Size(1440,1080)))
        // A 2.40:1 film is just wider than Android allows, an upright clip can be taller.
        assertEquals(Size(239,100),SmallWindow.aspect(Size(2400,1000)))
        assertEquals(Size(100,239),SmallWindow.aspect(Size(400,1000)))
        assertEquals(Size(16,9),SmallWindow.aspect(Size(0,0)))
    }
    @Test fun thePictureIsTheSurfaceWithoutItsBars() {
        assertEquals(Size(1920,1080),SmallWindow.picture(2400,1080,240,0,240,0))
        assertEquals(Size(1080,607),SmallWindow.picture(1080,2400,0,896,0,897))
        // Zoomed in, mpv reports what it cut off as negative margins.
        assertEquals(Size(2400,1080),SmallWindow.picture(2400,1080,0,-135,0,-135))
        assertNull(SmallWindow.picture(0,0,0,0,0,0))
        assertNull(SmallWindow.picture(100,100,60,0,60,0))
    }
    @Test fun theSurfaceIsScaledAsAWholeUntilItsPictureFillsTheWindow() {
        val wide = SmallWindow.Frozen(Size(2400,1080),Size(1920,1080))
        assertEquals(Size(800,360),SmallWindow.fill(wide,640,360))
        // Still at full size when the system starts shrinking: nothing moves.
        assertEquals(Size(2400,1080),SmallWindow.fill(wide,2400,1080))
        assertEquals(Size(640,1422),SmallWindow.fill(SmallWindow.Frozen(Size(1080,2400),Size(1080,607)),640,360))
        // The next episode is 4:3 and the window has not followed yet: it fits inside.
        assertEquals(Size(800,360),SmallWindow.fill(SmallWindow.Frozen(Size(2400,1080),Size(1440,1080)),640,360))
    }
}
