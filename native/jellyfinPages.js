(function () {
    'use strict';
    // The native pages on a Jellyfin server. nativePages.js and what feeds the pages behind it
    // (homeModel.js, wallModel.js, workModel.js, animeIndex.js) are written against Emby's web client; here
    // is what stands between them and Jellyfin's:
    //   apiOf(client)     Jellyfin's ApiClient, called and answering like Emby's
    //   Views             where the page is, told as Emby tells it. Jellyfin 12 has pages that say nothing when one is
    //                     used again for another address, and nothing says which item a page holds: the address is followed
    //   menus             the commands of an item. Jellyfin keeps its menu to itself: what is done in a window of its own
    //                     (metadata, pictures, collections, deleting) goes through that menu, which nobody sees then
    //   start(bindings)   called by jellyfinPlugin.js. Nothing of all this runs while the native pages are switched off
    // Jellyfin's own pages stay below the native ones, at the address of what is shown: with the native pages off, or on a
    // page that has no native one, they are what is seen.

    const pages = () => window.TigerestNativePages, server = () => window.TigerestServer, wallModel = () => window.TigerestWallModel;
    const NATIVE = new Set(['Series', 'Season', 'Episode', 'Movie']);
    const WEB_WAIT = 600, TYPE_WAIT = 1500, WALLS = 3, VIEWS = 60, SHEET_WAIT = 6000, GONE_WAIT = 60000;
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const warn = (what, error) => console.warn('Tigerest Theater: ' + what, (error?.name || 'Error') + (Number(error?.status) ? ' ' + Number(error.status) : ''));

    // Another object's own ways for some names, everything else as it is. What is written goes to the object itself:
    // Jellyfin's events keep their listeners on it.
    function face(object, own) {
        const bound = new Map();
        return new Proxy(object, {
            get(target, name) {
                if (Object.hasOwn(own, name)) return own[name];
                const value = target[name];
                if (typeof value !== 'function') return value;
                if (bound.get(name)?.from !== value) bound.set(name, {from: value, call: value.bind(target)});
                return bound.get(name).call;
            },
            set(target, name, value) {
                if (Object.hasOwn(own, name)) own[name] = value; else target[name] = value;
                return true;
            }
        });
    }

    // ---- the server ----------------------------------------------------------------------
    // Fields and item types are closed lists on Jellyfin (serverKind.js).
    function asked(query = {}) {
        const out = {};
        for (const [name, value] of Object.entries(query)) {
            if (/^excludefields$/i.test(name)) continue;
            const kept = /^fields$/i.test(name) ? server().fields(value) : /^(?:in|ex)cludeitemtypes$/i.test(name) ? server().itemTypes(value) : value;
            if (kept !== '' && kept != null) out[/^fields$/i.test(name) ? 'Fields' : name] = kept;
        }
        return out;
    }
    const RANGES = {HDR10: 'HDR10', HDR10Plus: 'HDR10+', HLG: 'HLG'};
    const rangeOf = stream => /^DOVI/.test(stream.VideoRangeType) ? 'Dolby Vision' : RANGES[stream.VideoRangeType] || stream.VideoRange;
    // As Emby's come: tags with something to open them by, streams that name their range.
    const sourceOf = source => !source?.MediaStreams ? source : {...source, MediaStreams: source.MediaStreams.map(stream => stream.Type === 'Video' ? {...stream, VideoRange: rangeOf(stream)} : stream)};
    function itemOf(item) {
        if (!item) return item;
        const out = {...item};
        if (!item.TagItems && item.Tags?.length) out.TagItems = item.Tags.map(name => ({Id: name, Name: name}));
        if (item.MediaSources) out.MediaSources = item.MediaSources.map(sourceOf);
        return out;
    }
    const faces = new WeakMap();
    let bus = null;
    // What was changed here is told as the server would, for those that listen: its own word may come late, or never
    // where a proxy keeps the socket shut.
    async function changed(raw, user, ids, change) {
        const id = String(Array.isArray(ids) ? ids[0] : ids), answer = await change(id);
        if (answer && typeof answer === 'object') bus?.trigger(raw, 'message', [{MessageType: 'UserDataChanged', Data: {UserId: user, UserDataList: [{...answer, ItemId: id}]}}]);
        return answer;
    }
    // Jellyfin 12 keeps answering for one item what was so before its series or season was marked; in a list it is right.
    async function itemBy(raw, user, id) {
        const [item, list] = await Promise.all([raw.getItem(user, id),
            server().atLeast(12) ? raw.getItems(user, {Ids: id, Limit: 1, EnableTotalRecordCount: false, EnableImages: false}).catch(() => null) : null]);
        const data = list?.Items?.[0]?.UserData;
        return itemOf(data && item ? {...item, UserData: {...item.UserData, ...data}} : item);
    }
    function apiOf(raw) {
        if (!raw || typeof raw !== 'object') return raw || null;
        if (faces.has(raw)) return faces.get(raw);
        const list = answer => answer?.Items ? answer : {Items: Array.isArray(answer) ? answer : [], TotalRecordCount: answer?.length || 0};
        const own = {
            getItem: (user, id) => itemBy(raw, user, String(id)),
            // Which lists an item is in is a question Jellyfin has no answer to.
            getItems: async (user, query = {}) => query.ListItemIds ? {Items: [], TotalRecordCount: 0} : raw.getItems(user, asked(query)),
            getSeasons: async (id, query) => raw.getSeasons(id, asked(query)),
            getEpisodes: async (id, query) => raw.getEpisodes(id, asked(query)),
            getSimilarItems: async (id, query) => raw.getSimilarItems(id, asked(query)),
            getSpecialFeatures: async (user, id) => list(await raw.getSpecialFeatures(user, id)).Items,
            getAdditionalVideoParts: async (user, id) => raw.getAdditionalVideoParts(user, id),
            getLiveTvPrograms: async query => raw.getLiveTvPrograms(asked(query)),
            getResumableItemsFromSeries: async ({SeriesId, UserId, Limit}) => raw.getNextUpEpisodes({SeriesId, UserId, Limit, EnableResumable: true, EnableTotalRecordCount: false,
                ImageTypeLimit: 1, Fields: server().fields('PrimaryImageAspectRatio,Overview')}),
            getImageUrl: (id, {adjustForPixelRatio, ...options} = {}) => raw.getImageUrl(id, options),
            // A version of its own is an item of its own here.
            getItemDownloadUrl: (id, source) => raw.getUrl('Items/' + encodeURIComponent(source || id) + '/Download', {[server().tokenParameter()]: raw.accessToken()}),
            ungroupVersions: id => raw.ajax({type: 'DELETE', url: raw.getUrl('Videos/' + encodeURIComponent(id) + '/AlternateSources')}),
            markPlayed: (user, ids) => changed(raw, user, ids, id => raw.markPlayed(user, id)),
            markUnplayed: (user, ids) => changed(raw, user, ids, id => raw.markUnplayed(user, id)),
            updateFavoriteStatus: (user, ids, yes) => changed(raw, user, ids, id => raw.updateFavoriteStatus(user, id, yes))
        };
        const made = face(raw, own);
        faces.set(raw, made);
        faces.set(made, made);
        return made;
    }

    // ---- addresses -----------------------------------------------------------------------
    // Up to 10.10 most of them end in .html.
    const html = path => server().atLeast(10, 11) ? path : path + '.html';
    function read(address = location.hash.replace(/^#!?/, '')) {
        address = address.replace(/^\/*/, '/');
        const at = address.indexOf('?'), path = (at < 0 ? address : address.slice(0, at)).toLowerCase().replace(/\.html$/, '');
        return {address, path: path === '/' ? '/home' : path, params: Object.fromEntries(new URLSearchParams(at < 0 ? '' : address.slice(at + 1)))};
    }
    const push = address => { location.hash = '#' + address; };
    const OUTSIDE = /^\/(?:login|selectserver|addserver|forgotpassword(?:pin)?|wizard\w*)$/;
    // What the page at an address is, in Emby's names. The libraries of shows and films are the poster wall's, but for a
    // tab of Jellyfin's own page (its home leads to one) and for that page itself, when the wall gives its place away.
    function placeOf({path, params}) {
        const wall = window.TigerestAnimeWall;
        if (OUTSIDE.test(path)) return {kind: 'login', path, params, startup: true};
        if (path === '/home') return params.tab === '1' ? {kind: 'favorites', path, params: {tab: 'favorites'}} : {kind: 'home', path, params: {}};
        if (path === '/details' && params.id) return {kind: 'item', path: '/item', params};
        if (path === '/video') return {kind: 'player', path: '/videoosd', params};
        if ((path === '/tv' || path === '/movies') && params.topParentId && params.tab === undefined && params.tigerest !== 'own' && wall?.enabled())
            return {kind: 'wall', path: wall.PATH, params: {parentId: params.topParentId, type: path === '/tv' ? 'tvshows' : 'movies', ...(params.tigerest === 'schedule' ? {page: 'schedule'} : {})}};
        return {kind: 'web', path, params};
    }
    const libraryAddress = item => html(item.CollectionType === 'movies' ? '/movies' : '/tv') + '?topParentId=' + encodeURIComponent(item.Id) + '&collectionType=' + item.CollectionType;

    // ---- where the page is ----------------------------------------------------------------
    // Each entry of the window's history is one view, as Emby has one for each page it holds. `node` stands for Emby's
    // element of it, and is what the wall lives in.
    class Views {
        constructor({router, home, client}) {
            Object.assign(this, {router, home, client, hooks: null, now: null, active: null, index: 0, turn: 0, views: new Map()});
        }
        currentViewInfo() { return this.now?.info || null; }

        connect(hooks) {
            this.hooks = hooks;
            const nav = window.navigation;
            if (nav?.currentEntry) {
                this.index = nav.currentEntry.index;
                this.now = this.view(read(), nav.currentEntry.key, false);
                // Told in the middle of the change: the router has not taken it in yet.
                nav.addEventListener('currententrychange', event => {
                    const {index, key} = nav.currentEntry, back = event.navigationType === 'traverse' && index < this.index;
                    this.index = index;
                    queueMicrotask(() => this.follow(event.navigationType, key, back));
                });
            } else {
                // A system WebView may have no Navigation API. Follow the
                // router's hash without overwriting the server's history.state.
                const route = read(), trail = [route.address];
                this.now = this.view(route, route.address, false);
                const changed = () => queueMicrotask(() => {
                    const {address} = read();
                    if (address === this.now.address) return;
                    const back = trail.length > 1 && trail[trail.length - 2] === address;
                    if (back) trail.pop();
                    else { trail.push(address); if (trail.length > VIEWS) trail.shift(); }
                    this.follow(back ? 'traverse' : 'push', address, back);
                });
                window.addEventListener('popstate', changed);
                window.addEventListener('hashchange', changed);
                document.addEventListener('viewshow', changed, true);
            }
            // nativePages.js tells of the first one, and reads its item.
            const first = this.now;
            setTimeout(() => { if (this.now === first && first.info.kind !== 'item') this.arrive(first, 'push'); }, 0);
        }
        view(route, key, back) {
            const had = this.views.get(key), restored = had?.address === route.address, view = restored ? had : {address: route.address, node: document.createElement('div'), wall: null, reading: null, held: false};
            view.info = {...placeOf(route), view: view.node, isBack: back, isRestored: back && restored};
            this.views.delete(key);
            this.views.set(key, view);
            for (const [old, one] of this.views) { if (this.views.size <= VIEWS) break; if (one !== this.now) { one.wall?.destroy(); this.views.delete(old); } }
            return view;
        }
        follow(type, key, back) {
            const route = read();
            // A window of Jellyfin's is an entry of its own at the same address.
            if (route.address === this.now.address) { this.views.set(key, this.now); return; }
            const next = this.view(route, key, back);
            this.now = next;
            this.go(next, type, ++this.turn).catch(error => warn('a page was not followed', error));
        }
        async go(next, type, turn) {
            const live = () => turn === this.turn, {info} = next, {kind} = info;
            // What a page holds decides whether it has a native one. Until it is known the page before stays.
            if (kind === 'item' && !pages().items.get(info.params.id)?.Type) await Promise.race([this.read(next), sleep(TYPE_WAIT)]);
            else if (kind === 'web' || kind === 'favorites') await this.drawn();
            if (!live()) return;
            this.hooks.before(info);
            this.leave(kind);
            await sleep(0);
            if (!live()) return;
            this.hooks.shown(info);
            this.arrive(next, type);
            // Jellyfin's router lets nobody go on before its own page has shown itself, and some never say so.
            if (kind !== 'player' && kind !== 'login') this.router.onViewShow?.();
        }
        // A page of Jellyfin's comes to be seen when it says that it is there, or a moment later.
        drawn() {
            return new Promise(resolve => {
                const done = () => { clearTimeout(timer); document.removeEventListener('viewshow', done); resolve(); };
                const timer = setTimeout(done, WEB_WAIT);
                document.addEventListener('viewshow', done);
            });
        }
        read(view) {
            return view.reading ||= Promise.resolve(this.client()).then(api => api.getItem(api.getCurrentUserId(), view.info.params.id)).then(item => {
                pages().items.add(item);
                return view.item = item;
            }).catch(error => { view.reading = null; warn('an item was not read', error); return null; });
        }
        leave(kind) {
            const last = this.active;
            this.active = null;
            last?.wall?.pause();
            if (kind !== 'home') this.home.show(false);
        }
        arrive(view, type) {
            const {info} = view, {kind, params} = info;
            this.active = view;
            if (kind === 'home') this.home.show(true);
            else if (kind === 'item') {
                if (view.held) return;                    // nativePages.js has it, and reads it again
                this.read(view).then(item => { if (item && this.now === view) { view.held = true; this.hooks.holds(view.node, item); } });
            } else if (kind === 'wall') {
                const known = !!view.wall, name = pages().items.get(params.parentId)?.Name;
                if (name) wallModel().names.set(String(params.parentId), name);
                // A fresh visit starts from the library's own view, not from where an earlier one was left.
                if (type === 'push') { const api = this.client(); wallModel().kept.delete([api.serverId(), api.getCurrentUserId(), params.parentId].join('|')); }
                view.wall ||= window.TigerestAnimeWall.create(view.node);
                view.wall.resume(params, {refresh: known ? false : undefined, back: !!info.isBack});
                const walls = [...this.views.values()].filter(one => one.wall && one !== view);
                for (const old of walls.slice(0, Math.max(0, walls.length - WALLS + 1))) { old.wall.destroy(); old.wall = null; }
            }
        }
    }

    // ---- menus ----------------------------------------------------------------------------
    // The names are the client's own: Jellyfin's are in a sheet that would have to be opened to read them. What may be
    // done goes by Jellyfin's own rules (itemContextMenu.js, itemHelper.js); a command its sheet does not have after all
    // leaves the sheet there to choose from.
    const COLLECTS_NOT = new Set(['Genre', 'MusicGenre', 'Studio', 'UserView', 'CollectionFolder', 'Audio', 'Program', 'Timer', 'SeriesTimer']);
    const IDENTIFIES = new Set(['Movie', 'Trailer', 'Series', 'BoxSet', 'Person', 'Book', 'MusicAlbum', 'MusicArtist', 'MusicVideo']);
    const DELETES = {Series: '删除剧集', Season: '删除这一季', Episode: '删除这一集', Movie: '删除影片'};
    const positionOf = item => Number(item?.UserData?.PlaybackPositionTicks) || 0;
    // queues: something is playing that this can be put behind. With nothing playing Jellyfin would begin with it at once.
    function commandsOf(item, user, context, queues = false) {
        const out = [], policy = user?.Policy || {}, admin = !!policy.IsAdministrator, data = item.UserData || {}, folder = !!item.IsFolder, virtual = item.LocationType === 'Virtual';
        const add = (id, name, when = true) => { if (when) out.push({id, name, icon: '', divider: false}); };
        const divide = () => { if (out.length) out[out.length - 1].divider = true; };
        const detail = context === 'detail', video = item.MediaType === 'Video', begun = !folder && positionOf(item) > 0;
        if (!virtual) {
            add(begun ? 'resume' : 'play', begun ? '继续播放' : '播放', !detail);
            add('playfrombeginning', '从头播放', begun || detail && folder);
            add('shuffle', '随机播放', folder);
            add('queuenext', '接下来播放', queues);
            add('queue', '添加到播放队列', queues);
        }
        divide();
        add(data.Played ? 'markunplayed' : 'markplayed', data.Played ? '标记为未看' : '标记为已看', !!item.UserData);
        add(data.IsFavorite ? 'unfavorite' : 'favorite', data.IsFavorite ? '取消收藏' : '收藏', !!item.UserData);
        add('removefromresume', '清除播放进度', begun);
        divide();
        add('addtocollection', '添加到合集', (admin || !!policy.EnableCollectionManagement) && !item.CollectionType && !COLLECTS_NOT.has(item.Type) && item.MediaType !== 'Photo');
        add('addtoplaylist', '添加到播放列表', !!item.MediaType || folder);
        add('download', '下载', !!item.CanDownload && !folder);
        add('downloadall', '全部下载', !!policy.EnableContentDownloading && (item.Type === 'Season' || item.Type === 'Series'));
        add('delete', DELETES[item.Type] || '删除', !!item.CanDelete);
        divide();
        add('edit', '编辑元数据', admin);
        add('editimages', '编辑图像', admin);
        add('editsubtitles', '编辑字幕', video && !virtual && (admin || !!policy.EnableSubtitleManagement));
        add('identify', '识别', admin && IDENTIFIES.has(item.Type));
        add('moremediainfo', '媒体信息', !!item.MediaSources?.length);
        add('refresh', '刷新元数据', admin);
        if (out.length) out[out.length - 1].divider = false;
        return out;
    }

    const SHEET = 'tg-jellyfin-sheet';
    // Jellyfin's own sheet for an item, opened where the native page has it, and the command chosen in it. It is seen only
    // when it does not have the command. Ends when its window, if it has one, is up.
    async function fromSheet(item, command, rect) {
        const style = document.getElementById(SHEET) || document.head.appendChild(Object.assign(document.createElement('style'), {id: SHEET,
            textContent: `html.${SHEET} .dialogContainer:has(> .actionSheet), html.${SHEET} .dialogBackdrop { opacity: 0 !important; } .${SHEET} { position: fixed; opacity: 0; pointer-events: none; }`}));
        const root = document.documentElement, box = document.createElement('div', 'emby-itemscontainer'), card = document.createElement('div'), button = document.createElement('button');
        const [x, y, w, h] = ['x', 'y', 'w', 'h'].map(name => Number(rect?.[name]) || 0);
        box.setAttribute('is', 'emby-itemscontainer');
        box.className = 'itemsContainer ' + SHEET;
        box.style.cssText = rect ? `left:${x}px;top:${y}px;width:${Math.max(1, w)}px;height:${Math.max(1, h)}px` : 'left:50%;top:40%;width:1px;height:1px';
        card.className = 'card';
        for (const [name, value] of Object.entries({id: item.Id, serverid: item.ServerId, type: item.Type, mediatype: item.MediaType, isfolder: !!item.IsFolder, seriesid: item.SeriesId}))
            if (value != null && value !== '') card.setAttribute('data-' + name, String(value));
        button.className = 'itemAction';
        button.setAttribute('data-action', 'menu');
        button.style.cssText = 'width:100%;height:100%';
        card.append(button); box.append(card); document.body.append(box);
        const before = new Set(document.querySelectorAll('.actionSheet')), sheet = () => [...document.querySelectorAll('.actionSheet')].find(node => !before.has(node) && node.querySelector('.actionSheetMenuItem'));
        root.classList.add(SHEET);
        try {
            // Jellyfin's list listens to its cards from the moment it has noticed that it is on the page.
            await sleep(20);
            button.click();
            for (const until = Date.now() + SHEET_WAIT; !sheet() && Date.now() < until;) await sleep(30);
            const open = sheet();
            if (!open) return false;
            const entry = [...open.querySelectorAll('.actionSheetMenuItem')].find(node => node.getAttribute('data-id') === command);
            if (!entry) return true;
            entry.click();
            // It goes with a movement of its own; what comes after it is seen.
            for (const until = Date.now() + 1000; open.isConnected && Date.now() < until;) await sleep(30);
            return true;
        } finally {
            root.classList.remove(SHEET);
            // The sheet that was left to choose from asks this for its place.
            setTimeout(() => box.remove(), 60000);
        }
    }
    const windowsOpen = () => [...document.querySelectorAll('.dialogContainer .dialog')].some(node => !node.classList.contains('hide'));

    function menusOf({router, client, playback}) {
        let entries = [], links = null;
        // The links the server's owner put into the menu (web/config.json).
        const custom = () => links ||= fetch('config.json', {credentials: 'omit'}).then(answer => answer.ok ? answer.json() : null).then(config => (config?.menuLinks || []).filter(link => link?.name && link.url), () => []);
        const label = node => (node.getAttribute('aria-label') || node.title || '').trim();
        const own = {
            play: item => pages().methods.play({id: item.Id, position: 'resume'}),
            resume: item => pages().methods.play({id: item.Id, position: 'resume'}),
            playfrombeginning: item => pages().methods.play({id: item.Id, position: 'start'}),
            shuffle: item => pages().methods.play({id: item.Id, shuffle: true}),
            queue: item => pages().methods.queue({id: item.Id}),
            queuenext: item => pages().methods.queue({id: item.Id, next: true}),
            markplayed: item => pages().methods.setPlayed({id: item.Id, played: true}),
            markunplayed: item => pages().methods.setPlayed({id: item.Id, played: false}),
            favorite: item => pages().methods.setFavorite({id: item.Id, favorite: true}),
            unfavorite: item => pages().methods.setFavorite({id: item.Id, favorite: false}),
            download: item => pages().methods.download({id: item.Id}),
            removefromresume: item => clearPosition(client(), item)
        };
        const CHANGES = new Set(['markplayed', 'markunplayed', 'favorite', 'unfavorite', 'removefromresume']);
        return {
            async bar() {
                const user = await client().getCurrentUser().catch(() => null), admin = !!user?.Policy?.IsAdministrator, out = [];
                // Casting and Jellyfin's own watching together: their menus belong to their buttons. The home hides the older
                // header, so there it counts what is hidden itself; beside the newer one an older one lies about unused.
                const modern = !!document.querySelector('#reactRoot .MuiAppBar-positionFixed:not(.skinHeader)');
                const seen = modern ? node => node.getClientRects().length > 0 : node => getComputedStyle(node).display !== 'none';
                for (const node of document.querySelectorAll(modern ? '#reactRoot .MuiAppBar-root button[aria-controls]' : '.skinHeader .headerCastButton, .skinHeader .headerSyncButton')) {
                    if (node.disabled || !seen(node) || !label(node) || /user-menu|library|drawer/i.test(node.getAttribute('aria-controls') || '')) continue;
                    out.push({name: label(node), run: () => node.click()});
                }
                for (const link of await custom()) out.push({name: String(link.name), run: () => { const node = Object.assign(document.createElement('a'), {href: link.url, target: '_blank', rel: 'noopener'}); document.body.append(node); node.click(); node.remove(); }});
                if (admin) out.push({name: '控制台', run: () => router.show('/dashboard')}, {name: '元数据管理', run: () => router.show('/metadata')});
                entries = out;
                return out.map((entry, index) => ({id: String(index), name: entry.name, icon: '', divider: false}));
            },
            async of(item, context) { return commandsOf(item, await client().getCurrentUser().catch(() => null), context, quietly(() => playback.canQueue(item)) === true); },
            async run(item, command, {context, rect}) {
                if (!item) {
                    const entry = entries[Number(command)];
                    if (!entry) throw pages().fault('gone', 'no such entry');
                    entry.run();
                    return {command, updated: false};
                }
                if (Object.hasOwn(own, command)) { await own[command](item); return {command, updated: CHANGES.has(command)}; }
                if (!await fromSheet(item, command, rect)) throw pages().fault('unavailable', 'no item menu');
                // The command ends with its window, as Emby's do: whoever asked looks then for what has changed.
                for (let quiet = 0; quiet < 4; await sleep(400)) quiet = windowsOpen() ? 0 : quiet + 1;
                if (command !== 'delete') return {command, updated: false};
                // Whether the question was answered with yes is not told, and the files of a long show take a while.
                let gone = false;
                for (let look = 0; look < 4 && !(gone = await isGone(item)); look++) await sleep(500);
                if (context === 'detail') void leaveOnceGone(item);
                else if (gone) tellGone(item);
                return {command, updated: false, slow: !gone};
            }
        };
        async function isGone(item) {
            try { const api = client(); await api.getItem(api.getCurrentUserId(), item.Id); return false; } catch (error) { return Number(error?.status) === 404; }
        }
        // The page of what is gone leads back, as Jellyfin's own does. Whoever has left it before is led nowhere; the wall hears of it all the same.
        async function leaveOnceGone(item) {
            const api = client(), here = () => pages().view()?.itemId === String(item.Id);
            for (const until = Date.now() + GONE_WAIT; Date.now() < until && client() === api; await sleep(here() ? 1000 : 5000)) {
                if (here() && windowsOpen() || !await isGone(item)) continue;
                if (here()) await pages().methods.back({});
                return tellGone(item);
            }
        }
        // Jellyfin gathers what it says of its libraries for half a minute.
        function tellGone(item) {
            bus?.trigger(client(), 'message', [{MessageType: 'LibraryChanged', Data: {ItemsAdded: [], ItemsUpdated: [], ItemsRemoved: [String(item.Id)], FoldersAddedTo: [], FoldersRemovedFrom: [], CollectionFolders: []}}]);
        }
    }
    // Jellyfin shows under 继续观看 whatever has a position; there is no hiding it without that.
    async function clearPosition(api, item) {
        const id = encodeURIComponent(item.Id), user = encodeURIComponent(api.getCurrentUserId()), body = {type: 'POST', data: JSON.stringify({PlaybackPositionTicks: 0}), contentType: 'application/json'};
        await (server().atLeast(10, 9) ? api.ajax({...body, url: api.getUrl('UserItems/' + id + '/UserData', {userId: api.getCurrentUserId()})})
            : api.ajax({...body, url: api.getUrl('Users/' + user + '/Items/' + id + '/UserData')}));
    }

    // ---- start -----------------------------------------------------------------------------
    // home: JellyfinHome of jellyfinPlugin.js. Returns what else of the plugin needs of this.
    function start({connections, events, appRouter, playbackManager, confirm, home}) {
        bus = events;
        const manager = face(connections, {currentApiClient: () => apiOf(connections.currentApiClient?.())}), client = () => manager.currentApiClient();
        const quiet = work => Promise.resolve().then(work).catch(() => null);
        const show = address => { push(address); return Promise.resolve(); };
        const router = face(appRouter, {
            // Of an earlier page of the same kind Jellyfin's router would wait for a word that never comes.
            replaceState: address => window.TigerestJellyfinMotion.replaceHash(String(address).replace(/^#!?/, '')),
            showUserMenu: () => appRouter.show(html('/mypreferencesmenu')),
            // Emby's addresses of its home and of the favorites in it.
            show: (address, ...rest) => address === '/home?tab=favorites' ? home.openFavorites() : address === '/home' ? appRouter.goHome() : appRouter.show(address, ...rest),
            showFavorites: () => home.openFavorites(),
            getRouteUrl(item, options) {
                if (item?.Type !== 'Tag') return appRouter.getRouteUrl(item, options);
                const route = String(quietly(() => appRouter.getRouteUrl('tag', {tag: item.Name, serverId: item.ServerId})) || '');
                // Older versions have no page for a tag.
                return /[?&]tag=/.test(route) ? route : '#' + html('/search') + '?query=' + encodeURIComponent(item.Name);
            }
        });
        noThemeVideos(playbackManager);
        const sources = playbackManager.getPlaybackMediaSources?.bind(playbackManager);
        const playback = face(playbackManager, {
            getPlaybackMediaSources: sources && (async (item, options) => (await sources(item, options || {}) || []).map(sourceOf)),
            // Jellyfin starts at the beginning unless told otherwise, and has a way of its own to shuffle.
            async play(options) {
                const api = client(), [id, ...others] = options.ids || [];
                if (options.shuffle && id) return playbackManager.shuffle(await api.getItem(api.getCurrentUserId(), id));
                if (id && !others.length && options.startPositionTicks === 0) {
                    const first = await quiet(() => firstOf(api, id));
                    if (first) options = {...options, ids: [first]};
                }
                if (id && !others.length && options.startPositionTicks === undefined) {
                    const item = await quiet(() => api.getItem(api.getCurrentUserId(), id)) || pages().items.get(id), ticks = positionOf(item);
                    if (ticks > 0) options = {...options, startPositionTicks: ticks};
                }
                return playbackManager.play(options);
            }
        });
        // From the beginning of a show or a season: Jellyfin begins with the first episode that was not watched, whatever it is told.
        async function firstOf(api, id) {
            const user = api.getCurrentUserId(), item = pages().items.get(id) || await api.getItem(user, id);
            if (item.Type !== 'Series' && item.Type !== 'Season') return '';
            const {Items: list = []} = await api.getEpisodes(item.SeriesId || item.Id, {UserId: user, IsMissing: false, IsVirtualUnaired: false, EnableImages: false, EnableUserData: false,
                ...(item.Type === 'Season' ? {SeasonId: item.Id} : {})});
            const there = list.filter(one => one.LocationType !== 'Virtual');
            return (item.Type === 'Series' && there.find(one => one.ParentIndexNumber > 0) || there[0])?.Id || '';
        }
        const views = new Views({router: appRouter, home, client});
        home.useNative({api: client, playback});
        if (window._animeIndexPlugin) new window._animeIndexPlugin({connectionManager: manager, events});
        window.TigerestAnimeWall?.attach({router, manager, playback, routes: {
            library: libraryAddress, schedule: item => show(libraryAddress(item) + '&tigerest=schedule'), own: item => libraryAddress(item) + '&tigerest=own'}});
        window.TigerestDetailPage?.attach?.({router, manager, playback, events});
        window.TigerestWorkModel?.confirmWith?.(confirm);
        new window._nativePagesPlugin({connectionManager: manager, events, appRouter: router, playbackManager: playback, viewManager: views, views,
            menus: menusOf({router: appRouter, client, playback}),
            // Jellyfin hides nothing of an episode that was not watched.
            userSettings: {hideEpisodeSpoilerInfo: () => false}});
        return {views, manager, client};
    }
    // Jellyfin plays the theme video of a work behind its page, where nobody sees it with a native page on top, and that
    // page would take it for a film that was started. A song is as good there as anywhere.
    function noThemeVideos(playbackManager) {
        const play = playbackManager.play;
        playbackManager.play = function (options) {
            const place = placeOf(read()), type = place.kind === 'item' && pages().items.get(place.params.id)?.Type;
            // It waits for the start before it counts it as its own.
            if (place.kind === 'item' && (!type || NATIVE.has(type)) && options?.items?.length && options.items.every(item => item?.ExtraType === 'ThemeVideo')) return new Promise(() => {});
            return play.apply(this, arguments);
        };
    }
    function quietly(fn) { try { return fn(); } catch (_) { return null; } }

    window.TigerestJellyfinPages = {start, apiOf, itemOf, read, placeOf, commandsOf, Views, html};
}());
