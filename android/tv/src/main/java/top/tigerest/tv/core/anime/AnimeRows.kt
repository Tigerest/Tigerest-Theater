package top.tigerest.tv.core.anime

import org.json.JSONObject
import top.tigerest.tv.core.child
import top.tigerest.tv.core.list
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.text
import top.tigerest.tv.core.texts
import kotlin.math.abs

// What the index keeps of the server's items, and how the lists of a library become one library.

/**
 * One copy of each text. Forty thousand episodes name the same few thousand series, seasons and days, and the parser makes
 * every one of them anew: kept as they come they are most of what a library costs.
 */
internal class TextPool { private val known = HashMap<String, String>(); fun of(text: String): String = known.getOrPut(text) { text } }

/** The two kinds of library the anime wall shows. */
enum class AnimeLibraryKind {
    SERIES, MOVIES;
    companion object {
        /** From a library's CollectionType; null for the kinds the wall leaves to the plain list. */
        fun of(collectionType: String?) = when (collectionType) { "tvshows" -> SERIES; "movies" -> MOVIES; else -> null }
    }
}

/** What the signed-in user has done with a series or a film. */
internal data class AnimeUserRow(val played: Boolean, /** Episodes not watched, where the server counts them. */ val unplayed: Int?, val favorite: Boolean, /** The minute it was last watched, as the server writes it. */ val last: String)

/** A series or a film. */
internal data class AnimeWorkRow(
    val id: String, val name: String, val original: String, val sortName: String, val year: Double, /** The day it first aired. */ val premiere: String,
    /** TMDB's. */ val rating: Double, val tmdb: String, /** The minute it entered the library. */ val created: String,
    /** The tags of its pictures. */ val poster: String, val backdrop: String, val user: AnimeUserRow?,
    /** A series: the day it ended. */ val end: String? = null,
    /** A film: its length, and what the server says of its making. */
    val minutes: Int? = null, val genres: List<String>? = null, val studios: List<String>? = null, val directors: List<String>? = null,
)

internal data class AnimeSeasonRow(
    val id: String, /** The Series item it sits under, and that item's name. */ val series: String, val seriesName: String,
    /** -1 without one. */ val number: Int, val premiere: String, val poster: String,
)

/** An episode as the index counts it. The library's rows and the cards made of them share these. */
internal data class AnimeEpisode(
    /** -1 without a number. */ val number: Int, /** The day. */ val aired: String = "", /** The minute it entered the library. */ val created: String = "",
    val played: Boolean = false, val lastPlayed: String = "", /** The last number of a file that holds several episodes; 0 for one. */ val end: Int = 0,
) {
    /** How many episodes the file is. */
    val span get() = if (end > number) end - number + 1 else 1
    val last get() = if (end != 0) end else number
}

internal data class AnimeEpisodeRow(
    val id: String, val series: String, val seriesName: String, /** The Season item it sits under. */ val season: String,
    /** The season number the episode itself names. */ val seasonNumber: Int, val episode: AnimeEpisode,
)

/** The lists a library is assembled from, in no particular order. */
internal class AnimeLists(
    val series: Collection<AnimeWorkRow> = emptyList(), val seasons: Collection<AnimeSeasonRow> = emptyList(), val episodes: Collection<AnimeEpisodeRow> = emptyList(), val movies: Collection<AnimeWorkRow> = emptyList(),
    /** The TMDB ids of the Series items the library's list does not show. */ val strayTmdb: Map<String, String> = emptyMap(),
    /** false while the episodes are still being read. */ val complete: Boolean = true,
)

/** From the server's items to the rows kept of them. Use one for all the items of one reading. */
internal class AnimeRows(private val pool: TextPool = TextPool()) {
    companion object {
        /** A field as JavaScript's `if` sees it. */
        private fun truthy(value: Any?): Boolean = when (value) {
            null, JSONObject.NULL -> false; is Boolean -> value; is Number -> value.toDouble().let { it != 0.0 && !it.isNaN() }; is String -> value.isNotEmpty(); else -> true
        }
        private fun whole(value: Any?): Int? = (value as? Number)?.toDouble()?.takeIf { it == Math.rint(it) && abs(it) <= Int.MAX_VALUE }?.toInt()
        /** String(value || '') */
        private fun name(value: Any?): String = when { value is String -> value; value is Number && value.toDouble() != 0.0 -> AnimeText.string(value.toDouble()); value == true -> "true"; else -> "" }
        /** String(value) */
        fun id(item: JSONObject): String = when (val value = item.opt("Id")) { is String -> value; is Number -> AnimeText.string(value.toDouble()); is Boolean -> value.toString(); else -> "undefined" }
        private fun number(value: Any?): Double = when (value) { is Number -> value.toDouble(); is String -> AnimeText.number(value); true -> 1.0; else -> 0.0 }.let { if (it.isNaN()) 0.0 else it }
        /** The work's TMDB id, the bridge to the backend's anime details. */
        fun tmdb(item: JSONObject): String { val ids = item.child("ProviderIds"); return name(ids?.opt("Tmdb")?.takeIf(::truthy) ?: ids?.opt("tmdb")) }
    }
    private fun kept(text: String) = pool.of(text)
    private fun day(item: JSONObject, field: String) = kept(AnimeDays.day(item.text(field)))
    private fun minute(item: JSONObject?, field: String) = kept(AnimeDays.minute(item?.text(field)))
    private fun primary(item: JSONObject) = name(item.child("ImageTags")?.opt("Primary"))

