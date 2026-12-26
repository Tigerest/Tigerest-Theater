// What stands between the native pages and a Jellyfin server (native/jellyfinPages.js, the start of it in
// jellyfinPlugin.js), with fakes for the server, the window's history and Jellyfin's own objects.
const test = require('node:test'), assert = require('node:assert/strict'), fs = require('node:fs'), vm = require('node:vm');
const read = name => fs.readFileSync(__dirname + '/../native/' + name, 'utf8');
const wait = (ms = 0) => new Promise(resolve => setTimeout(resolve, ms));
// For what comes after a while: a busy machine makes the while longer.
const until = async (check, what, limit = 8000) => { for (const end = Date.now() + limit; !check(); await wait(10)) assert.ok(Date.now() < end, 'waited for ' + what); };
// What is only cleaned up a minute later must not keep the test alive.
const later = (then, ms, ...args) => { const timer = setTimeout(then, ms, ...args); if (ms >= 30000) timer.unref(); return timer; };
const plain = value => JSON.parse(JSON.stringify(value));

class Node {
    constructor(tag, is) {
        const names = new Set();
        Object.assign(this, {localName: tag, is, children: [], attributes: new Map(), style: {cssText: '', setProperty() {}, removeProperty() {}}, parentElement: null, listeners: []});
        this.classList = {add: name => names.add(name), remove: name => names.delete(name), contains: name => names.has(name), toggle(name, on = !names.has(name)) { this[on ? 'add' : 'remove'](name); return on; }};
    }
    get isConnected() { for (let node = this; node; node = node.parentElement) if (node.root) return true; return false; }
    set className(value) { value.split(' ').forEach(name => this.classList.add(name)); }
    setAttribute(name, value) { this.attributes.set(name, String(value)); }
    getAttribute(name) { return this.attributes.get(name) ?? null; }
    removeAttribute(name) { this.attributes.delete(name); }
    append(...nodes) { for (const node of nodes) this.appendChild(node); }
    appendChild(node) { node.parentElement = this; this.children.push(node); return node; }
    remove() { if (this.parentElement) this.parentElement.children = this.parentElement.children.filter(node => node !== this); this.parentElement = null; }
    getClientRects() { return this.hidden ? [] : [{}]; }
    click() { (this.onclick || (() => {}))(); }
    all() { return this.children.flatMap(child => [child, ...child.all()]); }
    has(name) { return this.classList.contains(name); }
    querySelectorAll(selector) { return this.all().filter(node => node.has(selector.replace('.', ''))); }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
}

