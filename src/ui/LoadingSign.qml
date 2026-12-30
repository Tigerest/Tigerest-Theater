import QtQuick

// From the click on a film to its first picture, over the page that is there (StartSign.h says what to tell and when).
// It takes no key and no click but the mouse's own Back; what leads back otherwise is asked in webview.qml.
Item
{
  id: sign
  property string title: ""
  property string detail: ""
  // Whether Esc ends the wait.
  property bool leavable: false
  readonly property bool shown: title !== ""
  signal leave()

  // What is told stays readable while the card goes.
  property string shownTitle: ""
  property string shownDetail: ""
  function tell(title, detail, leavable) {
    if (title !== "") {
      shownTitle = title
      shownDetail = detail
    }
    sign.title = title
    sign.detail = detail
    sign.leavable = leavable
  }

  visible: card.opacity > 0

  Rectangle
  {
    id: card
    anchors.centerIn: parent
    width: Math.min(parent.width - 32, Math.max(260, line.width + 56))
    height: line.height + 44
    radius: 16
    color: "#f0121a26"
    border { width: 1; color: "#24ffffff" }
    opacity: sign.shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: sign.shown ? 180 : 120; easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    Row
    {
      id: line
      anchors.centerIn: parent
      spacing: 20

      Item
      {
        id: spinner
        width: 34
        height: 34
        anchors.verticalCenter: parent.verticalCenter
        Repeater
        {
          model: 8
          Rectangle
          {
            required property int index
            readonly property real angle: index * Math.PI / 4
            width: 6
            height: 6
            radius: 3
            x: 14 + 14 * Math.cos(angle)
            y: 14 + 14 * Math.sin(angle)
            color: "#ffffff"
            opacity: 0.12 + 0.11 * index
          }
        }
        // On the render thread: the player and the page keep the others busy just now.
        RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: sign.visible }
      }

      Column
      {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        Text { text: sign.shownTitle; color: "#f4f1ea"; font { pixelSize: 19; weight: Font.Medium } }
        Text { text: sign.shownDetail; visible: text !== ""; color: "#c2cbd8"; font.pixelSize: 15 }
        Text { text: "按 Esc 或返回可以离开"; visible: sign.shownDetail !== "" && sign.leavable; color: "#8e98a8"; font.pixelSize: 13 }
      }
    }
  }

  MouseArea
  {
    anchors.fill: parent
    enabled: sign.leavable && sign.shown
    acceptedButtons: Qt.BackButton
    onClicked: sign.leave()
  }
}
