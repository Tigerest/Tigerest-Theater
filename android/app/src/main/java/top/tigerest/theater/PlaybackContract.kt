package top.tigerest.theater

import org.json.JSONArray

/** The shared Emby player uses music, #1 and an empty subtitle selection. */
object PlaybackContract {
    // API 35's 16 KB x86_64 image can stall in c2.goldfish.h264.decoder while
    // mpv waits for MediaCodec. Leave physical devices and manual modes alone.
    fun decoder(mode: String, hardware: String, product: String, api: Int): String = when(mode) {
        "disabled" -> "no"
        "copy" -> "mediacodec-copy"
        else -> if (api == 35 && hardware == "ranchu" && product == "sdk_gphone16k_x86_64")
            "no" else "mediacodec,mediacodec-copy"
    }

    fun isVideo(type: String) = type.lowercase() !in setOf("audio","music")
    fun track(value: String): String {
        val normalized = value.removePrefix("#")
        return if(normalized.isBlank() || normalized.toIntOrNull()?.let { it < 0 } == true) "no" else normalized
    }
    /** The address in a `#,address` selection: a subtitle file the server delivers separately. */
    fun externalSubtitle(value: Any?): String? = value?.toString()?.takeIf { it.startsWith("#,") }?.substring(2)?.takeIf { it.isNotBlank() }
    /** The newest subtitle track mpv added from [url], from its `track-list`. */
    fun externalSubtitleTrack(tracks: JSONArray, url: String): Int? {
        var id: Int? = null
        for(index in 0 until tracks.length()) {
            val track = tracks.optJSONObject(index) ?: continue
            if(track.optString("type") == "sub" && track.optBoolean("external") && track.optString("external-filename") == url && track.has("id"))
                id = maxOf(id ?: 0,track.optInt("id"))
        }
        return id
    }
    fun hasTrack(tracks: JSONArray, type: String, id: Int) = (0 until tracks.length()).any { tracks.optJSONObject(it)?.let { track -> track.optString("type") == type && track.optInt("id") == id } == true }
    /** Which line of a menu of the server's [streams] is in use, -1 for none of them; the menu of subtitles has 关闭字幕 as its first ([off]). */
    fun usedLine(streams: JSONArray, used: Int?, off: Boolean): Int {
        if(off && used == -1) return 0
        val at = (0 until streams.length()).indexOfFirst { streams.optJSONObject(it)?.optInt("index",-1) == used }
        return if(at < 0 || used == -1) -1 else if(off) at+1 else at
    }
    /** How long a page message stays: the page's milliseconds within 0.5–30 s; a page that gives none gets 3 s. */
    fun noticeMillis(value: Any?): Long {
        val ms = (value as? Number)?.toDouble() ?: value?.toString()?.toDoubleOrNull()
        return if(ms == null || !ms.isFinite()) 3000 else ms.toLong().coerceIn(500,30000)
    }
    /** mpv's vertical subtitle placement: `sub-align-y` and `sub-pos`. */
    data class SubtitleVertical(val align: String, val position: Int)
    /**
     * The subtitle's own vertical position (0–150, 100 at the bottom edge) goes
     * before the placement's top or bottom, as on the desktop; -1 follows the placement.
     */
    fun subtitleVertical(placement: String?, position: Double): SubtitleVertical =
        if(position >= 0) SubtitleVertical("bottom",minOf(position,150.0).toInt())
        else SubtitleVertical(placement?.ifEmpty { null } ?: "bottom",100)
    /**
     * Where the HDR overlay puts a subtitle of [textHeight] for `sub-pos` [position]:
     * its bottom [position]% of the way down to the bottom margin, as libass places
     * it, and inside the video.
     */
    fun subtitleTop(videoHeight: Float, textHeight: Float, margin: Float, position: Double): Float {
        val bottom = (videoHeight - margin) * position.coerceIn(0.0,150.0).toFloat() / 100f
        return (bottom - textHeight).coerceIn(0f,(videoHeight - textHeight).coerceAtLeast(0f))
    }
    fun subtitleBackground(color: String, alpha: String) = "#" + alpha + color.removePrefix("#")
    /** Bitmap subtitles have no text for the HDR output's native subtitle layer. */
    fun isImageSubtitle(codec: String) = codec.lowercase() in setOf("hdmv_pgs_subtitle","dvd_subtitle","dvb_subtitle","xsub")
    /** A video filmed upright: its aspect, and the quarter turn a phone's clip carries (mpv's `video-params/rotate`). */
    fun isPortrait(aspect: Double, rotate: Int) = aspect > 0 && (if(rotate % 180 == 0) aspect else 1/aspect) < 1
    data class Size(val width: Int, val height: Int)
    /** The largest box of the given aspect inside the pane. */
    fun fit(width: Int, height: Int, aspect: Double): Size =
        if(aspect <= 0 || width <= 0 || height <= 0) Size(width,height)
        else if(width.toDouble()/height > aspect) Size((height*aspect).toInt(),height)
        else Size(width,(width/aspect).toInt())
    /** mpv sizes subtitles in pixels of a 720-line frame; the overlay scales them with the visible video. */
    data class SubtitleStyle(val height: Int, val fontSize: Double, val borderSize: Double) {
        private val scale = height / 720f
        val textSize = (fontSize * scale).toFloat()
        val border = (borderSize * scale).toFloat()
        val verticalMargin = 22 * scale
        val sideMargin = 25 * scale
    }
    /** mpv `video-params` / `video-target-params` fields the dynamic range notice reads. */
    data class ColorParams(val width: Int = 0, val height: Int = 0, val primaries: String = "", val gamma: String = "", val maxLuma: Double = 0.0)
    /**
     * The playback-start notice: HDR or SDR output, from what source. Same rules
     * and wording as the Apple clients (DynamicRangeSummary.swift); null until
     * both colorspaces are known.
     */
    fun dynamicRangeText(source: ColorParams, target: ColorParams, dolbyVisionProfile: Int, toneMapping: String): String? {
        if(source.gamma.isEmpty() || target.gamma.isEmpty()) return null
        val hdr = setOf("pq","hlg"); val sourceHdr = source.gamma in hdr; val targetHdr = target.gamma in hdr
        val format = if(dolbyVisionProfile > 0) "杜比视界 Profile $dolbyVisionProfile" else if(source.gamma == "hlg") "HLG" else "HDR10"
        val mode = if(targetHdr) "HDR 输出 · $format"
            else if(sourceHdr) "SDR 输出 · $format 已色调映射（${toneMapping.ifEmpty { "自动" }}）"
            else "SDR 播放"
        val input = mutableListOf<String>()
        if(source.width > 0 && source.height > 0) input += "${source.width}×${source.height}"
        input += colorspace(source)
        // Mastering peaks are coded with small offsets (1000.6); report them in 10-nit steps.
        // MediaCodec hands mpv no mastering metadata, and mpv then reports PQ's 10000-nit ceiling.
        if(sourceHdr && source.maxLuma.isFinite() && source.maxLuma > 0 && source.maxLuma < 10000) input += "母版 ${Math.round(source.maxLuma/10)*10} nits"
        // A PQ target's max-luma is the signal's ceiling, not the screen's.
        val output = mutableListOf(colorspace(target)); if(targetHdr) output += "由系统按屏幕能力映射亮度"
        return "$mode\n片源 ${input.joinToString(" · ")}\n输出 ${output.joinToString(" · ")}"
    }
    private fun colorspace(params: ColorParams): String {
        val primaries = mapOf("bt.709" to "BT.709","bt.2020" to "BT.2020","display-p3" to "Display P3","dci-p3" to "DCI-P3",
            "bt.601-525" to "BT.601","bt.601-625" to "BT.601","apple" to "Apple RGB","adobe" to "Adobe RGB")[params.primaries]
            ?: params.primaries.uppercase().ifEmpty { "未知" }
        val transfer = mapOf("pq" to "PQ","hlg" to "HLG","srgb" to "sRGB","bt.1886" to "BT.1886","gamma2.2" to "Gamma 2.2",
            "gamma2.4" to "Gamma 2.4","linear" to "线性")[params.gamma] ?: params.gamma.ifEmpty { "未知" }
        return "$primaries / $transfer"
    }
    /** An end of file this far from the duration is a stream cut short, not the credits. */
    const val EARLY_END_SECONDS = 10.0
    /**
     * What to say when a video's data ends long before the video does. The player closes as it does after the
     * last picture, which looks like leaving by itself. The margin is wider than the log's: a file whose header
     * promises a little too much must say nothing.
     */
    fun cutShortNotice(video: Boolean, positionSeconds: Double?, durationSeconds: Double?): String? {
        val position = positionSeconds?.takeIf { it.isFinite() && it >= 0 } ?: return null
        val duration = durationSeconds?.takeIf { it.isFinite() && it > 0 } ?: return null
        val left = duration-position
        if(!video || left <= CUT_SHORT_SECONDS) return null
        return "视频提前结束了，还剩约 ${Math.round(left/60).coerceAtLeast(1)} 分钟。可能是网络或服务器中断，重新打开可以接着看"
    }
    private const val CUT_SHORT_SECONDS = 60.0
    /** What to say of a film that runs without a picture, whose screen is black from here on; null when it has one. [tracks]: mpv's track-list. */
    fun noPictureNotice(tracks: JSONArray): String? {
        if(tracks.length() == 0) return null
        val pictures = (0 until tracks.length()).mapNotNull { tracks.optJSONObject(it) }.filter { it.optString("type") == "video" }
        return when {
            pictures.any { it.optBoolean("selected") } -> null
            pictures.any { !it.optBoolean("albumart") } -> "这台设备放不出这个视频的画面，现在只有声音"
            else -> "这个视频只有声音，没有画面"
        }
    }
    /** What headsets, cars and watches may send. A key that only pauses or only plays needs its own action beside the toggle. */
    const val SESSION_ACTIONS = android.media.session.PlaybackState.ACTION_PLAY or android.media.session.PlaybackState.ACTION_PAUSE or
        android.media.session.PlaybackState.ACTION_PLAY_PAUSE or android.media.session.PlaybackState.ACTION_SEEK_TO or android.media.session.PlaybackState.ACTION_STOP
    /**
     * mpv's `video-aspect-override` for the picture setting [setting]. [natural] is the aspect the file itself has
     * (`video-dec-params`), 0 before it is known: `video-params` already has the override in it.
     */
    fun aspectOverride(setting: String, natural: Double): String = when(setting) {
        "force_4_3" -> "4:3"
        "force_16_9" -> "16:9"
        "force_16_9_if_4_3" -> if(kotlin.math.abs(natural-4.0/3) < .02) "16:9" else "-1"
        else -> "-1"
    }
    /**
     * The diagnostic line for a playback that ends: why and when, nothing else
     * (no title, address or account). A network stream cut short reaches mpv's
     * end of file as well; the time left tells it apart from a finished episode.
     */
    fun endRecord(cause: String, positionSeconds: Double?, durationSeconds: Double?, endOfFile: Boolean = false): String {
        val position = positionSeconds?.takeIf { it.isFinite() && it >= 0 }
        val duration = durationSeconds?.takeIf { it.isFinite() && it > 0 }
        fun seconds(value: Double?) = if(value == null) "unknown" else String.format(java.util.Locale.ROOT,"%.1fs",value)
        val left = if(position != null && duration != null) (duration-position).coerceAtLeast(0.0) else null
        val early = endOfFile && left != null && left > EARLY_END_SECONDS
        return "Player ended: $cause at ${seconds(position)} of ${seconds(duration)}" +
            (if(left != null) ", ${seconds(left)} left" else "") + (if(early) " (ended before the duration)" else "")
    }
}
