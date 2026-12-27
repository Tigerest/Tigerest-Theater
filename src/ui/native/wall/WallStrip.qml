import QtQuick
import Tigerest.Native
import "../kit"

// The strip at the foot: the work that has the focus. Its texts change without a jump: what was there
// fades where it stands, what comes settles into the same places.
FocusScope {
    id: strip
    property var page
    property var work: null                        // the wall.strip shown
    property string hint: ""                       // while nothing has the focus
    readonly property bool none: !work || !work.id && !work.name
    readonly property real tall: Theme.narrow ? 128 : 158
    height: tall
    Keys.onPressed: event => page.keyed(event)

    property bool flip: false
    readonly property Item front: flip ? second : first
    readonly property Item behind: flip ? first : second
    function show(data) {
        const before = front.work;
        work = data;
        if (none) { if (before) { leaves(front); front.live = false } return }
        // The same work with newer texts: in its place.
        if (before && front.live && before.id === data.id && before.name === data.name && before.season === data.season) { front.work = data; return }
        const last = front;
        flip = !flip;
        front.work = data;
        front.live = true; last.live = false;
        if (page.busy || Theme.still) { settle.stop(); front.opacity = 1; settling = 1; last.opacity = 0; return }
        front.opacity = Math.min(front.opacity, .02);
        settle.stop(); comes.target = front; comes.to = 1; goes.target = last; goes.from = last.opacity; settle.start();
    }
    function leaves(body) { settle.stop(); comes.target = behind; comes.to = 0; goes.target = body; goes.from = body.opacity; settle.start() }
    property real settling: 1
    ParallelAnimation {
        id: settle
        NumberAnimation { id: comes; property: "opacity"; duration: Theme.time(300); easing.type: Easing.OutCubic }
        NumberAnimation { id: goes; property: "opacity"; to: 0; duration: Theme.time(130); easing.type: Easing.OutCubic }
        NumberAnimation { target: strip; property: "settling"; from: 0; to: 1; duration: Theme.time(380); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    }

    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = false }
    // Its own piece of the page's light, brighter than behind the cards, so that nothing shows through.
    GroundArt { anchors { fill: parent; leftMargin: strip.x > 0 ? 0 : -Theme.overLeft; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } source: strip.page.ambient; accent: Theme.accent; accentHi: Theme.accentHi; accentDeep: Theme.accentDeep; accentCool: Theme.cool; fade: Theme.time(1100); wall: .5 }
    Rectangle { anchors { fill: parent; leftMargin: strip.x > 0 ? 0 : -Theme.overLeft; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } gradient: Gradient { GradientStop { position: 0; color: "#80141822" } GradientStop { position: 1; color: "#b80b0d13" } } }
    // The light of the work lies on its upper edge.
    Rectangle { width: parent.width; height: 1; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.fade(Theme.accent, .75) } GradientStop { position: .28; color: Theme.fade(Theme.accent, .28) } GradientStop { position: .75; color: "#1affffff" } } }
    Item {
        anchors.fill: parent
        opacity: strip.page.swapped                // what it says goes and comes with the page; it stays
        Label { anchors.centerIn: parent; text: strip.hint; color: Theme.faint; opacity: strip.none ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: Theme.time(200) } } }
        WallStripBody { id: first; page: strip.page; width: parent.width; height: parent.height; opacity: 0; visible: opacity > 0; transform: Translate { y: strip.front === first && Theme.full ? 7 * (1 - strip.settling) : 0 } }
        WallStripBody { id: second; page: strip.page; width: parent.width; height: parent.height; opacity: 0; visible: opacity > 0; transform: Translate { y: strip.front === second && Theme.full ? 7 * (1 - strip.settling) : 0 } }
    }
}
