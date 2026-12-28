'use strict';

// The reading and keeping part of native/animeIndex.js, against a made-up
// Emby and a made-up backend: the first opening of a library, later openings
// that read only what changed, what the user watched meanwhile, and what
// leaves the device on sign-out or when a setting is switched off.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const cases = require('../apple/tools/anime_index_cases.cjs');

const DAY = 86400e3, MINUTE = 60e3;
const BACKEND = 'https://backend.test/community/v1';
const plain = value => JSON.parse(JSON.stringify(value));
const settle = async () => { for (let turn = 0; turn < 60; turn++) await new Promise(resolve => setImmediate(resolve)); };

// A server holding the made-up libraries of the cases. Each item remembers
// when it was last saved and when this user's state of it last changed.
function world({delta = true, userDelta = true, skew = 0, jellyfin = ''} = {}) {
    const data = cases.fixture(), stamp = new Map(), userStamp = new Map(), items = [], log = [], backend = [];
    const self = {data, items, log, backend, now: data.now, backendStatus: 200, settings: {}};
    const add = (item, Type, parent) => {
        const entry = {...item, Type, parent};
        items.push(entry);
        stamp.set(entry, self.now - 40 * DAY);
        userStamp.set(entry, self.now - 40 * DAY);
        return entry;
    };
    for (const {view, items: lists} of data.libraries) {
        for (const item of lists.series) add(item, 'Series', view.id);
        for (const item of lists.seasons) add(item, 'Season', view.id);
        for (const item of lists.episodes) add(item, 'Episode', view.id);
        for (const item of lists.movies) add(item, 'Movie', view.id);
    }
    // The Series items that are not in the library's list (the second folder of a show).
    const hidden = [{Id: '1920', Name: '剑岛', ProviderIds: {Tmdb: '9020'}}, {Id: '1921', Name: '镜之城', ProviderIds: {}}, {Id: '1922', Name: '不在列表里的剧', ProviderIds: {Tmdb: '9999'}}];
    self.find = (Type, test) => items.find(item => item.Type === Type && test(item));
    self.saved = item => stamp.set(item, self.now);
    self.marked = item => userStamp.set(item, self.now);
    self.add = (item, Type, parent) => { const entry = add(item, Type, parent); self.saved(entry); return entry; };
    self.remove = item => items.splice(items.indexOf(item), 1);
    const answer = body => ({ok: true, status: 200, headers: {get: name => name === 'Date' ? new Date(self.now).toUTCString() : null}, json: async () => plain(body)});
    self.fetch = async (address, options = {}) => {
        if (options.signal?.aborted) throw Object.assign(new Error('aborted'), {name: 'AbortError'});
        const url = new URL(address), query = Object.fromEntries(url.searchParams);
        if (address.startsWith(BACKEND)) {
            backend.push({path: url.pathname.replace('/community/v1', '') + url.search, method: options.method || 'GET', headers: options.headers || {}, body: options.body ? JSON.parse(options.body) : null, credentials: options.credentials});
            if (self.backendStatus !== 200) return {ok: false, status: self.backendStatus, headers: {get: () => null}, json: async () => ({})};
            if (url.pathname.endsWith('/anime/schedule')) return answer({data: {...data.schedule, quarter: query.quarter}});
            const asked = JSON.parse(options.body), tv = {}, movie = {}, subjects = {};
            for (const one of asked.tv) {
                const known = data.works.tv[one.id];
                if (!known) continue;
                tv[one.id] = {seasons: Object.fromEntries(Object.entries(known.seasons).filter(([number]) => one.seasons.includes(Number(number)))), ...(known.others ? {others: known.others} : {})};
                for (const matches of Object.values(tv[one.id].seasons).concat([known.others || []])) for (const match of matches) subjects[match.subject] = data.works.subjects[match.subject];
            }
            for (const id of asked.movie) if (data.works.movie[id]) { movie[id] = data.works.movie[id]; subjects[movie[id].subject] = data.works.subjects[movie[id].subject]; }
            // again: the backend is still finding out about what it did not answer, and says when to ask once more.
            return answer({data: {tv, movie, subjects, names: data.works.names, checkedAt: new Date(self.now).toISOString(), ...(self.again ? {again: self.again} : {})}, requestId: 'r'});
        }
        if (jellyfin) {
            assert.equal(url.pathname, '/emby/Items');
            assert.equal(query.userId, 'U');
            assert.deepEqual([options.headers.Authorization, options.headers['X-Emby-Token']], ['MediaBrowser Token="TOKEN"', undefined]);
        } else {
            assert.ok(['/emby/Users/U/Items', '/emby/Users/V/Items'].includes(url.pathname), url.pathname);
            assert.equal(options.headers['X-Emby-Token'], 'TOKEN');
        }
        log.push(query);
        if (self.refuse?.(query)) return {ok: false, status: self.refuse(query), headers: {get: () => null}, json: async () => ({})};
        if (query.Ids) return answer({Items: hidden.filter(item => query.Ids.split(',').includes(item.Id))});
        const types = (query.IncludeItemTypes || '').split(',');
        let list = items.filter(item => item.parent === query.ParentId && types.includes(item.Type));
        if (query.MinPremiereDate) list = list.filter(item => item.PremiereDate && Date.parse(item.PremiereDate) >= Date.parse(query.MinPremiereDate));
        if (query.MinDateLastSaved && delta) list = list.filter(item => stamp.get(item) >= Date.parse(query.MinDateLastSaved));
        if (query.MinDateLastSavedForUser && userDelta) list = list.filter(item => (jellyfin ? stamp : userStamp).get(item) >= Date.parse(query.MinDateLastSavedForUser));
        if (query.IsPlayed === 'true') list = list.filter(item => item.UserData?.Played);
        // skew: a server whose count of a whole list is off from what the list holds.
        if (query.Limit === '0') return answer({Items: [], TotalRecordCount: list.length + (Object.keys(query).some(key => key.startsWith('Min') || key === 'IsPlayed') ? 0 : skew)});
        const from = Number(query.StartIndex) || 0;
        return answer({Items: list.sort((a, b) => a.Id < b.Id ? -1 : 1).slice(from, from + Number(query.Limit)).map(({parent, ...item}) => item)});
    };
    // What IndexedDB would keep: copies, under text keys.
    const kept = new Map();
    self.kept = kept;
    self.storage = {read: async key => structuredClone(kept.get(key)), write: async (key, value) => void kept.set(key, structuredClone(value)), clear: async prefix => { for (const key of [...kept.keys()]) if (key.startsWith(prefix)) kept.delete(key); }};
    // One page: a client that follows the signed-in user.
    self.page = ({user = 'U', native = true} = {}) => {
        const timers = [], handlers = {}, messages = [], word = {native, told: true};
        const context = {console: {info: (...args) => messages.push(args.join(' ')), warn: (...args) => messages.push('warn: ' + args.join(' '))}, AbortController, URL, URLSearchParams,
            setTimeout: task => timers.push(task), clearTimeout() {}, setInterval: () => 0, clearInterval() {}, jmpInfo: {settings: {main: self.settings}},
            TigerestCommunityClient: {baseFor: address => address ? BACKEND : ''}, TigerestServer: {isJellyfin: () => Boolean(jellyfin), fields: names => names}, TigerestNativePages: {enabled: () => word.told && word.native, refused: () => word.told && !word.native}};
        const A = cases.load(context);
        const api = {getUrl: (name, query) => 'http://emby.test/emby/' + name + '?' + new URLSearchParams(Object.entries(query).map(([key, value]) => [key, String(value)])), accessToken: () => 'TOKEN',
            getCurrentUserId: () => page.user, serverId: () => 'S', serverAddress: () => 'http://emby.test:8096'};
        const page = {A, api, user, timers, messages, handlers, word};
        page.store = new A.AnimeStore({connectionManager: {currentApiClient: () => page.user ? api : null}, events: {on: (target, name, handler) => { handlers[name] = handler; }, off: (target, name) => { delete handlers[name]; }}, storage: self.storage,
            fetch: self.fetch, now: () => self.now, local: A.zoneTime(cases.ZONE), poll: 0});
        page.flush = async () => { while (timers.length) timers.shift()(); await settle(); };
        // Opens a library and waits until it has nothing left to do.
        page.open = async (at, seen = []) => {
            const shelf = page.store.open(data.libraries[at].view);
            shelf.on(one => seen.push({complete: one.complete, cards: one.index.cards.length, enriched: one.index.enriched, busy: one.busy, requests: log.length}));
            await settle();
            await shelf.started;
            await settle();
            await page.flush();
            return shelf;
        };
        return page;
    };
    return self;
}
const listed = (log, from = 0) => log.slice(from).map(query => query.Ids ? 'Ids' : query.IncludeItemTypes + (query.Limit === '0' ? ' count' : '') + (query.MinPremiereDate ? ' recent' : '') + (query.MinDateLastSaved ? ' changed' : '')
    + (query.MinDateLastSavedForUser ? ' marked' : '') + (query.IsPlayed ? ' watched' : ''));
