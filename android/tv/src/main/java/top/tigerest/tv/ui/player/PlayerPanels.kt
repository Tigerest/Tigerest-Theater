package top.tigerest.tv.ui.player

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.theater.DanmakuRepository
import top.tigerest.theater.SettingsStore
import top.tigerest.theater.danmakuProblem
import top.tigerest.theater.danmakuSummary
import top.tigerest.tv.core.*
import top.tigerest.tv.core.playback.*
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/** What the panels hold: tracks, danmaku, episodes and the rest, each as a list of lines. Words as in the Apple TV client. */
class PlayerPanels(
    private val panel: SidePanel, private val driver: PlayerDriver, private val engine: MpvEngine, private val server: PlaybackApi, private val settings: SettingsStore,
    private val danmaku: DanmakuRepository, private val display: DisplayMatch, private val scope: CoroutineScope, private val say: (String) -> Unit,
    private val report: () -> PanelPage,
) {
    /** What the picture is and becomes, by the player's word; for 信息. */
    var range = ""
    /** The item the danmaku are for: until its automatic match has begun a choice would be kept for the episode before. */
    var matched = ""
    private val film get() = driver.film?.takeIf { it.open }
    private val waiting = listOf(Row("busy", "视频打开后可以选择", kind = Row.Kind.BUSY))

    fun page(control: Control): PanelPage? = when (control) {
        Control.EPISODES -> episodes(); Control.SUBTITLES -> subtitles(); Control.AUDIO -> audio(); Control.DANMAKU -> danmaku(); Control.SPEED -> speed()
        Control.CHAPTERS -> chapters(); Control.PICTURE -> picture(); Control.INFO -> info(); Control.REPORT -> report(); Control.PLAY, Control.PREVIOUS, Control.NEXT -> null
    }

    // Settings with a list of values, as the settings page names them

    private class Choice(val value: Any, val title: String)
    private fun choices(section: String, key: String): List<Choice> = settings.descriptions.optJSONArray(section)?.objects()?.firstOrNull { it.text("key") == key }?.objects("options").orEmpty().map { Choice(it.get("value"), it.getString("title")) }
    private fun current(section: String, key: String, choices: List<Choice>): Int {
        val now = settings.string(section, key); val number = now.toDoubleOrNull()
        return choices.indexOfFirst { it.value.toString() == now || number != null && (it.value as? Number)?.toDouble() == number }
    }
    private fun stepper(section: String, key: String, title: String, note: String? = null): Row {
        val choices = choices(section, key); val at = current(section, key, choices)
        return Row(key, title, note, choices.getOrNull(at)?.title ?: settings.string(section, key), step = { direction, _ -> choices.getOrNull((if (at < 0) 0 else at + direction).coerceIn(0, choices.lastIndex.coerceAtLeast(0)))?.let { settings.set(section, key, it.value) }; panel.refresh() })
    }

    // Tracks

    private fun subtitles() = PanelPage("字幕") {
        val film = film ?: return@PanelPage waiting
        val tracks = film.playback.subtitles; val loading = if (engine.subtitleLoading) engine.stream(true) else null; val shown = if (tracks.isEmpty() || loading != null) -1 else engine.subtitleShown; val file = if (tracks.isEmpty()) Tracks.ofFile(engine.tracks(), "sub") else emptyList()
        buildList {
            if (tracks.isNotEmpty() || file.isNotEmpty()) add(Row("off", "关闭字幕", mark = if (tracks.isEmpty()) file.none { it.selected } else shown < 0 && loading == null) { if (tracks.isEmpty()) engine.fileTrack("sub", 0) else driver.subtitle(null); panel.refresh() })
            tracks.forEach { track -> add(Row("s${track.index}", track.title, if (track.index == loading) "正在载入字幕…" else Tracks.note(track), mark = track.index == shown) { driver.subtitle(track); panel.refresh() }) }
            file.forEach { track -> add(Row("f${track.id}", track.title, track.note.ifEmpty { null }, mark = track.selected) { engine.fileTrack("sub", track.id); panel.refresh() }) }
            if (isEmpty()) add(Row("none", "此视频未发现可用字幕。", kind = Row.Kind.TEXT))
            add(Row("adjust", "调整", kind = Row.Kind.HEAD))
            add(Row("delay", "字幕时间", "左右键每次 0.1 秒，确定键归零", lateness(engine.subtitleDelay / 1000.0), step = { direction, held -> engine.setSubtitleDelay(engine.subtitleDelay + direction * if (held) 500 else 100); panel.refresh() }) { engine.setSubtitleDelay(0); panel.refresh() })
            add(stepper("subtitles", "size", "字幕字号", "自带样式的字幕（ASS）保持原样"))
        }
    }
    private fun audio() = PanelPage("音轨") {
        val film = film ?: return@PanelPage waiting
        val tracks = film.playback.audio; val now = engine.stream(false)
        buildList {
            tracks.forEach { track -> add(Row("a${track.index}", track.title, Tracks.note(track).ifEmpty { null }, mark = track.index == now) { driver.audio(track); panel.refresh() }) }
            if (tracks.isEmpty()) Tracks.ofFile(engine.tracks(), "audio").forEach { track -> add(Row("f${track.id}", track.title, track.note.ifEmpty { null }, mark = track.selected) { engine.fileTrack("audio", track.id); panel.refresh() }) }
            if (isEmpty()) add(Row("none", "此视频没有声音。", kind = Row.Kind.TEXT))
            add(Row("adjust", "调整", kind = Row.Kind.HEAD))
            add(Row("delay", "声音偏移", "左右键每次 50 毫秒，确定键归零", engine.audioDelay.let { if (it == 0) "0" else (if (it < 0) "提前" else "延后") + " ${abs(it)} 毫秒" }, step = { direction, _ -> engine.setAudioDelay(engine.audioDelay + direction * 50); panel.refresh() }) { engine.setAudioDelay(0); panel.refresh() })
        }
    }
    private fun lateness(seconds: Double) = if (abs(seconds) < .05) "0" else (if (seconds < 0) "提前" else "延后") + " ${plain(abs(seconds))} 秒"
    private fun plain(value: Double) = "%.1f".format(Locale.ROOT, value).removeSuffix(".0")

    private fun speed() = PanelPage("播放速度") { SPEEDS.map { rate -> Row("$rate", speedText(rate), mark = abs(engine.rate - rate) < .01) { driver.speed(rate) } } }
    private fun picture() = PanelPage("画面比例") {
        val choices = choices("video", "aspect").filter { it.value != "custom" }; val now = settings.string("video", "aspect")
        choices.map { choice -> Row(choice.value.toString(), choice.title, mark = choice.value == now) { settings.set("video", "aspect", choice.value); panel.refresh() } }
    }

    // Chapters

    /** By the file, else by the server. */
    fun chapterList(): List<Chapter> { val film = film ?: return emptyList(); return Chapters.ofFile(engine.fileChapters).takeIf { it.size > 1 } ?: Chapters.ofServer(film.chapters).takeIf { it.size > 1 } ?: emptyList() }
    private fun chapters(): PanelPage {
        val list = chapterList()
        return PanelPage("章节", live = true) {
            val at = film?.let { Chapters.at(list, it.clock.place) } ?: -1
            list.mapIndexed { index, chapter -> Row("c$index", chapter.title, value = ItemText.clock(chapter.start), mark = index == at) { driver.seek(chapter.start); panel.pop() } }
        }
    }

    // Episodes

    private fun episodes(): PanelPage {
        val shelf = driver.shelf; val own = shelf.seasonId; val series = shelf.seriesId
        var season = own; var name: String? = null; var seasons: List<JSONObject> = emptyList(); var list: List<JSONObject> = emptyList(); var problem: String? = null; var job: Job? = null
        fun load(id: String) {
            job?.cancel(); season = id; list = emptyList(); problem = null
            if (id == own) { shelf.complete(); panel.refresh(); return }
            job = scope.launch {
                try {
                    var start = 0
                    while (start < 5000) {
                        val page = server.episodes(series!!, id, start, null); start += page.items.size
                        list = Season.merge(list, page.items); if (page.items.isEmpty() || page.total?.let { start >= it } ?: (page.items.size < 100)) break
                        panel.refresh()
                    }
                } catch (stopped: CancellationException) { throw stopped } catch (failed: Exception) { problem = failed.message ?: "服务器没有响应" }
                job = null; panel.refresh()
            }
            panel.refresh()
        }
        if (own != null && series != null) {
            shelf.complete()
            scope.launch { seasons = try { Season.seasons(server.seasons(series), driver.item) } catch (stopped: CancellationException) { throw stopped } catch (_: Exception) { emptyList() }; panel.refresh() }
        }
        val chooser = PanelPage("选择季") { seasons.map { other -> Row(other.itemId, ItemText.title(other), mark = other.itemId == season) { name = ItemText.title(other); panel.pop(); load(other.itemId) } } }
        return PanelPage("选集", right = { if (seasons.size > 1) "右键换季 ›" to { panel.push(chooser) } else null }) {
            if (own == null || series == null) return@PanelPage listOf(Row("none", "服务器没有提供此集的剧集或季信息。", kind = Row.Kind.TEXT))
            val here = season == own; val shown = if (here) shelf.list else list; val loading = if (here) shelf.loading else job != null; val error = if (here) shelf.error else problem
            buildList {
                if (seasons.size > 1) add(Row("season", name ?: seasons.firstOrNull { it.itemId == own }?.let(ItemText::title) ?: "当前季", value = "换一季 ›") { panel.push(chooser) })
                shown.forEach { episode -> add(episode(episode)) }
                if (loading) add(Row("busy", "正在读取…", kind = Row.Kind.BUSY))
                else if (error != null) add(Row("again", "重试", error) { if (here) shelf.retry() else load(season!!); panel.refresh() })
                else if (shown.isEmpty()) add(Row("none", "暂无可播放剧集。", kind = Row.Kind.TEXT))
            }
        }
    }
    private fun episode(episode: JSONObject): Row {
        val playing = episode.itemId == driver.item.itemId
        val note = when (val watched = ItemText.watched(episode)) { Watched.Yes -> "已看"; is Watched.Part -> if (playing) null else "看到 ${ItemText.clock(episode.resumeTicks / 1.0e7)}"; else -> null }
        return Row("e${episode.itemId}", episodeTitle(episode), if (playing) "正在播放" else note, mark = playing) { if (!playing) driver.choose(episode); panel.pop() }
    }

    // Danmaku

    private fun danmaku() = PanelPage("弹幕") {
        val on = settings.bool("mpv", "enableDanmaku")
        buildList {
            add(Row("on", "显示弹幕", danmakuSummary(on, danmaku.matching, danmaku.sources, danmaku.said), if (on) "开" else "关") { settings.set("mpv", "enableDanmaku", !on); panel.refresh() })
            if (!on) return@buildList
            danmaku.sources.forEach { source -> add(Row("d${source.id}", source.title, listOfNotNull("${source.comments.size} 条", source.delay.takeIf { it != 0.0 }?.let(::lateness)).joinToString(" · "), if (source.enabled) "›" else "已屏蔽 ›") { panel.push(source(source.id)) }) }
            add(Row("find", "搜索其他作品", "匹配不对时手动选择作品和集数") { panel.push(search()) })
            add(Row("match", "重新自动匹配") { danmaku.autoMatch(driver.item); panel.refresh() })
            add(Row("look", "显示", kind = Row.Kind.HEAD))
            add(stepper("danmaku", "displayarea", "显示范围")); add(stepper("danmaku", "fontsize", "字号")); add(stepper("danmaku", "opacity", "不透明度")); add(stepper("danmaku", "scrolltime", "滚动时长"))
        }
    }
    private fun source(id: String) = PanelPage("弹幕来源") {
        val source = danmaku.sources.firstOrNull { it.id == id } ?: return@PanelPage listOf(Row("none", "这个弹幕来源已经不在了。", kind = Row.Kind.TEXT))
        fun set(on: Boolean, delay: Double) { runCatching { danmaku.sourceSetting(id, on, delay.coerceIn(-3600.0, 3600.0)) }; panel.refresh() }
        listOf(Row("title", source.title, kind = Row.Kind.TEXT), Row("on", "显示这个来源", "${source.comments.size} 条弹幕", if (source.enabled) "开" else "关") { set(!source.enabled, source.delay) },
            Row("delay", "弹幕时间", "左右键每次 0.5 秒，确定键归零", lateness(source.delay), step = { direction, held -> set(source.enabled, ((source.delay + direction * if (held) 5.0 else .5) * 10).roundToInt() / 10.0) }) { set(source.enabled, 0.0) })
    }
    private fun search(): PanelPage {
        val item = driver.item
        var word = item.words("SeriesName") ?: ItemText.title(item); var found: List<JSONObject>? = null; var problem: String? = null; var job: Job? = null
        fun go(text: String) {
            word = text.trim(); if (word.isEmpty()) return
            job?.cancel(); found = null; problem = null
            job = scope.launch {
                try { found = withContext(Dispatchers.IO) { danmaku.search(word) }.objects() } catch (stopped: CancellationException) { throw stopped } catch (failed: Exception) { problem = danmakuProblem(failed, "搜索没有成功，请稍后重试", "连不上弹幕服务，请检查网络后重试") }
                job = null; panel.refresh()
            }
            panel.refresh()
        }
        return PanelPage("搜索作品", start = { "go" }) {
            buildList {
                add(Row("word", word, "作品名称", kind = Row.Kind.FIELD, typed = ::go)); add(Row("go", "搜索“$word”") { go(word) })
                if (job != null) add(Row("busy", "正在搜索…", kind = Row.Kind.BUSY))
                problem?.let { add(Row("problem", it, kind = Row.Kind.TEXT)) }
                found?.let { list ->
                    if (list.isEmpty()) add(Row("empty", "未找到对应作品，请尝试其他名称。", kind = Row.Kind.TEXT))
                    list.forEachIndexed { index, anime -> add(Row("w$index", anime.words("animeTitle") ?: "未命名作品", listOfNotNull(anime.words("typeDescription"), anime.whole("episodeCount")?.takeIf { it > 0 }?.let { "$it 集" }).joinToString(" · ").ifEmpty { null }) { panel.push(works(anime)) }) }
                }
            }
        }
    }
    /** The episodes of a work that was found. */
    private fun works(anime: JSONObject): PanelPage {
        val opened = driver.item.itemId
        val id = anime.opt("bangumiId")?.toString() ?: anime.opt("animeId")?.toString().orEmpty(); val title = anime.words("animeTitle").orEmpty(); val number = driver.item.whole("IndexNumber")
        var list: List<JSONObject>? = null; var problem: String? = null; var busy = true; var choosing: String? = null
        fun read() {
            busy = true; problem = null
            scope.launch {
                try { list = withContext(Dispatchers.IO) { danmaku.episodes(id) }.objects() } catch (stopped: CancellationException) { throw stopped } catch (failed: Exception) { problem = danmakuProblem(failed, "剧集读取失败，请稍后重试", "连不上弹幕服务，请检查网络后重试") }
                busy = false; panel.refresh()
            }
        }
        fun choose(episode: JSONObject, page: PanelPage) {
            val target = episode.opt("episodeId")?.toString() ?: return; if (choosing != null) return
            if (driver.item.itemId != opened || matched != opened) { problem = if (driver.item.itemId != opened) "已经换了一集，请重新搜索" else "正在准备这一集，请稍后再选"; panel.refresh(); return }
            // Every choice makes the answers to the one before void.
            val token = danmaku.currentToken(); val said = danmaku.said
            choosing = target; problem = null; panel.refresh()
            scope.launch {
                val count = try { withContext(Dispatchers.IO) { danmaku.selectEpisode(id, target, "$title - ${episode.words("episodeTitle").orEmpty()}", token) } } catch (stopped: CancellationException) { throw stopped }
                    catch (failed: Exception) { problem = danmakuProblem(failed, "弹幕没有载入，请稍后重试", "连不上弹幕服务，请检查网络后重试"); -1 }
                choosing = null
                if (count > 0) say("已载入 $count 条弹幕") else if (count == 0 && problem == null)
                    problem = if (danmaku.sources.any { it.id == target }) "这一集没有弹幕" else danmaku.said.takeIf { it != said && it.isNotBlank() }?.lineSequence()?.first() ?: "弹幕没有载入，请稍后重试"
                if (count > 0 && panel.top === page) panel.popTo(1) else panel.refresh()
            }
        }
        lateinit var page: PanelPage
        page = PanelPage(title.ifEmpty { "选择集数" }, start = { list?.firstOrNull { it.opt("episodeNumber")?.toString() == number?.toString() }?.let { "n${it.opt("episodeId")}" } ?: list?.firstOrNull()?.let { "n${it.opt("episodeId")}" } }) {
            buildList {
                problem?.let { text -> add(Row("again", "重试", text) { if (list == null) { read(); panel.refresh() } else { problem = null; panel.refresh() } }) }
                if (busy) add(Row("busy", "正在读取…", kind = Row.Kind.BUSY))
                list?.let { episodes -> if (episodes.isEmpty()) add(Row("empty", "这部作品没有可以读取的选集。", kind = Row.Kind.TEXT)); episodes.forEach { episode -> val key = "n${episode.opt("episodeId")}"; add(Row(key, episode.words("episodeTitle") ?: "第 ${episode.opt("episodeNumber")} 集", value = if (key == "n$choosing") "正在载入…" else null) { choose(episode, page) }) } }
            }
        }
        read()
        return page
    }

    // Information

    private fun info() = PanelPage("播放信息", live = true) {
        val film = film ?: return@PanelPage waiting
        fun row(title: String, note: String?) = note?.takeIf { it.isNotBlank() }?.let { Row(title, title, it) }
        val video = film.playback.source.objects("MediaStreams").firstOrNull { it.text("Type") == "Video" }
        val lost = engine.whole("frame-drop-count") ?: 0; val undecoded = engine.whole("decoder-frame-drop-count") ?: 0
        listOfNotNull(
            row("画面", listOfNotNull(engine.whole("video-params/w")?.let { "$it × ${engine.whole("video-params/h")}" }, engine.fps.takeIf { it > 0 }?.let { "%.3f".format(Locale.ROOT, it).trimEnd('0').trimEnd('.') + " 帧/秒" }, engine.text("video-format")?.uppercase()).joinToString(" · ")),
            row("动态范围", range.ifEmpty { video?.words("VideoRange") }),
            row("解码", engine.text("hwdec-current").let { if (it == null || it == "no") "软件解码" else "硬件解码（$it）" }),
            row("丢帧", "显示 $lost · 解码 $undecoded"),
            row("声音", listOfNotNull(engine.text("audio-codec-name")?.uppercase(), engine.whole("audio-params/channel-count")?.let { "$it 声道" }, engine.whole("audio-params/samplerate")?.let { "$it Hz" }).joinToString(" · ")),
            row("缓冲", "%.0f 秒".format(Locale.ROOT, (engine.buffered - film.clock.place).coerceAtLeast(0.0))),
            row("电视输出", display.mode), row("文件", listOfNotNull(film.playback.source.words("Container")?.uppercase(), film.playback.source.number("Bitrate")?.takeIf { it > 0 }?.let { "%.1f Mbps".format(Locale.ROOT, it / 1_000_000) }).joinToString(" · ")),
            if (film.reports.failing) row("进度", "服务器没有收到播放进度，稍后会再报告") else null)
    }

    companion object {
        private val SPEEDS = listOf(.5, .75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0)
        fun speedText(rate: Double) = "%.2f".format(Locale.ROOT, rate).trimEnd('0').trimEnd('.') + "×"
        /** 第 4 集 · 名字. */
        fun episodeTitle(episode: JSONObject): String { val number = ItemText.whole(episode, "IndexNumber")?.let { "第 $it 集" }; val name = ItemText.title(episode); return if (number == null || name == number) name else "$number · $name" }
    }
}