// version: the server's. The history is a real one: entries with keys, told of in the middle of a change.
function page({version = '12.2.0', wallOn = true, address = '/home', user = {Id: 'u', Policy: {}}} = {}) {
    const calls = [], told = [], walls = [], listeners = {}, root = new Node('html'), head = new Node('head'), body = new Node('body');
    root.root = true; root.append(head, body);
    let entries = [{key: 'k0', hash: '#' + address}], at = 0, keys = 0;
    const heard = [], tell = type => heard.forEach(fn => fn({navigationType: type}));
    const items = {show: {Id: 'show', Type: 'Series', Name: '番', IsFolder: true, ServerId: 's'}, season: {Id: 'season', Type: 'Season', IsFolder: true}, person: {Id: 'person', Type: 'Person'},
        one: {Id: 'one', Type: 'Episode', MediaType: 'Video', SeriesId: 'show', ServerId: 's', UserData: {Played: false, PlaybackPositionTicks: 0}}};
    const lists = {}, api = {
        url: 'http://jf.test', serverId: () => 's', getCurrentUserId: () => 'u', accessToken: () => 'TOKEN', getCurrentUser: async () => user,
        getUrl(name, query) { assert.equal(this, api, 'called on Jellyfin\'s own object'); return this.url + '/' + name + (query ? '?' + new URLSearchParams(query) : ''); },
        getItem: async (who, id) => { calls.push(['getItem', id]); if (api.slow) await wait(api.slow); if (!items[id]) throw Object.assign(new Error('gone'), {status: 404}); return plain(items[id]); },
        getItems: async (who, query) => { calls.push(['getItems', plain(query)]); return query.Ids ? {Items: lists[query.Ids] ? [plain(lists[query.Ids])] : []} : {Items: [], TotalRecordCount: 0}; },
        getSeasons: async (id, query) => { calls.push(['getSeasons', id, plain(query)]); return {Items: []}; },
        getEpisodes: async (id, query) => { calls.push(['getEpisodes', id, plain(query)]); return {Items: plain(context.episodes || [])}; },
        getSpecialFeatures: async () => [{Id: 'extra'}],
        getNextUpEpisodes: async query => { calls.push(['nextUp', plain(query)]); return {Items: []}; },
        getImageUrl: (id, options) => { calls.push(['image', plain(options)]); return 'image'; },
        markPlayed: async (who, id) => { calls.push(['markPlayed', id]); return {Played: true, ItemId: id, PlaybackPositionTicks: 0}; },
        markUnplayed: async (who, id) => { calls.push(['markUnplayed', id]); return {Played: false, ItemId: id}; },
        updateFavoriteStatus: async (who, id, yes) => { calls.push(['favorite', id, yes]); return {IsFavorite: yes, ItemId: id}; },
        ajax: async options => { calls.push(['ajax', options.type, options.url, options.data]); }};
    const events = {on: (target, name, fn) => ((target.on ||= {})[name] ||= []).push(fn), trigger: (target, name, args) => { calls.push(['trigger', name, plain(args[0])]); (target.on?.[name] || []).forEach(fn => fn({type: name}, ...args)); }};
    const kept = new Map(), context = {console: {...console, info() {}, warn(...args) { calls.push(['warn', args.join(' ')]); }}, URLSearchParams, setTimeout: later, clearTimeout, queueMicrotask, setInterval: () => 0, clearInterval() {}, encodeURIComponent,
        location: {get hash() { return entries[at].hash; }, set hash(value) { if (value !== entries[at].hash) go(value); }},
        navigation: {get currentEntry() { return {index: at, key: entries[at].key}; }, addEventListener: (type, fn) => heard.push(fn)},
        document: {documentElement: root, head, body, addEventListener: (type, fn) => (listeners[type] ||= new Set()).add(fn), removeEventListener: (type, fn) => listeners[type]?.delete(fn),
            createElement: (tag, is) => new Node(tag, is), getElementById: id => root.all().find(node => node.id === id) || null, querySelector: selector => context.modern && selector.startsWith('#reactRoot .MuiAppBar') ? {} : null,
            querySelectorAll: selector => selector === '.actionSheet' ? root.querySelectorAll('.actionSheet') : /headerCastButton|MuiAppBar-root/.test(selector) ? (selector.includes('MuiAppBar-root') ? context.newer : context.buttons) || [] : []},
        getComputedStyle: node => ({display: node.away ? 'none' : 'flex'}),
        fetch: async url => { calls.push(['fetch', url]); return {ok: true, json: async () => ({menuLinks: context.links})}; },
        TigerestNativePages: {items: {map: new Map(), get(id) { return this.map.get(String(id)); }, add(item) { this.map.set(String(item.Id), item); }}, methods: {}, enabled: () => true, covering: () => true, on() {}, ready: Promise.resolve(true),
            view: () => context.view || null, fault: (code, message) => Object.assign(new Error(message), {code})},
        TigerestWorkModel: {confirmWith: confirm => { context.confirm = confirm; }},
        TigerestWallModel: {names: new Map(), kept: {delete: key => calls.push(['forget', key])}},
        TigerestAnimeWall: {PATH: '/plugins/tigerest-wall', enabled: () => wallOn, attach: options => { context.wallOptions = options; },
            create: node => { const wall = {node, log: []}; for (const name of ['resume', 'pause', 'destroy']) wall[name] = (...args) => wall.log.push([name, ...plain(args)]); walls.push(wall); return wall; }},
        TigerestJellyfinMotion: {replaceHash: hash => calls.push(['replaceHash', hash])}, URL, fetchable: true};
    for (const name of ['play', 'queue', 'setPlayed', 'setFavorite', 'download', 'back']) context.TigerestNativePages.methods[name] = async args => { calls.push([name, plain(args)]); };
    function go(hash) { entries = entries.slice(0, at + 1); entries.push({key: 'k' + ++keys, hash}); at++; tell('push'); }
    context.window = context;
    context.location.protocol = 'http:'; context.location.origin = 'http://jf.test'; context.location.pathname = '/web/index.html';
    context.localStorage = {getItem: () => null, setItem() {}}; context.dispatchEvent = () => {}; context.CustomEvent = class {};
    vm.runInNewContext(read('serverKind.js'), context);
    context.TigerestServer.remember({ProductName: 'Jellyfin Server', Version: version, Id: 's', ServerName: '家'});
    vm.runInNewContext(read('jellyfinPages.js'), context);
    calls.length = 0;
    const self = {context, calls, told, walls, api, items, lists, events, listeners, body, root, kept, user,
        pages: context.TigerestJellyfinPages, go: address => context.location.hash = '#' + address,
        replace: address => { entries[at] = {key: entries[at].key, hash: '#' + address}; tell('replace'); }, move: by => { at += by; tell('traverse'); },
        // A window of Jellyfin's puts an entry of its own at the same address.
        dialog: () => { entries = entries.slice(0, at + 1); entries.push({key: 'k' + ++keys, hash: entries[at].hash}); at++; tell('push'); },
        said: name => calls.filter(([one]) => one === name), shown: () => (listeners.viewshow || new Set()).forEach(fn => fn())};
    return self;
}
function views(options) {
    const s = page(options), home = [];
    s.home = home;
    s.router = {ready: 0, onViewShow() { this.ready++; }};
    s.views = new s.pages.Views({router: s.router, home: {show: on => home.push(on)}, client: () => s.pages.apiOf(s.api)});
    if (options?.legacyNavigation) {
        delete s.context.navigation;
        s.context.addEventListener = (event, listen) => (s.listeners[event] ||= new Set()).add(listen);
        s.signal = event => s.listeners[event]?.forEach(listen => listen());
    }
    s.views.connect({before: info => s.told.push(['before', info.path, info.params.id || info.params.parentId || info.params.tab || '', info.isBack]), shown: info => s.told.push(['shown', info.path, info.params.id || info.params.parentId || info.params.tab || '', info.isBack]),
        holds: (node, item) => s.told.push(['holds', item.Id])});
    return s;
}

test('a mobile web view without Navigation API visits one work and restores home once', async () => {
    const s = views({legacyNavigation: true});
    s.go('/details?id=show');
    s.signal('popstate'); s.signal('hashchange');
    await until(() => s.told.some(one => one[0] === 'shown' && one[2] === 'show'), 'work');
    assert.equal(s.told.filter(one => one[0] === 'before').length, 1);
    s.move(-1);
    s.signal('popstate'); s.signal('hashchange');
    await until(() => s.told.some(one => one[0] === 'shown' && one[1] === '/home' && one[3]), 'return');
    assert.equal(s.told.filter(one => one[0] === 'before').length, 2);
});

