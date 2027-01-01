'use strict';

// What the poster wall tells the client's native page (native/wallModel.js), and what it makes of the answers:
// the real index and the real NativeWall around the made-up library of the preview's samples
// (tests/fixtures/native-pages/wall/world.js). How the web page draws the same is in test_anime_wall_ui.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const samples = require('./fixtures/native-pages/wall/make.cjs');

const root = path.join(__dirname, '..'), source = name => fs.readFileSync(path.join(root, name), 'utf8');
const plain = value => JSON.parse(JSON.stringify(value));
const settle = async () => { for (let turn = 0; turn < 20; turn++) await new Promise(resolve => setImmediate(resolve)); };
const shows = samples.shows(), films = samples.films();

// One web page. storage: what the device keeps of it.
function page(data = shows, {storage = {}, more = []} = {}) {
    const timers = [], context = {console: {warn: (...args) => context.warned.push(args.join(' ')), error() {}, info() {}}, warned: [], timers, AbortController,
        setTimeout: (task, ms) => { timers.push({task, ms}); return timers.length; }, clearTimeout() {}, setInterval: (task, ms) => { timers.push({task, ms, every: true}); return timers.length; }, clearInterval: id => { timers[id - 1].stopped = true; },
        localStorage: {getItem: key => storage[key] ?? null, setItem: (key, value) => { storage[key] = String(value); }}};
    context.window = context;
    vm.createContext(context);
    for (const name of ['native/librarySearchData.js', 'native/librarySearch.js', 'native/animeIndex.js', 'native/wallModel.js', ...more, 'tests/fixtures/native-pages/wall/world.js']) vm.runInContext(source(name), context, {filename: name});
    context.data = plain(data);
    const world = vm.runInContext('makeWall(data)', context), {wall} = world;
    const one = {context, world, wall, storage, M: context.TigerestWallModel, A: context.TigerestAnimeIndex,
        take: () => plain(world.take()),
        open: options => plain(world.open(options)),
        // Everything sent during a call, and its answer.
        call(name, args) { world.take(); const out = wall.handle(name, args); return {out: plain(out ?? null), sent: plain(world.take())}; },
        view(name, args) { const {sent} = one.call(name, args), view = sent.find(message => message.topic === 'wall.view'); assert.ok(view, name + ' draws the wall again'); return view.data; },
        ids: view => view.order.map(at => one.works.cards[at][0])};
    one.keep = messages => { one.works = messages.find(message => message.topic === 'wall.works')?.data || one.works; return messages; };
    return one;
}
const opened = (options, data) => { const one = page(data); one.first = one.keep(one.open(options)); return one; };
const topics = messages => messages.map(message => message.topic.slice(5));
const of = (messages, topic) => messages.filter(message => message.topic === 'wall.' + topic).map(message => message.data);
const gone = {code: 'gone'};

test('a library that is opened sends its works once, then what is on show', () => {
    const {first, A, world, wall} = opened();
    assert.deepEqual(topics(first), ['open', 'works', 'view', 'strip']);
    assert.ok(first.every(message => message.data.lib === '11'));
    const [open, works, view, strip] = first.map(message => message.data);
    assert.deepEqual([open.type, open.name, open.page, open.direct, open.back, open.restore, open.images], ['tvshows', '番剧', 'wall', false, false, null, {template: 'sample:poster/{id}/{tag}/{width}', checked: true}]);
    assert.deepEqual([works.cards.length, works.count, works.complete, works.enriched, works.failed, works.scheduleName], [60, '60 部 · 888 集', true, true, '', '新番时间表']);
    assert.ok(works.cards.every(card => card.length === 20 && card.every(cell => typeof cell === 'string' || Number.isFinite(cell))), 'twenty columns, texts and numbers');
    assert.equal(view.rev, works.rev);
    assert.deepEqual([view.reason, view.keep, view.order.length, new Set(view.order).size, view.controls.total, view.controls.active, view.controls.clear, view.controls.sort], ['open', false, 60, 60, '共 60 部', 0, false, 'recent']);
    assert.deepEqual(view.order.map(at => works.cards[at][0]), plain(A.sort(A.query(world.shelf.index, {}, null, {}).list, 'recent', {enriched: true}).map(entry => entry.card.id)));
    assert.equal(works.cards[view.order[0]][0], view.focus);
    assert.equal(strip.id, view.focus);
    // The rail's numbers and places mean the options of wall.works.
    for (const [at, [key, options]] of view.controls.rail.entries()) {
        const facet = works.facets[at];
        assert.equal(facet[0], key);
        assert.ok(options.length <= (facet[4] ? facet[5] : 999) && options.every(([place]) => facet[7][place]), key);
    }
    assert.ok(wall.active && !world.sent.length);
});

test('texts of a card, as the web page has them', () => {
    const {works} = opened(), card = name => works.cards.find(one => one[1] === name);
    assert.deepEqual(card('星海旅团'), ['1001', '星海旅团', '更新至 09 / 12', 'airing', '2026 秋 · 周三 22:00', '奇幻 · 战斗', 2, 2, 78, '7.8', 0, 'tag1001', '奇幻 · 战斗 · 日常', '更新至 09', 0, 640, '工房甲', '2026-12-02', 'red', '有新集']);
    assert.equal(card('铁羽少女')[10], 2, 'a Bangumi score of 8 and above');
    assert.equal(card('猫与镜')[10], 1, 'a TMDB score says so');
    const film = opened({}, films);
    assert.equal(film.works.scheduleName, '');
    assert.ok(film.works.cards.every(one => /^\d+ 分$/.test(one[13]) && ['看过', '没看'].includes(one[19])));
});

test('the wall opens before everything is read, and what comes later moves nothing', () => {
    const one = page(), first = one.open({stage: 'loading'});
    assert.deepEqual(topics(first), ['open', 'status']);
    assert.deepEqual([first[1].data.state, first[1].data.text], ['loading', '正在读取片库…']);
    assert.throws(() => one.wall.handle('sort', {value: 'name'}), {code: 'unavailable'});
    one.world.shelf.stage('part');
    const part = one.keep(one.take());
    assert.deepEqual(topics(part), ['works', 'view', 'strip']);
    assert.deepEqual([part[0].data.complete, part[0].data.count, part[1].data.reason, part[1].data.keep], [false, '60 部 · 正在读取集数', 'open', false]);
    assert.ok(!part[1].data.controls.presets.some(([key]) => ['new', 'following', 'partly', 'unseen'].includes(key)), 'what is followed is not known yet');
    one.call('focus', {id: '4002'});
    one.world.shelf.stage('full');
    const full = one.keep(one.take());
    assert.deepEqual([full[0].data.complete, full[1].data.reason, full[1].data.keep, full[1].data.focus], [true, 'data', true, '4002']);
    assert.ok(full[0].data.rev > part[0].data.rev && full[1].data.rev === full[0].data.rev);
    assert.equal(of(full, 'strip')[0].main.text, '继续看 第 6 集');
});

