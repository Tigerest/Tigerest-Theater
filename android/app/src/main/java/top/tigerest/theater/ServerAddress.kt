package top.tigerest.theater

import org.json.JSONObject
import java.net.URI

object ServerAddress {
    fun base(input: String): String {
        val text = input.trim()
        require(text.isNotEmpty()) { "请填写服务器地址" }
        val uri = try { URI(if (text.contains("://")) text else "http://$text") } catch (_: Exception) { throw IllegalArgumentException("服务器地址格式错误") }
        val scheme = uri.scheme?.lowercase()
        require(scheme in listOf("http", "https") && !uri.host.isNullOrEmpty() && uri.rawUserInfo == null && uri.rawQuery == null && uri.rawFragment == null) { "请使用不含账号、密码和查询参数的 HTTP(S) 地址" }
        require(uri.port in -1..65535 && uri.port != 0) { "端口无效" }
        val path = (uri.rawPath ?: "").replace(Regex("/web(?:/index\\.html)?/?$"), "").trimEnd('/') + "/"
        val port = if(uri.port == -1 || scheme == "https" && uri.port == 443 || scheme == "http" && uri.port == 80) "" else ":${uri.port}"
        return URI("$scheme://${uri.host.lowercase()}$port$path").toASCIIString()
    }
    fun origin(input: String): String {
        val uri = URI(base(input))
        return "${uri.scheme}://${uri.rawAuthority}"
    }
    // A debug intent once wrote a loopback URL without a chooser decision.
    // A deliberately selected custom server, including a local proxy, is valid.
    fun isOrphanedFixture(saved: String, mode: String): Boolean {
        if (saved.isBlank() || mode.isNotBlank()) return false
        val host = runCatching { URI(base(saved)).host }.getOrNull() ?: return false
        return host == "localhost" || host == "127.0.0.1" || host == "[::1]"
    }

    /** The dedicated server at its home, and from everywhere else. */
    const val DEDICATED_HOME = "http://192.168.5.150:8095/"
    const val DEDICATED_PUBLIC = "https://nas.tigerest.top:18445/"
    // The last one was its public address before 2.9.5.
    private val dedicated = setOf(origin(DEDICATED_HOME), origin(DEDICATED_PUBLIC), "http://nas.tigerest.top:8095")
    /** A profile from before the choice had a name is told by its address. */
    fun isDedicated(saved: String, mode: String) = mode == "tigerest" || mode.isBlank() && runCatching { origin(saved) }.getOrNull() in dedicated

    /** Whether [url] is the page a server's web client starts with, and not a file or another page of the same host. */
    fun isStartPage(url: String, saved: String) = runCatching { base(url.substringBefore('?').substringBefore('#')) == base(saved) }.getOrDefault(false)

    /** What the viewer knows the server by: the name it gave itself, or its host. [known] is main.knownServers, see native/serverHistory.js. */
    fun name(saved: String, mode: String, known: String): String {
        if (isDedicated(saved, mode)) return "大河李斯特专属服务器"
        val base = base(saved)
        val named = runCatching {
            val servers = JSONObject(known).getJSONArray("servers")
            (0 until servers.length()).map(servers::getJSONObject).first { base(it.getString("address")) == base }.optString("name")
        }.getOrDefault("")
        return named.ifBlank { URI(base).rawAuthority }
    }
}
