package top.tigerest.tv.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneOffset
import kotlin.coroutines.coroutineContext

enum class HomeOrder(val id: String, val title: String) {
    RESUME("resume", "继续观看"), RECENT("recent", "最近入库"), RELEASE("release", "发行时间"), RATING("rating", "评分");
    companion object { fun of(id: String?) = entries.firstOrNull { it.id == id } ?: RESUME }
}
/** The home's last entry gathers works from every library: the ones watched in part, or the favorites. */
enum class HomeSummary(val id: String, val title: String) {
    CONTINUE("continue", "继续观看"), FAVORITES("favorites", "收藏");
    val library: JSONObject get() = JSONObject().put("Id", "tigerest-$id").put("Name", title).put("kind", id)
    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: CONTINUE
        /** Which summary entry this is; null for a library. */
        fun kind(library: JSONObject) = entries.firstOrNull { it.id == library.text("kind") }
    }
}

data class WatchState(val unwatched: Boolean? = null, val played: Int? = null, val total: Int? = null)

/** A card of the home page: always a work; its episodes say what happened to it. */
data class HomeCard(
    val item: JSONObject, val addedAt: String = item.text("DateCreated").orEmpty(), val latestEpisode: JSONObject? = null, val resumeItem: JSONObject? = null,
    val newEpisode: JSONObject? = null, val lastPlayed: Long = 0, val watchState: WatchState = WatchState(item.userData?.flag("Played")?.not()),
    internal val needsHydration: Boolean = false, internal val hasHistory: Boolean = false,
) { val id get() = item.itemId }

/** The home page's rules, a port of native/homeData.js by way of AppleCore/Emby/EmbyHomeData.swift. */
class HomeData(private val api: HomeApi) {
    private class Scan(val cards: List<HomeCard>, val complete: Boolean, val oldest: Long)
    private class Record(val card: HomeCard, val item: JSONObject, val at: Long)
    private class History(val records: List<Record>, val cutoff: Long)

