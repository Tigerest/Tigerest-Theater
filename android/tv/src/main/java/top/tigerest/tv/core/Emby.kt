package top.tigerest.tv.core

import org.json.JSONObject
import top.tigerest.theater.Repeats
import java.net.URI

/** The media server API a session talks to. Jellyfin forked from Emby, keeps most routes, but authenticates and names some queries differently. */
enum class ServerKind {
    EMBY, JELLYFIN;
    val id get() = name.lowercase()
    companion object {
        /** Jellyfin names its product; its releases start at 10.x (now 12.x), while Emby is still 4.x. */
        fun classify(product: String?, version: String?): ServerKind = when {
            product?.contains("jellyfin", ignoreCase = true) == true -> JELLYFIN
            (version?.substringBefore('.')?.toIntOrNull() ?: 0) >= 10 -> JELLYFIN
            else -> EMBY
        }
        fun of(id: String?) = entries.firstOrNull { it.id == id }
    }
}

/** What an address answered to System/Info/Public. */
data class ServerInfo(val name: String, val id: String?, val kind: ServerKind, val version: String?)

/** A signed-in user. The password is never kept. */
data class Session(
    /** With its scheme, and "/" at the end. */
    val address: String, val userId: String, val token: String, val deviceId: String,
    val serverId: String? = null, val kind: ServerKind = ServerKind.EMBY, val version: String? = null, val userName: String = "",
) {
    fun json(): JSONObject = JSONObject().put("address", address).put("userId", userId).put("token", token).put("deviceId", deviceId)
        .put("serverId", serverId).put("kind", kind.id).put("version", version).put("userName", userName)
    /** Never the token: sessions get into messages and logs by accident. */
    override fun toString() = "Session(${kind.id})"
    companion object {
        fun parse(value: JSONObject): Session? {
            val address = value.text("address") ?: return null; val user = value.text("userId") ?: return null
            val token = value.text("token") ?: return null; val device = value.text("deviceId") ?: return null
            return Session(address, user, token, device, value.text("serverId"), ServerKind.of(value.text("kind")) ?: ServerKind.EMBY, value.text("version"), value.text("userName").orEmpty())
        }
    }
}

data class ItemPage(val items: List<JSONObject>, val total: Int?)

data class SubtitleTrack(
    /** The server's number of the stream. */
    val index: Int,
    /** Which of the file's own subtitle streams it is, from 1; null for a separate file. */
    val embedded: Int?,
    /** Where to fetch a separate file; null for what is in the film's own file. */
    val url: String?,
    val title: String, val language: String?, val codec: String?, val isDefault: Boolean, val isForced: Boolean, val isExternal: Boolean,
)
data class AudioTrack(val index: Int, /** From 1, in the file's order. */ val ordinal: Int, val title: String, val language: String?, val codec: String?, val channels: Int?, val isDefault: Boolean)

/** What to play, as PlaybackInfo described it. */
class Playback(
    val url: String, val item: JSONObject, val source: JSONObject, val sourceId: String, val playSessionId: String, val startSeconds: Double,
    val subtitles: List<SubtitleTrack>, val audio: List<AudioTrack>,
    /** null: the server did not choose; -1: it chose none. */
    val defaultSubtitle: Int?, val defaultAudio: Int?,
) {
    private val video get() = source.objects("MediaStreams").firstOrNull { it.text("Type") == "Video" }
    val isHdr: Boolean get() = video?.let(::hdr) == true
    val videoCodec: String? get() = video?.text("Codec")
    companion object {
        /** An HDR or Dolby Vision video stream, by the names both servers use for it. */
        fun hdr(stream: JSONObject): Boolean {
            val range = listOf("VideoRange", "VideoRangeType", "ExtendedVideoType", "ExtendedVideoSubType").joinToString(" ") { stream.text(it).orEmpty() }.lowercase()
            return listOf("hdr", "hlg", "dovi", "dolby").any { it in range } || stream.text("ColorTransfer") in listOf("smpte2084", "arib-std-b67")
        }
    }
}

enum class PlaybackEvent { START, PROGRESS, STOP }

/** A failed request, in words for the viewer. */
open class ServerException(message: String, val status: Int = 0, cause: Throwable? = null) : Exception(message, cause) {
    /** The sign-in is no longer good. */
    val signedOut get() = status == 401 || status == 403
    /** Nobody answered: asking again may help, and [Repeats] does so where the failure is all there is to see. */
    val unanswered get() = Repeats.unanswered(cause)
}

internal object EmbyRules {
    private val id = Regex("[A-Za-z0-9_-]{1,256}")
    fun isId(value: String?) = value != null && id.matches(value)
    fun id(value: String?): String = value?.takeIf(::isId) ?: throw ServerException("客户端请求无效")
    fun safeHeader(value: String) = value.isNotEmpty() && value.length <= 4096 && value.all { it.code in 32..126 && it != '"' && it != '\\' }

