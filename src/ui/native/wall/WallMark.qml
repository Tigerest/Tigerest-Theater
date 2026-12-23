import QtQuick
import "../kit"

// The plate under the chosen one of a row: it slides to the next one, and grows or shrinks on its way.
// Two ends that move and a middle that is stretched, so that nothing has to be laid out again.
Item {
    id: mark
    property Item target: null                     // what it lies under, in the same row; null: nothing is chosen
    property color color: Theme.accent
    property real round: height / 2
    property real from: 0                          // its ends
    property real to: 0
    property bool placed: false
    readonly property bool on: target !== null
    height: target ? target.height : 0
    opacity: on ? 1 : 0
    visible: opacity > 0

    function follow() {
        if (!target) return;
        const far = Math.abs(target.x - from) > 1 || Math.abs(target.x + target.width - to) > 1;
        if (placed && opacity > .1 && far) { slide.stop(); slide.start() }
        else { slide.stop(); from = target.x; to = target.x + target.width }
        placed = true;
    }
    onTargetChanged: if (target) Qt.callLater(follow); else placed = false
    Connections { target: mark.target; function onXChanged() { Qt.callLater(mark.follow) } function onWidthChanged() { Qt.callLater(mark.follow) } }
    ParallelAnimation {
        id: slide
        NumberAnimation { target: mark; property: "from"; to: mark.target ? mark.target.x : 0; duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
        NumberAnimation { target: mark; property: "to"; to: mark.target ? mark.target.x + mark.target.width : 0; duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    }
    Behavior on opacity { NumberAnimation { duration: Theme.time(200) } }

    Rectangle { x: mark.from; width: mark.round * 2; height: mark.height; radius: mark.round; color: mark.color }
    Rectangle { x: mark.to - width; width: mark.round * 2; height: mark.height; radius: mark.round; color: mark.color }
    Rectangle {
        x: mark.from + mark.round; width: 100; height: mark.height; color: mark.color
        transform: Scale { xScale: Math.max(0, mark.to - mark.from - 2 * mark.round) / 100 }
    }
}
