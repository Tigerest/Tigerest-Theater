package top.tigerest.tv.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONObject
import top.tigerest.theater.Repeats
import top.tigerest.theater.trustingNoSilence
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException
import kotlin.coroutines.coroutineContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** What the home page's rules ask of a server; the tests answer it themselves. */
interface HomeApi {
    suspend fun items(query: Map<String, String>): ItemPage
    suspend fun resumableItems(query: Map<String, String>): ItemPage
}

/**
 * One signed-in user of an Emby or Jellyfin server. The routes, fields and refusals are those of the Apple TV client
 * (AppleCore/Emby/EmbyClient.swift), which were checked against five Jellyfin and three Emby versions.
 * Every call may be made from the main thread and throws ServerException with words for the viewer.
 */
class EmbyClient(val session: Session, private val http: OkHttpClient = shared) : HomeApi {
    private val base = session.address.trimEnd('/') + "/"
    private val jellyfin get() = session.kind == ServerKind.JELLYFIN
    /** Media addresses cannot carry headers. Jellyfin 12 reads only ApiKey; Emby reads api_key. */
    private val tokenName get() = if (jellyfin) "ApiKey" else "api_key"

    init {
        EmbyRules.id(session.userId); EmbyRules.id(session.deviceId)
        if (!EmbyRules.safeHeader(session.token)) throw ServerException("客户端请求无效")
    }

    /** Jellyfin 10.9 added routes that name the user as a query parameter; 12.x keeps the Users/{id} forms only as deprecated aliases. */
    private fun userRoute(emby: String, jellyfin: String, query: Map<String, String> = emptyMap()) =
        if (this.jellyfin) jellyfin to query + ("userId" to session.userId) else "Users/${session.userId}/$emby" to query

    suspend fun libraries(): List<JSONObject> { val (path, query) = userRoute("Views", "UserViews", mapOf("Limit" to "200")); return list(path, query, 200) }

    override suspend fun items(query: Map<String, String>): ItemPage { val (path, values) = userRoute("Items", "Items", query); return page(path, values) }
    override suspend fun resumableItems(query: Map<String, String>): ItemPage { val (path, values) = userRoute("Items/Resume", "UserItems/Resume", query); return page(path, values) }

    /** A page of any size for the lists kept on the device (search titles, the anime index); the answer may be large. */
    suspend fun bulk(query: Map<String, String>): BulkPage {
        val (path, values) = userRoute("Items", "Items", query)
        return fetch(path, values) { response ->
            val body = json(response, MAX_BULK)
            BulkPage(body.objects("Items"), body.whole("TotalRecordCount")?.takeIf { it >= 0 }, response.headers.getDate("Date")?.time)
        }
    }
    data class BulkPage(val items: List<JSONObject>, val total: Int?, /** The server's clock, from its Date header. */ val date: Long?)

