import QtQuick
import Tigerest.Native
import "../kit"

// The filter panel keeps a draft until Apply. A local index can count its results while editing,
// but a directory asks the server for the results only once the draft is applied.
//
//   open(key, from)   key: the group to begin with (may be left out); from: the Item it grows out of,
//                     otherwise what has the focus
//   close()           the draft is dropped
//   shown             it is open
// It takes the names of groups and options from the wall (wall, a WallData) and everything else from
// wall.editor.
FocusScope {
    id: editor
    property WallData wall: null
    property var browser: null
    property string library: wall ? wall.library : ""
    property bool shown: false
    property bool busy: Ui.busy
    signal closed()

    anchors.fill: parent
    visible: t > 0 || seen > 0
    enabled: shown
    z: 40

    // Between open() and the first thing said about it, it is on its way: Back takes it away then too.
    property bool coming: false
    property bool dropped: false
    property int asked: 0
    function open(key, from) {
        const turn = ++asked;
        opener = from || Window.activeFocusItem;
        coming = true;
        dropped = false;
        ask("editorOpen", key ? {key: key} : {}, (ok, result) => {
            if (turn === editor.asked) editor.coming = editor.dropped = false;
            if (!ok && !["gone", "cancelled", "signed-out"].includes(result && result.code)) Ui.say("没有做成，请再试一次");
        });
    }
    function close() {
        if (!shown && !coming) return;
        dropped = coming;
        coming = false;
        ask("editorClose");
        fold();
    }
    function ask(name, args, done) {
        if (browser) return browser.directoryCall(name, args || {}, done);
        return Ui.call("wall." + name, Object.assign({lib: library}, args || {}), done);
    }

    // ---- What was said ---------------------------------------------------------------------
    property var said: ({})
    readonly property var facets: wall && wall.works.facets || []
    readonly property var facet: facets.find(one => one[0] === said.key) || null
    readonly property string key: facet ? facet[0] : ""
    readonly property bool longList: facet !== null && facet[4] > 0       // tags, studios, directors: the chosen ones come first
    readonly property bool searchable: facet !== null && facet[7].length > 12
    readonly property var numbers: said.counts && said.counts[key] || []
    readonly property var taken: said.draft && said.draft[key] || []
    readonly property int amount: { let sum = 0; for (const name in said.draft || {}) sum += said.draft[name].length; return sum }
    property string term: ""
    property string listed: ""                     // what is in the options now, to leave them alone when nothing changed
    property bool turned: true                     // another group: numbers do not roll
    property string option: ""                     // the one the keys are at
    property bool optionKeys: false
    // The names and options come with wall.works, which is read on a thread of its own: it may be here after wall.editor of the same reading.
    onFacetsChanged: if (shown) Qt.callLater(refill)
    function refill() { if (shown) { fill(false); fillTray() } }
    function isChosen(at) { return taken.indexOf(at) >= 0 }
    function word(key, label) { return key === "weekday" ? "周" + label : label }

    Topic {
        name: "wall.editor"
        onSaid: data => {
            if (data.lib !== editor.library) return;
            if (!data.open) return editor.fold();
            if (editor.dropped) return;
            const other = !editor.shown || data.key !== editor.said.key;
            editor.turned = other;
            if (other) { editor.term = ""; field.text = ""; editor.option = "" }
            editor.said = data;
            editor.fill(other);
            editor.fillTray();
            if (!editor.shown) editor.unfold();
            Qt.callLater(() => { if (editor) editor.turned = false });
        }
    }
    // An option is known by its group and its place in it: "studio/12".
    function placeIn(id) { return Number(String(id).split("/")[1]) }
    function toggle(id) { ask("editorToggle", {key: key, value: facet[7][placeIn(id)][0]}); if (optionKeys) option = id }
    function turn(name) { if (name !== key) ask("editorGroup", {key: name}) }

    function fits(says, term) { return !term || (says[1] + " " + (says[2] || "")).toLowerCase().includes(term) }
    function fill(other) {
        if (!facet) return;
        const term = editor.term.trim().toLowerCase(), first = [], rest = [];
        facet[7].forEach((says, at) => {
            if (!fits(says, term)) return;
            (longList && isChosen(at) ? first : rest).push(key + "/" + at);
        });
        const all = first.concat(rest), mark = all.join();
        if (mark === listed && !other) return;
        listed = mark;
        options.show(all, other ? FlowRepeater.Enter : FlowRepeater.Reorder);
        if (other || term) area.jumpTo(0);
    }
    function fillTray() {
        const all = [];
        for (const one of facets) for (const at of said.draft[one[0]] || []) if (one[7][at]) all.push({id: one[0] + "/" + at, key: one[0], group: one[1], label: word(one[0], one[7][at][1]), value: one[7][at][0]});
        tray.show(all, FlowRepeater.Reorder);
    }

    // ---- Unfolding ---------------------------------------------------------------------------
    property Item opener: null
    property Item before: null
    property bool byKeys: false
    property rect from: Qt.rect(0, 0, 0, 0)
    property real t: 0                             // 0: at the opener, 1: open
    property real seen: 0
    readonly property bool sheet: width <= 760
    readonly property real letter: Math.round(Theme.scaled(13, .6, 15))
    // Too low for all of it, as on a phone held sideways: without the group's name, which stands among the groups too, and the
    // line of what is chosen while nothing is or somebody types. With the keyboard up as well: only the field and what it finds.
    // The heights below ask for these and not for `visible`, which is false for all of it while the panel is shut.
    readonly property bool low: height < 440
    readonly property bool tight: height < 320 && field.activeFocus
    readonly property rect box: {
        const w = sheet ? width - 16 : Math.min(width - 64, Math.max(780, Math.min(1180, width * .56))), h = sheet || low ? height - 16 : Math.min(height - 48, Math.max(560, Math.min(900, height * .68)));
        return Qt.rect(Math.round((width - w) / 2), Math.round((height - h) / (sheet ? 2 : 2.15)), Math.round(w), Math.round(h));
    }
    function late(n) { return Math.max(0, Math.min(1, (t - .52 - n * .055) / .3)) }
    function place() {
        const one = opener && opener.visible && opener.width > 0 ? editor.mapFromItem(opener, 0, 0, opener.width, opener.height) : null;
        from = one && one.width < width * .8 && one.x > -one.width && one.y > -one.height && one.x < width && one.y < height ? one
            : Qt.rect(box.x + box.width * .04, box.y + box.height * .05, box.width * .92, box.height * .9);
    }
    function unfold() {
        before = Window.activeFocusItem;
        byKeys = before !== null && before.visualFocus === true;
        place();
        shown = true;
        go(1);
        if (byKeys) focusOptions(); else rootKeys.forceActiveFocus(Qt.PopupFocusReason);
    }
    function fold() {
        if (!shown) return;
        shown = false;
        optionKeys = false;
        Ui.hideTip();
        place();
        go(0);
        const back = opener && opener.visible && opener.enabled && opener.activeFocusOnTab ? opener : before;
        if (back) back.forceActiveFocus(byKeys ? Qt.TabFocusReason : Qt.PopupFocusReason);
        closed();
    }
    function go(to) {
        grow.stop(); seeing.stop();
        grow.to = to; grow.duration = Theme.time(to ? 460 : 300, "move"); grow.easing.bezierCurve = to ? Theme.ease : Theme.soft;
        seeing.to = to; seeing.duration = Theme.time(to ? 120 : Theme.full ? 260 : 160); seeing.easing.type = to ? Easing.OutQuad : Easing.InQuad;
        grow.start(); seeing.start();
    }
    NumberAnimation { id: grow; target: editor; property: "t"; easing.type: Easing.BezierSpline }
    NumberAnimation { id: seeing; target: editor; property: "seen" }
    onBusyChanged: if (busy && (grow.running || seeing.running)) { grow.complete(); seeing.complete() }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onPressed: editor.close(); onWheel: wheel => { wheel.accepted = true } }
    Rectangle { anchors { fill: parent; leftMargin: -Theme.overLeft; topMargin: -Theme.overTop; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } color: "#000000"; opacity: .58 * editor.seen * Math.min(1, editor.t * 1.6) }

    Picture {
        id: plate
        x: editor.from.x + (editor.box.x - editor.from.x) * editor.t; y: editor.from.y + (editor.box.y - editor.from.y) * editor.t
        width: editor.from.width + (editor.box.width - editor.from.width) * editor.t; height: editor.from.height + (editor.box.height - editor.from.height) * editor.t
        radius: 12 + 6 * editor.t
        opacity: editor.seen
        color: Theme.dialog; line: "#20ffffff"
        shadow: "#a0000000"; shadowBlur: 70; shadowAt: Qt.point(0, 26)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    }
    Item {
        x: plate.x; y: plate.y; width: plate.width; height: plate.height
        clip: grow.running
        opacity: editor.seen
        FocusScope {
            id: rootKeys
            x: editor.box.x - plate.x; y: editor.box.y - plate.y; width: editor.box.width; height: editor.box.height
            focus: true
            Accessible.role: Accessible.Dialog
            Accessible.name: title.text
            Keys.onPressed: event => {
                if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
                event.accepted = true;                          // nothing of it is for the page below
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) editor.close();
                else if (event.key === Qt.Key_Slash && editor.searchable) field.begin();
                else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) editor.focusOptions();
                else if (editor.wayOf(event.key)) editor.step(...editor.wayOf(event.key));
                else if (event.text.length === 1 && event.text > " " && editor.searchable) { field.begin(); field.text = event.text; editor.search(event.text) }
            }

            // ---- The head
            Item {
                id: head
                visible: !editor.tight
                width: parent.width; height: editor.tight ? 0 : editor.sheet ? 54 : 64
                opacity: editor.late(0); transform: Translate { y: 14 * (1 - editor.late(0)) }
                Label { id: title; x: editor.sheet ? 18 : 26; height: parent.height; width: parent.width - 90; text: editor.said.title || ""; font.pixelSize: 19; weight: Font.Bold }
                IconButton { id: cross; objectName: "editor-close"; anchors { right: parent.right; rightMargin: editor.sheet ? 10 : 16; verticalCenter: parent.verticalCenter } width: 38; height: 38; reach: [6, 3, 6, 3]; glyph: "close"; tip: "关闭筛选"; onClicked: editor.close(); }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#14ffffff" }
            }

            // ---- The groups
            FocusScope {
                id: nav
                visible: !(editor.sheet && editor.tight)
                y: head.height; width: editor.sheet ? parent.width : Math.round(Math.max(176, Math.min(220, parent.width * .2))); height: !editor.sheet ? parent.height - y : editor.tight ? 0 : 52
                opacity: editor.late(1); transform: Translate { x: editor.sheet ? 0 : -16 * (1 - editor.late(1)) }
                readonly property int at: editor.facets.findIndex(one => one[0] === editor.key)
                readonly property real step: Math.max(34, Math.min(46, (height - 20) / Math.max(1, editor.facets.length)))
                Accessible.role: Accessible.PageTabList
                function centre() { const one = groups.itemAt(at); if (!one) return; if (editor.sheet) strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, one.x + one.width / 2 - strip.width / 2)); else strip.contentY = Math.max(0, Math.min(Math.max(0, strip.contentHeight - strip.height), one.y + one.height / 2 - strip.height / 2)) }
                onAtChanged: Qt.callLater(centre)
                function move(by) {
                    const to = Math.max(0, Math.min(editor.facets.length - 1, at + by));
                    if (to === at) return false;
                    editor.turn(editor.facets[to][0]);
                    groups.itemAt(to).forceActiveFocus(Qt.TabFocusReason);
                    return true;
                }
                Flickable {
                    id: strip
                    anchors.fill: parent
                    contentWidth: editor.sheet ? line.implicitWidth + 24 : width; contentHeight: editor.sheet ? height : groups.count * nav.step + 20
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property bool long_: contentWidth > width || contentHeight > height
                    interactive: long_ && Kit.pulls
                    clip: long_
                    Swipe {
                        id: stripSwipe
                        z: -1; x: strip.contentX; y: strip.contentY; width: strip.width; height: strip.height
                        sideways: editor.sheet; eitherNotch: true; takes: by => strip.long_
                        function put(by) { strip.cancelFlick(); if (sideways) strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX + by)); else strip.contentY = Math.max(0, Math.min(strip.contentHeight - strip.height, strip.contentY + by)) }
                        onStroked: by => put(by)
                        onNotched: by => put(by * 120)
                    }
                    Behavior on contentX { enabled: !stripSwipe.running; NumberAnimation { duration: Theme.time(320, "move"); easing.type: Easing.OutCubic } }
                    Behavior on contentY { enabled: !stripSwipe.running; NumberAnimation { duration: Theme.time(320, "move"); easing.type: Easing.OutCubic } }
                    WheelHandler { enabled: !Kit.mac; acceptedDevices: PointerDevice.AllDevices; onWheel: event => { if (!strip.long_) return; if (editor.sheet) strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX - (event.angleDelta.y || event.angleDelta.x))); else strip.contentY = Math.max(0, Math.min(strip.contentHeight - strip.height, strip.contentY - event.angleDelta.y)) } }
                    Rectangle {
                        id: chosenPlate
                        readonly property Item on: nav.at >= 0 && nav.at < groups.count ? groups.itemAt(nav.at) : null
                        property bool put: false
                        visible: on !== null && !editor.sheet
                        x: 12; width: nav.width - 24; height: nav.step - 4; radius: Theme.radius.item
                        y: on ? on.y : 0
                        color: "#1cffffff"
                        Rectangle { x: 0; anchors.verticalCenter: parent.verticalCenter; width: 3; height: parent.height - 18; radius: 1.5; color: Theme.accent }
                        Behavior on y { enabled: chosenPlate.put && editor.shown; NumberAnimation { duration: Theme.time(360, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                        onOnChanged: if (on) Qt.callLater(() => { if (chosenPlate) chosenPlate.put = true })
                    }
                    Row { id: line; visible: false; spacing: 0; Repeater { id: tabs; model: editor.sheet ? editor.facets : []; Item { required property var modelData; required property int index; implicitWidth: { const one = groups.itemAt(index); return one ? one.implicitWidth + 8 : 0 } implicitHeight: 1 } } }
                    Repeater {
                        id: groups
                        model: editor.facets
                        Press {
                            id: group
                            required property var modelData
                            required property int index
                            readonly property bool on: modelData[0] === editor.key
                            readonly property int many: (editor.said.draft && editor.said.draft[modelData[0]] || []).length
                            objectName: "group-" + modelData[0]
                            x: editor.sheet ? 12 + (index < tabs.count && tabs.itemAt(index) ? tabs.itemAt(index).x : 0) : 12; y: editor.sheet ? 8 : 12 + index * nav.step
                            width: editor.sheet ? implicitWidth : nav.width - 24; height: editor.sheet ? 34 : nav.step - 4; reach: editor.sheet ? [4, 5, 4, 5] : [0, 2, 0, 2]
                            implicitWidth: name.implicitWidth + (many ? 26 : 0) + 28
                            radius: Theme.radius.item; give: .98
                            text: modelData[1]
                            // Taken from the field at the press, the focus would bring the head back and move this one away under the finger.
                            focusPolicy: editor.tight ? Qt.NoFocus : on ? Qt.StrongFocus : Qt.ClickFocus     // not activeFocusOnTab: in the compiled pages Press sets its own policy after it
                            Accessible.role: Accessible.PageTab
                            Accessible.selected: on
                            onClicked: { if (editor.tight) forceActiveFocus(Qt.MouseFocusReason); editor.turn(modelData[0]) }
                            background: Rectangle { radius: group.radius; color: editor.sheet && group.on ? "#22ffffff" : group.hot && !group.on ? "#0fffffff" : "#00ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                            contentItem: Item {
                                Label { id: name; x: 14; height: parent.height; text: group.text; font.pixelSize: editor.letter + 1; weight: group.on ? Font.DemiBold : Font.Normal; color: group.on ? Theme.text : group.hot ? Theme.link : Theme.muted; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                                Rectangle {
                                    anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                                    width: Math.max(20, badge.implicitWidth + 12); height: 20; radius: 10; color: Theme.accent
                                    scale: group.many ? 1 : .3; opacity: group.many ? 1 : 0; visible: opacity > 0
                                    Behavior on scale { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.OutBack; overshoot: 2.2 } } }
                                    Behavior on opacity { NumberAnimation { duration: Theme.time(140) } }
                                    FilterNumber { id: badge; anchors.centerIn: parent; value: group.many; size: 12; weight: Font.Bold; color: Theme.ink }
                                }
                            }
                        }
                    }
                }
                Rectangle { visible: !editor.sheet; anchors.right: parent.right; width: 1; height: parent.height; color: "#14ffffff" }
                Rectangle { visible: editor.sheet; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#14ffffff" }
            }

            // ---- The options of one group
            FocusScope {
                id: side
                readonly property real edge: editor.sheet ? 18 : 24
                x: editor.sheet ? 0 : nav.width; y: editor.sheet ? nav.y + nav.height : head.height
                width: parent.width - x; height: parent.height - y - foot.height - trayRow.height
                opacity: editor.late(2); transform: Translate { y: 18 * (1 - editor.late(2)) }
                Item {
                    id: caption
                    visible: !editor.low
                    x: side.edge; width: side.width - side.edge * 2; height: editor.low ? 12 : 56
                    Label { id: heading; height: parent.height; text: editor.facet ? editor.facet[1] : ""; font.pixelSize: editor.letter + 4; weight: Font.Bold }
                    Label { anchors { left: heading.right; leftMargin: 10; right: clear.left; rightMargin: 10; baseline: heading.baseline } text: editor.facet && editor.key !== "tag" ? editor.facet[3] : ""; font.pixelSize: 12; color: Theme.muted }
                    Pill {
                        id: clear
                        objectName: "editor-clear"
                        anchors { right: parent.right; rightMargin: -8; verticalCenter: parent.verticalCenter }
                        height: 32; reach: [4, 6, 4, 6]; letter: 13; look: "quiet"; text: "清除此组"
                        enabled: editor.taken.length > 0
                        onClicked: editor.ask("editorClear", {key: editor.key})
                    }
                }
                Item {
                    id: tools
                    readonly property bool on: modes.visible || field.visible
                    readonly property bool two: modes.visible && field.visible && width < 520
                    x: side.edge; y: caption.height - 4; width: caption.width; height: on ? (two ? 92 : 52) : 0
                    Segment {
                        id: modes
                        visible: editor.key === "tag" && (editor.said.tagModes || []).length > 0 && !editor.tight
                        objectName: "editor-modes"
                        items: (editor.said.tagModes || []).map(([mode, label]) => ({id: mode, text: label}))
                        current: editor.said.mode || ""
                        onChosen: mode => editor.ask("editorMode", {mode: mode})
                    }
                    Field {
                        id: field
                        objectName: "editor-search"
                        visible: editor.searchable
                        x: modes.visible && !tools.two ? modes.width + 12 : 0; y: tools.two ? 44 : 0; width: parent.width - x; height: 38
                        hint: "搜索" + (editor.facet ? editor.facet[1] : ""); key: "/"
                        onEdited: text => editor.search(text)
                        onAccepted: editor.focusOptions()
                    }
                }
                ScrollArea {
                    id: area
                    y: tools.y + Math.max(4, tools.height); width: side.width; height: side.height - y
                    clip: true
                    busy: editor.busy || !editor.shown
                    contentHeight: options.y + options.implicitHeight + 16
                    notch: 120
                    FocusScope {
                        width: area.width; height: area.contentHeight
                        FlowRepeater {
                            id: options
                            objectName: "editor-options"
                            keyRole: ""
                            x: side.edge; y: 4; width: side.width - side.edge * 2; height: implicitHeight
                            columns: Math.max(2, Math.floor((width + 8) / (editor.sheet ? 150 : 12.2 * editor.letter)))
                            cellHeight: Math.round(editor.letter * 1.6 + 19); gapX: 8; gapY: 8
                            view: Qt.rect(0, area.contentY - y, width, area.height)
                            busy: area.busy && !grow.running
                            activeFocusOnTab: true
                            Accessible.role: Accessible.List
                            Accessible.name: heading.text
                            onActiveFocusChanged: if (!activeFocus) editor.optionKeys = false; else if (!editor.optionKeys) editor.focusOptions()
                            delegate: FilterOption { editor: editor_.it }
                            onLayoutDone: if (editor.optionKeys && count && indexOf(editor.option) < 0) editor.option = keyAt(0)
                            Keys.onPressed: event => {
                                if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
                                const at = Math.max(0, indexOf(editor.option)), way = editor.wayOf(event.key);
                                if (way) {
                                    editor.step(way[0], way[1]);
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { if (!event.isAutoRepeat && count) editor.toggle(dataAt(at)) }
                                else if (event.key === Qt.Key_Home) editor.goTo(0);
                                else if (event.key === Qt.Key_End) editor.goTo(count - 1);
                                else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) editor.goTo(Math.max(0, Math.min(count - 1, at + fitting * Math.max(1, Math.floor(area.height / 48) - 1) * (event.key === Qt.Key_PageDown ? 1 : -1))));
                                else return;
                                event.accepted = true;
                            }
                        }
                    }
                }
                Label { anchors.horizontalCenter: area.horizontalCenter; y: area.y + 48; visible: opacity > 0; opacity: editor.listed.length === 0 && editor.facet !== null ? 1 : 0; text: "没有匹配的选项"; color: Theme.muted; Behavior on opacity { NumberAnimation { duration: Theme.time(200) } } }
                // The options go on below.
                Rectangle {
                    x: editor.tight ? 18 : 0; y: area.y + area.height - 26; width: side.width - 18 - x; height: 26       // the panel's corners are round
                    opacity: area.most - area.contentY > 4 ? 1 : 0; visible: opacity > 0
                    gradient: Gradient { GradientStop { position: 0; color: Theme.fade(Theme.dialog, 0) } GradientStop { position: 1; color: Theme.dialog } }
                    Behavior on opacity { NumberAnimation { duration: Theme.time(160) } }
                }
            }

            // ---- What is chosen, from all groups
            Item {
                id: trayRow
                readonly property bool wanted: !(editor.tight || editor.low && (!editor.amount || field.activeFocus))
                visible: wanted
                x: side.x; y: parent.height - foot.height - height; width: side.width; height: wanted ? 54 : 0
                opacity: editor.late(3)
                Rectangle { width: parent.width; height: 1; color: "#14ffffff" }
                Label { x: side.edge; height: parent.height; visible: opacity > 0; opacity: editor.amount ? 0 : 1; text: "还没有选条件"; font.pixelSize: 13; color: Theme.faint; Behavior on opacity { NumberAnimation { duration: Theme.time(200) } } }
                Flickable {
                    id: shelf
                    x: side.edge - 4; width: side.width - side.edge * 2 + 8; height: parent.height
                    contentWidth: tray.implicitWidth + 12; contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds; clip: contentWidth > width; interactive: contentWidth > width && Kit.pulls
                    Swipe {
                        id: shelfSwipe
                        z: -1; x: shelf.contentX; width: shelf.width; height: shelf.height
                        sideways: true; eitherNotch: true; takes: by => shelf.contentWidth > shelf.width
                        onStroked: by => { shelf.cancelFlick(); shelf.put(shelf.contentX + by) }
                        onNotched: by => { shelf.cancelFlick(); shelf.put(shelf.contentX + by * 120) }
                    }
                    Behavior on contentX { enabled: !shelfSwipe.running; NumberAnimation { duration: Theme.time(260, "move"); easing.type: Easing.OutCubic } }
                    function put(x) { contentX = Math.max(0, Math.min(Math.max(0, contentWidth - width), x)) }
                    onContentWidthChanged: put(contentWidth)                      // what was chosen last is in sight
                    WheelHandler { enabled: !Kit.mac; onWheel: event => shelf.put(shelf.contentX - (event.angleDelta.x || event.angleDelta.y)) }
                    FlowRepeater {
                        id: tray
                        objectName: "editor-chosen"
                        x: 4; y: 11; width: 100000; height: 32
                        layout: FlowRepeater.Wrap; gapX: 8
                        busy: editor.busy
                        delegate: FilterChosen {
                            onDropped: choice => { const at = index; editor.ask("editorToggle", {key: choice.key, value: choice.value}); if (visualFocus) editor.trayNext = at }
                            onActiveFocusChanged: if (activeFocus && visualFocus) shelf.put(tray.x + tray.rectOf(index).x - 60)      // not when only the ring is shown again, see ShelfCover.qml
                        }
                        onLayoutDone: if (editor.trayNext >= 0) { const at = editor.trayNext; editor.trayNext = -1; if (count) editor.focusTray(Math.min(at, count - 1)); else apply.forceActiveFocus(Qt.TabFocusReason) }
                    }
                }
            }

            // ---- The foot
            Item {
                id: foot
                visible: !editor.tight
                x: side.x; y: parent.height - height; width: side.width; height: editor.tight ? 0 : editor.sheet ? 64 : 70
                opacity: editor.late(4)
                Rectangle { width: parent.width; height: 1; color: "#14ffffff" }
                Pill {
                    id: reset
                    objectName: "editor-reset"
                    x: side.edge - 12; anchors.verticalCenter: parent.verticalCenter
                    height: 40; letter: 14; look: "quiet"; glyph: "refresh"; text: "重置条件"
                    enabled: editor.amount > 0
                    onClicked: editor.ask("editorReset")
                }
                Pill {
                    id: cancel
                    objectName: "editor-cancel"
                    visible: !editor.sheet
                    anchors { right: apply.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    height: 40; letter: 14; text: "取消"
                    onClicked: editor.close()
                }
                Press {
                    id: apply
                    objectName: "editor-apply"
                    readonly property var parts: /^(.*?)(\d+)(.*)$/.exec(text) || ["", text, "", ""]
                    anchors { right: parent.right; rightMargin: side.edge; verticalCenter: parent.verticalCenter }
                    height: 40; width: Math.max(128, Math.ceil(words.implicitWidth) + 40)
                    text: editor.said.apply || ""
                    onClicked: editor.ask("editorApply")
                    background: Rectangle { radius: height / 2; color: apply.hot ? Theme.accentHi : Theme.accent; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                    contentItem: Item {
                        Row {
                            id: words
                            anchors.centerIn: parent
                            Label { text: apply.parts[1]; color: Theme.ink; font.pixelSize: 14; weight: Font.DemiBold }
                            FilterNumber { visible: apply.parts[2] !== ""; value: Number(apply.parts[2]); color: Theme.ink; size: 14; weight: Font.DemiBold }
                            Label { text: apply.parts[3]; color: Theme.ink; font.pixelSize: 14; weight: Font.DemiBold }
                        }
                    }
                }
            }
        }
    }
    QtObject { id: editor_; readonly property Item it: editor }

    // ---- Keys ----------------------------------------------------------------------------------
    property int trayNext: -1
    function search(text) {
        // Letters that are no word yet and fit nothing: what was found before them stays until they are one.
        if (field.unfinished && facet && !facet[7].some(says => fits(says, text.trim().toLowerCase()))) { field.hold(term); return }
        term = text; option = ""; fill(false);
    }
    function goTo(at) {
        if (at < 0 || at >= options.count) return;
        option = options.keyAt(at); optionKeys = true;
        const box = options.rectOf(at);
        area.reveal(options.y + box.y, box.height, 30, 30);
    }
    function focusOptions() {
        optionKeys = true;
        options.forceActiveFocus(Qt.TabFocusReason);
        goTo(Math.max(0, options.indexOf(option)));
    }
    function focusTo(item) { if (!item || !item.visible || !item.enabled) return false; item.forceActiveFocus(Qt.TabFocusReason); return true }
    function focusNav() { return focusTo(groups.itemAt(nav.at)) }
    function focusSearch() { if (!field.visible) return false; field.begin(); return true }
    function focusTray(at) { return focusTo(at >= 0 && at < tray.count ? tray.itemAt(at) : null) }
    function wayOf(key) { return {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[key] || null }
    function within(item, part) { for (let one = item; one; one = one.parent) if (one === part) return true; return false }
    // The arrow keys, from wherever the focus is.
    function step(dx, dy) {
        const on = Window.activeFocusItem;
        if (on === options) {
            const at = Math.max(0, options.indexOf(option));
            if (dx < 0 && at % options.fitting === 0) return sheet || focusNav();
            const to = options.count ? options.next(at, dx, dy) : -1;
            if (to >= 0 && to !== at) goTo(to);
            else if (dy < 0) focusSearch() || focusTo(clear) || (sheet ? focusNav() : focusTo(cross));
            else if (dy > 0) focusTray(0) || focusTo(apply);
        } else if (within(on, nav)) {
            const by = sheet ? dx : dy;
            if (by) nav.move(by) || by < 0 && !sheet && focusTo(cross);
            else if (sheet && dy < 0) focusTo(cross);
            else if (dx > 0 || dy > 0) focusOptions();
        } else if (within(on, field)) {
            if (dy > 0) focusOptions(); else if (dy < 0) focusTo(clear) || focusTo(cross);
        } else if (within(on, modes)) {
            const next = dx ? on.nextItemInFocusChain(dx > 0) : null;
            if (next && within(next, modes)) focusTo(next);
            else if (dx > 0) focusSearch(); else if (dx < 0) focusNav();
            else if (dy > 0) focusOptions(); else focusTo(clear) || focusTo(cross);
        } else if (within(on, tray)) {
            if (dx) focusTray(on.index + dx) || dx < 0 && focusNav(); else if (dy < 0) focusOptions(); else focusTo(apply);
        } else if (on === clear) {
            if (dy > 0) focusSearch() || focusOptions(); else if (dy < 0) focusTo(cross); else if (dx < 0) modes.visible && focusTo(modes.nextItemInFocusChain(true)) || focusNav();
        } else if (on === cross) {
            if (dy > 0) focusTo(clear) || focusOptions(); else if (dx < 0) focusNav();
        } else if (on === reset || on === cancel || on === apply) {
            const row = [reset, cancel, apply].filter(one => one.visible && one.enabled), at = row.indexOf(on) + dx;
            if (dy < 0) focusTray(0) || focusOptions(); else if (dx) at < 0 ? focusNav() : at < row.length && focusTo(row[at]);
        } else focusOptions();
    }
    // From a remote.
    function hostAction(action) {
        const way = {left: [-1, 0], right: [1, 0], up: [0, -1], down: [0, 1]}[action], on = Window.activeFocusItem;
        if (way) step(way[0], way[1]);
        else if (action === "enter" || action === "select") { if (on === options) toggle(options.dataAt(Math.max(0, options.indexOf(option)))); else if (on && on.click) on.click(); else focusOptions() }
        else if (action === "back") close();
        else if (action === "search") focusSearch();
        else return false;
        return true;
    }
    // The keyboard does not leave it while it is open.
    readonly property Item focusNow: Window.activeFocusItem
    onFocusNowChanged: {
        if (!shown || !focusNow || Ui.openMenu) return;
        for (let one = focusNow; one; one = one.parent) if (one === editor) return;
        Qt.callLater(keepFocus);
    }
    function keepFocus() {
        if (!shown || Ui.openMenu) return;
        for (let one = Window.activeFocusItem; one; one = one.parent) if (one === editor) return;
        cross.forceActiveFocus(Qt.TabFocusReason);
    }
}