test('a library that cannot be read says why, and is read again', () => {
    const one = page(), first = one.open({stage: 'failed'});
    assert.deepEqual([first[1].data.state, first[1].data.text], ['failed', '读不到这个片库：服务器没有回应']);
    assert.deepEqual(topics(one.call('retry', {}).sent), ['works', 'view', 'strip']);
    const broken = opened({stage: 'broken'});
    assert.deepEqual([broken.works.failed, broken.works.count], ['服务器没有回应', '60 部 · 集数没有读完']);
    assert.equal(of(broken.first, 'strip')[0].progress.text, '集数和观看进度没有读完，点上方的「重试」');
    const empty = opened({stage: 'empty'});
    assert.deepEqual([of(empty.first, 'view')[0].empty, of(empty.first, 'view')[0].focus, of(empty.first, 'strip')[0].none], ['这个片库里还没有作品。', '', true]);
});

test('typing searches at every key, by pinyin too, and offers filters', () => {
    const one = opened();
    one.call('sort', {value: 'score'});
    const pinyin = one.view('text', {value: 'dengta', seq: 7});
    assert.deepEqual([one.ids(pinyin)[0], pinyin.textSeq, pinyin.reason, pinyin.controls.sort, pinyin.controls.sorts[0], pinyin.controls.text], ['4000', 7, 'text', 'match', ['match', '匹配度', ''], 'dengta']);
    assert.deepEqual(pinyin.controls.chips, [['text', '搜索：dengta']]);
    const tag = one.view('text', {value: '治愈', seq: 8});
    assert.deepEqual(tag.controls.chips.at(-1), ['suggest', 'tag', '治愈', '标签：治愈']);
    const chosen = one.view('facet', {key: 'tag', value: '治愈', mode: 'suggest'});
    assert.deepEqual([chosen.controls.text, chosen.controls.sort, chosen.controls.chips, chosen.order.length], ['', 'score', [['facet', 'tag', '治愈', '治愈']], 13]);
    const none = one.view('text', {value: '没有这种东西', seq: 9});
    assert.deepEqual([none.order, none.empty, none.focus], [[], '没有符合条件的作品。去掉一个条件试试。', '']);
    assert.equal(one.view('clearText', {}).controls.sort, 'score', 'the order from before the search is back');
});

test('letters that are no word yet and find nothing leave the wall as it is', () => {
    const one = opened();
    one.call('sort', {value: 'score'});
    const found = one.view('text', {value: 'deng', seq: 1, open: true});
    assert.ok(found.order.length > 0 && found.controls.sort === 'match');
    const barren = one.call('text', {value: 'dengq', seq: 2, open: true});
    assert.deepEqual([barren.out.barren, barren.out.text, barren.sent], [true, 'deng', []]);
    // What is asked of the wall now is asked of what it shows.
    const random = one.call('random', {});
    assert.ok(one.ids(found).includes(random.out.id));
    const next = one.view('view', {value: 'list'});
    assert.deepEqual([next.order, next.controls.text, next.controls.sort, next.textSeq], [found.order, 'deng', 'match', 2]);
    // The word is finished: now it counts.
    const none = one.view('text', {value: 'dengq', seq: 3});
    assert.deepEqual([none.order, none.controls.text, none.textSeq], [[], 'dengq', 3]);
    one.view('clearText', {});
    // From the first letter on: the order from before the search is still the one to come back to.
    assert.equal(one.call('text', {value: 'qqq', seq: 4, open: true}).out.barren, true);
    assert.deepEqual([one.view('view', {value: 'poster'}).controls.sort, one.view('text', {value: 'deng', seq: 5, open: true}).controls.sort, one.view('clearText', {}).controls.sort], ['score', 'match', 'score']);
});

test('filters: seasons say so on their cards, choices light up, and everything can be cleared', () => {
    const one = opened(), before = one.works.cards;
    const year = one.view('facet', {key: 'year', value: '2024'});
    const at = year.order.find(place => before[place][1] === '花城物语');
    assert.ok(at !== undefined && year.over[at], 'its first season is of 2024');
    assert.equal(year.over[at].meta, '2024 春');
    const facet = one.works.facets.find(facet => facet[0] === 'year'), rail = year.controls.rail.find(([key]) => key === 'year');
    assert.deepEqual(rail[2].map(place => facet[7][place][0]), ['2024']);
    assert.deepEqual(year.controls.chips, [['facet', 'year', '2024', '2024']]);
    assert.equal(of(one.call('focus', {id: before[at][0]}).sent, 'strip')[0].season, 1);
    // Tags go one at a time until several are asked for.
    one.call('reset', {});
    one.call('facet', {key: 'tag', value: '悬疑'});
    assert.deepEqual(one.view('facet', {key: 'tag', value: '治愈'}).controls.chips.map(chip => chip[2]), ['治愈']);
    one.call('tagMode', {mode: 'any'});
    const both = one.view('facet', {key: 'tag', value: '悬疑'});
    assert.deepEqual([both.controls.tagMode, both.controls.chips.map(chip => chip[2])], ['any', ['治愈', '悬疑']]);
    const all = one.view('tagMode', {mode: 'all'});
    assert.ok(all.order.length < both.order.length);
    assert.deepEqual(one.view('tagMode', {mode: 'one'}).controls.chips.map(chip => chip[2]), ['悬疑'], 'the one chosen last stays');
    assert.equal(one.view('facet', {key: 'tag', value: '悬疑', mode: 'add'}).controls.chips.length, 1, 'adding never removes');
    assert.equal(one.view('clear', {key: 'tag'}).order.length, 60);
    const nothing = one.call('facet', {key: 'tag', value: '没有这个标签'});
    assert.deepEqual(nothing.sent, []);
});

test('orders, both looks, and what is remembered of them on the device', () => {
    const one = opened();
    const quarters = one.view('sort', {value: 'premiere'});
    assert.deepEqual(quarters.groups[0].slice(0, 2), [0, '2027 冬']);
    assert.equal(quarters.groups.reduce((sum, group) => sum + group[2], 0), 60);
    assert.deepEqual(one.view('view', {value: 'list'}).groups, quarters.groups, 'the list has the same headings');
    one.call('tagMode', {mode: 'all'});
    one.call('text', {value: 'x', seq: 1});
    assert.deepEqual(JSON.parse(one.storage['tigerest-wall-prefs']), {'sample|viewer|11': {sort: 'premiere', direction: '', view: 'list', tagMode: 'all'}}, 'as the web page keeps them; the order of a search is not one of them');
    const later = page(shows, {storage: one.storage}), controls = of(later.open(), 'view')[0].controls;
    assert.deepEqual([controls.sort, controls.view, controls.tagMode, controls.text], ['premiere', 'list', 'all', '']);
});

