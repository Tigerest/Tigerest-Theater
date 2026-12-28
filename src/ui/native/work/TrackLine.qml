import QtQuick
import Tigerest.Native
import "../kit"

// Version, picture, sound and subtitles of the file that will be played, each a menu where there is a choice.
Item {
    id: line
    property var tracks: null
    property var page: null
    readonly property var kinds: tracks ? tracks.fields.map(one => one.kind) : []
    property string keys: ""                       // the kinds as a text: another choice makes no button anew
    readonly property string keysNow: kinds.join(" ")
    onKeysNowChanged: keys = keysNow
    Component.onCompleted: keys = keysNow
    readonly property bool pending: tracks !== null && tracks.pending === true
    readonly property alias choices: flow
    implicitHeight: flow.implicitHeight; height: implicitHeight || 36

    function field(kind) { return tracks ? tracks.fields.find(one => one.kind === kind) || null : null }
    function choose(kind, anchor) {
        const what = field(kind);
        if (!what || !what.can) return;
        Ui.menu(anchor, what.options.map((one, at) => ({id: kind + "-" + at, text: one.text, note: one.note, checked: one.value === what.value, value: one.value})),
            (id, one) => { if (one.value !== what.value) page.track(kind, one.value) }, {title: what.label});
    }

    Row { visible: line.pending && line.page.slow; height: 36; spacing: 26; Repeater { model: parent.visible ? 3 : 0; Skeleton { required property int index; order: index; y: 11; width: 120 - index * 18; height: 14 } } }
    Flow {
        id: flow
        x: -10; width: parent.width + 10
        spacing: 8
        Repeater {
            model: line.keys.length ? line.keys.split(" ") : []
            Press {
                id: one
                required property string modelData
                readonly property var what: line.field(modelData)
                readonly property bool can: what !== null && what.can
                objectName: "track-" + modelData
                height: 36; radius: 10; give: can ? .97 : 1; reach: [4, 4, 4, 4]
                implicitWidth: row.implicitWidth + 20
                text: what ? what.label + " " + what.text : ""
                tip: what && what.tip && what.tip !== what.text ? what.label + "：" + what.tip : what ? what.label : ""
                focusPolicy: can ? Qt.StrongFocus : Qt.NoFocus
                Accessible.role: can ? Accessible.ButtonMenu : Accessible.StaticText
                onClicked: line.choose(modelData, one)
                background: Rectangle { radius: 10; color: one.can && one.hot ? "#17ffffff" : "#00ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                contentItem: Item {
                    Row {
                        id: row
                        x: 10; height: parent.height; spacing: 8
                        Icon { anchors.verticalCenter: parent.verticalCenter; width: 17; height: 17; name: ({version: "folder", video: "track-video", audio: "track-audio", subtitle: "track-subtitles"})[one.modelData] || ""; color: words.color }
                        Label { id: words; height: parent.height; width: Math.min(implicitWidth, 300); text: one.what ? one.what.text : ""; font.pixelSize: 14; weight: Font.Medium; color: one.can && one.hot ? Theme.accentHi : "#d6dce6"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        Icon { visible: one.can; anchors.verticalCenter: parent.verticalCenter; width: 14; height: 14; name: "down"; color: Theme.fade(words.color, .7) }
                    }
                }
            }
        }
    }
}
