package top.tigerest.tv.ui

import android.app.Activity
import android.view.KeyEvent
import android.view.View
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.json.JSONObject
import top.tigerest.tv.AppModel

/** A page. The activity keeps them on a stack: a covered page keeps its views and its place, and gets its focus back. */
abstract class Screen(val host: Host) {
    val model: AppModel get() = host.model
    val context: Activity get() = host.activity
    /** Ends when the page leaves the stack. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val view: View by lazy { create() }
    protected abstract fun create(): View
    /** The page is on top, for the first time or again. The host has already put the focus back where it was. */
    open fun shown(first: Boolean) {}
    /** Another page or another app is on top now. */
    open fun hidden() {}
    /** The page left the stack: end everything of it. */
    open fun closed() {}
    /** Back was pressed; true when the page itself had something to close. */
    open fun back(): Boolean = false
    /** Keys before any view sees them. Back does not come here. */
    open fun key(event: KeyEvent): Boolean = false
    /** The app goes to the background or comes back while this page is on top. */
    open fun background(on: Boolean) {}
    /** The page comes over the one it was opened from, which can be seen below it until [Host.covered]. */
    open val comesOver = false
    /** How black the screen is because of this page: the page below comes out of that when this one goes. */
    open val darkness = 0f
    internal fun end() { closed(); scope.cancel() }
}

interface Host {
    val activity: Activity
    val model: AppModel
    fun open(screen: Screen)
    /** [screen], which came over another page, hides it now. */
    fun covered(screen: Screen)
    /** Puts [screen] in the place of the page on top. */
    fun replace(screen: Screen)
    /** Leaves the page on top. */
    fun close()
    /** Leaves everything above the home page. */
    fun home()
    /** A line over the page for a few seconds. */
    fun notice(text: String)
    /** A list to choose from, over the page. [onPick] gets the index; back closes it without a choice. */
    fun choose(title: String, options: List<Option>, selected: Int = -1, onPick: (Int) -> Unit)
    fun confirm(title: String, text: String, yes: String, no: String = "取消", onYes: () -> Unit)
}
data class Option(val title: String, val note: String? = null, val enabled: Boolean = true, /** In force as well as the selected one: a list may hold two choices in one. */ val marked: Boolean = false)

/** What the player is asked to play. */
data class PlayRequest(
    val item: JSONObject,
    /** From where it was stopped, else from the beginning. */
    val resume: Boolean = true,
    /** Another version of the same work (MediaSources). */
    val sourceId: String? = null,
)
