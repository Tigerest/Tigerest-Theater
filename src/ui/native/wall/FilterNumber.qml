import QtQuick
import "../kit"

// A number that rolls to the next one: upwards when it grows, down when it falls. Only the digits that
// differ move.
Item {
    id: number
    property int value: 0
    property color color: Theme.text
    property real size: Theme.size.small
    property int weight: Font.Normal
    property bool still: false                     // the next value comes at once
    property int last: 0
    property bool rising: true
    property string before: "0"
    property string now: "0"
    property real turn: 1
    implicitWidth: digits.implicitWidth; implicitHeight: digits.implicitHeight
    Accessible.ignored: true

    onValueChanged: {
        rising = value > last; last = value;
        before = now; now = String(value);
        if (still || !visible || Theme.motion === 2) { rolling.stop(); turn = 1 } else rolling.restart();
    }
    Component.onCompleted: { last = value; now = String(value); before = now; rolling.stop(); turn = 1 }
    NumberAnimation { id: rolling; target: number; property: "turn"; from: 0; to: 1; duration: Theme.time(380); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }

    Row {
        id: digits
        Repeater {
            model: number.now.length
            Item {
                id: place
                required property int index
                readonly property string to: number.now[index] || ""
                readonly property string from: number.before[index - number.now.length + number.before.length] || ""
                readonly property bool turning: number.turn < 1 && from !== to
                implicitWidth: next.implicitWidth; implicitHeight: next.implicitHeight
                Label {
                    visible: place.turning; text: visible ? place.from : ""
                    color: number.color; weight: number.weight; font.pixelSize: number.size
                    opacity: Math.max(0, 1 - number.turn * 2)
                    transform: Translate { y: Theme.full ? (number.rising ? -1 : 1) * number.size * .8 * number.turn : 0 }
                }
                Label {
                    id: next
                    text: place.to
                    color: number.color; weight: number.weight; font.pixelSize: number.size
                    opacity: place.turning ? number.turn : 1
                    transform: Translate { y: place.turning && Theme.full ? (number.rising ? 1 : -1) * number.size * .8 * (1 - number.turn) : 0 }
                }
            }
        }
    }
}
