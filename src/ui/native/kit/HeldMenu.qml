import QtQuick
import Tigerest.Native

// A finger that stays on a button asks for its menu. A button somebody listens to for this gives up its click
// when it was held, a slow one with the mouse as well: so it is listened to only while there are fingers.
Connections {
    property Item button
    target: Kit.touchInput ? button : null
    function onPressAndHold() { button.menuWanted(Qt.point(button.pressX, button.pressY)) }
}