test('an address says what is shown, by the names of Emby', () => {
    const s = page(), place = address => { const {kind, path, params} = s.pages.placeOf(s.pages.read(address)); return [kind, path, plain(params)]; };
    assert.deepEqual(place('/home'), ['home', '/home', {}]);
    assert.deepEqual(place(''), ['home', '/home', {}]);
    assert.deepEqual(place('/home.html'), ['home', '/home', {}]);
    assert.deepEqual(place('/home?tab=1'), ['favorites', '/home', {tab: 'favorites'}]);
    assert.deepEqual(place('/details?id=show&serverId=s'), ['item', '/item', {id: 'show', serverId: 's'}]);
    assert.deepEqual(place('/details'), ['web', '/details', {}], 'a page without an item');
    assert.deepEqual(place('/tv?topParentId=11&collectionType=tvshows'), ['wall', '/plugins/tigerest-wall', {parentId: '11', type: 'tvshows'}]);
    assert.deepEqual(place('/tv.html?topParentId=11'), ['wall', '/plugins/tigerest-wall', {parentId: '11', type: 'tvshows'}]);
    assert.deepEqual(place('/movies?topParentId=12&tigerest=schedule'), ['wall', '/plugins/tigerest-wall', {parentId: '12', type: 'movies', page: 'schedule'}]);
    assert.equal(place('/tv?topParentId=11&tab=3')[0], 'web', 'a tab of Jellyfin\'s own library page');
    assert.equal(place('/tv?topParentId=11&tigerest=own')[0], 'web', 'and the page itself, asked for');
    assert.equal(place('/list?parentId=9')[0], 'web');
    assert.equal(place('/video')[0], 'player');
    for (const path of ['/login', '/login.html', '/selectserver', '/addserver', '/forgotpasswordpin', '/wizardstart']) assert.equal(place(path)[0], 'login', path);
    const off = page({wallOn: false});
    assert.equal(off.pages.placeOf(off.pages.read('/tv?topParentId=11')).kind, 'web', 'the wall switched off: the library stays Jellyfin\'s');
});

test('Jellyfin\'s client answers like Emby\'s', async () => {
    const s = page(), {apiOf} = s.pages, api = apiOf(s.api);
    assert.equal(apiOf(s.api), api, 'one face of one client'); assert.equal(apiOf(api), api); assert.equal(apiOf(null), null);
    assert.equal(api.getUrl('x', {a: 1}), 'http://jf.test/x?a=1');
    // What is written goes to the client itself: Jellyfin's events keep their listeners there.
    s.events.on(api, 'message', () => {});
    assert.equal(s.api.on.message.length, 1);
    // Closed lists.
    await api.getItems('u', {Fields: 'Overview,EndDate,Status,PremiereDate', IncludeItemTypes: 'Series,Game', ExcludeFields: 'x', ParentId: '1', Name: null});
    assert.deepEqual(s.said('getItems').at(-1)[1], {Fields: 'Overview', IncludeItemTypes: 'Series', ParentId: '1'});
    const before = s.calls.length;
    assert.deepEqual(plain(await api.getItems('u', {ListItemIds: 'one'})), {Items: [], TotalRecordCount: 0});
    assert.equal(s.calls.length, before, 'a question Jellyfin cannot answer is not asked');
    assert.deepEqual(plain(await api.getSpecialFeatures('u', 'show')), [{Id: 'extra'}]);
    api.getImageUrl('show', {type: 'Primary', adjustForPixelRatio: false});
    assert.deepEqual(s.said('image')[0][1], {type: 'Primary'});
    assert.equal(api.getItemDownloadUrl('one', 'other'), 'http://jf.test/Items/other/Download?ApiKey=TOKEN', 'a version is an item of its own');
    // Tags that can be opened, streams that name their range.
    s.items.film = {Id: 'film', Type: 'Movie', Tags: ['恋爱'], MediaSources: [{Id: 'a', MediaStreams: [{Type: 'Video', VideoRange: 'HDR', VideoRangeType: 'DOVIWithHDR10'}, {Type: 'Audio'}]}, {Id: 'b', MediaStreams: [{Type: 'Video', VideoRange: 'SDR', VideoRangeType: 'SDR'}]}]};
    const film = plain(await api.getItem('u', 'film'));
    assert.deepEqual(film.TagItems, [{Id: '恋爱', Name: '恋爱'}]);
    assert.deepEqual(film.MediaSources.map(one => one.MediaStreams[0].VideoRange), ['Dolby Vision', 'SDR']);
});

test('whether something was watched is taken from a list since 12, which keeps an old answer for the item', async () => {
    for (const [version, played] of [['12.2.0', true], ['10.11.11', false]]) {
        const s = page({version});
        s.lists.one = {Id: 'one', UserData: {Played: true, PlayCount: 1}};
        const item = await s.pages.apiOf(s.api).getItem('u', 'one');
        assert.deepEqual([item.UserData.Played, item.UserData.PlaybackPositionTicks, s.said('getItems').length], [played, 0, played ? 1 : 0], version);
    }
    // Without the list the item alone has to do.
    const s = page(); s.api.getItems = async () => { throw new Error('no'); };
    assert.equal((await s.pages.apiOf(s.api).getItem('u', 'one')).UserData.Played, false);
    await assert.rejects(s.pages.apiOf(s.api).getItem('u', 'nobody'), {status: 404});
});

test('a mark made here is told as the server would tell it', async () => {
    const s = page(), heard = [];
    start(s);
    const api = s.pages.apiOf(s.api);
    s.events.on(s.api, 'message', (event, message) => heard.push(plain(message)));
    await api.markPlayed('u', ['one'], new Date()); await api.updateFavoriteStatus('u', 'show', true); await api.markUnplayed('u', ['one']);
    assert.deepEqual(s.calls.filter(([name]) => /^(mark|favorite)/.test(name)), [['markPlayed', 'one'], ['favorite', 'show', true], ['markUnplayed', 'one']]);
    assert.deepEqual(heard[0], {MessageType: 'UserDataChanged', Data: {UserId: 'u', UserDataList: [{Played: true, ItemId: 'one', PlaybackPositionTicks: 0}]}});
    assert.equal(heard.length, 3);
    // A server that answers nothing says it itself.
    s.api.markPlayed = async () => undefined;
    await api.markPlayed('u', ['one']);
    assert.equal(heard.length, 3);
});

