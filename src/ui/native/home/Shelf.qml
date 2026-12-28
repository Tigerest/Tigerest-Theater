import QtQuick
import Tigerest.Native
import "../kit"

// One of the two rows of works: its heading with what belongs to it, and the works. It is as wide as the
// page. The page tells it what the web page said (take, count) and is told what the viewer does.
FocusScope {
    id: shelf
    property string name                           // keep, recent
    property bool lit: false                       // the big picture follows this row
    property bool busy: false
    property string chosen                         // the id of the work the big picture shows, or showed last
    property real edge: Theme.homeEdge
    property int columns: 8
    property bool phone: Theme.narrow

    property var row: ({})                         // the last home.row, without its cards
    property var cards: ({})                       // by id
    property var ids: []
    readonly property bool loading: row.state === "loading"
    readonly property alias rail: rail
    readonly property bool moving: rail.moving
    property bool waits: false                     // other works are on their way; the ones shown are the last ones
    readonly property bool said: row.state !== undefined
    property bool wanted: true                     // false: nothing will be said of it, so it is not there
    visible: said || wanted

    signal chose(string id, string how)            // hover, keys
    signal opened(string id, Item cover)
    signal playWanted(string id)
    signal menuWanted(string id, Item cover, point at)
    signal turned(string reason)                   // other works stand in the row, or in another order
    signal more()
    signal switched(string value)
    signal organize()

    readonly property real headHeight: phone ? 40 : 44
    readonly property real inner: width - edge * 2
    // So far the row runs out of the page's column. In a window much wider than the page it does not go on to
    // the window's edge: the works fade there.
    readonly property real beside: Math.min(edge, 90)
    function seen(index) {
        if (edge <= beside) return 1;
        const x = index * (cell + spread) - rail.offset;
        return Math.max(0, Math.min(1, (x + cell + beside) / cell, (inner + beside - x) / cell));
    }
    readonly property real gap: phone ? 12 : Theme.gap
    readonly property real cell: phone ? Math.round(Math.max(104, Math.min(width * .32, 172))) : Math.floor((inner - gap * (columns - 1)) / columns)
    readonly property real spread: phone ? gap : (inner - cell * columns) / (columns - 1)
    readonly property real posterHeight: Math.round(cell * 1.5)
    readonly property real railY: headHeight + 14
    readonly property bool bare: said && ids.length === 0         // a line of text in place of the works
    implicitHeight: !said && !wanted ? 0 : railY + (bare && !loading ? 76 : rail.cellHeight)

    // ---- What the web page says ------------------------------------------------------------
    function light(card) {
        return {id: card.id, type: card.type, name: card.name, line: card.line, badge: card.badge, dot: card.dot, percent: card.percent, poster: card.poster, label: card.label,
            resumes: !!card.resume, resumeText: card.resume && card.hero && card.hero.primary && card.hero.primary.act === "resume" ? card.hero.primary.text : "继续播放"};
    }
    property var due: null                         // a change of content that has to wait for the end of a reorder
    property real flowsUntil: 0
    function lay(change) {
        due = null; late.stop();
        const now = Date.now();
        // Content that comes in the middle of a reorder would break it off: the reorder goes on with it.
        if (change === FlowRepeater.Quiet && now < flowsUntil) change = FlowRepeater.Reorder;
        else if (change !== FlowRepeater.Quiet) { flowsUntil = now + Theme.time(560, "move"); flowed.restart() }
        rail.repeater.show(ids.map(id => light(cards[id])), change);
    }
    function take(data) {
        const before = row, reason = data.reason;
        const known = reason === "start" && !said ? {} : Object.assign({}, cards);
        if (data.cards) for (const card of data.cards) known[card.id] = card;
        row = {reason: reason, state: data.state, library: data.library, title: data.title, sticker: data.sticker, more: data.more, text: data.text, retry: data.retry};
        if (!data.ids) { waits = data.state === "loading" && ids.length > 0; if (data.state === "failed") empty(); return }
        waits = false;
        const next = data.ids.filter(id => known[id]), same = next.length === ids.length && next.every((id, at) => id === ids[at]);
        const fresh = ids.length === 0, other = !before.library || !data.library || before.library.id !== data.library.id || reason === "folder" || reason === "summary";
        const kept = {}, held = next.indexOf(ids[rail.focusIndex]);     // where the one is now that the keyboard is at
        for (const id of next) kept[id] = known[id];
        cards = kept;
        ids = next;
        if (held >= 0) rail.focusIndex = held; else if (other) rail.focusIndex = 0;
        // Read again, for example because something was watched: the works change places before the viewer's eyes,
        // also while a poster flies back: it asks for its place at every step.
        if (reason === "data" && !same && !fresh) { still = true; stillAt = null }
        lay(same ? FlowRepeater.Quiet : fresh ? FlowRepeater.Enter : FlowRepeater.Reorder);
        if (other && !same) rail.jumpTo(0);            // told first: what is in sight sets out from there
        turned(reason);
    }
    function empty() { ids = []; cards = ({}); lay(FlowRepeater.Reorder); turned("failed") }
    // The episodes of one work were counted. Many come one after another: they are shown together.
    function count(card) {
        if (!cards[card.id]) return;
        cards[card.id] = card;
        due = FlowRepeater.Quiet;
        if (!late.running) late.start();
    }
    Timer { id: late; interval: 90; onTriggered: if (Date.now() < shelf.flowsUntil) restart(); else if (shelf.due !== null) shelf.lay(shelf.due) }

    // ---- What the viewer does --------------------------------------------------------------
    property string under                          // the work the pointer rests on
    function look(id, on, keys) {
        if (!on) { if (under === id) under = ""; return }
        if (!keys) under = id;
        if (keys) chose(id, "keys");
        else if (!rail.moving && !settling()) { still = false; chose(id, "hover") }
    }
    // The page or the works move under a pointer that rests: nothing is chosen before they stand still.
    property bool passing: false
    function settling() { return passing || Date.now() < flowsUntil }
    Timer { id: flowed; interval: Theme.time(560, "move") + 20; onTriggered: shelf.lookAgain() }
    onPassingChanged: if (!passing) lookAgain()
    Connections { target: rail; function onMovingChanged() { if (!rail.moving) shelf.lookAgain() } }
    // The works changed places by themselves: another one lies under the pointer now, but nobody pointed at it. It is
    // chosen as soon as the pointer moves.
    property bool still: false
    property var stillAt: null
    function nudge(at) {
        if (!still) return;
        if (!stillAt) { stillAt = at; return }
        if (Math.hypot(at.x - stillAt.x, at.y - stillAt.y) < 2) return;
        still = false;
        if (!settling()) lookAgain();
    }
    function lookAgain() { if (!Kit.touchInput && under && !still && !passing && !rail.moving && cards[under]) chose(under, "hover") }
    function reached(index) { rail.focusIndex = index }
    function pressed(id, cover) { opened(id, cover) }
    function play(id) { playWanted(id) }
    function menuAsked(id, cover, at) { menuWanted(id, cover, at) }

    // The row moves just enough to show the chosen one; the page never does.
    function follow() { const at = ids.indexOf(chosen); if (at >= 0 && under !== chosen) rail.reveal(at) }
    function coverOf(id) { return rail.repeater.itemAt(ids.indexOf(id)) }
    function inSight(id) {
        const at = ids.indexOf(id), x = at * (cell + spread) - rail.offset;
        return at >= 0 && x > -beside - cell * .5 && x < inner + beside - cell * .5;
    }

    // ---- The keyboard ----------------------------------------------------------------------
    property int awaited: -1                       // it is on its way into sight
    function focusWork(index, reason) {
        if (!ids.length) return false;
        const at = Math.max(0, Math.min(ids.length - 1, index));
        awaited = rail.focusOn(at, reason) ? -1 : at;
        if (awaited >= 0) { rail.how = reason === undefined ? Qt.TabFocusReason : reason; rail.forceActiveFocus(rail.how) }
        return true;
    }
    // From above or below: the one nearest to where the keyboard comes from, else the chosen one.
    function enterAt(x) {
        if (!ids.length) return false;
        const from = Math.ceil((rail.offset - 8) / (cell + spread)), many = Math.floor((inner + spread) / (cell + spread));
        const at = x === undefined ? Math.max(from, Math.min(from + many - 1, ids.indexOf(chosen))) : from + Math.max(0, Math.min(many - 1, Math.floor((x - edge) / (cell + spread))));
        return focusWork(at, Qt.TabFocusReason);
    }
    function focusHead(last) {
        const all = [title, moreButton, organizer].filter(one => one.visible && one.enabled && one.activeFocusOnTab);
        if (!all.length) return false;
        all[last ? all.length - 1 : 0].forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    readonly property bool onHead: head.activeFocus
    readonly property real toolsAt: edge + tools.x
    readonly property real titleEnd: edge + title.x + title.width
    function stepHead(by) {
        const all = [title, moreButton, organizer].filter(one => one.visible && one.enabled && one.activeFocusOnTab), at = all.findIndex(one => one.activeFocus) + by;
        if (at >= 0 && at < all.length) all[at].forceActiveFocus(Qt.TabFocusReason);
    }

    onLitChanged: glide(false)
    onChosenChanged: glide(true)
    function glide(moves) {
        const at = ids.indexOf(chosen), item = rail.repeater.itemAt(at), where = rail.repeater.rectOf(at);
        if (moves && lit) ring.glide(item, where); else ring.follow(item, where);
    }

    // ---- The heading -----------------------------------------------------------------------
    FocusScope {
        id: head
        x: shelf.edge; width: shelf.inner; height: shelf.headHeight
        Picture {
            id: sticker
            readonly property real size: shelf.phone ? 32 : 40
            width: size; height: size; anchors.verticalCenter: parent.verticalCenter
            source: shelf.row.sticker ? "qrc:/web-client/extension/home-art/" + shelf.row.sticker + ".png" : ""
            contain: true; mipmap: true
            // It gives a little jump when other works come.
            property real hop: 0
            transform: Translate { y: -10 * Math.sin(Math.PI * sticker.hop) }
            rotation: -9 * Math.sin(Math.PI * 2 * hop)
            NumberAnimation { id: hops; target: sticker; property: "hop"; from: 0; to: 1; duration: Theme.time(520, "play"); easing.type: Easing.OutSine }
            Connections { target: shelf; function onTurned(reason) { if (reason === "folder" || reason === "summary") hops.restart() } }
        }
        Press {
            id: title
            objectName: shelf.name + "-title"
            readonly property bool menus: shelf.name === "keep"
            x: sticker.width + 6; height: parent.height
            width: Math.min(words.implicitWidth + 12 + (menus ? 32 : 0), parent.width - x - tools.width - 16)
            radius: 10; give: .98
            enabled: menus; opacity: 1; activeFocusOnTab: menus
            hoverEnabled: menus
            text: words.text
            Accessible.role: menus ? Accessible.ButtonDropDown : Accessible.Heading
            onClicked: shelf.openSwitch()
            contentItem: Item {
                Label {
                    id: words
                    x: 6; width: Math.min(implicitWidth, parent.width - 6 - (title.menus ? 32 : 0)); height: parent.height
                    text: shelf.row.title || ""
                    font.pixelSize: Theme.size.row; weight: Font.Bold
                    color: title.menus && title.hot ? Theme.accent : Theme.text
                    Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
                }
                Icon {
                    visible: title.menus
                    x: words.x + words.width + 6; y: Math.round((parent.height - height) / 2) + 1; width: 22; height: 22
                    name: "down"; color: title.hot ? Theme.accent : Theme.muted
                    rotation: shelf.menuUp ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.time(260, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                }
            }
        }
        Row {
            id: tools
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            Pill {
                id: moreButton
                objectName: shelf.name + "-more"
                visible: !!shelf.row.more
                height: 40; side: 12; look: "quiet"; letter: 14; tail: "next"; spacing: 3
                activeFocusOnTab: visible
                text: shelf.row.more || ""
                onClicked: shelf.more()
            }
            IconButton {
                id: organizer
                objectName: "organize"
                visible: shelf.name === "keep"
                activeFocusOnTab: visible
                filled: true; glyph: "tune"; tip: shelf.organizeText
                onClicked: shelf.organize()
            }
        }
    }
    property string organizeText: "整理首页"
    property var summaries: []                     // of home.prefs
    property string summary
    property bool menuUp: false
    function openSwitch() {
        const entries = summaries.map(one => ({id: one.value, text: one.text, checked: one.value === summary})).concat([{id: "organize", text: organizeText, icon: "tune"}]);
        if (entries.length > 1) entries[entries.length - 2].divider = true;
        menuUp = true;
        Ui.menu(title, entries, id => { if (id === "organize") organize(); else if (id !== summary) switched(id) }, {closed: () => shelf.menuUp = false});
    }

    // ---- The works -------------------------------------------------------------------------
    Rail {
        id: rail
        objectName: shelf.name + "-rail"
        y: shelf.railY; width: shelf.width
        edge: shelf.edge; gap: shelf.spread
        cellWidth: shelf.cell; cellHeight: shelf.posterHeight + caption
        readonly property real caption: 10 + Math.round(Theme.size.name * 1.4) + Math.round(Theme.size.small * 1.6)
        arrowAt: shelf.posterHeight / 2
        enabled: !shelf.waits
        opacity: shelf.waits ? .38 : 1
        delegate: ShelfCover { host: shelf }
        // The ones shown stay until the next are there; they step back only if that takes a moment.
        Behavior on opacity { SequentialAnimation { PauseAnimation { duration: shelf.waits ? 140 : 0 } NumberAnimation { duration: Theme.time(200) } } }
        Accessible.name: shelf.row.title || ""
        Connections {
            target: rail.repeater
            function onLayoutDone() { shelf.glide(false) }
            function onItemShown(index, item) {
                if (shelf.ids[index] === shelf.chosen) shelf.glide(false);
                if (index === shelf.awaited && rail.activeFocus) { shelf.awaited = -1; item.forceActiveFocus(rail.how) }
            }
            function onItemGone(index, item) { if (item === ring.target) ring.follow(null, rail.repeater.rectOf(index)) }
        }
        GlideRing {
            id: ring
            parent: rail.repeater
            pictureHeight: shelf.posterHeight
            shown: shelf.lit && !shelf.waits && shelf.ids.includes(shelf.chosen)
            out: target && target.visualFocus ? 4 : 0
        }
        Keys.onPressed: event => {
            if (event.modifiers & ~Qt.KeypadModifier) return;
            if (event.key === Qt.Key_Home) shelf.focusWork(0);
            else if (event.key === Qt.Key_End) shelf.focusWork(shelf.ids.length - 1);
            else return;
            event.accepted = true;
        }
    }
    // Nobody points at a work that is not seen there.
    Repeater {
        model: shelf.edge > shelf.beside ? 2 : 0
        MouseArea { x: index ? shelf.width - width : 0; y: rail.y; width: shelf.edge - shelf.beside; height: rail.height; hoverEnabled: true }
    }
    // Nothing is known yet: the places of the works.
    Repeater {
        model: shelf.bare && shelf.loading || !shelf.said ? shelf.phone ? 4 : shelf.columns : 0
        Skeleton { required property int index; order: index; x: shelf.edge + index * (shelf.cell + shelf.spread); y: shelf.railY; width: shelf.cell; height: shelf.posterHeight; radius: Theme.radius.cover }
    }
    Row {
        x: shelf.edge; y: shelf.railY + 6; height: 44
        spacing: 16
        visible: opacity > 0
        opacity: shelf.bare && !shelf.loading ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
        Label { anchors.verticalCenter: parent.verticalCenter; text: shelf.row.text || ""; color: Theme.muted; font.pixelSize: 15; width: Math.min(implicitWidth, shelf.inner - (again.visible ? again.width + 16 : 0)) }
        Pill {
            id: again
            objectName: shelf.name + "-retry"
            visible: !!shelf.row.retry; height: 40; glyph: "refresh"; text: "重试"; anchors.verticalCenter: parent.verticalCenter
            onClicked: if (visible) shelf.retry()
            // Read after all: the keys go on to the works, or back to the page when there are none.
            readonly property bool over: activeFocus && !shelf.row.retry && !(shelf.bare && shelf.loading)
            onOverChanged: if (over) Qt.callLater(() => { if (over && !shelf.focusWork(0, focusReason)) shelf.focus = false })
        }
    }
    signal retry()
}
