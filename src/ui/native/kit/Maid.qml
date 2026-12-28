import QtQuick
import QtQuick.Templates as T
import Tigerest.Native

// 妹抖酱, wherever the pages show her. She may be patted: held she gives way, let go she springs back, and hearts go up
// from her head, more of them when it goes on. She is a picture and no button: the keyboard and a screen reader pass her
// by, and what is drawn of nothing round her belongs to what lies under it. A button that she lies over is still pressed:
// who puts her there names the rows of them in `yields`. (On the web pages: homeGallery.js, `pat`.)
Picture {
    id: maid
    property real lift: 0                          // points she is moved down, for who moves her
    property point crown: Qt.point(.5, .32)        // where the hearts come from, in shares of her
    property real foot: .97                        // and what she sits or leans on: that stays where it is
    readonly property int pats: pat.count          // in a row
    readonly property real soft: pat.soft          // how far she gives way now. 1: as far as for one pat
    property int hearts: 0                         // that are on their way
    property var yields: []                        // items whose children are pressed, not she
    readonly property bool gives: Theme.motion !== Kit.Off

    contain: true; mipmap: true
    brightness: pat.down && !gives ? 1.14 : 1
    transform: [
        Scale { origin { x: maid.width / 2; y: maid.height * maid.foot } xScale: 1 + .07 * pat.soft; yScale: 1 - .12 * pat.soft },
        Translate { y: maid.lift }
    ]

    function cheer(many) {
        const size = Math.max(13, Math.min(maid.width * .1, 26));
        for (let i = 0; i < many && hearts < 28; i++) {
            const side = (many < 2 ? 0 : i / (many - 1) - .5) + (Math.random() - .5) * .3;
            heart.createObject(maid, {width: size, height: size, late: i * 45, side: side, far: .3 + Math.random() * .22, big: .7 + Math.random() * .5, turn: Math.random() * 6, color: ["#ff86b0", "#ffa9c7", "#ff6f9f"][i % 3]});
            hearts++;
        }
    }

    T.AbstractButton {
        id: pat
        property real soft: 0
        property int count: 0
        property real last: 0
        anchors.fill: parent
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        Accessible.ignored: true
        containmentMask: QtObject {
            function contains(at: point): bool {
                if (Math.hypot((at.x - pat.width / 2) / (pat.width * .47), (at.y - pat.height * .54) / (pat.height * .5)) > 1) return false;
                return !maid.yields.some(row => { if (!row.visible || !row.enabled) return false; const there = row.mapFromItem(pat, at.x, at.y); return row.childAt(there.x, there.y) !== null });
            }
        }
        HoverHandler { enabled: pat.hovered; cursorShape: Qt.PointingHandCursor }
        // A click is shorter than she needs to give way: she always goes all the way down first.
        onPressedChanged: if (pressed) { rise.stop(); sink.restart() } else if (!sink.running) rise.restart()
        onClicked: {
            const now = Date.now();
            count = now - last < 900 ? count + 1 : 1; last = now;
            if (Theme.full) maid.cheer(count % 10 ? Math.min(2 + (count >> 1), 6) : 12);
        }
        NumberAnimation {
            id: sink
            target: pat; property: "soft"; to: maid.gives ? 1 + Math.min(pat.count, 6) * .08 : 0
            duration: Theme.time(80, "move"); easing.type: Easing.OutQuad
            onFinished: if (!pat.down) rise.restart()
        }
        NumberAnimation { id: rise; target: pat; property: "soft"; to: 0; duration: Theme.time(720, "move"); easing { type: Easing.OutElastic; amplitude: 1; period: .42 } }
    }

    Component {
        id: heart
        Icon {
            id: one
            property int late: 0
            property real side: 0
            property real far: .4
            property real big: 1
            property real turn: 0
            property real gone: 0
            name: "heart-on"
            x: maid.width * (maid.crown.x + side * (.3 + .25 * gone)) - width / 2 + Math.sin(turn + gone * 5) * width * .3
            y: maid.height * (maid.crown.y - far * gone) - height / 2
            rotation: side * 40
            scale: big * Math.min(1, .3 + gone * 5)
            opacity: Math.min(1, gone * 9) * Math.min(1, (1 - gone) * 2.2)
            SequentialAnimation {
                running: true
                PauseAnimation { duration: one.late }
                NumberAnimation { target: one; property: "gone"; to: 1; duration: 980; easing.type: Easing.OutQuad }
                ScriptAction { script: { maid.hearts--; one.destroy() } }
            }
        }
    }
}
