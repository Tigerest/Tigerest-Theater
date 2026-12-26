import QtQuick
import Tigerest.Native
import "../kit"

// One option of a filter group with how many works it leaves. Used again for others while it scrolls.
Item {
    id: option
    property var modelData                         // "studio/12"
    property int index: -1
    property Item editor
    // Asked of its own group and not of the one that is shown: while it fades another one is.
    readonly property string group: String(modelData).split("/")[0]
    readonly property int at: editor.placeIn(modelData)
    readonly property var facet: editor.facets.find(one => one[0] === group) || null
    readonly property var says: facet && facet[7][at] || ["", "", ""]          // [value, label, hint?]
    readonly property string label: editor.word(group, says[1])
    readonly property bool chosen: ((editor.said.draft || {})[group] || []).includes(at)
    readonly property var last: ({})               // its number, for only those of the group that is shown are told
    readonly property int number: {
        const all = (editor.said.counts || {})[group];
        if (editor.browser && !all) return -1;
        if (all || last.of !== modelData) { last.of = modelData; last.number = all && all[at] || 0 }
        return last.number;
    }
    readonly property bool dry: number === 0 && !chosen
    readonly property bool here: editor.option === modelData && editor.optionKeys
    readonly property color front: chosen ? Theme.ink : over.hovered ? Theme.text : Theme.link
    objectName: "option-" + says[0]
    z: chosen ? 2 : 0                              // on its way to the front it passes over the others
    scale: tap.pressed ? .96 : dry ? .97 : 1
    opacity: dry ? .4 : 1
    Accessible.role: Accessible.CheckBox
    Accessible.name: label + (says[2] ? " " + says[2] : "")
    Accessible.description: number >= 0 ? number + " 部" : ""
    Accessible.checked: chosen
    Accessible.focused: here
    Accessible.onPressAction: editor.toggle(modelData)
    Behavior on scale { NumberAnimation { duration: Theme.time(tap.pressed ? 90 : 260, "move"); easing { type: Easing.OutBack; overshoot: 1.6 } } }
    Behavior on opacity { NumberAnimation { duration: Theme.time(260) } }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.item
        color: option.chosen ? (over.hovered ? Theme.accentHi : Theme.accent) : over.hovered ? "#343a45" : "#282d37"
        Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
    }
    Icon {
        x: 11; anchors.verticalCenter: parent.verticalCenter; width: 15; height: 15
        name: "check"; color: Theme.ink
        visible: opacity > 0; opacity: option.chosen ? 1 : 0
        scale: option.chosen ? 1 : .4
        Behavior on opacity { NumberAnimation { duration: Theme.time(140) } }
        Behavior on scale { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.OutBack; overshoot: 2.4 } } }
    }
    Item {
        anchors.fill: parent
        transform: Translate { x: option.chosen ? 20 : 0; Behavior on x { NumberAnimation { duration: Theme.time(280, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
        Label {
            id: name
            x: 13; height: parent.height; width: Math.min(implicitWidth, Math.max(0, count.x - x - 8 - (option.chosen ? 20 : 0) - (hint.visible ? hint.implicitWidth + 6 : 0)))
            text: option.label; color: option.front; font.pixelSize: option.editor.letter; weight: option.chosen ? Font.DemiBold : Font.Normal
        }
        Label { id: hint; visible: text.length > 0; x: name.x + name.width + 6; height: parent.height; text: option.says[2] || ""; color: Theme.fade(option.front, .6); font.pixelSize: option.editor.letter - 1 }
    }
    FilterNumber {
        id: count
        anchors { right: parent.right; rightMargin: 13; verticalCenter: parent.verticalCenter }
        visible: option.number >= 0; width: visible ? implicitWidth : 0
        value: Math.max(0, option.number); still: option.editor.turned
        color: Theme.fade(option.front, option.chosen ? .72 : .62); size: option.editor.letter - 1
    }
    FocusRing { target: null; radius: Theme.radius.item + 3; around: 1; shown: option.here }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: option.editor.toggle(option.modelData) }
    Timer { interval: 550; running: over.hovered && name.truncated && !Ui.busy; onTriggered: Ui.showTip(option, option.Accessible.name) }
    Connections { target: over; function onHoveredChanged() { if (!over.hovered) Ui.hideTip(option) } }
}
