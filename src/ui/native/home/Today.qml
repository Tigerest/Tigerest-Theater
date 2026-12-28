import QtQuick
import Tigerest.Native
import "../kit"

// What is broadcast today, beside the big picture, with a scroll bar of its own when it is more than fits.
FocusScope {
    id: today
    property var data_: ({})                       // home.today
    property bool busy: false
    property bool phone: Theme.narrow
    readonly property bool ready: data_.state === "ready"
    readonly property var items: data_.items || []
    readonly property bool scrolls: items.length > fits
    readonly property int fits: 4
    readonly property real side: phone ? 16 : Math.round(Theme.scaled(14, 1.6, 30))
    readonly property real headHeight: phone ? 48 : 60
    readonly property real cell: phone ? 63 : Math.floor(scrolls ? Math.max(48, body.height * .222) : body.height / fits)
    readonly property bool reading: data_.state === "loading" || data_.state === undefined
    readonly property bool off: data_.state === "empty"
    readonly property real tall: headHeight + 10 + (off ? 104 : Math.min(reading ? fits : items.length || 1, scrolls ? 4.5 : fits) * 63)      // on a phone: as high as it has to be
    readonly property bool hovered: over.hovered
    signal opened(var entry, Item art)
    signal menuWanted(var entry, Item line, point at)
    signal week()

    // Not `items`: a handler runs before what is bound to its property is worked out again, so that would be what was told before.
    onData_Changed: {
        const rows = data_.items || [];
        if (data_.state === "empty") nothing.said = data_.text || "";
        if (tappedKey) {
            at = rows.findIndex(row => row.key === tappedKey);
            if (at < 0) tappedKey = ""; else last = at;
        }
        list.show(rows, seen ? FlowRepeater.Reorder : FlowRepeater.Enter);
    }
    property bool seen: false

    HoverHandler { id: over; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
    Picture { anchors.fill: parent; radius: today.phone ? 15 : Theme.radius.hero; color: Theme.panel; line: "#16ffffff"; topLight: .06; shadow: "#4d000000"; shadowBlur: 36; shadowAt: Qt.point(0, 12) }

    // ---- The heading
    Item {
        id: head
        x: today.side; width: parent.width - today.side * 2; height: today.headHeight
        Picture { id: sticker; x: -4; width: 34; height: 34; y: Math.round((parent.height - height) / 2) + 2; source: "qrc:/web-client/extension/home-art/tv.png"; contain: true; mipmap: true }
        Label { id: name; x: sticker.x + sticker.width + 9; height: parent.height + 4; text: today.data_.title || "今日放送"; font.pixelSize: today.phone ? 17 : Theme.size.today; weight: Font.Bold; Accessible.role: Accessible.Heading; Accessible.name: text }
        Label { x: name.x + name.width + 12; width: Math.min(implicitWidth, all.x - x - 4); height: name.height + (name.font.pixelSize - 13) * .34; text: today.data_.date || ""; color: Theme.muted; font.pixelSize: Theme.width <= 1280 ? 12 : 13; visible: width > 40 }
        Pill { id: all; objectName: "today-week"; anchors.right: parent.right; anchors.rightMargin: -8; y: Math.round((parent.height + 4 - height) / 2); height: 38; reach: [4, 4, 8, 2]; side: 9; look: "quiet"; letter: 14; spacing: 3; tail: "next"; text: today.data_.more || "整周"; tip: "查看整周时间表"; onClicked: today.week() }
    }

    // ---- The list
    Item {
        id: body
        // Wider than the lines: the plate under one of them stands out at both sides.
        x: today.side - 10; y: today.headHeight; width: parent.width - today.side * 2 + 20; height: parent.height - y - 10
        clip: today.scrolls
        Swipe {
            anchors.fill: parent
            // At its end, and while the page itself is on its way, a new stroke is the page's.
            takes: by => flick.most > 1 && !today.passing && (glide.running || (by < 0 ? flick.contentY > .5 : flick.contentY < flick.most - .5))
            onStroked: by => { glide.stop(); flick.contentY = Math.max(0, Math.min(flick.most, flick.contentY + by)) }
            onNotched: by => flick.glideTo((glide.running ? flick.goal : flick.contentY) + by * today.cell * 1.5)
        }
        Flickable {
            id: flick
            property real goal: 0
            readonly property real most: Math.max(0, contentHeight - height)
            width: parent.width; height: parent.height
            contentHeight: list.implicitHeight; contentWidth: width
            boundsBehavior: Flickable.StopAtBounds
            interactive: most > 1 && !Kit.mac && Kit.pulls
            opacity: today.ready ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }
            Component.onCompleted: if ("acceptedButtons" in flick) flick.acceptedButtons = Qt.NoButton
            onMostChanged: if (contentY > most) contentY = most
            function glideTo(y) {
                goal = Math.max(0, Math.min(y, most));
                if (Theme.motion === Kit.Off) contentY = goal; else if (Math.abs(goal - contentY) > .3) glide.start();
            }
            // A plate under the one the pointer or the keyboard is at.
            Rectangle {
                id: plate
                property bool on: today.at >= 0
                x: 0; width: parent.width; height: today.cell - 2; y: Math.max(0, today.last) * today.cell + 1
                radius: 12; color: today.keys ? "#1fffffff" : "#12ffffff"
                border { width: today.keys ? 2 : 0; color: Theme.accent }
                opacity: on ? 1 : 0; visible: opacity > 0
                Behavior on y { enabled: plate.visible; NumberAnimation { duration: Theme.time(220, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                Behavior on opacity { NumberAnimation { duration: Theme.time(150) } }
            }
            FlowRepeater {
                id: list
                objectName: "today-list"
                x: 10; width: flick.width - 20; height: implicitHeight
                keyRole: "key"; layout: FlowRepeater.Grid; columns: 1
                cellHeight: today.cell
                view: Qt.rect(0, flick.contentY, width, flick.height)
                busy: Ui.busy
                delegate: Broadcast { host: today; edge: today.scrolls ? flick.height : 0; offset: flick.contentY }
                onLayoutDone: {
                    today.seen = today.seen || today.ready;
                    // Qt tells the pointer what it is over before a frame is laid out. Without motion no other frame follows by itself.
                    if (Theme.motion === Kit.Off && today.hovered) Qt.callLater(() => plate.update());
                }
            }
            // Not a WheelHandler: that one keeps what it leaves alone.
            MouseArea {
                width: flick.width; height: flick.contentHeight
                enabled: !Kit.mac; acceptedButtons: Qt.NoButton; cursorShape: undefined
                onWheel: event => {
                    const at = glide.running ? flick.goal : flick.contentY, by = event.angleDelta.y;
                    // At its end, and while the page itself is on its way, the wheel is the page's.
                    if (flick.most <= 1 || today.passing || (by > 0 ? at <= 0 : at >= flick.most) && !glide.running) { event.accepted = false; return }
                    if (event.phase !== Qt.NoScrollPhase) { glide.stop(); flick.contentY = Math.max(0, Math.min(flick.most, flick.contentY - event.pixelDelta.y)) }
                    else flick.glideTo(at - by / 120 * today.cell * 1.5);
                }
            }
            FrameAnimation {
                id: glide
                onTriggered: {
                    // The list may have become shorter on the way.
                    const to = Math.min(flick.goal, flick.most), left = to - flick.contentY;
                    if (Ui.busy || Math.abs(left) < .4) { flick.contentY = to; stop(); return }
                    flick.contentY += left * (1 - Math.exp(-Math.min(frameTime, .05) * 13));
                }
            }
        }
        // Nothing today: who keeps the place. It is no button, and only the words are read out.
        Item {
            id: nothing
            objectName: "today-off"
            property string said: ""                // stands while it fades
            readonly property real tallest: height - words.implicitHeight - 26
            readonly property real wide: today.phone ? 128 : Math.min(320, width * .86, tallest * 4 / 3)
            readonly property real start: today.phone ? (width - wide - 16 - words.implicitWidth) / 2 : (width - wide) / 2
            anchors.fill: parent
            visible: opacity > 0
            opacity: today.off ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }
            Maid {
                id: figure
                objectName: "today-maid"
                width: nothing.wide; height: width * .75
                x: Math.round(nothing.start)
                y: Math.round(today.phone ? (parent.height - height) / 2 : (parent.height - height - words.implicitHeight - 12) / 2 - 2)
                source: nothing.said ? "qrc:/web-client/extension/home-art/today-off.png" : ""
                crown: Qt.point(.42, .3)
            }
            Label {
                id: words
                x: today.phone ? figure.x + figure.width + 16 : Math.round((parent.width - implicitWidth) / 2)
                y: today.phone ? Math.round((parent.height - implicitHeight) / 2) : figure.y + figure.height + 12
                text: nothing.said; font.pixelSize: today.phone ? 14 : 15; color: Theme.muted
            }
        }
        // Being read.
        Column {
            visible: opacity > 0
            opacity: today.reading ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
            x: 10; width: parent.width - 20
            Repeater {
                model: 4
                Item {
                    id: place
                    required property int index
                    width: parent.width; height: today.phone ? 63 : body.height / 4
                    Skeleton { order: place.index; x: 0; width: 38; height: 14; radius: 5; anchors.verticalCenter: parent.verticalCenter }
                    Skeleton { order: place.index; x: 60; height: parent.height * .72; width: height * 5 / 7; radius: 6; anchors.verticalCenter: parent.verticalCenter }
                    Skeleton { order: place.index; x: 74 + parent.height * .52; y: parent.height / 2 - 18; width: parent.width * (.5 - .06 * (place.index % 3)); height: 15; radius: 5 }
                    Skeleton { order: place.index; x: 74 + parent.height * .52; y: parent.height / 2 + 6; width: parent.width * .3; height: 12; radius: 5 }
                }
            }
            Accessible.role: Accessible.StaticText
            Accessible.name: today.data_.text || ""
        }
    }
    MouseArea {
        id: bar
        readonly property real extent: Math.max(24, track.height * flick.height / Math.max(1, flick.contentHeight))
        property real grab: 0
        objectName: "today-bar"
        visible: today.scrolls && today.ready
        x: today.side / 2 - 8 - 2; y: body.y + 4; width: 16; height: body.height - 8
        hoverEnabled: true; preventStealing: true
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => {
            const at = mouse.y - thumb.y;
            grab = at >= 0 && at <= extent ? at : extent / 2;
            if (at < 0 || at > extent) flick.glideTo((mouse.y - grab) / Math.max(1, height - extent) * flick.most);
        }
        onPositionChanged: mouse => { if (!pressed) return; glide.stop(); flick.contentY = Math.max(0, Math.min(1, (mouse.y - grab) / Math.max(1, height - extent))) * flick.most }
        Rectangle { id: track; x: 6; width: 4; height: parent.height; radius: 2; color: "#17ffffff" }
        Rectangle { id: thumb; x: 6; width: 4; height: bar.extent; radius: 2; y: flick.most > 0 ? flick.contentY / flick.most * (bar.height - height) : 0; color: Theme.accent; opacity: bar.containsMouse || bar.pressed ? 1 : .8; Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } } }
    }

    // ---- The pointer and the keyboard ------------------------------------------------------
    property bool passing: false                   // the page is on its way
    readonly property alias offset: flick.contentY
    property int at: -1
    property int last: 0
    property bool keys: false
    property string tappedKey
    property int line: 0                           // where the keyboard is
    function selectLine(index, key) {
        tappedKey = key;
        at = last = index;
        keys = true;
    }
    onActiveFocusChanged: if (!activeFocus && (tappedKey || Kit.touchInput)) { tappedKey = ""; at = -1 }
    function look(index, on, byKeys) {
        if (Kit.touchInput) return;
        tappedKey = "";
        if (on) { at = last = index; keys = byKeys }
        else if (at === index) at = -1;
    }
    function reached(index) { line = index }
    function focusLine(index) {
        if (index < 0 || index >= items.length) return false;
        line = index;
        const top = index * cell, from = glide.running ? flick.goal : flick.contentY;
        if (top < from) flick.glideTo(top); else if (top + cell > from + flick.height) flick.glideTo(top + cell - flick.height);
        // A line far out of sight is not made yet: the list goes there at once.
        if (!list.itemAt(index)) { glide.stop(); flick.contentY = flick.goal }
        const item = list.itemAt(index);
        if (item) item.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    readonly property bool onHead: all.activeFocus
    function take(where) {
        if (where !== "head" && ready && items.length) return focusLine(where === "last" ? items.length - 1 : Math.min(items.length - 1, Math.max(line, Math.ceil(flick.contentY / cell))));
        all.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    function step(by) {
        if (onHead) return by > 0 ? focusLine(Math.ceil(flick.contentY / cell)) : false;
        if (line + by < 0) { all.forceActiveFocus(Qt.TabFocusReason); return true }
        return focusLine(line + by);
    }
    function artOf(id) { for (let index = 0; index < items.length; ++index) if (items[index].id === id) return list.itemAt(index); return null }
}
