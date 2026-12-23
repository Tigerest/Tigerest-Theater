import QtQuick
import Tigerest.Native

// A line to type in: the search of a wall.
FocusScope {
    id: field
    property alias text: input.text
    property alias input: input
    property string hint
    property string key                            // shown while it is empty: "/"
    property string glyph: "search"
    property bool waiting: false
    signal edited(string text)                     // typed or cleared by hand, not by setting text
    signal accepted()

    implicitWidth: 340; implicitHeight: 40
    function clear() { input.text = ""; edited("") }
    function begin() { input.forceActiveFocus(Qt.ShortcutFocusReason); input.selectAll() }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius.item
        color: input.activeFocus ? "#24ffffff" : over.hovered ? "#1cffffff" : "#12ffffff"
        border { width: 1; color: input.activeFocus ? Theme.fade(Theme.accent, .7) : "#14ffffff" }
        Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
    }
    HoverHandler { id: over; cursorShape: Qt.IBeamCursor }
    TapHandler { onTapped: input.forceActiveFocus(Qt.MouseFocusReason) }
    Icon { id: sign; x: 13; anchors.verticalCenter: parent.verticalCenter; width: 17; height: 17; name: field.glyph; color: input.activeFocus ? Theme.text : Theme.muted; opacity: field.waiting ? 0 : 1 }
    Spinner { anchors.fill: sign; running: field.waiting; color: Theme.muted }
    TextInput {
        id: input
        focus: true
        anchors { left: sign.right; leftMargin: 10; right: end.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.text; selectionColor: Theme.fade(Theme.accent, .45); selectedTextColor: Theme.text
        font { family: Theme.sans; pixelSize: 14 }
        clip: true; selectByMouse: true
        activeFocusOnTab: true
        Accessible.role: Accessible.EditableText
        Accessible.name: field.hint
        onTextEdited: field.edited(text)
        onAccepted: field.accepted()
        Keys.onEscapePressed: event => { if (text.length) field.clear(); else event.accepted = false }
        Label { anchors.fill: parent; visible: !input.text.length && !input.preeditText.length; text: field.hint; color: Theme.faint }
    }
    Item {
        id: end
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        width: 24; height: 24
        IconButton { anchors.fill: parent; visible: input.text.length > 0; glyph: "close"; glyphSize: 15; tip: "清空"; onClicked: { field.clear(); input.forceActiveFocus() } }
        Rectangle { visible: !input.text.length && field.key.length > 0 && !input.activeFocus; anchors.fill: parent; anchors.margins: 1; radius: 5; color: "transparent"; border { width: 1; color: "#26ffffff" } Label { anchors.centerIn: parent; text: field.key; font.pixelSize: 12; color: Theme.faint } }
    }
}