    suspend fun load(library: JSONObject, order: HomeOrder = HomeOrder.RESUME): List<HomeCard> = coroutineScope {
        // What was watched in part is found the same way whatever the order.
        val kind = HomeSummary.kind(library); val continuing = kind == HomeSummary.CONTINUE
        if (order != HomeOrder.RESUME && !continuing) return@coroutineScope ordered(library, order)
        val favorites = if (kind == HomeSummary.FAVORITES) collect(library, HomeOrder.RECENT, Int.MAX_VALUE) else null
        val allowed = favorites?.cards?.mapTo(HashSet()) { it.id }
        val resumedAnswer = async { history(library, true, allowed) }
        val playedAnswer = async { history(library, false, allowed, if (continuing) ::unfinished else null) }
        val recent = favorites ?: collect(library, HomeOrder.RECENT, ROW)
        val resumed = resumedAnswer.await(); val played = playedAnswer.await()
        val scanned = recent.cards.associateBy { it.id }
        val cards = LinkedHashMap<String, HomeCard>()
        fun watched(record: Record) = cards[record.card.id] ?: (scanned[record.card.id] ?: record.card).copy(lastPlayed = record.at, hasHistory = true)
        for (record in resumed.records) watched(record).copy(resumeItem = record.item).let { cards[it.id] = it }
        for (record in played.records) watched(record).let { if (record.at > it.lastPlayed) it.copy(lastPlayed = record.at, resumeItem = null) else it }.let { cards[it.id] = it }
        for ((id, card) in cards.entries.toList()) cards[id] = arrived(card, card.latestEpisode)
        val cutoff = maxOf(resumed.cutoff, played.cutoff)
        val latestUnknown = if (recent.complete) emptyList() else cards.values.filter { it.item.itemType == "Series" && it.latestEpisode == null && it.lastPlayed < recent.oldest }.sortedByDescending { it.lastPlayed }.take(8)
        val historyUnknown = if (cutoff == 0L) emptyList() else recent.cards.filter { cards[it.id] == null && it.latestEpisode != null && !it.latestEpisode.played && stamp(it.latestEpisode.text("DateCreated")) > cutoff }.take(8)
        for (batch in (latestUnknown.map { it to false } + historyUnknown.map { it to true }).chunked(4)) {
            val answers = batch.map { (card, wasPlayed) -> async {
                val query = episodeQuery(card.id, 1) + mapOf("Fields" to "DateCreated,UserDataLastPlayedDate", "EnableUserData" to "true", "EnableImages" to "false",
                    "SortBy" to if (wasPlayed) "DatePlayed,SortName" else "DateCreated,SortName", "SortOrder" to "Descending") + if (wasPlayed) mapOf("IsPlayed" to "true") else emptyMap()
                Triple(card, wasPlayed, quietly { api.items(query).items.firstOrNull() })
            } }.awaitAll()
            for ((known, wasPlayed, episode) in answers) {
                if (episode == null) continue
                if (wasPlayed) {
                    if (!episode.played) continue
                    arrived(watched(Record(known, episode, stamp(episode.userData?.text("LastPlayedDate")))), known.latestEpisode).let { cards[it.id] = it }
                } else cards[known.id]?.let { cards[it.id] = arrived(it.copy(latestEpisode = episode, addedAt = episode.text("DateCreated") ?: it.addedAt), episode) }
            }
        }
        var visible = hydrate(cards.values.sortedByDescending(::activity).map { card -> card.newEpisode?.let { card.copy(latestEpisode = it, addedAt = it.text("DateCreated") ?: card.addedAt) } ?: card })
        if (continuing) {
            // Nothing fills this row up: a work never played is not being continued.
            var partly = uniqueWorks(visible).filter(::unfinished).sortedByDescending(::activity)
            rank(order)?.let { score -> partly = partly.sortedByDescending(score) }
            return@coroutineScope withWatchState(partly.take(ROW))
        }
        visible = visible + recent.cards.filter { cards[it.id] == null }
        val combined = uniqueWorks(visible)
        withWatchState((combined.filter { it.hasHistory }.sortedByDescending(::activity) + combined.filter { !it.hasHistory }.sortedByDescending { stamp(it.addedAt) }).take(ROW))
    }

    suspend fun ordered(library: JSONObject, order: HomeOrder = HomeOrder.RECENT, limit: Int = ROW): List<HomeCard> =
        withWatchState(uniqueWorks(collect(library, order, limit).cards).take(maxOf(0, limit)))

    /** How many episodes of each series were watched. Asked for after the cards are on screen. */
    suspend fun watchProgress(cards: List<HomeCard>): List<HomeCard> = coroutineScope {
        val result = cards.toMutableList()
        for (batch in cards.indices.filter { cards[it].item.itemType == "Series" && cards[it].watchState.total == null }.chunked(3)) {
            batch.map { index -> async {
                index to quietly {
                    val query = episodeQuery(cards[index].id, 0) + ("EnableTotalRecordCount" to "true")
                    val total = api.items(query).total; val played = api.items(query + ("IsPlayed" to "true")).total
                    if (total == null || played == null || played > total) null else WatchState(if (total > 0) played < total else null, played, total)
                }
            } }.awaitAll().forEach { (index, state) -> if (state != null) result[index] = result[index].copy(watchState = state) }
        }
        result
    }

