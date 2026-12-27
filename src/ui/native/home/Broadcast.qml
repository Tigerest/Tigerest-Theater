import QtQuick
import Tigerest.Native
import "../kit"

// One broadcast of today: when, which, which episode and what became of it.
Press {
    id: line
    property var modelData: ({})
    property int index: 0
    property Item host: null                       // Today
    readonly property bool big: Theme.width >= 1750
    property bool away: false
    // Less of it is seen where the list goes on, above and below.
    property real edge: 0                          // how high the list is; 0: all of it is in sight
    property real offset: 0                        // how far it is scrolled
    readonly property real whole: edge > 0 && height > 0 && parent ? Math.max(0, Math.min(1, (edge + offset - parent.y) / height, (parent.y + height - offset) / height)) : 1
    eases: false; opacity: whole >= 1 ? 1 : Math.max(whole * .8, lift * .9)

    objectName: "today-" + modelData.key
    radius: 12; ring: false; give: .985
    text: modelData.title || ""
    tip: [name.truncated ? modelData.title : "", modelData.tip ? modelData.tip + " 播出" : ""].filter(Boolean).join(" · ")
    Accessible.name: modelData.label || modelData.title || ""
    readonly property bool highlighted: Kit.touchInput ? !!host && host.keys && host.at === index : hot
    property bool previewOnly: false
    onPressed: previewOnly = Kit.touchInput && !highlighted
    onClicked: {
        if (!host) return;
        if (previewOnly) host.selectLine(index, modelData.key);
        else host.opened(modelData, art);
    }
    // By a finger alone, and only where there is a work: with the mouse a line has no menu.
    HeldMenu { button: line.modelData.id ? line : null }
    onMenuWanted: at => { if (host && Kit.touchInput && modelData.id) host.menuWanted(modelData, line, at) }
    readonly property alias picture: art
    onHotChanged: if (host) host.look(index, hot, visualFocus)
    // The keys come to the line the pointer rests on: it is lit already.
    onVisualFocusChanged: if (host && hot && visualFocus) host.look(index, true, true)
    // The lines have changed places under it.
    onIndexChanged: { if (host && hot) host.look(index, true, visualFocus); if (host && activeFocus) host.reached(index) }
    // The pointer was on another line and has gone: the mark comes back to the one the keyboard is at.
    readonly property bool bare: host !== null && host.at < 0 && visualFocus
    onBareChanged: if (bare) Qt.callLater(() => { if (line.bare) line.host.look(line.index, true, true) })
    // Tab goes on past the edge, and the list with it. Not when only the ring is shown again, see ShelfCover.qml.
    onActiveFocusChanged: if (host && activeFocus) { host.reached(index); if (visualFocus) Qt.callLater(() => { if (line.visualFocus) line.host.focusLine(line.index) }) }

    contentItem: Item {
        Rectangle { visible: line.index > 0; width: parent.width; height: 1; color: "#10ffffff" }
        Label {
            id: time
            width: line.big ? 52 : 46; height: parent.height
            text: line.modelData.time || ""
            color: "#dbe1ec"; font { pixelSize: line.big ? 16 : 14; features: {"tnum": 1} } weight: Font.DemiBold
        }
        Picture {
            id: art
            x: time.width + line.gap; anchors.verticalCenter: parent.verticalCenter
            height: Math.round(Math.min(parent.height - 12, parent.height * .76)); width: Math.round(height * 5 / 7)
            source: line.modelData.poster || ""
            radius: 6; color: "#262c3a"; line: "#14ffffff"
            away: line.away
            shadow: Qt.rgba(0, 0, 0, line.lift * .5); shadowBlur: 14; shadowAt: Qt.point(0, 5)
            scale: 1 + .07 * line.lift
            mipmap: true
            Icon { visible: art.source.length === 0 || art.failed; anchors.centerIn: parent; width: 20; height: 20; name: "image"; color: Theme.faint }
        }
        Column {
            x: art.x + art.width + line.gap; anchors.verticalCenter: parent.verticalCenter
            width: arrow.x - x - 8
            spacing: 3
            Label { id: name; width: parent.width; text: line.modelData.title || ""; font.pixelSize: Theme.size.name; weight: Font.DemiBold; color: line.highlighted ? Theme.accent : Theme.text; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
            Row {
                spacing: line.modelData.number ? 10 : 0
                Label { id: number; text: line.modelData.number || ""; color: Theme.muted; font.pixelSize: line.big ? 14 : 12 }
                Label {
                    width: Math.min(implicitWidth, arrow.x - (art.x + art.width + line.gap) - 8 - number.width - parent.spacing)
                    text: line.modelData.state || ""; font.pixelSize: number.font.pixelSize
                    color: ({"new": "#ffabb6", "in": "#8ddbc0", "wait": Theme.accent})[line.modelData.tone] || Theme.muted
                }
            }
        }
        Icon {
            id: arrow
            x: parent.width - width - 2 + 4 * line.lift; anchors.verticalCenter: parent.verticalCenter
            width: 20; height: 20; name: "next"; color: line.highlighted ? Theme.accent : "#8c96aa"
        }
    }
    readonly property real gap: Math.round(Theme.scaled(10, 1, 20))
    property real lift: highlighted ? 1 : 0
    Behavior on lift { NumberAnimation { duration: Theme.time(Theme.hover); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
}
