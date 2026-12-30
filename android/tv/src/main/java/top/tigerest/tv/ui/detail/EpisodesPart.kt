package top.tigerest.tv.ui.detail

import android.content.Context
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.json.JSONObject
import top.tigerest.tv.AppModel
import top.tigerest.tv.core.DetailText
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.EpisodeWindow
import top.tigerest.tv.core.ItemPage
import top.tigerest.tv.core.ItemText
import top.tigerest.tv.core.LocalMarks
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.itemId
import top.tigerest.tv.core.played
import top.tigerest.tv.ui.*

/** 选集: the seasons of a series, the parts of a long season, and the episodes as one line of stills. */
internal class EpisodesPart(private val context: Context, private val model: AppModel, private val scope: CoroutineScope, private val marks: LocalMarks, private val on: Events) {
    interface Events {
        fun openEpisode(episode: JSONObject)
        fun episodeMenu(episode: JSONObject)
        fun pickSeason(season: JSONObject)
        fun seasonMenu(season: JSONObject)
        /** Another list, or other marks in it. */
        fun episodesChanged()
        fun say(text: String)
        /** 重试 was pressed here. */
        fun retrying()
        /** The episodes did not come. */
        fun episodesFailed(error: ServerException)
    }
    var seasons: List<JSONObject> = emptyList(); private set
    var window: EpisodeWindow? = null; private set
    val items: List<JSONObject> get() = window?.items.orEmpty()
    var series: String? = null; private set
    var season: String? = null; private set
    private var reading: Job? = null
    private var growing: Job? = null
    private var again: () -> Unit = {}

    private val cardWidth = context.dp(172)
    private val count = context.label(size = 12.5, color = Look.MUTED)
    private val chips = ChipAdapter({ id -> seasons.firstOrNull { it.itemId == id }?.let(on::seasonMenu) }) { id -> seasons.firstOrNull { it.itemId == id }?.takeIf { id != season || window == null }?.let(on::pickSeason) }
    private val jumps = ChipAdapter { id -> jump(id.toInt()) }
    private val adapter: EpisodeAdapter = EpisodeAdapter(model, cardWidth, ::near, on::episodeMenu, on::openEpisode)
    val seasonRow = context.rail(context.dp(36), 10, above = 14).apply { adapter = chips }
    val jumpRow = context.rail(context.dp(36), 10, above = 14).apply { adapter = jumps }
    val rail = context.rail(EpisodeCard.height(cardWidth, context), 14, above = 16).apply { this.adapter = this@EpisodesPart.adapter }
    private val wait = context.spinner()
    private val words = context.label(size = 14, color = Look.MUTED, lines = 2)
    private val retry = TvButton(context, "重试") { on.retrying(); reload() }
    /** Stands where the episodes will be, so that nothing below moves when they come. */
    val message = context.row(16) { setPadding(context.dp(Look.EDGE_X), 0, context.dp(Look.EDGE_X), 0); addView(words, linear(WRAP, WRAP)); addView(retry); visible(false) }
    val body = FrameLayout(context).apply {
        clipChildren = false; layoutParams = linear(MATCH, rail.layoutParams.height)
        addView(rail, frame(MATCH, rail.layoutParams.height)); addView(wait, frame(wait.layoutParams.width, wait.layoutParams.height, Gravity.CENTER)); addView(message, frame(MATCH, WRAP, Gravity.CENTER_VERTICAL))
    }
    val view = context.column().apply {
        clipChildren = false; clipToPadding = false
        addView(context.row(12) { setPadding(dp(Look.EDGE_X), 0, dp(Look.EDGE_X), 0); addView(context.heading("选集")); addView(count) }); addView(seasonRow); addView(jumpRow); addView(body)
    }
    private val waiting = Runnable { wait.visible(true) }
    init { seasonRow.visible(false); jumpRow.visible(false); wait.visible(false); visible() }

    private fun visible() = view.visible(series != null)
    /** Nothing of the last work stays. */
    fun begin(series: String) {
        if (series == this.series) return
        reading?.cancel(); growing?.cancel(); this.series = series; season = null; seasons = emptyList(); window = null
        adapter.submit(emptyList()); showSeasons(); showJumps(); load(); visible()
    }
    /** 重试 stays while it has the focus: something must have it. */
    fun load() { settle(); rail.visible(false); if (!message.hasFocus()) { message.visible(false); wait.postDelayed(waiting, 300) } }
    private fun settle() { wait.removeCallbacks(waiting); wait.visible(false) }
    /** What went wrong, or why there is nothing. */
    fun tell(text: String, retry: (() -> Unit)?) {
        settle(); rail.visible(false); words.text = text; this.retry.visible(retry != null); again = retry ?: {}; message.visible(true); view.visible(true)
    }
    private fun failed(error: ServerException, retry: () -> Unit) { tell(error.message.orEmpty(), retry); on.episodesFailed(error) }
    /** Nothing but a failure stands here, and 重试. */
    val failing get() = message.visibility == View.VISIBLE && retry.visibility == View.VISIBLE
    /** Other words for the failure. */
    fun retell(text: String) { if (failing) words.text = text }
    fun reload() { words.text = "正在重新载入…"; again() }
    fun focusRetry() = retry.visibility == View.VISIBLE && retry.requestFocus()

    fun showSeasons(list: List<JSONObject> = seasons) {
        seasons = list
        chips.submit(list.map { ChipAdapter.Chip(it.itemId, (if (it.played) "✓ " else "") + ItemText.title(it)) }, season); seasonRow.visible(list.size > 1); showCount()
        if (!seasonRow.hasFocus() && chips.place >= 0) seasonRow.selectedPosition = chips.place
    }

