package top.tigerest.tv.ui.comments

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import top.tigerest.theater.ClientIdentity
import top.tigerest.theater.SharedDanmakuMapping
import top.tigerest.tv.AppModel
import top.tigerest.tv.core.Session
import top.tigerest.tv.core.community.CommunityClient
import top.tigerest.tv.core.community.CommunityCredentials
import top.tigerest.tv.core.community.CommunityException
import top.tigerest.tv.core.community.CommunityTokenStore
import java.security.MessageDigest
import java.util.WeakHashMap

/** The one connection to the comments for the signed-in user: the pages share its sign-in, and with it what is still on its way. */
object Community {
    private class Held(val session: Session, val client: CommunityClient)
    private val held = WeakHashMap<AppModel, Held>()

    /** null when nobody is signed in. */
    fun client(model: AppModel): CommunityClient? {
        val session = model.client.value?.session ?: return null
        held[model]?.takeIf { it.session == session }?.let { return it.client }
        val name = storeName(session); val secure = model.secure
        val store = object : CommunityTokenStore {
            override suspend fun read() = withContext(Dispatchers.IO) { secure.read(name) }
            override suspend fun write(text: String?) = withContext(Dispatchers.IO) { secure.write(name, text) }
        }
        // The discussion for everybody has one address, also at home.
        val client = CommunityClient(session, model.serviceOrigin, model.fixture ?: SharedDanmakuMapping.REMOTE_ORIGIN, store, model.scope, ClientIdentity.headers())
        held[model] = Held(session, client)
        return client
    }
    private fun storeName(session: Session) = "community:" + MessageDigest.getInstance("SHA-256").digest("${session.address}|${session.userId}".toByteArray()).joinToString("") { "%02x".format(it) }
    /** The media account [session] leaves this television, and its sign-in to the comments with it. That somebody took their identity out of the comments stays known: it must not come back by itself. */
    fun forget(model: AppModel, session: Session) {
        held[model]?.takeIf { it.session == session }?.let { it.client.end(); held.remove(model) }
        val name = storeName(session)
        if (model.secure.read(name)?.let { runCatching { JSONObject(it).optBoolean("left") }.getOrDefault(false) } != true) model.secure.write(name, null)
    }
    /**
     * For the player, before it looks for danmaku: the matches that viewers of the known server share are asked for with
     * its session, and the service's records may name who is signed in to the comments. Other servers get neither.
     */
    suspend fun introduceToDanmaku(model: AppModel) {
        val client = client(model) ?: return
        fun name() = client.currentAccess().let { model.danmaku.setUser(it?.accessToken.orEmpty(), CommunityCredentials.time(it?.expiresAt)) }
        // At once: who signed out of the comments is not named any more, also when the service takes its time.
        name()
        val headers = try { client.mappingHeaders() } catch (_: CommunityException) { emptyMap() }
        model.danmaku.setMappingSession(headers); name()
    }
}
