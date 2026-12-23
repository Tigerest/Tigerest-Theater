import QtQuick

// One topic of the bridge: said() with every message, and at once with the last one there was.
Item {
    id: topic
    property string name
    property var value: null
    signal said(var data)
    visible: false
    function take(data) { value = data; said(data) }
    Component.onCompleted: { const last = Ui.last[name]; if (last !== undefined) take(last) }
    Connections {
        target: Ui
        function onHeard(name, data) { if (name === topic.name) topic.take(data) }
    }
}
