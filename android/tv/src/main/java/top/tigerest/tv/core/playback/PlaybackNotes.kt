package top.tigerest.tv.core.playback

import org.json.JSONObject
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.number
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.whole
import top.tigerest.tv.core.words
import java.util.Locale
import kotlin.math.abs

/**
 * What a fault report has to tell about picture and sound on a box nobody can look at: which decoder, which way to the
 * screen, how many pictures were lost, where the sound goes, how long everything took. Never a title, an address or a
 * name. [read] asks mpv for a property, [write] keeps a line in the diagnostics.
 */
class PlaybackNotes(private val read: (String) -> String?, private val write: (level: String, line: String) -> Unit) {
    private var decoder: String? = null; /** A film was asked for and has not ended. */ private var open = false
    private var pictureAt = 0L; private var nextAt = 0L
    private var lost = 0; private var undecoded = 0
    private var lookAt = 0L; /** How it ran at the last look: once the player has let go of a film it can say nothing of it. */ private var last = ""
    private var waits = 0; private var waited = 0L; private var waitSince = 0L

    private fun text(property: String) = read(property)?.trim()?.takeIf { it.isNotEmpty() }
    private fun int(property: String) = text(property)?.toDoubleOrNull()?.toInt()
    private fun decimal(property: String, digits: Int) = text(property)?.toDoubleOrNull()?.let { "%.${digits}f".format(Locale.ROOT, it) }
    private fun line(vararg parts: String?) = parts.filterNotNull().filter { it.isNotBlank() }.joinToString(", ")

    /** A film was asked for and the server named its file. [answered]: how long that took. */
    fun file(source: JSONObject, subtitle: String, hdrScreen: Boolean, tenBit: Boolean, answered: Long) {
        pictureAt = 0; nextAt = 0; lost = 0; undecoded = 0; waits = 0; waited = 0; waitSince = 0; decoder = null; last = ""; open = true
        val streams = source.objects("MediaStreams")
        val video = streams.firstOrNull { it.words("Type") == "Video" }; val sound = streams.filter { it.words("Type") == "Audio" }; val texts = streams.filter { it.words("Type") == "Subtitle" }
        write("info", "File: " + line(source.words("Container"), source.number("Bitrate")?.takeIf { it > 0 }?.let { "%.1f Mbps".format(Locale.ROOT, it / 1e6) }, source.number("Size")?.takeIf { it > 0 }?.let { "%.1f GB".format(Locale.ROOT, it / 1e9) }, "answered after $answered ms"))
        if (video != null) write("info", "File video: " + line(video.words("Codec"), video.words("Profile"), video.whole("Level")?.let { "level $it" }, video.whole("Width")?.let { "${it}x${video.whole("Height")}" }, (video.number("RealFrameRate") ?: video.number("AverageFrameRate"))?.let { "%.3f fps".format(Locale.ROOT, it) },
            video.whole("BitDepth")?.let { "$it bit" }, video.words("VideoRange"), video.words("ExtendedVideoSubType"), "screen HDR ${if (hdrScreen) "yes" else "no"}", "10 bit in hardware ${if (tenBit) "yes" else "no"}"))
        write("info", "File sound: " + (sound.take(8).joinToString("; ") { line(it.words("Codec"), it.words("Profile"), it.whole("Channels")?.let { count -> "$count ch" }, if (it.flag("IsDefault") == true) "default" else null) }.ifEmpty { "none" }) + ". Subtitles: ${texts.count { it.flag("IsExternal") != true }} in the file, ${texts.count { it.flag("IsExternal") == true }} beside it, begins with $subtitle")
    }
    /** The first picture is there. [steps]: what was waited for, and how long. */
    fun picture(now: Long, steps: List<Pair<String, Long>>, screen: String?) {
        if (pictureAt != 0L) return
        pictureAt = now; nextAt = now + FIRST_MS; lookAt = now; decoder = text("hwdec-current") ?: "no"
        write("info", "First picture after ${steps.sumOf { it.second }} ms (${steps.joinToString { "${it.first} ${it.second}" }})")
        state(screen)
    }
    /** Everything as it is now: at the first picture, and once more when a report is made. */
    fun state(screen: String?) {
        write("info", "Video: " + line("decoder ${decoderName()}", text("current-tracks/video/decoder"), text("video-format"), int("video-params/w")?.let { "${it}x${int("video-params/h")}" }, text("video-params/hw-pixelformat") ?: text("video-params/pixelformat"), decimal("container-fps", 3)?.let { "$it fps" }, text("video-params/gamma"),
            "output ${text("current-vo") ?: "none"}", screen?.let { "screen $it" }))
        write("info", "Sound: " + (text("audio-codec-name")?.let { codec -> line(codec, int("audio-params/channel-count")?.let { "$it ch" }, int("audio-params/samplerate")?.let { "$it Hz" }, "output ${text("current-ao") ?: "none"}", text("audio-out-params/format"), int("audio-out-params/channel-count")?.let { "$it ch" }, int("audio-out-params/samplerate")?.let { "$it Hz" }) } ?: "none"))
        write("info", "Running: " + running())
    }
    private fun decoderName() = (text("hwdec-current") ?: "no").let { if (it == "no") "software" else it }
    private fun running() = line("lost ${int("frame-drop-count") ?: 0} shown and ${int("decoder-frame-drop-count") ?: 0} decoded pictures", decimal("estimated-vf-fps", 2)?.let { "$it fps now" }, decimal("avsync", 3)?.let { "sound against picture $it s" }, decimal("demuxer-cache-duration", 1)?.let { "$it s in memory" }, if (waits > 0) "stood still $waits times, ${waited / 1000} s" else null)

