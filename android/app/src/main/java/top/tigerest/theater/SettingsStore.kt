package top.tigerest.theater

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/** The client settings: [description] is the shared settings_description.json, [prefs] keeps what the user changed. */
class SettingsStore(private val prefs: SharedPreferences, description: String) {
    constructor(context: Context) : this(context.getSharedPreferences("client-settings", Context.MODE_PRIVATE),
        context.assets.open("shared/settings_description.json").bufferedReader().use { it.readText() })
    private val source = JSONArray(description)
    private val defaults = JSONObject()
    private var connectionBeforeFixture: JSONObject? = null
    // The settings each page shows: the ones Android has that the description does not hide.
    private val shown = mutableMapOf<String, MutableSet<String>>()
    val values = JSONObject()
    val descriptions = JSONObject()
    val sections = JSONArray()
    var changed: (String, JSONObject) -> Unit = { _, _ -> }
    private val supported = mapOf(
        "appearance" to setOf("accent"),
        "home" to setOf("displayOrder","summaryEntry","themeSongs","libraryLayout"),
        "main" to setOf("enableMPV","allowBrowserZoom","userWebClient","serverConnectionMode","knownServers","checkForUpdates","onboardingTour","localSearch","animeWall","animeMetadata","nativePages"),
        "audio" to setOf("channels","normalize"),
        "video" to setOf("hardwareDecoding","autoPictureInPicture","deinterlace","cache","aspect","sync_mode","default_playback_speed","audio_delay.normal","force_transcode_hevc","force_transcode_4k","force_transcode_av1","force_transcode_hdr","force_transcode_hi10p","force_transcode_dovi","always_force_transcode","allow_transcode_to_hevc","prefer_transcode_to_h265"),
        "mpv" to setOf("enableDanmaku","audioLanguage","subtitleLanguage","cachePause","deband","toneMapping"),
        "subtitles" to setOf("ass_scale_border_and_shadow","ass_style_override","vertical_position","placement","color","border_color","border_size","background_color","background_transparency","size","font","bold"),
        "danmaku" to setOf("bold","fontsize","outline","shadow","scrolltime","opacity","displayarea","apiServer")
    )
    init {
        for (i in 0 until source.length()) {
            val group = source.getJSONObject(i); val name = group.getString("section")
            if (name == "__meta__") continue
            val entries = group.optJSONArray("values") ?: JSONArray()
            val raw = JSONObject(); val visible = JSONArray()
            for (j in 0 until entries.length()) {
                val entry = entries.getJSONObject(j); val key = entry.getString("value")
                var default = entry.opt("default") ?: ""
                if (default is JSONArray) default = SettingsPolicy.platformDefault(default)
                // Android has always detected the output's channels (MaxAudioChannels 6 for Emby).
                if (name == "audio" && key == "channels") default = "auto"
                if (name == "mpv" && key == "configMode") default = "embedded"
                if (name == "video" && key == "hardwareDecoding") default = "enabled"
                // The small window costs Android nothing: the same decoder goes on drawing.
                if (name == "video" && key == "autoPictureInPicture") default = true
                if (name == "subtitles" && key == "font") default = "sans-serif"
                // A television box has a small graphics chip: nothing that draws the picture once more, or on every refresh.
                if (BuildConfig.CLIENT_PLATFORM == "Android TV") { if (name == "mpv" && key == "deband") default = false; if (name == "video" && key == "sync_mode") default = "audio" }
                raw.put(key, default)
                if (key !in (supported[name] ?: emptySet()) || entry.optBoolean("hidden")) continue
                shown.getOrPut(name) { mutableSetOf() }.add(key)
                val description = JSONObject().put("key", key).put("displayName", entry.optString("display_name", key)).put("help", entry.optString("help"))
                val androidHelp = mapOf("hardwareDecoding" to "使用安卓 MediaCodec 解码；遇到异常可选择复制模式或关闭硬件解码。", "sync_mode" to "选择音视频同步时钟。弹幕始终按实际播放时间独立渲染。", "enableDanmaku" to "按播放器时间显示弹幕，可在播放页搜索、导入、屏蔽来源或调整偏移。", "cache" to "网络视频缓存上限，单位 MB。", "autoPictureInPicture" to "播放视频时回到桌面或切到别的应用，画面自动缩成系统小窗继续播放，字幕也在小窗里，弹幕不显示。关闭后离开应用会暂停，仍可用播放器上的「小窗」按钮。", "audio_delay.normal" to "正值延迟音频，负值提前音频，单位毫秒。")
                androidHelp[key]?.let { description.put("help",it) }
                if(name == "danmaku" && key == "bold") description.put("help","切换滚动与固定弹幕的粗体显示，立即应用。")
                // Android reads one provider; the desktop and iPad take an ordered list.
                if(name == "danmaku" && key == "apiServer") description.put("help","留空自动使用大河弹幕服务；也可填写兼容 Dandanplay API 的 HTTP(S) 服务地址，地址可以带路径。")
                if(name == "audio" && key == "channels") description.put("help","限制播放器可使用的声道数；安卓默认自动检测。")
                if(name == "subtitles" && key == "bold") description.put("help","用字体的粗体显示 SRT 等纯文本字幕；ASS 字幕保留脚本自带样式。安卓默认关闭。")
                if(name == "subtitles" && key == "vertical_position") description.put("help","0–150 的整数：100 贴着画面底部，数值越小越靠上；-1 表示按下面的「字幕位置」。")
                if(name == "mpv" && key == "enableDanmaku") description.put("displayName","启用弹幕")
                entry.optString("input_type").takeIf { it.isNotEmpty() }?.let { description.put("inputType", it) }
                entry.optJSONObject("possible_range")?.let { description.put("range", it) }
                entry.optJSONArray("possible_values")?.let { options ->
                    val choices = JSONArray(); val seen = mutableSetOf<String>()
                    for (k in 0 until options.length()) {
                        val pair = options.getJSONArray(k); val value = pair.get(0)
                        if (pair.optJSONObject(2)?.has("platforms") == true || !seen.add(value.toString()) || value == "osx_compat") continue
                        choices.put(JSONObject().put("value",value).put("title",pair.getString(1)))
                    }
                    description.put("options",choices)
                }
                visible.put(description)
            }
            defaults.put(name,JSONObject(raw.toString())); values.put(name,raw)
            if (supported.containsKey(name)) { descriptions.put(name,visible); sections.put(JSONObject().put("key",name).put("order",group.optInt("order",i))) }
        }
        val saved = runCatching { JSONObject(prefs.getString("values","{}")!!) }.getOrDefault(JSONObject())
        for (section in supported.keys) {
            val savedSection = saved.optJSONObject(section) ?: continue
            for (key in supported[section]!!) if (savedSection.has(key)) runCatching { set(section,key,savedSection.get(key),false) }
        }
        if (BuildConfig.DEBUG && ServerAddress.isOrphanedFixture(string("main", "userWebClient"), string("main", "serverConnectionMode"))) {
            set("main", "userWebClient", "", false)
        }
        // The first-run usage tour (shared/onboardingTour.js) cannot be skipped on a
        // new install; settings an earlier version saved belong to an upgraded user.
        if (saved.optJSONObject("main")?.has("onboardingTour") != true) set("main","onboardingTour",if (prefs.contains("values")) "upgrade" else "new",false)
    }
    /** Debug launch extras belong to the running fixture. Even unrelated
     * settings writes must preserve the last connection chosen by the user. */
    @Synchronized fun openFixture(address: String) {
        check(BuildConfig.DEBUG)
        ServerAddress.base(address)
        val main = values.getJSONObject("main")
        if (connectionBeforeFixture == null) connectionBeforeFixture = JSONObject(main, CONNECTION.toTypedArray())
        main.put("userWebClient", address).put("serverConnectionMode", "").put("knownServers", "")
    }

