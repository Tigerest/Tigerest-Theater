import QtQuick
import Tigerest.Native
import "../kit"

// What the strip says of one work. There are two of these: the old one leaves while the next one comes.
Item {
    id: body
    property var page
    property var work: null                        // wall.strip
    property bool live: false                      // the one that can be used
    readonly property var says: work || ({})
    readonly property bool narrow: Theme.narrow
    readonly property real edge: page ? page.cardEdge : 24
    readonly property real sideWidth: narrow ? 48 : Math.max(262, Math.min(400, width * .34))
    readonly property real mainX: picture.x + picture.width + (narrow ? 14 : 22)
    readonly property real mainWidth: width - edge - sideWidth - (narrow ? 12 : 36) - mainX
    enabled: live

    function can(key) { return (says.canFilter || []).includes(key) }

    Picture {
        id: picture
        x: body.edge; y: 16; width: body.narrow ? 64 : 84; height: body.narrow ? 96 : 126
        radius: 6; line: "#1fffffff"; color: "#14ffffff"; shadow: "#80000000"; shadowBlur: 18; shadowAt: Qt.point(0, 6)
        source: body.page && body.work ? body.page.pictureOf(body.work) : ""
        fade: 0
    }
    Press {
        id: poster
        objectName: "strip-poster"
        anchors.fill: picture; radius: 6; give: 1; focusPolicy: Qt.NoFocus
        visible: !!body.says.main
        tip: "打开"
        onClicked: body.page.openWork(body.says.id, picture)
        HeldMenu { button: poster }
        onMenuWanted: at => body.page.askMenu(body.says.id, this, at)
    }

    // ---- The work --------------------------------------------------------------------------
    Item {
        x: body.mainX; y: body.narrow ? 12 : 14; width: body.mainWidth; height: 130
        Label { id: title; width: Math.min(implicitWidth, parent.width); height: 26; text: body.says.name || ""; font.pixelSize: body.narrow ? 16 : 19; weight: Font.Bold }
        Label { visible: !body.narrow; x: title.width + 12; width: Math.max(0, parent.width - x); anchors.baseline: title.baseline; text: body.says.original || ""; font.pixelSize: 12; color: Theme.faint }
        Item {
            id: facts
            y: 29; width: parent.width; height: 22; clip: line.width > width
            Row {
                id: line
                height: parent.height; spacing: 18
                Row {
                    visible: !!body.says.score; spacing: 6; height: parent.height
                    Label { text: body.says.score ? body.says.score.value : ""; font.pixelSize: 16; weight: Font.Bold; color: Theme.accent; height: parent.height }
                    Label { text: body.says.score ? body.says.score.source + (body.says.score.rank ? " #" + body.says.score.rank : "") : ""; font.pixelSize: 13; color: Theme.link; height: parent.height }
                    Label { visible: !!(body.says.score && body.says.score.votes) && facts.width > 560; text: body.says.score ? body.says.score.votes : ""; font.pixelSize: 12; color: Theme.faint; height: parent.height }
                }
                Fact { label: "原作"; key: "source"; values: body.says.source ? [body.says.source] : [] }
                Fact { label: body.says.labels ? body.says.labels[0] : ""; key: "studio"; values: body.says.studios || [] }
                Fact { label: body.says.labels ? body.says.labels[1] : ""; key: "director"; values: body.says.directors || [] }
            }
        }
        Item {
            id: tags
            readonly property bool any: (body.says.tags || []).length > 0
            visible: any && !body.narrow
            y: 55; width: parent.width; height: 24; clip: tagLine.width > width
            Row {
                id: tagLine
                spacing: 6
                Repeater {
                    model: body.says.tags || []
                    Press {
                        id: tag
                        required property string modelData
                        objectName: "strip-tag-" + modelData
                        height: 24; implicitWidth: tagText.implicitWidth + 20; text: modelData
                        enabled: body.can("tag"); opacity: 1
                        tip: enabled ? "只看有这个标签的" : ""
                        background: Rectangle { radius: 12; color: tag.hot ? Theme.fade(Theme.accent, .24) : "#16ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                        contentItem: Label { id: tagText; text: tag.text; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 12; color: tag.hot ? Theme.accentHi : Theme.link }
                        onClicked: body.page.narrowTo("tag", modelData)
                    }
                }
            }
        }
        Label {
            y: tags.visible ? 85 : 56; width: Math.min(parent.width, 1080); height: body.narrow ? 40 : 42
            visible: !body.narrow
            text: body.says.summary || ""; font.pixelSize: 13; leading: 1.6; color: Theme.muted
            wrapMode: Text.Wrap; maximumLineCount: tags.visible ? 2 : 3; verticalAlignment: Text.AlignTop
        }
        Parts { visible: body.narrow; y: 54; width: parent.width; parts: body.says.progress ? body.says.progress.parts : [] }
    }
    component Fact: Row {
        id: fact
        property string label
        property string key
        property var values: []
        visible: values.length > 0
        opacity: x + width <= facts.width + 2 ? 1 : 0; enabled: opacity > 0      // whole or not at all
        spacing: 7; height: parent.height
        Label { text: fact.label; font.pixelSize: 12; color: Theme.faint; height: parent.height }
        Repeater {
            model: fact.values
            Press {
                id: one
                required property string modelData
                objectName: "strip-" + fact.key + "-" + modelData
                height: 22; radius: 5; implicitWidth: oneText.implicitWidth + 4; text: modelData
                enabled: body.can(fact.key); opacity: 1; tip: enabled ? "只看“" + modelData + "”的" : ""
                contentItem: Item {
                    Label { id: oneText; height: parent.height; x: 2; text: one.text; font.pixelSize: 13; color: one.hot ? Theme.accentHi : Theme.link; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                    Rectangle { x: 2; width: oneText.width; height: 1; y: 19; color: one.hot ? Theme.accentHi : "#33ffffff"; visible: one.enabled }
                }
                onClicked: body.page.narrowTo(fact.key, modelData)
            }
        }
    }
    component Parts: Item {
        property var parts: []
        height: 20; clip: true
        Accessible.role: Accessible.StaticText; Accessible.name: parts.map(one => one[0]).join("")
        Row { height: parent.height; Repeater { model: parent.parent.parts; Label { required property var modelData; height: 20; text: modelData[0]; font.pixelSize: 13; color: modelData[1] ? Theme.text : Theme.muted; weight: modelData[1] ? Font.DemiBold : Font.Normal; textFormat: Text.PlainText } } }
    }

    // ---- What can be done ------------------------------------------------------------------
    Item {
        x: parent.width - body.edge - width; y: 14; width: body.sideWidth; height: 130
        visible: !body.narrow
        Parts { width: parent.width; parts: body.says.progress ? body.says.progress.parts : [] }
        Row {
            y: 28; spacing: 8
            visible: !!body.says.main
            Pill { id: mainAct; objectName: "strip-main"; height: 38; look: "main"; letter: 14; side: 18; spacing: 7; glyph: body.says.main && body.says.main.act === "play" ? "play" : ""; text: body.says.main ? body.says.main.text : ""; onClicked: body.page.act(body.says) }
            Pill { id: detail; objectName: "strip-detail"; visible: body.says.detail === true && mainAct.implicitWidth + implicitWidth + 54 <= body.sideWidth; height: 38; letter: 14; side: 16; text: "详情"; onClicked: body.page.openWork(body.says.id, picture) }
            IconButton { id: menu; objectName: "strip-menu"; width: 38; filled: true; glyph: "more"; tip: "更多操作"; onClicked: body.page.askMenu(body.says.id, menu, null) }
        }
        Flow {
            y: 78; width: parent.width; height: 52; spacing: 6; clip: true
            Repeater {
                model: body.says.seasons || []
                Rectangle {
                    id: season
                    objectName: "strip-season"
                    required property var modelData
                    readonly property color front: modelData.tone === "gold" ? Theme.accentHi : modelData.tone === "red" ? Theme.coral : Theme.muted
                    width: Math.min(seasonText.implicitWidth + 18, parent.width); height: 23; radius: 11.5
                    color: modelData.tone === "gold" ? Theme.fade(Theme.accent, .14) : modelData.tone === "red" ? "#24e03c4a" : "#0fffffff"
                    border { width: 1; color: modelData.tone === "gold" ? Theme.fade(Theme.accent, .45) : modelData.tone === "red" ? "#66e03c4a" : "#14ffffff" }
                    Label { id: seasonText; anchors.centerIn: parent; width: Math.min(implicitWidth, season.width - 16); text: season.modelData.text; font.pixelSize: 12; color: season.front }
                    HoverHandler {
                        id: over
                        property bool rests: false          // a mouse or a pen; a finger is reported here as well
                        enabled: !!season.modelData.tip
                        onHoveredChanged: {
                            if (hovered) { rests = !Kit.touchInput || !!point.device && point.device.type === PointerDevice.Stylus; if (rests) Ui.showTip(season, season.modelData.tip) }
                            else if (rests) { rests = false; Ui.hideTip(season) }
                        }
                    }
                    // A finger rests on nothing, and not every pen is seen before it touches: a tap or a hold brings the words, a second tap takes them.
                    TapHandler {
                        property bool closes: false
                        enabled: !!season.modelData.tip; acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
                        onPressedChanged: if (pressed) closes = Ui.tipFor === season
                        onTapped: if (closes && !over.rests) Ui.hideTip(season); else Ui.showTip(season, season.modelData.tip)
                        onLongPressed: Ui.showTip(season, season.modelData.tip)
                    }
                    Component.onDestruction: Ui.hideTip(season)
                }
            }
        }
    }
    IconButton {
        objectName: "strip-play"
        visible: body.narrow && !!body.says.main
        x: parent.width - body.edge - width; anchors.verticalCenter: parent.verticalCenter; width: 46
        glyph: body.says.main && body.says.main.act === "play" ? "play" : "next"; filled: true; tip: body.says.main ? body.says.main.text : ""
        onClicked: body.page.act(body.says)
    }
}
