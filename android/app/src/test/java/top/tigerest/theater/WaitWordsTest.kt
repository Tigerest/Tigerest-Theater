package top.tigerest.theater

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import top.tigerest.theater.StartWords.Step
import top.tigerest.theater.WaitWords.Way

/** The phone's waiting texts are the ones all clients share (tests/fixtures/wait-words.json). */
class WaitWordsTest {
    private val table = JSONObject(File("../../tests/fixtures/wait-words.json").readText())
    private fun of(group: String, key: String) = table.getJSONObject(group).getString(key)
    private fun texts(value: Any): List<String> = when (value) { is JSONObject -> value.keys().asSequence().flatMap { texts(value.get(it)) }.toList(); is JSONArray -> (0 until value.length()).flatMap { texts(value.get(it)) }; else -> listOf(value.toString()) }

    @Test fun everyTextIsTheSharedOne() {
        assertEquals(texts(table.getJSONArray("opening")), WaitWords.OPENING); assertEquals(table.getString("openingLabel"), WaitWords.OPENING_LABEL)
        for ((way, key) in mapOf(Way.PHONE to "phone", Way.TELEVISION to "television")) {
            assertEquals(of("leaveWays", key), way.leave); assertEquals(of("longLeaveWays", key), way.long)
            assertEquals("a\n" + table.getString("leave").replace("{leave}", of("leaveWays", key)), way.below("a"))
            assertEquals(of("long", "server").replace("{leave}", of("longLeaveWays", key)), WaitWords.longServer(way)); assertEquals(of("long", "file").replace("{leave}", of("longLeaveWays", key)), WaitWords.longFile(way))
        }
        assertEquals(of("soon", "place").replace("{place}", "12:34"), WaitWords.place("12:34"))
        assertEquals(of("moving", "dataPercent").replace("{percent}", "35"), WaitWords.buffering(35))
        for ((key, text) in mapOf("asked" to WaitWords.ASKED, "server" to WaitWords.SERVER, "placeUnknown" to WaitWords.place(null), "picture" to WaitWords.PICTURE, "pictureDry" to WaitWords.PICTURE_DRY, "jump" to WaitWords.JUMP, "data" to WaitWords.DATA)) assertEquals(of("soon", key), text)
        for ((key, text) in mapOf("jump" to WaitWords.JUMPING, "data" to WaitWords.buffering(), "next" to WaitWords.NEXT, "subtitleLoading" to WaitWords.SUBTITLE)) assertEquals(of("moving", key), text)
        for ((key, text) in mapOf("place" to WaitWords.LONG_PLACE, "picture" to WaitWords.LONG_PICTURE, "pictureDry" to WaitWords.LONG_PICTURE_DRY, "data" to WaitWords.LONG_DATA)) assertEquals(of("long", key), text)
    }
    @Test fun aSlowStartOnThePhoneNamesTheWayBack() {
        val leave = "\n" + table.getString("leave").replace("{leave}", of("leaveWays", "phone")); val long = of("longLeaveWays", "phone")
        assertEquals(of("soon", "asked") + leave, Step.SERVER.soon()); assertEquals(of("soon", "server") + leave, Step.FILE.soon())
        assertEquals(of("soon", "picture") + leave, Step.PICTURE.soon()); assertEquals(of("soon", "pictureDry") + leave, Step.PICTURE.soon(dry = true))
        assertEquals(of("long", "server").replace("{leave}", long), Step.SERVER.long()); assertEquals(of("long", "file").replace("{leave}", long), Step.FILE.long())
        assertEquals(of("long", "picture"), Step.PICTURE.long()); assertEquals(of("long", "pictureDry"), Step.PICTURE.long(dry = true))
    }
    @Test fun theVoiceKeepsItsManners() {
        for (text in texts(table) - table.getString("about")) {
            assertTrue(text, text.count { it == '~' } <= 1); assertFalse(text, "主人" in text || '～' in text); assertTrue("no emoji: $text", text.none { it.isSurrogate() })
        }
        assertTrue("the desktop says the same", "'${WaitWords.UNANSWERED}'" in File("../../native/mpvVideoPlayer.js").readText())
        assertEquals("a picture for each", WaitWords.OPENING.size, WaitFigure.OPENING.toSet().size); assertTrue("she who runs", WaitFigure.NEXT in WaitFigure.OPENING)
    }
    @Test fun theFigureLeavesRoomForTheWords() {
        fun high(dp: Int) = WaitFigure.height(dp * 2, 2f) / 2
        assertEquals("television", 162, high(540)); assertEquals("a phone on its side", 140, high(411)); assertEquals("a phone upright", 270, high(900)); assertEquals("half a screen", 115, high(320)); assertEquals("a small window", 72, high(200)); assertEquals("too small to be seen", 0, high(140))
    }
    @Test fun everyStartHasTheNextLineAndTheFirstIsAnyOfThem() {
        val turn = InTurn(6, 4); assertEquals(listOf(4, 5, 0, 1, 2, 3, 4), List(7) { assertEquals(turn.coming, turn.coming); turn.next() })
        assertTrue((1..200).map { InTurn(6).next() }.toSet() == (0..5).toSet())
    }
}
