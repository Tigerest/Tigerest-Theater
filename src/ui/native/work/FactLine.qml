import QtQuick
import Tigerest.Native
import "../kit"

// ★ 8.5 Bangumi · 2023 · 2 季 · 奇幻 · 冒险 · MADHOUSE: one line, more in a narrow window.
Item {
    id: line
    property var facts: []
    property var page: null
    readonly property real letter: Theme.size.facts
    readonly property real gap: Math.round(letter * 1.5)            // between two facts, the dot in its middle
    implicitHeight: flow.implicitHeight

    // What is played ends later the longer one waits.
    property double now: Date.now()
    Timer { interval: 20000; repeat: true; running: line.page !== null && line.page.current && !line.page.busy && line.facts.some(one => one.leftMs !== undefined); onTriggered: line.now = Date.now(); onRunningChanged: if (running) line.now = Date.now() }
    function clock(ms) { const at = new Date(now + ms); return "结束于 " + String(at.getHours()).padStart(2, "0") + ":" + String(at.getMinutes()).padStart(2, "0") }

    // Every fact brings the dot before it; the first of each line has none.
    Flow {
        id: flow
        x: -line.gap
        width: parent.width + line.gap
        Repeater {
            model: line.facts
            Item {
                id: fact
                required property var modelData
                required property int index
                readonly property bool links: !!modelData.call || !!modelData.parts
                readonly property color ink: modelData.kind === "ends" ? Theme.muted : "#e3e6ee"
                objectName: "fact-" + modelData.kind
                width: line.gap + inner.width; height: Math.round(line.letter * 1.75)
                Rectangle { visible: fact.x > 1; x: Math.round((line.gap - width) / 2); anchors.verticalCenter: parent.verticalCenter; width: 3; height: 3; radius: 1.5; color: "#9299a6" }
                Row {
                    id: inner
                    x: line.gap; height: parent.height
                    spacing: 6
                    Icon { visible: fact.modelData.star === true; anchors.verticalCenter: parent.verticalCenter; width: Math.round(line.letter * 1.15); height: width; filled: true; path: "M12 2.6l2.9 6 6.6.9-4.8 4.6 1.2 6.5-5.9-3.1-5.9 3.1 1.2-6.5L2.5 9.5l6.6-.9z"; color: Theme.accent }
                    Rectangle {
                        visible: fact.modelData.box === true
                        anchors.verticalCenter: parent.verticalCenter
                        width: boxed.implicitWidth + 12; height: Math.round(line.letter * 1.45); radius: 4
                        color: "transparent"; border { width: 1; color: "#4dffffff" }
                        Label { id: boxed; anchors.centerIn: parent; text: fact.modelData.box ? fact.modelData.text : ""; font.pixelSize: Math.round(line.letter * .82); weight: Font.Medium; color: Theme.link }
                    }
                    Label {
                        visible: !fact.links && fact.modelData.box !== true
                        height: parent.height
                        text: !visible ? "" : fact.modelData.leftMs !== undefined ? line.clock(fact.modelData.leftMs) : fact.modelData.text
                        font.pixelSize: line.letter; weight: fact.modelData.star || fact.modelData.kind === "season" || fact.modelData.kind === "episode" ? Font.DemiBold : Font.Medium
                        color: fact.modelData.star ? Theme.text : fact.ink
                    }
                    Label { visible: !!fact.modelData.note; height: parent.height; text: fact.modelData.note || ""; font.pixelSize: Math.round(line.letter * .86); color: Theme.link }
                    Repeater {
                        model: !fact.links ? [] : fact.modelData.parts || [fact.modelData]
                        Row {
                            id: part
                            required property var modelData
                            required property int index
                            height: inner.height; spacing: 6
                            Label { visible: part.index > 0; height: parent.height; text: "·"; font.pixelSize: line.letter; color: Theme.link }
                            WordLink {
                                objectName: "fact-" + fact.modelData.kind + (fact.modelData.parts ? "-" + part.index : "")
                                anchors.verticalCenter: parent.verticalCenter
                                // The lines of a narrow window touch each other: only the first and the last have room above and below.
                                reach: [part.index ? 7 : 10, fact.y < 1 ? 10 : 0, fact.modelData.parts && part.index < fact.modelData.parts.length - 1 ? 7 : 10, fact.y + fact.height > flow.height - 1 ? 10 : 0]
                                letter: line.letter; ink: fact.ink; text: part.modelData.text; weight: fact.modelData.kind === "season" ? Font.DemiBold : Font.Medium
                                onClicked: line.page.run(part.modelData.call, {type: fact.modelData.kind === "season" ? "Season" : "", title: part.modelData.text})
                            }
                        }
                    }
                }
                HoverHandler { id: over; enabled: !!fact.modelData.tip }
                Timer { interval: 550; running: over.hovered && !Ui.busy; onTriggered: Ui.showTip(fact, fact.modelData.tip) }
                Connections { target: over; function onHoveredChanged() { if (!over.hovered) Ui.hideTip(fact) } }
                Component.onDestruction: Ui.hideTip(fact)
            }
        }
    }
}