    // Jellyfin's Fields parameter is an enum of optional data, not the names of response properties. These are Emby
    // request names, or data Jellyfin always returns; 10.11 also dropped PresentationUniqueKey from the enum.
    private val embyOnlyFields = setOf("userdatalastplayeddate", "premieredate", "communityrating", "productionyear", "seriesid", "seasonid", "displayorder",
        "officialrating", "criticrating", "indexnumber", "parentindexnumber", "runtimeticks", "name", "type", "mediatype", "imagetags")
    private val embyOnlyTypes = setOf("game", "gamesystem")
    /** Takes out the Fields values and item types that Jellyfin's enums do not have. */
    fun jellyfinQuery(query: Map<String, String>, version: String?): Map<String, String> {
        val parts = version.orEmpty().split('.').mapNotNull { it.toIntOrNull() }
        val keepsPresentationKey = parts.size >= 2 && (parts[0] < 10 || parts[0] == 10 && parts[1] < 11)
        fun filter(list: String, drop: (String) -> Boolean) = list.split(',').map { it.trim() }.filter { it.isNotEmpty() && !drop(it.lowercase()) }.joinToString(",")
        val result = query.toMutableMap()
        query["Fields"]?.let { fields -> result["Fields"] = filter(fields) { it in embyOnlyFields || it == "presentationuniquekey" && !keepsPresentationKey } }
        query["IncludeItemTypes"]?.let { types -> result["IncludeItemTypes"] = filter(types) { it in embyOnlyTypes } }
        return result
    }

    private val authKeys = setOf("api_key", "apikey", "x-emby-token", "x-mediabrowser-token", "x-emby-authorization", "access_token", "token")
    /**
     * An address the server named for a file. On the server itself it gets our key; anywhere else (a CDN) its own
     * signature stays and our key never goes along.
     */
    fun mediaUrl(value: String, base: String, tokenName: String, token: String): String {
        fun refuse(): Nothing = throw ServerException("服务器提供的播放地址不受支持")
        if (value.isEmpty() || value.contains('\\') || value.any { it.code < 32 }) refuse()
        val server = URI(base)
        val raw = value.substringBefore('#').also { if ('#' in value) refuse() }
        val path = raw.substringBefore('?'); val query = raw.substringAfter('?', "")
        val absolute = Regex("^([A-Za-z][A-Za-z0-9+.-]*)://([^/]*)(/.*)?$").matchEntire(path)
        val scheme: String; val authority: String; var place: String
        if (absolute == null) {
            if (path.startsWith("//") || Regex("^[A-Za-z][A-Za-z0-9+.-]*:").containsMatchIn(path)) refuse()
            scheme = server.scheme; authority = server.rawAuthority; place = path
            val prefix = server.rawPath.trimEnd('/') + "/"
            if (!place.startsWith(prefix)) {
                if (prefix.lowercase().endsWith("/emby/") && place.lowercase().startsWith("/emby/")) place = place.drop(6)
                place = prefix + place.trim('/')
            }
        } else {
            scheme = absolute.groupValues[1].lowercase(); authority = absolute.groupValues[2]; place = absolute.groupValues[3].ifEmpty { "/" }
        }
        if (scheme != "http" && scheme != "https" || authority.isEmpty() || '@' in authority) refuse()
        var decoded = place
        repeat(3) { decoded = decode(decoded) ?: decoded }
        if ('\\' in decoded || decoded.split('/').any { it == "." || it == ".." }) refuse()
        val target = runCatching { URI("$scheme://$authority") }.getOrNull() ?: refuse()
        if (target.host.isNullOrEmpty() || target.port == 0 || target.port > 65535) refuse()
        fun port(uri: URI) = if (uri.port > 0) uri.port else if (uri.scheme.equals("https", true)) 443 else 80
        val own = scheme.equals(server.scheme, true) && target.host.equals(server.host, true) && port(target) == port(server)
        var fields = query.split('&').filter { it.isNotEmpty() }
        fields = if (own) fields.filter { (decode(it.substringBefore('='))?.lowercase() ?: "") !in authKeys } + "$tokenName=${encode(token)}"
        else fields.filter { decode(it.substringAfter('=', ""))?.contains(token) != true && !it.contains(token) }
        val url = "$scheme://$authority${place.map { if (it.code > 126 || it == ' ' || it in "\"<>^`{|}") encode(it.toString()).replace("+", "%20") else it.toString() }.joinToString("")}" + if (fields.isEmpty()) "" else "?" + fields.joinToString("&")
        if (!own && (decode(url) ?: url).contains(token)) refuse()
        return url
    }
    fun encode(value: String): String = java.net.URLEncoder.encode(value, "UTF-8").replace("+", "%20")
    private fun decode(value: String): String? = runCatching { java.net.URLDecoder.decode(value.replace("+", "%2B"), "UTF-8") }.getOrNull()
}
