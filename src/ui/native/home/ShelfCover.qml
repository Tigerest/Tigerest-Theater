import QtQuick
import Tigerest.Native
import "../kit"
import "counting.js" as Counting

// A work in one of the two rows. Its numbers and its bar glide when they change while it is looked at, and
// only then: a delegate that is used for another work shows that one's at once.
Cover {
    id: cover
    property var modelData: ({})
    property int index: 0
    property Item host: null                       // the Shelf
    property var known: null                       // what it showed before
    property string badgeWas
    property string lineWas
    property real counted: 1
    property real filled: 0
    readonly property bool mine: host !== null && host.chosen === modelData.id && host.lit
    readonly property bool resumes: !!modelData.resumes

    objectName: host ? host.name + "-" + modelData.id : ""
    source: modelData.poster || ""
    title: modelData.name || ""
    badge: Counting.between(badgeWas, modelData.badge || "", counted)
    line: Counting.between(lineWas, modelData.line || "", counted)
    dot: modelData.dot === true; dotColor: Theme.unread
    progress: filled
    chosen: mine
    ringed: false
    Accessible.name: modelData.label || modelData.name || ""

    onModelDataChanged: {
        const before = known, now = modelData;
        known = now;
        if (!before || before.id !== now.id || Ui.busy || Theme.motion === Kit.Off) {
            counts.stop(); fills.stop();
            counted = 1; filled = (now.percent || 0) / 100;
            return;
        }
        if (before.badge !== now.badge || before.line !== now.line) { badgeWas = before.badge; lineWas = before.line; counts.restart() }
        if (before.percent !== now.percent) { fills.to = (now.percent || 0) / 100; fills.restart() }
    }
    NumberAnimation { id: counts; target: cover; property: "counted"; from: 0; to: 1; duration: Theme.time(700); easing.type: Easing.OutCubic }
    NumberAnimation { id: fills; target: cover; property: "filled"; duration: Theme.time(700); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }

    opacity: host ? host.seen(index) : 1
    // The pointer by itself: a cover with the ring is hot before it comes.
    readonly property bool pointed: hot && hovered
    onPointedChanged: if (host) host.look(modelData.id, pointed)
    // The keyboard came here: Tab goes on past the edge, and the row with it. Not when visualFocus alone changes: the window is the
    // active one again and shows the ring where it was (markFocus in webview.qml), nobody moved.
    onActiveFocusChanged: if (host && activeFocus) { host.reached(index); if (visualFocus) { host.look(modelData.id, true, true); host.rail.reveal(index) } }
    HoverHandler { id: rests; onPointChanged: if (cover.host && cover.host.still) cover.host.nudge(rests.point.scenePosition) }
    property bool touched: false                   // by a finger
    PointHandler { id: finger; acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus }
    onPressed: touched = finger.active
    onClicked: if (host) host.pressed(modelData.id, cover)
    onPressAndHold: if (host && touched) host.menuAsked(modelData.id, cover, Qt.point(pressX, pressY))
    onMenuWanted: at => { if (host) host.menuAsked(modelData.id, cover, at) }

    over: [
    // A work without a poster shows its name.
    Label {
        anchors { fill: parent; margins: Math.round(parent.width * .13) }
        visible: cover.source.length === 0 || cover.picture.failed
        text: cover.title
        color: Theme.faint; font { pixelSize: Math.round(cover.width * .115); family: Theme.serif }
        weight: Font.DemiBold; leading: 1.4
        wrapMode: Text.Wrap; maximumLineCount: 5; horizontalAlignment: Text.AlignHCenter
    },
    // Going on from where it was stopped, without the way over the page of the work.
    Press {
        id: go
        objectName: cover.objectName + "-play"
        anchors { right: parent.right; bottom: parent.bottom; margins: 9; bottomMargin: 14 }
        width: 40; height: 40
        focusPolicy: Qt.NoFocus
        tip: cover.modelData.resumeText || ""
        enabled: cover.resumes
        visible: opacity > 0
        opacity: cover.resumes && cover.hot && !cover.away ? 1 : 0
        scale: down ? give : cover.hot ? 1 : .7
        background: Picture { radius: 20; color: go.hot ? Theme.accent : Theme.play; shadow: "#80000000"; shadowBlur: 16; shadowAt: Qt.point(0, 4) }
        contentItem: Item { Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; width: 20; height: 20; name: "play"; color: Theme.playInk } }
        onClicked: if (cover.host) cover.host.play(cover.modelData.id)
    }]
}