    /** Twice a second while the film is shown; writes only what is worth knowing. */
    fun tick(now: Long, paused: Boolean) {
        if (pictureAt == 0L || paused || now < lookAt) return
        lookAt = now + LOOK_MS; last = running()
        if (now < nextAt) return
        val first = nextAt == pictureAt + FIRST_MS; nextAt = now + EVERY_MS
        val lostNow = int("frame-drop-count") ?: 0; val undecodedNow = int("decoder-frame-drop-count") ?: 0; val apart = text("avsync")?.toDoubleOrNull() ?: 0.0
        val name = text("hwdec-current") ?: "no"
        if (decoder != null && name != decoder) { write("warning", "Decoder changed from ${if (decoder == "no") "software" else decoder} to ${decoderName()}"); decoder = name }
        // Less than before is a new count, after another output.
        fun more(now: Int, before: Int) = if (now < before) now else now - before
        val more = more(lostNow, lost) + more(undecodedNow, undecoded); lost = lostNow; undecoded = undecodedNow
        if (first || more >= MANY || abs(apart) >= APART) write(if (more >= MANY || abs(apart) >= APART) "warning" else "info", "Running: " + last + if (first) "" else ", $more pictures lost since the last look")
    }
    /** The film stands still for want of data, or goes on. */
    fun waiting(now: Long, on: Boolean, place: Double) {
        if (pictureAt == 0L || on == (waitSince != 0L)) return
        if (on) { waitSince = now; waits++; write("info", "Buffering at ${place.toInt()} s, ${decimal("demuxer-cache-duration", 1) ?: "0"} s in memory") }
        else { val took = now - waitSince; waitSince = 0; waited += took; write("info", "Buffering ended after $took ms") }
    }
    /** The film ends, by whatever reason, while the player still has it. One that never came to a picture tells what it was waiting for by its [steps]. */
    fun end(steps: List<Pair<String, Long>> = emptyList()) {
        if (!open) return
        open = false
        if (pictureAt == 0L) {
            val seen = text("video-format") != null
            write("warning", "No picture after ${steps.sumOf { it.second }} ms (${steps.joinToString { "${it.first} ${it.second}" }}): " + line(if (seen) "decoder ${decoderName()}, output ${text("current-vo") ?: "none"}" else "nothing decoded", "${decimal("demuxer-cache-duration", 1) ?: "0"} s in memory", int("cache-speed")?.let { "${it / 1024} KB/s" }))
            return
        }
        pictureAt = 0; if (text("frame-drop-count") != null) last = running()
        if (last.isNotEmpty()) write("info", "At the end: decoder ${if (decoder == "no") "software" else decoder}, $last")
    }

    companion object {
        private const val LOOK_MS = 5000L; const val FIRST_MS = 10_000L; const val EVERY_MS = 60_000L
        /** So many lost pictures in a minute are seen; so many seconds between sound and picture heard. */
        private const val MANY = 12; private const val APART = .15
    }
}
