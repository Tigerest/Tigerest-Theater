import QtQuick
import QtQuick.Templates as T
import Tigerest.Native
import "../kit"

// One episode: its still with what is to be said of it, the title below, or beside it in the list. It is made
// often and used again, so it holds as little as it can; what is only there under the pointer is made then.
// The still zooms inside its frame and gives way to the pointer; nothing round it moves.
T.AbstractButton {
    id: card
    property var modelData                         // the id
    property int index: -1
    property var pane
    property bool away: false                      // its picture is flying between two pages
    property int again: 0
    readonly property var row: { again; return pane.rowOf(modelData) }
    readonly property bool list: pane.list
    readonly property bool small: pane.stillWidth < 200
    readonly property bool gone: row.kind === "missing" || row.kind === "unaired"
    readonly property bool preview: pane.page.touchKey === objectName
    readonly property bool marked: preview || (!!row.current && !pane.page.touchKey)
    readonly property bool hot: enabled && !Ui.busy && (preview || (!Kit.touchInput && hovered) || visualFocus)
    property alias picture: still
    signal menuWanted(point at)

    width: 200; height: 160
    z: hot ? 2 : 0
    hoverEnabled: true
    // The grid is one stop of the Tab key; the arrows go on from there.
    focusPolicy: pane.at === index || activeFocus ? Qt.StrongFocus : Qt.ClickFocus
    objectName: "episode-" + (row.id || "")
    Accessible.role: Accessible.Button
    Accessible.name: row.say || ""
    onClicked: if (pane.page.confirmCard(objectName, marked)) pane.open(card)
    onPressAndHold: if (Kit.touchInput) menuWanted(Qt.point(pressX, pressY))
    onMenuWanted: at => pane.menuOf(card, at)
    onActiveFocusChanged: if (activeFocus) pane.at = index
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onMenuPressed: menuWanted(Qt.point(still.x + still.width / 2, still.y + still.height / 2))
    Keys.onPressed: event => { if (event.key === Qt.Key_P && row.play && !event.modifiers) { pane.play(card); event.accepted = true } }

    // Watched just now, not merely another row in this place.
    property string was: ""
    property bool wasSeen: false
    onRowChanged: { if (was === row.id && row.seen && !wasSeen && Theme.full && !Ui.busy) cheer.restart(); was = row.id || ""; wasSeen = row.seen === true }

    property real lifted: hot ? 1 : 0
    property real leanX: hot && over.hovered && Theme.full ? Math.max(-1, Math.min(1, (over.point.position.x - still.x) / still.width * 2 - 1)) : 0
    property real leanY: hot && over.hovered && Theme.full ? Math.max(-1, Math.min(1, (over.point.position.y - still.y) / still.height * 2 - 1)) : 0
    Behavior on lifted { NumberAnimation { duration: Theme.time(card.lifted > .5 && !card.hot ? 320 : Theme.hover, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
    Behavior on leanX { NumberAnimation { duration: Theme.time(180, "move"); easing.type: Easing.OutCubic } }
    Behavior on leanY { NumberAnimation { duration: Theme.time(180, "move"); easing.type: Easing.OutCubic } }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus; acceptedButtons: Qt.RightButton; onTapped: point => card.menuWanted(point.position) }

    // From the grid to the list and back the still grows from the size it had.
    property real grows: 1
    NumberAnimation { id: growing; target: card; property: "grows"; to: 1; duration: Theme.time(Theme.flow, "move"); easing.type: Easing.OutQuint }
    Connections {
        target: card.pane
        function onTouched(some) { if (!some || some.includes(card.modelData)) ++card.again }
        function onRelaid(before) { if (Theme.motion === 2 || !(before > 0)) return; card.grows = before / card.pane.stillWidth; growing.restart() }
    }

    background: null
    contentItem: Item {
        Rectangle { visible: card.list && opacity > 0; anchors { fill: parent; leftMargin: -10; rightMargin: -10 } radius: 14; color: "#ffffff"; opacity: .055 * card.lifted }
        Rectangle { visible: card.list; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: -card.pane.gapY / 2 } height: 1; color: "#12ffffff" }
        Item {
            id: body
            y: card.list ? 10 : 0
            width: card.pane.stillWidth; height: card.pane.stillHeight
            scale: card.grows * (card.down ? .985 : 1); transformOrigin: card.grows !== 1 ? Item.TopLeft : Item.Center
            Picture {
                id: still
                anchors.fill: parent
                source: card.row.picture || ""
                away: card.away
                radius: Theme.radius.cover
                color: "#29303e"; colorTo: "#18202b"; colorAngle: 140; line: "#12ffffff"
                zoom: 1 + .065 * card.lifted; shift: Qt.point(card.leanX * .014 * card.lifted, card.leanY * .014 * card.lifted)
                brightness: (card.gone ? .5 : 1) * (1 - .16 * card.lifted * (card.row.play ? 1 : 0)); saturation: card.gone ? .35 : 1
                shadow: Qt.rgba(0, 0, 0, .22 + .4 * card.lifted); shadowBlur: 12 + 26 * card.lifted; shadowAt: Qt.point(0, 4 + 10 * card.lifted)
                progress: card.row.percent > 0 ? Math.min(1, card.row.percent / 100) : -1; progressHeight: 4; progressFrom: Theme.accentDeep; progressTo: Theme.accentHi
                ring: card.visualFocus || card.marked ? Theme.accent : "#00000000"; ringWidth: 2; ringGap: 2
            }
            Item {
                anchors.fill: parent
                visible: !card.away
                // Spoilers are held back: no picture, no title.
                Loader { active: card.row.hidden === true; anchors.centerIn: parent; opacity: 1 - card.lifted; sourceComponent: Icon { width: 30; height: 30; name: "hidden"; color: "#66ffffff" } }
                Row {
                    layoutDirection: Qt.RightToLeft; spacing: 6
                    anchors { right: parent.right; bottom: parent.bottom; margins: 8; bottomMargin: card.row.percent > 0 ? 11 : 8 }
                    Rectangle {
                        visible: time.text.length > 0 && !card.small
                        width: time.implicitWidth + 14; height: 22; radius: 6; color: "#cc10131a"
                        Label { id: time; anchors.centerIn: parent; text: card.row.time || ""; font.pixelSize: 12; weight: Font.DemiBold }
                    }
                    Rectangle {
                        readonly property bool next: !card.row.badge && card.row.next === true
                        visible: words.text.length > 0
                        width: words.implicitWidth + 14; height: 22; radius: 6; color: card.row.current ? Theme.accent : "#cc10131a"
                        Label { id: words; anchors.centerIn: parent; text: card.row.badge || (parent.next ? "接着看" : ""); font.pixelSize: 12; weight: Font.Bold; color: card.row.current ? Theme.ink : Theme.accentHi }
                    }
                }
                Rectangle {
                    id: tick
                    visible: card.row.seen === true
                    x: 9; y: 9; width: 24; height: 24; radius: 12; color: "#cc10131a"
                    Icon { id: sign; anchors.centerIn: parent; name: "check"; width: 15; height: 15; color: Theme.text }
                }
                Loader {
                    id: ring
                    active: cheer.running
                    x: tick.x; y: tick.y
                    sourceComponent: Rectangle { width: 24; height: 24; radius: 12; color: "transparent"; border { width: 2; color: Theme.accent } }
                }
                SequentialAnimation {
                    id: cheer
                    ParallelAnimation {
                        NumberAnimation { target: tick; property: "scale"; from: 0; to: 1; duration: 460; easing { type: Easing.OutBack; overshoot: 2.6 } }
                        NumberAnimation { target: sign; property: "rotation"; from: -50; to: 0; duration: 460; easing.type: Easing.OutBack }
                        NumberAnimation { target: ring; property: "scale"; from: .8; to: 2.4; duration: 620; easing.type: Easing.OutCubic }
                        NumberAnimation { target: ring; property: "opacity"; from: 1; to: 0; duration: 620; easing.type: Easing.OutQuad }
                    }
                    onStopped: { tick.scale = 1; sign.rotation = 0 }
                }
                Loader {
                    active: card.lifted > .01 && !!card.row.play
                    // On touch the second tap at the centre still opens the
                    // episode. Only the explicit play button starts playback.
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: card.preview ? (parent.width - width) / 2 - 6 : 0
                    anchors.verticalCenterOffset: card.preview ? (height - parent.height) / 2 + 6 : 0
                    opacity: card.lifted; scale: .7 + .3 * card.lifted
                    sourceComponent: Press {
                        objectName: "play-" + card.row.id
                        enabled: card.hot
                        width: card.small ? 42 : 52; height: width; focusPolicy: Qt.NoFocus; tip: (card.row.percent > 0 ? "继续播放" : "播放") + (card.row.number ? "第 " + card.row.number + " 集" : "")
                        background: Rectangle { radius: width / 2; color: parent.hovered ? Theme.play : "#d910131a"; border { width: parent.hovered ? 0 : 1; color: "#33ffffff" } Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        contentItem: Item {
                            Icon { visible: !spin.visible; anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; width: 26; height: 26; name: "play"; color: parent.parent.hovered ? Theme.playInk : Theme.text }
                            Spinner { id: spin; anchors.centerIn: parent; running: card.pane.page.waiting === card.row.id; color: parent.parent.hovered ? Theme.playInk : Theme.text }
                        }
                        onClicked: card.pane.play(card)
                    }
                }
            }
        }
        // Below the still, or beside it
        Item {
            id: said
            readonly property real letter: card.pane.letter
            x: card.list ? body.x + body.width + 22 : 0; y: card.list ? Math.round((parent.height - height) / 2) : body.height + 11
            width: parent.width - x - (card.list ? 20 : 0); height: state.y + state.height + (about.visible ? about.height + 6 : 0)
            Label { id: number; elide: Text.ElideNone; text: card.row.number || ""; width: implicitWidth > 0 ? implicitWidth + Math.round(said.letter * .6) : 0; height: Math.round(said.letter * 1.45); font.pixelSize: Math.round(said.letter * .93); weight: Font.Medium; color: "#97a4bb" }
            Label { id: title; x: number.width; width: parent.width - x; height: number.height; text: card.row.title || ""; font.pixelSize: said.letter; weight: Font.DemiBold; color: card.row.current ? Theme.accentHi : card.gone ? Theme.muted : "#f5f7fc" }
            Label { id: state; y: number.height + 2; width: parent.width; height: 20; text: (card.list || card.lifted > .5) && card.row.detail ? card.row.detail : card.row.state || ""; font.pixelSize: 13; color: card.row.kind === "begun" ? Theme.link : Theme.muted }
            Label {
                id: about
                visible: card.list && text.length > 0
                y: state.y + state.height + 6; width: Math.min(parent.width, 900)
                height: Math.min(implicitHeight, 2 * 22)
                text: card.list ? card.row.overview || "" : ""; font.pixelSize: 14; leading: 1.6; color: "#acb7c8"; wrapMode: Text.Wrap; maximumLineCount: 2; verticalAlignment: Text.AlignTop
            }
        }
    }
}