    /** [counts]: which works go toward the row before reading stops. */
    private suspend fun history(library: JSONObject, resume: Boolean, allowed: Set<String>?, counts: ((HomeCard) -> Boolean)? = null): History {
        val query = IMAGES + mapOf("Recursive" to "true", "SortBy" to "DatePlayed,SortName", "SortOrder" to "Descending", "Limit" to "100", "Fields" to FIELDS, "IncludeItemTypes" to playable(library)) +
            (if (everywhere(library)) emptyMap() else mapOf("ParentId" to library.itemId)) + if (resume) emptyMap() else mapOf("IsPlayed" to "true")
        val records = LinkedHashMap<String, Record>(); val pages = HashSet<String>(); var complete = false; var oldest = 0L
        try {
            for (page in 0 until 10) {
                val answer = (query + ("StartIndex" to "${page * 100}")).let { if (resume) api.resumableItems(it) else api.items(it) }
                coroutineContext.ensureActive()
                if (!pages.add(answer.items.joinToString(",") { it.itemId })) { complete = true; break }
                for (item in answer.items) {
                    val at = stamp(item.userData?.text("LastPlayedDate"))
                    if (at > 0 && (oldest == 0L || at < oldest)) oldest = at
                    if (!resume && (!item.played || at == 0L)) continue
                    val card = workCard(item).let { it.copy(latestEpisode = null, addedAt = it.item.text("DateCreated").orEmpty()) }
                    if (card.id.isEmpty() || allowed != null && card.id !in allowed) continue
                    val known = records[card.id]
                    if (known == null || at > known.at) records[card.id] = Record(card, item, at)
                }
                if (answer.items.size < 100 || answer.total?.let { (page + 1) * 100 >= it } == true) { complete = true; break }
                if (records.size >= ROW) {
                    val hydrated = hydrate(records.values.map { it.card })
                    for (card in hydrated) records[card.id]?.let { records[card.id] = Record(card, it.item, it.at) }
                    if (uniqueWorks(hydrated).count { counts?.invoke(it) ?: true } >= ROW) break
                }
            }
        } catch (error: CancellationException) { throw error } catch (_: Exception) { complete = true }
        return History(records.values.toList(), if (complete) 0 else oldest)
    }

    private suspend fun collect(library: JSONObject, order: HomeOrder, limit: Int): Scan = coroutineScope {
        val favorites = HomeSummary.kind(library) == HomeSummary.FAVORITES
        val sort = when (order) { HomeOrder.RELEASE -> "PremiereDate"; HomeOrder.RATING -> "CommunityRating"; else -> "DateCreated" }
        val works = "Series,Movie,Video,MusicVideo,MusicAlbum,Book,AudioBook,PhotoAlbum,Game"
        val types = when {
            order != HomeOrder.RECENT && !everywhere(library) -> if (library.text("CollectionType") == "tvshows") "Series" else TYPES[library.text("CollectionType")] ?: works
            favorites -> "Series,Movie,Episode,Video,MusicVideo,MusicAlbum,Book,AudioBook,PhotoAlbum,Game"
            else -> playable(library)
        }
        val query = IMAGES + mapOf("Recursive" to "true", "SortBy" to "$sort,SortName", "SortOrder" to "Descending", "Limit" to "100", "Fields" to FIELDS, "IncludeItemTypes" to types) +
            if (favorites) mapOf("IsFavorite" to "true") else if (everywhere(library)) emptyMap() else mapOf("ParentId" to library.itemId)
        val cards = LinkedHashMap<String, HomeCard>(); val pages = HashSet<String>(); var complete = favorites; var oldest = 0L; var page = 0
        while (true) {
            val answer = api.items(query + ("StartIndex" to "${page * 100}"))
            coroutineContext.ensureActive()
            if (!pages.add(answer.items.joinToString(",") { it.itemId })) { complete = true; break }
            for (item in answer.items) {
                val card = workCard(item); val added = stamp(item.text("DateCreated"))
                if (added > 0 && (oldest == 0L || added < oldest)) oldest = added
                if (card.id.isEmpty()) continue
                val known = cards[card.id]
                if (known == null || added > stamp(known.addedAt)) cards[card.id] = card
            }
            if (answer.items.size < 100 || answer.total?.let { (page + 1) * 100 >= it } == true) { complete = true; break }
            if (!favorites && cards.size >= limit) {
                val hydrated = hydrate(cards.values.toList())
                for (card in hydrated) cards[card.id] = card
                if (uniqueWorks(hydrated).size >= limit) break
            }
            page++
        }
        val result = hydrate(cards.values.toList()).toMutableList()
        if (favorites && order == HomeOrder.RECENT) for (batch in result.indices.filter { result[it].item.itemType == "Series" }.chunked(4)) {
            batch.map { index -> async {
                index to quietly { api.items(mapOf("ParentId" to result[index].id, "Recursive" to "true", "IncludeItemTypes" to "Episode", "SortBy" to "DateCreated", "SortOrder" to "Descending", "Limit" to "1", "Fields" to FIELDS, "EnableUserData" to "true")).items.firstOrNull() }
            } }.awaitAll().forEach { (index, latest) -> if (latest != null) result[index] = result[index].copy(addedAt = latest.text("DateCreated") ?: result[index].addedAt, latestEpisode = latest) }
        }
        Scan(result.sortedByDescending(rank(order) ?: { stamp(it.addedAt).toDouble() }), complete, oldest)
    }

