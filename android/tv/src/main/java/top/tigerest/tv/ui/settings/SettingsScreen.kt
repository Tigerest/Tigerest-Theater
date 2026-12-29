package top.tigerest.tv.ui.settings

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class SettingsScreen(host: Host) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
