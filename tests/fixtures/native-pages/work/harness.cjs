// The model of the work and episode page (native/workModel.js) without a page:
// a made-up server, the bridge's page half in small, and everything that was
// sent. Used by tests/test_work_model.js and by make.cjs, which writes the
// samples beside this file.
process.env.TZ = 'Asia/Shanghai';
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const native = path.resolve(__dirname, '../../../../native');
const copy = value => value === undefined ? undefined : JSON.parse(JSON.stringify(value));
const NOW = Date.parse('2026-12-23T12:00:00Z');

// data: {items: [Emby item], seasons: {seriesId: [season]}, episodes: {seasonId: [episode]}, next: {seriesId: episodeId}, sources: {id: [MediaSource]},
//        similar, lists, extras, parts, upcoming: {id: [item]}, admin}
function server(data) {
    const api = {data, asked: [], user: 'viewer', address: 'http://fixture.invalid', cap: 100, gate: null};
    const every = () => [...data.items, ...Object.values(data.seasons || {}).flat(), ...Object.values(data.episodes || {}).flat()];
    const page = items => ({Items: copy(items), TotalRecordCount: items.length});
    const ask = async (name, id, query, signal) => {
        api.asked.push([name, id, query]);
        await api.gate?.(name, id, query);
        if (signal?.aborted) throw Object.assign(new Error('aborted'), {name: 'AbortError'});
    };
    const rows = name => async (user, id) => { await ask(name, id); return copy(data[name]?.[id] || []); };
    return Object.assign(api, {
        serverId: () => 'fixture', serverAddress: () => api.address, getCurrentUserId: () => api.user, getCurrentUser: async () => ({Policy: {IsAdministrator: !!data.admin}}),
        getImageUrl: (id, options) => `${api.address}/Items/${id}/Images/${options.type}${options.index == null ? '' : '/' + options.index}?${new URLSearchParams({maxWidth: options.maxWidth, tag: options.tag})}`,
        async getItem(user, id, query, signal) { await ask('item', id, query, signal); return copy(every().find(item => item.Id === id)); },
        async getSeasons(id, query, signal) { await ask('seasons', id, query, signal); return page(data.seasons?.[id] || []); },
        async getEpisodes(id, query, signal) {
            await ask('episodes', id, query, signal);
            const all = data.episodes?.[query.SeasonId] || [];
            return {Items: copy(all.slice(query.StartIndex, query.StartIndex + Math.min(api.cap, query.Limit))), TotalRecordCount: all.length};
        },
        async getResumableItemsFromSeries(query, signal) { await ask('next', query.SeriesId, query, signal); return page(every().filter(item => item.Id === data.next?.[query.SeriesId])); },
        async getSimilarItems(id, query) { await ask('similar', id, query); return page(data.similar?.[id] || []); },
        async getItems(user, query, signal) { await ask('lists', query.ListItemIds, query, signal); return page(data.lists?.[query.ListItemIds] || []); },
        async getLiveTvPrograms(query) { await ask('upcoming', query.LibrarySeriesId, query); return page(data.upcoming?.[query.LibrarySeriesId] || []); },
        getSpecialFeatures: rows('extras'), getAdditionalVideoParts: rows('parts'),
        ungroupVersions: async id => { await ask('ungroup', id); }
    });
}

function events() {
    const list = new Map();
    return {list, on: (object, name, fn) => { list.set(object, [...(list.get(object) || []), [name, fn]]); },
        off: (object, name, fn) => { list.set(object, (list.get(object) || []).filter(row => row[0] !== name || row[1] !== fn)); },
        trigger: (object, name, args = []) => { for (const [one, fn] of [...(list.get(object) || [])]) if (one === name) fn({type: name}, ...args); }};
}

