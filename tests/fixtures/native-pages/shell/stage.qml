import QtQuick
import QtQuick.Templates as T

// Stands in for NativeStage.qml in test_native_pages_shell.cjs: covers the pages the real one covers
// and writes down what it is asked.
FocusScope {
  id: stage
  property real zoom: 1
  property bool ready: true
  property bool menuOpen: false
  property bool marked: false
  property var asked: []

  function testState() { return {zoom: zoom, ready: ready, menuOpen: menuOpen, asked: asked, resets: resets, text: field.text, over: area.containsMouse, ring: list.visualFocus} }
  function handleBack() {
    asked = asked.concat("back")
    const open = menuOpen
    menuOpen = false
    return open
  }
  function hostAction(action) {
    asked = asked.concat(action)
    return action !== "home"
  }

  property int resets: 0
  Connections {
    target: nativePages
    function onReset() { ++stage.resets }
    function onViewChanged() {
      const name = nativePages.view.name || ""
      nativePages.setCovering(["home", "wall", "schedule", "item"].includes(name), name)
    }
  }

  Rectangle { anchors.fill: parent; color: "#204060" }
  Rectangle {
    objectName: "square"
    x: 40; y: 40; width: 200; height: 100
    color: area.pressed ? "#ffffff" : "#c04020"
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: stage.asked = stage.asked.concat("click") }
  }
  T.Control {
    id: list
    objectName: "list"
    focus: true
    x: 40; y: 180; width: 200; height: 40
    background: Rectangle { color: list.activeFocus ? "#20c040" : "#808080" }
  }
  TextInput { id: field; objectName: "field"; x: 40; y: 240; width: 200; height: 30; color: "white" }
}
