import QtQuick
import Tigerest.Native
import "../kit"

// One part of a tab: people, similar works, chapters ... read when it is first looked at.
Item {
    id: block
    property var page
    property string name
    property bool heading: false                   // it has its name above it
    property bool quiet: false                     // nothing at all until there is something
    property bool wanted: false                    // it may be read
    property bool shown: false
    property real start: 0                           // where it stands in what is scrolled
    readonly property var told: page.sections[name] || null
    readonly property var rows: told && told.rows || []
    readonly property string phase: told ? told.state : ""
    readonly property bool some: rows.length > 0 || name === "info" && !!told && (told.media || []).length > 0
    readonly property bool people: name === "people"
    readonly property bool info: name === "info"
    readonly property bool wide: name === "chapters" || rows.length > 0 && rows[0].shape === "wide" || name === "extras" || name === "parts" || name === "upcoming"
    readonly property real head: heading && some ? 44 : 0
    property int at: 0
    property int waits: -1

    readonly property real least: people ? Math.round(Theme.scaled(10, 1.2, 24)) : wide ? Math.round(Theme.scaled(12, 1.7, 30)) : Math.round(Theme.scaled(12, 1.4, 26))
    readonly property real gapY: 28
    readonly property int columns: Math.max(2, Math.round((width + least) / ((people ? Theme.scaled(100, 8.2, 164) : wide ? Theme.scaled(160, 17, 330) : Theme.scaled(110, 10.4, 214)) + least)))
    readonly property real cellWide: Math.floor((width - (columns - 1) * least) / columns)
    readonly property real gapX: (width - columns * cellWide) / (columns - 1)
    readonly property real face: Math.min(cellWide, 168)          // as wide as its place: the first and the last end with the page
    readonly property real cellHigh: people ? Math.round(face) + 58 : Math.round(cellWide / (wide ? 16 / 9 : 2 / 3)) + 10 + Math.round(Theme.size.name * 1.4) + Math.round(Theme.size.small * 1.6)
    readonly property int lines: Math.ceil(rows.length / columns)
    height: !some ? (quiet || phase === "empty" ? 0 : 240) : head + (info ? (details.item ? details.item.height : 240) : lines * (cellHigh + gapY) - gapY)
    visible: some || !quiet

    onWantedChanged: if (wanted) read()
    onNameChanged: if (wanted) read()
    Component.onCompleted: if (wanted) read()
    function read(again) { if (again || !told || told.view !== page.view.viewId) page.load(name, again === true) }
    readonly property string of: page ? page.itemId + " " + page.view.viewId : ""
    onOfChanged: if (wanted) Qt.callLater(read)

    onRowsChanged: grid.show(info ? [] : rows, grid.count ? FlowRepeater.Quiet : FlowRepeater.Enter)

    function go(index) {
        if (index < 0 || index >= rows.length) return false;
        at = index;
        page.scroll.reveal(start + head + Math.floor(index / columns) * (cellHigh + gapY), cellHigh, page.stuckAt + 24, Theme.foot + 40);
        const card = grid.itemAt(index);
        if (card) card.forceActiveFocus(Qt.TabFocusReason); else waits = index;
        return true;
    }
    function flowNext(dx, dy) {
        if (info || !box.activeFocus) return false;
        let to = grid.next(waits >= 0 ? waits : at, dx, dy);
        if (to < 0 && dx) to = at + dx;
        return go(to);
    }
    Keys.onPressed: event => {
        const dx = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0, dy = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
        if ((dx || dy) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) && flowNext(dx, dy)) event.accepted = true;
    }

    Label { opacity: block.head > 0 ? 1 : 0; visible: opacity > 0; height: 26; Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.appear) } } 
        text: block.told ? block.told.title : ""; font.pixelSize: Math.round(Theme.size.tab * .92); weight: Font.Bold; Accessible.role: Accessible.Heading }
    FocusScope {
        id: box
        y: block.head; width: parent.width; height: parent.height - y
        FlowRepeater {
            id: grid
            readonly property Item owner: block
            width: parent.width; height: implicitHeight
            keyRole: "key"
            layout: FlowRepeater.Grid; columns: block.columns; cellWidth: block.cellWide; cellHeight: block.cellHigh; gapX: block.gapX; gapY: block.gapY
            view: block.shown ? Qt.rect(0, block.page.scroll.contentY - block.start - block.head, width, block.page.scroll.height) : Qt.rect(0, -40, 10, 10)
            busy: block.page.busy
            delegate: block.people ? person : work
            onItemShown: (index, item) => { if (index === block.waits) { block.waits = -1; if (block.at === index) item.forceActiveFocus(Qt.TabFocusReason) } }
        }
    }
    Component { id: person; PersonCard { block: grid.owner } }
    Component {
        id: work
        Cover {
            id: cover
            property var modelData
            property int index: -1
            readonly property var row: modelData || ({})
            objectName: block.name + "-" + (row.key || "")
            aspect: block.wide ? 16 / 9 : 2 / 3
            source: row.picture || ""
            title: row.title || ""
            line: block.name === "chapters" ? "" : row.note || ""
            corner: block.name === "chapters" ? row.time || "" : ""
            badge: row.unwatched > 0 ? String(row.unwatched) : ""
            done: row.seen === true
            progress: (row.percent || 0) / 100
            playable: block.name === "chapters" || block.name === "extras" || block.name === "parts"
            focusPolicy: block.at === index || activeFocus ? Qt.StrongFocus : Qt.ClickFocus
            onActiveFocusChanged: if (activeFocus) block.at = index
            chosen: block.page.touchKey === objectName
            touchPreview: chosen
            onClicked: if (block.page.confirmCard(objectName, chosen)) block.page.openCard(row, picture)
            onPlay: block.page.openCard(row, picture)
            onPressAndHold: if (Kit.touchInput) menuWanted(Qt.point(pressX, pressY))
            onMenuWanted: point => { if (row.id) block.page.menuFor(cover, row.id, point) }
            // A part without a picture of its own shows what it is.
            over: Icon { visible: !cover.row.picture; anchors.centerIn: parent; width: 34; height: 34; name: cover.playable ? "play" : "image"; color: "#4dffffff" }
        }
    }
    Loader {
        id: details
        active: block.info && block.some
        y: block.head; width: parent.width
        sourceComponent: InfoPane { told: block.told; page: block.page }
    }
    // Being read, or not read. (What was read comes in while this goes out.)
    Row {
        readonly property bool wanted: block.phase === "loading" && !block.some && !block.quiet && block.page.slowPart
        opacity: wanted ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }
        spacing: block.gapX
        Repeater {
            model: parent.visible ? block.info ? 3 : block.columns : 0
            Item {
                required property int index
                width: block.info ? 220 : block.cellWide; height: 200
                Skeleton { order: parent.index; anchors.horizontalCenter: parent.horizontalCenter; width: block.people ? block.face : parent.width; height: block.people ? width : block.info ? 120 : Math.min(200, parent.width / (block.wide ? 16 / 9 : 2 / 3)); radius: block.people ? width / 2 : Theme.radius.cover }
                Skeleton { visible: block.people; order: parent.index; anchors.horizontalCenter: parent.horizontalCenter; y: block.face + 14; width: parent.width * .6; height: 12; radius: 6 }
            }
        }
    }
    Notice {
        objectName: block.name + "-notice"
        visible: block.phase === "failed" && !block.quiet
        width: parent.width; height: 240
        text: (block.told && block.told.title || "这一部分") + "没有读到"; retry: "重新读取"
        onAgain: block.read(true)
        readonly property bool over: live && (block.some || block.phase === "empty")       // see EpisodePane.qml
        onOverChanged: if (over) Qt.callLater(() => { if (over && !(ringed && !block.info && block.go(0))) block.page.toTab(ringed) })
    }
}
