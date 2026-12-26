import QtQuick
import QtQuick.Templates as T
import "../kit"

// One choice of a facet: its name, and how many works it leaves. `lone`: it is the only one chosen of its
// facet, and the facet's own mark lies under it.
T.AbstractButton {
    id: option
    property var modelData: ({})
    property int index: 0
    property bool cell: false                      // years, quarters, days: a box with the number below
    property bool lone: false
    readonly property bool on: modelData.on === true
    readonly property bool counted: modelData.count >= 0
    readonly property bool none: !on && modelData.count === 0
    readonly property bool hot: hovered || visualFocus
    readonly property real radius: 6
    signal picked()

    objectName: "option-" + modelData.name
    text: modelData.label || ""
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    scale: down ? .96 : 1
    onClicked: picked()
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click() }
    Accessible.role: Accessible.CheckBox
    Accessible.name: text + (modelData.hint ? "，" + modelData.hint : "") + (counted ? "，" + modelData.count + " 部" : "")
    Accessible.checked: on
    Behavior on scale { NumberAnimation { duration: Theme.time(option.down ? 80 : 240, "move"); easing { type: Easing.OutBack; overshoot: 1.6 } } }
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Item {
        Rectangle {
            anchors.fill: parent; radius: option.radius
            color: option.hot ? "#1cffffff" : option.cell ? "#0dffffff" : "#00ffffff"
            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
        }
        Rectangle {
            anchors.fill: parent; radius: option.radius
            color: Theme.fade(Theme.accent, .16)
            opacity: option.on && !option.lone ? 1 : 0; visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
            Rectangle { visible: !option.cell; width: 3; height: 14; radius: 1.5; color: Theme.accent; x: 0; anchors.verticalCenter: parent.verticalCenter }
        }
        FocusRing { target: option; around: 0 }
    }
    contentItem: Item {
        opacity: option.none ? .38 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }
        Label {
            id: name
            readonly property real most: option.cell ? parent.width - 6 : parent.width - 10 - 9 - many.implicitWidth - 6
            x: option.cell ? Math.round((parent.width - width) / 2) : 10
            y: option.cell && option.counted ? 4 : 0; height: option.cell && option.counted ? 18 : parent.height
            width: Math.min(implicitWidth, most)
            text: option.text
            font.pixelSize: Theme.size.small
            color: option.on ? Theme.accentHi : option.hot ? Theme.text : Theme.link
            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
        }
        Label {
            visible: !option.cell && !!option.modelData.hint && x + implicitWidth < many.x - 4
            x: name.x + name.width + 6; height: parent.height
            text: option.modelData.hint || ""; font.pixelSize: 11; color: Theme.faint
        }
        Label {
            id: many
            x: option.cell ? Math.round((parent.width - width) / 2) : parent.width - width - 9
            y: option.cell ? 20 : 0; height: option.cell ? 13 : parent.height
            text: option.counted ? option.modelData.count : ""
            font.pixelSize: option.cell ? 10 : 11
            color: option.on ? Theme.fade(Theme.accentHi, .8) : Theme.faint
        }
    }
    readonly property string tip: name.truncated || modelData.hint ? text + (modelData.hint ? "（" + modelData.hint + "）" : "") + (counted ? "：" + modelData.count + " 部" : "") : ""
    onHoveredChanged: if (hovered && tip) rest.restart(); else { rest.stop(); Ui.hideTip(option) }
    onPressedChanged: if (pressed) { rest.stop(); Ui.hideTip(option) }
    Component.onDestruction: Ui.hideTip(option)
    Timer { id: rest; interval: 550; onTriggered: if (!Ui.busy && !Ui.openMenu) Ui.showTip(option, option.tip) }
}
