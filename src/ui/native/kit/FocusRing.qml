import QtQuick

// Round what has the keyboard's focus, and only then.
Rectangle {
    property Item target: parent
    property real around: 2
    property bool shown: target && target.visualFocus === true
    anchors { fill: parent; margins: -around - 2 }
    radius: (target && target.radius !== undefined ? target.radius : Theme.radius.item) + around + 2
    color: "transparent"
    border { width: 2; color: Theme.accent }
    visible: opacity > 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.time(120) } }
}
