package top.tigerest.tv.ui.browse

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class LibraryScreen(host: Host, private val library: JSONObject) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
class FolderScreen(host: Host, private val folder: JSONObject) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
class FavoritesScreen(host: Host) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
