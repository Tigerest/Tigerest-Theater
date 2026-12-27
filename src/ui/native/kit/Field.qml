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

    // Many keyboards of Android keep plain letters under a line until the word is finished, and only then are they in text.
    // They count at once there. Everywhere else only a Chinese or Japanese word is put together like that; it counts when it
    // is finished, and so does everything on Android that is more than plain letters.
    property bool composes: Qt.platform.os === "android"
    readonly property bool unfinished: composes && input.preeditText.length > 0
    property string word                           // what edited() said last, if composes
    property string barren                         // unfinished letters that found nothing: what begins with them waits as well
    property bool stirred: false
    property bool sent: false                      // finished with the key of the keyboard that searches
    function take() {
        const byHand = stirred, open = input.preeditText, all = input.text.slice(0, input.cursorPosition) + open + input.text.slice(input.cursorPosition);
        stirred = false;
        if (open && (!/^[\w\u00c0-\u024f'’-]+$/.test(open) || barren && all.startsWith(barren))) return;
        // Left without finishing the word, as for one of the works found before it: they stay, so what found nothing goes.
        if (barren && !input.activeFocus && all.startsWith(barren)) { barren = ""; input.text = word; return }
        barren = "";
        if (all === word) return;
        word = all;
        if (byHand) edited(all);
    }
    // What is being written finds nothing: `before` is what counts, until the word is finished or begins otherwise.
    function hold(before) { barren = word; word = before }
    // That is known only now, and the word may be finished meanwhile. True: then it is to be asked for as one. Left without
    // finishing it (a work was tapped) the field says again what the wall shows.
    function missed(before) {
        if (unfinished) { hold(before); return false }
        if (input.activeFocus || sent) return true;
        input.text = word = before;
        return false;
    }

    implicitWidth: 340; implicitHeight: 40
    function clear() { if (unfinished) Qt.inputMethod.reset(); input.text = word = barren = ""; edited("") }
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
        EnterKey.type: Qt.EnterKeySearch           // what the keyboard on the screen shows on it
        Accessible.role: Accessible.EditableText
        Accessible.name: field.hint
        // A word that is taken up again leaves text and comes back as unfinished letters: looked at when both are done.
        onTextEdited: if (field.composes) { field.sent = false; field.stirred = true; Qt.callLater(field.take) } else field.edited(text)
        onPreeditTextChanged: if (field.composes) { if (preeditText) field.sent = false; field.stirred = true; Qt.callLater(field.take) }
        onTextChanged: if (field.composes) Qt.callLater(field.take)
        onAccepted: { if (field.composes) { field.take(); field.sent = true } field.accepted() }
        Keys.onEscapePressed: event => { if (text.length) field.clear(); else event.accepted = false }
        Label { anchors.fill: parent; visible: !input.text.length && !input.preeditText.length; text: field.hint; color: Theme.faint }
    }
    Item {
        id: end
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        width: 24; height: 24
        IconButton { anchors.fill: parent; visible: input.text.length > 0 || field.unfinished; reach: [8, 10, 8, 10]; glyph: "close"; glyphSize: 15; tip: "清空"; onClicked: { field.clear(); input.forceActiveFocus() } }
        Rectangle { visible: !input.text.length && field.key.length > 0 && !input.activeFocus; anchors.fill: parent; anchors.margins: 1; radius: 5; color: "transparent"; border { width: 1; color: "#26ffffff" } Label { anchors.centerIn: parent; text: field.key; font.pixelSize: 12; color: Theme.faint } }
    }
}
