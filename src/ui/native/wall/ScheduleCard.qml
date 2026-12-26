import QtQuick
import Tigerest.Native
import "../kit"

// A work of the week: when it is on, what it is, and whether it is here. What the library does not
// have is grey and dark until the pointer comes, and opens nothing.
Item {
    id: card
    property var modelData: ({})                   // an entry of wall.schedule with key and at
    property int index: -1
    property Item week
    property int day: -1
    property bool away: false                      // its picture is flying
    readonly property alias picture: art
    readonly property bool absent: !modelData.id
    readonly property bool here: week.here === modelData.key
    readonly property bool hot: !Kit.touchInput && over.hovered && !week.busy && !week.moving
    readonly property bool ringed: here && (week.keyed || Kit.touchInput)
    readonly property bool lit: hot || ringed
    readonly property var when: String(modelData.time || "").split(" · ")
    readonly property bool clocked: /^\d+:\d+$/.test(when[0])
    readonly property var state_: modelData.state || ["", ""]
    readonly property color tone: state_[0] === "in" ? Theme.green : state_[0] === "new" ? "#ff8f97" : state_[0] === "wait" ? Theme.accent : Theme.faint
    property real lift: lit ? 1 : 0
    property real below: week.lineAfter(this) ? week.lineRoom : 0     // room for the line of the present time
    objectName: "entry-" + (modelData.id || modelData.subject || modelData.title)
    z: lit ? 2 : 0
    transform: Translate { y: card.below }
    scale: press.pressed && card.hot ? .98 : 1
    Accessible.role: Accessible.ListItem
    Accessible.name: modelData.title || ""
    Accessible.description: [modelData.time, state_[1], modelData.mine ? "在追" : ""].filter(Boolean).join("，")
    Accessible.focused: here
    Accessible.onPressAction: week.press(modelData)
    Behavior on lift { NumberAnimation { duration: Theme.time(Theme.hover, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
    Behavior on below { enabled: card.week.settled; NumberAnimation { duration: Theme.time(620, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
    Behavior on scale { NumberAnimation { duration: Theme.time(card.hot ? 110 : 260, "move"); easing { type: Easing.OutBack; overshoot: 1.6 } } }

    // Cards that pass each other do not show through.
    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.item; color: card.day === card.week.today ? "#1e1a16" : "#14171d"
        opacity: card.week.crossing ? 1 : 0; visible: opacity > 0
        Behavior on opacity { enabled: !card.week.crossing; NumberAnimation { duration: Theme.time(260) } }
    }
    // The ground and the words are drawn once into a picture of their own: a card that moves is two things to
    // draw then, not ten.
    Item {
        anchors.fill: parent
        layer.enabled: card.week.whole
        layer.smooth: true
        Rectangle {
            anchors.fill: parent
            radius: Theme.radius.item
            color: card.here ? Theme.fade(Theme.accent, card.lit ? .17 : .12) : card.lit ? "#20ffffff" : card.absent ? "#07ffffff" : "#0fffffff"
            border { width: 1; color: card.here ? Theme.fade(Theme.accent, .62) : card.lit ? "#26ffffff" : "#0affffff" }
            Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
            Behavior on border.color { ColorAnimation { duration: Theme.time(Theme.quick) } }
        }
        Item {
            id: words
            x: art.x + art.width + 11; y: 8; width: card.width - x - 9; height: card.height - 16
            Label { id: clock; visible: text.length > 0; text: card.clocked ? card.when[0] : ""; font.pixelSize: card.week.letter + 1; weight: Font.Bold; color: card.absent && !card.lit ? Theme.muted : Theme.accentHi; height: Math.round(font.pixelSize * 1.3) }
            Label { id: number; x: clock.visible ? clock.implicitWidth + 7 : 0; width: parent.width - x; anchors.baseline: clock.visible ? clock.baseline : undefined; text: card.clocked ? card.when[1] || "" : card.when[0]; font.pixelSize: card.week.letter - 1.5; color: card.absent && !card.lit ? Theme.faint : Theme.muted }
            Label {
                id: title
                readonly property real from: clock.visible ? clock.height + 1 : number.text.length ? number.implicitHeight + 1 : 0
                y: from; width: parent.width; height: implicitHeight
                text: card.modelData.title || ""; font.pixelSize: card.week.letter; weight: Font.DemiBold; leading: 1.32
                wrapMode: Text.Wrap; maximumLineCount: Math.max(1, Math.floor((words.height - from - state.height) / Math.round(card.week.letter * 1.32))); verticalAlignment: Text.AlignTop
                color: card.absent && !card.lit ? Theme.muted : card.here ? Theme.accentHi : Theme.text
                Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
            }
            Item {
                id: state
                visible: card.state_[1].length > 0
                anchors.bottom: parent.bottom; anchors.bottomMargin: -1
                width: parent.width; height: Math.round(card.week.letter * 1.35)
                Rectangle { id: dot; anchors.verticalCenter: parent.verticalCenter; width: 6; height: 6; radius: 3; color: card.tone }
                // The whole of it where there is room, else its last part, 还有 5 集没看, and without the time
                // that stands above.
                readonly property string last: card.state_[1].split(" · ").pop()
                TextMetrics { id: whole; text: card.state_[1]; font: said.font }
                TextMetrics { id: part; text: state.last; font: said.font }
                Label { id: said; x: 11; width: parent.width - x; height: parent.height; text: whole.advanceWidth <= width ? card.state_[1] : part.advanceWidth <= width ? state.last : state.last.replace(/ \d+:\d+ /, "").replace(/^(还有 |这周的)/, "").replace(/^更新至第 (\d+) 集$/, "更新至 $1"); font.pixelSize: card.week.letter - 1.5; color: card.state_[0] ? Theme.fade(card.tone, .95) : Theme.faint }
            }
        }
    }
    Picture {
        id: art
        x: 8; y: 8; width: card.week.pictureWidth; height: Math.round(width * 1.5)
        source: card.week.pictureOf(card.modelData)
        away: card.away
        radius: 5; line: "#1affffff"; color: "#29303e"; colorTo: "#18202b"; colorAngle: 140
        saturation: card.absent ? card.lift : 1
        brightness: card.absent ? .5 + .42 * card.lift : 1
        scale: 1 + .06 * card.lift
        shadow: Qt.rgba(0, 0, 0, .55 * card.lift); shadowBlur: 16; shadowAt: Qt.point(0, 6)
        Rectangle {
            visible: card.modelData.mine === true
            x: 4; y: 4; width: Math.ceil((mine.implicitWidth + 8) / 4) * 4; height: 16; radius: 4; color: Theme.accent
            layer.enabled: card.week.whole; layer.smooth: true
            Label { id: mine; anchors.centerIn: parent; text: "在追"; font.pixelSize: 10; weight: Font.Bold; color: Theme.ink }
        }
    }
    FocusRing { target: null; radius: Theme.radius.item + 3; around: 1; shown: card.ringed }

    HoverHandler {
        id: over
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: { if (hovered) card.week.rests(card, point.position); else card.week.leaves(card); if (!hovered) Ui.hideTip(card) }
        onPointChanged: if (hovered) card.week.rests(card, point.position)
    }
    TapHandler {
        id: press
        property bool selectOnly: false
        gesturePolicy: Kit.touchInput ? TapHandler.DragThreshold : TapHandler.ReleaseWithinBounds      // a finger that moves turns the page
        onPressedChanged: if (pressed) selectOnly = Kit.touchInput && !card.here
        onTapped: card.week.press(card.modelData, selectOnly)
        onLongPressed: if (Kit.touchInput) card.week.menu(card.modelData, card, point.position)
    }
    TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus; acceptedButtons: Qt.RightButton; onTapped: point => card.week.menu(card.modelData, card, point.position) }
    readonly property string tip: [title.truncated ? modelData.title : "", modelData.tip, said.text !== state_[1] || said.truncated ? state_[1] : "", modelData.mine ? week.mineTip : ""].filter(Boolean).join("\n")
    Timer { interval: 700; running: card.hot && card.tip.length > 0; onTriggered: Ui.showTip(card, card.tip) }
    Component.onDestruction: Ui.hideTip(card)
}
