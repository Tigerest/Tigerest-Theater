package top.tigerest.tv.core.playback

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.theater.ReportLogSanitizer
import top.tigerest.theater.WaitWords
import top.tigerest.tv.core.playback.WaitSign.What
import java.io.File

class WaitSignTest {
    private val sign = WaitSign()
    /** The words all clients share, with the television's way out. */
    private val table = JSONObject(File("../../tests/fixtures/wait-words.json").readText())
    private fun of(group: String, key: String) = table.getJSONObject(group).getString(key).replace("{leave}", table.getJSONObject("longLeaveWays").getString("television"))
    private fun soon(key: String) = of("soon", key) + "\n" + table.getString("leave").replace("{leave}", table.getJSONObject("leaveWays").getString("television"))
    private fun note(what: What, waited: Long, place: String? = null, dry: Boolean = false) = WaitSign().run { look(0, what); look(waited, what, place, dry = { dry })!!.note }

    @Test fun `every text is the shared one`() {
        assertEquals(table.getJSONArray("opening").let { list -> List(list.length()) { list.getString(it) } }, WaitWords.OPENING); assertEquals(table.getString("openingLabel"), WaitWords.OPENING_LABEL)
        assertEquals(soon("asked"), note(What.SERVER, 4000)); assertEquals(soon("server"), note(What.FILE, 4000)); assertEquals(soon("placeUnknown"), note(What.PLACE, 4000)); assertEquals(soon("place").replace("{place}", "1:02:03"), note(What.PLACE, 4000, "1:02:03"))
        assertEquals(soon("picture"), note(What.PICTURE, 4000)); assertEquals(soon("pictureDry"), note(What.PICTURE, 4000, dry = true))
        assertEquals("in mid-film the picture is still there, and nothing is said of leaving", of("soon", "jump"), note(What.JUMP, 4000)); assertEquals(of("soon", "data"), note(What.DATA, 4000)); assertNull(note(What.NEXT, 4000))
        assertEquals(of("long", "server"), note(What.SERVER, 15_000)); assertEquals(of("long", "file"), note(What.FILE, 15_000)); assertEquals(of("long", "place"), note(What.PLACE, 15_000)); assertEquals(of("long", "place"), note(What.JUMP, 15_000))
        assertEquals(of("long", "picture"), note(What.PICTURE, 15_000)); assertEquals(of("long", "pictureDry"), note(What.PICTURE, 15_000, dry = true)); assertEquals(of("long", "data"), note(What.DATA, 15_000)); assertNull(note(What.NEXT, 15_000))
        fun text(what: What, percent: Int? = null) = WaitSign().run { look(0, what); look(400, what, percent = percent)!!.text }
        assertEquals(of("moving", "jump"), text(What.JUMP)); assertEquals(of("moving", "data"), text(What.DATA)); assertEquals(of("moving", "dataPercent").replace("{percent}", "35"), text(What.DATA, 35)); assertEquals(of("moving", "next"), text(What.NEXT)); assertEquals(of("moving", "subtitleLoading"), WaitWords.SUBTITLE)
        for (what in What.entries.filter { it.first }) assertNull("the line of the start is there", text(what))
    }
    @Test fun `opening a film is one wait, said at once and in more words later`() {
        assertEquals(WaitSign.Words(null, null), sign.look(1000, What.SERVER))
        assertEquals(null, sign.look(4900, What.FILE)!!.note)
        // Four seconds after OK, whatever it waits for by then.
        assertEquals(soon("server"), sign.look(5000, What.FILE)!!.note)
        assertEquals(soon("place").replace("{place}", "12:34"), sign.look(6000, What.PLACE, "12:34")!!.note)
        assertEquals(soon("picture"), sign.look(7000, What.PICTURE)!!.note)
        assertTrue(sign.look(22_000, What.PICTURE)!!.note!!.contains("解码"))
        assertNull(sign.look(22_500, null))
        assertEquals(listOf("server" to 3900L, "file" to 1100L, "place" to 1000L, "picture" to 15_500L), sign.steps)
        // The next film begins at nothing.
        sign.look(30_000, What.FILE); assertNull(sign.look(31_000, What.FILE)!!.note); sign.look(31_500, null); assertEquals(listOf("file" to 1500L), sign.steps)
    }
    @Test fun `the box is blamed for a missing picture only when the data are there`() {
        sign.look(0, What.FILE); sign.look(1000, What.PICTURE, dry = { true })
        assertEquals(soon("pictureDry"), sign.look(5000, What.PICTURE, dry = { true })!!.note)
        assertEquals(of("long", "pictureDry"), sign.look(16_000, What.PICTURE, dry = { true })!!.note)
        assertTrue(sign.look(16_500, What.PICTURE)!!.note!!.contains("解码"))
        assertEquals(listOf("file" to 1000L, "picture" to 16_000L), sign.steps(17_000)); assertEquals(listOf("file" to 1000L), sign.steps)
    }
    @Test fun `every step says after a while that BACK leaves or what to look at`() {
        for (what in What.entries.filter { it != What.NEXT }) { val sign = WaitSign(); sign.look(0, what); val note = sign.look(20_000, what)!!.note; assertTrue("$what $note", note != null && Regex("请检查|返回键|吃力").containsMatchIn(note)) }
    }
    @Test fun `a short stop shows nothing, a longer one how far the data are`() {
        assertNull(sign.look(0, What.DATA)); assertNull(sign.look(399, What.DATA))
        assertEquals(WaitWords.buffering(35), sign.look(400, What.DATA, percent = 35)!!.text); for (all in listOf(0, 100, null)) assertEquals(WaitWords.buffering(), sign.look(500, What.DATA, percent = all)!!.text)
        assertNull(sign.look(600, null)); assertNull(sign.look(700, What.JUMP)); assertEquals(WaitWords.JUMPING, sign.look(1200, What.JUMP)!!.text)
    }
    @Test fun `data that stop with the first picture have their moment too`() {
        sign.look(0, What.FILE); sign.look(5000, What.PICTURE)
        assertNull("the opening was another wait", sign.look(6000, What.DATA)); assertNull(sign.look(6399, What.DATA)); assertEquals(WaitSign.Words(WaitWords.buffering(), null), sign.look(6400, What.DATA))
        // From there on it is one wait again, and the next film another.
        assertNotNull(sign.look(6500, What.JUMP)); assertNull(sign.look(6600, What.SERVER)!!.note)
    }
}

