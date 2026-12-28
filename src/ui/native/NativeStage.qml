import QtQuick
import Tigerest.Native
import "kit"
import "home"
import "wall"
import "work"

// The stage of the native pages: the ground, one page at a time, the bar the pages share, and what
// lies over all of them. It decides from nativePages.view which page is shown and moves between them.
//
// ==== A page (home/HomePage.qml, wall/WallPage.qml, work/WorkPage.qml) ====
//
// is a FocusScope as large as the stage. The stage makes it, keeps it (the home, the wall of each
// library, the last three works) and sets (a work's page is made in advance, with an empty view)
//   view       what the bridge said of it last ({name, itemId, libraryId, isBack, ...}); for a work that is
//              only just being opened {name: 'item', itemId, itemType, card: what openItem() was given}
//   current    it is the page on show. The stage moves the focus into it
//   busy       it is covered by a video or a web window, or not on show: no timers, no motion
// Optional; the stage looks whether they are there:
//   property bool ownBar        it brings its own bar (the wall); the stage's goes
//   property bool plain         it stands on the wall's plain ground
//   property string ambient     the address of a picture for the ground
//   property bool scrolled      something has run under the bar
//   property bool ready         false: nothing to see yet (the startup cover waits for it)
//   function enter(how)         it comes on show; how: 'open' 'back' 'slide' 'first'
//   function leave()            it goes
//   function leftAt(): object   a work's page: where it stands, asked for when it is given up. The one that is made
//                               instead of it on the way back gets it as 'place' before anything else
//   function handleBack(): bool           a panel or a search of its own was closed
//   function hostAction(action): bool     from a remote: up down left right enter menu home search ...
//   function barLink(what, item): bool    a link or tool of the bar it wants to do itself
//   function placeOf(id): rect            where the picture of a work stands, in this page; null: not in sight.
//                                         On the page of the work itself: where its large picture is
//   function setAway(id, away)            that picture is flying: do not draw it
//   function radiusOf(id): real
//   function lookOf(id): object           how that picture is drawn, for the flight (see kit/Flyer.qml)
//   property string flyingPicture         a work's page: its large picture. posterPicture: the upright one it came from
//   property bool landed                  false: the large picture is not loaded yet, what flew there stays
//   function adopts(view): bool           the page can show this work instead of its own (another episode of the season):
//   function adopt(view)                  then it is not another page that comes, the same one is given the view
//   function places(): object             places for the first-run tour: {name: Item | rect | {x, y, width,
//                                         height, id?, radius?}}. Not `anchors`: every Item has that already
//
// Pages open a work with Ui.openItem({id, type, title, picture, from: the Item with the picture, origin, look: as in
// lookOf(), when it is not a plain card});
// everything else goes through Ui.call(method, args, done). Topics come through Topic { name: … }.
FocusScope {
    id: stage

    property real zoom: 1                          // web.zoomFactor
    property real webScale: 1                      // CSS px of the web page to one of the stage's own
    property var over: [0, 0, 0, 0]                // left, top, right, bottom: under the system's bars, in the stage's own pixels
    property var webAt: [0, 0]                     // left, top: where the web page begins in the window
    Binding { target: Ui; property: "webScale"; value: stage.webScale }
    Binding { target: Ui; property: "webLeft"; value: stage.webAt[0] }
    Binding { target: Ui; property: "webTop"; value: stage.webAt[1] }
    Binding { target: Theme; property: "overLeft"; value: stage.over[0] }
    Binding { target: Theme; property: "overTop"; value: stage.over[1] }
    Binding { target: Theme; property: "overRight"; value: stage.over[2] }
    Binding { target: Theme; property: "overBottom"; value: stage.over[3] }
    property bool covered: false                   // set by the preview; the client says it through nativePages.active
    readonly property bool busy: covered || nativePages.active === false || !visible
    readonly property bool ready: !page || page.ready !== false
    // Coming back from a window or a video must not bring up the keyboard of the screen for a field used before.
    onBusyChanged: if (busy && Kit.touchInput && holding && holding.cursorPosition !== undefined) holding.focus = false
    property Item page: null                       // the one on show
    readonly property var pages: ({})              // by key
    property var kept: []                          // keys of works and walls, the last one used at the end
    property var stood: ({})                       // by key: where the works stood whose pages were given up
    property var pending: null                     // a work that was opened here and that the web page has not confirmed yet
    property var leaving: null                     // one that was left before that: {work, asked, then}, see turnBack()

    // Whether the keyboard was what moved in the page last. webview.qml gives the focus back after a window or the
    // player, and what has it then shows it as before.
    property bool marked: false
    property bool held: false
    readonly property Item holding: activeFocus ? Window.activeFocusItem : null
    readonly property bool marks: holding !== null && holding.visualFocus === true
    onHoldingChanged: { if (held && holding && holding.focusReason !== Qt.ActiveWindowFocusReason) marked = marks; held = holding !== null }
    onMarksChanged: if (held && holding && holding.activeFocus && holding.focusReason !== Qt.ActiveWindowFocusReason) marked = marks

    // Tab on a page where nothing has the focus yet: Qt would begin with the first item of the window, its own buttons.
    function tab(event, on) {
        const next = holding ? holding.nextItemInFocusChain(on) : null;
        event.accepted = next !== null && next !== holding;
        if (event.accepted) next.forceActiveFocus(on ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }
    Keys.onTabPressed: event => tab(event, true)
    Keys.onBacktabPressed: event => tab(event, false)

    Accessible.role: Accessible.Pane
    readonly property var host: Window.window
    onHostChanged: Kit.watchWheel(host)
    Binding { target: Theme; property: "width"; value: inside.width }
    Binding { target: Theme; property: "height"; value: inside.height }
    Binding { target: Theme; property: "prefs"; value: nativePages.prefs || ({}) }
    Binding { target: Ui; property: "busy"; value: stage.busy }
    Binding { target: Theme; property: "still"; value: stage.busy }
    Component.onCompleted: {
        Ui.host = nativePages; Ui.stage = stage; Ui.layer = overlay;
        if (Kit.pictures) Kit.pictures.zoom = Qt.binding(() => stage.zoom);
        follow();
    }

    // The software renderer knows none of the materials here, OpenGL before 3.0 none of the shaders: the web pages stay.
    // (Before there is a context its version is not known: Unspecified.)
    readonly property bool bare: GraphicsInfo.api === GraphicsInfo.Software
        || GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.renderableType !== GraphicsInfo.SurfaceFormatUnspecified && GraphicsInfo.majorVersion < 3
    onBareChanged: if (bare) Qt.callLater(() => nativePages.fail(GraphicsInfo.api === GraphicsInfo.Software ? "the software renderer cannot draw the native pages" : "OpenGL " + GraphicsInfo.majorVersion + "." + GraphicsInfo.minorVersion + " cannot draw the native pages"))

    // ---- Which page ------------------------------------------------------------------------
    readonly property var works: ["Series", "Season", "Episode", "Movie"]
    function keyOf(view) {
        if (!view || !view.name) return "";
        if (view.name === "home") return "home";
        if (view.browse) return "browse:" + view.browse.id;
        if (view.name === "favorites") return "browse:tigerest-favorites";
        if (view.name === "item" && ["Program", "TvChannel", "Timer", "SeriesTimer"].includes(view.itemType)) return "";      // the server's own pages
        if (view.name === "item" && view.itemId && view.itemType && !works.includes(view.itemType)) return "browse:" + view.itemId;
        if ((view.name === "wall" || view.name === "schedule") && view.libraryId) return "wall:" + view.libraryId;
        if (view.name === "item" && view.itemId && works.includes(view.itemType)) return "work:" + view.itemId;
        return "";
    }
    function make(key, view, place) {
        const kind = key.split(":")[0];
        if (kind === "work" && making) making.forceCompletion();
        if (kind === "work" && spare) { const ready = spare; spare = null; ready.place = place; pages[key] = ready; return ready }
        const made = (kind === "home" ? homePage : kind === "wall" ? wallPage : kind === "browse" ? libraryPage : workPage).createObject(holder, Object.assign(place ? {place: place} : {}, {view: view, visible: false}));
        if (!made) { nativePages.fail("the page " + kind + " could not be made"); return null }
        pages[key] = made;
        return made;
    }
    // Making a page takes longer than a frame: the next work's is made when no wheel has turned for a while, and
    // in small parts between the frames. A work opened before that has the rest of it made at once.
    property Item spare: null
    property var making: null
    Timer {
        id: ahead
        interval: 1200
        running: stage.page !== null && stage.spare === null && stage.making === null && !stage.busy && !flyer.flying
        onTriggered: {
            const made = workPage.incubateObject(holder, {view: {}, visible: false});
            if (!made) return;
            const over = () => { stage.making = null; if (made.status === Component.Ready) stage.spare = made.object };
            if (made.status !== Component.Loading) return over();
            stage.making = made;
            made.onStatusChanged = status => { if (status !== Component.Loading) over() };
        }
    }
    // Pages that have not been seen for long are given up.
    function keep(key) {
        const kind = key.split(":")[0], most = Kit.mobile ? 2 : kind === "work" ? 3 : 4;
        if (kind === "home") return;
        const same = kept.filter(one => one !== key && one.startsWith(kind + ":"));
        while (same.length >= most) { const old = same.shift(); if (pages[old] && pages[old] !== page) { if (pages[old].leftAt) stood[old] = pages[old].leftAt(); pages[old].destroy(); delete pages[old]; kept = kept.filter(one => one !== old) } }
        kept = kept.filter(one => one !== key).concat([key]);
    }
    function forget() {
        flyer.stop();
        Ui.forget();
        for (const key of Object.keys(pages)) { pages[key].destroy(); delete pages[key] }
        if (making) making.forceCompletion();
        if (spare) { spare.destroy(); spare = null }
        page = null; kept = []; stood = ({}); localLibrary = null; leftLibraries = []; pending = leaving = null; late.stop();
    }

    // A directory doesn't need an Emby/Jellyfin history entry. Keep its
    // underlying page alive while the viewer browses, including during play.
    property var localLibrary: null
    property var leftLibraries: []                 // the ones the web page went on from, the last at the end: Back leads to them again
    function browse(row) {
        // QVariantMap properties are live references in QML. Snapshot the
        // route so a real switch (e.g. to the schedule) can be distinguished
        // from a repeat notification of the page below us.
        const base = Object.assign({}, nativePages.view);
        if (!row.id || !base.name || !nativePages.session.signedIn) return;
        if (row.replace && base.libraryId !== row.id) return;
        const view = {name: row.kind === "favorites" ? "favorites" : "wall", libraryId: row.id, browse: row};
        const history = localLibrary ? localLibrary.history.concat([localLibrary.view]).filter(old => keyOf(old) !== keyOf(view)) : [];
        localLibrary = {base: base, view: view, history: history.slice(Kit.mobile ? -1 : -3)};
        show(keyOf(view), view, "slide", null);
        nativePages.setCovering(true, view.name);
    }
    function exitLibrary(toBase) {
        if (!localLibrary) return false;
        // To the place below them all, or to the directory that stands for it.
        const history = toBase ? localLibrary.history.filter(old => old.browse.replace) : localLibrary.history;
        const restore = history.length && pages[keyOf(history[history.length - 1])];
        if (!restore && localLibrary.view.browse.replace) return false;
        const before = restore ? history[history.length - 1] : localLibrary.base;
        const key = keyOf(before);
        if (!key) return false;
        localLibrary = restore ? {base: localLibrary.base, view: before, history: history.slice(0, -1)} : null;
        show(key, before, "back", null);
        nativePages.setCovering(true, before.name);
        return true;
    }

    // Home while the home is only covered: the web page is there already and says nothing.
    function goHome() {
        leftLibraries = [];
        if (!localLibrary || localLibrary.base.name !== "home") return false;
        if (pending) turnBack();
        return exitLibrary(true);
    }
    function returnToWall(id) {
        return !!localLibrary && localLibrary.base.name === "wall" && localLibrary.base.libraryId === id && exitLibrary(true);
    }

    function follow() {
        const view = Object.assign({}, nativePages.view), session = nativePages.session;
        if (!nativePages.connected || !view.name) return;
        if (!view.libraryId && view.params) view.libraryId = view.params.parentId || view.params.topParentId || "";
        if (session && session.signedIn === false) { nativePages.setCovering(false, ""); return }
        // The bridge may not know the kind of a work that was opened here.
        for (const own of [pending, leaving && leaving.work]) if (own && view.name === "item" && !view.itemType && view.itemId === own.id) view.itemType = own.type;
        // The player lies over the page it was started from. A page whose kind is not known yet is waited for.
        if (view.name === "player" || (view.phase === "before" || view.waitingForType) && view.name === "item" && !view.itemType) return;
        const samePlace = base => base.name === view.name && (base.libraryId || "") === (view.libraryId || "") && base.itemId === view.itemId;
        // The web page is back below the directory: whatever waited for that goes on.
        const arrived = () => { if (leaving && leaving.asked && view.phase !== "before") goOn() };
        if (localLibrary) {
            if (samePlace(localLibrary.base)) return arrived();
            leftLibraries = leftLibraries.concat([localLibrary]).slice(-4);
            localLibrary = null;
        }
        let at = leftLibraries.length - 1;
        while (at >= 0 && !samePlace(leftLibraries[at].base)) --at;
        if (at >= 0) {
            const previous = leftLibraries[at];
            leftLibraries = leftLibraries.slice(0, at);
            if ((view.isBack || view.isRestored) && pages[keyOf(previous.view)]) {
                localLibrary = previous;
                if (!pending) { show(keyOf(previous.view), previous.view, "back", null); nativePages.setCovering(true, previous.view.name) }
                return arrived();
            }
        }
        const key = keyOf(view);
        if (leaving) {
            if (view.seq !== undefined && leaving.work.seq !== undefined && view.seq <= leaving.work.seq) return;
            if (key === leaving.work.key) {
                if (view.phase !== "before" && !leaving.asked) { leaving.asked = true; late.restart(); Ui.call("back", {left: leaving.work.id}, () => {}) }
                return;
            }
            if (view.phase === "before") return;
            goOn();
            if (pending) return;
        }
        if (pending) {
            if (key === pending.key) { pending = null; late.stop() }
            else if (view.phase === "before" || view.seq !== undefined && pending.seq !== undefined && view.seq <= pending.seq) return;
            else { pending = null; late.stop() }
        }
        if (!key) { nativePages.setCovering(false, ""); if (page && page.leave) page.leave(); if (page) page.current = false; page = null; return }
        show(key, view, view.isBack || view.isRestored ? "back" : "", view.from || null);
        nativePages.setCovering(true, view.name);
    }

    function show(key, view, how, from) {
        const place = how === "back" && stood[key] || null;
        delete stood[key];
        if (page && !pages[key] && page.adopts && page.adopts(view)) {
            delete pages[keyNow]; kept = kept.filter(one => one !== keyNow);
            keyNow = key; pages[key] = page; keep(key);
            Ui.closeMenu(false);
            gate.shut();
            const card = page.placeOf(view.itemId);          // before it is the one that is shown large
            page.adopt(view);
            if (!fly(page, page, "open", page.view, from, card)) { flyer.stop(); page.setAway(page.itemId, false) }
            return;
        }
        const next = pages[key] || make(key, view, place), last = page;
        if (!next) return;
        const lastQuery = next.view.browse && next.view.browse.text;
        next.view = view;
        keep(key);
        if (next === last) {
            if (view.browse && (how === "slide" || next.directory.kind === "search" && view.browse.text !== lastQuery)) next.enter(how);
            return;
        }
        const level = one => one === "home" ? 0 : one.startsWith("wall:") || one.startsWith("browse:") ? 1 : 2, before = keyNow;
        keyNow = key;
        if (!how) how = !last ? "first" : level(before) < 2 && level(key) < 2 && (view.name === "schedule" || before === "home" && view.name !== "wall" || key === "home") ? "slide" : "open";
        page = next;
        gate.shut();
        if (last) { last.current = false; if (last.leave) last.leave() }
        // A cached page can receive a queued model as soon as it becomes current.
        if (next.beforeEnter) next.beforeEnter(how);
        next.current = true;
        // The page that was left for a web page still stands there, and nothing takes its place on the way back. The
        // whole stage may be out of sight here: then "visible" says no for every page.
        if (!last) for (const other of Object.values(pages)) if (other !== next) { moverOf(other).stop(); other.visible = false }
        turn(last, next, how, level(key) < level(before) || how === "back" ? -1 : 1);
        // What is still on its way to a page that is left has nowhere to land.
        if (!fly(last, next, how, view, from)) flyer.stop();
        if (next.enter) next.enter(how);
        // Behind the player or a window of the web page the new page is only the one that gets the keys later.
        if (stage.activeFocus) next.forceActiveFocus(Qt.OtherFocusReason);
        else next.focus = true;
        Ui.closeMenu(false);
        Ui.hideTip();
    }
    property string keyNow: ""

    // ---- Between two pages -----------------------------------------------------------------
    // Only opacity, scale and place; each page has its own movement, which goes on from where it is.
    function turn(last, next, how, way) {
        next.visible = true; next.z = 2;
        if (last) last.z = 1;
        const shift = how === "slide" ? 56 * way : 0;
        const start = moverOf(next);
        if (!start.running) { next.opacity = 0; next.scale = how === "open" ? 1.015 : how === "back" ? .99 : 1; next.x = shift }
        start.go({opacity: 1, scale: 1, x: 0, ms: how === "first" ? 420 : 340, curve: Theme.ease, hide: false});
        if (!last) return;
        const end = moverOf(last);
        end.go({opacity: 0, scale: how === "open" ? .985 : how === "back" ? 1.01 : 1, x: -shift, ms: how === "slide" ? 260 : 220, curve: Theme.dissolve, hide: true});
    }
    property var movers: []                        // one for each page, made with it
    function moverOf(page) {
        movers = movers.filter(one => one.page);
        const had = movers.find(one => one.page === page);
        if (had) return had;
        const made = movement.createObject(page, {page: page});
        movers.push(made);
        return made;
    }
    Component {
        id: movement
        ParallelAnimation {
            id: group
            property Item page
            property bool hides: false
            function go(goal) {
                stop();
                hides = goal.hide;
                fades.to = goal.opacity; fades.duration = Theme.time(goal.ms); fades.easing.bezierCurve = goal.curve;
                scales.to = goal.scale; scales.duration = Theme.time(goal.ms, "move"); scales.easing.bezierCurve = goal.curve;
                moves.to = goal.x; moves.duration = Theme.time(goal.ms, "move"); moves.easing.bezierCurve = goal.curve;
                start();
            }
            NumberAnimation { id: fades; target: group.page; property: "opacity"; easing.type: Easing.BezierSpline }
            NumberAnimation { id: scales; target: group.page; property: "scale"; easing.type: Easing.BezierSpline }
            NumberAnimation { id: moves; target: group.page; property: "x"; easing.type: Easing.BezierSpline }
            onFinished: if (hides && page) page.visible = false
        }
    }

    // The picture of the work goes with it, there and back. false: there is none to go. at: where it lay on the page, when
    // that page stays and shows another part now.
    function fly(last, next, how, view, from, at) {
        if (Theme.motion !== Kit.Full || busy) return false;
        const back = how === "back", workPage = back ? last : next, other = back ? next : last;
        if (!workPage || !workPage.placeOf) return false;
        const work = workPage.view || ({}), id = back ? work.itemId : view.itemId, card = view.card || null;
        if (!id) return false;
        let start = null, end = null, picture = "";
        const place = (page, id) => page && page.placeOf ? page.placeOf(id) : null;
        if (back) { start = place(workPage, id); end = place(other, id); picture = workPage.flyingPicture || "" }
        else {
            start = card && card.from ? Kit.rectIn(card.from, inside) : from && from.rect ? Ui.fromWeb(from.rect) : last === next ? at : place(other, id);
            end = place(next, id); picture = card ? card.picture : from ? from.picture : "";
        }
        if (!start || !end || !picture || start.width < 20 || end.width < 20) return false;
        // A page that stays glides to its top meanwhile, and the picture with it.
        if (start.y > height || start.y + start.height < 0 || last !== next && (end.y > height || end.y + end.height < 0)) return false;
        const away = on => { for (const one of [last, next]) if (one && one.setAway) one.setAway(id, on) };
        const round = page => page && page.radiusOf ? page.radiusOf(id) : 12, look = page => page && page.lookOf ? page.lookOf(id) : null;
        // One that only waits there for the page's own has arrived: the next begins at its card.
        if (!back && flyer.t >= 1) flyer.stop();
        // Under the words of the page that comes; over everything on the way back, and first over the cards it leaves.
        flyer.way = back ? 2 : last === next ? 1 : 0;
        // On the way back both pages wait until it is drawn (a frame or two): the large picture of the one would show through the other.
        const both = back ? [moverOf(last), moverOf(next)] : [], on = () => { for (const one of both) if (one && one.paused) one.resume() };
        for (const one of both) one.pause();
        flyer.fly(picture, start, end, {ms: back ? Theme.flyBack : Theme.fly, radiusFrom: card && card.radius !== undefined ? card.radius : last === next ? 12 : round(last), radiusTo: round(next), lookFrom: back ? look(last) : card && card.look || null, lookTo: look(next),
            aim: () => place(next, id), looks: () => ({look: look(next), radius: round(next)}), follows: back ? null : next, waits: back ? null : () => stage.page === next && next.landed === false, land: !back ? next.flyingPicture || "" : end.width < end.height ? workPage.posterPicture || "" : "", starts: () => { away(true); on() }, done: () => { away(false); on() }});
        // On the page that comes it is never seen before it lands; the other one keeps its own until this one is drawn.
        if (next !== last && next.setAway) next.setAway(id, true);
        return true;
    }

    // Called through Ui.openItem: the page of the work comes at once, the web page follows.
    function openItem(card) {
        const method = card.method || "open", args = card.args || {to: "item", id: card.id, origin: card.origin || "detail"};
        if (pending) return;
        const ask = run => { if (leaving) leaving.then = run; else run() };
        if (!works.includes(card.type)) { ask(() => Ui.call(method, args, ok => { if (!ok) Ui.say("没能打开，请再试一次") })); return }
        const key = "work:" + card.id, before = {key: keyNow, view: page ? page.view : null}, seq = nativePages.view ? nativePages.view.seq : undefined;
        if (key === keyNow) return;
        // The directory lies over the page of this very work: the web page is there already and would say nothing.
        const under = localLibrary && localLibrary.base;
        if (under && under.name === "item" && under.itemId === card.id) { under.itemType = under.itemType || card.type; if (exitLibrary(true)) return }
        const mine = {key: key, id: card.id, type: card.type, before: before, seq: seq, asked: false};
        pending = mine;
        late.restart();
        show(key, {name: "item", itemId: card.id, itemType: card.type, card: card}, "open", null);
        ask(() => {
            mine.asked = true;
            Ui.call(method, args, (ok, result) => {
                if (ok && !(result && result.moved === false)) return;
                if (pending === mine) giveUp();
                else if (leaving && leaving.work === mine) goOn();
            });
        });
    }
    function comeBack() {
        const before = pending.before;
        pending = null; late.stop();
        if (before.key && (pages[before.key] || page && page.adopts && page.adopts(before.view))) show(before.key, before.view, "back", null);
    }
    function giveUp() {
        if (pending) comeBack();
        Ui.say("没能打开，请再试一次");
    }
    // Back while the web page is still on its way to the work. The page before is here again at once. The web page
    // gets there and then goes back; whatever would lead it elsewhere waits, Emby would mix up two ways.
    function turnBack() {
        const mine = pending;
        comeBack();
        if (mine.asked) leaving = {work: mine, asked: false, then: null};
        else leaving.then = null;
        late.restart();
    }
    function goOn() {
        const next = leaving.then;
        leaving = null; late.stop();
        if (next) next();
        if (pending) late.restart();
    }
    // Longer than a disk needs to wake up; Back is there all the time.
    Timer { id: late; interval: 30000; onTriggered: { if (!stage.leaving) return stage.giveUp(); stage.goOn(); if (!stage.pending) stage.follow() } }

    Connections {
        target: nativePages
        function onViewChanged() { stage.follow() }
        function onSessionChanged() { stage.follow() }
        function onConnectedChanged() { stage.follow() }
        function onOverlayChanged() {
            const message = nativePages.overlay;
            if (Kit.mobile && !stage.busy && message.why === "toast" && message.notice) Ui.say(message.notice);
        }
        function onTold(topic, json) { Ui.read(topic, json) }
        function onReset() { stage.forget() }
    }

    // ---- From outside ----------------------------------------------------------------------
    function handleBack() {
        if (Ui.handleBack()) return true;
        if (page && page.handleBack && page.handleBack()) return true;
        if (pending) { turnBack(); return true }
        if (leaving) { leaving.then = () => Ui.call("back"); return true }
        return false;
    }
    function hostAction(action) {
        if (Ui.openMenu) {
            const menu = Ui.openMenu;
            if (action === "up") menu.step(-1); else if (action === "down") menu.step(1);
            else if (action === "enter" || action === "select") menu.choose(menu.at); else menu.close(true);
            return true;
        }
        if (action === "home" && goHome()) return true;
        return !!(page && page.hostAction && page.hostAction(action));
    }
    function testState() {
        return {page: keyNow, pages: Object.keys(pages), busy: busy, pending: pending !== null, leaving: leaving !== null, flying: flyer.flying, menu: Ui.openMenu !== null, zoom: zoom, motion: Theme.motion, marked: marked, spare: spare !== null};
    }
    // While the tour is there it hears where things are, and again when they move. The web page forgets
    // them with every page, a little after this one has changed: they are said again from time to time.
    Timer {
        id: tour
        property string told
        property var names: []
        property int rests: 0
        interval: 120; repeat: true; triggeredOnStart: true
        running: !!nativePages.overlay && nativePages.overlay.open === true && nativePages.overlay.why === "tour"
        onRunningChanged: told = ""
        onTriggered: stage.tellAnchors()
    }
    // The tour comes to a stop: what it speaks of may have been scrolled out of sight.
    Connections {
        target: Ui
        function onHeard(topic, data) {
            if (topic === "tour") stage.showPlace(data.at);
            else if (topic === "home.browse") stage.browse(data);
        }
    }
    function named(item, name) {
        if (item.objectName === name && item.visible && item.height > 0) return item;
        for (const one of item.children) { const found = one.visible ? named(one, name) : null; if (found) return found }
        return null;
    }
    function showPlace(name) {
        const place = page && page.places ? page.places()[name] : null, home = {libraries: ["folders"], hero: ["hero"], rail: ["keep-rail", "recent-rail"]}[name] || [];
        const item = place && place.mapToItem ? place : keyNow === "home" ? home.reduce((found, one) => found || named(page, one), null) : null;
        let area = item ? item.parent : null;
        while (area && area.jumpTo === undefined) area = area.parent;
        if (!area) return;
        const top = item.mapToItem(area.contentItem, 0, 0).y - Theme.bar - 24, bottom = top + Theme.bar + item.height + 72;
        if (top < area.contentY || bottom > area.contentY + area.height) area.jumpTo(top < area.contentY ? top : Math.min(top, bottom - area.height));
    }
    function tellAnchors() {
        const all = page && page.places ? page.places() : {}, told = {};
        for (const name of Object.keys(all)) {
            const one = all[name], rect = one && one.mapToItem ? Kit.rectIn(one, inside) : one;
            told[name] = rect ? Ui.toWeb(rect) : null;
            if (rect && one.id) told[name].id = one.id;
            if (rect && one.radius) told[name].radius = one.radius * Ui.webScale;
        }
        // Where the web page has the client's menu, the gear and the account stand side by side here.
        for (const [name, tool, last] of [["messages", "bar-messages"], ["client", "bar-settings", "bar-account"], ["settings", "bar-settings"], ["window", "bar-full"]]) {
            const one = told[name] === undefined && bar.visible ? bar.tool(tool) : null;
            if (!one) continue;
            const rect = Kit.rectIn(one, inside), end = last ? Kit.rectIn(bar.tool(last) || one, inside) : rect;
            told[name] = Object.assign(Ui.toWeb({x: rect.x, y: rect.y, w: end.x + end.width - rect.x, h: rect.height}), {radius: rect.height / 2 * Ui.webScale});
        }
        const said = stage.keyNow + JSON.stringify(told);
        if (said === tour.told && ++tour.rests < 8) return;
        for (const name of tour.names) if (told[name] === undefined) told[name] = null;
        tour.names = Object.keys(told); tour.told = said; tour.rests = 0;
        nativePages.call("anchors", told);
    }

    // ---- What is seen ----------------------------------------------------------------------
    Rectangle { anchors.fill: parent; color: Theme.ground }
    Item {
        id: inside
        x: stage.over[0] * stage.zoom; y: stage.over[1] * stage.zoom
        width: stage.width / stage.zoom - stage.over[0] - stage.over[2]; height: stage.height / stage.zoom - stage.over[1] - stage.over[3]
        scale: stage.zoom; transformOrigin: Item.TopLeft

        Ground { anchors { fill: parent; leftMargin: -Theme.overLeft; topMargin: -Theme.overTop; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } picture: stage.page && stage.page.ambient || ""; plain: !!(stage.page && stage.page.plain) }
        Item {
            id: holder
            anchors.fill: parent
            Flyer { id: flyer; property int way: 0; z: way === 2 || way === 1 && t < .62 ? 3 : 1.5 }
        }
        TopBar {
            id: bar
            readonly property bool wanted: stage.page !== null && stage.page.ownBar !== true
            width: parent.width
            enabled: wanted
            opacity: wanted ? 1 : 0; visible: opacity > 0
            current: { const view = stage.page ? stage.page.view : null; return !view ? "" : view.name === "home" ? "home" : view.name === "schedule" ? "schedule" : view.name === "favorites" ? "favorites" : "library" }
            back: stage.keyNow !== "home"
            solid: !!(stage.page && stage.page.scrolled)
            handled: (what, item) => what === "home" && stage.goHome() || !!(stage.page && stage.page.barLink && stage.page.barLink(what, item))
            onBackWanted: if (!stage.handleBack()) Ui.call("back")
            Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
        }
        BottomTabs {
            bar: bar
            width: parent.width; anchors.bottom: parent.bottom
            visible: Theme.narrow && bar.wanted
        }
        // Under a window of the web page the native page steps back a little. The tour darkens it itself, but for what it speaks of.
        Rectangle {
            anchors { fill: parent; leftMargin: -Theme.overLeft; topMargin: -Theme.overTop; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } z: 8; color: "#000000"
            opacity: nativePages.overlay && nativePages.overlay.open && nativePages.overlay.input !== false && nativePages.overlay.why !== "tour" ? .28 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
        }
        Overlay { id: overlay; anchors.fill: parent; z: 10 }
        // A wheel or touchpad still running when the page changes belongs to the page it was turned on: the
        // new one hears it after a pause. What a touchpad sends after the fingers have left never opens it.
        MouseArea {
            id: gate
            property int running: -1
            function shut() { running = Kit.wheelGesture(); Kit.turnedTo(stage.page) }
            objectName: "wheel-gate"
            anchors.fill: parent; z: 20
            acceptedButtons: Qt.NoButton; cursorShape: undefined      // the pointer is what the things below say; left out it would be the arrow
            // A wheel with notches does not run on by itself: whoever goes on turning it means the new page. Windows tells no
            // phase for a touchpad either, but parts of a notch.
            function notched(wheel) { return wheel.phase === Qt.NoScrollPhase && (Qt.platform.os === "osx" || !Kit.wheelInParts()) }
            onWheel: wheel => { if (ahead.running) ahead.restart(); wheel.accepted = !notched(wheel) && Kit.wheelGesture() === running }
        }
    }

    Component { id: homePage; HomePage { width: inside.width; height: inside.height; busy: stage.busy || !visible } }
    Component { id: libraryPage; LibraryPage { width: inside.width; height: inside.height; busy: stage.busy || !visible } }
    Component { id: wallPage; WallPage { width: inside.width; height: inside.height; busy: stage.busy || !visible } }
    Component { id: workPage; WorkPage { width: inside.width; height: inside.height; busy: stage.busy || !visible } }
}
