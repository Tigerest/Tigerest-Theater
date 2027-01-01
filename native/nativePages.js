(function () {
    'use strict';
    // The web page's half of the bridge to the native pages on desktop and mobile.
    // The C++ half is src/ui/NativePages.h, exported as window.api.nativePages; without
    // it nothing in here runs and every script behaves as it always did.
    // It is written against Emby's web client. On a Jellyfin server jellyfinPages.js hands it services that
    // answer like Emby's, and two more: `views` says where the page is (Jellyfin has other view events, and none
    // where one of its own pages is used again), `menus` has the commands of an item and of the bar.
    //
    // window.TigerestNativePages
    //   enabled()        the native side has accepted this page. It decides once per page: switching the
    //                    native pages on or off loads the page anew (webview.qml)
    //   refused()        why not, in a word of NativePages::attach; 'stage': this client cannot draw them at all
    //   ready            Promise<boolean> of the same, answered within 1.5 s. When it is accepted later
    //                    than that, 'attach' and the event 'tigerest-native-pages' on the document say so
    //   covering()       a native page lies over this one: draw and animate nothing
    //   active()         ... and has the keys of a remote or gamepad: neither a window of this page nor
    //                    a video is over it
    //   page()           the name of that page, '' without one
    //   send(topic, data)            publishes; false when nobody listens
    //   methods[name] = async (args, signal) => answer      page models add theirs here
    //   ui[name] = args => boolean | Promise<boolean>       what `ui {open: name}` opens
    //   fault(code, message)         an error whose code reaches the native side
    //   on(name, fn) -> off          'attach', 'cover' {on, page}, 'anchors', and every topic below as sent
    //   session(), view()            what was sent last
    //   folders()                    Promise of the libraries this user may open
    //   items.add(item | [items]), items.get(id)    items seen; `open` hands Emby the object
    //   imageUrl(id, type, tag, width), imageTemplate(type)    width in device pixels, no token
    //   anchor(name)                 where the native page has a thing, CSS px of this page, or null
    //   refreshBar(), refreshView(), refreshPrefs()    something they are made of has changed
    //
    // Topics
    //   session  {key, serverId, serverName, userId, userName, avatar, kind, version, signedIn, images: {template, checked}}
    //            key: address|serverId|userId, '' signed out. template: Primary pictures, with {id} {tag} {width}.
    //            userName and avatar ('' without a picture) follow in a second message.
    //   view     {seq, name, phase: 'before' | 'shown', path, params, isBack, isRestored, viewId,
    //             itemId?, itemType?, libraryId?, from?: {rect, picture, title} | null}
    //            name: home favorites wall schedule item player settings login other. Both phases of one
    //            visit share seq; from comes with 'before' when a card of a web page was pressed for it.
    //            A work nobody has told of has no itemType at first: 'shown' is said again when Emby has read it.
    //   item     {viewId, seq, item}    Emby's item without its files. Sent again on the way back to a page.
    //   overlay  {open, input, why}     a window of this page is up; input: it wants mouse and keyboard
    //            why: settings menu tour offline comments watch messages update notice player dialog toast
    //   playback {phase: 'requested' | 'started' | 'stopped' | 'cancelled', itemId, seriesId, mediaType, next, remote}
    //            Theme songs are left out. mediaType 'Audio' has no picture to wait for.
    //   userData {items: [{itemId, played, favorite, positionTicks, percent, unplayed, playCount, lastPlayed}]}
    //   library  {added, updated, removed, folders}    ids, gathered over a second
    //   tour     {at}      the first-run tour comes to a stop (a name of `anchors`): scroll there. Its place is told as ever
    //   bar      {messages: {shown, unread}, update: {shown, actionable, label}, watch: {shown, label}, canSearch,
    //             scheduleLibraryId, folders: [{id, name, collectionType}], nowPlaying: null | {itemId, title,
    //             artist, tag, paused}}
    //   prefs    {motion: 'full' | 'calm' | 'off', accent: {accent, hi, deep, ink}, animeWall, animeMetadata,
    //             displayOrder, summaryEntry, themeSongs, layout, hideEpisodeSpoilerInfo, genreLimitOnDetails,
    //             showEndsAtOnDetails, enableLogoAsTitle}    layout: 'tv' | 'desktop', the one Emby shows
    //
    // Methods. rect: {x, y, w, h}, CSS px of this page.
    //   play     {id | ids, startIndex?, position?: 'resume' | 'start' | ticks, mediaSourceId?, audio?, subtitle?, shuffle?}
    //            -> {accepted}. 'resume' (also 0) lets Emby continue with its rewind; subtitle -1 is off.
    //            The page models give a function as a third argument: called when Emby could not start it, for what to do
    //            instead; not when it was given up on purpose or something else was asked for since.
    //   queue    {id, next?} -> {done}                trailer {id} -> {accepted}
    //   sources  {id} -> [{id, name, container, size, bitrate, runTimeTicks, streams: [{type, index, title, language,
    //            codec, external}], audio, subtitle, chapters: [{name, positionTicks}]}]
    //   open     {to: item library schedule home favorites search genre studio tag person path, id?, item?, name?,
    //            path?, origin?: 'home' | 'wall' | 'schedule' | 'detail' | 'bar', libraryId?} -> {seq, moved}
    //            origin decides where Back leads, as on the web pages. From the home with libraryId Back
    //            leads to that library, without it to the home.
    //   back     {left?} -> {handled}                 false: nothing to go back to. left: the id of a work that was left
    //            before this page had got there; from the home that leads home, and it does nothing once the page is on
    //            its way to another place
    //   ui       {open, section?, id?, rect?, command?, ratio?} -> {opened}
    //            settings mpvSettings messages update watch watchItem clientMenu userMenu offline localFiles
    //            switchServer comments report homeBanner homeOrganize nowPlaying, and media with command
    //            playPause next previous stop. ratio: width / height of a folder's card, for homeBanner and homeOrganize
    //   menu     {id, context?: 'card' | 'detail' | 'resume' | 'nextUp'} -> {commands: [{id, name, icon, divider}], item}
    //            {context: 'bar'} -> the entries Emby and its plugins keep in the web page's header and drawer
    //   menuRun  {id, command, context?, rect?} -> {command, updated}, when Emby's own window is done with
    //   setPlayed {id, played}   setFavorite {id, favorite}   hideFromResume {id} -> a row of userData
    //   download {id, mediaSourceId?} -> {queued}
    //   anchors  {name: rect | null, ...} -> {}       where the page has what the first-run tour explains, told while
    //            overlay.why is 'tour' and again when it moves. libraries hero rail window on the home, detail watch
    //            comments client settings messages on a work; hero has the id of the work on the poster as well, and a rect may
    //            have a radius. A place that is not told has its step left out. Another page forgets them all.
    let framed = true;
    try { framed = window.top !== window; } catch { /* a frame of another origin */ }
    if (framed || !/^https?:$/.test(location.protocol)) return;

    const PROTOCOL = 1, READY_MS = 1500, TEXT_LIMIT = 2000000, WALL_LIMIT = 16000000, KNOWN_ITEMS = 3000;
    const PRESS_MS = 2000, SAME_PLACE_MS = 600, BUSY_MS = 2500, LIBRARY_MS = 1000, ITEM_TYPE_MS = 1500;
    const COVER = 'tg-native-cover', WINDOW = 'data-tg-window';
    const CONTEXT_MENU = './modules/itemcontextmenu.js', ITEM_MANAGER = './modules/common/itemmanager/itemmanager.js';

    const methods = Object.create(null), ui = Object.create(null);
    const running = new Map(), listeners = new Map(), sentLast = new Map(), known = new Map(), anchors = new Map();
    let host = null, epoch = 0, on = false, coverPage = '', services = null, begun = false, early = null, video = false, refusal = '';
    const enabled = () => epoch > 0;

    const fault = (code, message = code) => Object.assign(new Error(message), {code});
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const value = module => module?.default || module || null;
    const embyModule = path => Promise.resolve().then(() => window.Emby?.importModule?.(path)).then(value, () => null);
    // Neither an address nor a title belongs into a message; an error of ours says what it means.
    const plainError = error => error?.code && typeof error.code === 'string' ? error.message
        : (error?.name || 'Error') + (Number(error?.status) ? ' ' + Number(error.status) : '');
    const warn = (what, error) => console.warn('Tigerest Theater: ' + what, plainError(error));

    function listen(name, fn) {
        if (!listeners.has(name)) listeners.set(name, new Set());
        listeners.get(name).add(fn);
        return () => listeners.get(name).delete(fn);
    }
    function emit(name, data) {
        for (const fn of [...(listeners.get(name) || [])]) {
            try { fn(data); } catch (error) { console.warn('Tigerest Theater: a listener of ' + name + ' failed', error); }
        }
    }
    function send(topic, data) {
        if (!host || !epoch) return false;
        const text = JSON.stringify(data);
        // The whole wall is one message: 12 000 films are 2.2 million characters. It is read beside the interface.
        if (text.length > (topic === 'wall.works' || topic === 'wall.view' ? WALL_LIMIT : TEXT_LIMIT)) { console.warn('Tigerest Theater: ' + topic + ' is too large for the native pages'); return false; }
        host.publish(epoch, topic, text);
        emit(topic, data);
        return true;
    }
    // Only what differs from what the native side has.
    function sendChanged(topic, data) {
        const text = JSON.stringify(data);
        if (sentLast.get(topic) === text) return;
        if (send(topic, data)) sentLast.set(topic, text);
    }

    // ---- requests ----------------------------------------------------------------------
    // What only the viewer asks for: from then on no window of the client's own accord comes in their way.
    const USED = new Set(['open', 'back', 'ui', 'menu', 'menuRun', 'play', 'wall.browse', 'wall.playFrom', 'setPlayed', 'setFavorite']);
    async function run(from, id, name, json) {
        if (from !== epoch || !id) return;
        const stop = new AbortController(), account = session?.key;
        running.set(id, stop);
        let ok = false, out;
        try {
            const method = methods[name];
            if (typeof method !== 'function') throw fault('unavailable', 'no method ' + name);
            if (USED.has(name)) window.TigerestUpdate?.used?.();     // a touch the page itself does not see
            let args;
            try { args = JSON.parse(json || '{}') || {}; } catch { throw fault('invalid', 'arguments'); }
            out = await method(args, stop.signal);
            if (account !== session?.key) throw fault('signed-out', 'another account');
            ok = true;
        } catch (error) {
            out = {code: typeof error?.code === 'string' ? error.code : 'failed', message: plainError(error)};
        }
        // Cancelled, or asked by a page before this one: nobody waits any more.
        if (!running.delete(id) || from !== epoch) return;
        let text = JSON.stringify(out ?? null);
        if (text.length > TEXT_LIMIT) { ok = false; text = JSON.stringify({code: 'too-large', message: name}); }
        host.answer(from, id, ok, text);
    }
    function cancelled(from, id) {
        if (from !== epoch) return;
        running.get(id)?.abort();
        running.delete(id);
    }

    // ---- the account -------------------------------------------------------------------
    let session = null, followed = null, folderRead = null, folderRows = [], everyFolder = [], person = null;
    const client = () => services?.connectionManager?.currentApiClient?.() || null;
    function signedIn() {
        if (!services) throw fault('unavailable', 'Emby has not started');
        const api = client();
        if (!session?.signedIn || !api) throw fault('signed-out');
        return api;
    }
    function pictureOf(api, id, type, tag, width) {
        return api.getImageUrl(String(id), {type, ...(tag ? {tag} : {}), maxWidth: Math.round(width), quality: 90,
            format: type === 'Logo' ? 'png' : 'jpg', adjustForPixelRatio: false});
    }
    function templateOf(api, type) {
        try {
            const text = pictureOf(api, 'TGITEM', type, 'TGTAG', 87654321).replace('TGITEM', '{id}').replace('TGTAG', '{tag}').replace('87654321', '{width}');
            const filled = text.replace('{id}', '42').replace('{tag}', '0a1b2c').replace('{width}', '300');
            return filled === pictureOf(api, '42', type, '0a1b2c', 300) && ['{id}', '{tag}', '{width}'].every(part => text.includes(part)) ? text : '';
        } catch { return ''; }
    }
    function describe() {
        const api = client(), server = window.TigerestServer;
        const serverId = String(api?.serverId?.() || ''), userId = String(api?.getCurrentUserId?.() || '');
        const signedIn = Boolean(serverId && userId && api.isLoggedIn?.() !== false), template = signedIn ? templateOf(api, 'Primary') : '';
        return {key: signedIn ? [api.serverAddress?.() || '', serverId, userId].join('|') : '', serverId, serverName: String(server?.identity?.name || api?.serverInfo?.()?.Name || ''),
            userId, userName: person?.id === userId ? person.name : '', avatar: person?.id === userId ? person.avatar : '', kind: server?.kind === 'jellyfin' ? 'jellyfin' : 'emby', version: String(server?.version || ''), signedIn, images: {template, checked: Boolean(template)}};
    }
    function follow(api) {
        if (followed === api) return;
        if (followed) services.events.off?.(followed, 'message', onMessage);
        followed = api;
        if (api) services.events.on(api, 'message', onMessage);
    }
    function syncSession() {
        const next = describe(), other = next.key !== session?.key || next.signedIn !== session?.signedIn;
        if (other) {
            known.clear(); pending = null; asks++; nowPlaying = null; playing = null; person = null;
            folderRead?.stop.abort(); folderRead = null; folderRows = []; everyFolder = [];
            for (const stop of running.values()) stop.abort();
        }
        session = next;
        follow(next.signedIn ? client() : null);
        sendChanged('session', next);
        if (!other) return false;
        // The native side has dropped what belonged to the account before.
        for (const topic of ['bar', 'overlay']) sentLast.delete(topic);
        refreshPrefs();
        refreshBar();
        rescan();
        if (next.signedIn) { folders().catch(() => { /* asked again with the next page */ }); meet(); }
        return true;
    }
    // The name and the picture for the button of the account.
    async function meet() {
        const api = client(), id = session.userId, key = session.key;
        try {
            const user = await api.getCurrentUser(), tag = user?.PrimaryImageTag;
            if (!user || session?.key !== key) return;
            person = {id, name: String(user.Name || ''), avatar: tag ? String(api.getUserImageUrl(id, {type: 'Primary', tag, height: 96, format: 'jpg'})) : ''};
            session = describe();
            sendChanged('session', session);
        } catch { /* a plain drawing stands for them */ }
    }
    // Signed in or out without a page change.
    function followSession() {
        const info = syncSession() && services.viewManager.currentViewInfo?.();
        if (info?.view && view?.phase === 'shown') showView(info, 'shown');
    }
    function folders() {
        if (!session?.signedIn || !window.TigerestHomeData) return Promise.resolve([]);
        return (folderRead ||= readFolders()).rows;
    }
    // before: what is known already. It stays until the answer is here, and when there is none.
    function readFolders(before) {
        const stop = new AbortController(), read = {stop, done: false}, data = new window.TigerestHomeData(client());
        read.rows = data.views(stop.signal).then(async all => {
            const real = (await data.candidates(stop.signal, all)).filter(row => !row.kind && row.Id);
            read.done = true;
            if (folderRead === (before || read)) { folderRead = read; folderRows = real; everyFolder = all; items.add(all); refreshBar(); }
            return real;
        }, error => { if (folderRead === read) folderRead = null; throw error; });
        return read;
    }
    const scheduleLibrary = () => window.TigerestAnimeIndex?.instance?.enabled?.() && typeof window.TigerestAnimeWall?.showSchedule === 'function'
        && window.TigerestHomeGallery?.scheduleLibrary?.(folderRows) || null;

    // ---- items -------------------------------------------------------------------------
    const items = {
        add(rows) {
            for (const item of Array.isArray(rows) ? rows : [rows]) {
                if (!item?.Id) continue;
                const id = String(item.Id), before = known.get(id);
                known.delete(id);
                known.set(id, before ? {...before, ...item} : item);
            }
            for (const id of known.keys()) { if (known.size <= KNOWN_ITEMS) break; known.delete(id); }
        },
        get: id => known.get(String(id)) || null
    };
    async function readItem(id) {
        if (!id) throw fault('invalid', 'no id');
        const api = signedIn(), item = await api.getItem(api.getCurrentUserId(), String(id));
        if (!item?.Id) throw fault('failed', 'no item');
        items.add(item);
        return item;
    }
    // Where the files of the server lie is nobody's business over there.
    function lean(item) {
        const {Path, MediaSources, MediaStreams, Chapters, LockedFields, LockData, ...rest} = item;
        return rest;
    }
    const userRow = (id, data = {}) => ({itemId: String(id), played: Boolean(data.Played), favorite: Boolean(data.IsFavorite),
        positionTicks: Number(data.PlaybackPositionTicks) || 0, percent: Number(data.PlayedPercentage) || 0,
        unplayed: Number(data.UnplayedItemCount) || 0, playCount: Number(data.PlayCount) || 0, lastPlayed: String(data.LastPlayedDate || '')});

    // ---- what the server tells ---------------------------------------------------------
    let gathered = null;
    function onMessage(event, message) {
        const data = message?.Data;
        if (message?.MessageType === 'UserDataChanged') {
            if (data?.UserId && String(data.UserId) !== session?.userId) return;
            const rows = (data?.UserDataList || []).filter(row => row?.ItemId);
            for (const row of rows) { const item = known.get(String(row.ItemId)); if (item) item.UserData = {...item.UserData, ...row}; }
            if (rows.length) send('userData', {items: rows.map(row => userRow(row.ItemId, row))});
        } else if (message?.MessageType === 'LibraryChanged') {
            if (!gathered) {
                gathered = {added: new Set(), updated: new Set(), removed: new Set(), folders: new Set()};
                setTimeout(() => {
                    const all = gathered; gathered = null;
                    for (const id of all.removed) known.delete(id);
                    send('library', Object.fromEntries(Object.entries(all).map(([name, ids]) => [name, [...ids]])));
                }, LIBRARY_MS);
            }
            const put = (set, ids) => (ids || []).forEach(id => set.add(String(id)));
            put(gathered.added, data?.ItemsAdded); put(gathered.updated, data?.ItemsUpdated); put(gathered.removed, data?.ItemsRemoved);
            put(gathered.folders, data?.CollectionFolders); put(gathered.folders, data?.FoldersAddedTo); put(gathered.folders, data?.FoldersRemovedFrom);
        }
    }

    // Libraries without an anime index are browsed over the current view.
    // No server navigation is needed for directories or individual files.
    const workTypes = new Set(['Series', 'Season', 'Episode', 'Movie']);
    const folderTypes = new Set(['Folder', 'UserView', 'CollectionFolder', 'PhotoAlbum', 'MusicAlbum', 'MusicArtist',
        'BoxSet', 'Playlist', 'Season', 'Series', 'AggregateFolder', 'Channel', 'Collection']);
    // The guide, the channels and the recordings stay on the server's pages.
    const liveTypes = new Set(['Program', 'TvChannel', 'Timer', 'SeriesTimer']);
    const browseFilters = {Person: 'PersonIds', Genre: 'GenreIds', Studio: 'StudioIds', Tag: 'TagIds', MusicArtist: 'ArtistIds'};
    const browseOrders = {added: 'DateCreated', recent: 'DateCreated', played: 'DatePlayed', duration: 'Runtime'};
    const mediaKind = item => (folderTypes.has(item.Type) || item.IsFolder || Object.hasOwn(browseFilters, item.Type || '')) ? 'folder'
        : item.Type === 'Photo' || item.MediaType === 'Photo' ? 'photo'
        : ['Audio', 'AudioBook'].includes(item.Type) || item.MediaType === 'Audio' ? 'audio'
        : ['Movie', 'Episode', 'Video', 'MusicVideo', 'Trailer', 'Recording', 'Program', 'TvChannel'].includes(item.Type) || item.MediaType === 'Video' ? 'video' : 'file';
    // Whether one of the server's readers takes this book. They look at its file name.
    const reads = item => { try { return item.MediaType === 'Book' && services.playbackManager.canPlay(item) === true; } catch { return false; } };
    const searchRow = text => ({id: 'tigerest-search', kind: 'search', title: '搜索', ...(text ? {text} : {})});
    function libraryRow(item) {
        const api = signedIn(), type = item.Type || '', info = item.UserData || {}, tags = item.ImageTags || {};
        // Jellyfin's TagItems are made from Tags by jellyfinPages.js. A tag there is identified by name.
        const id = String(type === 'Tag' && session.kind === 'jellyfin' && item.Name || item.Id);
        const kind = mediaKind(item);
        const image = tags.Primary || item.PrimaryImageTag ? 'Primary' : tags.Thumb ? 'Thumb' : item.BackdropImageTags?.[0] ? 'Backdrop' : 'Primary';
        const tag = image === 'Backdrop' ? item.BackdropImageTags[0] : tags[image] || item.PrimaryImageTag;
        const picture = size => {
            if ((!tag && kind !== 'photo') || !api.getImageUrl) return '';
            try { return pictureOf(api, id, image, tag, size) || ''; } catch { return ''; }
        };
        const seconds = Math.floor(Number(item.RunTimeTicks || 0) / 1e7);
        const progress = Number(info.PlayedPercentage) || (item.RunTimeTicks ? 100 * info.PlaybackPositionTicks / item.RunTimeTicks : 0);
        return {id, title: String(item.Name || '未命名'), type, kind, picture: picture(560),
            full: kind === 'photo' ? picture(2048) : '', favorite: !!info.IsFavorite, played: !!info.Played,
            reads: kind === 'file' && reads(item), percent: Math.max(0, Math.min(100, progress || 0)), seconds, year: item.ProductionYear || 0,
            added: /^\d{4}-\d{2}-\d{2}/.exec(item.DateCreated || '')?.[0] || ''};
    }
    function browse(item, library = false) {
        if (!enabled() || !session?.signedIn || !item?.Id) return false;
        if (item.Id === 'tigerest-search') return send('home.browse', searchRow());
        if (item.CollectionType === 'livetv' || liveTypes.has(item.Type)) return false;
        const favorite = item.kind === 'favorites' || item.Id === 'tigerest-favorites';
        if (!favorite && (library ? window.TigerestAnimeWall?.enabled?.() && window.TigerestAnimeWall.isLibrary?.(item) : workTypes.has(item.Type))) return false;
        const row = favorite ? {id: 'tigerest-favorites', title: '我的收藏', kind: 'favorites'}
            : library ? {id: String(item.Id), title: item.Name || '媒体库', kind: 'folder', type: item.CollectionType || ''} : libraryRow(item);
        return send('home.browse', row);
    }

    // One page at a time, also for large music and home video libraries.
    // Never return file paths, media sources or an arbitrary request from QML.
    const wordOf = text => typeof text === 'string' ? text.trim() : '';
    // direction: 'asc' or 'desc'; anything else is the order's own.
    function browseQuery({id, type, kind, text, filter, state, order, direction}) {
        const term = wordOf(text), sort = Object.hasOwn(browseOrders, order) ? browseOrders[order] : '';
        const query = {SortBy: sort ? sort + ',SortName' : 'SortName', SortOrder: (direction === 'asc' || direction === 'desc' ? direction === 'desc' : sort) ? 'Descending' : 'Ascending', Recursive: !!term};
        // A playlist as its owner put it together. Jellyfin has no name for this order and gives it when none is asked for.
        if (order === 'list') {
            query.SortOrder = 'Ascending';
            if (session.kind === 'jellyfin') { delete query.SortBy; delete query.SortOrder; }
            else query.SortBy = 'ListItemOrder';
        }
        if (term) query.SearchTerm = term;
        if (kind !== 'search' && kind !== 'favorites') {
            if (Object.hasOwn(browseFilters, type)) {
                const key = type === 'Tag' && session.kind === 'jellyfin' ? 'Tags' : browseFilters[type];
                query[key] = String(id);
                query.Recursive = true;
                // What somebody took part in, not every episode of it.
                if (type !== 'MusicArtist') query.ExcludeItemTypes = 'Season,Episode';
            } else query.ParentId = String(id);
        }
        const filters = [];
        if (kind === 'favorites' || state === 'favorite') filters.push('IsFavorite');
        if (filter === 'folder') filters.push('IsFolder');
        if (filters.length) { query.Filters = filters.join(','); query.Recursive = true; }
        if (state === 'played' || state === 'unplayed') { query.IsPlayed = state === 'played'; query.Recursive = true; }
        if (filter === 'video' || filter === 'photo' || filter === 'audio') {
            query.Recursive = true;
            query.MediaTypes = {video: 'Video', photo: 'Photo', audio: 'Audio'}[filter];
        }
        return query;
    }
    methods['wall.browse'] = async ({offset, ...place}, signal) => {
        const api = signedIn(), user = api.getCurrentUserId(), start = Number(offset || 0), limit = 60;
        const global = place.kind === 'search', term = wordOf(place.text);
        if ((!global && !place.id) || !Number.isSafeInteger(start) || start < 0) throw fault('invalid', 'folder');
        if (global && !term) return {rows: [], total: 0, next: -1};
        if (place.kind === 'item') return {item: libraryRow(await readItem(place.id))};
        const query = {StartIndex: start, Limit: limit, EnableTotalRecordCount: true, EnableUserData: true, Fields: 'DateCreated,Path',
            ImageTypeLimit: 1, EnableImageTypes: 'Primary,Thumb,Backdrop', ...browseQuery(place)};
        // Jellyfin leaves people out of a search for items. They stand before the first page and are not counted.
        const people = global && !start && !place.filter && !place.state && session.kind === 'jellyfin' && typeof api.getPeople === 'function';
        let [result, found] = await Promise.all([api.getItems(user, query, signal),
            people ? api.getPeople(user, {SearchTerm: term, Limit: 20}).catch(() => null) : null]);
        // Somebody who was a guest in a few episodes: those, then.
        if (query.ExcludeItemTypes && result?.Items && !result.Items.length) { delete query.ExcludeItemTypes; result = await api.getItems(user, query, signal); }
        if (!Array.isArray(result?.Items)) throw fault('failed', 'no items');
        if (signal?.aborted || user !== api.getCurrentUserId()) throw fault('gone', 'folder');
        const rows = [...found?.Items || [], ...result.Items].filter(row => row?.Id && String(row.Id) !== query.ParentId);
        items.add(rows);
        const end = start + result.Items.length;
        const total = Number.isSafeInteger(result.TotalRecordCount) && result.TotalRecordCount >= end ? result.TotalRecordCount : -1;
        return {rows: rows.map(libraryRow), total, next: result.Items.length && (total < 0 ? result.Items.length >= limit : end < total) ? end : -1};
    };
    // A song goes on with what follows it where it was chosen: its album, a playlist, a folder. song is its id,
    // offset its place there, the rest as for wall.browse.
    methods['wall.playFrom'] = async ({song, offset, ...place}, signal, instead) => {
        const api = signedIn(), wanted = String(song || ''), start = Math.max(0, Math.floor(Number(offset) || 0) - 200);
        if (!wanted || !place.id) throw fault('invalid', 'song');
        const result = await api.getItems(api.getCurrentUserId(), {StartIndex: start, Limit: 1000, EnableTotalRecordCount: false, EnableUserData: false,
            EnableImages: false, Fields: '', ...browseQuery(place)}, signal).catch(() => null);
        if (signal?.aborted) throw fault('gone', 'song');
        const songs = (result?.Items || []).filter(row => row?.Id && mediaKind(row) === 'audio'), at = songs.findIndex(row => String(row.Id) === wanted);
        // What is heard in parts (audio books) is put together by the server's own player.
        if (at < 0 || songs[at].SupportsResume || songs[at].Type === 'AudioBook') return methods.play({id: wanted}, signal, instead);
        // The ids become part of one address, and those of Jellyfin are long.
        const most = Math.max(1, Math.floor(6000 / (wanted.length + 1))), first = Math.max(0, Math.min(at - Math.floor(most / 8), songs.length - most));
        return methods.play({ids: songs.slice(first, first + most).map(row => String(row.Id)), startIndex: at - first}, signal, instead);
    };

    // ---- where the page is -------------------------------------------------------------
    let view = null, viewNode = null, seq = 0, viewIds = 0, pressed = null;
    const ids = new WeakMap(), kept = new WeakMap();
    const idOf = node => { if (!ids.has(node)) ids.set(node, ++viewIds); return ids.get(node); };
    const shows = name => Boolean(document.body?.classList.contains(name));
    const strings = params => Object.fromEntries(Object.entries(params || {}).filter(([, one]) => ['string', 'number', 'boolean'].includes(typeof one)).map(([name, one]) => [name, String(one)]));
    const routePath = path => String(path || '').split('?')[0].toLowerCase().replace(/\/+$/, '').replace(/\.html$/, '');
    const libraryPaths = /^\/(?:list|folder|collectionfolder|collection|collections|boxsets?|library|tv|movies|videos|homevideos|photos|photoalbums?|music|musicvideos|albums?|playlists?|books|audiobooks)(?:\/|$)/;
    const facetLinks = [
        ['MusicArtist', 'artistId', /\/(?:music)?artists?$/], ['Person', 'personId', /\/(?:person|people)$/],
        ['Studio', 'studioId', /\/studios?$/], ['Genre', 'genreId', /\/genres?$/], ['Tag', 'tagId', /\/tags?$/]
    ];
    function placeOf(info, params, phase) {
        const path = routePath(info.path || info.contextPath), wall = window.TigerestAnimeWall;
        if (info.startup || path.startsWith('/startup') || !session?.signedIn) return {name: 'login'};
        // Emby may report a short path while its controller still owns the
        // indexed wall. That page can switch to the schedule in place.
        const mounted = wall?.pageIn?.(info.view);
        if (mounted || (wall?.PATH && [path, routePath(info.contextPath)].includes(routePath(wall.PATH)))) {
            const page = mounted?.state?.page || params.page;
            return {name: page === 'schedule' ? 'schedule' : 'wall'};
        }
        if (path === '/home') {
            // The favourites are a tab: only the page itself knows it is on them.
            if (phase === 'shown' && shows('tg-favorites-active')) return {name: 'favorites'};
            if (phase === 'shown' && shows('tg-home-active')) return {name: 'home'};
            return {name: params.tab === 'favorites' ? 'favorites' : 'home'};
        }
        if (path === '/item' || path === '/details') return {name: 'item'};
        // Emby has one page for both. A film's lies under the player and the native page stays; music has only this one to look at.
        if (path.startsWith('/videoosd')) return {name: nowPlaying && !pending ? 'other' : 'player'};
        if (/^\/(settings|plugins\/tigerest-native-settings)\b/.test(path)) return {name: 'settings'};
        if (/^\/(dashboard|metadata)(?:\/|$)/.test(path)) return {name: 'other'};
        // Deep links and server tabs can bypass showItem. An id on an
        // unrelated page is not a library id.
        if (/^\/search(?:\/|$)/.test(path) || (/^\/list(?:\/|$)/.test(path) && params.type === 'search')) {
            const row = searchRow((params.query || params.searchTerm || params.q || '').trim());
            return {name: 'wall', libraryId: row.id, browse: row};
        }
        for (const [type, field, route] of facetLinks) {
            const id = params[field] || (route.test(path) && (params.id || (type === 'Tag' && params.tag)));
            if (!id) continue;
            const row = libraryRow({Id: id, Type: type, Name: params.name || (type === 'Tag' && params.tag) || items.get(id)?.Name});
            return {name: 'wall', libraryId: row.id, browse: row};
        }
        const library = params.folderId || params.albumId || params.playlistId || params.parentId || params.topParentId || (libraryPaths.test(path) && params.id);
        if (!library) return {name: 'other'};
        const folder = items.get(library);
        return {name: 'wall', libraryId: library, browse: {id: library, kind: 'folder', title: folder?.Name || params.name || '媒体库',
            type: folder?.CollectionType || (folder?.Type === 'Playlist' || params.playlistId ? 'Playlist' : params.collectionType || '')}};
    }
    const routeKeys = new Map(['id', 'parentId', 'topParentId', 'folderId', 'albumId', 'playlistId', 'searchTerm', 'query', 'q',
        'page', 'type', 'tag', 'name', 'collectionType', ...facetLinks.map(([, field]) => field)].map(key => [key.toLowerCase(), key]));
    // Some server routes have only a contextPath. Only use parameters the
    // native pages understand, with the view manager's own values first.
    function routeParams(info) {
        const params = strings(info.params);
        const take = ([name, value]) => {
            const key = routeKeys.get(name.toLowerCase());
            if (key && value && !params[key]) params[key] = value;
        };
        Object.entries(params).forEach(take);
        const address = String(info.contextPath || info.path || ''), at = address.indexOf('?');
        if (at >= 0) {
            for (const pair of new URLSearchParams(address.slice(at + 1))) take(pair);
        }
        return params;
    }
    function showView(info, phase, more = {}) {
        if (!info || info.params?.asDialog === 'true') return;
        const node = info.view || document.body, params = routeParams(info), place = placeOf(info, params, phase);
        if (!(viewNode === node && view?.phase === 'before' && phase === 'shown')) seq++;
        viewNode = node;
        view = {seq, ...place, phase, path: String(info.contextPath || info.path || ''), params, isBack: Boolean(info.isBack), isRestored: Boolean(info.isRestored), viewId: idOf(node), ...more};
        if (view.name === 'item' && params.id) {
            view.itemId = params.id;
            const type = (kept.get(node)?.Id === params.id ? kept.get(node) : items.get(params.id))?.Type;
            if (type) view.itemType = type;
            else if (phase === 'shown') view.waitingForType = true;
        }
        const library = params.parentId || params.topParentId;
        if (library && !view.libraryId) view.libraryId = library;
        if (phase === 'before') {
            view.from = pressed && Date.now() - pressed.at < PRESS_MS ? pressed.card : null;
            pressed = null;
        }
        send('view', view);
        if (view.waitingForType) resolveType(node, view);
    }
    // Keep the native page up while Emby identifies a deep-linked item.
    // A missing, inaccessible or slow item can still use the native browser's
    // retry action. A later itemshow can identify the work after all.
    async function resolveType(node, wanted) {
        const key = session.key;
        const current = () => view === wanted && session?.key === key;
        const fallback = () => {
            if (!current() || !wanted.waitingForType) return;
            delete wanted.waitingForType;
            wanted.itemType = 'Unknown';
            send('view', wanted);
        };
        await Promise.resolve();   // give a synchronous itemshow first turn
        if (!current() || !wanted.waitingForType) return;
        const timer = setTimeout(fallback, ITEM_TYPE_MS);
        try {
            const api = signedIn(), item = await api.getItem(api.getCurrentUserId(), wanted.itemId);
            if (!current() || (wanted.itemType && wanted.itemType !== 'Unknown')) return;
            if (item?.Type && String(item.Id) === wanted.itemId) holds(node, item);
            else fallback();
        } catch { fallback(); }
        finally { clearTimeout(timer); }
    }
    // The favourites and the schedule open inside a page that is already shown.
    function refreshView() {
        if (!begun || !view || view.phase !== 'shown') return;
        const info = services.viewManager.currentViewInfo?.();
        if (info?.view !== viewNode) return;
        const place = placeOf(info, routeParams(info), 'shown');
        if (place.name !== view.name || place.browse?.id !== view.browse?.id || place.browse?.text !== view.browse?.text)
            showView(info, 'shown', {isBack: false, isRestored: false});
    }
    const infoOf = event => event.detail?.view ? event.detail : {...event.detail, view: event.target};
    function onBeforeShow(event) {
        syncSession();
        showView(infoOf(event), 'before');
    }
    const onShow = event => arrived(infoOf(event));
    function arrived(info) {
        syncSession();
        showView(info, 'shown');
        // Libraries come and go while the client runs: the home reads them anew, and so does the list under 媒体库.
        if (folderRead?.done && view?.name === 'home') readFolders(folderRead).rows.catch(() => { /* the ones known stay */ });
        else if (!folderRead) folders().catch(() => { /* with the next page */ });
        // Emby says once per view which item it holds.
        const item = view?.name === 'item' && info.view === viewNode && kept.get(viewNode);
        if (item && item.Id === view.itemId && !view.waitingForType) { showItem(viewNode, item); readAgain(viewNode, item); }
    }
    function showItem(node, item) {
        if (node === viewNode && view) send('item', {viewId: view.viewId, seq: view.seq, item: lean(item)});
    }
    async function readAgain(node, item) {
        const key = session?.key;
        try {
            const fresh = await readItem(item.Id);
            if (session?.key !== key || kept.get(node) !== item) return;
            kept.set(node, fresh);
            if (JSON.stringify(lean(fresh)) !== JSON.stringify(lean(item))) showItem(node, fresh);
        } catch { /* what was shown before stands */ }
    }
    function onItemShow(event) {
        const item = event.detail?.item, now = services.viewManager.currentViewInfo?.()?.view;
        if (!item?.Id) return;
        holds(now?.contains?.(event.target) ? now : event.target.closest?.('.itemView') || event.target, item);
    }
    // Emby shows a page before it has read its item. A view whose kind nobody knew is said once more with it:
    // the native page comes then.
    function holds(node, item) {
        kept.set(node, item);
        items.add(item);
        if (node === viewNode && view?.name === 'item' && item.Type && (!view.itemType || view.itemType === 'Unknown') && view.itemId === String(item.Id)) {
            delete view.waitingForType;
            view.itemType = item.Type;
            send('view', view);
        }
        showItem(node, item);
    }
    // The card a web page was left by: a native page can start its flight there.
    function onPress(event) {
        pressed = null;
        if (on || event.button) return;
        const card = event.target.closest?.('.card,.listItem,[data-id],[data-card],.tg-cover');
        const picture = card && [...card.querySelectorAll('img,.cardImageContainer,.listItemImage')].find(node => node.getBoundingClientRect().width > 1);
        if (!picture) return;
        const box = picture.getBoundingClientRect(), inked = /url\(["']?(.*?)["']?\)/.exec(picture.style?.backgroundImage || '');
        const title = card.querySelector('.cardText-first,.cardText,.listItemBodyText,strong')?.textContent || card.getAttribute('aria-label') || card.title || '';
        pressed = {at: Date.now(), card: {rect: {x: box.x, y: box.y, w: box.width, h: box.height},
            picture: picture.currentSrc || picture.src || inked?.[1] || '', title: title.trim().slice(0, 200)}};
    }

    // ---- playback ----------------------------------------------------------------------
    // pending: asked for, the player has not said yes. playing: it has.
    let pending = null, playing = null, nowPlaying = null, heard = null, asks = 0;
    const remote = player => player?.isLocalPlayer === false;
    // Theme songs and videos of the page that is read: Emby says that they are in the background, Jellyfin only what they are.
    const aside = state => Boolean(state?.IsBackgroundPlayback) || /^Theme/.test(state?.NowPlayingItem?.ExtraType || '');
    const played = (item, player) => ({itemId: String(item?.Id || ''), seriesId: String(item?.SeriesId || ''), mediaType: String(item?.MediaType || ''), remote: remote(player)});
    function askedFor(id) {
        const item = items.get(id), player = services.playbackManager.getCurrentPlayer?.();
        asks++;
        pending = {...played({...item, Id: id}, player), mediaType: item?.MediaType || 'Video'};
        send('playback', {phase: 'requested', ...pending, next: false});
        return item;
    }
    // On the desktop the screen goes black with the click (TigerestStart in mpvVideoPlayer.js). Emby says only after
    // it has read what there is to play that it plays, and Jellyfin not at all.
    const FILMS = ['Episode', 'Movie', 'Video', 'MusicVideo', 'Series', 'Season'];
    function gaveUp(asked) {
        if (!asked || pending !== asked) return;
        pending = null;
        window.TigerestStart?.tell(false);
        const {requested, ...told} = asked;
        send('playback', {phase: 'cancelled', ...told, next: false});
    }
    function start(play, instead) {
        const asked = pending, ask = asks;
        Promise.resolve().then(play).then(() => {
            // It answered, and still nothing plays: there was nothing to play.
            setTimeout(() => { if (pending === asked && ask === asks) window.TigerestStart?.tell(false); }, 1500);
        }, error => {
            warn('playback was not started', error);
            gaveUp(asked);
            // Emby says 'playbackcancelled' before every failure: only the error tells the two apart.
            if (instead && ask === asks && error?.errorCode !== 'intercept-cancel' && error?.name !== 'AbortError') return instead();
        }).catch(error => warn('nothing was opened instead', error));
        return {accepted: true};
    }
    // Emby's own menus, a remote control and 一起看 start films too.
    function onRequest(event, player, state) {
        const item = state?.NowPlayingItem;
        if (aside(state) || item?.MediaType !== 'Video') return;
        // What Emby makes of it: of a series the episode that is next.
        if (pending) { pending.requested = String(item.Id || ''); return; }
        asks++;
        pending = played(item, player);
        send('playback', {phase: 'requested', ...pending, next: false});
        pending.requested = pending.itemId;
    }
    function onStart(event, player, state) {
        if (aside(state)) return;
        const item = state?.NowPlayingItem || {};
        pending = null;
        playing = played(item, player);
        send('playback', {phase: 'started', ...playing, next: false});
        nowPlaying = playing.mediaType !== 'Audio' ? null : {itemId: playing.itemId, title: String(item.Name || ''),
            artist: String(item.Artists?.join('、') || item.AlbumArtist || ''), tag: String(item.ImageTags?.Primary || item.PrimaryImageTag || ''), paused: Boolean(state.PlayState?.IsPaused)};
        if (nowPlaying && player && heard !== player) {
            heard = player;
            for (const [name, paused] of [['pause', true], ['unpause', false], ['playing', false]])
                services.events.on(player, name, () => { if (nowPlaying && nowPlaying.paused !== paused) { nowPlaying = {...nowPlaying, paused}; refreshBar(); } });
        }
        refreshBar();
    }
    function onStop(event, info) {
        const state = info?.state || info || {}, next = Boolean(info?.nextMediaType || state.NextMediaType);
        if (aside(state)) return;
        const last = state.NowPlayingItem ? played(state.NowPlayingItem, info?.player) : playing || played();
        // The one that is awaited stopped before it had started: the viewer declined another try, and play() does not
        // answer after that. Not one that was asked for before it: that stops as well when another takes its place.
        const awaited = pending && (session?.kind === 'jellyfin' ? pending.itemId : pending.requested);
        if (!playing && !next && awaited && [last.itemId, last.seriesId].includes(awaited)) gaveUp(pending);
        playing = null;
        if (!next) nowPlaying = null;
        send('playback', {phase: 'stopped', ...last, next});
        refreshBar();
    }

    methods.play = async ({id, ids: list, startIndex, position = 'resume', mediaSourceId, audio, subtitle, shuffle, reads}, signal, instead) => {
        const api = signedIn();
        // One id lets Emby and the order of the specials make up the queue; a list switches both off.
        const wanted = (list?.length ? list : [id]).filter(Boolean).map(String), at = startIndex > 0 && startIndex < wanted.length ? Math.floor(startIndex) : 0;
        if (!wanted.length || !(position === 'resume' || position === 'start' || Number(position) >= 0)) throw fault('invalid', 'play');
        if (typeof services.playbackManager?.play !== 'function') throw fault('unavailable', 'no player');
        const options = {ids: wanted, serverId: api.serverId(), fullscreen: true};
        if (position === 'start') options.startPositionTicks = 0;
        else if (Number(position) > 0) options.startPositionTicks = Math.floor(Number(position));
        // Jellyfin's readers stay empty when they are not told where to begin.
        else if (reads) options.startPositionTicks = Number((await readItem(wanted[at]).catch(() => null))?.UserData?.PlaybackPositionTicks) || 0;
        if (signal?.aborted) throw fault('gone', 'play');
        if (at) options.startIndex = at;
        if (mediaSourceId) options.mediaSourceId = String(mediaSourceId);
        if (Number.isInteger(audio)) options.audioStreamIndex = audio;
        if (Number.isInteger(subtitle)) options.subtitleStreamIndex = subtitle;
        if (shuffle) options.shuffle = true;
        const film = askedFor(wanted[at]);
        if (!pending.remote && (!film || FILMS.includes(film.Type))) window.TigerestStart?.click();
        return start(() => services.playbackManager.play(options), instead);
    };
    methods.queue = async ({id, next}) => {
        const player = services?.playbackManager, call = next ? 'queueNext' : 'queue', item = await readItem(id);
        if (typeof player?.[call] !== 'function') throw fault('unavailable', call);
        await player[call]({items: [item], serverId: item.ServerId});
        return {done: true};
    };
    methods.trailer = async ({id}) => {
        const item = await readItem(id);
        if (typeof services.playbackManager?.playTrailers !== 'function') throw fault('unavailable', 'no trailers');
        askedFor(String(id));
        return start(() => services.playbackManager.playTrailers(item));
    };
    methods.sources = async ({id}) => {
        const item = await readItem(id), player = services.playbackManager;
        const rows = typeof player?.getPlaybackMediaSources === 'function' ? await player.getPlaybackMediaSources(item, {}) : item.MediaSources;
        const index = one => Number.isInteger(one) ? one : -1;
        return (rows || []).map(source => ({id: String(source.Id || ''), name: String(source.Name || ''), container: String(source.Container || ''),
            size: Number(source.Size) || 0, bitrate: Number(source.Bitrate) || 0, runTimeTicks: Number(source.RunTimeTicks) || 0,
            streams: (source.MediaStreams || []).filter(stream => ['Video', 'Audio', 'Subtitle'].includes(stream.Type)).map(stream => ({type: stream.Type, index: stream.Index,
                title: String(stream.DisplayTitle || stream.Title || stream.Language || stream.Codec || ''), language: String(stream.Language || ''),
                codec: String(stream.Codec || ''), external: Boolean(stream.IsExternal)})),
            audio: index(source.DefaultAudioStreamIndex), subtitle: index(source.DefaultSubtitleStreamIndex),
            chapters: (source.Chapters || item.Chapters || []).filter(one => !one.MarkerType || one.MarkerType === 'Chapter')
                .map(one => ({name: String(one.Name || ''), positionTicks: Number(one.StartPositionTicks) || 0}))}));
    };

    // ---- going somewhere ---------------------------------------------------------------
    // Everything goes through the router as homeMotion.js wraps it, so that Back leads where it
    // does on the web pages. A flight of the web page that is still on the way swallows the call.
    async function idle() {
        // By the clock: behind a local film each of these pauses lasts a second, for the flight as well.
        for (let from = Date.now(), looks = 0; window.TigerestHomeMotion?.busy; looks++) {
            if (looks > 4 && Date.now() - from >= BUSY_MS) throw fault('busy', 'the page is still turning');
            await sleep(50);
        }
    }
    const openedHere = Symbol("native library");
    async function travel(go) {
        await idle();
        const before = seq;
        let off;
        const arrived = new Promise(resolve => { off = listen('view', next => { if (next.seq > before) resolve(); }); });
        try {
            // A place that is open already brings no view.
            const result = await Promise.race([arrived, Promise.resolve().then(go).then(value =>
                value === openedHere ? value : sleep(SAME_PLACE_MS).then(refreshView))]);
            if (result === openedHere) return {seq, moved: true};
        } finally { off(); }
        return {seq, moved: seq > before};
    }
    // The tab of the bar a page stands under (TABS in homeMotion.js).
    const tab = () => ({home: 'home', favorites: 'favorites', schedule: 'schedule', wall: 'library'})[view?.name] || 'detail';
    const enter = (library, navigate, to, from = tab()) => window.TigerestHomeMotion ? window.TigerestHomeMotion.openLibrary({library, navigate, to, from}) : navigate();
    async function libraryOf(id) {
        await folders().catch(() => []);
        return everyFolder.find(row => String(row.Id) === String(id)) || readItem(id);
    }
    const goes = {
        async item({id, item, origin, libraryId}, router, server) {
            const wanted = String(id || item?.Id || '');
            if (!wanted) throw fault('invalid', 'no id');
            let target = {...items.get(wanted), ...item};
            if (!target.Type) target = await readItem(wanted);
            target = {...target, Id: wanted, ServerId: server};
            items.add(target);
            if (browse(target, ['CollectionFolder', 'UserView'].includes(target.Type))) return openedHere;
            const motion = window.TigerestHomeMotion, navigate = () => router.showItem(target, server);
            if (!motion || !['home', 'wall', 'schedule'].includes(origin)) return navigate();
            const library = origin === 'home' ? libraryId ? await libraryOf(libraryId) : null : motion.library;
            return motion.openItem({card: {item: target}, library, source: null, navigate, origin: origin === 'home' ? 'home' : 'library'});
        },
        async library({id, origin}, router, server) {
            const folder = await libraryOf(id);
            if (browse(folder, true)) return openedHere;
            return enter(folder, () => router.showItem({...folder, ServerId: server}, server), origin === 'bar' ? 'library' : undefined);
        },
        async schedule({id}, router, server) {
            const week = id ? await libraryOf(id) : (await folders().catch(() => []), scheduleLibrary());
            if (!week || typeof window.TigerestAnimeWall?.showSchedule !== 'function') throw fault('unavailable', 'no schedule');
            return enter(week, () => {
                const going = window.TigerestAnimeWall.showSchedule({...week, ServerId: server});
                if (going === false) throw fault('unavailable', 'no schedule');
                return going;
            }, 'schedule');
        },
        home: (args, router) => router.goHome ? router.goHome() : router.show('/home'),
        favorites: (args, router) => browse({Id: 'tigerest-favorites'}, true) ? openedHere : enter(window.TigerestHomeGallery?.FAVORITES || {Id: 'tigerest-favorites', kind: 'favorites'}, () => {
            const home = view?.name === 'home' ? window.TigerestHomeMotion?.gallery?.options?.openFavorites : null;
            return home ? home() : router.show('/home?tab=favorites');
        }, 'favorites'),
        search: () => {
            if (!browse({Id: 'tigerest-search'})) throw fault('unavailable', 'search');
            return openedHere;
        },
        person: ({id, name}, router, server) => browse({Id: id, Name: name, Type: 'Person'}) ? openedHere : router.showItem({Id: String(id), Name: name, Type: 'Person', ServerId: server}, server),
        path: ({path}, router) => {
            if (typeof path !== 'string' || !/^\/(?![/\\])/.test(path)) throw fault('invalid', 'path');
            return router.show(path);
        }
    };
    for (const type of ['Genre', 'Studio', 'Tag']) goes[type.toLowerCase()] = ({id, name}, router, server) =>
        browse({Id: id, Name: name, Type: type}) ? openedHere : router.show(router.getRouteUrl({Id: String(id), Name: name, Type: type, ServerId: server}, {serverId: server}));
    methods.open = async args => {
        const api = signedIn(), go = Object.hasOwn(goes, args.to) ? goes[args.to] : null;
        if (!go) throw fault('invalid', 'open');
        return travel(() => go(args, services.appRouter, String(api.serverId())));
    };
    methods.back = async ({left} = {}) => {
        const router = services?.appRouter;
        if (!router?.back) throw fault('unavailable', 'Emby has not started');
        if (left) {
            // The address is the next page's at once, the view only when that is there.
            if (view?.itemId !== left || new URLSearchParams(location.hash.split('?')[1]).get('id') !== left) return {handled: false};
            if (window.TigerestHomeMotion?.entry?.origin === 'home') return {handled: (await travel(() => history.back())).moved};
        }
        if (view?.name === 'home' && router.canGoBack?.() !== true) return {handled: false};
        return {handled: (await travel(() => router.back())).moved};
    };
    // Back of the phone on a page of the server's own. Reached from a native page it was opened without a touch in the
    // web page, and a web view's own way back passes over such steps: it would leave the client. true: gone back.
    function stepBack() {
        const router = services?.appRouter;
        if (!host || on || !view || view.name === 'home' || view.name === 'login' || !router?.back) return false;
        // Jellyfin's router does not say whether there is a way back.
        if (!(router.canGoBack ? router.canGoBack() : window.navigation ? window.navigation.canGoBack : history.length > 1)) return false;
        Promise.resolve(router.back()).catch(error => warn('no way back', error));
        return true;
    }

    // ---- windows and menus of the page ---------------------------------------------------
    // Emby places its menus by an element.
    function place(rect) {
        const node = document.createElement('div');
        const [x, y, w, h] = ['x', 'y', 'w', 'h'].map(name => Number(rect?.[name]) || 0);
        node.style.cssText = 'position:fixed;pointer-events:none;' + (rect ? `left:${x}px;top:${y}px;width:${Math.max(1, w)}px;height:${Math.max(1, h)}px` : 'left:50%;top:40%;width:1px;height:1px');
        document.body.append(node);
        return node;
    }
    const call = (name, ...args) => { if (typeof window[name] !== 'function') throw fault('unavailable', name); window[name](...args); };
    const use = (object, name, ...args) => { if (typeof window[object]?.[name] !== 'function') throw fault('unavailable', object); return window[object][name](...args); };
    Object.assign(ui, {
        settings: () => call('tigerestOpenSettings'),
        mpvSettings: ({section}) => call('tigerestOpenMpvSettings', section || 'mpv'),
        offline: () => call('tigerestOpenOfflineLibrary'),
        localFiles: () => call('tigerestOpenLocalFiles'),
        switchServer: () => call('tigerestSwitchServer'),
        messages: () => use('TigerestMessages', 'open'),
        update: () => use('TigerestUpdate', 'open'),
        watch: () => use('TigerestWatch', 'open'),
        watchItem: ({id}) => use('TigerestWatch', 'watchItem', String(id)),
        report: async ({id}) => use('TigerestMessages', 'report', await readItem(id)),
        comments: async ({id}) => use('TigerestCommunity', 'openDrawer', await readItem(id)),
        homeBanner: ({id, ratio}) => use('TigerestHomeGallery', 'editBanner', String(id), Number(ratio) || undefined),
        homeOrganize: ({ratio}) => use('TigerestHomeGallery', 'organize', Number(ratio) || undefined),
        nowPlaying: () => services.appRouter.showNowPlaying ? services.appRouter.showNowPlaying() : false,
        media: ({command}) => {
            const name = {playPause: 'playPause', next: 'nextTrack', previous: 'previousTrack', stop: 'stop'}[command];
            if (!name || typeof services.playbackManager?.[name] !== 'function') throw fault('invalid', 'media');
            services.playbackManager[name]();
        },
        userMenu: ({rect}) => {
            if (!services.appRouter.showUserMenu) return false;
            const anchor = place(rect), done = () => anchor.remove();
            Promise.resolve(services.appRouter.showUserMenu({positionTo: anchor, positionX: 'right', positionY: 'bottom', transformOrigin: 'right top'})).then(done, done);
        },
        clientMenu: ({rect}) => {
            document.getElementById('tigerest-mpv-settings-button')?.click();
            const menu = document.getElementById('tigerest-client-menu');
            if (!menu) return false;
            if (rect) {
                const box = menu.getBoundingClientRect(), right = Number(rect.x) + Number(rect.w || 0), below = Number(rect.y) + Number(rect.h || 0) + 6;
                menu.style.left = Math.max(8, Math.min(right, innerWidth - 8) - box.width) + 'px';
                menu.style.top = Math.max(8, Math.min(below, innerHeight - box.height - 8)) + 'px';
            }
        }
    });
    methods.ui = async args => {
        const opener = ui[args.open];
        if (typeof opener !== 'function') throw fault('invalid', 'ui');
        if (!services) throw fault('unavailable', 'Emby has not started');
        // Windows grow out of what was pressed for them.
        if (args.rect) window.TigerestMotion?.from?.(args.rect);
        const opening = Promise.resolve(opener(args));
        opening.catch(error => warn('a window did not open', error));
        // Some of these last as long as their window does.
        return {opened: await Promise.race([opening, sleep(SAME_PLACE_MS)]) !== false};
    };

    const CARD = {play: true, queue: true, playAllFromHere: false, queueAllFromHere: false, programInfo: true};
    const CONTEXTS = {card: CARD, resume: {...CARD, removeFromResume: true}, nextUp: {...CARD, removeFromNextUp: true},
        detail: {open: false, play: false, playFromBeginning: true, playAllFromHere: false, cancelTimer: false, record: false, deleteItem: true, shuffle: true,
            instantMix: true, share: true, navigateOnDelete: 'back', showSeries: false, showSeason: true, createRecording: true, edit: true, editImages: true, favorites: true}};
    async function menuFor(id, context) {
        const item = await readItem(id), user = await client().getCurrentUser();
        return {item, options: {...(CONTEXTS[context] || CARD), items: [item], user}};
    }
    // An icon of Emby is a character of its icon font, some written as an entity.
    const glyph = icon => String(icon || '').replace(/&#x([0-9a-f]+);/gi, (all, code) => String.fromCodePoint(parseInt(code, 16)));
    // What Emby and its plugins keep in the header and the drawer. The bar has the rest itself, the libraries too:
    // every one of them, also those the home leaves out (Ui.chooseLibrary: under 媒体库).
    let barNodes = [];
    function barCommands() {
        const label = node => (node.getAttribute('aria-label') || node.title || node.querySelector('.listItemBodyText')?.textContent || node.textContent || '').trim();
        const ids = new Set(everyFolder.map(row => String(row.Id))), names = new Set(everyFolder.map(row => row.Name));
        // Until they are known, whatever stands for an item of the server is taken for one.
        const isLibrary = node => { const own = node.dataset?.id; return everyFolder.length ? ids.has(own) || names.has(label(node)) : Boolean(own); };
        barNodes = [...document.querySelectorAll('.skinHeader .headerRight button, .mainDrawer .navMenuOption')].filter(node =>
            !node.matches('.tigerest-window-minimize,#tigerest-message-entry,#tigerest-update-button,#tigerest-settings-button,#tigerest-mpv-settings-button,#tigerest-window-mode-button,#tigerest-watch-entry,.headerSearchButton,.drawer-search,.drawer-home,.headerUserButton')
            && !node.disabled && !node.closest('.hide,[hidden],.tigerest-moved-settings-row') && getComputedStyle(node).display !== 'none' && !isLibrary(node));
        return barNodes.map((node, index) => ({id: String(index), name: label(node), icon: '', divider: false})).filter(entry => entry.name);
    }
    methods.menu = async ({id, context}) => {
        signedIn();
        const {menus} = services;
        if (context === 'bar') return {commands: menus ? await menus.bar() : barCommands(), item: null};
        const offered = commands => window.tigerestAndroidApi ? commands.filter(one => !/^download(all)?$/i.test(one?.id)) : commands;
        if (menus) { const item = await readItem(id); return {commands: offered(await menus.of(item, context || 'card')), item: lean(item)}; }
        const manager = await embyModule(ITEM_MANAGER);
        if (typeof manager?.getCommands !== 'function') throw fault('unavailable', 'no item manager');
        const {item, options} = await menuFor(id, context), commands = await manager.getCommands(options);
        return {commands: offered(commands || []).filter(one => one?.id && one.name).map(one => ({id: String(one.id), name: String(one.name), icon: glyph(one.icon), divider: Boolean(one.dividerAfter)})), item: lean(item)};
    };
    methods.menuRun = async ({id, command, context, rect}) => {
        signedIn();
        if (services.menus) return services.menus.run(context === 'bar' ? null : await readItem(id), String(command), {context: context || 'card', rect});
        if (context === 'bar') {
            const node = barNodes[Number(command)];
            if (!node?.isConnected) throw fault('gone', 'no such entry');
            node.click();
            return {command: String(command), updated: false};
        }
        const menu = await embyModule(CONTEXT_MENU);
        if (typeof menu?.executeCommand !== 'function') throw fault('unavailable', 'no item menu');
        const {item, options} = await menuFor(id, context), anchor = place(rect);
        try {
            const done = await menu.executeCommand([item], String(command), {...options, positionTo: anchor, positionY: 'bottom', positionX: 'after'});
            return {command: String(done?.command || command), updated: Boolean(done?.updated)};
        } catch (error) {
            // Emby rejects with nothing when its window is closed without a choice.
            if (error) throw error;
            return {command: '', updated: false};
        } finally { anchor.remove(); }
    };

    // ---- marks -------------------------------------------------------------------------
    // Emby 4.9 takes a list of ids where older clients take one.
    async function either(change, id) {
        try { return await change([id]); } catch (error) {
            if (error?.name !== 'TypeError') throw error;
            return change(id);
        }
    }
    async function rowOf(id) {
        const item = await readItem(id);
        return userRow(id, item.UserData);
    }
    async function mark(id, command, change) {
        const api = signedIn(), wanted = String(id || ''), menu = await embyModule(CONTEXT_MENU);
        if (!wanted) throw fault('invalid', 'no id');
        let done = false;
        if (typeof menu?.executeCommand === 'function') {
            try {
                const {item, options} = await menuFor(wanted, 'card');
                await menu.executeCommand([item], command, options);
                done = true;
            } catch (error) { warn('Emby did not run ' + command + ' by itself', error); }
        }
        if (!done) await either(rows => change(api, api.getCurrentUserId(), rows), wanted);
        return rowOf(wanted);
    }
    methods.setPlayed = ({id, played: yes}) => mark(id, yes ? 'markplayed' : 'markunplayed', (api, user, rows) => yes ? api.markPlayed(user, rows) : api.markUnplayed(user, rows));
    methods.setFavorite = ({id, favorite: yes}) => mark(id, yes ? 'favorite' : 'unfavorite', (api, user, rows) => api.updateFavoriteStatus(user, rows, Boolean(yes)));
    // Emby's own command for this asks first; here the user has chosen it from a menu.
    methods.hideFromResume = async ({id}) => {
        const api = signedIn();
        if (typeof api.updateHideFromResume !== 'function') throw fault('unavailable', 'an older Emby');
        await either(rows => api.updateHideFromResume(rows, true), String(id));
        return rowOf(id);
    };
    methods.download = async ({id, mediaSourceId}) => {
        const api = signedIn();
        if (typeof window.tigerestEnqueueDownload !== 'function' || typeof api.getItemDownloadUrl !== 'function') throw fault('unavailable', 'no downloads');
        const item = await readItem(id);
        if (item.CanDownload === false) return {queued: false};
        await window.tigerestEnqueueDownload(api.getItemDownloadUrl(String(id), mediaSourceId || undefined));
        return {queued: true};
    };
    methods.anchors = async places => {
        for (const [name, rect] of Object.entries(places)) {
            if (rect && [rect.x, rect.y, rect.w, rect.h].every(Number.isFinite)) anchors.set(name, rect); else anchors.delete(name);
        }
        emit('anchors');
        return {};
    };

    // ---- the bar and the settings ------------------------------------------------------
    let barDue = false;
    function refreshBar() {
        if (!begun || barDue) return;
        barDue = true;
        setTimeout(() => {
            barDue = false;
            const messages = window.TigerestMessages, update = window.TigerestUpdate, watch = window.TigerestWatch;
            sendChanged('bar', {messages: {shown: Boolean(messages?.shown), unread: Number(messages?.unread) || 0},
                update: {shown: Boolean(update?.shown), actionable: Boolean(update?.actionable), label: String(update?.label || '')},
                watch: {shown: Boolean(watch?.available), label: String(watch?.label || '')},
                offline: typeof window.api?.system?.openOfflineLibrary === 'function',
                canSearch: true, scheduleLibraryId: String(scheduleLibrary()?.Id || ''),
                folders: everyFolder.map(row => ({id: String(row.Id), name: String(row.Name || ''), collectionType: String(row.CollectionType || '')})), nowPlaying});
        }, 0);
    }
    const still = window.matchMedia?.('(prefers-reduced-motion: reduce)');
    function refreshPrefs() {
        if (!begun) return;
        const all = window.jmpInfo?.settings || {}, look = window.TigerestAppearance, colours = look?.palette?.(look.accent?.())?.properties || {}, user = services.userSettings;
        // Until Emby has answered, an unwatched episode keeps its secrets.
        const own = (name, otherwise) => { try { return user?.[name]?.() ?? otherwise; } catch { return otherwise; } };
        sendChanged('prefs', {motion: still?.matches ? 'off' : ['calm', 'off'].includes(all.appearance?.motion) ? all.appearance.motion : 'full',
            accent: Object.fromEntries([['accent', ''], ['hi', '-hi'], ['deep', '-deep'], ['ink', '-ink']].map(([name, part]) => [name, colours['--tgs-accent' + part] || ''])),
            animeWall: all.main?.animeWall !== false, animeMetadata: all.main?.animeMetadata !== false, layout: document.documentElement.classList.contains('layout-tv') ? 'tv' : 'desktop',
            displayOrder: String(all.home?.displayOrder || 'resume'), summaryEntry: String(all.home?.summaryEntry || 'continue'), themeSongs: all.home?.themeSongs !== false,
            hideEpisodeSpoilerInfo: Boolean(own('hideEpisodeSpoilerInfo', true)), genreLimitOnDetails: Number(own('genreLimitOnDetails', 1)) || 1,
            showEndsAtOnDetails: Boolean(own('showEndsAtOnDetails', true)), enableLogoAsTitle: Boolean(own('enableLogoAsTitle', false))});
    }

    // ---- windows over the page -----------------------------------------------------------
    // The one place that knows what this page can put up over itself. Whatever is marked here
    // stays visible while a native page covers; everything else is hidden.
    const TOASTS = '.toast-group,.toastContainer,.toast,#tigerest-watch-toast,#tigerest-local-toast';
    const WINDOWS = [
        ['#tigerest-settings-overlay', 'settings'], ['#tigerest-client-menu', 'menu'], ['#tigerest-tour', 'tour'], ['#tigerestOfflineLibrary', 'offline'],
        ['#tigerest-community-drawer', 'comments'], ['#tigerest-watch', 'watch'], ['#tigerest-messages,#tigerest-report-detail,#tigerest-report-form', 'messages'],
        ['#tigerest-update-dialog', 'update'], ['.tigerest-slow-start', 'notice'], ['#tigerest-pro-mode', 'player'], [TOASTS, 'toast'],
        // .MuiModal-root: the menus and windows of Jellyfin's own layout.
        ['.dialogContainer,.dialogBackdrop,dialog,.tgs-conf-modal,.tgs-confirm-modal,.tg-leaving,.MuiModal-root,[role="dialog"],[role="alertdialog"],[aria-modal="true"]', 'dialog']
    ];
    const FRAMED = ':scope > [role="dialog"], :scope > [role="alertdialog"], :scope > [aria-modal="true"]';
    const kindOf = node => WINDOWS.find(([selector]) => node.matches(selector))?.[1] || (node.querySelector(FRAMED) ? 'dialog' : '');
    function isOpen(node, kind) {
        if (node.hidden || node.classList.contains('hide')) return false;
        if (node.classList.contains('tg-leaving')) return true;
        if (node.localName === 'dialog') return node.open;
        // Emby takes the frame of a closed window away a moment later.
        if (node.matches('.dialogContainer')) return Boolean(node.querySelector('.dialog:not(.hide)'));
        if (node.matches('.dialogBackdrop,.MuiModal-hidden')) return false;
        if (kind === 'toast' && node.matches('.toast-group,.toastContainer')) return node.childElementCount > 0;
        return getComputedStyle(node).display !== 'none';
    }
    let parts = null, scanDue = false, inTheWay = false;
    function scan() {
        scanDue = false;
        if (!begun || !document.body) return;
        const state = {open: false, input: false, why: ''}, watched = [];
        const look = (node, kind) => {
            if (!node.hasAttribute(WINDOW)) node.setAttribute(WINDOW, kind);
            watched.push(node);
            if (!isOpen(node, kind)) return;
            // Android renders into a separate surface above the WebView.
            // Forward the toast's text without handing the surface back.
            if (kind === 'toast' && window.tigerestAndroidApi)
                state.notice = String(node.textContent || '').trim().slice(0, 240);
            // On its way out, or only saying something: seen, but not in the way.
            const input = kind !== 'toast' && !node.matches('.is-leaving,.tg-leaving');
            if (!state.open || input || !state.input) state.why = kind;
            state.open = true; state.input ||= input;
        };
        for (const node of document.body.children) { const kind = kindOf(node); if (kind) look(node, kind); }
        for (const node of document.querySelectorAll('dialog[open],dialog.tg-leaving')) if (node.parentElement !== document.body) { look(node, 'dialog'); watched.push(node.parentElement); }
        parts.disconnect();
        for (const node of watched) {
            parts.observe(node, {childList: true, attributes: true, attributeFilter: ['class', 'hidden']});
            for (const box of node.matches('.dialogContainer') ? node.children : []) parts.observe(box, {attributes: true, attributeFilter: ['class']});
        }
        inTheWay = state.open && state.input;
        sendChanged('overlay', state);
    }
    // Before the next frame is drawn, or a new window would flash.
    function rescan() {
        if (scanDue) return;
        scanDue = true;
        queueMicrotask(scan);
    }

    // ---- under a native page ---------------------------------------------------------------
    // Hidden, not taken out: the page is still measured by its own scripts. The rule for
    // everything inside is for elements that set visibility themselves.
    // A window counts from the moment it is there, not only when scan() has marked it: what is hidden
    // cannot take the focus its script gives it, and Escape would go to the page below.
    const NAMED = WINDOWS.map(([selector]) => selector).join(',');
    const page = `html.${COVER} body > :not([${WINDOW}],${NAMED})`, inside = `:not([${WINDOW}], [${WINDOW}] *, dialog[open], dialog[open] *)`;
    const COVER_CSS = `
        html.${COVER}.${COVER}, html.${COVER}.${COVER} body { background: transparent !important; }
        ${page}, ${page} ${inside} { visibility: hidden !important; }
        html.${COVER} :is([${WINDOW}], body > :is(${NAMED}), dialog[open]) { visibility: visible; }`;
    let coverStyle = null;
    function cover(value, name) {
        const next = Boolean(value), changed = next !== on, before = coverPage;
        coverPage = next ? String(name || '') : '';
        if (coverPage !== before) anchors.clear();
        if (changed) {
            on = next;
            if (!coverStyle) {
                coverStyle = document.createElement('style');
                coverStyle.id = 'tigerest-native-cover';
                coverStyle.textContent = COVER_CSS;
                document.head.append(coverStyle);
            }
            coverStyle.disabled = !on;
            document.documentElement.classList.toggle(COVER, on);
            // A flight of the web page would only hold up the next click. 'resize' ends it where it leads.
            if (on) window.TigerestHomeTransitions?.cancel?.('resize');
        }
        emit('cover', {on, page: coverPage});
    }

    // ---- start ---------------------------------------------------------------------------
    function connect() {
        const {connectionManager, events, playbackManager, views} = services;
        for (const name of ['localusersignedin', 'localusersignedout']) events.on(connectionManager, name, () => setTimeout(followSession, 0));
        for (const [name, fn] of [['playbackrequest', onRequest], ['playbackstart', onStart], ['playbackstop', onStop], ['playbackcancelled', () => gaveUp(pending)]]) events.on(playbackManager, name, fn);
        if (services.userSettings) for (const name of ['change', 'load']) events.on(services.userSettings, name, () => refreshPrefs());
        if (views) {
            views.connect({before: info => { syncSession(); showView(info, 'before'); }, shown: arrived, holds});
            events.on(playbackManager, 'playbackerror', () => gaveUp(pending));
        } else {
            document.addEventListener('viewbeforeshow', onBeforeShow, true);
            document.addEventListener('viewshow', onShow, true);
            document.addEventListener('itemshow', onItemShow, true);
        }
        document.addEventListener('pointerdown', onPress, true);
        window.addEventListener('tigerest-accent', refreshPrefs);
        still?.addEventListener?.('change', refreshPrefs);
        window.jmpInfo?.settingsUpdate?.push?.(section => { if (['appearance', 'home', 'main'].includes(section)) { refreshPrefs(); refreshBar(); } });
        window.TigerestServer?.ready?.then?.(followSession);
        parts = new MutationObserver(rescan);
        new MutationObserver(rescan).observe(document.body, {childList: true});
        new MutationObserver(rescan).observe(document.body, {subtree: true, attributes: true, attributeFilter: ['open']});
        new MutationObserver(refreshView).observe(document.body, {attributes: true, attributeFilter: ['class']});
        // Emby's windows say these on themselves, without bubbling.
        for (const name of ['open', 'opened', 'closing', 'close', 'toggle']) document.addEventListener(name, rescan, true);
    }
    function begin() {
        if (begun || !epoch || !services) return;
        if (!document.body) { document.addEventListener('DOMContentLoaded', begin, {once: true}); return; }
        begun = true;
        connect();
        syncSession();
        refreshPrefs();
        refreshBar();
        scan();
        const info = services.viewManager.currentViewInfo?.();
        if (info?.view) {
            showView(info, 'shown');
            if (view?.name === 'item' && !view.waitingForType) readItem(view.itemId).then(item => { if (!kept.has(info.view)) holds(info.view, item); }, () => { /* itemshow brings it */ });
        }
    }
    let channel = null;
    async function attach() {
        const api = await window.apiPromise, native = channel = api?.nativePages, server = window.TigerestServer;
        if (typeof native?.attach !== 'function') return false;
        let kind = server?.kind || await server?.ready || '';
        // Jellyfin before 10.9 was never tried: it keeps its own pages. The version kept from the last visit may be an old one.
        if (kind === 'jellyfin') { await server.ready; if (!server.atLeast(10, 9)) kind = 'jellyfin-old'; }
        // The client holds its first picture back until it knows that no native page comes.
        if (kind !== 'emby' && kind !== 'jellyfin') { refusal = 'kind'; native.attach({protocol: PROTOCOL, kind, version: '', origin: location.origin, methods: []}, () => {}); return false; }
        native.requested.connect(run);
        native.cancelled.connect(cancelled);
        native.covering.connect((from, value, name) => {
            // Said inside attach(), a signal comes before the answer.
            if (from === epoch) cover(value, name); else early = {from, value, name};
        });
        api.player?.windowVisible?.connect?.(value => { video = Boolean(value); });
        const answer = await new Promise(resolve => native.attach({protocol: PROTOCOL, kind, version: String(server?.version || ''),
            origin: location.origin, methods: Object.keys(methods)}, resolve));
        if (!answer?.accepted) { refusal = String(answer?.reason || ''); console.info('Tigerest Theater: native pages are not used', refusal); return false; }
        host = native;
        epoch = answer.epoch;
        if (early?.from === epoch) cover(early.value, early.name);
        emit('attach');
        document.dispatchEvent(new Event('tigerest-native-pages'));
        begin();
        return true;
    }
    const attached = attach().catch(error => { warn('native pages not attached', error); return false; });
    // Whoever waits for the pages does not wait for ever; a shell that is still making them has a little longer.
    async function late() {
        await sleep(READY_MS);
        while (channel?.starting) await sleep(50);
        return enabled();
    }

    // Emby makes this one of its plugins (embycompat.js) and hands it the services; on Jellyfin jellyfinPages.js does.
    window._nativePagesPlugin = class {
        constructor(given) { services = given; begin(); }
    };
    window.TigerestNativePages = {
        enabled, refused: () => refusal, ready: Promise.race([attached, late()]), covering: () => on, active: () => on && !video && !inTheWay, page: () => coverPage,
        send, methods, ui, fault, browse, stepBack, on: listen, session: () => session, view: () => view, folders, items,
        imageUrl: (id, type, tag, width) => { const api = client(); return api && id ? pictureOf(api, id, type, tag, width) : ''; },
        imageTemplate: type => { const api = client(); return api ? templateOf(api, type) : ''; },
        anchor: name => anchors.get(name) || null, refreshBar, refreshView, refreshPrefs
    };
}());