class PlaybackNotesTest {
    private val properties = mutableMapOf("hwdec-current" to "mediacodec", "current-vo" to "gpu", "current-ao" to "audiotrack", "video-format" to "hevc", "video-params/w" to "3840", "video-params/h" to "2160", "video-params/pixelformat" to "mediacodec", "video-params/hw-pixelformat" to "p010",
        "container-fps" to "23.976024", "audio-codec-name" to "eac3", "audio-params/channel-count" to "6", "audio-params/samplerate" to "48000", "audio-out-params/format" to "s16", "audio-out-params/channel-count" to "2", "audio-out-params/samplerate" to "48000",
        "frame-drop-count" to "0", "decoder-frame-drop-count" to "0", "avsync" to "0.001", "demuxer-cache-duration" to "12.5")
    private val lines = mutableListOf<Pair<String, String>>()
    private val notes = PlaybackNotes(properties::get) { level, line -> lines += level to line }
    private val source = JSONObject("""{"Container":"mkv","Bitrate":58000000,"Size":27000000000,"Path":"/volume1/film/A Film (2026)/a@b.mkv","Name":"A Film","MediaStreams":[
        {"Type":"Video","Codec":"hevc","Profile":"Main 10","Level":153,"Width":3840,"Height":2160,"RealFrameRate":23.976,"BitDepth":10,"VideoRange":"HDR 10","DisplayTitle":"4K HEVC"},
        {"Type":"Audio","Codec":"truehd","Profile":"Dolby TrueHD","Channels":8,"IsDefault":true,"Title":"by somebody@example.com"},{"Type":"Audio","Codec":"ac3","Channels":6},
        {"Type":"Subtitle","Codec":"srt","IsExternal":false},{"Type":"Subtitle","Codec":"srt","IsExternal":true,"DeliveryUrl":"/Videos/1/Subtitles/2/Stream.srt?api_key=secret"}]}""")