test('the pages follow the window\'s history', async () => {
    const s = views(); await wait(5);
    assert.deepEqual([s.home, s.told], [[true], []], 'the first place is for nativePages.js to tell');
    s.go('/details?id=show'); await wait(10);
    assert.deepEqual(s.told, [['before', '/item', 'show', false], ['shown', '/item', 'show', false], ['holds', 'show']]);
    assert.deepEqual(s.home, [true, false]); assert.equal(s.router.ready, 1, 'the router may go on');
    const node = s.views.currentViewInfo().view;
    // The same Jellyfin page is used again for another item: another view.
    s.told.length = 0; s.go('/details?id=season'); await wait(10);
    assert.deepEqual(s.told, [['before', '/item', 'season', false], ['shown', '/item', 'season', false], ['holds', 'season']]);
    assert.notEqual(s.views.currentViewInfo().view, node);
    // Back: the view that was there, which has its item.
    s.told.length = 0; s.move(-1); await wait(10);
    assert.deepEqual(s.told, [['before', '/item', 'show', true], ['shown', '/item', 'show', true]]);
    assert.equal(s.views.currentViewInfo().view, node); assert.equal(s.views.currentViewInfo().isRestored, true);
    // A window of Jellyfin's at the same address is no other page, and closing it no return.
    s.told.length = 0; s.dialog(); await wait(10); s.move(-1); await wait(10);
    assert.deepEqual(s.told, []);
    s.move(-1); await wait(10);
    assert.deepEqual([s.told.at(-1), s.home.at(-1)], [['shown', '/home', '', true], true]);
});

test('of several places in a row only the last is shown; an item that takes long is not waited for for ever', async () => {
    const s = views(); await wait(5);
    s.api.slow = 40;
    s.go('/details?id=show'); await wait(1); s.go('/details?id=one'); await wait(120);
    assert.deepEqual(s.told, [['before', '/item', 'one', false], ['shown', '/item', 'one', false], ['holds', 'one']]);
    // What cannot be read is shown all the same: the page says what is wrong.
    s.told.length = 0; s.api.slow = 0; s.go('/details?id=nobody'); await wait(20);
    assert.deepEqual(s.told, [['before', '/item', 'nobody', false], ['shown', '/item', 'nobody', false]]);
    assert.ok(s.calls.some(([name, text]) => name === 'warn' && !/jf\.test|nobody/.test(text)));
});

test('a page of Jellyfin\'s is told of once it is there', async () => {
    const s = views(); await wait(5);
    s.go('/search'); await wait(20);
    assert.deepEqual(s.told, [], 'still being drawn');
    s.shown(); await wait(10);
    assert.deepEqual(s.told, [['before', '/search', '', false], ['shown', '/search', '', false]]);
    assert.equal(s.listeners.viewshow.size, 0);
    // One that never says so comes a moment later.
    s.told.length = 0; s.go('/list?parentId=4'); await until(() => s.told.length === 2, 'the page that never says it is there');
});

test('the wall lives as long as its place in the history, and three of them at most', async () => {
    const s = views(); await wait(5);
    s.context.TigerestNativePages.items.add({Id: '11', Name: '番剧'});
    s.go('/tv?topParentId=11&collectionType=tvshows'); await wait(10);
    const [wall] = s.walls;
    assert.deepEqual(wall.log, [['resume', {parentId: '11', type: 'tvshows'}, {back: false}]]);
    assert.equal(s.context.TigerestWallModel.names.get('11'), '番剧');
    assert.deepEqual(s.said('forget'), [['forget', 's|u|11']], 'a fresh visit starts from the library\'s own view');
    s.go('/details?id=show'); await wait(10);
    assert.deepEqual(wall.log.at(-1), ['pause']);
    s.move(-1); await wait(10);
    assert.deepEqual([wall.log.at(-1), s.walls.length, s.said('forget').length], [['resume', {parentId: '11', type: 'tvshows'}, {refresh: false, back: true}], 1, 1]);
    for (const id of [12, 13, 14]) { s.go('/movies?topParentId=' + id + '&collectionType=movies'); await wait(10); }
    assert.deepEqual([s.walls.length, wall.log.at(-1)], [4, ['destroy']]);
    assert.ok(s.walls.slice(1).every(one => one.log.every(([name]) => name !== 'destroy')));
    s.move(-3); await wait(10);
    assert.equal(s.walls.length, 5, 'made anew where it was given up');
});

