import QtQuick
import Tigerest.Native
import "../kit"
import "counting.js" as Counting

// The big picture of the home. show() gives it a work: the picture fades over and comes closer very
// slowly, the words go and those of the next work arrive line by line. All of it can be broken off by the next.
FocusScope {
    id: hero
    property bool busy: false
    property bool phone: Theme.narrow
    property bool pushes: true                     // the picture comes closer
    property var status: ({})                      // home.status
    property bool late: false                      // the works of another folder let us wait
    property int at: 0                             // of the row it follows
    property int count: 0
    property real radius: phone ? 16 : Theme.radius.hero
    readonly property bool hovered: over.hovered
    readonly property alias picture: plate          // for a flight from here
    readonly property string pictureUrl: shown ? shown.hero.art || shown.poster || "" : ""
    readonly property bool settled: plate.settled && portrait.settled
    property bool away: false                      // it flies here: the words come when it has landed
    onAwayChanged: if (away) { place(next || shown); beat = 0 } else arrive()
    signal act(string what)                        // resume, detail, library
    signal turned(int by)
    signal retry()
    signal menuWanted(point at)

    readonly property bool ready: status.state === "ready" && shown !== null
    onStatusChanged: if (notice.held && !["loading", "failed"].includes(status.state)) focus = false      // read after all: the page has the keys as ever
    readonly property real side: phone ? 20 : Math.round(Theme.scaled(22, 2.45, 50))
    readonly property real pad: phone ? 20 : Theme.width > 1100 && Theme.width <= 1366 ? 22 : side
    readonly property bool navAbove: Theme.width <= 920      // the turning buttons are at the top right

    // ---- What it shows ---------------------------------------------------------------------
    property var shown: null                       // the card whose words are on it
    property var next: null                        // the card that comes when they have gone
    property int way: 0                            // 1: the next one, -1: the one before, 0: another that was chosen
    property real gone: 0                          // of the words, 0..1
    property real beat: 0                          // ms since the words began to come
    readonly property real whole: 760
    property real lastShow: 0
    readonly property string showing: next ? next.id : shown ? shown.id : ""
    function show(card, turning) {
        const now = Date.now(), quick = now - lastShow < 200;
        if (!card) return;
        const same = (next || shown) && (next || shown).id === card.id;
        if (same && !turning) { if (next) next = card; else renew(card); return }
        lastShow = now;
        way = turning || 0;
        art(card);
        // The first one, and one that comes while somebody runs through the row: at once.
        if (!shown || quick || busy || !Theme.time(200)) { leaving.stop(); arriving.stop(); next = null; put(card); gone = 0; if (shown && quick || busy || !Theme.time(200)) beat = whole; else arrive(); return }
        next = card;
        leaving.start();
    }
    function place(card) { leaving.stop(); arriving.stop(); next = null; art(card); put(card); gone = 0; beat = whole }
    function put(card) { meter.jump = true; shown = card; meter.jump = false }
    function arrive() {
        gone = 0;
        if (busy) { beat = whole; return }
        if (Theme.motion !== Kit.Full) { beat = whole; lines.opacity_ = 0; fade.restart(); return }
        beat = 0;
        arriving.restart();
    }
    // The same work with other numbers: they glide.
    function renew(card) {
        const was = shown.hero;
        art(card);
        subtitleWas = was.subtitle; meterWas = was.meter ? was.meter.text : ""; primaryWas = was.primary.text;
        shown = card;
        if (!busy && beat >= whole) counts.restart(); else counted = 1;
    }
    property string subtitleWas
    property string meterWas
    property string primaryWas
    property real counted: 1
    NumberAnimation { id: counts; target: hero; property: "counted"; from: 0; to: 1; duration: Theme.time(700); easing.type: Easing.OutCubic }
    NumberAnimation {
        id: leaving; target: hero; property: "gone"; to: 1; duration: Theme.time(130); easing.type: Easing.InQuad
        onFinished: if (hero.next) { const card = hero.next; hero.next = null; hero.put(card); hero.arrive() }
    }
    NumberAnimation { id: arriving; target: hero; property: "beat"; from: 0; to: hero.whole; duration: Theme.time(hero.whole) }
    NumberAnimation { id: fade; target: lines; property: "opacity_"; to: 1; duration: Theme.time(220) }
    onBusyChanged: if (busy) { if (next) put(next); next = null; leaving.stop(); arriving.stop(); gone = 0; beat = whole; counted = 1 }

    // How far the words reach over the picture: so far it is darkened, that they can be read on any picture.
    readonly property real reach: shown ? Math.max(title.contentWidth, subtitle.contentWidth, overview.visible ? overview.contentWidth : 0) + side : 0
    property real dark: Math.max(.36, Math.min(.86, reach / Math.max(1, width)))
    Behavior on dark { enabled: !hero.busy && hero.shown !== null; NumberAnimation { duration: Theme.time(620); easing.type: Easing.InOutSine } }

    // One line of the words, by its turn.
    component Line: Item {
        id: line
        property int order: 0
        readonly property real here: Counting.turn(hero.beat, order, 48, 460)
        default property alias content: line.data
        width: parent ? parent.width : 0
        height: childrenRect.height
        opacity: here * (1 - hero.gone)
        transform: Translate { x: hero.way * 34 * (1 - line.here); y: (hero.way ? 0 : 18 * (1 - line.here)) - 6 * hero.gone }
    }

    // ---- The picture -----------------------------------------------------------------------
    function art(card) {
        const url = card.hero.art || "", wide = card.hero.wide !== false;
        plate.source = wide ? url : "";
        portrait.source = wide ? "" : url;
    }
    property real push: 1                          // 0..1 of the way closer
    readonly property bool nears: push < 1 && !busy && pushes && Theme.full
    // On the desktop in small steps thirty times a second: a large window at 240 Hz would be drawn all the time for something
    // this slow. A phone and a tablet show every step their screen has.
    Timer {
        id: pushing
        property real began: 0
        interval: 33; repeat: true
        running: hero.nears && !Kit.mobile
        onRunningChanged: if (running) began = Date.now() - hero.push * 4600
        onTriggered: hero.push = Math.min(1, (Date.now() - began) / 4600)
    }
    FrameAnimation { running: hero.nears && Kit.mobile; onTriggered: hero.push = Math.min(1, hero.push + frameTime / 4.6) }
    // One that comes while it is out of sight waits there at the start of its way.
    function begin() { push = Theme.full && !busy ? 0 : 1; pushing.began = Date.now() }
    // It gives way a little to the pointer.
    property real leanX: over.hovered && Theme.full && !busy ? (over.point.position.x / width - .5) * -.012 : 0
    property real leanY: over.hovered && Theme.full && !busy ? (over.point.position.y / height - .5) * -.012 : 0
    Behavior on leanX { NumberAnimation { duration: Theme.time(700, "play"); easing.type: Easing.OutCubic } }
    Behavior on leanY { NumberAnimation { duration: Theme.time(700, "play"); easing.type: Easing.OutCubic } }
    // Closer comes with an easing of its own: at first quicker, then hardly any more.
    readonly property real near: 1 + .06 * (1 - (1 - push) * (1 - push)) + .012      // the last bit is the room it gives way in

    HoverHandler { id: over; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }      // a finger that slides off is not told of on a page at rest
    Picture {
        id: plate
        objectName: "hero-picture"
        width: hero.width; height: hero.height; away: hero.away
        radius: hero.radius
        color: "#121a33"; colorTo: "#1d2a55"; colorAngle: 105
        line: "#14ffffff"; topLight: .1
        shadow: "#66000000"; shadowBlur: 44; shadowAt: Qt.point(0, 16)
        focusPoint: Qt.point(.62, .3)
        fade: Theme.time(620); patience: 450
        zoom: hero.near; shift: Qt.point(hero.leanX, hero.leanY)
        shadeLeftColor: "#0a1024"; shadeLeft: hero.phone ? Qt.vector4d(.42, .5, .3, 1.4) : Qt.vector4d(.88, hero.dark, .6, hero.dark + .42)
        shadeLowColor: "#070b1a"; shadeLow: hero.phone ? Qt.vector4d(.86, .5, .56, 1.1) : Qt.vector4d(.5, .16, .3, .6)
        onArrived: hero.begin()
    }
    // A work without a wide picture: its poster stands at the right and fades out to the left.
    Picture {
        id: portrait
        x: plate.width - width; width: Math.round(hero.width * .61); height: hero.height
        visible: !hero.away
        radius: hero.radius
        focusPoint: Qt.point(.5, .28)
        fade: Theme.time(620); patience: 450
        feather: Qt.vector4d(0, .45, 0, 0)
        zoom: hero.near; shift: Qt.point(hero.leanX, hero.leanY)
        // As dark under the end of the words as a wide one.
        readonly property real under: Math.max(0, (hero.dark - .39) / .61)
        shadeLeftColor: "#0a1024"; shadeLeft: hero.phone ? Qt.vector4d(.3, .5, .3, 1.2) : Qt.vector4d(.66, under, .6, under + .4)
        shadeLowColor: "#070b1a"; shadeLow: Qt.vector4d(.5, .16, .3, .6)
        onArrived: hero.begin()
    }

    // A click anywhere opens the work; a pull to the side turns to the next.
    MouseArea {
        id: ground
        property point from
        property bool held: false              // a finger that stayed has asked for the menu: lifting it opens nothing, see HeldMenu.qml
        anchors.fill: parent
        enabled: hero.ready
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: hero.shown ? hero.shown.hero.label || "" : ""
        Accessible.onPressAction: hero.act("detail")
        onPressed: mouse => { held = false; from = Qt.point(mouse.x, mouse.y) }
        onPressAndHold: mouse => { if (Kit.touchInput && Math.hypot(mouse.x - from.x, mouse.y - from.y) < 9) { held = true; hero.menuWanted(from) } }
        onReleased: mouse => {
            if (held) return;
            const dx = mouse.x - from.x, dy = mouse.y - from.y;
            if (mouse.button === Qt.RightButton) { if (Math.hypot(dx, dy) < 9) hero.menuWanted(from); return }
            if (Math.abs(dx) > 48 && Math.abs(dx) > 1.3 * Math.abs(dy)) { if (hero.count > 1) hero.turned(dx < 0 ? 1 : -1) }
            else if (Math.hypot(dx, dy) < 9 && containsMouse) hero.act("detail");
        }
    }

    // ---- The words -------------------------------------------------------------------------
    Item {
        id: label
        x: hero.side; y: hero.pad
        width: Math.min(tag.implicitWidth, hero.navAbove ? hero.width - hero.side * 2 - nav.width : hero.width * .7); height: 30
        opacity: hero.ready && !hero.away ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(240) } }
        Rectangle { anchors { fill: parent; leftMargin: -11 } radius: 10; color: "#a8070d1c" }
        Row {
            id: tag
            height: parent.height
            spacing: 8
            Item {
                width: 17; height: 17; anchors.verticalCenter: parent.verticalCenter
                Icon { anchors.fill: parent; name: "bars"; stroke: 2.7; color: Theme.accent; opacity: hero.late ? 0 : 1; Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } } }
                Spinner { anchors.fill: parent; color: Theme.accent; running: hero.late }
            }
            Label {
                height: parent.height
                width: Math.min(implicitWidth, hero.width * .7 - 40)
                text: hero.late ? "正在载入作品…" : hero.shown ? hero.shown.hero.kicker : ""
                color: "#e2e9fe"; font.pixelSize: hero.phone ? 13 : 14; weight: Font.Medium
                rightPadding: 11
            }
        }
    }
    Column {
        id: lines
        property real opacity_: 1
        x: hero.side
        width: hero.phone ? hero.width - hero.side * 2 : Math.min(hero.width * (Theme.width <= 1100 ? .94 : .82) - hero.side, 820)
        anchors { bottom: parent.bottom; bottomMargin: hero.pad }
        visible: opacity > 0
        opacity: hero.ready ? opacity_ : 0
        Line {
            order: 0
            Label {
                id: title
                objectName: "hero-title"
                width: parent.width
                text: hero.shown ? hero.shown.hero.title : ""
                readonly property real usual: hero.phone ? Math.round(Math.max(24, Math.min(Theme.width * .07, 35))) : Theme.width <= 920 ? 31 : Theme.size.hero
                // A name for two lines is set a little smaller, that the rest keeps its room.
                readonly property real size: Counting.wide(text) * usual < width ? usual : Math.round(usual * .88)
                font { family: Kit.serifFor(title.text); pixelSize: size; letterSpacing: size * .035 }
                weight: Font.Bold; leading: 1.25
                wrapMode: Text.Wrap; maximumLineCount: 2
            }
        }
        Item { width: 1; height: hero.phone ? 6 : 8 }
        Line {
            order: 1
            Label { id: subtitle; width: parent.width; text: hero.shown ? Counting.between(hero.subtitleWas, hero.shown.hero.subtitle, hero.counted) : ""; font.pixelSize: hero.phone ? 13 : Theme.size.heroLine; color: "#e4e9f6"; height: implicitHeight }
        }
        Line {
            order: 2
            // As much of it as fits below the label at the top.
            readonly property real room: hero.height - hero.pad * 2 - label.height - 12 - title.height - subtitle.height - 8 - (meter.wanted ? meter.height : 0) - foot.height - actions.tall - 10
            visible: overview.text.length > 0 && Theme.width > 1100 && room >= overview.step
            Item { width: 1; height: 10 }
            Label {
                id: overview
                y: 10; width: Math.min(parent.width, 560)
                text: hero.shown ? hero.shown.hero.overview : ""
                color: "#d9dfec"; font.pixelSize: 14; leading: 1.7
                readonly property real step: 24
                wrapMode: Text.Wrap; maximumLineCount: parent.room >= step * 2 && !(Theme.width <= 1366 && meter.wanted) ? 2 : 1
            }
        }
        Line {
            order: 3
            visible: meter.wanted
            Item {
                id: meter
                readonly property var data_: hero.shown ? hero.shown.hero.meter : null
                readonly property bool wanted: !!data_
                property bool jump: false
                property real value: data_ ? data_.percent / 100 : 0
                width: parent.width; height: hero.phone ? 26 : 30
                Behavior on value { enabled: !meter.jump; NumberAnimation { duration: Theme.time(700); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } }
                Picture {
                    id: track
                    y: parent.height - 11; width: hero.phone ? 150 : Math.min(220, parent.width * .4); height: 5
                    radius: 2.5; color: "#4adfe6fb"
                    // It fills while the line arrives.
                    progress: Math.max(.02, meter.value) * Counting.turn(hero.beat, 5, 48, 520); progressHeight: 5
                    progressFrom: Theme.accentDeep; progressTo: Theme.accentHi
                }
                Label { x: track.width + 12; y: track.y + 2 - height / 2; height: 18; text: meter.data_ ? Counting.between(hero.meterWas, meter.data_.text, hero.counted) : ""; color: "#e4e9f6"; font.pixelSize: hero.phone ? 12 : 13 }
            }
        }
        Item { id: foot; width: 1; height: hero.phone ? 12 : Math.round(meter.wanted ? Theme.scaled(14, 1.3, 24) : Theme.scaled(16, 1.8, 34)) }
        Line {
            order: 4
            Row {
                id: actions
                spacing: hero.phone ? 8 : 12
                readonly property real tall: hero.phone ? 41 : Theme.width <= 920 ? 42 : 45
                Pill {
                    id: primary
                    readonly property var what: hero.shown ? hero.shown.hero.primary : null
                    objectName: "hero-primary"
                    height: actions.tall; look: "main"; side: hero.phone ? 16 : 22
                    glyph: what && what.icon === "play" ? "play" : ""; tail: what && what.icon === "next" ? "next" : ""
                    text: what ? Counting.between(hero.primaryWas, what.text, hero.counted) : ""
                    onClicked: hero.act(what.act)
                }
                Pill {
                    id: secondary
                    readonly property var what: hero.shown ? hero.shown.hero.secondary : null
                    objectName: "hero-secondary"
                    visible: !!what; height: actions.tall; side: hero.phone ? 16 : 22
                    text: what ? what.text : ""
                    onClicked: hero.act(what.act)
                }
                Pill {
                    id: tertiary
                    readonly property var what: hero.shown ? hero.shown.hero.tertiary : null
                    objectName: "hero-tertiary"
                    visible: !!what; height: actions.tall; side: hero.phone ? 16 : 22
                    text: what ? what.text : ""
                    onClicked: hero.act(what.act)
                }
            }
        }
    }

    // ---- Turning ---------------------------------------------------------------------------
    Rectangle {
        id: nav
        readonly property real cell: 36
        x: hero.width - width - (hero.phone ? 12 : hero.navAbove ? 14 : 22)
        y: hero.phone ? 12 : hero.navAbove ? 14 : hero.height - height - hero.pad - (actions.tall - height) / 2
        width: turns.width + 8; height: 44; radius: 22
        color: "#b810162c"; border { width: 1; color: "#20ffffff" }
        opacity: hero.ready && !hero.away && hero.count > 1 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(240) } }
        MouseArea { anchors.fill: parent }        // not the picture behind it
        Row {
            id: turns
            x: 4; y: 4
            spacing: 2
            IconButton { id: previous; objectName: "hero-previous"; width: nav.cell; reach: [4, 4, 4, 4]; glyph: "back"; glyphSize: 20; tip: "上一部"; onClicked: hero.turned(-1) }
            Item {
                width: hero.phone ? 48 : 60; height: nav.cell
                // The number rolls the way it is turned.
                Item {
                    id: roll
                    property string text: String(hero.at + 1).padStart(2, "0")
                    property string before: ""
                    property string now: text
                    property real t: 1
                    x: 0; y: 5; width: parent.width; height: 16
                    onTextChanged: { before = now; now = text; if (before && !hero.busy && Theme.full) rolling.restart(); else { rolling.stop(); t = 1 } }
                    NumberAnimation { id: rolling; target: roll; property: "t"; from: 0; to: 1; duration: Theme.time(320, "play"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } }
                    readonly property real half: Math.round((width - 4) / 2)
                    Label { width: roll.half - 4; height: 16; horizontalAlignment: Text.AlignRight; text: roll.now; font { pixelSize: 12; letterSpacing: .4; features: {"tnum": 1} } color: "#e4e9f6"; opacity: roll.t; transform: Translate { y: (hero.way < 0 ? -9 : 9) * (1 - roll.t) } }
                    Label { width: roll.half - 4; height: 16; horizontalAlignment: Text.AlignRight; text: roll.before; font { pixelSize: 12; letterSpacing: .4; features: {"tnum": 1} } color: "#e4e9f6"; visible: roll.t < 1; opacity: 1 - roll.t; transform: Translate { y: (hero.way < 0 ? 9 : -9) * roll.t } }
                    Label { x: roll.half - 1; width: roll.half + 6; height: 16; text: "/ " + String(hero.count).padStart(2, "0"); font { pixelSize: 12; letterSpacing: .4; features: {"tnum": 1} } color: "#b3bcd0" }
                }
                Rectangle {
                    id: way_
                    y: 26; width: parent.width - 8; x: 4; height: 3; radius: 1.5; color: "#3ddfe6fb"
                    Rectangle {
                        readonly property real part: Math.max(5, way_.width / Math.max(1, hero.count))
                        width: part; height: 3; radius: 1.5; color: Theme.accent
                        x: hero.count > 1 ? hero.at / (hero.count - 1) * (way_.width - part) : 0
                        Behavior on x { NumberAnimation { duration: Theme.time(320, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
                    }
                }
            }
            IconButton { id: following; objectName: "hero-next"; width: nav.cell; reach: [4, 4, 4, 4]; glyph: "next"; glyphSize: 20; tip: "下一部"; onClicked: hero.turned(1) }
        }
    }

    // ---- Nothing to show: being read, failed, empty ------------------------------------------
    Picture {
        id: cover
        anchors.fill: parent
        radius: hero.radius
        color: "#141a2b"; colorTo: "#1b2440"; colorAngle: 120; line: "#10ffffff"
        opacity: hero.ready ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.time(420) } }
        MouseArea { anchors.fill: parent; enabled: !hero.ready }
        Notice {
            id: notice
            property string words: ""              // stay while it fades
            anchors.centerIn: parent
            width: parent.width - 40
            text: words
            loading: hero.status.state === "loading" || hero.status.state === undefined
            retry: hero.status.retry ? hero.status.retryText || "重试" : ""
            picture: hero.status.state === "empty" && hero.height > 300 ? "empty" : ""
            onAgain: hero.retry()
        }
        readonly property string said: hero.status.text || ""
        onSaidChanged: if (said) notice.words = said
    }

    // ---- The keyboard ----------------------------------------------------------------------
    readonly property var stops: [primary, secondary, tertiary, previous, following]
    function open() { return stops.filter(one => one.visible && one.enabled && (one !== previous && one !== following || nav.visible)) }
    function step(by) {
        const all = open(), at = all.findIndex(one => one.activeFocus) + by;
        if (at < 0 || at >= all.length) return false;
        all[at].forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
    function take(last) {
        if (!ready) return false;
        const all = open();
        if (!all.length) return false;
        all[last ? all.length - 1 : 0].forceActiveFocus(Qt.TabFocusReason);
        return true;
    }
}
