// The home's model for the native pages (native/homeModel.js): what it sends,
// when, and what each call does. No page, no server: a made-up one
// (tests/fixtures/native-pages/home/harness.cjs).
const test = require('node:test'), assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path');
const folder = path.join(__dirname, 'fixtures/native-pages/home'), {open, schedule} = require(path.join(folder, 'harness.cjs'));

const work = (id, name, extra = {}) => ({Id: id, Name: name, Type: 'Series', ProductionYear: 2025, DateCreated: '2026-12-01T00:00:00Z', ImageTags: {Primary: 'p' + id}, BackdropImageTags: ['b' + id], UserData: {Played: false}, ...extra});
const stopped = (id, name, number, extra = {}) => ({Id: id + '-r', Type: 'Episode', SeriesId: id, SeriesName: name, Name: 'S01E0' + number + ' - 归途', ParentIndexNumber: 1, IndexNumber: number, RunTimeTicks: 24 * 6e8,
    UserData: {PlaybackPositionTicks: 642e7, PlayedPercentage: 45, LastPlayedDate: '2026-12-20T10:00:00Z'}, ...extra});
const fixture = () => ({
    views: [{Id: 'anime', Name: '番剧', CollectionType: 'tvshows', Type: 'CollectionFolder'}, {Id: 'films', Name: '电影', CollectionType: 'movies', Type: 'CollectionFolder'}],
    works: {
        anime: [work('a', '长夜微光', {Overview: '<p>灯塔 &amp; 海。</p>', latest: {number: 5, name: '第 5 集', at: '2026-12-19T00:00:00Z', played: true}}), work('b', '夏日来信', {latest: {number: 3, at: '2026-12-18T00:00:00Z'}})],
        films: [work('f', '远方', {Type: 'Movie', BackdropImageTags: []})]
    },
    resume: [stopped('a', '长夜微光', 5)], favorites: [work('b', '夏日来信')], counts: {a: [4, 12], b: [0, 3]}
});
const of = (list, topic) => list.filter(one => one.topic === topic).map(one => one.data);
const last = (list, topic) => of(list, topic).at(-1);
const rowOf = (list, row) => of(list, 'home.row').filter(one => one.row === row).at(-1);

test('without native pages the script only offers its class', () => {
    const {window, sent, Model} = open({data: fixture(), pages: false});
    assert.equal(typeof Model.attach, 'function');
    assert.equal(window.TigerestNativePages, undefined);
    assert.deepEqual(sent, []);
});

test('the first visit tells folders, both rows, counts and what the big picture says', async () => {
    const home = open({data: fixture()});
    await home.model.start({}); await home.settle();
    const list = home.take(), status = of(list, 'home.status');
    assert.deepEqual(status.map(one => one.state), ['loading', 'ready']);
    assert.equal(status[0].text, '正在载入媒体库…'); assert.equal(status[1].hero, 'keep');
    const folders = last(list, 'home.folders');
    assert.equal(folders.reason, 'open');
    assert.deepEqual(folders.items.map(one => [one.id, one.name, one.art, one.focus, one.visible]), [['anime', '番剧', 'anime', [73, 50], true], ['films', '电影', 'movies', [73, 50], true], ['tigerest-favorites', '我的收藏', 'favorites', [92, 50], true]]);
    const keep = rowOf(list, 'keep'), recent = rowOf(list, 'recent');
    assert.deepEqual(of(list, 'home.row').filter(one => one.row === 'keep').map(one => [one.state, one.reason, one.ids]), [['loading', 'open', []], ['ready', 'open', ['a']]]);
    assert.deepEqual([keep.title, keep.sticker, keep.more, keep.library.kind], ['继续观看', 'reel', '', 'continue']);
    assert.deepEqual([recent.title, recent.sticker, recent.more, recent.ids], ['番剧 · 继续观看', 'parcel', '进入媒体库', ['a', 'b']]);
    const [card] = keep.cards;
    assert.equal(card.poster, 'http://fixture.invalid/Items/a/Images/Primary?maxWidth={width}&tag=pa&quality=90');
    assert.equal(card.hero.art, 'http://fixture.invalid/Items/a/Images/Backdrop?maxWidth={width}&tag=ba&quality=90');
    assert.deepEqual([card.hero.kicker, card.hero.subtitle, card.hero.overview], ['上次播放', '第 1 季 · 第 5 集　归途', '灯塔 & 海。']);
    assert.deepEqual([card.hero.primary, card.hero.secondary, card.hero.tertiary], [{act: 'resume', text: '从 10:42 继续', icon: 'play'}, {act: 'detail', text: '作品详情'}, null]);
    assert.deepEqual(card.hero.meter, {percent: 45, text: '还剩 13 分钟'});
    assert.deepEqual([card.percent, card.dot, card.badge, card.line, card.resume], [45, true, '', '2025', {id: 'a-r', ticks: 642e7, length: 24 * 6e8, percent: 45}]);
    assert.deepEqual(recent.cards.find(one => one.id === 'b').hero.tertiary, {act: 'library', text: '进入媒体库'});
    // Counts come one at a time, for each row.
    const counted = of(list, 'home.card');
    assert.equal(counted.length, 3);
    assert.deepEqual(counted.filter(one => one.row === 'keep').map(one => [one.reason, one.card.badge, one.card.line, one.card.played, one.card.total]), [['count', '8 集未看', '已看 4 / 12 集', 4, 12]]);
    assert.deepEqual(last(list, 'home.bar').links.map(one => [one.go, one.shown, one.enabled]), [['home', true, true], ['library', true, true], ['schedule', false, true], ['favorites', true, true]]);
    assert.deepEqual(last(list, 'home.today'), {state: 'none', title: '今日放送', more: '整周', text: '', date: '', items: []});
    home.model.stop();
});

test('coming back sends nothing when nothing changed, then only what did', async () => {
    const data = fixture(), home = open({data});
    await home.model.start({}); await home.settle(); home.take();
    home.model.stop();
    await home.model.start({}); await home.settle();
    assert.deepEqual(home.take(), [], 'a quiet refresh without news is silent');
    home.model.stop();
    // Watched on: the position moved, and another series has a new episode in front.
    data.resume[0].UserData = {...data.resume[0].UserData, PlayedPercentage: 80};
    data.resume.unshift(stopped('b', '夏日来信', 2, {UserData: {PlaybackPositionTicks: 60e7, PlayedPercentage: 5, LastPlayedDate: '2026-12-22T10:00:00Z'}}));
    await home.model.start({}); await home.settle();
    const list = home.take(), keep = rowOf(list, 'keep'), recent = rowOf(list, 'recent');
    assert.deepEqual([keep.reason, keep.ids, keep.cards.map(one => one.id)], ['data', ['b', 'a'], ['b', 'a']], 'the first card of the row has a kicker of its own');
    assert.deepEqual([recent.reason, recent.ids], ['data', ['b', 'a']]);
    assert.deepEqual(of(list, 'home.status'), []); assert.deepEqual(of(list, 'home.folders'), []);
    assert.equal(keep.cards.find(one => one.id === 'a').badge, '8 集未看', 'the count known from before stays while the server counts again');
    home.model.stop();
});

