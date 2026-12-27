package top.tigerest.theater

import okhttp3.Call
import okhttp3.Connection
import okhttp3.EventListener
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.json.JSONObject
import java.io.IOException
import java.net.NetworkInterface
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException

/** Asks an address whether an Emby or Jellyfin server is there. The chooser shows the texts and goes on with 。请检查地址… */
object ServerCheck {
    private const val WHO = "System/Info/Public"
    private const val NOT_ONE = "这个地址上没有 Emby 或 Jellyfin 服务器"
    private val http = OkHttpClient.Builder().connectTimeout(8,TimeUnit.SECONDS).readTimeout(12,TimeUnit.SECONDS).followRedirects(false).build()

    /** The base address of the server there: the one given, or its https one if that is where the same host sends http. */
    fun address(input: String): String {
        val base = ServerAddress.base(input)
        return ask(base)?.also(::ask) ?: base
    }

    /** Null once the server has said who it is, otherwise the https address its host sends to. */
    private fun ask(base: String): String? = try {
        http.newCall(Request.Builder().url(base+WHO).build()).execute().use { response ->
            if(response.isRedirect) {
                val asked = response.request.url; val location = response.header("Location"); val target = location?.let(asked::resolve)
                requireNotNull(secured(asked,location)) { if(!asked.isHttps && target?.isHttps == true && target.host == asked.host) "这个服务器要用 https:// 开头的地址" else "这个地址会转到别处，请填写服务器自己的地址" }
            }
            else { require(response.isSuccessful) { refusal(response.code) }; identify(response); null }
        }
    } catch(error: SSLException) { throw IllegalArgumentException("没有建立安全连接，服务器的证书可能无效",error) }
    catch(error: IOException) { throw IllegalArgumentException("无法连接 Emby 或 Jellyfin 服务器",error) }

    /** The base address a redirect names, if it is the https one of the host that was asked. */
    fun secured(asked: HttpUrl,location: String?): String? {
        val target = location?.let(asked::resolve) ?: return null
        if(asked.isHttps || !target.isHttps || target.host != asked.host || !target.encodedPath.endsWith("/$WHO",ignoreCase = true)) return null
        return target.newBuilder().encodedPath(target.encodedPath.dropLast(WHO.length)).query(null).fragment(null).build().toString()
    }
    private fun identify(response: Response) {
        val info = runCatching { JSONObject(response.peekBody(64*1024).string()) }.getOrNull()
        require(info != null && (info.has("Id") || info.has("Version"))) { NOT_ONE }
    }
    private fun refusal(code: Int) = when(code) {
        401, 403 -> "服务器不允许访问（$code）"
        404 -> "$NOT_ONE（404）"
        in 500..599 -> "服务器暂时出错（$code）"
        else -> "服务器的回应不对（$code）"
    }

    /** The dedicated server's address for where the device is, as the chooser finds it. At its home that is the one there, if it answers. */
    fun dedicated() = if(atHome() && reaches(ServerAddress.DEDICATED_HOME,2000)) ServerAddress.DEDICATED_HOME else ServerAddress.DEDICATED_PUBLIC
    fun atHome() = runCatching { NetworkInterface.getNetworkInterfaces().toList().any { item -> item.interfaceAddresses.any { it.address?.hostAddress?.startsWith("192.168.5.") == true } } }.getOrDefault(false)

    /** Whether something answers at the address at all. Whatever it says, or how long it takes to say it, is for the page. */
    fun reaches(address: String,milliseconds: Long): Boolean {
        var connected = false
        val client = http.newBuilder().connectTimeout(milliseconds,TimeUnit.MILLISECONDS).eventListener(object: EventListener() {
            override fun secureConnectStart(call: Call) { connected = true; call.cancel() }
            override fun connectionAcquired(call: Call,connection: Connection) { connected = true; call.cancel() }
        }).build()
        return try { client.newCall(Request.Builder().url(ServerAddress.base(address)+WHO).build()).execute().close(); true } catch(_: Exception) { connected }
    }
}
