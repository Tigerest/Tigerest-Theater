import QtQuick

// What lies over the stage in the client (nativePointer in src/ui/webview.qml): a pinch zooms the page.
Item {
    required property Item page
    objectName: "pinch"
    anchors.fill: parent
    z: 1
    PinchHandler {
        target: null
        onScaleChanged: delta => { if (activeScale > 0 && delta > 0 && delta < 100) page.zoom = Math.max(.2, Math.min(5, page.zoom * delta)) }
    }
}
