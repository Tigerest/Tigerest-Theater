package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test
import top.tigerest.theater.BlackStart.Move
import top.tigerest.theater.BlackStart.Stage

class BlackStartTest {
    private val black = BlackStart()
    /** Dark since [at], and all of it. */
    private fun dark(at: Long = 0) { black.asked(at); black.arrived(); assertTrue(black.full) }

    @Test fun `the page goes dark, the first picture comes out of the dark, the sign goes first`() {
        assertEquals(0f, black.darkness(0), 0f)
        assertEquals(Move(1f, 350, 1f, 350), black.asked(1000)); assertEquals(Stage.DARK, black.stage)
        assertNull("whoever looks again says the same", black.asked(1100)); assertEquals(.5f, black.darkness(1175), .01f); assertFalse(black.full)
        black.arrived(); assertTrue(black.full); assertEquals(1f, black.darkness(5000), 0f)
        assertEquals(Move(0f, 400, 0f, 150), black.picture(5000)); assertEquals(Stage.REVEALING, black.stage); assertFalse(black.full)
        assertNull(black.picture(5100)); assertEquals(.5f, black.darkness(5200), .01f)
        black.arrived(); assertEquals(Stage.CLEAR, black.stage); assertEquals(0f, black.darkness(5400), 0f)
        assertNull("a picture that nobody waited for changes nothing", black.picture(6000)); assertNull(black.over(6000)); assertNull(black.cut())
    }
    @Test fun `a picture sooner than the black goes on from the darkness reached`() {
        black.asked(0)
        val move = black.picture(175)!!
        assertEquals(0f, move.black, 0f); assertEquals(200, move.ms); assertEquals(.5f, black.darkness(175), .01f); assertTrue(black.darkness(180) <= .5f)
        // Asked again before the light is back: from there on, not from the beginning.
        val again = black.asked(275)!!; assertEquals(.25f, black.darkness(275), .01f); assertEquals(262, again.ms)
    }
    @Test fun `stop, failure and going back let the page or the message out of the dark, also halfway`() {
        dark(); assertEquals(Move(0f, 200, 0f, 150), black.over(3000)); assertEquals(Stage.GAVE_UP, black.stage)
        assertNull("the picture of a film that was left", black.picture(3050)); assertNull(black.over(3060)); black.arrived(); assertEquals(Stage.CLEAR, black.stage)
        black.asked(4000); assertEquals(200, black.over(4100)!!.ms); assertEquals(.28f, black.darkness(4100), .01f); black.arrived(); assertEquals(Stage.CLEAR, black.stage)
        dark(5000); black.picture(6000); assertEquals("left while the picture comes", Stage.GAVE_UP, black.run { over(6200); stage }); assertEquals(.5f, black.darkness(6200), .01f)
        // Another film at once.
        assertNotNull(black.asked(6250)); assertEquals(Stage.DARK, black.stage)
    }
    @Test fun `in the background it is gone at once, and a film still waited for goes dark again`() {
        for (before in listOf<() -> Unit>({ black.asked(0) }, { dark() }, { dark(); black.picture(500) }, { dark(); black.over(500) })) {
            before(); assertEquals(Move(0f, 0, 0f, 0), black.cut()); assertEquals(Stage.CLEAR, black.stage); assertFalse(black.full); assertEquals(0f, black.darkness(510), 0f); assertNull(black.due(99_999))
        }
        assertEquals(350, black.asked(1000)!!.ms)
    }
    @Test fun `a fade whose end is never told is ended by the guard`() {
        black.asked(0); assertNull(black.due(949)); assertEquals(Move(1f, 0, 1f, 0), black.due(950)); assertTrue(black.full); assertNull("dark with its sign is no fade", black.due(60_000))
        black.picture(1000); assertNull(black.due(1999)); assertEquals(Move(0f, 0, 0f, 0), black.due(2000)); assertEquals(Stage.CLEAR, black.stage)
        dark(3000); black.over(4000); assertNull(black.due(4799)); assertEquals(0f, black.due(4800)!!.black, 0f); assertEquals(Stage.CLEAR, black.stage); assertNull(black.due(9000))
    }
    @Test fun `what lies below may ask for the black to be quicker, never slower`() {
        assertNull(black.hurry(0, 100)); black.asked(0)
        assertEquals(Move(1f, 100, 1f, 100), black.hurry(70, 100)); assertEquals(.2f, black.darkness(70), .01f); assertEquals(1f, black.darkness(170), .01f)
        assertNull("the rest is shorter", black.hurry(80, 100)); black.arrived(); assertNull(black.hurry(200, 100)); assertTrue(black.full)
    }
    @Test fun `a page comes out of the dark another one left behind`() {
        assertNull(black.leftAt(0f, 0)); assertEquals(Stage.CLEAR, black.stage)
        assertEquals(Move(0f, 200, 0f, 0), black.leftAt(.6f, 1000)); assertEquals(.6f, black.darkness(1000), 0f); assertEquals(.3f, black.darkness(1100), .01f)
        assertNotNull(black.due(1800)); assertEquals(Stage.CLEAR, black.stage)
        // Another page that leaves no dark behind takes the guard from none that is still fading.
        black.leftAt(1f, 3000); assertNull(black.leftAt(0f, 3100)); assertEquals(.5f, black.darkness(3100), .01f); assertNotNull(black.due(3800)); assertEquals(Stage.CLEAR, black.stage)
    }
    @Test fun `with the system's animations off it is black and clear at once`() {
        val still = BlackStart { false }
        assertEquals(Move(1f, 0, 1f, 0), still.asked(0)); assertTrue(still.full); assertNull(still.asked(500))
        assertEquals(Move(0f, 0, 0f, 0), still.picture(1000)); assertEquals(Stage.CLEAR, still.stage)
        still.asked(2000); assertEquals(Move(0f, 0, 0f, 0), still.over(2100)); assertEquals(Stage.CLEAR, still.stage)
        assertEquals(0f, still.leftAt(1f, 3000)!!.black, 0f); assertEquals(Stage.CLEAR, still.stage)
    }
    @Test fun `every way out of the black ends in the light`() {
        val ways = mapOf<String, (Long) -> Unit>("picture" to { black.picture(it) }, "over" to { black.over(it) }, "background" to { black.cut() })
        for ((name, way) in ways) for (at in listOf(0L, 100L, 350L, 2000L)) {
            val start = 100_000L; black.asked(start); if (at >= 350) black.arrived(); way(start + at)
            // The end of the fade does not come: only the guard is left.
            black.due(start + at + BlackStart.REVEAL_MS + BlackStart.GUARD_MS)
            assertEquals("$name after $at ms", Stage.CLEAR, black.stage); assertEquals(0f, black.darkness(start + at + 2000), 0f)
        }
    }
}