test('an order without other news carries the ids alone', async () => {
    const data = fixture(), home = open({data, settings: {displayOrder: 'recent'}});
    await home.model.start({}); await home.settle(); home.take();
    data.works.anime[1].latest.at = '2026-12-19T01:00:00Z';   // the date shown stays the same day, the order does not
    data.works.anime[0].latest.at = '2026-12-19T00:30:00Z';
    data.works.anime[1].latest.name = undefined;
    home.model.refresh(); await home.settle();
    const recent = rowOf(home.take(), 'recent');
    assert.deepEqual([recent.reason, recent.ids], ['data', ['b', 'a']]);
    assert.deepEqual(recent.cards.map(one => one.id), ['b'], 'only the work whose date is new');
    home.model.stop();
});

test('turning the lower row: loading keeps the works, a newer choice wins, going back gives it up', async () => {
    const data = fixture(); let release = null;
    const home = open({data});
    await home.model.start({}); await home.settle(); home.take();
    home.api.gate = query => query.ParentId === 'films' ? new Promise(resolve => { release = resolve; }) : undefined;
    assert.deepEqual(await home.call('home.folder', {id: 'films'}), {}, 'answered at once');
    let recent = rowOf(home.take(), 'recent');
    assert.deepEqual([recent.state, recent.reason, recent.title, recent.library.id, 'ids' in recent], ['loading', 'folder', '电影 · 继续观看', 'films', false]);
    // Back to the folder before it: the turn is given up and the late answer is not shown.
    await home.call('home.folder', {id: 'anime'});
    recent = rowOf(home.take(), 'recent');
    assert.deepEqual([recent.state, recent.library.id, recent.ids, recent.cards], ['ready', 'anime', ['a', 'b'], []]);
    release(); await home.settle();
    assert.deepEqual(of(home.take(), 'home.row'), []);
    home.api.gate = null;
    await home.call('home.folder', {id: 'films'}); await home.settle();
    recent = rowOf(home.take(), 'recent');
    assert.deepEqual([recent.state, recent.reason, recent.ids], ['ready', 'folder', ['f']]);
    assert.equal(recent.cards[0].hero.wide, false, 'a work without a backdrop shows its poster');
    // Known by now: it turns at once, without a loading state, and nothing is asked while it is fresh.
    home.api.asked.length = 0;
    await home.call('home.folder', {id: 'anime'});
    assert.deepEqual(of(home.take(), 'home.row').map(one => one.state), ['ready']);
    assert.ok(!home.api.asked.some(query => query.SortBy), 'only the counts are asked for');
    await assert.rejects(home.call('home.folder', {id: 'gone'}), {code: 'invalid'});
    home.model.stop();
});

test('a folder looked at long ago is shown first and renewed behind', async () => {
    const data = fixture(), home = open({data});
    await home.model.start({}); await home.settle();
    await home.call('home.folder', {id: 'films'}); await home.settle(); home.take();
    for (const shelf of home.model.cache.values()) shelf.at = 0;
    data.works.anime.push(work('c', '新来的', {latest: {number: 1, at: '2026-12-22T00:00:00Z'}}));
    await home.call('home.folder', {id: 'anime'}); await home.settle();
    assert.deepEqual(of(home.take(), 'home.row').map(one => [one.state, one.reason, one.ids]), [['ready', 'folder', ['a', 'b']], ['ready', 'data', ['a', 'c', 'b']]]);
    home.model.stop();
});

test('a look at an unread folder taken back at once: the renewal of the old one goes on', async () => {
    const data = fixture(), home = open({data});
    await home.model.start({}); await home.settle(); home.take();
    for (const shelf of home.model.cache.values()) shelf.at = 0;
    home.model.cache.delete('recent films');
    data.works.anime.push(work('c', '新来的', {latest: {number: 1, at: '2026-12-22T00:00:00Z'}}));
    home.api.gate = query => query.ParentId === 'films' ? new Promise(() => {}) : undefined;
    await home.call('home.folder', {id: 'films'});
    await home.call('home.folder', {id: 'anime'}); await home.settle();
    assert.deepEqual(of(home.take(), 'home.row').map(one => [one.state, one.library.id, one.reason]), [['loading', 'films', 'folder'], ['ready', 'anime', 'folder'], ['ready', 'anime', 'data']]);
    assert.deepEqual([...home.model.rows.recent.shown.cards.map(card => card.item.Id)], ['a', 'c', 'b']);
    // The folder that is on its way already is not asked for twice.
    let asked = 0; home.api.gate = query => query.ParentId === 'films' ? (asked++, new Promise(() => {})) : undefined;
    await home.call('home.folder', {id: 'films'}); await home.settle();
    const once = asked; assert.ok(once > 0);
    await home.call('home.folder', {id: 'films'}); await home.settle();
    assert.equal(asked, once);
    home.model.stop();
});

test('news while another folder is looked at: back on the first one it is read again', async () => {
    const data = fixture(), home = open({data});
    await home.model.start({}); await home.settle();
    await home.call('home.folder', {id: 'films'}); await home.settle();
    await home.call('home.folder', {id: 'anime'}); await home.settle(); home.take();
    data.works.anime.push(work('c', '新来的', {latest: {number: 1, at: '2026-12-22T00:00:00Z'}}));
    data.works.films.push(work('d', '也是新来的', {latest: {number: 1, at: '2026-12-22T00:00:00Z'}}));
    // The row is still being read behind what it shows when the pointer goes on to another folder and comes back.
    home.api.gate = query => query.ParentId === 'anime' ? new Promise(() => {}) : undefined;
    await home.call('home.refresh', {});
    await home.call('home.folder', {id: 'films'}); await home.settle();
    home.api.gate = null;
    await home.call('home.folder', {id: 'anime'}); await home.settle();
    const seen = of(home.take(), 'home.row').filter(one => one.row === 'recent').map(one => [one.library.id, one.ids.includes('c') || one.ids.includes('d')]);
    assert.deepEqual(seen, [['films', false], ['films', true], ['anime', false], ['anime', true]]);
    home.model.stop();
});

test('back on the home a known folder does not tell where to go on before it is read again', async () => {
    const data = fixture(), home = open({data});
    await home.model.start({}); await home.settle();
    assert.ok(rowOf(home.take(), 'recent').cards.find(card => card.id === 'a').resume, 'stopped in the middle');
    await home.call('home.folder', {id: 'films'}); await home.settle();
    home.model.stop(); data.resume.length = 0; home.take();
    let release = [];
    home.api.gate = query => query.ParentId === 'anime' ? new Promise(resolve => { release.push(resolve); }) : undefined;
    const start = home.model.start({}); await home.settle();
    await home.call('home.folder', {id: 'anime'}); await home.settle();
    const seen = () => home.model.rows.recent.shown.cards.find(card => card.item.Id === 'a').resumeItem;
    assert.equal(home.model.rows.recent.state, 'ready', 'shown at once'); assert.equal(seen(), undefined);
    assert.ok(!home.take().some(one => one.topic === 'home.row' && one.data.row === 'recent' && one.data.cards?.some(card => card.resume)));
    home.api.gate = null; release.splice(0).forEach(go => go()); await start; await home.settle();
    assert.equal(seen(), undefined, 'and it was watched in the meantime');
    home.model.stop();
});

test('the folders are read ahead once, one at a time', async () => {
    const home = open({data: fixture()});
    await home.model.start({}); await home.settle(); home.take();
    await home.model.readAhead(home.model.generation);
    assert.deepEqual(of(home.take(), 'home.ahead').map(one => [one.id, one.posters.length]), [['films', 1], ['tigerest-favorites', 1]]);
    home.api.asked.length = 0;
    await home.model.readAhead(home.model.generation);
    assert.deepEqual(home.api.asked, []);
    home.model.stop();
});

