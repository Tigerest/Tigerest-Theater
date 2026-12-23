// The poster wall while the client's native pages draw it: the page's scripts in the order of the client, the
// real bridge (native/nativePages.js) with a made-up client behind it, and the made-up Emby of the web page's
// test. Nothing is drawn in the page; opening, filters, the schedule, playing and the way back go through the
// bridge. What the messages say is in test_wall_model.js.
//
//   node tests/test_anime_wall_native_ui.cjs <browser or client> [--webengine]
const assert = require('node:assert/strict'), path = require('node:path');
const withBrowser = require('./community_browser.cjs'), cases = require('../apple/tools/anime_index_cases.cjs');
const root = path.resolve(__dirname, '..'), scripts = ['homeData.js', 'librarySearchData.js', 'librarySearch.js', 'animeIndex.js', 'animeWall.js', 'homeTransitions.js', 'homeMotion.js', 'nativePages.js', 'wallModel.js'];
const stage = `
    // The client has put its own copies in, without native pages.
    for (const name of ['TigerestNativePages', '_nativePagesPlugin', 'TigerestAnimeIndex', '_animeIndexPlugin', 'TigerestAnimeWall', 'TigerestWallModel', 'TigerestHomeMotion', 'TigerestHomeTransitions', 'TigerestHomeGallery']) delete window[name];
    const slow = new URLSearchParams(location.search).get('late'), published = [], answered = new Map(), signals = {}, signal = name => ({connect: fn => { signals[name] = fn; }});
    window.native = {requested: signal('requested'), cancelled: signal('cancelled'), covering: signal('covering'),
        attach(info, done) { window.attached = info; setTimeout(() => done({accepted: true, epoch: 1}), Number(slow) || 0); },
        publish(epoch, topic, json) { published.push({topic, data: JSON.parse(json)}); }, answer(epoch, id, ok, json) { answered.set(id, {ok, result: JSON.parse(json)}); }};
    let count = 0;
    window.published = published;
    window.ask = async (method, args = {}) => { const id = 'q' + ++count; signals.requested(1, id, method, JSON.stringify(args)); while (!answered.has(id)) await new Promise(r => setTimeout(r, 5)); return answered.get(id); };
    window.last = topic => published.filter(one => one.topic === topic).at(-1)?.data;
    window.until = async test => { for (let i = 0; i < 400; i++) { const value = await test(); if (value) return value; await new Promise(r => setTimeout(r, 10)); } return null; };
    window.apiPromise = new Promise(done => addEventListener('load', () => setTimeout(() => done({nativePages: native}), 50)));   // the web channel answers after all scripts ran
    window.TigerestServer = {kind: 'emby', version: '4.9', identity: {name: 'fixture'}, ready: Promise.resolve('emby')};
    window.jmpInfo = {settings: {main: {animeWall: true, animeMetadata: true}}, settingsUpdate: [], scriptPath: ''};`;
const routes = {
    '/': {type: 'text/html; charset=utf-8', body: `<!doctype html><meta charset="utf-8"><style>html,body{margin:0;height:100%}.view{position:absolute;inset:0}.hide{display:none!important}</style><div class="mainAnimatedPages"></div>
<script>${stage}</script><script src="/data.js"></script>${scripts.map(name => `<script src="/native/${name}"></script>`).join('')}<script src="/fixture.js"></script>
<script>if (!slow) fixture.api.getImageUrl = (id, options) => location.origin + '/Items/' + id + '/Images/' + options.type + '?maxWidth=' + options.maxWidth + '&tag=' + options.tag;
new window._nativePagesPlugin({connectionManager: fixture.connectionManager, events: {on() {}, off() {}}, playbackManager: {play: async options => { fixture.state.played.push(options); if (fixture.state.fails) throw fixture.state.fails; }}, viewManager: fixture.viewManager, appRouter: fixture.router});</script>`},
    '/data.js': {body: 'window.WALL_DATA=' + JSON.stringify({...cases.fixture(), zone: cases.ZONE}) + ';'},
    '/fixture.js': {path: path.join(__dirname, 'fixtures/anime_wall_page.js')},
};
for (const name of scripts) routes['/native/' + name] = {path: path.join(root, 'native', name)};

