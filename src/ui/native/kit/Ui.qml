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

    // done(ok, result) is optional; without it a failure is said in a notice.
    function call(method, args, done) {
        if (!host) return "";
        return host.call(method, args || {}, function(ok, result) {
            if (done) done(ok, result);
            else if (!ok && !["gone", "cancelled", "signed-out"].includes(result && result.code)) ui.say("没有做成，请再试一次");
        });
    }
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
    function menu(anchor, items, chosen, options) {
        closeMenu(false);
        hideTip();
        if (!layer || !items || !items.length) return null;
        openMenu = menuPane.createObject(layer, Object.assign({anchorItem: anchor, items: items, chosen: chosen || null}, options || {}));
        openMenu.gone.connect(function() { ui.openMenu = null });
        return openMenu;
    }
    readonly property var menuIcons: ({play: "play", resume: "play", playfrombeginning: "refresh", queue: "list", queuenext: "list", shuffle: "dice", instantmix: "dice", trailer: "video", playtrailer: "video", markplayed: "seen", markunplayed: "hidden",
        favorite: "heart", unfavorite: "heart-on", addtoplaylist: "plus", addtocollection: "plus", download: "download", sync: "download", refresh: "refresh", edit: "tune", editimages: "image", editsubtitles: "subtitles", identify: "search",
        "delete": "trash", share: "out", record: "video", moremediainfo: "info"})
    function menuIcon(command) { return menuIcons[String(command).toLowerCase()] || "" }     // of Emby's own commands
    function closeMenu(giveBack) { if (openMenu) openMenu.close(giveBack !== false) }

    // ---- Tips ------------------------------------------------------------------------------
    property Item tipFor: null
    property string tipText: ""
    function showTip(item, text) { tipText = text; tipFor = item }
    function hideTip(item) { if (!item || item === tipFor) { tipFor = null; tipText = "" } }

    // What Back closes before the page is asked.
    function handleBack() {
        if (openMenu) { closeMenu(); return true }
        return false;
    }
}