test('what the viewer changes is saved and marked for the motion', async () => {
    const home = open({data: fixture()}), {settings} = home.window.jmpInfo;
    await home.model.start({}); await home.settle(); home.take();
    await home.call('home.move', {id: 'tigerest-favorites', to: 'anime'});
    let folders = last(home.take(), 'home.folders');
    assert.deepEqual([folders.reason, folders.items.map(one => one.id)], ['order', ['tigerest-favorites', 'anime', 'films']]);
    assert.deepEqual(JSON.parse(settings.home.libraryLayout), {'fixture/viewer': ['tigerest-continue', 'anime', 'films']});
    home.window.jmpInfo.settingsUpdate.forEach(listen => listen('home', {}));
    assert.deepEqual(home.take(), [], 'the echo of its own change does nothing');
    // The folder on show is hidden: the row turns to the next one.
    await home.call('home.layout', {items: [{id: 'films', visible: true}, {id: 'anime', visible: false}]}); await home.settle();
    let list = home.take(); folders = last(list, 'home.folders');
    assert.deepEqual(folders.items.map(one => [one.id, one.visible]), [['films', true], ['anime', false], ['tigerest-favorites', true]]);
    assert.deepEqual([rowOf(list, 'recent').reason, rowOf(list, 'recent').library.id], ['order', 'films']);
    await assert.rejects(home.call('home.layout', {items: [{id: 'films', visible: false}]}), {code: 'invalid', message: '首页至少保留一个媒体夹。'});
    // The other summary row, and back from what is known.
    await home.call('home.summary', {value: 'favorites'}); await home.settle();
    list = home.take(); const keep = rowOf(list, 'keep');
    assert.deepEqual([settings.home.summaryEntry, keep.reason, keep.title, keep.sticker, keep.more, keep.ids], ['favorites', 'summary', '我的收藏', 'album', '查看收藏', ['b']]);
    assert.deepEqual([keep.cards[0].hero.kicker, last(list, 'home.prefs').summary], ['我的收藏', 'favorites']);
    await home.call('home.summary', {value: 'continue'});
    assert.deepEqual(of(home.take(), 'home.row').map(one => [one.state, one.reason, one.ids]), [['ready', 'summary', ['a']]]);
    await assert.rejects(home.call('home.summary', {value: 'other'}), {code: 'invalid'});
    // Another order, from the settings window.
    settings.home.displayOrder = 'recent';
    home.window.jmpInfo.settingsUpdate.forEach(listen => listen('home', {})); await home.settle();
    list = home.take();
    assert.deepEqual([rowOf(list, 'recent').reason, rowOf(list, 'recent').title, last(list, 'home.prefs').order], ['order', '电影 · 最近入库', 'recent']);
    home.model.stop();
});

test('changed settings are met on the way back too', async () => {
    const home = open({data: fixture()});
    await home.model.start({}); await home.settle(); home.model.stop(); home.take();
    Object.assign(home.window.jmpInfo.settings.home, {summaryEntry: 'favorites', libraryLayout: JSON.stringify({'fixture/viewer': ['films', 'anime']})});
    await home.model.start({}); await home.settle();
    const list = home.take();
    assert.equal(last(list, 'home.folders').reason, 'order');
    assert.deepEqual([rowOf(list, 'keep').reason, rowOf(list, 'keep').title], ['summary', '我的收藏']);
    assert.equal(rowOf(list, 'recent'), undefined, 'the lower row stays on its folder');
    home.model.stop();
});

test('failures: with retry the first time, silent behind what is shown', async () => {
    const data = fixture(), home = open({data});
    home.api.gate = query => { if (query.views) throw new Error('offline'); };
    await home.model.start({});
    assert.deepEqual(last(home.take(), 'home.status'), {state: 'failed', text: '媒体库加载失败，请重试。', retry: true, retryText: '重试', hero: ''});
    home.api.gate = query => { if (query.SortBy) throw new Error('offline'); };
    await home.call('home.retry', {}); await home.settle();
    let list = home.take();
    assert.deepEqual([rowOf(list, 'recent').state, rowOf(list, 'recent').text, rowOf(list, 'recent').retry, rowOf(list, 'recent').ids], ['failed', '作品加载失败。', true, []]);
    assert.equal(last(list, 'home.status').text, '作品加载失败，请重试。');
    home.api.gate = null;
    await home.call('home.retry', {}); await home.settle();
    list = home.take();
    assert.deepEqual([last(list, 'home.status').state, rowOf(list, 'recent').reason, rowOf(list, 'recent').ids], ['ready', 'retry', ['a', 'b']]);
    home.api.gate = () => { throw new Error('offline'); };
    home.model.stop(); await home.model.start({}); await home.settle();
    assert.deepEqual(home.take(), []);
    home.model.refresh(); await home.settle();
    assert.deepEqual(home.take(), []);
    home.model.stop();
    // Left while it was loading, and the server is gone on the way back: not loading for ever.
    const away = open({data});
    away.api.gate = query => query.views ? undefined : new Promise(() => {});
    away.model.start({}); await away.settle(); away.model.stop();
    away.api.gate = () => { throw new Error('offline'); };
    await away.model.start({});
    assert.equal(last(away.take(), 'home.status').state, 'failed');
    away.api.gate = null;
    await away.call('home.retry', {}); await away.settle();
    assert.deepEqual([last(away.take(), 'home.status').state, away.model.rows.keep.state, away.model.rows.recent.state], ['ready', 'ready', 'ready']);
    away.model.stop();
});

test('back on the home while the folders cannot be read: the rows are read again all the same, the folders a little later', async () => {
    const data = fixture(), home = open({data}), waits = [];
    await home.model.start({}); await home.settle(); home.take(); home.model.stop();
    data.resume = [stopped('b', '夏日来信', 2)];
    data.views.push({Id: 'more', Name: '更多', CollectionType: 'tvshows', Type: 'CollectionFolder'});
    let down = true;
    home.api.gate = query => { if (query.views && down) throw new Error('offline'); };
    home.window.setTimeout = (work, wait) => { if (wait < 5000) return setTimeout(work, wait); waits.push([work, wait]); return 0; };
    await home.model.start({}); await home.settle();
    let list = home.take();
    assert.deepEqual([rowOf(list, 'keep').ids, rowOf(list, 'keep').reason, of(list, 'home.status'), of(list, 'home.folders')], [['b'], 'data', [], []], 'what was watched meanwhile is told, and nothing else');
    assert.equal(waits.length, 1);
    waits.shift()[0](); await home.settle();
    assert.deepEqual(home.take(), []); assert.equal(waits.length, 1, 'still down: once more');
    down = false; const [again] = waits.shift(); again(); await home.settle();
    list = home.take();
    assert.deepEqual([last(list, 'home.folders').reason, last(list, 'home.folders').items.map(one => one.id), waits.length], ['data', ['anime', 'films', 'more', 'tigerest-favorites'], 0]);
    home.model.stop();
});

test('empty rows, an empty home and nobody signed in', async () => {
    const data = {...fixture(), resume: []}, home = open({data});
    await home.model.start({}); await home.settle();
    let list = home.take();
    assert.deepEqual([rowOf(list, 'keep').state, rowOf(list, 'keep').text], ['empty', '还没有看了一半的作品，去上面的媒体夹挑一部吧。']);
    assert.equal(last(list, 'home.status').hero, 'recent');
    home.model.stop();
    const bare = open({data: {views: [], works: {}}, settings: {summaryEntry: 'favorites'}});
    await bare.model.start({}); await bare.settle(); list = bare.take();
    assert.deepEqual([last(list, 'home.status').state, last(list, 'home.status').text, rowOf(list, 'recent').text], ['empty', '这里还没有可展示的作品。', '还没有收藏作品。']);
    bare.model.stop();
    const nobody = open({data}); nobody.api.user = '';
    await nobody.model.start({});
    assert.deepEqual(nobody.take().map(one => [one.topic, one.data.state, one.data.text]), [['home.status', 'signed-out', '请先登录服务器。']]);
});