const card = (shelf, name) => shelf.index.cards.find(one => one.name === name);

test('the first opening shows the wall before every episode is read', async () => {
    const server = world(), page = server.page(), seen = [];
    const shelf = await page.open(0, seen);
    assert.deepEqual([seen[0].complete, seen[0].cards, seen[0].busy], [false, 32, true], 'shows, seasons and what aired lately make the first wall');
    assert.deepEqual(listed(server.log.slice(0, seen[0].requests)).sort(), ['Episode recent', 'Ids', 'Season', 'Series']);
    assert.deepEqual([shelf.complete, shelf.index.cards.length, shelf.busy, shelf.error], [true, 34, false, '']);
    assert.equal(server.log.filter(query => query.IncludeItemTypes === 'Episode' && !query.MinPremiereDate && query.Limit !== '0' && !query.IsPlayed).length, 1, 'every episode is read once');
    assert.ok(server.log.every(query => query.Limit === '0' || query.Ids || (query.EnableTotalRecordCount === 'false' && query.Recursive === 'true' && query.ParentId === '11')));
    assert.ok(server.log.filter(query => query.IncludeItemTypes === 'Episode' && query.Limit !== '0').every(query => query.Fields.split(',').includes('UserDataLastPlayedDate')),
        'Emby 4.10 leaves the time of watching out unless it is asked for');
    // The same index as the lists give directly, with the backend's answer in.
    const A = page.A, direct = A.build(A.assemble(server.data.libraries[0].view, {...cases.rowsOf(A, server.data.libraries[0].items), strayTmdb: {1920: '9020', 1921: '', 1922: '9999'}}), server.data.works,
        A.clockAt(server.now, A.zoneTime(cases.ZONE)));
    assert.equal(shelf.index.enriched, true);
    assert.deepEqual(plain(shelf.index.cards.map(one => [one.id, one.my, one.count, one.score, one.tags, one.airing])), plain(direct.cards.map(one => [one.id, one.my, one.count, one.score, one.tags, one.airing])));
    assert.deepEqual(plain(card(shelf, '剑岛').seasons.map(season => season.count)), [12, 12], 'the second folder of a show is filed under it');
    assert.deepEqual(plain(shelf.rows.strayTmdb), {1920: '9020', 1921: '', 1922: '9999'});
    // What is kept on the device.
    assert.deepEqual([...server.kept.keys()].sort(), ['S|U|#works', 'S|U|11']);
    const record = server.kept.get('S|U|11');
    assert.deepEqual([record.format, record.type, record.series.length, record.seasons.length, record.episodes.length, record.delta, record.userDelta, record.synced], [1, 'tvshows', 34, record.seasons.length, 492, true, true, server.now - server.now % 1000]);
    assert.equal(record.episodes.length, server.items.filter(item => item.Type === 'Episode' && item.parent === '11').length);
    assert.ok(page.messages.some(line => line.includes('poster wall knows 34 works')));
});

test('the backend is sent TMDB ids and season numbers, and nothing of the Emby session', async () => {
    const server = world(), page = server.page();
    await page.open(0);
    const asked = server.backend.filter(call => call.path === '/anime/works');
    assert.ok(asked.length >= 1);
    for (const call of asked) {
        assert.deepEqual([call.method, call.credentials, Object.keys(call.headers)], ['POST', 'omit', ['Content-Type']]);
        assert.deepEqual(Object.keys(call.body).sort(), ['movie', 'tv']);
        assert.ok(call.body.tv.every(one => Object.keys(one).sort().join() === 'id,seasons' && /^\d+$/.test(one.id) && one.seasons.every(Number.isInteger)));
        assert.equal(JSON.stringify(call).includes('TOKEN'), false);
    }
    const ids = asked.flatMap(call => call.body.tv.map(one => one.id));
    assert.equal(new Set(ids).size, ids.length, 'each show is asked about once');
    assert.equal(ids.length, 31, 'the three without a TMDB id are not');
    assert.deepEqual(asked.flatMap(call => call.body.tv).find(one => one.id === '9014').seasons, [1, 2, 3], 'specials are not asked about');
    assert.deepEqual(asked.flatMap(call => call.body.tv).find(one => one.id === '9020').seasons, [1, 2]);
    // A film library asks about films.
    await page.open(1);
    const films = server.backend.filter(call => call.path === '/anime/works').at(-1);
    assert.deepEqual([films.body.tv.length, films.body.movie.length], [0, 13]);
    assert.equal(page.store.imageUrl('701'), BACKEND + '/anime/images/701');
});

