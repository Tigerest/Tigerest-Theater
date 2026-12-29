package top.tigerest.tv.ui.search

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class SearchScreen(host: Host) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
