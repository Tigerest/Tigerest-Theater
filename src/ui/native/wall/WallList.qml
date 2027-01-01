import QtQuick
import Tigerest.Native
import "../kit"

// The wall as a list: a line for each work under a head whose columns order it. The lines are those in
// sight and a few more, used again while it scrolls; another filter or order makes them flow. Ordered by
// season it has the season's name before the first line of each.
//
// The page gives it the wall (data, the WallData the posters use too) and says which work has the focus
// (focusId). peeked: the pointer rested on a work, or a key went there; the strip should be about it.
// Places: placeOf, setAway and radiusOf are for the flight to a work's page, as a page has them.
FocusScope {
    id: list
    property WallData data: null                   // hides Item's own default property: see `children` below
    property bool shows: false                     // it is wanted: without that it has no lines and waits to be used again
    property string focusId
    property bool busy: Ui.busy || !visible
    property real edge: 24
    property real bottomRoom: 24                   // free below the last line
    signal sortBy(string order)
    signal peeked(string id)
    signal opened(string id)
    signal menuAsked(string id, point at)          // at: in this item
    signal leftBy(int key)                         // an arrow key that leads out of the list
    property bool cut: false                       // more lines could not be read: said behind the last one, with a button
    property bool cutWaits: false                  // they are being asked for again
    signal again()
    readonly property alias rest: rest

    readonly property alias scroller: area
    readonly property alias scrollY: area.contentY
    property string here: ""                       // the line with the mark
    property string anchor: ""                     // the work that is in sight when the list opens
    property var flown: ({})                       // works whose pictures are on their way to their lines or from them
    property int many: 0                           // lines
    property int hover: -1                         // the cell under the pointer
    property bool keyed: false                     // the mark was moved by keys: a ring as well

    function jumpTo(y) { area.jumpTo(y) }
    function reveal(id) { const at = rows.indexOf(id); if (at >= 0) { const box = rows.rectOf(at); area.reveal(box.y, box.height, box.height, box.height) } }
    function enter() { if (!busy) rows.enter() }
    function placeOf(id) {
        const line = rows.itemAt(rows.indexOf(id));
        if (!line) return null;
        const box = list.mapFromItem(line.picture, 0, 0, line.picture.width, line.picture.height);
        return box.y + box.height > area.y && box.y < area.y + area.height ? box : null;
    }
    function setAway(id, away) { rows.setAway(id, away) }
    function radiusOf() { return 5 }
    // For the way from the posters to the lines and back: by the numbers, for lines that need not be made yet.
    function lineOf(id) { const at = data ? data.indexOf(id) : -1; return at < 0 ? -1 : at + data.groups.filter(one => one[0] <= at).length }
    function lineAt(y) { return Math.floor((y - rows.y) / lineHeight) }
    function thumbOf(id) {
        const line = lineOf(id), place = column("poster"), high = Math.round(place.width * 1.5);
        return line < 0 ? null : Qt.rect(rows.x + place.x, area.y + rows.y + line * lineHeight - area.contentY + Math.round((lineHeight - high) / 2), place.width, high);
    }
    function idsInSight() {
        const all = [];
        for (let at = Math.max(0, lineAt(area.contentY)); at < many && all.length < 30 && rows.y + at * lineHeight < area.contentY + area.height; ++at) if (!lines.isHead(at)) all.push(data.idAt(at - data.groups.filter((one, group) => one[0] + group < at).length));
        return all;
    }
    function pictureOf(id) { return data.card(data.indexOf(id)).poster || "" }
    // The work to go on from in the other view: the marked one, or the first line that is whole in sight.
    function anchorNow() {
        const at = lineOf(here), first = Math.max(0, lineAt(area.contentY + lineHeight - 1));
        if (at >= first && rows.y + (at + 1) * lineHeight <= area.contentY + area.height) return here;
        return idsInSight()[area.contentY > 4 ? 1 : 0] || here;
    }
    function toSee(id) { const at = lineOf(id), y = rows.y + at * lineHeight; return at < 0 || y + lineHeight * 1.5 < area.height ? 0 : y - lineHeight * 1.2 }

    // ---- What is in it ---------------------------------------------------------------------
    readonly property var works: data ? data.works : ({})
    readonly property string sorted: data && data.controls.sort || ""
    readonly property string way: data && data.controls.direction || ""       // "asc" or "desc"; "" for an order without a direction
    property bool placed: false
    property real begun: -1                        // the view it was made with, whose fed() may still come
    function take(change) {
        rows.change = change;
        if (change === FlowRepeater.Reorder && !busy && Theme.motion !== Kit.Off) flowing.restart();
    }
    // Lines that pass over each other have a ground of their own for that long, or their words would mix.
    readonly property alias crossing: flowing.running
    function start() {
        if (!shows || !data || !data.ready || placed) return;
        placed = true;
        begun = data.view.seq || 0;
        lines.wall = data;
        rows.show(lines, FlowRepeater.Enter);
        // Put to its place before the lines are made, so that they are made there.
        const back = data.view.reason === "back" ? Number(data.view.scroll) : 0;
        area.jumpTo(back > 0 ? back : toSee(anchor || here));
    }
    onDataChanged: { placed = false; start() }
    onShowsChanged: {
        placed = false; keyed = false; current.shown = false; here = focusId;
        if (shows) { look(); start() } else { rows.change = FlowRepeater.Quiet; lines.wall = null }
    }
    onFocusIdChanged: if (focusId !== here) { here = focusId; keyed = keyed && rows.activeFocus }
    Component.onCompleted: { here = focusId; look(); start() }

    // ---- Columns ---------------------------------------------------------------------------
    // Three fold away in a window narrow enough, and two more on a phone's width.
    readonly property real letter: Math.round(Theme.scaled(13, .8, 15))
    readonly property real nameLetter: Math.round(Theme.scaled(14, .95, 17))
    readonly property real lineHeight: Math.round(Theme.scaled(62, 4, 76) / 4) * 4
    readonly property var columns: {
        const share = letter / 13, slim = width < 500, short_ = width < 900, tight = width < 1160, gap = slim ? 10 : tight ? 12 : 18;
        const fixed = {poster: Math.round((lineHeight - 10) / 1.5), quarter: slim ? 74 : (tight ? 124 : 146) * share, eps: (tight ? 88 : 104) * share, score: slim ? 34 : (tight ? 58 : 74) * share,
            rank: (tight ? 56 : 72) * share, updated: (tight ? 80 : 96) * share, state: (tight ? 92 : 108) * share};
        const names = works.directory ? (slim ? ["poster", "name", "quarter"] : ["poster", "name", "quarter", "updated", "state"])
            : ["poster", "name", "quarter"].concat(slim ? ["score"] : short_ ? ["eps", "score", "state"] : ["eps", "score", "rank", "studio", "updated", "state"]);
        let room = width - list.edge * 2 - 16 - gap * (names.length - 1);
        for (const name of names) room -= fixed[name] || 0;
        const wide = names.includes("studio") ? Math.max(90, Math.min(420, room * .3)) : 0, all = {};
        // In a wide window the columns stand further apart, instead of one hole behind the names.
        const more = Math.max(0, Math.min(48, Math.floor((room - wide - 470 * share) / (names.length - 2))));
        room -= more * (names.length - 2);
        let x = 8;
        for (const name of names) {
            const size = Math.max(40, Math.round(name === "name" ? room - wide : name === "studio" ? wide : fixed[name]));
            all[name] = {x: x, width: size};
            x += size + gap + (name === "poster" ? 0 : more);
        }
        return all;
    }
    // Lines are pictures of their words (see ListLine). They lie on whole pixels of the screen, or their letters
    // would be blurred; with sizes that can be divided by four that is so at 125, 150 and 175 % as well.
    readonly property bool whole: !Ui.stage || Ui.stage.zoom === 1
    property real above: 0                         // in the window
    function look() { above = mapToItem(null, 0, 0).y }
    onHeightChanged: look()
    readonly property real nudge: { const y = above + area.y + rows.y - area.contentY; return whole ? Math.round(y * Screen.devicePixelRatio) / Screen.devicePixelRatio - y : 0 }
    function column(name) { return columns[name] || nowhere }
    readonly property var nowhere: ({x: 0, width: 0})

    // Item's default property is hidden by `data`, so what is in here has to be named.
    children: [
        // ---- The head: a press orders the wall by that column, another turns the order round
        Item {
            id: head
            x: list.edge; width: list.width - list.edge * 2; height: 38
            Repeater {
                model: list.works.columns || []
                delegate: Press {
                    id: title
                    required property var modelData
                    readonly property string order: modelData[0]
                    readonly property string name: String(modelData[2]).slice(2)
                    readonly property bool on: order.length > 0 && order === list.sorted
                    readonly property var at: list.columns[name] || null
                    objectName: "column-" + name
                    visible: at !== null && modelData[1].length > 0
                    enabled: order.length > 0
                    opacity: 1
                    x: at ? at.x - 8 : 0; width: Math.min(at ? at.width + 16 : 0, words.implicitWidth + 34); height: head.height - 4
                    reach: [0, 4, 0, 4]; radius: 7; give: .97
                    text: modelData[1]
                    tip: !order.length ? "" : !on ? "按" + text + "排" : list.way === "asc" ? "改为降序" : list.way ? "改为升序" : ""
                    Accessible.role: Accessible.ColumnHeader
                    onClicked: list.sortBy(order)
                    Keys.onDownPressed: list.focusLines(true)
                    onOnChanged: if (on) mark.go(title)
                    Component.onCompleted: if (on) mark.go(title)
                    onXChanged: if (on) mark.go(title)
                    background: null
                    contentItem: Item {
                        Label {
                            id: words
                            x: 8; height: parent.height
                            text: title.text; font.pixelSize: list.letter - 1
                            color: title.on ? Theme.accent : title.hot ? Theme.text : Theme.faint
                            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
                        }
                        Icon {
                            x: words.x + words.width + 3; anchors.verticalCenter: parent.verticalCenter
                            width: 13; height: 13; name: "down"; color: Theme.accent
                            rotation: title.on && list.way === "asc" ? 180 : 0
                            Behavior on rotation { enabled: title.on; NumberAnimation { duration: Theme.time(260, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                            opacity: title.on ? 1 : 0; visible: opacity > 0
                            transform: Translate { y: title.on ? 0 : -7; Behavior on y { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
                            Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
                        }
                    }
                }
            }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: "#18ffffff" }
            // Slides to the column that orders the list.
            Rectangle {
                id: mark
                property bool put: false
                function go(title) { if (title.width <= 0) return; x = title.x + 8; width = title.width - 18; if (!put) Qt.callLater(() => { if (mark) mark.put = true }) }
                visible: put && list.sorted.length > 0 && (list.works.columns || []).some(one => one[0] === list.sorted && String(one[2]).slice(2) in list.columns)
                y: head.height - 2; height: 2; radius: 1; color: Theme.accent
                Behavior on x { enabled: mark.put; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.slide } } }
            }
        },

        // ---- The lines
        ScrollArea {
            id: area
            objectName: "list-area"
            x: 0; y: head.height; width: list.width; height: list.height - y
            clip: true
            focus: true
            busy: list.busy
            contentHeight: rows.y + list.many * list.lineHeight + list.bottomRoom + (list.cut ? 100 : 0)
            notch: list.lineHeight * 2.4

            FocusScope {
                id: body
                width: area.width; height: area.contentHeight
                focus: true

                // Where the pointer is; it goes from line to line, and goes on being right while the list scrolls.
                Rectangle {
                    id: glow
                    readonly property bool on: list.hover >= 0 && !list.busy
                    property real to: 0
                    property bool shown: false
                    x: list.edge; width: rows.width; height: list.lineHeight; radius: 10
                    y: to
                    opacity: on ? 1 : 0; visible: opacity > 0
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.fade(Theme.accent, .15) }
                        GradientStop { position: .4; color: "#0fffffff" }
                        GradientStop { position: 1; color: "#05ffffff" }
                    }
                    Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
                    Behavior on y { enabled: glow.shown && !area.moving; NumberAnimation { duration: Theme.time(190, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
                    onVisibleChanged: shown = visible
                }
                Connections {
                    target: list
                    function onHoverChanged() { if (list.hover >= 0) glow.to = rows.y + rows.rectOf(list.hover).y }
                }
                // The work the strip is about.
                Item {
                    id: current
                    property real to: 0
                    property bool shown: false
                    readonly property bool on: list.here.length > 0 && found
                    property bool found: false
                    function place() {
                        const at = rows.indexOf(list.here);
                        found = at >= 0;
                        if (found) to = rows.y + rows.rectOf(at).y;
                        if (found && !shown) Qt.callLater(() => { if (current) current.shown = true });
                    }
                    x: list.edge; y: to; width: rows.width; height: list.lineHeight
                    opacity: on ? 1 : 0; visible: opacity > 0
                    Rectangle { visible: !(list.keyed && rows.activeFocus); x: 0; width: 3; height: parent.height - 22; anchors.verticalCenter: parent.verticalCenter; radius: 1.5; color: Theme.accent }
                    FocusRing { target: null; radius: 10; around: -3; shown: list.keyed && rows.activeFocus }
                    Behavior on y { enabled: current.shown; NumberAnimation { duration: Theme.time(260, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                    Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
                }

                FlowRepeater {
                    id: rows
                    objectName: "list-rows"
                    readonly property rect walkRect: Qt.rect(0, area.contentY - y, width, area.height)     // of it, what is in sight
                    function hostAction(action) {
                        const at = indexOf(list.here), by = {up: -1, down: 1}[action];
                        if (by) { const to = list.beside(at, by); if (to < 0) return false; list.go(to); return true }
                        if (action === "enter" || action === "select") { if (at < 0) return false; list.opened(list.here); return true }
                        if (action === "menu") { if (at < 0) return false; list.askMenu(); return true }
                        return false;
                    }
                    x: list.edge; y: lines.headed ? -14 : 4; width: Math.floor((body.width - list.edge * 2) / 4) * 4; height: implicitHeight
                    transform: Translate { y: list.nudge }
                    columns: 1
                    cellHeight: list.lineHeight
                    view: Qt.rect(0, area.contentY - y, width, area.height)
                    busy: list.busy
                    focus: true
                    activeFocusOnTab: true
                    onLayoutDone: { current.place(); over.look() }
                    Accessible.role: Accessible.List
                    Accessible.name: "作品"
                    delegate: ListLine { wall: list; columns: list.columns; letter: list.letter; nameLetter: list.nameLetter }
                    onActiveFocusChanged: if (!activeFocus) list.keyed = false

                    Keys.onPressed: event => {
                        const key = event.key, at = rows.indexOf(list.here);
                        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
                        if (key === Qt.Key_Down || key === Qt.Key_Up) {
                            const to = list.beside(at, key === Qt.Key_Down ? 1 : -1);
                            if (to < 0) list.leftBy(key); else list.go(to);
                        } else if (key === Qt.Key_PageDown || key === Qt.Key_PageUp) {
                            const many = Math.max(1, Math.floor(area.height / list.lineHeight) - 1) * (key === Qt.Key_PageDown ? 1 : -1);
                            const to = list.beside(Math.max(0, Math.min(rows.count - 1, at + many)) - Math.sign(many), Math.sign(many));
                            if (to >= 0) list.go(to);
                        } else if (key === Qt.Key_Home) list.go(list.beside(-1, 1));
                        else if (key === Qt.Key_End) list.go(list.beside(rows.count, -1));
                        else if ((key === Qt.Key_Return || key === Qt.Key_Enter) && at >= 0) { if (!event.isAutoRepeat) list.opened(list.here) }
                        else if (key === Qt.Key_Menu && at >= 0) list.askMenu();
                        else if (key === Qt.Key_Left || key === Qt.Key_Right) list.leftBy(key);
                        else return;
                        event.accepted = true;
                    }
                }

                // One for all lines: what is under the pointer is worked out from its place.
                MouseArea {
                    id: over
                    property bool still: true
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    hoverEnabled: true
                    cursorShape: list.hover >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    function cellAt(x, y) {
                        const at = Math.floor((y - rows.y) / list.lineHeight);
                        if (at < 0 || at >= rows.count || x < rows.x || x > rows.x + rows.width) return -1;
                        return lines.isHead(at) ? -1 : at;
                    }
                    function look() { list.hover = !Kit.touchInput && containsMouse && !list.busy ? cellAt(mouseX, mouseY) : -1 }
                    onPositionChanged: look()
                    onContainsMouseChanged: look()
                    property bool selectOnly: false
                    onPressed: mouse => {
                        look();
                        const at = cellAt(mouse.x, mouse.y);
                        selectOnly = Kit.touchInput && at >= 0 && rows.keyAt(at) !== list.here;
                        if (mouse.button === Qt.LeftButton) down = at;
                    }
                    onPressAndHold: mouse => {
                        if (!Kit.touchInput || down < 0) { mouse.accepted = false; return }
                        const id = rows.keyAt(down);
                        list.point(id);
                        list.menuAsked(id, mapToItem(list, mouse.x, mouse.y));
                    }
                    onReleased: down = -1
                    onCanceled: down = -1
                    property int down: -1
                    onClicked: mouse => {
                        const at = cellAt(mouse.x, mouse.y), id = at < 0 ? "" : rows.keyAt(at);
                        if (!id) return;
                        list.keyed = false;
                        rows.forceActiveFocus(Qt.MouseFocusReason);
                        list.point(id);
                        if (mouse.button === Qt.RightButton) list.menuAsked(id, mapToItem(list, mouse.x, mouse.y)); else if (!selectOnly) list.opened(id);
                    }
                }
                Notice {
                    id: rest
                    objectName: "list-rest"
                    visible: list.cut
                    x: (body.width - width) / 2; y: rows.y + list.many * list.lineHeight + 18; width: Math.min(360, body.width - 40)
                    text: list.cutWaits ? "正在读取后面的…" : "后面的没有读到"; loading: list.cutWaits; retry: list.cutWaits ? "" : "重试"
                    onAgain: list.again()
                    Keys.onPressed: event => { if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(event.key)) { list.leftBy(event.key); event.accepted = true } }
                }
                Connections { target: area; function onContentYChanged() { over.look() } }
                Timer { id: resting; interval: 280; onTriggered: if (list.hover >= 0 && !list.busy) list.point(rows.keyAt(list.hover)) }
            }
        }
    ]
    onHoverChanged: if (hover >= 0) resting.restart(); else resting.stop()
    onBusyChanged: if (busy) { hover = -1; resting.stop() }
    readonly property alias pressedCell: over.down

    function toLines() { rows.focus = true }
    function focusLines(byKeys) { rows.forceActiveFocus(byKeys ? Qt.TabFocusReason : Qt.OtherFocusReason); keyed = byKeys; if (!here || rows.indexOf(here) < 0) go(beside(-1, 1)); else reveal(here) }
    // The next line that way, past a heading; -1: none.
    function beside(at, by) {
        for (let next = at + by; next >= 0 && next < rows.count; next += by) if (!lines.isHead(next)) return next;
        return -1;
    }
    function go(at) {
        if (at < 0) return;
        keyed = true;
        const box = rows.rectOf(at), first = beside(-1, 1) === at;
        if (first) area.glideTo(0); else area.reveal(box.y + rows.y, box.height, box.height * 1.2, box.height * 1.2);
        point(rows.keyAt(at));
    }
    function askMenu() { const box = list.mapFromItem(rows, rows.rectOf(rows.indexOf(here))); menuAsked(here, Qt.point(box.x + column("name").x + 40, box.y + box.height / 2)) }
    function point(id) { if (!id || id === here) return; here = id; peeked(id) }
    onHereChanged: current.place()

    resources: [
        WallLines { id: lines; onRead: list.many = rowCount() },
        Timer { id: flowing; interval: 430 },
        Connections {
            target: list.data; enabled: list.shows
            function onFed(y, change, focus) {
                if (!list.placed) return list.start();
                const view = list.data.view;
                if (view.seq === list.begun) return;
                list.begun = -1;
                list.take(view.reason === "view" ? FlowRepeater.Quiet : change);
                // The place that came with it is the posters' own; the list keeps or leaves its place by the same rule.
                if (!view.keep) area.jumpTo(view.reason !== "back" ? 0 : Number(view.scroll) > 0 ? Number(view.scroll) : toSee(view.focus));
            }
        }
    ]
}
