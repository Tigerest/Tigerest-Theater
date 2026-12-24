import QtQuick
import Tigerest.Native
import "../kit"

// The episodes of a season as pictures or as a list. It may be more than a thousand: only what is in sight
// exists. Another season, order or way of showing them lets them flow to where they belong.
Item {
    id: pane
    property var page
    property bool shown: false
    property real start: 0                           // where it stands in what is scrolled
    property var ids: []                           // in the order to show
    property int at: 0                             // the one the keyboard is at
    property int wanted: -1                        // the keyboard waits for this one to be made
    signal touched(var some)                       // the rows with these ids say something else; null: all
    signal relaid(real before)                     // pictures became a list, or the other way round

    readonly property var told: page.episodes
    readonly property string phase: page.failedSeason ? "failed" : told ? told.state : ""
    readonly property bool list: page.layout === "list"
    readonly property real letter: Theme.size.name
    readonly property int columns: list ? (width >= 1500 ? 2 : 1) : width >= 2000 ? 6 : Theme.width >= 1280 ? 5 : Theme.width > 920 ? 4 : Theme.width > 600 ? 3 : 2
    readonly property real least: list ? 48 : Math.round(Theme.scaled(12, 1.7, 30))
    readonly property real gapY: list ? 13 : Theme.width > 600 ? 28 : 20
    readonly property real cellWide: Math.floor((width - (columns - 1) * least) / columns)
    readonly property real gapX: columns > 1 ? (width - columns * cellWide) / (columns - 1) : 0        // so that the last one ends with the page
    readonly property real stillWidth: list ? Math.round(Math.min(cellWide * .38, 256)) : cellWide
    readonly property real stillHeight: Math.round(stillWidth * .5625)
    readonly property real cellHigh: list ? stillHeight + 20 : stillHeight + 11 + Math.round(letter * 1.45) + 22
    readonly property int lines: Math.ceil(ids.length / columns)
    readonly property real gridHeight: lines ? lines * (cellHigh + gapY) - gapY : 0
    readonly property bool some: ids.length > 0
    implicitHeight: (some ? gridHeight : phase === "" ? 2 * (cellHigh + gapY) : 220) + (after.height > 0 ? after.height + 56 : 0)

    function rowOf(id) { return page.rows[id] || page.rowsBefore[id] || ({}) }
    function yOf(index) { return Math.floor(index / columns) * (cellHigh + gapY) }
    readonly property alias flow: flow

    // Another season (or the first): what is new rises in a wave. The list is told before the page is put to another place
    // for it, also by its new height: what is in sight sets out from where it is on the screen.
    function show(list, how) {
        flow.show(list, how === "open" ? FlowRepeater.Enter : FlowRepeater.Reorder);
        ids = list;
        at = Math.max(0, Math.min(at, list.length - 1));
        const now = Math.max(0, list.findIndex(id => page.rows[id] && (page.rows[id].current || page.rows[id].next)));
        if (how !== "data") at = now;
    }
    // The one that is at the top of the page stays there. It is put 8 below the bar, so of the line before nothing but the
    // space under it is in sight: that line is not the top one, or every change would go up by one more.
    function lay(then) {
        const before = stillWidth, seen = page.scroll.contentY + page.stuckAt - start;
        const first = seen > 0 ? Math.min(ids.length - 1, Math.floor((seen + 8 + gapY) / (cellHigh + gapY)) * columns) : -1;
        flow.show(ids, FlowRepeater.Reorder);
        then();
        if (first > 0) page.scroll.jumpTo(start + yOf(first) - page.stuckAt - 8);
        if (stillWidth !== before) relaid(before);
    }

    // ---- What a card asks for ----------------------------------------------------------------
    function open(card) { page.openRow(card.row, card.picture) }
    function play(card) { if (card.row.play) page.play(card.row.play, card.row.id) }
    function menuOf(card, point) { page.menuFor(card, card.row.id, point, card.row) }

    // ---- The keyboard ------------------------------------------------------------------------
    function go(index) {
        if (index < 0 || index >= ids.length) return false;
        const scroll = page.scroll, y = start + yOf(index) - page.stuckAt, far = scroll.height * 2;
        // A long way is not travelled in full.
        if (Math.abs(y - scroll.contentY) > far + scroll.height) scroll.jumpTo(y + (y > scroll.contentY ? -far : far));
        at = index;
        scroll.reveal(start + yOf(index), cellHigh, page.stuckAt + 24, Theme.foot + 40);
        const card = flow.itemAt(index);
        if (card) card.forceActiveFocus(Qt.TabFocusReason); else wanted = index;
        return true;
    }
    function flowNext(dx, dy) {
        if (!some || !box.activeFocus) return false;
        let to = flow.next(wanted >= 0 ? wanted : at, dx, dy);
        // From the end of a line on to the next one.
        if (to < 0 && dx) to = at + dx;
        return go(to);
    }
    Keys.onPressed: event => {
        const dx = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0, dy = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
        if ((dx || dy) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) && flowNext(dx, dy)) event.accepted = true;
        if (!box.activeFocus || event.modifiers & ~Qt.KeypadModifier) return;
        const page = columns * Math.max(1, Math.floor((pane.page.scroll.height - pane.page.stuckAt) / (cellHigh + gapY))), last = ids.length - 1;
        const to = event.key === Qt.Key_Home ? 0 : event.key === Qt.Key_End ? last : event.key === Qt.Key_PageDown ? Math.min(last, at + page) : event.key === Qt.Key_PageUp ? Math.max(0, at - page) : -1;
        if (to >= 0) event.accepted = go(to);
    }

    FocusScope {
        id: box
        width: parent.width; height: pane.gridHeight
        FlowRepeater {
            id: flow
            readonly property Item owner: pane
            width: parent.width; height: pane.gridHeight
            keyRole: ""
            layout: FlowRepeater.Grid; columns: pane.columns; cellWidth: pane.cellWide; cellHeight: pane.cellHigh; gapX: pane.gapX; gapY: pane.gapY
            view: pane.shown ? Qt.rect(0, pane.page.scroll.contentY - pane.start, width, pane.page.scroll.height) : Qt.rect(0, -40, 10, 10)
            busy: pane.page.busy
            opacity: pane.page.reading.length > 0 && pane.page.slowRead ? .45 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
            delegate: EpisodeCard { pane: flow.owner }
            onItemShown: (index, item) => { if (index === pane.wanted) { pane.wanted = -1; if (pane.at === index) item.forceActiveFocus(Qt.TabFocusReason) } }
        }
    }
    // The one that was looked for: a light goes round it once.
    function wink(index) { light.index = index; if (Theme.motion !== 2 && !page.busy) lit.restart() }
    Rectangle {
        id: light
        property int index: -1
        x: (index % pane.columns) * (pane.cellWide + pane.gapX) - 5; y: pane.yOf(index) - 5
        width: (pane.list ? pane.cellWide : pane.stillWidth) + 10; height: (pane.list ? pane.cellHigh : pane.stillHeight) + 10; radius: 17
        color: "transparent"; border { width: 2; color: Theme.accent }
        opacity: 0; visible: opacity > 0
        SequentialAnimation {
            id: lit
            PauseAnimation { duration: Theme.time(260) }
            NumberAnimation { target: light; property: "opacity"; from: 0; to: 1; duration: Theme.time(160) }
            PauseAnimation { duration: Theme.time(260) }
            NumberAnimation { target: light; property: "opacity"; to: 0; duration: Theme.time(620) }
            onStopped: light.opacity = 0
        }
    }
    // Before anything is known of them
    Loader {
        id: expected
        readonly property bool wanted: pane.phase === "" && !pane.some && pane.page.slow
        active: opacity > 0
        width: parent.width
        opacity: wanted ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(expected.wanted ? Theme.quick : 260) } }
        sourceComponent: Item {
            Repeater {
                model: pane.columns * 2
                Item {
                    required property int index
                    x: (index % pane.columns) * (pane.cellWide + pane.gapX); y: Math.floor(index / pane.columns) * (pane.cellHigh + pane.gapY)
                    Skeleton { order: index % pane.columns; width: pane.stillWidth; height: pane.stillHeight; radius: Theme.radius.cover }
                    Skeleton { order: index % pane.columns; x: pane.list ? pane.stillWidth + 22 : 0; y: pane.list ? pane.stillHeight / 2 - 18 : pane.stillHeight + 15; width: pane.list ? 260 : pane.stillWidth * .7; height: 14; radius: 7 }
                    Skeleton { order: index % pane.columns; x: pane.list ? pane.stillWidth + 22 : 0; y: pane.list ? pane.stillHeight / 2 + 8 : pane.stillHeight + 39; width: pane.list ? 160 : pane.stillWidth * .4; height: 11; radius: 5.5 }
                }
            }
        }
    }
    Notice {
        objectName: "episodes-notice"
        visible: !pane.some && pane.phase !== ""
        width: parent.width; height: 220
        text: pane.phase === "failed" ? (pane.told && pane.told.error || "剧集没有读到，请再试一次") : pane.told && pane.told.empty || "暂无可显示的剧集"
        retry: pane.phase === "failed" ? "重新读取" : ""
        loading: pane.page.reading.length > 0
        onAgain: pane.page.season(pane.page.missed || (pane.page.seasons ? pane.page.seasons.selected : ""), true)
        // Read after all: the keys go from the button to the first of them, as soon as this page has them.
        readonly property bool over: live && (pane.some || pane.phase === "empty")
        onOverChanged: if (over) Qt.callLater(() => { if (over && !(ringed && pane.go(0))) pane.page.toTab(ringed) })       // show() is done by then
    }
    // What will be on television
    SectionBlock {
        id: after
        page: pane.page; name: "upcoming"; heading: true; quiet: true
        wanted: pane.shown && pane.some
        start: pane.start + y
        shown: pane.shown
        y: pane.gridHeight + 56; width: parent.width
    }
}
