import QtQuick
import Tigerest.Native
import "../kit"

// One facet of the rail: its name (which opens the full panel there), how its tags are combined, and its choices.
Item {
    id: facet
    property var page                              // WallPage
    property var info: ({})                        // {key, label, columns, note, open, shown, options} of the library: the rail gives both, with take()
    property var now: null                         // [key, [[option, number], …], [chosen, …]] of wall.view
    readonly property bool cells: info.columns >= 4
    readonly property var chosen: now ? now[2] : []
    readonly property bool tags: info.key === "tag" && (page.works.tagModes || []).length > 0
    readonly property var lone: chosen.length === 1 ? info.options[chosen[0]] : null
    implicitHeight: body.y + options.implicitHeight + (more.visible ? more.height + 2 : 0)

    function take(told, numbers) {
        info = told; now = numbers;
        if (!now || !info.options) return;
        const on = new Set(now[2]), key = info.key;
        options.show(now[1].map(([at, count]) => { const one = info.options[at] || ["", ""]; return {id: one[0], name: key + "-" + one[0], label: one[1], hint: one[2] || "", count: count, on: on.has(at)} }), FlowRepeater.Reorder);
    }

    Item {
        id: head
        width: parent.width; height: 28
        Press {
            id: title
            objectName: "facet-" + facet.info.key
            height: 26; reach: [8, 14, 4, facet.tags ? 1 : 4]; implicitWidth: name.implicitWidth + 22; radius: 6; give: .97
            text: facet.info.label || ""; tip: "展开“" + text + "”的全部选项"
            contentItem: Item {
                Label { id: name; height: parent.height; text: title.text; weight: Font.DemiBold; font.pixelSize: Theme.size.small; color: title.hot ? Theme.accentHi : Theme.text; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                Icon { x: name.implicitWidth + 5 + (title.hot && Theme.full ? 3 : 0); width: 13; height: 13; anchors.verticalCenter: parent.verticalCenter; name: "next"; color: title.hot ? Theme.accentHi : Theme.faint; Behavior on x { NumberAnimation { duration: Theme.time(Theme.hover, "move"); easing.type: Easing.OutCubic } } }
            }
            onClicked: facet.page.edit(facet.info.key, this)
        }
        Label { x: title.width + 4; height: 26; text: facet.info.note || ""; font.pixelSize: 11; color: Theme.faint }
        Press {
            id: clear
            objectName: "clear-" + facet.info.key
            anchors.right: parent.right; height: 26; reach: [4, 14, 8, facet.tags ? 1 : 4]; implicitWidth: 40; radius: 6
            enabled: facet.chosen.length > 0; opacity: enabled ? 1 : 0; visible: opacity > 0
            text: "清除"
            contentItem: Label { text: "清除"; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 12; color: clear.hot ? Theme.accentHi : Theme.accent }
            onClicked: facet.page.call("clear", {key: facet.info.key})
        }
    }
    Segment {
        id: mode
        visible: facet.tags
        y: head.height + 2; height: 30; width: implicitWidth
        items: facet.tags ? (facet.page.works.tagModes || []).map(one => ({id: one[0], text: one[1]})) : []
        current: facet.page.controls.tagMode || "one"
        onChosen: id => facet.page.call("tagMode", {mode: id})
    }
    Item {
        id: body
        y: facet.tags ? mode.y + mode.height + 8 : head.height + 2
        width: parent.width; height: options.implicitHeight

        // The mark of the only choice slides from one to the next.
        Rectangle {
            id: mark
            property bool on: false
            property bool placed: false
            property rect place: Qt.rect(0, 0, 0, 0)
            // After the choices have been laid out: the chosen tags stand first.
            function follow() {
                const rect = facet.lone ? options.rectOf(options.indexOf(facet.lone[0])) : null;
                on = rect !== null && rect.width > 0;
                if (on) { place = rect; x = rect.x; y = rect.y; Qt.callLater(() => { if (mark) mark.placed = mark.on }) } else placed = false;
            }
            Connections { target: options; function onLayoutDone() { mark.follow() } }
            width: place.width; height: place.height; radius: 6
            color: Theme.fade(Theme.accent, .16)
            opacity: on ? 1 : 0; visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.time(220) } }
            Behavior on x { enabled: mark.placed; NumberAnimation { duration: Theme.time(Theme.flow, "move"); easing.type: Easing.OutQuint } }
            Behavior on y { enabled: mark.placed; NumberAnimation { duration: Theme.time(Theme.flow, "move"); easing.type: Easing.OutQuint } }
            Rectangle { visible: !facet.cells; width: 3; height: 14; radius: 1.5; color: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
        }
        FlowRepeater {
            id: options
            width: parent.width; height: implicitHeight
            busy: facet.page.busy
            layout: facet.cells ? FlowRepeater.Wrap : FlowRepeater.Grid
            columns: facet.cells ? 0 : 2; cellHeight: 30; gapX: 4; gapY: facet.cells ? 4 : 2
            delegate: WallOption {
                readonly property real unit: (facet.width - 4 * (facet.info.columns - 1)) / Math.max(1, facet.info.columns)
                cell: facet.cells
                implicitWidth: facet.cells ? (text.length > 5 ? unit * 2 + 4 : unit) - .01 : 0
                implicitHeight: facet.cells ? 38 : 30
                width: facet.cells ? implicitWidth : parent ? parent.width : 0; height: implicitHeight
                lone: facet.lone !== null && facet.lone[0] === modelData.id
                onPicked: facet.page.call("facet", {key: facet.info.key, value: modelData.id})
            }
        }
    }
    Press {
        id: more
        objectName: "more-" + facet.info.key
        visible: facet.info.open && facet.info.options.length > facet.info.shown
        y: body.y + options.implicitHeight + 2; x: 0; height: 28; implicitWidth: words.implicitWidth + 20; radius: 6
        text: "更多（" + (facet.info.options ? facet.info.options.length : 0) + "）"
        contentItem: Label { id: words; text: more.text; leftPadding: 10; font.pixelSize: 12; color: more.hot ? Theme.accentHi : Theme.muted }
        onClicked: facet.page.edit(facet.info.key, this)
    }
}
