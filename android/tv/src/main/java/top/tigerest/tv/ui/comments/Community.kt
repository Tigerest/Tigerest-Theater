package top.tigerest.tv.ui.comments

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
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
        val name = "community:" + MessageDigest.getInstance("SHA-256").digest("${session.address}|${session.userId}".toByteArray()).joinToString("") { "%02x".format(it) }
        val secure = model.secure
        val store = object : CommunityTokenStore {
            override suspend fun read() = withContext(Dispatchers.IO) { secure.read(name) }
            override suspend fun write(text: String?) = withContext(Dispatchers.IO) { secure.write(name, text) }
        }
        // The discussion for everybody has one address, also at home.
        val client = CommunityClient(session, model.serviceOrigin, model.fixture ?: SharedDanmakuMapping.REMOTE_ORIGIN, store, model.scope, ClientIdentity.headers())
        held[model] = Held(session, client)
        return client
    }
    /**
     * For the player, before it looks for danmaku: the matches that viewers of the known server share are asked for with
     * its session, and the service's records may name who is signed in to the comments. Other servers get neither.
     */
    suspend fun introduceToDanmaku(model: AppModel) {
        val client = client(model) ?: return
        val headers = try { client.mappingHeaders() } catch (_: CommunityException) { emptyMap() }
        model.danmaku.setMappingSession(headers)
        client.currentAccess().let { model.danmaku.setUser(it?.accessToken.orEmpty(), CommunityCredentials.time(it?.expiresAt)) }
    }
}
