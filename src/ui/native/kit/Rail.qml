import QtQuick
import Tigerest.Native

// A row that runs off the page: arrows at its ends, the wheel turned sideways (or with Shift), the
// mouse can drag it. The delegates are FlowRepeater's: known by their key, so another order flows.
// It is as wide as the page and keeps `edge` free at both ends, so what lifts is not cut off.
FocusScope {
    id: rail
    property alias model: row.model
    property alias keyRole: row.keyRole
    property alias delegate: row.delegate
    property alias change: row.change
    readonly property alias repeater: row
    property real edge: 0
    property real cellWidth: 160
    property real cellHeight: 260
    property real gap: Theme.gap
    property real arrowAt: cellHeight / 2          // where the arrows' middle is
    property bool arrows: true
    property int focusIndex: 0                     // the one the keyboard is at
    readonly property real most: Math.max(0, row.implicitWidth - (width - edge * 2))
    readonly property bool moving: glide.running || flick.moving || swipe.running
    readonly property bool atEnd: flick.contentX >= most - .5
    readonly property alias offset: flick.contentX  // how far it is moved
    readonly property int whole: Math.max(1, Math.floor((width - edge * 2 + gap) / (cellWidth + gap)))
    signal ended()                                 // near its end: time to read more

    implicitHeight: cellHeight
    Accessible.role: Accessible.List

    function limit(x) { return Math.max(0, Math.min(x, most)) }
    function glideTo(x) { flick.cancelFlick(); flick.goal = limit(x); if (Theme.motion === 2) flick.contentX = flick.goal; else if (Math.abs(flick.goal - flick.contentX) > .3) glide.start() }
    function jumpTo(x) { flick.cancelFlick(); glide.stop(); flick.contentX = limit(x); flick.goal = flick.contentX }
    function turn(by) {
        const step = cellWidth + gap, from = glide.running ? flick.goal : flick.contentX;
        glideTo(Math.round((from + by * whole * step) / step) * step);
    }
    function reveal(index) {
        const x = index * (cellWidth + gap), at = glide.running ? flick.goal : flick.contentX, room = width - edge * 2;
        if (x < at) glideTo(x); else if (x + cellWidth > at + room) glideTo(x + cellWidth - room);
    }
    // Puts the keyboard on an entry; false when there is none.
    function focusOn(index, reason) {
        if (index < 0 || index >= row.count) return false;
        focusIndex = index;
        how = reason === undefined ? Qt.TabFocusReason : reason;
        if (how === Qt.TabFocusReason) reveal(index);          // who used the mouse finds the row where it was left
        const item = row.itemAt(index);
        if (item) item.forceActiveFocus(how);
        return item !== null;
    }
    Keys.onLeftPressed: event => { event.accepted = focusOn(focusIndex - 1) }
    Keys.onRightPressed: event => { event.accepted = focusOn(focusIndex + 1) }
    // The one that had the keyboard is gone: the one in its place has it, and shows it only if the other one did. When other works
    // come in a wave it is made a moment later.
    property int how: Qt.TabFocusReason
    readonly property bool bare: activeFocus && row.count > 0 && Window.activeFocusItem === rail
    onBareChanged: if (bare) Qt.callLater(() => { if (rail.bare) rail.focusOn(Math.min(rail.focusIndex, row.count - 1), rail.how) })
    onMostChanged: if (flick.contentX > most) glideTo(most)

    HoverHandler { id: over; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
    Swipe {
        id: swipe
        anchors.fill: parent
        sideways: true; takes: by => rail.most > 0
        onStroked: by => { glide.stop(); flick.cancelFlick(); flick.contentX = rail.limit(flick.contentX + by) }
        onNotched: by => { flick.cancelFlick(); rail.glideTo((glide.running ? flick.goal : flick.contentX) + by * (rail.cellWidth + rail.gap)) }
    }
    Flickable {
        id: flick
        property real goal: 0
        anchors.fill: parent
        contentWidth: row.implicitWidth + rail.edge * 2; contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.DragOverBounds
        flickDeceleration: 2200; maximumFlickVelocity: 7000
        interactive: rail.most > 0 && Kit.pulls
        onMovementStarted: glide.stop()
        onContentXChanged: if (rail.most > 0 && contentX > rail.most - width) rail.ended()
        FlowRepeater {
            id: row
            x: rail.edge; height: rail.cellHeight; width: implicitWidth
            layout: FlowRepeater.Row
            cellWidth: rail.cellWidth; cellHeight: rail.cellHeight; gapX: rail.gap
            view: Qt.rect(flick.contentX - rail.edge, 0, flick.width, rail.cellHeight)
            busy: Ui.busy
            onItemGone: (index, item) => { if (item.focus) rail.how = Ui.stage && Ui.stage.marked ? Qt.TabFocusReason : Qt.OtherFocusReason }
            onItemShown: (index, item) => { if (rail.bare && index === Math.min(rail.focusIndex, count - 1)) item.forceActiveFocus(rail.how) }
        }
        // Not a WheelHandler: for a tenth of a second that one takes all that comes after what it wanted, and a stroke down the
        // page that is a little slanting stood still over a row.
        MouseArea {
            width: flick.contentWidth; height: flick.height
            enabled: !Kit.mac; acceptedButtons: Qt.NoButton; cursorShape: undefined
            onWheel: event => {
                const shift = event.modifiers === Qt.ShiftModifier, by = event.angleDelta.x || (shift ? event.angleDelta.y : 0);
                if (!by) { event.accepted = false; return }
                if (event.phase !== Qt.NoScrollPhase && !shift) { glide.stop(); flick.contentX = rail.limit(flick.contentX - event.pixelDelta.x) }
                else rail.glideTo((glide.running ? flick.goal : flick.contentX) - by / 120 * (rail.cellWidth + rail.gap));
            }
        }
        FrameAnimation {
            id: glide
            onTriggered: {
                if (Ui.busy) { stop(); return }
                const to = rail.limit(flick.goal), left = to - flick.contentX;
                if (Math.abs(left) < .4) { flick.contentX = to; stop(); return }
                flick.contentX += left * (1 - Math.exp(-Math.min(frameTime, .05) * 9));
            }
        }
    }
    component Arrow: Press {
        property bool wanted: false
        width: 44; height: 44; radius: 14; focusPolicy: Qt.NoFocus
        y: rail.arrowAt - height / 2
        visible: opacity > 0
        opacity: wanted && over.hovered && rail.arrows ? 1 : 0
        background: Picture {
            radius: 14; color: parent.hot ? "#f52b313f" : "#eb202532"; line: Theme.fade(Theme.accent, .5)
            shadow: "#66000000"; shadowBlur: 18; shadowAt: Qt.point(0, 6)
        }
    }
    Arrow {
        x: Math.max(6, rail.edge - 24); wanted: flick.contentX > 1; tip: "往前"
        onClicked: rail.turn(-1)
        contentItem: Item { Icon { anchors.centerIn: parent; name: "back"; stroke: 3; color: Theme.accent } }
    }
    Arrow {
        x: rail.width - width - Math.max(6, rail.edge - 24); wanted: flick.contentX < rail.most - 1; tip: "往后"
        onClicked: rail.turn(1)
        contentItem: Item { Icon { anchors.centerIn: parent; name: "next"; stroke: 3; color: Theme.accent } }
    }
}
