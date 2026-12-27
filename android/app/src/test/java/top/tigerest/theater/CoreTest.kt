package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class CoreTest {
 @org.junit.Test fun encodedProxyPathsAndDefaultPortsMatchWebViewOrigins() {
  org.junit.Assert.assertEquals("https://example.test/media%20proxy/",ServerAddress.base("https://example.test/media%20proxy/web/index.html"))
  org.junit.Assert.assertEquals("https://example.test",ServerAddress.origin("https://EXAMPLE.test:443/web/index.html"))
 }
    @Test fun reverseProxyIsPreservedAndCredentialsRejected() {
        assertEquals("https://example.org/emby/", ServerAddress.base(" https://example.org/emby/web/index.html "))
        assertEquals("http://example.org:8096/", ServerAddress.base("example.org:8096"))
        for (url in listOf("file:///tmp/a", "javascript:alert(1)", "https://user:pass@example.org", "https://example.org/#secret")) {
            assertThrows(IllegalArgumentException::class.java) { ServerAddress.base(url) }
        }
    }
    @Test fun theDedicatedServerIsToldByItsChoiceOrByOneOfItsAddresses() {
        // The second is its public address before 2.9.5: such a profile is opened at the new one.
        for (saved in listOf("http://192.168.5.150:8095/", "http://nas.tigerest.top:8095/web/index.html", "https://nas.tigerest.top:18445/")) {
            assertTrue(ServerAddress.isDedicated(saved, "")); assertTrue(ServerAddress.isDedicated(saved, "tigerest"))
            assertFalse(ServerAddress.isDedicated(saved, "custom"))
        }
        assertTrue(ServerAddress.isDedicated("", "tigerest"))
        for (saved in listOf("", "https://media.example/", "http://192.168.5.150:8096/")) assertFalse(ServerAddress.isDedicated(saved, ""))
    }
    @Test fun aServerIsNamedAsItsViewerKnowsIt() {
        val known = """{"version":1,"servers":[{"mode":"custom","address":"https://b.example/","lastConnectedAt":2},{"mode":"custom","address":"https://a.example/jellyfin/","name":"Living room","lastConnectedAt":1}]}"""
        assertEquals("Living room", ServerAddress.name("https://a.example/jellyfin", "custom", known))
        assertEquals("b.example", ServerAddress.name("https://b.example/", "custom", known))
        for (damaged in listOf("", "{}", "[")) assertEquals("192.168.1.9:8096", ServerAddress.name("http://192.168.1.9:8096/emby/", "custom", damaged))
        assertEquals("大河李斯特专属服务器", ServerAddress.name("http://192.168.5.150:8095/", "tigerest", known))
    }
    @Test fun onlyTheStartOfTheWebClientIsAwaited() {
        val saved = "http://media.example:8096/jellyfin/"
        for (url in listOf("http://media.example:8096/jellyfin", "http://media.example:8096/jellyfin/web/", "http://media.example:8096/jellyfin/web/index.html?x=1#/home")) assertTrue(url, ServerAddress.isStartPage(url, saved))
        for (url in listOf("http://media.example:8096/jellyfin/Items/1/Download", "http://media.example:8096/web/index.html", "http://other.example:8096/jellyfin/", "about:blank")) assertFalse(url, ServerAddress.isStartPage(url, saved))
        assertFalse(ServerAddress.isStartPage("http://media.example:8096/", ""))
    }
    @Test fun aPageLostTwiceInAMinuteIsNotOpenedByItself() {
        val losses = PageLosses()
        assertFalse(losses.again(1000)); assertFalse(losses.again(61000)); assertTrue(losses.again(90000)); assertTrue(losses.again(100000))
        assertFalse(losses.again(400000))
    }
    @Test fun replacedSessionRejectsLateEndAndPausePreservesTime() {
        val state = PlaybackState()
        val old = state.begin("old"); val current = state.begin("new")
        assertFalse(state.end(old)); assertTrue(state.active)
        state.update(current, 24.5, true, 1.5)
        assertEquals(24500L, state.positionMs); assertTrue(state.paused)
        assertTrue(state.end(current)); assertFalse(state.active)
    }
    @Test fun danmakuTimelineUsesPlayerTimeAfterSeekAndSourceDelay() {
        val comments = listOf(DanmakuComment(1.0,"first",1,0xffffff),DanmakuComment(5.0,"second",5,0xffffff))
        val timeline = DanmakuTimeline(comments)
        assertEquals(listOf("first"), timeline.visible(2.0,8.0,0.0).map{it.text})
        assertEquals(listOf("first","second"), timeline.visible(6.0,8.0,0.0).map{it.text})
        assertEquals(emptyList<String>(), timeline.visible(0.5,8.0,0.0).map{it.text})
        assertEquals(listOf("first"), timeline.visible(4.0,8.0,2.0).map{it.text})
    }
}