test('the direction of an order: turned round, its own again with another order, and kept with the library', () => {
    const one = opened(), said = view => [view.controls.sort, view.controls.direction], sort = args => one.view('sort', args), kept = () => JSON.parse(one.storage['tigerest-wall-prefs'])['sample|viewer|11'];
    assert.deepEqual(said(of(one.first, 'view')[0]), ['recent', 'desc']);
    assert.deepEqual(of(one.first, 'view')[0].controls.sorts.map(([order, , own]) => [order, own]), [['recent', 'desc'], ['premiere', 'desc'], ['rank', 'asc'], ['score', 'desc'], ['collects', 'desc'], ['played', 'desc'], ['added', 'desc'], ['name', 'asc']]);
    // 开播时间 from the first quarter on: the headings go the same way.
    const newest = sort({value: 'premiere'}), oldest = sort({direction: 'asc'});
    assert.deepEqual([said(newest), said(oldest)], [['premiere', 'desc'], ['premiere', 'asc']]);
    const dated = view => view.groups.map(group => group[1]).filter(label => label !== '时间不明');
    assert.deepEqual(dated(oldest), dated(newest).reverse());
    assert.deepEqual(oldest.groups.map(group => group[0]), oldest.groups.map((group, at) => oldest.groups.slice(0, at).reduce((sum, before) => sum + before[2], 0)));
    assert.deepEqual([kept().sort, kept().direction], ['premiere', 'asc']);
    assert.deepEqual(said(sort({direction: 'desc'})), ['premiere', 'desc']);
    assert.equal(kept().direction, '', 'its own direction is kept as none');
    // Another order begins in its own direction, whichever the one before was turned to.
    sort({direction: 'asc'});
    assert.deepEqual([said(sort({value: 'added'})), kept().direction], [['added', 'desc'], '']);
    sort({direction: 'asc'});
    assert.deepEqual(said(sort({value: 'collects', turn: true})), ['collects', 'desc'], 'on a head of the list as well');
    // A press on a head of the list: the order's own way first, then round, and round again.
    assert.deepEqual([sort({value: 'name', turn: true}), sort({value: 'name', turn: true}), sort({value: 'name', turn: true})].map(said), [['name', 'asc'], ['name', 'desc'], ['name', 'asc']]);
    sort({value: 'name', turn: true});
    assert.deepEqual(said(sort({value: 'name'})), ['name', 'desc'], 'the order it has already, chosen again, changes nothing');
    assert.deepEqual(said(sort({value: 'score'})), ['score', 'desc'], 'another order begins in its own direction');
    const low = sort({direction: 'asc'});
    // A search goes by how well it matches, which has no direction, and gives both back.
    const found = one.view('text', {value: 'dengta', seq: 1});
    assert.deepEqual([said(found), kept().sort, kept().direction], [['match', ''], 'score', 'asc']);
    assert.deepEqual(said(sort({value: 'match', turn: true})), ['match', '']);
    assert.deepEqual([kept().sort, kept().direction], ['score', 'asc'], 'a search\'s order is not the library\'s');
    one.call('view', {value: 'list'});
    const back = one.view('clearText', {});
    assert.deepEqual([said(back), back.order], [['score', 'asc'], low.order]);
    assert.equal(one.call('text', {value: 'qqq', seq: 2, open: true}).out.barren, true);
    assert.deepEqual(said(one.view('view', {value: 'poster'})), ['score', 'asc'], 'letters that find nothing leave it as it is');
    // The next visit begins with it.
    const later = page(shows, {storage: one.storage});
    assert.deepEqual(said(of(later.open(), 'view')[0]), ['score', 'asc']);
    // What the storage says is only taken when it is a direction, and not the order's own.
    for (const [direction, expected] of [['desc', ['score', 'desc']], ['up', ['score', 'desc']], [undefined, ['score', 'desc']]])
        assert.deepEqual(said(of(page(shows, {storage: {'tigerest-wall-prefs': JSON.stringify({'sample|viewer|11': {sort: 'score', direction, view: 'poster', tagMode: 'one'}})}}).open(), 'view')[0]), expected);
});

test('without data from Bangumi an order that needs them gives way to the first one, in its own direction', () => {
    const kept = {sort: 'collects', direction: 'asc', view: 'poster', tagMode: 'one'}, storage = {'tigerest-wall-prefs': JSON.stringify({'sample|viewer|11': kept})};
    const {controls} = of(page(shows, {storage}).open({stage: 'plain'}), 'view')[0];
    assert.deepEqual([controls.sort, controls.direction, controls.sorts.map(([order]) => order)], ['recent', 'desc', ['recent', 'premiere', 'score', 'played', 'added', 'name']]);
    assert.deepEqual(JSON.parse(storage['tigerest-wall-prefs'])['sample|viewer|11'], kept, 'what was chosen waits for them');
    const later = of(page(shows, {storage}).open(), 'view')[0].controls;
    assert.deepEqual([later.sort, later.direction], ['collects', 'asc']);
});

test('a shortcut brings its own order and direction, and gives back the library\'s', () => {
    const one = opened(), said = view => [view.controls.sort, view.controls.direction], lit = view => view.controls.presets.filter(preset => preset[2]).map(preset => preset[0]);
    one.call('sort', {value: 'recent'});
    one.call('sort', {direction: 'asc'});
    const [key] = of(one.first, 'view')[0].controls.presets.find(([name]) => name === 'quarter');
    const on = one.view('preset', {key});
    assert.deepEqual([lit(on), said(on)], [[key], ['recent', 'desc']]);
    assert.deepEqual(lit(one.view('sort', {direction: 'asc'})), [], 'turned round it is not what the shortcut asks for');
    assert.deepEqual(lit(one.view('sort', {direction: 'desc'})), [key]);
    one.call('sort', {direction: 'asc'});
    one.call('preset', {key});
    const off = one.view('preset', {key});
    assert.deepEqual([lit(off), said(off), off.order.length], [[], ['recent', 'asc'], 60]);
});

test('shortcuts are lit while the wall shows what they ask for', () => {
    const one = opened(), lit = view => view.controls.presets.filter(preset => preset[2]).map(preset => preset[0]);
    const quarter = one.view('preset', {key: 'quarter'});
    assert.deepEqual([lit(quarter), quarter.order.length], [['quarter'], quarter.controls.presets.find(([key]) => key === 'quarter')[1]]);
    assert.deepEqual(lit(one.view('sort', {value: 'name'})), []);
    one.call('sort', {value: 'recent'});
    assert.equal(one.view('preset', {key: 'quarter'}).order.length, 60, 'pressed again it goes out');
    const {out, sent} = one.call('random', {});
    assert.deepEqual([sent[0].topic, sent[0].data.why, sent[0].data.id, of(sent, 'strip').at(-1)?.id ?? out.id], ['wall.reveal', 'random', out.id, out.id]);
});

test('the strip follows the focus, and says again what it says only when asked', () => {
    const one = opened();
    const [strip] = of(one.call('focus', {id: '4002'}).sent, 'strip');
    assert.deepEqual([strip.name, strip.original, strip.progress.text, strip.main, strip.detail, strip.poster, strip.studios, strip.labels], ['第七航站楼', '第七ターミナル', '看了 5 / 24 集 · 还有 19 集没看', {text: '继续看 第 6 集', act: 'play'}, true, ['4002', 'tag4002'], ['灯火映画'], ['动画制作', '监督']]);
    assert.equal(strip.progress.parts.map(part => part[0]).join(''), strip.progress.text);
    assert.equal(one.call('focus', {id: '4002'}).sent.length, 1);
    assert.deepEqual(one.call('focus', {id: 'nobody'}), {out: {found: false}, sent: []});
    one.world.shelf.rebuild();
    assert.deepEqual(topics(one.take()), ['works', 'view'], 'newer data that says the same leaves the strip alone');
    // Without the backend's summary Emby's own follows.
    const alone = opened({stage: 'plain'}), strips = of(alone.first, 'strip');
    assert.deepEqual([strips[0].summary, strips.at(-1).summary, strips.at(-1).tags], ['', '这是服务器上的简介，第三方资料没有的时候用它。', []]);
});

