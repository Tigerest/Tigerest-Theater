package top.tigerest.tv.core.community

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okio.BufferedSink
import org.json.JSONObject
import top.tigerest.theater.CommunityBridgePolicy
import top.tigerest.theater.readAtMost
import top.tigerest.tv.core.*
import top.tigerest.tv.core.EmbyClient.Companion.await
import java.io.IOException
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext

/**
 * The comments (AppleCore/Community/CommunityClient.swift), with the boundary every client keeps: a server the service
 * does not know never has its token sent there, not for the public sign-in and not for finding a topic either.
 *
 * All of it runs on one thread, the main one in the app; only requests and the store wait elsewhere. [scope] outlives
 * the pages: a renewal of the sign-in under way must end and be kept although the page that began it is gone, for the
 * service takes every renewal token once. One client for a signed-in user, for the same reason.
 */
class CommunityClient(
    private val session: Session, /** Where the known server's own discussion is asked for. */ private val privateOrigin: String, private val publicOrigin: String,
    private val store: CommunityTokenStore?, private val scope: CoroutineScope, private val clientHeaders: Map<String, String> = emptyMap(), http: OkHttpClient = EmbyClient.shared,
) {
    // Without redirects: one would carry the sign-in to wherever the answer points.
    private val http = http.newBuilder().readTimeout(15, TimeUnit.SECONDS).callTimeout(35, TimeUnit.SECONDS).followRedirects(false).followSslRedirects(false).build()
    /** For a megabyte of log over a slow line. */
    private val slow by lazy { this.http.newBuilder().writeTimeout(60, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS).callTimeout(180, TimeUnit.SECONDS).build() }
    private val serverId = session.serverId.orEmpty()
    private var caps = JSONObject()
    private var capsUntil = 0L
    private var tokens: CommunityCredentials? = null
    private var loaded = false
    private var renewalFailed = false
    private var flight: Deferred<CommunityCredentials>? = null
    /** Changes with every sign-in and sign-out: answers of the time before are dropped. */
    private var epoch = 0L
    private val storage = Mutex()
    /** What was sent without an answer: the same text sent again carries the same id, and is there once. */
    private val pendingSends = HashMap<String, JSONObject>()
    private var cooldown = 0L
    /** A deleted Emby identity is never exchanged again until the viewer rejoins. */
    var left = false; private set

    suspend fun discover(): JSONObject {
        if (now() < capsUntil) return caps
        val value = raw("/capabilities")
        if (value.flag("enabled") != true || value.list("auth") == null || value.text("mediaIdentity") != "tmdb-aired") throw CommunityException("NETWORK_UNAVAILABLE")
        caps = value; capsUntil = now() + 300_000
        return value
    }
    private val trustedId get() = if (caps.flag("enabled") == true && "emby-exchange" in caps.texts("auth")) caps.text("embyExchangeServerId").orEmpty() else ""
    private val trusted get() = CommunityBridgePolicy.guid(serverId).let { it.isNotEmpty() && it == CommunityBridgePolicy.guid(trustedId) }
    suspend fun privateAvailable(): Boolean { discover(); return trusted }
    /** Reports, blocks and the terms are there only where the service announces them. */
    suspend fun moderation(): JSONObject = discover().child("moderation") ?: JSONObject()
    suspend fun terms(): JSONObject? = moderation().child("terms")?.takeIf { !it.text("version").isNullOrEmpty() && it.text("url")?.startsWith("http") == true }
    /** The terms as plain text: a television has no browser to open them in. */
    suspend fun termsText(): String {
        val url = terms()?.text("url") ?: throw CommunityException("NETWORK_UNAVAILABLE")
        return try {
            withContext(Dispatchers.IO) {
                http.newCall(Request.Builder().url(url).build()).await().use { response ->
                    val bytes = response.body?.byteStream()?.readAtMost(MAX_TERMS + 1)
                    if (response.code != 200 || bytes == null || bytes.size > MAX_TERMS) throw IOException()
                    plainText(String(bytes, Charsets.UTF_8))
                }
            }
        } catch (error: IOException) { throw CommunityException("NETWORK_UNAVAILABLE") } catch (error: IllegalArgumentException) { throw CommunityException("NETWORK_UNAVAILABLE") }
    }
    /** The comment sign-in as it stands, only to say who asks for danmaku; never renewed for that. */
    fun currentAccess(): CommunityCredentials? = tokens?.takeIf { CommunityCredentials.time(it.expiresAt) > now() + 30_000 }
    /** For the shared danmaku matches; empty on a server the service does not know. */
    suspend fun mappingHeaders(): Map<String, String> { discover(); return if (trusted) embyHeaders() else emptyMap() }
    private fun embyHeaders(): Map<String, String> = if (listOf(session.token, session.userId, serverId).all(CommunityBridgePolicy::safe)) mapOf("X-Emby-Token" to session.token, "X-Emby-Server-Id" to serverId, "X-Emby-User-Id" to session.userId) else emptyMap()

    suspend fun me(channel: CommunityChannel): JSONObject = request("/me", channel = channel)
    /** [series]: the work above an episode or a season. [scope]: "work" or "episode". */
    suspend fun resolve(item: JSONObject, series: JSONObject?, scope: String, channel: CommunityChannel): JSONObject {
        val id = item.text("Id")
        if (scope != "work" && scope != "episode" || id == null) throw CommunityException("INVALID_REQUEST")
        val body = if (channel == CommunityChannel.PRIVATE) JSONObject().put("itemId", identifier(id)).put("scope", scope) else mediaIdentity(item, series, scope)
        return request("/topics/resolve", "POST", body, channel = channel)
    }
    suspend fun comments(topicId: String, itemId: String, channel: CommunityChannel, cursor: String? = null): JSONObject =
        request("/topics/${identifier(topicId)}/comments" + pageQuery(cursor, 10), itemId = itemId, channel = channel)
    suspend fun replies(rootId: String, itemId: String, channel: CommunityChannel, cursor: String? = null): JSONObject =
        request("/comments/${identifier(rootId)}/replies" + pageQuery(cursor, 20), itemId = itemId, channel = channel)

    suspend fun send(topicId: String, itemId: String, channel: CommunityChannel, text: String, reply: JSONObject? = null): JSONObject {
        val generation = epoch; val words = text.trim()
        if (words.isEmpty() || words.codePointCount(0, words.length) > MAX_TEXT) throw CommunityException("INVALID_REQUEST")
        val wait = cooldown - now()
        if (wait > 0) throw CommunityException("RATE_LIMITED", 429, (wait + 999) / 1000)
        val body = JSONObject().put("body", words)
        val path = if (reply != null) {
            val id = reply.text("id") ?: throw CommunityException("INVALID_REQUEST")
            body.put("replyToId", identifier(id)); "/comments/${identifier(reply.text("rootId") ?: id)}/replies"
        } else "/topics/${identifier(topicId)}/comments"
        val key = listOf(channel.name, itemId, path, body.optString("replyToId"), words).joinToString("|")
        val attempt = pendingSends.getOrPut(key) { body.put("clientRequestId", UUID.randomUUID().toString()) }
        val result = request(path, "POST", attempt, itemId, channel)
        ensure(generation)
        if (pendingSends[key] === attempt) pendingSends.remove(key)
        cooldown = maxOf(cooldown, now() + 3000)
        return result
    }
    suspend fun remove(commentId: String, itemId: String, channel: CommunityChannel) { request("/comments/${identifier(commentId)}", "DELETE", itemId = itemId, channel = channel) }
    suspend fun acceptTerms(version: String) {
        try { request("/me/terms", "POST", JSONObject().put("version", version), channel = CommunityChannel.PUBLIC) }
        catch (error: CommunityException) {
            // A newer version must be read and agreed to again, never on the viewer's behalf.
            if (error.code == "TERMS_OUTDATED") { capsUntil = 0; try { discover() } catch (_: CommunityException) {} }
            throw error
        }
    }
    /** The caller keeps [requestId] for retries of the same report. */
    suspend fun flag(commentId: String, reason: String, requestId: String) {
        if (runCatching { UUID.fromString(requestId) }.isFailure || reason !in moderation().texts("flagReasons")) throw CommunityException("INVALID_REQUEST")
        request("/comments/${identifier(commentId)}/flags", "POST", JSONObject().put("reason", reason).put("clientRequestId", requestId), channel = CommunityChannel.PUBLIC)
    }
    suspend fun block(authorId: String) { request("/me/blocks/${identifier(authorId)}", "PUT", channel = CommunityChannel.PUBLIC) }
    suspend fun unblock(authorId: String) { request("/me/blocks/${identifier(authorId)}", "DELETE", channel = CommunityChannel.PUBLIC) }
    suspend fun blocks(cursor: String? = null): JSONObject = request("/me/blocks" + pageQuery(cursor, 20), channel = CommunityChannel.PUBLIC)

    // Reports of trouble. They go to the people who run the known server, with its own sign-in; the public accounts have none.

    /** [body]: itemId, category, description, context and the clientRequestId that stays the same for every attempt. */
    suspend fun report(body: JSONObject): JSONObject = request("/reports", "POST", body, channel = CommunityChannel.PRIVATE)
    /** The diagnostics log for the viewer's own report; it can be there once only. */
    suspend fun attachLog(reportId: String, log: JSONObject) { request("/reports/${identifier(reportId)}/diagnostics", "PUT", log, channel = CommunityChannel.PRIVATE) }
    /** The viewer's own reports, the newest first, with what was answered. */
    suspend fun ownReports(cursor: String? = null): JSONObject = request("/me/reports" + pageQuery(cursor, 20) + "&status=all", channel = CommunityChannel.PRIVATE)

    /** Deletes the comment identity only; the Emby account is untouched. */
    suspend fun deleteAccount(password: String?) {
        val generation = epoch
        val record = ready(); ensure(generation)
        val authorized = mapOf("Authorization" to "Bearer " + record.accessToken)
        val body = JSONObject().put("confirm", "DELETE"); if (record.kind == "password") body.put("password", password.orEmpty())
        try { raw("/me/delete", "POST", body, authorized) }
        catch (error: CommunityException) {
            if (error.status != 401 && error.code != "NETWORK_UNAVAILABLE") throw error
            ensure(generation)
            // A wrong password and an ended session both answer 401, and a lost answer leaves the outcome open: ask
            // /me with the same token, never send it again or exchange it.
            val alive = try { raw("/me", headers = authorized); true } catch (probe: CommunityException) { if (probe.status == 401) false else throw CommunityException("DELETION_UNKNOWN") }
            if (alive) throw if (error.status == 401) CommunityException("DELETION_WRONG_PASSWORD", 401) else CommunityException("NETWORK_UNAVAILABLE")
            forget(record.kind); throw CommunityException("DELETION_UNKNOWN", 401)
        }
        forget(record.kind)
    }
    private suspend fun forget(kind: String) { reset(); loaded = true; left = kind == "emby"; persist(if (left) """{"left":true}""" else null) }
    suspend fun rejoin() { left = false; persist(null); ready() }
    /** Nothing that is still on its way is kept any more. */
    fun end() = reset()
    private fun reset() { epoch++; flight?.cancel(); flight = null; tokens = null; pendingSends.clear(); cooldown = 0 }

    suspend fun login(username: String, password: String) {
        reset(); val generation = epoch
        persist(null); ensure(generation)
        discover(); ensure(generation)
        if (trusted || "password" !in caps.texts("auth")) throw CommunityException("PASSWORD_LOGIN_UNAVAILABLE")
        if (username.isEmpty() || username.toByteArray().size > 128 || password.toByteArray().size > 1024) throw CommunityException("INVALID_REQUEST")
        val value = try { raw("/auth/login", "POST", JSONObject().put("username", username).put("password", password)) }
        catch (error: CommunityException) { throw if (error.status == 401) CommunityException("LOGIN_REFUSED", 401) else error }
        save(value, "password", generation); loaded = true; renewalFailed = false
    }
    suspend fun logout() {
        val old = tokens
        reset(); loaded = true; persist(null)
        if (old != null) try { raw("/auth/logout", "POST", JSONObject(), mapOf("Authorization" to "Bearer " + old.accessToken)) } catch (_: CommunityException) {}
    }

    private suspend fun request(path: String, method: String = "GET", body: JSONObject? = null, itemId: String? = null, channel: CommunityChannel): JSONObject {
        val generation = epoch; val item = itemId?.let(::identifier)
        discover(); ensure(generation)
        var used: String? = null
        try {
            if (channel == CommunityChannel.PRIVATE) {
                val headers = embyHeaders()
                if (!trusted || headers.isEmpty()) throw CommunityException("SERVER_NOT_ALLOWED")
                return raw(path, method, body, if (item == null) headers else headers + ("X-Tigerest-Item-Id" to item), known = true).also { ensure(generation) }
            }
            var record = ready(); ensure(generation); used = record.accessToken
            suspend fun ask() = raw(path, method, body, mapOf("Authorization" to "Bearer " + record.accessToken)).also { ensure(generation) }
            return try { ask() } catch (error: CommunityException) {
                if (error.status != 401) throw error
                ensure(generation)
                // Another request may have renewed the refused token already.
                record = tokens?.takeIf { it.accessToken != record.accessToken } ?: ready(force = true)
                ensure(generation); used = record.accessToken
                ask()
            }
        } catch (error: CommunityException) {
            ensure(generation)
            if (error.status == 429) cooldown = maxOf(cooldown, now() + error.retryAfter * 1000)
            if (error.status == 401 && channel == CommunityChannel.PUBLIC && (used == null || tokens?.accessToken == used)) { tokens = null; persist(null, generation); ensure(generation) }
            throw error
        }
    }
    /** The sign-in, renewed or exchanged when it has to be; everybody who asks at the same time waits for the one renewal. */
    private suspend fun ready(force: Boolean = false): CommunityCredentials {
        flight?.let { return it.await() }
        val own = scope.async(start = CoroutineStart.LAZY) { prepare(force) }
        flight = own; own.invokeOnCompletion { if (flight === own) flight = null }
        return own.await()
    }
    private suspend fun prepare(force: Boolean): CommunityCredentials {
        val generation = epoch
        if (!loaded) {
            loaded = true
            storage.withLock {}
            val text = store?.read(); ensure(generation)
            val saved = text?.let { runCatching { JSONObject(it) }.getOrNull() }
            tokens = saved?.let { CommunityCredentials.parse(it) }?.takeIf { it.kind == if (trusted) "emby" else "password" }
            left = saved?.flag("left") == true
        }
        val old = tokens
        if (old != null && !force && CommunityCredentials.time(old.expiresAt) > now() + 30_000) return old
        if (trusted) {
            if (left) throw CommunityException("COMMUNITY_LEFT")
            return save(raw("/auth/emby", "POST", JSONObject(), embyHeaders()), "emby", generation)
        }
        if (renewalFailed || old == null || CommunityCredentials.time(old.refreshExpiresAt) <= now()) throw CommunityException("LOGIN_REQUIRED")
        // A renewal token is good once: it is gone from the store before it is sent.
        tokens = null; persist(null, generation)
        try { return save(raw("/auth/refresh", "POST", JSONObject().put("refreshToken", old.refreshToken)), "password", generation) }
        catch (error: CommunityException) { ensure(generation); renewalFailed = true; throw error }
    }
    private suspend fun save(value: JSONObject, kind: String, generation: Long): CommunityCredentials {
        ensure(generation)
        val record = CommunityCredentials.parse(value, kind) ?: throw CommunityException("AUTH_INVALID")
        persist(record.json(), generation); ensure(generation); tokens = record
        return record
    }
    private suspend fun ensure(generation: Long) { coroutineContext.ensureActive(); if (generation != epoch) throw CancellationException("The comment account changed") }
    /** One write after the other, and to its end: a page that closes must not leave a revoked sign-in in the store. */
    private suspend fun persist(text: String?, generation: Long? = null) = withContext(NonCancellable) { storage.withLock { if (generation != null) ensure(generation); store?.write(text) } }

    private suspend fun raw(path: String, method: String = "GET", body: JSONObject? = null, headers: Map<String, String> = emptyMap(), known: Boolean = false): JSONObject {
        val generation = epoch; val text = body?.toString().orEmpty()
        // The last gate before the network, the one the phone's page has as well: which paths there are, which headers may
        // go with them, and that the token of a server the service does not know is in none of them.
        // It knows no text as long as a log: that one has its own measure.
        val log = known && method == "PUT" && path.endsWith("/diagnostics")
        if (log && text.length > MAX_LOG) throw CommunityException("DIAGNOSTICS_TOO_LARGE", 413)
        val shape = JSONObject().put("path", path).put("method", method).put("body", if (log) "" else text)
        if (!CommunityBridgePolicy.allowed(if (known) shape else shape.put("headers", JSONObject(headers)), trustedId)) throw CommunityException("INVALID_REQUEST")
        val request = Request.Builder().url((if (known) "$privateOrigin/community/v1" else "$publicOrigin/community/v2") + path).header("Accept", "application/json")
        for ((name, value) in clientHeaders + headers) request.header(name, value)
        request.method(method, if (method == "GET" || method == "DELETE") null else once(text))
        return try {
            withContext(Dispatchers.IO) {
                (if (log) slow else http).newCall(request.build()).await().use { response ->
                    val bytes = response.body?.byteStream()?.readAtMost(MAX_ANSWER + 1) ?: ByteArray(0)
                    if (response.isRedirect || bytes.size > MAX_ANSWER) throw CommunityException("NETWORK_UNAVAILABLE")
                    val value = runCatching { JSONObject(String(bytes, Charsets.UTF_8)) }.getOrNull()
                    if (!response.isSuccessful) throw CommunityException(value?.child("error")?.text("code") ?: "NETWORK_UNAVAILABLE", response.code, (response.header("Retry-After")?.trim()?.toLongOrNull() ?: 3).coerceIn(1, 86400))
                    if (value == null || value.isNull("data")) throw CommunityException("NETWORK_UNAVAILABLE")
                    value.child("data") ?: JSONObject()
                }
            }.also { ensure(generation) }
        } catch (error: IOException) { ensure(generation); throw CommunityException("NETWORK_UNAVAILABLE") }
        catch (error: CommunityException) { ensure(generation); throw error }
    }
    private fun now() = System.currentTimeMillis()

    companion object {
        const val MAX_TEXT = 2000
        private const val MAX_ANSWER = 2_097_152
        private const val MAX_TERMS = 262_144
        /** The log has a megabyte at most; written as JSON it takes more. */
        private const val MAX_LOG = 4_194_304
        private val JSON = "application/json; charset=utf-8".toMediaType()
        private val ID = Regex("[A-Za-z0-9_-]{1,128}")
        private val TMDB = Regex("[1-9][0-9]{0,17}")
        private fun identifier(text: String) = if (ID.matches(text)) text else throw CommunityException("INVALID_REQUEST")
        private fun pageQuery(cursor: String?, limit: Int): String {
            if ((cursor?.length ?: 0) > 2048) throw CommunityException("INVALID_REQUEST")
            return "?limit=$limit" + if (cursor == null) "" else "&cursor=" + EmbyRules.encode(cursor)
        }
        fun tmdb(work: JSONObject?): String? = work?.child("ProviderIds")?.let { it.text("Tmdb") ?: it.text("tmdb") }?.takeIf(TMDB::matches)
        /** What everybody's discussion is found by, on whatever server the work is. Nothing is guessed: an episode counts only in the aired order. */
        fun mediaIdentity(item: JSONObject, series: JSONObject?, scope: String): JSONObject {
            val type = item.itemType
            val tmdb = tmdb(if (type == "Movie" || type == "Series") item else series) ?: throw CommunityException("MEDIA_IDENTITY_UNAVAILABLE")
            val body = JSONObject().put("mediaType", if (type == "Movie") "movie" else "tv").put("tmdbId", tmdb).put("scope", scope)
            if (scope == "work") return body
            if (scope != "episode") throw CommunityException("INVALID_REQUEST")
            val order = item.text("DisplayOrder") ?: series?.text("DisplayOrder"); val season = item.whole("ParentIndexNumber"); val episode = item.whole("IndexNumber")
            if (type != "Episode" || order != "aired" && order != "Aired" || season == null || season !in 0..1000 || episode == null || episode !in 1..10000 ||
                !item.isNull("IndexNumberEnd") && item.whole("IndexNumberEnd") != episode) throw CommunityException("MEDIA_ORDER_UNSUPPORTED")
            return body.put("season", season).put("episode", episode).put("order", "aired")
        }
        /** OkHttp sends again what it lost the answer to; a renewal token must never go out twice. */
        private fun once(text: String) = object : RequestBody() {
            private val bytes = text.toByteArray()
            override fun contentType() = if (bytes.isEmpty()) null else JSON
            override fun contentLength() = bytes.size.toLong()
            override fun isOneShot() = true
            override fun writeTo(sink: BufferedSink) { sink.write(bytes) }
        }
        fun plainText(html: String): String {
            var text = html.replace(Regex("(?is)<(script|style)[^>]*>.*?</\\1>"), "").replace(Regex("(?i)<br\\s*/?>|</(p|div|li|h[1-6]|tr)>"), "\n").replace(Regex("<[^>]+>"), "")
            for ((name, value) in listOf("&nbsp;" to " ", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"", "&#39;" to "'", "&amp;" to "&")) text = text.replace(name, value)
            return text.replace(Regex("[ \\t]+"), " ").replace(Regex("\\n\\s*\\n+"), "\n\n").trim()
        }
    }
}