test('nothing of one account reaches the next', async () => {
    const home = open({data: fixture()});
    await home.model.start({}); await home.settle(); home.take();
    home.api.user = 'other';
    assert.deepEqual(await home.call('home.start', {}), {active: false}); assert.deepEqual(home.take(), []);
    await assert.rejects(home.call('home.open', {id: 'a'}), {code: 'unavailable'});
    home.api.data.resume = [];
    await home.model.start({}); await home.settle();
    const list = home.take();
    assert.equal(of(list, 'home.status')[0].state, 'loading');
    assert.deepEqual(of(list, 'home.row')[0].ids, []);
    assert.equal(home.model.counts.size, 2, 'counts of the new account only');
    home.model.stop();
});

test('home.start sends everything again', async () => {
    const home = open({data: fixture(), banners: {films: {picture: 'data:image/jpeg;base64,AAAA', x: 40, y: 60}}});
    await home.model.start({}); await home.settle();
    const first = home.take();
    assert.deepEqual(of(first, 'home.banner'), [{id: 'films', picture: 'data:image/jpeg;base64,AAAA', x: 40, y: 60}]);
    assert.deepEqual(await home.call('home.start', {}), {active: true});
    const list = home.take();
    assert.deepEqual([...new Set(list.map(one => one.topic))].sort(), ['home.banner', 'home.bar', 'home.folders', 'home.prefs', 'home.row', 'home.status', 'home.today']);
    const recent = rowOf(list, 'recent');
    assert.deepEqual([recent.reason, recent.ids, recent.cards.length], ['start', ['a', 'b'], 2]);
    assert.match(recent.cards[0].hero.ambient, /maxWidth=320&/, 'the blurred ground needs one size only');
    // A banner taken away.
    delete home.banners.films; await home.model.bannersChanged();
    assert.deepEqual(home.take(), [{topic: 'home.banner', data: {id: 'films', picture: '', x: 50, y: 50}}]);
    home.model.stop();
    assert.deepEqual(await home.call('home.start', {}), {active: false});
    assert.ok(home.take().length > 5, 'away from the home a new page still gets what is known');
});

test('today: loading, then the entries with their words; when nothing airs it says so, and is gone in a library of old works', async () => {
    const entry = (id, name, extra = {}) => ({title: name, time: '25:30', timeTitle: '次日 01:30', number: 7, state: ['new', '已入库 · 还有 1 集没看'], card: {id, name, kind: 'series'}, season: {i: 0}, poster: {id, tag: 't'}, subjectId: '1', ...extra});
    const today = schedule([entry('a', '长夜微光'), entry('a', '长夜微光'), entry('m', '一部片', {number: 0, time: '', timeTitle: '', state: ['wait', '这周的还没入库'], card: {id: 'm', name: '一部片', kind: 'movie'}, poster: null}), entry('', '片库外', {card: null})]);
    const home = open({data: fixture(), today});
    await home.model.start({});
    assert.deepEqual([last(home.sent, 'home.today').state, last(home.sent, 'home.today').text], ['loading', '正在读取今日放送…']);
    assert.equal(last(home.sent, 'home.bar').links[2].shown, true);
    home.model.loadToday(home.model.generation); await home.settle();
    const panel = last(home.take(), 'home.today');
    assert.deepEqual([panel.state, panel.date, panel.items.length], ['ready', '12 月 23 日 · 周三', 4]);
    assert.deepEqual(panel.items[0], {key: 'a/0', time: '25:30', tip: '次日 01:30', title: '长夜微光', number: '第 7 集', state: '已入库 · 还有 1 集没看', tone: 'new', label: '25:30，长夜微光，第 7 集，已入库 · 还有 1 集没看', id: 'a', type: 'Series', poster: 'http://fixture.invalid/Items/a/Images/Primary?maxWidth={width}&tag=t&quality=90'});
    assert.deepEqual([panel.items[1].key, panel.items[2].time, panel.items[2].type, panel.items[2].number], ['a/0/1', '待定', 'Movie', '']);
    assert.deepEqual(await home.call('home.broadcast', {key: 'm/0'}), {opened: true});
    assert.deepEqual(await home.call('home.broadcast', {key: '1/0'}), {opened: true});
    assert.deepEqual(home.calls, [['item', 'm', 'Movie', 'fixture'], ['schedule', 'anime']]);
    home.model.stop(); await home.model.start({}); await home.settle();
    assert.deepEqual(of(home.take(), 'home.today'), [], 'the panel stays on the way back');
    today.items = []; home.model.loadToday(home.model.generation); await home.settle();
    assert.deepEqual(last(home.take(), 'home.today'), {state: 'empty', title: '今日放送', more: '整周', text: '今天没有更新', date: '12 月 23 日 · 周三', items: []});
    today.keeps = false; home.model.loadToday(home.model.generation); await home.settle();
    assert.equal(last(home.take(), 'home.today').state, 'none', 'a library of old works has no days');
    home.model.stop();
});

