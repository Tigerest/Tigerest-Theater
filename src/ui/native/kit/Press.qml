import QtQuick
import QtQuick.Templates as T
import Tigerest.Native

// What all buttons do: give way under the finger and spring back, answer Enter as well as Space, show
// a tip after a moment, and the ring for the keyboard.
T.AbstractButton {
    id: press
    property string tip
    property real radius: height / 2
    property real give: .96
    property bool ring: true
    property bool eases: true                      // changes of its opacity take a moment. Not for one that a clock drives: begun anew with every frame it would stand still
    readonly property bool hot: enabled && (hovered || visualFocus)
    // [left, top, right, bottom]: so far beside it a touch still counts, on phones and tablets, where a finger covers more than
    // is drawn. Neighbours share what lies between them, or the one drawn later would have all of it.
    property var reach: null
    signal menuWanted(point at)                    // right button, or the menu key

    focusPolicy: Qt.StrongFocus                    // a click takes it too, as in a browser; the ring is the keyboard's alone
    hoverEnabled: true
    containmentMask: Kit.mobile && reach ? near : null
    scale: down ? give : 1
    opacity: enabled ? 1 : .42
    Accessible.name: text || tip
    Accessible.description: text ? tip : ""

    QtObject { id: near; function contains(at: point): bool { const by = press.reach; return at.x >= -by[0] && at.y >= -by[1] && at.x < press.width + by[2] && at.y < press.height + by[3] } }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus; acceptedButtons: Qt.RightButton; onTapped: point => press.menuWanted(point.position) }
    Keys.onReturnPressed: event => { if (event.isAutoRepeat) return; click() }
    Keys.onEnterPressed: event => { if (event.isAutoRepeat) return; click() }
    Keys.onMenuPressed: menuWanted(Qt.point(width / 2, height / 2))

    Behavior on scale { NumberAnimation { duration: Theme.time(press.down ? 90 : 260, "move"); easing { type: Easing.OutBack; overshoot: press.down ? 0 : 2.2 } } }
    Behavior on opacity { enabled: press.eases; NumberAnimation { duration: Theme.time(Theme.quick) } }

    Timer { interval: 550; running: press.hovered && press.tip.length > 0 && !press.down && !Kit.touchInput && !Ui.busy && !Ui.openMenu; onTriggered: Ui.showTip(press, press.tip) }
    onHoveredChanged: if (!hovered && !Kit.touchInput) Ui.hideTip(press)      // a finger that is lifted leaves it standing, the next touch takes it (Overlay)
    onPressedChanged: if (pressed) Ui.hideTip(press)
    Component.onDestruction: Ui.hideTip(press)

    FocusRing { target: press; shown: press.ring && press.visualFocus; z: 5 }
}
