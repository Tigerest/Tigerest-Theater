package top.tigerest.tv.ui

import android.os.SystemClock
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import top.tigerest.theater.DiagnosticsLog
import top.tigerest.theater.Repeats
import top.tigerest.theater.ServerCheck

/**
 * [Repeats] for this page. [tell] puts words where the page says that the server does not answer, [load] reads what is
 * missing. The page says when it is seen: [Repeats.watch] in shown, hidden and background. [known]: the server's address as it
 * is kept, by default that of the server in use; [address]: where it is to be asked, when that has to be found out first.
 */
internal fun Screen.repeats(tell: (String) -> Unit, known: () -> String? = { model.client.value?.session?.address }, address: suspend () -> String? = { known() }, load: () -> Unit) = Repeats(
    scope, { model.schedule(known().orEmpty()) }, { limit -> address()?.let { ServerCheck.answers(it, limit) } == true }, load, { tell(it.text) },
    { withContext(Dispatchers.IO) { known()?.let(ServerCheck::online) != false } }, SystemClock::elapsedRealtime, { DiagnosticsLog.app.record("info", it) },
)