// The panel of today over the real animeIndex.js: a library of two shows, one broadcast on Wednesdays at 22:00 and one on Thursdays at 21:00, each with nine
// episodes that were watched, a backend, and a clock moved by hand with all timers on it. kept: what the device kept from an earlier start.
const at = text => Date.parse(text + '+08:00');
function evening(start, {kept = new Map(), backend = 'up', lists = true, late = false} = {}) {
    const DAY = 864e5, iso = ms => new Date(ms).toISOString(), self = {now: at(start), kept, backend, lists, asked: [], items: []};
    const add = (item, saved = 0) => { self.items.push({item, saved, marked: 0}); };
    const airs = (show, number) => iso(Date.parse(show.first) + (number - 1) * 7 * DAY);
    const episode = (show, number, Played) => ({Type: 'Episode', Id: show.id + 'e' + number, SeriesId: show.id, SeriesName: show.name, SeasonId: show.id + 's', ParentIndexNumber: 1, IndexNumber: number,
        PremiereDate: airs(show, number), DateCreated: airs(show, number), UserData: {Played}});
    const shows = [{id: 'A', tmdb: '71', subject: '501', name: '周三的剧', first: '2026-10-07', hour: 'T14:00:00Z'}, {id: 'B', tmdb: '72', subject: '502', name: '周四的剧', first: '2026-10-08', hour: 'T13:00:00Z'}];
    // On Tuesdays at 24:30, which Emby dates Wednesday.
    if (late) Object.assign(shows[0], {name: '深夜的剧', first: '2026-10-07', on: '2026-10-06', hour: 'T16:30:00Z'});
    const works = {tv: {}, movie: {}, subjects: {}, names: {}}, schedule = [];
    for (const show of shows) {
        add({Type: 'Series', Id: show.id, Name: show.name, SortName: show.name, PremiereDate: show.first, DateCreated: show.first, ProviderIds: {Tmdb: show.tmdb}, ImageTags: {Primary: 'p'}, UserData: {}});
        add({Type: 'Season', Id: show.id + 's', SeriesId: show.id, SeriesName: show.name, IndexNumber: 1, PremiereDate: show.first});
        for (let number = 1; number < 10; number++) add(episode(show, number, true));
        works.tv[show.tmdb] = {seasons: {1: [{subject: show.subject, episodes: [1, 24], match: 'high'}]}};
        works.subjects[show.subject] = {name: show.name, nameCn: show.name, platform: 'TV', date: show.first, eps: 24, tags: [], studios: [], directors: [], aliases: []};
        schedule.push({subject: show.subject, name: show.name, nameCn: show.name, broadcast: {start: (show.on || show.first) + show.hour, period: 'P7D'}, episodes: Array.from({length: 24}, (_, index) => ({sort: index + 1, airdate: airs(show, index + 1).slice(0, 10)}))});
    }
    self.schedule = schedule;
    self.arrives = number => add(episode(shows[0], number, false), self.now);
    self.leaves = id => { self.items = self.items.filter(({item}) => item.Id !== id); };
    self.watched = id => { const one = self.items.find(({item}) => item.Id === id); one.marked = self.now; one.item = {...one.item, UserData: {Played: true, LastPlayedDate: iso(self.now)}}; };
    const answer = body => ({ok: true, status: 200, headers: {get: () => new Date(self.now).toUTCString()}, json: async () => structuredClone(body)});
    async function fetch(address, {signal} = {}) {
        const url = new URL(address), query = Object.fromEntries(url.searchParams);
        if (url.host === 'backend.test') {
            if (self.backend === 'down') throw new Error('offline');
            if (self.backend === 'slow') await new Promise(resolve => window.setTimeout(resolve, 2000));
            if (self.backend === 'hangs') return new Promise((resolve, reject) => { signal.addEventListener('abort', () => reject(new Error('timeout'))); });
            return answer({data: url.pathname.endsWith('/schedule') ? {quarter: query.quarter, items: schedule} : works});
        }
        self.asked.push(query);
        if (!self.lists) throw new Error('offline');
        const list = self.items.filter(({item, saved, marked}) => query.IncludeItemTypes.split(',').includes(item.Type) && !(item.PremiereDate < query.MinPremiereDate)
            && !(saved < Date.parse(query.MinDateLastSaved)) && !(marked < Date.parse(query.MinDateLastSavedForUser)) && (!query.IsPlayed || item.UserData?.Played)).map(one => one.item);
        return answer(query.Limit === '0' ? {Items: [], TotalRecordCount: list.length} : {Items: list});
    }

    const topics = {}, view = {Id: '11', Name: '番剧', CollectionType: 'tvshows', Type: 'CollectionFolder'};
    const home = self.home = open({data: {views: [view], works: {11: [work('A', '周三的剧')]}}, bridge: {on: (topic, listen) => { topics[topic] = listen; }}}), {window} = home;
    self.hear = (topic, data = {}) => topics[topic](data);
    const timers = new Map(); let count = 0;
    const timer = again => (run, wait = 0) => { timers.set(++count, {run, due: self.now + wait, again: again && wait}); return count; }, never = id => { timers.delete(id); };
    Object.assign(window, {setTimeout: timer(false), setInterval: timer(true), clearTimeout: never, clearInterval: never, console: {...console, info() {}, warn() {}}, URLSearchParams, Intl,
        TigerestCommunityClient: {baseFor: () => 'http://backend.test'}, Date: class extends Date { constructor(...parts) { super(...(parts.length ? parts : [self.now])); } static now() { return self.now; } }});
    require('node:vm').runInContext(fs.readFileSync(path.join(folder, '../../../../native/animeIndex.js'), 'utf8'), window, {filename: 'animeIndex.js'});
    const Index = window.TigerestAnimeIndex;
    Object.assign(home.api, {accessToken: () => 'token', getUrl: (name, query) => 'http://emby.test/' + name + '?' + new URLSearchParams(query)});
    Index.instance = new Index.AnimeStore({connectionManager: {currentApiClient: () => home.api}, fetch, now: () => self.now, local: Index.zoneTime('Asia/Shanghai'), poll: 0,
        storage: {read: async key => structuredClone(kept.get(key)), write: async (key, value) => { kept.set(key, structuredClone(value)); }, clear: async () => {}}});
    const quiet = async () => { for (let turn = 0; turn < 12; turn++) await new Promise(resolve => setImmediate(resolve)); };
    // The clock goes on, and what is due by then runs in its order.
    self.pass = async ms => {
        await quiet();
        for (const end = self.now + ms; ;) {
            const [id, next] = [...timers].sort((one, other) => one[1].due - other[1].due)[0] || [];
            if (!next || next.due > end) { self.now = end; return; }
            self.now = Math.max(self.now, next.due);
            if (next.again) next.due = self.now + next.again; else timers.delete(id);
            next.run(); await quiet();
        }
    };
    // At once, as after the computer slept, and a moment for the timers.
    self.later = async text => { self.now = at(text); await self.pass(1000); };
    // What the panel was told since this was asked last, each as one line.
    self.told = () => of(home.take(), 'home.today').map(({state, date, items}) => [state, date, ...items.map(one => [one.time, one.title, one.number, one.state].join(' '))].filter(Boolean).join(' | '));
    self.enter = ms => { home.model.start({}); return self.pass(ms); };
    return self;
}

test('today: the time of a broadcast goes by, and 05:00, while the home is open and nothing is heard', async () => {
    const night = evening('2026-12-09T21:58');
    await night.enter(5000);
    assert.deepEqual(night.told(), ['loading', 'ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 今天 22:00 播出']);
    night.asked.length = 0;
    await night.later('2026-12-09T21:59:30'); assert.deepEqual(night.told(), []);
    await night.pass(60e3); assert.deepEqual(night.told(), ['ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 已播出 · 等待入库']);
    await night.pass(3600e3); await night.later('2026-12-10T04:59'); assert.deepEqual(night.told(), [], 'the day goes on until five');
    await night.later('2026-12-10T05:01'); assert.deepEqual(night.told(), ['ready | 12 月 10 日 · 周四 | 21:00 周四的剧 第 10 集 今天 21:00 播出']);
    assert.deepEqual(night.asked, [], 'and no list was asked for');
    night.home.model.stop(); await night.later('2026-12-16T21:00'); assert.deepEqual(night.told(), [], 'left: nothing goes on running');
    // Left in the evening and entered again in the morning, with a library that is as it was; then the web page's own home.
    const morning = evening('2026-12-09T21:58');
    await morning.enter(5000); morning.home.model.stop(); morning.told();
    await morning.later('2026-12-10T09:00'); await morning.enter(5000);
    assert.deepEqual(morning.told(), ['ready | 12 月 10 日 · 周四 | 21:00 周四的剧 第 10 集 今天 21:00 播出']);
    morning.home.model.stop();
    const days = [], web = {valid: () => true, scheduleLibrary: () => ({Id: '11', Name: '番剧'}), showToday: today => { days.push(today.day.day); }};
    morning.home.window.TigerestHomeGallery.prototype.loadToday.call(web, 0); await morning.pass(0);
    assert.deepEqual(days, ['2026-12-10']);
});

