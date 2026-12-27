import QtQuick
import "../kit"

// The parts of the page. One of them may be no part but a way to a drawer (the comments): it is never "on".
// They are made by their ids, so a count that comes later moves nothing and takes no focus away.
FocusScope {
    id: tabs
    property var items: []
    property string current
    property var ids: []
    property real letter: Theme.size.tab
    readonly property int at: ids.indexOf(current)
    readonly property alias mark: mark
    signal chosen(string id)
    implicitWidth: row.implicitWidth; implicitHeight: Math.round(letter * 2.9)
    Accessible.role: Accessible.PageTabList

    function item(id) { return items.find(one => one.id === id) || {id: id, text: ""} }
    function cell(id) { return cells.itemAt(ids.indexOf(id)) }
    function focusOn(at) { const one = cells.itemAt(at); if (one) one.forceActiveFocus(Qt.TabFocusReason); return one !== null }
    function step(by) {
        let from = -1;
        for (let one = 0; one < cells.count; ++one) if (cells.itemAt(one).activeFocus) from = one;
        if (from < 0) return false;
        const to = (from + by + ids.length) % ids.length;
        focusOn(to);
        if (!item(ids[to]).call) chosen(ids[to]);
        return true;
    }
    Keys.onLeftPressed: event => { event.accepted = step(-1) }
    Keys.onRightPressed: event => { event.accepted = step(1) }
    Keys.onPressed: event => {
        const to = event.key === Qt.Key_Home ? 0 : event.key === Qt.Key_End ? ids.length - 1 : -1;
        if (to < 0) return;
        focusOn(to); if (!item(ids[to]).call) chosen(ids[to]);
        event.accepted = true;
    }

    Row {
        id: row
        height: parent.height; spacing: Math.round(tabs.letter * 1.75)
        Repeater {
            id: cells
            model: tabs.ids
            Press {
                id: tab
                required property string modelData
                required property int index
                readonly property var what: tabs.item(modelData)
                readonly property bool on: modelData === tabs.current
                readonly property string number: what.count === undefined || what.count === null ? "" : String(what.count)
                objectName: "tab-" + modelData
                height: row.height; implicitWidth: words.implicitWidth + (count.text.length ? count.implicitWidth + 7 : 0); reach: [8, 0, 8, 0]; radius: 6; give: .97; ring: false
                text: what.text
                Accessible.role: what.call ? Accessible.Button : Accessible.PageTab
                Accessible.selected: on
                Accessible.description: number
                onClicked: tabs.chosen(modelData)
                contentItem: Item {
                    FocusRing { target: tab; anchors { leftMargin: -11; rightMargin: -11; topMargin: Math.round(tabs.letter * .38); bottomMargin: Math.round(tabs.letter * .38) } }
                    Label { id: words; height: parent.height; text: tab.text; font.pixelSize: tabs.letter; weight: tab.on ? Font.Bold : Font.Medium; color: tab.on ? Theme.text : tab.hot ? Theme.link : "#aab7cb"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                    Label { id: count; x: words.implicitWidth + 7; y: Math.round(tabs.letter * .1); height: parent.height; text: tab.number; font.pixelSize: Math.round(tabs.letter * .72); weight: Font.Medium; color: tab.on ? Theme.muted : Theme.faint }
                }
            }
        }
    }
    Rectangle {
        id: mark
        readonly property Item on: tabs.at >= 0 && tabs.at < cells.count ? cells.itemAt(tabs.at) : null
        property bool placed: false
        anchors.bottom: parent.bottom
        x: on ? on.x : 0; width: on ? on.width : 0; height: 3; radius: 1.5
        color: Theme.accent
        onOnChanged: if (on) Qt.callLater(() => mark.placed = true)
        Behavior on x { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.slide } } }
        Behavior on width { enabled: mark.placed; NumberAnimation { duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.slide } } }
    }
}
