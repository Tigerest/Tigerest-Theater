import QtQuick
import Tigerest.Native

Item {
    id: spinner
    property bool running: true
    property alias color: arc.color
    implicitWidth: 24; implicitHeight: 24
    opacity: running ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
    Icon {
        id: arc
        anchors.fill: parent; path: "M12 3.5a8.5 8.5 0 1 1-8.5 8.5"; stroke: 2.4
        RotationAnimation on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: spinner.visible && !Ui.busy && Theme.motion !== 2 }
    }
}