test('a summary that comes late changes nothing but the summary', () => {
    const one = page(shows), {world, wall} = one, api = wall.model.services().manager.currentApiClient(), asked = [];
    for (const subject of Object.values(world.works.subjects)) delete subject.summary;
    api.getItem = (user, id) => ({then: done => { asked.push([id, done]); return {catch() {}}; }});
    const answer = id => asked.splice(0).filter(([asked]) => asked === id).forEach(([, done]) => done({Id: id, Overview: '简介来了。'}));
    one.keep(one.open({stage: 'part'}));
    assert.equal(of(one.call('focus', {id: '4002'}).sent, 'strip')[0].progress.text, '正在读取集数和观看进度…');
    // Every episode is read by the time the server says what the work is about.
    world.shelf.stage('full');
    const before = of(one.keep(one.take()), 'strip').at(-1);
    assert.equal(before.progress.text, '看了 5 / 24 集 · 还有 19 集没看');
    answer('4002');
    const [after, ...more] = of(one.take(), 'strip');
    assert.deepEqual([{...after, seq: 0}, more], [{...before, seq: 0, summary: '简介来了。'}, []]);
    assert.equal(wall.model.peeked.card, wall.index.byId.get('4002'), 'and what is played or opened next is of the newest index');
    // Behind the page of the work it waits for the way back.
    one.call('focus', {id: '4003'}); wall.pause(); answer('4003'); one.take();
    wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    assert.deepEqual(one.take().map(message => [message.topic, message.data.id, message.data.summary]), [['wall.resume', undefined, undefined], ['wall.strip', '4003', '简介来了。']]);
    wall.pause(); wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    assert.deepEqual(topics(one.take()), ['pause', 'resume'], 'and is said once');
    // On the schedule, where the entry has another place by then.
    one.call('schedule', {on: true}); one.call('scheduleToggle', {all: true});
    const at = wall.model.week.entries.findLastIndex(entry => entry.card && !wall.model.overviews.has(entry.card.id)), {id} = wall.model.week.entries[at].card;
    one.call('scheduleFocus', {at});
    const [week] = of(one.call('scheduleToggle', {all: false}).sent, 'schedule');
    assert.notEqual(week.focus, at);
    answer(id);
    assert.deepEqual(of(one.take(), 'strip').map(strip => [strip.id, strip.at, strip.summary]), [[id, week.focus, '简介来了。']]);
});

test('the filter panel: a draft with live numbers, taken over only when it is applied', () => {
    const one = opened(), facetOf = key => one.works.facets.find(facet => facet[0] === key);
    one.call('facet', {key: 'year', value: '2026'});
    const [editor] = of(one.call('editorOpen', {key: 'studio'}).sent, 'editor');
    assert.deepEqual([editor.open, editor.title, editor.key, editor.mode, editor.draft.year.map(at => facetOf('year')[7][at][0])], [true, '筛选番剧', 'studio', 'one', ['2026']]);
    for (const [key, , , , , , , options] of one.works.facets) assert.equal(editor.counts[key].length, options.length, key);
    const studio = facetOf('studio')[7].findIndex(option => option[0] === '灯火映画'), count = editor.counts.studio[studio];
    const {out, sent} = one.call('editorToggle', {key: 'studio', value: '灯火映画'});
    assert.deepEqual([topics(sent), out.result, sent[0].data.apply, sent[0].data.draft.studio], [['editor'], count, `查看 ${count} 部`, [studio]], 'the wall itself has not changed');
    one.call('editorMode', {mode: 'any'});
    one.call('editorToggle', {key: 'tag', value: '悬疑'});
    assert.equal(of(one.call('editorToggle', {key: 'tag', value: '治愈'}).sent, 'editor')[0].draft.tag.length, 2);
    assert.equal(of(one.call('editorClear', {key: 'tag'}).sent, 'editor')[0].draft.tag, undefined);
    assert.equal(of(one.call('editorGroup', {key: 'score'}).sent, 'editor')[0].key, 'score');
    const applied = one.call('editorApply', {});
    assert.deepEqual([applied.sent[0].data, applied.sent[1].data.order.length, applied.sent[1].data.controls.tagMode], [{lib: '11', open: false}, count, 'any']);
    assert.throws(() => one.wall.handle('editorToggle', {value: 'x'}), gone);
    // Left without applying, by its button or by Back.
    one.call('editorOpen', {}); one.call('editorReset', {}); one.call('editorClose', {});
    assert.equal(one.view('sort', {value: 'score'}).order.length, count);
    one.call('editorOpen', {});
    assert.equal(one.wall.back(), true);
    assert.deepEqual(one.take(), [{topic: 'wall.editor', data: {lib: '11', open: false}}]);
    // Newer data counts an open panel again; with nothing left to choose from it closes.
    one.call('editorOpen', {});
    one.world.shelf.rebuild();
    assert.ok(topics(one.keep(one.take())).includes('editor'));
    one.world.shelf.stage('failed');
    assert.deepEqual(topics(one.take()), ['editor', 'status']);
});

test('the schedule: a day without anything says so, the two drawings take turns, one is enough in an empty week', () => {
    const one = opened(), [week] = of(one.call('schedule', {on: true}).sent, 'schedule');
    for (const day of week.days) assert.equal(day.off === null, day.items.length > 0, day.name);
    const [mine] = of(one.call('scheduleToggle', {mine: true}).sent, 'schedule'), off = mine.days.filter(day => !day.items.length).map(day => day.off);
    assert.ok(off.length > 1 && off.length < 7, String(off.length));
    assert.deepEqual(plain(off), off.map((_, at) => ({text: '没有在追的', art: 'week-off-' + (at % 2 + 1)})));
    const {daysOff} = one.M, days = (...counts) => ({week: counts.map((count, at) => ({items: Array(count).fill({}), today: at === 2}))});
    assert.deepEqual(plain(daysOff(days(0, 0, 3, 0, 1, 1, 0)).map(day => day && day.art)), ['week-off-1', 'week-off-2', null, 'week-off-1', null, null, 'week-off-2']);
    assert.deepEqual(plain(daysOff(days(0, 0, 0, 0, 0, 0, 0)).map(day => [day.text, day.art])), [0, 1, 2, 3, 4, 5, 6].map(at => ['没有更新', at === 2 ? 'week-off-1' : '']));
});