    /** The episodes of a season, from the page of [wanted] on. What is here already stays as it is. */
    fun open(client: EmbyClient, season: String, wanted: JSONObject?, current: String?) {
        adapter.current = current
        if (season == this.season && window != null && (wanted == null || window!!.holds(wanted.itemId))) { select(wanted); return }
        val series = series ?: return
        reading?.cancel(); growing?.cancel(); this.season = season; window = null; showSeasons(); load()
        reading = scope.launch {
            try { put(EpisodeWindow.around(wanted) { start -> page(client, series, season, start) }); select(wanted) }
            catch (error: ServerException) { failed(error) { open(client, season, wanted, current) } }
        }
    }
    suspend fun ready() { reading?.join() }
    private suspend fun page(client: EmbyClient, series: String, season: String, start: Int): ItemPage = client.episodes(series, season, start, EpisodeWindow.PAGE).let { ItemPage(it.items.map(marks::settled), it.total) }

    private fun put(next: EpisodeWindow) {
        window = next; settle()
        val focused = message.hasFocus()
        if (next.items.isEmpty()) { adapter.submit(emptyList()); tell("这个季暂时没有可观看的剧集。", null) }
        else {
            rail.visible(true); adapter.submit(next.items)
            // The list takes the focus of 重试 before that goes, and hands it on to its card.
            if (focused) rail.requestFocus()
            message.visible(false)
        }
        showCount(); showJumps(); on.episodesChanged()
    }
    private fun showCount() = count.say(listOfNotNull(window?.let { if (it.whole) DetailText.watchedCount(it.items) else DetailText.watchedCount(it.total, seasons.firstOrNull { one -> one.itemId == season }) }, if (seasonRow.hasFocus() || rail.hasFocus()) "长按确定键有更多操作" else null).joinToString("　·　"))
    fun focusMoved() = showCount()
    private fun select(episode: JSONObject?) { items.indexOfFirst { it.itemId == episode?.itemId }.takeIf { it >= 0 }?.let { rail.selectedPosition = it; near(it) } }

    /** The rail stands at what the main button names, unless somebody is walking along it. */
    fun bring(episode: JSONObject?) { if (!rail.hasFocus()) select(episode) }

    // A long season

    private fun near(position: Int) {
        showJumps()
        if (position < NEAR) grow(true) else if (position >= items.size - NEAR) grow(false)
    }
    private fun grow(front: Boolean) {
        val shown = window ?: return; val series = series ?: return; val season = season ?: return; val client = model.client.value ?: return
        if (growing?.isActive == true || !(if (front) shown.before else shown.after)) return
        val at = if (front) maxOf(0, shown.start - EpisodeWindow.PAGE) else shown.end
        growing = scope.launch {
            try { val page = page(client, series, season, at); window?.let { put(it.joined(at, page)) } }
            catch (error: ServerException) { on.say("没能载入更多剧集：" + error.message) }
        }
    }
    private fun showJumps() {
        val shown = window; val starts = EpisodeWindow.jumps(shown?.total)
        if (shown != null && starts.isNotEmpty()) {
            val at = shown.start + rail.selectedPosition.coerceAtLeast(0)
            jumps.submit(starts.map { ChipAdapter.Chip("$it", EpisodeWindow.jumpTitle(it, shown.total!!)) }, starts.lastOrNull { it <= at }?.toString())
            if (!jumpRow.hasFocus() && jumps.place >= 0) jumpRow.selectedPosition = jumps.place
        }
        // While another part is read the row stays: the focus is on it.
        jumpRow.visible(starts.isNotEmpty() || shown == null && jumpRow.hasFocus())
    }
    private fun jump(start: Int) {
        val series = series ?: return; val season = season ?: return; val client = model.client.value ?: return; val shown = window
        growing?.cancel(); reading?.cancel()
        jumps.submit(jumps.chips, "$start")
        if (shown != null && start in shown.start until shown.end) { (start - shown.start).coerceAtMost(items.lastIndex).let { rail.selectedPosition = it; near(it) }; return }
        load()
        reading = scope.launch {
            try { val page = page(client, series, season, start); rail.selectedPosition = 0; put(EpisodeWindow.of(start, page)) }
            catch (error: ServerException) { failed(error) { jump(start) } }
        }
    }

    // Marks and quiet readings

    fun find(id: String) = items.firstOrNull { it.itemId == id }
    fun update(episode: JSONObject) { window = window?.updated(episode)?.also { adapter.submit(it.items) }; showCount() }
    fun updateSeason(season: JSONObject) = showSeasons(seasons.map { if (it.itemId == season.itemId) season else it })
    /** Reads what is in view again, and the page after the last [played] episode; the list stays where it is. */
    suspend fun reread(client: EmbyClient, played: Set<String> = emptySet()) {
        val series = series ?: return; val season = season ?: return; val shown = window ?: return
        val places = listOf(rail.selectedPosition, items.indexOfLast { it.itemId in played }).filter { it >= 0 }.ifEmpty { listOf(0) }
        // A window begins at a page's start, but its places leave out what cannot be played: the page around each is close enough.
        for (at in places.map { shown.start + it / EpisodeWindow.PAGE * EpisodeWindow.PAGE }.distinct()) {
            val page = try { page(client, series, season, at) } catch (_: ServerException) { return }
            val now = window ?: return
            if (this.season != season || reading?.isActive == true || at < now.start || at > now.end) return
            now.joined(at, page).let { if (it.items.isNotEmpty()) put(it) }
        }
    }
    private companion object { /** Cards before an end of the list at which the next page is asked for. */ const val NEAR = 12 }
}
