// The home in the web page while native pages draw it: no page of its own is
// built, its two dialogs open over the native one and report to the model, a
// refusal brings the page back, and a late answer changes it over. The bridge
// is the real script (nativePages.js) with a made-up client behind it.
const assert = require('node:assert/strict'), path = require('node:path');
const withBrowser = require('./community_browser.cjs'), root = path.resolve(__dirname, '..');
const scripts = ['homeData', 'homeGallery', 'nativePages', 'homeModel'];
const stage = `
    const answers = new URLSearchParams(location.search), published = [], answered = new Map(), signals = {};
    const signal = name => ({connect: fn => { signals[name] = fn; }});
    const native = {requested: signal('requested'), cancelled: signal('cancelled'), covering: signal('covering'),
        attach(info, done) { window.attached = info; setTimeout(() => done({accepted: !answers.has('refuse'), epoch: 1, reason: 'off'}), Number(answers.get('late')) || 0); },
        publish(epoch, topic, json) { published.push({topic, data: JSON.parse(json)}); }, answer(epoch, id, ok, json) { answered.set(id, {ok, result: JSON.parse(json)}); }};
    window.published = published;
    window.ask = async (method, args = {}) => { const id = String(Math.random()); signals.requested(1, id, method, JSON.stringify(args)); while (!answered.has(id)) await new Promise(r => setTimeout(r, 5)); return answered.get(id); };
    window.cover = on => signals.covering(1, on, on ? 'home' : '');
    window.last = topic => published.filter(one => one.topic === topic).at(-1)?.data;
    window.until = async test => { for (let i = 0; i < 400; i++) { const value = await test(); if (value) return value; await new Promise(r => setTimeout(r, 10)); } return null; };
    window.apiPromise = new Promise(done => document.addEventListener('DOMContentLoaded', () => setTimeout(() => done({nativePages: native}), 50)));   // the web channel answers after all scripts ran
    window.TigerestServer = {kind: 'emby', version: '4.9', identity: {name: 'fixture'}, ready: Promise.resolve('emby')};
    window.jmpInfo = {settings: {home: {displayOrder: 'resume', summaryEntry: 'continue', libraryLayout: ''}, main: {}}, settingsUpdate: [], scriptPath: ''};`;
const page = `<!doctype html><meta charset="utf-8"><style>body{margin:0;background:#10131a;color:#fff}</style><body><div id="home"><p id="mark">page</p><div id="host"></div></div><script>${stage}</script>
    ${scripts.map(name => `<script src="/${name}.js"></script>`).join('')}<script>
    const picture = {Primary: 'p'}, work = (Id, Name) => ({Id, Name, Type: 'Series', ProductionYear: 2025, DateCreated: '2026-12-01T00:00:00Z', ImageTags: picture, UserData: {Played: false}});
    const folders = [['a', '番剧', 'tvshows'], ['m', '电影', 'movies'], ['s', '剧集', 'tvshows']].map(([Id, Name, CollectionType]) => ({Id, Name, CollectionType, Type: 'CollectionFolder'}));
    window.fixtureUser = answers.has('restore') ? '' : 'one';
    const api = {serverId: () => 'srv', serverAddress: () => location.origin, getCurrentUserId: () => window.fixtureUser, isLoggedIn: () => !!window.fixtureUser, getUserViews: async () => ({Items: folders}), getResumableItems: async () => ({Items: []}),
        getItems: async (user, query) => query.Limit === 0 ? {Items: [], TotalRecordCount: 3} : {Items: query.IsPlayed || query.Ids ? [] : [work(query.ParentId + '1', '作品一'), work(query.ParentId + '2', '作品二')]},
        getImageUrl: (id, options) => location.origin + '/Items/' + id + '/Images/' + options.type + '?maxWidth=' + options.maxWidth + '&tag=' + (options.tag || '')};
    const events = {on() {}, off() {}}, router = {showItem() {}, showSearch() {}};
    new window._nativePagesPlugin({connectionManager: {currentApiClient: () => api}, events, playbackManager: {}, viewManager: {currentViewInfo: () => null}, appRouter: router});
    window.gallery = new TigerestHomeGallery(document.getElementById('host'), {apiProvider: () => api, router, playback: {play: async () => {}}, openFavorites() {}});
    window.started = gallery.start({});
    </script>`;
