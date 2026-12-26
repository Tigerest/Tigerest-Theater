import QtQuick
import QtQuick.Templates as T
import Tigerest.Native
import "../kit"

// Somebody who took part: the face in a circle, name and part below.
T.AbstractButton {
    id: card
    property var modelData
    property int index: -1
    property var block
    property bool away: false
    readonly property var row: modelData || ({})
    // One person can have two roles on this page.
    readonly property string previewKey: "person-" + (row.key || row.id || index)
    readonly property bool preview: block.page.touchKey === previewKey
    readonly property bool hot: enabled && !Ui.busy && (preview || (!Kit.touchInput && hovered) || visualFocus)
    signal menuWanted(point at)

    objectName: "person-" + (row.id || "")
    hoverEnabled: true
    focusPolicy: block.at === index || activeFocus ? Qt.StrongFocus : Qt.ClickFocus
    onActiveFocusChanged: if (activeFocus) block.at = index
    Accessible.role: Accessible.Button
    Accessible.name: [row.name, row.note].filter(Boolean).join("，")
    onClicked: if (block.page.confirmCard(previewKey, preview)) block.page.openPerson(row)
    onPressAndHold: if (Kit.touchInput) menuWanted(Qt.point(pressX, pressY))
    onMenuWanted: at => block.page.menuFor(card, row.id, at)
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onMenuPressed: menuWanted(Qt.point(width / 2, face.height / 2))
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus; acceptedButtons: Qt.RightButton; onTapped: point => card.menuWanted(point.position) }

    property real lifted: hot ? 1 : 0
    Behavior on lifted { NumberAnimation { duration: Theme.time(Theme.hover, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
    background: null
    contentItem: Item {
        Picture {
            id: face
            width: card.block.face; height: width; radius: width / 2
            anchors.horizontalCenter: parent.horizontalCenter
            y: -4 * card.lifted; scale: card.down ? .97 : 1
            source: card.row.picture || ""
            focusPoint: Qt.point(.5, .22); zoom: 1 + .07 * card.lifted
            color: "#2b3342"; colorTo: "#1a212d"; colorAngle: 160; line: "#1affffff"
            shadow: Qt.rgba(0, 0, 0, .2 + .35 * card.lifted); shadowBlur: 10 + 22 * card.lifted; shadowAt: Qt.point(0, 3 + 11 * card.lifted)
            ring: card.visualFocus || card.preview ? Theme.accent : "#00000000"; ringWidth: 2; ringGap: 3
            Label { visible: !face.ready; anchors.centerIn: parent; text: (card.row.name || "").slice(0, 1); font { family: Theme.serif; pixelSize: Math.round(face.width * .36) } weight: Font.DemiBold; color: "#59ffffff" }
        }
        Label { y: face.height + 12; width: parent.width; height: 21; text: card.row.name || ""; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 14; weight: Font.DemiBold; color: card.hot ? Theme.text : "#eef1f7" }
        Label { y: face.height + 34; width: parent.width; height: 19; text: card.row.note || ""; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 13; color: Theme.muted }
    }
}
