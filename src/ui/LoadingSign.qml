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
  // What is said now: {title, progress, detail, leave, opening, since}, or nothing. opening is the number of her
  // pictures, since the time when she came.
  property var said: ({})
  // The zoom of the pages it lies over. On a large screen it is read from further away.
  property real zoom: 1
  readonly property real unit: Math.max(zoom, Math.min(1.6, height / 1080), 1)
  // Of the figure: 1, less for 简洁, 0 for a figure that stands still beside a spinner that turns.
  property real movement: 1
  // Where her pictures are.
  property string art: "qrc:/web-client/extension/home-art/wait/"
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
    onVisibleChanged: turn()
    function turn() {
      turning.stop()
      if (visible && spinner.visible) {
        turning.from = Date.now() % 900 / 900 * 360
        turning.to = turning.from + 360
        turning.start()
      }
    }

    // 妹抖酱, as WaitingFigure.h describes her: she wobbles for as long as the client waits, and the pictures change
    // over. By this thread's clock and hand: if the client hangs, she stands still.
    Item
    {
      id: figure
      objectName: "startFigure"
      readonly property var names: ["bbq", "oven", "carry", "curtain", "run", "popcorn"]
      readonly property int which: Math.max(0, Math.min(names.length - 1, sign.shown.opening ?? 0))
      readonly property string source: sign.shown.title ? sign.art + names[which] : ""
      readonly property bool there: first.status === Image.Ready && other.status === Image.Ready
      readonly property bool missing: first.status === Image.Error || other.status === Image.Error
      readonly property real side: Math.min(Math.max(130 * sign.unit, Math.min(280 * sign.unit, 0.28 * parent.height)), 0.4 * parent.height, 0.6 * parent.width)
      readonly property real feet: 0.975
      property var pose: at(-1)
      function at(ms) {
        const pose = {width: 1, height: 1, lean: 0, second: false}, movement = sign.movement
        if (!(movement > 0) || !(ms >= 0))
          return pose
        const turn = 2 * Math.PI * ms / 1600
        pose.width = 1 + 0.030 * movement * Math.sin(turn)
        pose.height = 1 - 0.030 * movement * Math.sin(turn)
        pose.lean = 0.018 * movement * Math.sin(turn - Math.PI / 2)
        if (ms < 320) {
          const part = ms / 320, rest = (1 - part) * Math.cos(1.5 * Math.PI * part) * movement
          pose.width *= 1 + 0.10 * rest
          pose.height *= 1 - 0.14 * rest
        }
        pose.second = (Math.floor((ms - 400) / (which === 4 ? 400 : 800)) & 1) === 0
        return pose
      }
      visible: there
      width: side
      height: side
      x: (parent.width - side) / 2
      y: parent.height / 2 + side * (0.25 - feet)
      transform: Matrix4x4 {
        readonly property real w: figure.pose.width
        readonly property real h: figure.pose.height
        readonly property real lean: figure.pose.lean * figure.pose.height
        readonly property real cx: figure.side / 2
        readonly property real fy: figure.side * figure.feet
        matrix: Qt.matrix4x4(w, -lean, 0, cx * (1 - w) + lean * fy,  0, h, 0, fy * (1 - h),  0, 0, 1, 0,  0, 0, 0, 1)
      }
      component Drawing: Image { anchors.fill: parent; asynchronous: true; mipmap: true }
      Drawing { id: first; source: figure.source ? figure.source + "-a.png" : ""; visible: !figure.pose.second }
      Drawing { id: other; source: figure.source ? figure.source + "-b.png" : ""; visible: figure.pose.second }
      FrameAnimation { running: words.visible && figure.there && sign.movement > 0; onTriggered: figure.pose = figure.at(Date.now() - (sign.shown.since ?? 0)) }
      Connections { target: sign; function onMovementChanged() { figure.pose = figure.at(-1) } }
    }

    // In her place when she cannot be shown; beside the line, and small, when she is to stand still.
    Item
    {
      id: spinner
      objectName: "startSpinner"
      readonly property bool beside: figure.there && !(sign.movement > 0)
      visible: figure.missing || beside
      onVisibleChanged: words.turn()
      width: 34 * sign.unit
      height: width
      scale: beside ? 0.45 : 1
      x: (beside ? (parent.width - title.contentWidth) / 2 - 18 * sign.unit : parent.width / 2) - width / 2
      y: (beside ? lines.y + title.height / 2 : parent.height / 2) - height / 2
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
      y: parent.height / 2 + (figure.missing ? 30 * sign.unit : figure.side * 0.25 + 10 * sign.unit)
      Line { id: title; text: sign.shown.title || ""; color: "#d8dce2"; font.pixelSize: 15 * sign.unit }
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
