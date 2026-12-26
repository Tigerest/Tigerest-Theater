import QtQuick
import Tigerest.Native
import "../kit"

// The banners of the libraries. The one the row below shows has the gold frame; under the pointer or the
// keyboard a banner shows its works there. With the mouse they can be pulled into another order.
FocusScope {
    id: folders
    property var items: []                         // the visible ones of home.folders
    property var banners: ({})                     // own pictures, by id
    property string marked                         // the library of the row below
    property bool lit: true                        // the big picture follows that row
    property bool busy: false
    property bool phone: Theme.narrow
    property bool movable: items.length > 1 && !phone
    readonly property alias list: list
    readonly property bool pulling: pulled !== null
    readonly property string leaving: under
    signal previewed(string id)                    // hover, keys, a first tap
    signal entered(string id, bool previewOnly)
    signal edited(string id)
    signal moved(string id, string to)

    readonly property real gapX: phone ? 10 : Theme.gap
    readonly property int columns: {
        const n = Math.max(1, items.length), least = phone ? Math.min(150, (width - gapX) / 2) : 220;
        const most = phone ? Math.max(2, Math.floor((width + gapX) / (170 + gapX))) : Math.max(1, Math.floor((width + gapX) / (least + gapX)));
        return Math.ceil(n / Math.ceil(n / Math.min(most, n)));
    }
    readonly property real tall: phone ? Math.round(Math.max(63, Math.min(Theme.width * .17, 98))) : Math.round(Theme.scaled(88, 7.6, 152))
    readonly property int rows: Math.ceil(items.length / columns)
    function shape() { return Math.round(list.cellWidthNow / tall * 1000) / 1000 }      // of a banner, for the preview of a new one
    implicitHeight: rows > 0 ? rows * tall + (rows - 1) * gapX : 0

    // ---- What is shown -----------------------------------------------------------------
    property var local: null                       // the order while one is pulled
    property bool seen: false
    onItemsChanged: { if (!pulling) { local = null; lay(seen ? FlowRepeater.Reorder : FlowRepeater.Enter) } seen = seen || items.length > 0 }
    function lay(change) { list.show(local || items, change) }

    // ---- The pointer rests on one ------------------------------------------------------
    property string under
    property string asked
    function look(id, on, keys) {
        if (!on) { if (under === id) { under = ""; rest.stop() } return }
        if (pulling) return;
        under = id;
        if (keys) { rest.stop(); previewed(id); return }
        rest.restart();
    }
    Timer { id: rest; interval: 120; onTriggered: if (!Kit.touchInput && folders.under && !folders.pulling && !folders.passing) folders.previewed(folders.under) }
    property bool passing: false                   // the page moves under the pointer
    onPassingChanged: if (!passing && under) rest.restart()
    function pressed(id, previewOnly) { rest.stop(); entered(id, previewOnly) }
    function edit(id) { rest.stop(); edited(id) }
    function actions(anchor, folder) {
        rest.stop();
        const id = folder.id;
        Ui.menu(anchor, [
            {id: "folder-open", text: folder.kind === "favorites" ? "打开收藏" : "进入媒体库", icon: "library"},
            {id: "folder-banner", text: "更换封面", icon: "image"}
        ], action => {
            if (!items.some(item => item.id === id)) return;
            if (action === "folder-banner") edit(id);
            else if (action === "folder-open") entered(id, false);
        }, {title: folder.name || ""});
    }

    // ---- Another order -----------------------------------------------------------------
    property Item pulled: null
    property string pulledId
    property string to
    function pulls(id, item) { rest.stop(); Ui.hideTip(); pulled = item; pulledId = id; to = ""; item.held_ = true; local = items.slice() }
    function pulledOver(at) {
        const w = list.cellWidthNow + gapX, h = tall + gapX;
        const column = Math.max(0, Math.min(columns - 1, Math.round(at.x / w))), row = Math.max(0, Math.min(rows - 1, Math.round(at.y / h)));
        const index = Math.min(items.length - 1, row * columns + column), now = local.findIndex(one => one.id === pulledId);
        if (index === now || now < 0) return;
        // It takes the place of the one that stood there when the pull began.
        to = items[index].id;
        const next = local.slice(), [one] = next.splice(now, 1);
        next.splice(index, 0, one);
        local = next;
        lay(FlowRepeater.Reorder);
    }
    function dropped() {
        const id = pulledId, changed = local && local.some((one, index) => !items[index] || one.id !== items[index].id), target = to;
        pulled = null; pulledId = "";
        if (changed && target) moved(id, target); else { local = null; lay(FlowRepeater.Reorder) }      // the libraries may be others by now
    }
    // Esc, and an order that could not be kept.
    function restore() { if (pulled) pulled.letGo(); pulled = null; pulledId = ""; if (local) { local = null; lay(FlowRepeater.Reorder) } }

    FlowRepeater {
        id: list
        width: parent.width; height: folders.implicitHeight
        layout: FlowRepeater.Grid; columns: folders.columns
        cellHeight: folders.tall; gapX: folders.gapX; gapY: folders.gapX
        busy: Ui.busy
        delegate: Folder { host: folders }
        onLayoutDone: folders.glide(false)
        onItemShown: folders.glide(false)
        GlideRing {
            id: ring
            parent: list
            radius: (folders.phone ? 11 : 14)
            pictureHeight: folders.tall
            out: 4; z: 8
            shown: folders.marked.length > 0 && !folders.pulling && (folders.lit || ring.keyboard) && folders.items.some(one => one.id === folders.marked)
            property bool keyboard: false
        }
    }
    onMarkedChanged: glide(true)
    function glide(moves) {
        const at = list.indexOf(marked), item = list.itemAt(at), where = list.rectOf(at);
        if (moves) ring.glide(item, where); else ring.follow(item, where);
    }

    // ---- The keyboard ------------------------------------------------------------------
    Keys.onPressed: event => {
        if (event.modifiers & ~Qt.KeypadModifier || event.key !== Qt.Key_Home && event.key !== Qt.Key_End) return;
        focusFolder(event.key === Qt.Key_Home ? 0 : items.length - 1);
        event.accepted = true;
    }
    property int line: 0
    function reached(index) { line = index }
    function focusFolder(index) {
        const item = list.itemAt(index);
        if (!item) return false;
        line = index;
        item.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    function step(dx, dy) { const to = list.next(line, dx, dy); return to >= 0 && to !== line && focusFolder(to) }
    // From above or below: the one nearest to where the keyboard comes from.
    function take(x, last) {
        if (!items.length) return false;
        const marks = list.indexOf(marked);
        if (x === undefined) return focusFolder(Math.max(0, marks));
        const column = Math.max(0, Math.min(columns - 1, Math.floor(x / (list.cellWidthNow + gapX))));
        return focusFolder(Math.min(items.length - 1, (last ? rows - 1 : 0) * columns + column));
    }
}
