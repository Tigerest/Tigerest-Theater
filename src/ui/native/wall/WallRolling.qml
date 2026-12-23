import QtQuick
import "../kit"

// A short text whose next one rolls in from below while the old one leaves upwards: how many works there are.
Item {
    id: roll
    property string text
    property color color: Theme.text
    property int weight: Font.Normal
    property real size: Theme.size.small
    property real way: 9
    property string shown: ""
    property string gone: ""
    property real turn: 1
    implicitWidth: Math.max(now.implicitWidth, turn < 1 ? was.implicitWidth : 0); implicitHeight: now.implicitHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: text
    onTextChanged: {
        if (!shown.length || !visible || Theme.motion === 2) { shown = text; return }
        gone = shown; shown = text; turning.restart();
    }
    NumberAnimation { id: turning; target: roll; property: "turn"; from: 0; to: 1; duration: Theme.time(360); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    Label { id: was; height: parent.height; visible: roll.turn < 1; text: roll.gone; color: roll.color; weight: roll.weight; font.pixelSize: roll.size; opacity: Math.max(0, 1 - roll.turn * 2.2); transform: Translate { y: Theme.full ? -roll.way * roll.turn : 0 } }
    Label { id: now; height: parent.height; text: roll.shown; color: roll.color; weight: roll.weight; font.pixelSize: roll.size; opacity: roll.turn; transform: Translate { y: Theme.full ? roll.way * (1 - roll.turn) : 0 } }
}
