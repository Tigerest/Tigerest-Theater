import QtQuick
import Tigerest.Native
import "../kit"

// Genres, tags, studios, and what is in the file: every stream with all that is known of it.
Column {
    id: pane
    property var told
    property var page
    readonly property var media: told ? told.media : []
    width: parent ? parent.width : 0
    spacing: 14

    Repeater {
        model: pane.told ? pane.told.rows : []
        Item {
            id: line
            required property var modelData
            required property int index
            width: pane.width; height: links.height
            Label { width: 76; height: 34; text: line.modelData.title; font.pixelSize: 14; color: Theme.faint }
            Flow {
                id: links
                x: 84; width: parent.width - x; spacing: 8
                Repeater {
                    model: line.modelData.links
                    Press {
                        id: chip
                        required property var modelData
                        required property int index
                        objectName: "info-" + line.index + "-" + index
                        width: Math.min(words.implicitWidth + 28, links.width); height: 34; radius: 17; reach: [4, 4, 4, 4]
                        text: modelData.text
                        Accessible.role: Accessible.Link
                        onClicked: pane.page.run(modelData.call)
                        background: Rectangle { radius: 17; color: chip.hot ? "#2bffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        contentItem: Item { Label { id: words; anchors.centerIn: parent; width: Math.min(implicitWidth, links.width - 28); text: chip.text; font.pixelSize: 14; color: chip.hot ? Theme.text : "#d6dce8" } }
                    }
                }
            }
        }
    }
    Repeater {
        model: pane.media
        Column {
            id: file
            required property var modelData
            required property int index
            width: pane.width; spacing: 14
            topPadding: index > 0 || pane.told.rows.length ? 18 : 0
            readonly property int columns: Math.max(1, Math.min(4, modelData.streams.length, Math.floor((width + 16) / 400)))
            // The streams go to the column that is shortest.
            readonly property var piles: {
                const all = [], high = [];
                for (let at = 0; at < columns; ++at) { all.push([]); high.push(0) }
                for (const one of modelData.streams) { const at = high.indexOf(Math.min(...high)); all[at].push(one); high[at] += one.rows.length + 3 }
                return all;
            }
            Column {
                width: parent.width; spacing: 6
                Label { width: parent.width; height: 28; text: file.modelData.title; font.pixelSize: 17; weight: Font.Bold; Accessible.role: Accessible.Heading }
                Label { visible: text.length > 0; width: parent.width; height: 20; text: file.modelData.lines.join("  ·  "); font.pixelSize: 14; color: Theme.link }
                // It can be marked and copied.
                TextEdit {
                    objectName: "info-path-" + file.index
                    visible: text.length > 0
                    width: parent.width; text: file.modelData.path; readOnly: true; selectByMouse: true; activeFocusOnPress: true; activeFocusOnTab: false
                    font { family: Theme.sans; pixelSize: 13 } color: Theme.muted; selectionColor: Theme.accent; selectedTextColor: Theme.ink
                    textFormat: TextEdit.PlainText; wrapMode: TextEdit.WrapAnywhere
                    Keys.onPressed: event => { if (![Qt.Key_C, Qt.Key_A].includes(event.key)) event.accepted = false }
                    HoverHandler { cursorShape: Qt.IBeamCursor }
                }
            }
            Row {
                width: parent.width; spacing: 16
                Repeater {
                    model: file.piles
                    Column {
                        id: pile
                        required property var modelData
                        width: Math.floor((file.width - (file.columns - 1) * 16) / file.columns); spacing: 16
                        Repeater {
                            model: pile.modelData
                            Rectangle {
                                id: stream
                                required property var modelData
                                width: pile.width; height: table.y + table.height + 16; radius: 14; color: "#0dffffff"; border { width: 1; color: "#12ffffff" }
                                Icon { x: 18; y: 17; width: 18; height: 18; name: ({Video: "track-video", Audio: "track-audio", Subtitle: "track-subtitles"})[stream.modelData.kind] || "folder"; color: Theme.accent }
                                Label { id: title; x: 46; y: 14; height: 24; text: stream.modelData.title; font.pixelSize: 15; weight: Font.Bold }
                                Label { x: title.x + title.implicitWidth + 12; y: 14; width: parent.width - x - 16; height: 24; text: stream.modelData.text; font.pixelSize: 13; color: Theme.muted }
                                Column {
                                    id: table
                                    x: 18; y: 50; width: parent.width - 36
                                    Repeater {
                                        model: stream.modelData.rows
                                        Item {
                                            id: row
                                            required property var modelData
                                            width: table.width; height: Math.max(25, value.implicitHeight + 6)
                                            Label { width: 92; height: 25; text: row.modelData[0]; font.pixelSize: 13; color: Theme.faint }
                                            Label { id: value; x: 100; y: 3; width: parent.width - x; text: row.modelData[1]; font.pixelSize: 13; leading: 1.46; color: Theme.link; wrapMode: Text.Wrap; maximumLineCount: 3 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Pill {
        objectName: "info-split"
        visible: !!(pane.told && pane.told.split)
        height: 40; letter: 14;
        text: pane.told && pane.told.split ? pane.told.split.text : ""
        onClicked: pane.page.run(pane.told.split.call)
    }
}