    /** What an item's UserData says of the user and a series or film. */
    fun user(item: JSONObject): AnimeUserRow? = item.child("UserData")?.let { AnimeUserRow(truthy(it.opt("Played")), whole(it.opt("UnplayedItemCount")), truthy(it.opt("IsFavorite")), minute(it, "LastPlayedDate")) }
    private fun work(item: JSONObject) = AnimeWorkRow(kept(id(item)), kept(name(item.opt("Name"))), kept(name(item.opt("OriginalTitle"))), kept(name(item.opt("SortName"))), number(item.opt("ProductionYear")),
        day(item, "PremiereDate"), number(item.opt("CommunityRating")), tmdb(item), minute(item, "DateCreated"), primary(item), name(item.list("BackdropImageTags")?.opt(0)), user(item))
    fun series(item: JSONObject) = work(item).copy(end = day(item, "EndDate"))
    fun movie(item: JSONObject): AnimeWorkRow {
        fun names(field: String, of: (JSONObject) -> Boolean = { true }) = item.objects(field).filter(of).mapNotNull { one -> name(one.opt("Name")).takeIf { it.isNotEmpty() }?.let(::kept) }
        return work(item).copy(minutes = AnimeDays.round(number(item.opt("RunTimeTicks")) / 6e8).toInt(), genres = item.texts("Genres").map(::kept), studios = names("Studios"), directors = names("People") { it.text("Type") == "Director" })
    }
    fun season(item: JSONObject) = AnimeSeasonRow(kept(id(item)), kept(name(item.opt("SeriesId"))), kept(name(item.opt("SeriesName"))), whole(item.opt("IndexNumber")) ?: -1, day(item, "PremiereDate"), primary(item))
    fun episode(item: JSONObject): AnimeEpisodeRow {
        val data = item.child("UserData")
        return AnimeEpisodeRow(id(item), kept(name(item.opt("SeriesId"))), kept(name(item.opt("SeriesName"))), kept(name(item.opt("SeasonId"))), whole(item.opt("ParentIndexNumber")) ?: -1,
            AnimeEpisode(whole(item.opt("IndexNumber")) ?: -1, day(item, "PremiereDate"), minute(item, "DateCreated"), truthy(data?.opt("Played")), minute(data, "LastPlayedDate"), whole(item.opt("IndexNumberEnd")) ?: 0))
    }
    /** [row] with what the item says of its being watched. */
    fun watched(row: AnimeEpisodeRow, item: JSONObject, played: Boolean = truthy(item.child("UserData")?.opt("Played"))): AnimeEpisodeRow {
        val last = minute(item.child("UserData"), "LastPlayedDate")
        return if (row.episode.played == played && row.episode.lastPlayed == last) row else row.copy(episode = row.episode.copy(played = played, lastPlayed = last))
    }
}