withBrowser(routes, async ({evaluate, call}) => {
    const drawn = () => evaluate(`({native: Boolean(fixture.page()?.native), nodes: document.querySelectorAll('.tgw,.tw-card').length, active: document.body.classList.contains('tigerest-wall-active')})`);
    const topics = () => evaluate(`published.splice(0).map(one => one.topic).filter(topic => topic.startsWith('wall.'))`);
    assert.ok(await evaluate(`until(() => fixture.store.enabled() && TigerestNativePages.enabled())`), 'the native pages are on');
    const methods = await evaluate('attached.methods');
    assert.deepEqual((await evaluate('TigerestWallModel.METHODS')).filter(name => !methods.includes('wall.' + name)), [], 'the client hears of every call');
    await evaluate(`fixture.router.show('/home')`);
    await evaluate('fixture.openLibrary(0)');
    assert.ok(await evaluate(`until(() => last('wall.works')?.complete && last('wall.view')?.order.length === 34)`), 'the works of the library arrive');
    assert.ok(await evaluate(`until(() => { const {shelf} = fixture.page().model; return !shelf.busy && !shelf.learning && !shelf.refreshing; })`), 'the library was read');
    assert.deepEqual(await drawn(), {native: true, nodes: 0, active: true}, 'and nothing is drawn in the page');
    const first = await evaluate(`({open: last('wall.open'), strip: last('wall.strip'), focus: last('wall.view').focus})`);
    assert.deepEqual([first.open.lib, first.open.name, first.open.images.checked, first.strip.id], ['11', '番剧', true, first.focus]);
    assert.match(first.open.images.template, /\{id\}.*\{width\}|\{width\}.*\{id\}/);
    await topics();
    const filtered = await evaluate(`ask('wall.facet', {lib: '11', key: 'year', value: '2024'})`);
    assert.equal(filtered.ok, true);
    assert.deepEqual(await topics(), ['wall.view', 'wall.strip']);
    assert.equal((await evaluate(`ask('wall.facet', {lib: '99', key: 'year', value: '2024'})`)).result.code, 'gone');
    assert.equal((await evaluate(`ask('wall.schedule', {lib: '11', on: true})`)).ok, true);
    assert.deepEqual([await evaluate(`last('wall.schedule').days.length`), await evaluate('fixture.page().state.page')], [7, 'schedule']);
    assert.equal(await evaluate('TigerestAnimeWall.back()'), true);
    console.log('the wall speaks through the bridge, and draws nothing in the page');

    // ---- into a work, back, and playing ----
    const id = await evaluate(`last('wall.view').focus`);
    await evaluate(`ask('wall.scrolled', {lib: '11', top: 220, focus: '${id}'})`);
    await topics();
    const opened = await evaluate(`ask('wall.open', {lib: '11', id: '${id}'})`);
    assert.equal(opened.ok, true, JSON.stringify(opened));
    assert.equal(await evaluate(`fixture.stack.at(-1).url`), `/item?id=${id}&serverId=S`);
    assert.deepEqual([(await topics()).at(-1), (await drawn()).active], ['wall.pause', false]);
    await evaluate('fixture.router.back()');
    assert.equal((await topics())[0], 'wall.resume');
    await evaluate(`ask('wall.open', {lib: '11', id: '${id}'})`);
    await evaluate('fixture.dropHidden(); published.length = 0; fixture.router.back()');
    const back = await evaluate(`until(() => last('wall.view')).then(view => ({view, open: last('wall.open')}))`);
    assert.deepEqual([back.open.back, back.open.restore, back.view.reason, back.view.scroll, back.view.focus, back.view.controls.chips.length], [true, {focus: id, scroll: 220}, 'back', 220, id, 1], 'a wall that is made again stands where it was left');
    await evaluate(`ask('wall.play', {lib: '11', id: '${id}'})`);
    const played = await evaluate('fixture.state.played.at(-1)'), at = await evaluate('fixture.stack.at(-1).path');
    assert.ok(played ? played.serverId === 'S' && played.ids.length === 1 : at === '/item', 'the next episode plays, or the work opens');
    console.log('a work opens, plays, and the way back finds the wall as it was');

    // ---- what could not be started opens the work instead ----
    const playing = fails => evaluate(`(async () => {
        await fixture.router.show('/home'); published.length = 0; await fixture.openLibrary(0); await until(() => last('wall.view'));
        const {model} = fixture.page(), entry = await until(() => model.shown.find(one => model.playable(one.card))), before = fixture.state.played.length;
        fixture.state.fails = ${fails};
        const answer = await ask('wall.play', {lib: '11', id: entry.card.id});
        await until(() => fixture.state.played.length > before); await new Promise(done => setTimeout(done, 100));
        fixture.state.fails = null;
        return [answer.ok, fixture.state.played.length - before, fixture.stack.at(-1).url === '/item?id=' + entry.card.id + '&serverId=S'];
    })()`);
    assert.deepEqual(await playing('null'), [true, 1, false]);
    assert.deepEqual(await playing(`Object.assign(new Error('no source'), {errorCode: 'NoCompatibleStream'})`), [true, 1, true], 'Emby could not start it: the work opens');
    assert.deepEqual(await playing(`{errorCode: 'intercept-cancel'}`), [true, 1, false], 'given up on purpose: the wall stays');
    console.log('a film or an episode that does not start leads to its work');

    // ---- back from a work of the home's lower row ----
    const work = await evaluate(`(async () => {
        fixture.motion(); await fixture.router.show('/home'); signals.covering(1, true, 'home'); published.length = 0;
        const {Id, Name} = fixture.items.find(one => one.Id === '1018'), card = {Id, Name, Type: 'Series', ServerId: 'S'};
        await TigerestHomeMotion.openItem({card: {item: card}, library: fixture.library(0), source: null, origin: 'home', navigate: () => fixture.router.showItem(card, 'S')});
        signals.covering(1, true, 'item'); await fixture.router.back();
        return Id;
    })()`);
    assert.deepEqual(await evaluate(`until(() => last('wall.reveal')).then(reveal => [reveal?.id, reveal?.why, last('wall.view')?.reason, last('wall.view')?.focus, last('wall.strip')?.id])`), [work, 'back', 'back', work, work], 'its library is brought to the work');
    // A native page that is made only now asks for everything, and is told the same.
    await evaluate(`published.length = 0; ask('wall.ready', {lib: '11'})`);
    assert.deepEqual(await evaluate(`(({reason, focus, scroll}) => [reason, focus, scroll])(last('wall.view'))`), ['back', work, null]);
    console.log('back from a work of the lower row: the wall stands at the work');

    // ---- the client says late that it draws ----
    await call('Page.navigate', {url: (await evaluate('location.origin')) + '/?late=2200'});
    assert.ok(await evaluate(`new Promise(done => setTimeout(done, 300)).then(() => until(() => window.fixture?.store.enabled()))`));
    await evaluate(`fixture.router.show('/home').then(() => fixture.openLibrary(0))`);
    assert.ok(await evaluate(`until(() => document.querySelector('.tw-card'))`), 'the web page helps out');
    assert.equal((await drawn()).native, false);
    assert.ok(await evaluate(`until(() => last('wall.view'))`), 'and hands over');
    assert.deepEqual(await drawn(), {native: true, nodes: 0, active: true});
    const works = await evaluate(`last('wall.works')`);
    assert.deepEqual([(await evaluate(`last('wall.open')`)).images, works.addresses.length], [{template: '', checked: false}, works.cards.length], 'a server whose addresses are made in another way: they are sent whole');
    console.log('a late answer changes the page over');
}, {gpu: true}).catch(error => { console.error(error); process.exitCode = 1; });
