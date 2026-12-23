import QtQuick
import "../kit"

// The ring round the chosen one of a FlowRepeater. It glides from one to the next, and stays on its picture while
// that one flows to another place, is lifted or leans. A child of the repeater; target: the delegate,
// place: where it belongs when it has none (far out of sight).
Item {
    id: ring
    property Item target: null
    property rect place: Qt.rect(0, 0, 0, 0)
    property bool shown: false
    property real radius: Theme.radius.cover
    property real out: 0                           // how far outside of the picture
    property real pictureHeight: height
    readonly property Item box: target ? target.parent : null
    readonly property Item face: target && target.picture ? target.picture.parent : null
    property real leftX: 0                         // of the way that is still before it
    property real leftY: 0
    property real pop: shown ? 1 : 0

    x: (box ? box.x : place.x) + leftX; y: (box ? box.y : place.y) + leftY
    width: box ? box.width : place.width; height: pictureHeight
    z: 5
    visible: opacity > 0 && width > 0 && !(target && target.away === true)
    opacity: pop * (box ? box.opacity : 1)
    Behavior on pop { NumberAnimation { duration: Theme.time(ring.shown ? 200 : 140) } }
    Behavior on out { NumberAnimation { duration: Theme.time(200, "move"); easing.type: Easing.OutCubic } }

    // The next one: it sets out from where it is.
    function glide(item, where) {
        const fromX = x, fromY = y, was = pop > .02 && width > 0;
        way.stop();
        leftX = leftY = 0;
        target = item; place = where;
        if (!was || !shown || Math.hypot(fromX - x, fromY - y) < 1) return;
        const ms = Theme.time(300, "move");
        if (!ms) return;
        leftX = fromX - x; leftY = fromY - y;
        way.duration = ms;
        way.start();
    }
    // The same one, with another delegate or none.
    function follow(item, where) { target = item; place = where }

    ParallelAnimation {
        id: way
        property int duration: 300
        NumberAnimation { target: ring; property: "leftX"; to: 0; duration: way.duration; easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
        NumberAnimation { target: ring; property: "leftY"; to: 0; duration: way.duration; easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    }

    Item {
        anchors.fill: parent
        scale: (ring.face ? ring.face.scale : 1) * (1 + .05 * (1 - ring.pop))
        transform: [
            Rotation { origin { x: ring.width / 2; y: ring.height / 2 } axis { x: 1; y: 0; z: 0 } angle: ring.target && ring.target.lean ? -ring.target.leanY * ring.target.lean * ring.target.lifted : 0 },
            Rotation { origin { x: ring.width / 2; y: ring.height / 2 } axis { x: 0; y: 1; z: 0 } angle: ring.target && ring.target.lean ? ring.target.leanX * ring.target.lean * ring.target.lifted : 0 }
        ]
        Rectangle {
            anchors { fill: parent; margins: -ring.out }
            radius: ring.radius + ring.out
            color: "transparent"
            border { width: 2; color: Theme.accent }
        }
    }
}