    /**
     * The request for a part of a library. It opens as a catalogue of works, whatever its folders look like on the disk;
     * [folder] asks for what a folder, a box set or a playlist itself holds. [years]: those the library has, for a filter
     * that stands for several of them.
     */
    fun libraryQuery(library: JSONObject, start: Int, limit: Int, asked: LibraryQuery = LibraryQuery(), folder: Boolean = false, years: List<Int> = emptyList()): Map<String, String> {
        val query = mutableMapOf("ParentId" to EmbyRules.id(library.text("Id")), "Recursive" to "${!folder}", "StartIndex" to "${maxOf(0, start)}", "Limit" to "${limit.coerceIn(0, 100)}",
            // One direction for all the fields: works without the value, and equal ones, stand where the server puts them.
            "SortBy" to asked.sort.sortBy, "SortOrder" to if (asked.way == SortDirection.DOWN) "Descending" else "Ascending",
            "EnableTotalRecordCount" to "true", "Fields" to LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true", "EnableImageTypes" to "Primary,Backdrop,Thumb", "ImageTypeLimit" to "1")
        if (!folder) query["IncludeItemTypes"] = typesOf(library)
        query += LibraryFilters.parameters(asked.filters, years)
        asked.search.trim().take(100).takeIf { it.isNotEmpty() }?.let { query["SearchTerm"] = it }
        return query
    }
    /** What a library has to filter by: the server's own lists of genres and years, and how many works are watched, begun or marked. What cannot be read is left out, or offered without its number.
     * A [folder] of nothing but folders has none: their years lie further down, and choosing one would only empty the page. */
    suspend fun libraryOffers(library: JSONObject, folder: Boolean = false): LibraryOffers = coroutineScope {
        suspend fun <T> quietly(work: suspend () -> T): T? = try { work() } catch (error: ServerException) { null }
        fun counted(state: LibraryFilters.State?) = async { quietly { items(libraryQuery(library, 0, 0, LibraryQuery(filters = setOfNotNull(state?.id)), folder)).total } }
        if (folder && quietly { items(libraryQuery(library, 0, 0, folder = true) + ("IncludeItemTypes" to "Series,Season,Episode,Movie,Video,MusicVideo")).total } == 0) return@coroutineScope LibraryOffers.NOTHING
        fun names(route: String) = async {
            val query = mutableMapOf("UserId" to session.userId, "ParentId" to EmbyRules.id(library.text("Id")), "Recursive" to "${!folder}", "SortBy" to "SortName", "SortOrder" to "Ascending", "Limit" to "200", "EnableImages" to "false")
            if (!folder) query["IncludeItemTypes"] = typesOf(library)
            quietly { list(route, query, 200).map { it.itemName }.filter { it.isNotEmpty() }.distinct() }
        }
        val total = counted(null); val states = LibraryFilters.State.entries.associateWith(::counted); val years = names("Years"); val genres = names("Genres")
        val year = years.await(); val genre = genres.await()
        LibraryOffers(total.await(), states.mapValues { it.value.await() }, year.orEmpty().mapNotNull { it.toIntOrNull() }, genre.orEmpty(), setOfNotNull(LibraryFilters.YEAR.takeIf { year == null }, LibraryFilters.GENRE.takeIf { genre == null }))
    }

    /** The whole server's works by name: the search page. */
    suspend fun search(term: String, types: String = "Series,Movie,Video,MusicVideo", limit: Int = 60): ItemPage = items(mapOf(
        "Recursive" to "true", "IncludeItemTypes" to types, "SearchTerm" to term.trim().take(100), "Limit" to "$limit", "SortBy" to "SortName", "SortOrder" to "Ascending",
        "EnableTotalRecordCount" to "true", "Fields" to LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true"))

    suspend fun seasons(seriesId: String, start: Int = 0, limit: Int = 100): ItemPage = page("Shows/${EmbyRules.id(seriesId)}/Seasons", mapOf(
        "UserId" to session.userId, "StartIndex" to "$start", "Limit" to "$limit", "SortBy" to "IndexNumber,SortName", "SortOrder" to "Ascending",
        "EnableTotalRecordCount" to "true", "Fields" to LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true"))

    /** [adjacentTo] asks for one episode and its two neighbours, without reading a long season. */
    suspend fun episodes(seriesId: String, seasonId: String, start: Int = 0, limit: Int = 100, adjacentTo: String? = null): ItemPage {
        val query = mutableMapOf("UserId" to session.userId, "SeasonId" to EmbyRules.id(seasonId), "StartIndex" to "$start", "Limit" to "$limit",
            "SortBy" to "ParentIndexNumber,IndexNumber,SortName", "SortOrder" to "Ascending", "EnableTotalRecordCount" to "true",
            "Fields" to LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true")
        if (adjacentTo != null) { query["AdjacentTo"] = EmbyRules.id(adjacentTo); query["StartIndex"] = "0"; query["Limit"] = "3" }
        return page("Shows/${EmbyRules.id(seriesId)}/Episodes", query)
    }
    /** Works like this one. */
    suspend fun similar(itemId: String, limit: Int = 12): List<JSONObject> =
        list("Items/${EmbyRules.id(itemId)}/Similar", mapOf("UserId" to session.userId, "Limit" to "$limit", "Fields" to LIST_FIELDS), limit)

    /** The full record of one item: people, streams, chapters. */
    suspend fun item(id: String): JSONObject {
        val (path, query) = userRoute("Items/${EmbyRules.id(id)}", "Items/${EmbyRules.id(id)}")
        return request(path, query).also { if (it.text("Id") != id) throw invalid() }
    }

    /**
     * What 继续观看 on a series page plays: the episode of this series stopped most recently, else the server's next up.
     * An answer about another series, a missing (virtual) episode or one without a usable id is passed over.
     */
    suspend fun nextEpisode(seriesId: String): JSONObject? {
        val id = EmbyRules.id(seriesId)
        fun usable(item: JSONObject) = item.text("SeriesId") == id && NextEpisode.isPlayable(item)
        val (path, query) = userRoute("Items/Resume", "UserItems/Resume", mapOf("ParentId" to id, "Limit" to "5", "Recursive" to "true", "MediaTypes" to "Video",
            "IncludeItemTypes" to "Episode", "Fields" to LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true"))
        list(path, query, 5).firstOrNull(::usable)?.let { return it }
        return list("Shows/NextUp", mapOf("UserId" to session.userId, "SeriesId" to id, "Limit" to "5", "Fields" to LIST_FIELDS, "EnableUserData" to "true", "EnableImages" to "true"), 5).firstOrNull(::usable)
    }

    /** Where a series begins that has no [nextEpisode], because nothing or all of it was watched. The specials are not its beginning. */
    suspend fun firstEpisode(seriesId: String): JSONObject? {
        val seasons = seasons(seriesId).items; val season = seasons.firstOrNull { (it.whole("IndexNumber") ?: 0) > 0 } ?: seasons.firstOrNull() ?: return null
        return episodes(seriesId, season.itemId, 0, 5).items.firstOrNull(NextEpisode::isPlayable)
    }

    /** The server answers both with the item's user data as it now stands (null when it says nothing). */
    suspend fun setFavorite(itemId: String, on: Boolean) = setFlag(itemId, "FavoriteItems", "UserFavoriteItems", on)
    /** For a series or season: every episode in it. */
    suspend fun setPlayed(itemId: String, on: Boolean) = setFlag(itemId, "PlayedItems", "UserPlayedItems", on)
    private suspend fun setFlag(itemId: String, emby: String, jellyfin: String, on: Boolean): JSONObject? {
        val id = EmbyRules.id(itemId); val (path, query) = userRoute("$emby/$id", "$jellyfin/$id")
        return request(path, query, if (on) "POST" else "DELETE", empty = true).takeIf { it.length() > 0 }
    }

    /** Asks for the original file: this client starts no transcoding. [resume] false begins at the start. */
    suspend fun playback(item: JSONObject, resume: Boolean, sourceId: String? = null): Playback {
        val id = EmbyRules.id(item.text("Id"))
        var ticks = if (resume) item.resumeTicks else 0L
        if (item.runTimeTicks in 1..ticks) ticks = 0
        fun format(name: String, method: String) = JSONObject().put("Format", name).put("Method", method)
        val profile = JSONObject().put("Name", CLIENT).put("MaxStaticBitrate", 1_000_000_000).put("MaxStreamingBitrate", 200_000_000)
            .put("DirectPlayProfiles", JSONArray().put(JSONObject().put("Type", "Video")).put(JSONObject().put("Type", "Audio")))
            .put("TranscodingProfiles", JSONArray()).put("CodecProfiles", JSONArray())
            // As native/nativeshell.js: external text subtitles are handed out as files, none needs burning in.
            .put("SubtitleProfiles", JSONArray().apply {
                for (name in listOf("srt", "ass", "sub", "ssa", "smi")) { put(format(name, "Embed")); put(format(name, "External")) }
                for (name in listOf("pgssub", "dvdsub", "dvbsub", "pgs")) put(format(name, "Embed"))
            })
        val body = JSONObject().put("UserId", session.userId).put("StartTimeTicks", ticks).put("IsPlayback", true).put("AutoOpenLiveStream", false)
            .put("EnableDirectPlay", true).put("EnableDirectStream", true).put("EnableTranscoding", false).put("MaxStreamingBitrate", 200_000_000).put("DeviceProfile", profile)
        if (sourceId != null) body.put("MediaSourceId", sourceId)
        val info = request("Items/$id/PlaybackInfo", method = "POST", body = body)
        val play = info.text("PlaySessionId").orEmpty()
        val none = ServerException("服务器没有提供可直接播放的媒体源")
        if (info.text("ErrorCode") != null || play.isEmpty()) throw none
        val sources = info.objects("MediaSources").take(32).sortedByDescending { sourceId != null && it.text("Id") == sourceId }
        for (source in sources) {
            val direct = source.flag("SupportsDirectPlay") == true
            if (!direct && source.flag("SupportsDirectStream") != true || source.flag("RequiresOpening") == true) continue
            val chosen = source.text("Id")?.takeIf { it.isNotEmpty() } ?: continue
            val url = source.words("DirectStreamUrl")?.let { EmbyRules.mediaUrl(it, base, tokenName, session.token) }
                ?: if (direct) address("Videos/$id/stream", mapOf("Static" to "true", "MediaSourceId" to chosen, "PlaySessionId" to play, "DeviceId" to session.deviceId, tokenName to session.token)) else continue
            return Playback(url, item, source, chosen, play, ticks / 10_000_000.0, subtitles(source, id), audio(source), source.whole("DefaultSubtitleStreamIndex"), source.whole("DefaultAudioStreamIndex"))
        }
        throw none
    }

    private fun subtitles(source: JSONObject, itemId: String): List<SubtitleTrack> {
        val tracks = mutableListOf<SubtitleTrack>(); val seen = mutableSetOf<Int>(); var embedded = 0
        for (stream in source.objects("MediaStreams").take(512)) {
            if (stream.text("Type") != "Subtitle") continue
            val external = stream.flag("IsExternal") == true
            if (!external) embedded++
            val index = stream.whole("Index")?.takeIf { it >= 0 && seen.add(it) } ?: continue
            val codec = stream.text("Codec")?.lowercase()
            var url: String? = null
            // The original file is played, and what is in it is shown from there, whatever DeliveryMethod says: to hand out
            // a text of its own the server reads the whole file first, which takes minutes for a big one.
            if (external) {
                val delivery = stream.words("DeliveryUrl")
                // An address that cannot be used drops this track only: never hand the player a path on the server.
                if (delivery != null) url = runCatching { EmbyRules.mediaUrl(delivery, base, tokenName, session.token) }.getOrNull() ?: continue
                else {
                    val isText = stream.flag("IsTextSubtitleStream") == true || codec in TEXT_SUBTITLES
                    val id = source.text("Id")
                    if (isText && EmbyRules.isId(id)) url = address("Videos/$itemId/$id/Subtitles/$index/Stream.srt", mapOf(tokenName to session.token))
                    if (url == null) continue
                }
            }
            tracks += SubtitleTrack(index, if (external) null else embedded, url, title(stream) ?: "字幕 $index", stream.words("Language"), codec, stream.flag("IsDefault") == true, stream.flag("IsForced") == true, external)
        }
        return tracks
    }
    private fun audio(source: JSONObject): List<AudioTrack> = source.objects("MediaStreams").filter { it.text("Type") == "Audio" }.mapIndexedNotNull { order, stream ->
        val index = stream.whole("Index") ?: return@mapIndexedNotNull null
        AudioTrack(index, order + 1, title(stream) ?: "音轨 ${order + 1}", stream.words("Language"), stream.words("Codec"), stream.whole("Channels"), stream.flag("IsDefault") == true)
    }
    private fun title(stream: JSONObject) = stream.words("DisplayTitle") ?: stream.words("Title") ?: stream.words("Language")

    /** The marker of the opening: `{start, end, auto}` for the player, or null. Only a server that confirms its DVR registration is asked for one. */
    suspend fun introSkip(playback: Playback): JSONObject? {
        if (session.kind != ServerKind.EMBY) return null
        fun chapters(item: JSONObject) = playback.source.list("Chapters") ?: item.objects("MediaSources").firstOrNull { it.text("Id") == playback.sourceId }?.list("Chapters") ?: item.list("Chapters")
        var detail = playback.item
        if (chapters(detail) == null && detail.itemType == "Episode") detail = item(detail.itemId)
        val list = chapters(detail)?.objects() ?: return null
        if (list.none { it.text("MarkerType") == "IntroStart" }) return null
        val user = request("Users/${session.userId}")
        if (user.text("Id") != session.userId) return null
        val mode = user.child("Configuration")?.text("IntroSkipMode") ?: "ShowButton"
        if (mode == "None") return null
        val marker = introMarker(list, detail.runTimeTicks, mode == "AutoSkip") ?: return null
        val feature = request("Registrations/dvr")
        return marker.takeIf { feature.flag("IsRegistered") == true && feature.flag("IsValid") != false }
    }

    suspend fun report(event: PlaybackEvent, playback: Playback, position: Double, paused: Boolean, rate: Double = 1.0, audioIndex: Int? = null, subtitleIndex: Int? = null) {
        if (!position.isFinite() || position < 0 || position > 9.0e11) return
        val path = when (event) { PlaybackEvent.START -> "Sessions/Playing"; PlaybackEvent.PROGRESS -> "Sessions/Playing/Progress"; PlaybackEvent.STOP -> "Sessions/Playing/Stopped" }
        val body = JSONObject().put("ItemId", EmbyRules.id(playback.item.itemId)).put("MediaSourceId", playback.sourceId).put("PlaySessionId", playback.playSessionId)
            .put("PositionTicks", (position * 10_000_000).toLong()).put("IsPaused", paused).put("IsMuted", false).put("CanSeek", true).put("PlayMethod", "DirectStream")
            .put("PlaybackRate", rate.coerceIn(0.25, 4.0)).put("QueueableMediaTypes", JSONArray().put("Video")).put("PlaylistIndex", 0).put("PlaylistLength", 1)
        audioIndex?.let { body.put("AudioStreamIndex", it) }; subtitleIndex?.let { body.put("SubtitleStreamIndex", it) }
        if (event == PlaybackEvent.PROGRESS) body.put("EventName", if (paused) "Pause" else "TimeUpdate")
        request(path, method = "POST", body = body, empty = true)
    }

    // Pictures

    fun imageUrl(itemId: String, type: String, tag: String? = null, index: Int? = null, maxWidth: Int = 400): String? {
        if (!EmbyRules.isId(itemId) || type !in setOf("Primary", "Backdrop", "Thumb", "Logo", "Banner")) return null
        val query = mutableMapOf("MaxWidth" to "${maxWidth.coerceIn(1, 2048)}", "Quality" to "90", tokenName to session.token)
        if (tag != null) query["Tag"] = tag
        return address("Items/$itemId/Images/$type" + (index?.let { "/$it" } ?: ""), query)
    }
    fun artworkUrl(item: JSONObject, purpose: Artwork.Purpose, maxWidth: Int = purpose.maxWidth): String? =
        Artwork.select(item, purpose)?.let { imageUrl(it.itemId, it.type, it.tag, it.index, maxWidth) }

    // Requests

    private suspend fun list(path: String, query: Map<String, String>, limit: Int): List<JSONObject> =
        (request(path, query).list("Items") ?: throw invalid()).objects().take(limit)
    private suspend fun page(path: String, query: Map<String, String>): ItemPage {
        val result = request(path, query)
        return ItemPage((result.list("Items") ?: throw invalid()).objects(), result.whole("TotalRecordCount")?.takeIf { it >= 0 })
    }
    private suspend fun request(path: String, query: Map<String, String> = emptyMap(), method: String = "GET", body: JSONObject? = null, empty: Boolean = false): JSONObject =
        fetch(path, query, method, body) { json(it, MAX_ANSWER, empty) }
    private suspend fun <T> fetch(path: String, query: Map<String, String>, method: String = "GET", body: JSONObject? = null, read: (Response) -> T): T {
        val values = if (jellyfin) EmbyRules.jellyfinQuery(query, session.version) else query
        return send(http, address(path, values), method, body, session.deviceId, session.token, session.kind, read)
    }
    private fun address(path: String, query: Map<String, String>) = address(base, path, query)

    companion object {
        const val CLIENT = "Tigerest Theater TV"
        /** The app's version, set once at the start; the tests keep the default. */
        @Volatile var version = "0"
        /** How this television names itself to the server. */
        @Volatile var device = "Android TV"
        private const val MAX_ANSWER = 8 * 1024 * 1024
        private const val MAX_BULK = 48 * 1024 * 1024
        const val LIST_FIELDS = "Overview,PrimaryImageAspectRatio,SeriesId,SeasonId,ProviderIds,DateCreated,PremiereDate,CommunityRating,UserDataLastPlayedDate,Genres,ProductionYear,PresentationUniqueKey"
        private val TEXT_SUBTITLES = setOf("srt", "subrip", "ass", "ssa", "smi", "sami", "vtt", "webvtt", "mov_text", "text")
        /** One pool of connections for the whole app. No redirects: one would carry our headers to wherever the answer points. */
        val shared: OkHttpClient by lazy {
            OkHttpClient.Builder().connectTimeout(10, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).followRedirects(false).followSslRedirects(false).trustingNoSilence()
                // Five at a time and in line would make a page wait behind the long lists that are read for the search and the wall.
                .dispatcher(okhttp3.Dispatcher().apply { maxRequestsPerHost = 8 }).build()
        }
        private val JSON = "application/json; charset=utf-8".toMediaType()
        private fun invalid() = ServerException("服务器返回的数据无效，请重试")

        fun typesOf(library: JSONObject) = when (library.text("CollectionType")) {
            "tvshows" -> "Series"; "movies" -> "Movie"; "music" -> "MusicAlbum"; "books" -> "Book,AudioBook"; "audiobooks" -> "MusicAlbum,AudioBook"
            "musicvideos" -> "MusicVideo"; "games" -> "Game"; "playlists" -> "Playlist"; "photos" -> "Photo,PhotoAlbum"; "boxsets" -> "BoxSet"
            else -> "Series,Movie,Video"
        }
        private fun address(base: String, path: String, query: Map<String, String>) =
            base + path + if (query.isEmpty()) "" else "?" + query.toSortedMap().map { (name, value) -> EmbyRules.encode(name) + "=" + EmbyRules.encode(value) }.joinToString("&")

        /** Who answers at [address], which has its scheme and ends with "/". */
        suspend fun info(address: String, http: OkHttpClient = shared): ServerInfo {
            val answer = send(http, address(address, "System/Info/Public", emptyMap()), "GET", null, null, null, ServerKind.EMBY) { json(it, MAX_ANSWER) }
            val version = answer.words("Version")
            val name = answer.words("ServerName") ?: throw ServerException("这个地址上没有 Emby 或 Jellyfin 服务器")
            return ServerInfo(name, answer.text("Id")?.takeIf(EmbyRules::isId), ServerKind.classify(answer.text("ProductName"), version), version)
        }
        suspend fun login(address: String, name: String, password: String, deviceId: String, info: ServerInfo, http: OkHttpClient = shared): Session {
            val user = name.trim()
            if (user.isEmpty()) throw ServerException("请输入用户名")
            if (user.length > 500 || password.length > 4000) throw ServerException("用户名或密码太长")
            val answer = try {
                send(http, address(address, "Users/AuthenticateByName", emptyMap()), "POST", JSONObject().put("Username", user).put("Pw", password), deviceId, null, info.kind) { json(it, MAX_ANSWER) }
            } catch (error: ServerException) { throw if (error.signedOut) ServerException("用户名或密码不对", error.status, error) else error }
            val id = answer.child("User")?.text("Id"); val token = answer.text("AccessToken")
            if (!EmbyRules.isId(id) || token == null || !EmbyRules.safeHeader(token)) throw invalid()
            return Session(address, id!!, token, deviceId, answer.text("ServerId")?.takeIf(EmbyRules::isId) ?: info.id, info.kind, info.version, answer.child("User")?.words("Name") ?: user)
        }

        /** The opening by Emby's marks: up to IntroEnd, or to the next chapter when there is none. As AppleCore/IntroSkip.swift. */
        fun introMarker(chapters: List<JSONObject>, durationTicks: Long, automatic: Boolean): JSONObject? {
            val index = chapters.indexOfLast { it.text("MarkerType") == "IntroStart" }.takeIf { it >= 0 } ?: return null
            val start = chapters[index].number("StartPositionTicks")?.takeIf { it >= 0 } ?: return null
            val following = chapters.drop(index + 1)
            val end = (following.firstOrNull { it.text("MarkerType") == "IntroEnd" } ?: following.firstOrNull())?.number("StartPositionTicks") ?: return null
            if (end <= start || durationTicks > 0 && end >= durationTicks) return null
            return JSONObject().put("start", start / 10_000_000).put("end", end / 10_000_000).put("auto", automatic)
        }

        private fun json(response: Response, limit: Int, empty: Boolean = false): JSONObject {
            val body = response.body ?: throw invalid()
            if (body.contentLength() > limit) throw ServerException("服务器返回的数据过大，请缩小浏览范围")
            val bytes = body.byteStream().use { readAtMost(it, limit + 1) }
            if (bytes.size > limit) throw ServerException("服务器返回的数据过大，请缩小浏览范围")
            if (empty && bytes.isEmpty()) return JSONObject()
            return runCatching { JSONObject(String(bytes, Charsets.UTF_8)) }.getOrElse { if (empty) JSONObject() else throw invalid() }
        }
        private fun readAtMost(input: InputStream, limit: Int): ByteArray {
            val out = java.io.ByteArrayOutputStream(32 * 1024); val part = ByteArray(32 * 1024); var left = limit
            while (left > 0) { val count = input.read(part, 0, minOf(part.size, left)); if (count < 0) break; out.write(part, 0, count); left -= count }
            return out.toByteArray()
        }

        private suspend fun <T> send(http: OkHttpClient, url: String, method: String, body: JSONObject?, deviceId: String?, token: String?, kind: ServerKind, read: (Response) -> T): T {
            val request = Request.Builder().url(url).header("Accept", "application/json")
            if (deviceId != null) {
                val client = "MediaBrowser Client=\"$CLIENT\", Device=\"$device\", DeviceId=\"$deviceId\", Version=\"$version\""
                // Jellyfin 12 disables the legacy X-Emby-* headers by default.
                if (kind == ServerKind.JELLYFIN) request.header("Authorization", client + (token?.let { ", Token=\"$it\"" } ?: "")) else request.header("X-Emby-Authorization", client)
            }
            if (token != null && kind == ServerKind.EMBY) request.header("X-Emby-Token", token)
            request.method(method, if (method == "GET" || method == "DELETE") null else (body?.toString() ?: "").toRequestBody(JSON))
            return try {
                withContext(Dispatchers.IO) {
                    http.newCall(request.build()).await().use { response ->
                        coroutineContext.ensureActive()
                        when {
                            response.code == 401 || response.code == 403 -> throw ServerException("登录已失效或没有访问权限，请重新登录", response.code)
                            response.isRedirect -> throw ServerException("这个地址会转到别处，请填写服务器自己的地址", response.code)
                            !response.isSuccessful -> throw ServerException("服务器请求失败（HTTP ${response.code}），请重试", response.code)
                            else -> read(response)
                        }
                    }
                }
            } catch (error: IOException) {
                coroutineContext.ensureActive()
                throw ServerException(if (error is SSLException && !Repeats.unanswered(error)) "没有建立安全连接，服务器的证书可能无效" else Repeats.NO_ANSWER, cause = error)
            }
        }
        /** Cancelling the coroutine cancels the request. */
        suspend fun Call.await(): Response = suspendCancellableCoroutine { waiting ->
            waiting.invokeOnCancellation { cancel() }
            enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) { if (waiting.isActive) waiting.resumeWithException(e) }
                override fun onResponse(call: Call, response: Response) { if (waiting.isActive) waiting.resume(response) { _, value, _ -> value.close() } else response.close() }
            })
        }
    }
}
