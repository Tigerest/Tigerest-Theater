// A poster wall without a client: the library of one file, a store that builds the real index from it, and the
// real NativeWall of native/wallModel.js. tests/test_wall_model.js drives it, and make.cjs puts it into
// answers.js for the preview of the native pages, which runs in Qt's script engine: no async functions, no
// object spread, no timers. See make.cjs for what the preview calls.
//
// data: {now, offset (minutes east of UTC), library (as animeIndex.js assembles it), works, schedule, template}
function makeWall(data) {
    const A = window.TigerestAnimeIndex, M = window.TigerestWallModel, sent = [], calls = [], listeners = [];
    const later = value => ({then: done => { const next = done(value); return next && next.then ? next : later(next); }, catch: () => later(value)});
    const local = ms => {
        const at = new Date(ms + data.offset * 60000);
        return {year: at.getUTCFullYear(), month: at.getUTCMonth() + 1, date: at.getUTCDate(), hours: at.getUTCHours(), minutes: at.getUTCMinutes(), weekday: at.getUTCDay()};
    };
    const world = {data, sent, calls, now: data.now, works: data.works, shelf: null, wall: null, answers: {}};
    const pictures = {};
    for (const item of data.schedule ? data.schedule.items : []) if (item.image) pictures[String(item.subject)] = item.image;
    const api = {
        serverId: () => 'sample', getCurrentUserId: () => 'viewer', getCurrentUser: () => later({}),
        getImageUrl: (id, options) => data.template.replace('{id}', id).replace('{tag}', options.tag).replace('{width}', options.maxWidth),
        getItem: (user, id) => later({Id: id, Name: data.library.name, Overview: '<p>这是服务器上的简介，第三方资料没有的时候用它。</p>', UserData: {PlaybackPositionTicks: 0}}),
    };
    const shelf = world.shelf = {
        key: 'sample|viewer|' + data.library.id, library: data.library, rows: true, hidden: data.library.hidden || {}, index: null, complete: false, failed: false, error: '', busy: false,
        on(fn) { listeners.push(fn); return () => { const at = listeners.indexOf(fn); if (at >= 0) listeners.splice(at, 1); }; },
        emit() { for (const fn of listeners.slice()) fn(shelf); },
        live: () => true,
        // stage: full, part (the episodes are still being read), broken (they could not be), plain (the backend knows
        // nothing of it), empty, loading, failed (nothing could be read).
        stage(name) {
            shelf.works = name === 'plain' ? null : world.works;
            shelf.complete = !['part', 'broken', 'loading', 'failed'].includes(name);
            shelf.failed = name === 'broken' || name === 'failed';
            shelf.error = shelf.failed ? '服务器没有回应' : '';
            shelf.empty = name === 'empty';
            shelf.index = null;
            if (name === 'loading' || name === 'failed') shelf.emit(); else shelf.rebuild();
        },
        rebuild() {
            const library = Object.assign({}, shelf.library, {complete: shelf.complete}, shelf.empty ? {series: [], movies: []} : {});
            shelf.index = A.build(library, shelf.works, A.clockAt(world.now, local));
            shelf.emit();
        },
        refresh(force) { calls.push(['refresh', Boolean(force)]); return later(); },
        retry() { calls.push(['retry']); shelf.stage('full'); },
        episodeId: (id, season, number) => id + '-' + season + '-' + number,
    };
    A.instance = {now: () => world.now, local, enabled: () => true, metadata: () => true, open: () => shelf, schedule: () => later(data.schedule), worksFor: () => shelf.works, imageUrl: id => pictures[String(id)] || ''};
    const services = {manager: {currentApiClient: () => api}, router: {showItem: item => { calls.push(['showItem', item.Id]); }}, playback: {}, original: {getRouteUrl: () => '/original'}};
    const watch = id => {
        const own = (shelf.library.series || shelf.library.movies || []).find(one => one.id === id);
        if (!own) return;
        for (const season of own.seasons || []) for (const episode of season.eps) episode[3] = 1;
        own.ud = Object.assign({}, own.ud, {played: 1, unplayed: 0});
        shelf.rebuild();
    };
    world.answers = {
        menu: args => ({commands: [['play', '播放', ''], ['markplayed', '标记为已看', ''], ['favorite', '加入收藏', ''], ['edit', '编辑元数据', ''], ['editimages', '编辑图像', ''], ['refresh', '刷新元数据', '']]
            .map((one, at) => ({id: one[0], name: one[1], icon: one[2], divider: at === 0})), item: {Id: args.id}}),
        menuRun: args => { if (args.command === 'markplayed') watch(args.id); return {command: args.command, updated: true}; },
        play: () => ({accepted: true}), open: () => ({seq: 1, moved: true}), back: () => ({handled: true}), ui: () => ({opened: true}),
    };
    const hooks = {
        send: (name, message) => { sent.push({topic: 'wall.' + name, data: JSON.parse(JSON.stringify(message))}); },
        call: (method, args) => { calls.push([method, args]); return later(world.answers[method](args)); },
        template: () => data.template, show: on => { calls.push(['show', on]); }, turned: () => { calls.push(['turned']); },
    };
    const model = new M.WallModel(() => services);
    const wall = world.wall = new M.NativeWall(model, hooks);
    M.names.set(data.library.id, data.library.name);
    // options: {page, back, stage}
    world.open = (options = {}) => {
        shelf.stage(options.stage || 'full');
        wall.resume({parentId: data.library.id, type: data.library.type, page: options.page}, {back: Boolean(options.back)});
        if (!options.quiet) model.answer = data.schedule;
        return world.take();
    };
    world.take = () => sent.splice(0);

    // The bridge's own word of which page this is.
    let views = 0, away = false;
    const view = back => ({topic: 'view', data: {seq: ++views, name: wall.state.page, phase: 'shown', path: '/plugins/tigerest-anime-wall/wall.html', params: {parentId: data.library.id, type: data.library.type},
        isBack: Boolean(back), isRestored: false, viewId: 1, itemId: '', itemType: '', from: null}});
    world.start = options => { const messages = world.open(options); return [view(options && options.back)].concat(messages); };

    // What the preview calls. The answer has what was sent with it in messages; a failure is {error: {code, message}}.
    world.answer = (method, args = {}) => {
        const name = String(method).replace(/^wall[.]/, ''), page = wall.state.page;
        let out = {};
        // Back from a work that was opened here is the router's: this page once more, as it was.
        if (method === 'back' && away) { away = false; return {messages: [view(true)]}; }
        away = away && name !== 'ready' || name === 'open';
        try {
            if (name === 'preview.stage') shelf.stage(args.name);
            else if (name === 'preview.open') { wall.pause(); world.take(); return {messages: world.start(args)}; }
            else if (name === 'preview.pause') wall.pause();
            else if (name === 'preview.resume') wall.resume({parentId: data.library.id, type: data.library.type}, {refresh: false});
            else if (name === 'preview.reveal') wall.reveal(args.id);
            // Back from a work that was not opened here: the cards say where to stand, no place is known.
            else if (name === 'preview.back') { wall.focus = args.id; wall.top = null; wall.view('back'); }
            else if (name === 'preview.later') { world.now += (args.hours || 24) * 3600000; wall.model.turned(); }
            else if (world.answers[name] && name !== 'back' || name === 'host') out = world.answers[name === 'host' ? 'ui' : name](args);
            else if (name === 'menuCommand') out = world.answers.menuRun(args);
            else out = wall.handle(name, args) || {};
            if (out.then) out = {};
        } catch (error) { out = {error: {code: error.code || 'failed', message: String(error.message || error)}}; }
        const messages = world.take();
        if (wall.state.page !== page) messages.push(view(false));
        return Object.assign({}, out, {messages});
    };
    return world;
}