class LoadSpeedTest {
    private val speed = LoadSpeed(); private val mb = 1024 * 1024.0
    private fun look(now: Long, bytes: Double?): String? { speed.heard(bytes, now); return speed.look(now) }
    @Test fun `the speed is said after a second, once a second, and never as nothing`() {
        speed.begin(10_000); assertNull(look(10_900, 3 * mb)); assertEquals("3.0 MB/s", look(11_000, 3 * mb))
        assertEquals("not oftener than once a second", "3.0 MB/s", look(11_500, 5.26 * mb)); assertEquals("5.3 MB/s", look(12_000, 5.26 * mb))
        assertEquals("the last one stays for a moment", "5.3 MB/s", look(13_000, 0.0)); assertEquals("5.3 MB/s", look(13_900, null)); assertNull(look(14_100, 0.0)); assertNull(look(15_000, 200.0))
        assertEquals("40 KB/s", look(17_000, 40 * 1024.0)); assertEquals("0.1 MB/s", look(18_000, 100 * 1024.0))
    }
    @Test fun `a line that is dead has no speed, though the last word of it was one`() {
        speed.begin(0); assertEquals("2.0 MB/s", look(2000, 2 * mb)); assertEquals("2.0 MB/s", speed.look(5000 - 1000)); assertNull(speed.look(6100))
    }
    @Test fun `the head of the file alone is no speed, and another film begins anew`() {
        speed.begin(0); assertNull(look(1200, 4096.0)); assertNull(look(2900, 4096.0)); assertEquals("4 KB/s", look(3100, 4096.0))
        speed.begin(20_000); assertNull(speed.look(21_500)); assertEquals("1.0 MB/s", look(21_600, mb))
    }
}
