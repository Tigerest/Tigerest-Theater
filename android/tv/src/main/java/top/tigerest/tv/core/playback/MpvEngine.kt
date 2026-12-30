package top.tigerest.tv.core.playback

import `is`.xyz.mpv.MPVLib
import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.theater.PlaybackController
import top.tigerest.theater.SettingsStore
import top.tigerest.tv.core.*

/** The driver's player: the phone app's PlaybackController, told what the phone's web page tells it (native/mpvVideoPlayer.js). */
class MpvEngine(private val player: PlaybackController, private val settings: SettingsStore, private val memoryMb: Long) : Engine {
    /** Lateness of the sound and of the subtitles in this film, in milliseconds. A film begins with the setting's. */
    var audioDelay = 0; private set
    var subtitleDelay = 0; private set
    /** The film they belong to: opened again after another app or an error it keeps them. */
    private var delaysOf = ""
    /** What the player said when a film's data ended before the film. */
    var message = ""
    private var subtitles: List<SubtitleTrack> = emptyList()

    private fun ask(method: String, vararg values: Any?) = player.dispatch(method, JSONArray().also { list -> values.forEach { list.put(it ?: JSONObject.NULL) } }, "tv")

    override fun load(playback: Playback, startSeconds: Double, play: Boolean, subtitle: SubtitleTrack?, audio: AudioTrack?) {
        message = ""; subtitles = playback.subtitles
        if (playback.item.itemId != delaysOf) { delaysOf = playback.item.itemId; subtitleDelay = 0; audioDelay = settings.number("video", "audio_delay.normal").toInt() }
        applySettings(); ask("setSubtitleDelay", subtitleDelay)
        ask("load", playback.url, JSONObject().put("startMilliseconds", startSeconds * 1000).put("autoplay", play),
            JSONObject().put("type", "video").put("headers", JSONObject().put("User-Agent", "${EmbyClient.CLIENT}/${EmbyClient.version}")).put("metadata", playback.item)
                .put("media", JSONObject().put("audioStreamIndex", audio?.index ?: -1).put("subtitleStreamIndex", subtitle?.index ?: -1)).put("dynamicRange", if (playback.isHdr) "hdr" else "sdr"),
            Tracks.argument(audio), Tracks.argument(subtitle))
        ask("notifyMetadata", playback.item.with("Name" to ItemText.title(playback.item)))
    }
    /** After a change of the settings, too: what is only for this film or this device goes over them. */
    fun applySettings() {
        player.applySettings()
        val cache = CacheBudget.of(settings.number("video", "cache"), memoryMb)
        MPVLib.setPropertyString("demuxer-max-bytes", "${cache.ahead}"); MPVLib.setPropertyString("demuxer-max-back-bytes", "${cache.behind}")
        ask("setAudioDelay", audioDelay)
    }
    /** Before the player lets go of the film: what it can still say of it. */
    var leaving: () -> Unit = {}
    override fun stop(source: String) { leaving(); if (player.state.active) player.dispatch("stop", JSONArray(), source) }
    override fun pause(on: Boolean) { ask(if (on) "pause" else "play") }
    override fun seek(seconds: Double) { ask("seekTo", seconds * 1000) }
    override fun speed(rate: Double) { ask("setPlaybackRate", rate * 1000) }
    override fun subtitle(track: SubtitleTrack?) {
        // The file's own list decides where a subtitle of the file is; one it does not have ends as none.
        val place = if (track?.embedded == null) Tracks.argument(track) else Tracks.place(tracks(), track, subtitles.count { it.embedded != null }) ?: -1
        player.chooseStream("sub", if (place == -1) -1 else track!!.index); ask("setSubtitleStream", place)
    }
    /** What is on the screen, by the player's own word: the server's number, -1 for none. */
    val subtitleShown: Int get() = Tracks.shown(tracks(), subtitles)
    /** The chosen one is a separate file that is still on its way. */
    val subtitleLoading: Boolean get() = player.subtitleLoading
    override fun audio(track: AudioTrack) { player.chooseStream("audio", track.index); ask("setAudioStream", Tracks.argument(track)) }
    /** A track of a file whose streams the server did not name: by mpv's number, 0 is none. */
    fun fileTrack(type: String, id: Int) { ask(if (type == "sub") "setSubtitleStream" else "setAudioStream", if (id > 0) id else -1) }
    override fun intro(marker: JSONObject) { ask("setIntroSkip", marker) }
    fun setAudioDelay(ms: Int) { audioDelay = ms.coerceIn(-10_000, 10_000); ask("setAudioDelay", audioDelay) }
    fun setSubtitleDelay(ms: Int) { subtitleDelay = ms.coerceIn(-600_000, 600_000); ask("setSubtitleDelay", subtitleDelay) }

    override val position get() = player.positionSeconds()
    override val duration get() = (ask("getDuration") as? Number)?.toDouble()?.div(1000) ?: 0.0
    override val rate get() = player.state.speed
    override fun stream(subtitle: Boolean) = player.chosenStream(if (subtitle) "sub" else "audio")
    override val cutShort get() = if (player.endedEarly) message.ifEmpty { "视频提前结束了，重新打开可以接着看" } else null

    // What the bar and the panels show
    fun tracks(): JSONArray = player.tracks()
    /** How far the film is in memory, in seconds from its beginning. */
    val buffered: Double get() = MPVLib.getPropertyDouble("demuxer-cache-time") ?: 0.0
    /** Seconds of the film in memory from here on; [buffered] still tells of the place before a jump until the first data of the new one come. */
    val ahead: Double get() = MPVLib.getPropertyDouble("demuxer-cache-duration") ?: 0.0
    val fileChapters: JSONArray get() = runCatching { JSONArray(MPVLib.getPropertyString("chapter-list") ?: "[]") }.getOrDefault(JSONArray())
    val fps: Double get() = MPVLib.getPropertyDouble("container-fps") ?: 0.0
    fun text(property: String): String? = MPVLib.getPropertyString(property)?.takeIf { it.isNotBlank() }
    fun whole(property: String): Int? = MPVLib.getPropertyInt(property)
}

/** The driver's server. */
class EmbyPlayback(private val client: EmbyClient) : PlaybackApi {
    override suspend fun playback(item: JSONObject, resume: Boolean, sourceId: String?) = client.playback(item, resume, sourceId)
    override suspend fun report(event: PlaybackEvent, playback: Playback, moment: Moment) = client.report(event, playback, moment.position, moment.paused, moment.rate, moment.audio, moment.subtitle)
    override suspend fun introSkip(playback: Playback) = client.introSkip(playback)
    override suspend fun episodes(seriesId: String, seasonId: String, start: Int, adjacentTo: String?) = client.episodes(seriesId, seasonId, start, adjacentTo = adjacentTo)
    override suspend fun seasons(seriesId: String) = client.seasons(seriesId).items
    override suspend fun item(id: String) = client.item(id)
}
