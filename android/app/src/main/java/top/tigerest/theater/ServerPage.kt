package top.tigerest.theater

/** Many a shared server answers its interface only and keeps its web page shut, which this app still needs. The chooser has the words for it (native/find-webclient.js). */
object ServerPage {
    /** For the chooser: the server just chosen has no page, or the one in use has none. */
    const val NONE = "no-page"
    const val NONE_HERE = "no-page-here"
    /** Whether there is a page: those of Emby and Jellyfin are made by scripts, and one that only leads on may still get there. The desktop asks the same (webview.qml). */
    const val ASK = "Boolean(document.scripts.length || document.querySelector('meta[http-equiv=refresh i], iframe, frame'))"
    fun empty(answer: String?) = answer == "false"
    /** Kept shut, by what the server says for its page a moment after its interface has answered. Anything else may pass. */
    fun shut(status: Int) = status == 403 || status == 404 || status == 410
    fun shut(error: CharSequence?) = error?.contains("ERR_EMPTY_RESPONSE") == true
}
