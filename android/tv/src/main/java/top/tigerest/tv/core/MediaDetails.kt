package top.tigerest.tv.core

import org.json.JSONObject
import java.util.Locale

data class MediaPerson(val name: String, val type: String?, val role: String?, val id: String? = null, val imageTag: String? = null) {
    /** What stands under the name: the part, else the job. */
    val job: String? get() = role ?: JOBS[type] ?: type
    private companion object { val JOBS = mapOf("Director" to "导演", "Writer" to "编剧", "Actor" to "演员", "GuestStar" to "客串", "Producer" to "制片人") }
}

/** One of the files of a work, in words. */
data class MediaVersion(val id: String?, val name: String, /** What tells it from the others. */ val note: String, val video: String?, val range: String?, val audio: List<String>, val subtitles: List<String>, val file: String?) {
    /** Name and value of each line; what the server does not say is left out. */
    val rows: List<Pair<String, String>> get() = listOfNotNull(video?.let { "视频" to it }, range?.let { "动态范围" to it },
        audio.takeIf { it.isNotEmpty() }?.let { "音频" to it.joinToString(" / ") }, subtitles.takeIf { it.isNotEmpty() }?.let { "字幕" to it.joinToString(" / ") }, file?.let { "文件" to it })
}

/**
 * What a page tells of an item, solely from the server's record: a missing value stays absent, and a resolution or a
 * codec never implies HDR or another quality. A port of AppleCore/Emby/EmbyMediaDetails.swift; [versions] is this client's own.
 */
class MediaDetails(item: JSONObject) {
    val productionYear: Int? = integer(item, "ProductionYear", 9999.0)?.toInt()
    val runtimeSeconds: Double? = item.number("RunTimeTicks")?.takeIf { it > 0 && it <= 6_000_000_000_000_000.0 }?.div(10_000_000)
    val genres: List<String> = item.texts("Genres").map { it.trim() }.filter { it.isNotEmpty() }.distinct()
    val people: List<MediaPerson> = item.objects("People").mapNotNull { person ->
        person.words("Name")?.let { MediaPerson(it, person.words("Type"), person.words("Role"), person.text("Id")?.takeIf(EmbyRules::isId), person.words("PrimaryImageTag")) }
    }
    /** The lines of the Apple TV client: container, streams, bitrate of every file, each once. */
    val media: List<String> = buildList {
        val sources = item.objects("MediaSources")
        for (source in sources.ifEmpty { listOf(item) }) {
            source.words("Container")?.let { add(it.uppercase()) }
            for (stream in (source.list("MediaStreams") ?: item.list("MediaStreams"))?.objects().orEmpty()) when (stream.text("Type")) {
                "Video" -> video(stream)?.let { add("视频 · $it") }
                "Audio" -> audio(stream)?.let { add("音频 · $it") }
            }
            bitrate(source)?.let { add(it) }
        }
    }.distinct()
    val versions: List<MediaVersion> = item.objects("MediaSources").mapIndexed { index, source ->
        val streams = source.objects("MediaStreams"); val video = streams.firstOrNull { it.text("Type") == "Video" }
        val range = video?.let(::range); val container = source.words("Container")?.uppercase()
        val note = listOfNotNull(video?.let(::lines), range.takeIf { it != "SDR" }, video?.words("Codec")?.uppercase(), bitrate(source), size(source)).joinToString(" · ")
        MediaVersion(source.text("Id"), source.words("Name") ?: video?.let(::lines) ?: "版本 ${index + 1}", note, video?.let(::video), range,
            streams.filter { it.text("Type") == "Audio" }.mapNotNull { it.words("DisplayTitle") ?: audio(it) },
            streams.filter { it.text("Type") == "Subtitle" }.map(::subtitle),
            listOfNotNull(container, bitrate(source), size(source)).joinToString(" · ").ifEmpty { null })
    }

    companion object {
        /** The dynamic range by the names both servers use; null when they say nothing about it. */
        fun range(stream: JSONObject): String? {
            val names = listOf("VideoRange", "VideoRangeType", "ExtendedVideoType", "ExtendedVideoSubType").joinToString(" ") { stream.text(it).orEmpty() }.lowercase()
            return when {
                "dovi" in names || "dolby" in names -> "杜比视界"
                "hdr10plus" in names || "hdr10+" in names -> "HDR10+"
                "hlg" in names || "hyperloggamma" in names || stream.text("ColorTransfer") == "arib-std-b67" -> "HLG"
                "hdr10" in names -> "HDR10"
                "hdr" in names || stream.text("ColorTransfer") == "smpte2084" -> "HDR"
                "sdr" in names -> "SDR"
                else -> null
            }
        }
        private fun video(stream: JSONObject): String? {
            val width = integer(stream, "Width", 100_000.0); val height = integer(stream, "Height", 100_000.0)
            return listOfNotNull(stream.words("Codec")?.uppercase(), if (width != null && height != null) "$width×$height" else null).joinToString(" · ").ifEmpty { null }
        }
        private fun audio(stream: JSONObject): String? =
            listOfNotNull(stream.words("Codec")?.uppercase(), integer(stream, "Channels", 128.0)?.let { "$it 声道" }, stream.words("Language")).joinToString(" · ").ifEmpty { null }
        private fun subtitle(stream: JSONObject): String {
            val name = stream.words("DisplayTitle") ?: stream.words("Title") ?: stream.words("Language") ?: stream.words("Codec")?.uppercase() ?: "字幕"
            return if (stream.flag("IsExternal") == true && "外挂" !in name) "$name（外挂）" else name
        }
        /** 4K, 1080p: by the width as well, films are cut to other shapes. */
        private fun lines(stream: JSONObject): String? {
            val width = integer(stream, "Width", 100_000.0) ?: return null; val height = integer(stream, "Height", 100_000.0) ?: return null
            return when { width > 2600 || height > 1600 -> "4K"; width > 1300 || height > 800 -> "1080p"; width > 1100 || height > 620 -> "720p"; else -> "${height}p" }
        }
        private fun bitrate(source: JSONObject) = integer(source, "Bitrate", 10_000_000_000.0)?.let { String.format(Locale.ROOT, "%.1f Mbps", it / 1_000_000.0) }
        private fun size(source: JSONObject) = integer(source, "Size", 1.0e15)?.let { if (it >= 1L shl 30) String.format(Locale.ROOT, "%.2f GB", it / 1_073_741_824.0) else String.format(Locale.ROOT, "%.1f MB", it / 1_048_576.0) }
        private fun integer(item: JSONObject, field: String, most: Double): Long? = item.number(field)?.takeIf { it > 0 && it <= most && it == Math.rint(it) }?.toLong()
    }
}
