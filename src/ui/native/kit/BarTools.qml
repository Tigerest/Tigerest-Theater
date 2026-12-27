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
    // Leave the page name, Back and the music controls a full touch target.
    // Commands that do not fit remain reachable under the account.
    readonly property bool compact: Kit.mobile && (Theme.width < 500 || (music.song !== null && Theme.width < 960))
    property bool full: frame ? frame.isFullScreen() : false
    signal wanted(string what)                     // instead of the usual way: set handled
    property var handled: null                     // function(what) -> true when the page did it itself

    function go(what) {
        if (handled && handled(what)) return;
        if (what === "search") Ui.call("open", {to: "search", origin: "bar"});
        else if (what === "full") { if (frame) frame.setFullScreen(!frame.isFullScreen()) }      // as it is, whatever the picture says
        else if (what === "minimize") { if (frame) frame.minimize() }
        else Ui.call("ui", {open: what});
    }
    // What has no button of its own: the account, the server, and what Emby and its plugins keep in
    // the web page's header and drawer (without the libraries: they are under 媒体库, and under the name of the wall).
    function account() {
        const own = [{id: "userMenu", text: "账户", icon: "person"}, {id: "switchServer", text: "切换服务器", icon: "server", note: session.serverName || ""}];
        if (!Kit.mobile || bar.offline === true) own.push({id: "offline", text: "离线媒体", icon: "download"});
        if (!Kit.mobile) own.push({id: "localFiles", text: "打开本地文件", icon: "folder"});
        own[own.length - 1].divider = true;
        if (compact) {
            if (music.foldTitle) own.unshift({id: "nowPlaying", text: "正在播放", note: music.song.title || "", icon: "audio"});
            if (bar.watch && bar.watch.shown) own.unshift({id: "watch", text: bar.watch.label || "一起看", icon: "group"});
            if (bar.update && bar.update.shown) own.unshift({id: "update", text: bar.update.label || "客户端更新", icon: "update"});
        }
        Ui.askMenu(person, {ask: ["menu", {context: "bar"}], own: own, always: true, chosen: (id, item) => { if (item.command) Ui.call("menuRun", {context: "bar", command: item.command}); else tools.go(id) }}, {alignRight: true});
    }
    Connections { target: tools.frame; ignoreUnknownSignals: true; function onFullScreenSwitched(on) { tools.full = tools.frame.isFullScreen() } }

    // A click on the bar leaves the keyboard with the page.
    component Tool: IconButton { focusPolicy: Qt.TabFocus }
    spacing: 4
    // Emby's own bar for the music that goes on under every page is hidden with the web page.
    Row {
        id: music
        readonly property var song: tools.bar.nowPlaying || null
        // In a thin iPad split, keep play/pause in reach and move only
        // the link to the playing item into the account menu.
        readonly property bool foldTitle: Kit.mobile && Theme.width < 360 && song !== null
        objectName: "bar-music"
        visible: song !== null
        anchors.verticalCenter: parent.verticalCenter
        Pill {
            objectName: "bar-song"
            visible: !music.foldTitle
            height: 40; focusPolicy: Qt.TabFocus; look: "quiet"; glyph: "audio"; letter: 13; side: 11
            text: tools.tight || !music.song ? "" : music.song.title
            width: Math.min(implicitWidth, 200)
            tip: music.song ? "正在播放：" + music.song.title + (music.song.artist ? "，" + music.song.artist : "") : ""
            onClicked: tools.go("nowPlaying")
        }
        Tool { objectName: "bar-pause"; glyph: music.song && music.song.paused ? "play" : "pause"; tip: music.song && music.song.paused ? "继续播放" : "暂停"; onClicked: Ui.call("ui", {open: "media", command: "playPause"}) }
        Tool { objectName: "bar-skip"; visible: !Theme.narrow && !tools.compact; glyph: "skip"; tip: "下一首"; onClicked: Ui.call("ui", {open: "media", command: "next"}) }
        Tool { objectName: "bar-stop"; visible: !Theme.narrow && !tools.compact; glyph: "close"; tip: "停止播放"; onClicked: Ui.call("ui", {open: "media", command: "stop"}) }
    }
    Tool { objectName: "bar-search"; visible: tools.search && tools.bar.canSearch !== false; glyph: "search"; tip: "搜索"; onClicked: tools.go("search") }
    Tool { objectName: "bar-watch"; visible: !tools.compact && !!(tools.bar.watch && tools.bar.watch.shown); glyph: "group"; tip: tools.bar.watch && tools.bar.watch.label || "一起看"; onClicked: tools.go("watch") }
    Tool { objectName: "bar-messages"; visible: !!(tools.bar.messages && tools.bar.messages.shown); glyph: "bell"; dot: !!(tools.bar.messages && tools.bar.messages.unread); tip: dot ? "消息中心，" + tools.bar.messages.unread + " 条未读消息" : "消息中心"; onClicked: tools.go("messages") }
    Tool { objectName: "bar-update"; visible: !tools.compact && !!(tools.bar.update && tools.bar.update.shown); glyph: "update"; dot: !!(tools.bar.update && tools.bar.update.actionable); tip: tools.bar.update && tools.bar.update.label || "客户端更新"; onClicked: tools.go("update") }
    Rectangle { width: 1; height: 18; color: "#2effffff"; anchors.verticalCenter: parent.verticalCenter }
    Tool { objectName: "bar-settings"; glyph: "gear"; tip: "设置"; onClicked: tools.go("settings") }
    // In a window its own bar has this button; a Mac's full screen cannot be minimized.
    Tool { objectName: "bar-minimize"; visible: tools.full && !Kit.mac; glyph: "minus"; glyphSize: 19; tip: "最小化"; onClicked: tools.go("minimize") }
    Tool { objectName: "bar-full"; visible: !Kit.mobile && (tools.frame !== null || typeof components === "undefined"); glyph: tools.full ? "windowed" : "fullscreen"; glyphSize: 19; tip: (tools.full ? "退出全屏，恢复窗口" : "切换为全屏") + (Kit.mac ? "（⌃⌘F）" : "（F11）"); onClicked: tools.go("full") }
    Pill {
        objectName: "bar-server"
        visible: !!tools.session.serverName && !Theme.narrow && !tools.compact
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
        // Where the button of the update has no room, its dot is here: this menu leads to it.
        readonly property bool dot: tools.compact && !!(tools.bar.update && tools.bar.update.shown && tools.bar.update.actionable)
        width: 36; height: 36; reach: [4, 4, 4, 4]; anchors.verticalCenter: parent.verticalCenter
        tip: "账户与更多菜单" + (dot ? "，" + (tools.bar.update.label || "客户端更新") : ""); focusPolicy: Qt.TabFocus
        background: Picture { radius: 18; color: person.hot ? "#33ffffff" : "#18ffffff"; line: "#40ffffff"; source: tools.session.avatar || "" }
        contentItem: Item {
            Icon { visible: !person.background.ready; anchors.centerIn: parent; width: 20; height: 20; name: "person"; color: Theme.tool }
            Rectangle {
                objectName: "bar-account-dot"
                x: parent.width - width; y: 0; width: 10; height: 10; radius: 5; color: Theme.unread
                border { width: 2; color: "#171b24" }
                scale: person.dot ? 1 : 0; visible: scale > 0
                Behavior on scale { NumberAnimation { duration: Theme.time(320, "move"); easing.type: Easing.OutBack } }
            }
        }
        onClicked: tools.account()
    }
}