test('the schedule: the week, the two switches, an entry chosen, and the way back', async () => {
    const one = opened(), {sent, out} = one.call('schedule', {on: true}), [week] = of(sent, 'schedule');
    assert.deepEqual([topics(sent), out.seq], [['schedule', 'strip'], week.seq]);
    assert.deepEqual([week.title, week.quarter, week.span, week.direct, week.canAll, week.mine, week.all, week.focus], ['新番时间表', '2026 秋', '本周 12/7 – 12/13', false, true, false, false, -1]);
    assert.deepEqual(week.days.map(day => day.name), ['周一', '周二', '周三', '周四', '周五', '周六', '周日']);
    assert.deepEqual(week.days.filter(day => day.today).map(day => [day.name, day.date]), [['周三', '12/9']]);
    for (const day of week.days) assert.ok(day.count === day.items.length + ' 部' && day.items.every(at => week.entries[at]));
    assert.equal(week.summaryParts.map(parts => parts.map(part => part[0]).join('')).join(), week.summary.join());
    const at = week.entries.findIndex(entry => entry.title === '夜风咖啡馆');
    assert.deepEqual([week.entries[at].time, week.entries[at].id, week.entries[at].poster], ['24:30 · 第 11 集', '1002', ['1002', 'tag1002']]);
    assert.equal(of(one.call('scheduleFocus', {at, rev: week.rev}).sent, 'strip')[0].at, at);
    assert.deepEqual(one.call('scheduleFocus', {at, rev: week.rev - 1}).out, {found: false}, 'a place in an older week');
    // Newer data: the chosen entry stays chosen.
    one.world.shelf.rebuild();
    const again = of(one.take(), 'schedule')[0];
    assert.equal(again.entries[again.focus].title, '夜风咖啡馆');
    const all = of(one.call('scheduleToggle', {all: true}).sent, 'schedule')[0], absent = all.entries.findIndex(entry => !entry.id);
    assert.ok(all.all && all.entries.length > week.entries.length && all.entries[absent].image.startsWith('sample:poster/subject-'));
    // What has no day this week is a line below the days: folded, unfolded by a press, folded by the next.
    assert.deepEqual(all.beside.map(({key, name, count, items}) => [key, name, count, items.map(at => all.entries[at].title + ' ' + all.entries[at].time)]),
        [['finished', '这一季已经播完', '3 部', ['歌岛 12/6 播完', '旅猫 12/5 播完', '已播完丁 11/19 播完']], ['later', '还没开播', '1 部', ['未开播戊 12/25 开播']]]);
    const press = key => of(one.call('scheduleToggle', {beside: key}).sent, 'schedule')[0].open;
    assert.deepEqual([all.open, press('finished'), press('later'), press('later'), press('later')], ['', 'finished', 'later', '', 'later']);
    assert.equal(of(one.call('scheduleFocus', {at: all.beside[0].items[1]}).sent, 'strip')[0].id, '1023', 'a work there comes into the strip like any other');
    assert.deepEqual([false, true].map(on => of(one.call('scheduleToggle', {all: on}).sent, 'schedule')[0].open), ['', 'later'], 'chosen still, when there is something of the kind again');
    assert.equal(press('later'), '');
    const missing = of(one.call('scheduleFocus', {at: absent}).sent, 'strip')[0];
    assert.deepEqual([missing.missing, missing.main, missing.id, missing.progress.text], [true, null, '', '片库里没有这部']);
    const mine = of(one.call('scheduleToggle', {mine: true, all: false}).sent, 'schedule')[0];
    assert.ok(mine.entries.length && mine.entries.every(entry => entry.mine));
    // Back leaves it for the wall, which stands as it was.
    assert.equal(one.wall.back(), true);
    const wall = of(one.keep(one.take()), 'view')[0];
    assert.deepEqual([wall.reason, wall.keep, wall.rev], ['page', true, one.works.rev]);
    assert.equal(one.wall.back(), false, 'and Back on the wall is not its own');
    assert.equal(one.world.calls.filter(([name]) => name === 'turned').length, 3, 'the bridge is told which page this is');
    // A tag on the strip of the schedule leads to the wall.
    one.call('schedule', {on: true});
    const tagged = one.keep(one.call('facet', {key: 'tag', value: '治愈', mode: 'add'}).sent);
    assert.deepEqual(of(tagged, 'view')[0].controls.chips, [['facet', 'tag', '治愈', '治愈']]);
    // It begins at the top, wherever the wall was left before the schedule was opened.
    const far = opened();
    far.call('focus', {id: far.ids(of(far.first, 'view')[0])[40]}); far.call('scrolled', {top: 2400});
    far.call('schedule', {on: true});
    const anew = far.view('facet', {key: 'tag', value: '治愈', mode: 'add'});
    assert.deepEqual([anew.reason, anew.keep, anew.focus, far.wall.at], ['facet', false, far.ids(anew)[0], 0]);
    assert.equal(far.world.calls.filter(([name]) => name === 'turned').length, 3, 'the bridge is told which page this is');
    // A broadcast that is not in the library stays chosen behind another page.
    const away = opened();
    away.call('schedule', {on: true}); away.call('scheduleToggle', {all: true});
    const [chosen] = of(away.call('scheduleFocus', {at: away.wall.model.week.entries.findIndex(entry => !entry.card)}).sent, 'strip');
    assert.equal(chosen.missing, true);
    away.wall.pause(); away.wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    assert.deepEqual(topics(away.take()), ['pause', 'resume'], 'what the strip says of it stands');
    // Opened as a page of its own it goes back to where it was opened from.
    const direct = opened({page: 'schedule'});
    assert.deepEqual([topics(direct.first).filter(topic => topic !== 'strip'), of(direct.first, 'open')[0].page, of(direct.first, 'schedule')[0].direct, direct.wall.back()], [['open', 'schedule'], 'schedule', true, false]);
    await settle();
    assert.equal(of(direct.take(), 'schedule').length <= 1, true);
});

test('into a work and back: the wall stands as it was left; a fresh visit starts anew', async () => {
    const one = opened();
    one.call('facet', {key: 'tag', value: '治愈'});
    one.call('text', {value: 'xi', seq: 3});
    one.call('clearText', {});
    one.wall.handle('scrolled', {top: 412.5, focus: '4000'});
    await one.wall.handle('open', {id: '4000'});
    const [method, args] = one.world.calls.at(-1);
    assert.deepEqual([method, args.to, args.id, args.item.Type, args.origin], ['open', 'item', '4000', 'Series', 'wall']);
    // Emby kept the page: nothing is sent but that it is shown again.
    one.wall.pause();
    assert.deepEqual(topics(one.take()), ['pause']);
    one.wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    assert.deepEqual(topics(one.take()), ['resume']);
    assert.deepEqual(plain(one.world.calls.at(-1)), ['refresh', false]);
    // What changed behind the work's page is told on the way back.
    one.wall.pause();
    one.world.shelf.rebuild();
    assert.deepEqual(topics(one.take()), ['pause']);
    one.wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    const news = one.keep(one.take());
    assert.deepEqual([topics(news), of(news, 'view')[0].reason], [['resume', 'works', 'view', 'strip'], 'data']);
    // Emby dropped the page: another one takes its place.
    await one.wall.handle('open', {id: '4000'});
    one.wall.destroy();
    assert.deepEqual(topics(one.take()), ['pause', 'leave']);
    const back = one.keep(one.open({back: true})), [open] = of(back, 'open'), [view] = of(back, 'view');
    assert.deepEqual([open.back, open.restore, view.reason, view.scroll, view.focus, view.controls.chips.length], [true, {focus: '4000', scroll: 412.5}, 'back', 412.5, '4000', 1]);
    const fresh = one.keep(one.open({back: true}));
    assert.deepEqual([of(fresh, 'open')[0].back, of(fresh, 'view').at(-1).controls.chips.length], [false, 0], 'what was kept is used once: this is a fresh visit');
});

