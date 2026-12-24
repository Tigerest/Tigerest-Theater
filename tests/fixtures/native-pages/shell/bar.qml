import QtQuick
import "../../../../src/ui/native/kit"

// The client's own tools of the bar and nothing else, for test_native_pages_shell.cjs.
FocusScope {
  property real zoom: 1
  property bool ready: true
  function testState() { return {full: tools.full} }
  function handleBack() { return false }
  function hostAction(action) { return false }
  Connections { target: nativePages; function onViewChanged() { nativePages.setCovering(true, "home") } }
  Rectangle { anchors.fill: parent; color: "#101820" }
  BarTools { id: tools; anchors { right: parent.right; rightMargin: 40 } y: 20 }
}
