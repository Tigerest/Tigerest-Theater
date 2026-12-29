package top.tigerest.tv.ui.player

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class PlayerScreen(host: Host, private val request: PlayRequest) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
