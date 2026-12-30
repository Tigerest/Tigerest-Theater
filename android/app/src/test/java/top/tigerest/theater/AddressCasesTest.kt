package top.tigerest.theater

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

/** What the repeats have in common with the desktop: tests/fixtures/address_cases.json. Of its groups Android has the schedules so far. */
class AddressCasesTest {
    private val fixture = JSONObject(File("../../tests/fixtures/address_cases.json").readText())
    private fun JSONArray.arrays() = (0 until length()).map(::getJSONArray)

    @Test fun theTimesAreThoseOfTheSharedCases() {
        val limits = fixture.getJSONObject("limits"); val waits = limits.getJSONArray("retryAfterS")
        assertEquals((0 until waits.length()).map { waits.getLong(it)*1000 },Schedule.WAITS)
        assertEquals(limits.getLong("serverThereS")*1000,Schedule.SERVER_THERE_MS)
        for((name,value) in mapOf("askAgainMs" to Schedule.ASK_AGAIN_MS,"roundMs" to Schedule.ROUND_MS,"connectTimeoutMs" to Schedule.CONNECT_MS)) assertEquals(name,limits.getLong(name),value)
    }
    @Test fun aServerIsAskedAgainWhenTheSharedCasesSay() {
        val cases = fixture.getJSONArray("schedules"); assertTrue(cases.length() >= 8)
        for(i in 0 until cases.length()) {
            val case = cases.getJSONObject(i); val plan = Schedule()
            for(step in case.getJSONArray("steps").arrays()) {
                val now = step.getLong(0)*1000; val what = step.getString(1)
                when(what) {
                    "ended" -> plan.end(Schedule.End.valueOf(step.getString(2).replace('-','_').uppercase()),now)
                    "through" -> plan.through(now)
                    else -> assertEquals("${case.getString("id")} $step",step.getString(2),plan.start(Schedule.Cause.valueOf(what.substringBefore(' ').uppercase()),now,"unwatched" !in what).name.lowercase())
                }
            }
        }
    }
    /** A server that is switched off while its page stays open. */
    @Test fun halfADayWithoutAServerIsFewQuestions() {
        val plan = Schedule(); var now = 0L; var rounds = 0; var cause = Schedule.Cause.FAILURE
        while(now < 12*3600_000L) { assertEquals(Schedule.May.START,plan.start(cause,now)); rounds++; now += Schedule.ROUND_MS; plan.end(Schedule.End.SILENT,now); cause = Schedule.Cause.TIMER; now = plan.next }
        assertTrue("$rounds rounds",rounds in 140..150)
    }
}
