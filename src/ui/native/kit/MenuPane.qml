import QtQuick
import Tigerest.Native

// A menu of the native pages, made by Ui.menu(). It grows out of the button it belongs to and is used
// with the mouse or with the arrow keys, letters, Enter and Escape.
FocusScope {
    id: menu
    property Item anchorItem: null
    property var items: []
    property var chosen: null
    property var closed: null
    property var point: null                       // in the anchor: where the right button was pressed
    property bool alignRight: false
    property real width_: 0
    property string title
    property int at: -1
    property bool byKeys: false
    property bool open: false
    readonly property real line: Kit.mobile ? 44 : 40          // the height of an entry
    signal gone()

    anchors.fill: parent
    focus: true
    z: 100
    Accessible.role: Accessible.PopupMenu

    readonly property real wide: Math.min(Math.max(0, width - 24), Math.max(width_ || 0, Math.min(360, Math.max(190, list.widest + 26))))
    readonly property real tall: Math.max(0, Math.min(list.contentHeight + 12 + (title.length ? 34 : 0), height - 24))
    property rect from: Qt.rect(0, 0, 0, 0)
    readonly property real leftAt: point ? from.x + point.x : alignRight ? from.x + from.width - wide : from.x
    readonly property real below: point ? from.y + point.y : from.y + from.height + 8
    readonly property bool upwards: grown > 0 ? up : below + tall > height - 12 && (point ? from.y + point.y : from.y) - tall > 12
    readonly property real paneX: Math.round(Math.max(12, Math.min(leftAt, width - wide - 12)))
    readonly property real paneY: Math.round(upwards ? (point ? from.y + point.y : from.y - 8) - tall : Math.max(12, Math.min(below, height - tall - 12)))

    property Item before: null
    Component.onCompleted: {
        before = Window.activeFocusItem;
        byKeys = before !== null && before.visualFocus === true;
        place();
        forceActiveFocus(Qt.PopupFocusReason);
        if (byKeys) step(1, -1);
        open = true;
    }
    function place() { if (anchorItem) from = menu.mapFromItem(anchorItem, 0, 0, anchorItem.width * anchorItem.scale, anchorItem.height * anchorItem.scale) }
    // A window of another size: the keys go back to where they were, unless somebody else has them by now.
    onWidthChanged: if (open) close(activeFocus)
    onHeightChanged: if (open) close(activeFocus)

    // More of it, which took longer: what is there already stays as it is, with the mark on it, and the pane on its side
    // of the button. It gives way only as far as it has to.
    property bool up: false
    property real lift: 0
    property real lastY: 0
    onPaneYChanged: { if (grown > 0) { lift += lastY - paneY; lifting.restart() } lastY = paneY }
    NumberAnimation { id: lifting; target: menu; property: "lift"; to: 0; duration: Theme.time(260, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    property int there: 0
    property double grown: 0
    property real stood: 0
    function put(list) {
        const id = at >= 0 && items[at] ? items[at].id : "", all = items;
        let same = 0;
        while (same < all.length && same < list.length && all[same].id === list[same].id) ++same;
        there = same; stood = paneY; up = upwards; grown = Date.now();
        items = list;
        at = id ? list.findIndex(one => one.id === id) : -1;
        if (at < 0 && byKeys) step(1, same - 1);
    }

    function usable(index) { const one = items[index]; return one !== undefined && !one.disabled && !one.head }
    function step(by, from) {
        for (let turn = 0, next = from !== undefined ? from : at < 0 && by < 0 ? 0 : at; turn < items.length; ++turn) {     // Up in a menu without a mark: the last entry
            next = (next + by + items.length) % items.length;
            if (usable(next)) { at = next; byKeys = true; list.positionViewAtIndex(next, ListView.Contain); return }
        }
    }
    function choose(index) {
        if (!open || !usable(index)) return;
        const one = items[index], then = chosen;
        close(true);
        if (then) then(one.id, one);
    }
    function close(giveBack) {
        if (!open) return;
        open = false;
        if (giveBack && before) before.forceActiveFocus(byKeys ? Qt.TabFocusReason : Qt.PopupFocusReason);
        enabled = false;
        if (closed) closed();
        gone();
        destroy(Theme.time(200) + 60);
    }
    Keys.onPressed: event => {
        event.accepted = true;
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) step(1);
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) step(-1);
        else if (event.key === Qt.Key_Home) step(1, -1);
        else if (event.key === Qt.Key_End) step(-1, 0);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) choose(at);
        else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Left || event.key === Qt.Key_Back || event.key === Qt.Key_Backspace || event.key === Qt.Key_Menu) close(true);
        else if (event.text.length === 1) {
            const letter = event.text.toLowerCase();
            for (let turn = 1; turn <= items.length; ++turn) { const next = (at + turn) % items.length; if (usable(next) && String(items[next].text).toLowerCase().startsWith(letter)) { at = next; byKeys = true; list.positionViewAtIndex(next, ListView.Contain); break } }
        }
    }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: menu.close(true); onWheel: wheel => { wheel.accepted = true } }
    Item {
        id: pane
        x: menu.paneX; y: menu.paneY; width: menu.wide; height: menu.tall
        transformOrigin: menu.point ? (menu.upwards ? Item.BottomLeft : Item.TopLeft) : menu.alignRight ? (menu.upwards ? Item.BottomRight : Item.TopRight) : menu.upwards ? Item.BottomLeft : Item.TopLeft
        opacity: 0; scale: .9
        transform: Translate { y: menu.lift }
        states: State { when: menu.open; PropertyChanges { pane { opacity: 1; scale: 1 } } }
        transitions: [
            Transition { to: ""; ParallelAnimation { NumberAnimation { property: "opacity"; duration: Theme.time(140); easing { type: Easing.BezierSpline; bezierCurve: Theme.leave } } NumberAnimation { property: "scale"; duration: Theme.time(160, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.leave } } } },
            Transition { ParallelAnimation { NumberAnimation { property: "opacity"; duration: Theme.time(130) } NumberAnimation { property: "scale"; duration: Theme.time(300, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
        ]
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true }
        Picture { anchors.fill: parent; radius: Theme.radius.menu; color: Theme.menu; line: "#20ffffff"; shadow: "#8c000000"; shadowBlur: 56; shadowAt: Qt.point(0, 18) }
        Label { visible: menu.title.length > 0; x: 18; y: 10; width: parent.width - 36; height: 26; text: menu.title; color: Theme.muted; font.pixelSize: 12 }
        Swipe {
            anchors.fill: list
            takes: by => list.long_
            onStroked: by => { list.cancelFlick(); list.put(list.contentY + by) }
            onNotched: by => { list.cancelFlick(); list.put(list.contentY + by * 80) }
        }
        ListView {
            id: list
            readonly property bool long_: contentHeight > height + 1
            function put(y) { contentY = Math.max(0, Math.min(contentHeight - height, y)) }
            property real widest: 0
            anchors { fill: parent; margins: 6; topMargin: menu.title.length ? 40 : 6 }
            model: menu.items
            clip: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 4000
            interactive: long_ && Kit.pulls
            WheelHandler { enabled: list.long_ && !Kit.mac; onWheel: event => list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY - event.angleDelta.y / 120 * 80)) }
            delegate: Item {
                id: entry
                required property var modelData
                required property int index
                objectName: "menu-" + modelData.id
                readonly property bool head: modelData.head === true
                readonly property bool parted: modelData.divider === true && index < menu.items.length - 1
                readonly property bool here: menu.at === index && !head
                readonly property color front: modelData.danger ? "#ff8f9a" : Theme.text
                width: ListView.view.width
                height: (head ? 28 : menu.line) + (parted ? 9 : 0)
                opacity: modelData.disabled ? .42 : 1
                Accessible.role: head ? Accessible.StaticText : Accessible.MenuItem
                Accessible.name: modelData.text || ""
                Accessible.focused: here
                Component.onCompleted: list.widest = Math.max(list.widest, words.implicitWidth + (modelData.icon || marks ? 32 : 0) + (more.visible ? more.implicitWidth + 22 : 0) + 24)
                readonly property bool marks: menu.items.some(one => one.checked !== undefined || !!one.icon)
                Rectangle { width: parent.width; height: entry.head ? 28 : menu.line; radius: 9; color: entry.here ? "#17ffffff" : "#00ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(110) } } }
                Item {
                    id: inner
                    // The entries follow the pane one after another.
                    width: parent.width; height: entry.head ? 28 : menu.line
                    property real late: entry.index < menu.there ? 0 : 1
                    transform: Translate { y: (menu && menu.upwards ? 10 : -10) * inner.late }
                    opacity: 1 - late
                    SequentialAnimation on late {
                        running: entry.index >= menu.there
                        PauseAnimation { duration: Theme.time(22 * Math.max(0, Math.min(entry.index - menu.there, 9)), "play") }
                        NumberAnimation { to: 0; duration: Theme.time(260, "play"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
                    }
                    Icon { visible: !!entry.modelData.icon || entry.modelData.checked === true; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; name: entry.modelData.checked === true ? "check" : visible ? entry.modelData.icon : ""; color: entry.modelData.checked ? Theme.accent : entry.modelData.danger ? entry.front : Theme.muted }
                    Label { id: words; x: entry.modelData.icon || entry.marks ? 44 : 12; width: parent.width - x - (more.visible ? more.implicitWidth + 24 : 12); height: parent.height; text: entry.modelData.text || ""; color: entry.head ? Theme.muted : entry.modelData.checked ? Theme.accentHi : entry.front; font.pixelSize: entry.head ? 12 : 14 }
                    Label { id: more; visible: !!entry.modelData.note; anchors.right: parent.right; anchors.rightMargin: 12; height: parent.height; width: Math.min(implicitWidth, parent.width * .42); text: entry.modelData.note || ""; color: Theme.faint; font.pixelSize: 12 }
                }
                Rectangle { visible: entry.parted; y: menu.line + 4; x: 8; width: parent.width - 16; height: 1; color: "#18ffffff" }
                HoverHandler { enabled: !entry.head; onHoveredChanged: if (hovered) { menu.at = entry.index; menu.byKeys = false } else if (menu.at === entry.index && !menu.byKeys) menu.at = -1 }
                TapHandler { onTapped: if (entry.index < menu.there && menu.paneY === menu.stood || Date.now() - menu.grown > 250) menu.choose(entry.index) }     // not what came under the pointer just now
            }
        }
    }
}