test('a later opening shows the kept library at once and reads only what changed', async () => {
    const server = world();
    await server.page().open(0);
    const before = server.log.length, asked = server.backend.length, seen = [], synced = server.kept.get('S|U|11').synced;
    server.now += 2 * 3600e3;
    const page = server.page(), shelf = await page.open(0, seen);
    assert.deepEqual([seen[0].complete, seen[0].cards, seen[0].enriched, seen[0].requests], [true, 34, true, before], 'from the device, before any request');
    assert.deepEqual(listed(server.log, before).sort(), ['Episode changed', 'Episode count', 'Episode count watched', 'Episode marked', 'Season changed', 'Season count', 'Series', 'Series changed', 'Series count'].sort());
    assert.equal(server.log.slice(before).find(query => query.MinDateLastSaved).MinDateLastSaved, new Date(synced - 10 * MINUTE).toISOString(), 'from ten minutes before the last check');
    assert.equal(server.backend.length, asked, 'the backend was asked within the week: nothing to ask');
    assert.equal(seen.length, 1, 'nothing changed, nothing is drawn again');
    assert.equal(shelf.index.cards.length, 34);
    // Asked again at once, it does not check again; made to, it does.
    const checked = server.log.length;
    assert.equal(await shelf.refresh(), false);
    assert.equal(server.log.length, checked);
    await shelf.refresh(true);
    assert.ok(server.log.length > checked);
});

test('what changed on the server and what the user watched reach the wall', async () => {
    const server = world();
    await server.page().open(0);
    server.now += DAY;
    const page = server.page(), seen = [], shelf = await page.open(0, seen);
    const show = server.find('Series', item => item.Name === '夜风咖啡馆'), season = server.find('Season', item => item.SeriesId === show.Id);
    assert.deepEqual([plain(card(shelf, '夜风咖啡馆').my), card(shelf, '夜风咖啡馆').count], [['unseen'], 10]);
    // An episode arrives, the first one is watched, the show becomes a favourite.
    server.now += 3600e3;
    server.add({Id: '39001', SeriesId: show.Id, SeriesName: show.Name, SeasonId: season.Id, ParentIndexNumber: 1, IndexNumber: 11, PremiereDate: '2026-12-09T16:00:00.0000000Z', DateCreated: '2026-12-10T10:00:00.0000000Z', UserData: {Played: false}}, 'Episode', '11');
    const first = server.find('Episode', item => item.SeriesId === show.Id && item.IndexNumber === 1);
    first.UserData = {Played: true, LastPlayedDate: '2026-12-10T12:30:00.0000000Z'};
    server.marked(first);
    show.UserData = {...show.UserData, IsFavorite: true};
    const from = server.log.length;
    assert.equal(await shelf.refresh(true), true);
    assert.deepEqual([plain(card(shelf, '夜风咖啡馆').my), card(shelf, '夜风咖啡馆').count, card(shelf, '夜风咖啡馆').lastPlayed], [['following', 'new', 'fav'], 11, '2026-12-10T12:30']);
    assert.equal(listed(server.log, from).includes('Episode'), false, 'without reading every episode again');
    // Unwatched again.
    server.now += MINUTE;
    first.UserData = {Played: false};
    server.marked(first);
    await shelf.refresh(true);
    assert.deepEqual(plain(card(shelf, '夜风咖啡馆').my), ['unseen', 'fav']);
    // An episode is deleted: the counts no longer agree, and the library is read again.
    server.now += MINUTE;
    server.remove(server.find('Episode', item => item.Id === '39001'));
    const again = server.log.length;
    await shelf.refresh(true);
    assert.equal(card(shelf, '夜风咖啡馆').count, 10);
    assert.ok(listed(server.log, again).includes('Episode'), 'read in full');
    assert.equal(listed(server.log, again).includes('Episode recent'), false, 'the wall is already there: no first step');
    await page.flush();
    assert.equal(server.kept.get('S|U|11').episodes.some(row => row.id === '39001'), false);
    // A whole show is added.
    server.now += MINUTE;
    server.add({Id: '1999', Name: '新来的剧', SortName: '新来的剧', ProductionYear: 2026, ProviderIds: {Tmdb: '9026'}, DateCreated: '2026-12-10T00:00:00.0000000Z', ImageTags: {}, UserData: {}}, 'Series', '11');
    server.add({Id: '2999', SeriesId: '1999', SeriesName: '新来的剧', IndexNumber: 1, ImageTags: {}}, 'Season', '11');
    server.add({Id: '39002', SeriesId: '1999', SeriesName: '新来的剧', SeasonId: '2999', ParentIndexNumber: 1, IndexNumber: 1, PremiereDate: '2026-12-08T00:00:00.0000000Z', DateCreated: '2026-12-10T00:00:00.0000000Z', UserData: {}}, 'Episode', '11');
    await shelf.refresh(true);
    assert.equal(card(shelf, '新来的剧').count, 1);
    assert.equal(shelf.index.cards.length, 35);
});

test('servers that cannot say what changed are still kept up to date', async () => {
    // No way to ask for changed items: the counts tell whether the library still holds.
    const server = world({delta: false});
    await server.page().open(0);
    assert.equal(server.kept.get('S|U|11').delta, false);
    server.now += DAY;
    const page = server.page(), shelf = await page.open(0), from = server.log.length;
    await shelf.refresh(true);
    assert.equal(listed(server.log, from).some(line => line.includes('changed') || line === 'Episode'), false, 'unchanged: counts and marks only');
    const show = server.find('Series', item => item.Name === '夜风咖啡馆');
    server.add({Id: '39001', SeriesId: show.Id, SeriesName: show.Name, SeasonId: server.find('Season', item => item.SeriesId === show.Id).Id, ParentIndexNumber: 1, IndexNumber: 11, PremiereDate: '2026-12-09T16:00:00.0000000Z',
        DateCreated: '2026-12-10T10:00:00.0000000Z', UserData: {Played: false}}, 'Episode', '11');
    await shelf.refresh(true);
    assert.equal(card(shelf, '夜风咖啡馆').count, 11, 'a count that moved has the library read again');
    // No way to ask whose state changed: every watched episode is listed.
    const blunt = world({userDelta: false});
    await blunt.page().open(0);
    assert.equal(blunt.kept.get('S|U|11').userDelta, false);
    blunt.now += DAY;
    const other = blunt.page(), wall = await other.open(0);
    const seen = blunt.find('Episode', item => item.SeriesId === blunt.find('Series', one => one.Name === '夜风咖啡馆').Id && item.IndexNumber === 1);
    seen.UserData = {Played: true, LastPlayedDate: '2026-12-10T12:30:00.0000000Z'};
    const start = blunt.log.length;
    await wall.refresh(true);
    assert.deepEqual(plain(card(wall, '夜风咖啡馆').my), ['following', 'new']);
    assert.ok(listed(blunt.log, start).includes('Episode watched'));
    const done = blunt.find('Episode', item => item.SeriesId === blunt.find('Series', one => one.Name === '海猫亭').Id && item.IndexNumber === 12);
    done.UserData = {Played: false};
    await wall.refresh(true);
    assert.deepEqual(plain(card(wall, '海猫亭').my), ['following'], 'an episode marked unwatched is no longer in that list');
});

