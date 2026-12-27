pragma Singleton
import QtQuick
import Tigerest.Native

// Every colour, size and time of the native pages. The stage writes width, height and prefs.
QtObject {
    id: theme

    property real width: 1600                  // of the stage, in its own pixels (the zoom is taken out)
    property real height: 900
    // Beyond the stage's four sides, under the system's bars and beside a camera: only grounds and large pictures reach in there.
    property real overLeft: 0
    property real overTop: 0
    property real overRight: 0
    property real overBottom: 0
    property var prefs: ({})                   // nativePages.prefs
    property bool still: false

    // ---- Time ------------------------------------------------------------------------------
    readonly property int motion: prefs.motion === "off" ? Kit.Off : prefs.motion === "calm" ? Kit.Calm : Kit.Full
    readonly property bool full: motion === Kit.Full
    // The one place that knows how much motion is wanted. kind: "" a fade or a colour, "move" something
    // changes its place or size, "play" something that is only there because it is pretty.
    // Nothing takes time while the pages are covered (`still`).
    function time(ms, kind) {
        if (still) return 0;
        if (motion === Kit.Full) return ms;
        if (motion === Kit.Calm) return kind === "play" ? 0 : ms;
        return kind ? 0 : Math.min(ms, 110);
    }
    readonly property list<real> ease: [.22, 1, .36, 1, 1, 1]             // nearly everything
    readonly property list<real> soft: [.2, .8, .2, 1, 1, 1]
    readonly property list<real> flight: [.3, .05, .18, 1, 1, 1]
    readonly property list<real> slide: [.32, .72, 0, 1, 1, 1]
    readonly property list<real> dissolve: [.4, 0, .6, 1, 1, 1]
    readonly property list<real> leave: [.4, 0, 1, 1, 1, 1]
    readonly property int quick: 160
    readonly property int hover: 240
    readonly property int appear: 320
    readonly property int flow: 520
    readonly property int fly: 520
    readonly property int flyBack: 420

    // ---- Colour ----------------------------------------------------------------------------
    readonly property var chosen: prefs.accent || ({})
    readonly property color accent: chosen.accent || "#ffb638"
    readonly property color accentHi: chosen.hi || "#ffd58c"
    readonly property color accentDeep: chosen.deep || "#e0a031"
    readonly property color ink: chosen.ink || "#14161c"                  // on the accent
    readonly property color cool: Qt.rgba(accent.r * .3 + 72 / 255 * .7, accent.g * .3 + 110 / 255 * .7, accent.b * .3 + .7, 1)
    readonly property color ground: "#10131a"
    readonly property color wallGround: "#0b0d12"
    readonly property color raised: "#191e28"
    readonly property color raisedHi: "#1d222c"
    readonly property color panel: "#b8141720"                            // over the glow
    readonly property color menu: "#20252f"
    readonly property color dialog: "#1a1f29"
    readonly property color text: "#f6f8fc"
    readonly property color link: "#d1d6df"
    readonly property color muted: "#a6aebd"
    readonly property color faint: "#7d8697"
    readonly property color tool: "#e7ebf3"
    readonly property color hairline: "#1affffff"
    readonly property color fill: "#1affffff"                             // a button on the ground
    readonly property color fillHi: "#30ffffff"
    readonly property color play: "#f7f9fe"                               // the one main button
    readonly property color playHi: "#e0e5eb"
    readonly property color playInk: "#10131a"
    readonly property color red: "#e03c4a"
    readonly property color unread: "#ff6872"
    readonly property color coral: "#ffb4a8"
    readonly property color green: "#8fd6ad"
    readonly property color blue: "#9cc2f5"
    function fade(color, share) { return Qt.alpha(color, color.a * share) }

    // ---- Letters ---------------------------------------------------------------------------
    readonly property string sans: Kit.sans
    readonly property string serif: Kit.serif
    readonly property var families: Kit.families
    // As clamp(least, share of the width, most) in CSS.
    function scaled(least, share, most) { return Math.max(least, Math.min(width * share / 100, most)) }
    readonly property QtObject size: QtObject {
        readonly property real brand: 23
        readonly property real hero: Math.round(theme.scaled(30, 3.2, 60))
        readonly property real heroLine: Math.round(theme.scaled(13, 1.05, 18))
        readonly property real title: Math.round(theme.scaled(30, 3.9, 80))         // of a work, serif
        readonly property real episode: Math.round(theme.scaled(26, 3.3, 68))
        readonly property real facts: Math.round(theme.scaled(14, 1.05, 18))
        readonly property real prose: Math.round(theme.scaled(15, 1.13, 19))
        readonly property real tab: Math.round(theme.scaled(16, 1.23, 20))
        readonly property real row: Math.round(theme.scaled(18, 1.45, 27))
        readonly property real today: Math.round(theme.scaled(17, 1.37, 25))
        readonly property real folder: Math.round(theme.scaled(18, 1.38, 26))
        readonly property real name: Math.round(theme.scaled(14, 1.05, 18))         // under a picture
        readonly property real body: 14
        readonly property real small: 13
        readonly property real tiny: 11
    }

    // ---- Room ------------------------------------------------------------------------------
    readonly property bool narrow: width <= 760
    readonly property real homeEdge: Math.round(Math.max(scaled(20, 3.65, 90), (width - 2100) / 2))      // never wider than 2100
    readonly property real detailEdge: Math.round(scaled(20, 4.5, 104))
    readonly property real bar: narrow ? 60 : 74
    readonly property real foot: narrow ? 62 : 0          // the tabs at the bottom, on every page with the shared bar
    readonly property real gap: Math.round(scaled(12, 1.4, 26))
    readonly property QtObject radius: QtObject {
        readonly property real hero: 20
        readonly property real dialog: 18
        readonly property real menu: 14
        readonly property real cover: 12
        readonly property real item: 10
        readonly property real card: 8
        readonly property real badge: 5
    }

    onMotionChanged: share()
    onStillChanged: share()                       // told while the pages were covered, every time is 0
    Component.onCompleted: share()
    function share() {
        Kit.motion = motion;
        if (Kit.pictures) Kit.pictures.fade = time(320);
    }
}
