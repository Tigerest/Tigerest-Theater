package top.tigerest.theater

import org.json.JSONException
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException
import java.net.UnknownHostException

class DanmakuProblemTest {
    private fun said(action: () -> Unit) = danmakuProblem(runCatching(action).exceptionOrNull()!!, "其他", "没有网络")

    @Test fun theAppsOwnWordsAreShownAsTheyAre() {
        assertEquals("请输入作品名称", said { require(false) { "请输入作品名称" } })
        assertEquals("弹幕服务暂不可用（502）", said { throw IllegalStateException("弹幕服务暂不可用（502）") })
        assertEquals("弹幕文件过大", said { DanmakuParser.parse("x".repeat(16*1024*1024+1)) })
    }

    @Test fun nothingEnglishOrTechnicalReachesTheViewer() {
        assertEquals("其他", said { require(false) })
        assertEquals("其他", said { JSONObject("<html>502 Bad Gateway</html>") })
        assertEquals("其他", said { throw JSONException("弹幕 of type java.lang.String cannot be converted") })
        assertEquals("其他", said { java.net.URI("https://example.org/a b") })
        assertEquals("其他", said { "3a".toInt() })
        assertEquals("其他", said { throw IllegalStateException() })
        assertEquals("其他", said { throw IllegalArgumentException("Expected URL scheme 'http' or 'https' but no scheme was found for 番剧") })
        assertEquals("没有网络", said { throw UnknownHostException("Unable to resolve host \"example.org\"") })
        assertEquals("a file that cannot be read has no network to check", "其他", danmakuProblem(IOException("EACCES"), "其他"))
    }

    @Test fun aRequestAnotherVideoEndedIsNoProblem() = assertNull(said { throw IOException("Canceled") })
}
