package top.tigerest.tv.ui.anime

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class AnimeWallScreen(host: Host, private val library: JSONObject) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
