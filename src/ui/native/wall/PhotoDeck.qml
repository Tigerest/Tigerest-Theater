import QtQuick
import Tigerest.Native
import "../kit"

// What was opened out of a directory, as one large picture. The photos of that directory lie beside it: a finger, an arrow
// key or a button goes on to the next. Two fingers or a double tap bring a photo nearer, and then a finger moves it about.
Item {
    id: deck
    property var photos: []                        // what can be gone through, in its order
    property int at: 0                             // the one on show
    property rect room                             // where a picture lies that is not enlarged
    readonly property bool turns: (photos[at] || {}).kind === "photo"
    readonly property bool enlarged: near > 1.01
    property real near: 1
    property real offX: 0                          // how far it was moved out of `room`
    property real offY: 0
    property real slid: 0                          // on the way from one to the next: how far all of them are from their places
    signal turned(int by)                          // to the next one or the one before, also where there is none yet
    clip: true
    onVisibleChanged: flat()
    onRoomChanged: if (enlarged) Qt.callLater(keep)

    function flat() { zooming.stop(); sliding.stop(); near = 1; offX = offY = slid = 0 }
    function turn(by) {
        const was = at, from = slid;
        turned(by);
        if (at === was) { sliding.restart(); return }
        flat();
        slid = Math.max(-width, Math.min(width, from + by * width));
        sliding.restart();
    }
    // An enlarged photo covers the page as far as it can: no edge of it comes further in than it must.
    function within(by, from, size, large, all) {
        const edge = from + by + (size * near - large) / 2;
        return by - edge + (large > all ? Math.max(all - large, Math.min(0, edge)) : from + (size - large) / 2);
    }
    function keep() {
        const shape = shown.ready && shown.aspect || room.width / room.height;
        offX = within(offX, room.x, room.width, Math.min(room.width, room.height * shape) * near, width);
        offY = within(offY, room.y, room.height, Math.min(room.height, room.width / shape) * near, height);
    }
    readonly property Item shown: panes.count > 2 ? panes.itemAt(at % 3) : null
    // Until the photo is there nobody knows its shape: one that was enlarged before comes to its place then.
    readonly property bool there: shown !== null && shown.ready
    onThereChanged: if (there) { zooming.complete(); if (enlarged) keep() }
    // What lay under `from` comes under `to`.
    function bring(size, from, to, was) {
        const by = size / was.near;
        near = size;
        offX = to.x - room.x - (from.x - room.x - was.offX) * by;
        offY = to.y - room.y - (from.y - room.y - was.offY) * by;
        keep();
    }
    function toggle(point) {
        if (!turns) return;
        zooming.complete();
        const was = {near: near, offX: offX, offY: offY};
        bring(enlarged ? 1 : 2.5, point, point, was);
        nearer.to = near; aside.to = offX; down.to = offY;
        near = was.near; offX = was.offX; offY = was.offY;
        zooming.restart();
    }
    ParallelAnimation {
        id: zooming
        NumberAnimation { id: nearer; target: deck; property: "near"; duration: Theme.time(280, "move"); easing.type: Easing.OutCubic }
        NumberAnimation { id: aside; target: deck; property: "offX"; duration: Theme.time(280, "move"); easing.type: Easing.OutCubic }
        NumberAnimation { id: down; target: deck; property: "offY"; duration: Theme.time(280, "move"); easing.type: Easing.OutCubic }
    }
    NumberAnimation { id: sliding; target: deck; property: "slid"; to: 0; duration: Theme.time(360, "move"); easing.type: Easing.OutCubic }

    Repeater {
        id: panes
        model: 3
        Picture {
            id: pane
            required property int index
            // Each keeps its photo while it comes to the middle and leaves it, so the ones beside it are there already.
            readonly property int place: deck.at - 1 + (index + 4 - deck.at % 3) % 3
            readonly property bool main: place === deck.at
            readonly property var row: deck.photos[place] || null
            objectName: main ? "directory-picture" : ""
            visible: main || row !== null
            x: deck.room.x + (place - deck.at) * deck.width + deck.slid + (main ? deck.offX : 0)
            y: deck.room.y + (main ? deck.offY : 0)
            width: deck.room.width; height: deck.room.height
            transformOrigin: Item.TopLeft; scale: main ? deck.near : 1
            radius: 12; contain: true; color: Theme.raised; urgency: main ? 0 : 1
            ask: main && deck.enlarged ? 2048 : 0; patience: 1       // the photo it had before is another one: gone at once, however long this one takes
            source: row ? row.full || row.picture || "" : ""
            Icon { anchors.centerIn: parent; visible: !pane.ready; name: !pane.row ? "image" : pane.row.kind === "audio" ? "audio" : pane.row.kind === "video" ? "video" : "image"; width: 48; height: 48; color: Theme.faint }
        }
    }

    TapHandler {
        // Four quick ones are there and back again. On an arrow two are two photos further.
        onTapped: point => { if (tapCount % 2 === 0 && ![before, after].some(one => one.visible && one.contains(one.mapFromItem(deck, point.position)))) deck.toggle(point.position) }
    }
    DragHandler {
        id: pull
        property point last
        property real from: 0
        property real speed: 0
        property double movedAt: 0
        enabled: deck.turns
        acceptedDevices: deck.enlarged ? PointerDevice.AllDevices : PointerDevice.TouchScreen
        target: null
        yAxis.enabled: deck.enlarged
        onTranslationChanged: if (active) follow()
        function follow() {
            const point = centroid.position, by = point.x - last.x;
            if (deck.enlarged) { deck.offX += by; deck.offY += point.y - last.y; deck.keep() }
            else {
                from = Math.max(-deck.width, Math.min(deck.width, from + by));
                deck.slid = deck.photos[deck.at - Math.sign(from)] ? from : from * .3;
            }
            last = point; speed = centroid.velocity.x; movedAt = Date.now();
        }
        onActiveChanged: {
            if (active) { zooming.complete(); sliding.stop(); last = centroid.position; from = deck.slid; speed = 0; return }
            if (deck.enlarged || !deck.slid) return;
            // Far enough, or let go in the middle of a stroke that way.
            const by = -Math.sign(from), flick = Date.now() - movedAt < 100 && speed * from > 0 && Math.abs(speed) > 300;
            if (Math.abs(from) > deck.width * .3 || flick && Math.abs(from) > 12) deck.turn(by); else sliding.restart();
        }
    }
    PinchHandler {
        property var was
        property point first
        enabled: deck.turns
        acceptedDevices: PointerDevice.TouchScreen
        target: null
        onActiveChanged: if (active) { zooming.complete(); first = centroid.position; was = {near: deck.near, offX: deck.offX, offY: deck.offY} }
        onScaleChanged: follow()
        onTranslationChanged: follow()
        function follow() { if (active && activeScale > 0 && activeScale < 100) deck.bring(Math.max(1, Math.min(5, was.near * activeScale)), first, centroid.position, was) }
    }

    component Arrow: Press {
        property int by
        width: 44; height: 44; radius: 14; focusPolicy: Qt.NoFocus
        y: deck.room.y + (deck.room.height - height) / 2
        visible: !Kit.touchInput && deck.turns && !!deck.photos[deck.at + by]
        onClicked: deck.turn(by)
        background: Picture { radius: 14; color: parent.hot ? "#f52b313f" : "#eb202532"; line: Theme.fade(Theme.accent, .5) }
        contentItem: Item { Icon { anchors.centerIn: parent; name: by < 0 ? "back" : "next"; stroke: 3; color: Theme.accent } }
    }
    Arrow { id: before; objectName: "photo-previous"; by: -1; x: deck.room.x + 12; tip: "上一张" }
    Arrow { id: after; objectName: "photo-next"; by: 1; x: deck.room.x + deck.room.width - width - 12; tip: "下一张" }
}
