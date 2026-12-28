// The home's model (native/homeModel.js) without a page: a made-up server, a
// made-up shell, and everything that was sent. Used by tests/test_home_model.js
// and by make.cjs, which writes the samples beside this file.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const native = path.resolve(__dirname, '../../../../native');
const ENTITIES = {amp: '&', lt: '<', gt: '>', quot: '"', nbsp: ' '};

// data: {views: [view], works: {viewId: [item]}, resume: [episode or film], favorites: [item], counts: {id: [played, total]}}
// A work is an Emby item; its `latest` is its newest episode ({season, number, name, at, played}).
function server(data) {
    const api = {data, asked: [], user: 'viewer', address: 'http://fixture.invalid', gate: null};
    const all = () => Object.values(data.works).flat().concat(data.favorites || []);
    const bare = ({latest, ...item}) => item;
    // The server lists new arrivals as episodes of their series.
    const arrival = item => !item.latest ? bare(item) : {Id: item.Id + '-e' + item.latest.number, Type: 'Episode', Name: item.latest.name || '', SeriesId: item.Id, SeriesName: item.Name,
        SeriesPrimaryImageTag: item.ImageTags?.Primary, ParentIndexNumber: item.latest.season ?? 1, IndexNumber: item.latest.number, DateCreated: item.latest.at, UserData: {Played: !!item.latest.played}};
    const page = items => ({Items: items, TotalRecordCount: items.length});
    Object.assign(api, {
        serverId: () => 'fixture', serverAddress: () => api.address, getCurrentUserId: () => api.user,
        getImageUrl: (id, options) => data.picture ? data.picture(id, options) : `${api.address}/Items/${id}/Images/${options.type}?maxWidth=${options.maxWidth}&tag=${options.tag}&quality=${options.quality}`,
        async getUserViews(query, user, signal) { await api.ask({views: true}, signal); return page(data.views); },
        async getResumableItems(user, query, signal) {
            await api.ask({resume: true, ...query}, signal);
            return page((data.resume || []).filter(item => !query.ParentId || (data.works[query.ParentId] || []).some(work => work.Id === (item.SeriesId || item.Id))));
        },
        async getItems(user, query, signal) {
            await api.ask(query, signal);
            if (query.Ids) return page(query.Ids.split(',').map(id => all().find(item => item.Id === id)).filter(Boolean).map(bare));
            if (query.Limit === 0) { const [played, total] = data.counts?.[query.ParentId] || [undefined, undefined]; return {Items: [], TotalRecordCount: query.IsPlayed ? played : total}; }
            if (query.IsPlayed) return page([]);
            if (query.IsFavorite) return page((data.favorites || []).map(bare));
            if (query.Limit === 1) { const work = all().find(item => item.Id === query.ParentId); return page(work?.latest ? [arrival(work)] : []); }
            const works = query.ParentId ? data.works[query.ParentId] || [] : all();
            return page([...new Map(works.map(item => [item.Id, item])).values()].sort((a, b) => (b.latest?.at || b.DateCreated || '').localeCompare(a.latest?.at || a.DateCreated || '')).map(arrival));
        },
        // Tests hold or fail requests here: gate(query) may return a promise or throw.
        async ask(query, signal) {
            api.asked.push(query);
            await api.gate?.(query);
            if (signal?.aborted) throw Object.assign(new Error('aborted'), {name: 'AbortError'});
        }
    });
    return api;
}

// The schedule as animeIndex.js answers it, with the entries given.
function schedule(items, {enabled = true} = {}) {
    const shelf = {index: {enriched: false}, failed: false, error: '', listeners: new Set(), on(listener) { this.listeners.add(listener); return () => this.listeners.delete(listener); }};
    return {items, shelf, keeps: true, keepsUp() { return this.keeps; }, WEEKDAYS: ['周日', '周一', '周二', '周三', '周四', '周五', '周六'],
        schedule() { return {week: [{weekday: 3, day: '2026-12-23', today: true, past: false, items: this.items}]}; },
        clockAt: now => ({now}), instance: {now: Date.now, local: null, keptSchedule: () => null, enabled: () => enabled, open: () => shelf, schedule: async () => null}};
}

module.exports = {server, schedule, open({data, settings = {}, today = null, pages = true, bridge = {}, banners = {}, options = {}} = {}) {
    const sent = [], calls = [], api = server(data);
    const window = {console, AbortController, setTimeout, clearTimeout, setInterval, clearInterval, Promise, Date, Math, JSON, URL, addEventListener() {}, MutationObserver: class { observe() {} disconnect() {} },
        document: {addEventListener() {}, querySelector: () => null, querySelectorAll: () => [], documentElement: {classList: {contains: () => false}},
            // Only plainText() of homeGallery.js makes an element here.
            createElement: () => ({set innerHTML(html) { this.value = html.replace(/&(\w+);/g, (all, name) => ENTITIES[name] ?? all); }, value: ''})},
        jmpInfo: {settings: {home: {displayOrder: 'resume', summaryEntry: 'continue', libraryLayout: '', ...settings}, main: {}}, settingsUpdate: []},
        TigerestAnimeIndex: today, TigerestAnimeWall: today ? {showSchedule: library => { calls.push(['schedule', library.Id]); }} : null};
    window.window = window.globalThis = window;
    if (pages) window.TigerestNativePages = {methods: {}, ready: Promise.resolve(true), enabled: () => true, covering: () => true,
        // Through text, as the real bridge sends it.
        send: (topic, value) => sent.push({topic, data: JSON.parse(JSON.stringify(value))}), ...bridge};
    vm.createContext(window);
    for (const name of ['homeData.js', 'homeGallery.js']) vm.runInContext(fs.readFileSync(path.join(native, name), 'utf8'), window, {filename: name});
    // Banners need IndexedDB and a canvas; here they are given.
    if (window.TigerestHomeGallery) window.TigerestHomeGallery.shared = {...window.TigerestHomeGallery.shared,
        bannerPicture: async (key, known) => { const banner = banners[key.split('|').at(-1)]; return banner ? {...banner, mark: banner.picture} : null; }};
    vm.runInContext(fs.readFileSync(path.join(native, 'homeModel.js'), 'utf8'), window, {filename: 'homeModel.js'});
    const services = {apiProvider: () => api, router: {showItem: (item, id) => { calls.push(['item', item.Id, item.Type || '', id]); }, showSearch: () => { calls.push(['search']); }},
        playback: {play: async query => { calls.push(['play', query]); }}, openFavorites: () => { calls.push(['favorites']); }, ...options};
    const Model = window.TigerestHomeModel, model = Model.attach(services);
    return {window, api, model, Model, sent, calls, banners, services,
        call: async (method, args) => JSON.parse(JSON.stringify(await window.TigerestNativePages.methods[method](args, new AbortController().signal) ?? null)),
        take: () => sent.splice(0),
        settle: (ms = 30) => new Promise(resolve => setTimeout(resolve, ms))};
}};
