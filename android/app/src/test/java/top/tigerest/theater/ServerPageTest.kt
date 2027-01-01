package top.tigerest.theater

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ServerPageTest {
    @Test fun onlyAPlainNoCountsAsAnEmptyPage() {
        assertTrue(ServerPage.empty("false"))
        // A page that is gone by the time it is asked says nothing of the server.
        for(answer in listOf("true","null","",null)) assertFalse(ServerPage.empty(answer))
    }
    @Test fun aServerInTroubleIsNotOneThatKeepsItsPageShut() {
        for(status in listOf(403,404,410)) assertTrue(ServerPage.shut(status))
        for(status in listOf(401,407,408,429,500,502,503,504)) assertFalse(ServerPage.shut(status))
        assertTrue(ServerPage.shut("net::ERR_EMPTY_RESPONSE"))
        for(error in listOf("net::ERR_CONNECTION_REFUSED","net::ERR_TIMED_OUT","",null)) assertFalse(ServerPage.shut(error))
    }
}