// works: what the client holds of Bangumi, as TigerestAnimeIndex.instance.works. settings: Emby's user settings; unread: they never come.
// lists: localStorage.
module.exports = {server, events, NOW, open({data, settings = {}, works = null, width = 1440, ratio = 1, enabled = true, bridge = true, watch = true, unread = false, lists = {}} = {}) {
    const sent = [], calls = [], bus = events(), listeners = {}, known = new Map(), api = server(data), user = {hideEpisodeSpoilerInfo: () => false, ...settings};
    let account = api, view = null, seq = 0;
    const playback = {asked: [], async getPlaybackMediaSources(item) { this.asked.push(item.Id); return copy(data.sources?.[item.Id] || []); }};
    class FixedDate extends Date { constructor(...args) { super(...(args.length ? args : [NOW])); } static now() { return NOW; } }
    const document = {head: null, body: {classList: {contains: () => false}}, documentElement: {lang: 'zh-cn'}, addEventListener() {}, removeEventListener() {}, querySelector: () => null, querySelectorAll: () => [], getElementById: () => null,
        createElement: () => ({value: '', set innerHTML(html) { this.value = html; }})};
    const window = {console, document, AbortController, setTimeout, clearTimeout, setInterval, clearInterval, URL, Date: FixedDate, innerWidth: width, devicePixelRatio: ratio, addEventListener() {}, removeEventListener() {},
        MutationObserver: class { observe() {} disconnect() {} }, localStorage: {getItem: key => lists[key] ?? null, setItem: (key, value) => { lists[key] = value; }},
        jmpInfo: {settings: {main: {}, home: {}}}, TigerestWatch: {available: watch}, Emby: {importModule: async name => unread ? new Promise(() => {}) : ({default: name.includes('usersettings') ? user : (calls.push(['module', name]), async () => {})})}};
    window.window = window.globalThis = window;
    if (bridge) window.TigerestNativePages = {methods: {play: async options => { calls.push(['play', copy(options)]); return {accepted: true}; }}, enabled: () => enabled, view: () => view,
        // As the bridge says it when a page is about to show: the address is part of the key.
        session: () => ({key: api.told ?? api.address}),
        on(name, fn) { (listeners[name] ||= new Set()).add(fn); return () => listeners[name].delete(fn); },
        items: {get: id => known.get(String(id)) || null, add: rows => { for (const row of [rows].flat()) known.set(String(row.Id), {...known.get(String(row.Id)), ...row}); }},
        // Through text, as the real bridge sends it.
        send: (topic, value) => { if (!enabled) return false; sent.push({topic, data: copy(value)}); return true; }};
    vm.createContext(window);
    for (const name of ['animeIndex.js', 'homeGallery.js', 'detailPage.js', 'workModel.js']) vm.runInContext(fs.readFileSync(path.join(native, name), 'utf8'), window, {filename: name});
    window.TigerestAnimeIndex.instance = {enabled: () => true, worksFor: () => works, now: () => NOW, local: ms => { const at = new Date(ms + 8 * 36e5); return {year: at.getUTCFullYear(), month: at.getUTCMonth() + 1, day: at.getUTCDate(), weekday: at.getUTCDay(), hours: at.getUTCHours(), minutes: at.getUTCMinutes()}; }};
    const emit = (name, value) => { for (const fn of listeners[name] || []) fn(value); }, settle = (ms = 20) => new Promise(resolve => setTimeout(resolve, ms));
    window.TigerestDetailPage.attach({router: {}, manager: {currentApiClient: () => account}, playback, events: bus});
    const item = id => [...data.items, ...Object.values(data.seasons || {}).flat(), ...Object.values(data.episodes || {}).flat()].find(row => row.Id === id);
    const home = {window, api, bus, playback, sent, calls, known, settle, item, lists, Model: window.TigerestWorkModel,
        // As Emby goes there: the page is about to show, the item is read, its files are asked for, it is shown.
        async visit(id, {viewId = 1, isBack = false, seen = item(id), half = false} = {}) {
            await settle(1);
            if (seen) window.TigerestNativePages.items.add(copy(seen));
            emit('view', view = {seq: ++seq, name: 'item', phase: 'before', itemId: id, viewId, isBack, params: {id}});
            if (half) return;
            await home.arrive(viewId);
        },
        async arrive(viewId = 1) {
            const id = view.itemId, read = copy(item(id));
            await settle(1);
            if (['Movie', 'Episode'].includes(read.Type)) await playback.getPlaybackMediaSources(read);
            window.TigerestNativePages.items.add(read);
            emit('item', {viewId, seq, item: read});
            emit('view', view = {...view, phase: 'shown'});
            await settle();
        },
        go(name, more = {}) { emit('view', view = {seq: ++seq, name, phase: 'before', viewId: 99, params: {}, ...more}); emit('view', view = {...view, phase: 'shown'}); },
        message: (MessageType, Data) => bus.trigger(api, 'message', [{MessageType, Data}]),
        stop: info => bus.trigger(playback, 'playbackstop', [info]),
        call: async (method, args = {}) => copy(await window.TigerestNativePages.methods[method](args, new AbortController().signal)),
        take: () => sent.splice(0), signOut: () => { account = {serverId: () => 'fixture', getCurrentUserId: () => null}; }};
    return home;
}};
