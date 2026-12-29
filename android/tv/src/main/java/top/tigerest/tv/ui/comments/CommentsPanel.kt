package top.tigerest.tv.ui.comments

import android.view.View
import org.json.JSONObject
import top.tigerest.tv.ui.*

class CommentsPanel private constructor(override val view: View) : Panel {
    override fun close() {}
    companion object { fun of(host: Host, item: JSONObject): CommentsPanel? = null }
}