test('a Jellyfin library is read and kept up to date on every version', async () => {
    for (const version of ['10.10', '12']) {
        // Before 10.11 the date of a change asked for alone ends in an error of the server.
        const server = world({jellyfin: version});
        if (version === '10.10') server.refuse = query => query.MinDateLastSaved && !query.MinDateLastSavedForUser ? 500 : 0;
        const first = await server.page().open(0);
        assert.deepEqual([first.complete, first.failed, first.error, first.index.cards.length], [true, false, '', 34], version);
        assert.deepEqual([server.kept.get('S|U|11').delta, server.kept.get('S|U|11').userDelta], [true, false], 'Jellyfin does not tell whose state changed');
        server.now += DAY;
        const page = server.page(), shelf = await page.open(0), show = server.find('Series', item => item.Name === '夜风咖啡馆');
        const from = server.log.length;
        // Watched one, and gave one back: the number of watched episodes stays the same.
        const watched = server.find('Episode', item => item.SeriesId === show.Id && item.IndexNumber === 1), given = server.find('Episode', item => item.UserData?.Played && item.SeriesId !== show.Id);
        watched.UserData = {Played: true, LastPlayedDate: '2026-12-10T12:30:00.0000000Z'};
        given.UserData = {Played: false};
        // A series gets another name.
        show.Name = show.SortName = '夜风咖啡馆 改';
        server.saved(show);
        assert.equal(await shelf.refresh(true), true);
        assert.deepEqual(plain(card(shelf, '夜风咖啡馆 改').my), ['following', 'new']);
        assert.equal(shelf.rows.episodes.get(String(given.Id)).v[3], 0, 'and the one given back is not watched');
        assert.equal(listed(server.log, from).includes('Episode'), false, 'without reading every episode again');
    }
});

test('a server that fails when asked for changes is told by its counts; one that is gone is not taken for that', async () => {
    const server = world();
    server.refuse = query => query.MinDateLastSaved || query.MinDateLastSavedForUser ? 500 : 0;
    const shelf = await server.page().open(0);
    assert.deepEqual([shelf.complete, shelf.failed, server.kept.get('S|U|11').delta, server.kept.get('S|U|11').userDelta], [true, false, false, false]);
    const other = world();
    other.refuse = query => query.MinDateLastSaved ? 502 : 0;
    const wall = await other.page().open(0);
    assert.deepEqual([wall.complete, wall.failed, wall.error, other.kept.has('S|U|11')], [false, true, 'library list: HTTP 502', false]);
});

test('a server whose counts are off is not read in full at every check', async () => {
    const server = world({skew: 2}), page = server.page(), shelf = await page.open(0);
    assert.deepEqual(plain(shelf.meta.skew), [2, 2, 2]);
    const from = server.log.length;
    server.now += 3600e3;
    assert.equal(await shelf.refresh(true), false);
    assert.equal(listed(server.log, from).includes('Episode'), false);
    // It still notices what is gone.
    server.remove(server.find('Episode', item => item.SeriesId === server.find('Series', one => one.Name === '夜风咖啡馆').Id && item.IndexNumber === 10));
    server.now += 3600e3;
    await shelf.refresh(true);
    assert.ok(listed(server.log, from).includes('Episode'));
    assert.equal(card(shelf, '夜风咖啡馆').count, 9);
    // A record kept before the counts were compared this way.
    const plainServer = world();
    await plainServer.page().open(0);
    const old = plainServer.kept.get('S|U|11');
    delete old.skew;
    const later = plainServer.log.length, again = await plainServer.page().open(0);
    assert.deepEqual(plain(again.meta.skew), [0, 0, 0]);
    assert.equal(listed(plainServer.log, later).includes('Episode'), false);
});

test('a library is read in full again after a month', async () => {
    const server = world();
    await server.page().open(0);
    server.now += 31 * DAY;
    const from = server.log.length, shelf = await server.page().open(0);
    assert.ok(listed(server.log, from).includes('Episode'));
    assert.equal(listed(server.log, from).includes('Episode recent'), false);
    assert.equal(shelf.meta.full, server.now);
});

test('films: one list, and what was watched since', async () => {
    const server = world(), page = server.page(), shelf = await page.open(1);
    assert.deepEqual(listed(server.log), ['Movie', 'Movie count changed', 'Movie count']);
    assert.deepEqual([shelf.index.type, shelf.index.cards.length, shelf.index.enriched, shelf.complete], ['movies', 14, true, true]);
    assert.deepEqual(['People', 'UserDataLastPlayedDate'].map(field => server.log[0].Fields.split(',').includes(field)), [true, true]);
    const film = server.find('Movie', item => !item.UserData.Played);
    film.UserData = {Played: true, LastPlayedDate: '2026-12-09T13:00:00.0000000Z'};
    await shelf.refresh(true);
    assert.deepEqual(plain(shelf.index.cards.find(one => one.id === film.Id).my.filter(state => state !== 'fav')), ['done']);
    assert.equal(page.store.open({id: '44', name: '音乐', type: 'music'}), null, 'other kinds of library have no wall');
});

test('an id that is no TMDB number is not sent, and what the backend lists beside a show\'s seasons is kept', async () => {
    const server = world(), page = server.page();
    // Whatever the library's owner typed into Emby's field.
    server.find('Series', item => item.Name === '海猫亭').ProviderIds.Tmdb = '09011';
    server.find('Series', item => item.Name === '星海旅团').ProviderIds.Tmdb = 'tt9001';
    server.data.works.tv['9013'].others = [{subject: '799', airs: ['2025-10-01', '2025-12-17']}];
    server.data.works.subjects['799'] = {...server.data.works.subjects['701'], name: 'ほしの旅人 外伝'};
    const shelf = await page.open(0);
    const ids = server.backend.filter(call => call.path === '/anime/works').flatMap(call => call.body.tv.map(one => one.id));
    assert.deepEqual([ids.length, ids.includes('9013'), ids.some(id => id === '09011' || id === 'tt9001' || id === '9011' || id === '9001')], [29, true, false]);
    assert.deepEqual([card(shelf, '海猫亭').matched, card(shelf, '星之旅人').matched], [false, true]);
    const kept = server.kept.get('S|U|#works');
    assert.deepEqual(plain(kept.tv['9013'].others), [{subject: '799', airs: ['2025-10-01', '2025-12-17']}]);
    assert.equal(kept.subjects['799'].name, 'ほしの旅人 外伝', 'with its subject, which nothing else points at');
});

