package top.tigerest.tv.ui.login

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import top.tigerest.theater.Repeats
import top.tigerest.theater.ServerAddress
import top.tigerest.theater.ServerCheck
import top.tigerest.tv.core.EmbyClient
import top.tigerest.tv.core.ServerException
import top.tigerest.tv.core.ServerInfo
import top.tigerest.tv.core.ServerRecord
import top.tigerest.tv.core.Session
import kotlin.coroutines.coroutineContext

/** Why there is no sign-in, in words for the viewer, and the field of the form it is about. [unanswered]: a mere question got no answer, which may be asked again; never set once a password was sent. */
class SignInProblem(message: String, val field: Field, cause: Throwable? = null, val unanswered: Boolean = false) : Exception(message, cause) {
    enum class Field { NONE, ADDRESS, USER, PASSWORD }
}
/** The kept sign-in of a server is no longer good: its password is needed. */
class PasswordNeeded(message: String) : Exception(message)

/**
 * Signing in to a server, and going back to one that is still signed in. Nothing is kept here: a session is handed out
 * only after the server showed its libraries for it, so a failed or cancelled attempt leaves the user in use alone.
 */
class SignIn(private val deviceId: String, private val dedicated: () -> String = ServerCheck::dedicated) {
    class Found(val address: String, val info: ServerInfo)

    /** Who answers at [input], or at the dedicated server's address for where the television is. */
    suspend fun find(mode: String, input: String): Found {
        val field = if (mode == ServerRecord.DEDICATED) SignInProblem.Field.NONE else SignInProblem.Field.ADDRESS
        try {
            val address = withContext(Dispatchers.IO) { ServerCheck.address(where(mode, input)) }
            return Found(address, EmbyClient.info(address))
        } catch (error: IllegalArgumentException) {
            coroutineContext.ensureActive(); val away = Repeats.unanswered(error)
            throw SignInProblem(if (away) Repeats.NO_ANSWER else error.message ?: "服务器地址格式错误", field, error, away)
        } catch (error: ServerException) { throw SignInProblem(error.message!!, field, error, error.unanswered) }
    }
    private fun where(mode: String, input: String) = if (mode == ServerRecord.DEDICATED) dedicated() else input
    /** Whether anybody is there by now: a question without a user, a password or a key. */
    suspend fun answers(mode: String, input: String, milliseconds: Long) = ServerCheck.answers(withContext(Dispatchers.IO) { where(mode, input) }, milliseconds)

    suspend fun signIn(mode: String, address: String, user: String, password: String): Pair<Session, ServerInfo> {
        if (mode != ServerRecord.DEDICATED) checked(address)
        if (user.isBlank()) throw SignInProblem("请输入用户名", SignInProblem.Field.USER)
        val found = find(mode, address)
        try {
            val session = EmbyClient.login(found.address, user, password, deviceId, found.info)
            EmbyClient(session).libraries()
            return session to found.info
        } catch (error: ServerException) { throw SignInProblem(error.message!!, if (error.signedOut) SignInProblem.Field.PASSWORD else SignInProblem.Field.NONE, error) }
    }

    /** Back to [session], kept from before. The key goes only to the server that gave it, wherever the address leads by now. */
    suspend fun resume(record: ServerRecord, session: Session): Pair<Session, ServerInfo> {
        val found = find(record.mode, record.address)
        if (session.serverId != null && found.info.id != null && session.serverId != found.info.id) throw PasswordNeeded("这个地址上现在是另一台服务器，请重新登录")
        val again = session.copy(address = found.address, serverId = found.info.id ?: session.serverId, kind = found.info.kind, version = found.info.version)
        try { EmbyClient(again).libraries() } catch (error: ServerException) {
            if (error.signedOut) throw PasswordNeeded("登录已失效，请重新输入密码")
            throw SignInProblem(error.message!!, SignInProblem.Field.NONE, error, error.unanswered)
        }
        return again to found.info
    }

    companion object {
        /** The address in the form it is kept in. */
        fun checked(input: String): String = try { ServerAddress.base(input) } catch (error: IllegalArgumentException) { throw SignInProblem(error.message ?: "服务器地址格式错误", SignInProblem.Field.ADDRESS, error) }
    }
}
