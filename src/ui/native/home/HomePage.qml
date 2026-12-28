import QtQuick
import Tigerest.Native
import "../kit"
import "counting.js" as Counting

// The home: the big picture with what is broadcast today beside it, the banners of the libraries, and two
// rows of works. What is shown comes from native/homeModel.js, described at its head; what a page is
// says NativeStage.qml.
//
// The big picture follows one work of one of the two rows (source, and the row's chosen). The pointer or the
// keyboard on a cover chooses it, a turn chooses the next one, and a banner lets the lower row show its works.
FocusScope {
    id: page
    property var view: ({})
    property bool current: false
    property bool busy: false
    property bool ready: false
    property string ambient: ""
    readonly property bool scrolled: area.scrolled
    Accessible.role: Accessible.Pane
    Accessible.name: "首页"

    // ---- What the web page says ------------------------------------------------------------
    property var status: ({})
    property var prefs: ({})
    property var folderItems: []
    property var todayData: null
    property var todayLast: ({})                   // what stands there while it fades
    property var banners: ({})
    property var ahead: []
    property string asked                          // the library the viewer let the lower row turn to
    readonly property bool lateRow: recent.waits && source === "recent" && asked.length > 0

    Connections {
        target: Ui
        function onHeard(topic, data) { page.hear(topic, data) }
    }
    Component.onCompleted: Ui.call("home.start", {}, () => {})
    function hear(topic, data) {
        if (topic === "home.status") { status = data; if (data.state !== "loading") ready = true; begin() }
        else if (topic === "home.prefs") prefs = data;
        else if (topic === "home.folders") folderItems = data.items.filter(one => one.visible);
        else if (topic === "home.banner") { const all = Object.assign({}, banners); if (data.picture) all[data.id] = data; else delete all[data.id]; banners = all }
        else if (topic === "home.row") shelfOf(data.row).take(data);
        else if (topic === "home.card") { shelfOf(data.row).count(data.card); if (source === data.row && hero.showing === data.card.id) hero.show(data.card) }
        else if (topic === "home.today") { todayData = data; if (data.state !== "none") todayLast = data }
        else if (topic === "home.ahead") ahead = data.posters;
        else if (topic === "home.top") area.glideTo(0);
    }
    Timer { interval: 6000; running: !page.ready && page.current; onTriggered: page.ready = true }     // the startup cover does not wait longer

    // ---- The work of the big picture -------------------------------------------------------
    property string source                         // keep, recent: the row it follows
    property string due                            // the row whose next works the picture waits for; another choice takes that back
    readonly property Item shelf: shelfOf(source)
    function shelfOf(name) { return name === "keep" ? keep : recent }
    function cardOf(row, id) { return shelfOf(row).cards[id] || null }

    function begin() {
        if (source || status.state !== "ready" || !status.hero) return;
        const first = [status.hero, "keep", "recent"].find(name => shelfOf(name).ids.length);
        if (first) follow(first, shelfOf(first).ids[0], 0, true);
    }
    // `standsIn`: nobody chose it, a row was read again. A library chosen and still on its way gets the picture all the same.
    function follow(row, id, turning, standsIn) {
        const card = cardOf(row, id);
        if (!card) return;
        if (!standsIn) due = "";
        source = row;
        shelfOf(row).chosen = id;
        resting.stop();
        hero.show(card, turning);
        count();
        ambience.restart();
    }
    function count() { const one = shelfOf(source); hero.at = Math.max(0, one.ids.indexOf(one.chosen)); hero.count = one.ids.length }
    // The pointer or the keyboard came to a cover: it is marked at once, the picture follows when it stays there.
    function choose(row, id, how) {
        due = "";
        folders.tapped = "";
        if (source === row && shelfOf(row).chosen === id) { if (resting.running) resting.restart(); return }
        source = row;
        shelfOf(row).chosen = id;
        count();
        resting.interval = how === "keys" ? 90 : 120;
        resting.restart();
    }
    Timer { id: resting; onTriggered: page.follow(page.source, page.shelf.chosen, 0) }
    // byItself: a row that a finger has moved on from the chosen work is left there.
    function turn(by, byItself) {
        const one = shelf, left = byItself && Kit.touchInput && !one.inSight(one.chosen);
        if (one.ids.length < 2) return;
        const at = (one.ids.indexOf(one.chosen) + by + one.ids.length) % one.ids.length;
        follow(source, one.ids[at], by);
        if (!left) one.follow();
    }
    // A row has other works, or its works in another order.
    function rowTurned(row, reason, before) {
        const one = shelfOf(row), wanted = (reason === "summary" || reason === "folder") && (due === row || !due && source === row);
        if (one.ids.includes(one.chosen)) one.before = one.ids.indexOf(one.chosen);
        if (row === "recent" && reason !== "data" && reason !== "count") asked = "";
        if (due === row && !one.loading && ["folder", "summary", "failed"].includes(reason)) due = "";      // answered, also with nothing
        if (!source) { begin(); return }
        if (wanted && one.ids.length) { follow(row, one.ids[0], 0); return }
        if (source !== row) { if (!one.ids.includes(one.chosen)) one.chosen = ""; return }
        if (one.ids.includes(one.chosen)) { if (hero.showing === one.chosen) hero.show(one.cards[one.chosen]); count(); return }
        if (one.ids.length) { follow(row, one.ids[Math.min(Math.max(0, before), one.ids.length - 1)], 0, true); return }
        const other = row === "keep" ? recent : keep;
        if (other.ids.length) follow(other.name, other.ids.includes(other.chosen) ? other.chosen : other.ids[0], 0, true);
    }

    // The next one comes by itself, unless the viewer is busy with this one.
    readonly property Item focused: Window.activeFocusItem
    readonly property bool byKeys: focused !== null && focused.visualFocus === true && body.activeFocus
    // Nor does it in a window that nobody sees: minimised, in the tray, or hidden with the whole program.
    property bool unseen: Window.visibility === Window.Minimized                 // it may be so already when the page is made
    Connections { target: page.Window.window; function onVisibilityChanged(now) { page.unseen = now === Window.Hidden || now === Window.Minimized } }
    readonly property bool turnsByItself: current && !busy && !unseen && Kit.seen && Application.state !== Qt.ApplicationHidden && Theme.motion !== Kit.Off && hero.ready && hero.count > 1 && !hero.hovered && !keep.hovered && !recent.hovered
        && !byKeys && !folders.pulling && !recent.waits && !Ui.openMenu && !area.moving && !keep.moving && !recent.moving && !covered && !(Kit.touchInput && fingered.running)
    // A finger does not rest on a row as a pointer does: for a while after it was there the works stay where they are, and the one it chose.
    Timer { id: fingered; interval: 60000 }
    // It lies over what it listens for: behind a cover that takes the touch no handler hears of it.
    component Fingers: Item { anchors.fill: parent; z: 9; PointHandler { acceptedDevices: PointerDevice.TouchScreen; onActiveChanged: fingered.restart() } }
    readonly property bool covered: !!(nativePages.overlay && nativePages.overlay.open)
    readonly property bool toured: covered && nativePages.overlay.why === "tour"          // the tour explains what is at the top
    onTouredChanged: if (toured && current) area.glideTo(0)
    Timer {
        id: turning
        interval: 6500; repeat: true
        running: page.turnsByItself
        onTriggered: page.turn(1, true)
    }
    onSourceChanged: if (turning.running) turning.restart()
    Connections { target: hero; function onShownChanged() { if (turning.running) turning.restart() } }

    // The light of the ground follows when the picture has rested.
    Timer { id: ambience; interval: 900; onTriggered: { const card = hero.shown; if (card && card.hero.ambient && (Theme.motion !== Kit.Off || !page.ambient)) page.ambient = card.hero.ambient } }

    // ---- Going somewhere -------------------------------------------------------------------
    property var gone: ({})                        // {id, row, at: 'cover' | 'today' | 'hero'} the way back leads there
    function failed(ok, result) { if (!ok && !["gone", "cancelled", "signed-out", "busy"].includes(result && result.code)) Ui.say("没有做成，请再试一次") }
    function openWork(row, id, from) {
        const card = cardOf(row, id);
        if (!card) return;
        Ui.dropMenu();
        const cover = from && from !== hero ? from : shelfOf(row).coverOf(id);
        // From the big picture its own picture goes along, when the page of the work begins with it as well.
        if (from === hero && card.hero.wide !== false && card.hero.art && Kit.rectIn(hero, page).y > Theme.bar - 60) {
            gone = {id: id, row: row, at: "hero"};
            Ui.openItem({id: id, type: card.type, title: card.name, picture: card.hero.art, from: hero.picture, radius: hero.radius, look: heroLook(), origin: "home", method: "home.open", args: {id: id, row: row}});
            return;
        }
        gone = {id: id, row: row, at: "cover"};
        Ui.openItem({id: id, type: card.type, title: card.name, picture: card.poster, from: cover && shelfOf(row).inSight(id) ? cover.picture : null, radius: Theme.radius.cover, origin: "home",
            method: "home.open", args: {id: id, row: row}});
    }
    property bool starting: false                  // a video is on its way
    function play(row, id) {
        if (starting) return;
        starting = true;
        Ui.call("home.play", {id: id, row: row}, (ok, result) => { starting = false; failed(ok, result) });
    }
    function openLibrary(id) { Ui.call("home.library", {id: id}, failed) }
    function go(to) { Ui.call("home.go", {to: to}, failed) }
    function act(what) {
        // What is shown counts, also in the moment before the picture follows to the other row.
        const id = hero.showing, row = cardOf(source, id) ? source : source === "keep" ? "recent" : "keep", one = shelfOf(row), card = cardOf(row, id);
        // While the words change it is the one that comes, with what can be done with that one.
        if (hero.next && what === "resume" && card && card.hero.primary.act !== "resume") what = card.hero.primary.act;
        if (what === "resume") play(row, id);
        else if (what === "library") openLibrary(one.row.library ? one.row.library.id : "");
        else openWork(row, id, hero);
    }
    function broadcast(entry, art) {
        if (!entry.id) { Ui.call("home.broadcast", {key: entry.key}, failed); return }
        gone = {id: entry.id, key: entry.key, at: "today"};
        Ui.openItem({id: entry.id, type: entry.type, title: entry.title, picture: entry.poster, from: art, radius: 6, origin: "home", method: "home.broadcast", args: {key: entry.key}});
    }
    // What Emby offers for it stands below our own two (Ui.askMenu).
    function menuOf(row, id, cover, at) {
        const card = cardOf(row, id), context = card && card.resume ? "resume" : "card";
        if (!card) return;
        const own = [{id: "own-open", text: "作品详情", icon: Ui.menuIcon("open")}];
        if (card.resume) own.unshift({id: "own-play", text: card.hero.primary.act === "resume" ? card.hero.primary.text : "继续播放", icon: Ui.menuIcon("play")});
        Ui.askMenu(cover, {
            ask: ["menu", {id: id, context: context}], own: own, always: true, covers: card.resume ? ["play", "resume"] : [],
            // In the meantime the viewer may have gone on, or the cover may show another work.
            still: () => current && !busy && (cover === hero || shelfOf(row).coverOf(id) === cover),
            chosen: (what, entry) => {
                if (what === "own-play") play(row, id); else if (what === "own-open") openWork(row, id, cover);
                else Ui.call("menuRun", {id: id, command: entry.command, context: context, rect: rectOf(cover)}, failed);
            }
        }, {point: at});
    }
    // A line of today: its work need not be in one of the rows.
    function menuOfEntry(entry, line, at) {
        Ui.askMenu(line, {
            ask: ["menu", {id: entry.id, context: "card"}], own: [{id: "own-open", text: "作品详情", icon: Ui.menuIcon("open")}], always: true,
            still: () => current && !busy && line.modelData.key === entry.key,
            chosen: (what, one) => { if (what === "own-open") broadcast(entry, line.picture); else Ui.call("menuRun", {id: entry.id, command: one.command, context: "card", rect: rectOf(line)}, failed) }
        }, {point: at});
    }
    function rectOf(item) { const rect = Kit.rectIn(item, page); return {x: rect.x, y: rect.y, w: rect.width, h: rect.height} }

    // ---- The stage asks --------------------------------------------------------------------
    function enter(how) {
        // A cover that was opened before the picture had followed to it.
        const card = source ? cardOf(source, shelf.chosen) : null;
        if (card && hero.showing !== card.id) { hero.place(card); count(); ambience.restart() }
        if (how === "first" && Theme.motion === Kit.Full && !busy) arrival.restart(); else { arrival.stop(); came = whole }
        if (how === "back" && lostKeys) Qt.callLater(giveKeysBack);
        lostKeys = false;
    }
    property bool lostKeys: false
    function leave() { lostKeys = byKeys; Ui.dropMenu(); resting.stop(); arrival.stop(); came = whole; Ui.hideTip() }
    function giveKeysBack() {
        const item = body.Window.activeFocusItem;
        if (item && item !== body && body.activeFocus) Ui.ringAgain(page);
        else if (gone.row) shelfOf(gone.row).focusWork(shelfOf(gone.row).ids.indexOf(gone.id));
    }
    function pictureOf(id) {
        if (gone.id === id && gone.at === "hero" && hero.showing === id && Kit.rectIn(hero, page).y > Theme.bar - 60) return hero;
        if (gone.id === id && gone.at === "today") { const line = today.artOf(id); if (line) return line }
        const rows = gone.row === "recent" ? [recent, keep] : [keep, recent];
        for (const one of rows) { const cover = one.ids.includes(id) && one.inSight(id) ? one.coverOf(id) : null; if (cover) return cover }
        return null;
    }
    function placeOf(id) {
        const item = pictureOf(id);
        if (!item) return null;
        const rect = Kit.rectIn(item.picture, page);
        return rect.y + rect.height > Theme.bar && rect.y < page.height - Theme.foot ? rect : null;
    }
    property var aways: []
    function setAway(id, on) {
        for (const one of aways) one.away = false;
        aways = [];
        if (!on) return;
        const item = pictureOf(id);
        if (item === hero && !current) return;       // it fades with its words, the other one comes over it
        if (item) { item.away = true; aways = [item] }
    }
    function radiusOf(id) { const item = pictureOf(id); return item === hero ? hero.radius : item && item.picture.radius ? item.picture.radius : Theme.radius.cover }
    function lookOf(id) { return pictureOf(id) === hero ? heroLook() : null }
    function heroLook() { return {veils: true, shadeLeft: hero.picture.shadeLeft, focusPoint: hero.picture.focusPoint} }
    function places() {
        const seen = item => { const rect = Kit.rectIn(item, page); return rect.y + rect.height > Theme.bar + 20 && rect.y < page.height - Theme.foot - 20 && rect.height > 0 ? rect : null };
        const first = recent.ids.length && !seen(keep.rail) ? recent : keep.ids.length ? keep : recent, list = folders.rows > 0 ? seen(folders) : null, big = seen(hero), row = seen(first.rail);
        const all = {};
        if (list) all.libraries = list;
        if (big) all.hero = {x: big.x, y: big.y, width: big.width, height: big.height, id: hero.showing, radius: hero.radius};
        if (row) all.rail = Qt.rect(row.x + Theme.homeEdge - 6, row.y - 6, row.width - Theme.homeEdge * 2 + 12, Math.min(first.posterHeight + 12, page.height - row.y));
        return all;
    }
    function barLink(what, item) {
        if (what === "home") { area.glideTo(0); return true }
        // The bar has the menu of all libraries; until it knows them, the one in the row below will do.
        if (what === "library" && Ui.libraries.length || !["library", "schedule", "favorites"].includes(what)) return false;
        go(what);
        return true;
    }
    function handleBack() { if (folders.pulling) { folders.restore(); return true } return false }
    function hostAction(action) {
        const item = body.Window.activeFocusItem, at = item && body.activeFocus && item !== body ? item : null;
        if (action === "left") return walk(-1, 0);
        if (action === "right") return walk(1, 0);
        if (action === "up") { if (!walk(0, -1)) area.glideTo(0); return true }
        if (action === "down") { if (!walk(0, 1)) area.glideTo(area.most); return true }
        if (action === "enter" || action === "select") { if (at && at.click) at.click(); else walk(0, 0); return true }
        if (action === "menu" && at) { if (at.menuWanted) at.menuWanted(Qt.point(at.width / 2, at.height / 3)); else if (at.host === folders) folders.edit(at.modelData.id); return true }
        if (action === "home") { area.glideTo(0); return true }
        if (action === "search") { go("search"); return true }
        return false;
    }

    // ---- The keyboard: from zone to zone, and to the one nearest to where it comes from --------------
    property real column: -1                       // where it was, sideways; -1: not known
    function centre() { const item = body.Window.activeFocusItem; if (!item || item === body) return page.width / 2; const rect = Kit.rectIn(item, page); return rect.x + Math.min(rect.width, 400) / 2 }
    readonly property bool todayIn: today.visible && today.enabled
    function zone() {
        if (hero.activeFocus) return "hero";
        if (today.activeFocus) return "today";
        if (folders.activeFocus) return "folders";
        for (const one of [keep, recent]) if (one.activeFocus) return one.name + (one.onHead ? "-head" : one.ids.length ? "" : "-head");
        return "";
    }
    function reach(name, way) {
        const x = column < 0 ? centre() : column, inner = x - Theme.homeEdge;
        let done = false;
        if (name === "hero") { done = hero.take(way === "left"); if (done) area.glideTo(0) }
        else if (name === "today") { done = todayIn && today.take(way === "up" ? "last" : ""); if (done && !Theme.narrow) area.glideTo(0) }
        else if (name === "folders") { done = folders.take(way ? inner : undefined, way === "up") }
        else if (name === "keep" || name === "recent") { const one = shelfOf(name); done = one.enterAt(way ? x : undefined) || one.focusHead(false) }
        else if (name.endsWith("-head")) done = shelfOf(name.split("-")[0]).focusHead(x > page.width / 2);
        if (done) Qt.callLater(showZone);
        return done;
    }
    // With a row comes its heading, and with the first things the top of the page.
    function showZone() {
        const name = zone(), one = name.startsWith("keep") ? keep : name.startsWith("recent") ? recent : null;
        if (one) area.reveal(one.y, one.height, Theme.bar + 18, Theme.foot + 24);
        else if (name === "folders") { if (folders.y + folders.height + 40 < area.height - Theme.foot) area.glideTo(0); else area.reveal(folders.y, folders.height, Theme.bar + 18, Theme.foot + 24) }
    }
    function walk(dx, dy) {
        arrival.stop(); came = whole;
        // What was clicked and has been scrolled away since is no place to go on from.
        const last = body.Window.activeFocusItem, box = last ? Kit.rectIn(last, page) : null;
        const lost = last && last !== body && last.visualFocus !== true && (box.y + box.height < Theme.bar || box.y > page.height);
        const now = lost ? "" : zone(), side = !Theme.narrow;
        if (!now) {
            column = -1;
            // The first press only shows where the keyboard is.
            const top = area.contentY + Theme.bar;
            const all = [["hero", hero], ["folders", folders], ["keep", keep], ["recent", recent]].filter(one => one[1].y + one[1].height * .5 > top);
            for (const [name] of all) if (reach(name, "")) return true;
            return false;
        }
        const try_ = (...names) => { const way = dy < 0 ? "up" : "down"; if (!now.endsWith("-head")) column = centre(); for (const name of names) if (reach(name, way)) { if (!name.endsWith("-head")) column = -1; return true } return false };
        const tops = side ? ["hero"] : ["today", "folders", "hero"];
        if (now === "hero") {
            if (dx) { if (hero.step(dx)) return true; return dx > 0 && side ? reach("today", "") : true }
            return dy > 0 ? try_("folders", "today", "keep", "recent") : false;
        }
        if (now === "today") {
            if (dx) return dx < 0 && side ? reach("hero", "left") || true : true;
            if (today.step(dy)) return true;
            return dy > 0 ? side ? try_("folders", "keep", "recent") : try_("keep", "recent") : side ? false : try_("folders", "hero");
        }
        if (now === "folders") {
            if (dx) { folders.step(dx, 0); return true }
            if (folders.step(0, dy)) { Qt.callLater(showZone); return true }
            if (dy > 0) return side ? try_("keep", "keep-head", "recent") : try_("today", "keep", "keep-head", "recent");
            return side && todayIn && centre() > today.x ? try_("today", "hero") : try_("hero", "today");
        }
        const row = now.startsWith("keep") ? keep : recent;
        if (now.endsWith("-head")) {
            if (dx) { row.stepHead(dx); return true }
            if (dy > 0) return row.ids.length ? try_(row.name) : row === keep ? try_("recent", "recent-head") : false;
            return row === recent ? try_("keep", "keep-head", "folders", ...tops) : try_(...(side ? ["folders", "hero", "today"] : tops));
        }
        if (dx) { const at = row.rail.focusIndex + dx; if (at >= 0 && at < row.ids.length) row.focusWork(at); return true }
        if (dy < 0) return row === recent ? try_("recent-head", "keep") : try_("keep-head", "folders");
        return row === keep ? try_("recent", "recent-head") : false;
    }
    Keys.onPressed: event => {
        if (event.modifiers & ~Qt.KeypadModifier) return;
        if (event.key === Qt.Key_Escape && folders.pulling) { folders.restore(); event.accepted = true }
    }

    // ---- The entrance ----------------------------------------------------------------------
    readonly property real whole: 640
    property real came: whole                      // ms since it began
    NumberAnimation { id: arrival; target: page; property: "came"; from: 0; to: page.whole; duration: Theme.time(page.whole, "play") }
    onByKeysChanged: if (byKeys && arrival.running) { arrival.stop(); came = whole }
    function here(after) { return came >= whole ? 1 : Counting.turn(came - after, 0, 0, 440) }

    // Something above became higher or lower: what stands below glides to its new place.
    component Slip: Translate {
        id: slip
        property Item item: null
        property real place: item ? item.y : 0
        property real last: 0
        property real wide: 0
        property double resized: 0                // one new width moves the place several times, and before page.width says so
        property bool told: false
        onPlaceChanged: {
            const by = last - place, now = Date.now(), wider = page.width + Theme.width;
            if (wider !== wide) resized = now;
            const same = now - resized > 100 && told && page.current && !page.busy;
            last = place; wide = wider; told = true;
            if (!same || Math.abs(by) < 1 || !Theme.time(1, "move")) { back.stop(); y = 0; return }
            y += by;
            back.restart();
        }
        property NumberAnimation back: NumberAnimation { target: slip; property: "y"; to: 0; duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    }

    // ---- What is seen ----------------------------------------------------------------------
    readonly property bool todayShown: todayData ? todayData.state !== "none" : rowsWanted
    readonly property bool rowsWanted: ["loading", "ready", undefined].includes(status.state)      // also when nothing was said of them yet
    readonly property real gutter: Theme.narrow ? 14 : Math.round(Theme.scaled(14, 1.55, 30))
    readonly property real inner: width - Theme.homeEdge * 2
    readonly property real first: Theme.bar + (Theme.narrow ? 2 : 6)
    readonly property real heroHeight: Theme.narrow ? Math.round(Math.max(250, Math.min(width * .53, 305))) : width <= 920 ? 285 : Math.round(Theme.scaled(320, 26, 480))
    readonly property real todayWidth: Theme.narrow ? inner : width <= 920 ? 280 : Math.round(Math.max(width <= 1100 ? 290 : 300, (inner - gutter) / (width <= 1100 ? 2.9 : 3.12)))
    readonly property int covers: width >= 1750 ? 9 : width > 1280 ? 8 : width > 1100 ? 7 : width > 920 ? 6 : 5

    ScrollArea {
        id: area
        anchors.fill: parent
        focus: true
        busy: page.busy
        barTop: Theme.bar; barBottom: Theme.foot

        FocusScope {
            id: body
            focus: true
            width: page.width
            height: Math.max(page.height, recent.y + recent.height + Math.round(Theme.scaled(96, 11.5, 250)) + Theme.foot)
            Keys.onPressed: event => {
                if (event.modifiers & ~Qt.KeypadModifier) return;
                const by = ({[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]})[event.key];
                if (by) event.accepted = page.walk(by[0], by[1]);
            }

            // The drawings of the ground: sky behind the top, a river at the end.
            Picture {
                id: sky
                readonly property real wide: Math.max(page.width + Theme.overLeft + Theme.overRight, 1200)
                width: wide; height: Math.round(Theme.scaled(300, 34, 760)) + Theme.overTop; y: -Theme.overTop
                x: (page.width + Theme.overRight - Theme.overLeft - wide) / 2
                source: "qrc:/web-client/extension/home-art/sky.png"
                color: "#00000000"; feather: Qt.vector4d(0, 0, 0, .55); focusPoint: Qt.point(.5, 0)
                opacity: .5
            }
            Picture {
                objectName: "river"
                readonly property real wide: Math.max(page.width + Theme.overLeft + Theme.overRight, 1100)
                // It ends where the tabs begin: they lie over the end of the page.
                width: wide; height: Math.round(Theme.scaled(170, 21, 460)); y: parent.height + (Theme.foot ? -Theme.foot : Theme.overBottom) - height
                // She sits at its left end, and a phone shows not half of it.
                x: Theme.narrow ? -Theme.overLeft : (page.width + Theme.overRight - Theme.overLeft - wide) / 2
                source: "qrc:/web-client/extension/home-art/river.png"
                color: "#00000000"
                // Pictures go out downwards only: this one stands on its head, and so does what is in it.
                rotation: 180; zoom: -1; feather: Qt.vector4d(0, 0, .16, .84); focusPoint: Qt.point(.6, 1)
                opacity: .55
            }

            Hero {
                id: hero
                objectName: "hero"
                x: Theme.homeEdge; y: page.first
                width: page.todayShown && !Theme.narrow ? page.inner - page.gutter - page.todayWidth : page.inner
                height: page.heroHeight
                busy: page.busy
                status: page.status; late: page.lateRow
                pushes: page.current && !page.covered && area.contentY < y + height        // out of sight nothing has to be drawn for it
                opacity: page.here(0)
                transform: Translate { y: 18 * (1 - page.here(0)) }
                onAct: what => page.act(what)
                onTurned: by => page.turn(by)
                onRetry: Ui.call("home.retry", {}, page.failed)
                onMenuWanted: at => page.menuOf(page.source, hero.showing, hero, at)
            }
            Folders {
                id: folders
                objectName: "folders"
                x: Theme.homeEdge; y: hero.y + hero.height + page.gutter
                width: page.inner; height: implicitHeight
                items: page.folderItems; banners: page.banners
                property string tapped
                marked: page.asked || (recent.row.library ? recent.row.library.id : "")
                lit: page.source === "recent" || page.asked.length > 0 || (tapped !== "" && tapped === marked)
                passing: area.moving
                opacity: page.here(80)
                transform: Translate { y: 18 * (1 - page.here(80)) }
                onPreviewed: id => { tapped = ""; page.preview(id) }
                onEntered: (id, previewOnly) => {
                    // A first tap shows the works of the library, the second one goes there: also when it has none to show.
                    if (previewOnly) { tapped = id; page.preview(id); return }
                    page.openLibrary(id);
                }
                onEdited: id => Ui.call("ui", {open: "homeBanner", id: id, ratio: shape()}, page.failed)
                onMoved: (id, to) => Ui.call("home.move", {id: id, to: to}, (ok, result) => { if (!ok) { folders.restore(); page.failed(ok, result) } })
            }
            Today {
                id: today
                objectName: "today"
                x: Theme.narrow ? Theme.homeEdge : Theme.homeEdge + page.inner - width
                y: Theme.narrow ? folders.y + folders.height + (folders.height ? page.gutter : 0) : page.first
                width: page.todayWidth
                height: !Theme.narrow ? page.heroHeight : page.todayShown ? tall : 0
                z: page.todayShown ? 0 : -1            // the big picture has its room at once: it fades behind it, not over it
                data_: page.todayLast
                enabled: page.todayShown
                passing: area.moving
                visible: opacity > 0
                opacity: page.todayShown ? page.here(40) : 0
                transform: [Translate { y: 18 * (1 - page.here(40)) }, Slip { item: today }]
                onOpened: (entry, art) => page.broadcast(entry, art)
                onMenuWanted: (entry, line, at) => page.menuOfEntry(entry, line, at)
                onWeek: page.go("schedule")
                Behavior on opacity { enabled: page.came >= page.whole; NumberAnimation { duration: Theme.time(320) } }
            }
            Shelf {
                id: keep
                objectName: "keep"; name: "keep"
                readonly property bool hovered: overKeep.hovered
                property int before: 0
                y: Theme.narrow ? today.y + today.height + (today.height ? 22 : 8) : folders.y + folders.height + (folders.height ? 28 : 6)
                width: page.width; height: implicitHeight
                columns: page.covers
                lit: page.source === "keep"
                wanted: page.rowsWanted
                passing: area.moving
                summaries: page.prefs.summaries || []; summary: page.prefs.summary || ""; organizeText: page.prefs.organize || "整理首页"
                opacity: page.here(140)
                transform: [Translate { y: 18 * (1 - page.here(140)) }, Slip { item: keep }]
                onChose: (id, how) => page.choose("keep", id, how)
                onOpened: (id, cover) => page.pressed("keep", id, cover)
                onPlayWanted: id => page.play("keep", id)
                onMenuWanted: (id, cover, at) => page.menuOf("keep", id, cover, at)
                onTurned: reason => page.rowTurned("keep", reason, before)
                onChosenChanged: before = ids.indexOf(chosen)
                onMore: page.openLibrary(row.library ? row.library.id : "")
                onSwitched: value => { page.due = "keep"; Ui.call("home.summary", {value: value}, (ok, result) => { if (!ok && page.due === "keep") page.due = ""; page.failed(ok, result) }) }
                onOrganize: Ui.call("ui", {open: "homeOrganize", ratio: folders.shape()}, page.failed)
                onRetry: Ui.call("home.retry", {}, page.failed)
                HoverHandler { id: overKeep; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
                Fingers {}

                // Somebody sleeps on the row.
                Maid {
                    id: nap
                    objectName: "nap"
                    readonly property real size: Math.round(Math.max(104, Math.min(page.width * .08, 120)))
                    // How many she sees: she goes along when it changes, not when the page becomes wider.
                    property real many: 0
                    function look() { if (keep.ids.length) many = keep.ids.length }
                    Component.onCompleted: look()
                    Connections { target: keep; function onIdsChanged() { nap.look() } }
                    Behavior on many { enabled: nap.visible && page.current && !Ui.busy; NumberAnimation { duration: Theme.time(Theme.flow, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                    function after(count) { return Theme.homeEdge + count * (keep.cell + keep.spread) - keep.spread - width - 6 }
                    // Beside the buttons of the heading; on the last cover when there are few; not at all when the title is there.
                    readonly property real usual: Math.min(page.width - Theme.homeEdge - Math.max(64, Math.min(page.inner * .09, 170)), keep.toolsAt - 10) - width
                    readonly property real last: after(keep.ids.length)
                    readonly property bool seated: last >= usual || last > keep.titleEnd + 24
                    x: Math.min(usual, after(many))
                    y: keep.railY - height + height * .095
                    width: size; height: Math.round(size * 2 / 3)
                    source: "qrc:/web-client/extension/home-art/nap.png"
                    crown: Qt.point(.5, .38); foot: .905
                    opacity: keep.ids.length && seated && !Theme.narrow ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Theme.time(300) } }
                }
            }
            Shelf {
                id: recent
                objectName: "recent"; name: "recent"
                readonly property bool hovered: overRecent.hovered
                property int before: 0
                y: keep.y + keep.height + (Theme.narrow ? 22 : 32)
                width: page.width; height: implicitHeight
                columns: page.covers
                lit: page.source === "recent"
                wanted: page.rowsWanted
                passing: area.moving
                opacity: page.here(180)
                transform: [Translate { y: 18 * (1 - page.here(180)) }, Slip { item: recent }]
                onChose: (id, how) => page.choose("recent", id, how)
                onOpened: (id, cover) => page.pressed("recent", id, cover)
                onPlayWanted: id => page.play("recent", id)
                onMenuWanted: (id, cover, at) => page.menuOf("recent", id, cover, at)
                onTurned: reason => page.rowTurned("recent", reason, before)
                onChosenChanged: before = ids.indexOf(chosen)
                onMore: page.openLibrary(row.library ? row.library.id : "")
                onRetry: Ui.call("home.retry", {}, page.failed)
                HoverHandler { id: overRecent; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
                Fingers {}
            }
        }
    }
    function pressed(row, id, cover) {
        // A finger has no way to rest on a cover: the first tap chooses it.
        if (cover && cover.previewOnly) { choose(row, id, "keys"); return }
        openWork(row, id, cover);
    }
    // A banner shows the works of its library in the lower row, and the first of them in the big picture.
    function preview(id) {
        const now = recent.row.library ? recent.row.library.id : "";
        if (asked === id) { due = "recent"; return }
        // What failed or was empty is read once more.
        if (!asked && now === id && (recent.ids.length || recent.loading)) { if (source !== "recent" && recent.ids.length) follow("recent", recent.ids[0], 0); return }
        asked = id;
        due = "recent";
        Ui.call("home.folder", {id: id}, (ok, result) => {
            if (asked !== id) return;
            if (!ok) { asked = ""; if (due === "recent") due = ""; failed(ok, result) }
            else if (!recent.waits && recent.row.library && recent.row.library.id === id) asked = "";
        });
        if (recent.ids.length) source = "recent";
    }

    // Loaded before they are needed: the works of the other libraries, and the next big picture.
    Repeater {
        model: page.busy || !page.current ? [] : page.ahead
        Picture { required property string modelData; away: true; urgency: 2; width: recent.cell; height: recent.posterHeight; source: modelData }
    }
    Picture {
        readonly property var card: page.turnsByItself && hero.settled ? page.cardOf(page.source, page.shelf.ids[(hero.at + 1) % hero.count]) : null
        away: true; urgency: 2; width: hero.width; height: hero.height
        source: card ? card.hero.art || "" : ""
    }
}
