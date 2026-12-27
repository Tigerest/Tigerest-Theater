import QtQuick
import Tigerest.Mobile 1.0

Item {
    id: root
    signal outbound(string json)
    signal shown(bool show)      // a page is on show and has the touches
    signal drawn(bool show)      // it is to be seen, also under a window of the web page
    signal unhandledBack()

    // QtQuickView on Android exposes property writes and signals. The iOS
    // embedding calls the two typed methods directly on the Qt GUI thread.
    property string envelope: ""
    onEnvelopeChanged: {
        if (!envelope) return;
        const packet = JSON.parse(envelope);
        if (packet.control) control(packet.control);
        else receive(packet.json, packet.address);
    }
    function receive(json: string, address: string) { Mobile.receive(json, address) }
    function control(action: string) {
        if (action === "reset") { Mobile.detach(); return }
        if (action === "pause" || action === "resume") { paused = action === "pause"; return }
        if (action !== "back") return;
        if (!presenting || !loader.item) { unhandledBack(); return }
        if (loader.item.handleBack()) return;
        const route = nativePages.view.name;
        if (route === "home") { unhandledBack(); return }
        // The WebView's history may be empty even when Jellyfin's router
        // can go back. Follow the same path as the native toolbar button.
        const seq = nativePages.view.seq;
        nativePages.call("back", {}, (ok, reply) => {
            if (!root || !presenting || nativePages.view.seq !== seq || nativePages.view.name !== route) return;
            if (!ok || (reply && reply.handled === false)) nativePages.call("open", {to: "home"});
        });
    }

    property bool paused: false
    readonly property var nativePages: Mobile.host
    // The host puts the web view, whose ground is clear, above the scene while
    // a window of the web page is open. Without that the scene makes way for it.
    property bool webAbove: false
    // QtQuickView may report surface pixels on Android. UIKit and Qt use
    // points directly. Avoid applying density twice when Qt already did it.
    property real logicalWidth: 0
    // How much larger the user wants all writing: the pages grow as a whole.
    property real textScale: 1
    readonly property real pageZoom: (logicalWidth > 0 && width > 0 ? width / logicalWidth : 1) * textScale
    // What the system's bars and the cut-outs take of the four sides, "left,top,right,bottom" in points. The
    // host gives the scene the whole window; grounds and pictures reach the edges, everything else keeps clear.
    property string insets: "0,0,0,0"
    readonly property var over: points(insets, 4)
    // Where the web view begins in the scene, "left,top" in points. On Android it fills the window as well.
    property string webOrigin: "0,0"
    readonly property var webAt: points(webOrigin, 2)
    function points(text, count) {
        const all = text.split(",");
        return Array.from({length: count}, (none, n) => Math.max(0, Number(all[n]) || 0) / textScale);
    }
    readonly property bool drawing: nativePages.covering && !paused && loader.status === Loader.Ready
    readonly property bool presenting: drawing && !(nativePages.overlay.open && nativePages.overlay.input !== false)
    onDrawingChanged: drawn(drawing)
    onPresentingChanged: {
        nativePages.active = presenting;
        if (presenting) loader.item.forceActiveFocus(); // the loader itself would keep the keys from the pages
        shown(presenting);
    }
    Connections {
        target: Mobile
        function onOutbound(json) { root.outbound(json) }
    }
    Loader {
        id: loader
        anchors.fill: parent
        // The stage imports Tigerest.Native, registered by the host factory.
        source: root.nativePages.enabled ? root.nativePages.stage : ""
        visible: root.webAbove ? root.drawing : root.presenting
        enabled: root.presenting
        Binding { target: loader.item; property: "zoom"; value: root.pageZoom; when: loader.item !== null }
        Binding { target: loader.item; property: "webScale"; value: root.textScale; when: loader.item !== null }
        Binding { target: loader.item; property: "over"; value: root.over; when: loader.item !== null }
        Binding { target: loader.item; property: "webAt"; value: root.webAt; when: loader.item !== null }
        onStatusChanged: if (status === Loader.Error) root.nativePages.fail("mobile stage failed to load")
    }
}
