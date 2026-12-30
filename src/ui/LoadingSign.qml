import QtQuick

// From the click on a film to its first picture: the page goes to black, and on the black a sign tells how far it is
// (StartSign.h says what and when, WaitWords.h in which words). mpv's own window covers all of this as soon as it is there and goes on from the same
// darkness, with the same sign in the same place: StartCurtain.cpp has these measures and the curve too.
// Under a film the pages stay black, so that they are never seen between two films, and come out of it at its end.
FocusScope
{
  id: sign
  property bool starting: false
  property bool covered: false
  // What is said now: {title, progress, detail, leave, opening}, or nothing. opening is the number of the line, for a
  // picture that belongs to it.
  property var said: ({})
  // The zoom of the pages it lies over. On a large screen it is read from further away.
  property real zoom: 1
  readonly property real unit: Math.max(zoom, Math.min(1.6, height / 1080), 1)
  signal leave()

  // The start of a film, as PlayerComponent tells it.
  function start(black, ms) {
    // First, so that it is there when it is given the keyboard.
    ground.fade(black || covered ? 1 : 0, ms)
    starting = black
  }
  // Whether a film covers the pages whole.
  function cover(film, ms) {
    covered = film
    ground.fade(starting || covered ? 1 : 0, ms)
  }

  // What is told stays readable while it goes.
  property var shown: ({})
  function tell(said) {
    if (said.title)
      shown = said
    sign.said = said
  }

  visible: ground.there
  // To the ear the line is what it means.
  Accessible.role: Accessible.StaticText
  Accessible.name: "正在加载"
  Accessible.description: said.detail || ""

  Rectangle
  {
    id: ground
    objectName: "startBlack"
    anchors.fill: parent
    color: "black"
    opacity: 0
    readonly property bool there: opacity > 0 || fading.running

    property real from: 0
    property real goal: 0
    property double since: 0
    property int time: 0
    // The render thread moves it; the property itself hears of that at the end only.
    function now() {
      const part = time > 0 ? Math.min(1, (Date.now() - since) / time) : 1
      return from + (goal - from) * (0.5 - 0.5 * Math.cos(Math.PI * part))
    }
    function fade(to, ms) {
      if (to === goal)
        return
      const here = now()
      fading.stop()
      from = here
      goal = to
      since = Date.now()
      time = ms * Math.abs(to - here)
      opacity = here
      if (time < 1)
        return settle()
      fading.from = here
      fading.to = to
      fading.duration = time
      fading.start()
      late.interval = time + 300
      late.restart()
    }
    function settle() {
      late.stop()
      fading.stop()
      opacity = goal
    }

    OpacityAnimator { id: fading; target: ground; easing.type: Easing.InOutSine; onFinished: ground.settle() }
    // A window that is minimized or behind a dark screen draws nothing, and nothing moves: black must not stay for that.
    Timer { id: late; onTriggered: ground.settle() }
  }

  Item
  {
    id: words
    anchors.fill: parent
    opacity: sign.starting && sign.said.title ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 150 } }
    onVisibleChanged: {
      turning.stop()
      if (visible) {
        turning.from = Date.now() % 900 / 900 * 360
        turning.to = turning.from + 360
        turning.start()
      }
    }

    Item
    {
      id: spinner
      width: 34 * sign.unit
      height: width
      anchors.centerIn: parent
      Repeater
      {
        model: 8
        Rectangle
        {
          required property int index
          readonly property real angle: index * Math.PI / 4
          width: 6 * sign.unit
          height: width
          radius: width / 2
          x: 14 * sign.unit * (1 + Math.cos(angle))
          y: 14 * sign.unit * (1 + Math.sin(angle))
          color: "#ffffff"
          opacity: 0.12 + 0.11 * index
        }
      }
      // On the render thread: the player and the page keep the others busy just now. It turns by the clock, as mpv's does.
      RotationAnimator { id: turning; target: spinner; duration: 900; loops: Animation.Infinite }
    }

    // A narrow window breaks a line, and cuts nothing. An empty one keeps its place: what is said later moves nothing.
    component Line: Text
    {
      width: lines.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      // 中文 comes from another font, whose lines may be higher than the empty one.
      lineHeightMode: Text.FixedHeight
      lineHeight: Math.ceil(font.pixelSize * 1.4)
      Accessible.ignored: true
    }
    Column
    {
      id: lines
      objectName: "startLines"
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.min(parent.width, 420 * sign.unit)
      y: parent.height / 2 + 30 * sign.unit
      Line { text: sign.shown.title || ""; color: "#d8dce2"; font.pixelSize: 15 * sign.unit }
      Item { width: 1; height: 5 * sign.unit }
      Line { text: sign.shown.progress || ""; color: "#7c8490"; font.pixelSize: 13 * sign.unit }
      Item { width: 1; height: 10 * sign.unit }
      Line { text: sign.shown.detail || ""; color: "#a8b0bc"; font.pixelSize: 14 * sign.unit }
      Item { width: 1; height: 5 * sign.unit }
      Line { text: sign.shown.detail && sign.shown.leave || ""; color: "#7c8490"; font.pixelSize: 13 * sign.unit }
    }
  }

  // The page beneath is neither seen nor meant: what is pressed here is for the way back or for nobody.
  MouseArea
  {
    anchors.fill: parent
    enabled: sign.starting
    hoverEnabled: true
    acceptedButtons: Qt.AllButtons
    onClicked: function(mouse) { if (mouse.button === Qt.BackButton) sign.leave() }
    onWheel: function(wheel) { wheel.accepted = true }
  }
  Keys.onPressed: function(event) {
    if ([Qt.Key_Escape, Qt.Key_Backspace, Qt.Key_Back].includes(event.key) && !event.isAutoRepeat)
      sign.leave()
    event.accepted = true
  }
}
