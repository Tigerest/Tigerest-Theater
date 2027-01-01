import QtQuick
import Tigerest.Native
import "../kit"

// Everything above the cards: the way back, the library's name and size, the search, order and view,
// the client's own tools; below them the presets, and the line that says what is chosen and how much is left.
FocusScope {
    id: roof
    property var page
    property real side: 0                          // where the wall begins: beside the rail
    readonly property alias search: search
    readonly property alias tools: tools
    readonly property bool narrow: Theme.narrow || page.phoneLandscape
    readonly property bool stacked: narrow && !page.phoneLandscape
    // Leave room for the title and search when the iPad music controls
    // appear. The sort, view and schedule controls can share the preset row.
    readonly property bool compact: Theme.width < 1080 || (Kit.mobile && width - tools.width < 1030)
    readonly property bool plan: page.planned                    // the schedule: only the bar
    readonly property var controls: page.controls
    readonly property real inner: page.cardEdge    // where the cards begin: what stands above them does too
    readonly property real edge: narrow ? inner : 26
    readonly property real barHeight: narrow ? 56 : 74
    readonly property real presetsY: barHeight + (stacked ? 50 : 4)
    readonly property real chipsY: presetsY + 46
    readonly property real full: plan ? barHeight : chipsY + 28
    height: full
    // So far below its last line a touch still counts, but not when all of it is out of sight: there are works then.
    readonly property real under: page.tucked < full ? 10 : 0

    function part(delay, ms) { return page.part(page.intro, delay, ms) }
    function deal(delay, ms) { return page.part(page.dealing, delay, ms) }
    Keys.onPressed: event => page.keyed(event)

    // ---- The bar ---------------------------------------------------------------------------
    Item {
        id: bar
        width: parent.width; height: roof.barHeight
        Press {
            id: back
            objectName: "wall-back"
            x: roof.edge; width: 36; height: 36; reach: [4, 4, 4, 4]; anchors.verticalCenter: parent.verticalCenter
            focusPolicy: Qt.TabFocus
            tip: roof.plan && !roof.page.direct ? "回海报墙" : "返回"
            eases: false; opacity: roof.part(0, 420); transform: Translate { x: Theme.full ? -30 * (1 - roof.part(0, 420)) : 0 }
            background: Rectangle { radius: 18; color: back.hot ? "#33ffffff" : "#14ffffff"; border { width: 1; color: "#1fffffff" } Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
            contentItem: Item { Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: back.hot && Theme.full ? -2 : 0; width: 18; height: 18; name: "back"; Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: Theme.time(Theme.quick, "move") } } } }
            onClicked: roof.page.goBack()
        }
        Item {
            id: brand
            x: back.x + back.width + (Kit.mobile && bar.width < 360 ? 8 : 16); height: parent.height
            width: named.width + (count.visible ? count.width + 14 : 0) + (again.visible && !roof.stacked ? again.width + 10 : 0)
            opacity: roof.part(60, 480); transform: Translate { x: Theme.full ? -30 * (1 - roof.part(60, 480)) : 0 }
            // This bar has no 媒体库: the name of the library opens the list of them.
            Press {
                id: named
                objectName: "wall-name"
                readonly property bool more: !roof.plan && Ui.libraries.length > 1
                readonly property alias truncated: title.truncated
                readonly property real available: {
                    const room = tools.x - brand.x - 8;
                    if (roof.stacked || (roof.narrow && roof.plan)) return Math.max(0, room);
                    const cap = (roof.compact ? 150 : 300) + (more ? 22 : 0);
                    if (!Kit.mobile || roof.plan) return cap;
                    const extra = count.visible ? count.width + 14 : again.visible ? again.width + 10 : 0;
                    return Math.max(0, Math.min(cap, search.room - brand.x - extra - 166));
                }
                enabled: more; opacity: 1; give: .98; radius: 8; focusPolicy: Qt.TabFocus
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(title.implicitWidth + (more ? 22 : 0), available); height: 38; reach: [4, 3, 4, 3]
                baselineOffset: title.y + title.baselineOffset
                text: roof.plan ? roof.page.planTitle : roof.page.name
                tip: (truncated ? text : "") + (truncated && more ? " · " : "") + (more ? "换一个媒体库" : "")
                contentItem: Item {
                    Label {
                        id: title
                        width: Math.min(implicitWidth, parent.width - (named.more ? 22 : 0)); anchors.verticalCenter: parent.verticalCenter
                        text: named.text; font.pixelSize: roof.narrow ? roof.plan ? 17 : 19 : 22; weight: Font.Bold
                    }
                    Icon { visible: named.more; x: title.width + 6; width: 16; height: 16; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 1; name: "down"; color: named.hot ? Theme.accent : Theme.muted; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                }
                onClicked: Ui.chooseLibrary(named, roof.page.view.libraryId || roof.page.library)
            }
            Label {
                id: count
                visible: text.length > 0 && Theme.width > 900
                x: named.width + 14; anchors.baseline: named.baseline
                text: roof.plan ? roof.page.planQuarter : roof.page.failure ? "" : roof.page.count
                font.pixelSize: 12; color: Theme.muted
            }
            // On a narrow page the tools leave no room for it beside the name: it is the first of the line of chips there.
            Pill {
                id: again
                objectName: "wall-retry"
                parent: roof.stacked ? chipsArea.contentItem : brand
                visible: !roof.plan && roof.page.failure.length > 0
                x: roof.stacked ? 0 : named.width + 14; y: roof.stacked ? chips.y : (brand.height - height) / 2; height: 28; reach: roof.stacked ? [4, 4, 4, roof.under] : [4, 8, 4, 8]
                text: "没有读完，重试"; glyph: "refresh"; letter: 12; side: 10; focusPolicy: Qt.TabFocus; tip: roof.page.failure
                onClicked: if (visible) roof.page.call("retry", {})
                readonly property bool over: activeFocus && !roof.plan && !roof.page.failure.length      // read after all: the keys go to the works
                onOverChanged: if (over) Qt.callLater(() => { if (over) roof.page.toWall() })
            }
        }
        Field {
            id: search
            objectName: "wall-search"
            readonly property real room: ordering.visible && !ordering.below ? ordering.x : tools.x
            visible: !roof.plan && roof.page.shown
            x: roof.stacked ? roof.edge : Math.max(brand.x + brand.width + 22, roof.side ? roof.side + 24 : 0)
            y: roof.stacked ? roof.barHeight + 2 : (parent.height - height) / 2
            width: roof.stacked ? room - roof.edge - 8 : Math.max(120, Math.min(520, room - x - 24)); height: 40
            hint: roof.page.works.hint || "片名、拼音"; key: roof.narrow ? "" : "/"
            opacity: roof.part(100, 440); transform: Translate { y: Theme.full ? -12 * (1 - roof.part(100, 440)) : 0 }
            onEdited: text => roof.page.typed(text)
            onAccepted: roof.page.toWall()
            // Down and Enter go to what was found, Escape empties the field first and leaves it then.
            Keys.onEscapePressed: roof.page.toWall()
        }
        Row {
            id: ordering
            objectName: "wall-ordering"
            readonly property bool below: roof.compact && !roof.stacked
            parent: below ? presetsLine : bar
            visible: !roof.plan && roof.page.shown
            x: (roof.compact ? parent.width - roof.edge : tools.x - 14) - width
            y: roof.stacked ? roof.barHeight + 3 : Math.round((parent.height - height) / 2)
            spacing: 8
            opacity: roof.part(150, 420); transform: Translate { x: Theme.full ? 16 * (1 - roof.part(150, 420)) : 0 }
            Pill {
                id: sort
                objectName: "wall-sort"
                height: 38; reach: [4, 3, 4, 3]; radius: Theme.radius.item; letter: 13; side: roof.narrow ? 11 : 12; spacing: 7
                glyph: ordering.below && !roof.narrow ? "" : roof.page.direction === "asc" ? "sort-up" : "sort"; more: !roof.narrow
                readonly property string order: { const one = (roof.controls.sorts || []).find(one => one[0] === roof.controls.sort); return one ? one[1] : "排序" }
                text: roof.narrow ? "" : order
                tip: (roof.narrow ? "排序：" + order : "排序") + (roof.page.direction ? " · " + roof.page.directions[roof.page.direction] : "")
                onClicked: roof.page.chooseOrder(sort)
            }
            Segment {
                id: look
                objectName: "wall-look"
                items: [{id: "poster", glyph: "grid", tip: "海报"}, {id: "list", glyph: "list", tip: "列表"}]
                current: roof.controls.view || "poster"
                onChosen: id => { if (id !== current) roof.page.call("view", {value: id}) }
            }
            Press {
                id: schedule
                objectName: "wall-schedule"
                visible: !!roof.page.works.scheduleName
                height: 38; reach: [4, 3, 4, 3]; radius: Theme.radius.item; implicitWidth: roof.compact ? 40 : words.implicitWidth + 50
                text: roof.page.works.scheduleName || ""; tip: roof.compact ? text : "这一周哪天更新什么"
                background: Rectangle {
                    radius: schedule.radius; color: Theme.fade(Theme.accent, schedule.hot ? .3 : .15)
                    border { width: 1; color: Theme.fade(Theme.accent, schedule.hot ? .9 : .5) }
                    Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
                }
                contentItem: Item {
                    Icon { x: roof.compact ? 11 : 13; width: 17; height: 17; anchors.verticalCenter: parent.verticalCenter; name: "calendar"; color: Theme.accentHi }
                    Label { id: words; visible: !roof.compact; x: 37; height: parent.height; text: schedule.text; font.pixelSize: 13; weight: Font.DemiBold; color: Theme.accentHi }
                }
                onClicked: roof.page.call("schedule", {on: true})
            }
        }
        BarTools {
            id: tools
            objectName: "wall-tools"
            anchors { right: parent.right; rightMargin: roof.narrow ? 8 : roof.edge; verticalCenter: parent.verticalCenter }
            search: false; tight: true; spacing: roof.narrow ? 0 : 2
            opacity: roof.part(230, 420); transform: Translate { x: Theme.full ? 16 * (1 - roof.part(230, 420)) : 0 }
        }
    }

    // ---- Presets ---------------------------------------------------------------------------
    property var keys: []                          // of the presets; made again only when there are others
    readonly property var presets: { const all = {}; for (const one of controls.presets || []) all[one[0]] = one; return all }
    onPresetsChanged: { const now = (controls.presets || []).map(one => one[0]); if (now.join() !== keys.join()) keys = now }
    component Line: Flickable {
        id: line
        clip: contentWidth > width
        interactive: contentWidth > width && !Kit.mac && Kit.pulls
        function put(x) { contentX = Math.max(0, Math.min(x, contentWidth - width)) }
        Swipe {
            z: -1; x: line.contentX; width: line.width; height: line.height
            sideways: true; eitherNotch: true; takes: by => line.contentWidth > line.width + 1
            onStroked: by => line.put(line.contentX + by)
            onNotched: by => line.put(line.contentX + by * 96)
        }
        flickableDirection: Flickable.HorizontalFlick; boundsBehavior: Flickable.StopAtBounds
        contentHeight: height
        Component.onCompleted: if ("acceptedButtons" in line) line.acceptedButtons = Qt.NoButton
        WheelHandler {
            enabled: line.contentWidth > line.width + 1 && !Kit.mac; acceptedModifiers: Qt.KeyboardModifierMask
            onWheel: event => { const by = event.phase !== Qt.NoScrollPhase ? event.pixelDelta.x || event.pixelDelta.y : (event.angleDelta.x || event.angleDelta.y) * .8; line.contentX = Math.max(0, Math.min(line.contentX - by, line.contentWidth - line.width)) }
        }
        readonly property Item focused: Window.activeFocusItem
        onFocusedChanged: if (focused && focused.visualFocus) for (let one = focused; one; one = one.parent) if (one === contentItem) { const at = focused.mapToItem(contentItem, 0, 0).x; contentX = Math.max(0, Math.min(at - 30, Math.max(at + focused.width + 30 - width, contentX), contentWidth - width)) }
    }
    Item {
        id: presetsLine
        visible: !roof.plan && roof.page.shown
        x: roof.side; y: roof.presetsY; width: parent.width - x; height: 40
        Line {
            id: presetsArea
            readonly property real over: Kit.mobile ? 2 : 0        // as high as a finger's touch: what is outside of a line that scrolls gets none
            x: roof.inner - 6; y: -over; width: (ordering.below ? ordering.x - 10 : parent.width - roof.edge) - x; height: parent.height + 2 * over
            contentWidth: row.width + 12
            WallMark { id: mark; x: 6; y: row.y; target: { const at = roof.keys.findIndex(key => roof.presets[key] && roof.presets[key][2]); return at >= 0 && at < cells.count ? cells.itemAt(at) : null } }
            Row {
                id: row
                x: 6; y: 2 + presetsArea.over; spacing: 8
                Repeater {
                    id: cells
                    model: roof.keys
                    Press {
                        id: preset
                        required property string modelData
                        required property int index
                        readonly property var says: roof.presets[modelData] || ["", null, false, ""]
                        readonly property bool lit: says[2] === true
                        readonly property bool dice: modelData === "random"
                        readonly property color front: lit ? Theme.ink : hot ? Theme.text : Theme.link
                        readonly property real come: roof.deal(130 + 36 * index, 420)
                        objectName: "preset-" + modelData
                        height: 36; reach: [4, 4, 4, 4]; implicitWidth: line2.implicitWidth + 30
                        text: says[3]
                        Accessible.role: Accessible.RadioButton; Accessible.checked: lit
                        // One that is cut off at the end of the line grows dim there.
                        readonly property real cut: Math.max(0, x + width + 6 - presetsArea.contentX - presetsArea.width, presetsArea.contentX - x - 6) / width
                        eases: false; opacity: come * Math.max(0, 1 - cut * 1.3); transform: Translate { x: Theme.full ? 24 * (1 - preset.come) : 0 }
                        background: Rectangle { radius: 18; color: preset.lit ? (preset.hot ? "#26ffffff" : "#00ffffff") : preset.hot ? "#2effffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(220) } } }
                        contentItem: Item {
                            Row {
                                id: line2
                                anchors.centerIn: parent; spacing: 8
                                Icon {
                                    visible: preset.dice; name: "dice"; width: 17; height: 17; color: preset.front; anchors.verticalCenter: parent.verticalCenter
                                    rotation: roof.page.spinning ? roof.page.spun * 720 : preset.hot && Theme.full ? 24 : 0
                                    Behavior on rotation { enabled: !roof.page.spinning; NumberAnimation { duration: Theme.time(Theme.hover, "move"); easing.type: Easing.OutBack } }
                                }
                                Label { text: preset.text; color: preset.front; font.pixelSize: 13; weight: preset.lit ? Font.DemiBold : Font.Medium; anchors.verticalCenter: parent.verticalCenter; Behavior on color { ColorAnimation { duration: Theme.time(220) } } }
                                Rectangle {
                                    visible: preset.says[1] !== null
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(20, many.implicitWidth + 12); height: 18; radius: 9
                                    color: preset.lit ? "#2e000000" : "#1affffff"
                                    WallRolling { id: many; anchors.centerIn: parent; text: preset.says[1] === null ? "" : String(preset.says[1]); size: 11; weight: Font.DemiBold; color: preset.lit ? Theme.ink : Theme.muted }
                                }
                            }
                        }
                        onClicked: if (dice) roof.page.call("random", {}); else roof.page.call("preset", {key: modelData})
                    }
                }
            }
        }
    }

    // ---- What is chosen --------------------------------------------------------------------
    Item {
        id: chipsLine
        visible: !roof.plan && roof.page.shown
        x: roof.side; y: roof.chipsY; width: parent.width - x; height: 28
        opacity: roof.deal(220, 380); transform: Translate { y: Theme.full ? 8 * (1 - roof.deal(220, 380)) : 0 }
        Pill {
            id: filters
            objectName: "wall-filters"
            visible: roof.narrow
            x: roof.inner; height: 30; reach: [12, 4, 6, Math.min(8, roof.under)]; letter: 13; side: 12; glyph: "tune"; spacing: 6
            text: roof.controls.active ? "筛选 · " + roof.controls.active : "筛选"
            onClicked: roof.page.edit("", filters)
        }
        WallRolling {
            id: total
            objectName: "wall-total"
            x: (filters.visible ? filters.x + filters.width + 12 : roof.inner); height: parent.height
            anchors.verticalCenter: parent.verticalCenter
            text: roof.controls.total || ""; color: Theme.muted; size: 13
        }
        Line {
            id: chipsArea
            x: total.x + total.implicitWidth + 14; y: -chips.y; width: parent.width - x - roof.edge; height: parent.height + (Kit.mobile ? 14 : 0)
            contentWidth: chips.x + chips.implicitWidth + 4
            FlowRepeater {
                id: chips
                objectName: "wall-chips"
                x: roof.stacked && again.visible ? again.width + 10 : 0; y: Kit.mobile ? 4 : 0; width: 100000; height: 28
                layout: FlowRepeater.Wrap; gapX: 8; busy: roof.page.busy
                delegate: Press {
                    id: chip
                    property var modelData: ({})
                    property int index: 0
                    readonly property bool taken: modelData.kind === "facet" || modelData.kind === "group" || modelData.kind === "text"
                    readonly property bool closes: modelData.kind === "facet" || modelData.kind === "text"
                    readonly property color front: taken ? Theme.accentHi : hot ? Theme.text : Theme.link
                    objectName: "chip-" + modelData.id
                    height: 28; reach: [4, 4, 4, roof.under]; implicitWidth: inside.implicitWidth + (closes ? 20 : 26); text: modelData.text || ""
                    tip: modelData.kind === "group" ? "打开这一组" : modelData.kind === "suggest" ? "用它来筛选" : closes ? "去掉“" + text + "”" : ""
                    background: Rectangle {
                        radius: 14
                        color: chip.taken ? Theme.fade(Theme.accent, chip.hot ? .3 : .17) : chip.hot ? "#26ffffff" : chip.modelData.kind === "clear" ? "#00ffffff" : "#0dffffff"
                        border { width: 1; color: chip.taken ? Theme.fade(Theme.accent, chip.hot ? .8 : .42) : chip.modelData.kind === "clear" ? "#00ffffff" : "#33ffffff" }
                        Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
                    }
                    contentItem: Item {
                        Row {
                            id: inside
                            x: Math.round(chip.closes ? 12 : (parent.width - width) / 2); height: parent.height; spacing: 5
                            Icon { visible: chip.modelData.kind === "suggest"; name: "plus"; width: 13; height: 13; color: chip.front; anchors.verticalCenter: parent.verticalCenter }
                            Label { height: parent.height; text: chip.text; color: chip.front; font.pixelSize: 13; weight: chip.taken ? Font.Medium : Font.Normal }
                            Icon { visible: chip.closes; name: "close"; width: 13; height: 13; color: Theme.fade(chip.front, chip.hot ? 1 : .6); anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    onClicked: roof.press(modelData, chip)
                }
                readonly property var list: {
                    const all = (roof.controls.chips || []).map(one => one[0] === "facet" || one[0] === "suggest" ? {id: one[0] + ":" + one[1] + ":" + one[2], kind: one[0], key: one[1], value: one[2], text: one[3]}
                        : one[0] === "group" ? {id: "group:" + one[1], kind: "group", key: one[1], text: one[2]} : {id: "text", kind: "text", text: one[1]});
                    return roof.controls.clear ? all.concat([{id: "clear", kind: "clear", text: "清除全部"}]) : all;
                }
                onListChanged: show(list, FlowRepeater.Reorder)
            }
        }
    }
    function press(chip, from) {
        if (chip.kind === "facet") page.call("facet", {key: chip.key, value: chip.value});
        else if (chip.kind === "suggest") page.call("facet", {key: chip.key, value: chip.value, mode: "suggest"});
        else if (chip.kind === "group") page.edit(chip.key, from);
        else if (chip.kind === "text") page.call("clearText", {});
        else page.call("reset", {});
    }
}
