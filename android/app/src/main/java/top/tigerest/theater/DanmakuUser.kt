package top.tigerest.theater
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

/**
 * Who has signed in to the comments. The requests for danmaku to our own service name them, so its records can say who
 * asked; nobody else hears of it, and it is written down nowhere here. Danmaku are there for everybody: when the session
 * is not accepted, the same is asked for once more without it.
 */
class DanmakuUser(private val now: () -> Long = System::currentTimeMillis) {
    private var token = ""
    private var until = 0L
    private var restsUntil = 0L
    /** until: ms since 1970. An empty token: nobody. */
    @Synchronized fun set(token: String,until: Long) {
        this.token = if(token.matches(Regex("[A-Za-z0-9._~+/-]{1,4000}={0,2}"))) token else ""
        this.until = until; restsUntil = 0
    }
    @Synchronized fun current(): String? = token.takeIf { it.isNotEmpty() && now() < until && now() >= restsUntil }
    /** Only for requests to our own service. */
    fun execute(client: OkHttpClient,request: Request): Response {
        val user = current() ?: return client.newCall(request).execute()
        // A header of ours would go along to wherever the answer points: with the user in it a request goes nowhere else.
        val here = if(client.followRedirects || client.followSslRedirects) client.newBuilder().followRedirects(false).followSslRedirects(false).build() else client
        val first = here.newCall(request.newBuilder().header(HEADER,user).build()).execute()
        val reason = refusal(first) ?: return first
        first.close()
        val second = client.newCall(request).execute()
        // Refused either way: that was about something else.
        if(refusal(second) == null) synchronized(this) {
            if(token == user) { if(reason == UNAVAILABLE) restsUntil = now()+60_000 else token = "" }
        }
        return second
    }
    private fun refusal(response: Response): String? {
        if(response.code != 401 && response.code != 503) return null
        val name = runCatching { Regex("\"errorCode\"\\s*:\\s*\"(AUTH_[A-Z]+)\"").find(response.peekBody(65_536).string())?.groupValues?.get(1) }.getOrNull()
        return if(name == UNAVAILABLE) name else if(response.code == 401) "AUTH_INVALID" else null
    }
    companion object {
        const val HEADER = "X-Tigerest-User-Token"
        private const val UNAVAILABLE = "AUTH_UNAVAILABLE"
    }
}