test('while the backend is still finding out about a show, it is asked again when it says, and not for ever', async () => {
    const asks = server => server.backend.filter(call => call.path === '/anime/works' && call.body.tv.some(one => one.id === '9700')).length;
    const server = world(), page = server.page();
    server.again = 120;
    const live = await page.open(2);
    assert.equal(asks(server), 1);
    assert.deepEqual(plain([server.kept.get('S|U|#works').tv['9700'].retry, server.kept.get('S|U|#works').tv['9700'].tries]), [server.now + 120e3, 1]);
    // Not before the time it named.
    server.now += 100e3;
    await live.refresh(true);
    await settle();
    assert.equal(asks(server), 1);
    for (let round = 0; round < 6; round++) { server.now += 121e3; await live.refresh(true); await settle(); await page.flush(); }
    assert.equal(asks(server), 4, 'three more times; then it rests like anything the backend does not know');
    assert.equal(server.kept.get('S|U|#works').tv['9700'].retry, undefined);
    // What was answered is not marked, whatever else the backend is still looking up.
    const anime = world();
    anime.again = 120;
    await anime.page().open(0);
    const marked = Object.entries(anime.kept.get('S|U|#works').tv).filter(([, one]) => one.retry).map(([id]) => id);
    assert.deepEqual([marked.includes('9001'), marked.includes('9104'), marked.length < 6], [false, true, true]);
    // The store wakes itself for it, and takes the answer when it has come.
    const other = world(), second = other.page();
    other.again = 120;
    const shelf = second.store.open(other.data.libraries[2].view);
    await settle();
    await shelf.started;
    await settle();
    assert.equal(asks(other), 1);
    other.again = 0;
    other.data.works.tv['9700'] = {seasons: {1: [{subject: '701', episodes: [1, 12], match: 'guess'}]}};
    other.now += 121e3;
    await second.flush();
    await second.flush();
    assert.equal(asks(other), 2);
    const known = other.kept.get('S|U|#works').tv['9700'];
    assert.deepEqual([known.seasons[1][0].subject, 'retry' in known, 'tries' in known], ['701', false, false]);
});

test('a library the backend does not know, or a backend that does not answer, leaves the wall on Emby alone', async () => {
    const server = world(), page = server.page();
    const live = await page.open(2);
    assert.deepEqual([live.index.enriched, live.index.cards.length], [false, 6]);
    assert.equal(server.kept.get('S|U|#works').tv['9700'].seasons, null, 'what the backend has nothing for is remembered');
    const asked = server.backend.length;
    server.now += 6 * DAY;
    await live.refresh(true);
    await settle();
    assert.equal(server.backend.length, asked + 1);
    assert.deepEqual(server.backend.at(-1).body.tv.map(one => one.id), ['9701'], 'and not asked about again within the week, but for the one that is on air');
    // The backend is down.
    const down = world();
    down.backendStatus = 404;
    const other = down.page(), shelf = await other.open(0);
    assert.deepEqual([shelf.index.enriched, shelf.complete, shelf.error], [false, true, '']);
    assert.equal(down.backend.length, 1);
    assert.ok(other.messages.some(line => line.includes('no anime data from the backend for now')));
    down.now += 10 * MINUTE;
    await shelf.refresh(true);
    assert.equal(await other.store.schedule(), null);
    assert.equal(down.backend.length, 1, 'left alone for half an hour');
    down.backendStatus = 200;
    down.now += 25 * MINUTE;
    await shelf.refresh(true);
    await settle();
    assert.equal(shelf.index.enriched, true, 'and asked again after it');
});

test('what the backend said is kept for a week, a day for what is on air', async () => {
    const server = world();
    await server.page().open(0);
    const count = () => server.backend.filter(call => call.path === '/anime/works').length, ids = () => server.backend.at(-1).body.tv.map(one => one.id).sort();
    const first = count();
    server.now += 25 * 3600e3;
    await server.page().open(0);
    assert.equal(count(), first + 1);
    assert.deepEqual(ids(), ['9001', '9002', '9003', '9004', '9005', '9006', '9008', '9010', '9023'], 'only what is on air or about to be');
    server.now += 7 * DAY;
    await server.page().open(0);
    assert.equal(ids().length, 31, 'everything again after a week');
    // A new season of a known show is asked about at once.
    const show = server.find('Series', item => item.Name === '海猫亭');
    server.add({Id: '2998', SeriesId: show.Id, SeriesName: show.Name, IndexNumber: 2, ImageTags: {}}, 'Season', '11');
    server.add({Id: '39003', SeriesId: show.Id, SeriesName: show.Name, SeasonId: '2998', ParentIndexNumber: 2, IndexNumber: 1, PremiereDate: '2026-12-01T00:00:00.0000000Z', DateCreated: '2026-12-02T00:00:00.0000000Z', UserData: {}}, 'Episode', '11');
    server.now += 3600e3;
    await server.page().open(0);
    assert.deepEqual(server.backend.at(-1).body.tv, [{id: '9011', seasons: [1, 2]}]);
});

test('the week\'s broadcasts are asked for once in a while', async () => {
    const server = world(), page = server.page(), shelf = await page.open(0);
    const answer = await page.store.schedule();
    assert.deepEqual([answer.quarter, answer.items.length], ['2026-10', server.data.schedule.items.length]);
    assert.equal(server.backend.at(-1).path, '/anime/schedule?quarter=2026-10');
    assert.deepEqual(Object.keys(server.backend.at(-1).headers), []);
    const asked = server.backend.length;
    server.now += 5 * 3600e3;
    await page.store.schedule();
    assert.equal(server.backend.length, asked);
    server.now += 2 * 3600e3;
    await page.store.schedule();
    assert.equal(server.backend.length, asked + 1);
    assert.equal(page.A.schedule(shelf.index, answer, {all: true}).entries.length, 10);
    // The night before a quarter belongs to the evening's broadcasts: the schedule's day begins at five.
    const today = server.now, before = server.backend.length;
    for (const [at, quarter] of [['2026-12-31T23:59:00+08:00', '2026-10'], ['2027-01-01T04:59:00+08:00', '2026-10'], ['2027-01-01T05:00:00+08:00', '2027-01']]) {
        server.now = new Date(at).getTime();
        assert.equal(page.store.quarter(), quarter, at);
    }
    server.now = today;
    assert.equal(server.backend.length, before);
    await page.flush();
    assert.equal(server.kept.get('S|U|#works').schedule.quarter, '2026-10', 'kept with the rest of the backend\'s answers');
    // The next quarter's is another one.
    server.now = Date.parse('2027-01-02T03:00:00Z');
    await page.store.schedule();
    assert.equal(server.backend.at(-1).path, '/anime/schedule?quarter=2027-01');
});

