import QtQuick
import Tigerest.Native
import "../kit"

// One of the choices made so far, from whichever group: a press takes it back.
Press {
    id: chip
    property var modelData: ({})                   // {id, key, group, label, value}
    property int index: -1
    signal dropped(var choice)
    objectName: "chosen-" + modelData.key + "-" + modelData.value
    height: 32; reach: [4, 6, 4, 6]; radius: 16
    implicitHeight: 32
    implicitWidth: Math.ceil(row.implicitWidth) + 24
    text: modelData.label || ""; tip: "去掉"
    onClicked: dropped(modelData)
    background: Rectangle { radius: 16; color: Theme.fade(Theme.accent, chip.hot ? .3 : .16); border { width: 1; color: Theme.fade(Theme.accent, .42) } Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            Label { height: 20; text: chip.modelData.group || ""; font.pixelSize: 12; color: Theme.muted }
            Label { height: 20; text: chip.text; font.pixelSize: 13; color: Theme.accentHi }
            Icon { width: 13; height: 13; anchors.verticalCenter: parent.verticalCenter; name: "close"; color: Theme.fade(Theme.accentHi, chip.hot ? 1 : .6) }
        }
    }
}