test('today: an episode and a mark that arrive while the home is open reach it, a position asks for nothing', async () => {
    const night = evening('2026-12-09T22:30'), {api} = night.home;
    await night.enter(5000);
    assert.equal(night.told().at(-1), 'ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 已播出 · 等待入库');
    const played = (itemId, positionTicks) => ({items: [{itemId, played: !positionTicks, favorite: false, positionTicks}]});
    night.arrives(10); night.hear('library'); night.hear('userData', played('Be9', 1));
    await night.pass(5000); assert.deepEqual(night.told(), ['ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 已入库 · 还有 1 集没看']);
    // Sooner than 20 s after the last check of the library: the next one waits for that, and the mark is not lost. Another device tells its position in between.
    night.asked.length = 0;
    night.watched('Ae10'); night.hear('userData', played('Be9', 2)); night.hear('userData', played('Ae10', 0)); night.hear('userData', played('Be9', 3));
    await night.pass(10e3); assert.deepEqual([night.told(), night.asked.length], [[], 0]);
    await night.pass(10e3); assert.deepEqual(night.told(), ['ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 已入库 · 看过了']);
    // A position alone: the rows are read again half a minute later, the library is not.
    night.asked.length = api.asked.length = 0;
    night.hear('userData', played('Be9', 4)); await night.pass(90e3);
    assert.deepEqual([night.told(), night.asked.length, api.asked.length > 0], [[], 0, true]);
    // One that waits is given up with the home.
    night.hear('library'); await night.pass(5000); night.hear('library'); await night.pass(5000);
    night.asked.length = 0; night.home.model.stop(); await night.pass(60e3);
    assert.equal(night.asked.length, 0);
});

test('today: a backend that hangs. What was kept of this quarter stands after two seconds, that of another one never', async () => {
    const noon = evening('2026-12-09T13:00');
    await noon.enter(5000); noon.home.model.stop();
    const night = evening('2026-12-09T21:00', {kept: noon.kept, backend: 'hangs'});
    await night.enter(2000); assert.deepEqual(night.told(), ['loading']);
    await night.pass(1500); assert.deepEqual(night.told(), ['ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 今天 22:00 播出']);
    await night.pass(30e3); assert.deepEqual(night.told(), [], 'nothing changes when it is given up');
    night.home.model.stop();
    // The web page's own home, on phones and with the native pages off.
    const phone = evening('2026-12-09T21:00', {kept: noon.kept, backend: 'hangs'}), shown = [];
    const web = {valid: () => true, scheduleLibrary: () => ({Id: '11', Name: '番剧'}), todayEntries: [], showToday(today) { this.todayEntries = today.day?.items || []; shown.push(today.day?.day); }};
    phone.home.window.TigerestHomeGallery.prototype.loadToday.call(web, 0);
    await phone.pass(1500); assert.deepEqual(shown, []);
    await phone.pass(1500); assert.deepEqual(shown, ['2026-12-09']);
    web.todayLeave();
    const winter = evening('2026-12-30T21:00');
    await winter.enter(5000); assert.equal(winter.told().at(-1), 'ready | 12 月 30 日 · 周三 | 22:00 周三的剧 第 13 集 今天 22:00 播出'); winter.home.model.stop();
    const january = evening('2027-01-06T21:00', {kept: winter.kept, backend: 'hangs'});
    await january.enter(4000); assert.deepEqual(january.told(), ['loading']);
    await january.pass(30e3); assert.deepEqual(january.told(), ['none']);
    january.home.model.stop();
    // Nothing kept of this quarter: what Emby alone tells would call the broadcast of today an episode that did not come.
    for (const value of noon.kept.values()) if (value && typeof value === 'object') delete value.schedule;
    const bare = evening('2026-12-09T21:00', {kept: noon.kept, backend: 'hangs'});
    await bare.enter(5000); assert.deepEqual(bare.told(), ['loading']);
    bare.home.model.stop();
});

test('today: a day without a broadcast keeps the panel, in the week after the last one too; months later it is gone', async () => {
    const monday = evening('2026-12-14T13:00');
    await monday.enter(5000); assert.equal(monday.told().at(-1), 'empty | 12 月 14 日 · 周一');
    await monday.later('2026-12-16T05:00'); await monday.pass(60e3);
    assert.equal(monday.told().at(-1), 'ready | 12 月 16 日 · 周三 | 22:00 周三的剧 第 11 集 今天 22:00 播出');
    monday.home.model.stop();
    // The backend has nothing left for the quarter, and the library got its last episode in December.
    for (const [day, state] of [['2027-01-04T13:00', 'empty | 1 月 4 日 · 周一'], ['2027-04-01T13:00', 'empty | 4 月 1 日 · 周四'], ['2027-06-01T13:00', 'none']]) {
        const later = evening(day); later.schedule.length = 0;
        await later.enter(5000); assert.equal(later.told().at(-1), state, day);
        later.home.model.stop();
    }
    // Not known is not "nothing". Nothing kept: the works are learned first, and one of them is on tonight.
    for (const backend of ['up', 'slow', 'down', 'hangs']) {
        const first = evening('2026-12-08T21:00', {backend, late: true});
        await first.enter(60e3); const told = first.told();
        assert.ok(told.every(one => !one.startsWith('empty')), backend + ': ' + told.join(' / '));
        assert.equal(told.at(-1), backend === 'up' || backend === 'slow' ? 'ready | 12 月 8 日 · 周二 | 24:30 深夜的剧 第 10 集 今天 24:30 播出' : 'none', backend);
        first.home.model.stop();
    }
    // A new work in a library that is known: what was said stands until the backend has told about it.
    const grown = evening('2026-12-14T13:00', {backend: 'up'});
    await grown.enter(5000); assert.equal(grown.told().at(-1), 'empty | 12 月 14 日 · 周一');
    const shelf = grown.home.window.TigerestAnimeIndex.instance.open({id: '11', name: '番剧', type: 'tvshows'});
    let learned; shelf.learning = new Promise(resolve => { learned = resolve; });
    await grown.pass(120e3); assert.deepEqual(grown.told(), []);
    shelf.learning = null; learned(); await grown.pass(1000); assert.ok(grown.told().every(one => one.startsWith('empty')));
    grown.home.model.stop();
    const hangs = evening('2026-12-14T13:00', {kept: monday.kept, backend: 'down'});
    for (const value of monday.kept.values()) if (value && typeof value === 'object') delete value.schedule;
    await hangs.enter(60e3); assert.ok(hangs.told().every(one => !one.startsWith('empty')));
    hangs.home.model.stop();
});

test('today: what is told while the home is not in front is asked for on the way back, and a library is not read again and again', async () => {
    const mark = {items: [{itemId: 'Ae10', played: true, favorite: false, positionTicks: 0}]};
    for (const open of [true, false]) {
        const night = evening('2026-12-09T22:30');
        await night.enter(5000); night.arrives(10); night.hear('library'); await night.pass(5000); assert.equal(night.told().at(-1), 'ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 已入库 · 还有 1 集没看');
        const leave = () => night.home.model.stop(), watch = () => { night.watched('Ae10'); night.hear('userData', mark); };
        if (open) { watch(); await night.pass(3000); leave(); } else { leave(); watch(); await night.pass(3000); }
        night.asked.length = 0; await night.enter(20e3);
        assert.deepEqual([open, night.told().at(-1)], [open, 'ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 已入库 · 看过了']);
        night.asked.length = 0; await night.pass(90e3); assert.deepEqual(night.asked, [], 'asked for once');
        night.home.model.stop();
    }
    // An episode that goes makes the library be read from the beginning. The next one waits five minutes for that.
    const busy = evening('2026-12-09T21:00'), whole = () => busy.asked.splice(0).filter(query => query.Limit !== '0' && !query.MinDateLastSaved && !query.IsPlayed && query.IncludeItemTypes === 'Episode').length;
    await busy.enter(30e3); whole();
    busy.leaves('Be1'); busy.hear('library'); await busy.pass(30e3); assert.ok(whole() > 0);
    for (const id of ['Be2', 'Be3', 'Be4', 'Be5']) { busy.leaves(id); busy.hear('library'); await busy.pass(60e3); }
    assert.equal(whole(), 0); await busy.pass(60e3); assert.ok(whole() > 0, 'and then it is read');
    busy.home.model.stop();
    // So does one that cannot be read at all.
    const dead = evening('2026-12-09T21:00', {lists: false});
    await dead.enter(5000); dead.hear('library'); await dead.pass(30e3); dead.asked.length = 0;
    for (let count = 0; count < 8; count++) { dead.hear('library'); await dead.pass(30e3); }
    assert.equal(dead.asked.length, 0);
    dead.home.model.stop();
});

