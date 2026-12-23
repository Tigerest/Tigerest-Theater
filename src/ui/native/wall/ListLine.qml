import QtQuick
import Tigerest.Native
import "../kit"

// One line of the list, or the name of a season between them. It is used again for other works, so
// nothing in it may remember the last one.
Item {
    id: line
    property var modelData: ({})
    property int index: -1
    property Item wall
    property var columns: ({})
    property real letter: 13
    property real nameLetter: 15
    property bool away: false                      // its picture is flying
    readonly property alias picture: art

    readonly property bool heading: modelData.head !== undefined
    readonly property var work: heading ? nothing : modelData
    readonly property var nothing: ({})
    readonly property bool hot: !heading && wall.hover === index && !wall.scroller.moving     // while the list moves only the light goes along
    property real lifted: hot ? 1 : 0
    function at(name) { return columns[name] || wall.nowhere }

    objectName: heading ? "" : "line-" + (work.id || "")
    z: lifted > .01 ? 2 : 0
    scale: wall.pressedCell === index && hot ? .995 : 1
    Accessible.ignored: heading
    Accessible.role: Accessible.ListItem
    Accessible.name: heading ? modelData.head : work.title || ""
    Accessible.description: heading ? "" : [work.meta, work.episodes, work.score, work.state].filter(Boolean).join("，")
    Accessible.focused: wall.here === work.id
    Behavior on lifted { NumberAnimation { duration: Theme.time(Theme.hover, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.soft } } }
    Behavior on scale { NumberAnimation { duration: Theme.time(140, "move"); easing.type: Easing.OutCubic } }

    component Cell: Label {
        property var place: line.wall.nowhere
        x: place.x; width: place.width; height: line.height
        visible: place.width > 0 && !line.heading
        font.pixelSize: line.letter
        color: Theme.link
    }

    Rectangle {
        anchors { fill: parent; topMargin: 1; bottomMargin: 1 }
        radius: 10; color: "#11141c"; border { width: 1; color: "#12ffffff" }
        opacity: line.wall.crossing && !line.heading ? .96 : 0; visible: opacity > 0
        Behavior on opacity { enabled: !line.wall.crossing; NumberAnimation { duration: Theme.time(260) } }
    }

    // Its words are drawn once into a picture of their own. A line that moves or fades is one thing to draw
    // then, not ten; WallList keeps it on whole pixels.
    Item {
        id: words
        anchors.fill: parent
        layer.enabled: line.wall.whole
        layer.smooth: true

        // ---- A season's name
        Item {
            visible: line.heading
            anchors.fill: parent
            Label { id: season; x: 8; anchors { baseline: parent.bottom; baselineOffset: -14 } text: line.heading ? line.modelData.head : ""; font.pixelSize: line.nameLetter + 2; weight: Font.Bold }
            Label { anchors { left: season.right; leftMargin: 10; baseline: season.baseline } text: line.heading ? line.modelData.many + " 部" : ""; font.pixelSize: line.letter - 1; color: Theme.muted }
        }

        // ---- A work
        Rectangle { visible: !line.heading; x: 8; width: parent.width - 16; y: parent.height - 1; height: 1; color: "#0dffffff" }
        Item {
            visible: !line.heading
            x: line.at("name").x; width: line.at("name").width; height: parent.height
            transform: Translate { x: 7 * line.lifted }
            Label {
                id: name
                width: parent.width - 8; y: Math.round(parent.height / 2 - (second.visible ? height + 1 : height / 2)); height: Math.round(line.nameLetter * 1.5)
                text: line.work.title || ""; font.pixelSize: line.nameLetter; weight: Font.DemiBold
                color: line.hot || line.wall.here === line.work.id ? Theme.accentHi : Theme.text
                Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } }
            }
            Label { id: second; visible: text.length > 0; width: parent.width - 8; y: name.y + name.height; height: Math.round(line.letter * 1.5); text: line.work.second || ""; font.pixelSize: line.letter - 1; color: Theme.muted }
        }
        Cell { place: line.at("quarter"); text: place.width < 90 ? (line.work.meta || "").split(" · ")[0] : line.work.meta || "" }
        Cell {
            id: episodes
            place: line.at("eps"); text: line.work.episodes || ""
            color: line.work.warn ? Theme.coral : Theme.link
        }
        // How far it is watched, under the number of its episodes.
        Rectangle {
            id: bar
            readonly property real share: line.work.progress || 0
            visible: share > 0 && share < 1 && episodes.visible
            x: episodes.x; y: Math.round(line.height / 2 + line.letter * .8); width: Math.min(76, episodes.width - 14); height: 3; radius: 1.5; color: "#1fffffff"
            Rectangle {
                width: parent.width; height: 3; radius: 1.5
                transform: Scale { xScale: Math.max(.05, bar.share) }
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.accentDeep } GradientStop { position: 1; color: Theme.accentHi } }
            }
        }
        Cell {
            id: score
            place: line.at("score"); text: line.work.score || "—"
            font.pixelSize: line.work.score ? line.letter + 1 : line.letter
            weight: line.work.score ? Font.DemiBold : Font.Normal
            color: !line.work.score ? Theme.faint : line.work.scoreKind === 2 ? Theme.accent : line.work.scoreKind === 1 ? Theme.link : Theme.text
        }
        Label { visible: score.visible && line.work.scoreKind === 1 && !!line.work.score && x + implicitWidth < score.x + score.width + 9; x: score.x + score.implicitWidth + 5; height: parent.height + 3; text: "TMDB"; font.pixelSize: 9; color: Theme.faint }
        Cell { place: line.at("rank"); text: line.work.rank ? "#" + line.work.rank : "—"; color: line.work.rank ? Theme.muted : Theme.faint }
        Cell { place: line.at("studio"); text: line.work.studios || ""; color: Theme.muted }
        Cell { place: line.at("updated"); text: line.work.updated || ""; color: Theme.muted }
        Rectangle {
            readonly property string tone: line.work.tone || ""
            readonly property color front: tone === "red" ? "#ff9aa2" : tone === "gold" ? Theme.accent : tone === "green" ? Theme.green : Theme.link
            readonly property var place: line.at("state")
            visible: place.width > 0 && !!line.work.state && !line.heading
            x: place.x; anchors.verticalCenter: parent.verticalCenter
            width: state.implicitWidth + (count.visible ? count.implicitWidth + 5 : 0) + 20; height: Math.round(line.letter * 1.75); radius: height / 2
            color: tone ? Theme.fade(front, .12) : "#0affffff"
            border { width: 1; color: tone ? Theme.fade(front, .42) : "#1fffffff" }
            Label { id: state; x: 10; height: parent.height; text: line.work.state || ""; font.pixelSize: line.letter - 1.5; color: parent.front }
            Label { id: count; visible: line.work.unwatched > 0; x: state.x + state.width + 5; height: parent.height; text: visible ? line.work.unwatched : ""; font.pixelSize: line.letter - 1.5; weight: Font.DemiBold; color: parent.front; opacity: .8 }
        }
    }
    Picture {
        id: art
        visible: !line.heading
        x: line.at("poster").x; width: line.at("poster").width; height: Math.round(width * 1.5); y: Math.round((parent.height - height) / 2)
        source: line.work.poster || ""
        away: line.away || !line.heading && line.wall.flown[line.work.id] === true
        radius: 5
        color: "#29303e"; colorTo: "#18202b"; colorAngle: 140
        line: "#16ffffff"
        scale: 1 + .17 * line.lifted
        shadow: Qt.rgba(0, 0, 0, .6 * line.lifted); shadowBlur: 18; shadowAt: Qt.point(0, 7)
    }
}
