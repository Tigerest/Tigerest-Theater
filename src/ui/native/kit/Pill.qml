import QtQuick
import Tigerest.Native

// A button with words. look: "soft" on the ground, "main" the one white button of a page, "accent" in
// the user's colour, "quiet" without a ground until the pointer is there.
Press {
    id: pill
    property string glyph                          // an Icon's name
    property string look: "soft"
    property string note                           // a second, fainter word behind a line: 第 4 集
    property bool chosen: false                    // of a group: lit
    property bool more: false                      // opens something below: an arrow
    property string tail: more ? "down" : ""      // an Icon's name, behind the words
    property bool waiting: false                   // its work is under way
    property real side: Math.round(height * .46)
    property real letter: Math.round(Math.max(13, Math.min(16, height * .32)))
    readonly property bool bright: look === "main" || look === "accent" || chosen
    readonly property color front: chosen || look === "accent" ? Theme.ink : look === "main" ? Theme.playInk : hot ? Theme.text : look === "quiet" ? Theme.muted : Theme.text

    height: 45
    leftPadding: side; rightPadding: side
    spacing: 9
    implicitWidth: Math.ceil(line.implicitWidth) + leftPadding + rightPadding
    Accessible.role: Accessible.Button
    Accessible.checkable: checkable
    Accessible.checked: chosen

    background: Rectangle {
        radius: pill.radius
        color: pill.chosen || pill.look === "accent" ? (pill.hot ? Theme.accentHi : Theme.accent)
            : pill.look === "main" ? (pill.hot ? Theme.playHi : Theme.play)
            : pill.look === "quiet" ? (pill.hot ? Theme.fill : "#00ffffff") : (pill.hot ? Theme.fillHi : Theme.fill)
        Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
    }
    contentItem: Item {
        Row {
            id: line
            anchors.centerIn: parent
            spacing: pill.spacing
            Item {
                visible: pill.glyph.length > 0 || pill.waiting
                width: Math.round(pill.letter * 1.25); height: width
                anchors.verticalCenter: parent.verticalCenter
                Icon { anchors.fill: parent; name: pill.glyph; color: pill.front; opacity: pill.waiting ? 0 : 1; Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } } }
                Spinner { anchors.fill: parent; color: pill.front; running: pill.waiting }
            }
            Label { visible: text.length > 0; text: pill.text; color: pill.front; font.pixelSize: pill.letter; weight: pill.bright ? Font.DemiBold : Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            Rectangle { visible: pill.note.length > 0; width: 1; height: pill.letter; color: Theme.fade(pill.front, .22); anchors.verticalCenter: parent.verticalCenter }
            Label { visible: pill.note.length > 0; text: pill.note; color: Theme.fade(pill.front, .72); font.pixelSize: pill.letter - 1; anchors.verticalCenter: parent.verticalCenter }
            Icon { visible: pill.tail.length > 0; name: pill.tail; width: 15; height: 15; color: Theme.fade(pill.front, .75); anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