test('today: a library that could not be read is read again, after a retry and after news', async () => {
    for (const again of [night => night.home.call('home.retry', {}), night => night.hear('library')]) {
        const night = evening('2026-12-09T21:00', {lists: false});
        await night.enter(5000); assert.deepEqual([night.told(), night.home.model.state], [['loading', 'none'], 'ready'], 'the rows came');
        night.lists = true; await again(night); await night.pass(25e3);
        assert.deepEqual(night.told().at(-1), 'ready | 12 月 9 日 · 周三 | 22:00 周三的剧 第 10 集 今天 22:00 播出');
        // With the panel there a retry leaves it alone.
        night.asked.length = 0; await night.home.call('home.retry', {}); await night.pass(25e3);
        assert.deepEqual([night.told(), night.asked.length], [[], 0]);
        night.home.model.stop();
    }
});

test('leaving: every way goes through the page, with the way back kept', async () => {
    const home = open({data: fixture()}), kept = [];
    home.window.TigerestHomeMotion = {busy: false, openItem: async options => { kept.push(['item', options.library.Id, options.source]); await options.navigate(); }, openLibrary: async options => { kept.push(['library', options.library.Id, options.to]); await options.navigate(); }};
    await home.model.start({}); await home.settle();
    await home.call('home.open', {id: 'a', row: 'keep'}); await home.call('home.open', {id: 'b'});
    await home.call('home.library', {id: 'films'}); await home.call('home.library', {id: 'tigerest-favorites'});
    await home.call('home.go', {to: 'library'}); await home.call('home.go', {to: 'favorites'}); await home.call('home.go', {to: 'search'});
    assert.deepEqual(kept, [['item', 'tigerest-continue', null], ['item', 'anime', null], ['library', 'films', undefined], ['library', 'tigerest-favorites', 'favorites'], ['library', 'anime', 'library'], ['library', 'tigerest-favorites', 'favorites']]);
    assert.deepEqual(home.calls, [['item', 'a', 'Series', 'fixture'], ['item', 'b', 'Series', 'fixture'], ['item', 'films', 'CollectionFolder', 'fixture'], ['favorites'], ['item', 'anime', 'CollectionFolder', 'fixture'], ['favorites'], ['search']]);
    home.calls.length = 0;
    // From the big picture: exactly there, or the work itself when nothing was stopped.
    assert.deepEqual(await home.call('home.play', {id: 'a', row: 'keep'}), {accepted: true});
    assert.deepEqual(JSON.parse(JSON.stringify(home.calls)), [['play', {ids: ['a-r'], serverId: 'fixture', fullscreen: true, startPositionTicks: 642e7}]]);
    home.window.TigerestNativePages.methods.play = async args => ({accepted: true, args});
    assert.deepEqual((await home.call('home.play', {id: 'a'})).args, {id: 'a-r', position: 642e7}, 'the bridge plays when it can');
    // The bridge says yes before Emby has started anything: when that fails the work opens, as on the web page.
    let failed = null; home.calls.length = 0;
    home.window.TigerestNativePages.methods.play = async (args, signal, instead) => { failed = instead; return {accepted: true}; };
    assert.deepEqual(await home.call('home.play', {id: 'a', row: 'keep'}), {accepted: true}); assert.deepEqual(home.calls, []);
    failed(); await home.settle(5);
    assert.deepEqual(home.calls, [['item', 'a', 'Series', 'fixture']]); assert.deepEqual(kept.at(-1), ['item', 'tigerest-continue', null]);
    assert.deepEqual(await home.call('home.play', {id: 'b', row: 'recent'}), {opened: true});
    home.window.TigerestHomeMotion.busy = true;
    await assert.rejects(home.call('home.open', {id: 'a'}), {code: 'busy'});
    await assert.rejects(home.call('home.open', {id: 'nothing'}), {code: 'invalid'});
    home.model.stop(); home.calls.length = 0; home.window.TigerestHomeMotion.busy = false;
    await assert.rejects(home.call('home.open', {id: 'a'}), {code: 'unavailable'});
    failed(); await home.settle(5); assert.deepEqual(home.calls, [], 'the home was left meanwhile: nobody is led away');
});

test('the button of a row leads into its folder although that is not among the folders shown', async () => {
    const home = open({data: fixture(), settings: {summaryEntry: 'favorites'}});
    await home.model.start({}); await home.settle();
    await home.call('home.layout', {items: [{id: 'anime', visible: true}, {id: 'films', visible: true}, {id: 'tigerest-favorites', visible: false}]}); await home.settle();
    const keep = rowOf(home.take(), 'keep');
    assert.deepEqual([keep.more, keep.library.id, keep.cards[0].hero.tertiary], ['查看收藏', 'tigerest-favorites', {act: 'library', text: '查看收藏'}]);
    assert.deepEqual(await home.call('home.library', {id: keep.library.id}), {opened: true});
    assert.deepEqual(home.calls, [['favorites']]);
    await assert.rejects(home.call('home.library', {id: 'nothing'}), {code: 'invalid'});
    await home.call('home.summary', {value: 'continue'});
    await assert.rejects(home.call('home.library', {id: 'tigerest-continue'}), {code: 'invalid'}, 'which has no page');
    home.model.stop();
});

test('what the server tells: marks at once, a position far away later, another account from the beginning', async () => {
    const listeners = {}, known = [], data = fixture();
    const home = open({data, bridge: {on: (topic, work) => { listeners[topic] = work; }, session: () => ({key: 'k'}), items: {add: rows => known.push(...rows)}}});
    await home.model.start({}); await home.settle(); home.take();
    assert.deepEqual([...new Set(known.map(item => item.Id))].sort(), ['a', 'a-e5', 'a-r', 'b', 'b-e3']);
    const waits = []; home.window.setTimeout = (work, wait) => { waits.push(wait); return setTimeout(work, Math.min(wait, 5)); };
    const row = {itemId: 'a-r', played: false, favorite: false, positionTicks: 1};
    listeners.userData({items: [row]}); listeners.userData({items: [{...row, positionTicks: 2}]});
    assert.deepEqual(waits, [1200], 'the later position does not put off the mark');
    data.resume = []; await home.settle();
    assert.deepEqual([rowOf(home.take(), 'keep').state, waits.length], ['empty', 1]);
    listeners.userData({items: [{...row, positionTicks: 3}]}); listeners.userData({items: [{...row, positionTicks: 4}]});
    assert.deepEqual(waits.slice(1), [30000]);
    listeners.library({}); assert.equal(waits.at(-1), 1200);
    await home.settle(); home.take();
    listeners.session({key: 'k'}); assert.deepEqual(home.take(), []);
    listeners.session({key: 'k2'});
    assert.ok(home.take().some(one => one.topic === 'home.folders'), 'still the account shown: everything again');
    home.model.stop(); listeners.session({key: ''}); home.take();
    await home.model.start({}); await home.settle();
    assert.equal(of(home.take(), 'home.status')[0].state, 'loading');
    home.model.stop();
});