test('the commands of an item go by what the user may do', () => {
    const {commandsOf} = page().pages, idsOf = (...args) => plain(commandsOf(...args).map(one => one.id)), ids = (item, user, context) => idsOf(item, user, context, true);
    const episode = {Type: 'Episode', MediaType: 'Video', UserData: {Played: false, PlaybackPositionTicks: 5}, CanDownload: true, MediaSources: [{}]};
    assert.deepEqual(ids(episode, {Policy: {}}, 'card'), ['resume', 'playfrombeginning', 'queuenext', 'queue', 'markplayed', 'favorite', 'removefromresume', 'addtoplaylist', 'download', 'moremediainfo']);
    assert.deepEqual(ids({...episode, UserData: {Played: true, IsFavorite: true}, CanDownload: false}, {Policy: {}}, 'detail'), ['queuenext', 'queue', 'markunplayed', 'unfavorite', 'addtoplaylist', 'moremediainfo']);
    const series = {Type: 'Series', IsFolder: true, UserData: {}, CanDelete: true};
    assert.deepEqual(ids(series, {Policy: {IsAdministrator: true, EnableContentDownloading: true}}, 'card'),
        ['play', 'shuffle', 'queuenext', 'queue', 'markplayed', 'favorite', 'addtocollection', 'addtoplaylist', 'downloadall', 'delete', 'edit', 'editimages', 'identify', 'refresh']);
    assert.ok(ids(series, {Policy: {EnableCollectionManagement: true}}, 'card').includes('addtocollection')); assert.ok(!ids(series, {Policy: {}}, 'card').includes('addtocollection'));
    assert.ok(ids(episode, {Policy: {EnableSubtitleManagement: true}}, 'card').includes('editsubtitles'));
    assert.deepEqual(ids({Type: 'Episode', LocationType: 'Virtual', MediaType: 'Video', UserData: {}}, null, 'card'), ['markplayed', 'favorite', 'addtoplaylist'], 'an episode that is not there is not played');
    // Nothing is playing: Jellyfin would begin with it at once, over the place it was left at.
    assert.deepEqual(idsOf(episode, {Policy: {}}, 'card'), ['resume', 'playfrombeginning', 'markplayed', 'favorite', 'removefromresume', 'addtoplaylist', 'download', 'moremediainfo']);
    const commands = commandsOf(series, {Policy: {IsAdministrator: true}}, 'card', true);
    assert.equal(commands.find(one => one.id === 'delete').name, '删除剧集');
    assert.deepEqual([commands.at(-1).divider, plain(commands.filter(one => one.divider).map(one => one.id))], [false, ['queue', 'favorite', 'delete']]);
});

test('versions are split the way Jellyfin does it', async () => {
    const s = page();
    await s.pages.apiOf(s.api).ungroupVersions('film 1');
    assert.deepEqual(s.said('ajax'), [['ajax', 'DELETE', 'http://jf.test/Videos/film%201/AlternateSources', undefined]]);
});

// start(): the services the native pages get.
function start(s, {home = {}} = {}) {
    const made = {}, playback = {played: [], play: options => { playback.played.push(plain(options)); return Promise.resolve(); }, shuffle: item => { playback.shuffled = item.Id; return Promise.resolve(); },
        getPlaybackMediaSources: async (item, options) => { playback.asked = plain(options); return [{Id: 'a', MediaStreams: [{Type: 'Video', VideoRange: 'HDR', VideoRangeType: 'HLG'}]}]; }};
    const opened = [], router = {onViewShow() {}, show: async (...args) => { opened.push(args); }, goHome: async () => { opened.push(['home']); }, back: () => opened.push(['back']),
        getRouteUrl: (item, options) => { if (item === 'tag') { if (s.context.noTags) throw new Error('no'); return '#/list?type=tag&tag=' + encodeURIComponent(options.tag); } return '#/route/' + (item.Id || item); }};
    s.context._nativePagesPlugin = class { constructor(services) { Object.assign(made, services); } };
    s.context._animeIndexPlugin = class { constructor(services) { made.index = services; } };
    const connections = {currentApiClient: () => s.api};
    const result = s.pages.start({connections, events: s.events, appRouter: router, playbackManager: playback, confirm: 'ask',
        home: {useNative: native => { made.home = native; }, openFavorites: () => { opened.push(['favorites']); return Promise.resolve(); }, show() {}, ...home}});
    return Object.assign(s, {services: made, playback, opened, router, result});
}

test('the router understands Emby\'s addresses', async () => {
    const s = start(page()), {appRouter} = s.services;
    assert.equal(s.context.confirm, 'ask', 'the page of a work has no other way to ask');
    await appRouter.show('/home?tab=favorites'); await appRouter.showFavorites(); await appRouter.show('/home'); await appRouter.show('/details?id=1', {x: 1}); await appRouter.showUserMenu(); appRouter.back();
    assert.deepEqual(plain(s.opened), [['favorites'], ['favorites'], ['home'], ['/details?id=1', {x: 1}], ['/mypreferencesmenu'], ['back']]);
    appRouter.replaceState('#/details?id=2'); assert.deepEqual(s.said('replaceHash'), [['replaceHash', '/details?id=2']]);
    assert.equal(appRouter.getRouteUrl({Type: 'Series', Id: 'show'}), '#/route/show');
    assert.equal(appRouter.getRouteUrl({Type: 'Tag', Name: '恋 爱'}), '#/list?type=tag&tag=' + encodeURIComponent('恋 爱'));
    s.context.noTags = true;
    assert.equal(appRouter.getRouteUrl({Type: 'Tag', Name: '恋爱'}), '#/search?query=' + encodeURIComponent('恋爱'), 'where there is no page for a tag');
    const old = start(page({version: '10.10.7'}));
    old.services.appRouter.showUserMenu(); assert.deepEqual(plain(old.opened), [['/mypreferencesmenu.html']]);
    // The wall's addresses are Jellyfin's.
    const {routes} = s.context.wallOptions, library = {Id: '11', CollectionType: 'tvshows'};
    assert.deepEqual([routes.library(library), routes.own(library)], ['/tv?topParentId=11&collectionType=tvshows', '/tv?topParentId=11&collectionType=tvshows&tigerest=own']);
    await routes.schedule(library); assert.equal(s.context.location.hash, '#/tv?topParentId=11&collectionType=tvshows&tigerest=schedule');
    assert.equal(old.context.wallOptions.routes.library({Id: '12', CollectionType: 'movies'}), '/movies.html?topParentId=12&collectionType=movies');
});

