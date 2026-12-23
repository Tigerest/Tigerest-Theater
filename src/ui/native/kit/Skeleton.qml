import QtQuick

// The place of something that is still being read.
Rectangle {
    property int order: 0                          // of several, so that they do not breathe as one
    radius: Theme.radius.item
    color: "#ffffff"
    opacity: .06
    SequentialAnimation on opacity {
        running: visible && Theme.full && !Ui.busy
        loops: Animation.Infinite
        PauseAnimation { duration: 90 * (order % 8) }
        NumberAnimation { to: .11; duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { to: .06; duration: 700; easing.type: Easing.InOutSine }
        PauseAnimation { duration: 90 * (7 - order % 8) }
    }
}
