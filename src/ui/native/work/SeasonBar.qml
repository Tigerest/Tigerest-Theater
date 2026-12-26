import QtQuick
import Tigerest.Native
import "../kit"

// The right end of the line with the tabs: the season, how many are watched, and how the episodes are shown.
// The seasons are buttons with a mark that slides, or one menu where they would not fit.
Item {
    id: bar
    property var page
    property real room: 1200                       // what the tabs leave free
    readonly property var list: page.seasons ? page.seasons.seasons : []
    // The one being read counts as chosen already.
    readonly property string chosen: page.reading || page.missed || (page.seasons ? page.seasons.loading || page.seasons.selected : "")
    readonly property var current: list.find(one => one.id === chosen) || null
    readonly property real rest: tools.width + (count.text.length > 0 ? count.implicitWidth + 22 : 0) + 22
    // On a line of its own that is too short for all of it the count is left out.
    readonly property bool short_: fills && list.length > 0 && rest + 22 + 90 > room
    readonly property real beside: short_ ? tools.width + 44 : rest
    readonly property real chipsWide: { let sum = 0; for (const one of list) sum += Math.ceil(letters.advanceWidth(one.text)) + 28 + 4; return Math.max(0, sum - 4) }
    readonly property bool single: list.length === 1
    readonly property bool menu: !single && chipsWide + rest > room
    readonly property real least: rest + (single ? Math.min(220, name.implicitWidth) : Math.min(180, pill.implicitWidth))
    property bool fills: false                     // a line of its own: the tools stand at its end
    readonly property real used: row.spacing * 2 + (count.visible ? count.width + row.spacing : 0) + tools.width + (single ? name.width : menu ? pill.width : chips.width)
    implicitWidth: row.width; implicitHeight: 40; width: implicitWidth

    FontMetrics { id: letters; font { family: Theme.sans; pixelSize: 14; weight: Font.DemiBold } }
    function menuOf(item, season, point) { page.menuFor(item, season.id, point) }

    Row {
        id: row
        height: parent.height; spacing: 22
        layoutDirection: Qt.LeftToRight
        Label { id: name; visible: bar.single; height: parent.height; width: Math.min(implicitWidth, Math.max(80, bar.room - bar.beside)); text: bar.single ? bar.list[0].text : ""; font.pixelSize: 16; weight: Font.DemiBold }
        Pill {
            id: pill
            objectName: "season-menu"
            visible: bar.menu
            height: 36; anchors.verticalCenter: parent.verticalCenter
            look: "soft"; letter: 15; side: 14; more: true
            width: Math.min(implicitWidth, Math.max(90, bar.room - bar.beside))
            text: bar.current ? bar.current.text : ""
            tip: "选择季"
            waiting: bar.page.reading.length > 0 && bar.page.slowRead
            onClicked: Ui.menu(pill, bar.list.map(one => ({id: one.id, text: one.text, checked: one.id === bar.chosen, note: one.seen ? "已看完" : one.unwatched ? one.unwatched + " 集未看" : ""})), id => bar.page.season(id))
            onPressAndHold: if (Kit.touchInput) menuWanted(Qt.point(pressX, pressY))
            onMenuWanted: at => { if (bar.current) bar.menuOf(pill, bar.current, at) }
        }
        Item {
            id: chips
            visible: !bar.single && !bar.menu && bar.list.length > 0
            width: cells.width; height: 36; anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                id: mark
                readonly property Item on: { const at = bar.list.findIndex(one => one.id === bar.chosen); return at >= 0 && at < each.count ? each.itemAt(at) : null }
                property bool placed: false
                onOnChanged: if (on) Qt.callLater(() => mark.placed = true)
                visible: on !== null
                x: on ? on.x : 0; width: on ? on.width : 0; height: 36; radius: Theme.radius.item; color: Theme.accent
                Behavior on x { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                Behavior on width { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
            }
            Row {
                id: cells
                spacing: 4
                Repeater {
                    id: each
                    model: bar.list.map(one => one.id)
                    Press {
                        id: season
                        required property string modelData
                        required property int index
                        readonly property var what: bar.list[index] || ({text: ""})
                        readonly property bool on: modelData === bar.chosen
                        objectName: "season-" + modelData
                        width: Math.ceil(letters.advanceWidth(what.text)) + 28; height: 36; radius: Theme.radius.item
                        text: what.text
                        tip: what.seen ? "已看完" : what.unwatched ? what.unwatched + " 集未看" : ""
                        Accessible.role: Accessible.RadioButton; Accessible.checked: on
                        onClicked: bar.page.season(modelData)
                        onPressAndHold: if (Kit.touchInput) menuWanted(Qt.point(pressX, pressY))
                        onMenuWanted: at => bar.menuOf(season, what, at)
                        background: Rectangle { radius: Theme.radius.item; color: season.on ? "#00ffffff" : season.hot ? "#26ffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        contentItem: Item { Label { anchors.centerIn: parent; text: season.what.text; font.pixelSize: 14; weight: season.on ? Font.DemiBold : Font.Medium; color: season.on ? Theme.ink : season.hot ? Theme.text : "#d6dce8"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } } }
                    }
                }
            }
        }
        Item { visible: bar.fills; width: Math.max(0, bar.room - bar.used); height: 1 }
        Label { id: count; visible: text.length > 0 && !bar.short_; height: parent.height; text: bar.page.count; font.pixelSize: 13; color: Theme.muted }
        Row {
            id: tools
            height: parent.height; spacing: 4
            IconButton {
                objectName: "episodes-find"
                visible: bar.page.target.length > 0
                width: 36; anchors.verticalCenter: parent.verticalCenter; radius: Theme.radius.item; glyphSize: 19
                path: "M12 7.2a4.8 4.8 0 1 0 0 9.6a4.8 4.8 0 1 0 0-9.6M12 2.8v4M12 17.2v4M2.8 12h4M17.2 12h4"
                tip: bar.page.now.type === "Episode" ? "回到当前集" : "找到接着看的一集"
                onClicked: bar.page.find(bar.page.target)
            }
            IconButton {
                id: sort
                objectName: "episodes-order"
                readonly property bool turned: bar.page.order === "desc"
                width: 36; anchors.verticalCenter: parent.verticalCenter; radius: Theme.radius.item; glyphSize: 20
                glyph: "sort"; tip: turned ? "改为正序" : "改为倒序"
                onClicked: bar.page.turn(turned ? "asc" : "desc")
                transform: Scale { id: flip; origin.y: sort.height / 2; yScale: sort.turned ? -1 : 1; Behavior on yScale { NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
            }
            Item { width: 6; height: 1 }
            Segment {
                objectName: "episodes-layout"
                anchors.verticalCenter: parent.verticalCenter
                items: [{id: "grid", glyph: "tiles", tip: "网格视图"}, {id: "list", glyph: "lines", tip: "列表视图"}]
                current: bar.page.layout
                onChosen: id => bar.page.lay(id)
            }
        }
    }
}
