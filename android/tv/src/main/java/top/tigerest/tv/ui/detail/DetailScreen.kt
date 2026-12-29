package top.tigerest.tv.ui.detail

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class DetailScreen(host: Host, private val item: JSONObject) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
