import QtQuick
import Tigerest.Native
import "../kit"

// Keep the same poster field, list, toolbar, filter editor, actions and
// navigation as an indexed library. The server supplies one directory at a time.
WallPage {
    id: page
    objectName: "library-browser"
    browser: page
    property var directory: ({})
    property var parents: []
    property var rows: []
    property var byId: new Map()
    property var detail: null
    property int total: -1
    property int next: -1
    property int revision: 0
    property int serial: 0
    property bool reading: false
    property bool failed: false
    property string selected: ""
    property string term: ""
    byPinyin: false
    property string order: "name"
    property string aside: ""                      // the other direction than the order's own: "asc" or "desc"
    property string layoutMode: "poster"
    property var choices: ({})
    property var draft: ({})
    property string group: ""
    readonly property bool playlist: directory.type === "Playlist"
    readonly property var sorts: (playlist ? [["list", "列表顺序", ""]] : []).concat([["name", "名称", "asc"], ["added", "添加时间", "desc"], ["played", "最近播放", "desc"], ["duration", "时长", "desc"]])
    readonly property string own: { const one = sorts.find(one => one[0] === order); return one ? one[2] : "" }
    function orderBy(value, to, turn) {
        const same = !value || value === order, now = aside || own;
        if (!same) { order = value; aside = "" }
        const wish = to || (same && turn ? now === "asc" ? "desc" : "asc" : aside);
        aside = own && wish !== own ? wish : "";
        refresh("sort");
    }
    readonly property var facets: [
        ["filter", "内容类型", 2, "", 0, 4, 1, [["video", "视频"], ["photo", "照片"], ["audio", "音频"], ["folder", "文件夹"]]],
        ["state", "观看状态", 2, "", 0, 3, 1, [["unplayed", "未看过"], ["played", "看过"], ["favorite", "已收藏"]]]
    ]
    readonly property var columns: [["", ""], ["name", "名称", "c-name"], ["duration", "类型 · 时长", "c-quarter"],
                                    ["added", "添加时间", "c-updated"], ["played", "状态", "c-state"]]
    readonly property var kinds: ({folder: "文件夹", photo: "照片", audio: "音频", video: "视频", file: "文件"})
    readonly property var worksByType: ({Series: "剧集", Season: "季", Movie: "电影", Episode: "单集"})
    readonly property var typeNames: Object.assign({BoxSet: "合集", Playlist: "播放列表", MusicAlbum: "专辑", MusicArtist: "歌手", PhotoAlbum: "相册", Person: "人物", Book: "书籍"}, worksByType)
    function enterDirectory(how) {
        if (how === "back" && directory.id) { fill(true); return }
        parents = [];
        const root = view.browse || (view.name === "favorites"
            ? {id: "tigerest-favorites", title: "我的收藏", kind: "favorites"}
            : {id: view.itemId, title: "媒体详情", kind: "item"});
        load(root);
    }
    function load(row) {
        directory = row;
        detail = null; cut = strayed = false;
        term = row.text || "";
        choices = {};
        if (playlist !== (order === "list")) { order = playlist ? "list" : "name"; aside = "" }
        selected = "";
        if (!["folder", "favorites", "item", "search"].includes(row.kind)) {
            status = {state: "file", name: row.title};
            detail = row;
            return;
        }
        refresh("open");
    }
    function refresh(reason) {
        debounce.stop();
        ++revision;
        next = -1;
        reading = failed = cut = false;
        status = {state: "loading", name: directory.title, text: "正在读取媒体库…"};
        // Until the answer is there the posters on show can still be used.
        if (reason === "open") { clear(); blank = true; stripSaid({none: true}); showTop() }
        if (directory.kind === "search" && !term.trim()) {
            clear();
            publishRows([], reason, 0);
            if (reason === "open") Qt.callLater(searchHere);
            return;
        }
        next = 0;
        readMore(reason);
    }
    function clear() { rows = []; byId = new Map(); selected = ""; total = -1 }
    Timer { id: debounce; interval: 280; onTriggered: page.refresh("text") }
    // What the bridge is asked for: this directory as it is filtered and ordered now.
    function place(more) {
        return Object.assign({id: directory.id, kind: directory.kind, type: directory.type || "", text: term.trim(),
            filter: choices.filter || "", state: choices.state || "", order: order, direction: aside || own}, more);
    }
    function prepared(item) {
        const row = Object.assign({}, item);
        if (!row.picture) row.picture = "media-icon:" + row.kind;
        row.caption = metadata(row);
        annotate(row);
        return row;
    }
    cutWaits: reading
    function readMore(reason) {
        if (reading || next < 0) return;
        const token = ++revision, start = next, here = directory;
        reading = true; failed = false;
        Ui.call("wall.browse", place({offset: start}), (ok, result) => {
            if (!page || token !== page.revision) return;
            page.reading = false;
            if (ok && result && result.item) { page.load(result.item); return }
            if (!ok || !result || !result.rows || typeof result.rows.length !== "number") {
                page.failed = true; page.cut = start > 0;
                if (start) page.publishRows([], "data", 0);
                else { page.blank = true; page.status = {state: "failed", text: "未能读取内容", name: here.title} }
                return;
            }
            if (!start && reason === "text" && !result.rows.length && page.holdBack()) return;
            page.cut = false;
            if (!start) page.clear();
            const more = [];
            for (const item of result.rows) {
                if (!item.id || page.byId.has(item.id)) continue;
                const row = page.prepared(item);
                page.byId.set(row.id, row);
                more.push(row);
            }
            page.next = more.length && result.next > start ? result.next : -1;
            page.total = result.total;
            page.rows = page.rows.concat(more);
            if (!start && more.length) page.selected = more[0].id;
            page.publishRows(more, reason, 0);
            if (page.next >= 0) Qt.callLater(page.fill);
        });
    }
    // again: also after a failure, once for each time that somebody comes to the end.
    onNearEndChanged: if (nearEnd) Qt.callLater(fill, true)
    function fill(again) {
        if (current && !reading && !debounce.running && next >= 0 && (again === true || !failed) && (detail ? again === true && lastPhotos : nearEnd)) readMore("data");
    }
    function annotate(row) {
        row.status = row.played ? "已看完" : row.percent > 0 ? "已播放 " + Math.floor(row.percent) + "%" : row.favorite ? "已收藏" : "";
        row.subtitle = [row.year, row.status].filter(Boolean).join(" · ");
    }
    Connections {
        target: Ui
        function onHeard(topic, data) {
            if (topic === "library") { page.drop(data.removed || []); return }
            if (topic !== "userData" || !page.rows.length) return;
            const favorites = page.directory.kind === "favorites" || page.choices.state === "favorite", gone = [];
            let changed = false;
            for (const mark of data.items || []) {
                const row = page.byId.get(mark.itemId);
                if (!row) continue;
                const percent = mark.percent || (row.seconds ? Math.min(100, (mark.positionTicks || 0) / (row.seconds * 100000)) : 0);
                if (row.played === mark.played && row.favorite === mark.favorite && Math.floor(percent) === Math.floor(row.percent)) continue;
                row.played = mark.played; row.favorite = mark.favorite; row.percent = percent;
                page.annotate(row);
                changed = true;
                if (favorites && !row.favorite) gone.push(row.id);
            }
            if (gone.length) page.drop(gone);
            else if (changed && page.shown) page.publishRows(page.rows, "update", 0);
        }
    }
    // They are no longer here: deleted, or no favourites any more.
    function drop(ids) {
        const gone = new Set(ids);
        parents = parents.map(old => {
            const left = old.rows.filter(row => !gone.has(row.id)), fewer = old.rows.length - left.length;
            return !fewer ? old : Object.assign({}, old, {rows: left, next: old.next > 0 ? old.next - fewer : old.next, total: old.total > 0 ? old.total - fewer : old.total});
        });
        const left = rows.filter(row => !gone.has(row.id)), fewer = rows.length - left.length;
        if (!fewer) return;
        const at = rows.findIndex(row => row.id === selected);
        rows = left;
        for (const id of gone) byId.delete(id);
        if (total > 0) total = Math.max(left.length, total - fewer);
        if (next > 0) next = Math.max(0, next - fewer);
        if (gone.has(selected)) selected = left.length ? left[Math.max(0, Math.min(at, left.length - 1))].id : "";
        if (detail && gone.has(detail.id)) detail = null;
        if (shown) publishRows(rows, "update", 0);
    }
    function metadata(row) {
        const time = row.seconds > 0 ? Math.floor(row.seconds / 60) + ":" + String(row.seconds % 60).padStart(2, "0") : "";
        return [typeNames[row.type] || kinds[row.kind] || "文件", time].filter(Boolean).join(" · ");
    }
    function positions(values, facet) {
        const i = facet[7].findIndex(option => option[0] === values[facet[0]]);
        return i < 0 ? [] : [i];
    }
    function publishRows(more, reason, y) {
        const append = reason === "view" || reason === "data", keep = append || reason === "update";
        // How much a search finds is known when all of it has been read.
        const known = total >= 0 && directory.kind !== "search";
        const text = (known ? total : rows.length) + (!known && next >= 0 ? "+" : "") + " 项";
        const chips = [], rail = [], presets = [["all", null, !choices.filter && !choices.state && !term, "全部"]];
        for (const facet of facets) {
            const key = facet[0], picked = positions(choices, facet);
            rail.push([key, facet[7].map((one, i) => [i, -1]), picked]);
            if (picked.length) chips.push(["facet", key, choices[key], facet[7][picked[0]][1]]);
            if (key === "filter") for (const one of facet[7]) presets.push([one[0], null, choices[key] === one[0], one[1]]);
        }
        presets.push(["random", null, false, "随机挑选"]);
        if (term) chips.push(["text", term]);
        const controls = {view: layoutMode, sort: order, direction: aside || own, sorts: sorts, text: term, rail: rail, presets: presets,
            chips: chips, total: "共 " + text, active: chips.length, clear: !!chips.length};
        const empty = directory.kind === "search" && !term.trim() ? "输入名称搜索所有媒体库" : chips.length ? "没有符合条件的内容" : "这里还没有内容";
        status = {state: "cards", name: directory.title};
        cards.directory(more, append, {directory: true, count: text, hint: directory.kind === "search" ? "搜索所有媒体库" : "搜索名称",
                facets: facets, columns: columns, failed: failed ? "未能读取下一页" : ""},
            {seq: ++serial, reason: reason === "update" ? "data" : reason, keep: keep, scroll: y, focus: selected, textSeq: typings, controls: controls,
                empty: rows.length ? "" : empty});
        focusRow(selected);
    }
    function focusRow(id) {
        const row = byId.get(id);
        if (!row) { stripSaid({none: true}); return }
        selected = id;
        const playable = plays(row);
        const text = [row.caption, row.status].filter(Boolean).join(" · ");
        stripSaid({id: row.id, name: row.title, image: row.picture || "", original: row.year ? String(row.year) : "",
            summary: row.added ? "添加于 " + row.added : "", progress: {text: text, parts: [[text, 0]]},
            main: {text: playable ? playText(row) : actionOf(row), act: playable ? "play" : "open"},
            detail: !!worksByType[row.type] && playable});
    }
    // A book is read in the server's own reader, which is started like a player.
    function plays(row) { return row.kind === "audio" || row.kind === "video" || row.reads === true }
    function playText(row) { return row.reads ? "阅读" : row.percent > 0 ? "继续播放" : "播放" }
    function actionOf(row) {
        if (worksByType[row.type]) return "作品详情";
        return row.kind === "folder" ? row.type === "Person" || row.type === "MusicArtist" ? "查看作品" : "打开" + (typeNames[row.type] || "文件夹") : row.kind === "photo" ? "查看照片" : row.kind === "file" ? "文件信息" : "播放";
    }
    function visit(id, from) {
        const row = byId.get(id);
        if (!row || detail) return;
        focusRow(id);
        openRow(row, from);
    }
    function openRow(row, from) {
        if (worksByType[row.type]) {
            Ui.openItem({id: row.id, type: row.type, title: row.title, picture: row.picture, from: from || undefined, origin: "detail"});
        } else if (row.kind === "folder") {
            parents = parents.concat([{directory: directory, rows: rows, selected: selected, next: next, total: total,
                choices: choices, term: term, order: order, aside: aside, layout: layoutMode, y: scrollTop}]);
            load(row);
        } else if (row.kind === "video" || row.kind === "audio") playRow(row);
        else detail = row;
    }
    function playRow(row) {
        if (!row) return;
        const at = rows.indexOf(row), said = ok => { if (!ok) Ui.say("无法播放，请稍后重试") };
        // After a song the next one of its list follows. What a search has found is no list.
        if (row.kind === "audio" && at >= 0 && directory.kind !== "search") Ui.call("wall.playFrom", place({song: row.id, offset: at}), said);
        else Ui.call("play", {id: row.id, position: "resume", reads: row.reads || undefined}, said);
    }
    // 随机挑选, out of the whole directory: what has not been read yet is asked for by its place.
    function pick() {
        if (next < 0 || total <= rows.length) return point(rows[Math.floor(rows.length * Math.random())]);
        const here = directory;
        Ui.call("wall.browse", place({offset: Math.floor(total * Math.random())}), (ok, result) => {
            if (!page || page.directory !== here || page.detail || !page.current) return;
            const item = ok && result && result.rows && result.rows[0];
            if (!item) { Ui.say("没能读取，请再试一次"); return }
            if (page.byId.has(item.id)) return page.point(page.byId.get(item.id));
            const row = page.prepared(item);
            if (page.worksByType[row.type] || row.kind === "folder") page.openRow(row, null);
            else page.detail = row;
        });
    }
    function point(row) {
        if (!row) return;
        revealed({id: row.id, why: "random"});
        focusRow(row.id);
    }
    function backDirectory() {
        if (detail && rows.length) {
            detail = null;
            if (strayed) revealed({id: selected, why: "back"});
            strayed = false;
            toWall();
            Qt.callLater(fill);
            return true;
        }
        if (!parents.length) return Ui.stage.exitLibrary(false);
        debounce.stop();
        ++revision;
        const last = parents[parents.length - 1];
        parents = parents.slice(0, -1);
        reading = failed = cut = false;
        directory = last.directory; detail = null;
        choices = last.choices; term = last.term; order = last.order; aside = last.aside; layoutMode = last.layout;
        rows = last.rows; total = last.total; next = last.next; selected = last.selected;
        byId = new Map();
        for (const row of rows) byId.set(row.id, row);
        publishRows(rows, "back", last.y);
        toWall();
        Qt.callLater(fill, true);
        return true;
    }
    function menuFor(id, anchor, at) {
        const row = byId.get(id);
        if (!row) return;
        const own = [{id: "open", text: actionOf(row), icon: Ui.menuIcon("open")}];
        // For a folder, an album or a photo the server's own 播放 stays: all of it, or as a slide show.
        const ours = ["open", "info"].concat(worksByType[row.type] || plays(row) ? ["play", "resume"] : []);
        if (worksByType[row.type]) own.unshift({id: "play", text: "播放", icon: "play"});
        else if (row.reads) own.unshift({id: "play", text: "阅读", icon: "play"});
        else if (row.kind === "video" || row.kind === "audio") own.push({id: "detail", text: "文件信息", icon: "info"});
        Ui.askMenu(anchor, {
            ask: ["menu", {id: id}], covers: ours, own: own, always: true,
            still: () => current && !busy && byId.get(id) === row,
            chosen: (what, one) => {
                if (what === "play") playRow(row);
                else if (what === "open") visit(id, null);
                else if (what === "detail") detail = row;
                else {
                    const rect = placeOf(id) || Kit.rectIn(anchor, page);
                    Ui.call("menuRun", {id: id, command: one.command, rect: {x: rect.x, y: rect.y, w: rect.width, h: rect.height}});
                }
            }
        }, Object.assign({title: row.title}, at ? {point: at} : {alignRight: true}));
    }
    function toggle(values, key, value) {
        const result = Object.assign({}, values);
        result[key] = result[key] === value ? "" : value;
        return result;
    }
    function editChoices(action, args) {
        if (action === "editorClose" || action === "editorApply") {
            Ui.hear("wall.editor", {lib: library, open: false});
            if (action === "editorApply") { choices = draft; refresh("facet") }
            return;
        }
        if (action === "editorOpen") { group = args.key || "filter"; draft = choices }
        if (action === "editorToggle") draft = toggle(draft, args.key, args.value);
        if (action === "editorClear") draft = toggle(draft, args.key, "");
        if (action === "editorReset") draft = {};
        if (action === "editorGroup") group = args.key;
        const picked = {};
        for (const facet of facets) picked[facet[0]] = positions(draft, facet);
        Ui.hear("wall.editor", {lib: library, open: true, key: group, title: "筛选", draft: picked, counts: {}, apply: "应用筛选"});
    }
    function directoryCall(action, args, done) {
        if (action === "focus") focusRow(args.id);
        else if (action === "play") playRow(byId.get(args.id));
        else if (action === "retry") { if (next > 0) readMore("data"); else refresh("open") }
        else if (action === "view") { layoutMode = args.value; publishRows([], "view", 0) }
        else if (action === "text") { term = args.value; ++revision; debounce.restart() }
        else if (action === "sort") orderBy(args.value, args.direction, args.turn);
        else if (action === "clearText") { term = ""; refresh("text") }
        else if (action === "reset" || (action === "preset" && args.key === "all")) { choices = {}; term = ""; refresh("preset") }
        else if (action === "preset") { choices = toggle(choices, "filter", args.key); refresh("preset") }
        else if (action === "facet" || action === "clear") { choices = toggle(choices, args.key, args.value || ""); refresh("facet") }
        else if (action.startsWith("editor")) editChoices(action, args);
        else if (action === "random") pick();
        if (done) done(true, {});
        return "";
    }

    // ---- One of them, large ----------------------------------------------------------------
    // The photos that have been read, if the one on show is of this directory.
    readonly property bool among: detail !== null && detail.kind === "photo" && byId.get(detail.id) === detail
    readonly property var photos: !detail ? [] : among && rows.length ? rows.filter(row => row.kind === "photo") : [detail]
    readonly property int photoAt: Math.max(0, photos.indexOf(detail))
    readonly property bool lastPhotos: among && photos.length - photoAt < 4
    property bool strayed: false                   // it is not the one any more that was opened
    onDetailChanged: if (detail) Qt.callLater(fill, true)
    function turned(by) {
        const row = photos[photoAt + by];
        if (row) { focusRow(row.id); detail = row; strayed = true } else if (by > 0) fill(true);
    }
    // The arrow keys while it is on show: they do not reach what lies under it.
    function previewStep(dx, dy) {
        if (detail.kind === "photo") { if (dx) deck.turn(dx) }
        else (dx + dy > 0 && preview.playable ? startPlay : close).forceActiveFocus(Qt.TabFocusReason);
    }
    // Full-size photos and standalone files never open a browser tab.
    Rectangle {
        id: preview
        objectName: "directory-preview"
        visible: !!page.detail
        anchors.fill: parent
        color: Theme.ground; z: 10
        Rectangle { z: -1; anchors { fill: parent; leftMargin: -Theme.overLeft; topMargin: -Theme.overTop; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom } color: Theme.ground }
        readonly property var row: page.detail || ({})
        readonly property bool playable: page.plays(row)
        readonly property rect room: Qt.rect(page.cardEdge, 60, Math.max(1, width - 2 * page.cardEdge), Math.max(1, height - 60 - (playable ? 112 : 58)))
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: event => event.accepted = true }
        PhotoDeck {
            id: deck
            objectName: "photo-deck"
            // An enlarged one goes under the system's bars as well.
            anchors { fill: parent; leftMargin: -Theme.overLeft; topMargin: -Theme.overTop; rightMargin: -Theme.overRight; bottomMargin: -Theme.overBottom }
            photos: page.photos; at: page.photoAt
            room: Qt.rect(preview.room.x + Theme.overLeft, preview.room.y + Theme.overTop, preview.room.width, preview.room.height)
            onTurned: by => page.turned(by)
        }
        // An enlarged photo has the whole page: only the way back stays over it.
        Item {
            anchors.fill: parent
            visible: opacity > 0; opacity: deck.enlarged ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
            Label { x: close.x + 48; width: Math.max(1, parent.width - x - page.cardEdge); height: 56; text: preview.row.title || ""; font.pixelSize: Theme.size.row; weight: Font.Bold }
            Label { x: preview.room.x; y: preview.room.y + preview.room.height + 8; height: 30; width: preview.room.width; text: page.metadata(preview.row); color: Theme.muted }
        }
        IconButton {
            id: close
            x: page.cardEdge; y: 10; width: 36; height: 36; reach: [10, 10, 10, 10]; glyph: "back"; tip: "返回"; onClicked: page.goBack()
            background: Rectangle { radius: 18; color: deck.enlarged ? "#eb202532" : close.hot ? Theme.fill : "#00ffffff"; Behavior on color { ColorAnimation { duration: Theme.time(Theme.quick) } } }
        }
        Pill { id: startPlay; x: preview.room.x; y: preview.room.y + preview.room.height + 47; visible: preview.playable; glyph: "play"; look: "main"; text: page.playText(preview.row); onClicked: page.playRow(preview.row) }
        onVisibleChanged: if (visible) (playable ? startPlay : close).forceActiveFocus()
    }
}
