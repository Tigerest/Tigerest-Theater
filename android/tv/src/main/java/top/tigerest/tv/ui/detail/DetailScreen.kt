package top.tigerest.tv.ui.detail

import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.yield
import org.json.JSONObject
import top.tigerest.theater.Repeats
import top.tigerest.tv.UserDataChange
import top.tigerest.tv.core.*
import top.tigerest.tv.ui.*
import top.tigerest.tv.withUserData

/**
 * The page of a series, a season, an episode or a film. It shows at once what the list it was opened from knew, and the
 * rest when the server has answered. Another episode or season chosen here takes the page over instead of lying on top
 * of it. [from]: the item of the page below, when that is one of these.
 */
class DetailScreen(host: Host, private var item: JSONObject, private val from: String? = null) : Screen(host), EpisodesPart.Events {
    private val id get() = item.itemId
    private val type get() = item.itemType
    private val container get() = ItemText.isContainer(item)
    private val marks = LocalMarks()
    private var details = MediaDetails(item)
    /** What a series or season goes on with. */
    private var next: NextEpisode.Choice? = null
    private var nextPending = false
    /** OK was pressed before the episode was known. */
    private var playWhenKnown = false
    /** The server has answered; before that the page has only what the list knew. */
    private var complete = false
    private var problem: String? = null
    private var versionId: String? = null
    private var reading: Job? = null
    private var quiet: Job? = null
    private var similarJob: Job? = null
    private val changing = HashSet<String>()
    /** The episodes as they were when the player was opened here, and the ones whose record changed since. */
    private var beforePlaying: List<JSONObject>? = null
    private val playedHere = HashSet<String>()
    private var panel: Panel? = null
    private var reader: ReadingView? = null
    private var readerReturn: View? = null

    // Views

    private lateinit var root: FrameLayout
    private val page = PageColumn(context)
    private val backdrop = Backdrop(context)
    private val series = context.label(size = 14, color = Look.MUTED, bold = true)
    private val title = context.label(size = 34, bold = true, lines = 2)
    private val logo = LogoView(context) { has -> title.visible(!has) }
    private val titleBox = FrameLayout(context).apply { addView(title, frame(MATCH, WRAP, Gravity.BOTTOM)); addView(logo, frame(dp(300), dp(66), Gravity.BOTTOM)) }
    private val facts = context.label(size = 13, bold = true)
    private val overview = TextPanel(context, 3, 13, null) { read("剧情简介", ItemText.plain(item.text("Overview").orEmpty())) }.apply { setPadding(dp(10), dp(6), dp(10), dp(6)); isFocusable = false }
    private val main = TvButton(context, "", primary = true, onClick = ::playMain)
    private val restart = TvButton(context, "从头播放") { play(item, resume = false) }
    private val retry = TvButton(context, "重试") { retrying(); load() }
    /** What is missing again by itself while the page says that the server does not answer. */
    private val repeats: Repeats = repeats({ text -> if (problem != null) { problem = text; showHint() }; episodes.retell(text) }) { if (problem != null) load() else if (episodes.failing) episodes.reload() }
    private val favorite = TvButton(context, "收藏") { mark(favorite = !item.favorite) }
    private val played = TvButton(context, "标为已看") { askPlayed(item) }
    private val version = TvButton(context, "版本", onClick = ::chooseVersion)
    private val work = TvButton(context, "查看作品", onClick = ::openWork)
    private val talk = TvButton(context, "评论") { page.enter(comments) }
    private val actions = context.row(10) { for (button in listOf(main, restart, retry, favorite, played, version, work, talk)) addView(button) }
    private val hint = context.label(size = 12, color = Look.MUTED)
    private val episodes = EpisodesPart(context, model, scope, marks, this)
    private val people = PersonAdapter(model)
    private val peopleRow = context.rail(context.dp(PersonAdapter.HEIGHT), 14, above = 14).apply { adapter = people }
    private val peoplePart = section("演职员", peopleRow)
    private val posterWidth = context.dp(104)
    private val similar = WorkAdapter(model, posterWidth) { Pages.open(host, it) }
    private val similarRow = context.rail(posterWidth * 3 / 2 + context.dp(46), 16, above = 14).apply { adapter = similar }
    private val similarPart = section("相似作品", similarRow)
    private val workInfo = info { read("作品信息", workInfoText()) }
    private val mediaInfo = info { read("媒体信息", mediaInfoText()) }
    private val infoRow = context.row(16) { setPadding(dp(Look.EDGE_X), dp(14), dp(Look.EDGE_X), 0); gravity = Gravity.TOP; addView(workInfo, linear(0, WRAP, 1f)); addView(mediaInfo, linear(0, WRAP, 1f)) }
    private val infoPart = context.column { addView(sectionTitle("资料")); addView(infoRow) }
    private val comments = FrameLayout(context).apply { setPadding(dp(Look.EDGE_X), 0, dp(Look.EDGE_X), 0); clipChildren = false; clipToPadding = false }

