// The item page while the native pages draw it (3.3.8): detailPage.js puts
// nothing on Emby's page, workModel.js sends it instead, and the page comes
// back as it was when the native pages are gone.
const assert = require('node:assert/strict'), path = require('node:path'), withBrowser = require('./community_browser.cjs');
const root = path.resolve(__dirname, '..'), embedded = process.argv.includes('--webengine');
const page = `<!doctype html><meta charset="utf-8"><style>body{margin:0;background:#0b0d12;color:white}.hide{display:none!important}</style>
<div class="itemView view scrollY" id="a" style="position: fixed; inset: 0px; overflow: auto;"><div class="scrollSlider itemMainScrollSlider"><div class="topDetailsContainer"><div class="topDetailsMain">
 <div class="itemBackdropContainer"><div class="itemBackdrop"></div></div><div class="detailMainContainerParent"><div class="detailMainContainer"><div class="detailImageContainer-main"></div><div class="detailTextContainer">
 <div class="detailNameContainer"><div class="itemPrimaryNameContainer"><h1 class="itemName-primary">名字</h1></div></div><div class="detailButtons mainDetailButtons"><button class="btnPlay btnMainPlay raised detailButton">播放</button></div></div></div></div></div></div>
 <div class="details-additionalContent"></div></div></div>
<script>
(() => {
 const answer = items => Promise.resolve({Items: items, TotalRecordCount: items.length}), listeners = {}, known = new Map();
 window.stub = {on: true, sent: [], listeners};
 const season = {Id: 's1', Type: 'Season', Name: '第 1 季', IndexNumber: 1, SeriesId: 'show', ServerId: 'srv'};
 const rows = [1, 2, 3].map(n => ({Id: 'e' + n, Type: 'Episode', Name: '标题 ' + n, IndexNumber: n, ParentIndexNumber: 1, SeriesId: 'show', SeasonId: 's1', ServerId: 'srv', RunTimeTicks: 144e8, UserData: {Played: n === 1}}));
 window.ApiClient = {serverId: () => 'srv', serverAddress: () => location.origin, getCurrentUserId: () => 'u', getImageUrl: (id, o) => location.origin + '/none?id=' + id + '&type=' + o.type,
  getSeasons: () => answer([season]), getEpisodes: () => answer(rows), getResumableItemsFromSeries: () => answer([rows[1]])};
 window.TigerestNativePages = {methods: {}, enabled: () => stub.on, view: () => stub.view, on(name, fn) { (listeners[name] ||= []).push(fn); }, items: {get: id => known.get(id), add: list => [list].flat().forEach(item => known.set(item.Id, item))},
  send: (topic, data) => { stub.sent.push({topic, data: JSON.parse(JSON.stringify(data))}); return true; }};
 window.services = {router: {back() {}, show() {}}, manager: {currentApiClient: () => window.ApiClient}, playback: {getPlaybackMediaSources: async () => []}, events: {on() {}, off() {}}};
 window.fixture = {
  SHOW: {Id: 'show', Type: 'Series', Name: '远山来信', ServerId: 'srv', ImageTags: {Primary: 'p'}, BackdropImageTags: ['b'], UserData: {}},
  show(item) {
   const view = document.getElementById('a'), emit = (name, value) => (listeners[name] || []).forEach(fn => fn(value));
   known.set(item.Id, item);
   if (stub.on) emit('view', stub.view = {name: 'item', phase: 'before', viewId: 1, itemId: item.Id, params: {id: item.Id}});
   view.dispatchEvent(new CustomEvent('viewshow', {bubbles: true, detail: {params: {id: item.Id}}}));
   if (stub.on) emit('view', stub.view = {...stub.view, phase: 'shown'});
   view.dispatchEvent(new CustomEvent('itemshow', {bubbles: true, detail: {item}}));
   if (stub.on) emit('item', {viewId: 1, item});
  },
  state: () => ({drawn: document.querySelectorAll('#a [class*="tg-detail"], #a [class*="tg-ep"]').length, live: document.getElementById('a').matches('.tg-detail-live') || !!document.querySelector('#a.tg-detail, #a .tg-detail-bar'),
   html: (() => { const copy = document.getElementById('a').cloneNode(true); for (const name of ['data-tg-item']) copy.removeAttribute(name); return copy.outerHTML; })(),
   ambient: document.getElementById('a').hasAttribute('data-tigerest-ambient-art'), item: document.getElementById('a').dataset.tgItem || '', settled: TigerestDetailPage.settled(document.getElementById('a'), 'show'),
   waiting: TigerestDetailPage.waiting?.(document.getElementById('a'), 'show') ?? null, series: TigerestDetailPage.includesSeries('show'), topics: [...new Set(stub.sent.map(one => one.topic))]})
 };
})();
</script>
${embedded ? '' : '<script src="/homeData.js"></script><script src="/homeGallery.js"></script><script src="/homeTransitions.js"></script><script src="/homeMotion.js"></script><script src="/detailPage.js"></script><script src="/animeIndex.js"></script><script src="/workModel.js"></script>'}
<script>window.attachPage = () => TigerestDetailPage.attach(services);</script>`;
const routes = {'/': {type: 'text/html', body: page}};
for (const name of ['homeData', 'homeGallery', 'homeTransitions', 'homeMotion', 'detailPage', 'animeIndex', 'workModel']) routes[`/${name}.js`] = {path: path.join(root, `native/${name}.js`)};