    private suspend fun hydrate(cards: List<HomeCard>): List<HomeCard> {
        val result = cards.toMutableList()
        for (batch in cards.indices.filter { cards[it].needsHydration }.chunked(100)) quietly {
            val answer = api.items(IMAGES + mapOf("Ids" to batch.joinToString(",") { cards[it].id }, "GroupByPresentationUniqueKey" to "false", "Fields" to FIELDS, "Limit" to "100")).items.associateBy { it.itemId }
            for (index in batch) answer[cards[index].id]?.let { result[index] = result[index].copy(item = it, needsHydration = false) }
        }
        return result
    }

    companion object {
        const val ROW = 24
        private const val FIELDS = "DateCreated,Overview,Genres,PrimaryImageAspectRatio,PremiereDate,CommunityRating,PresentationUniqueKey,UserDataLastPlayedDate,ProductionYear"
        private val IMAGES = mapOf("EnableUserData" to "true", "EnableImageTypes" to "Primary,Backdrop,Thumb", "ImageTypeLimit" to "1")
        private val TYPES = mapOf("music" to "MusicAlbum", "books" to "Book,AudioBook", "audiobooks" to "MusicAlbum,AudioBook", "musicvideos" to "MusicVideo", "games" to "Game", "playlists" to "Playlist", "photos" to "Photo,PhotoAlbum")
        private fun everywhere(library: JSONObject) = HomeSummary.kind(library) != null
        private fun playable(library: JSONObject) = if (HomeSummary.kind(library) == HomeSummary.CONTINUE) "Episode,Movie,Video"
            else TYPES[library.text("CollectionType")] ?: "Episode,Movie,Video,MusicVideo,MusicAlbum,Book,AudioBook,PhotoAlbum,Game"
        /** Watched in part: a film stopped midway, a series with episodes still unwatched. A series whose own state could not be read is kept. */
        private fun unfinished(card: HomeCard) = if (card.item.itemType == "Series") !card.item.played || card.newEpisode != null || card.resumeItem != null else card.resumeItem != null
        private fun activity(card: HomeCard) = maxOf(card.lastPlayed, stamp(card.newEpisode?.text("DateCreated")))
        private fun rank(order: HomeOrder): ((HomeCard) -> Double)? = when (order) {
            HomeOrder.RESUME -> null
            HomeOrder.RECENT -> { card -> stamp(card.addedAt).toDouble() }
            HomeOrder.RELEASE -> { card -> stamp(card.item.text("PremiereDate") ?: card.item.whole("ProductionYear")?.let { "%04d-01-01".format(it.coerceIn(0, 9999)) }).toDouble() }
            HomeOrder.RATING -> { card -> card.item.number("CommunityRating") ?: 0.0 }
        }
        private fun workCard(item: JSONObject): HomeCard {
            val series = item.text("SeriesId")
            if (item.itemType != "Episode" || series.isNullOrEmpty()) return HomeCard(item)
            val work = JSONObject().put("Id", series).put("Type", "Series").put("Name", item.text("SeriesName") ?: item.text("Name")).put("ParentBackdropItemId", item.text("ParentBackdropItemId")).put("ParentBackdropImageTags", item.list("ParentBackdropImageTags") ?: JSONArray())
            item.words("SeriesPrimaryImageTag")?.let { work.put("ImageTags", JSONObject().put("Primary", it)) }
            return HomeCard(work, item.text("DateCreated").orEmpty(), latestEpisode = item, needsHydration = true)
        }
        /** An episode newer than what was watched last. */
        private fun arrived(card: HomeCard, episode: JSONObject?) = if (episode != null && !episode.played && stamp(episode.text("DateCreated")) > card.lastPlayed) card.copy(newEpisode = episode) else card
        /** One card for the copies of a work in several libraries. */
        private fun uniqueWorks(cards: List<HomeCard>): List<HomeCard> {
            val result = LinkedHashMap<String, HomeCard>()
            for (card in cards) {
                val key = card.item.itemType + "|" + (card.item.words("PresentationUniqueKey")?.let { "p$it" } ?: "i${card.id}")
                val prior = result[key]
                if (prior == null) { result[key] = card; continue }
                val later = card.lastPlayed > prior.lastPlayed
                result[key] = prior.copy(lastPlayed = maxOf(card.lastPlayed, prior.lastPlayed), resumeItem = if (later) card.resumeItem else prior.resumeItem, hasHistory = prior.hasHistory || card.hasHistory,
                    addedAt = if (stamp(card.addedAt) > stamp(prior.addedAt)) card.addedAt else prior.addedAt,
                    latestEpisode = if (stamp(card.latestEpisode?.text("DateCreated")) > stamp(prior.latestEpisode?.text("DateCreated"))) card.latestEpisode else prior.latestEpisode)
            }
            return result.values.map { if (it.hasHistory) arrived(it.copy(newEpisode = null), it.latestEpisode) else it }
        }
        private fun episodeQuery(parent: String, limit: Int) = mapOf("ParentId" to parent, "Recursive" to "true", "IncludeItemTypes" to "Episode", "IsMissing" to "false", "IsVirtualUnaired" to "false", "IsPlaceHolder" to "false", "ExcludeLocationTypes" to "Virtual", "Limit" to "$limit")
        private fun withWatchState(cards: List<HomeCard>) = cards.map { it.copy(watchState = it.watchState.copy(unwatched = it.item.userData?.flag("Played")?.not())) }
        private suspend fun <T> quietly(work: suspend () -> T): T? = try { work() } catch (error: CancellationException) { throw error } catch (_: Exception) { null }

        /** The libraries of the home's left edge, with the summary entry at the end. */
        fun libraries(items: List<JSONObject>, serverId: String?, summary: HomeSummary): List<JSONObject> {
            val accessible = items.filter { it.itemId.isNotEmpty() }
            return (if (serverId == "62526c3bf747439c99327ddec5fed4a8") accessible.take(3) else accessible) + summary.library
        }
        /** The name of a library's own picture in native/home-art. */
        fun libraryArt(library: JSONObject): String = when {
            everywhere(library) -> "favorites"
            isAnime(library) -> "anime"
            library.text("CollectionType") == "movies" -> "movies"
            else -> "series"
        }
        /** The names homeGallery.js picks the anime banner by; the anime wall opens for the same libraries. */
        fun isAnime(library: JSONObject) = Regex("动漫|动画|番剧|新番|[阿啊]你妹|anime|アニメ", RegexOption.IGNORE_CASE).containsMatchIn(library.itemName)
        /** A server's date in ms, 0 for none. Emby writes seven digits of a second. */
        fun stamp(text: String?): Long {
            if (text.isNullOrEmpty()) return 0
            return runCatching { Instant.parse(text).toEpochMilli() }.recoverCatching { OffsetDateTime.parse(text).toInstant().toEpochMilli() }
                .recoverCatching { LocalDate.parse(text.take(10)).atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli() }.getOrDefault(0)
        }
    }
}