    @Synchronized fun selectionLoaded() {
        if (connectionBeforeFixture == null) return
        connectionBeforeFixture = null
        persist()
    }

    private fun persist() {
        val output = connectionBeforeFixture?.let { original ->
            JSONObject(values.toString()).also { copy ->
                for (key in CONNECTION) copy.getJSONObject("main").put(key, original.getString(key))
            }
        } ?: values
        prefs.edit().putString("values", output.toString()).apply()
    }

    @Synchronized fun set(section: String, key: String, value: Any, notify: Boolean = true): Boolean {
        require(key in (supported[section] ?: emptySet())) { "此设置不适用于安卓" }
        val validated = SettingsPolicy.validate(section,key,value,defaults.getJSONObject(section).get(key))
        val description = descriptions.optJSONArray(section)
        if (description != null) for (i in 0 until description.length()) {
            val entry = description.getJSONObject(i)
            if (entry.getString("key") == key && entry.has("options")) {
                val options = entry.getJSONArray("options")
                require((0 until options.length()).any { val option = options.getJSONObject(it).get("value"); if (option is Number && validated is Number) option.toDouble() == validated.toDouble() else option.toString() == validated.toString() }) { "设置选项无效" }
            }
        }
        values.getJSONObject(section).put(key,validated)
        persist()
        if (notify) changed(section,JSONObject(values.getJSONObject(section).toString()))
        return true
    }
    /**
     * 恢复本页默认值 resets what the page shows. Hidden entries stay, as on the desktop:
     * the server address and the remembered servers, whether the usage tour was seen,
     * the home's library layout, the audio delay.
     */
    @Synchronized fun reset(section: String): Boolean {
        require(supported.containsKey(section))
        for (key in shown[section].orEmpty()) values.getJSONObject(section).put(key,defaults.getJSONObject(section).get(key))
        persist(); changed(section,JSONObject(values.getJSONObject(section).toString())); return true
    }
    /**
     * What a page sets. Which server the client opens is chosen on the bundled chooser
     * ([fromAssets]); a server's own page may only name the remembered server it is.
     */
    @Synchronized fun setFromPage(section: String, key: String, value: Any, fromAssets: Boolean): Boolean {
        if (!fromAssets && section == "main" && key in CONNECTION)
            require(key == "knownServers" && onlyNamesServers(string(section,key),value.toString())) { "网页不能修改连接设置" }
        return set(section,key,value)
    }
    companion object {
        private val CONNECTION = setOf("userWebClient","serverConnectionMode","knownServers")
        /** Whether two remembered-server lists hold the same servers at the same addresses, in the same order. */
        fun onlyNamesServers(before: String, after: String): Boolean {
            if (before.isBlank() || after.length > 32768) return false
            return runCatching {
                val was = JSONObject(before); val now = JSONObject(after)
                val wasServers = was.remove("servers") as? JSONArray ?: return false
                val nowServers = now.remove("servers") as? JSONArray ?: return false
                if (canonical(was) != canonical(now) || wasServers.length() != nowServers.length()) return false
                (0 until wasServers.length()).all { i ->
                    val a = JSONObject(wasServers.getJSONObject(i).toString()); val b = JSONObject(nowServers.getJSONObject(i).toString())
                    for (shown in listOf("name","kind","serverId")) { a.remove(shown); b.remove(shown) }
                    a.length() > 0 && canonical(a) == canonical(b)
                }
            }.getOrDefault(false)
        }
        private fun canonical(value: Any?): String = when (value) {
            is JSONObject -> value.keys().asSequence().sorted().joinToString(",","{","}") { JSONObject.quote(it) + ":" + canonical(value.opt(it)) }
            is JSONArray -> (0 until value.length()).joinToString(",","[","]") { canonical(value.opt(it)) }
            is String -> JSONObject.quote(value)
            else -> value.toString()
        }
    }
    fun get(section: String, key: String): Any = values.getJSONObject(section).get(key)
    fun string(section: String, key: String) = get(section,key).toString()
    fun number(section: String, key: String) = string(section,key).toDoubleOrNull() ?: 0.0
    fun bool(section: String, key: String) = get(section,key) == true
}