test('back at an older visit of a wall, the native page is told of it again where a newer one of the same library was told since', () => {
    // Wall with a filter, a work, then the schedule or the library in the bar, and Back twice. Emby has a view for each
    // visit, the client one native page for all of a library.
    for (const [name, params, kept] of [['the schedule', {page: 'schedule'}, true], ['the wall without the filter', {}, true], ['the schedule, which Emby dropped', {page: 'schedule'}, false]]) {
        const one = opened(), {M, wall: older} = one, newer = new M.NativeWall(new M.WallModel(older.model.services), older.hooks), visit = {parentId: '11', type: 'tvshows'};
        const chosen = one.view('facet', {key: 'tag', value: '治愈'}), focus = one.ids(chosen)[3];
        assert.ok(chosen.order.length < 60);
        one.call('drawn', {}); one.call('scrolled', {top: 412.5, focus});
        older.pause(); one.take();
        newer.resume({...visit, ...params}, {back: false});
        const told = one.keep(one.take());
        assert.deepEqual([of(told, 'open')[0].page, of(told, 'view').map(view => view.order.length), of(told, 'schedule').length], params.page ? ['schedule', [], 1] : ['wall', [60], 0], name);
        if (kept) newer.pause(); else newer.destroy();
        one.take();
        older.resume(visit, {refresh: false, back: true});
        const back = one.keep(one.take()), [open] = of(back, 'open'), [view] = of(back, 'view');
        assert.deepEqual(topics(back), ['resume', 'open', 'status', 'works', 'view', 'strip'], name);
        assert.deepEqual([open.back, view.reason, view.scroll, view.focus], [true, 'back', 412.5, focus], name + ': it stands where it was left');
        assert.deepEqual([open.page, view.rev, view.order.length, view.controls.chips, view.controls.total], ['wall', one.works.rev, chosen.order.length, [['facet', 'tag', '治愈', '治愈']], chosen.controls.total], name);
        // What is pressed now is of the cards the page holds.
        assert.equal(one.view('sort', {value: 'name'}).rev, one.works.rev, name);
        // Emby drops the newer view later: the page stays with the older visit.
        newer.destroy();
        older.pause(); older.resume(visit, {refresh: false, back: true});
        assert.deepEqual(topics(one.take()), ['pause', 'resume'], name + ': said once');
    }
});

test('a library the bridge does not take is said to be too large, and opens as a directory', () => {
    const one = page(), {send} = one.wall.hooks, browsed = [];
    one.wall.hooks.browse = data => browsed.push(plain(data));
    one.wall.hooks.send = (name, data) => name === 'works' ? false : send(name, data);
    const state = messages => of(messages, 'status').at(-1)?.state;
    assert.equal(state(one.open()), 'failed');
    const directory = {id: '11', title: '番剧', kind: 'folder', type: 'tvshows', replace: true};
    one.world.shelf.rebuild();
    assert.equal(state(one.take()), 'failed', 'and newer data do not take that back');
    assert.deepEqual(browsed, [directory], 'once for a visit: whoever went on from there stays where he is');
    // Back at the wall itself, when the directory browser was given up meanwhile: its button leads there again.
    one.world.calls.length = 0;
    one.call('retry', {});
    assert.deepEqual([browsed, plain(one.world.calls.filter(([name]) => name === 'retry'))], [[directory, directory], []], 'and the library is not read once more for nothing');
    one.wall.hooks.send = send;
    one.call('ready', {}); one.wall.draw('data');
    assert.equal(state(one.take()), 'cards');
});

test('a film of the way back: the card is brought into view, by the id it has here', async () => {
    const one = opened(), places = messages => of(messages, 'view').map(({reason, keep, focus, scroll}) => [reason, keep, focus, scroll]);
    assert.equal(await one.wall.reveal('4003', 100), '4003');
    let sent = one.take();
    assert.deepEqual(of(sent, 'reveal').map(reveal => [reveal.id, reveal.why]), [['4003', 'back']]);
    // The native page reads its cards beside the interface: while it has none, a card cannot be brought into view.
    assert.deepEqual(places(sent), [['back', false, '4003', null]], 'so the cards say where to stand, too');
    // One made only after that asks for everything, and stands at the same card.
    assert.deepEqual(places(one.call('ready', {}).sent), [['back', false, '4003', null]]);
    one.call('drawn', {});
    assert.equal(await one.wall.reveal('4002', 100), '4002');
    sent = one.take();
    assert.deepEqual([of(sent, 'reveal').map(reveal => reveal.id), places(sent)], [['4002'], []], 'the cards are there: nothing is dealt anew');
    assert.equal(await one.wall.reveal('999999', 100), '', 'not on this wall');
    one.world.shelf.hidden = {777: '4003'};
    assert.equal(await one.wall.reveal('777', 100), '4003', 'the item of another folder');
    one.call('schedule', {on: true});
    assert.equal(await one.wall.reveal('4003', 100), '', 'the schedule is on show');
    let up = false;
    const wall = opened();
    wall.wall.drawn(1000).then(() => { up = true; });
    await settle();
    assert.equal(up, false);
    wall.wall.handle('drawn', {});
    wall.context.timers.splice(0).filter(timer => !timer.every).forEach(timer => timer.task());
    await settle();
    assert.equal(up, true);
});

test('playing: the next episode through the bridge; without one, or when it fails, the work opens', async () => {
    const one = opened(), last = () => one.world.calls.at(-1);
    await one.wall.handle('play', {id: '4002'});
    assert.deepEqual(plain(last()), ['play', {id: '4002-1-6', position: 'resume'}]);
    await one.wall.handle('play', {id: '4003'});
    assert.equal(last()[0], 'open', 'all watched');
    one.world.answers.play = () => { throw new Error('no player'); };
    await one.wall.handle('play', {id: '4002'});
    assert.equal(last()[0], 'open');
    assert.ok(one.context.warned.length);
    // The bridge says yes before Emby has started anything, and tells later that it could not.
    let failed = null;
    one.wall.hooks.call = (method, args, signal, instead) => { one.world.calls.push([method, args]); failed = instead || failed; return Promise.resolve({accepted: true}); };
    await one.wall.handle('play', {id: '4002'});
    assert.equal(last()[0], 'play');
    failed(new Error('502'));
    assert.deepEqual([last()[0], last()[1].id, last()[1].origin], ['open', '4002', 'wall']);
    // Somewhere else by then, nothing opens out of the blue.
    await one.wall.handle('play', {id: '4002'});
    one.wall.pause();
    const said = one.world.calls.length;
    failed(new Error('504'));
    assert.equal(one.world.calls.length, said);
    const film = opened({}, films), id = film.works.cards[0][0];
    await film.wall.handle('play', {id});
    assert.deepEqual(plain(film.world.calls.at(-1)), ['play', {id, position: 'resume'}]);
});

