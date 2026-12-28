import QtQuick
import Tigerest.Native

// What stands where nothing can be shown: being read, empty, or failed with a button to try again.
Item {
    id: notice
    property string text
    property bool loading: false
    property string retry                          // the button's words, "" for none
    property string picture                        // home-art/<name>.png, "" for none
    // The keyboard is at the button, also when that is gone: Qt leaves it there. The page takes it back then.
    readonly property bool held: button.focus
    readonly property bool live: button.activeFocus          // the keys are there now: held stays true in a part of the page they have left
    readonly property bool ringed: button.visualFocus
    signal again()
    function take() { button.forceActiveFocus(Qt.TabFocusReason) }
    implicitWidth: 360; implicitHeight: lines.implicitHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: text
    Column {
        id: lines
        anchors.centerIn: parent
        spacing: 16
        Maid { objectName: "notice-maid"; visible: notice.picture.length > 0; anchors.horizontalCenter: parent.horizontalCenter; width: 150; height: 150; source: visible ? "qrc:/web-client/extension/home-art/" + notice.picture + ".png" : "" }
        Spinner { visible: notice.loading; anchors.horizontalCenter: parent.horizontalCenter; width: 28; height: 28; color: Theme.accent }
        Label { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(implicitWidth, notice.width); text: notice.text; color: Theme.muted; font.pixelSize: 15; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter }
        Pill { id: button; visible: notice.retry.length > 0; anchors.horizontalCenter: parent.horizontalCenter; height: 40; text: notice.retry; glyph: "refresh"; onClicked: if (visible) notice.again() }
    }
}
