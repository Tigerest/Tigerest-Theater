package top.tigerest.tv.core.community

import org.json.JSONObject
import top.tigerest.tv.core.*
import java.time.OffsetDateTime

/** PRIVATE: the discussion of the one server the service knows, read only by now. PUBLIC: the one for everybody. */
enum class CommunityChannel { PRIVATE, PUBLIC }

/** What the service refused, in words for the viewer. */
class CommunityException(val code: String, val status: Int = 0, /** Seconds. */ val retryAfter: Long = 0) : Exception(words(code, status, retryAfter)) {
    /** The viewer has to sign in before anything else can be done. */
    val needsLogin get() = code in setOf("LOGIN_REQUIRED", "AUTH_REQUIRED", "AUTH_INVALID", "DELETION_UNKNOWN")
    val needsTerms get() = code == "TERMS_NOT_ACCEPTED" || code == "TERMS_OUTDATED"
    companion object {
        private fun words(code: String, status: Int, retryAfter: Long) = if (status == 429) "操作过于频繁，请等待 $retryAfter 秒后重试。" else when (code) {
            "LOGIN_REQUIRED" -> "请先登录评论账号。"
            "AUTH_REQUIRED" -> "请重新登录评论账号。"
            "AUTH_INVALID" -> "评论登录已失效，请重新登录。"
            "LOGIN_REFUSED" -> "评论账号或密码不对。"
            "SERVER_NOT_ALLOWED" -> "此服务器未开放专属评论，请使用公共评论。"
            "MEDIA_ORDER_UNSUPPORTED" -> "这一集的季集编号不明确，不能单独评论。想发言请到「作品评论」。"
            "MEDIA_IDENTITY_UNAVAILABLE" -> "这部作品缺少可靠的 TMDB 信息，暂时不能发表评论。"
            "USER_MUTED" -> "你已被禁言，暂时无法发言。"
            "NOT_FOUND" -> "评论不可见或已删除，请刷新。"
            "TARGET_DELETED" -> "回复目标已删除，请重新选择。"
            "INVALID_REQUEST" -> "内容或媒体信息无效，请检查后重试。"
            "AUTH_UNAVAILABLE" -> "评论身份服务暂不可用，请稍后重试。"
            "NETWORK_UNAVAILABLE" -> "评论服务暂不可用，请稍后重试。"
            "PASSWORD_LOGIN_UNAVAILABLE" -> "此评论账号使用 Emby 登录。"
            "REGISTRATION_DISABLED" -> "评论账号注册暂未开放。"
            "TERMS_NOT_ACCEPTED" -> "发言前请先阅读并同意使用条款。"
            "TERMS_OUTDATED" -> "使用条款已更新，请重新阅读并同意。"
            "CANNOT_FLAG_SELF" -> "不能举报自己的评论。"
            "CANNOT_BLOCK_SELF" -> "不能屏蔽自己。"
            "BLOCK_LIMIT" -> "屏蔽名单已满，请先解除部分屏蔽。"
            "CONTENT_REJECTED" -> "内容不符合社区规则，请修改后再试。"
            "COMMENT_API_RETIRED" -> "旧的专属评论只能查看。想发言请到「公共评论」。"
            "COMMUNITY_LEFT" -> "你已注销评论身份，需要时可以重新加入。"
            "DELETION_WRONG_PASSWORD" -> "密码不正确，评论账号没有注销。"
            "DELETION_UNKNOWN" -> "暂时无法确认评论账号是否已注销，请稍后查看，不要重复提交。"
            "IDEMPOTENCY_CONFLICT" -> "提交内容已变更，请重新发起。"
            else -> "评论操作失败，请稍后重试。"
        }
    }
}

/** A sign-in to the public discussion. [kind]: "emby" was exchanged for the trusted server's session, "password" is an account of its own. */
data class CommunityCredentials(val accessToken: String, val refreshToken: String, val expiresAt: String, val refreshExpiresAt: String, val author: JSONObject, val kind: String) {
    fun json(): String = JSONObject().put("accessToken", accessToken).put("refreshToken", refreshToken).put("tokenType", "Bearer").put("expiresAt", expiresAt)
        .put("refreshExpiresAt", refreshExpiresAt).put("author", author).put("kind", kind).toString()
    /** Never the tokens. */
    override fun toString() = "CommunityCredentials($kind)"
    companion object {
        private val TOKEN = Regex("[A-Za-z0-9._~+/-]{1,4000}={0,2}")
        /** null for anything that cannot be used as a sign-in. */
        fun parse(value: JSONObject, kind: String? = value.text("kind")): CommunityCredentials? {
            val access = value.text("accessToken") ?: return null; val refresh = value.text("refreshToken") ?: return null; val author = value.child("author") ?: return null
            val expires = value.text("expiresAt") ?: return null; val refreshExpires = value.text("refreshExpiresAt") ?: return null
            if (kind == null || value.text("tokenType") != "Bearer" || !TOKEN.matches(access) || !TOKEN.matches(refresh) || time(expires) == 0L || time(refreshExpires) == 0L || author.text("id") == null || author.text("name") == null) return null
            return CommunityCredentials(access, refresh, expires, refreshExpires, author, kind)
        }
        /** Milliseconds since 1970; 0 for what is no date. */
        fun time(value: String?): Long = runCatching { OffsetDateTime.parse(value).toInstant().toEpochMilli() }.getOrDefault(0)
    }
}

/** Keeps the sign-in between two starts; the text is a secret. */
interface CommunityTokenStore {
    suspend fun read(): String?
    /** null removes it. */
    suspend fun write(text: String?)
}
