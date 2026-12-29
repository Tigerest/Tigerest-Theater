package top.tigerest.tv.ui.home

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class HomeScreen(host: Host) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
