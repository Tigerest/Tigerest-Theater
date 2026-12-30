package top.tigerest.tv.ui.report

import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.widget.FrameLayout
import top.tigerest.tv.core.community.FaultSubject
import top.tigerest.tv.ui.*
import top.tigerest.tv.ui.player.SidePanel

/** The report, or the list of the viewer's own, on a page of its own: opened from the settings. */
class ReportScreen(host: Host, private val own: Boolean) : Screen(host) {
    private lateinit var panel: SidePanel
    private var gone = false
    override fun create(): View {
        panel = SidePanel(context) { if (!gone) host.close() }
        panel.show(if (own) ReportFlow.own(host, panel) else ReportFlow(host, panel, FaultSubject(null)).start())
        return FrameLayout(context).apply { setBackgroundColor(Look.GROUND); addView(panel, frame(context.dp(600), MATCH, Gravity.CENTER_HORIZONTAL)) }
    }
    override fun shown(first: Boolean) { panel.requestFocus() }
    override fun closed() { gone = true; panel.drop() }
    override fun back(): Boolean { if (!panel.open) return false; panel.pop(); return true }
    override fun key(event: KeyEvent): Boolean = event.action == KeyEvent.ACTION_DOWN && panel.open && panel.key(event)
}
