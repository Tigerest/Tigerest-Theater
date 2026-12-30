package top.tigerest.theater

import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Connection
import okhttp3.ConnectionPool
import okhttp3.EventListener
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.json.JSONObject
import java.io.IOException
import java.net.NetworkInterface
import java.net.URI
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException
import kotlin.coroutines.resume

/** Asks an address whether an Emby or Jellyfin server is there. The chooser shows the texts and goes on with 。请检查地址… */
object ServerCheck {
    private const val WHO = "System/Info/Public"
    private const val NOT_ONE = "这个地址上没有 Emby 或 Jellyfin 服务器"
    private val http = OkHttpClient.Builder().connectTimeout(8,TimeUnit.SECONDS).readTimeout(12,TimeUnit.SECONDS).followRedirects(false).trustingNoSilence().build()
    /** Keeps no connection. An old one to a server that is gone still looks good: as an answer it would be wrong, and a question over it is lost. */
    private val fresh = http.newBuilder().connectionPool(ConnectionPool(0,1,TimeUnit.SECONDS)).build()

    /** The base address of the server there: the one given, or its https one if that is where the same host sends http. */
    fun address(input: String) = address(input,http)
    private fun address(input: String,client: OkHttpClient): String {
        val base = ServerAddress.base(input)
        return ask(base,client)?.also { ask(it,client) } ?: base
    }
    /**
     * The same with a second question three seconds after the first where nobody answered: a router that began with an old
     * address of the server has the right one by then. [wanted]: whether anybody still waits for it.
     */
    fun find(input: String,wanted: () -> Boolean = { true }): String {
        val began = System.nanoTime(); fun gone() = (System.nanoTime()-began)/1_000_000
        fun within(milliseconds: Long) = address(input,http.newBuilder().connectTimeout(milliseconds,TimeUnit.MILLISECONDS).build())
        return try { within(Schedule.ASK_AGAIN_MS) } catch(error: IllegalArgumentException) {
            if(!Repeats.unanswered(error) || gone() >= Schedule.ROUND_MS || !online(input)) throw error
            Thread.sleep(maxOf(0,Schedule.ASK_AGAIN_MS-gone()))
            if(!wanted()) throw error
            within(Schedule.ROUND_MS-Schedule.ASK_AGAIN_MS)
        }
    }

    /** Null once the server has said who it is, otherwise the https address its host sends to. */
    private fun ask(base: String,client: OkHttpClient): String? = try {
        client.newCall(Request.Builder().url(base+WHO).build()).execute().use { response ->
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
        val client = fresh.newBuilder().connectTimeout(milliseconds,TimeUnit.MILLISECONDS).eventListener(object: EventListener() {
            override fun secureConnectStart(call: Call) { connected = true; call.cancel() }
            override fun connectionAcquired(call: Call,connection: Connection) { connected = true; call.cancel() }
        }).build()
        return try { client.newCall(Request.Builder().url(ServerAddress.base(address)+WHO).build()).execute().close(); true } catch(_: Exception) { connected }
    }
    /** Whether the server says anything within [milliseconds], be it an error or a certificate: then it is there, and whoever wanted something of it asks again. */
    suspend fun answers(address: String,milliseconds: Long): Boolean = suspendCancellableCoroutine { waiting ->
        // A server behind a tunnel that has to wake up takes seconds to accept. With time to spare it gets them, but for what a second address needs.
        val connect = minOf(milliseconds,maxOf(Schedule.CONNECT_MS,milliseconds-Schedule.CONNECT_MS))
        val client = fresh.newBuilder().connectTimeout(connect,TimeUnit.MILLISECONDS).callTimeout(milliseconds,TimeUnit.MILLISECONDS).build()
        val call = client.newCall(Request.Builder().url(ServerAddress.base(address)+WHO).build())
        waiting.invokeOnCancellation { call.cancel() }
        call.enqueue(object: Callback {
            override fun onFailure(call: Call,e: IOException) = waiting.resume(!Repeats.unanswered(e))
            override fun onResponse(call: Call,response: Response) { response.close(); waiting.resume(true) }
        })
    }
    /** Whether the device is on any network, as far as [address] needs one. A hotspot of its own counts: the server may be on it. */
    fun online(address: String): Boolean = runCatching {
        URI(ServerAddress.base(address)).host.let { it == "localhost" || it == "[::1]" || it.startsWith("127.") } ||
            NetworkInterface.getNetworkInterfaces().toList().any { item -> item.isUp && !item.isLoopback && item.interfaceAddresses.any { it.address?.isLinkLocalAddress == false } }
    }.getOrDefault(true)
}
