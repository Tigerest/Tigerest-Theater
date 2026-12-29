package top.tigerest.tv.ui.settings

import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.theater.SettingsStore

/**
 * The player settings this app offers: only those that PlaybackController, DanmakuOverlay or DanmakuRepository really read.
 * Titles, words and choices come from the shared settings_description.json unless the television needs others.
 */
class TvSettings(private val store: SettingsStore) {
    class Choice(val value: Any, val title: String)
    inner class Setting(val section: String, val key: String, title: String? = null, help: String? = null, choices: List<Choice>? = null, without: Set<Any> = emptySet()) {
        private val description: JSONObject? = store.descriptions.optJSONArray(section)?.let { all -> (0 until all.length()).map(all::getJSONObject).firstOrNull { it.getString("key") == key } }
        val title = title ?: description!!.getString("displayName")
        val help = (help ?: description?.optString("help")).orEmpty()
        /** Empty for a switch. */
        val choices: List<Choice> = choices ?: description?.optJSONArray("options").let { it ?: JSONArray() }.let { all -> (0 until all.length()).map(all::getJSONObject).map { Choice(it.get("value"), it.getString("title")) }.filter { it.value !in without } }
        val isSwitch get() = this.choices.isEmpty()
        val on get() = store.bool(section, key)
        val at get() = choices.indexOfFirst { same(it.value, store.get(section, key)) }
        val shown get() = if (isSwitch) if (on) "开" else "关" else choices.getOrNull(at)?.title ?: store.string(section, key)
        fun set(value: Any) = store.set(section, key, value)
    }

    val picture = listOf(
        Setting("video", "hardwareDecoding", help = "由电视的解码芯片解码。画面花屏或发绿时改用「硬解后复制」；仍不正常再关闭，高清视频会明显吃力。",
            choices = listOf(Choice("enabled", "开启（默认）"), Choice("copy", "硬解后复制"), Choice("disabled", "关闭"))),
        Setting("video", "aspect", without = setOf("custom")),
        Setting("mpv", "toneMapping", help = "HDR 片源显示在 SDR 电视上时使用的亮度曲线。"),
        Setting("mpv", "deband", help = "减轻渐变天空、暗部的色阶断层，会增加显卡负担，电视版默认关闭。"),
        Setting("video", "deinterlace"),
        Setting("video", "sync_mode", help = "「跟随音频时钟」最省力，是电视版的默认值。「显示重采样」让画面贴合电视的刷新率，负担更重；掉帧或声音变调时改回来。"),
        Setting("video", "cache", help = "网络视频最多先读多少。内存只有 1 GB 的盒子不要超过 75 MB。", without = setOf(500)),
        Setting("mpv", "cachePause"),
    )
    val sound = listOf(
        Setting("audio", "channels", help = "所有音轨都先解码成 PCM 再输出，不支持把杜比或 DTS 原样交给功放。"),
        Setting("audio", "normalize"),
        Setting("video", "audio_delay.normal", "音画偏移", "声音比画面早时调成正数，晚时调成负数。回音壁或功放有延迟时使用。",
            (-300..300 step 50).map { Choice(it, if (it == 0) "0 毫秒（默认）" else if (it > 0) "+$it 毫秒" else "$it 毫秒") }),
    )
    val subtitles = listOf(
        Setting("subtitles", "size", help = "纯文本字幕的大小；ASS 字幕保留脚本里的大小。", choices = listOf(Choice(24, "24（很小）"), Choice(32, "32（较小）"), Choice(42, "42（略小）"), Choice(-1, "55（默认）"), Choice(60, "60（较大）"))),
        Setting("subtitles", "color"),
        Setting("subtitles", "border_size"),
        Setting("subtitles", "border_color"),
        Setting("subtitles", "placement"),
        Setting("subtitles", "vertical_position", "字幕垂直位置", "电视裁掉画面边缘时，把字幕往上移。优先于「字幕位置」里的上下。",
            listOf(Choice(-1, "默认"), Choice(100, "100%（最底部）"), Choice(95, "95%"), Choice(90, "90%"), Choice(85, "85%"), Choice(80, "80%"))),
        Setting("subtitles", "bold", help = "只用于纯文本字幕；ASS 字幕保留脚本自带的样式。"),
        // "" is what mpv is told as "yes".
        Setting("subtitles", "ass_style_override", help = "「遵循字幕脚本」保留特效字幕的原样；需要统一字号和颜色时选「强制覆盖全部样式」。", without = setOf("yes")),
    )
    val danmaku = listOf(
        Setting("mpv", "enableDanmaku", help = "播放时按时间显示弹幕，自动按片名和集数匹配。"),
        Setting("danmaku", "fontsize", help = ""),
        Setting("danmaku", "scrolltime", "弹幕速度", "一条弹幕从右边滚到左边用的时间，越短越快。"),
        Setting("danmaku", "opacity", "弹幕不透明度", "数值越小越透明。"),
        Setting("danmaku", "displayarea", help = "弹幕最多占画面顶部多高。同屏太密时调小这一项，放不下的弹幕不显示。"),
        Setting("danmaku", "outline", "弹幕描边", ""),
        Setting("danmaku", "bold", "弹幕粗体", ""),
    )
    val speed = Setting("video", "default_playback_speed", help = "每次打开视频时使用这个倍速，播放中可以单独调整。")

    val apiServer: String get() = store.string("danmaku", "apiServer")
    /** What is wrong with [address], or null when it is in use now. Empty goes back to the service of the client. */
    fun setApiServer(address: String): String? = try { store.set("danmaku", "apiServer", address.trim()); null } catch (error: IllegalArgumentException) { "请输入以 http:// 或 https:// 开头的完整地址。" }

    val accent: String get() = store.string("appearance", "accent")
    /** false: not a colour. */
    fun setAccent(hex: String): Boolean = runCatching { store.set("appearance", "accent", hex.trim().uppercase()) }.isSuccess

    /** Everything about playing as it was first; where the danmaku come from is not a taste and stays. */
    fun reset() {
        val server = apiServer
        for (section in listOf("video", "audio", "subtitles", "mpv", "danmaku")) store.reset(section)
        store.set("danmaku", "apiServer", server); store.set("video", "audio_delay.normal", 0)
    }

    companion object {
        /** AccentPalette.presets of the Apple clients. */
        val ACCENTS = listOf("#FFB638" to "日光橙", "#5CDEC6" to "薄荷青", "#74B5FF" to "海盐蓝", "#B8A1FF" to "紫藤", "#FF89A6" to "樱桃粉", "#E4E9F4" to "雾白")
        private fun same(a: Any, b: Any) = if (a is Number && b is Number) a.toDouble() == b.toDouble() else a.toString() == b.toString()
    }
}
