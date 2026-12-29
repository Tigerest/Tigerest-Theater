package top.tigerest.tv.core.anime

import org.json.JSONObject
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.EmbyRules
import top.tigerest.tv.core.ServerException
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/** The request the anime index reads a library with: one page of the user's items ([EmbyClient.bulk]). */
internal fun interface AnimeLibraryApi { suspend fun page(query: Map<String, String>): EmbyClient.BulkPage }

/** The item types the index counts. */
internal enum class AnimeItemType(val id: String) {
    SERIES("Series"), SEASON("Season"), EPISODE("Episode"), MOVIE("Movie");
    companion object { /** The types a library of a kind is made of, in the order the index reads and counts them. */ fun of(kind: AnimeLibraryKind) = if (kind == AnimeLibraryKind.SERIES) listOf(SERIES, SEASON, EPISODE) else listOf(MOVIE) }
}

/**
 * The Emby requests the anime index is built from, the same as the shared script's (native/animeIndex.js, `LISTS` and
 * `STATE`), and only read. A page here is 2,500 items where the other clients ask for 5,000: read, an episode is a tree of
 * some 3 KB, and a television with 1 GB has room for a few megabytes of them at a time. Items are therefore handed on one
 * by one, page after page, and nobody ever holds the whole list.
 */
internal class AnimeLibraryReader(private val api: AnimeLibraryApi) {
    /**
     * Every item of one type under a library; [query] narrows the list (MinPremiereDate, MinDateLastSaved, IsPlayed) or
     * replaces what is asked of each item ([STATE]). Answers the server's clock when the reading began.
     */
    suspend fun items(library: String, type: AnimeItemType, query: Map<String, String> = emptyMap(), each: (JSONObject) -> Unit): Long? {
        val request = HashMap(mapOf("ParentId" to EmbyRules.id(library), "Recursive" to "true", "EnableTotalRecordCount" to "false", "SortBy" to "SortName", "SortOrder" to "Ascending", "IncludeItemTypes" to type.id, "Limit" to "$PAGE") + LISTS.getValue(type) + query)
        var date: Long? = null
        for (index in 0 until PAGES) {
            request["StartIndex"] = "${index * PAGE}"
            val page = api.page(request)
            if (index == 0) date = page.date
            page.items.forEach(each)
            if (page.items.size < PAGE) return date
        }
        throw ServerException("媒体库太大，读不完")
    }

    /** How many items of these types the library holds, by the server's own count. */
    suspend fun total(library: String, types: List<AnimeItemType>, query: Map<String, String> = emptyMap()): Int =
        api.page(mapOf("ParentId" to EmbyRules.id(library), "Recursive" to "true", "IncludeItemTypes" to types.joinToString(",") { it.id }, "EnableImages" to "false", "EnableUserData" to "false") + query +
            mapOf("EnableTotalRecordCount" to "true", "Limit" to "0")).total ?: throw ServerException("服务器返回了无法读取的数据")

    /**
     * The TMDB ids of the Series items with these ids, wherever they are: the items a library's list leaves out when one show
     * is spread over several folders. An id that was asked about and has no TMDB id answers with an empty text, so it is not
     * asked about again: its name decides. Ids that cannot be sent are left out.
     */
    suspend fun strayTmdb(ids: List<String>): Map<String, String> {
        val found = HashMap<String, String>()
        for (batch in ids.filter(EmbyRules::isId).distinct().chunked(IDS)) {
            for (id in batch) found[id] = ""
            // Only what was asked for: a server that ignored Ids would answer with its whole list.
            for (item in api.page(mapOf("Ids" to batch.joinToString(","), "Fields" to "ProviderIds", "EnableImages" to "false", "EnableUserData" to "false")).items) { val id = AnimeRows.id(item); if (id in batch) found[id] = AnimeRows.tmdb(item) }
        }
        return found
    }

    companion object {
        /** Items asked for in one request, and ids named in one for the Series items a library's list leaves out. */
        const val PAGE = 2500; const val IDS = 40
        // A list longer than this many pages is not a library the index can hold.
        private const val PAGES = 400
        /**
         * What is asked of each type. Emby 4.10 gives the time of the last play only when it is asked for by name, and a film's
         * genres, studios and people only as fields.
         */
        private val LISTS = mapOf(
            AnimeItemType.SERIES to mapOf("EnableUserData" to "true", "ImageTypeLimit" to "1", "EnableImageTypes" to "Primary,Backdrop", "Fields" to "OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated"),
            AnimeItemType.SEASON to mapOf("EnableUserData" to "false", "ImageTypeLimit" to "1", "EnableImageTypes" to "Primary", "Fields" to "PremiereDate"),
            AnimeItemType.EPISODE to mapOf("EnableUserData" to "true", "EnableImages" to "false", "Fields" to "PremiereDate,DateCreated,UserDataLastPlayedDate"),
            AnimeItemType.MOVIE to mapOf("EnableUserData" to "true", "ImageTypeLimit" to "1", "EnableImageTypes" to "Primary,Backdrop", "Fields" to "OriginalTitle,SortName,ProductionYear,PremiereDate,CommunityRating,ProviderIds,DateCreated,Genres,Studios,People,UserDataLastPlayedDate"),
        )
        /** Only what this user has watched or marked: no images, and of the fields the one without which the time of watching is left out. */
        val STATE = mapOf("EnableUserData" to "true", "EnableImages" to "false", "Fields" to "UserDataLastPlayedDate")
        private val stamps = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)
        /** A time as the script writes it into a query. */
        fun stamp(ms: Double): String = stamps.format(Instant.ofEpochMilli(ms.toLong()))
    }
}
