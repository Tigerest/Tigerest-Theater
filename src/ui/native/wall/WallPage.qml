import QtQuick
import Tigerest.Native
import "../kit"
import "walk.js" as Walk

// The poster wall of a library, and its schedule. The rules, texts and numbers are those of
// native/wallModel.js; this page draws them and says what was done (wall.*, see the head of that file).
//
//   WallTop      the bar, the presets, what is chosen      WallRail    the filters at the left
//   PosterField  the cards (C++)                           WallStrip   the work that has the focus
//   WallList, FilterEditor, SchedulePage come through Loaders: the list, the full panel, the week
//   WallTurn     takes the pictures from the posters to the lines of the list and back
//
// The cards run behind the top and the strip. See NativeStage.qml for what a page is given and may offer.
FocusScope {
    id: page
    property var view: ({})
    property bool current: false
    property bool busy: false
    readonly property bool plain: true
    readonly property bool ownBar: true
    readonly property bool ready: status.state === "file" || shown || planned || status.state === "failed" || status.state === "loading"
    readonly property bool scrolled: ranUnder
    property string ambient: ""
    // Directories use the same field, transitions, list, filters and focus strip.
    // Only their source of rows and the actions available on a row differ.
    property var browser: null
    readonly property string library: browser ? "browse:" + (view.libraryId || view.itemId || "favorites") : view.libraryId || ""
    readonly property real scrollTop: listed && list.live ? list.live.scrollY : area.contentY
    readonly property bool nearEnd: {
        const scroller = listed && list.live ? list.live.scroller : area;
        return scroller.contentY + scroller.height * 2 >= scroller.contentHeight;
    }
    function searchHere() { roof.search.begin(); showTop() }
    // A later part of the rows could not be read: said behind the last one, with a button. cutWaits: it is being asked for again.
    property bool cut: false
    property bool cutWaits: false
    readonly property real cutRoom: cut ? 116 : 0
    readonly property Item ending: listed && list.live ? list.live.rest : rest
    onCutChanged: if (!cut && ending.live) toWall(); else if (!cut) toRows()
    function toRows() { field.focus = true; if (list.live) list.live.toLines() }      // where the keys are inside of either: not at a button that is gone

    // ---- What the library says -------------------------------------------------------------
    readonly property alias cards: wall
    // Taken from C++ once for each message: every reading there makes a new copy of all of it.
    readonly property var works: wall.works
    readonly property var said: wall.view
    readonly property var controls: said.controls || ({})
    // A new route can precede its poster order by several frames. Keep the
    // textures warm but do not expose the last visit's layout underneath
    // the transition. Returning from a work restores that layout immediately.
    property int previousOrder: -1
    property int leftOrder: -1
    readonly property bool waitingForOrder: previousOrder >= 0
    readonly property bool shown: wall.ready && !blank && !waitingForOrder
    function beforeEnter(how) {
        const seq = wall.view.seq || 0;
        previousOrder = !browser && view.name === "wall" && how !== "back" && wall.ready
            && (view.phase === "before" || leftOrder === seq) ? seq : -1;
    }
    function resumeOrder() {
        if (!waitingForOrder) return;
        previousOrder = -1;
        dealing = 2000;
        say();
    }
    onShownChanged: if (shown && refused.held) { area.focus = true; list.feed() }      // read after all: the keys go from the button to the works
    property bool blank: false                                  // it is being read again, or could not be
    property var opened: ({})                                   // wall.open
    property var status: ({})                                   // wall.status
    property var plan: ({})                                     // wall.schedule, the head of it
    property bool planned: false                                // the schedule is shown, not the wall
    readonly property bool direct: plan.direct === true
    readonly property bool listed: controls.view === "list"
    readonly property bool films: opened.type === "movies"
    readonly property string name: status.name || opened.name || ""
    readonly property string count: works.count || status.count || ""
    readonly property string failure: works.failed || ""
    readonly property string planTitle: plan.title || works.scheduleName || "时间表"
    readonly property string planQuarter: plan.quarter || ""

    function call(name, args, done) { return browser ? browser.directoryCall(name, args, done) : Ui.call("wall." + name, Object.assign({lib: library}, args), done) }

    WallData {
        id: wall
        library: page.library
        field: field
        paused: !page.current
        onViewChanged: page.viewed()
        onFed: (y, change, focus) => page.fed(y, change)
    }
    Topic { name: "wall.open"; onSaid: data => { if (data.lib === page.library) { page.opened = data; page.told = false; wall.imageTemplate = data.images ? data.images.template || "" : "" } } }
    // A server may explicitly resume the existing order without sending another.
    Connections {
        target: Ui
        function onHeard(topic, data) {
            if (topic === "wall.resume" && data.lib === page.library) page.resumeOrder();
        }
    }
    Topic { name: "wall.status"; onSaid: data => { if (data.lib === page.library) { page.status = data; page.blank = data.state !== "cards" } } }
    Topic { name: "wall.strip"; onSaid: data => { if (data.lib === page.library) page.stripSaid(data) } }
    Topic { name: "wall.schedule"; onSaid: data => { if (data.lib === page.library) { page.plan = data; page.swap(true) } } }
    Topic { name: "wall.reveal"; onSaid: data => { if (data.lib === page.library && page.shown) page.revealed(data) } }
    Component.onCompleted: { if (!wall.ready || !strip.work) call("ready", {}, () => {}); else viewed() }

    property bool told: false                                   // wall.drawn was called for this visit
    function viewed() {
        const now = wall.view;                                  // `said` may not have heard of it yet
        // An image-template change also feeds the field, with the old order.
        if (waitingForOrder && (now.seq || 0) === previousOrder) return;
        if (waitingForOrder && now.reason !== "open") dealing = 2000;
        previousOrder = -1;
        blank = false;
        if (weekly && (now.seq || 0) > (plan.seq || 0)) swap(false);
        // A field in which more was typed since keeps its own text, and so does one in which a word is not finished.
        const answered = now.textSeq || 0, text = now.controls ? now.controls.text || "" : "";
        if (!text || !now.empty) found = text; else if (answered >= typings && holdBack()) return;
        if (answered >= typings && !roof.search.unfinished && roof.search.text !== text) roof.search.text = text;
    }
    // Letters that are no word yet find nothing: what was found before them stays until they are one.
    property string found: ""
    function holdBack() {
        if (!roof.search.unfinished || roof.search.word === found) return false;
        roof.search.hold(found);
        typed(found);
        return true;
    }
    function fed(y, change) {
        if (waitingForOrder) return;
        stopSpin(false);
        // Newer data does not stop a wall that is on its way. Other works begin where they are told to, also if the wall was pushed there.
        if (!wall.view.keep || Math.abs(y - area.contentY) > .5) area.jumpTo(y);
        tucked = Math.min(tucked, y);
        if (change === PosterField.Enter) deal();
        if (field.heads.length && change === PosterField.Reorder && wall.view.reason !== "view") headsIn.restart();
        if (wall.view.reason !== "view") look.hurry();
        laid = true;
        say();
    }
    function say() { if (!told && current && shown && (field.filled || wall.total === 0)) { told = true; call("drawn", {}, () => {}) } }

    // ---- Coming and going ------------------------------------------------------------------
    // The pieces of the page come in one after the other; intro is the time since it was opened,
    // dealing the time since its first cards. Any key, press or turn of the wheel ends it.
    property real intro: 2000
    property real dealing: 2000
    function part(clock, delay, ms) {
        if (clock >= 2000) return 1;
        const t = Math.max(0, Math.min(1, (clock - delay) / ms));
        return 1 - Math.pow(1 - t, 4);
    }
    NumberAnimation { id: introducing; target: page; property: "intro"; from: 0; to: 1000; duration: 1000; onFinished: page.intro = 2000 }
    NumberAnimation { id: dealt; target: page; property: "dealing"; from: 0; to: 1000; duration: 1000; onFinished: page.dealing = 2000 }
    property bool stripStays: false                             // it was there with the week as well
    property bool lostKeys: false                               // it was left by keyboard: see Ui.ringAgain
    readonly property Item keyedPart: planned ? week.item : listed ? list.live : null     // the one that marks a line by itself ("keyed")
    function ringAgain() { Ui.ringAgain(page); if (keyedPart && keyedPart.activeFocus && page.Window.activeFocusItem.focusReason === undefined) keyedPart.keyed = true }
    function enter(how) {
        if (browser) browser.enterDirectory(how);
        if (how === "back" && lostKeys) Qt.callLater(ringAgain);
        if (how === "back" || Theme.motion === 2 || busy) return;
        stripStays = false;
        intro = 0; introducing.restart();
        if (!shown) dealing = 0;
    }
    function deal() { if (Theme.motion === 2 || busy) { dealing = 2000; return } dealing = 0; dealt.restart() }
    function hurry() {
        if (introducing.running) { introducing.stop(); intro = 2000 }
        if (dealt.running) { dealt.stop(); dealing = 2000 }
        stopSpin(true);
    }
    function leave() {
        leftOrder = wall.ready ? wall.view.seq || 0 : -1;
        hurry();
        lostKeys = activeFocus && (Window.activeFocusItem.visualFocus === true || keyedPart !== null && keyedPart.keyed);
        if (shown && !planned) call("scrolled", {top: Math.round(listed && list.live ? list.live.scrollY : area.contentY), focus: listed && list.live ? list.live.here : wall.idAt(field.focusIndex)}, () => {});
    }
    onCurrentChanged: if (current) say()

    // Between the posters and the lines. Either opens where the other stood.
    property bool laid: false                                   // the first cards came: from now on a change of view is seen
    onListedChanged: turnTo(listed)
    function turnTo(lined) {
        if (!laid || !current || busy || planned || !shown || Theme.motion === 2) { look.settle(lined); if (!lined) Qt.callLater(standAt, list.live ? list.live.anchorNow() : ""); return }
        hurryIntro();
        if (lined) showTop();
        const id = !lined && list.live ? list.live.anchorNow() : "";
        if (!lined && list.live && list.live.activeFocus) field.forceActiveFocus(byKeys ? Qt.TabFocusReason : Qt.OtherFocusReason);
        Qt.callLater(() => { if (!page || listed !== lined) return; if (id) standAt(id); look.fly(lined) });
    }
    // The top stays as it is: nobody scrolled.
    function standAt(id) {
        const at = wall.indexOf(id), top = tucked;
        if (at < 0 || inSight(at)) return;
        area.jumpTo(field.scrollFor(at, topPad + 6, bottomPad + 8));
        tucked = Math.min(top, area.contentY);
    }
    // The work the list opens at: the one that has the focus, or the first poster in sight.
    function anchorNow() { return field.focusIndex >= 0 && inSight(field.focusIndex) ? wall.idAt(field.focusIndex) : wall.idAt(firstInSight()) }

    // Between the wall and the week.
    property real swapped: 1                                    // 1: the one that is on is all there
    // What is left of the wall while the week takes its place: it goes on fading behind the first days, or there would
    // be nothing but the ground for a moment. Its cards stay where they are for that long.
    property real ebb: 1
    property real padThen: 0
    readonly property bool weekly: turning.running ? turning.goal : planned      // what it is going to be
    function swap(on) {
        if (weekly === on) return;
        if (current) Ui.closeMenu(false);                       // it speaks of what goes, and the keys are elsewhere from now on
        if (on) { ahead = false; week.active = true }
        turning.stop(); returning.stop();
        if (busy || Theme.motion === 2 || !current) { padThen = 0; planned = on; swapped = 1; ebb = on ? 0 : 1; toWall(); return }
        if (planned === on) { if (!on) swapped = Math.max(swapped, ebb); returning.restart(); return }     // turned round before the other was to be seen
        padThen = on ? topPad : 0; ebb = 1;
        turning.goal = on;
        turning.restart();
    }
    NumberAnimation { id: returning; target: page; property: "swapped"; to: 1; duration: Theme.time(220); easing.type: Easing.OutCubic }
    NumberAnimation { running: turning.running && turning.goal; target: page; property: "ebb"; from: 1; to: 0; duration: Theme.time(290); easing.type: Easing.InOutQuad }
    SequentialAnimation {
        id: turning
        property bool goal: false
        NumberAnimation { target: page; property: "swapped"; to: 0; duration: Theme.time(turning.goal ? 100 : 150); easing.type: Easing.InCubic }
        ScriptAction { script: { page.planned = turning.goal; if (page.planned) { if (week.item && week.item.enter) week.item.enter("open") } else { page.enter("open"); page.stripStays = true; page.deal() } page.toWall() } }
        NumberAnimation { target: page; property: "swapped"; from: 0; to: 1; duration: Theme.time(320); easing.type: Easing.OutCubic }
    }

    // ---- What has the focus ----------------------------------------------------------------
    property var waiting: null                                  // a strip that would give the draw away
    function stripSaid(data) {
        if (spinning) { waiting = data; return }
        strip.show(data);
        const picture = data.none ? "" : pictureOf(data);
        if (!ambient) ambient = picture; else { glow.next = picture; glow.restart() }
    }
    Timer { id: glow; property string next; interval: 260; onTriggered: page.ambient = next }
    function pictureOf(work) { return work.image || (work.poster ? wall.posterOf(work.poster[0], work.poster[1]) : "") }
    function focusTo(index, now) {
        if (index < 0) return;
        peek.next = wall.idAt(index);
        if (now) { peek.stop(); peek.said() } else if (!peek.running) { if (Date.now() - peek.last > 90) peek.said(); else peek.start() }
    }
    Timer {
        id: peek
        property string next
        property real last: 0
        interval: 90
        function said() { last = Date.now(); page.call("focus", {id: next}, () => {}) }
        onTriggered: said()
    }

    // ---- What is done ----------------------------------------------------------------------
    property int typings: 0
    // open: the keyboard has not made a word of it yet. When that finds nothing the wall says so and stays as it is.
    function typed(text) {
        const seq = ++typings, open = roof.search.unfinished;
        hurry();
        call("text", open ? {value: text, seq: seq, open: true} : {value: text, seq: seq}, (ok, said) => {
            if (!ok) Ui.failed(said);
            else if (said && said.barren && seq === typings) { found = said.text; if (roof.search.missed(found)) typed(roof.search.text) }
        });
    }
    function narrowTo(key, value) { call("facet", {key: key, value: value, mode: "add"}) }
    function edit(key, from) { hurry(); ahead = false; editor.active = true; if (editor.item) editor.item.open(key || "", from) }
    function act(work) { if (work.main && work.main.act === "play") call("play", {id: work.id}); else openWork(work.id, null) }
    function openWork(id, from) {
        if (browser) { browser.visit(id, from); return }
        const at = wall.indexOf(id), card = at >= 0 ? wall.card(at) : null, work = strip.work && strip.work.id === id ? strip.work : null;
        // From the strip its own picture flies, unless the card is in sight.
        const seen = placeOf(id), picture = card ? card.poster : work ? pictureOf(work) : "";
        Ui.openItem({id: id, type: films ? "Movie" : "Series", title: card ? card.title : work ? work.name : "", picture: picture, from: seen ? undefined : from || undefined,
            radius: seen ? radiusOf(id) : 6, method: "wall.open", args: {lib: library, id: id}, origin: planned ? "schedule" : "wall"});
    }
    // Emby's menu for the work; when Emby is slow it begins with what the wall does itself (Ui.askMenu).
    function askMenu(id, anchor, at) {
        if (browser) { browser.menuFor(id, anchor, at); return }
        if (!id) return;
        const card = wall.card(wall.indexOf(id)), on = planned;
        Ui.askMenu(anchor, {
            ask: ["wall.menu", {lib: library, id: id}], covers: ["play", "resume"],
            own: [{id: "play", text: "播放", icon: Ui.menuIcon("play")}, {id: "open", text: "作品详情", icon: Ui.menuIcon("open")}],
            still: () => current && !busy && planned === on,
            chosen: (what, one) => {
                if (what === "play") call("play", {id: id}); else if (what === "open") openWork(id, null);
                else { const rect = placeOf(id) || Kit.rectIn(anchor, page); call("menuCommand", {id: id, command: one.command, rect: {x: rect.x, y: rect.y, w: rect.width, h: rect.height}}) }
            }
        }, Object.assign({title: card && card.title || ""}, at ? {point: at} : {alignRight: true}));
    }
    // What stands first in each order: ascending, descending.
    readonly property var ways: ({recent: ["旧的在前", "新的在前"], premiere: ["旧的在前", "新的在前"], rank: ["名次高的在前", "名次低的在前"], score: ["低的在前", "高的在前"], collects: ["少的在前", "多的在前"],
        played: ["早的在前", "近的在前"], added: ["旧的在前", "新的在前"], duration: ["短的在前", "长的在前"], name: byPinyin ? ["拼音 A 到 Z", "拼音 Z 到 A"] : ["A 到 Z", "Z 到 A"]})
    property bool byPinyin: true                    // the directory browser's names are ordered by the server, in a way of its own
    readonly property var directions: ({asc: "升序", desc: "降序"})
    readonly property string direction: controls.direction || ""         // in force; "" for an order that has none
    // The orders, and after them the direction. Another order begins in its own.
    function chooseOrder(anchor) {
        const now = controls.sort, way = direction, first = (order, to) => to && ways[order] ? ways[order][to === "desc" ? 1 : 0] : "";
        const all = (controls.sorts || []).map(one => ({id: one[0], text: one[1], note: first(one[0], one[0] === now ? way : one[2]), checked: one[0] === now}));
        if (way && all.length) {
            all[all.length - 1].divider = true;
            for (const to in directions) all.push({id: to, text: directions[to], note: first(now, to), checked: to === way});
        }
        Ui.menu(anchor, all, id => { if (directions[id]) { if (id !== way) call("sort", {direction: id}) } else if (id !== now) call("sort", {value: id}) }, {alignRight: true});
    }

    // ---- 随机一部 --------------------------------------------------------------------------
    // The wall runs past and the light jumps from card to card, ever slower, until it stays on the one.
    readonly property bool spinning: spin.running
    property real spun: 0
    property int chosen: -1
    property real spinFrom: 0
    property real spinTo: 0
    property int hop: 0
    readonly property var hops: [0, .07, .14, .22, .30, .39, .49, .60, .72, .86]
    function revealed(data) {
        const at = wall.indexOf(data.id);
        if (at < 0) return;
        if (data.why !== "random" || Theme.motion !== 0 || busy || listed) {
            field.focusIndex = at;
            field.focusLift = data.why === "random";
            const y = field.scrollFor(at, topPad, bottomPad), top = tucked;
            if (data.why === "random") area.glideTo(y); else area.jumpTo(y);
            if (listed) tucked = Math.min(top, area.contentY);      // the list is what is seen: its top stays
            if (data.why === "random") lower.restart();
            if (listed && list.live && list.live.reveal) list.live.reveal(data.id);
            return;
        }
        hurryIntro();
        chosen = at; hop = 0; spinFrom = area.contentY; spinTo = middle(at);
        spin.restart();
    }
    function hurryIntro() { if (introducing.running) { introducing.stop(); intro = 2000 } if (dealt.running) { dealt.stop(); dealing = 2000 } }
    // Where the wall stands with this card in the middle of what is free.
    function middle(at) { const rect = field.cardRect(at), free = page.height - topPad - bottomPad; return area.limit(area.contentY + rect.y + rect.height / 2 - topPad - free / 2) }
    NumberAnimation {
        id: spin
        target: page; property: "spun"; from: 0; to: 1; duration: 1250
        onFinished: page.landed()
    }
    onSpunChanged: {
        if (!spin.running) return;
        // A long way is cut in the middle, where nothing can be made out anyway.
        const t = Math.min(1, spun / .82), e = t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2, way = spinTo - spinFrom, most = page.height * 6, far = Math.sign(way) * Math.min(Math.abs(way), most);
        area.jumpTo(e < .5 ? spinFrom + far * e : spinTo - far * (1 - e));
        if (hop < hops.length && spun >= hops[hop]) {
            const last = ++hop >= hops.length;
            field.focusLift = true;
            field.focusIndex = last ? chosen : anyInSight();
        }
    }
    function anyInSight() {
        for (let tries = 0; tries < 12; ++tries) { const at = field.indexAt(field.width * Math.random(), topPad + (page.height - topPad - bottomPad) * Math.random()); if (at >= 0 && at !== field.focusIndex && at !== chosen) return at }
        return field.focusIndex;
    }
    function landed() {
        if (chosen < 0) return;
        field.focusIndex = chosen; field.focusLift = true; chosen = -1;
        lower.restart();
        if (waiting) { const data = waiting; waiting = null; stripSaid(data) }
    }
    function stopSpin(land) {
        if (!spin.running) return;
        spin.stop();
        if (land) area.glideTo(spinTo); else chosen = -1;
        if (land) landed(); else if (waiting) { const data = waiting; waiting = null; stripSaid(data) }
    }
    Timer { id: lower; interval: 1600; onTriggered: if (!page.byKeys || !field.activeFocus) field.focusLift = false }

    // ---- The keyboard ----------------------------------------------------------------------
    property bool byKeys: false                                 // the last thing used was a key
    // To the posters, the lines or the week. A page that is not on show only keeps in mind that they have the keys.
    function toWall() {
        const to = planned ? week : listed ? list : area;
        toRows();
        if (to.item) to.item.focus = true;
        if (current && !busy) to.forceActiveFocus(Qt.TabFocusReason); else to.focus = true;
    }
    function step(dx, dy) {
        const from = Window.activeFocusItem;
        if (!from) { toWall(); return true }
        // A library that could not be read has only this button, and the keys may still be where the works were.
        if (refused.visible && !refused.live && !roof.activeFocus) { refused.take(); return true }
        if (cut && !planned) {
            if (ending.live && dy < 0) { toWall(); return true }
            if (listed && dy > 0 && list.live && list.live.scroller.activeFocus && !ending.live) { ending.take(); return true }
        }
        // The filters are beside the wall: only Left goes there, however near one may stand below.
        const roots = [strip, roof, planned ? week.item : refused.visible ? refused : listed ? list.live : field];
        if (!planned && !listed) roots.push(rest);
        if (!dy || rail.activeFocus) roots.push(rail);
        const to = Walk.next(page, roots, from, dx, dy);
        if (!to) return false;
        if (to === field) {
            // Down into the wall or back to it: the card that has the focus if it is in sight, or the first that is.
            if (field.focusIndex < 0 || !inSight(field.focusIndex)) { const at = firstInSight(); if (at >= 0) { field.focusIndex = at; focusTo(at, true) } }
        }
        to.forceActiveFocus(dx < 0 || dy < 0 ? Qt.BacktabFocusReason : Qt.TabFocusReason);
        return true;
    }
    function keyed(event) {
        hurry(); byKeys = true;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
        const way = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[event.key];
        if (way && browser && browser.detail) { browser.previewStep(way[0], way[1]); event.accepted = true; return }
        if (way) { step(way[0], way[1]); event.accepted = true; return }
        if (event.key === Qt.Key_Slash || event.text === "/") { if (roof.search.visible) { roof.search.begin(); showTop(); event.accepted = true } }
    }
    Keys.onPressed: event => keyed(event)
    function hostAction(action) {
        hurry();
        const way = {left: [-1, 0], right: [1, 0], up: [0, -1], down: [0, 1]}[action], on = Window.activeFocusItem;
        if (browser && browser.detail) { if (way) browser.previewStep(way[0], way[1]); else if (on && on.click && (action === "enter" || action === "select")) on.click(); return true }
        if (editor.item && editor.item.shown && editor.item.hostAction) return editor.item.hostAction(action);
        if (way) { byKeys = true; return on === field ? walked(way[0], way[1]) || step(way[0], way[1]) : on && on.hostAction && on.hostAction(action) || step(way[0], way[1]) }
        if (action === "enter" || action === "select") { if (on === field) openAt(field.focusIndex); else if (on && on.click) on.click(); else if (on && on.hostAction) return on.hostAction(action); else if (refused.visible) refused.take(); else toWall(); return true }
        if (action === "menu") { if (on === field) menuAt(field.focusIndex); else if (strip.work && strip.work.id) askMenu(strip.work.id, strip, null); else return false; return true }
        if (action === "search" && roof.search.visible) { roof.search.begin(); showTop(); return true }
        return false;
    }
    function handleBack() {
        hurry();
        if (editor.item && (editor.item.shown || editor.item.coming)) { editor.item.close(); return true }
        if (browser) return browser.backDirectory();
        if (weekly) {
            if (week.item && week.item.handleBack && week.item.handleBack()) return true;
            if (!direct) { call("schedule", {on: false}); return true }
        }
        return false;
    }
    function goBack() { if (!Ui.stage || !Ui.stage.handleBack()) Ui.call("back") }

    // ---- For the stage ---------------------------------------------------------------------
    function placeOf(id) {
        const other = planned ? week.item : listed ? list.live : null;
        if (planned || listed) { const at = other && other.placeOf ? other.placeOf(id) : null; return at ? other.mapToItem(page, at) : null }
        const at = wall.indexOf(id);
        if (at < 0) return null;
        const rect = field.mapToItem(page, field.posterRect(at));
        return rect.y + rect.height < roof.y + roof.full || rect.y > strip.y ? null : rect;
    }
    // The end of a flight is for all of them: the view may have changed while it lasted.
    function setAway(id, away) {
        field.setAway(id, away);
        if ((planned || !away) && week.item && week.item.setAway) week.item.setAway(id, away);
        if ((listed || !away) && list.live && list.live.setAway) list.live.setAway(id, away);
    }
    function radiusOf(id) { return planned || listed ? 5 : Theme.radius.card }
    function places() {
        const all = {};
        for (const one of roof.tools.children) if (one.visible && one.objectName) { const what = {"bar-messages": "messages", "bar-settings": "client", "bar-full": "window", "bar-watch": "watch"}[one.objectName]; if (what) all[what] = one }
        return all;
    }

    // ---- On a narrow page the top goes out of the way --------------------------------------
    property real tucked: 0
    readonly property real rises: roof.full + Theme.overTop      // so far it has to go to be out of the window
    property real lastY: 0
    property bool rising: false
    readonly property bool tucks: (Theme.narrow || phoneLandscape) && !planned
    readonly property bool ranUnder: area.contentY - tucked > 12
    onTucksChanged: if (!tucks) tucked = 0
    function moved(y) {
        const by = y - lastY;
        lastY = y;
        if (!tucks) return;
        if (Math.abs(by) > .5) rising = by < 0;
        untuck.stop();
        tucked = roof.search.activeFocus ? 0 : Math.max(0, Math.min(tucked + by, rises, y));
    }
    function showTop() { if (tucked > 0) { untuck.to = 0; untuck.restart() } }
    function settleTop() { const most = Math.min(rises, area.contentY); if (tucked > 0 && tucked < most) { untuck.to = rising ? 0 : most; untuck.restart() } }
    NumberAnimation { id: untuck; target: page; property: "tucked"; duration: Theme.time(240, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }

    // ---- The cards -------------------------------------------------------------------------
    // A phone turned sideways can be wider than an iPad split. Keep its
    // filter button and collapsible header, and fit search beside the title.
    readonly property bool phoneLandscape: Kit.mobile && height < 480 && width >= 600 && width < 960
    readonly property real railWidth: Theme.narrow || phoneLandscape ? 0 : width < 1100 ? 236 : 264
    readonly property real cardEdge: width < 560 ? 12 : 24
    readonly property real topPad: planned && padThen > 0 ? padThen : roof.full + 20
    readonly property real bottomPad: strip.height + 16
    // In a very low window the strip would have the place of the posters.
    readonly property bool low: height < (Theme.narrow ? 480 : 540)
    readonly property real fading: weekly ? ebb : planned ? 0 : swapped

    function inSight(index) { const rect = field.posterRect(index); return rect.y + rect.height > topPad + 20 && rect.y < page.height - bottomPad - 40 }
    // The first card that is whole in sight, in the column the focus had.
    function firstInSight() {
        const was = field.focusIndex >= 0 ? field.posterRect(field.focusIndex) : null, x = was ? was.x + was.width / 2 : field.edge + 10;
        for (let y = topPad + 10; y < page.height - bottomPad; y += 40) { const at = field.indexAt(x, y); if (at >= 0 && field.posterRect(at).y >= topPad - 8) return at }
        return field.indexAt(x, topPad + 60);
    }
    function walked(dx, dy) {
        if (!shown) return false;                               // the cards from before are not to be seen
        // The wall was scrolled away from the card that has the focus: it goes on from what is seen.
        if (field.focusIndex >= 0 && !inSight(field.focusIndex) && !area.gliding) {
            const at = firstInSight();
            if (at >= 0) { field.focusLift = true; field.focusIndex = at; focusTo(at, false); area.glideTo(field.scrollFor(at, topPad + 6, bottomPad + 8)); return true }
        }
        if (!field.move(dx, dy)) return false;
        area.glideTo(field.scrollFor(field.focusIndex, topPad + 6, bottomPad + 8));
        return true;
    }
    function openAt(index) { if (!shown) { if (refused.visible) refused.take(); return } const id = wall.idAt(index); if (id) { hurry(); openWork(id, null) } }
    function menuAt(index, at) { const id = shown ? wall.idAt(index) : ""; if (!id) return; focusTo(index, true); spot.at(field.posterRect(index)); askMenu(id, at ? field : spot, at || null) }
    // What a menu asked for with a key opens beside.
    component Spot: Item { parent: field; function at(rect) { x = rect.x; y = rect.y; width = rect.width; height = rect.height } }
    Spot { id: spot }
    Spot { id: badge }

    ScrollArea {
        id: area
        x: page.railWidth; width: parent.width - x; height: parent.height
        visible: page.shown && opacity > 0; enabled: !page.planned
        opacity: page.fading * look.posters; scale: .985 + .015 * page.fading * look.posters
        focus: true
        busy: page.busy
        contentHeight: field.contentHeight
        barTop: roof.full; barBottom: strip.height
        onContentYChanged: { page.moved(contentY); if (!page.listed) look.hurry() }
        onMovingChanged: if (!moving) page.settleTop()
        PosterField {
            id: field
            objectName: "posters"
            readonly property rect walkRect: Qt.rect(0, page.topPad, width, Math.max(10, height - page.topPad - page.bottomPad))
            readonly property var walkFrom: { const here = scrollY + contentHeight + cardWidth; return focusIndex >= 0 && page.inSight(focusIndex) ? posterRect(focusIndex) : null }
            y: area.contentY; width: area.width; height: area.height
            scrollY: area.contentY; busy: page.busy || !page.current
            focus: true; activeFocusOnTab: true
            edge: page.cardEdge; gap: page.width < 560 ? 10 : page.phoneLandscape ? 12 : 16
            leastWidth: page.phoneLandscape ? Math.max(86, Math.min(118, (height - page.topPad) / 2))
                                            : width < 560 ? 98 : width < 1100 ? 132 : 144
            captionHeight: works.enriched ? 76 : 58
            topPad: page.topPad; bottomPad: page.bottomPad + page.cutRoom
            veilAt: roof.full - page.tucked; veil: Math.max(0, Math.min(1, (area.contentY - page.tucked) / 24))
            accent: Theme.accent; accentHi: Theme.accentHi; accentDeep: Theme.accentDeep; families: Theme.families
            zoom: Ui.stage ? Ui.stage.zoom : 1; motion: Theme.motion
            onOpened: index => { page.byKeys = false; forceActiveFocus(Qt.MouseFocusReason); page.focusTo(index, true); page.openAt(index) }
            onPeeked: index => {
                if (Kit.touchInput) { page.byKeys = false; forceActiveFocus(Qt.MouseFocusReason) }
                page.focusTo(index, Kit.touchInput)
            }
            onMenuAsked: (index, at) => { page.byKeys = false; page.hurry(); forceActiveFocus(Qt.MouseFocusReason); page.menuAt(index, at) }
            onFilledChanged: page.say()
            // What the number or the tick on a poster means, said when the pointer rests on it.
            HoverHandler { id: over; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; cursorShape: field.hoverIndex >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor }
            readonly property int marked: {         // whose number or tick the pointer is on
                if (hoverIndex < 0 || !over.hovered) return -1;
                const box = posterRect(hoverIndex), at = over.point.position;
                return at.x > box.x + box.width - 36 && at.y < box.y + 28 ? hoverIndex : -1;
            }
            onMarkedChanged: { Ui.hideTip(badge); if (marked >= 0) telling.restart(); else telling.stop() }
            Timer {
                id: telling
                interval: 550
                onTriggered: {
                    if (page.busy || Ui.openMenu) return;
                    const card = wall.card(field.marked), box = field.posterRect(field.marked), text = card.unwatched ? (card.fresh ? "有新入库的集，" : "") + "还有 " + card.unwatched + " 集没看" : card.done ? "看完了" : "";
                    if (!text) return;
                    badge.at(Qt.rect(box.x + box.width - 26, box.y - 14, 32, 34));
                    Ui.showTip(badge, text);
                }
            }
            onUnsupported: if (Ui.host) Ui.host.fail("this graphics driver cannot draw the poster wall")
            onActiveFocusChanged: if (activeFocus && page.byKeys && focusIndex >= 0) focusLift = true; else if (!activeFocus) focusLift = false
            Accessible.role: Accessible.List
            Accessible.name: page.name + (page.said.seq && focusIndex >= 0 ? "，" + (wall.card(focusIndex).title || "") : "")
            Keys.onPressed: event => {
                page.hurry(); page.byKeys = true;
                if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
                const way = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[event.key];
                if (way) { if (!page.walked(way[0], way[1])) page.step(way[0], way[1]) }
                else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) && !event.isAutoRepeat) page.openAt(focusIndex);
                else if (event.key === Qt.Key_Menu) page.menuAt(focusIndex);
                else return;
                event.accepted = true;
            }
        }
        Notice {
            id: rest
            objectName: "wall-rest"
            visible: page.cut && !page.listed
            x: (area.width - width) / 2; y: field.contentHeight - page.bottomPad - page.cutRoom + 14; width: Math.min(360, area.width - 40)
            text: page.cutWaits ? "正在读取后面的…" : "后面的没有读到"; loading: page.cutWaits; retry: page.cutWaits ? "" : "重试"
            onAgain: page.call("retry", {})
            Keys.onPressed: event => page.keyed(event)
        }
        // The names of the quarters, a few that are used again as the wall goes by.
        Repeater {
            model: field.heads.length ? 7 : 0
            Item {
                id: head
                required property int index
                readonly property int first: page.firstHead
                readonly property int at: { const base = first - first % 7 + index; return base < first ? base + 7 : base }
                readonly property var says: at < field.heads.length ? field.heads[at] : null
                visible: says !== null
                x: field.edge; y: says ? says.y : 0; width: field.width - 2 * field.edge; height: 46
                opacity: page.headsHere * (1 - field.veil * Math.max(0, Math.min(1, 1 - (y + 20 - area.contentY - field.veilAt) / 30)))
                Rectangle { y: 15; width: 3; height: 16; radius: 1.5; color: Theme.accent }
                Label { id: label; x: 13; height: parent.height; text: head.says ? head.says.label : ""; font.pixelSize: 18; weight: Font.Bold }
                Label { id: many; x: label.x + label.implicitWidth + 12; height: parent.height + 3; text: head.says ? head.says.count + " 部" : ""; font.pixelSize: 12; color: Theme.muted }
                Rectangle { x: many.x + many.implicitWidth + 16; width: parent.width - x; height: 1; y: 24; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#26ffffff" } GradientStop { position: 1; color: "#00ffffff" } } }
            }
        }
    }
    property real headsHere: 1
    NumberAnimation { id: headsIn; target: page; property: "headsHere"; from: 0; to: 1; duration: Theme.time(420); easing.type: Easing.OutCubic }
    readonly property int firstHead: {
        const all = field.heads, y = area.contentY;
        let low = 0, high = all.length;
        while (low < high) { const mid = (low + high) >> 1; if (all[mid].y + 46 < y) low = mid + 1; else high = mid }
        return low;
    }
    // A turn of the wheel or a press ends what plays by itself.
    WheelHandler { acceptedDevices: PointerDevice.AllDevices; grabPermissions: PointerHandler.TakeOverForbidden; onWheel: event => { page.hurry(); page.byKeys = false; event.accepted = false } }
    TapHandler { grabPermissions: PointerHandler.TakeOverForbidden; onPressedChanged: if (pressed) { page.hurry(); page.byKeys = false } onTapped: if (roof.search.activeFocus && !roof.search.contains(roof.search.mapFromItem(page, point.position))) page.toWall() }

    Loader {
        id: list
        // Once it was made it stays, empty and out of the way while the posters are there.
        readonly property bool needed: page.listed || look.lines > 0 || look.works.length > 0
        readonly property Item live: needed ? item : null
        property bool kept: false
        active: needed || kept; asynchronous: !needed
        onNeededChanged: feed()
        function feed() {
            if (!item) return;
            if (needed) { kept = true; item.anchor = page.laid ? page.anchorNow() : "" }
            item.shows = needed;
            if (needed && page.activeFocus && field.activeFocus) item.forceActiveFocus(); else if (needed && !page.activeFocus && area.focus) { item.focus = true; list.focus = true }
        }
        sourceComponent: Component { WallList { onSortBy: order => page.call("sort", {value: order, turn: true}) } }
        x: page.railWidth; y: page.topPad - (Kit.mobile ? 6 : 14); width: parent.width - x; height: strip.y - y
        visible: page.shown && opacity > 0; enabled: !page.planned
        opacity: page.fading * look.lines
        onLoaded: { item.data = wall; item.busy = Qt.binding(() => page.busy || !page.current || !page.listed); item.focusId = Qt.binding(() => strip.work ? strip.work.id || "" : ""); item.cut = Qt.binding(() => page.cut); item.cutWaits = Qt.binding(() => page.cutWaits); feed() }
        Connections {
            target: list.item; ignoreUnknownSignals: true
            // The lines keep the keys when the wall cannot be read any more; the next one goes to the button.
            function onPeeked(id) { if (page.shown) page.focusTo(wall.indexOf(id), Kit.touchInput); else if (refused.visible && list.live && list.live.activeFocus) refused.take() }
            function onOpened(id) { if (page.shown) page.openWork(id, null); else if (refused.visible) refused.take() }
            function onMenuAsked(id, point) { if (page.shown) page.askMenu(id, list.item, point) }
            function onAgain() { page.call("retry", {}) }
            function onLeftBy(key) { const way = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[key]; if (way) page.step(way[0], way[1]) }
        }
    }

    Connections { target: list.live ? list.live.scroller : null; enabled: page.listed; function onMovingChanged() { if (target.moving) look.hurry() } }
    WallTurn {
        id: look
        z: 1
        page: page
        width: parent.width; height: parent.height
        field: field; list: list.live
        beside: page.railWidth; above: roof.full - page.tucked; below: strip.y
    }

    // ---- Round the cards -------------------------------------------------------------------
    // In the order in which Tab goes on from the cards: the strip, the top, the filters. z says what lies over what.
    Loader {
        id: week
        z: 3
        active: false; asynchronous: page.ahead; source: active ? "SchedulePage.qml" : ""
        y: roof.barHeight; width: parent.width; height: strip.y - y
        visible: page.planned
        opacity: page.planned ? page.swapped : 0; scale: .985 + .015 * page.swapped
        onLoaded: { item.page = page; item.view = Qt.binding(() => page.view); item.current = Qt.binding(() => page.current && page.planned); item.busy = Qt.binding(() => page.busy || !page.planned) }
    }
    WallStrip {
        id: strip
        z: 4
        page: page
        readonly property real come: page.stripStays ? 1 : page.part(page.dealing, 240, 520)
        x: page.planned ? 0 : page.railWidth; width: parent.width - x
        y: parent.height - height
        height: page.low ? 0 : tall
        // A library without works has nothing to say about one.
        visible: !page.low && (page.planned || page.shown && !(page.said.empty && !page.controls.clear))
        // Solid soon: the posters behind it would show through while it comes up.
        opacity: Math.min(1, come * 2.5)
        transform: Translate { y: Theme.full ? 60 * (1 - strip.come) : 0 }
        hint: page.planned ? page.plan.hint || "" : ""
    }
    WallTop {
        id: roof
        z: 3
        page: page
        y: -page.tucked; width: parent.width; side: page.railWidth
        opacity: .3 + .7 * page.swapped
    }
    // The cards under the top do not feel the pointer there; the rail beside it does.
    MouseArea { z: 2; x: page.railWidth; width: parent.width - x; y: -page.tucked; height: roof.full; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = false }
    WallRail {
        id: rail
        z: 1
        page: page
        y: roof.barHeight; width: page.railWidth; height: parent.height - y
        visible: page.railWidth > 0 && page.shown && (!page.planned || opacity > 0); enabled: !page.planned
        opacity: page.fading
    }

    // ---- Nothing to show -------------------------------------------------------------------
    Item {
        id: nothing
        x: page.railWidth; y: page.topPad; width: parent.width - x; height: strip.y - y
        visible: !page.planned && !page.shown && page.status.state !== "file"
            && (!page.waitingForOrder || page.status.state === "failed" || page.status.state === "loading")
        Grid {
            id: blanks
            readonly property int fits: Math.max(2, Math.floor((nothing.width - 2 * field.edge + field.gap) / (field.leastWidth + field.gap)))
            readonly property real wide: (nothing.width - 2 * field.edge + field.gap) / fits - field.gap
            visible: page.status.state !== "failed"
            x: field.edge; columns: fits; columnSpacing: field.gap; rowSpacing: 74
            Repeater { model: blanks.visible ? Math.min(40, blanks.fits * 2) : 0; Skeleton { required property int index; order: index; width: blanks.wide; height: width * 1.5; radius: Theme.radius.card } }
        }
        // Said where the number of works will stand.
        Row {
            visible: page.status.state !== "failed"
            x: field.edge; y: -48; height: 28; spacing: 10
            Spinner { width: 16; height: 16; anchors.verticalCenter: parent.verticalCenter; running: parent.visible && !page.busy }
            Label { height: parent.height; text: page.status.text || "正在读取片库…"; font.pixelSize: 13; color: Theme.muted }
        }
        Notice {
            id: refused
            objectName: "wall-notice"
            anchors.centerIn: parent; width: Math.min(420, parent.width - 40)
            visible: page.status.state === "failed"
            text: page.status.text || "读不到这个片库"
            retry: "重试"
            onAgain: page.call("retry", {})
        }
    }
    Notice {
        objectName: "wall-empty"
        x: page.railWidth + (parent.width - page.railWidth - width) / 2; y: page.topPad + (strip.y - page.topPad - height) / 2; width: Math.min(420, parent.width - page.railWidth - 40)
        text: page.said.empty || ""
        retry: ""
        opacity: page.shown && !page.planned && page.said.empty ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }
    }

    // ---- Over all of it --------------------------------------------------------------------
    Loader { id: editor; objectName: "wall-editor"; active: false; asynchronous: page.ahead; source: active ? "FilterEditor.qml" : ""; anchors.fill: parent; z: 5; onLoaded: { item.wall = wall; item.browser = page.browser } }
    // Both and the list are made ahead, a little with every frame, so that they open at once. Who opens one before that
    // waits for the rest of it.
    property bool ahead: true
    Timer { interval: 1500; repeat: true; running: page.current && page.shown && !page.busy && !(list.kept && editor.active && (week.active || page.films || !!page.browser)); onTriggered: if (!list.kept) list.kept = true; else if (list.status === Loader.Loading) return; else if (!editor.active) editor.active = true; else if (editor.status !== Loader.Loading) week.active = true }

    // A wall that has not been looked at for a while gives its pictures' memory back.
    Timer { interval: 90000; running: !page.current && page.shown; onTriggered: field.release() }
}
