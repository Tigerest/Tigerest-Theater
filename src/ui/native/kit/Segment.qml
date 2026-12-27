import QtQuick
import Tigerest.Native

// A few ways to look at the same thing, one of them on: posters or list. items: [{id, glyph?, text?, tip}]
Rectangle {
    id: segment
    property var items: []
    property string current
    property real cell: 34
    signal chosen(string id)
    readonly property int at: items.findIndex(one => one.id === current)
    property int made: 0                           // a page that is made in advance has the number of them before it has them

    implicitWidth: row.implicitWidth + 6; implicitHeight: 38
    radius: Theme.radius.item; color: "#12ffffff"
    Accessible.role: Accessible.Grouping
    Rectangle {
        readonly property Item on: segment.made && segment.at >= 0 && segment.at < cells.count ? cells.itemAt(segment.at) : null
        y: 3; height: parent.height - 6; x: on ? 3 + on.x : 3; width: on ? on.width : 0
        radius: 8; color: "#24ffffff"
        visible: on !== null
        Behavior on x { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
    }
    Row {
        id: row
        x: 3; y: 3
        Repeater {
            id: cells
            model: segment.items
            onItemAdded: ++segment.made
            Press {
                id: cell
                required property var modelData
                required property int index
                readonly property bool on: modelData.id === segment.current
                objectName: "segment-" + modelData.id
                width: modelData.text ? words.implicitWidth + 26 : segment.cell; height: segment.height - 6; radius: 8
                reach: [index ? 0 : 7, 6, index < segment.items.length - 1 ? 0 : 7, 6]
                tip: modelData.tip || ""; text: modelData.text || ""
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                onClicked: segment.chosen(modelData.id)
                contentItem: Item {
                    Icon { visible: !cell.modelData.text; anchors.centerIn: parent; width: 17; height: 17; name: cell.modelData.glyph || ""; color: cell.on ? Theme.text : cell.hot ? Theme.link : Theme.faint; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                    Label { id: words; visible: !!cell.modelData.text; anchors.centerIn: parent; text: cell.modelData.text || ""; font.pixelSize: Theme.size.small; color: cell.on ? Theme.text : cell.hot ? Theme.link : Theme.muted }
                }
            }
        }
    }
}