withBrowser(routes, async ({evaluate, call}) => {
    await call('Emulation.setDeviceMetricsOverride', {width: 1440, height: 900, deviceScaleFactor: 1, mobile: false});
    const settle = (ms = 250) => new Promise(resolve => setTimeout(resolve, ms)), state = () => evaluate('fixture.state()');
    const {html: before} = await state();
    await evaluate('attachPage(); fixture.show(fixture.SHOW)'); await settle();
    let now = await state(); assert.equal(now.html, before);
    assert.deepEqual([now.drawn, now.live, now.item, now.settled, now.series], [0, false, 'show', true, true], JSON.stringify(now));
    assert.deepEqual(now.topics.sort(), ['work.change', 'work.episodes', 'work.next', 'work.open', 'work.seasons'].sort());
    // The comments' panel of communityPlugin.js: its number, and a message that led to one of them.
    await evaluate(`stub.sent.length = 0; document.querySelector('#a .details-additionalContent').innerHTML = '<section id="tigerest-community"><div class="tc-status"></div><div class="list"></div><nav class="tc-pagination" hidden><span aria-live="polite"></span></nav></section>'; fixture.show(fixture.SHOW)`);
    await settle(60);
    await evaluate(`document.querySelector('.tc-pagination span').textContent = '第 1 页 · 共 128 条'; document.querySelector('.tc-pagination').hidden = false`); await settle(60);
    let change = await evaluate(`stub.sent.filter(one => one.topic === 'work.change').at(-1).data`);
    assert.equal(change.set.tabs.find(tab => tab.id === 'comments').count, '128'); assert.equal(change.show, undefined);
    // The old comments beside the public ones are not what the page counts; where they are all there is, they are.
    await evaluate(`document.querySelector('#tigerest-community .list').insertAdjacentHTML('beforebegin', '<span class="tc-channels"><button data-channel="public" aria-pressed="false"></button></span>'); document.querySelector('.tc-pagination span').textContent = '第 1 页 · 共 3 条'`); await settle(60);
    const counted = () => evaluate(`stub.sent.filter(one => one.topic === 'work.change' && one.data.set?.tabs).at(-1).data.set.tabs.find(tab => tab.id === 'comments').count`);
    assert.equal(await counted(), '128');
    await evaluate(`document.querySelector('.tc-channels').hidden = true`); await settle(60);
    assert.equal(await counted(), '3');
    await evaluate(`document.querySelector('#tigerest-community .list').innerHTML = '<article class="tc-highlight"></article>'`); await settle(60);
    assert.equal(await evaluate(`stub.sent.at(-1).data.show`), 'comments');
    // Gone: the page is drawn here, from the item it has. And back.
    const {html: covered} = await state();
    await evaluate(`stub.on = false; TigerestDetailPage.refresh()`); await settle();
    now = await state(); assert.ok(now.drawn > 3 && now.live, 'the web page is drawn again: ' + JSON.stringify(now)); assert.equal(now.item, 'show');
    await evaluate(`stub.on = true; TigerestDetailPage.refresh()`); await settle();
    now = await state(); assert.equal(now.item, 'show'); assert.equal(now.html, covered, 'and leaves nothing behind');
    // A page left before the change is caught up with when it is shown.
    await evaluate(`stub.on = false; document.getElementById('a').dispatchEvent(new CustomEvent('viewshow', {bubbles: true, detail: {params: {id: 'show'}}}))`); await settle();
    assert.ok((await state()).drawn > 3);
    console.log('the item page under the native pages passed');
}).catch(error => { console.error(error); process.exit(1); });