test('playing goes on where it was left, unless said otherwise', async () => {
    const s = start(page()), {playbackManager} = s.services;
    s.items.one.UserData.PlaybackPositionTicks = 900;
    await playbackManager.play({ids: ['one'], serverId: 's'}); await playbackManager.play({ids: ['one'], startPositionTicks: 0}); await playbackManager.play({ids: ['one', 'show']}); await playbackManager.play({ids: ['show']});
    assert.deepEqual(s.playback.played, [{ids: ['one'], serverId: 's', startPositionTicks: 900}, {ids: ['one'], startPositionTicks: 0}, {ids: ['one', 'show']}, {ids: ['show']}]);
    await playbackManager.play({ids: ['show'], shuffle: true}); assert.equal(s.playback.shuffled, 'show');
    // Jellyfin takes the options for given.
    assert.equal((await playbackManager.getPlaybackMediaSources({Id: 'one'}))[0].MediaStreams[0].VideoRange, 'HLG'); assert.deepEqual(s.playback.asked, {});
    // The place is not known: from the start rather than not at all.
    s.api.getItem = async () => { throw new Error('no'); };
    await playbackManager.play({ids: ['one']}); assert.deepEqual(s.playback.played.at(-1), {ids: ['one']});
});

test('from the beginning is the first episode, not the first that was not watched', async () => {
    const s = start(page()), {playbackManager} = s.services, last = () => s.playback.played.at(-1);
    s.items.season = {Id: 'season', Type: 'Season', SeriesId: 'show', IsFolder: true};
    s.context.episodes = [{Id: 'sp', ParentIndexNumber: 0}, {Id: 'missing', ParentIndexNumber: 1, LocationType: 'Virtual'}, {Id: 'e1', ParentIndexNumber: 1}, {Id: 'e2', ParentIndexNumber: 1}];
    await playbackManager.play({ids: ['show'], serverId: 's', startPositionTicks: 0});
    assert.deepEqual(last(), {ids: ['e1'], serverId: 's', startPositionTicks: 0}, 'not a special either');
    assert.deepEqual([s.said('getEpisodes')[0][1], s.said('getEpisodes')[0][2].SeasonId], ['show', undefined]);
    s.context.episodes = [{Id: 'sp', ParentIndexNumber: 0}];
    await playbackManager.play({ids: ['season'], startPositionTicks: 0});
    assert.deepEqual([last().ids, s.said('getEpisodes')[1][1], s.said('getEpisodes')[1][2].SeasonId], [['sp'], 'show', 'season'], 'the season of the specials');
    // Only from the beginning, and only for what has episodes; without a word from the server the show itself has to do.
    await playbackManager.play({ids: ['show']}); await playbackManager.play({ids: ['one'], startPositionTicks: 0});
    assert.equal(s.said('getEpisodes').length, 2);
    s.api.getEpisodes = async () => { throw new Error('no'); };
    await playbackManager.play({ids: ['show'], startPositionTicks: 0}); assert.deepEqual(last(), {ids: ['show'], startPositionTicks: 0});
});

test('a theme video is not played below a native page, a song is', async () => {
    const s = start(page({address: '/details?id=show'})), {playback} = s, video = {Id: 'v', ExtraType: 'ThemeVideo'}, song = {Id: 'm', ExtraType: 'ThemeSong'};
    let began = false; playback.play({items: [video], fullscreen: false}).then(() => { began = true; }); await wait(5);
    assert.deepEqual([playback.played.length, began], [0, false], 'nor does Jellyfin count it as running');
    await playback.play({items: [song], fullscreen: false}); assert.equal(playback.played.length, 1);
    // A page of Jellyfin's own keeps it.
    s.context.TigerestNativePages.items.add({Id: 'box', Type: 'BoxSet'}); s.go('/details?id=box'); await playback.play({items: [video]}); assert.equal(playback.played.length, 2);
    s.go('/details?id=show'); await playback.play({ids: ['one']}); assert.equal(playback.played.length, 3);
});

test('commands: the client\'s own ways first, Jellyfin\'s hidden sheet for the rest', async () => {
    const s = start(page({user: {Id: 'u', Policy: {IsAdministrator: true}}})), {menus} = s.services, item = plain(s.items.one);
    const offered = async () => plain(await menus.of(item, 'card')).map(one => one.id);
    assert.ok((await offered()).includes('edit')); assert.ok(!(await offered()).includes('queue'));
    s.playback.canQueue = one => one.MediaType === 'Audio'; assert.ok(!(await offered()).includes('queuenext'), 'music is playing');
    s.playback.canQueue = one => one.MediaType === 'Video'; assert.ok((await offered()).includes('queuenext'));
    assert.deepEqual(plain(await menus.run(item, 'markplayed', {context: 'card'})), {command: 'markplayed', updated: true});
    assert.deepEqual(s.said('setPlayed'), [['setPlayed', {id: 'one', played: true}]]);
    assert.deepEqual(plain(await menus.run(item, 'queuenext', {context: 'card'})), {command: 'queuenext', updated: false});
    assert.deepEqual(s.said('queue'), [['queue', {id: 'one', next: true}]]);
    await menus.run(item, 'removefromresume', {context: 'card'});
    assert.deepEqual(s.said('ajax'), [['ajax', 'POST', 'http://jf.test/UserItems/one/UserData?userId=u', '{"PlaybackPositionTicks":0}']]);
    const old = start(page({version: '10.8.13'}));
    await old.services.menus.run(item, 'removefromresume', {context: 'card'}); assert.equal(old.said('ajax')[0][2], 'http://jf.test/Users/u/Items/one/UserData');
    // Jellyfin opens its sheet for the button of a card; the command is pressed in it.
    const pressed = [], append = s.body.appendChild;
    s.body.appendChild = node => {
        append.call(s.body, node);
        const button = node.all().find(one => one.getAttribute('data-action') === 'menu');
        if (button) button.onclick = () => {
            const card = node.children[0], sheet = new Node('div'); sheet.className = 'actionSheet';
            assert.ok(s.root.has('tg-jellyfin-sheet'), 'unseen');
            pressed.push(['open', node.is, card.getAttribute('data-id'), card.getAttribute('data-type')]);
            for (const id of ['edit', 'identify']) { const entry = new Node('button'); entry.className = 'actionSheetMenuItem'; entry.setAttribute('data-id', id); entry.onclick = () => { pressed.push(id); sheet.remove(); }; sheet.append(entry); }
            append.call(s.body, sheet);
        };
        return node;
    };
    // Its window is a moment in coming, and the command ends with it.
    const all = s.context.document.querySelectorAll; let open = false, done = false;
    s.context.document.querySelectorAll = selector => selector.startsWith('.dialogContainer') ? open ? [new Node('div')] : [] : all(selector);
    setTimeout(() => { open = true; }, 600);
    const editing = menus.run(item, 'edit', {context: 'card', rect: {x: 10, y: 20, w: 30, h: 40}}).then(did => { done = true; return did; });
    await until(() => open, 'the window'); await wait(1800); assert.equal(done, false, 'the wall would look before anything was changed');
    open = false;
    assert.deepEqual(plain(await editing), {command: 'edit', updated: false});
    assert.deepEqual(pressed, [['open', 'emby-itemscontainer', 'one', 'Episode'], 'edit']);
    assert.equal(s.root.has('tg-jellyfin-sheet'), false);
    // A command it does not have: the sheet stays there to choose from.
    pressed.length = 0; await menus.run(item, 'editimages', {context: 'card'});
    assert.deepEqual([pressed.length, s.root.querySelectorAll('.actionSheet').length, s.root.has('tg-jellyfin-sheet')], [1, 1, false]);
});

