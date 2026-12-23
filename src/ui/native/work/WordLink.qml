import QtQuick
import "../kit"

// Words that lead somewhere, in the middle of a line.
Press {
    id: link
    property real letter: Theme.size.facts
    property int weight: Font.Medium
    property color ink: "#e3e6ee"
    property color inkHot: Theme.text
    radius: 5; give: .97
    implicitWidth: words.implicitWidth; implicitHeight: Math.round(letter * 1.7)
    Accessible.role: Accessible.Link
    contentItem: Item {
        Label {
            id: words
            anchors.verticalCenter: parent.verticalCenter
            width: link.width
            text: link.text; font.pixelSize: link.letter; weight: link.weight
            color: link.hot ? link.inkHot : link.ink
            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
        }
        // The line under it grows from the left.
        Rectangle {
            anchors.top: words.bottom; anchors.topMargin: -2
            width: words.width; height: 1; color: Theme.fade(link.inkHot, .7)
            transform: Scale { xScale: link.hot ? 1 : 0; Behavior on xScale { NumberAnimation { duration: Theme.time(260, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
        }
    }
}