test('Emby\'s menu for a work: what it did is read, and once more where the server goes on', async () => {
    const one = opened(), refreshed = () => one.world.calls.filter(([name]) => name === 'refresh').length;
    assert.ok((await one.wall.handle('menu', {id: '4002'})).commands.some(command => command.id === 'markplayed'));
    const did = await one.wall.handle('menuCommand', {id: '4002', command: 'markplayed'});
    assert.deepEqual([did.updated, refreshed()], [true, 1]);
    const again = one.keep(one.take());
    assert.equal(again[0].data.cards.find(card => card[0] === '4002')[7], 0, 'and the wall says so');
    one.context.timers.splice(0);
    await one.wall.handle('menuCommand', {id: '4002', command: 'refresh'});
    await settle();
    const later = one.context.timers.filter(timer => timer.ms === 20000);
    assert.equal(later.length, 1);
    later[0].task();
    assert.equal(refreshed(), 3);
    // What was to be deleted is still there: the server takes its time, or the question was answered with no.
    one.world.answers.menuRun = () => ({command: 'delete', updated: false, slow: true});
    one.context.timers.splice(0);
    await one.wall.handle('menuCommand', {id: '4002', command: 'delete'});
    await settle();
    assert.deepEqual([refreshed(), one.context.timers.filter(timer => timer.ms === 20000).length], [4, 1]);
    // A dialog that stays open is not waited for; Back is Emby's meanwhile.
    let close;
    one.world.answers.menuRun = () => ({then: (done, failed) => new Promise(resolve => { close = () => resolve({command: 'edit', updated: true}); }).then(done, failed)});
    one.context.timers.splice(0);
    const asked = one.wall.handle('menuCommand', {id: '4002', command: 'edit'});
    await settle();
    one.context.timers.splice(0).forEach(timer => timer.task());
    assert.deepEqual(plain(await asked), {command: 'edit', pending: true});
    one.call('schedule', {on: true});
    assert.equal(one.wall.back(), false);
    close();
    await settle();
    assert.equal(refreshed(), 5);
    assert.equal(one.wall.back(), true);
});

test('past midnight, and past the hour the schedule\'s day begins, the index is made again', () => {
    const one = opened({page: 'schedule'}), minute = one.context.timers.find(timer => timer.every);
    assert.equal(minute.ms, 60000);
    minute.task();
    assert.deepEqual(one.take(), [], 'the same day');
    one.world.now += 4 * 3600e3;                        // 00:40 on Thursday
    minute.task();
    assert.deepEqual(of(one.take(), 'schedule')[0].days.filter(day => day.today).map(day => day.date), ['12/9'], 'the week\'s day begins at five');
    one.world.now += 5 * 3600e3;
    minute.task();
    assert.deepEqual(of(one.take(), 'schedule')[0].days.filter(day => day.today).map(day => day.date), ['12/10']);
    one.wall.pause();
    assert.ok(minute.stopped);
    one.take();
    one.world.now += 24 * 3600e3;
    one.wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    assert.deepEqual(of(one.take(), 'schedule')[0].days.filter(day => day.today).map(day => day.date), ['12/11'], 'and when it is shown again');
    // The night before a new quarter still belongs to the old one, as the list does.
    for (const [at, quarter] of [['2027-01-01T02:00:00+08:00', '2026 秋'], ['2027-01-01T06:00:00+08:00', '2027 冬']]) {
        one.world.now = Date.parse(at);
        minute.task();
        assert.equal(of(one.take(), 'schedule').at(-1).quarter, quarter, at);
    }
});

test('a native page that comes late is told everything; behind another page nothing is said or done', () => {
    const one = opened();
    one.call('sort', {value: 'name'});
    const late = one.keep(one.call('ready', {}).sent);
    assert.deepEqual([topics(late), of(late, 'view')[0].reason, of(late, 'view')[0].controls.sort], [['open', 'status', 'works', 'view', 'strip'], 'open', 'name']);
    one.call('drawn', {});
    const second = one.keep(one.call('ready', {}).sent);
    assert.deepEqual([of(second, 'open')[0].back, of(second, 'view')[0].reason], [true, 'back'], 'the entrance was seen');
    one.wall.pause();
    one.take();
    for (const name of ['sort', 'open', 'text', 'retry']) assert.throws(() => one.wall.handle(name, {}), gone);
    assert.deepEqual([one.call('scrolled', {top: 5}).sent, one.call('ready', {}).sent], [[], []]);
    one.wall.resume({parentId: '11', type: 'tvshows'}, {refresh: false});
    assert.deepEqual(topics(one.take()), ['resume', 'open', 'status', 'works', 'view', 'strip']);
    assert.throws(() => one.wall.handle('nothing', {}), {code: 'unavailable'});
});

test('a server whose addresses are made in another way sends whole addresses', () => {
    const one = page();
    one.wall.hooks.template = () => '';
    const first = one.keep(one.open()), works = of(first, 'works')[0];
    assert.deepEqual(of(first, 'open')[0].images, {template: '', checked: false});
    assert.deepEqual([works.addresses.length, works.addresses[0]], [60, 'sample:poster/1001/tag1001/300']);
    assert.equal(of(first, 'strip')[0].image, 'sample:poster/1006/tag1006/200');
    const over = Object.values(one.view('facet', {key: 'year', value: '2024'}).over);
    assert.ok(over.every(says => !says.poster || says.poster.startsWith('sample:poster/')));
});

// ---- the page of one of Emby's views ------------------------------------------------

