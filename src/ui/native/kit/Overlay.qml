import QtQuick
import Tigerest.Native

// Over everything of the stage: menus are made in here, the tip and the notices are its own.
Item {
    id: overlay
    readonly property string text: text.text       // of the last notice
    readonly property rect tipAt: Qt.rect(tip.x, tip.y, tip.width, tip.height)

    // ---- A tip under (or over) what the pointer rests on
    Item {
        id: tip
        readonly property Item on: Ui.tipFor
        property string said
        property rect place: Qt.rect(0, 0, 0, 0)
        readonly property real most: Math.min(340, overlay.width - 36)      // of the words: with their margins it stays 8 off both sides
        z: 90
        visible: opacity > 0
        width: Math.min(most, words.implicitWidth) + 20; height: words.implicitHeight + 13
        opacity: on ? 1 : 0
        x: Math.round(Math.max(8, Math.min(place.x + place.width / 2 - width / 2, overlay.width - width - 8)))
        y: Math.round(place.y + place.height + 9 + height > overlay.height ? place.y - height - 9 : place.y + place.height + 9)
        onOnChanged: if (on) { place = overlay.mapFromItem(on, 0, 0, on.width, on.height); said = Ui.tipText }
        Behavior on opacity { NumberAnimation { duration: Theme.time(130) } }
        Rectangle { anchors.fill: parent; radius: 8; color: "#f22a303d"; border { width: 1; color: "#1fffffff" } }
        Label { id: words; anchors.centerIn: parent; width: Math.min(tip.most, implicitWidth); text: tip.said; font.pixelSize: 12; wrapMode: Text.Wrap; color: Theme.link }
    }
    // A finger rests on nothing: a tip it asked for goes with the next press, wherever that is (its own button sees to itself), when
    // the mouse is taken instead, with another width of the window, and when something covers the pages.
    PointHandler {
        enabled: tip.on !== null
        onActiveChanged: if (active && tip.on && !tip.on.contains(tip.on.mapFromItem(overlay, point.position))) Ui.hideTip()
    }
    onWidthChanged: Ui.hideTip()
    Connections { target: Ui; function onBusyChanged() { if (Ui.busy) Ui.hideTip() } }
    Connections { target: Kit; function onTouchInputChanged() { if (!Kit.touchInput) Ui.hideTip() } }

    // ---- What just happened, for a moment at the foot of the page
    Item {
        id: notice
        objectName: "notice"
        property string action
        property var acted: null
        property bool up: false
        z: 110
        anchors.horizontalCenter: parent.horizontalCenter
        y: overlay.height - height - (Theme.narrow ? 14 : 34) - Theme.foot
        width: Math.min(row.implicitWidth + 36 + (notice.action.length ? -8 : 0), overlay.width - 32); height: row.height + 12
        opacity: up ? 1 : 0
        visible: opacity > 0
        transform: Translate { y: notice.up ? 0 : 18; Behavior on y { NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
        Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text.text
        HoverHandler { id: over; blocking: true; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }      // a finger that slides off is not told of on a page at rest
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = false }      // not what is under it
        Picture { anchors.fill: parent; radius: 23; color: "#f5262c38"; line: "#1fffffff"; shadow: "#80000000"; shadowBlur: 40; shadowAt: Qt.point(0, 12) }
        Row {
            id: row
            anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
            spacing: 12
            // What is longer than the window is wide goes on below, three lines at most: a message of the web page may be a long one.
            Item {
                width: text.width; height: Math.max(34, text.implicitHeight + 14)
                Label { id: text; width: Math.min(implicitWidth, overlay.width - (notice.action.length ? 80 + button.implicitWidth : 68)); anchors.verticalCenter: parent.verticalCenter; wrapMode: Text.Wrap; maximumLineCount: 3 }
            }
            Pill { id: button; objectName: "notice-action"; visible: notice.action.length > 0; anchors.verticalCenter: parent.verticalCenter; height: 34; look: "quiet"; text: notice.action; onClicked: { notice.up = false; if (notice.acted) notice.acted() } }
        }
        Timer { id: away; interval: (notice.action.length ? 6000 : 3200) + 1200 * (Math.max(1, text.lineCount) - 1); running: notice.up && !over.hovered; onTriggered: notice.up = false }
        Connections {
            target: Ui
            function onSaid(words, action, acted) { text.text = words; notice.action = action; notice.acted = acted; notice.up = true; if (!over.hovered) away.restart() }
        }
    }
}
