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
    property string order: "name"
    property string layoutMode: "poster"
    property var choices: ({})
    property var draft: ({})
    property string group: ""
    readonly property var sorts: [["name", "名称"], ["added", "添加时间"], ["played", "最近播放"], ["duration", "时长"]]
    readonly property var facets: [
        ["filter", "内容类型", 2, "", 0, 4, 1, [["video", "视频"], ["photo", "照片"], ["audio", "音频"], ["folder", "文件夹"]]],
        ["state", "观看状态", 2, "", 0, 3, 1, [["unplayed", "未看过"], ["played", "看过"], ["favorite", "已收藏"]]]
    ]
    readonly property var columns: [["", ""], ["name", "名称", "c-name"], ["duration", "类型 · 时长", "c-quarter"],
                                    ["added", "添加时间", "c-updated"], ["played", "状态", "c-state"]]
    readonly property var kinds: ({folder: "文件夹", photo: "照片", audio: "音频", video: "视频", file: "文件"})
    readonly property var worksByType: ({Series: "剧集", Season: "季", Movie: "电影", Episode: "单集"})
    function enterDirectory(how) {
        if (how === "back" && directory.id) { fill(); return }
        parents = [];
        const root = view.browse || (view.name === "favorites"
            ? {id: "tigerest-favorites", title: "我的收藏", kind: "favorites"}
            : {id: view.itemId, title: "媒体详情", kind: "item"});
        load(root);
    }
    function load(row) {
        directory = row;
        detail = null;
        term = row.text || "";
        choices = {};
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
        rows = []; byId = new Map(); selected = ""; total = -1;
        reading = failed = false;
        status = {state: "loading", name: directory.title, text: "正在读取媒体库…"};
        if (reason === "open") { blank = true; stripSaid({none: true}); showTop() }
        if (directory.kind === "search" && !term.trim()) {
            publishRows([], reason, 0);
            if (reason === "open") Qt.callLater(searchHere);
            return;
        }
        next = 0;
        readMore(reason);
    }
    Timer { id: debounce; interval: 280; onTriggered: page.refresh("text") }
    function readMore(reason) {
        if (reading || next < 0) return;
        const token = ++revision, start = next, here = directory;
        reading = true; failed = false;
        Ui.call("wall.browse", {id: here.id, kind: here.kind, type: here.type || "", text: term.trim(),
                filter: choices.filter || "", state: choices.state || "", order: order, offset: start}, (ok, result) => {
            if (!page || token !== page.revision) return;
            page.reading = false;
            if (ok && result && result.item) { page.load(result.item); return }
            if (!ok || !result || !result.rows || typeof result.rows.length !== "number") {
                page.failed = true;
                if (start) page.publishRows([], "data", 0);
                else { page.blank = true; page.status = {state: "failed", text: "未能读取内容", name: here.title} }
                return;
            }
            const more = [];
            for (const item of result.rows) {
                const row = Object.assign({}, item);
                if (!row.id || page.byId.has(row.id)) continue;
                if (!row.picture) row.picture = "media-icon:" + row.kind;
                row.caption = page.metadata(row);
                page.annotate(row);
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
    onNearEndChanged: if (nearEnd) Qt.callLater(fill)
    function fill() {
        if (current && !detail && !reading && !failed && !debounce.running && nearEnd && next >= 0) readMore("data");
    }
    function annotate(row) {
        row.status = row.played ? "已看完" : row.percent > 0 ? "已播放 " + Math.floor(row.percent) + "%" : row.favorite ? "已收藏" : "";
        row.subtitle = [row.year, row.status].filter(Boolean).join(" · ");
    }
    Connections {
        target: Ui
        function onHeard(topic, data) {
            if (topic !== "userData" || !page.rows.length || !page.shown) return;
            let changed = false;
            for (const mark of data.items || []) {
                const row = page.byId.get(mark.itemId);
                if (!row) continue;
                const percent = mark.percent || (row.seconds ? Math.min(100, (mark.positionTicks || 0) / (row.seconds * 100000)) : 0);
                if (row.played === mark.played && row.favorite === mark.favorite && Math.floor(percent) === Math.floor(row.percent)) continue;
                row.played = mark.played; row.favorite = mark.favorite; row.percent = percent;
                page.annotate(row);
                changed = true;
            }
            if (changed) page.publishRows(page.rows, "update", 0);
        }
    }
    function metadata(row) {
        const time = row.seconds > 0 ? Math.floor(row.seconds / 60) + ":" + String(row.seconds % 60).padStart(2, "0") : "";
        return [worksByType[row.type] || kinds[row.kind] || "文件", time].filter(Boolean).join(" · ");
    }
    function positions(values, facet) {
        const i = facet[7].findIndex(option => option[0] === values[facet[0]]);
        return i < 0 ? [] : [i];
    }
    function publishRows(more, reason, y) {
        const append = reason === "view" || reason === "data", keep = append || reason === "update";
        const count = total >= 0 ? total : rows.length;
        const text = count + (total < 0 && next >= 0 ? "+" : "") + " 项";
        const chips = [], rail = [], presets = [["all", null, !choices.filter && !choices.state && !term, "全部"]];
        for (const facet of facets) {
            const key = facet[0], picked = positions(choices, facet);
            rail.push([key, facet[7].map((one, i) => [i, -1]), picked]);
            if (picked.length) chips.push(["facet", key, choices[key], facet[7][picked[0]][1]]);
            if (key === "filter") for (const one of facet[7]) presets.push([one[0], null, choices[key] === one[0], one[1]]);
        }
        presets.push(["random", null, false, "随机挑选"]);
        if (term) chips.push(["text", term]);
        const controls = {view: layoutMode, sort: order, sorts: sorts, text: term, rail: rail, presets: presets,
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
        const playable = row.kind === "audio" || row.kind === "video";
        const text = [row.caption, row.status].filter(Boolean).join(" · ");
        stripSaid({id: row.id, name: row.title, image: row.picture || "", original: row.year ? String(row.year) : "",
            summary: row.added ? "添加于 " + row.added : "", progress: {text: text, parts: [[text, 0]]},
            main: {text: playable ? row.percent > 0 ? "继续播放" : "播放" : actionOf(row), act: playable ? "play" : "open"},
            detail: !!worksByType[row.type] && playable});
    }
    function actionOf(row) {
        if (worksByType[row.type]) return "作品详情";
        return row.kind === "folder" ? "打开文件夹" : row.kind === "photo" ? "查看照片" : row.kind === "file" ? "文件信息" : "播放";
    }
    function visit(id, from) {
        const row = byId.get(id);
        if (!row || detail) return;
        focusRow(id);
        if (worksByType[row.type]) {
            Ui.openItem({id: id, type: row.type, title: row.title, picture: row.picture, from: from || undefined, origin: "detail"});
        } else if (row.kind === "folder") {
            parents = parents.concat([{directory: directory, rows: rows, selected: id, next: next, total: total,
                choices: choices, term: term, order: order, layout: layoutMode, y: scrollTop}]);
            load(row);
        } else if (row.kind === "video" || row.kind === "audio") playRow(row);
        else detail = row;
    }
    function playRow(row) {
        if (row) Ui.call("play", {id: row.id, position: "resume"}, ok => { if (!ok) Ui.say("无法播放，请稍后重试") });
    }
    function backDirectory() {
        if (detail && rows.length) { detail = null; toWall(); return true }
        if (!parents.length) return Ui.stage.exitLibrary(false);
        debounce.stop();
        ++revision;
        const last = parents[parents.length - 1];
        parents = parents.slice(0, -1);
        reading = failed = false;
        directory = last.directory; detail = null;
        choices = last.choices; term = last.term; order = last.order; layoutMode = last.layout;
        rows = last.rows; total = last.total; next = last.next; selected = last.selected;
        byId = new Map();
        for (const row of rows) byId.set(row.id, row);
        publishRows(rows, "back", last.y);
        toWall();
        Qt.callLater(fill);
        return true;
    }
    function menuFor(id, anchor, at) {
        const row = byId.get(id);
        if (!row) return;
        const own = [{id: "open", text: actionOf(row), icon: Ui.menuIcon("open")}];
        if (worksByType[row.type]) own.unshift({id: "play", text: "播放", icon: "play"});
        else if (row.kind === "video" || row.kind === "audio") own.push({id: "detail", text: "文件信息", icon: "info"});
        Ui.askMenu(anchor, {
            ask: ["menu", {id: id}], covers: ["open", "play", "resume", "info"], own: own, always: true,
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
        else if (action === "retry") { if (rows.length) readMore("data"); else refresh("open") }
        else if (action === "view") { layoutMode = args.value; publishRows([], "view", 0) }
        else if (action === "text") { term = args.value; ++revision; debounce.restart() }
        else if (action === "sort") { order = args.value; refresh("sort") }
        else if (action === "clearText") { term = ""; refresh("text") }
        else if (action === "reset" || (action === "preset" && args.key === "all")) { choices = {}; term = ""; refresh("preset") }
        else if (action === "preset") { choices = toggle(choices, "filter", args.key); refresh("preset") }
        else if (action === "facet" || action === "clear") { choices = toggle(choices, args.key, args.value || ""); refresh("facet") }
        else if (action.startsWith("editor")) editChoices(action, args);
        else if (action === "random" && rows.length) {
            const id = rows[Math.floor(rows.length * Math.random())].id;
            revealed({id: id, why: "random"});
            focusRow(id);
        }
        if (done) done(true, {});
        return "";
    }

    // Full-size photos and standalone files never open a browser tab.
    Rectangle {
        id: preview
        objectName: "directory-preview"
        visible: !!page.detail
        anchors.fill: parent
        color: Theme.ground; z: 10
        readonly property var row: page.detail || ({})
        readonly property bool playable: row.kind === "video" || row.kind === "audio"
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: event => event.accepted = true }
        IconButton { id: close; x: page.cardEdge; y: 10; width: 36; height: 36; glyph: "back"; tip: "返回"; onClicked: page.goBack() }
        Label { x: close.x + 48; width: Math.max(1, parent.width - x - page.cardEdge); height: 56; text: preview.row.title || ""; font.pixelSize: Theme.size.row; weight: Font.Bold }
        Picture {
            id: image
            objectName: "directory-picture"
            x: page.cardEdge; width: parent.width - 2 * x
            y: 60; height: Math.max(1, parent.height - y - (preview.playable ? 112 : 58))
            radius: 12; contain: true; source: preview.row.full || preview.row.picture || ""
            color: Theme.raised
            Icon { anchors.centerIn: parent; visible: !image.ready; name: preview.row.kind === "audio" ? "audio" : preview.row.kind === "video" ? "video" : "image"; width: 48; height: 48; color: Theme.faint }
        }
        Label { x: image.x; y: image.y + image.height + 8; height: 30; width: image.width; text: page.metadata(preview.row); color: Theme.muted }
        Pill { id: startPlay; x: image.x; y: image.y + image.height + 47; visible: preview.playable; glyph: "play"; look: "main"; text: preview.row.percent > 0 ? "继续播放" : "播放"; onClicked: page.playRow(preview.row) }
        onVisibleChanged: if (visible) (playable ? startPlay : close).forceActiveFocus()
    }
}