test('the bar: what Jellyfin has in its own, the owner\'s links, and the pages of the administrator', async () => {
    const s = page({user: {Id: 'u', Policy: {IsAdministrator: true}}}), button = label => Object.assign(new Node('button'), {title: label, onclick: () => s.calls.push(['pressed', label])});
    // The home hides the older header: the button in it has no place then, and is offered all the same.
    s.context.buttons = [Object.assign(button('投屏'), {hidden: true}), Object.assign(button('藏起来的'), {away: true}), button('')];
    s.context.links = [{name: '求片', url: 'http://ask.test'}, {name: '没有地址'}];
    start(s);
    const bar = await s.services.menus.bar();
    assert.deepEqual(plain(bar.map(one => one.name)), ['投屏', '求片', '控制台', '元数据管理']);
    await s.services.menus.run(null, bar[0].id, {}); assert.deepEqual(s.said('pressed'), [['pressed', '投屏']]);
    await s.services.menus.run(null, bar[2].id, {}); assert.deepEqual(plain(s.opened), [['/dashboard']]);
    await assert.rejects(s.services.menus.run(null, '9', {}), {code: 'gone'});
    // In the newer layout the older header lies there unused, with the same buttons.
    s.context.modern = true; s.context.newer = [button('一起看'), Object.assign(button('没画出来的'), {hidden: true})];
    assert.deepEqual(plain((await s.services.menus.bar()).map(one => one.name)), ['一起看', '求片', '控制台', '元数据管理']);
    const guest = page(); guest.context.links = undefined; start(guest);
    assert.deepEqual(plain(await guest.services.menus.bar()), []);
});

test('deleting: the page leads back once it is gone, the wall looks again', async () => {
    const s = start(page()), {menus} = s.services, item = plain(s.items.one); let removes = 0;
    s.context.document.querySelectorAll = selector => selector === '.actionSheet' && s.sheet ? [s.sheet] : [];
    const append = s.body.appendChild;
    s.body.appendChild = node => { append.call(s.body, node); const button = node.all().find(one => one.getAttribute('data-action') === 'menu');
        if (button) button.onclick = () => { const entry = new Node('button'); entry.className = 'actionSheetMenuItem'; entry.setAttribute('data-id', 'delete'); entry.onclick = () => { s.sheet = null; if (removes !== null) setTimeout(() => { delete s.items.one; }, removes); }; s.sheet = new Node('div'); s.sheet.append(entry); }; return node; };
    s.context.view = {itemId: 'one'};
    const gone = []; s.events.on(s.raw || s.api, 'message', (event, message) => gone.push(plain(message)));
    assert.deepEqual(plain(await menus.run(item, 'delete', {context: 'detail'})), {command: 'delete', updated: false, slow: false});
    await until(() => s.said('back').length, 'the way back');
    assert.deepEqual(s.said('back'), [['back', {}]]);
    await until(() => gone.length, 'the word to the wall behind it');
    assert.deepEqual([gone.length, gone[0].MessageType, gone[0].Data.ItemsRemoved], [1, 'LibraryChanged', ['one']], 'the server says so half a minute later');
    // A long show on a slow disk: the server is still at it when the window has long gone.
    s.items.one = plain(item); removes = 4500; s.calls.length = 0;
    assert.equal((await menus.run(item, 'delete', {context: 'detail'})).slow, true, 'the wall is to look once more');
    assert.deepEqual(s.said('back'), []);
    await until(() => s.said('back').length, 'the way back');
    // Somewhere else by then: nobody is led anywhere, the wall hears of it.
    await wait(50); s.items.one = plain(item); removes = null; s.calls.length = 0; gone.length = 0;
    assert.equal((await menus.run(item, 'delete', {context: 'detail'})).slow, true);
    s.context.view = {itemId: 'show'}; await wait(1300); assert.equal(gone.length, 0, 'it is still there');
    delete s.items.one; for (const end = Date.now() + 7000; !gone.length && Date.now() < end;) await wait(50);
    assert.deepEqual([s.said('back'), gone.map(one => one.Data.ItemsRemoved)], [[], [['one']]]);
    // Back by themself before the client got to it.
    s.items.one = plain(item); removes = 0; s.calls.length = 0; gone.length = 0; s.context.view = {itemId: 'one'};
    const asked = menus.run(item, 'delete', {context: 'detail'}); await wait(900); s.context.view = {itemId: 'show'};
    assert.equal((await asked).slow, false); await wait(50);
    assert.deepEqual([s.said('back'), gone.length], [[], 1]);
});

