import QtQuick
import Tigerest.Native

// A page that scrolls: 150 px to a notch of the wheel, gliding; a touchpad's own pixels; the keyboard;
// a thin bar that the mouse can drag. The mouse does not drag the page itself, a finger does, also where the
// bar is: for a finger that only shows the place. It is as high as the first thing in it (a Column), unless
// contentHeight is set.
FocusScope {
    id: area
    default property alias content: flick.flickableData
    property alias contentY: flick.contentY
    property alias contentHeight: flick.contentHeight
    readonly property alias contentItem: flick.contentItem
    readonly property alias flickable: flick
    property bool busy: Ui.busy
    property real notch: 150
    property real barTop: 0                        // where the scroll bar begins, below a bar that lies over the page
    property real barBottom: 0
    property bool thumb: true
    readonly property bool scrolled: flick.contentY > 12
    readonly property real most: Math.max(0, flick.contentHeight - flick.height)
    readonly property bool gliding: glide.running
    readonly property bool moving: glide.running || flick.moving || swipe.running || handle.pressed
    readonly property rect seen: Qt.rect(0, flick.contentY, flick.width, flick.height)

    function limit(y) { return Math.max(0, Math.min(y, most)) }
    function jumpTo(y) { glide.stop(); flick.cancelFlick(); flick.contentY = limit(y); flick.goal = flick.contentY; stay() }

    // A phone lies on its side for a video and stands up again. In between the page is laid out for another width, where
    // it is shorter: then it would end up somewhere else. Back at the width it was scrolled at it stands where it stood. And out
    // of sight some of what is in it has no height: at the end of a page that pushes it up as well.
    property real stood: 0
    property real stoodAt: 0                       // the width of that; another one now: only passing through
    function stay() { back.stop(); stood = flick.contentY; stoodAt = flick.width }
    onWidthChanged: if (width !== stoodAt && stood < 1) stoodAt = width; else if (width === stoodAt && Math.abs(flick.contentY - stood) > 1) { back.tries = 0; back.restart() }
    Timer { id: settled; interval: 400; onTriggered: if (area.visible && area.width === area.stoodAt && !back.running) area.stay() }
    onVisibleChanged: if (visible && width === stoodAt && Math.abs(flick.contentY - stood) > 1) { back.tries = 0; back.restart() }
    FrameAnimation {
        id: back
        property int tries: 0
        // What the page needs for its height comes with the next frames.
        onTriggered: {
            if (area.width !== area.stoodAt || area.most < area.stood && ++tries < 60) { if (area.width !== area.stoodAt) stop(); return }
            const y = area.stood;
            stop(); flick.contentY = area.limit(y); flick.goal = flick.contentY; area.stood = y;
        }
    }
    function glideTo(y) {
        if (Theme.motion === 2 || !area.visible) return jumpTo(y);      // nobody sees it glide
        flick.cancelFlick();
        flick.goal = y >= most ? most : limit(Math.round(y));
        if (Math.abs(flick.goal - flick.contentY) > .3) glide.start();
    }
    function glideBy(by) { glideTo((glide.running ? flick.goal : flick.contentY) + by) }
    // Brings a part of the content into sight, with room above and below.
    function reveal(y, height, above, below) {
        const at = glide.running ? flick.goal : flick.contentY, top = y - (above === undefined ? 24 : above), bottom = y + height + (below === undefined ? 24 : below);
        if (top < at) glideTo(top); else if (bottom > at + flick.height) glideTo(Math.min(top, bottom - flick.height));
    }
    function revealItem(item, above, below) { const at = item.mapToItem(flick.contentItem, 0, 0); reveal(at.y, item.height, above, below) }

    // What the keyboard comes to is brought into sight.
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: if (focused && focused.visualFocus === true) {
        for (let one = focused.parent; one; one = one.parent) if (one === flick.contentItem) { revealItem(focused, barTop + 30, barBottom + 40); return }
    }

    Accessible.role: Accessible.Pane
    Keys.onPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier) && event.key !== Qt.Key_Home && event.key !== Qt.Key_End) return;
        const page = flick.height * .85;
        if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Space && !(event.modifiers & Qt.ShiftModifier)) glideBy(page);
        else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Space) glideBy(-page);
        else if (event.key === Qt.Key_Home) glideTo(0);
        else if (event.key === Qt.Key_End) glideTo(most);
        else if (event.key === Qt.Key_Down && most > 0) glideBy(90);
        else if (event.key === Qt.Key_Up && flick.contentY > 0) glideBy(-90);
        else return;
        event.accepted = true;
    }

    Swipe {
        id: swipe
        anchors.fill: parent
        onStroked: by => { Ui.hideTip(); glide.stop(); flick.contentY = area.limit(flick.contentY + by) }
        onNotched: by => { Ui.hideTip(); area.glideBy(by * area.notch) }
    }
    Flickable {
        id: flick
        property real goal: 0
        anchors.fill: parent
        interactive: !Kit.mac && Kit.pulls
        // Everything else is the Flickable's own: pushed up by a page that became shorter, or put on a whole pixel, it has not been
        // scrolled. That may be the new width, said before it is there, or a page that goes out of sight, also while it glides; what is still
        // so a while later stays. Whoever puts other things into it says where they begin, by jumpTo(), even if it stands there.
        onContentYChanged: if (!area.visible) return; else if (area.moving) area.stay(); else settled.restart()
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600; maximumFlickVelocity: 9000
        readonly property Item body: contentItem.children.length ? contentItem.children[0] : null
        contentHeight: body ? body.y + body.height : 0
        // From Qt 6.9 on; before that the mouse drags the page as well.
        Component.onCompleted: if ("acceptedButtons" in flick) flick.acceptedButtons = Qt.NoButton
        WheelHandler {
            enabled: !Kit.mac; acceptedModifiers: Qt.NoModifier
            onWheel: event => {
                Ui.hideTip();
                if (event.phase !== Qt.NoScrollPhase) { glide.stop(); flick.contentY = area.limit(flick.contentY - event.pixelDelta.y); area.stay(); return }
                area.glideBy(-event.angleDelta.y / 120 * area.notch);
            }
        }
        FrameAnimation {
            id: glide
            onTriggered: {
                if (area.busy) { stop(); return }
                const to = area.limit(flick.goal), left = to - flick.contentY;
                if (Math.abs(left) < .4) { flick.contentY = to; stop(); return }
                flick.contentY += left * (1 - Math.exp(-Math.min(frameTime, .05) * 13));
            }
        }
    }

    MouseArea {
        id: handle
        readonly property real track: area.height - area.barTop - area.barBottom - 8
        readonly property real extent: Math.max(44, track * flick.height / Math.max(1, flick.contentHeight))
        property real grab: 0
        visible: area.thumb && area.most > 1; enabled: !Kit.touchInput
        anchors.right: parent.right
        width: 16; height: track; y: area.barTop + 4
        hoverEnabled: true
        preventStealing: true
        onPressed: mouse => {
            const at = mouse.y - bar.y;
            grab = at >= 0 && at <= extent ? at : extent / 2;
            if (at < 0 || at > extent) area.glideTo((mouse.y - grab) / Math.max(1, track - extent) * area.most);
        }
        onPositionChanged: mouse => { if (pressed) area.jumpTo((mouse.y - grab) / Math.max(1, track - extent) * area.most) }
        Rectangle {
            id: bar
            readonly property bool wide: handle.containsMouse || handle.pressed
            anchors { right: parent.right; rightMargin: 4 }
            y: area.most > 0 ? flick.contentY / area.most * (handle.track - height) : 0
            width: 8; height: handle.extent; radius: 4
            color: handle.pressed ? "#8cffffff" : "#66ffffff"
            transform: Scale { origin.x: 8; xScale: bar.wide ? 1 : .5; Behavior on xScale { NumberAnimation { duration: Theme.time(140) } } }
            opacity: wide || area.moving || linger.running ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(bar.opacity > 0 ? 420 : 140) } }
            Timer { id: linger; interval: 700 }
            Connections { target: area; function onMovingChanged() { if (!area.moving) linger.restart() } }
        }
    }
}
