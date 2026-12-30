// The page's half of the bridge to the native pages (native/nativePages.js), with fakes for Emby, the
// web channel and the few parts of the DOM it reads.
const test = require('node:test'), assert = require('node:assert/strict'), fs = require('node:fs'), vm = require('node:vm');
const read = name => fs.readFileSync(__dirname + '/../native/' + name, 'utf8');
const wait = (ms = 0) => new Promise(resolve => setTimeout(resolve, ms));

const camel = name => name.replace(/^data-/, '').replace(/-(\w)/g, (all, letter) => letter.toUpperCase());
function simple(node, part) {
    const [, tag, rest] = /^([\w-]*)(.*)$/.exec(part);
    if (tag && node.localName !== tag) return false;
    return [...rest.matchAll(/#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:="([^"]*)")?\]/g)].every(([, id, name, attribute, wanted]) =>
        id ? node.id === id : name ? node.classList.contains(name) : node.hasAttribute(attribute) && (wanted === undefined || node.getAttribute(attribute) === wanted));
}
const matches = (node, selector) => selector.split(',').some(one => { const parts = one.trim().split(/\s+/); return simple(node, parts.at(-1)) && parts.slice(0, -1).every(part => { for (let up = node.parentElement; up; up = up.parentElement) if (simple(up, part)) return true; return false; }); });
class Element {
    constructor(tag = 'div', {id = '', className = '', ...attributes} = {}) {
        const names = new Set(className.split(' ').filter(Boolean));
        Object.assign(this, {localName: tag, id, children: [], parentElement: null, style: {cssText: ''}, attributes: new Map(Object.entries(attributes)), open: false, hidden: false, dataset: {}});
        this.classList = {contains: name => names.has(name), add: name => names.add(name), remove: name => names.delete(name), toggle: (name, on) => { if (on) names.add(name); else names.delete(name); }};
    }
    get isConnected() { for (let node = this; node; node = node.parentElement) if (node.root) return true; return false; }
    get childElementCount() { return this.children.length; }
    hasAttribute(name) { return name === 'open' ? this.open : this.attributes.has(name); }
    getAttribute(name) { return this.attributes.get(name) ?? null; }
    setAttribute(name, value) { this.attributes.set(name, String(value)); this.dataset[camel(name)] = String(value); }
    append(...nodes) { for (const node of nodes) { node.parentElement = this; this.children.push(node); } }
    remove() { const {parentElement} = this; if (parentElement) parentElement.children = parentElement.children.filter(node => node !== this); this.parentElement = null; }
    matches(selector) { return matches(this, selector); }
    closest(selector) { for (let node = this; node; node = node.parentElement) if (node.matches(selector)) return node; return null; }
    contains(node) { for (; node; node = node.parentElement) if (node === this) return true; return false; }
    querySelectorAll(selector) {
        if (selector.includes(':scope >')) return this.children.filter(node => matches(node, selector.replaceAll(':scope > ', '')));
        selector = selector.replace(':not(.hide)', '');
        const all = node => node.children.flatMap(child => [child, ...all(child)]);
        return all(this).filter(node => matches(node, selector));
    }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
    getBoundingClientRect() { const {left = 0, top = 0, width = 10, height = 10} = this.box || {}; return {left, top, width, height, x: left, y: top}; }
    click() { this.clicked = (this.clicked || 0) + 1; }
}

// answer: what the native side says to attach. kind: the server. native: false = a client without native pages.
function setup({kind = 'emby', version = '4.9.3', native = true, answer = {accepted: true, epoch: 7}, settings = {}, home = true, early = false} = {}) {
    const listeners = {}, published = [], answers = [], calls = [], timers = new Set();
    const signal = () => { const list = []; return {connect: fn => list.push(fn), emit: (...args) => list.slice().forEach(fn => fn(...args)), list}; };
    const bridge = {requested: signal(), cancelled: signal(), covering: signal(), attached: 0,
        attach(info, done) { this.attached++; this.info = info; if (early) this.covering.emit(answer.epoch, true, 'home'); setTimeout(() => done(answer), 0); },
        publish: (epoch, topic, json) => published.push({epoch, topic, data: JSON.parse(json)}),
        answer: (epoch, id, ok, json) => answers.push({epoch, id, ok, data: JSON.parse(json)})};
    const documentElement = new Element('html'), head = new Element('head'), body = new Element('body');
    documentElement.root = true; documentElement.append(head, body);
    const observers = [], document = {documentElement, head, body, addEventListener: (type, fn) => (listeners[type] ||= []).push(fn), createElement: tag => new Element(tag),
        dispatchEvent: event => { calls.push(['event', event.type]); (listeners[event.type] || []).forEach(fn => fn(event)); },
        querySelector: selector => documentElement.querySelector(selector), querySelectorAll: selector => documentElement.querySelectorAll(selector), getElementById: id => documentElement.querySelector('#' + id)};
    const events = {on: (target, name, fn) => ((target.on ||= {})[name] ||= []).push(fn), off: (target, name, fn) => { target.on[name] = target.on[name].filter(one => one !== fn); }};
    const fire = (target, name, ...args) => (target.on?.[name] || []).forEach(fn => fn({type: name}, ...args));
    const items = {film: {Id: 'film', Type: 'Movie', Name: '片子', MediaType: 'Video', Path: '/secret/film.mkv', MediaSources: [{Path: '/secret'}], UserData: {Played: false}},
        show: {Id: 'show', Type: 'Series', Name: '番'}, episode: {Id: 'episode', Type: 'Episode', SeriesId: 'show', MediaType: 'Video'}};
    const account = {user: 'u1', server: 's1', loggedIn: true}, history = [], info = {current: null};
    const api = {account, getCurrentUserId: () => account.user, serverId: () => account.server, serverAddress: () => 'http://server', isLoggedIn: () => account.loggedIn, serverInfo: () => ({Name: '服务器'}),
        getItem: async (user, id) => { calls.push(['getItem', id]); if (!items[id]) throw Object.assign(new Error('http://server/secret'), {name: 'HttpError', status: 404}); return JSON.parse(JSON.stringify(items[id])); },
        getCurrentUser: async () => ({Id: account.user, Name: '小满', PrimaryImageTag: 'face'}), getUserImageUrl: (id, o) => `http://server/Users/${id}/Images/${o.type}?tag=${o.tag}`, getImageUrl: (id, o) => `http://server/Items/${id}/Images/${o.type}?tag=${o.tag || ''}&maxWidth=${o.maxWidth}&format=${o.format}&ratio=${o.adjustForPixelRatio}`,
        markPlayed: async (user, ids) => { calls.push(['markPlayed', user, ids]); items[ids[0]].UserData = {Played: true, PlayCount: 1}; },
        updateFavoriteStatus: async (user, ids, on) => calls.push(['favorite', ids, on])};
    // A page of Emby: comes with both events, as the view manager fires them.
    const turn = (path, params = {}, more = {}) => {
        const view = more.view || new Element('div', {className: 'view'}); if (!view.parentElement) body.append(view);
        const detail = {path: path.split('?')[0], contextPath: path, params, view, ...more};
        for (const fn of listeners.viewbeforeshow || []) fn({target: view, detail});
        info.current = detail; c.location.hash = '#!' + path;
        for (const fn of listeners.viewshow || []) fn({target: view, detail});
        return view;
    };
    const go = (path, params, more) => { history.push([path, params]); turn(path, params, more); };
    const pop = () => { history.pop(); const last = history.at(-1); if (last) turn(...last, {isBack: true}); };
    const router = {showItem: async item => { calls.push(['showItem', item.Id, item.ServerId]); go('/item?id=' + item.Id, {id: item.Id}); }, show: async path => { calls.push(['show', path]); go(path, Object.fromEntries(new URLSearchParams(path.split('?')[1] || ''))); },
        back: () => { calls.push(['back']); pop(); }, goHome: () => { calls.push(['goHome']); go('/home'); }, canGoBack: () => history.length > 1,
        getRouteUrl: item => '/' + item.Type.toLowerCase() + '?parentId=' + item.Id + '&serverId=' + item.ServerId, showUserMenu: async () => calls.push(['userMenu'])};
    const pageJs = {replace: async path => { calls.push(['replace', path]); history.pop(); go(path, Object.fromEntries(new URLSearchParams(path.split('?')[1] || ''))); }, back: () => router.back()};
    const playbackManager = {plays: [], play: async options => { playbackManager.plays.push(JSON.parse(JSON.stringify(options))); if (playbackManager.fails) throw new Error('no'); if (playbackManager.hangs) await new Promise(() => {}); }, getCurrentPlayer: () => null};
    const services = {connectionManager: {currentApiClient: () => account.user ? api : null}, events, appRouter: router, playbackManager, viewManager: {currentViewInfo: () => info.current || {}}, userSettings: {enableLogoAsTitle: () => true}};
    const c = {console: {...console, info() {}, warn(...args) { calls.push(['warn', args.join(' ')]); }}, document, location: {protocol: 'https:', origin: 'https://server', hash: ''}, history: {back: () => { calls.push(['history.back']); pop(); }}, URL, URLSearchParams, AbortController, performance, Date, Promise, JSON, innerWidth: 1000, innerHeight: 600,
        setTimeout: (fn, ms, ...args) => { const timer = setTimeout(() => { timers.delete(timer); fn(...args); }, ms); timers.add(timer); return timer; }, clearTimeout, setInterval, clearInterval, queueMicrotask, addEventListener() {}, removeEventListener() {},
        Event: class { constructor(type) { this.type = type; } }, getComputedStyle: node => ({display: node.style.display || 'block'}), localStorage: {getItem: () => null, setItem() {}},
        MutationObserver: class { constructor(fn) { this.fn = fn; observers.push(this); } observe() {} disconnect() {} }, matchMedia: () => ({matches: false, addEventListener() {}}),
        TigerestServer: {kind, version, atLeast: (major, minor = 0) => { const [a, b] = version.split('.').map(Number); return a > major || a === major && b >= minor; }, ready: Promise.resolve(kind), identity: {name: '客厅'}}, jmpInfo: {settings, settingsUpdate: []},
        apiPromise: Promise.resolve({...(native && {nativePages: bridge}), player: {windowVisible: signal()}, input: {hostInput: signal()}}), Emby: {importModule: async path => c.modules?.[path]}};
    c.window = c.top = c;
    if (home) { vm.runInNewContext(read('homeMotion.js'), c); }
    vm.runInNewContext(read('nativePages.js'), c);
    const pages = c.TigerestNativePages, s = {c, pages, bridge, published, answers, calls, items, api, account, history, services, events, fire, router, playbackManager, body, documentElement, listeners, observers, turn, go, info, pageJs,
        start: async () => { if (home) c.TigerestHomeMotion.attach({router, pageJs, manager: services.connectionManager, viewManager: services.viewManager}); new c._nativePagesPlugin(services); await wait(5); return s; },
        sent: topic => published.filter(one => one.topic === topic).map(one => one.data), last: topic => published.filter(one => one.topic === topic).at(-1)?.data,
        ask: async (name, args = {}, id = 'n' + answers.length) => { bridge.requested.emit(7, id, name, JSON.stringify(args)); for (let turns = 0; turns < 300; turns++) { const found = answers.find(one => one.id === id); if (found) return found; await wait(5); } throw new Error('no answer to ' + name); },
        put: (tag, options) => { const node = new Element(tag, options); body.append(node); s.look(); return node; }, look: () => observers.forEach(one => one.fn([])),
        end: () => timers.forEach(clearTimeout)};
    return s;
}
const made = async options => { const s = setup(options); await wait(5); await s.start(); return s; };

test('without the native side nothing happens, and an unknown server only says what it is', async () => {
    for (const options of [{native: false}, {kind: 'plex'}, {kind: 'jellyfin', version: '10.8.13', says: 'jellyfin-old'}]) {
        const s = setup(options);
        assert.equal(s.pages.enabled(), false); assert.equal(s.pages.covering(), false); assert.equal(s.pages.active(), false);
        assert.equal(await s.pages.ready, false);
        new s.c._nativePagesPlugin(s.services); s.go('/home'); await wait(5);
        assert.deepEqual([s.bridge.attached, s.bridge.info?.kind], options.kind ? [1, options.says || options.kind] : [0, undefined]); assert.deepEqual(s.published, []);
        assert.deepEqual(Object.keys(s.listeners), []); assert.equal(s.observers.length, 0); assert.equal(s.services.connectionManager.on, undefined);
        assert.equal(s.documentElement.querySelector('#tigerest-native-cover'), null);
        assert.equal(s.pages.send('view', {}), false);
        s.pages.refreshBar(); s.pages.refreshPrefs(); s.pages.refreshView(); await wait(5); assert.deepEqual(s.published, []);
        s.end();
    }
});
test('a page the native side refuses stays as it is', async () => {
    const s = await made({answer: {accepted: false, epoch: 0, reason: 'off'}});
    assert.equal(s.bridge.attached, 1); assert.equal(await s.pages.ready, false); assert.equal(s.pages.enabled(), false);
    assert.equal(s.pages.refused(), 'off', 'the settings tell why');
    s.go('/home'); await wait(5); assert.deepEqual(s.published, []); s.end();
});
test('attach tells who the page is and what it can do; the state follows with the epoch', async () => {
    const s = setup(); s.pages.methods['home.play'] = async () => 1;
    let told = 0; s.pages.on('attach', () => told++);
    await wait(5);
    const {methods, ...who} = JSON.parse(JSON.stringify(s.bridge.info));
    assert.deepEqual(who, {protocol: 1, kind: 'emby', version: '4.9.3', origin: 'https://server'});
    for (const name of ['play', 'queue', 'trailer', 'sources', 'open', 'back', 'ui', 'menu', 'menuRun', 'setPlayed', 'setFavorite', 'hideFromResume', 'download', 'anchors', 'home.play']) assert.ok(methods.includes(name), name);
    assert.equal(await s.pages.ready, true); assert.equal(told, 1); assert.ok(s.calls.some(([name, type]) => name === 'event' && type === 'tigerest-native-pages'));
    assert.deepEqual(s.published, [], 'nothing before Emby has handed over its services');
    s.go('/home'); await s.start();
    assert.ok(s.published.every(one => one.epoch === 7));
    const session = s.last('session');
    assert.equal(session.key, 'http://server|s1|u1'); assert.equal(session.signedIn, true); assert.equal(session.serverName, '客厅');
    assert.deepEqual([session.userName, session.avatar], ['小满', 'http://server/Users/u1/Images/Primary?tag=face']);
    assert.equal(session.images.template, 'http://server/Items/{id}/Images/Primary?tag={tag}&maxWidth={width}&format=jpg&ratio=false');
    assert.deepEqual([s.last('view').name, s.last('view').phase], ['home', 'shown']);
    assert.equal(s.last('prefs').motion, 'full'); assert.equal(s.last('prefs').enableLogoAsTitle, true); assert.equal(s.last('prefs').hideEpisodeSpoilerInfo, true, 'kept secret until Emby has answered');
    assert.deepEqual(s.last('overlay'), {open: false, input: false, why: ''}); assert.ok(s.last('bar'));
    assert.equal(s.last('prefs').layout, 'desktop'); s.documentElement.classList.add('layout-tv'); s.pages.refreshPrefs(); assert.equal(s.last('prefs').layout, 'tv', 'the layout Emby shows');
    s.end();
});
test('pictures: what was asked for, no token, a logo keeps its transparency', async () => {
    const s = await made();
    assert.equal(s.pages.imageUrl('a', 'Backdrop', 't', 1920.4), 'http://server/Items/a/Images/Backdrop?tag=t&maxWidth=1920&format=jpg&ratio=false');
    assert.match(s.pages.imageUrl('a', 'Logo', 't', 400), /format=png/); s.end();
});
test('requests of another epoch are left alone; errors carry a code and no address', async () => {
    const s = await made(); let ran = 0;
    s.pages.methods.count = async () => { ran++; return {ran}; };
    s.bridge.requested.emit(6, 'old', 'count', '{}'); await wait(5); assert.equal(ran, 0);
    assert.deepEqual((await s.ask('count')).data, {ran: 1});
    assert.deepEqual(await s.ask('nothing', {}, 'x').then(({ok, data}) => [ok, data.code]), [false, 'unavailable']);
    s.bridge.requested.emit(7, 'bad', 'count', '{'); await wait(5); assert.equal(s.answers.at(-1).data.code, 'invalid');
    const missing = await s.ask('sources', {id: 'none'}); assert.equal(missing.ok, false); assert.equal(missing.data.code, 'failed'); assert.equal(missing.data.message, 'HttpError 404');
    s.pages.methods.own = async () => { throw s.pages.fault('busy', 'later'); }; assert.deepEqual((await s.ask('own')).data, {code: 'busy', message: 'later'});
    // Cancelled: the signal is told, nobody is answered.
    let aborted = false; s.pages.methods.slow = (args, signal) => new Promise((resolve, reject) => signal.addEventListener('abort', () => { aborted = true; reject(new Error('stopped')); }));
    s.bridge.requested.emit(7, 'slow', 'slow', '{}'); s.bridge.cancelled.emit(7, 'slow'); await wait(5);
    assert.equal(aborted, true); assert.ok(!s.answers.some(one => one.id === 'slow'));
    // Another user meanwhile: what was read is not theirs.
    let release; s.pages.methods.late = () => new Promise(resolve => { release = resolve; });
    s.bridge.requested.emit(7, 'late', 'late', '{}'); await wait(); s.account.user = 'u2'; s.go('/home'); release({private: 1}); await wait(5);
    assert.equal(s.answers.find(one => one.id === 'late').data.code, 'signed-out'); s.end();
});
test('another account: the session goes first, then everything that belonged to the one before is said again', async () => {
    const s = await made(); s.go('/home'); await wait(5); s.published.length = 0;
    s.account.user = 'u2'; s.fire(s.services.connectionManager, 'localusersignedin'); await wait(10);
    assert.equal(s.published[0].topic, 'session'); assert.deepEqual([...new Set(s.published.map(one => one.topic))].sort(), ['bar', 'overlay', 'session', 'view']);
    s.published.length = 0; s.account.user = ''; s.fire(s.services.connectionManager, 'localusersignedout'); await wait(10);
    assert.equal(s.last('session').signedIn, false); assert.equal(s.last('session').key, ''); assert.equal(s.last('view').name, 'login');
    assert.equal((await s.ask('play', {id: 'film'})).data.code, 'signed-out'); s.end();
});
test('views: both phases of a visit, dialogs left out, the item of the page without its files', async () => {
    const s = await made(); s.go('/home'); const at = s.last('view').seq;
    s.go('/dialog', {asDialog: 'true'}); assert.equal(s.last('view').seq, at);
    const view = s.turn('/item?id=film', {id: 'film', serverId: 's1'}), [before, shown] = s.sent('view').slice(-2);
    assert.deepEqual([before.name, before.phase, before.itemId, before.from], ['item', 'before', 'film', null]); assert.deepEqual([shown.phase, shown.seq, shown.viewId], ['shown', before.seq, before.viewId]);
    for (const fn of s.listeners.itemshow) fn({target: view, detail: {item: {...s.items.film}}});
    assert.equal(s.last('item').item.Name, '片子'); assert.equal(s.last('item').viewId, before.viewId); assert.ok(!JSON.stringify(s.last('item')).includes('secret'));
    // Back on the same page Emby says nothing: the item is sent again and read once more.
    s.go('/home'); s.items.film.Name = '新名字'; s.turn('/item?id=film', {id: 'film'}, {view, isBack: true}); await wait(10);
    assert.deepEqual(s.sent('item').map(one => one.item.Name), ['片子', '片子', '新名字']); assert.equal(s.last('view').isBack, true); s.end();
});
test('a work nobody has told of: its view is said once more when its kind is known', async () => {
    const s = await made(), told = () => s.sent('view').slice(-3).map(one => [one.phase, one.itemType, one.seq]);
    s.go('/list/list.html?type=search', {type: 'search'}); const view = s.turn('/item?id=film', {id: 'film'}), {seq} = s.last('view');
    const itemshow = (target, item) => { for (const fn of s.listeners.itemshow) fn({target, detail: {item: {...item}}}); };
    itemshow(view, s.items.film);
    assert.deepEqual(told(), [['before', undefined, seq], ['shown', undefined, seq], ['shown', 'Movie', seq]]);
    assert.deepEqual(s.published.slice(-2).map(one => one.topic), ['view', 'item']);
    // Known from now on: nothing is said twice.
    const count = s.sent('view').length; itemshow(view, s.items.film); assert.equal(s.sent('view').length, count);
    s.go('/home'); s.go('/item?id=film', {id: 'film'}); assert.deepEqual(told().slice(1), [['before', 'Movie', seq + 2], ['shown', 'Movie', seq + 2]]);
    // A page that has been left meanwhile is not on show.
    const left = s.turn('/item?id=show', {id: 'show'}); s.go('/home'); itemshow(left, s.items.show); assert.equal(s.last('view').name, 'home'); s.end();
    // A document that starts on a work: Emby may have shown it before the bridge listens.
    const anew = setup(); await wait(5); anew.turn('/item?id=episode', {id: 'episode'}); await anew.start(); await wait(5);
    assert.deepEqual(anew.sent('view').map(one => [one.phase, one.itemType]), [['shown', undefined], ['shown', 'Episode']]); assert.equal(anew.last('item').item.Id, 'episode'); anew.end();
});
test('an item without itemshow resolves its type or stays in the native browser', async t => {
    const s = await made(); t.after(s.end);
    s.items.untyped = {Id: 'untyped'};
    for (const [id, type] of [['film', 'Movie'], ['untyped', 'Unknown'], ['missing', 'Unknown']]) {
        const node = s.turn('/item', {id}), shown = s.last('view');
        assert.equal(shown.waitingForType, true);
        await wait(5);
        const resolved = s.last('view');
        assert.deepEqual([resolved.seq, resolved.phase, resolved.itemType, resolved.waitingForType], [shown.seq, 'shown', type, undefined]);
        if (id === 'missing') {
            for (const fn of s.listeners.itemshow) fn({target: node, detail: {item: {Id: id, Type: 'Series'}}});
            assert.equal(s.last('view').itemType, 'Series', 'late metadata upgrades the fallback');
        }
    }
    let finish;
    s.api.getItem = () => new Promise(resolve => { finish = resolve; });
    s.go('/item', {id: 'left'}); await wait();
    s.go('/home');
    finish({Id: 'left', Type: 'Movie'}); await wait();
    assert.equal(s.last('view').name, 'home');
    assert.equal(s.pages.items.get('left'), null);
    const later = s.c.setTimeout;
    s.c.setTimeout = (fn, ms) => later(fn, ms === 1500 ? 0 : ms);
    s.go('/item', {id: 'slow'}); await wait(5);
    assert.equal(s.last('view').itemType, 'Unknown');
    finish({Id: 'slow', Type: 'Movie'}); await wait();
    assert.equal(s.last('view').itemType, 'Movie');
});
test('the card that was pressed on a web page goes along once', async () => {
    const s = await made(), card = new Element('div', {className: 'card'}), image = new Element('img'); card.append(image); image.box = {left: 10, top: 20, width: 100, height: 150}; image.currentSrc = 'http://server/a.jpg'; s.body.append(card);
    for (const fn of s.listeners.pointerdown) fn({button: 0, target: image});
    s.go('/item?id=film', {id: 'film'}); const [first] = s.sent('view').slice(-2);
    assert.deepEqual({...first.from.rect}, {x: 10, y: 20, w: 100, h: 150}); s.go('/home'); assert.equal(s.sent('view').at(-2).from, null); s.end();
});
test('play: one id for Emby\'s own queue, resume without a position, start, ticks, tracks', async () => {
    const s = await made(), plays = s.playbackManager.plays, ask = args => s.ask('play', args);
    assert.deepEqual((await ask({id: 'film'})).data, {accepted: true}); await wait(); assert.deepEqual(plays[0], {ids: ['film'], serverId: 's1', fullscreen: true}, 'Emby continues with its own rewind');
    await ask({id: 'film', position: 0}); await wait(); assert.equal('startPositionTicks' in plays[1], false);
    await ask({id: 'film', position: 'start'}); await wait(); assert.equal(plays[2].startPositionTicks, 0);
    await ask({id: 'film', position: 5e9, mediaSourceId: 'm', audio: 2, subtitle: -1, shuffle: true}); await wait();
    assert.deepEqual(plays[3], {ids: ['film'], serverId: 's1', fullscreen: true, startPositionTicks: 5e9, mediaSourceId: 'm', audioStreamIndex: 2, subtitleStreamIndex: -1, shuffle: true});
    await ask({ids: ['a', 'b', 'c'], startIndex: 1}); await wait(); assert.deepEqual([plays[4].ids, plays[4].startIndex], [['a', 'b', 'c'], 1]);
    for (const bad of [{}, {id: 'film', position: 'middle'}, {ids: []}]) assert.equal((await ask(bad)).data.code, 'invalid'); assert.equal(plays.length, 5); s.end();
});
test('a message that is too large is dropped; the works of a very large library are not', async () => {
    const s = await made(), text = 'x'.repeat(2100000);
    assert.equal(s.pages.send('work.open', {text}), false); assert.equal(s.last('work.open'), undefined);
    assert.equal(s.pages.send('wall.works', {text}), true); assert.equal(s.last('wall.works').text.length, text.length);
    assert.equal(s.pages.send('wall.works', {text: 'x'.repeat(16000000)}), false); s.end();
});

test('play: a reader is always told where to begin', async t => {
    const s = await made(); t.after(s.end);
    let ticks = 7e6;
    s.api.getItem = async (user, id) => ({Id: id, Type: 'Book', MediaType: 'Book', UserData: {PlaybackPositionTicks: ticks}});
    const began = async (args = {}) => { assert.equal((await s.ask('play', {id: 'book', reads: true, ...args})).ok, true); await wait(); return s.playbackManager.plays.at(-1).startPositionTicks; };
    assert.equal(await began(), 7e6);
    assert.equal(await began({position: 'start'}), 0);
    ticks = undefined;
    assert.equal(await began(), 0);
    s.api.getItem = async () => { throw Error('gone'); };
    assert.equal(await began(), 0);
});

test('play: a page model hears that Emby could not start it, for what is done instead', async () => {
    const s = await made(), manager = s.playbackManager, {signal} = new AbortController(); let instead = 0, error = null, after = null;
    // As Emby 4.9 does it: the event comes before every failure, and says nothing of the reason.
    manager.play = async () => { await after?.(); if (error) { s.fire(manager, 'playbackcancelled'); throw error; } };
    const play = async () => { instead = 0; assert.equal((await s.pages.methods.play({id: 'film'}, signal, () => { instead++; })).accepted, true); await wait(5); return [instead, s.last('playback').phase]; };
    assert.deepEqual(await play(), [0, 'requested']);
    error = {errorCode: 'NoCompatibleStream'}; assert.deepEqual(await play(), [1, 'cancelled']);
    error = new Error('502'); assert.deepEqual(await play(), [1, 'cancelled']);
    error = {errorCode: 'intercept-cancel'}; assert.deepEqual(await play(), [0, 'cancelled'], 'given up on purpose');
    error = new Error('502'); let once = false;
    after = async () => { if (once) return; once = true; s.fire(manager, 'playbackcancelled'); await s.ask('play', {id: 'episode'}); };
    await play(); assert.equal(instead, 0, 'something else was asked for since');
    s.end();
});

test('playback: requested at once, cancelled when it did not start, theme songs left out', async () => {
    const s = await made(), phases = () => s.sent('playback').map(one => one.phase), player = {}, manager = s.playbackManager;
    await s.ask('play', {id: 'film'}); assert.deepEqual([s.last('playback').phase, s.last('playback').itemId], ['requested', 'film']);
    s.fire(manager, 'playbackrequest', player, {NowPlayingItem: s.items.film}); assert.deepEqual(phases(), ['requested'], 'asked for once');
    s.fire(manager, 'playbackstart', player, {NowPlayingItem: s.items.film}); s.fire(manager, 'playbackstop', {player, state: {NowPlayingItem: s.items.film}, nextMediaType: 'Video'});
    assert.deepEqual(phases(), ['requested', 'started', 'stopped']); assert.equal(s.last('playback').next, true);
    manager.fails = true; await s.ask('play', {id: 'film'}); await wait(5); assert.deepEqual(phases().slice(3), ['requested', 'cancelled']); manager.fails = false;
    await s.ask('play', {id: 'film'}); s.fire(manager, 'playbackcancelled'); assert.equal(phases().at(-1), 'cancelled');
    // The film was refused and the viewer declined another try: Emby says that it stopped, play() never answers.
    let from = phases().length; manager.hangs = true; await s.ask('play', {id: 'film'}); s.fire(manager, 'playbackrequest', player, {NowPlayingItem: s.items.film}); s.fire(manager, 'playbackstop', {player, state: {NowPlayingItem: s.items.film}});
    assert.deepEqual(phases().slice(from), ['requested', 'cancelled', 'stopped']); assert.equal('requested' in s.sent('playback').at(-2), false);
    // Pressed on one that is slow to start, then on another: the stop of the first says nothing about the second.
    from = phases().length; await s.ask('play', {id: 'film'}); s.fire(manager, 'playbackrequest', player, {NowPlayingItem: s.items.film});
    for (const second of ['episode', 'film']) { await s.ask('play', {id: second}); s.fire(manager, 'playbackstop', {player, state: {NowPlayingItem: s.items.film}}); }
    assert.deepEqual(phases().slice(from), ['requested', 'requested', 'stopped', 'requested', 'stopped']); s.fire(manager, 'playbackcancelled'); manager.hangs = false;
    // One that plays goes on to another: that is not given up.
    s.fire(manager, 'playbackstart', player, {NowPlayingItem: s.items.film}); from = phases().length; await s.ask('play', {id: 'episode'}); s.fire(manager, 'playbackstop', {player, state: {NowPlayingItem: s.items.film}});
    assert.deepEqual(phases().slice(from), ['requested', 'stopped']); s.fire(manager, 'playbackcancelled');
    const count = phases().length, song = {NowPlayingItem: {Id: 'song', MediaType: 'Audio'}, IsBackgroundPlayback: true};
    for (const name of ['playbackrequest', 'playbackstart']) s.fire(manager, name, player, song); s.fire(manager, 'playbackstop', {player, state: song}); assert.equal(phases().length, count);
    // Jellyfin's do not say that they are in the background.
    for (const [ExtraType, MediaType] of [['ThemeSong', 'Audio'], ['ThemeVideo', 'Video']]) { const theme = {NowPlayingItem: {Id: 'theme', MediaType, ExtraType}}; for (const name of ['playbackrequest', 'playbackstart']) s.fire(manager, name, player, theme); s.fire(manager, 'playbackstop', {player, state: theme}); }
    await wait(5); assert.equal(phases().length, count); assert.equal(s.last('bar').nowPlaying, null);
    s.fire(manager, 'playbackstart', player, {NowPlayingItem: {Id: 'track', Name: '曲', MediaType: 'Audio'}}); await wait(5); assert.equal(s.last('bar').nowPlaying.title, '曲');
    s.fire(player, 'pause'); await wait(5); assert.equal(s.last('bar').nowPlaying.paused, true); s.end();
});
test('the page of the player: a film leaves the native page where it is, music is looked at there', async () => {
    const s = await made(), player = {}, manager = s.playbackManager, name = () => s.last('view').name;
    await s.ask('play', {id: 'film'}); s.go('/videoosd/videoosd.html'); assert.equal(name(), 'player'); s.router.back();
    s.fire(manager, 'playbackstart', player, {NowPlayingItem: s.items.film}); s.go('/videoosd/videoosd.html'); assert.equal(name(), 'player'); s.router.back();
    s.fire(manager, 'playbackstart', player, {NowPlayingItem: {Id: 'track', Name: '曲', MediaType: 'Audio'}});
    s.go('/videoosd/videoosd.html'); assert.equal(name(), 'other'); s.router.back();
    // A film chosen while the music still plays.
    await s.ask('play', {id: 'film'}); s.go('/videoosd/videoosd.html'); assert.equal(name(), 'player'); s.end();
});
test('a page that goes on turning is given up by the clock, also where a timer takes a second', async () => {
    const s = await made({home: false}); let now = 0, looks = 0;
    s.c.Date = {now: () => now}; s.c.TigerestHomeMotion = {busy: true};
    s.c.setTimeout = (fn, ms) => { if (ms !== 50) return setTimeout(fn, ms); looks++; now += 1000; return setTimeout(fn, 0); };
    assert.equal((await s.ask('open', {to: 'home'})).data.code, 'busy'); assert.ok(looks >= 5 && looks < 10, String(looks)); s.end();
});
test('Back under a native page leads where it does on the web pages, without a flight', async () => {
    const s = await made(), flights = []; let cancelled = 0;
    s.c.TigerestHomeTransitions = Object.fromEntries(['poster', 'library', 'homeReturn', 'slide', 'dissolve'].map(name => [name, async options => { flights.push(name); return options.navigate(); }])); s.c.TigerestHomeTransitions.cancel = () => cancelled++;
    const library = {Id: 'lib', Type: 'CollectionFolder', CollectionType: 'tvshows', Name: '番剧'}; s.items.lib = library;
    s.go('/home'); s.bridge.covering.emit(7, true, 'home'); assert.equal(cancelled, 1); assert.equal(s.pages.covering(), true); assert.equal(s.pages.page(), 'home');
    // From the home, for a card that stands for a library: detail, then the library, then the home.
    const opened = await s.ask('open', {to: 'item', id: 'show', item: {Type: 'Series', Name: '番'}, origin: 'home', libraryId: 'lib'});
    assert.deepEqual([opened.ok, opened.data.moved, s.last('view').itemId], [true, true, 'show']); assert.deepEqual(s.calls.filter(([name]) => name === 'showItem'), [['showItem', 'show', 's1']]);
    s.calls.length = 0; assert.deepEqual((await s.ask('back')).data, {handled: true}); assert.deepEqual(s.calls.filter(([name]) => ['back', 'replace'].includes(name)), [['replace', '/collectionfolder?parentId=lib&serverId=s1']]);
    await s.ask('back'); assert.deepEqual(s.calls.at(-1), ['back']); assert.equal(s.last('view').name, 'home');
    // Without a library: straight back to the home.
    s.calls.length = 0; await s.ask('open', {to: 'item', id: 'show', origin: 'home'}); await s.ask('back'); assert.deepEqual(s.calls.filter(([name]) => ['back', 'replace', 'goHome'].includes(name)), [['back']]);
    // From one work to the next, plain history.
    await s.ask('open', {to: 'item', id: 'show', origin: 'detail'}); await s.ask('open', {to: 'item', id: 'episode', origin: 'detail'}); await s.ask('back'); assert.equal(s.last('view').itemId, 'show'); await s.ask('back');
    assert.deepEqual((await s.ask('back')).data, {handled: false}, 'on the home there is nothing to go back to'); assert.deepEqual(flights, []);
    s.bridge.covering.emit(7, false, ''); await s.c.TigerestHomeMotion.openItem({card: {item: {Id: 'show', Type: 'Series'}}, library: null, navigate: () => s.router.showItem(s.items.show), origin: 'home'}); assert.deepEqual(flights, ['poster'], 'the web page keeps its flights'); s.end();
});
test('the phone goes back from a page of the server\'s own to the native page it was opened from', async () => {
    const s = await made(), backs = () => s.calls.filter(([name]) => name === 'back').length;
    assert.equal(s.pages.stepBack(), false, 'nothing is shown yet');
    s.go('/home'); s.bridge.covering.emit(7, true, 'home'); assert.equal(s.pages.stepBack(), false, 'the native page asks for itself');
    s.go('/dashboard'); s.bridge.covering.emit(7, false, ''); assert.equal(s.last('view').name, 'other');
    assert.equal(s.pages.stepBack(), true); assert.equal(backs(), 1); assert.equal(s.last('view').name, 'home');
    assert.equal(s.pages.stepBack(), false, 'from the home the phone leaves the client'); assert.equal(backs(), 1); s.end();
    const deep = await made(); deep.go('/dashboard'); assert.equal(deep.pages.stepBack(), false, 'there is no page before it'); deep.end();
});
test('until the libraries are known the menu of the account leaves out what may be one', async () => {
    const s = setup(), drawer = new Element('div', {className: 'mainDrawer'}); s.body.append(drawer);
    vm.runInNewContext(read('homeData.js'), s.c); const Real = s.c.TigerestHomeData, api = {serverId: () => 's1', getCurrentUserId: () => 'u1', getUserViews: () => new Promise(() => {})}; s.c.TigerestHomeData = function () { return new Real(api); };
    for (const [name, id] of [['1啊你妹', 'v0'], ['元数据管理器', '']]) { const node = new Element('button', {className: 'navMenuOption'}); node.textContent = name; if (id) node.setAttribute('data-id', id); drawer.append(node); }
    await wait(5); await s.start(); await wait(10);
    assert.deepEqual((await s.ask('menu', {context: 'bar'})).data.commands.map(one => one.name), ['元数据管理器']); s.end();
});
test('a touch on a native page counts as one on the page for the window of an update', async () => {
    const s = await made(); let used = 0; s.c.window.TigerestUpdate = {...s.c.window.TigerestUpdate, used: () => used++};
    s.go('/home'); await s.ask('wall.facets', {}); assert.equal(used, 0, 'what a page asks for by itself is no touch');
    await s.ask('menu', {context: 'bar'}); assert.equal(used, 1); s.end();
});
test('a work that was left before this page had got there: home at once, not by way of its folder; elsewhere as ever', async () => {
    const s = await made(), steps = () => s.calls.filter(([name]) => ['back', 'replace', 'history.back'].includes(name)).map(([name]) => name);
    s.items.lib = {Id: 'lib', Type: 'CollectionFolder', CollectionType: 'tvshows', Name: '番剧'}; s.go('/home'); s.bridge.covering.emit(7, true, 'home');
    await s.ask('open', {to: 'item', id: 'show', item: {Type: 'Series'}, origin: 'home', libraryId: 'lib'});
    assert.deepEqual((await s.ask('back', {left: 'film'})).data, {handled: false}, 'another work');
    assert.deepEqual((await s.ask('back', {left: 'show'})).data, {handled: true}); assert.equal(s.last('view').name, 'home'); assert.deepEqual(steps(), ['history.back']);
    await s.ask('open', {to: 'item', id: 'show', origin: 'home', libraryId: 'lib'}); s.c.location.hash = '#!/list/list.html?parentId=other';
    assert.deepEqual((await s.ask('back', {left: 'show'})).data, {handled: false}, 'somebody has gone on already'); assert.deepEqual(steps(), ['history.back']);
    s.go('/collectionfolder?parentId=lib', {parentId: 'lib'}); await s.ask('open', {to: 'item', id: 'show', origin: 'wall'}); assert.deepEqual((await s.ask('back', {left: 'show'})).data, {handled: true});
    assert.deepEqual(steps(), ['history.back', 'back']); assert.equal(s.last('view').libraryId, 'lib'); s.end();
});
test('open: only places of this server, and the ones of Emby by name', async () => {
    const s = await made(); s.go('/home');
    for (const path of ['//evil', '/\\evil', 'https://evil', '', 5]) assert.equal((await s.ask('open', {to: 'path', path})).data.code, 'invalid', String(path));
    assert.equal((await s.ask('open', {to: 'constructor'})).data.code, 'invalid');
    await s.ask('open', {to: 'genre', id: 'g', name: '科幻'});
    assert.equal(s.last('home.browse').type, 'Genre');
    assert.equal(s.calls.some(([name]) => name === 'show'), false);
    await s.ask('open', {to: 'home'}); assert.equal(s.last('view').name, 'home');
    // A place that is open already brings no view.
    s.router.goHome = () => {}; assert.equal((await s.ask('open', {to: 'home'})).data.moved, false); s.end();
});
test('native libraries: no legacy navigation from a banner, bar, file or a deep link', async t => {
    const s = await made();
    t.after(s.end);
    s.go('/home');
    s.c.TigerestAnimeWall = {enabled: () => true, isLibrary: row => ['movies', 'tvshows'].includes(row.CollectionType)};
    for (const type of ['homevideos', 'mixed', 'music', 'photos', 'books', 'musicvideos', 'boxsets', '']) {
        const Id = 'library-' + type;
        const folder = s.items[Id] = {Id, Name: '演示', Type: 'CollectionFolder', CollectionType: type};
        assert.ok(s.pages.browse(folder, true));
        const result = await s.ask('open', {to: 'library', id: Id, origin: 'bar'});
        assert.equal(result.data.moved, true);
        assert.equal(s.last('home.browse').id, Id);
    }
    assert.equal(s.pages.browse({Id: 'tv', CollectionType: 'tvshows'}, true), false);
    s.c.TigerestAnimeWall.enabled = () => false;
    assert.equal(s.pages.browse({Id: 'tv', CollectionType: 'tvshows'}, true), true);
    // Live TV has a guide and recordings: they are the server's own pages.
    const looked = s.sent('home.browse').length;
    s.items.tv = {Id: 'tv', Name: '电视直播', Type: 'UserView', CollectionType: 'livetv'};
    assert.equal(s.pages.browse(s.items.tv, true), false);
    for (const Type of ['Program', 'TvChannel', 'Timer', 'SeriesTimer']) assert.equal(s.pages.browse({Id: 'x', Type}), false, Type);
    assert.equal(s.sent('home.browse').length, looked);
    await s.ask('open', {to: 'favorites'});
    assert.equal(s.last('home.browse').kind, 'favorites');
    await s.ask('open', {to: 'item', item: {Id: 'abc', Type: 'Video', Name: '第一讲'}});
    assert.equal(s.last('home.browse').kind, 'video');
    assert.equal(s.history.length, 1);
    for (const [path, params] of [['/homevideos', {parentId: 'folder'}], ['/list', {topParentId: 'folder'}], ['/photos', {ParentId: 'folder'}],
        ['/music.html', {albumId: 'folder'}], ['/collection', {id: 'folder'}], ['/playlists', {PlaylistId: 'folder'}]]) {
        s.go(path, params);
        assert.equal(s.last('view').name, 'wall');
        assert.equal(s.last('view').browse.id, 'folder');
        const seq = s.last('view').seq;
        s.pages.refreshView();
        assert.equal(s.last('view').seq, seq, 'the server view behind the native library has not changed');
    }
    for (const path of ['/settings', '/dashboard', '/metadata']) {
        s.go(path, {parentId: 'folder'});
        assert.equal(s.last('view').browse, undefined);
    }
    s.go('/music.html?AlbumId=sub&TopParentId=music');
    assert.equal(s.last('view').browse.id, 'sub');
    s.go('/music.html?ArtistId=artist');
    assert.equal(s.last('view').browse.type, 'MusicArtist');
    s.go('/studios?id=studio');
    assert.equal(s.last('view').browse.type, 'Studio');
});

test('a mounted indexed wall and its schedule take precedence over generic library links', async t => {
    const s = await made(); t.after(s.end);
    const PATH = '/plugins/tigerest-anime-wall/wall.html', room = new Element('div'), state = {page: 'wall'};
    s.c.TigerestAnimeWall = {PATH, pageIn: view => view === room ? {state} : null};
    for (const type of ['movies', 'tvshows']) {
        s.go(PATH, {type, parentId: '13'}, {view: room, path: '/list'});
        assert.equal(s.last('view').name, 'wall');
        assert.equal(s.last('view').browse, undefined);
    }
    state.page = 'schedule';
    s.pages.refreshView();
    assert.equal(s.last('view').name, 'schedule');
    assert.equal(s.last('view').browse, undefined);
    s.go('/schedule', {parentId: '13'}, {view: room});
    assert.equal(s.last('view').name, 'schedule');
    s.go(PATH, {parentId: '13', page: 'schedule'}, {path: PATH.slice(0, -5)});
    assert.equal(s.last('view').name, 'schedule');
    s.go('/item', {id: 'film', parentId: '13'});
    assert.equal(s.last('view').name, 'item');
});

test('the bar, the home and search links use the same native search', async t => {
    const s = await made(); t.after(s.end);
    const search = {id: 'tigerest-search', kind: 'search', title: '搜索'};
    s.go('/home');
    assert.equal(s.last('bar').canSearch, true);
    s.router.showSearch = () => s.go('/search');
    assert.equal((await s.ask('open', {to: 'search', origin: 'bar'})).data.moved, true);
    s.c.TigerestHomeGallery = {shared: {who: () => 'u1', showSearch: s.router.showSearch}};
    s.api.getUserViews = async () => ({Items: []});
    vm.runInNewContext(read('homeData.js'), s.c);
    vm.runInNewContext(read('homeModel.js'), s.c);
    Object.assign(s.c.TigerestHomeModel.attach({apiProvider: () => s.api}), {active: true, user: 'u1'});
    assert.equal((await s.ask('home.go', {to: 'search'})).data.opened, true);
    assert.deepEqual(s.sent('home.browse'), [search, search]);
    assert.equal(s.history.length, 1);
    for (const [path, params] of [['/search', {parentId: '13'}], ['/search.html', {query: '星空'}], ['/list/list.html', {type: 'search', searchTerm: '星空'}]]) {
        s.go(path, params);
        assert.equal(s.last('view').name, 'wall');
        assert.deepEqual(s.last('view').browse, params.parentId ? search : {...search, text: '星空'});
    }
    s.go('/search?query=' + encodeURIComponent('搜索内容'));
    assert.deepEqual(s.last('view').browse, {...search, text: '搜索内容'});
});

test('native library filtering and ordering stay scoped, with a separate global search', async t => {
    const s = await made(); t.after(s.end);
    const queries = [];
    s.api.getItems = async (user, args) => {
        queries.push(args);
        return {Items: [{Id: 'a', Type: 'Movie', DateCreated: '2026-12-06T23:59:00Z'}, {Id: 'b', Type: 'Audio', MediaType: 'Audio'}], TotalRecordCount: 62};
    };
    const browse = args => s.ask('wall.browse', args);
    const search = {kind: 'search', id: 'tigerest-search'};
    assert.deepEqual((await browse({...search, text: '  '})).data, {rows: [], total: 0, next: -1});
    assert.equal(queries.length, 0);
    const result = await browse({...search, text: ' 物理 ', order: 'added', filter: 'photo', state: 'favorite', offset: 60});
    assert.equal(result.data.rows[0].added, '2026-12-06');
    assert.equal(result.data.rows[1].added, '');
    assert.equal(s.pages.items.get('b').MediaType, 'Audio');
    assert.deepEqual([result.data.total, result.data.next], [62, -1]);
    const first = queries[0];
    assert.deepEqual([first.SearchTerm, first.ParentId, first.Recursive, first.MediaTypes, first.Filters, first.SortBy, first.SortOrder, first.StartIndex],
        ['物理', undefined, true, 'Photo', 'IsFavorite', 'DateCreated,SortName', 'Descending', 60]);
    assert.match(first.Fields, /DateCreated/);
    await browse({id: 'folder', text: '弹簧', order: 'played', state: 'unplayed', filter: 'audio'});
    const second = queries[1];
    assert.deepEqual([second.SearchTerm, second.ParentId, second.Recursive, second.MediaTypes, second.IsPlayed, second.SortBy],
        ['弹簧', 'folder', true, 'Audio', false, 'DatePlayed,SortName']);
    await browse({id: 'folder', filter: 'folder', order: 'name'});
    assert.deepEqual([queries[2].Filters, queries[2].SortBy, queries[2].SortOrder], ['IsFolder', 'SortName', 'Ascending']);
    await browse({id: 'tigerest-favorites', kind: 'favorites', order: 'duration', state: 'played', text: '电影'});
    assert.deepEqual([queries[3].ParentId, queries[3].Filters, queries[3].IsPlayed, queries[3].SortBy], [undefined, 'IsFavorite', true, 'Runtime,SortName']);
    // An order goes its own way until it is turned round; a direction that is none changes nothing.
    for (const [order, direction, expected] of [['name', 'desc', 'Descending'], ['name', 'asc', 'Ascending'], ['added', 'asc', 'Ascending'], ['added', 'desc', 'Descending'], ['duration', '', 'Descending'], ['name', 'x', 'Ascending']]) {
        await browse({id: 'folder', order, direction});
        assert.equal(queries.at(-1).SortOrder, expected, order + ' ' + direction);
    }
});

test('a playlist keeps its own order, and a song goes on with the next one of its list', async t => {
    for (const kind of ['emby', 'jellyfin']) {
        const s = await made({kind, version: kind === 'jellyfin' ? '12.2.0' : '4.9.3'}); t.after(s.end);
        const long = n => kind === 'jellyfin' ? String(n).padStart(32, '0') : String(n), ask = async args => { const answer = await s.ask('wall.playFrom', args); await wait(); return answer; }, played = () => s.playbackManager.plays.at(-1);
        let query, special = null;
        const all = Array.from({length: 600}, (_, n) => ({Id: long(n), Type: n % 10 ? 'Audio' : 'MusicVideo', MediaType: n % 10 ? 'Audio' : 'Video'}));
        s.api.getItems = async (user, args) => { query = args; return {Items: all.slice(args.StartIndex, args.StartIndex + args.Limit).map(row => row.Id === special ? {...row, SupportsResume: true} : row)}; };
        const list = {id: 'list', type: 'Playlist', kind: 'folder', order: 'list', direction: kind === 'emby' ? 'desc' : ''};      // which its own order has none of
        await s.ask('wall.browse', list);
        assert.deepEqual([query.SortBy, query.SortOrder, query.ParentId], kind === 'jellyfin' ? [undefined, undefined, 'list'] : ['ListItemOrder', 'Ascending', 'list']);
        assert.ok((await ask({...list, song: long(301), offset: 301})).ok);
        assert.deepEqual([query.StartIndex, query.SortBy, query.EnableUserData], [101, kind === 'jellyfin' ? undefined : 'ListItemOrder', false]);
        const options = played();
        assert.equal(options.ids[options.startIndex || 0], long(301));
        assert.equal(options.ids[(options.startIndex || 0) + 1], long(302));
        assert.ok(options.ids.every(id => Number(id) % 10), 'no videos among the songs');
        assert.ok(options.ids.join(',').length <= 6000);
        // The last one, one that is not found, and one the server's player keeps the place of.
        await ask({...list, song: long(599), offset: 599});
        assert.equal(played().ids[played().startIndex], long(599));
        await ask({...list, song: 'elsewhere', offset: 3}); assert.deepEqual(played().ids, ['elsewhere']);
        special = long(7); await ask({...list, song: long(7), offset: 7}); assert.deepEqual(played().ids, [long(7)]);
        s.api.getItems = async () => { throw new Error('offline'); };
        await ask({...list, song: long(7), offset: 7}); assert.deepEqual(played().ids, [long(7)]);
        assert.equal((await ask({...list, offset: 7})).ok, false);
        s.go('/playlists', {playlistId: 'list'}); assert.equal(s.last('view').browse.type, 'Playlist');
    }
});

test('of a person, a genre or a studio the works are shown, and episodes only when there is nothing else', async t => {
    const s = await made(); t.after(s.end);
    const asked = [];
    let works = [{Id: 'film', Type: 'Movie'}];
    s.api.getItems = async (user, query) => { asked.push(query.ExcludeItemTypes); return {Items: query.ExcludeItemTypes ? works : [{Id: 'e', Type: 'Episode'}]}; };
    const ids = async type => (await s.ask('wall.browse', {id: 'x', kind: 'folder', type})).data.rows.map(row => row.id);
    for (const type of ['Person', 'Genre', 'Studio', 'Tag']) assert.deepEqual(await ids(type), ['film'], type);
    works = [];
    assert.deepEqual(await ids('Person'), ['e']);
    assert.deepEqual(asked.slice(-2), ['Season,Episode', undefined]);
    await ids('MusicArtist'); await ids('homevideos');
    assert.deepEqual(asked.slice(-2), [undefined, undefined]);
});

test('people are found on Jellyfin as well, before what was found of the libraries', async t => {
    for (const kind of ['emby', 'jellyfin']) {
        const s = await made({kind, version: kind === 'jellyfin' ? '12.2.0' : '4.9.3'}); t.after(s.end);
        const asked = [];
        s.api.getItems = async () => ({Items: [{Id: 'a', Type: 'Movie'}], TotalRecordCount: 1});
        s.api.getPeople = async (user, query) => { asked.push([user, query.SearchTerm]); return {Items: [{Id: 'p', Type: 'Person', Name: '花泽'}]}; };
        const search = {id: 'tigerest-search', kind: 'search', text: ' 花泽 '}, ids = answer => answer.data.rows.map(row => row.id);
        const first = await s.ask('wall.browse', search);
        assert.deepEqual([ids(first), first.data.total, first.data.next], [kind === 'jellyfin' ? ['p', 'a'] : ['a'], 1, -1]);
        assert.deepEqual(ids(await s.ask('wall.browse', {...search, filter: 'video'})), ['a']);
        assert.deepEqual(asked, kind === 'jellyfin' ? [['u1', '花泽']] : []);
        s.api.getPeople = async () => { throw new Error('no'); };
        assert.deepEqual(ids(await s.ask('wall.browse', search)), ['a']);
    }
});

test('the tag filter uses the name Jellyfin supplied and Emby’s own id', async t => {
    for (const kind of ['emby', 'jellyfin']) {
        const s = await made({kind, version: kind === 'jellyfin' ? '12.2.0' : '4.9.3'}); t.after(s.end);
        let query;
        s.api.getItems = async (user, args) => { query = args; return {Items: []}; };
        await s.ask('open', {to: 'tag', name: '恋爱', id: '11'});
        await s.ask('wall.browse', s.last('home.browse'));
        assert.deepEqual([query.Tags, query.TagIds, query.ParentId, query.Recursive], kind === 'jellyfin'
            ? ['恋爱', undefined, undefined, true] : [undefined, '11', undefined, true]);
    }
});

test('native library contents: directory structure, media previews, limited queries and paging', async t => {
    const s = await made(); t.after(s.end);
    let query;
    s.api.getItems = async (id, args) => {
        assert.equal(id, 'u1'); query = args;
        return {Items: [
            {Id: 'course', Name: '视频课', Type: 'PhotoAlbum', MediaType: 'Unknown'},
            {Id: 'sub', Type: 'Folder'},
            {Id: 'a', Type: 'Video', Name: '复盘', RunTimeTicks: 6e8, UserData: {PlaybackPositionTicks: 3e8}, Path: '/secret'},
            {Id: 'b', Type: 'Photo', ImageTags: {Primary: 'pic'}}, {Id: 'track', MediaType: 'Audio'}, {Id: 'd', Type: 'Book', MediaType: 'Book', Path: '/secret/a.epub'}
        ], TotalRecordCount: 43};
    };
    s.playbackManager.canPlay = item => item.Id === 'd';
    const result = await s.ask('wall.browse', {id: 'lib', kind: 'folder', offset: 0, Arbitrary: 1});
    assert.deepEqual(result.data.rows.map(row => row.reads), [false, false, false, false, false, true]);
    assert.equal(query.Recursive, false); assert.equal(query.ParentId, 'lib'); assert.equal(query.Arbitrary, undefined);
    assert.deepEqual(result.data.rows.map(row => row.kind), ['folder', 'folder', 'video', 'photo', 'audio', 'file']);
    assert.equal(result.data.rows[2].percent, 50);
    assert.equal(result.data.rows[2].seconds, 60);
    assert.match(result.data.rows[3].full, /maxWidth=2048/);
    assert.equal(JSON.stringify(result).includes('/secret'), false);
    assert.equal(result.data.next, 6);
    await s.ask('wall.browse', {id: 'course', filter: 'video', offset: 6});
    assert.equal(query.MediaTypes, 'Video'); assert.equal(query.StartIndex, 6); assert.equal(query.Recursive, true);
    await s.ask('wall.browse', {id: 'tigerest-favorites', kind: 'favorites'});
    assert.equal(query.Filters, 'IsFavorite'); assert.equal(query.ParentId, undefined);
    assert.equal((await s.ask('wall.browse', {id: 'lib', offset: -1})).ok, false);
    s.api.getItems = async () => { throw new Error('offline'); };
    assert.equal((await s.ask('wall.browse', {id: 'lib'})).ok, false);
    assert.equal(s.calls.some(([name]) => name === 'showItem'), false);
});

test('windows: marked, told once, input only while one is really in the way', async () => {
    const s = await made(), now = () => s.last('overlay'), count = () => s.sent('overlay').length;
    s.bridge.covering.emit(7, true, 'home'); assert.equal(s.pages.active(), true);
    const plain = s.put('div', {className: 'page'}); await wait(); assert.equal(plain.hasAttribute('data-tg-window'), false); assert.equal(count(), 1);
    const settings = s.put('div', {id: 'tigerest-settings-overlay'}); await wait(); assert.deepEqual(now(), {open: true, input: true, why: 'settings'}); assert.equal(settings.getAttribute('data-tg-window'), 'settings'); assert.equal(s.pages.active(), false);
    settings.hidden = true; s.look(); await wait(); assert.deepEqual(now(), {open: false, input: false, why: ''}); assert.equal(s.pages.active(), true);
    const toasts = s.put('section', {className: 'toast-group'}); await wait(); assert.equal(now().open, false, 'an empty group is no message'); toasts.append(new Element('div')); s.look(); await wait(); assert.deepEqual(now(), {open: true, input: false, why: 'toast'}); assert.equal(s.pages.active(), true);
    const dialog = s.put('dialog', {id: 'tigerest-messages'}); await wait(); assert.equal(now().why, 'toast', 'not opened yet'); dialog.open = true; s.look(); await wait(); assert.deepEqual(now(), {open: true, input: true, why: 'messages'});
    dialog.open = false; dialog.classList.add('tg-leaving'); s.look(); await wait(); assert.equal(now().open, true); assert.equal(now().input, false, 'on its way out it is only seen'); dialog.remove(); toasts.children = []; s.look(); await wait(); assert.equal(now().open, false);
    const emby = s.put('div', {className: 'dialogContainer'}), backdrop = s.put('div', {className: 'dialogBackdrop'}), box = new Element('div', {className: 'dialog'}); emby.append(box); s.look(); await wait(); assert.deepEqual(now(), {open: true, input: true, why: 'dialog'}); assert.ok(backdrop.hasAttribute('data-tg-window'));
    emby.children = []; s.look(); await wait(); assert.equal(now().open, false, 'the frame that is left behind');
    // A dialog of a script inside the page.
    const inner = new Element('dialog'); inner.open = true; plain.append(inner); s.look(); await wait(); assert.deepEqual(now(), {open: true, input: true, why: 'dialog'}); inner.open = false; s.look(); await wait();
    const frame = s.put('div'), modal = new Element('div', {role: 'dialog'}); frame.append(modal); s.look(); await wait(); assert.equal(now().why, 'dialog'); frame.remove(); s.look(); await wait(); assert.equal(now().open, false);
    const before = count(); for (let i = 0; i < 5; i++) s.look(); await wait(); assert.equal(count(), before); s.end();
});
test('covering: the class, one style, and no keys while a video is up', async () => {
    const s = await made(), on = () => s.documentElement.classList.contains('tg-native-cover'), seen = [];
    s.pages.on('cover', ({on, page}) => seen.push(on ? page : ''));
    s.bridge.covering.emit(6, true, 'home'); assert.equal(on(), false, 'another epoch');
    s.bridge.covering.emit(7, true, 'home'); s.bridge.covering.emit(7, true, 'item'); assert.equal(on(), true); assert.equal(s.documentElement.querySelectorAll('#tigerest-native-cover').length, 1);
    const {player} = await s.c.apiPromise; player.windowVisible.emit(true); assert.equal(s.pages.active(), false); assert.equal(s.pages.covering(), true); player.windowVisible.emit(false); assert.equal(s.pages.active(), true);
    s.bridge.covering.emit(7, false, ''); assert.equal(on(), false); assert.equal(s.documentElement.querySelector('#tigerest-native-cover').disabled, true); assert.deepEqual(seen, ['home', 'item', '']); s.end();
    const first = setup({early: true}); await wait(5); assert.equal(first.pages.covering(), true, 'said before attach had answered'); first.end();
});
test('places for the tour are those of the page on show', async () => {
    const s = await made(); s.bridge.covering.emit(7, true, 'home');
    await s.ask('anchors', {hero: {x: 1, y: 2, w: 3, h: 4, id: 'show'}, rail: {x: 0, y: 0, w: 5, h: 5}, bad: {x: 1}}); assert.equal(s.pages.anchor('hero').id, 'show'); assert.equal(s.pages.anchor('bad'), null);
    await s.ask('anchors', {rail: null}); assert.equal(s.pages.anchor('rail'), null); s.bridge.covering.emit(7, true, 'item'); assert.equal(s.pages.anchor('hero'), null); s.end();
});
test('the bar follows the other scripts; their windows open by name', async () => {
    const s = await made(); let told = 0;
    s.c.TigerestMessages = {shown: true, unread: 3, open: () => true, report: item => { told = item.Id; return true; }}; s.c.TigerestUpdate = {shown: true, actionable: true, label: '有新版本', open: async () => {}}; s.c.TigerestWatch = {available: true, label: '一起看 · 2人', open: () => false};
    s.pages.refreshBar(); s.pages.refreshBar(); await wait(5); const {messages, update, watch} = s.last('bar'); assert.deepEqual([messages, update, watch], [{shown: true, unread: 3}, {shown: true, actionable: true, label: '有新版本'}, {shown: true, label: '一起看 · 2人'}]);
    const count = s.sent('bar').length; s.pages.refreshBar(); await wait(5); assert.equal(s.sent('bar').length, count);
    const ui = open => s.ask('ui', open); assert.deepEqual((await ui({open: 'messages'})).data, {opened: true}); assert.deepEqual((await ui({open: 'update'})).data, {opened: true}); assert.deepEqual((await ui({open: 'watch'})).data, {opened: false});
    await ui({open: 'report', id: 'film'}); assert.equal(told, 'film');
    let section; s.c.tigerestOpenSettings = () => { section = 'client'; }; s.c.tigerestOpenMpvSettings = name => { section = name; }; await ui({open: 'settings'}); assert.equal(section, 'client'); await ui({open: 'mpvSettings', section: 'video'}); assert.equal(section, 'video');
    assert.equal((await ui({open: 'comments', id: 'film'})).data.code, 'unavailable'); assert.equal((await ui({open: 'toString'})).data.code, 'invalid');
    s.c.TigerestCommunity = {openDrawer: item => { told = item.Type; return true; }}; await ui({open: 'comments', id: 'film'}); assert.equal(told, 'Movie'); s.end();
});
test('marks go through Emby\'s own command, or straight to the server, and answer with the new state', async () => {
    const s = await made();
    assert.deepEqual((await s.ask('setPlayed', {id: 'film', played: true})).data, {itemId: 'film', played: true, favorite: false, positionTicks: 0, percent: 0, unplayed: 0, playCount: 1, lastPlayed: ''}); assert.deepEqual(JSON.parse(JSON.stringify(s.calls.find(([name]) => name === 'markPlayed'))), ['markPlayed', 'u1', ['film']]);
    const ran = []; s.c.modules = {'./modules/itemcontextmenu.js': {default: {executeCommand: async (items, command) => { ran.push([items[0].Id, command]); return {command, updated: true}; }}}, './modules/common/itemmanager/itemmanager.js': {default: {getCommands: async options => [{id: 'markplayed', name: '标记', icon: '&#xe5ca;', dividerAfter: options.play}, {name: '没有编号'}]}}};
    await s.ask('setFavorite', {id: 'film', favorite: true}); assert.deepEqual(ran, [['film', 'favorite']]); assert.ok(!s.calls.some(([name]) => name === 'favorite'));
    const menu = (await s.ask('menu', {id: 'film', context: 'card'})).data; assert.deepEqual(menu.commands, [{id: 'markplayed', name: '标记', icon: '\ue5ca', divider: true}]); assert.equal(menu.item.Path, undefined);
    assert.deepEqual((await s.ask('menuRun', {id: 'film', command: 'markplayed', rect: {x: 1, y: 1, w: 1, h: 1}})).data, {command: 'markplayed', updated: true});
    s.c.modules['./modules/itemcontextmenu.js'].default.executeCommand = () => Promise.reject(); assert.deepEqual((await s.ask('menuRun', {id: 'film', command: 'delete'})).data, {command: '', updated: false}, 'closed without a choice'); s.end();
});
test('watched states and changes of the libraries come from the server\'s messages', async () => {
    const s = await made(); s.fire(s.api, 'message', {MessageType: 'UserDataChanged', Data: {UserId: 'other', UserDataList: [{ItemId: 'film', Played: true}]}}); assert.deepEqual(s.sent('userData'), []);
    s.fire(s.api, 'message', {MessageType: 'UserDataChanged', Data: {UserId: 'u1', UserDataList: [{ItemId: 'film', Played: true, PlaybackPositionTicks: 5}]}}); assert.deepEqual([s.last('userData').items[0].played, s.last('userData').items[0].positionTicks], [true, 5]);
    for (const id of ['a', 'b']) s.fire(s.api, 'message', {MessageType: 'LibraryChanged', Data: {ItemsAdded: [id], CollectionFolders: ['lib']}}); assert.deepEqual(s.sent('library'), []); await wait(1050);
    assert.deepEqual(s.sent('library'), [{added: ['a', 'b'], updated: [], removed: [], folders: ['lib']}]); s.end();
});
test('the native pages are for Jellyfin 10.9 and later', async () => {
    for (const [version, kind] of [['10.8.13', 'jellyfin-old'], ['10.9.0', 'jellyfin'], ['10.10.7', 'jellyfin']]) {
        const s = setup({kind: 'jellyfin', version, home: false});
        Object.assign(s.services, {views: {connect() {}}, menus: {bar: async () => [], of: async () => [], run: async () => ({})}}); await wait(5);
        if (kind === 'jellyfin') await s.start();
        assert.deepEqual([s.bridge.info?.kind, s.pages.enabled()], [kind, kind === 'jellyfin'], version); s.end();
    }
});
test('the menu of the account has no library, the one of the bar has them all', async () => {
    const names = ['1啊你妹', '2电影', '3看剧', '大河直播回放', '音乐'], s = setup();
    const api = {serverId: () => '62526c3bf747439c99327ddec5fed4a8', getCurrentUserId: () => 'u1', getUserViews: async () => ({Items: names.map((Name, n) => ({Id: 'v' + n, Name, CollectionType: 'tvshows'}))})};
    vm.runInNewContext(read('homeData.js'), s.c); const Real = s.c.TigerestHomeData; s.c.TigerestHomeData = function () { return new Real(api); };
    const drawer = new Element('div', {className: 'mainDrawer'}), entry = (text, attributes = {}) => { const node = new Element('button', {className: 'navMenuOption'}); node.textContent = text; for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value); drawer.append(node); return node; };
    s.body.append(drawer); entry('首页', {class: 'x'}); names.forEach(name => entry(name)); entry('Live', {'data-id': 'v3'});   // renamed on this device only
    const manager = entry('元数据管理器');
    await wait(5); await s.start(); await wait(10);
    assert.deepEqual(s.last('bar').folders.map(one => one.name), names, 'the bar reaches every library');
    const {commands} = (await s.ask('menu', {context: 'bar'})).data; assert.deepEqual(commands.map(one => one.name), ['首页', '元数据管理器']);
    await s.ask('menuRun', {context: 'bar', command: commands[1].id}); assert.equal(manager.clicked, 1, 'what is left still opens the right entry');
    // One more library since: the next visit of the home finds it, and what was known stays when the server does not answer.
    names.push('新来的'); s.go('/home'); await wait(10); assert.equal(s.last('bar').folders.at(-1).name, '新来的');
    const answer = api.getUserViews; api.getUserViews = async () => { throw Error('away'); }; s.go('/home'); await wait(10);
    assert.equal(s.last('bar').folders.length, names.length); api.getUserViews = answer;
    // The home keeps the three it shows, and the week is read from one of those.
    assert.deepEqual((await s.pages.folders()).map(row => row.Id), ['v0', 'v1', 'v2']); s.end();
});
test('Jellyfin tells itself where the page is, and has the commands of an item', async () => {
    const s = setup({kind: 'jellyfin', version: '12.2.0', home: false}); let hooks = null;
    const ran = [], view = new Element('div');
    Object.assign(s.services, {views: {connect: given => { hooks = given; }}, menus: {bar: async folders => [{id: '0', name: '控制台', icon: '', divider: false}], of: async (item, context) => [{id: 'play', name: item.Name + context, icon: '', divider: false}],
        run: async (item, command, how) => { ran.push([item?.Id || null, command, how.context]); return {command, updated: false}; }}});
    await wait(5); await s.start();
    assert.equal(s.bridge.info.kind, 'jellyfin'); assert.equal(s.pages.enabled(), true); assert.equal(s.last('session').kind, 'jellyfin');
    for (const name of ['viewbeforeshow', 'viewshow', 'itemshow']) assert.equal(s.listeners[name], undefined, 'Emby\'s events are not waited for');
    const info = {path: '/item', params: {id: 'film'}, view}; hooks.before(info); assert.deepEqual([s.last('view').name, s.last('view').phase, s.last('view').itemId], ['item', 'before', 'film']);
    hooks.shown(info); hooks.holds(view, {...s.items.film}); await wait(5); assert.deepEqual([s.last('view').phase, s.last('view').itemType], ['shown', 'Movie']);
    assert.deepEqual((await s.ask('menu', {context: 'bar'})).data.commands.map(one => one.name), ['控制台']);
    const menu = (await s.ask('menu', {id: 'film', context: 'detail'})).data; assert.deepEqual([menu.commands[0].name, menu.item.Id, JSON.stringify(menu.item).includes('secret')], ['片子detail', 'film', false]);
    await s.ask('menuRun', {id: 'film', command: 'play', context: 'detail'}); await s.ask('menuRun', {context: 'bar', command: '0'}); assert.deepEqual(ran, [['film', 'play', 'detail'], [null, '0', 'bar']]);
    // A film that did not start: Jellyfin has another word for it.
    await s.ask('play', {id: 'film'}); assert.equal(s.last('playback').phase, 'requested'); s.fire(s.playbackManager, 'playbackerror'); assert.equal(s.last('playback').phase, 'cancelled');
    // Its own layout's menus are windows; the ones it keeps ready are not.
    s.put('div', {className: 'MuiModal-root MuiModal-hidden'}); await wait(); assert.equal(s.last('overlay').open, false); s.put('div', {className: 'MuiModal-root'}); await wait(); assert.deepEqual(s.last('overlay'), {open: true, input: true, why: 'dialog'});
    s.end();
});
test('Emby loads the bridge as a plugin only where it is there', () => {
    const registered = new Map(), load = extra => {
        const c = {console: {info() {}, warn() {}}, AbortController, URL, setTimeout: () => 1, clearTimeout() {}, setInterval: () => 1, clearInterval() {}, location: {protocol: 'qrc:', origin: 'qrc://', pathname: '/', host: ''},
            jmpInfo: {version: 'test', settings: {main: {}}}, NativeShell: {AppHost: {}}, localStorage: {getItem: () => null, setItem() {}}, define: (id, needs, factory) => registered.set(id, factory), ...extra};
        c.window = c.globalThis = c; vm.runInNewContext(read('embycompat.js'), c); return c;
    };
    const list = c => [...c.appStartInfo.plugins];
    assert.ok(!list(load({})).includes('native-pages')); assert.ok(list(load({_nativePagesPlugin: class {}})).includes('tigerest/native-pages.js'));
    let given; load({_nativePagesPlugin: class { constructor(services) { given = services; } }});
    const Plugin = registered.get('tigerest/native-pages.js')({default: 'manager'}, 'events', {default: 'router'}, 'player', 'views', 'settings'); new Plugin();
    assert.deepEqual({...given}, {connectionManager: 'manager', events: 'events', appRouter: 'router', playbackManager: 'player', viewManager: 'views', userSettings: 'settings'});
});
