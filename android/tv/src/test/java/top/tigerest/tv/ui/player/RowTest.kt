package top.tigerest.tv.ui.player

import org.junit.Assert.*
import org.junit.Test

class RowTest {
    /** Every panel writes its lines so; another function parameter behind [Row.click] would take the words over without a complaint. */
    @Test fun `what stands behind a line is what OK does`() {
        var pressed = 0; val row = Row("off", "关闭字幕", mark = false) { pressed++ }
        assertNull(row.edited); assertNull(row.typed); assertNull(row.step); row.click!!(); assertEquals(1, pressed)
    }
}
