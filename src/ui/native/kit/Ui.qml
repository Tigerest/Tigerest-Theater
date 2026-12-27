pragma Singleton
import QtQuick
import Tigerest.Native

// What pages and parts share: the bridge, menus, notices, tips, and the last thing said about each topic.
QtObject {
    id: ui

    property var host: null                    // nativePages
    property Item stage: null
    property Item layer: null                  // over everything of the stage: menus, tips, notices
    property bool busy: false                  // the native pages are covered: nothing may move

    // ---- The bridge ------------------------------------------------------------------------
    property var last: ({})
    signal heard(string topic, var data)       // see Topic.qml for a page that is made later
    // As text: what comes from C++ as a value is converted again for everyone who listens (13 ms for 200 episodes, 3 this way).
    function read(topic, json) { let data; try { data = JSON.parse(json) } catch (error) { console.warn("not JSON:", topic); return } hear(topic, data) }
    function hear(topic, data) { last[topic] = data; heard(topic, data) }
    function forget() { last = ({}); closeMenu(false) }

    // The stage may begin below the system's bar and stand on a scale of its own; the web page fills the window, or begins at webLeft, webTop.
    property real webScale: 1
    property real webLeft: 0                       // in the stage's own pixels; on iPhone and iPad below the
    property real webTop: 0                        // status bar and beside the cut-out
    function toWeb(rect) {
        return {x: (rect.x + Theme.overLeft - webLeft) * webScale, y: (rect.y + Theme.overTop - webTop) * webScale, w: (rect.w === undefined ? rect.width : rect.w) * webScale, h: (rect.h === undefined ? rect.height : rect.h) * webScale};
    }
    function fromWeb(rect) { return Qt.rect(rect.x / webScale + webLeft - Theme.overLeft, rect.y / webScale + webTop - Theme.overTop, rect.w / webScale, rect.h / webScale) }

    // done(ok, result) is optional; without it a failure is said in a notice. args.rect: a place on the stage.
    function call(method, args, done) {
        if (!host) return "";
        if (args && args.rect) args = Object.assign({}, args, {rect: toWeb(args.rect)});
        return host.call(method, args || {}, function(ok, result) {
            if (done) done(ok, result); else if (!ok) ui.failed(result);
        });
    }
    function failed(result) { if (!["gone", "cancelled", "signed-out"].includes(result && result.code)) say("没有做成，请再试一次") }
    // Opens a work. card: {id, type, title?, picture?, from?: the Item its picture is in, radius?, method?, args?}
    // The stage begins to move at once; see openItem() there.
    function openItem(card) { if (stage && stage.openItem) stage.openItem(card); else call(card.method || "open", card.args || {to: "item", id: card.id}) }

    // ---- Notices ---------------------------------------------------------------------------
    signal said(string text, string action, var acted)
    function say(text, action, acted) { said(text, action || "", acted) }

    // ---- Menus -----------------------------------------------------------------------------
    // items: [{id, text, icon?, note?, checked?, danger?, disabled?, divider?: a line below, head?: only a heading}]
    // chosen(id, item). options: {width?, alignRight?, point?: Qt.point in the anchor, title?, closed?}
    property Item openMenu: null
    readonly property Component menuPane: Component { MenuPane {} }
    function menu(anchor, items, chosen, options) { dropMenu(); return unfold(anchor, items, chosen, options) }
    function unfold(anchor, items, chosen, options) {
        if (openMenu) openMenu.close(false);
        hideTip();
        if (!layer || !items || !items.length) return null;
        openMenu = menuPane.createObject(layer, Object.assign({anchorItem: anchor, items: items, chosen: chosen || null}, options || {}));
        openMenu.gone.connect(function() { ui.openMenu = null });
        return openMenu;
    }
    function closeMenu(giveBack) { dropMenu(); if (openMenu) openMenu.close(giveBack !== false) }

    // The menu of a work (or of the bar): what we can do with it ourselves, and what Emby and its plugins have for it.
    // They are asked every time, for a command turns over: favorite becomes unfavorite. When the answer takes long the
    // menu opens with our entries and the rest joins them when it comes. Only what was asked for last opens a menu, and
    // whoever goes on to something else before it is there gets none.
    //   about.ask      [method, args], answered as the bridge's menu
    //   about.own      our entries, if there are any. They are there while Emby has not answered, and then they stay
    //   about.always   also when it answers in time. Otherwise the menu is Emby's alone then
    //   about.covers   the commands of Emby that one of ours stands for
    //   about.chosen   (id, entry); entry.command is set for Emby's
    //   about.still    () -> false: too late for a menu, something else is shown by now
    property int asking: 0
    readonly property Timer patience: Timer { property var then: null; interval: 260; onTriggered: then() }
    onBusyChanged: if (busy) dropMenu()
    readonly property Connections touches: Connections { target: Kit; enabled: ui.patience.running; function onTouched() { ui.dropMenu() } }
    function dropMenu() { ++asking; patience.stop() }          // what was asked for opens nothing any more
    function askMenu(anchor, about, options) {
        dropMenu();
        const turn = asking, own = about.own || [], covers = about.covers || [], still = () => turn === asking && (!about.still || about.still());
        let menu = null;
        // word: a line in place of what is not there (yet).
        const entries = (commands, word) => {
            const ours = menu !== null || about.always === true || !commands.length, all = own.map(one => Object.assign({}, one));
            const rest = word ? [{id: "reading", text: word, disabled: true}] : commands.filter(one => !ours || !covers.includes(one.id)).map(ofEmby);
            if (!ours) return rest;
            if (all.length && rest.length) all[all.length - 1].divider = true;
            return all.concat(rest);
        };
        patience.then = () => { if (still()) menu = unfold(anchor, entries([], "正在读取更多…"), about.chosen, options) };
        patience.restart();
        call(about.ask[0], about.ask[1], (ok, result) => {
            if (turn !== asking) return;
            patience.stop();
            if (menu ? openMenu !== menu : !still()) return;
            const list = ok && result ? entries(result.commands || []) : own.length ? entries([], "更多操作没有读到") : [];
            if (!list.length) { closeMenu(); say(ok ? "这里没有更多可做的事" : "菜单没有读到，请再试一次") }
            else if (menu) menu.put(list);
            else unfold(anchor, list, about.chosen, options);
        });
    }
    // Of Emby's own commands, and of ours that do the same.
    readonly property var menuIcons: ({open: "next", play: "play", resume: "play", playallfromhere: "play", playfrombeginning: "restart", restart: "restart", queue: "list", queuenext: "list", shuffle: "dice", instantmix: "dice", trailer: "video", playtrailer: "video",
        markplayed: "seen", played: "seen", markunplayed: "hidden", unplayed: "hidden", favorite: "heart", addtofavorites: "heart", unfavorite: "heart-on", removefromfavorites: "heart-on", addtoplaylist: "plus", addtocollection: "plus",
        download: "download", downloadall: "download", sync: "download", synclocal: "download", convert: "video", record: "video", canceltimer: "close", cancelseriestimer: "close", refresh: "refresh", scan: "refresh", edit: "tune", editmetadata: "tune", editimages: "image",
        editsubtitles: "subtitles", identify: "search", resetmetadata: "close", mergeversions: "library", multiselect: "check", showmissingepisodes: "lines", lyrics: "lines", copytoclipboard: "lines", moveupinorder: "up", movedowninorder: "down",
        "delete": "trash", share: "out", manageaccess: "person", leaveshareditems: "person", preview: "image", moremediainfo: "info", info: "info", link: "info"})
    function menuIcon(command) { const name = String(command).toLowerCase(); return menuIcons[name] || (name.startsWith("removefrom") ? "minus" : "") }
    function ofEmby(one) { return {id: "emby:" + one.id, command: one.id, text: one.name, icon: menuIcon(one.id), divider: one.divider === true, danger: /^delete/i.test(one.id)} }

    // On the way back the stage gives a page its keys without a ring. It was left by keyboard: then the ring is there again.
    // (forceActiveFocus() does nothing on an item that has the focus already.)
    function ringAgain(page) { const item = page.activeFocus ? page.Window.activeFocusItem : null; if (item && item.focusReason !== undefined) item.focusReason = Qt.TabFocusReason }

    // ---- Tips ------------------------------------------------------------------------------
    property Item tipFor: null
    property string tipText: ""
    function showTip(item, text) { tipText = text; tipFor = item }
    function hideTip(item) { if (!item || item === tipFor) { tipFor = null; tipText = "" } }

    // ---- Libraries -------------------------------------------------------------------------
    // Every library of the user, of which the home may show only a few.
    readonly property var libraries: host && host.bar && host.bar.folders || []
    function openLibrary(id) {
        // An already open wall behind a directory will not produce a new route.
        if (stage && stage.returnToWall && stage.returnToWall(id)) return;
        call("open", {to: "library", id: id, origin: "bar"});
    }
    // here: the one that is shown already.
    function chooseLibrary(anchor, here) {
        if (libraries.length === 1) openLibrary(libraries[0].id);
        else menu(anchor, libraries.map(one => ({id: one.id, text: one.name, checked: one.id === here, icon: one.collectionType === "movies" ? "video" : one.collectionType === "music" ? "audio" : "library"})), id => { if (id !== here) openLibrary(id) });
    }

    // What Back closes before the page is asked.
    function handleBack() {
        if (openMenu) { closeMenu(); return true }
        return false;
    }
}
