package top.tigerest.tv.core.playback

import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.tv.core.AudioTrack
import top.tigerest.tv.core.Playback
import top.tigerest.tv.core.SubtitleTrack
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.number
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.whole
import top.tigerest.tv.core.words
import java.util.Locale

/** The tracks of a film: what the player takes for one, and the words for it. */
object Tracks {
    /** mpv counts the subtitles inside the file from 1; a separate file goes by its address (PlaybackContract.externalSubtitle), -1 is none. */
    fun argument(track: SubtitleTrack?): Any = if (track == null) -1 else track.url?.let { "#,$it" } ?: track.embedded ?: -1
    fun argument(track: AudioTrack?): Any = track?.ordinal ?: 1

    fun note(track: SubtitleTrack) = listOfNotNull(if (track.isExternal) "外挂字幕" else "内嵌字幕", language(track.language), "默认".takeIf { track.isDefault }, "强制".takeIf { track.isForced }).joinToString(" · ")
    fun note(track: AudioTrack) = listOfNotNull(language(track.language), track.codec?.uppercase(), track.channels?.takeIf { it in 1..64 }?.let { "$it 声道" }, "默认".takeIf { track.isDefault }).joinToString(" · ")

    /**
     * mpv's number of a subtitle inside the file, by the file's own [list] of tracks; null when it has no such one. Both
     * count in the order of the file, so it is the [SubtitleTrack.embedded]th - as long as both found the same [number] of
     * them. Where they did not, the number of the stream decides, which both have from the file.
     */
    fun place(list: JSONArray, track: SubtitleTrack, number: Int): Int? {
        val nth = track.embedded ?: return null
        val own = list.objects().filter { it.words("type") == "sub" && it.flag("external") != true && (it.whole("id") ?: 0) > 0 }.sortedBy { it.whole("id") }
        if (own.size != number) own.firstOrNull { it.whole("ff-index") == track.index }?.let { return it.whole("id") }
        return own.getOrNull(nth - 1)?.whole("id")
    }
    /** The server's number of the subtitle mpv shows at this moment, -1 for none. */
    fun shown(list: JSONArray, tracks: List<SubtitleTrack>): Int {
        val now = list.objects().firstOrNull { it.words("type") == "sub" && it.flag("selected") == true } ?: return -1
        val number = tracks.count { it.embedded != null }
        return (if (now.flag("external") == true) tracks.firstOrNull { it.url != null && it.url == now.words("external-filename") } else tracks.firstOrNull { place(list, it, number) == now.whole("id") })?.index ?: -1
    }

    /** The subtitles to begin with: what the viewer chose in the episode before goes over the server's word. */
    fun subtitle(playback: Playback, wish: SubtitleWish?): SubtitleTrack? {
        if (wish != null) { if (wish.off) return null; wish.find(playback.subtitles)?.let { return it } }
        return playback.subtitles.firstOrNull { it.index == playback.defaultSubtitle }
    }
    fun audio(playback: Playback, wish: AudioWish?): AudioTrack? = wish?.find(playback.audio) ?: playback.audio.firstOrNull { it.index == playback.defaultAudio }

    /** The tracks as mpv found them, for a file the server says nothing about. [type]: "sub" or "audio". */
    fun ofFile(list: JSONArray, type: String): List<FileTrack> = list.objects().filter { it.words("type") == type }.mapNotNull { track ->
        val id = track.whole("id")?.takeIf { it > 0 } ?: return@mapNotNull null
        val name = track.words("title"); val language = language(track.words("lang"))
        FileTrack(id, name ?: language ?: "${if (type == "sub") "字幕" else "音轨"} $id", listOfNotNull(language.takeIf { name != null }, track.words("codec")?.uppercase(), track.whole("demux-channel-count")?.takeIf { it in 1..64 }?.let { "$it 声道" }).joinToString(" · "), track.flag("selected") == true)
    }
    data class FileTrack(val id: Int, val title: String, val note: String, val selected: Boolean)

