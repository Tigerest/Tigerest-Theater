import QtQuick
import Tigerest.Native

// The right end of a bar: the music that plays, search, watching together, messages, update, settings,
// full screen, the server and the account. A page with a bar of its own (the wall) puts it there.
Row {
    id: tools
    property bool search: true
    property bool tight: Theme.width < 1240        // no words beside the server's drawing
    readonly property var bar: Ui.host ? Ui.host.bar : ({})
    readonly property var session: Ui.host ? Ui.host.session : ({})
    // The client's window; there is none in the preview.
    readonly property var frame: typeof components !== "undefined" && components && components.window ? components.window : null
    property bool full: frame ? frame.isFullScreen() : false
    signal wanted(string what)                     // instead of the usual way: set handled
    property var handled: null                     // function(what) -> true when the page did it itself

    function go(what) {
        if (handled && handled(what)) return;
        if (what === "search") Ui.call("open", {to: "search", origin: "bar"});
        else if (what === "full") { if (frame) frame.setFullScreen(!full) }
        else Ui.call("ui", {open: what});
    }
    // What has no button of its own: the account, the server, and what Emby and its plugins keep in
    // the web page's header and drawer.
    function account() {
        const own = [{id: "userMenu", text: "账户", icon: "person"}, {id: "switchServer", text: "切换服务器", icon: "server", note: session.serverName || ""}, {id: "offline", text: "离线媒体", icon: "download"}, {id: "localFiles", text: "打开本地文件", icon: "folder", divider: true}];
        const show = more => Ui.menu(person, own.concat(more), (id, item) => { if (item.command) Ui.call("menuRun", {context: "bar", command: item.command}); else tools.go(id) }, {alignRight: true});
        const early = setTimer(() => show([]));
        Ui.call("menu", {context: "bar"}, (ok, result) => {
            if (!early.stop()) return;
            show(ok && result && result.commands ? result.commands.map(one => ({id: "bar:" + one.id, command: one.id, text: one.name, divider: one.divider})) : []);
        });
    }
    // The page usually answers at once; if it does not, the menu opens without its entries.
    function setTimer(then) { patience.then = then; patience.restart(); return {stop: () => { const waits = patience.running; patience.stop(); return waits }} }
    Timer { id: patience; property var then; interval: 260; onTriggered: then() }
    Connections { target: tools.frame; ignoreUnknownSignals: true; function onFullScreenSwitched(on) { tools.full = tools.frame.isFullScreen() } }

    // A click on the bar leaves the keyboard with the page.
    component Tool: IconButton { focusPolicy: Qt.TabFocus }
    spacing: 4
    // Emby's own bar for the music that goes on under every page is hidden with the web page.
    Row {
        id: music
        readonly property var song: tools.bar.nowPlaying || null
        objectName: "bar-music"
        visible: song !== null
        anchors.verticalCenter: parent.verticalCenter
        Pill {
            objectName: "bar-song"
            height: 40; focusPolicy: Qt.TabFocus; look: "quiet"; glyph: "audio"; letter: 13; side: 11
            text: tools.tight || !music.song ? "" : music.song.title
            width: Math.min(implicitWidth, 200)
            tip: music.song ? "正在播放：" + music.song.title + (music.song.artist ? "，" + music.song.artist : "") : ""
            onClicked: tools.go("nowPlaying")
        }
        Tool { objectName: "bar-pause"; glyph: music.song && music.song.paused ? "play" : "pause"; tip: music.song && music.song.paused ? "继续播放" : "暂停"; onClicked: Ui.call("ui", {open: "media", command: "playPause"}) }
        Tool { objectName: "bar-skip"; visible: !Theme.narrow; glyph: "skip"; tip: "下一首"; onClicked: Ui.call("ui", {open: "media", command: "next"}) }
        Tool { objectName: "bar-stop"; visible: !Theme.narrow; glyph: "close"; tip: "停止播放"; onClicked: Ui.call("ui", {open: "media", command: "stop"}) }
    }
    Tool { objectName: "bar-search"; visible: tools.search && tools.bar.canSearch !== false; glyph: "search"; tip: "搜索"; onClicked: tools.go("search") }
    Tool { objectName: "bar-watch"; visible: !!(tools.bar.watch && tools.bar.watch.shown); glyph: "group"; tip: tools.bar.watch && tools.bar.watch.label || "一起看"; onClicked: tools.go("watch") }
    Tool { objectName: "bar-messages"; visible: !!(tools.bar.messages && tools.bar.messages.shown); glyph: "bell"; dot: !!(tools.bar.messages && tools.bar.messages.unread); tip: dot ? "消息中心，" + tools.bar.messages.unread + " 条未读消息" : "消息中心"; onClicked: tools.go("messages") }
    Tool { objectName: "bar-update"; visible: !!(tools.bar.update && tools.bar.update.shown); glyph: "update"; dot: !!(tools.bar.update && tools.bar.update.actionable); tip: tools.bar.update && tools.bar.update.label || "客户端更新"; onClicked: tools.go("update") }
    Rectangle { width: 1; height: 18; color: "#2effffff"; anchors.verticalCenter: parent.verticalCenter }
    Tool { objectName: "bar-settings"; glyph: "gear"; tip: "设置"; onClicked: tools.go("settings") }
    Tool { objectName: "bar-full"; visible: tools.frame !== null || typeof components === "undefined"; glyph: tools.full ? "windowed" : "fullscreen"; glyphSize: 19; tip: (tools.full ? "退出全屏，恢复窗口" : "切换为全屏") + (Kit.mac ? "（⌃⌘F）" : "（F11）"); onClicked: tools.go("full") }
    Pill {
        objectName: "bar-server"
        visible: !!tools.session.serverName && !Theme.narrow
        height: 40; focusPolicy: Qt.TabFocus; look: "quiet"; glyph: "server"; letter: 13; side: 11
        text: tools.tight ? "" : tools.session.serverName || ""
        width: Math.min(implicitWidth, 190)
        tip: "当前服务器：" + (tools.session.serverName || "") + "。切换服务器"
        onClicked: tools.go("switchServer")
    }
    Item { width: 4; height: 1 }
    Press {
        id: person
        objectName: "bar-account"
        width: 36; height: 36; anchors.verticalCenter: parent.verticalCenter
        tip: "账户与更多菜单"; focusPolicy: Qt.TabFocus
        background: Picture { radius: 18; color: person.hot ? "#33ffffff" : "#18ffffff"; line: "#40ffffff"; source: tools.session.avatar || "" }
        contentItem: Item { Icon { visible: !person.background.ready; anchors.centerIn: parent; width: 20; height: 20; name: "person"; color: Theme.tool } }
        onClicked: tools.account()
    }
}