const routes = {'/': {type: 'text/html; charset=utf-8', body: page}};
for (const name of scripts) routes['/' + name + '.js'] = {path: path.join(root, 'native', name + '.js')};

withBrowser(routes, async ({evaluate, call}) => {
    await call('Emulation.setDeviceMetricsOverride', {width: 1280, height: 800, deviceScaleFactor: 1, mobile: false});
    const state = () => evaluate(`({built: document.querySelectorAll('#host .tg-home-bar').length, nodes: document.querySelectorAll('#host *').length, home: document.querySelector('#host > .tg-home')?.className || '',
        active: document.body.classList.contains('tg-home-active'), dialogs: document.querySelectorAll('.tg-home-dialog').length, enabled: TigerestNativePages.enabled()})`);
    await evaluate('started.then(() => true)');
    assert.deepEqual(await state(), {built: 0, nodes: 1, home: 'tg-home tg-home-native tg-entered tg-ready', active: true, dialogs: 0, enabled: true}, 'classes only');
    const methods = await evaluate('attached.methods');
    for (const name of ['home.start', 'home.folder', 'home.summary', 'home.move', 'home.layout', 'home.retry', 'home.refresh', 'home.open', 'home.play', 'home.library', 'home.broadcast', 'home.go']) assert.ok(methods.includes(name), name);
    const row = await evaluate(`until(() => last('home.row')?.row === 'recent' && last('home.row'))`);
    assert.deepEqual([row.state, row.ids, row.library.name], ['ready', ['a1', 'a2'], '番剧']);
    assert.equal(await evaluate(`TigerestNativePages.items.get('a1').Name`), '作品一', 'the bridge knows the works');
    console.log('no page is built, the model speaks through the bridge');

    // ---- 整理首页 over the native page ----
    await evaluate('cover(true), true');
    assert.deepEqual((await evaluate(`ask('ui', {open: 'homeOrganize'})`)), {ok: true, result: {opened: true}});
    const seen = selector => evaluate(`until(() => document.querySelector('${selector}')?.getClientRects().length).then(() => new Promise(r => setTimeout(r, 60))).then(() => { const node = document.querySelector('${selector}'), box = node?.getBoundingClientRect();
        return node && {visible: node.checkVisibility({visibilityProperty: true}), hit: node.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2)), page: document.getElementById('mark').checkVisibility({visibilityProperty: true})}; })`);
    assert.deepEqual(await evaluate(`new Promise(r => setTimeout(r, 60)).then(() => true)`), true);
    assert.deepEqual(await seen('.tg-organize'), {visible: true, hit: true, page: false}, 'the dialog shows while the page under it is hidden');
    assert.equal(await evaluate(`until(() => last('overlay')?.open === true && last('overlay').why)`), 'dialog');
    await evaluate(`(() => { const rows = [...document.querySelectorAll('.tg-organize-row')]; window.names = rows.map(row => row.querySelector('strong').textContent);
        rows[1].querySelector('[data-edit=up]').click(); document.querySelectorAll('.tg-organize-row')[2].querySelector('[data-edit=show]').click(); document.querySelector('.tg-organize [data-done]').click(); return true; })()`);
    assert.deepEqual(await evaluate('names'), ['番剧', '电影', '剧集', '我的收藏']);
    const order = await evaluate(`last('home.folders')`);
    assert.deepEqual([order.reason, order.items.map(one => [one.id, one.visible])], ['order', [['m', true], ['a', true], ['s', false], ['tigerest-favorites', true]]]);
    assert.ok(await evaluate(`until(() => !document.querySelector('.tg-home-dialog'))`));      // it has a way out of its own
    assert.match(await evaluate('jmpInfo.settings.home.libraryLayout'), /srv\/one/);
    console.log('整理首页 opens over the native page and reports');

    // ---- a banner of the viewer's own ----
    assert.deepEqual((await evaluate(`ask('ui', {open: 'homeBanner', id: 'm'})`)).result, {opened: true});
    await evaluate(`new Promise(r => setTimeout(r, 60)).then(() => true)`);
    assert.deepEqual(await seen('.tg-banner-editor'), {visible: true, hit: true, page: false});
    await evaluate(`(async () => { const canvas = Object.assign(document.createElement('canvas'), {width: 2600, height: 900}), context = canvas.getContext('2d');
        context.fillStyle = '#d33'; context.fillRect(0, 0, 1300, 900); context.fillStyle = '#3d3'; context.fillRect(1300, 0, 1300, 900);
        const file = new File([await new Promise(r => canvas.toBlob(r, 'image/png'))], 'b.png', {type: 'image/png'}), list = new DataTransfer(); list.items.add(file);
        const input = document.querySelector('.tg-banner-editor input[type=file]'); input.files = list.files; input.dispatchEvent(new Event('change'));
        await until(() => !document.querySelector('.tg-banner-editor [data-save]').disabled); document.querySelector('.tg-banner-editor [data-save]').click(); return true; })()`);
    const banner = await evaluate(`until(() => last('home.banner')?.picture && last('home.banner')).then(async one => { const image = new Image(); image.src = one.picture; await image.decode();
        const canvas = Object.assign(document.createElement('canvas'), {width: image.width, height: image.height}), context = canvas.getContext('2d'); context.drawImage(image, 0, 0);
        return {id: one.id, x: one.x, y: one.y, type: one.picture.slice(0, 23), width: image.width, height: image.height, left: context.getImageData(20, 20, 1, 1).data[0] > 180, right: context.getImageData(image.width - 20, 20, 1, 1).data[1] > 180}; })`);
    assert.ok(Math.abs(banner.height - 1280 * 900 / 2600) <= 1, JSON.stringify(banner));
    delete banner.height;
    assert.deepEqual(banner, {id: 'm', x: 50, y: 50, type: 'data:image/jpeg;base64,', width: 1280, left: true, right: true});
    assert.ok(await evaluate(`until(() => !document.querySelector('.tg-home-dialog'))`), 'saved and closed');
    assert.deepEqual((await evaluate(`ask('ui', {open: 'homeBanner', id: 'nothing'})`)).result, {opened: false});
    const again = await evaluate(`(async () => { published.length = 0; const {result} = await ask('home.start'); return {result, topics: [...new Set(published.map(one => one.topic))].sort(), banner: last('home.banner').picture.length > 1000}; })()`);
    assert.deepEqual(again, {result: {active: true}, topics: ['home.banner', 'home.bar', 'home.folders', 'home.prefs', 'home.row', 'home.status', 'home.today'], banner: true});
    // Taken away again, straight from the saved one.
    await evaluate(`(async () => { await ask('ui', {open: 'homeBanner', id: 'm'}); document.querySelector('.tg-banner-editor [data-restore]').click(); document.querySelector('.tg-banner-editor [data-save]').click(); return true; })()`);
    assert.deepEqual(await evaluate(`until(() => last('home.banner').picture === '' && last('home.banner'))`), {id: 'm', picture: '', x: 50, y: 50});
    console.log('a banner comes over as a JPEG of 1280, and goes');

    // ---- the picture of a banner has the shape of the folder's card, which only the native page knows ----
    const shape = () => evaluate(`until(() => document.querySelector('.tg-banner-editor .tg-banner-art')).then(node => { const ratio = node.style.aspectRatio; document.querySelector('.tg-banner-editor [data-dismiss]').click(); return ratio; })`);
    const closed = () => evaluate(`until(() => !document.querySelector('.tg-banner-editor'))`);
    await closed();
    await evaluate(`ask('ui', {open: 'homeBanner', id: 'm', ratio: 2.4}).then(() => true)`);
    assert.equal(await shape(), '2.4 / 1'); await closed();
    const inside = ratio => evaluate(`(async () => { await ask('ui', {open: 'homeOrganize'${ratio ? ', ratio: ' + ratio : ''}}); document.querySelector('.tg-organize [data-edit=banner]').click(); return true; })()`);
    await inside('');
    assert.equal(await shape(), '2.4 / 1', 'opened from 整理首页 it has the shape told last'); await closed();
    await evaluate(`(async () => { document.querySelector('.tg-organize [data-dismiss]').click(); return until(() => !document.querySelector('.tg-organize')); })()`);
    await inside(3.2);
    assert.equal(await shape(), '3.2 / 1', 'or the one told with it'); await closed();
    await evaluate(`(async () => { document.querySelector('.tg-organize [data-dismiss]').click(); return until(() => !document.querySelector('.tg-organize')); })()`);

    // ---- leaving with a dialog open ----
    await evaluate(`ask('ui', {open: 'homeOrganize'}).then(() => { gallery.stop(); return true; })`);
    assert.deepEqual(await state(), {built: 0, nodes: 1, home: 'tg-home tg-home-native tg-entered', active: false, dialogs: 0, enabled: true});
    assert.equal((await evaluate(`ask('ui', {open: 'homeOrganize'})`)).result?.opened, false);
    await evaluate(`gallery.start({}).then(() => { gallery.destroy(); return true; })`);
    assert.equal((await state()).nodes, 0);

    // ---- refused: the page as ever ----
    const open = async query => { await call('Page.navigate', {url: await evaluate('location.origin') + '/?' + query}); for (let i = 0; i < 200 && !await evaluate(`location.search === '?${query}' && !!window.started`).catch(() => false); i++) await new Promise(r => setTimeout(r, 20)); };
    // Jellyfin can restore its session after the native home has mounted.
    // The model reloads in place. The editor must follow the same identity.
    await open('restore=1');
    await evaluate('started.then(() => true)');
    assert.equal(await evaluate('TigerestHomeModel.current.state'), 'signed-out');
    const restore = user => evaluate(`(async () => {
        window.fixtureUser = '${user}';
        TigerestHomeModel.current.account({key: window.fixtureUser});
        return until(() => TigerestHomeModel.current.state === 'ready');
    })()`);
    assert.equal(await restore('one'), true);
    assert.deepEqual((await evaluate(`ask('ui', {open: 'homeBanner', id: 'm'})`)).result, {opened: true});
    assert.equal(await restore('two'), true);
    assert.equal((await state()).dialogs, 0, 'previous account cannot leave its editor open');
    assert.equal(await evaluate("gallery.bannerKey(gallery.folder('m'))"), 'srv|two|m');
    assert.deepEqual((await evaluate(`ask('ui', {open: 'homeBanner', id: 'm'})`)).result, {opened: true});

    await open('refuse=1');
    await evaluate('started.then(() => true)');
    let now = await state();
    assert.deepEqual([now.built, now.active, now.enabled], [1, true, false]);
    assert.ok(await evaluate(`until(() => document.querySelectorAll('#host .tg-cover').length >= 2)`), 'its works are drawn');
    assert.equal(await evaluate(`published.length`), 0);
    assert.equal(await evaluate(`TigerestHomeGallery.organize() && document.querySelector('.tg-home .tg-organize').open`), true, 'its dialogs stay inside it');
    // ---- an answer after the page was built ----
    await open('late=2200');
    assert.ok(await evaluate(`until(() => document.querySelectorAll('#host .tg-home-bar').length === 1)`), 'the page does not wait for ever');
    assert.ok(await evaluate(`until(() => !!document.querySelector('#host > .tg-home-native.tg-ready'))`), 'then it makes room');
    now = await state();
    assert.deepEqual([now.built, now.nodes, now.active, now.enabled], [0, 1, true, true]);
    console.log('refused: the web page; answered late: changed over');
}).catch(error => { console.error(error); process.exitCode = 1; });