    private val names = mapOf("chi" to "中文", "zho" to "中文", "zh" to "中文", "cmn" to "普通话", "yue" to "粤语", "jpn" to "日语", "ja" to "日语", "eng" to "英语", "en" to "英语", "kor" to "韩语", "ko" to "韩语",
        "fre" to "法语", "fra" to "法语", "ger" to "德语", "deu" to "德语", "spa" to "西班牙语", "ita" to "意大利语", "rus" to "俄语", "por" to "葡萄牙语", "tha" to "泰语", "vie" to "越南语", "ara" to "阿拉伯语", "ind" to "印尼语", "may" to "马来语", "msa" to "马来语")
    /** The servers name languages by three letters, some by two or with a region. null: not known. */
    fun language(code: String?): String? {
        val clean = code?.trim()?.lowercase()?.takeIf { it.isNotEmpty() && it != "und" } ?: return null
        names[clean.substringBefore('-').substringBefore('_')]?.let { return it }
        return Locale.forLanguageTag(clean.replace('_', '-')).getDisplayLanguage(Locale.SIMPLIFIED_CHINESE).ifBlank { code.trim() }
    }
}
/** What the viewer chose by hand, to be found again among the next episode's tracks. */
data class SubtitleWish(val off: Boolean, val title: String = "", val language: String? = null, val external: Boolean = false, val forced: Boolean = false) {
    fun find(tracks: List<SubtitleTrack>): SubtitleTrack? {
        val same = tracks.filter { it.language == language && it.isForced == forced }
        return same.firstOrNull { it.title == title && it.isExternal == external } ?: same.firstOrNull { it.title == title } ?: same.firstOrNull { it.isExternal == external }?.takeIf { language != null } ?: same.firstOrNull()?.takeIf { language != null }
    }
    companion object { fun of(track: SubtitleTrack?) = if (track == null) SubtitleWish(true) else SubtitleWish(false, track.title, track.language, track.isExternal, track.isForced) }
}
data class AudioWish(val title: String, val language: String?) {
    fun find(tracks: List<AudioTrack>): AudioTrack? = tracks.firstOrNull { it.language == language && it.title == title } ?: tracks.firstOrNull { language != null && it.language == language }
}

data class Chapter(val title: String, val start: Double)
object Chapters {
    /** mpv's `chapter-list`. */
    fun ofFile(list: JSONArray): List<Chapter> = read(list.objects().map { it.number("time") to it.words("title") })
    /** The server's, with the marks it set for the opening and the credits. */
    fun ofServer(list: List<JSONObject>): List<Chapter> = read(list.map { chapter ->
        (chapter.number("StartPositionTicks")?.div(10_000_000)) to (chapter.words("Name")?.takeIf { it != chapter.words("MarkerType") } ?: when (chapter.words("MarkerType")) { "IntroStart" -> "片头"; "IntroEnd" -> "正片"; "CreditsStart" -> "片尾"; else -> null })
    })
    private fun read(list: List<Pair<Double?, String?>>): List<Chapter> {
        val result = mutableListOf<Chapter>()
        for ((start, title) in list.take(1024)) {
            if (start == null || start !in 0.0..1.0e9 || result.isNotEmpty() && start <= result.last().start) continue
            result += Chapter((title ?: "章节 ${result.size + 1}").take(160), start)
        }
        return result
    }
    /** The chapter [position] lies in, -1 before the first. */
    fun at(chapters: List<Chapter>, position: Double) = chapters.indexOfLast { it.start <= position + .05 }
    /** Where the closing credits begin, in seconds. */
    fun credits(list: List<JSONObject>): Double? = list.firstOrNull { it.words("MarkerType") == "CreditsStart" }?.number("StartPositionTicks")?.div(10_000_000)?.takeIf { it > 0 }
}
