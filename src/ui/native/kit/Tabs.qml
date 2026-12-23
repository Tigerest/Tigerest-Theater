import QtQuick

// Headings of which one is open, with a line that slides to it. items: [{id, text, count?}]
FocusScope {
    id: tabs
    property var items: []
    property string current
    property real letter: Theme.size.tab
    property real gap: Math.round(letter * 1.7)
    property bool underline: true                  // the thin line under all of them
    signal chosen(string id)
    readonly property int at: Math.max(0, items.findIndex(one => one.id === current))

    implicitWidth: row.implicitWidth; implicitHeight: Math.round(letter * 2.7)
    Accessible.role: Accessible.PageTabList
    function step(by) {
        const to = Math.max(0, Math.min(items.length - 1, at + by));
        if (to === at) return;
        chosen(items[to].id);
        const next = cells.itemAt(to);
        if (next) next.forceActiveFocus(Qt.TabFocusReason);
    }
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)

    Row {
        id: row
        height: parent.height
        spacing: tabs.gap
        Repeater {
            id: cells
            model: tabs.items
            Press {
                id: tab
                required property var modelData
                required property int index
                readonly property bool on: index === tabs.at
                objectName: "tab-" + modelData.id
                height: row.height; implicitWidth: line.implicitWidth; radius: 6; give: .97
                text: modelData.text
                Accessible.role: Accessible.PageTab
                Accessible.selected: on
                onClicked: tabs.chosen(modelData.id)
                contentItem: Item {
                    Row {
                        id: line
                        height: parent.height
                        spacing: 7
                        Label { text: tab.text; font.pixelSize: tabs.letter; weight: tab.on ? Font.Bold : Font.Medium; color: tab.on ? Theme.text : tab.hot ? Theme.link : Theme.muted; height: parent.height; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        Label { visible: tab.modelData.count !== undefined && String(tab.modelData.count).length > 0; text: visible ? tab.modelData.count : ""; font.pixelSize: Math.round(tabs.letter * .76); color: Theme.muted; height: parent.height }
                    }
                }
            }
        }
    }
    Rectangle { visible: tabs.underline; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.hairline }
    Rectangle {
        id: mark
        readonly property Item on: cells.count > tabs.at ? cells.itemAt(tabs.at) : null
        property bool placed: false
        anchors.bottom: parent.bottom
        x: on ? on.x : 0; width: on ? on.width : 0; height: 3; radius: 1.5
        color: Theme.accent
        onOnChanged: if (on) Qt.callLater(() => mark.placed = true)
        Behavior on x { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.slide } } }
        Behavior on width { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.slide } } }
    }
}
