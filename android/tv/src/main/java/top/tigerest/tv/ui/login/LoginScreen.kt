package top.tigerest.tv.ui.login

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class LoginScreen(host: Host, private val canLeave: Boolean) : Screen(host) { override fun create(): View = context.label("…", 20).apply { isFocusable = true } }
