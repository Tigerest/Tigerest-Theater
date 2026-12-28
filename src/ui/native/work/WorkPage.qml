import QtQuick
import Tigerest.Native
import "../kit"

// The page of a work: a series, a season, an episode or a film. native/workModel.js says what it shows
// (the messages work.*); here is only how it looks and moves.
//
// It is there at once with what the card knew that opened it, and what comes later fades in where its room was
// kept. From one episode of a season to another the same page stays and only the words change (adopts, adopt).
FocusScope {
    id: page
    property var view: ({})
    property bool current: false
    property bool busy: false

    // ---- For the stage ---------------------------------------------------------------------------
    readonly property bool ready: now.known || lost || now.title.length > 0
    readonly property bool scrolled: scroll.contentY > (wide || !drawn ? 12 : Math.max(12, heroHeight - stuckAt - 60))
    readonly property string ambient: now.pictures.ground || now.pictures.hero || now.pictures.poster
    readonly property string flyingPicture: hero.failed ? poster.source : hero.source || poster.source
    readonly property string posterPicture: cameFrom || now.pictures.poster
    // Not while it still comes up out of the dark. Out of sight nothing is drawn, and nothing would ever be whole.
    readonly property Item large: drawn ? hero : poster
    readonly property bool landed: !large.visible || large.complete || large.failed || large.source.length === 0
    property string cameFrom: ""                   // the poster it was opened from
    readonly property string itemId: view.itemId || ""

    // ---- What is known ---------------------------------------------------------------------------
    property var told: null                        // work.open with everything that changed since
    property var card: null                        // what the card knew that opened the page
    property var now: plain({})                    // what is shown: told, or the card's until then
    property var seasons: null                     // work.seasons
    property var episodes: null                    // work.episodes without its rows
    property var rows: ({})                        // by id
    property var ids: []                           // in the order to show
    property var rowsBefore: ({})                  // of the season before: they are still going out
    property var sections: ({})                    // work.section by name
    property var next: null                        // work.next
    property bool nextTold: false                  // and it may be that there is none
    property string count: ""
    property string order: "asc"
    property string layout: "grid"
    property string target: ""                     // the episode one would look for in a long season
    property string tab: ""
    // Keep the preview on the work, not on a delegate that a scrolling grid
    // can reuse for a different episode or person.
    property string touchKey: ""
    function confirmCard(key, marked) {
        if (!Kit.touchInput || marked || !key) return true;
        touchKey = key;
        return false;
    }
    onTabChanged: touchKey = ""
    Connections {
        target: Kit
        function onTouchInputChanged() { if (!Kit.touchInput) page.touchKey = "" }
    }
    property var visited: ({})                     // tabs that have been looked at
    property string reading: ""                    // a season that was asked for
    property bool failedSeason: false
    property string missed: ""                     // the one that could not be read, while there is nothing else to show
    property var wish: ({})                        // favourite and watched as they were pressed, until the server says so
    property string asked: ""                      // the button that was pressed last
    property string waiting: ""                    // what was started: 'main', a button, or an episode's id
    property bool lost: false                      // nothing was heard at all
    readonly property bool silent: lost && !told
    property real heard: silent ? 0 : 1            // placeholders and buttons for nothing would say the opposite
    Behavior on heard { NumberAnimation { duration: Theme.time(220) } }
    property bool slow: false                      // it takes long enough to show that something is coming
    property bool slowRead: false
    property bool slowPart: false
    readonly property bool waits: !now.known
    readonly property bool episode: now.type === "Episode"

    readonly property var usual: ({Series: ["watch", "favorite", "played", "more"], Season: ["watch", "played", "more"], Episode: ["watch", "favorite", "played", "more"], Movie: ["watch", "favorite", "played", "more"]})
    readonly property var usualTabs: ({Series: ["episodes", "comments", "cast", "facts", "related"], Season: ["episodes", "comments"], Episode: ["episodes", "comments", "facts", "cast"], Movie: ["cast", "comments", "facts", "related"]})
    readonly property var names: ({episodes: "剧集", comments: "评论", cast: "演职人员", facts: "作品资料", related: "相关推荐", watch: "一起看", favorite: "收藏", played: "标记为已看", more: "更多"})
    function plain(card) {
        const known = card.known || {}, type = card.type || view.itemType || "Series";
        return {
            known: false, type: type, seriesId: known.seriesId || "", back: known.back || null, title: card.title || "", original: "", concealed: false,
            pictures: {hero: card.picture || "", focus: known.focus || [.5, .36], still: false, ground: card.picture || "", poster: "", logo: "", logoFor: ""},
            facts: known.facts || [], tagline: "", overview: known.overview || "", directors: [],
            main: known.main || {act: "play", text: "播放", chip: "", tip: "", percent: 0, left: "", enabled: true, pending: true, call: null},
            buttons: usual[type] ? usual[type].map(id => ({id: id, text: names[id], tip: names[id], place: "row", on: false})) : [], rowButtons: usual[type] || [],
            tracks: type === "Movie" || type === "Episode" ? {pending: true, fields: []} : null,
            tabs: known.tabs || usualTabs[type].map(id => ({id: id, text: id === "episodes" && type === "Episode" ? "同季剧集" : id === "facts" && type === "Episode" ? "媒体信息" : names[id], count: "", sections: [], empty: "", call: id === "comments" ? ["ui", {open: "comments", id: view.itemId || ""}] : undefined}))
        };
    }
    readonly property var kept: ({})               // the same list again is the same object: nothing is made anew
    function same(name, value) { const text = JSON.stringify(value === undefined ? null : value); if (!kept[name] || kept[name].text !== text) kept[name] = {text: text, value: value}; return kept[name].value }
    function tell() {
        if (holds) return;
        const one = told ? Object.assign({known: true}, told) : plain(card || {});
        one.buttons = one.buttons || [];
        if (told) one.rowButtons = one.buttons.filter(button => button.place === "row").map(button => button.id);
        if (told && !one.pictures.hero && !one.concealed && hero.source && !one.pictures.poster) one.pictures = Object.assign({}, one.pictures, {hero: hero.source});
        for (const name of ["facts", "directors", "rowButtons", "tabs", "tracks", "pictures"]) one[name] = same(name, one[name]);
        now = one;
        show(one.pictures.hero);
        const ids = one.tabs.map(tab => tab.id);
        tabIds = same("tabIds", ids);
        if (one.tabs.some(tab => !tab.call && !paneIds.includes(tab.id))) paneIds = paneIds.concat(ids.filter(id => !paneIds.includes(id)));
        if (place && tab !== place.tab && ids.includes(place.tab)) { visited = ({}); pick(place.tab) }
        else if (!tab || !ids.includes(tab)) { const first = one.tabs.find(tab => !tab.call); if (first) pick(first.id) }
    }
    property var tabIds: []
    property var paneIds: ["episodes", "chapters", "cast", "facts", "related"]      // of those there may be; made when they are looked at
    function pick(id) { if (!visited[id]) { const more = Object.assign({}, visited); more[id] = true; visited = more } tab = id }

    // A message is this page's when it is about its item and of its view.
    // (view.itemId, not itemId: while the view changes the binding may still say the one before.)
    function mine(said) { return !!said && !!view.itemId && said.id === view.itemId && (view.viewId === undefined || said.view === undefined || said.view === view.viewId) }
    function open(said) {
        if (!mine(said)) return;
        const first = !told, before = told;
        // Coming back it is told anew, at first without what takes longer: what was known stands until then.
        told = before ? Object.assign({}, said, said.main && said.main.pending && !before.main.pending ? {main: before.main} : {}, said.tracks && said.tracks.pending && before.tracks ? {tracks: before.tracks} : {}) : said;
        lost = false; wish = ({});
        tell();
        if (first && early) { early = false; if (now.main.enabled && now.main.call) play(now.main.call, "main") }
    }
    property bool early: false                     // the main button was pressed before it was known what it plays
    function hearSeasons(said) { if (!mine(said)) return; seasons = said; if (reading && (said.selected === reading && !said.loading)) reading = "" }
    function hearNext(said) { if (mine(said)) { next = said.episode; nextTold = true; aim() } }
    // Two rows of the same episode: what is written on its card (names: all that is no call), and whose view its play button speaks of.
    function written(row) { return row ? Object.keys(row).filter(name => typeof row[name] !== "object") : [] }
    function differs(a, b, names) {
        if (!a || !a.play !== !b.play || a.play && a.play[1].view !== b.play[1].view) return true;
        for (let at = 0; at < names.length; ++at) if (a[names[at]] !== b[names[at]]) return true;
        return false;
    }
    function hearEpisodes(said) {
        if (!mine(said)) return;
        // A row that says what it said before stays the same object: its card has nothing to do.
        const names = written(said.rows[0]), fresh = {}, news = {}, ids = said.rows.map(row => { const old = rows[row.id], other = differs(old, row, names); if (other) news[row.id] = true; fresh[row.id] = other ? row : old; return row.id }), was = episodes, moved = !was || was.season !== said.season;
        const equal = pane.item && pane.item.ids.length === ids.length && ids.every((id, at) => id === pane.item.ids[at]);
        failedSeason = false;
        // Something of the season one is just leaving does not end the wait for the other.
        if (said.season === reading || said.state === "failed") reading = "";
        if (said.season || said.rows.length) missed = "";
        if (moved) rowsBefore = rows;
        if (touchKey.startsWith("episode-") && !fresh[touchKey.slice(8)]) touchKey = "";
        const changed = moved ? null : ids.filter(id => news[id]);
        rows = fresh; page.ids = ids;
        const told = Object.assign({}, said); delete told.rows;
        // What was pressed since stands: this was said before it was heard.
        if (turns) said = Object.assign({}, said, {order: order});
        if (lays) said = Object.assign({}, said, {layout: layout});
        episodes = told; order = said.order; count = said.count && said.count.total ? said.count.text : "";
        aim();
        if (!pane.item) { layout = said.layout; return }
        if (layout !== said.layout) { if (was && !moved) { pane.item.lay(() => { layout = said.layout }); if (equal) return } else layout = said.layout }
        if (equal && !moved) { pane.item.touched(changed); return }
        if (!moved && changed.length) pane.item.touched(changed);
        const away = was && (moved || said.reason === "order") && scroll.contentY > stuckFrom;
        pane.item.show(ids, was ? said.reason === "open" ? "season" : said.reason : "open");
        // What is new comes in at the top of the season, not somewhere in its middle.
        if (away) scroll.jumpTo(stuckFrom);
    }
    // Where "find it" goes: only worth a button when it is not in sight anyway.
    function aim() {
        const all = Object.keys(rows).length;
        let found = "";
        if (all > 20) for (const id in rows) if (rows[id].current || !found && rows[id].next) found = id;
        target = found;
    }
    function hearSection(said) { if (!mine(said)) return; const all = Object.assign({}, sections); all[said.section] = said; sections = all }
    function hearChange(said) {
        if (!mine(said) || !told) return;
        if (said.set) {
            Object.assign(told, said.set);
            if (said.set.buttons || said.set.favorite !== undefined || said.set.played !== undefined) wish = ({});
            tell();
        }
        if (said.rows && said.rows.length) { for (const row of said.rows) if (rows[row.id]) rows[row.id] = row; if (pane.item) pane.item.touched(said.rows.map(row => row.id)); aim() }
        if (said.count) count = said.count.total ? said.count.text : "";
        if (said.sections) {
            const all = Object.assign({}, sections);
            for (const name in said.sections) if (all[name]) {
                const by = {}; for (const row of said.sections[name]) by[row.key || row.id] = row;
                all[name] = Object.assign({}, all[name], {rows: all[name].rows.map(row => by[row.key || row.id] || row)});
            }
            sections = all;
        }
        if (said.show === "comments") Ui.call("ui", {open: "comments", id: itemId});
    }
    Topic { name: "work.open"; onSaid: said => page.open(said) }
    Topic { name: "work.seasons"; onSaid: said => page.hearSeasons(said) }
    Topic { name: "work.next"; onSaid: said => page.hearNext(said) }
    Topic { name: "work.episodes"; onSaid: said => page.hearEpisodes(said) }
    Topic { name: "work.section"; onSaid: said => page.hearSection(said) }
    Topic { name: "work.change"; onSaid: said => page.hearChange(said) }
    Connections { target: nativePages; function onPlaybackChanged() { if (["started", "cancelled", "stopped"].includes(nativePages.playback.phase)) page.waiting = "" } }

    // The messages may be faster than the word of which view this is.
    property string seen: ""
    function catchUp() {
        const key = view.itemId + " " + view.viewId;
        if (key === seen || !view.itemId) return;
        seen = key;
        const last = Ui.last, head = last["work.open"], faster = head && head.view === view.viewId && head.id === view.itemId;
        if (head && told !== head && mine(head)) open(head);
        if (last["work.seasons"] && !seasons) hearSeasons(last["work.seasons"]);
        if (last["work.next"] && !next) hearNext(last["work.next"]);
        if (last["work.episodes"] && !episodes) hearEpisodes(last["work.episodes"]);
        // What was told of this view before its word came is not told again; and of one that was seen before only what is new
        // is told: a page that was made anew on the way back asks for the whole.
        if (faster || !told && !card && (view.isBack || view.isRestored)) get();
    }
    property var viewBefore
    onViewChanged: {
        const id = view.itemId || "";
        // What was asked for in the view before is not answered any more: it is asked for again.
        if (view.viewId !== viewBefore) {
            touchKey = "";
            viewBefore = view.viewId;
            if (reading) reading = "";
            const left = {}; let some = false;
            for (const name in sections) if (sections[name].state === "loading") some = true; else left[name] = sections[name];
            if (some) sections = left;
        }
        if (view.card && !told) {
            card = view.card;
            if (card.from && card.from.height > card.from.width) cameFrom = card.picture || "";
            seed();
        }
        else if (id && !told && !card) tell();
        catchUp();
    }
    // The card may know more than its name: from a series to one of its episodes the season comes along.
    function seed() {
        const known = card.known || {};
        tell();
        if (known.seasons && !seasons) seasons = known.seasons;
        if (known.episodes && !episodes) {
            rows = known.rows; ids = known.ids; order = known.episodes.order; layout = known.episodes.layout; count = known.count || "";
            episodes = known.episodes; aim();
            if (pane.item) pane.item.show(known.ids, "open");
        }
    }
    readonly property bool asks: current && !busy && itemId.length > 0 && view.viewId !== undefined && view.phase !== "before" && !told
    Timer { interval: 350; running: page.asks; onTriggered: page.get() }
    property int lostAfter: 8000
    Timer { interval: page.lostAfter; running: page.asks && !page.lost; onTriggered: page.lost = true }     // counts from when the web page is there: how long that may take is the stage's business
    function get() { Ui.call("work.get", {view: view.viewId}, () => {}) }
    Timer { interval: 220; running: page.current && !page.slow && (page.waits || page.tab === "episodes" && !page.episodes); onTriggered: page.slow = true }
    Timer { interval: 180; running: page.reading.length > 0; onTriggered: page.slowRead = true; onRunningChanged: if (!running) page.slowRead = false }
    Timer { id: partly; interval: 260; onTriggered: page.slowPart = true }

    // ---- What can be done ------------------------------------------------------------------------
    // Something leads somewhere. hint: {type, title, picture, from}: known of a work that is opened.
    function run(call, hint) {
        if (!call) return;
        const args = call[1] || {}, about = hint || {};
        if (call[0] === "open" && args.to === "item" && about.type) Ui.openItem({id: args.id, type: about.type, title: about.title || "", picture: about.picture || "", from: about.from, radius: about.radius, known: about.known, method: call[0], args: args});
        else Ui.call(call[0], args);
    }
    function goBack() { if (now.back) run(now.back.call, {type: now.type === "Episode" || now.type === "Season" ? "Series" : "", title: now.back.text}) }
    function play(call, key) {
        if (!call) { if (!told) { early = true; waiting = "main" } return }
        if (waiting) return;
        waiting = key || "main";
        patience.restart();
        Ui.call(call[0], call[1], (ok, result) => { if (!ok) { page.waiting = ""; if (!result || !["cancelled", "gone", "signed-out"].includes(result.code)) Ui.say("没能开始播放，请再试一次") } });
    }
    Timer { id: patience; interval: 15000; onTriggered: page.waiting = "" }

    function button(id, buttons) {
        const one = (buttons || []).find(button => button.id === id) || {id: id, text: "", tip: ""};
        return wish[id] === undefined ? one : Object.assign({}, one, {on: wish[id]});
    }
    function press(id, item) {
        const one = button(id, now.buttons);
        if (id === "more") return more(item);
        if (!one.call) return;
        if (id === "favorite" || id === "played") {
            asked = id;
            const to = one.on !== true, all = Object.assign({}, wish); all[id] = to; wish = all;
            const args = Object.assign({}, one.call[1]); if (args[id] !== undefined) args[id] = to;
            Ui.call(one.call[0], args, ok => { if (!ok) { const back = Object.assign({}, page.wish); delete back[id]; page.wish = back; Ui.say(id === "favorite" ? "收藏没有保存，请再试一次" : "已看状态没有保存，请再试一次") } });
        } else if (id === "restart" || id === "shuffle") play(one.call, id);
        else Ui.call(one.call[0], one.call[1]);
    }
    function track(kind, value) {
        // The choice is shown at once.
        const tracks = now.tracks, fields = tracks.fields.map(one => one.kind !== kind ? one : Object.assign({}, one, {value: value, text: (one.options.find(other => other.value === value) || one).text}));
        told = Object.assign({}, told, {tracks: Object.assign({}, tracks, {fields: fields})}); tell();
        Ui.call("work.track", {view: view.viewId, kind: kind, value: value}, ok => { if (!ok) { page.told = Object.assign({}, page.told, {tracks: tracks}); page.tell(); Ui.say("没能换过去，请再试一次") } });
    }

    // ---- Menus: ours first, then what Emby and its plugins have for it (Ui.askMenu) ----------------
    function more(item) {
        const id = itemId;
        Ui.askMenu(item, {
            ask: ["menu", {id: id, context: "detail"}], always: true, covers: now.buttons.map(one => one.command).filter(Boolean),
            own: now.buttons.filter(one => one.place === "menu").map(one => ({id: one.id, text: one.text, icon: Ui.menuIcon(one.command || one.id)})),
            still: () => current && itemId === id,
            chosen: (what, one) => one.command ? page.menuRun(id, one.command, "detail", item) : page.press(what, item)
        });
    }
    function menuRun(id, command, context, item) {
        const at = item && item.width ? Kit.rectIn(item, page) : null;
        Ui.call("menuRun", Object.assign({id: id, command: command, context: context}, at ? {rect: {x: at.x, y: at.y, w: at.width, h: at.height}} : {}));
    }
    function menuFor(item, id, point, row) {
        const own = !row ? [] : [{id: "open", text: "打开", icon: Ui.menuIcon("open")}, {id: "played", text: row.seen ? "标记为未看" : "标记为已看", icon: Ui.menuIcon(row.seen ? "markunplayed" : "markplayed")}];
        if (row && row.play) own.unshift({id: "play", text: row.percent > 0 ? "继续播放" : "播放", icon: Ui.menuIcon("play")});
        Ui.askMenu(item, {
            ask: ["menu", {id: id, context: "card"}], own: own, covers: row ? ["play", "resume", "markplayed", "markunplayed"] : [],
            still: () => current && item.visible && (!row || item.row.id === id),      // the card may be another episode's by now
            chosen: (what, one) => {
                if (one.command) menuRun(id, one.command, "card", item);
                else if (what === "play") play(row.play, row.id);
                else if (what === "open") run(row.open, {type: "Episode", title: row.title || row.name, picture: row.picture});
                else Ui.call("setPlayed", {id: id, played: !row.seen});
            }
        }, {point: point});
    }

    // ---- Episodes --------------------------------------------------------------------------------
    function season(id, again) {
        if (place && id !== place.season) place = null;
        if (!id && !again || !again && id === reading || !again && !reading && seasons && id === seasons.selected && !failedSeason) return;
        reading = id; failedSeason = false; missed = "";
        Ui.call("work.season", id ? {view: view.viewId, season: id} : {view: view.viewId}, ok => { if (page.reading !== id) return; page.reading = ""; if (!ok) { if (Object.keys(page.rows).length) Ui.say("这一季没有读到，请再试一次"); else { page.failedSeason = true; page.missed = id } } });
    }
    property int turns: 0                          // so many times it was pressed and is not answered yet
    property int lays: 0
    function turn(to) { order = to; ++turns; Ui.call("work.order", {view: view.viewId, order: to}, ok => { if (--page.turns === 0 && !ok && page.episodes) page.order = page.episodes.order }) }
    function lay(to) {
        if (to === layout) return;
        if (pane.item) pane.item.lay(() => { layout = to }); else layout = to;
        ++lays;
        Ui.call("work.layout", {view: view.viewId, layout: to}, ok => { --page.lays; if (!ok) Ui.say("显示方式没有保存") });
    }
    function find(id) {
        const at = pane.item ? pane.item.ids.indexOf(id) : -1;
        if (at < 0) return;
        place = null;
        const y = pane.item.start + pane.item.yOf(at), here = Math.max(0, y - stuckAt - Math.max(40, (scroll.height - stuckAt - pane.item.cellHigh) * .35));
        pane.item.at = at;
        // A long way is not travelled in full: the last stretch of it is enough.
        const far = scroll.height * 2.5;
        if (Math.abs(here - scroll.contentY) > far) scroll.jumpTo(here + (here > scroll.contentY ? -far : far));
        scroll.glideTo(here);
        pane.item.wink(at);
    }
    // The season comes along to the page of one of its episodes.
    function openRow(row, picture) {
        if (row.current) { scroll.glideTo(0); head.mainButton.forceActiveFocus(Qt.OtherFocusReason); return }
        run(row.open, {type: "Episode", title: row.title || row.name, picture: row.picture, from: picture, radius: Theme.radius.cover, known: knownOf(row)});
    }
    // "24:00" as the facts say it: 24 分钟.
    function span(time) {
        const at = time.split(":").map(Number), minutes = Math.max(1, (at.length > 2 ? at[0] * 60 : 0) + at[at.length - 2]), rest = minutes % 60;
        return minutes < 60 ? minutes + " 分钟" : Math.floor(minutes / 60) + " 小时" + (rest ? " " + rest + " 分钟" : "");
    }
    function knownOf(row) {
        const place = (seasons && seasons.seasons.find(one => one.id === episodes.season) || {}).text || "";
        const facts = [];
        if (place) facts.push({kind: "season", text: place});
        if (row.number && !row.special) facts.push({kind: "episode", text: "第 " + Number(row.number) + " 集"});
        if (row.time) facts.push({kind: "runtime", text: span(row.time)});
        const all = {};
        for (const id in rows) all[id] = rows[id].current ? Object.assign({}, rows[id], {current: false, badge: ""}) : rows[id];
        all[row.id] = Object.assign({}, all[row.id], {current: true, badge: "当前集", next: false});
        return {
            seriesId: now.type === "Series" ? itemId : now.seriesId, overview: row.overview || "", facts: facts, focus: [.5, .36],
            back: now.type === "Series" ? {text: now.title, call: ["back", {}]} : now.back,
            main: {act: row.play ? row.percent > 0 ? "resume" : row.seen ? "replay" : "play" : "none", text: row.percent > 0 ? "继续观看" : row.seen ? "重播" : row.play ? "播放" : "无法播放", chip: row.position || "", tip: "", percent: row.percent || 0, left: "", enabled: !!row.play, pending: true, call: row.play},
            tabs: now.type === "Episode" ? now.tabs : undefined, seasons: seasons, episodes: episodes, rows: all, ids: ids, count: count
        };
    }

    // ---- Another episode on the same page ----------------------------------------------------------
    // The words go, the new still flies up from its card (the stage does that), the new words come. The buttons,
    // the tabs and the episodes stay where they are.
    property bool holds: false                     // what is heard waits until the old words are gone
    property bool swaps: false
    function adopts(to) { return now.type === "Episode" && to.itemType === "Episode" && to.itemId !== itemId && !!rows[to.itemId] }
    function adopt(to) {
        const row = rows[to.itemId], from = to.card && to.card.known ? to.card : {id: row.id, type: "Episode", title: row.title || row.name, picture: row.picture, known: knownOf(row)};
        unfold(false, true); place = null;
        holds = Theme.motion !== Kit.Off && !busy; swaps = holds;
        coming.stop(); clock = whole;
        told = null; next = null; nextTold = false; wish = ({}); waiting = ""; asked = ""; early = false; lost = false; slow = false; reading = ""; missed = ""; cameFrom = ""; seen = "";
        visited = {episodes: true}; if (tab !== "episodes") tab = "episodes";
        // The other of the two large pictures takes the new one; this one goes.
        const other = hero === heroA ? heroB : heroA;
        other.source = row.picture || ""; hero = other;
        rows = from.known.rows;
        view = Object.assign({}, to, {card: from});
        sections = ({});
        if (pane.item) pane.item.touched(null);
        scroll.glideTo(0);
        if (holds) swap.restart(); else { gone = 0; tell() }
    }
    SequentialAnimation {
        id: swap
        NumberAnimation { target: page; property: "gone"; to: 1; duration: Theme.time(140); easing.type: Easing.InQuad }
        ScriptAction { script: { page.holds = false; page.tell(); page.gone = 0; page.come() } }
    }
    function openNext(item) {
        const row = rows[next.id];
        if (row && pane.item) return openRow(row, null);
        run(next.open, {type: "Episode", title: next.title || next.place, picture: next.picture, known: {seriesId: itemId}});
    }
    function openCard(row, picture) {
        if (!row.open) return;
        if (row.open[0] === "work.play") return play(row.open, row.id || row.key);
        run(row.open, {type: row.type, title: row.title, picture: row.picture, from: picture, radius: Theme.radius.cover});
    }
    function openPerson(row) { run(row.open) }
    function load(name, again) {
        if (view.viewId === undefined) return;     // it asks again when that is known
        const from = view.viewId;
        slowPart = false; partly.restart();
        const all = Object.assign({}, sections); all[name] = Object.assign({title: "", rows: [], media: []}, again ? {} : all[name], {section: name, view: view.viewId, state: "loading"}); sections = all;
        Ui.call("work.load", again ? {view: view.viewId, section: name, again: true} : {view: view.viewId, section: name}, (ok, result) => {
            if (!page) return;                         // given up meanwhile
            // What the web page told of this view before it does not tell again: its answer has it.
            if (ok && result && result.section === name && page.view.viewId === from && page.sections[name] && page.sections[name].state === "loading") return page.hearSection(result);
            if (ok || page.view.viewId !== from || !page.sections[name] || page.sections[name].state !== "loading") return;
            const all = Object.assign({}, page.sections); all[name] = Object.assign({}, all[name], {state: "failed", rows: [], media: []}); page.sections = all;
        });
    }
    function choose(id) {
        const what = now.tabs.find(one => one.id === id);
        if (!what) return;
        if (what.call) { Ui.call(what.call[0], what.call[1]); return }
        place = null;
        if (id === tab) { if (scroll.contentY > stuckFrom) scroll.glideTo(stuckFrom); return }
        // The new part begins under the tabs, wherever the one before had been read to.
        if (scroll.contentY > stuckFrom) scroll.jumpTo(stuckFrom);
        way = tabIds.indexOf(id) > tabIds.indexOf(tab) ? 1 : -1;
        pick(id);
    }
    property int way: 1
    // The name of the part that is open has the keys: what had them is gone.
    function toTab(ring) { const one = tabs.cell(tab); if (one) one.forceActiveFocus(ring ? Qt.TabFocusReason : Qt.OtherFocusReason) }

    // ---- How it comes ----------------------------------------------------------------------------
    property real clock: 0                         // ms since it came
    property real gone: 0                          // 1: the words have made room for those of another episode
    readonly property real shift: Theme.full ? 60 : Theme.motion === Kit.Calm ? 18 : 0
    readonly property int whole: 1000
    function part(late, ms) {
        if (clock >= whole) return 1;
        const t = Theme.motion === Kit.Off ? clock / 110 : (clock - late - (Theme.full ? 60 : 0)) / ms;
        return t <= 0 ? 0 : t >= 1 ? 1 : 1 - Math.pow(1 - t, 4);
    }
    NumberAnimation { id: coming; target: page; property: "clock"; from: 0; to: page.whole; duration: page.whole; onFinished: page.swaps = false }
    function come() { if (busy) { coming.stop(); clock = whole } else coming.restart() }
    onBusyChanged: if (busy) { if (holds) { swap.stop(); holds = false; tell() } coming.stop(); clock = whole; gone = 0; slip = 0; swaps = false; if (leaving.running) { leaving.stop(); faded = current ? 0 : 1 } }
    // The flight there is worked out before it enters: the large picture has to be where it will be seen.
    function beforeEnter(how) { if (how !== "back") scroll.jumpTo(0) }
    function enter(how) {
        early = false; swaps = false;
        if (how === "back" && lostKeys) Qt.callLater(Ui.ringAgain, page);
        if (how === "back") { coming.stop(); clock = whole; if (place) stand(); if (place && scroll.contentY > 0) { leaving.stop(); faded = 1 } else fadeWords(0, 250); return }
        leaving.stop(); faded = 0; place = null;
        unfold(false, true);
        scroll.jumpTo(0);
        // Opened anew it begins with the first part, as a new page does; the way back finds the one that was left.
        const first = now.tabs.find(one => !one.call);
        if (tab && first && tab !== first.id) { visited = ({}); pick(first.id) }
        come();
    }
    // The words go faster than the page, or two titles could be read through each other.
    property real faded: 0
    NumberAnimation { id: leaving; target: page; property: "faded"; easing.type: Easing.OutQuad }
    function fadeWords(to, ms) { leaving.stop(); if (busy) faded = to; else { leaving.easing.type = to ? Easing.OutQuad : Easing.InQuad; leaving.to = to; leaving.duration = Theme.time(ms); leaving.start() } }
    property bool lostKeys: false
    function leave() { lostKeys = activeFocus && Window.activeFocusItem.visualFocus === true; Ui.dropMenu(); waiting = ""; early = false; if (standing.there) place = null; fadeWords(1, 110) }

    // ---- Where it was left -----------------------------------------------------------------------
    // Only a few pages are kept. The one that is made instead of a page that was given up begins with its part and its
    // season, at its place: how far below the tabs that was, since what stands above them comes bit by bit. Until all of it
    // is there the page is long enough for it and its words are not seen (but not for longer than it takes to wonder);
    // then it holds that place for a while, for whatever still comes above.
    property var place: null                       // {tab, season, y, below}
    property real atLeast: 0                       // its height
    property real tabsStood: 0                     // where the tabs were when it was last in sight: out of sight the lines above them have no height
    onStuckFromChanged: if (visible) { tabsStood = stuckFrom; if (place) stand() }
    function leftAt() {
        if (place && !standing.there) return place;
        const y = visible ? scroll.contentY : scroll.stood;      // out of sight it is shorter, which pushes it up
        return {tab: tab, season: episodes ? episodes.season : "", y: Math.min(y, tabsStood), below: Math.max(0, y - tabsStood)};
    }
    // Whoever moves the page meanwhile is left alone. Before it is read the place goes along, or the page would end above it.
    function stand() {
        if (standing.there && (scroll.moving || Math.abs(scroll.contentY - standing.y) > 1)) { place = null; return }
        if (scroll.moving) { place.y = scroll.contentY; place.below = Math.max(0, scroll.contentY - stuckFrom); standing.rounds = Math.max(39, standing.rounds); return }      // and its words are seen
        const y = place.below > 0 ? stuckFrom + place.below : Math.min(place.y, stuckFrom);
        atLeast = standing.there ? 0 : Math.max(atLeast, y + height);
        if (Math.abs(scroll.contentY - y) > .5) scroll.jumpTo(y);
        standing.y = scroll.contentY;
    }
    // All that the part shows has been read, or cannot be.
    function allRead() {
        if (!now.known) return lost;
        // The web page keeps the season as well, but not for as long.
        const other = episodes && place.season && episodes.season !== place.season && seasons && seasons.seasons.some(one => one.id === place.season);
        if (other && !standing.asked && !reading) { standing.asked = true; season(place.season) }
        if (tab === "episodes") return tab !== place.tab || episodes && !other && !reading || failedSeason;
        return ((now.tabs.find(one => one.id === tab) || {}).sections || []).every(name => sections[name] && sections[name].state !== "loading");
    }
    onPlaceChanged: if (!place) { atLeast = 0; if (faded > 0 && current) fadeWords(0, 250) }
    Timer {
        id: standing
        property int rounds: 0
        property bool asked: false                 // for the season
        property bool read: false                  // in the round before: what is laid out with the next frame is there as well
        property bool there: false
        property bool twice: false                 // it was told another season once it stood there: from the start, but only once
        property real y: 0
        interval: 16; repeat: true; running: page.place !== null && page.current && page.visible      // out of sight the tabs are not where they will be
        onRunningChanged: if (running) { rounds = 0; asked = read = there = twice = false }
        onTriggered: {
            ++rounds;
            // Who chooses a season gives the place up, so this one was only told: the first, and then the one that was chosen last.
            if (there && !twice && page.tab === "episodes" && page.place.season && page.episodes && page.episodes.season !== page.place.season) { twice = true; asked = read = there = false; rounds = 0 }
            const all = there || page.allRead();
            if (all && page.tab !== page.place.tab) page.place.below = 0;
            page.stand();
            if (!page.place) return;
            if (there) { if (rounds > 120) page.place = null; return }
            if (all && read || rounds > 600) {
                there = true; rounds = 0; page.atLeast = 0;
                if (scroll.contentY > scroll.most) scroll.jumpTo(scroll.most);
                y = scroll.contentY; page.place.y = y; page.place.below = Math.max(0, y - page.stuckFrom);
                if (page.place.below > 0 && page.Window.activeFocusItem === head.mainButton) page.toTab(false);       // out of sight it would play at Enter, and an arrow would lead up there
                page.fadeWords(0, 250);
            } else if (rounds === 40) page.fadeWords(0, 250);
            read = all;
        }
    }

    // ---- Room ------------------------------------------------------------------------------------
    readonly property bool wide: width > 760
    readonly property bool tight: height < 760 && wide
    readonly property real edge: Theme.homeEdge       // the same as the bar and the home
    readonly property bool drawn: now.pictures.hero.length > 0 && !hero.failed
    readonly property real heroWidth: wide ? Math.round(width * (episode ? .69 : .74)) : width
    readonly property real heroHeight: wide ? Math.round(Math.max(Math.min(475, height * .72), Math.min(width * .36, Math.max(738, height * .6)))) : Math.round(Math.min(width * .62, height * .5))
    readonly property real headTop: wide ? Theme.bar + Math.round(Math.min(Theme.scaled(24, 4, 84), height * .062) + Math.max(0, height - 1000) * .13) : drawn ? Math.round(heroHeight * .8) : Theme.bar + 20
    readonly property real tabsAt: Math.round(Math.max(headTop + head.height + Theme.scaled(30, 3, 56) * (tight ? .7 : 1), !wide ? 0 : drawn ? heroHeight * .8 : poster.wanted ? poster.y + poster.height + 26 : 0))
    readonly property real stuckAt: Theme.bar + tabLine.height     // where the parts begin when the tabs stand under the bar
    readonly property real stuckFrom: Math.max(0, tabsAt - Theme.bar)

    // The overview unfolds: what is below stands in its new place at once and glides there.
    property bool unfolded: false
    property bool unfolds: false
    property real slip: 0
    NumberAnimation { id: slipping; target: page; property: "slip"; to: 0; duration: Theme.time(420, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } onStopped: if (page.slip === 0) page.unfolds = false }
    function slide(from) { if (!from) return; if (Theme.motion === Kit.Off || busy || clock < whole * .3) { slip = 0; unfolds = false; return } slip = from; slipping.restart() }
    function unfold(on, quiet) {
        if (on === unfolded) return;
        const before = tabsAt + slip;
        unfolds = !quiet; unfolded = on;
        slide(quiet ? 0 : before - tabsAt);
    }
    // Something came that needs more or less room than was kept for it.
    property real roomBefore: 0
    onTabsAtChanged: { const was = roomBefore; roomBefore = tabsAt; if (was && !unfolds && told && Math.abs(tabsAt - was) < 260 && !sized && now.known && !place) slide(was + slip - tabsAt) }
    property bool sized: false                     // one new size moves them several times, the last ones with the next frame
    onWidthChanged: { sized = true; settling.restart() }
    onHeightChanged: { sized = true; settling.restart() }
    Timer { id: settling; interval: 100; onTriggered: page.sized = false }

    // ---- The large picture -----------------------------------------------------------------------
    Item {
        id: back
        width: page.width; height: page.heroHeight
        y: -Math.round(scroll.contentY * (Theme.motion === Kit.Off ? 1 : .72))
        opacity: Math.max(0, 1 - scroll.contentY / (page.heroHeight * .92))
        visible: opacity > 0
        // Two of them: from one episode to another the old one goes while the new one comes.
        component Large: Picture {
            readonly property bool front: page.hero === this
            objectName: front ? "work-hero" : ""
            // Up to the edges of the window, also where the system's bars lie.
            readonly property real aside: Theme.overRight + (page.wide ? 0 : Theme.overLeft)
            x: page.width + Theme.overRight - width; width: page.heroWidth + aside; y: -Theme.overTop; height: page.heroHeight + Theme.overTop
            opacity: front ? 1 : 0; visible: opacity > 0 || front
            Behavior on opacity { NumberAnimation { duration: Theme.time(page.swaps ? 300 : 0); easing.type: Easing.InOutQuad } }
            focusPoint: Qt.point(page.now.pictures.focus ? page.now.pictures.focus[0] : .5, page.now.pictures.focus ? page.now.pictures.focus[1] : .4)
            feather: page.wide ? Qt.vector4d(0, .34, .01, .5) : Qt.vector4d(0, 0, .02, .6)
            // Darker under a long name, which reaches further into it; and from above, where the bar lies over it.
            shadeLeft: !page.wide ? Qt.vector4d(0, 0, 0, 0) : head.longName ? Qt.vector4d(.72, .3, .6, .86) : Qt.vector4d(.66, .16, .5, .62)
            shadeLowColor: "#080b10"; shadeLow: Qt.vector4d(-1.4, 1, .66, 1)
            // Once it lies there it comes a little closer, and gives way to the pointer.
            readonly property bool rests: Theme.full && front && !page.flown && !page.busy && !page.swaps && page.clock >= page.whole
            property real near: rests ? 1.024 : 1
            Behavior on near { NumberAnimation { duration: Theme.time(rests ? 1600 : 0, "play"); easing.type: Easing.OutCubic } }
            zoom: near; shift: Qt.point(page.leanX, page.leanY)
        }
        Large { id: heroA }
        Large { id: heroB }
    }
    readonly property bool leans: over.hovered && Theme.full && !flown && !busy && !swaps && clock >= whole && over.point.position.y < back.y + heroHeight
    property real leanX: leans ? (over.point.position.x / width - .5) * -.012 : 0
    property real leanY: leans ? (over.point.position.y / heroHeight - .5) * -.012 : 0
    Behavior on leanX { NumberAnimation { duration: Theme.time(700, "play"); easing.type: Easing.OutCubic } }
    Behavior on leanY { NumberAnimation { duration: Theme.time(700, "play"); easing.type: Easing.OutCubic } }
    HoverHandler { id: over; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
    property Item hero: heroA
    function show(picture) { if (hero.source !== picture) hero.source = picture }

    // ---- All that is scrolled --------------------------------------------------------------------
    property alias scroll: scroll
    ScrollArea {
        id: scroll
        objectName: "work-scroll"
        anchors.fill: parent
        focus: true
        busy: page.busy
        barTop: Theme.bar; barBottom: Theme.foot
        Item {
            id: content
            opacity: (1 - page.faded) * page.heard
            enabled: !page.silent; visible: !page.silent || page.heard > 0      // out of sight nothing in it breathes or turns
            width: page.width
            height: Math.max(page.atLeast, tabLine.from + tabLine.height + Math.max(page.height - page.stuckAt - Theme.foot, 26 + (parts.current ? parts.current.height : 0) + 72 + Theme.foot))

            Keys.onPressed: event => { if (page.walk(event.key, event.modifiers)) event.accepted = true }

            // A film without a picture of its own: the poster stands at the right.
            Picture {
                id: poster
                objectName: "work-poster"
                readonly property bool wanted: !page.drawn && page.wide && page.now.pictures.poster.length > 0
                visible: wanted
                source: wanted ? page.now.pictures.poster : ""
                height: Math.round(Math.min(page.heroHeight - Theme.bar - 20, 560) * (page.tight ? .9 : 1)); width: Math.round(height / 1.5)
                x: page.width - page.edge - width; y: Theme.bar + 20
                opacity: page.part(120, 480)
                radius: 16; color: "#29303e"; colorTo: "#18202b"; colorAngle: 140; line: "#1affffff"; shadow: "#80000000"; shadowBlur: 60; shadowAt: Qt.point(0, 24)
            }
            WorkHead {
                id: head
                page: page
                x: page.edge; y: page.headTop; width: page.width - page.edge * 2 - (poster.wanted ? poster.width + Math.round(page.width * .03) : 0)
            }

            // She lies on the tools of the season, and on the line itself when they are not there.
            Maid {
                id: maid
                objectName: "work-maid"
                readonly property real onTools: bar.shown && !tabLine.below ? 1 : 0
                property real up: onTools
                Behavior on up { NumberAnimation { duration: Theme.time(420, "move"); easing.type: maid.onTools ? Easing.OutCubic : Easing.OutBounce } }
                visible: page.wide && page.height > 620 && !poster.wanted && page.now.known
                source: "qrc:/web-client/extension/home-art/lounge.png"
                crown: Qt.point(.33, .34); foot: 1
                yields: head.pressed
                width: Math.round(Theme.scaled(190, 15.5, 330)); height: Math.round(width * .525)
                x: page.width - page.edge - width - 6; y: tabLine.from + tabs.height - 1 - height
                opacity: page.swaps ? 1 : page.part(420, 480)
                lift: page.slip - maid.up * (tabs.height - 3 - bar.y) - maid.hop + (page.shift && !page.swaps ? 24 * (1 - page.part(420, 480)) : 0)
                // She likes to be noticed.
                property real hop: 0
                HoverHandler { onHoveredChanged: if (hovered && Theme.full && !page.busy && !glad.running) glad.start() }
                SequentialAnimation {
                    id: glad
                    NumberAnimation { target: maid; property: "hop"; to: 9; duration: Theme.time(150, "play"); easing.type: Easing.OutQuad }
                    NumberAnimation { target: maid; property: "hop"; to: 0; duration: Theme.time(420, "play"); easing.type: Easing.OutBounce }
                }
            }

            // The tabs, and for the episodes the season and how they are shown. They stay under the bar.
            Item {
                id: tabLine
                objectName: "work-tabs"
                readonly property real from: page.tabsAt
                readonly property bool stuck: scroll.contentY > page.stuckFrom + .5
                readonly property bool below: bar.shown && tabs.implicitWidth + 40 + bar.least > width - page.edge * 2       // the season in a line of its own
                z: 3
                width: page.width; height: tabs.height + (below ? 52 : 0)
                y: Math.max(from, scroll.contentY + Theme.bar)
                opacity: page.swaps ? 1 : page.part(250, 480)
                transform: Translate { y: tabLine.stuck ? 0 : page.slip }
                MouseArea { anchors.fill: parent; visible: tabLine.stuck; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = false }       // what goes under it does not feel the pointer
                Rectangle {
                    anchors { fill: parent; leftMargin: -Theme.overLeft; rightMargin: -Theme.overRight } color: "#f40e121b"; opacity: tabLine.stuck ? 1 : 0; visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
                    // What goes under it is not cut off hard.
                    Rectangle { y: parent.height; width: parent.width; height: 14; gradient: Gradient { GradientStop { position: 0; color: "#c00e121b" } GradientStop { position: 1; color: "#000e121b" } } }
                }
                Rectangle { x: page.edge; width: parent.width - x * 2; y: tabs.height - 1; height: 1; color: "#1effffff" }
                Flickable {
                    id: strip
                    x: page.edge; width: Math.min(tabs.implicitWidth, page.width - page.edge * 2); height: tabs.implicitHeight
                    contentWidth: tabs.implicitWidth; contentHeight: height; flickableDirection: Flickable.HorizontalFlick; boundsBehavior: Flickable.StopAtBounds
                    readonly property bool long_: contentWidth > width + 1
                    interactive: long_ && Kit.pulls; clip: long_
                    Swipe {
                        id: stripSwipe
                        z: -1; x: strip.contentX; width: strip.width; height: strip.height
                        sideways: true; takes: by => strip.long_
                        function put(by) { strip.cancelFlick(); strip.led = true; strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX + by)) }
                        onStroked: by => put(by)
                        onNotched: by => put(by * 100)
                    }
                    WorkTabs {
                        id: tabs
                        height: implicitHeight; width: implicitWidth
                        items: page.now.tabs; ids: page.tabIds; current: page.tab
                        onChosen: id => page.choose(id)
                    }
                    readonly property Item on: tabs.mark.on
                    readonly property real wished: on && long_ ? Math.max(0, Math.min(contentWidth - width, on.x - (width - on.width) / 2)) : 0
                    property bool led: false                   // moved by hand: it stays there until another tab is chosen
                    onMovementStarted: led = true
                    onWishedChanged: contentX = led ? Math.max(0, Math.min(contentX, contentWidth - width)) : wished
                    onOnChanged: Qt.callLater(() => { strip.led = false; strip.contentX = strip.wished })
                    Behavior on contentX { enabled: !strip.moving && !stripSwipe.running; NumberAnimation { duration: Theme.time(320, "move"); easing.type: Easing.OutCubic } }
                }
                SeasonBar {
                    id: bar
                    readonly property bool shown: page.tab === "episodes" && (page.seasons !== null || page.count.length > 0)
                    page: page
                    fills: tabLine.below
                    room: page.width - page.edge * 2 - (tabLine.below ? 0 : tabs.width + 40)
                    x: tabLine.below ? page.edge : page.width - page.edge - width
                    y: tabLine.below ? tabs.height + 8 : Math.round((tabs.height - height) / 2) - 1
                    opacity: shown ? 1 : 0; visible: opacity > 0; enabled: shown
                    transform: Translate { x: bar.shown || Theme.motion === Kit.Off ? 0 : 14; Behavior on x { NumberAnimation { duration: Theme.time(Theme.hover, "move"); easing.type: Easing.OutCubic } } }
                    Behavior on opacity { NumberAnimation { duration: Theme.time(Theme.quick) } }
                }
            }

            Item {
                id: parts
                readonly property Item owner: page
                property Item current: null            // the one that is looked at
                x: page.edge; y: tabLine.from + tabLine.height + 26; width: page.width - page.edge * 2; height: current ? current.height : 0
                opacity: page.swaps ? 1 : page.part(290, 480)
                transform: Translate { y: page.slip + (page.shift && !page.swaps ? 70 * (1 - page.part(290, 600)) : 0) }
                Repeater {
                    id: panes
                    model: page.paneIds
                    Loader {
                        id: slot
                        required property string modelData
                        readonly property bool shown: modelData === page.tab
                        onShownChanged: if (shown) parts.current = slot
                        Component.onCompleted: if (shown) parts.current = slot
                        active: page.visited[modelData] === true && page.tabIds.includes(modelData)
                        width: parts.width; height: item ? item.implicitHeight : 0
                        opacity: shown ? 1 : 0
                        visible: opacity > 0
                        enabled: shown
                        z: shown ? 1 : 0
                        transform: Translate { x: slot.shown || !page.shift ? 0 : (slot.leftOf ? -44 : 44) ; Behavior on x { NumberAnimation { duration: Theme.time(360, "move"); easing { type: Easing.BezierSpline; bezierCurve: Theme.ease } } } }
                        readonly property bool leftOf: page.tabIds.indexOf(modelData) < page.tabIds.indexOf(page.tab)
                        Behavior on opacity { NumberAnimation { duration: Theme.time(slot.shown ? 300 : 140) } }
                        sourceComponent: modelData === "episodes" ? episodePane : sectionPane
                        onItemChanged: if (modelData === "episodes") { pane.item = item; if (item && page.episodes) item.show(page.ids, "open") }
                        Component { id: episodePane; EpisodePane { page: parts.owner; width: slot.width; shown: slot.shown && page.current; start: parts.y } }
                        Component { id: sectionPane; SectionPane { page: parts.owner; width: slot.width; shown: slot.shown; start: parts.y; tab: page.now.tabs.find(one => one.id === slot.modelData) || ({sections: [], empty: ""}) } }
                    }
                }
            }
        }
    }
    QtObject { id: pane; property Item item: null }
    Notice {
        objectName: "work-lost"
        visible: page.silent
        anchors.centerIn: parent; width: Math.min(420, parent.width - 40)
        readonly property int most: Math.floor(width / 15) * 6          // of the title, about six lines: what became of it is said in any window
        text: (page.now.title ? "《" + (page.now.title.length > most ? page.now.title.slice(0, most - 1) + "…" : page.now.title) + "》" : "这部作品") + "没有读到"; retry: "再试一次"
        // It is the only thing there is to press. When it goes the page has the keys as ever.
        onVisibleChanged: if (!visible) { if (held) scroll.focus = true } else if (page.current) nextItemInFocusChain().forceActiveFocus()
        onAgain: { page.lost = false; page.get() }
    }

    // ---- The keyboard and the remote -------------------------------------------------------------
    // From where the focus is to the nearest thing that lies that way.
    function walk(key, modifiers) {
        const dx = key === Qt.Key_Left ? -1 : key === Qt.Key_Right ? 1 : 0, dy = key === Qt.Key_Up ? -1 : key === Qt.Key_Down ? 1 : 0;
        if (!dx && !dy || modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) return false;
        const from = Window.activeFocusItem;
        if (!from || from === scroll) return false;
        const all = [], collect = item => {
            for (const one of item.children) {
                if (!one.visible || !one.enabled) continue;
                if (one.focusPolicy !== undefined && one.clicked !== undefined) { if (one.focusPolicy & Qt.ClickFocus && one.width > 0) all.push(one) } else collect(one);
            }
        };
        collect(content);
        const box = item => item.mapToItem(content, 0, 0, item.width, item.height), here = box(from);
        let best = null, least = Infinity;
        for (const one of all) {
            if (one === from) continue;
            const there = box(one);
            // What is under the bar cannot be seen.
            const ahead = dx ? (dx > 0 ? there.x - here.x - here.width : here.x - there.x - there.width) : dy > 0 ? there.y - here.y - here.height : here.y - there.y - there.height;
            if (ahead < -6) continue;
            const aside = dx ? Math.max(0, there.y - here.y - here.height, here.y - there.y - there.height) : Math.max(0, there.x - here.x - here.width, here.x - there.x - there.width);
            if (dx && aside > 0) continue;
            const far = ahead + aside * (dx ? 4 : .6) + (dx ? 0 : Math.abs(there.x - here.x) * .02);
            if (far < least) { least = far; best = one }
        }
        if (!best) return dy < 0 && scroll.contentY > 0 ? (scroll.glideTo(0), true) : dx !== 0;
        // Into the episodes: to the one the keyboard was at, when that is in sight.
        best.forceActiveFocus(Qt.TabFocusReason);
        if (best.y !== undefined && box(best).y < tabsAt - 10) scroll.glideTo(Math.max(0, Math.min(scroll.contentY, box(best).y - headTop)));
        return true;
    }
    function hostAction(action) {
        const keys = {up: Qt.Key_Up, down: Qt.Key_Down, left: Qt.Key_Left, right: Qt.Key_Right};
        const from = Window.activeFocusItem;
        const inside = item => { for (let one = item; one; one = one.parent) if (one === page) return true; return false };
        if (keys[action] !== undefined) {
            if (!inside(from) || from === scroll || from === page || !from.visualFocus && from.focusReason === undefined) { head.mainButton.forceActiveFocus(Qt.TabFocusReason); if (scroll.contentY < stuckFrom) scroll.glideTo(0); return true }
            for (let one = from; one && one !== page; one = one.parent) {
                if (one.step && one.ids && (action === "left" || action === "right")) { if (one.step(action === "left" ? -1 : 1)) return true }
                if (one.go && one.flowNext) { if (one.flowNext(action === "left" ? -1 : action === "right" ? 1 : 0, action === "up" ? -1 : action === "down" ? 1 : 0)) return true }
            }
            return walk(keys[action], 0) || true;
        }
        if (action === "enter" || action === "select") { if (inside(from) && from.click) from.click(); else head.mainButton.click(); return true }
        if (action === "menu") { if (inside(from) && from.menuWanted) from.menuWanted(Qt.point(from.width / 2, Math.min(from.height / 2, 120))); else press("more", head.moreButton); return true }
        if (action === "play" || action === "playpause" || action === "play_pause") { play(now.main.call, "main"); return true }
        return false;
    }
    function handleBack() { return false }

    // ---- For flights and the tour ----------------------------------------------------------------
    function placeOf(id) {
        if (id === itemId) return drawn ? Qt.rect(hero.x, back.y + hero.y, hero.width, hero.height) : poster.visible ? Kit.rectIn(poster, page) : null;
        const card = pane.item && tab === "episodes" && rows[id] ? pane.item.flow.itemAt(pane.item.ids.indexOf(id)) : null;
        const found = card ? card.picture : null, rect = found ? Kit.rectIn(found, page) : null;
        return rect && rect.y + rect.height > Theme.bar && rect.y < height ? rect : null;
    }
    property bool flown: false                     // its own picture is on its way here
    function setAway(id, away) {
        if (id === itemId) { flown = away; heroA.away = away && hero === heroA; heroB.away = away && hero === heroB; poster.away = away }
        if (pane.item && (rows[id] || !away)) pane.item.flow.setAway(id, away);
    }
    function lookOf(id) { return id !== itemId ? null : drawn ? {feather: hero.feather, shadeLeft: hero.shadeLeft, shadeLow: hero.shadeLow, focusPoint: hero.focusPoint, zoom: hero.zoom, opacity: back.opacity, shadow: 0} : poster.visible ? {shadow: 1} : {opacity: 0, shadow: 0} }      // no picture at all: it goes out on its way
    function radiusOf(id) { return id === itemId ? drawn ? 0 : 16 : Theme.radius.cover }
    function places() {
        return {detail: head.mainButton, watch: head.watchButton, comments: tabs.cell("comments")};
    }
}
