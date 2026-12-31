// The poster wall and the weekly schedule without a page: what is shown, what the texts say and what
// a choice does (WallModel). Two things draw it. animeWall.js draws it in the web page: on phones and
// iPad, and on a computer whose native pages are switched off. NativeWall, below, is the same page
// for the client's own native page (Qt Quick): it draws nothing, it sends messages and takes answers.
//
// The preview program of the native pages runs this file in Qt's own script engine
// (tests/fixtures/native-pages/wall/make.cjs), which knows no async functions, no object spread, no
// ||= and no catch without a name, and loses the assignment in `return this.x = f()`. Nothing here
// touches the document.
//
// ==== Messages to the native page ====
//
// TigerestNativePages.send('wall.<name>', data). Every message has lib, the id of the library.
// rev numbers the index the texts and numbers belong to, seq the messages themselves; both only grow
// as long as the web page lives, over all libraries. Works are addressed by their id, except in
// wall.view, where numbers are places in the cards of the wall.works with the same rev. A wall.view
// whose rev is not that of the last wall.works of its library is dropped.
// The last of wall.view and wall.schedule says which of the two pages is shown.
// Flags are 0 or 1 inside arrays, true or false in objects. All texts are plain text. parts, where it
// stands beside a text, is the same text in pieces: [[text, bold], ...].
//
// wall.open      A library is opened. What there is of it follows at once; the first time
//                wall.status says that it is being read.
//   {lib, server, type: 'tvshows'|'movies', name, page: 'wall'|'schedule',
//    direct: the schedule was opened as a page of its own,
//    back: it is returned to and stands as it was left, so there is no entrance,
//    restore: null | {focus: id, scroll: what wall.scrolled said last, or null: bring the focus into view},
//    images: {template: 'https://…{id}…{tag}…{width}…', checked}}
//                images is that of the topic session. checked false: this server's addresses are made
//                in another way, there is no template, and whole addresses come instead
//                (works.addresses, strip.image, schedule entries' image).
//
// wall.status    {lib, name, state: 'loading'|'cards'|'failed', text, count, failed}
//                loading and failed: nothing to show yet, text says so (failed: with a button that
//                calls wall.retry). cards: count and failed as in wall.works, which may be older.
//
// wall.works     Once for each rev.
//   {lib, rev, complete, enriched, failed, count, scheduleName, hint,
//    cards: [[id, title, ribbon, kind, meta, tags, flags, unwatched, progress, score, scoreKind, poster,
//             second, episodes, warn, rank, studios, updated, tone, state], ...],
//    facets: [[key, label, columns, note, open, shown, single, [[value, label, hint?], ...]], ...],
//    columns: [[order | '', label, name], ...],
//    tagModes: [[mode, label], ...], addresses?: [address of the poster of each card, ...]}
//     complete      every episode is read (false: no counts and no progress yet)
//     enriched      the backend knows this library: the third line of a card is used
//     failed        '' or why the episodes were not read to the end; then a button calls wall.retry
//     count         '731 部 · 15604 集'
//     scheduleName  the button to the schedule; '' in a library of films
//     hint          what stands in the empty search field
//     kind          '' | 'airing' | 'soon' | 'gap'. A ribbon breaks only at ' · '.
//     flags         1 done (✓), 2 new episodes have come in (the number is red). ✓ only when unwatched is 0.
//     progress      percent, 0 for no bar
//     score         '' or '8.1'; scoreKind 0 Bangumi, 1 TMDB (says so), 2 Bangumi 8 and above
//     poster        the picture's tag, or 'id/tag' when it is another item's, or ''
//     second … state  the list view: the second line, the episodes (warn: some are missing), the rank (0:
//                   none), the studios, the day of the last update, the pill (tone '' | 'green' | 'gold' | 'red')
//     facets        options are in the order of the full panel. open: a long group; shown: how many the rail has
//     columns       of the list view; order is what a press on the head gives wall.sort, name is c-…
//
// wall.view      After every change, and after wall.works.
//   {lib, rev, seq, reason, keep, order: [place in cards, ...],
//    over: {place: {ribbon?, kind?, meta?, score?: [score, scoreKind], poster?, episodes?, warn?}},
//    groups: [[first place in order, label, how many], ...], focus: id | '', scroll?, empty, textSeq,
//    controls: {view: 'poster'|'list', sort, direction, sorts: [[order, label, own direction], ...], text, tagMode,
//               rail: [[key, [[option, number], ...], [chosen option, ...]], ...],
//               presets: [[key, number | null, lit, label], ...],
//               chips: [['facet', key, value, label], ['group', key, label], ['text', label], ['suggest', key, value, label], ...],
//               total: '共 731 部', active: how many choices, clear: there is something to clear}}
//     reason        'open' first cards of a visit: the entrance. 'back': no motion, stand at scroll (null: at the focus).
//                   'data': newer data, no motion. 'page': back from the schedule. 'facet', 'preset', 'text',
//                   'sort', 'view': what was done ('facet' on the schedule too, which leads to the wall).
//     direction     the one in force: 'asc' or 'desc'; '' for an order that has none (匹配度), also as own direction
//     keep          stay where the wall is scrolled to ('data', 'page', 'view'); otherwise go to the top
//     over          what a card says while it stands for one season. Holds until the next wall.view.
//                   poster is a whole address where wall.works has addresses.
//     groups        only when ordered by start; the list has headings too here (the web page's has none)
//     empty         what to say when order is empty
//     textSeq       the seq of the wall.text this answers (null: none yet). A field in which more was
//                   typed since keeps its own text.
//     rail          of each facet the options to show, in this order, with their numbers; numbers are
//                   places in the facet's options. The chosen ones may be more than those shown.
//     chips         facet: a press gives wall.facet. group: opens the panel at key. text: wall.clearText.
//                   suggest: wall.facet with mode 'suggest'.
//
// wall.strip     About the work that has the focus: after each wall.view when it says something new,
//                after wall.focus and wall.scheduleFocus, and again when Emby's summary has come.
//   {lib, seq, id, season: number | 0, name, original,
//    score: null | {value, source: 'Bangumi'|'TMDB', rank, votes: '1200人评分' | ''},
//    source, studios: [], directors: [], labels: [for the studios, for the directors], tags: [],
//    canFilter: ['tag', 'studio', 'director', 'source'], summary, progress: {text, parts},
//    main: null | {text, act: 'play'|'open'}, detail: a second button, 详情,
//    seasons: [{text, tone: ''|'gold'|'red', tip}], poster: null | [id, tag], image: address | '',
//    missing: the library has no such work (schedule), at?: the entry of the schedule}
//   {lib, seq, id: '', none: true}   nothing has the focus
//
// wall.schedule  On opening it, after each toggle, and when there is newer data.
//   {lib, rev, seq, mine, all, canAll, direct, title, quarter: '2026 秋', span, spanParts,
//    summary: [text, ...], summaryParts: [parts, ...], note, mineTip, hint, focus: entry | -1,
//    days: [{name: '周一', date: '12/7', today, past, count: '9 部', items: [entry, ...],
//            off: null | {text, art: a drawing of home-art | ''} (nothing on that day)}, 7 of them],
//    entries: [{title, time: '25:30 · 第 10 集' | '12/24 播完', tip, state: ['in'|'new'|'wait'|'', text], mine,
//               id: card id | '', season, poster: null | [id, tag], subject, image: address | ''}, ...],
//    beside: [{key: 'finished'|'later', name, count: '37 部', items: [entry, ...]}, ...] (no day this week: a line below the days
//            each, folded), open: the key of the one that is unfolded | ''}
//
// wall.editor    The full filter panel: on opening it and after everything done in it.
//   {lib, rev, open: true, title, key: the group shown, mode, tagModes, draft: {key: [option, ...]},
//    counts: {key: [number of each option]}, result: how many works, apply: '查看 153 部'}
//   {lib, open: false}
//
// wall.reveal    {lib, id, why: 'random'|'back'}  bring this card into view; it has the focus. For a page
//                without its cards yet a wall.view 'back' says the same.
// wall.pause     {lib}  another page is in front
// wall.resume    {lib}  shown again as it was left; what changed meanwhile follows
// wall.leave     {lib, why: 'gone'|'original'}  the page is dropped; original: Emby's own page follows
//
// ==== What the native page calls ====
//
// nativePages.call('wall.<name>', args, done). lib is optional and says which library is meant; a call
// for one that is not on show fails with the code 'gone' (ready, drawn and scrolled do not). What
// draws the wall again answers {seq}, the number of the wall.view (or wall.schedule) that was sent.
//
//   ready {}                      send everything there is once more
//   drawn {}                      the first rows are up
//   scrolled {top, focus}         where the wall was left; any number, it comes back as restore.scroll
//   text {value, seq, open}       what is in the search field, at every key. open: its last letters are no word
//                                 yet (keyboards of Android). When that finds nothing the wall stays as it is,
//                                 and the answer is {barren: true, text}: the text it still goes by.
//   facet {key, value, mode}      'toggle' (default), 'add' (never removes), 'suggest' (and empties the text).
//                                 On the schedule this goes back to the wall.
//   clear {key} · clearText {} · reset {} · tagMode {mode} · view {value} · preset {key}
//   sort {value, direction, turn} value: another order, which then stands in its own direction; left out, the order stays.
//                                 direction: 'asc' or 'desc'. turn: the order in force is turned round (a press on the head
//                                 of its column); with another value it is only chosen.
//   random {}                     answers with wall.reveal and {id}
//   focus {id}                    the card the strip is about; the pointer rests 280 ms first
//   scheduleFocus {at, rev}       the same on the schedule (and within 8 px)
//   open {id}                     into the work's page (id of a card)
//   play {id}                     the next episode, or the film; no id: the work on the strip
//   menu {id}                     answers as the bridge's menu does
//   menuCommand {id, command, rect?}  as the bridge's menuRun, but a dialog is not waited for: {command, pending: true}.
//                                 What it did to the work follows by itself.
//   schedule {on} · scheduleToggle {mine?, all?, beside?}   beside: unfolds this line below the days, or folds it again
//   editorOpen {key?} · editorGroup {key} · editorToggle {key?, value} · editorMode {mode}
//   editorClear {key?} · editorReset {} · editorApply {} · editorClose {}
//   retry {} · back {} → {handled} · host {button}   (button is what the bridge's ui calls open)
(function () {
    'use strict';

    const TYPES = ['tvshows', 'movies'], PREFS = 'tigerest-wall-prefs';
    // After a command of Emby's menu that the server goes on working at (a refresh of the metadata), the library is read once more.
    const MENU_AGAIN = 20e3, SLOW_COMMANDS = ['refresh', 'identify', 'edit', 'editimages'];
    // Tags: one at a time, unless several are asked for, and then all of them or any.
    const TAG_MODES = [['one', '单选'], ['all', '同时满足'], ['any', '满足其一']];
    const LIST_COLUMNS = [['', ''], ['name', '片名', 'c-name'], ['premiere', '季度', 'c-quarter'], ['', '集数', 'c-eps'], ['score', '评分', 'c-score'], ['rank', '排名', 'c-rank'], ['', '制作', 'c-studio'], ['recent', '最近更新', 'c-updated'], ['', '状态', 'c-state']];
    const MINE = '看了一部分，还没看完', ABSENT = '片库里没有这部';
    const pad = number => String(number).padStart(2, '0');
    const people = count => count >= 10000 ? (count / 10000).toFixed(1).replace(/[.]0$/, '') + ' 万' : String(count);
    const md = day => Number(day.slice(5, 7)) + '/' + Number(day.slice(8, 10));
    const copy = value => JSON.parse(JSON.stringify(value));
    const A = () => window.TigerestAnimeIndex;
    const hintOf = enriched => enriched ? '片名、拼音、别名，也可以搜标签和制作公司' : '片名、拼音';
    const scheduleName = enriched => enriched ? '新番时间表' : '更新时间表';
    const tagRule = mode => ({tag: mode === 'all' ? 'all' : 'any'});
    const fault = (code, message) => Object.assign(new Error(message || code), {code});

    // ---- what the parts of the page say ---------------------------------------
    //
    // context: {index, selection, tagMode, text, total, failed}

    function railData(context, counts) {
        return context.index.facets.map(facet => {
            const chosen = new Set(context.selection[facet.key] || []), row = counts.get(facet.key), cells = (facet.columns || 2) >= 4, tags = facet.key === 'tag';
            let options = facet.options.map((option, at) => ({at, value: option.value, label: option.label, hint: option.hint || '', count: row[at], on: chosen.has(option.value)}));
            const total = options.length;
            if (facet.open) {
                // Keep the rail compact even for a large selection. The full set is in the editor.
                const limit = facet.shown;
                options = options.filter(option => option.on).concat(options.filter(option => !option.on).sort((a, b) => b.count - a.count).slice(0, limit)).slice(0, limit);
            }
            return {key: facet.key, label: facet.label, note: tags ? '' : facet.note || '', tags, chosen: chosen.size, columns: facet.columns || 2, cells, more: facet.open && total > facet.shown ? total : 0, options};
        });
    }

    // chips: ['facet', key, value, label], ['group', key, label], ['text', label], ['suggest', key, value, label].
    function chipsData(context, suggestions) {
        const {index, selection, text, total} = context, chips = [];
        let active = 0;
        for (const facet of index.facets) {
            const selected = (selection[facet.key] || []).filter(value => facet.index.has(value));
            active += selected.length;
            if (selected.length > 3) { chips.push(['group', facet.key, facet.label + ' · ' + selected.length + ' 项']); continue; }
            for (const value of selected) {
                const option = facet.options[facet.index.get(value)];
                chips.push(['facet', facet.key, value, option.label + (option.hint && facet.key === 'quarter' ? ' ' + option.hint : '')]);
            }
        }
        if (text) chips.push(['text', '搜索：' + text]);
        for (const suggestion of suggestions) chips.push(['suggest', suggestion.facet.key, suggestion.value, suggestion.facet.label + '：' + suggestion.value]);
        return {chips, active, clear: Boolean(active || text), total: total === index.cards.length ? `共 ${total} 部` : `${total} / ${index.cards.length} 部`};
    }

    const plainOf = parts => parts.map(part => part[0]).join('');
    const said = parts => ({text: plainOf(parts), parts: parts.map(part => [String(part[0]), part[1] ? 1 : 0])});

    function factsData(info, enriched) {
        const movie = info.kind === 'movie';
        return {
            score: enriched && info.score ? {value: Number(info.score).toFixed(1), source: 'Bangumi', rank: info.rank || 0, votes: info.votes ? people(info.votes) + '人评分' : ''}
                : info.tmdbRating ? {value: Number(info.tmdbRating).toFixed(1), source: 'TMDB', rank: 0, votes: ''} : null,
            source: enriched && info.source || '', studios: info.studios || [], directors: info.directors || [], labels: movie ? ['制作', '导演'] : ['动画制作', '监督'],
        };
    }

    // The strip under the wall, about the card that has the focus. overview: what Emby says of it.
    function stripData(entry, context, overview) {
        const card = entry.card, index = context.index, enriched = index.enriched, season = entry.season || card.latest, movie = card.kind === 'movie';
        const info = Object.assign({}, card, enriched ? {score: entry.season?.score || card.score, rank: entry.season?.rank || card.rank, votes: entry.season?.votes || card.votes}
            : {studios: movie ? card.studios : [], directors: movie ? card.directors : []});
        let progress, action = '打开', act = 'open';
        if (movie) { progress = card.watched ? [['看过了', 1]] : [['还没看', 0]]; action = card.watched ? '再看一遍' : '播放'; act = 'play'; }
        else if (!index.complete) progress = [[context.failed ? '集数和观看进度没有读完，点上方的「重试」' : '正在读取集数和观看进度…', 0]];
        else if (card.next) {
            progress = card.next.started ? [['看了 ', 0], [card.watched, 1], [` / ${card.files} 集 · 还有 `, 0], [card.unwatched, 1], [' 集没看', 0]] : [[card.files, 1], [' 集 · 还没开始看', 0]];
            action = card.next.started ? `继续看 ${card.seasons.length > 1 ? `第 ${card.next.s} 季 ` : ''}第 ${card.next.e} 集` : '从第 1 集开始';
            act = 'play';
        } else progress = [[card.files, 1], [' 集 · 全部看完', 0]];
        const many = (card.seasons || []).length > 1;
        // tip: null where a season has nothing more to say yet.
        const seasons = (card.seasons || []).map(one => {
            const quarters = one.quarters.map(quarter => quarter.label).join(' / '), shown = one === season && many;
            if (!index.complete) return {text: [many ? `第 ${one.i} 季` : '', quarters].filter(Boolean).join(' · '), tone: shown ? 'gold' : '', tip: null};
            const state = one.airing ? ['gold', `更新至 ${pad(one.maxIndex)}`] : one.missing ? ['red', `${one.count}/${one.expected} 集`] : ['', `${one.count} 集`];
            const seen = one.watched && !one.unwatched ? ' ✓' : one.watched ? ` · 看到 ${one.watched}` : '';
            return {text: `${many ? `第 ${one.i} 季 · ` : ''}${quarters}${quarters ? ' · ' : ''}${state[1]}${seen}`, tone: shown ? 'gold' : state[0], tip: one.missing ? `Bangumi 记的是 ${one.expected} 集，片库里有 ${one.count} 集` : ''};
        });
        return Object.assign({id: card.id, season: entry.season ? entry.season.i : 0, name: card.name, original: card.original && card.original !== card.name ? card.original : ''}, factsData(info, enriched), {
            tags: enriched ? card.tags : movie ? card.genres || [] : [], canFilter: ['tag', 'studio', 'director', 'source'].filter(key => index.facets.some(facet => facet.key === key)),
            summary: (enriched && card.summary) || overview || '', progress: said(progress), main: {text: action, act}, detail: act === 'play', seasons, poster: A().posterOf(card, entry.season), missing: false});
    }

    // A title that is not in the library (the schedule shows those greyed). subject: what the backend knows of it, if anything.
    function absentData(subject, entry) {
        return Object.assign({id: '', season: 0, name: subject ? subject.nameCn || subject.name || entry.title : entry.title, original: subject?.nameCn ? subject.name : ''},
            factsData(Object.assign({}, subject, {kind: 'series', tmdbRating: 0}), true), {tags: subject?.tags || [], canFilter: [], summary: subject?.summary || '', progress: said([[ABSENT, 0]]), main: null, detail: false, seasons: [], poster: null, missing: true});
    }

    // on: '' or the direction in force, for the column that orders the list.
    const listColumns = (sort, sorts, direction = '') => LIST_COLUMNS.map(([key, label, name]) => ({key: key && sorts.some(rule => rule.value === key) ? key : '', label, name: name || '', on: key && sort === key ? direction : ''}));

    // One line of the list view. view: what A.view says of the same entry.
    function lineData(entry, context, view) {
        const {index} = context, enriched = index.enriched, card = entry.card, season = entry.season || card.latest, movie = card.kind === 'movie';
        const state = movie ? (card.watched ? ['green', '看过'] : ['', '没看'])
            : card.my.includes('new') ? ['red', '有新集'] : card.my.includes('following') ? ['gold', '在追'] : card.my.includes('done') ? ['green', '看完'] : card.my.includes('shelved') ? ['', '搁置'] : index.complete ? ['', '没看过'] : ['', ''];
        const episodes = movie ? (card.minutes ? card.minutes + ' 分' : '') : season?.airing ? `更新至 ${pad(season.maxIndex)}` : !index.complete ? '' : season?.missing && (entry.season || card.seasons.length === 1) ? `${season.count}/${season.expected}` : `${entry.season ? season.count : card.count} 集`;
        return {second: enriched && card.tags.length ? card.tags.slice(0, 4).join(' · ') : card.original, episodes, warn: Boolean(index.complete && season?.missing), gold: Boolean(view.score && !view.score.tmdb),
            rank: enriched && card.rank || 0, studios: enriched || movie ? (card.studios || []).join('、') : '', updated: (card.lastAdded || '').slice(0, 10), state};
    }

    // What the schedule says besides its entries. week: what A.schedule gives.
    function weekTexts({week, totals, enriched, beside}) {
        const mine = [['我在追 ', 0], [totals.mine, 1], [' 部', 0]];
        return {
            span: [['本周 ', 0], [md(week[0].day) + ' – ' + md(week[6].day), 1]],
            summary: enriched ? [[['这一季在播 ', 0], [totals.all, 1], [' 部 · 片库里有 ', 0], [totals.library, 1], [' 部', 0]], mine] : [[['片库里正在放送 ', 0], [totals.all, 1], [' 部', 0]], mine],
            note: enriched ? '一天从 05:00 算起，深夜档记在前一天：25:30 就是次日 01:30。时间是这台设备的本地时间。' : '只列片库里已有的：星期按最近三集的播出日推算，没有具体时间。',
            // At the end of a season nearly all of it has finished: a line each, that unfolds.
            beside: [['finished', '这一季已经播完'], ['later', '还没开播']].filter(([key]) => beside[key].length).map(([key, name]) => ({key, name, count: beside[key].length + ' 部', items: beside[key].map(entry => entry.at)})),
        };
    }
    // A day without anything: what it says, and who keeps its place. The two drawings take turns; one is enough in a week that is empty altogether.
    function daysOff({week}, mine) {
        const off = week.filter(day => !day.items.length);
        return week.map(day => day.items.length ? null : {text: mine ? '没有在追的' : '没有更新', art: off.length < week.length || day.today ? 'week-off-' + (off.indexOf(day) % 2 + 1) : ''});
    }
    const timeOf = entry => [entry.time, entry.number ? `第 ${entry.number} 集` : ''].filter(Boolean).join(' · ');
    const quarterLabel = today => today.slice(0, 4) + ' ' + (A().SEASON_NAMES[Math.floor((Number(today.slice(5, 7)) - 1) / 3) * 3 + 1] || '');

    // ---- one library's page -----------------------------------------------------

    const names = new Map();        // library id -> its name, learned from the links that lead here
    const kept = new Map();         // library -> what its page was showing when a work was opened from it
    const prefs = {
        all() { try { return JSON.parse(localStorage.getItem(PREFS) || '{}') || {}; } catch (error) { return {}; } },
        get(key) { return this.all()[key] || {}; },
        set(key, value) { const all = this.all(); all[key] = value; try { localStorage.setItem(PREFS, JSON.stringify(all)); } catch (error) { /* no room: the choice lasts as long as the page */ } },
    };

    class WallModel {
        // services(): {router, manager, playback, original: {getRouteUrl, showItem}} as they are now, or null.
        constructor(services) {
            Object.assign(this, {services, state: null, library: null, shelf: null, unsubscribe: null, current: null, shown: [], week: null, answer: null, peeked: null, overviews: new Map(), restore: null, menuFor: null});
        }
        get api() { return this.services()?.manager.currentApiClient?.() || null; }
        get store() { return A()?.instance || null; }
        // The name this library's records go by: server, user and library.
        get record() { return this.shelf?.key || ''; }

        // library: {id, type, name}. back: the page is being returned to, so what it showed when a work was opened
        // from it comes back (restore). page: where a fresh visit starts. changed: called when the shelf has something new.
        // true: there is a shelf. false: switched off, or no library of shows or films, and Emby's own page takes this
        // one's place. null: another library was opened meanwhile. A promise of these when Emby has to be asked first.
        open(library, back, page, changed) {
            this.close();
            Object.assign(this, {library, shelf: null, current: null, week: null, answer: null, peeked: null, restore: null});
            const api = this.api;
            if (library.type || !api || !library.id) return this.take(library, back, page, changed);
            // Opened by an address alone: ask what kind of library this is.
            return Promise.resolve(api.getItem(api.getCurrentUserId(), library.id)).then(item => { library.type = item.CollectionType || ''; library.name = library.name || item.Name || ''; }, () => { /* Emby's own page says what is wrong */ })
                .then(() => this.library === library ? this.take(library, back, page, changed) : null);
        }
        take(library, back, page, changed) {
            const store = this.store, shelf = store && TYPES.includes(library.type) ? store.open(library) : null;
            if (!shelf) return false;
            const saved = back ? kept.get(shelf.key) : null, chosen = prefs.get(shelf.key);
            kept.delete(shelf.key);
            this.state = saved?.state || {page: page === 'schedule' && library.type === 'tvshows' ? 'schedule' : 'wall', view: chosen.view === 'list' ? 'list' : 'poster', sort: chosen.sort || 'recent', direction: this.aside(chosen.sort || 'recent', chosen.direction), selection: {}, text: '', mine: false, all: false,
                tagMode: TAG_MODES.some(([value]) => value === chosen.tagMode) ? chosen.tagMode : 'one'};
            if (!saved) this.state.direct = this.state.page === 'schedule';
            this.restore = saved || null;
            this.shelf = shelf;
            this.unsubscribe = shelf.on(changed);
            return true;
        }
        close() { this.unsubscribe?.(); this.unsubscribe = null; }
        // The name of a library that was opened without one.
        learnName(named) {
            const library = this.library, api = this.api;
            if (library.name || !api) return;
            api.getItem(api.getCurrentUserId(), library.id).then(item => {
                if (this.library !== library || !item?.Name) return;
                library.name = item.Name;
                names.set(library.id, item.Name);
                named(item.Name);
            }).catch(() => {});
        }

        // The library's own page in Emby, in this one's place: the wall is switched off or
        // cannot show this library. (3.3.6 has no button for it any more; 设置 → 新海报墙 turns the wall off.)
        original(replace = false) {
            const services = this.services(), router = services?.router, library = this.library;
            if (!router || !library?.id) return;
            const url = services.original.getRouteUrl.call(router, {Id: library.id, Name: library.name, Type: 'CollectionFolder', CollectionType: library.type || undefined, IsFolder: true, ServerId: this.api?.serverId?.()});
            if (replace && typeof router.replaceState === 'function') router.replaceState(url, true); else router.show(url);
        }

        // The id this wall has for a work, which may be known by the item of another folder; '' when it is not here.
        idOf(id) { return this.shelf?.index?.byId.has(String(id)) ? String(id) : this.shelf?.hidden?.[String(id)] || ''; }
        find(id) { return this.shown.find(entry => entry.card.id === id) || null; }

        // ---- what the index gives this page ----

        derive() {
            const index = this.shelf.index, Search = window.TigerestLibrarySearch;
            if (this.current?.index === index) return this.current;
            let titles = null;
            if (Search?.TitleIndex) {
                const items = [];
                for (const card of index.cards) {
                    items.push({Id: card.id, Type: card.kind === 'movie' ? 'Movie' : 'Series', Name: card.name, OriginalTitle: card.original});
                    // The backend's other names find the card too: each is one more line of the index.
                    if (index.enriched) (card.aliases || []).forEach((alias, at) => { if (alias !== card.name && alias !== card.original) items.push({Id: card.id + '|' + at, Type: 'Series', Name: alias}); });
                }
                titles = Search.TitleIndex.fromItems(items);
            }
            // Until every episode is read nobody knows what is being followed: those shortcuts wait.
            const presets = A().presets(index).filter(preset => index.complete || !preset.selection?.my);
            // A choice the newer index has no option for is dropped.
            const selection = this.state.selection;
            for (const key of Object.keys(selection)) {
                const facet = index.facets.find(candidate => candidate.key === key), valid = facet ? selection[key].filter(value => facet.index.has(value)) : [];
                if (valid.length) selection[key] = valid; else delete selection[key];
            }
            this.narrowTags(selection, this.tagMode());
            return this.current = {index, titles, presets, episodes: index.complete ? index.cards.reduce((sum, card) => sum + (card.kind === 'series' ? card.count : 0), 0) : 0};
        }

        searchAllowed() {
            const term = this.state.text.trim(), current = this.current;
            if (!term) return null;
            const allowed = new Map();
            if (current.titles) {
                for (const position of current.titles.search(term, {limit: 20000})) {
                    const id = current.titles.ids[position].split('|')[0];
                    if (!allowed.has(id)) allowed.set(id, allowed.size);
                }
            } else {
                const low = term.toLowerCase();
                for (const card of current.index.cards) if ((card.name + ' ' + (card.original || '')).toLowerCase().includes(low)) allowed.set(card.id, allowed.size);
            }
            return allowed;
        }

        // Typing a tag, a studio or a director offers it as a filter.
        suggestions(index) {
            const term = this.state.text.trim().toLowerCase(), out = [];
            if (!term) return out;
            for (const key of ['tag', 'studio', 'director']) {
                const facet = index.facets.find(candidate => candidate.key === key);
                if (!facet) continue;
                const chosen = this.state.selection[key] || [];
                const hits = facet.options.filter(option => option.label.toLowerCase().includes(term) && !chosen.includes(option.value));
                hits.sort((a, b) => (a.label.toLowerCase() === term ? 0 : 1) - (b.label.toLowerCase() === term ? 0 : 1));
                for (const option of hits.slice(0, 2)) out.push({facet, value: option.value});
            }
            return out.slice(0, 4);
        }

        // What is kept of a direction: '' for the order's own, else 'asc' or 'desc'. 匹配度 has none.
        aside(sort, direction) { return sort !== 'match' && (direction === 'asc' || direction === 'desc') && direction !== A().directionOf(sort, '') ? direction : ''; }
        // The direction in force: 'asc', 'desc', or '' for an order that has none.
        direction(state = this.state) { return state.sort === 'match' ? '' : A().directionOf(state.sort, state.direction); }
        sortsFor(index) {
            const list = A().SORTS.filter(rule => !rule.enriched || index.enriched).map(rule => ({value: rule.value, own: A().directionOf(rule.value, ''), label: rule.value === 'premiere' && index.type !== 'tvshows' ? '上映时间' : rule.value === 'score' && !index.enriched ? '评分（TMDB）' : rule.label}));
            if (this.state.text.trim()) list.unshift({value: 'match', own: '', label: '匹配度'});
            return list;
        }

        // How many works, and whether the episodes are all read (or failed to be: then a way to try again).
        count() {
            const {index, episodes} = this.current, works = index.cards.length + ' 部';
            return index.complete ? works + (episodes ? ` · ${episodes} 集` : '') : works + (this.shelf?.failed ? ' · 集数没有读完' : ' · 正在读取集数');
        }

        // The wall as the state asks for it. shown is its works in order.
        compute() {
            const index = this.derive().index, state = this.state, sorts = this.sortsFor(index);
            if (!sorts.some(rule => rule.value === state.sort)) { state.sort = sorts[0].value === 'match' ? 'match' : 'recent'; state.direction = ''; }
            const allowed = this.searchAllowed(), result = A().query(index, state.selection, allowed, tagRule(this.tagMode()));
            const list = this.shown = state.sort === 'match' && allowed ? result.list.sort((a, b) => allowed.get(a.card.id) - allowed.get(b.card.id)) : A().sort(result.list, state.sort, {enriched: index.enriched, selection: state.selection, direction: state.direction});
            return {index, sorts, direction: this.direction(), list, counts: result.counts, suggestions: this.suggestions(index), empty: index.cards.length ? '没有符合条件的作品。去掉一个条件试试。' : '这个片库里还没有作品。',
                context: {index, failed: Boolean(this.shelf?.failed), selection: state.selection, tagMode: this.tagMode(), text: state.text.trim(), total: list.length},
                groupOf: state.sort === 'premiere' && state.view === 'poster' ? entry => A().groupOf(entry.premiere || '') : null,
                presets: this.current.presets.map(preset => ({key: preset.key, label: preset.label, count: preset.count, random: Boolean(preset.random), on: this.lit(preset)}))};
        }
        // A shortcut is lit while the page shows just what it asks for.
        lit(preset) {
            const state = this.state, chosen = JSON.stringify(Object.entries(state.selection).filter(([, values]) => values.length).sort());
            return !preset.random && !state.text.trim() && state.sort === preset.sort && !state.direction && JSON.stringify(Object.entries(preset.selection).sort()) === chosen;
        }

        image(poster, width) {
            const api = this.api;
            if (!poster || !api) return '';
            try { return api.getImageUrl(poster.id, {type: 'Primary', maxWidth: width, tag: poster.tag, quality: 90}); } catch (error) { return ''; }
        }

        // Without the backend's summary Emby's own is fetched for the card in view, once. told: called when it has come.
        overview(card, told) {
            const api = this.api;
            if ((this.current.index.enriched && card.summary) || this.overviews.has(card.id) || !api) return;
            this.overviews.set(card.id, '');
            api.getItem(api.getCurrentUserId(), card.id).then(item => {
                const text = String(item?.Overview || '').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
                this.overviews.set(card.id, text);
                if (text && this.peeked?.card.id === card.id) told(text);
            }).catch(() => this.overviews.delete(card.id));
        }

        // ---- the schedule ----

        schedule() {
            const index = this.derive().index, state = this.state;
            this.week = A().schedule(index, index.enriched ? this.answer : null, {mine: state.mine, all: state.all});
            return this.week;
        }
        // The backend's list for this quarter, when there is one and it was not asked for yet. told: called when it is here.
        askSchedule(told) {
            if (this.current.index.enriched && !this.answer) Promise.resolve(this.store.schedule()).then(answer => { if (answer && !this.answer) { this.answer = answer; told(); } }).catch(() => {});
        }
        // What the backend knows of a title the library does not hold: the schedule's own entry carries it.
        subjectOf(entry) { return this.answer?.items.find(item => String(item.subject) === entry.subjectId) || this.store.worksFor()?.subjects?.[entry.subjectId] || null; }

        // The index is made for one moment. A wall left open past midnight, or past the hour the schedule's day begins,
        // is made again: this season, the week and what counts as new all turn on the day.
        turned() {
            const store = this.store, index = this.shelf?.index;
            if (!index || !this.shelf.rows || !store) return false;
            const day = ms => { const at = store.local(ms); return [at.year, at.month, at.date, at.hours < A().DAY_STARTS].join(); };
            if (day(index.clock.now) === day(store.now())) return false;
            this.answer = null;
            this.shelf.rebuild();
            return true;
        }

        // ---- what the user does ----

        // The order that is the library's: while a search is ordered by how well it matches, the one from before it.
        ordered() { const {sort, direction, before} = this.state; return sort === 'match' ? {sort: before?.sort || 'recent', direction: before?.direction || ''} : {sort, direction: direction || ''}; }
        remember() { if (this.record) prefs.set(this.record, Object.assign(this.ordered(), {view: this.state.view, tagMode: this.tagMode()})); }
        tagMode() { return this.state?.tagMode || 'one'; }
        // From several tags back to one: the one chosen last stays.
        narrowTags(selection, mode) { if (mode === 'one' && selection.tag?.length > 1) selection.tag = selection.tag.slice(-1); }

        typed(value) {
            const state = this.state, had = Boolean(state.text.trim());
            state.text = value;
            const has = Boolean(state.text.trim());
            if (has && !had) { state.before = this.ordered(); state.sort = 'match'; state.direction = ''; }
            if (!has && had) this.untyped(value);
        }
        untyped(left = '') {
            this.state.text = left;
            if (this.state.sort === 'match') Object.assign(this.state, this.ordered());
        }

        // A tag typed in the search or picked on a work's strip is added the same way:
        // in place of the chosen one while tags go one at a time.
        toggle(key, value, mode, selection = this.state.selection, tagMode = this.tagMode()) {
            const facet = this.current.index.facets.find(candidate => candidate.key === key);
            if (!facet || !facet.index.has(value)) return false;
            const chosen = selection[key] || [], has = chosen.includes(value), single = facet.single || (key === 'tag' && tagMode === 'one');
            if (mode === 'add') { if (!has) selection[key] = single ? [value] : [...chosen, value]; }
            else if (has) selection[key] = chosen.filter(one => one !== value);
            else selection[key] = single ? [value] : [...chosen, value];
            if (!selection[key].length) delete selection[key];
            return true;
        }

        // A press. What has to be drawn again: 'view' the wall, 'page' everything (the wall or the schedule
        // took the other's place), 'schedule' the schedule, '' nothing.
        act(name, args = {}) {
            const state = this.state;
            if (name === 'page') { state.page = args.page; state.direct = false; return 'page'; }
            if (name === 'scheduleToggle') {
                for (const key of ['mine', 'all']) if (args[key] !== undefined) state[key] = Boolean(args[key]);
                if (args.beside !== undefined) state.beside = state.beside === args.beside ? '' : String(args.beside);
                return 'schedule';
            }
            if (name === 'facet') {
                if (!this.toggle(args.key, args.value, args.mode === 'add' || args.mode === 'suggest' ? 'add' : 'toggle')) return '';
                if (args.mode === 'suggest') this.untyped();
                if (state.page === 'wall') return 'view';
                state.page = 'wall';
                return 'page';
            }
            if (state.page !== 'wall') return '';
            if (name === 'clear') delete state.selection[args.key];
            else if (name === 'tagMode') { state.tagMode = args.mode; this.narrowTags(state.selection, args.mode); this.remember(); }
            else if (name === 'reset') { state.selection = {}; this.untyped(); }
            else if (name === 'clearText') this.untyped();
            else if (name === 'sort') {
                const value = args.value || state.sort, same = value === state.sort;
                // Another order begins in its own direction.
                const direction = args.direction || (!same ? '' : args.turn ? this.direction() === 'asc' ? 'desc' : 'asc' : state.direction);
                state.sort = value;
                state.direction = this.aside(value, direction);
                this.remember();
            }
            else if (name === 'view') { state.view = args.value; this.remember(); }
            else if (name === 'preset') {
                const preset = this.current.presets.find(one => one.key === args.key);
                if (!preset || preset.random) return '';
                const on = this.lit(preset), chosen = prefs.get(this.record);
                state.selection = on ? {} : copy(preset.selection);
                state.sort = on ? chosen.sort || 'recent' : preset.sort;
                state.direction = on ? this.aside(state.sort, chosen.direction) : '';
                state.text = '';
            } else return '';
            return 'view';
        }

        item(card) {
            return {Id: card.id, Name: card.name, Type: card.kind === 'movie' ? 'Movie' : 'Series', IsFolder: card.kind !== 'movie', ServerId: this.api?.serverId?.(), PrimaryImageAspectRatio: 2 / 3};
        }
        // Into the work's own page. What this page shows is kept, should Emby drop the page meanwhile.
        // place: {scroll, tucked, native}, where the wall stands, in the measure of the page that draws it.
        // go(item): opens it, in place of Emby's router.
        openWork(entry, place, go) {
            const router = this.services()?.router;
            if (!entry?.card || !(go || router)) return;
            this.keep(entry.card.id, place);
            const item = this.item(entry.card);
            return go ? go(item) : router.showItem(item, item.ServerId);
        }
        keep(focus, place) { if (this.record && this.state) kept.set(this.record, Object.assign({state: copy(this.state), focus}, place)); }
        // What the button of the strip plays: the next episode, or the film. '' for nothing.
        playable(card) { return !card ? '' : card.kind === 'movie' ? card.id : card.next ? this.shelf.episodeId(card.id, card.next.s, card.next.e) : ''; }
        // Straight into playback, from where it was left. Without anything to play, or when it fails, the work opens.
        // play(id, instead) and go(item) take the place of Emby's player and router. instead: called when it did not
        // start after all, for that is known only after play has answered.
        playWork(entry, place, play, go) {
            const api = this.api, playback = this.services()?.playback, id = api ? this.playable(entry?.card) : '';
            if (!id || (!play && typeof playback?.play !== 'function')) return Promise.resolve(this.openWork(entry, place, go));
            return (play ? new Promise(done => done(play(id, () => this.openWork(entry, place, go)))) : Promise.resolve(api.getItem(api.getCurrentUserId(), id)).then(item => {
                const position = item?.UserData?.PlaybackPositionTicks || 0;
                return playback.play(Object.assign({ids: [id], serverId: api.serverId(), fullscreen: true}, position ? {startPositionTicks: position} : {}));
            })).catch(error => {
                console.warn('Tigerest Theater: could not start playback from the poster wall', String(error?.message || error));
                return this.openWork(entry, place, go);
            });
        }

        // ---- Emby's own menu for a work ----
        // The one a card of its library pages opens: play, mark as watched, favourite, edit the metadata and the pictures,
        // identify, refresh, delete, whatever this server lets this user do.

        // The item is read afresh, for the menu is made from what the server says of it.
        menuOptions(card) {
            const api = this.api;
            return Promise.all([api.getItem(api.getCurrentUserId(), card.id), typeof api.getCurrentUser === 'function' ? api.getCurrentUser() : null])
                .then(([item, user]) => ({items: [item], play: true, queue: true, playAllFromHere: false, queueAllFromHere: false, user, programInfo: true}));
        }
        // Watched, favourite, new metadata, gone: what a command did is read from the server. A refresh of
        // the metadata goes on over there after the command has returned, so that is looked at once more.
        menuDid(command, shelf, slow = false) {
            if (this.shelf !== shelf) return Promise.resolve();
            return shelf.refresh(true).then(() => {
                if (slow || SLOW_COMMANDS.includes(command)) setTimeout(() => { if (this.shelf === shelf && shelf.live()) shelf.refresh(true); }, MENU_AGAIN);
            });
        }
    }

    // The full filter panel's own copy of the choices: the wall changes only when it is applied.
    class Editor {
        constructor(model, key) {
            const state = model.state;
            Object.assign(this, {model, state, key, draft: copy(state.selection), mode: model.tagMode(), group: null, result: null});
        }
        get title() { return '筛选' + (this.model.library.name || '媒体库'); }
        // Counted again. false: the library has nothing to choose from any more.
        sync() {
            const {model, draft} = this, index = model.derive().index;
            if (!index.facets.length) return false;
            // An index refresh can remove a group while a draft is open.
            for (const name of Object.keys(draft)) {
                const facet = index.facets.find(item => item.key === name);
                draft[name] = draft[name].filter(value => facet?.index.has(value));
                if (!draft[name].length) delete draft[name];
            }
            this.group = index.facets.find(item => item.key === this.key) || index.facets[0];
            this.key = this.group.key;
            this.result = A().query(index, draft, model.searchAllowed(), tagRule(this.mode));
            return true;
        }
        toggle(value, key = this.key) { return this.model.toggle(key, value, 'toggle', this.draft, this.mode); }
        choose(mode) { this.mode = mode; this.model.narrowTags(this.draft, mode); }
        clear(key = this.key) { delete this.draft[key]; }
        reset() { this.draft = {}; }
        // false: what it was opened on is not shown any more.
        apply() {
            const {model, state} = this;
            if (model.state !== state || state.page !== 'wall') return false;
            state.selection = this.draft;
            state.tagMode = this.mode;
            model.remember();
            return true;
        }
    }

    // ---- the native page's side --------------------------------------------------

    let revs = 0, seqs = 0, latest = null;      // latest: the wall shown last
    const owners = new Map();       // library id -> the wall that told the native page of it last

    // The columns of wall.works that a card says otherwise while it stands for one season.
    const RIBBON = 2, KIND = 3, META = 4, SCORE = 9, SCORE_KIND = 10, POSTER = 11, EPISODES = 13, WARN = 14;
    const READS = ['ready', 'drawn', 'scrolled'];
    // How long the answer to a command of the menu waits for it: a dialog may stay open for minutes.
    const COMMAND_MS = 1500;

    // The methods the web page's own Page has for the rest of the client (resume, pause, destroy, back, reveal, drawn,
    // enter, active), with a native page to draw it. It never waits for a frame and never measures anything.
    class NativeWall {
        // hooks: send(name, data) to the native page; call(method, args, signal, instead), a method of the bridge itself;
        // template() the address of a poster with {id}, {tag} and {width}; show(on) this wall has the window or gives
        // it back; turned() the schedule took the wall's place, or the wall the schedule's.
        constructor(model, hooks) {
            Object.assign(this, {model, hooks, native: true, unheard: false, active: false, index: null, rev: 0, sent: 0, seq: 0, visit: 'open', due: '', stale: false, focus: '', at: 0, top: 0, typing: null, strip: '', more: {}, picked: '', up: false, editor: null, timer: 0, images: '', places: null, rows: null, refused: false});
        }
        get id() { return this.model.library?.id || ''; }
        get state() { return this.model.state; }
        send(name, data) { return this.hooks.send(name, Object.assign({lib: this.id}, data)); }

        // ---- as Emby shows, hides and drops the page ----

        resume(params = {}, options = {}) {
            const model = this.model, id = String(params.parentId || '');
            this.active = true;
            latest = this;
            this.hooks.show(true);
            if (!this.timer && typeof setInterval === 'function') this.timer = setInterval(() => model.turned(), 60e3);
            if (options.refresh === false && model.library?.id === id && model.state && model.shelf?.live()) {
                this.send('resume', {});
                const turned = model.turned();
                // A summary may have come while another page was in front.
                if (owners.get(id) !== this) this.unheard = true;
                if (this.unheard) this.again(); else if (!turned) { if (this.stale) this.draw('data'); else if (model.peeked) this.tell(model.peeked, false, this.more); }
                model.shelf.refresh();
                return;
            }
            const opened = model.open({id, type: TYPES.includes(params.type) ? params.type : '', name: names.get(id) || ''}, options.back !== false, params.page === 'schedule' ? 'schedule' : 'wall', () => this.updated());
            if (typeof opened?.then === 'function') opened.then(result => this.opened(result)); else this.opened(opened);
        }
        opened(result) {
            const model = this.model;
            if (result === null || !this.active) return;
            if (!result) {
                owners.delete(this.id);
                // A disabled or unavailable film index still leaves the native
                // directory browser. No navigation into the server's pages.
                this.directory();
                return;
            }
            this.handed = false;
            const saved = model.restore;
            model.restore = null;
            Object.assign(this, {index: null, sent: 0, visit: saved ? 'back' : 'open', due: saved ? 'back' : 'open', stale: false, unheard: false, focus: saved?.focus || '', at: 0, top: saved?.native ? saved.scroll : null, typing: null, strip: '', picked: '', up: false, editor: null, images: this.hooks.template() || ''});
            owners.set(this.id, this);
            this.send('open', this.openData(Boolean(saved)));
            this.draw('data');
            this.hooks.turned();
            model.learnName(() => this.status());
        }
        // The native directory browser in this wall's place.
        directory() { this.hooks.browse?.({id: this.id, title: this.model.library?.name || '媒体库', kind: 'folder', type: this.model.library?.type || '', replace: true}); }
        openData(back) {
            const {library, state} = this.model;
            return {server: this.model.api?.serverId?.() || '', type: library.type, name: library.name, page: state.page, direct: Boolean(state.direct), back, restore: back ? {focus: this.focus, scroll: this.top} : null,
                images: {template: this.images, checked: Boolean(this.images)}};
        }
        pause() {
            if (this.active) { this.closeEditor(); this.send('pause', {}); }
            this.active = false;
            this.model.menuFor = null;
            if (this.timer) clearInterval(this.timer);
            this.timer = 0;
            this.hooks.show(false);
        }
        destroy() {
            this.pause();
            this.model.close();
            // A newer visit may have the library by now.
            if (owners.get(this.id) !== this) return;
            owners.delete(this.id);
            this.send('leave', {why: 'gone'});
        }
        // Back, before it leaves the page: out of the filter panel, and from the schedule to the wall.
        back() {
            const {model} = this, state = model.state;
            if (model.menuFor) return false;
            if (this.editor) { this.closeEditor(); return true; }
            // Opened as a page of its own, the schedule goes back to where it was opened from.
            if (state?.page !== 'schedule' || state.direct) return false;
            model.act('page', {page: 'wall'});
            this.turn();
            return true;
        }
        // A poster flies back to its card: see Page.reveal.
        reveal(id, limit = 1500, signal = null) {
            const until = Date.now() + limit;
            return new Promise(resolve => {
                const look = () => {
                    if (signal?.aborted) return resolve('');
                    if (this.active && !this.sent && this.model.state?.page !== 'schedule' && Date.now() < until) return void setTimeout(look, 32);
                    const own = this.sent && this.model.state?.page === 'wall' ? this.model.idOf(id) : '';
                    if (!own || !this.point(own)) return resolve('');
                    // A native page that has yet to ask for everything (ready) is told to stand there too.
                    this.visit = 'back';
                    this.top = null;
                    // It may not have read its cards yet, and does not hear then where to stand. The cards say it too.
                    if (!this.up) this.view('back');
                    this.send('reveal', {id: own, why: 'back'});
                    resolve(own);
                };
                look();
            });
        }
        // Resolves when the native page has its first rows up, or when the time is up.
        drawn(limit) {
            return new Promise(resolve => {
                const until = Date.now() + limit, check = () => this.up || this.model.state?.page === 'schedule' || Date.now() >= until ? resolve() : void setTimeout(check, 16);
                check();
            });
        }
        // The native page brings itself in: the first wall.view says when.
        enter() {}

        // ---- what is sent ----

        // The shelf has something new. Behind another page it waits until this one is shown again.
        updated() { if (this.active) this.draw('data'); else this.stale = true; }

        status() {
            const {library, shelf, current} = this.model, name = library.name;
            if (!shelf.index) return this.send('status', {name, state: shelf.error ? 'failed' : 'loading', text: shelf.error ? '读不到这个片库：' + shelf.error : '正在读取片库…', count: '', failed: ''});
            if (this.refused) return this.send('status', {name, state: 'failed', text: '这个片库太大，海报墙放不下', count: '', failed: ''});
            this.send('status', {name, state: 'cards', text: '', count: current ? this.model.count() : '', failed: this.failed()});
        }
        failed() { const shelf = this.model.shelf; return shelf.failed && !shelf.index?.complete ? shelf.error || '集数没有读完' : ''; }

        // From the wall to the schedule, or back.
        turn(reason = 'page') {
            this.draw(reason);
            this.hooks.turned();
            return {seq: this.seq};
        }

        // The page as it is now. reason: see wall.view.
        draw(reason) {
            const {model} = this, state = model.state, shelf = model.shelf;
            this.stale = false;
            if (!shelf?.index) { this.closeEditor(); return this.status(); }
            const index = model.derive().index;
            if (state.page === 'schedule' && index.type !== 'tvshows') state.page = 'wall';
            if (this.index !== index) { this.index = index; this.rev = ++revs; } else if (reason === 'data') this.status();
            return state.page === 'schedule' ? this.schedule() : this.view(reason);
        }

        // The texts of one card, in the columns of wall.works.
        row(entry, context) {
            const {card} = entry, {index} = context, view = A().view(entry, {enriched: index.enriched, selection: context.selection, complete: index.complete}), line = lineData(entry, context, view), {score, poster} = view;
            return [card.id, view.title, view.ribbon, view.kind, view.meta, view.tags, (view.done ? 1 : 0) + (view.fresh ? 2 : 0), view.unwatched, Math.round(view.progress * 100), score ? score.text : '', score ? score.tmdb ? 1 : score.top ? 2 : 0 : 0,
                !poster ? '' : poster.id === card.id ? poster.tag : poster.id + '/' + poster.tag, line.second, line.episodes, line.warn ? 1 : 0, line.rank, line.studios, line.updated, line.state[0], line.state[1]];
        }
        works() {
            const {model} = this, {index} = model.current, context = {index, selection: {}};
            this.rows = index.cards.map(card => this.row({card, season: null}, context));
            this.places = new Map(index.cards.map((card, at) => [card.id, at]));
            this.sent = this.rev;
            const sent = this.send('works', Object.assign({rev: this.rev, complete: index.complete, enriched: index.enriched, failed: this.failed(), count: model.count(), scheduleName: index.type === 'tvshows' ? scheduleName(index.enriched) : '', hint: hintOf(index.enriched),
                cards: this.rows, facets: index.facets.map(facet => [facet.key, facet.label, facet.columns || 2, facet.key === 'tag' ? '' : facet.note || '', facet.open ? 1 : 0, facet.shown || 0, facet.single ? 1 : 0,
                    facet.options.map(option => option.hint ? [option.value, option.label, option.hint] : [option.value, option.label])]),
                columns: listColumns('', model.sortsFor(index)).map(one => [one.key, one.label, one.name]), tagModes: TAG_MODES}, this.images ? {} : {addresses: index.cards.map(card => model.image(A().posterOf(card, null), 300))}));
            // The bridge takes no text without end. Said, and since trying again would change nothing,
            // the directory browser shows the library, once for each visit.
            this.refused = sent === false;
            if (!this.refused) return;
            this.status();
            if (this.handed) return;
            this.handed = true;
            this.directory();
        }

        view(reason, made = this.model.compute()) {
            const {model} = this, state = model.state, {index, list, counts, context} = made;
            if (this.sent !== this.rev) this.works();
            // What came while there was nothing to show yet is the visit's first wall.
            if (this.due) { reason = this.due; this.due = ''; }
            const keep = reason === 'data' || reason === 'page' || reason === 'view', back = reason === 'back';
            const again = keep || back ? list.findIndex(entry => entry.card.id === this.focus) : -1;
            this.at = again >= 0 ? again : list.length ? (keep ? Math.min(Math.max(this.at, 0), list.length - 1) : 0) : -1;
            this.focus = list[this.at]?.card.id || '';
            const over = {}, groups = [];
            for (const entry of list) if (entry.season) {
                const at = this.places.get(entry.card.id), base = this.rows[at], row = this.row(entry, context), says = {};
                for (const [name, column] of [['ribbon', RIBBON], ['kind', KIND], ['meta', META], ['poster', POSTER], ['episodes', EPISODES], ['warn', WARN]]) if (row[column] !== base[column]) says[name] = row[column];
                if (row[SCORE] !== base[SCORE] || row[SCORE_KIND] !== base[SCORE_KIND]) says.score = [row[SCORE], row[SCORE_KIND]];
                if (says.poster && !this.images) says.poster = model.image(A().posterOf(entry.card, entry.season), 300);
                if (Object.keys(says).length) over[at] = says;
            }
            if (state.sort === 'premiere') list.forEach((entry, at) => {
                const label = A().groupOf(entry.premiere || ''), last = groups[groups.length - 1];
                if (last && last[1] === label) last[2]++; else groups.push([at, label, 1]);
            });
            const chips = chipsData(context, made.suggestions);
            this.seq = ++seqs;
            this.send('view', Object.assign({rev: this.rev, seq: this.seq, reason, keep, order: list.map(entry => this.places.get(entry.card.id)), over, groups, focus: this.focus, empty: list.length ? '' : made.empty, textSeq: this.typing,
                controls: {view: state.view, sort: state.sort, direction: made.direction, sorts: made.sorts.map(rule => [rule.value, rule.label, rule.own]), text: state.text, tagMode: model.tagMode(),
                    rail: railData(context, counts).map((group, at) => [group.key, group.options.map(option => [option.at, option.count]), (state.selection[group.key] || []).map(value => index.facets[at].index.get(value))]),
                    presets: made.presets.map(preset => [preset.key, preset.count === undefined ? null : preset.count, preset.on, preset.label]), chips: chips.chips, total: chips.total, active: chips.active, clear: chips.clear}}, back ? {scroll: this.top} : {}));
            this.tell(list[this.at] || null);
            if (this.editor) this.edit();
            return {seq: this.seq};
        }

        // The strip about a work of the wall, sent when it says something else than the last one.
        tell(entry, force = false, more = {}) {
            const {model} = this;
            model.peeked = entry;
            this.more = more;
            const data = !entry ? {id: '', none: true} : Object.assign(stripData(entry, {index: model.current.index, failed: Boolean(model.shelf.failed)}, model.overviews.get(entry.card.id) || ''), more);
            if (entry) {
                for (const season of data.seasons) season.tip = season.tip || '';
                data.image = this.images ? '' : model.image(data.poster, 200);
                data.poster = data.poster ? [data.poster.id, data.poster.tag] : null;
            }
            this.strips(data, force);
            // The index may be a newer one by the time the summary is here: what is told then is what the strip is about then.
            if (entry) model.overview(entry.card, () => { if (this.active) this.tell(model.peeked, false, this.more); });
        }
        strips(data, force) {
            const text = JSON.stringify(data);
            if (!force && text === this.strip) return;
            this.strip = text;
            this.send('strip', Object.assign({seq: ++seqs}, data));
        }
        // This card has the focus from now on.
        point(id, force) {
            const at = this.model.shown.findIndex(entry => entry.card.id === id);
            if (at < 0) return false;
            this.focus = id;
            this.at = at;
            this.tell(this.model.shown[at], force);
            return true;
        }

        schedule() {
            const {model} = this, state = model.state, week = model.schedule(), index = model.current.index, texts = weekTexts(week), off = daysOff(week, state.mine), key = entry => entry.card ? entry.card.id + '/' + entry.season?.i : entry.subjectId;
            const chosen = this.picked ? week.all.findIndex(entry => key(entry) === this.picked) : -1;
            // The first page of the visit is on show; the wall behind it comes in as from the schedule.
            this.due = '';
            this.seq = ++seqs;
            this.send('schedule', {rev: this.rev, seq: this.seq, mine: state.mine, all: state.all, canAll: Boolean(index.enriched && model.answer), direct: Boolean(state.direct), title: scheduleName(index.enriched), quarter: quarterLabel(week.week.find(day => day.today).day),
                span: plainOf(texts.span), spanParts: said(texts.span).parts, summary: texts.summary.map(plainOf), summaryParts: texts.summary.map(parts => said(parts).parts), note: texts.note, mineTip: MINE, hint: '选中一部，这里显示它的资料', focus: chosen,
                days: week.week.map((day, at) => ({name: A().WEEKDAYS[day.weekday], date: md(day.day), today: day.today, past: day.past, count: day.items.length + ' 部', items: day.items.map(entry => entry.at), off: off[at]})),
                entries: week.all.map(entry => ({title: entry.title, time: timeOf(entry), tip: entry.timeTitle, state: entry.state, mine: entry.mine, id: entry.card?.id || '', season: entry.season?.i || 0, poster: entry.poster ? [entry.poster.id, entry.poster.tag] : null,
                    subject: entry.subjectId, image: entry.card ? this.images ? '' : model.image(entry.poster, 100) : model.store.imageUrl(entry.subjectId) || ''})),
                beside: texts.beside, open: texts.beside.some(one => one.key === state.beside) ? state.beside : ''});
            if (chosen >= 0) this.pick(chosen); else if (this.picked || !this.strip) { this.picked = ''; this.tell(null); }
            model.askSchedule(() => { if (this.active && state.page === 'schedule' && model.state === state) this.schedule(); });
            return {seq: this.seq};
        }
        pick(at, force = false) {
            const {model} = this, entry = model.week?.all[at];
            if (!entry) return false;
            this.picked = entry.card ? entry.card.id + '/' + entry.season?.i : entry.subjectId;
            if (entry.card) this.tell({card: entry.card, season: entry.season}, force, {at});
            else {
                model.peeked = null;
                this.strips(Object.assign(absentData(model.subjectOf(entry), entry), {at, image: model.store.imageUrl(entry.subjectId) || ''}), force);
            }
            return true;
        }

        edit() {
            const editor = this.editor;
            if (!editor.sync()) return this.closeEditor();
            const facets = this.model.current.index.facets, counts = {}, draft = {};
            for (const facet of facets) counts[facet.key] = Array.from(editor.result.counts.get(facet.key));
            for (const facet of facets) if (editor.draft[facet.key]) draft[facet.key] = editor.draft[facet.key].map(value => facet.index.get(value));
            this.send('editor', {rev: this.rev, open: true, title: editor.title, key: editor.key, mode: editor.mode, tagModes: TAG_MODES, draft, counts, result: editor.result.list.length, apply: '查看 ' + editor.result.list.length + ' 部'});
        }
        closeEditor() {
            if (!this.editor) return;
            this.editor = null;
            this.send('editor', {open: false});
        }

        // ---- what the native page asks for ----

        handle(name, args = {}, signal = null) {
            const {model} = this, state = model.state;
            if (!METHODS.includes(name)) throw fault('unavailable', 'wall.' + name);
            if (!state || !model.shelf) throw fault('gone');
            if (!this.active && !READS.includes(name)) throw fault('gone');
            switch (name) {
                case 'ready': return this.again();
                case 'drawn': this.up = true; return {};
                case 'scrolled': {
                    const at = model.shown.findIndex(entry => entry.card.id === String(args.focus));
                    this.top = Number.isFinite(args.top) ? args.top : null;
                    if (at >= 0) { this.at = at; this.focus = model.shown[at].card.id; }
                    return {};
                }
                // Too large for the bridge: reading it again would change nothing. The directory browser may be
                // gone by now, with many pages opened from it, and this button is the way back into it.
                case 'retry': if (this.refused) this.directory(); else model.shelf.retry(); return {};
                case 'back': return this.back() ? {handled: true} : this.hooks.call('back', {}, signal);
                case 'host': return this.hooks.call('ui', {open: String(args.button || '')}, signal);
            }
            // Everything else is about works, and there are none yet.
            if (!model.current || !this.index) throw fault('unavailable', 'the library is still being read');
            const draw = (what, reason) => what === 'view' ? this.view(reason) : what === 'page' ? this.turn(reason) : what === 'schedule' ? this.schedule() : {seq: this.seq};
            const work = id => { const card = this.index.byId.get(String(id || model.peeked?.card.id || '')); if (!card) throw fault('invalid', 'no such work'); return model.peeked?.card === card ? model.peeked : model.find(card.id) || {card, season: null}; };
            const place = {scroll: this.top, native: true}, go = item => this.hooks.call('open', {to: 'item', id: item.Id, item, origin: state.page === 'schedule' ? 'schedule' : 'wall'}, signal);
            switch (name) {
                case 'text': {
                    const before = [state.text, state.sort, state.direction, state.before, model.shown], value = String(args.value ?? '');
                    this.typing = args.seq === undefined ? null : args.seq;
                    model.typed(value);
                    if (state.page !== 'wall') return draw('');
                    const made = model.compute();
                    // Letters a keyboard has not made a word of yet find nothing: what was found before them stays on show.
                    if (args.open && value.trim() && !made.list.length) { [state.text, state.sort, state.direction, state.before, model.shown] = before; return {seq: this.seq, barren: true, text: state.text}; }
                    return this.view('text', made);
                }
                case 'facet': return draw(model.act('facet', args), 'facet');
                case 'clear': case 'reset': case 'clearText': case 'tagMode': return draw(model.act(name, args), name === 'clearText' ? 'text' : 'facet');
                case 'sort': case 'view': case 'preset': return draw(model.act(name, args), name);
                case 'random': {
                    if (state.page !== 'wall' || !model.shown.length) return {id: ''};
                    const id = model.shown[Math.floor(Math.random() * model.shown.length)].card.id;
                    this.send('reveal', {id, why: 'random'});
                    this.point(id);
                    return {id};
                }
                case 'focus': return {found: state.page === 'wall' && this.point(String(args.id), true)};
                case 'scheduleFocus': return {found: state.page === 'schedule' && (args.rev === undefined || args.rev === this.rev) && this.pick(Number(args.at), true)};
                case 'open': return Promise.resolve(model.openWork(work(args.id), place, go)).then(() => ({opened: true}));
                case 'play': {
                    // That it did not start may be known late: whoever has left the wall by then stays where he is.
                    const {library} = model, still = instead => () => { if (this.active && model.library === library) return instead(); };
                    return model.playWork(work(args.id), place, (id, instead) => this.hooks.call('play', {id, position: 'resume'}, signal, still(instead)), go).then(() => ({accepted: true}));
                }
                case 'menu': return this.hooks.call('menu', {id: work(args.id).card.id, context: 'card'}, signal);
                case 'menuCommand': return this.command(work(args.id).card, String(args.command || ''), args.rect, signal);
                case 'schedule': {
                    const page = args.on === false ? 'wall' : 'schedule';
                    if (page === state.page || (page === 'schedule' && this.index.type !== 'tvshows')) return {seq: this.seq};
                    this.closeEditor();
                    if (page === 'schedule') this.picked = this.strip = '';
                    return draw(model.act('page', {page}));
                }
                case 'scheduleToggle': return state.page === 'schedule' ? draw(model.act(name, args)) : {seq: this.seq};
                case 'editorOpen': if (state.page !== 'wall' || !this.index.facets.length) return {}; this.editor = new Editor(model, args.key); this.edit(); return {};
            }
            const editor = this.editor;
            if (!editor) throw fault('gone', 'the filter panel is closed');
            if (name === 'editorClose') { this.closeEditor(); return {}; }
            if (name === 'editorApply') { const applied = editor.apply(); this.closeEditor(); return applied ? this.view('facet') : {}; }
            if (name === 'editorGroup') editor.key = args.key;
            else if (name === 'editorToggle') { if (args.key) editor.key = args.key; if (!editor.toggle(args.value)) return {}; }
            else if (name === 'editorMode') editor.choose(TAG_MODES.some(([mode]) => mode === args.mode) ? args.mode : 'one');
            else if (name === 'editorClear') editor.clear(args.key || undefined);
            else editor.reset();
            this.edit();
            return {result: editor.result ? editor.result.list.length : 0};
        }
        // A command of the menu. Back is Emby's while its dialog is open.
        command(card, command, rect, signal) {
            const {model} = this, {shelf} = model, mine = model.menuFor = {id: card.id};
            const lift = () => { if (model.menuFor === mine) model.menuFor = null; };
            const run = Promise.resolve(this.hooks.call('menuRun', {id: card.id, command, context: 'card', rect}, signal)).then(did => {
                lift();
                if (did && did.command) model.menuDid(did.command, shelf, did.slow);
                return did;
            }, error => { lift(); throw error; });
            return Promise.race([run, new Promise(resolve => setTimeout(() => resolve({command, pending: true}), COMMAND_MS))]);
        }

        // Everything there is, for a native page that was not there to hear it. Behind another page it waits.
        again() {
            this.unheard = !this.active;
            if (this.unheard) return {seq: this.seq};
            const back = this.up || this.visit === 'back';
            owners.set(this.id, this);
            this.send('open', this.openData(back));
            this.sent = 0;
            this.strip = '';
            this.due = back ? 'back' : 'open';
            this.draw('data');
            return {seq: this.seq};
        }
    }
    const METHODS = ['ready', 'drawn', 'scrolled', 'text', 'facet', 'clear', 'clearText', 'reset', 'tagMode', 'sort', 'view', 'preset', 'random', 'focus', 'scheduleFocus', 'open', 'play', 'menu', 'menuCommand', 'schedule', 'scheduleToggle',
        'editorOpen', 'editorGroup', 'editorToggle', 'editorMode', 'editorClear', 'editorReset', 'editorApply', 'editorClose', 'retry', 'back', 'host'];

    // ---- the bridge of nativePages.js ---------------------------------------------

    const bridge = pages => ({
        send: (name, data) => pages.send('wall.' + name, data),
        browse: data => pages.send('home.browse', data),
        call: (method, args, signal, instead) => typeof pages.methods[method] === 'function' ? pages.methods[method](args, signal || new AbortController().signal, instead) : Promise.reject(fault('unavailable', method)),
        template: () => pages.imageTemplate('Primary'), turned: () => pages.refreshView(), show() {},
    });
    // The calls go to the wall on show. A few come when it was left already, and are for that one.
    function install(pages) {
        for (const name of METHODS) pages.methods['wall.' + name] = (args, signal) => new Promise(done => {
            if (!latest || (args.lib && String(args.lib) !== latest.id)) throw fault('gone', 'another library');
            done(latest.handle(name, args, signal));
        });
    }
    if (window.TigerestNativePages) install(window.TigerestNativePages);

    window.TigerestWallModel = {bridge, WallModel, Editor, NativeWall, METHODS, TYPES, TAG_MODES, MINE, names, kept, prefs, railData, chipsData, stripData, absentData, lineData, listColumns, weekTexts, daysOff, timeOf, quarterLabel, hintOf, scheduleName, md, people};
})();
