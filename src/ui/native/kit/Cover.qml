import QtQuick
import QtQuick.Templates as T
import Tigerest.Native

// A picture that opens something, with its name below: a poster, or an episode's still (aspect 16/9).
// It lifts and leans towards the pointer, and takes a little light from it.
T.AbstractButton {
    id: cover
    property string source
    property real aspect: 2 / 3
    property string title
    property string line
    property string badge                          // at the top right: 35 集未看
    property string corner                         // at the lower right: 24:00
    property bool dot: false                       // unwatched, not counted
    property color dotColor: Theme.accent
    property bool done: false                      // a tick at the top left
    property real progress: 0                      // 0..1, 0: no bar
    property bool chosen: false                    // ring and name in the user's colour
    property bool ringed: true                     // false: the page draws the ring itself
    property bool away: false                      // its picture is flying between two pages
    property bool playable: false                  // a round button to play in the middle when it is lifted
    property int lines: 1                          // of the title
    property real lean: aspect < 1 ? 7 : 4         // degrees at the edge
    property alias picture: art
    property alias over: extras.data               // more on the picture
    readonly property real pictureHeight: Math.round(width / aspect)
    property bool touchPreview: false
    readonly property bool hot: enabled && !Ui.busy && (touchPreview || (!Kit.touchInput && hovered) || visualFocus)
    signal menuWanted(point at)
    signal play()

    // What is fixed is the height below the picture, so that a grid can be laid out without looking.
    readonly property real captionHeight: 10 + Math.round(Theme.size.name * 1.4) * lines + Math.round(Theme.size.small * 1.6)
    implicitHeight: pictureHeight + captionHeight
    z: hot || lifted > .01 ? 2 : 0
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.role: Accessible.Button
    Accessible.name: title
    Accessible.description: [line, badge, corner].filter(Boolean).join("，")
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click() }
    Keys.onMenuPressed: menuWanted(Qt.point(width / 2, pictureHeight / 2))
    Keys.onPressed: event => { if (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier) { menuWanted(Qt.point(width / 2, pictureHeight / 2)); event.accepted = true } }

    property real lifted: hot ? 1 : 0
    property real leanX: hot && over.hovered && Theme.full ? Math.max(-1, Math.min(1, over.point.position.x / width * 2 - 1)) : 0
    property real leanY: hot && over.hovered && Theme.full ? Math.max(-1, Math.min(1, over.point.position.y / pictureHeight * 2 - 1)) : 0
    Behavior on lifted { NumberAnimation { duration: Theme.time(Theme.hover); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
    Behavior on leanX { NumberAnimation { duration: Theme.time(150, "play"); easing.type: Easing.OutCubic } }
    Behavior on leanY { NumberAnimation { duration: Theme.time(150, "play"); easing.type: Easing.OutCubic } }

    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus; acceptedButtons: Qt.RightButton; onTapped: point => cover.menuWanted(point.position) }

    background: null
    contentItem: Item {
        Item {
            id: body
            width: parent.width; height: cover.pictureHeight
            scale: 1 + cover.lifted * (Theme.motion === 2 ? 0 : cover.aspect < 1 ? .035 : .025) - (cover.down ? .02 : 0)
            Behavior on scale { enabled: cover.down || press.running; NumberAnimation { id: press; duration: Theme.time(140, "move"); easing.type: Easing.OutCubic } }
            transform: [
                Rotation { origin { x: body.width / 2; y: body.height / 2 } axis { x: 1; y: 0; z: 0 } angle: -cover.leanY * cover.lean * cover.lifted },
                Rotation { origin { x: body.width / 2; y: body.height / 2 } axis { x: 0; y: 1; z: 0 } angle: cover.leanX * cover.lean * cover.lifted }
            ]
            Picture {
                id: art
                anchors.fill: parent
                away: cover.away
                source: cover.source
                radius: Theme.radius.cover
                color: "#29303e"; colorTo: "#18202b"; colorAngle: 140
                line: "#12ffffff"
                shadow: Qt.rgba(0, 0, 0, .3 + .42 * cover.lifted); shadowBlur: 14 + 32 * cover.lifted; shadowAt: Qt.point(-cover.leanX * 8 * cover.lifted, 4 + 18 * cover.lifted)
                gloss: cover.lifted * (over.hovered && Theme.full ? .4 : 0); glossAt: Qt.point(cover.leanX, cover.leanY)
                progress: cover.progress > 0 ? cover.progress : -1; progressHeight: 4
                progressFrom: Theme.accentDeep; progressTo: Theme.accentHi
                ring: cover.ringed && (cover.visualFocus || cover.chosen) ? Theme.accent : "#00000000"; ringWidth: 2; ringGap: cover.visualFocus ? 2 : -2
            }
            // What lies on the picture is not on it while it flies, and comes back when it has landed.
            property real dressed: cover.away ? 0 : 1
            Behavior on dressed { enabled: !cover.away; NumberAnimation { duration: Theme.time(200) } }
            Item {
                id: extras
                anchors.fill: parent
                visible: !cover.away; opacity: body.dressed
            }
            component Tag: Rectangle {
                property alias text: words.text
                visible: words.text.length > 0 && !cover.away; opacity: body.dressed
                width: words.implicitWidth + 14; height: 22; radius: 6; color: "#cc10131a"
                Label { id: words; anchors.centerIn: parent; font.pixelSize: Theme.size.tiny; weight: Font.DemiBold }
            }
            Tag { anchors { right: parent.right; top: parent.top; margins: 8 } text: cover.badge }
            Tag { anchors { right: parent.right; bottom: parent.bottom; margins: 8; bottomMargin: cover.progress > 0 ? 11 : 8 } text: cover.corner }
            Rectangle { visible: cover.dot && !cover.badge && !cover.away; anchors { right: parent.right; top: parent.top; margins: 10 } width: 10; height: 10; radius: 5; color: cover.dotColor }
            Rectangle {
                visible: cover.done && !cover.away
                anchors { left: parent.left; top: parent.top; margins: 8 }
                width: 24; height: 24; radius: 12; color: "#cc10131a"
                Icon { anchors.centerIn: parent; name: "check"; width: 15; height: 15; color: Theme.text }
            }
            Press {
                visible: opacity > 0
                enabled: cover.hot
                opacity: cover.playable && cover.hot && !cover.away ? 1 : 0
                anchors.centerIn: parent
                width: 52; height: 52; focusPolicy: Qt.NoFocus; tip: "播放"
                background: Rectangle { radius: 26; color: parent.hot ? Theme.play : "#d910131a"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
                contentItem: Item { Icon { anchors.centerIn: parent; width: 26; height: 26; name: "play"; color: parent.parent.hot ? Theme.playInk : Theme.text } }
                onClicked: cover.play()
            }
        }
        Column {
            y: cover.pictureHeight + 10
            width: parent.width
            Label { width: parent.width; height: Math.round(Theme.size.name * 1.4) * cover.lines; text: cover.title; font.pixelSize: Theme.size.name; weight: Font.DemiBold; color: cover.chosen ? Theme.accent : Theme.text; wrapMode: cover.lines > 1 ? Text.Wrap : Text.NoWrap; maximumLineCount: cover.lines; verticalAlignment: Text.AlignTop; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
            Label { width: parent.width; height: Math.round(Theme.size.small * 1.6); text: cover.line; font.pixelSize: Theme.size.small; color: Theme.muted }
        }
    }
}