// jellyfinPlugin.js on the desktop.
function plugin({version = '12.2.0', address = '/home'} = {}) {
    const s = page({version, address}), galleries = [], pages = s.context.TigerestNativePages, attach = [];
    const answer = {}; answer.ready = new Promise(resolve => { answer.say = on => { s.on = on; resolve(on); if (on) attach.forEach(fn => fn()); }; });
    Object.assign(pages, {enabled: () => s.on === true, on: (name, fn) => attach.push(fn), ready: answer.ready, covering: () => s.on === true});
    const tab = new Node('div'); tab.id = 'homeTab'; tab.closest = () => null; tab.prepend = node => tab.append(node); s.body.append(tab);
    Object.assign(s.context, {addEventListener() {}, removeEventListener() {}, TigerestHomeGallery: class { constructor(host, options) { this.host = host; this.options = options; this.log = []; galleries.push(this); } start() { this.log.push('start'); } stop() { this.log.push('stop'); } destroy() { this.log.push('destroy'); } }});
    s.context.document.querySelectorAll = selector => selector === '[id="homeTab"]' ? [tab] : [];
    s.context.location.replace = url => s.replace(url.split('#')[1]); Object.defineProperty(s.context.location, 'href', {get: () => 'http://jf.test/web/index.html' + s.context.location.hash});
    s.context._nativePagesPlugin = class { constructor(services) { s.services = services; services.views.connect({before() {}, shown() {}, holds() {}}); } };
    s.context.TigerestHomeMotion = {attach: options => { s.motion = options; return () => {}; }, setGallery() {}, reset() {}};
    vm.runInNewContext(read('jellyfinPlugin.js'), s.context);
    s.messages = []; s.asked = []; s.silenced = 0;
    s.api.subscribe = (types, fn) => { s.asked.push(plain(types)); s.push = fn; return () => { s.silenced++; }; };
    s.connections = {currentApiClient: () => s.api};
    s.router = {show: async () => {}, goHome: async () => { s.wentHome = true; }, onViewShow() {}, getRouteUrl: () => ''};
    s.events.on(s.api, 'message', (event, message) => s.messages.push(plain(message)));
    s.plugin = new s.context._tigerestJellyfinPlugin({events: s.events, appRouter: s.router, playbackManager: {}, confirm: s.confirmed = async () => {}, ServerConnections: s.connections});
    return Object.assign(s, {galleries, tab, say: answer.say});
}

for (const [version, homeAt] of [['12.2.0', '/home'], ['10.9.11', '/home.html']]) test('the home waits for the word on the native pages, and lives beside Jellyfin\'s page with them: ' + version, async () => {
    const s = plugin({version, address: homeAt}); await wait(5);
    assert.equal(s.galleries.length, 0, 'neither home before it is known');
    s.say(true); await wait(10);
    assert.equal(s.galleries.length, 1);
    const [gallery] = s.galleries;
    assert.deepEqual([gallery.host.parentElement, gallery.host.style.display, gallery.log], [s.body, 'none', ['start']]);
    assert.equal(gallery.options.apiProvider(), s.pages.apiOf(s.api));
    assert.equal(s.context.confirm, s.confirmed, 'the work page asks its questions with Jellyfin\'s own dialog');
    s.go('/details?id=show'); await wait(15); assert.deepEqual(gallery.log, ['start', 'stop']);
    s.move(-1); await wait(15); assert.deepEqual([gallery.log, s.galleries.length], [['start', 'stop', 'start'], 1]);
    await s.plugin.home.openFavorites(); assert.equal(s.context.location.hash, '#' + homeAt + '?tab=1', 'a place of its own');
    assert.equal(s.motion.viewManager.currentViewInfo().path, '/home?tab=favorites', 'by Emby\'s name for those that ask');
    s.move(-1); await wait(15); assert.equal(s.context.location.hash, '#' + homeAt);
    // The way back from a work goes by Emby's addresses.
    s.go('/details?id=show'); await wait(15);
    s.motion.pageJs.replace('/home?tab=favorites'); assert.equal(s.context.location.hash, '#' + homeAt + '?tab=1');
    s.motion.pageJs.replace('/home'); assert.equal(s.context.location.hash, '#' + homeAt);
    await wait(15); assert.equal(gallery.log.at(-1), 'start');
    s.plugin.home.destroy();
});

test('without native pages everything stays on Jellyfin\'s own', async () => {
    const s = plugin(); s.say(false); await wait(10);
    assert.equal(s.services, undefined);
    assert.deepEqual([s.galleries.length, s.galleries[0].host.parentElement === s.tab, s.galleries[0].log], [1, true, ['start']]);
    s.plugin.home.destroy();
});

test('since 12 the server is asked for its messages, anew for each user and not while nobody is signed in', async () => {
    const s = plugin(); s.say(true); await wait(5);
    assert.deepEqual(s.asked, [['UserDataChanged', 'LibraryChanged']]);
    s.push({MessageType: 'LibraryChanged', Data: {}}); assert.deepEqual(s.messages, [{MessageType: 'LibraryChanged', Data: {}}]);
    s.events.trigger(s.connections, 'localusersignedout', [{}]); assert.equal(s.silenced, 1);
    s.events.trigger(s.connections, 'localusersignedin', [{}]); assert.deepEqual([s.asked.length, s.silenced], [2, 1]);
    s.events.trigger(s.connections, 'localusersignedin', [{}]); assert.deepEqual([s.asked.length, s.silenced], [3, 2]);
    s.plugin.home.destroy();
});