/** The library as the wall uses it. */
internal class AnimeLibrary(
    val id: String, val name: String, /** The server's collection type: 'tvshows' or 'movies'. */ val type: String, val complete: Boolean = true,
    val series: List<Series> = emptyList(), val movies: List<AnimeWorkRow> = emptyList(),
    /** The listed series each unlisted Series item was filed under. */ val hidden: Map<String, String> = emptyMap(), /** Episodes that belong to no listed series. */ val unfiled: Int = 0,
) {
    class Season(val number: Int, val id: String, val premiere: String, val poster: String, /** Those without a number first, then by number. */ val episodes: List<AnimeEpisode>)
    class Series(val row: AnimeWorkRow, val seasons: List<Season>)
    val isSeries get() = type == "tvshows"

    private class Merged(val number: Int) { var id = ""; var premiere = ""; var poster = ""; val loose = ArrayList<AnimeEpisode>(0); val numbered = ArrayList<AnimeEpisode>() }

    companion object {
        /**
         * One show can be several Series items on the server (one for each folder). The library's list shows one of them, while
         * seasons and episodes keep the id of the item they sit under. These are the ids the list does not show; their TMDB
         * ids are then asked for, to find the listed item each belongs to.
         */
        fun strays(lists: AnimeLists): List<String> {
            val listed = lists.series.mapTo(HashSet()) { it.id }; val out = sortedSetOf<String>()
            for (row in lists.seasons) if (row.series.isNotEmpty() && row.series !in listed) out += row.series
            for (row in lists.episodes) if (row.series.isNotEmpty() && row.series !in listed) out += row.series
            return out.toList()
        }

        /**
         * Every listed series with its seasons, the seasons of its other Series items filed under it (by TMDB id, then by
         * name), seasons of one number merged, and an episode that is in two folders counted once: watched if either was, in
         * the library since the earlier one. Rows are taken in the order of their ids, so the result does not depend on the
         * order the server answered in.
         *
         * While the episodes are still being read (the first time a library is opened) seasons are kept without their
         * episodes, and what is counted from episodes is left out further on.
         */
        fun of(id: String, name: String, type: String, lists: AnimeLists): AnimeLibrary {
            if (type != "tvshows") return AnimeLibrary(id, name, type, movies = lists.movies.sortedBy { it.id })
            val listed = lists.series.sortedBy { it.id }
            val byTmdb = HashMap<String, String>(); val byName = HashMap<String, String>(); val hidden = HashMap<String, String>()
            val shows = HashMap<String, HashMap<Int, Merged>>(listed.size * 2)
            for (row in listed) {
                if (row.tmdb.isNotEmpty()) byTmdb.putIfAbsent(row.tmdb, row.id)
                if (row.name.isNotEmpty()) byName.putIfAbsent(row.name, row.id)
                shows[row.id] = HashMap(4)
            }
            fun home(series: String, name: String): String {
                if (series in shows) return series
                hidden[series]?.let { return it }
                val found = byTmdb[lists.strayTmdb[series].orEmpty()] ?: byName[name].orEmpty()
                if (found.isNotEmpty()) hidden[series] = found
                return found
            }
            val seasons = LinkedHashMap<String, AnimeSeasonRow>(lists.seasons.size * 2)
            for (row in lists.seasons.sortedBy { it.id }) seasons[row.id] = row
            for (row in seasons.values) {
                val show = shows[home(row.series, row.seriesName)] ?: continue
                val season = show.getOrPut(row.number) { Merged(row.number) }
                if (season.id.isEmpty() || season.poster.isEmpty() && row.poster.isNotEmpty()) { season.id = row.id; season.poster = row.poster }
                if (row.premiere.isNotEmpty() && (season.premiere.isEmpty() || row.premiere < season.premiere)) season.premiere = row.premiere
            }
            var unfiled = 0
            for (row in lists.episodes.sortedBy { it.id }) {
                val under = seasons[row.season]
                val show = shows[(under?.let { home(it.series, it.seriesName) } ?: "").ifEmpty { home(row.series, row.seriesName) }]
                if (show == null) { unfiled++; continue }
                val season = show.getOrPut(under?.number ?: row.seasonNumber) { Merged(under?.number ?: row.seasonNumber) }
                (if (row.episode.number < 0) season.loose else season.numbered) += row.episode
            }
            val series = listed.map { row ->
                Series(row, shows.getValue(row.id).values.sortedBy { it.number }.map { Season(it.number, it.id, it.premiere, it.poster, it.loose + once(it.numbered)) }.filter { it.episodes.isNotEmpty() || !lists.complete })
            }
            return AnimeLibrary(id, name, type, lists.complete, series, hidden = hidden, unfiled = unfiled)
        }

        /** By number; the copies of one episode become one. */
        private fun once(episodes: ArrayList<AnimeEpisode>): List<AnimeEpisode> {
            episodes.sortBy { it.number }
            var kept = 0
            for (one in episodes) {
                val had = if (kept > 0) episodes[kept - 1] else null
                if (had == null || had.number != one.number) { episodes[kept++] = one; continue }
                fun earlier(a: String, b: String) = if (a.isEmpty() || b.isNotEmpty() && b < a) b else a
                episodes[kept - 1] = had.copy(played = had.played || one.played, lastPlayed = AnimeText.later(had.lastPlayed, one.lastPlayed), created = earlier(had.created, one.created),
                    aired = earlier(had.aired, one.aired), end = maxOf(had.end, one.end))
            }
            episodes.subList(kept, episodes.size).clear()
            return episodes
        }
    }
}
