package top.tigerest.tv.core

import org.json.JSONArray
import org.json.JSONObject
import java.net.URI

/** A server this television has signed in to. */
data class ServerRecord(val mode: String, val address: String, val name: String? = null, val kind: String? = null, val serverId: String? = null, val connectedAt: Long = 0,
                        /** Who was signed in last; stays when that user signs out. */ val user: String? = null, /** What the viewer calls it, in place of its own name. */ val alias: String? = null) {
    val dedicated get() = mode == DEDICATED
    val key get() = if (dedicated) DEDICATED else "custom:$address"
    val title: String get() = if (dedicated) "大河李斯特专属服务器" else alias ?: name ?: runCatching { URI(address).rawAuthority }.getOrNull() ?: address
    companion object { const val DEDICATED = "tigerest"; const val CUSTOM = "custom" }
}

/**
 * The signed-in user, the servers used before and their sessions, as one text for the encrypted store
 * (AppleCore/ServerSessionHistory.swift). Immutable: a change is a new value, kept only once it is saved.
 */
data class ServerHistory(val current: Session? = null, val currentMode: String = ServerRecord.CUSTOM, val records: List<ServerRecord> = emptyList(), private val sessions: Map<String, Session> = emptyMap()) {
    val currentKey: String? get() = current?.let { keyOf(currentMode, it.address) }
    fun session(key: String): Session? = sessions[key]

    fun signedIn(session: Session, mode: String, name: String?, at: Long, replacing: String? = null): ServerHistory {
        val key = keyOf(mode, session.address); val old = records.firstOrNull { it.key == key }
        val record = ServerRecord(mode, session.address, clean(name) ?: old?.name, session.kind.id, if (mode == ServerRecord.DEDICATED) null else session.serverId, at,
            session.userName.ifEmpty { old?.user }, old?.alias ?: records.firstOrNull { it.key == replacing }?.alias)
        val kept = records.filter { it.key != key && (it.key != replacing) }
        return copy(current = session, currentMode = mode, records = (listOf(record) + kept.sortedByDescending { it.connectedAt }).take(LIMIT), sessions = (if (replacing != null) sessions - replacing else sessions) + (key to session))
    }
    fun signedOut() = copy(current = null, sessions = currentKey?.let { sessions - it } ?: sessions)
    /** The server in use cannot be forgotten. */
    fun forgotten(key: String) = if (key == currentKey) this else copy(records = records.filter { it.key != key }, sessions = sessions - key)
    /** The server no longer takes the kept sign-in; it stays in the list. */
    fun expired(key: String) = if (key == currentKey) this else copy(sessions = sessions - key)
    /** An empty [alias] gives the server its own name back. */
    fun renamed(key: String, alias: String?) = copy(records = records.map { if (it.key == key) it.copy(alias = clean(alias)?.takeIf { name -> name != it.name }) else it })
    fun updated(session: Session) = if (current?.address != session.address) this else copy(current = session, sessions = sessions + (keyOf(currentMode, session.address) to session))

    fun serialize(): String = JSONObject().put("version", 1).put("mode", currentMode).put("current", current?.json())
        .put("servers", JSONArray().apply { records.forEach { put(JSONObject().put("mode", it.mode).put("address", it.address).put("name", it.name).put("kind", it.kind).put("serverId", it.serverId).put("connectedAt", it.connectedAt).put("user", it.user).put("alias", it.alias)) } })
        .put("sessions", JSONObject().apply { sessions.forEach { (key, value) -> put(key, value.json()) } }).toString()

    companion object {
        const val LIMIT = 20
        fun keyOf(mode: String, address: String) = if (mode == ServerRecord.DEDICATED) ServerRecord.DEDICATED else "custom:$address"
        private fun clean(text: String?) = text?.filter { it.code > 31 && it.code !in 127..159 && it.code !in 0x200b..0x200f && it.code !in 0x202a..0x202e && it.code !in 0x2066..0x2069 }?.trim()?.take(80)?.ifEmpty { null }
        /** Anything unreadable is an empty history: the viewer signs in again. */
        fun parse(text: String?): ServerHistory = runCatching {
            val root = JSONObject(text ?: return ServerHistory())
            val records = root.objects("servers").mapNotNull { row ->
                val mode = row.text("mode")?.takeIf { it == ServerRecord.DEDICATED || it == ServerRecord.CUSTOM } ?: return@mapNotNull null
                ServerRecord(mode, row.text("address") ?: return@mapNotNull null, clean(row.text("name")), row.text("kind"), row.text("serverId"), row.number("connectedAt")?.toLong() ?: 0, clean(row.text("user")), clean(row.text("alias")))
            }.distinctBy { it.key }.take(LIMIT)
            val sessions = root.child("sessions")?.let { all -> all.keys().asSequence().mapNotNull { key -> all.child(key)?.let(Session::parse)?.let { key to it } }.toMap() }.orEmpty()
            ServerHistory(root.child("current")?.let(Session::parse), root.text("mode") ?: ServerRecord.CUSTOM, records, sessions)
        }.getOrDefault(ServerHistory())
    }
}
