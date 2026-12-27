import QtQuick
import Tigerest.Native

// The links of the bar in a window as narrow as a phone. The pages leave Theme.foot free for them.
Item {
    id: tabs
    property TopBar bar: null
    height: Theme.foot
    Accessible.role: Accessible.ToolBar

    Rectangle { anchors { fill: parent; leftMargin: -Theme.overLeft; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } color: "#f5161a23" }
    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = false }          // not what is under it
    Rectangle { width: parent.width; height: 1; color: "#10ffffff" }
    Row {
        anchors { fill: parent; leftMargin: Theme.homeEdge; rightMargin: Theme.homeEdge }
        Repeater {
            id: cells
            model: tabs.bar ? tabs.bar.links : []
            Press {
                id: link
                required property var modelData
                readonly property bool on: !!tabs.bar && modelData.go === tabs.bar.current
                objectName: "foot-" + modelData.go
                width: parent.width / Math.max(1, cells.count); height: parent.height; radius: 10; give: .94; focusPolicy: Qt.TabFocus
                text: modelData.text
                Accessible.role: Accessible.Link
                contentItem: Item {
                    Column {
                        anchors.centerIn: parent; spacing: 4
                        Icon { width: 21; height: 21; anchors.horizontalCenter: parent.horizontalCenter; name: ({home: "home", library: "library", schedule: "calendar", favorites: "heart"})[link.modelData.go]; color: words.color }
                        Label { id: words; anchors.horizontalCenter: parent.horizontalCenter; text: link.text; font.pixelSize: 12; color: link.on ? Theme.accent : link.hot ? Theme.text : Theme.muted; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                    }
                }
                onClicked: tabs.bar.go(modelData.go, link)
            }
        }
    }
}