test('native/animeWall.js hands a visit to the native pages while they are on, and follows them', async () => {
    const heard = {}, body = new Set(), listed = classes => ({add: (...names) => names.forEach(name => classes.add(name)), remove: (...names) => names.forEach(name => classes.delete(name))});
    const one = page(shows), {context, world} = one, sent = [], methods = {};
    let on = false, ready;
    Object.assign(context, {performance, document: {addEventListener: (name, task) => { heard[name] = task; }, body: {classList: listed(body)}, documentElement: {}}, matchMedia: () => ({matches: false})});
    context.TigerestNativePages = {enabled: () => on, ready: new Promise(resolve => { ready = resolve; }), methods, send: (topic, data) => { sent.push({topic, data: plain(data)}); return on; }, imageTemplate: () => shows.template, refreshView() {}, on: (name, task) => { heard[name] = task; }};
    // As the client loads them: the page, the bridge, the model.
    for (const name of ['animeWall.js', 'wallModel.js']) vm.runInContext(source('native/' + name), context, {filename: name});
    one.M = context.TigerestWallModel;
    const Wall = context.TigerestAnimeWall, services = world.wall.model.services();
    services.router.getRouteUrl = () => '/original';
    Wall.attach({router: services.router, manager: services.manager, playback: services.playback});
    assert.deepEqual(Object.keys(methods).sort(), plain(one.M.METHODS).map(name => 'wall.' + name).sort());
    world.shelf.stage('full');
    const classes = new Set(['tigerest-page-pending']), view = {classList: listed(classes), replaceChildren() {}}, visit = Wall.create(view);
    assert.deepEqual([[...classes], visit.state], [['tigerest-wall-view'], null]);
    await assert.rejects(methods['wall.sort']({value: 'name'}), gone);
    visit.resume({parentId: '11', type: 'tvshows'}, {back: false});
    assert.equal(sent.length, 0, 'not known yet who draws');
    on = true; ready(true);
    await settle();
    assert.deepEqual(topics(sent), ['open', 'works', 'view', 'strip', 'status'], 'and the name, once Emby has said it');
    assert.deepEqual([visit.state.page, visit.active, Wall.pageIn(view) === visit, [...body]], ['wall', true, true, ['tigerest-wall-active']]);
    await methods['wall.schedule']({lib: '11', on: true});
    assert.equal(visit.state.page, 'schedule');
    await assert.rejects(methods['wall.schedule']({lib: '22', on: false}), gone);
    assert.equal(Wall.back(), true);
    assert.equal(visit.state.page, 'wall');
    heard.keydown({target: context.document.body});     // the keys are the native page's own
    heard['tigerest-native-pages']();                   // nothing to change
    await methods['wall.facet']({key: 'tag', value: '治愈'});
    visit.pause();
    assert.deepEqual([[...body], sent.at(-1).topic, Wall.back()], [[], 'wall.pause', false]);
    await methods['wall.scrolled']({top: 90});
    visit.destroy();
    assert.deepEqual([sent.at(-1).topic, [...classes]], ['wall.leave', []]);
});

test('on Jellyfin its own addresses are the wall\'s, and nothing of its router is changed', () => {
    const one = page(shows), {context} = one, said = [];
    Object.assign(context, {performance, document: {addEventListener() {}, body: {classList: {add() {}, remove() {}}}, documentElement: {}}, matchMedia: () => ({matches: false})});
    context.TigerestNativePages = {enabled: () => true, ready: Promise.resolve(true), methods: {}, send: () => true, imageTemplate: () => shows.template, refreshView() {}, on() {}, items: {add() {}, get() {}}};
    for (const name of ['animeWall.js', 'wallModel.js']) vm.runInContext(source('native/' + name), context, {filename: name});
    const Wall = context.TigerestAnimeWall, services = one.world.wall.model.services(), library = {Id: '11', Type: 'CollectionFolder', CollectionType: 'tvshows', Name: '番剧'};
    const getRouteUrl = () => '/jellyfin', showItem = () => {}, router = {...services.router, getRouteUrl, showItem, show: address => said.push(['show', address])};
    const routes = {library: item => '/tv?topParentId=' + item.Id, schedule: item => said.push(['schedule', item.Id]), own: item => '/own/' + item.Id};
    assert.equal(Wall.inFront(), null);
    Wall.attach({router, manager: services.manager, playback: services.playback, routes});
    assert.deepEqual([router.getRouteUrl === getRouteUrl, router.showItem === showItem], [true, true]);
    assert.equal(Wall.routeFor(library), '/tv?topParentId=11');
    Wall.showSchedule(library);
    assert.deepEqual(said, [['schedule', '11']], 'an address of Emby\'s leads nowhere there');
    // The wall is in no page of the server's: who comes back from a work asks for the one in front.
    const visit = Wall.create({classList: {add() {}, remove() {}}, replaceChildren() {}});
    assert.equal(Wall.inFront(), null);
    visit.resume({parentId: '11', type: 'tvshows'}, {back: true});
    assert.equal(Wall.inFront(), visit);
    visit.pause();
    assert.equal(Wall.inFront(), null);
    Wall.attach({router: {...router}, manager: services.manager, playback: services.playback});
    visit.resume({parentId: '11', type: 'tvshows'}, {});
    assert.equal(Wall.inFront(), null, 'on Emby it lives in the page and is found there');
    visit.destroy();
});

test('without native pages every view gets the web page, as before', () => {
    const wall = source('native/animeWall.js');
    assert.match(wall, /create\(view\) \{ const page = window\.TigerestNativePages \? new Visit\(view\) : new Page\(view\);/);
});

// ---- the files -------------------------------------------------------------------------

test('every client loads the wall\'s model', () => {
    for (const [client, file, list] of [['computer', 'src/system/SystemComponent.cpp', text => text.match(/extension\/\w+\.js/g).join()], ['Android', 'android/app/src/main/java/top/tigerest/theater/WebHost.kt', text => text.match(/nativeFiles = listOf\((.*)\)/)[1]], ['iPhone and iPad', 'apple/tools/sync_resources.py', text => text.match(/^SCRIPTS = '(.*)'/m)[1]]]) {
        assert.match(list(source(file)), /\bwallModel\b/, client);
    }
});

test('the model is written in what Qt\'s script engine knows', () => {
    const code = source('native/wallModel.js').split('\n').filter(line => !line.startsWith('//')).join('\n');
    for (const [what, pattern] of [['object spread', /[{,]\s*\.\.\.\w+[\w.]*\s*[,}](?![\])])/], ['async', /\basync\b|\bawait\b/], ['catch without a name', /catch\s*\{/], ['||= and its like', /(\|\||\?\?|&&)=/], ['a call assigned in a return', /(return|=>) \(?[\w.]+\.\w+ = [\w.?()]+\(/],
        ['newer methods', /\.(at|flat|flatMap|replaceAll|matchAll|trimEnd)\(|Object\.fromEntries|structuredClone/]]) assert.doesNotMatch(code, pattern, what);
});

test('the preview\'s samples are what the scripts make now, and answer', () => {
    for (const [name, text] of Object.entries(samples.everything())) assert.ok(source('tests/fixtures/native-pages/wall/' + name).replace(/\r\n/g, '\n') === text, name + ': run node tests/fixtures/native-pages/wall/make.cjs');
    const engine = {};
    vm.createContext(engine);
    vm.runInContext(source('tests/fixtures/native-pages/wall/answers.js'), engine);
    const ask = (method, args) => plain(engine.answer(method, args)), start = JSON.parse(source('tests/fixtures/native-pages/wall/start.json'));
    assert.deepEqual(plain(engine.startMessages), start);
    assert.deepEqual([start[0].topic, start[0].data.name], ['view', 'wall']);
    assert.equal(ask('wall.text', {value: 'dengta', seq: 1}).messages[0].data.order.length > 0, true);
    assert.deepEqual(ask('wall.schedule', {on: true}).messages.map(message => message.topic), ['wall.schedule', 'wall.strip', 'view']);
    assert.equal(ask('wall.nothing').error.code, 'unavailable');
    assert.ok(ask('wall.menu', {id: '1001'}).commands.length);
    assert.equal(ask('preview.open', {page: 'schedule'}).messages[0].data.name, 'schedule');
});