    private fun info(onOpen: () -> Unit) = TextPanel(context, 8, 13, round(Look.SURFACE, context.dp(9).toFloat()), onOpen).apply { setPadding(dp(16), dp(14), dp(16), dp(14)); isFocusable = true }
    private fun sectionTitle(text: String) = context.heading(text).apply { setPadding(dp(Look.EDGE_X), 0, 0, 0) }
    private fun section(text: String, row: View) = context.column { clipChildren = false; clipToPadding = false; addView(sectionTitle(text)); addView(row); visible(false) }

    override fun create(): View {
        val width = context.resources.displayMetrics.widthPixels; val height = context.resources.displayMetrics.heightPixels
        page.moving.addView(backdrop, 0, frame(width * 62 / 100, height * 74 / 100, Gravity.TOP or Gravity.END))
        val hero = context.column {
            clipChildren = false; clipToPadding = false; setPadding(dp(Look.EDGE_X), dp(50), dp(Look.EDGE_X), 0)
            addView(series, linear(dp(560), WRAP).apply { bottomMargin = dp(6) }); addView(titleBox, linear(dp(560), WRAP)); addView(facts, linear(dp(640), WRAP).apply { topMargin = dp(11) })
            addView(overview, linear(dp(560), WRAP).apply { topMargin = dp(5); marginStart = -dp(10) })
            addView(actions, linear(MATCH, WRAP).apply { topMargin = dp(12) }); addView(hint, linear(MATCH, dp(16)).apply { topMargin = dp(7) })
        }
        fun add(part: View) = page.column.addView(part, linear(MATCH, WRAP).apply { topMargin = context.dp(26) })
        page.column.addView(hero, linear(MATCH, WRAP)); page.part(overview, hero, top = true); page.part(actions, hero, top = true)
        page.column.addView(episodes.view, linear(MATCH, WRAP).apply { topMargin = context.dp(14) })
        for (row in listOf(episodes.seasonRow, episodes.jumpRow, episodes.rail, episodes.message)) page.part(row, episodes.view)
        add(peoplePart); page.part(peopleRow, peoplePart); add(similarPart); page.part(similarRow, similarPart); add(infoPart); page.part(infoRow, infoPart); add(comments); page.part(comments)
        page.first = { listOf(main, retry, favorite).firstOrNull { it.isShown && it.isFocusable } }
        page.onFocus = { showHint(); episodes.focusMoved() }
        overview.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> if (overview.cut != overview.isFocusable) overview.isFocusable = overview.cut }
        scope.launch { model.userData.collect(::changed) }
        show(item)
        return FrameLayout(context).apply { root = this; addView(page, frame()) }
    }

    /** Makes this the page of [next]. */
    private fun show(next: JSONObject) {
        reading?.cancel(); quiet?.cancel(); similarJob?.cancel(); panel?.close(); panel = null; comments.removeAllViews(); comments.visible(false); talk.visible(false)
        item = marks.settled(next); details = MediaDetails(item); this.next = null; nextPending = container; playWhenKnown = false; complete = false; problem = null; versionId = null; beforePlaying = null; playedHere.clear()
        similar.submit(emptyList()); similarPart.visible(false)
        bind(); load()
    }

    // Reading

    private val seriesId get() = if (type == "Series") id else item.text("SeriesId")?.takeIf(EmbyRules::isId)
    private val hasEpisodes get() = type == "Series" || type == "Season" || type == "Episode"

    private fun load() {
        val client = model.client.value ?: return
        reading?.cancel(); quiet?.cancel(); repeats.stop(); problem = null; showHint()
        reading = scope.launch {
            val known = seriesId != null && (type != "Episode" || Seasons.idOf(item) != null)
            if (hasEpisodes && known) launch { readEpisodes(client) }
            try { adopt(client.item(id)) } catch (error: ServerException) { problem = error.message; bind(); if (hasEpisodes && !known) episodes.tell(error.message.orEmpty(), ::load); repeats.failed(error.unanswered); return@launch }
            if (hasEpisodes && !known) launch { readEpisodes(client) }
            if (type == "Series" || type == "Movie") readSimilar(client)
            delay(400); openComments()
        }
    }
    /** The server's record of the item; a mark made while it was on its way is newer. */
    private fun adopt(full: JSONObject) { item = marks.settled(full); details = MediaDetails(item); complete = true; problem = null; bind(); arrived() }
    /** Everything the page has to show without a failure is here. */
    private fun arrived() { if (problem == null && !episodes.failing) repeats.through() }
    override fun retrying() = repeats.viewer()
    override fun episodesFailed(error: ServerException) { if (problem == null) repeats.failed(error.unanswered) }

    private suspend fun readEpisodes(client: EmbyClient) = coroutineScope {
        val series = seriesId; val own = when (type) { "Season" -> id; "Episode" -> Seasons.idOf(item); else -> null }
        if (series == null || type == "Episode" && own == null) { episodes.tell("服务器没有提供此集的剧集或季信息。", null); nextPending = false; bindMain(); return@coroutineScope }
        episodes.begin(series); val before = episodes.season
        // A series asks which episode is next; a long season as well, its first page does not tell.
        val asked = if (type == "Series") async { answer { client.nextEpisode(series) } } else null
        if (own != null) { episodes.showSeasons(Seasons.of(episodes.seasons, if (type == "Episode") item else null)); episodes.open(client, own, item.takeIf { type == "Episode" }, id.takeIf { type == "Episode" }) }
        try { showSeasons(readSeasons(client, series)) } catch (error: ServerException) {
            asked?.cancel()
            // The season of the page itself does not need the others.
            if (own == null) { episodes.tell(error.message.orEmpty(), ::load); nextPending = false; if (main.isFocused) episodes.focusRetry(); bindMain(); episodesFailed(error); return@coroutineScope }
        }
        if (type == "Series") {
            val episode = asked?.await()?.let(marks::settled)
            if (episode != null) goOn(episode)
            val first = episodes.seasons.firstOrNull { it.itemId == episode?.text("SeasonId") } ?: Seasons.first(episodes.seasons)
            if (first == null) episodes.tell("这里还没有可观看的剧集", null) else { if (episodes.season == before) episodes.open(client, first.itemId, episode, null); episodes.ready() }
        } else episodes.ready()
        if (container) { chooseNext(client, asked?.await()); episodes.bring(next?.episode) }
    }
    private suspend fun readSeasons(client: EmbyClient, series: String): List<JSONObject> {
        val list = mutableListOf<JSONObject>()
        for (page in 0 until 10) { val answer = client.seasons(series, start = page * 100); list += answer.items; if (answer.items.size < 100) break }
        return list.map(marks::settled)
    }
    private fun showSeasons(list: List<JSONObject>) { episodes.showSeasons(Seasons.of(list, if (type == "Episode") item else null)); showFacts() }
    private fun goOn(answer: JSONObject) {
        val episode = beyond(answer); val first = episode.whole("ParentIndexNumber") == 1 && episode.whole("IndexNumber") == 1
        next = NextEpisode.Choice(episode, !first || episode.resumeTicks > 0); nextPending = false; bindMain()
    }
    /** An episode that is watched by now makes room for the next one, as far as the list here knows. */
    private fun beyond(episode: JSONObject): JSONObject = if (!episode.played) episode else episodes.items.dropWhile { it.itemId != episode.itemId }.firstOrNull { !it.played } ?: episode
    /** What the main button of a series or a season plays. [answered]: the server's word for the series. */
    private suspend fun chooseNext(client: EmbyClient, answered: JSONObject?) {
        val window = episodes.window
        if (type == "Series") {
            if (answered != null) return goOn(marks.settled(answered))
            // Nothing was watched, or everything: the first season tells.
            if (item.played) next = null else if (window?.start == 0 && episodes.season == Seasons.first(episodes.seasons)?.itemId) next = NextEpisode.pick(window.items)
        } else if (window == null || window.whole) next = NextEpisode.pick(episodes.items)
        else {
            val episode = answer { client.nextEpisode(seriesId.orEmpty()) }?.takeIf { it.text("SeasonId") == id }?.let(marks::settled)
            if (episode != null && !window.holds(episode.itemId) && beforePlaying == null && quiet?.isActive != true && !episodes.rail.hasFocus()) { episodes.open(client, id, episode, null); episodes.ready() }
            next = episode?.let(::beyond)?.let { NextEpisode.Choice(it, (it.whole("IndexNumber") ?: 2) > 1 || it.resumeTicks > 0) } ?: NextEpisode.pick(episodes.items)
        }
        nextPending = false; bindMain()
    }
    private suspend fun <T> answer(ask: suspend () -> T?): T? = try { ask() } catch (_: ServerException) { null }
    private fun readSimilar(client: EmbyClient) {
        similarJob = scope.launch {
            val works = answer { client.similar(id) }.orEmpty().filter { EmbyRules.isId(it.text("Id")) && it.itemId != id }
            similar.submit(works); similarPart.visible(works.isNotEmpty())
        }
    }
    private fun openComments() {
        if (panel != null) return
        val made = Pages.comments(host, item) ?: return
        panel = made; comments.addView(made.view, frame(MATCH, WRAP)); comments.visible(true); talk.visible(true)
    }

    /**
     * The item, its seasons and its episodes again, without a sign of it: after the player or another page was on top, and
     * after a mark. Where the server does not have this television's last report yet, once or twice more.
     */
    private fun refresh() {
        val client = model.client.value ?: return
        if (reading?.isActive == true && !complete) return
        quiet?.cancel()
        quiet = scope.launch {
            for (round in 0..2) {
                delay(if (round == 0) 0 else 1300L * round)
                val full = answer { client.item(id) }?.let(marks::settled); val series = seriesId
                if (hasEpisodes && series != null && episodes.series == series) coroutineScope {
                    val asked = if (type == "Series") async { answer { client.nextEpisode(series) } } else null
                    val seasons = answer { readSeasons(client, series) }
                    episodes.reread(client, playedHere)
                    // The server counts without a report it does not have yet: until then the counts made here are the right ones.
                    fun counts(new: JSONObject, old: JSONObject?) = old?.userData?.takeIf { marks.waiting && round < 2 }?.let(new::withUserData) ?: new
                    if (full != null) adopt(if (container) counts(full, item) else full)
                    if (seasons != null) showSeasons(seasons.map { season -> counts(season, episodes.seasons.firstOrNull { it.itemId == season.itemId }) })
                    beforePlaying?.let { playedHere += AfterPlaying.changed(it, episodes.items) }
                    if (container) { chooseNext(client, asked?.await()); if (beforePlaying != null) episodes.bring(next?.episode) } else bindMain()
                } else if (full != null) adopt(full)
                if (!marks.waiting) break
            }
            beforePlaying = null
        }
    }

    // Showing

    private fun bind() {
        val name = if (item.words("Name") == null && !complete) "" else ItemText.title(item)
        series.text = item.words("SeriesName").takeIf { type == "Season" || type == "Episode" }; series.visible(series.text.isNotEmpty())
        title.text = name; title.textSize = if (name.length > 17) 26f else 34f
        val client = model.client.value
        val tag = item.child("ImageTags")?.words("Logo").takeIf { type != "Season" && type != "Episode" }
        logo.contentDescription = name; titleBox.minimumHeight = if (tag != null) context.dp(66) else 0; logo.visible(tag != null)
        model.images.load(logo, tag?.let { client?.imageUrl(id, "Logo", it, maxWidth = 600) }, context.dp(300))
        // A list may not know the backdrop yet: what is there stays until the record is.
        client?.artworkUrl(item, Artwork.Purpose.DETAIL).let { if (it != null || complete) model.images.load(backdrop, it, context.resources.displayMetrics.widthPixels * 62 / 100) }
        val text = ItemText.plain(item.text("Overview").orEmpty()); overview.text = text; overview.visible(text.isNotEmpty())
        showFacts(); bindMain(); bindMarks(); bindInfo()
        people.submit(details.people); peoplePart.visible(details.people.isNotEmpty())
        showButton(retry, problem != null); work.visible((type == "Season" || type == "Episode") && seriesId != null)
    }
    private fun showFacts() {
        val count = when (type) {
            "Series" -> Seasons.count(episodes.seasons)
            "Season" -> episodes.window?.takeIf { it.whole && episodes.season == id && it.items.isNotEmpty() }?.let { "${it.items.size} 集" }
            else -> null
        }
        facts.text = SpannableStringBuilder().apply {
            for (fact in DetailText.facts(item, details, count)) {
                if (isNotEmpty()) append("   ·   ")
                val from = length; append(fact.text)
                val color = when (fact.kind) { DetailText.Kind.PLAIN -> continue; DetailText.Kind.WATCHED -> 0xFF6BD68F.toInt(); else -> Look.accent }
                setSpan(ForegroundColorSpan(color), from, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
    }
    /** The episode the main button plays instead of the page's own: the player went on and stopped later. */
    private val follow get() = if (type == "Episode") AfterPlaying.next(id, episodes.items, playedHere) else null
    private fun bindMain() {
        val at = item.resumeTicks; val follow = follow; var again = false
        fun words(vararg parts: String?) = parts.filterNotNull().joinToString(" · ")
        fun place(ticks: Long) = ticks.takeIf { it > 0 }?.let { ItemText.clock(it / 1.0e7) }
        val text = when {
            !container && item.text("LocationType") == "Virtual" -> null
            follow != null -> { again = true; words("继续观看", DetailText.short(follow, naming = follow.whole("ParentIndexNumber") != item.whole("ParentIndexNumber")), place(follow.resumeTicks)) }
            !container && at > 0 -> { again = true; words("继续观看", place(at)) }
            !container -> words("播放", details.runtimeSeconds?.let(ItemText::duration))
            next != null -> next!!.let { words(if (it.started) "继续观看" else "开始观看", DetailText.short(it.episode, naming = type != "Season", everySeason = episodes.seasons.count { season -> (season.number("IndexNumber") ?: 0.0) > 0 } > 1) ?: ItemText.title(it.episode), place(it.episode.resumeTicks)) }
            nextPending -> "继续观看 · …"
            episodes.items.isNotEmpty() -> "重播"
            else -> null
        }
        restart.text = if (follow != null) "从头播放本集" else "从头播放"
        if (text != null) main.text = text
        showButton(main, text != null); showButton(restart, again)
        if (playWhenKnown && !nextPending) { playWhenKnown = false; if (view.isShown && main.isFocused && (next != null || episodes.items.isNotEmpty())) playMain() }
    }
    /** Shows or hides a button; one that goes hands the focus on. */
    private fun showButton(button: View, on: Boolean) {
        if (!on && button.isFocused) (listOf(main, favorite).firstOrNull { it !== button && it.visibility == View.VISIBLE } ?: favorite).requestFocus()
        button.visible(on)
    }
    private fun bindMarks() {
        favorite.text = if (item.favorite) "已收藏" else "收藏"; favorite.isSelected = item.favorite
        played.text = if (!item.played) "标为已看" else if (container) "已全部看完" else "已看完"; played.isSelected = item.played
        favorite.alpha = if (id in changing) .5f else 1f; played.alpha = favorite.alpha; showHint()
    }
    private fun showHint() {
        val text = problem?.let { "没能载入完整资料：$it" } ?: when {
            favorite.isFocused && item.favorite -> "按下取消收藏"
            played.isFocused && item.played -> "按下标为未看"
            else -> null
        }
        hint.say(text.orEmpty()); hint.setTextColor(if (problem != null) Look.WARN else Look.MUTED)
    }
    private val versionShown get() = details.versions.firstOrNull { it.id == versionId } ?: details.versions.firstOrNull()
    private fun workInfoText() = lines(DetailText.rows(item, details))
    private fun mediaInfoText() = lines(versionShown?.rows.orEmpty())
    private fun bindInfo() {
        val several = details.versions.size > 1
        version.visible(several); if (several) version.text = "版本 · " + versionShown!!.name.let { if (it.length > 16) it.take(15) + "…" else it }
        workInfo.text = workInfoText(); mediaInfo.text = mediaInfoText()
        workInfo.visible(workInfo.text.isNotEmpty()); mediaInfo.visible(mediaInfo.text.isNotEmpty()); infoPart.visible(workInfo.text.isNotEmpty() || mediaInfo.text.isNotEmpty())
    }

    // Acting

    private fun play(what: JSONObject, resume: Boolean) {
        beforePlaying = episodes.items; playedHere.clear()
        Pages.play(host, PlayRequest(what, resume, versionId.takeIf { what.itemId == id }))
    }
    private fun playMain() {
        val follow = follow
        when {
            follow != null -> play(follow, resume = true)
            !container -> play(item, resume = true)
            next != null -> play(next!!.episode, resume = true)
            nextPending -> { playWhenKnown = true; host.notice("正在读取看到哪一集，读到后自动播放") }
            else -> replay()
        }
    }
    private var replaying = false
    /** From the first episode on; of a series that is the first season's, wherever the rail is. */
    private fun replay() {
        val client = model.client.value ?: return
        val season = if (type == "Season") item else Seasons.first(episodes.seasons) ?: return
        if (replaying) return
        replaying = true; val sign = scope.launch { kotlinx.coroutines.delay(400); host.notice("正在打开第一集…") }
        scope.launch {
            val first = try {
                episodes.window?.takeIf { episodes.season == season.itemId && it.start == 0 }?.items?.firstOrNull()
                    ?: EpisodeWindow.of(0, client.episodes(seriesId ?: return@launch, season.itemId, limit = 5)).items.firstOrNull()
            } catch (error: ServerException) { host.notice(error.message.orEmpty()); null } finally { sign.cancel(); replaying = false }
            if (first != null && view.isShown) play(first, resume = false)
        }
    }
    private fun chooseVersion() = host.choose("版本", details.versions.map { Option(it.name, it.note.ifEmpty { null }) }, details.versions.indexOf(versionShown)) { versionId = details.versions.getOrNull(it)?.id; bindInfo() }
    /** Back to the series when it lies under this page, else its page on top. */
    private fun openWork() {
        val series = seriesId ?: return
        if (from == series) host.close() else host.open(DetailScreen(host, JSONObject().put("Id", series).put("Type", "Series").put("Name", item.text("SeriesName")), id))
    }

    /** Watched or not. A season or a work changes every episode in it and asks first. */
    private fun askPlayed(what: JSONObject) {
        if (!ItemText.isContainer(what)) return mark(what, played = !what.played)
        val question = DetailText.playedQuestion(what.itemType == "Season", what.played)
        host.confirm(question.title, question.text, question.yes) { mark(what, played = !what.played) }
    }
    private fun mark(what: JSONObject = item, played: Boolean? = null, favorite: Boolean? = null) {
        val client = model.client.value ?: return
        if (!changing.add(what.itemId)) return
        bindMarks()
        // Not in the page's own scope: a mark that was asked for is made and told even when the viewer goes back at once.
        model.scope.launch {
            try {
                val folder = ItemText.isContainer(what)
                val reply = if (played != null) client.setPlayed(what.itemId, played) else client.setFavorite(what.itemId, favorite == true)
                val now = if (what.itemId == id) item else episodes.find(what.itemId) ?: what
                if (played != null && folder) tellInside(what, played)
                model.userDataChanged(now, if (played != null) Marks.played(now.userData, reply, played, folder) else Marks.favorite(now.userData, favorite == true))
                yield(); if (played != null) refresh()
            } catch (error: ServerException) { host.notice((if (played == null) "没能更改收藏：" else "没能更改观看记录：") + error.message) }
            finally { changing.remove(what.itemId); bindMarks() }
        }
    }
    /** Every episode that is known here got the mark of its season or series; they go first, so that the counts above add up. */
    private suspend fun tellInside(what: JSONObject, played: Boolean) {
        val inside = episodes.items.filter { what.itemType == "Series" || episodes.season == what.itemId } + if (what.itemType == "Series") episodes.seasons else emptyList()
        inside.filter { it.played != played || it.resumeTicks > 0 }.forEachIndexed { index, item ->
            model.userDataChanged(item, Marks.played(item.userData, null, played, ItemText.isContainer(item)))
            if (index % 32 == 31) yield() // The stream of changes holds 64.
        }
    }
    /** A mark made here, by the player or on another page. */
    private fun changed(change: UserDataChange) {
        marks.put(change.itemId, change.userData)
        if (beforePlaying != null) playedHere += change.itemId
        var difference = 0
        episodes.find(change.itemId)?.let { difference = Marks.difference(it, change.userData); episodes.update(it.withUserData(change.userData)) }
        for (season in episodes.seasons) {
            if (season.itemId == change.itemId) { difference = Marks.difference(season, change.userData); episodes.updateSeason(season.withUserData(change.userData)) }
            else if (season.itemId in change.parents && difference != 0) episodes.updateSeason(Marks.counted(season, difference))
        }
        if (change.itemId == id) item = item.withUserData(change.userData) else if (container && id in change.parents) item = Marks.counted(item, difference)
        similar.items.firstOrNull { it.itemId == change.itemId }?.let { similar.update(it.withUserData(change.userData)) }
        next?.let { if (it.episode.itemId == change.itemId) next = it.copy(episode = beyond(it.episode.withUserData(change.userData))) }
        if (type == "Season" && episodes.window?.whole == true) next = NextEpisode.pick(episodes.items)
        showFacts(); bindMain(); bindMarks()
    }

    // The rail

    override fun openEpisode(episode: JSONObject) {
        if (type != "Episode") { host.open(DetailScreen(host, episode, id)); return }
        if (episode.itemId == id) return
        show(episode); page.first()?.requestFocus()
    }
    override fun episodeMenu(episode: JSONObject) {
        val begun = episode.resumeTicks > 0
        val entries = listOfNotNull(Option(if (begun) "继续观看" else "播放", if (begun) DetailText.progress(episode) else null) to { play(episode, resume = true) }, if (begun) Option("从头播放") to { play(episode, resume = false) } else null,
            Option(if (episode.played) "标为未看" else "标为已看") to { askPlayed(episode) })
        host.choose(listOfNotNull(DetailText.position(episode), ItemText.title(episode)).joinToString("　"), entries.map { it.first }) { entries[it].second() }
    }
    override fun pickSeason(season: JSONObject) {
        // A season's page becomes the other season's; elsewhere only the episodes change.
        if (type == "Season") show(season) else episodes.open(model.client.value ?: return, season.itemId, item.takeIf { type == "Episode" && Seasons.idOf(it) == season.itemId } ?: next?.episode?.takeIf { it.text("SeasonId") == season.itemId }, id.takeIf { type == "Episode" })
    }
    override fun seasonMenu(season: JSONObject) {
        val entries = listOfNotNull(Option(if (season.played) "全部标为未看" else "全部标为已看") to { askPlayed(season) }, if (season.itemId != id) Option("打开这一季的页面") to { host.open(DetailScreen(host, season, if (type == "Series") id else null)) } else null)
        host.choose(ItemText.title(season), entries.map { it.first }) { entries[it].second() }
    }
    override fun episodesChanged() { showFacts(); if (type == "Episode") bindMain(); arrived() }
    override fun say(text: String) = host.notice(text)

    // A long text in full

    private fun read(title: String, text: CharSequence) {
        readerReturn = page.findFocus()
        reader = ReadingView(context, title, text).also { root.addView(it, frame()) }
        page.descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS; reader!!.requestFocus()
    }
    override fun back(): Boolean {
        val open = reader ?: return false
        reader = null; page.descendantFocusability = ViewGroup.FOCUS_AFTER_DESCENDANTS; root.removeView(open)
        if (readerReturn?.requestFocus() != true) page.requestFocus()
        readerReturn = null; return true
    }

    override fun key(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE && event.keyCode != KeyEvent.KEYCODE_MEDIA_PLAY || reader != null || comments.hasFocus()) return false
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            val episode = if (episodes.rail.hasFocus()) episodes.items.getOrNull(episodes.rail.selectedPosition) else null
            if (episode != null) play(episode, resume = true) else if (main.visibility == View.VISIBLE) playMain()
        }
        return true
    }
    override fun shown(first: Boolean) { if (!first) refresh(); repeats.watch(true) }
    override fun hidden() = repeats.watch(false)
    override fun background(on: Boolean) { if (!on && complete) refresh(); repeats.watch(!on) }
    override fun closed() { panel?.close(); model.images.clear(backdrop); model.images.clear(logo) }
}
