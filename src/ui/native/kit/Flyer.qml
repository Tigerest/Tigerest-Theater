import QtQuick
import Tigerest.Native

// The picture on its way from one page to another. fly() again while it is under way goes on from
// where it is.
//
// options: {ms, radiusFrom, radiusTo, starts(), done(), lookFrom, lookTo, aim(): rect, follows: Item, land}
//   starts    called when it is really drawn (its texture takes a frame or more): what it stands for can be hidden
//   look      how the picture is drawn at that end, as Picture's properties: {feather, shadeLeft, shadeLow, focusPoint, zoom,
//             opacity, shadow: share of the usual, veils: words stand on it and the page keeps it: the picture comes
//             over them instead of being there at once}; left out: a plain card
//   aim       where the goal is now; asked while it flies, for a page that moves meanwhile
//   looks     (): {look, radius}: how the picture is drawn there now; asked with aim
//   follows   a page whose flyingPicture may still change: the picture changes with it
//   land      the picture of the goal, when it is another one: it fades into that one on the way
//   waits     (): bool: the goal has nothing to show yet. The picture stays there until it has
Picture {
    id: flyer
    property rect from
    property rect to
    property real radiusFrom: 12
    property real radiusTo: 12
    property var lookFrom: plain
    property var lookTo: plain
    property var aim: null
    property var looks: null
    property var waits: null
    property string land
    property real finest: 0
    property Item follows: null
    property real t: 0
    property var starts: null
    property var done: null
    readonly property bool flying: hold.running || way.running || stay.running
    readonly property var plain: ({feather: Qt.vector4d(0, 0, 0, 0), shadeLeft: Qt.vector4d(0, 0, 0, 0), shadeLow: Qt.vector4d(0, 1, 0, 1), focusPoint: Qt.point(.5, .5), zoom: 1, opacity: 1, shadow: 1})
    visible: false
    x: from.x + (to.x - from.x) * t; y: from.y + (to.y - from.y) * t
    width: from.width + (to.width - from.width) * t; height: from.height + (to.height - from.height) * t
    radius: radiusFrom + (radiusTo - radiusFrom) * t
    function mix(a, b) { return a + (b - a) * t }
    function mixed(a, b) { return Qt.vector4d(mix(a.x, b.x), mix(a.y, b.y), mix(a.z, b.z), mix(a.w, b.w)) }
    property real veil: 1
    NumberAnimation { id: veils; target: flyer; property: "veil"; from: 0; to: 1; duration: Theme.time(100) }
    opacity: veil * mix(lookFrom.opacity, lookTo.opacity)
    feather: mixed(lookFrom.feather, lookTo.feather)
    shadeLeft: mixed(lookFrom.shadeLeft, lookTo.shadeLeft)
    shadeLow: mixed(lookFrom.shadeLow, lookTo.shadeLow)
    zoom: mix(lookFrom.zoom, lookTo.zoom)
    focusPoint: Qt.point(mix(lookFrom.focusPoint.x, lookTo.focusPoint.x), mix(lookFrom.focusPoint.y, lookTo.focusPoint.y))
    readonly property real high: Math.sin(Math.PI * Math.min(1, t))
    shadow: Qt.rgba(0, 0, 0, (.25 + .45 * high) * mix(lookFrom.shadow, lookTo.shadow)); shadowBlur: 20 + 50 * high; shadowAt: Qt.point(0, 8 + 26 * high)
    fade: 0
    // It sets out with the picture as the card had it, which is there at once; a finer one comes on the way.
    onTChanged: {
        if (!way.running) return;
        follow();
        change();
        if (t > .4 && finest > ask) ask = finest;
    }
    // The other picture may be known before it sets out (a page that was opened before has it), on the way, or only at the
    // end. It is asked for as fine as the goal shows it: a finer copy that came later would end the fade at once.
    property bool turned: false
    function change() {
        if (!land.length || !ready && !follows) return;
        fade = Theme.time(260); ask = finest; source = land; land = ""; turned = true;
    }
    readonly property bool fades: turned && !complete && !failed
    function follow() {
        const goal = aim ? aim() : null;
        if (goal && goal.width > 20 && goal !== to) {
            const part = (a, b, c) => b === c ? a : (mix(a, b) - c * t) / (1 - t);
            if (t < .98) from = Qt.rect(part(from.x, to.x, goal.x), part(from.y, to.y, goal.y), part(from.width, to.width, goal.width), part(from.height, to.height, goal.height));
            to = goal;
        }
        if (looks) { const now = looks(); turnTo(whole(now.look), now.radius) }
    }
    // Copies: a point or a vector that is read from a property goes on to be what the property is.
    function whole(look) {
        const all = Object.assign({}, plain, look || {}), four = v => Qt.vector4d(v.x, v.y, v.z, v.w);
        return Object.assign(all, {feather: four(all.feather), shadeLeft: four(all.shadeLeft), shadeLow: four(all.shadeLow), focusPoint: Qt.point(all.focusPoint.x, all.focusPoint.y)});
    }
    // The goal is somewhere else, or drawn in another way, than when it set out: from where and how it is now it goes on to that.
    function turnTo(look, round) {
        if (t < .98) {
            const part = (a, b, c) => b === c ? a : (mix(a, b) - c * t) / (1 - t), four = (a, b, c) => Qt.vector4d(part(a.x, b.x, c.x), part(a.y, b.y, c.y), part(a.z, b.z, c.z), part(a.w, b.w, c.w));
            const a = lookFrom, b = lookTo;
            lookFrom = {feather: four(a.feather, b.feather, look.feather), shadeLeft: four(a.shadeLeft, b.shadeLeft, look.shadeLeft), shadeLow: four(a.shadeLow, b.shadeLow, look.shadeLow),
                focusPoint: Qt.point(part(a.focusPoint.x, b.focusPoint.x, look.focusPoint.x), part(a.focusPoint.y, b.focusPoint.y, look.focusPoint.y)),
                zoom: part(a.zoom, b.zoom, look.zoom), opacity: part(a.opacity, b.opacity, look.opacity), shadow: part(a.shadow, b.shadow, look.shadow), veils: a.veils};
            radiusFrom = part(radiusFrom, radiusTo, round);
        }
        lookTo = look; radiusTo = round;
    }
    Connections { target: flyer.follows; ignoreUnknownSignals: true; function onFlyingPictureChanged() { if (flyer.flying && flyer.follows.flyingPicture) { flyer.land = flyer.follows.flyingPicture; if (!hold.running) flyer.change() } } }
    FrameAnimation { id: hold; onTriggered: if (flyer.settled || elapsedTime > .09 || Ui.busy) flyer.begin() }
    function begin() { hold.stop(); const tell = starts; starts = null; if (tell) tell(); if (lookFrom.veils) veils.start(); way.start() }
    FrameAnimation {
        id: stay
        onTriggered: { flyer.follow(); if (Ui.busy || elapsedTime > 4 || !flyer.empty() && (!flyer.fades || elapsedTime > .6)) { stop(); flyer.finish() } }
    }

    function empty() { return !!waits && waits() }

    function fly(picture, start, end, options) {
        const goal = options || {};
        const by = Screen.devicePixelRatio * (Kit.pictures ? Kit.pictures.zoom : 1);
        if (flying) {
            hold.stop(); stay.stop();
            const now = whole({feather: feather, shadeLeft: shadeLeft, shadeLow: shadeLow, focusPoint: focusPoint, zoom: zoom, opacity: opacity, shadow: mix(lookFrom.shadow, lookTo.shadow)});
            way.stop(); veils.stop(); veil = 1; start = Qt.rect(x, y, width, height); radiusFrom = radius; lookFrom = now;
            if (done) { const before = done; done = null; before() }
        } else { radiusFrom = goal.radiusFrom === undefined ? 12 : goal.radiusFrom; lookFrom = whole(goal.lookFrom) }
        radiusTo = goal.radiusTo === undefined ? 12 : goal.radiusTo; lookTo = whole(goal.lookTo);
        aim = null; looks = null; follows = null; land = ""; turned = false;
        const same = visible && ready && source === picture;
        fade = 0; from = start; to = end; t = 0;
        finest = Math.round(end.width * by); ask = Math.round(start.width * by);
        source = picture;
        aim = goal.aim || null; looks = goal.looks || null; follows = goal.follows || null; waits = goal.waits || null; land = goal.land && goal.land !== picture ? goal.land : "";
        starts = goal.starts || null; done = goal.done || null;
        veil = lookFrom.veils ? 0 : 1; visible = true;
        way.duration = Theme.time(goal.ms || Theme.fly, "move");
        if (same) begin(); else hold.restart();
    }
    function stop() { if (!flying) return; hold.stop(); way.stop(); stay.stop(); finish() }
    function finish() { visible = false; veils.stop(); veil = 1; starts = null; aim = null; looks = null; follows = null; waits = null; land = ""; turned = false; source = ""; const then = done; done = null; if (then) then() }
    NumberAnimation { id: way; target: flyer; property: "t"; from: 0; to: 1; easing { type: Easing.BezierSpline; bezierCurve: Theme.flight } onFinished: if (flyer.empty() || flyer.fades) stay.restart(); else flyer.finish() }
}