test('signing out, or switching the wall off, leaves nothing of it on the device', async () => {
    const server = world(), page = server.page();
    await page.open(0);
    await page.open(1);
    server.kept.set('S|other|11', {format: 1});
    assert.deepEqual([...server.kept.keys()].sort(), ['S|U|#works', 'S|U|11', 'S|U|22', 'S|other|11']);
    let left = 0;
    page.store.on(() => left++);
    page.handlers.localusersignedout();
    await settle();
    assert.deepEqual([...server.kept.keys()], ['S|other|11'], 'another user\'s stays');
    assert.deepEqual([left, page.store.shelves.size, page.store.account], [1, 0, null]);
    // Switched off in the settings.
    const again = world(), second = again.page();
    const shelf = await second.open(0);
    again.settings.animeWall = false;
    second.store.watch();
    await settle();
    assert.deepEqual([[...again.kept.keys()], second.store.open(again.data.libraries[0].view), shelf.live()], [[], null, false]);
    again.settings.animeWall = true;
    assert.ok(await second.open(0));
    assert.deepEqual([...again.kept.keys()].sort(), ['S|U|#works', 'S|U|11']);
});

test('switching the anime data off removes the backend\'s part and only that', async () => {
    const server = world(), page = server.page(), seen = [];
    const shelf = await page.open(0, seen);
    assert.equal(shelf.index.enriched, true);
    const asked = server.backend.length;
    server.settings.animeMetadata = false;
    page.store.watch();
    await settle();
    assert.deepEqual([shelf.index.enriched, shelf.index.cards.length, [...server.kept.keys()]], [false, 34, ['S|U|11']]);
    assert.equal(await page.store.schedule(), null);
    await shelf.refresh(true);
    assert.equal(server.backend.length, asked, 'nothing is sent while it is off');
    server.settings.animeMetadata = true;
    page.store.watch();
    await settle();
    await page.flush();
    assert.deepEqual([shelf.index.enriched, server.backend.length > asked, [...server.kept.keys()].sort()], [true, true, ['S|U|#works', 'S|U|11']]);
});

test('each user of a server has their own, and Jellyfin has none', async () => {
    const server = world(), page = server.page();
    const mine = await page.open(0);
    page.user = 'V';
    const theirs = await page.open(0);
    assert.notEqual(theirs, mine);
    assert.deepEqual([mine.live(), theirs.live(), page.store.account.key], [false, true, 'S|V']);
    assert.deepEqual([...server.kept.keys()].sort(), ['S|U|#works', 'S|U|11', 'S|V|#works', 'S|V|11'], 'switching users deletes nothing; signing out does');
    page.user = '';
    assert.equal(page.store.open(server.data.libraries[0].view), null);
    // On Jellyfin the wall is one of the native pages: without those there is none.
    const jellyfin = world({jellyfin: '12'}).page({native: false});
    assert.equal(jellyfin.store.enabled(), false);
    assert.equal(jellyfin.store.open(server.data.libraries[0].view), null);
});

test('on Jellyfin what is kept stays until it is said whether there are native pages', async () => {
    const server = world({jellyfin: '12'}), first = server.page();
    await first.open(0);
    assert.ok(server.kept.has('S|U|11'));
    // The next start: the word comes a moment after the page.
    const next = server.page();
    next.word.told = false; next.store.watch(); await settle(); await next.flush();
    assert.ok(server.kept.has('S|U|11'), 'every start would read the whole library anew');
    next.word.told = true; next.word.native = false; next.store.watch(); await settle(); await next.flush();
    assert.deepEqual([...server.kept.keys()], [], 'there are none: nothing of the wall stays');
});

test('what the server says is gone leaves the wall at once, and what is new is looked for at the next visit', async () => {
    const server = world(), page = server.page(), shelf = await page.open(0), {items} = server;
    const changed = Data => page.handlers.message({}, {MessageType: 'LibraryChanged', Data}), full = from => listed(server.log, from).filter(one => one === 'Episode').length;
    const before = shelf.index.cards.length, of = id => items.filter(item => String(item.Id) === id || String(item.SeriesId) === id);
    const {id} = shelf.index.cards.find(one => one.name !== '剑岛' && of(one.id).length > 5), inside = of(id);
    inside.forEach(server.remove);
    const from = server.log.length;
    changed({ItemsRemoved: [Number(id)]});
    assert.equal(shelf.index.cards.some(one => one.id === id), false, 'at once');
    assert.equal(shelf.index.cards.length, before - 1);
    await settle(); await page.flush();
    assert.equal(full(from), 0, 'the whole library was read again for one work');
    assert.ok(server.log.length > from, 'and checked');
    assert.equal(server.kept.get('S|U|11').series.some(row => row.id === id), false, 'not back at the next start');
    // Said by mistake, or only moved: the counts bring it back.
    const other = shelf.index.cards[0], again = server.log.length;
    changed({ItemsRemoved: [other.id]}); await settle(); await page.flush();
    assert.ok(shelf.index.cards.some(one => one.id === other.id)); assert.equal(full(again), 1);
    // Nothing of ours: the next visit checks, however soon it comes; nothing is asked before.
    const quiet = server.log.length;
    changed({ItemsAdded: ['new'], ItemsRemoved: ['elsewhere']}); page.handlers.message({}, {MessageType: 'UserDataChanged', Data: {}}); page.handlers.message({}, undefined);
    await settle(); assert.equal(server.log.length, quiet);
    await page.open(0); assert.ok(server.log.length > quiet);
    const checked = server.log.length; await page.open(0); assert.equal(server.log.length, checked, 'and then not again so soon');
    page.user = ''; page.store.watch(); assert.equal(page.handlers.message, undefined, 'signed out');
});

