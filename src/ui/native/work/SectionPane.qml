import QtQuick
import Tigerest.Native
import "../kit"

// A tab that is made of one or more parts: people, or similar works and the lists it is in.
Item {
    id: pane
    property var page
    property bool shown: false
    property real start: 0
    property var tab: ({sections: [], empty: ""})
    readonly property string names: (tab.sections || []).join(" ")
    readonly property var states: names.length ? names.split(" ").map(name => page.sections[name]) : []
    readonly property bool empty: states.every(one => one && one.state === "empty")
    implicitHeight: empty ? 220 : parts.height

    Column {
        id: parts
        width: parent.width; spacing: 44
        Repeater {
            model: pane.names.length ? pane.names.split(" ") : []
            SectionBlock {
                required property string modelData
                required property int index
                width: parts.width
                page: pane.page; name: modelData; heading: pane.states.length > 1 && !(index === 0 && told && told.title === pane.tab.text)
                shown: pane.shown; wanted: pane.shown; start: pane.start + y
                visible: height > 0
            }
        }
    }
    // Nothing is known of the work yet: its people, most likely.
    Row {
        visible: !pane.page.now.known && pane.page.slow && pane.shown
        spacing: 26
        Repeater { model: parent.visible ? 7 : 0; Skeleton { required property int index; order: index; width: 118; height: 118; radius: 59 } }
    }
    Notice { visible: pane.empty && pane.page.now.known; width: parent.width; height: 220; text: pane.tab.empty || "暂无内容" }
}
