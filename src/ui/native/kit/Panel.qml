import QtQuick
import Tigerest.Native

// A plate that lies over the page: a filter panel, a card of its own.
Item {
    id: panel
    property alias color: plate.color
    property alias radius: plate.radius
    property alias line: plate.line
    property bool raised: true                     // with a shadow
    default property alias content: inside.data
    Picture {
        id: plate
        anchors.fill: parent
        radius: Theme.radius.dialog
        color: Theme.panel; line: "#14ffffff"
        shadow: panel.raised ? "#66000000" : "#00000000"; shadowBlur: 40; shadowAt: Qt.point(0, 14)
    }
    Item { id: inside; anchors.fill: parent }
}
