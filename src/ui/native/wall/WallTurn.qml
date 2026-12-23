import QtQuick
import Tigerest.Native
import "../kit"

// From the posters to the lines and back. The works that both show take their pictures along: each flies
// from its place in the one to its place in the other. The other posters fade, the lines rise by themselves.
// The posters fly from the wall's own textures, so there is nothing to wait for. Turned round half way they
// fly back from where they are.
Item {
    id: views
    property var page
    property PosterField field
    property Item list: null                       // the WallList, while there is one
    property real beside: 0                        // where both begin
    property real above: 0                         // what is above that is under the top of the page
    property real below: height

    property real posters: 1                       // how much of the posters is there
    property real lines: 0                         // and of the lines
    property real at: 0                            // the pictures: 0 on the wall, 1 in the list
    property real rest: 1                          // of the pictures, once they have landed
    property var works: []                         // {id, poster, line: where it stands there, own: from the wall's textures, picture}
    property bool lined: false
    property bool sharp: false                     // the wall has got all of its posters meanwhile: the small ones give way to them

    // At once: the page is not looked at, or nothing may move.
    function settle(on) {
        lined = on;
        for (const one of [flight, fades, comes, leaves, late]) one.stop();
        land();
        works = [];
        posters = on ? 0 : 1; lines = on ? 1 : 0; at = lines;
    }
    function fly(on) {
        lined = on;
        leaves.stop(); late.stop(); rest = 1;       // or it would take the pictures away on their way, and the wall would never get its posters back
        if (!works.length && Theme.full && list) { sharp = false; works = shared() }
        const away = {};
        for (const one of works) { field.setAway(one.id, true); if (one.own || one.seen) away[one.id] = true }
        if (list) list.flown = away;
        flight.to = on ? 1 : 0; flight.restart();
        fades.to = on ? 0 : 1; fades.duration = Theme.time(on ? 200 : 340); fades.restart();
        comes.to = on ? 1 : 0; comes.duration = Theme.time(on ? 90 : 170); comes.restart();
    }
    function shared() {
        const all = [];
        for (const id of list.idsInSight()) {
            const card = field.posterRect(field.indexOf(id)), line = list.thumbOf(id);
            if (card.width <= 0 || !line || card.y < above - 4 || card.y > below - 30) continue;
            all.push({id: id, poster: Qt.rect(beside + card.x, card.y, card.width, card.height), line: Qt.rect(list.parent.x + line.x, list.parent.y + line.y, line.width, line.height), own: field.has(id), picture: list.pictureOf(id)});
        }
        return all;
    }
    // A small picture is there: only now its line gives it up.
    function seen(one) {
        one.seen = true;
        if (list && flight.running) list.flown = Object.assign({}, list.flown, {[one.id]: true});
    }
    function land() {
        for (const one of works) field.setAway(one.id, false);
        if (list) list.flown = {};
    }
    // Scrolled, drawn to another size or fed with other works while they fly: they are where they belong.
    function hurry() { if (works.length || flight.running) settle(lined) }
    onWidthChanged: hurry()
    onHeightChanged: hurry()

    NumberAnimation {
        id: flight
        target: views; property: "at"; duration: Theme.time(520, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.flight }
        onFinished: { views.land(); if (views.lined || views.field.filled) leaves.restart(); else late.restart() }
    }
    NumberAnimation { id: fades; target: views; property: "posters"; easing.type: Easing.OutCubic }
    NumberAnimation { id: comes; target: views; property: "lines"; easing.type: Easing.OutCubic }
    NumberAnimation { id: leaves; target: views; property: "rest"; to: 0; duration: Theme.time(140); easing.type: Easing.OutCubic; onFinished: { views.works = []; views.rest = 1 } }
    // The wall stands somewhere else than before and has not got all of its posters yet: the small ones stay for a moment.
    Timer { id: late; interval: 600; onTriggered: if (views.works.length) leaves.restart() }
    Connections { target: views.field; enabled: views.works.length > 0; function onFilledChanged() { if (!views.field.filled) return; views.sharp = true; if (late.running) { late.stop(); leaves.restart() } } }

    Repeater {
        model: views.works
        Item {
            id: flyer
            required property var modelData
            required property int index
            readonly property bool own: modelData.own || views.sharp
            readonly property rect from: modelData.poster
            readonly property rect to: modelData.line
            // One after the other, whichever way they go.
            readonly property real part: Math.max(0, Math.min(1, views.at * 1.2 - .2 * index / views.works.length))
            x: from.x + (to.x - from.x) * part; y: from.y + (to.y - from.y) * part
            opacity: views.rest
            z: -index
            Picture {
                visible: !flyer.own
                away: !ready
                onReadyChanged: if (ready && !flyer.modelData.seen) views.seen(flyer.modelData)
                width: flyer.to.width; height: flyer.to.height; radius: 5; fade: 0
                source: visible ? flyer.modelData.picture : ""
                color: "#29303e"; colorTo: "#18202b"; colorAngle: 140
                transformOrigin: Item.TopLeft
                scale: flyer.from.width / flyer.to.width + (1 - flyer.from.width / flyer.to.width) * flyer.part
            }
            PosterSprite {
                visible: flyer.own
                field: visible ? views.field : null; key: flyer.modelData.id
                width: flyer.from.width; height: flyer.from.height; radius: Theme.radius.card
                transformOrigin: Item.TopLeft
                scale: 1 + (flyer.to.width / flyer.from.width - 1) * flyer.part
            }
        }
    }
}
