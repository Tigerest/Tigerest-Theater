import QtQuick
import Tigerest.Native

// The bar the home and the pages of works have in common. It stands still while the page below it changes; only
// the mark under the links slides.
Item {
    id: bar
    property string current                        // home library schedule favorites
    property bool solid: false                     // the page has been scrolled under it
    property bool back: false                      // a way back at the left
    property real edge: Theme.homeEdge
    property var handled: null                     // function(what) -> true: the page did it itself (see barLink in NativeStage.qml)
    readonly property alias tools: tools
    readonly property var info: Ui.host ? Ui.host.bar : ({})
    readonly property var folders: info.folders || []
    readonly property var links: [
        {go: "home", text: "首页", shown: true}, {go: "library", text: "媒体库", shown: true},
        {go: "schedule", text: "新番时间表", shown: !!info.scheduleLibraryId}, {go: "favorites", text: "收藏", shown: true}].filter(one => one.shown)
    signal backWanted()

    height: Theme.bar
    Accessible.role: Accessible.ToolBar

    function tool(name) { for (const one of tools.children) if (one.objectName === name && one.visible) return one; return null }
    function go(what, item) {
        if (handled && handled(what, item)) return;
        if (what !== "library") { Ui.call("open", {to: what, origin: "bar"}); return }
        if (folders.length === 1) Ui.call("open", {to: "library", id: folders[0].id, origin: "bar"});
        else Ui.menu(item, folders.map(one => ({id: one.id, text: one.name, icon: one.collectionType === "movies" ? "video" : one.collectionType === "music" ? "audio" : "library"})), id => Ui.call("open", {to: "library", id: id, origin: "bar"}));
    }

    // Over the page: a slope at rest, a plate once something runs under it. What is under the plate does not feel the pointer.
    MouseArea { anchors.fill: parent; visible: bar.solid; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = false }
    Rectangle {
        anchors.fill: parent; height: parent.height
        gradient: Gradient { GradientStop { position: 0; color: "#a6090c12" } GradientStop { position: 1; color: "#00090c12" } }
        opacity: bar.solid ? 0 : 1; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(180) } }
    }
    Rectangle {
        anchors.fill: parent; color: "#ed0e121b"
        opacity: bar.solid ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(180) } }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: "#12ffffff" }
    }

    // The way back stands left of the brand; where the edge is too narrow for it, brand and links make room.
    readonly property real room: Math.max(0, 54 - edge)
    property real aside: back ? room : 0
    Behavior on aside { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
    Press {
        objectName: "bar-back"
        x: Math.max(10, bar.edge - 46); width: 36; height: 36; anchors.verticalCenter: parent.verticalCenter
        visible: opacity > 0; enabled: bar.back
        opacity: bar.back ? 1 : 0
        tip: "返回"; focusPolicy: Qt.TabFocus
        background: Rectangle { radius: 18; color: parent.hot ? "#33ffffff" : "#7a10131a"; border { width: 1; color: "#1fffffff" } Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
        contentItem: Item { Icon { anchors.centerIn: parent; width: 16; height: 16; name: "return" } }
        onClicked: bar.backWanted()
    }
    Row {
        id: left
        x: bar.edge; height: parent.height
        spacing: 11
        visible: !bar.back || Theme.width >= 400                      // else the way back takes its place: the buttons begin right beside it
        transform: Translate { x: bar.aside }
        Picture { width: 30; height: 30; anchors.verticalCenter: parent.verticalCenter; source: "qrc:/web-client/extension/home-art/tigerest.png"; contain: true; fade: 0 }
        Label { visible: Theme.width > 900; text: "Tigerest"; height: parent.height; font.pixelSize: Theme.size.brand; font.letterSpacing: -.65; weight: Font.Bold }
    }
    Item {
        id: links
        x: left.x + left.width + Math.round(Theme.scaled(18, 2.8, 58)); height: parent.height
        width: row.width
        visible: !Theme.narrow
        transform: Translate { x: bar.aside }
        Row {
            id: row
            height: parent.height
            Repeater {
                id: cells
                model: bar.links
                Press {
                    id: link
                    required property var modelData
                    readonly property bool on: modelData.go === bar.current
                    objectName: "bar-" + modelData.go
                    height: row.height; implicitWidth: words.implicitWidth + 28; radius: 8; ring: false; give: .95; focusPolicy: Qt.TabFocus
                    text: modelData.text
                    Accessible.role: Accessible.Link
                    contentItem: Item {
                        Label { id: words; anchors.centerIn: parent; text: link.text; font.pixelSize: 15; weight: link.on ? Font.DemiBold : Font.Medium; color: link.on || link.hot ? Theme.text : Theme.link; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        FocusRing { anchors.margins: 14; target: link }
                    }
                    onClicked: bar.go(modelData.go, link)
                }
            }
        }
        Rectangle {
            id: mark
            readonly property Item on: { const at = bar.links.findIndex(one => one.go === bar.current); return at >= 0 && at < cells.count ? cells.itemAt(at) : null }
            property real last: 0
            property bool placed: false
            onOnChanged: if (on) { last = Qt.binding(() => on ? on.x + on.width / 2 - 10 : last); Qt.callLater(() => mark.placed = true) }
            x: last; anchors { bottom: parent.bottom; bottomMargin: Theme.bar / 2 - 23 }
            width: 20; height: 3; radius: 1.5; color: Theme.accent
            opacity: on ? 1 : 0
            Behavior on x { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.slide } } }
            Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
        }
    }
    BarTools { id: tools; anchors { right: parent.right; rightMargin: bar.edge; verticalCenter: parent.verticalCenter } handled: bar.handled }
}
