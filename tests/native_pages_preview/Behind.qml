import QtQuick
import Tigerest.Native
import "kit"

// The stage with something beside it that can have the keyboard, as the player or a window of the web page has.
FocusScope {
    id: root
    objectName: "root"
    width: 1600; height: 900
    readonly property Item now: Window.activeFocusItem
    function under(item) { for (let one = now; one; one = one.parent) if (one === item) return true; return false }
    function where() { return under(stage.page) ? "page" : under(layer) ? "stage" : now === outside ? "outside" : "" }
    function away() { outside.forceActiveFocus() }
    function back() { layer.forceActiveFocus() }
    Item { id: outside; activeFocusOnTab: true }
    FocusScope { id: layer; anchors.fill: parent; NativeStage { id: stage; objectName: "stage"; anchors.fill: parent; focus: true } }
}
