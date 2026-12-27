import QtQuick
import Tigerest.Native

// A small choice: a filter, a season, a tag. closable shows a cross; the whole chip is the button then.
Press {
    id: chip
    property bool chosen: false
    property string count
    property string glyph
    property bool closable: false
    property bool outlined: false                  // a suggestion, not a choice yet
    readonly property color front: chosen ? Theme.ink : hot ? Theme.text : Theme.link

    height: 32; reach: [4, 6, 4, 6]
    radius: height / 2
    leftPadding: 13; rightPadding: closable ? 9 : 13
    implicitWidth: Math.ceil(line.implicitWidth) + leftPadding + rightPadding
    Accessible.role: Accessible.CheckBox
    Accessible.checked: chosen
    background: Rectangle {
        radius: chip.radius
        color: chip.chosen ? (chip.hot ? Theme.accentHi : Theme.accent) : chip.hot ? Theme.fillHi : chip.outlined ? "#00ffffff" : "#14ffffff"
        border { width: chip.outlined && !chip.chosen ? 1 : 0; color: "#33ffffff" }
        Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
    }
    contentItem: Item {
        Row {
            id: line
            anchors.centerIn: parent
            spacing: 6
            Icon { visible: chip.glyph.length > 0; name: chip.glyph; width: 15; height: 15; color: chip.front; anchors.verticalCenter: parent.verticalCenter }
            Label { text: chip.text; color: chip.front; font.pixelSize: Theme.size.small; weight: chip.chosen ? Font.DemiBold : Font.Normal; anchors.verticalCenter: parent.verticalCenter }
            Label { visible: chip.count.length > 0; text: chip.count; color: Theme.fade(chip.front, .6); font.pixelSize: Theme.size.tiny; anchors.verticalCenter: parent.verticalCenter }
            Icon { visible: chip.closable; name: "close"; width: 14; height: 14; color: Theme.fade(chip.front, .75); anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