// The lists were read before the deletion, the counts after it: the difference then passed for the server's own, and the card stayed for a month.
test('what is deleted while the library is being read in full does not come back', async () => {
    for (const again of [false, true]) {
        const server = world(), {items} = server, of = id => items.filter(item => String(item.Id) === id || String(item.SeriesId) === id);
        if (again) { await server.page().open(0); of(String(server.find('Series', item => of(String(item.Id)).length > 3).Id)).forEach(server.remove); }
        const page = server.page(), id = String(server.find('Series', item => item.Name !== '剑岛' && of(String(item.Id)).length > 5).Id);
        let deleted = false, shown = null;
        page.store.fetch = async (address, options) => {
            const query = new URL(address).searchParams, told = await server.fetch(address, options);
            if (!deleted && query.get('IncludeItemTypes') === 'Episode' && query.get('Limit') !== '0' && !query.get('MinPremiereDate') && !query.get('IsPlayed') && !query.get('MinDateLastSaved') && !query.get('MinDateLastSavedForUser')) {
                deleted = true;
                of(id).forEach(server.remove);
                assert.ok(shelf.index.cards.some(one => one.id === id));
                page.handlers.message({}, {MessageType: 'LibraryChanged', Data: {ItemsRemoved: [id]}});
                shown = shelf.index.cards.some(one => one.id === id);
            }
            return told;
        };
        const shelf = page.store.open(server.data.libraries[0].view);
        await settle(); await shelf.started; await settle(); await page.flush(); await page.open(0);
        assert.deepEqual([deleted, shown], [true, false], 'it leaves the wall at once');
        assert.deepEqual([shelf.complete, shelf.index.cards.some(one => one.id === id)], [true, false], again ? 'read again' : 'read for the first time');
        const record = server.kept.get('S|U|11');
        assert.equal(record.series.some(row => row.id === id) || record.episodes.some(row => row.sid === id), false, 'nor at the next start');
        assert.deepEqual(plain(record.skew), [0, 0, 0]);
    }
    // Said by mistake, or only moved, while it was being read: the counts bring it back.
    const server = world(), page = server.page(), id = String(server.find('Series', item => item.Name === '夜风咖啡馆').Id), answer = server.fetch;
    let told = false;
    page.store.fetch = (address, options) => {
        if (!told && address.includes('IncludeItemTypes=Episode') && !address.includes('MinPremiereDate')) { told = true; page.handlers.message({}, {MessageType: 'LibraryChanged', Data: {ItemsRemoved: [id]}}); }
        return answer(address, options);
    };
    const shelf = page.store.open(server.data.libraries[0].view);
    await settle(); await shelf.started; await settle(); await page.flush();
    assert.deepEqual([told, shelf.index.cards.some(one => one.id === id), shelf.index.cards.length], [true, true, 34]);
    assert.deepEqual(plain(server.kept.get('S|U|11').skew), [0, 0, 0]);
});

test('a failed read is reported and can be tried again', async () => {
    const server = world(), page = server.page(), fetch = server.fetch;
    let broken = true;
    page.store.fetch = (address, options) => broken && address.includes('IncludeItemTypes=Season') ? Promise.resolve({ok: false, status: 502, headers: {get: () => null}, json: async () => ({})}) : fetch(address, options);
    const shelf = page.store.open(server.data.libraries[0].view), seen = [];
    shelf.on(one => seen.push([one.error, one.index?.cards.length ?? null]));
    await settle();
    assert.deepEqual(seen, [['library list: HTTP 502', null]]);
    assert.equal(server.kept.has('S|U|11'), false);
    broken = false;
    shelf.started = null;
    await shelf.start();
    await settle();
    assert.deepEqual([shelf.error, shelf.complete, shelf.index.cards.length], ['', true, 34]);
});

// Found by an outside review of 3.3.3: two cards with one TMDB id asked the backend in turn without end.
test('one TMDB id on two cards is asked about once, with the seasons of both', async () => {
    const server = world(), show = server.find('Series', item => item.Name === '夜风咖啡馆'), tmdb = show.ProviderIds.Tmdb;
    server.add({...show, Id: '1502', Name: '第二季单独列出'}, 'Series', '11');
    server.add({...server.find('Season', item => item.SeriesId === show.Id), Id: '2502', SeriesId: '1502', IndexNumber: 2}, 'Season', '11');
    server.add({...server.find('Episode', item => item.SeriesId === show.Id && item.IndexNumber === 1), Id: '99911', SeriesId: '1502', SeasonId: '2502', ParentIndexNumber: 2}, 'Episode', '11');
    const page = server.page(), shelf = await page.open(0);
    const asked = () => server.backend.filter(call => call.path === '/anime/works').flatMap(call => call.body.tv.filter(one => one.id === tmdb).map(one => one.seasons));
    assert.deepEqual(asked(), [[1, 2]], 'both seasons in one question, and no second one');
    assert.deepEqual([...page.store.works.tv[tmdb].asked], [1, 2]);
    // Another library's season of the same work is added to what is kept, not put in its place.
    page.store.works.tv[tmdb].asked = [1, 2, 3];
    shelf.store.learn(shelf);
    await settle(); await page.flush();
    assert.deepEqual(asked(), [[1, 2]], 'nothing is missing, nothing is asked');
});

test('a library whose episodes failed to be read says so, and is read again', async () => {
    const server = world(), page = server.page(), fetch = page.store.fetch;
    let broken = true;
    page.store.fetch = (address, options) => {
        const query = new URL(address).searchParams;
        const all = query.get('IncludeItemTypes') === 'Episode' && !query.has('MinPremiereDate') && query.get('Limit') !== '0';
        return broken && all ? Promise.resolve({ok: false, status: 503, headers: {get: () => null}, json: async () => ({})}) : fetch(address, options);
    };
    const shelf = await page.open(0);
    assert.deepEqual([shelf.complete, shelf.failed, shelf.error, shelf.index.cards.length], [false, true, 'library list: HTTP 503', 32], 'the first cards stay, the failure is told');
    shelf.store.learn(shelf); await settle(); await page.flush();
    assert.equal(shelf.error, 'library list: HTTP 503', 'an answer from the backend does not hide it');
    broken = false;
    // Coming back to the wall (or 重试) reads the library again.
    await shelf.refresh();
    await settle(); await page.flush();
    assert.deepEqual([shelf.complete, shelf.failed, shelf.error, shelf.index.cards.length], [true, false, '', 34]);
});

test('what a check read before it failed is shown, and a library opened again is checked', async () => {
    const server = world(), page = server.page(), fetch = page.store.fetch;
    const shelf = await page.open(0), next = () => card(shelf, '夜风咖啡馆').next?.e;
    const id = server.find('Series', item => item.Name === '夜风咖啡馆').Id;
    const first = server.find('Episode', item => item.SeriesId === id && item.IndexNumber === 1);
    assert.equal(next(), 1);
    server.now += 3600e3;
    first.UserData = {Played: true, LastPlayedDate: new Date(server.now).toISOString()};
    server.marked(first);
    let broken = true;
    page.store.fetch = (address, options) => {
        const query = new URL(address).searchParams;
        return broken && query.get('IsPlayed') === 'true' && query.get('Limit') === '0' ? Promise.resolve({ok: false, status: 503, headers: {get: () => null}, json: async () => ({})}) : fetch(address, options);
    };
    await shelf.refresh(true);
    assert.equal(next(), 2, 'the episode marked watched before the failure counts');
    assert.equal(shelf.error, 'library list: HTTP 503');
    broken = false;
    await shelf.refresh(true);
    assert.deepEqual([next(), shelf.error], [2, '']);
    // Opening the same library again in the same session asks what changed since.
    server.now += 3600e3;
    const second = server.find('Episode', item => item.SeriesId === id && item.IndexNumber === 2);
    second.UserData = {Played: true, LastPlayedDate: new Date(server.now).toISOString()};
    server.marked(second);
    const before = server.log.length;
    assert.equal(await page.open(0), shelf);
    assert.ok(server.log.length > before, 'the library was checked');
    assert.equal(next(), 3);
});

