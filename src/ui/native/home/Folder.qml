import QtQuick
import QtQuick.Templates as T
import Tigerest.Native
import "../kit"

// The banner of a library. Under the pointer its picture comes closer and a light runs over it once; it can
// be pulled to another place.
T.AbstractButton {
    id: folder
    property var modelData: ({})
    property int index: 0
    property Item host: null                       // Folders
    readonly property var own: host ? host.banners[modelData.id] || null : null         // a picture of the viewer's own
    readonly property bool marked: host !== null && host.marked === modelData.id
    readonly property bool hot: enabled && !Ui.busy && ((hovered && !Kit.touchInput) || visualFocus)
    readonly property alias picture: art
    readonly property real worded: words.x + arrow.x + arrow.width * .7          // as far as the words and their arrow go
    readonly property bool pulled: held_
    property bool previewOnly: false

    objectName: "folder-" + modelData.id
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    z: pulled || settle.running ? 6 : hot ? 2 : 0
    Accessible.role: Accessible.Button
    Accessible.name: modelData.label || modelData.name || ""
    Keys.onReturnPressed: event => { if (event.isAutoRepeat) return; swallows = false; click() }
    Keys.onEnterPressed: event => { if (event.isAutoRepeat) return; swallows = false; click() }
    Keys.onMenuPressed: if (host) host.edit(modelData.id)
    Keys.onPressed: event => { if (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier && host) { host.edit(modelData.id); event.accepted = true } }
    // The pointer by itself, see ShelfCover.qml. The keyboard goes as well.
    readonly property bool pointed: hot && hovered && !Kit.touchInput
    onPointedChanged: if (host) host.look(modelData.id, pointed)
    onHotChanged: if (hot) sweeps.restart(); else if (host) host.look(modelData.id, false)
    // The keyboard came here. Not when only the ring is shown again, see ShelfCover.qml.
    onIndexChanged: if (host && activeFocus) host.reached(index)
    onActiveFocusChanged: if (host && activeFocus) { host.reached(index); if (visualFocus) host.look(modelData.id, true, true) }
    // Snapshot the ring before a delayed preview or a hover synthesized
    // during this touch can turn a first tap into an activation.
    onPressed: { previewOnly = Kit.touchInput && !(marked && host.lit); swallows = false }
    onClicked: if (host && !swallows) host.pressed(modelData.id, previewOnly)
    Connections {                                  // see HeldMenu.qml
        target: Kit.touchInput ? folder : null
        function onPressAndHold() {
            if (!folder.host || folder.host.passing || Ui.busy) return;
            folder.swallows = true;
            folder.host.actions(folder, folder.modelData);
        }
    }

    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
        acceptedButtons: Qt.RightButton
        onTapped: if (!Kit.touchInput && folder.host) folder.host.edit(folder.modelData.id)
    }

    // ---- Pulled to another place: it stays under the pointer while the others make room
    // (The button keeps the pointer, this only looks on: so nothing has to be taken from it.)
    PointHandler {
        id: pull
        property point grip                        // of the pointer, in the banner
        property point began                       // in the window
        acceptedDevices: Kit.mac ? PointerDevice.Mouse | PointerDevice.TouchPad : PointerDevice.Mouse       // one device there, which is called either
        acceptedButtons: Qt.LeftButton
        enabled: folder.host !== null && folder.host.movable
        onActiveChanged: {
            if (active) { began = point.scenePosition; grip = point.position; folder.swallows = false }
            else if (folder.held_) { folder.letGo(); folder.host.dropped() }
        }
        onPointChanged: {
            if (!active) return;
            const x = point.scenePosition.x, y = point.scenePosition.y;
            if (!folder.held_) {
                if (folder.swallows || Math.hypot(x - began.x, y - began.y) < 7) return;
                folder.swallows = true;
                settle.stop();
                folder.host.pulls(folder.modelData.id, folder);
            }
            const at = folder.host.list.mapFromItem(null, x, y);
            folder.pulledTo = Qt.point(at.x - grip.x, at.y - grip.y);
            folder.host.pulledOver(folder.pulledTo);
        }
    }
    property bool swallows: false                  // the button's click at the end of a pull is none
    function letGo() { if (!held_) return; restX = offX; restY = offY; held_ = false; settle.restart() }
    property bool held_: false
    property point pulledTo                        // where it should be, in the list
    property real restX: 0                         // of the way back into its place
    property real restY: 0
    readonly property real offX: held_ ? pulledTo.x - parent.x : restX
    readonly property real offY: held_ ? pulledTo.y - parent.y : restY
    ParallelAnimation {
        id: settle
        NumberAnimation { target: folder; property: "restX"; to: 0; duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
        NumberAnimation { target: folder; property: "restY"; to: 0; duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
    }

    property real lift: hot || pulled ? 1 : 0
    property real closer: hot || pulled ? 1 : 0
    property real sweep: 1                         // of the light
    property real held: pulled ? 1 : 0
    readonly property real px: over.hovered ? Math.max(-1, Math.min(1, over.point.position.x / width * 2 - 1)) : 0
    readonly property real py: over.hovered ? Math.max(-1, Math.min(1, over.point.position.y / height * 2 - 1)) : 0
    Behavior on lift { NumberAnimation { duration: Theme.time(Theme.hover); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
    Behavior on closer { NumberAnimation { duration: Theme.time(folder.hot ? 900 : 480, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
    Behavior on held { NumberAnimation { duration: Theme.time(200, "move"); easing.type: Easing.OutCubic } }
    NumberAnimation { id: sweeps; target: folder; property: "sweep"; from: 0; to: 1; duration: Theme.time(820, "play"); easing.type: Easing.InOutSine }

    background: null
    contentItem: Item {
        Item {
            id: body
            x: folder.offX; y: folder.offY
            width: folder.width; height: folder.height
            scale: (folder.down && !folder.swallows ? .975 : 1) * (1 + .045 * folder.held)
            Behavior on scale { enabled: !folder.pulled && folder.held === 0; NumberAnimation { duration: Theme.time(folder.down ? 90 : 300, "move"); easing { type: Easing.OutBack; overshoot: folder.down ? 0 : 2 } } }
            Picture {
                id: art
                anchors.fill: parent
                radius: Theme.narrow ? 11 : 14
                color: "#171b24"; line: "#16ffffff"; topLight: .05
                source: folder.own ? folder.own.picture : folder.modelData.art ? "qrc:/web-client/extension/home-art/" + folder.modelData.art + ".png" : ""
                focusPoint: folder.own ? Qt.point(folder.own.x / 100, folder.own.y / 100) : folder.modelData.focus ? Qt.point(aside(folder.modelData.focus[0] / 100), folder.modelData.focus[1] / 100) : Qt.point(.73, .5)
                // The photos of 我的收藏 begin at .53 of the picture. On a short card they give way, or the arrow would lie on their edge.
                function aside(x) {
                    const seen = aspect > 0 ? width / Math.max(1, height) / aspect : 1;       // how much of its width is in sight
                    return folder.modelData.art !== "favorites" || seen >= 1 ? x : Math.max(0, Math.min(x, (.53 - (folder.worded / width + .015) * seen) / (1 - seen)));
                }
                zoom: 1.001 + .07 * folder.closer
                brightness: 1 + .06 * folder.lift
                mipmap: true
                shadow: Qt.rgba(0, 0, 0, .24 + .3 * folder.lift + .2 * folder.held); shadowBlur: 18 + 22 * folder.lift + 20 * folder.held; shadowAt: Qt.point(0, 5 + 8 * folder.lift + 12 * folder.held)
                shadeLeftColor: "#0d101f"
                // As far as the name goes, and a little on.
                readonly property real named: Math.min(1, .08 + (name.width + 34) / Math.max(1, folder.width))
                shadeLeft: folder.own ? Qt.vector4d(.66, Math.max(.34, named), .56, Math.max(.82, named + .3)) : Qt.vector4d(.68, Math.max(.43, named), .3 + .25 * Math.min(1, Math.max(0, named - .43) * 4), Math.max(.8, named + .3))
                // The light runs from the left to where the pointer is, and stays there, fainter.
                gloss: Theme.full ? Math.max(.7 * Math.sin(Math.PI * folder.sweep), .24 * folder.lift * folder.sweep) : 0
                glossAt: Qt.point(-1.5 + (folder.px + 1.5 + 2.2 * Math.sin(Math.PI * folder.sweep)) * folder.sweep, -.3 + (folder.py + .3) * folder.sweep)
            }
            Row {
                id: words
                anchors { left: parent.left; leftMargin: Math.round(parent.width * .08); verticalCenter: parent.verticalCenter }
                spacing: 3
                Label {
                    id: name
                    width: Math.min(implicitWidth, body.width * .84 - 30)
                    text: folder.modelData.name || ""
                    readonly property real size: Theme.narrow ? Math.round(Math.max(14, Math.min(Theme.width * .04, 18))) : Theme.size.folder
                    font { pixelSize: size; letterSpacing: size * .025 }
                    weight: Font.Bold
                    transform: Translate { x: 3 * folder.lift }
                }
                Icon {
                    id: arrow
                    width: Math.round(name.font.pixelSize * .95); height: width; anchors { verticalCenter: parent.verticalCenter; verticalCenterOffset: 1 }
                    name: "next"; color: folder.hot || folder.marked ? Theme.accent : "#ccf6f8fc"
                    transform: Translate { x: 9 * folder.lift }
                    Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
                }
            }
        }
    }
}