test('the server is reached at another address while the home is open: it goes on, with pictures from there once the bridge says so', async () => {
    const listeners = {}, data = fixture(), home = open({data, bridge: {on: (topic, listen) => { listeners[topic] = listen; }, session: () => ({key: 'one'})}});
    const pictures = list => [...new Set(JSON.stringify(list).match(/http:\/\/[^/]+/g))];
    await home.model.start({}); await home.settle(); home.take();
    home.window.setTimeout = (run, wait) => setTimeout(run, Math.min(wait, 5));
    home.api.address = 'http://other.invalid';
    assert.deepEqual(await home.call('home.folder', {id: 'films'}), {}); await home.settle();
    assert.deepEqual(rowOf(home.take(), 'recent').ids, ['f']);
    assert.deepEqual(await home.call('home.start', {}), {active: true}); home.take();
    data.resume = []; listeners.library({}); await home.settle();
    assert.equal(rowOf(home.take(), 'keep').state, 'empty', 'news arrive');
    listeners.session({key: 'two'}); await home.settle();
    const list = home.take();
    assert.deepEqual([last(list, 'home.status').state, rowOf(list, 'recent').state, pictures(list)], ['ready', 'ready', ['http://other.invalid']]);
    home.model.stop(); await home.model.start({}); await home.settle(); assert.deepEqual(of(home.take(), 'home.status'), [], 'and that is known from then on');
    // Another account signs in while the home is in front: refused until that is told, then everything from the beginning.
    home.api.user = 'other';
    await assert.rejects(home.call('home.folder', {id: 'anime'}), {code: 'unavailable'}); assert.deepEqual(await home.call('home.start', {}), {active: false}); assert.deepEqual(home.take(), []);
    listeners.session({key: 'three'}); await home.settle();
    assert.deepEqual(of(home.take(), 'home.status').map(one => one.state), ['loading', 'ready']);
    home.model.stop();
    // Watch counts of the account before that come only now: they are not its successor's.
    const late = open({data: fixture()}), held = [], read = late.api.getItems;
    late.api.getItems = async (user, query, ...rest) => { if (query.Limit === 0 && user !== 'other') await new Promise(resolve => { held.push(resolve); }); return read.call(late.api, user, query, ...rest); };
    await late.model.start({}); await late.settle();
    const {counts} = late.model; late.api.user = 'other'; late.model.account({key: 'four'}); await late.settle(); late.take();
    const before = JSON.stringify([...counts]); assert.ok(held.length > 0);
    for (const go of held) go(); await late.settle();
    assert.deepEqual([of(late.take(), 'home.card'), JSON.stringify([...late.model.counts])], [[], before]);
    late.model.stop();
    // The address changes with the first request of all.
    const early = open({data: fixture()});
    early.api.gate = query => { if (query.views) early.api.address = 'http://other.invalid'; };
    await early.model.start({}); await early.settle();
    assert.equal(last(early.take(), 'home.status').state, 'ready');
    early.model.stop();
});

test('the server is reached at another address and nobody says so: pictures not loaded yet are asked for there within ten seconds', async () => {
    const night = evening('2026-12-09T21:00'), {home} = night, pictures = list => [...new Set(JSON.stringify(list).match(/http:\/\/[^/"]+/g))];
    await night.enter(5000);
    const before = pictures(of(home.take(), 'home.row'));
    assert.equal(before.length, 1);
    night.asked.length = 0; home.api.address = 'http://other.invalid';
    await night.pass(10e3);
    const list = home.take();
    assert.deepEqual([rowOf(list, 'recent').reason, rowOf(list, 'recent').ids, pictures(of(list, 'home.row'))], ['data', ['A'], ['http://other.invalid']]);
    await night.pass(30e3); assert.deepEqual([of(home.take(), 'home.row'), night.asked.length], [[], 0], 'told once, and nothing is read for it');
    home.model.stop(); home.api.address = 'http://third.invalid'; await night.pass(30e3); assert.deepEqual(home.take(), [], 'not while another page is in front');
});

test('leaving while a row loads: the answer is dropped, the way back loads it again', async () => {
    const home = open({data: fixture()}); let release = null;
    await home.model.start({}); await home.settle(); home.take();
    home.api.gate = query => query.ParentId === 'films' ? new Promise(resolve => { release = resolve; }) : undefined;
    await home.call('home.folder', {id: 'films'}); home.model.stop(); home.take();
    home.api.gate = null; release(); await home.settle();
    assert.deepEqual(home.take(), []);
    await home.model.start({}); await home.settle();
    assert.deepEqual([rowOf(home.sent, 'recent').state, rowOf(home.sent, 'recent').library.id, rowOf(home.sent, 'recent').ids], ['ready', 'films', ['f']]);
    home.model.stop();
});

test('the samples are what the model says, and their answers run in a plain script engine', async () => {
    const vm = require('node:vm'), {make, STATES} = require(path.join(folder, 'make.cjs')), out = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'tigerest-home-samples-'));
    try {
        for (const [name, state] of Object.entries(STATES)) {
            await make(path.join(out, name), state);
            const read = file => fs.readFileSync(path.join(folder, name, file), 'utf8').replaceAll('\r', '');
            for (const file of ['start.json', 'answers.js']) assert.equal(fs.readFileSync(path.join(out, name, file), 'utf8'), read(file), `${name}/${file}: run ${path.relative(process.cwd(), path.join(folder, 'make.cjs'))}`);
            const engine = vm.createContext({}), ask = (method, args) => { engine.args = JSON.stringify(args || {}); return JSON.parse(vm.runInContext(`JSON.stringify(answer(${JSON.stringify(method)}, JSON.parse(args)))`, engine)); };
            vm.runInContext(read('answers.js'), engine);
            const topics = messages => messages.map(one => one.topic).sort().join();
            assert.equal(topics(ask('home.start').messages), topics(JSON.parse(read('start.json'))), name);
        }
        const engine = vm.createContext({}), ask = (method, args) => { engine.args = JSON.stringify(args || {}); return JSON.parse(vm.runInContext(`JSON.stringify(answer(${JSON.stringify(method)}, JSON.parse(args)))`, engine)); };
        vm.runInContext(fs.readFileSync(path.join(folder, 'answers.js'), 'utf8'), engine);
        const [loading, ready] = ask('home.folder', {id: 'films'}).messages;
        assert.deepEqual([loading.data.state, 'ids' in loading.data, ready.data.state, ready.data.library.id, ready.after, ready.key], ['loading', false, 'ready', 'films', 260, 'row recent']);
        assert.deepEqual(ask('home.move', {id: 'films', to: 'anime'}).messages[0].data.items.map(one => one.id).slice(0, 2), ['films', 'anime']);
        assert.equal(ask('home.layout', {items: [{id: 'films', visible: false}]}).error.code, 'invalid');
        assert.equal(ask('home.summary', {value: 'favorites'}).messages.at(-1).data.title, '我的收藏');
        const again = ask('home.start').messages;
        assert.deepEqual([again.find(one => one.topic === 'home.folders').data.items[0].id, again.filter(one => one.topic === 'home.row').map(one => one.data.library.id)], ['films', ['tigerest-favorites', 'films']], 'what was changed stays changed');
    } finally { fs.rmSync(out, {recursive: true, force: true}); }
});