    private fun begin() { notes.file(source, "number 3", hdrScreen = true, tenBit = false, answered = 420); notes.picture(10_000, listOf("server" to 420L, "file" to 2300L), "3840 × 2160 · 59.94 Hz") }
    @Test fun `the decoder, the sound and the waits of a film are told, its name and address are not`() {
        begin(); val text = lines.joinToString("\n") { it.second }
        for (part in listOf("mkv, 58.0 Mbps, 27.0 GB", "hevc, Main 10, level 153, 3840x2160, 23.976 fps, 10 bit, HDR 10, screen HDR yes, 10 bit in hardware no", "truehd, Dolby TrueHD, 8 ch, default; ac3, 6 ch", "1 in the file, 1 beside it, begins with number 3",
            "First picture after 2720 ms (server 420, file 2300)", "decoder mediacodec", "p010", "output gpu", "screen 3840 × 2160 · 59.94 Hz", "eac3, 6 ch, 48000 Hz, output audiotrack, s16, 2 ch, 48000 Hz")) assertTrue("$part\n$text", part in text)
        for (part in listOf("Film", "volume1", "@", "secret", "somebody")) assertFalse(part, part in text)
    }
    @Test fun `no line is taken for a secret by the log`() {
        begin(); properties["hwdec-current"] = "no"; properties["frame-drop-count"] = "400"; notes.tick(20_000, false); notes.waiting(30_000, true, 65.0); notes.waiting(32_000, false, 65.0); notes.tick(90_000, false); notes.end()
        assertTrue(lines.size > 9); for ((_, line) in lines) assertEquals(line, ReportLogSanitizer.sanitize(line))
    }
    @Test fun `lost pictures and another decoder are warned of, a film that runs well stays quiet`() {
        begin(); lines.clear(); notes.tick(15_000, false); assertTrue(lines.isEmpty())
        notes.tick(20_000, false); assertEquals("info", lines.single().first); lines.clear()
        for (second in 21..200) notes.tick(second * 1000L, false); assertTrue("$lines", lines.isEmpty())
        properties["frame-drop-count"] = "240"; properties["hwdec-current"] = "no"; for (second in 201..262) notes.tick(second * 1000L, false)
        assertEquals(listOf("warning", "warning"), lines.map { it.first }); assertEquals("Decoder changed from mediacodec to software", lines[0].second); assertTrue(lines[1].second, "240 pictures lost since the last look" in lines[1].second)
    }
    @Test fun `the end is told once, with what was last known when the player says nothing any more`() {
        begin(); notes.tick(20_000, false); notes.waiting(25_000, true, 30.0); notes.waiting(29_000, false, 30.0); properties["frame-drop-count"] = "7"; notes.tick(31_000, false); properties.clear(); lines.clear()
        notes.end(); notes.end()
        assertEquals(1, lines.size); assertTrue(lines[0].second, "decoder mediacodec, lost 7 shown" in lines[0].second && "stood still 1 times, 4 s" in lines[0].second)
    }
    @Test fun `a film without a picture tells what it waited for and whether the data were there`() {
        notes.end(); assertTrue(lines.isEmpty())
        notes.file(source, "none", false, false, 1); lines.clear(); notes.waiting(5, true, 0.0); notes.tick(99_999, false); assertTrue(lines.isEmpty())
        properties["cache-speed"] = "2048000"; notes.end(listOf("server" to 400L, "picture" to 30_000L)); notes.end()
        assertEquals("warning" to "No picture after 30400 ms (server 400, picture 30000): decoder mediacodec, output gpu, 12.5 s in memory, 2000 KB/s", lines.single())
        assertEquals(lines.single().second, ReportLogSanitizer.sanitize(lines.single().second))
        properties.clear(); notes.file(source, "none", false, false, 1); lines.clear(); notes.end(listOf("file" to 9000L)); assertEquals("No picture after 9000 ms (file 9000): nothing decoded, 0 s in memory", lines.single().second)
    }
}
