import QtQuick
import Tigerest.Native
import "../kit"

// The words over the large picture: the way back, title, facts, overview, buttons, and one line that says what is
// played: the next episode of a show, or the version and the tracks of a file.
// Everything has its place by a binding, not by a positioner: so what stands below can be told at once how far
// it has to glide when the overview unfolds.
Item {
    id: head
    property var page
    readonly property var now: page.now
    readonly property bool wide: page.wide
    readonly property real letters: Math.round(now.type === "Season" || now.type === "Episode" ? Theme.size.episode : Theme.size.title)
    readonly property real room: page.tight ? .72 : 1
    readonly property real wordsWide: wide ? Math.min(width, Math.max(Theme.width * .5, 420), 880) : width
    readonly property alias mainButton: main
    readonly property alias actions: actions
    readonly property Item watchButton: { for (let at = 0; at < extra.count; ++at) { const one = extra.itemAt(at); if (one && one.modelData === "watch") return one } return null }
    readonly property Item moreButton: { const slot = extra.itemAt(extra.count - 1); return slot ? slot.item : null }
    readonly property var pressed: [buttons, last.folder ? last : tracks.choices]    // what may lie under the maid
    height: last.y + last.height
    readonly property bool longName: wide && !drawn.visible && title.full > 1

    // How the parts come in: page.part(when, how long). Each comes from the right and is there for good.
    component Part: Item {
        property real late: 0
        property bool stays: false                 // while one episode takes the place of another
        readonly property real p: stays && head.page.swaps ? 1 : head.page.part(late, 480)
        width: head.width
        opacity: p * (1 - head.page.gone)
        transform: Translate { x: head.page.shift * (1 - p) - 26 * head.page.gone }
    }
    component Skeletons: Item {
        property int lines: 1
        property real line: 20
        property real share: .6
        visible: head.page.waits && head.page.slow
        Repeater { model: parent.visible ? parent.lines : 0; Skeleton { required property int index; order: index; y: index * parent.line * 1.8; width: parent.width * (index === parent.lines - 1 ? parent.share : 1); height: parent.line } }
    }

    // ---- The way back
    Part {
        id: way
        late: 0
        height: 28; opacity: p; stays: true
        WordLink {
            objectName: "work-back"
            x: -6; height: parent.height; reach: [8, 10, 10, 6]
            width: Math.min(implicitWidth, head.wordsWide)
            implicitWidth: (mark.visible ? Math.max(60, mark.width) : words.implicitWidth) + 30
            tip: mark.visible ? text : ""
            text: head.now.back ? head.now.back.text : ""
            enabled: head.now.back !== null; visible: enabled
            Accessible.name: "返回" + text
            onClicked: head.page.goBack()
            contentItem: Item {
                Icon { id: arrow; anchors.verticalCenter: parent.verticalCenter; x: 2 - (parent.parent.hot && Theme.motion !== 2 ? 3 : 0); width: 15; height: 15; name: "return"; color: words.color; Behavior on x { NumberAnimation { duration: Theme.time(220, "move"); easing.type: Easing.OutBack } } }
                Label { id: words; visible: !mark.visible; x: 26; width: parent.width - 26; height: parent.height; text: parent.parent.text; font.pixelSize: 14; weight: Font.Medium; color: parent.parent.hot ? Theme.text : "#c1c9d6"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                Picture { id: mark; visible: head.now.pictures.logoFor === "back" && !failed; x: 26; y: -5; height: 38; width: aspect > 0 ? Math.min(260, height * aspect) : 160; contain: true; source: head.now.pictures.logoFor === "back" ? head.now.pictures.logo : "" }
            }
        }
    }

    // ---- The title, or the drawn one
    Part {
        id: title
        late: 60
        y: way.y + way.height + Math.round(Theme.scaled(8, 1.35, 24) * head.room)
        height: drawn.visible ? drawn.height : name.height
        readonly property string named: head.now.title
        // A name that would run over more than two lines is set smaller, as small as it takes for three; what is still cut is told by the tip.
        readonly property real units: { let sum = 0; for (let at = 0; at < named.length; ++at) { const code = named.charCodeAt(at); sum += code > 0x2e7f ? 1.035 : code >= 65 && code <= 90 ? .7 : .56 } return sum }
        readonly property real full: units * head.letters / Math.max(1, head.wordsWide)
        readonly property real size: Math.round(head.letters * (full <= 1.9 ? 1 : Math.max(.42, Math.min(Math.sqrt(1.9 / full), 2.7 / full))))
        Label {
            id: name
            objectName: "work-title"
            visible: !drawn.visible
            width: head.wordsWide; height: implicitHeight
            text: title.named
            font { family: Kit.serifFor(title.named); pixelSize: title.size; letterSpacing: Math.round(title.size * .035 * 10) / 10 }
            weight: Font.Bold; leading: 1.22
            wrapMode: Text.Wrap; maximumLineCount: 3
            Accessible.role: Accessible.Heading
            HoverHandler { id: overName; enabled: name.truncated }
            Timer { interval: 550; running: overName.hovered && !Ui.busy; onTriggered: Ui.showTip(name, name.text) }
            Connections { target: overName; function onHoveredChanged() { if (!overName.hovered) Ui.hideTip(name) } }
        }
        Picture {
            id: drawn
            visible: head.now.pictures.logoFor === "title" && !failed && head.now.pictures.logo.length > 0
            height: Math.round(Theme.scaled(70, 7.4, 150)); width: aspect > 0 ? Math.min(head.wordsWide * .8, height * aspect) : head.wordsWide * .5
            contain: true; source: head.now.pictures.logoFor === "title" ? head.now.pictures.logo : ""
            Accessible.role: Accessible.Heading; Accessible.name: title.named
        }
        Skeletons { visible: head.page.waits && head.page.slow && !title.named; width: head.wordsWide * .55; line: Math.round(head.letters * .9); share: 1 }
    }
    Part {
        id: original
        late: 90
        y: title.y + title.height + (visible ? 4 : 0)
        height: visible ? 22 : 0
        visible: head.now.original.length > 0
        Label { width: head.wordsWide; height: parent.height; text: head.now.original; font.pixelSize: 14; color: Theme.muted }
    }

    // ---- What there is to know in one line
    Part {
        id: facts
        late: 130
        y: original.y + original.height + Math.round(Theme.scaled(8, .85, 16) * head.room)
        height: line.implicitHeight || Math.round(Theme.size.facts * 1.75)
        FactLine { id: line; width: head.wide ? Math.max(head.wordsWide, Math.min(parent.width * .66, 1000)) : parent.width; facts: head.now.facts; page: head.page }
        Skeletons { width: head.wordsWide * .5; line: 16; share: 1; y: 6 }
    }

    // ---- What it is about
    Part {
        id: about
        late: 200
        readonly property bool some: head.now.overview.length > 0 || head.now.tagline.length > 0 || head.page.waits
        y: facts.y + facts.height + (some ? Math.round(Theme.scaled(8, .9, 18) * head.room) : 0)
        readonly property real proseHeight: head.now.overview.length ? prose.height : head.page.waits ? Math.round(Theme.size.prose * 1.8) * prose.few : 0
        height: some ? (tagline.visible ? tagline.height + 6 : 0) + proseHeight : 0
        Label {
            id: tagline
            visible: text.length > 0
            width: prose.width; height: Math.round(Theme.size.prose * 1.7)
            text: head.now.tagline; font.pixelSize: Theme.size.prose; weight: Font.Medium; color: "#dfe4ee"
        }
        Item {
            y: tagline.visible ? tagline.height + 6 : 0
            width: prose.width
            // While it unfolds the lines appear as fast as what stands below makes room for them.
            height: Math.max(0, about.proseHeight + (head.page.unfolds ? head.page.slip : 0)); clip: head.page.unfolds
            Label {
                id: prose
                objectName: "work-overview"
                readonly property int few: head.page.tight ? 2 : 3
                width: Math.min(head.wordsWide - (toggle.implicitWidth + 10), Theme.size.prose * 35)
                verticalAlignment: Text.AlignTop
                text: head.now.overview; font.pixelSize: Theme.size.prose; leading: 1.8; color: "#c3cad6"
                wrapMode: Text.Wrap; maximumLineCount: head.page.unfolded ? 200 : few
            }
        }
        Skeletons { width: prose.width; lines: prose.few; line: 15; y: 6 }
        WordLink {
            id: toggle
            objectName: "work-more-text"
            visible: prose.truncated || head.page.unfolded
            x: prose.width + 10
            // On the line of the last words.
            y: Math.round(about.height - prose.lineHeight + prose.baselineOffset - more.baselineOffset) + (head.page.unfolds ? head.page.slip : 0)
            implicitWidth: 54; implicitHeight: 28; letter: 14; ink: Theme.link; reach: [10, 14, 4, 2]
            text: head.page.unfolded ? "收起" : "展开"
            onClicked: head.page.unfold(!head.page.unfolded)
            contentItem: Item {
                Label { id: more; height: parent.height; text: toggle.text; font.pixelSize: 14; weight: Font.Medium; color: toggle.hot ? Theme.text : Theme.link }
                Icon { x: more.implicitWidth + 4; anchors.verticalCenter: parent.verticalCenter; width: 14; height: 14; name: "down"; color: more.color; rotation: head.page.unfolded ? 180 : 0; Behavior on rotation { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
            }
        }
    }
    Part {
        id: directors
        late: 240
        readonly property var all: head.now.directors
        y: about.y + about.height + (visible ? 6 : 0)
        height: visible ? names.height : 0
        visible: all.length > 0
        transform: [Translate { x: head.page.shift * (1 - directors.p) - 26 * head.page.gone }, Translate { y: head.page.slip }]
        // Names written in letters may be long: what does not fit goes on below.
        Flow {
            id: names
            width: parent.width; spacing: 10
            Label { height: 26; text: "导演"; font.pixelSize: 14; color: Theme.faint }
            Repeater {
                model: directors.all.slice(0, 4)
                WordLink { required property var modelData; required property int index; objectName: "director-" + index; width: Math.min(implicitWidth, names.width); height: 26; reach: [index ? 5 : 10, 4, 5, names.height > 26 ? 5 : 14]; letter: 14; ink: Theme.link; text: modelData.text; onClicked: head.page.run(modelData.call) }
            }
        }
    }

    // ---- What can be done
    Part {
        id: actions
        late: 270
        y: directors.y + directors.height + Math.round(Theme.scaled(16, 1.7, 30) * head.room)
        height: buttons.height
        opacity: p; stays: true
        transform: [Translate { x: head.page.shift * (1 - actions.p) }, Translate { y: head.page.slip }]
        readonly property real tall: head.wide && Theme.width >= 1000 ? 49 : 45
        Flow {
            id: buttons
            width: head.wide ? Math.min(parent.width, 900) : parent.width; spacing: head.wide ? 12 : 9
            // In a narrow window: where the round ones would not fit beside the first it has the line to itself, and
            // they say what they are only where all of them stay on one line.
            readonly property real room: width - main.implicitWidth - head.now.rowButtons.length * (actions.tall + spacing)
            readonly property bool alone: !head.wide && room < 0
            readonly property bool worded: head.wide || head.now.rowButtons.length < 4 && (alone || room > 86 * head.now.rowButtons.filter(one => one === "watch" || one === "trailer").length)
            Pill {
                id: main
                objectName: "work-play"
                readonly property var what: head.now.main
                focus: true
                width: buttons.alone ? buttons.width : implicitWidth
                height: actions.tall; look: "main"; letter: 16; side: 26; glyph: what.act === "none" ? "" : what.act === "replay" ? "restart" : "play"
                text: what.text; note: what.chip
                enabled: what.enabled && head.now.known
                waiting: head.page.waiting === "main"
                tip: [what.tip === what.text ? "" : what.tip, what.left].filter(Boolean).join("，")
                onClicked: head.page.play(what.call, "main")
                // How far it has been watched.
                Rectangle {
                    visible: main.what.percent > 0
                    x: main.side; y: parent.height - 8; z: 3; width: parent.width - x * 2; height: 2.5; radius: 1.25; color: "#1f10131a"
                    Rectangle { width: parent.width; height: parent.height; radius: 1.25; color: Theme.accentDeep; transform: Scale { xScale: Math.min(1, main.what.percent / 100); Behavior on xScale { NumberAnimation { duration: Theme.time(520, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } } }
                }
            }
            Repeater {
                id: extra
                model: head.now.rowButtons                 // ids: what a button says may change without it being made anew
                Loader {
                    id: slot
                    required property string modelData
                    readonly property var what: head.page.button(modelData, head.now.buttons)
                    readonly property bool worded: ["watch", "trailer"].includes(modelData) && buttons.worded
                    sourceComponent: worded ? wordy : round
                    Component {
                        id: wordy
                        Pill { objectName: "work-" + slot.modelData; height: actions.tall; letter: 16; side: 24; glyph: slot.modelData === "watch" ? "group" : "video"; text: slot.what.text; tip: slot.what.tip === slot.what.text ? "" : slot.what.tip; onClicked: head.page.press(slot.modelData, this) }
                    }
                    Component {
                        id: round
                        ActionButton {
                            objectName: "work-" + slot.modelData
                            width: actions.tall
                            lit: slot.what.on === true
                            glyph: ({favorite: lit ? "heart-on" : "heart", more: "more", trailer: "video", watch: "group", restart: "restart"})[slot.modelData] || ""
                            path: slot.modelData === "played" ? "M12 3.4a8.6 8.6 0 1 0 0 17.2a8.6 8.6 0 1 0 0-17.2M8 12.3l2.8 2.8L16 9.6" : ""
                            tip: slot.what.tip
                            Accessible.checkable: slot.what.on !== undefined
                            Accessible.checked: lit
                            onLitChanged: if (head.page.asked === slot.modelData && lit) play()
                            onClicked: head.page.press(slot.modelData, this)
                        }
                    }
                }
            }
        }
    }

    // ---- What is played: the next episode of a show ...
    Part {
        id: last
        late: 310
        readonly property bool folder: head.now.type === "Series" || head.now.type === "Season"
        readonly property var next: head.page.next
        readonly property bool measured: next !== null && next.percent > 0 && head.wordsWide > 340      // in less room the words that say it are enough
        y: actions.y + actions.height + (height > 0 ? Math.round(12 * head.room) : 0)
        height: folder ? next === null && head.page.nextTold ? 0 : 36 : head.now.tracks !== null ? Math.max(36, tracks.height) : 0
        transform: [Translate { x: head.page.shift * (1 - last.p) - 26 * head.page.gone }, Translate { y: head.page.slip }]
        Press {
            id: coming
            objectName: "work-next"
            x: -10; height: 36; radius: 10; give: .985; reach: [4, 4, 10, 4]
            width: Math.min(implicitWidth, head.wordsWide)
            implicitWidth: inside.implicitWidth + 20
            visible: opacity > 0; enabled: last.folder && last.next !== null
            opacity: enabled ? 1 : 0
            text: last.next ? "打开 " + last.next.place + (last.next.title ? " " + last.next.title : "") : ""
            onClicked: head.page.openNext(coming)
            background: Rectangle { radius: 10; color: coming.hot ? "#17ffffff" : "#00ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
            contentItem: Item {
                Row {
                    id: inside
                    x: 10; height: parent.height; spacing: 12
                    Label { id: place; height: parent.height; text: last.next ? last.next.place : ""; font.pixelSize: 14; weight: Font.Medium; color: Theme.link }
                    Label { visible: text.length > 0; height: parent.height; width: Math.min(implicitWidth, Math.max(80, head.wordsWide - place.implicitWidth - (last.measured ? 84 : 0) - (left.text.length ? left.implicitWidth + 12 : 0) - 57)); text: last.next ? last.next.title : ""; font.pixelSize: 14; color: Theme.muted }
                    Rectangle {
                        visible: last.measured
                        anchors.verticalCenter: parent.verticalCenter; width: 72; height: 3; radius: 1.5; color: "#2effffff"
                        Rectangle { height: 3; radius: 1.5; width: parent.width * (last.next ? Math.min(100, last.next.percent) / 100 : 0); color: Theme.accent }
                    }
                    Label { id: left; visible: text.length > 0; height: parent.height; text: last.next ? last.next.left : ""; font.pixelSize: 13; color: Theme.muted }
                    Icon { anchors.verticalCenter: parent.verticalCenter; width: 13; height: 13; name: "next"; color: coming.hot ? Theme.text : Theme.faint }
                }
            }
        }
        // ... or the file and its tracks
        TrackLine { id: tracks; visible: !last.folder && head.now.tracks !== null; width: parent.width; tracks: head.now.tracks; page: head.page }
    }
}
