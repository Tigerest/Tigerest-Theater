import QtQuick
import Tigerest.Native

// A round button with a drawing. Always give it a tip: that is its name for a screen reader too.
Press {
    id: button
    property string glyph
    property string path                           // or path data of its own
    property real glyphSize: Math.round(width * .5)
    property bool filled: false                    // a ground of its own even at rest
    property bool lit: false                       // in the user's colour
    property bool dot: false                       // something new
    property color ink: lit ? Theme.accent : hot ? Theme.text : Theme.tool

    width: 40; height: width
    Accessible.role: Accessible.Button
    background: Rectangle {
        radius: button.radius
        color: button.hot ? (button.filled ? Theme.fillHi : Theme.fill) : button.filled ? Theme.fill : "#00ffffff"
        Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
    }
    contentItem: Item {
        Icon {
            anchors.centerIn: parent
            width: button.glyphSize; height: width
            name: button.glyph; path: button.path
            color: button.ink
            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
        }
        Rectangle {
            x: parent.width / 2 + button.glyphSize * .5 - width * .72; y: parent.height / 2 - button.glyphSize * .5 - height * .3
            width: 10; height: 10; radius: 5; color: Theme.unread
            border { width: 2; color: "#171b24" }
            scale: button.dot ? 1 : 0
            visible: scale > 0
            Behavior on scale { NumberAnimation { duration: Theme.time(320, "move"); easing.type: Easing.OutBack } }
        }
    }
}
