// A made-up Emby around the poster wall, for tests/test_anime_wall_ui.cjs: a
// server that answers from the libraries of the anime index cases, a backend,
// and as much of Emby's router and view manager as the wall and the poster
// flight meet. window.WALL_DATA is what apple/tools/anime_index_cases.cjs
// makes up, with its time zone.
(function () {
    'use strict';
    const data = window.WALL_DATA, DAY = 86400e3, BACKEND = location.origin + '/community/v1';
    const plain = value => JSON.parse(JSON.stringify(value));
    const items = [], stamp = new Map(), userStamp = new Map(), log = [], backend = [];
    const state = {now: data.now, backendStatus: 200, delay: 0, played: [], shown: [], menus: [], menu: null};
    for (const {view, items: lists} of data.libraries) {
        for (const [list, Type] of [['series', 'Series'], ['seasons', 'Season'], ['episodes', 'Episode'], ['movies', 'Movie']]) {
            for (const item of lists[list]) {
                const entry = {...plain(item), Type, parent: view.id};
                items.push(entry);
                stamp.set(entry, state.now - 40 * DAY);
                userStamp.set(entry, state.now - 40 * DAY);
            }
        }
    }
    // The Series items that are not in the library's list (the second folder of a show).
    const hidden = [{Id: '1920', Name: '剑岛', ProviderIds: {Tmdb: '9020'}}, {Id: '1921', Name: '镜之城', ProviderIds: {}}, {Id: '1922', Name: '不在列表里的剧', ProviderIds: {Tmdb: '9999'}}];
    const byId = id => items.find(item => item.Id === String(id));

    // ---- the server and the backend ----

    const answer = body => ({ok: true, status: 200, headers: {get: name => name === 'Date' ? new Date(state.now).toUTCString() : null}, json: async () => plain(body)});
    async function fetchFake(address, options = {}) {
        if (state.delay) await new Promise(done => setTimeout(done, state.delay));
        if (options.signal?.aborted) throw Object.assign(new Error('aborted'), {name: 'AbortError'});
        const url = new URL(address, location.href), query = Object.fromEntries(url.searchParams);
        if (String(address).startsWith(BACKEND)) {
            backend.push({path: url.pathname.replace('/community/v1', '') + url.search, method: options.method || 'GET', body: options.body ? JSON.parse(options.body) : null});
            if (state.backendStatus !== 200) return {ok: false, status: state.backendStatus, headers: {get: () => null}, json: async () => ({})};
            if (url.pathname.endsWith('/anime/schedule')) return answer({data: {...data.schedule, quarter: query.quarter}});
            const asked = JSON.parse(options.body), tv = {}, movie = {}, subjects = {};
            for (const one of asked.tv) {
                const known = data.works.tv[one.id];
                if (!known) continue;
                tv[one.id] = {seasons: Object.fromEntries(Object.entries(known.seasons).filter(([number]) => one.seasons.includes(Number(number))))};
                for (const matches of Object.values(tv[one.id].seasons)) for (const match of matches) subjects[match.subject] = data.works.subjects[match.subject];
            }
            for (const id of asked.movie) if (data.works.movie[id]) { movie[id] = data.works.movie[id]; subjects[movie[id].subject] = data.works.subjects[movie[id].subject]; }
            return answer({data: {tv, movie, subjects, names: data.works.names, checkedAt: new Date(state.now).toISOString()}, requestId: 'r'});
        }
        log.push(query);
        if (query.Ids) return answer({Items: hidden.filter(item => query.Ids.split(',').includes(item.Id))});
        const types = (query.IncludeItemTypes || '').split(',');
        let list = items.filter(item => item.parent === query.ParentId && types.includes(item.Type));
        if (query.MinPremiereDate) list = list.filter(item => item.PremiereDate && Date.parse(item.PremiereDate) >= Date.parse(query.MinPremiereDate));
        if (query.MinDateLastSaved) list = list.filter(item => stamp.get(item) >= Date.parse(query.MinDateLastSaved));
        if (query.MinDateLastSavedForUser) list = list.filter(item => userStamp.get(item) >= Date.parse(query.MinDateLastSavedForUser));
        if (query.IsPlayed === 'true') list = list.filter(item => item.UserData?.Played);
        if (query.Limit === '0') return answer({Items: [], TotalRecordCount: list.length});
        const from = Number(query.StartIndex) || 0;
        return answer({Items: list.sort((a, b) => a.Id < b.Id ? -1 : 1).slice(from, from + Number(query.Limit)).map(({parent, ...item}) => item)});
    }

    // A poster of one flat colour with the title on it, different for each item.
    function poster(id) {
        const item = byId(id), name = item?.Name || item?.SeriesName || String(id);
        let hash = 0;
        for (const char of String(id)) hash = (hash * 31 + char.charCodeAt(0)) % 360;
        return 'data:image/svg+xml,' + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="200" height="300"><rect width="200" height="300" fill="hsl(${hash},42%,34%)"/>`
            + `<circle cx="100" cy="112" r="56" fill="hsl(${(hash + 40) % 360},50%,58%)"/><text x="100" y="236" fill="#fff" font-size="22" text-anchor="middle" font-family="sans-serif">${name.slice(0, 7)}</text></svg>`);
    }
    const api = {
        getUrl: (name, query = {}) => location.origin + '/emby/' + name + '?' + new URLSearchParams(Object.entries(query).map(([key, value]) => [key, String(value)])),
        accessToken: () => 'TOKEN', getCurrentUserId: () => 'U', serverId: () => 'S', serverAddress: () => 'http://emby.test:8096', isLoggedIn: () => true,
        async getItem(user, id) {
            const view = data.libraries.find(library => library.view.id === String(id))?.view;
            if (view) return {Id: view.id, Name: view.name, Type: 'CollectionFolder', CollectionType: view.type};
            const item = byId(id);
            if (!item) throw new Error('no item ' + id);
            return {...plain(item), Overview: '这是《' + (item.Name || '') + '》的简介。', UserData: {...item.UserData, PlaybackPositionTicks: state.positions?.[item.Id] || 0}};
        },
        getImageUrl: id => poster(id),
        getCurrentUser: async () => ({Id: 'U', Policy: {IsAdministrator: true}}),
    };
    const connectionManager = {currentApiClient: () => state.signedOut ? null : api};
    const handlers = {};
    const events = {on: (target, name, handler) => { handlers[name] = handler; }};

    // ---- the router and its views ----

    const stage = document.querySelector('.mainAnimatedPages'), stack = [];
    const parse = url => { const at = url.indexOf('?'); return {path: at < 0 ? url : url.slice(0, at), params: Object.fromEntries(new URLSearchParams(at < 0 ? '' : url.slice(at + 1)))}; };
    function build(entry) {
        const view = document.createElement('div'), wall = window.TigerestAnimeWall;
        view.className = 'view page';
        entry.view = view;
        if (entry.path === wall.PATH) entry.controller = wall.create(view);
        else if (entry.path === '/item') {
            const item = byId(entry.params.id) || {};
            view.classList.add('view-item-item');
            view.innerHTML = `<div class="detailImageContainer"><img class="cardImage" src="${poster(entry.params.id)}"></div><h1>${item.Name || entry.params.id}</h1><button id="detail-back">返回</button>`;
            view.querySelector('button').onclick = () => router.back();
        } else view.innerHTML = `<h1 class="plain">${entry.path === '/home' ? '首页' : 'Emby 原版页面'} ${entry.url}</h1>`;
        stage.appendChild(view);
    }
    function show(entry, back) {
        const made = !entry.view;
        if (made) build(entry);
        entry.view.classList.remove('hide');
        entry.view.dispatchEvent(new CustomEvent('viewbeforeshow', {detail: {isBack: back, isRestored: !made}, bubbles: true}));
        state.shown.push(entry.url);
        entry.controller?.resume(entry.params, {refresh: made, back});
    }
    function leave(entry) {
        if (!entry?.view) return;
        entry.controller?.pause();
        entry.view.classList.add('hide');
    }
    function discard(entry) {
        if (!entry?.view) return;
        entry.controller?.destroy();
        entry.view.remove();
        entry.view = entry.controller = null;
    }
    const top = () => stack[stack.length - 1] || null;
    const router = {
        baseUrl: () => '',
        getRouteUrl(item) {
            if (item.Type === 'CollectionFolder' || item.Type === 'UserView') return (item.CollectionType === 'movies' ? '/videos' : '/tv') + '?serverId=S&parentId=' + item.Id;
            return '/item?id=' + item.Id + '&serverId=S';
        },
        showItem(item) { return router.show(router.getRouteUrl(item)); },
        async show(url) {
            leave(top());
            const entry = {url, ...parse(url), view: null, controller: null};
            stack.push(entry);
            show(entry, false);
        },
        async back() {
            if (stack.length < 2) return;
            const gone = stack.pop();
            leave(gone);
            discard(gone);
            show(top(), true);
        },
        // Emby's replaceState: the current entry becomes another address, and is shown when asked.
        replaceState(url, dispatch) {
            const gone = stack.pop();
            leave(gone);
            discard(gone);
            const entry = {url, ...parse(url), view: null, controller: null};
            stack.push(entry);
            if (dispatch) show(entry, false);
        },
        canGoBack: () => stack.length > 1,
        currentViewPath: () => top()?.url || '',
        goHome: () => router.show('/home'),
    };
    const viewManager = {currentViewInfo: () => { const entry = top(); return entry ? {params: entry.params, contextPath: entry.url, path: entry.path} : {}; }, disableRestoreOnCurrentViews() {}};
    const pageJs = {replace: (url, unused, dispatch) => router.replaceState(url, dispatch), back: () => router.back()};
    const playback = {play: async options => { state.played.push(plain(options)); }};
    // Emby's menu for an item, as its module loader hands it out. It stays open until the test chooses a
    // command or closes it; closed without a choice it rejects with nothing, as Emby's does.
    const itemMenu = {show: options => new Promise((done, fail) => {
        state.menus.push({ids: options.items.map(item => item.Id), type: options.items[0]?.Type, user: options.user?.Id, play: options.play,
            x: options.positionClientX ?? null, y: options.positionClientY ?? null, anchor: options.positionTo?.dataset?.id || ''});
        state.menu = {choose: command => { state.menu = null; done({command, updated: true}); }, close: () => { state.menu = null; fail(); }};
    })};
    window.Emby = Object.assign(window.Emby || {}, {importModule: async name => { if (name === './modules/itemcontextmenu.js') return itemMenu; throw new Error('no module ' + name); }});

    window.jmpInfo ||= {settings: {main: {}}};
    window.jmpInfo.settings ||= {};
    window.jmpInfo.settings.main ||= {};
    // The pictures of what the library does not hold come from this page's own address, never from the real service.
    window.TigerestCommunityClient = Object.assign(window.TigerestCommunityClient || {}, {baseFor: address => address ? BACKEND : ''});

    const A = window.TigerestAnimeIndex;
    const store = new window._animeIndexPlugin({connectionManager, events, fetch: fetchFake, now: () => state.now, local: A.zoneTime(data.zone), poll: 0});
    window.TigerestAnimeWall.attach({router, manager: connectionManager, playback});
    const settle = result => result;
    const library = at => { const view = data.libraries[at].view; return {Id: view.id, Name: view.name, Type: 'CollectionFolder', CollectionType: view.type, ServerId: 'S'}; };

    window.fixture = {
        data, state, log, backend, api, router, viewManager, pageJs, store, stack, handlers, items, byId, library, connectionManager,
        // The wall's page when it is the one shown; a client that has native pages wraps it.
        page: () => { const made = top()?.controller; return (made && 'page' in made ? made.page : made) || null; },
        openLibrary: at => router.showItem(library(at)),
        // From the home into a library, with no other page left behind in the document.
        async fresh(at) { await router.show('/home'); await router.showItem(library(at)); window.fixture.dropHidden(); },
        // Emby keeps a few pages alive; the older ones are made again when they are returned to.
        dropHidden() { for (const entry of stack.slice(0, -1)) discard(entry); },
        // The user watched these episodes: the server's state, and when it changed.
        watch(...ids) {
            for (const id of ids) {
                const item = byId(id);
                item.UserData = {...item.UserData, Played: true, LastPlayedDate: new Date(state.now).toISOString()};
                userStamp.set(item, state.now);
            }
        },
        // What watch() changed is as it was: [[id, the user data it had], ...].
        unwatch(saved) { for (const [id, userData] of saved) { const item = byId(id); item.UserData = userData; userStamp.set(item, state.now); } },
        // The keys of what the device keeps.
        keptKeys: () => new Promise((done, fail) => {
            const open = indexedDB.open('tigerest-anime-index');
            open.onerror = () => fail(open.error);
            open.onsuccess = () => {
                const database = open.result;
                if (!database.objectStoreNames.contains('records')) { database.close(); return done([]); }
                const all = database.transaction('records').objectStore('records').getAllKeys();
                all.onsuccess = () => { database.close(); done(all.result.map(String)); };
            };
        }),
        // The poster flight and the home's transitions, around the same router.
        motion() { return window.TigerestHomeMotion.attach({router, pageJs, manager: connectionManager, viewManager, settle}); },
        // Until the library on screen has read everything and heard from the backend.
        async idle(limit = 8000) {
            const until = performance.now() + limit;
            for (;;) {
                const shelf = window.fixture.page()?.shelf;
                if (shelf && shelf.index?.complete && !shelf.busy && !shelf.learning && !shelf.refreshing) return true;
                if (performance.now() > until) return false;
                await new Promise(done => setTimeout(done, 20));
            }
        },
    };
})();
