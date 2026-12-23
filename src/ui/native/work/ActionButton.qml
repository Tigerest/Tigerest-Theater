import QtQuick
import Tigerest.Native
import "../kit"

// A round button of a work: favourite, watched, more. When it is switched on by hand the drawing springs and
// a ring runs away from it.
IconButton {
    id: button
    property bool celebrates: false
    filled: true
    glyphSize: Math.round(width * .45)
    function play() { if (Theme.full && !Ui.busy) party.restart() }

    Rectangle {
        id: wave
        anchors.centerIn: parent; width: parent.width; height: width; radius: width / 2; z: -1
        color: "transparent"; border { width: 2; color: Theme.accent }
        opacity: 0; visible: opacity > 0
    }
    ParallelAnimation {
        id: party
        SequentialAnimation {
            NumberAnimation { target: button.contentItem; property: "scale"; from: 1; to: .55; duration: 90; easing.type: Easing.OutCubic }
            NumberAnimation { target: button.contentItem; property: "scale"; to: 1; duration: 420; easing { type: Easing.OutBack; overshoot: 3.4 } }
        }
        SequentialAnimation {
            PauseAnimation { duration: 80 }
            ParallelAnimation {
                NumberAnimation { target: wave; property: "scale"; from: .7; to: 1.55; duration: 460; easing.type: Easing.OutCubic }
                NumberAnimation { target: wave; property: "opacity"; from: .9; to: 0; duration: 460; easing.type: Easing.OutQuad }
            }
        }
        onStopped: { button.contentItem.scale = 1; wave.opacity = 0 }
    }
}