test('the community client names the service for any Emby address', () => {
    const context = {URL, URLSearchParams, AbortController, setTimeout, clearTimeout, crypto: require('node:crypto').webcrypto};
    context.window = context;
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../native/communityClient.js'), 'utf8'), context);
    const Client = context.TigerestCommunityClient, home = Client.baseFor('http://192.168.5.150:8095'), away = Client.baseFor('https://emby.example.org');
    assert.match(home, /^http:\/\/192\.168\.5\.150:\d+\/community\/v1$/);
    assert.match(away, /^https:\/\/[a-z.]+:\d+\/community\/v1$/);
    assert.deepEqual([Client.baseFor(''), Client.baseFor(undefined), Client.baseFor('not an address')], [away, away, away], 'the public one unless Emby is reached on the home network');
});

test('the wall can name the episode to go on with', async () => {
    const server = world(), page = server.page(), shelf = await page.open(0);
    const going = shelf.index.cards.filter(one => one.next);
    assert.ok(going.length > 5, 'shows with something left to watch: ' + going.length);
    for (const one of going) {
        const item = server.items.find(item => item.Id === shelf.episodeId(one.id, one.next.s, one.next.e));
        assert.ok(item, one.name + ' ' + JSON.stringify(one.next));
        assert.deepEqual([item.Type, item.IndexNumber, Boolean(item.UserData?.Played)], ['Episode', one.next.e, false], one.name);
        assert.ok(item.SeriesId === one.id || shelf.hidden[item.SeriesId] === one.id, one.name + ': an episode of this card');
    }
    // A show kept in two folders is one card; the episode may be in the folder that is not shown.
    const sword = card(shelf, '剑岛'), second = server.items.find(item => item.Id === shelf.episodeId(sword.id, 2, 1));
    assert.ok(second && second.SeriesId !== sword.id && shelf.hidden[second.SeriesId] === sword.id, 'the second folder\'s episode: ' + JSON.stringify(second && [second.Id, second.SeriesId]));
    // Two folders can hold the same episode: the copy not watched yet is the one named.
    const first = server.items.find(item => item.Id === shelf.episodeId(sword.id, 1, 1)), copies = server.items.filter(item => item.Type === 'Episode' && item.ParentIndexNumber === 1 && item.IndexNumber === 1
        && (item.SeriesId === sword.id || shelf.hidden[item.SeriesId] === sword.id));
    assert.deepEqual([copies.length, copies.filter(item => !item.UserData?.Played).map(item => item.Id)], [2, [first.Id]]);
    // One that was watched is still named when there is no other.
    const only = server.items.find(item => item.Type === 'Episode' && item.UserData?.Played && item.SeriesName === '星海旅团');
    assert.equal(shelf.episodeId(only.SeriesId, only.ParentIndexNumber, only.IndexNumber), only.Id);
    assert.deepEqual([shelf.episodeId(sword.id, 1, 99), shelf.episodeId(sword.id, 7, 1), shelf.episodeId('no such card', 1, 1)], ['', '', '']);
    // A library of films has no episodes to name.
    const films = await page.open(1);
    assert.equal(films.episodeId(films.index.cards[0].id, 1, 1), '');
});

test('every client loads the wall after the index it draws from, and shows its two settings', () => {
    const root = path.join(__dirname, '..'), read = file => fs.readFileSync(path.join(root, file), 'utf8');
    const desktop = read('src/system/SystemComponent.cpp').match(/extension\/(\w+)\.js/g).map(name => name.slice(10, -3));
    const phone = JSON.parse('[' + /val nativeFiles = listOf\(([^)]*)\)/.exec(read('android/app/src/main/java/top/tigerest/theater/WebHost.kt'))[1] + ']').map(name => name.replace(/\.js$/, ''));
    const pad = /SCRIPTS = '([^']+)'/.exec(read('apple/tools/sync_resources.py'))[1].split(' ');
    for (const [client, list] of Object.entries({desktop, android: phone, apple: pad})) {
        const at = name => list.indexOf(name);
        // The wall searches with the library search's tables, and embycompat.js registers its page.
        assert.ok(at('librarySearch') >= 0 && at('librarySearch') < at('animeIndex') && at('animeIndex') < at('animeWall') && at('animeWall') < at('embycompat'), client + ': ' + list.join(' '));
        assert.ok(at('homeTransitions') >= 0 && at('homeMotion') >= 0, client + ': the poster flight knows the wall\'s cards');
    }
    const main = JSON.parse(read('resources/settings/settings_description.json')).find(section => section.section === 'main').values;
    const android = /"main" to setOf\(([^)]*)\)/.exec(read('android/app/src/main/java/top/tigerest/theater/SettingsStore.kt'))[1], apple = /"main": \[([^\]]*)\]/.exec(read('apple/App/SettingsStore.swift'))[1];
    for (const name of ['animeWall', 'animeMetadata']) {
        const entry = main.find(value => value.value === name);
        assert.ok(entry, name);
        assert.equal(entry.default, true, name);
        assert.ok(entry.display_name && entry.help && !entry.hidden && !entry.platforms, name);
        assert.ok(android.includes('"' + name + '"'), name + ' on Android: ' + android);
        assert.ok(apple.includes('"' + name + '"'), name + ' on iPhone and iPad: ' + apple);
    }
    assert.doesNotMatch(main.find(value => value.value === 'animeWall').help, /电脑版/, 'the wall on Jellyfin is for every client');
    // What the help says the wall sends is what the store sends: no account, no watch state.
    assert.match(main.find(value => value.value === 'animeMetadata').help, /TMDB 编号和季号/);
    // The page and its route are registered with Emby's loader, before the plugin that wires the home's motion.
    const compat = read('native/embycompat.js'), ids = /nativePluginIds = \[([^\]]*)\]/.exec(compat)[1];
    assert.ok(ids.indexOf('tigerest/wall.js') >= 0 && ids.indexOf('tigerest/wall.js') < ids.indexOf('tigerest/session-navigation.js'), ids);
    assert.match(compat, /defineModule\('tigerest\/wall-view\.js', \['modules\/viewmanager\/baseview\.js'\]/);
});
