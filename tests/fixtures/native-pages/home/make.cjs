// Writes the samples of the native home, with the real model (native/homeModel.js):
//   node tests/fixtures/native-pages/home/make.cjs
//     the made-up ones, into this folder: the ordinary home here, and one folder
//     for each other state
//   node tests/fixtures/native-pages/home/make.cjs <snapshot> <out>
//     one from a snapshot of a real library (library.json, anime-works.json, covers/).
//     It is private: <out> must not lie in the repository.
//
// A sample is a folder with
//   start.json    [{topic, data}, ...]: what a page that has just been made is told
//   answers.js    function answer(method, args) for a plain script engine (no modules,
//                 document or timers). It returns the answer of the call. The answer may
//                 have messages: [{topic, data, after?, key?}] that come of the call:
//                 after = milliseconds to wait, and a message with a key takes the place
//                 of one with the same key that still waits. A failure is
//                 {error: {code, message}}.
// Pictures are sample:<Primary|Backdrop>/<id>, to be painted by whoever shows them.
const fs = require('node:fs'), path = require('node:path'), {open, schedule} = require('./harness.cjs');

// ---- the made-up library ------------------------------------------------------------
const NAMES = ['长夜微光', '海边的第七封信', '夏日来信', '铁道尽头的猫', '雨停之前', '机械花园', '月下邮局', '北纬三十度的雪', '放学后的观测站', '浮空岛食堂', '第十二颗星', '向日葵与旧唱机', '山间书店', '蓝色航线', '无声合唱团', '风的收件人'];
const OVERVIEWS = ['灯塔熄灭的第三年，守塔人的女儿收到了一封没有寄件人的信。她沿着信里画的海岸线往北走，路上遇到的人都说见过同一束光。', '小镇的末班列车每晚多停一站。站台上只有一只猫，和一个等了很多年的人。', '一座会自己长大的花园，和三个想把它修好的学生。', ''];
const LONG = '关于我在末班列车上睡过站、醒来以后变成偏远小站站长并且必须在冬天来临之前学会修理蒸汽机车这件事 第二季';
const day = number => new Date(Date.UTC(2026, 11, 20) - number * 86400000).toISOString();
function work(folder, index, extra = {}) {
    const id = folder + '-' + index, film = extra.Type === 'Movie';
    return {Id: id, Name: NAMES[(index * 5 + folder.length * 3) % NAMES.length], Type: 'Series', ProductionYear: 2026 - index % 5, DateCreated: day(index * 2 + 1), Overview: OVERVIEWS[index % 4],
        CommunityRating: 7.1 + index % 3 * 0.6, ImageTags: {Primary: 'p'}, BackdropImageTags: index % 6 === 4 ? [] : ['b'], UserData: {Played: index % 5 === 3},
        latest: film ? undefined : {season: 1 + index % 2, number: 12 - index % 9, name: ['第 ' + (12 - index % 9) + ' 集', '归途', '灯塔之下'][index % 3], at: day(index), played: index % 4 === 1}, ...extra};
}
const stopped = (item, share, ago, extra = {}) => ({Id: item.Id + '-r', Type: 'Episode', SeriesId: item.Id, SeriesName: item.Name, Name: '灯塔之下', ParentIndexNumber: 1, IndexNumber: 4, RunTimeTicks: 24 * 6e8,
    UserData: {PlaybackPositionTicks: Math.round(24 * 6e8 * share), PlayedPercentage: share * 100, LastPlayedDate: day(ago)}, ...extra});
const KINDS = [['anime', '番剧', 'tvshows'], ['films', '电影', 'movies'], ['series', '电视剧', 'tvshows'], ['docs', '纪录片', 'tvshows'], ['shorts', '短片', 'movies'], ['old', '老动画', 'tvshows'], ['stage', '演唱会', 'musicvideos'], ['mixed', '家庭录像', 'homevideos']];
function library(folders, works = 12) {
    const views = KINDS.slice(0, folders).map(([Id, Name, CollectionType]) => ({Id, Name, CollectionType, Type: 'CollectionFolder'})), data = {views, works: {}, counts: {}};
    for (const view of views) data.works[view.Id] = Array.from({length: view.CollectionType === 'tvshows' ? works : Math.ceil(works * .7)}, (_, index) => work(view.Id, index, view.CollectionType === 'tvshows' ? {} : {Type: 'Movie', RunTimeTicks: 104 * 6e8}));
    for (const list of Object.values(data.works)) list.forEach((item, index) => { if (item.Type === 'Series') data.counts[item.Id] = index % 5 === 3 ? [12, 12] : [index % 4 * 3, 12 + index % 3 * 12]; });
    const {anime, films} = data.works;
    const film = films?.[1];
    data.resume = [[0, .45, 0], [2, .08, 2], [4, .93, 3], [6, .3, 5]].filter(([index]) => anime[index]).map(([index, share, ago]) => stopped(anime[index], share, ago));
    if (film) data.resume.splice(1, 0, {...film, UserData: {PlaybackPositionTicks: 62 * 6e8, PlayedPercentage: 60, LastPlayedDate: day(1)}});
    data.favorites = [anime[3], anime[1], films?.[0], anime[5]].filter(Boolean);
    return data;
}
const airing = (index, time, state, extra = {}) => ({title: work('anime', index).Name, time, timeTitle: time > '24:00' ? '次日 ' + String(Number(time.slice(0, 2)) - 24).padStart(2, '0') + time.slice(2) : '', number: 12 - index, state, card: {id: 'anime-' + index, name: work('anime', index).Name, kind: 'series'}, season: {i: 0}, poster: {id: 'anime-' + index, tag: 'p'}, subjectId: String(index), ...extra});
const TODAY = [airing(0, '22:00', ['in', '已入库']), airing(1, '23:30', ['new', '已入库 · 还有 1 集没看']), airing(2, '24:30', ['wait', '这周的还没入库']), airing(3, '25:05', ['', '今天播出'], {number: 0}), airing(4, '26:00', ['', '今天播出'], {card: null, poster: null}), airing(5, '', ['wait', '这周的还没入库'])];

const STATES = {
    '': {data: library(3), today: TODAY},
    'no-today': {data: library(3)},
    'off-today': {data: library(3), today: []},
    'five-folders': {data: library(4), today: TODAY.slice(0, 2)},
    'nine-folders': {data: library(8, 8), today: TODAY},
    'long-titles': {data: (() => {
        const data = library(2, 6);
        data.views[0].Name = '从很久以前一直收藏到今天的动画与特别篇'; data.views[1].Name = 'The Complete Collection of Feature Films';
        for (const item of data.works.anime) item.Name = LONG;
        data.works.films[0].Name = 'The Extraordinarily Long Journey of a Lighthouse Keeper and Her Many Letters';
        for (const item of data.resume) if (item.SeriesName) { item.SeriesName = LONG; item.Name = '在暴风雪中寻找失踪的最后一节车厢以及它的全部乘客'; }
        return data;
    })(), today: TODAY.slice(0, 3).map(entry => ({...entry, title: LONG}))},
    'one-card': {data: library(1, 1)},
    'empty': {data: library(2, 0)},
    'failed': {data: library(3), gate: query => { if (query.views) throw new Error('offline'); }},
    'failed-rows': {data: library(3), today: TODAY, gate: query => { if (!query.views) throw new Error('offline'); }},
    'loading': {data: library(3), today: TODAY, waits: true, gate: query => query.views ? undefined : new Promise(() => {})}
};

// ---- answers.js: the calls of a page, on the messages known ---------------------------
function logic(SAMPLE) {
    var now = {}, order = [];
    function keep(topic, data) {
        var name = topic + (topic === 'home.row' ? ' ' + data.row : topic === 'home.banner' ? ' ' + data.id : '');
        if (order.indexOf(name) < 0) order.push(name);
        now[name] = {topic: topic, data: data};
        return {topic: topic, data: data};
    }
    SAMPLE.start.forEach(function (one) { keep(one.topic, one.data); });
    function because(data, reason) { return Object.assign({}, data, {reason: reason}); }
    function turn(row, key, reason) {
        var data = SAMPLE.rows[row + ' ' + key], head = because(data, reason);
        delete head.ids; delete head.cards; head.state = 'loading'; head.text = '正在载入作品…'; head.retry = false;
        var ready = keep('home.row', because(data, reason));
        ready.after = 260; ready.key = 'row ' + row;
        return {messages: [{topic: 'home.row', data: head, key: 'row ' + row}, ready]};
    }
    function folders(items) { return {messages: [keep('home.folders', {reason: 'order', items: items})]}; }
    function place(items, id) { for (var i = 0; i < items.length; i++) if (items[i].id === id) return i; return -1; }
    return function (method, args) {
        args = args || {};
        var shown = now['home.folders'], items = shown ? shown.data.items.slice() : [];
        if (method === 'home.start') return {active: true, messages: order.map(function (name) { var one = now[name]; return {topic: one.topic, data: one.data.reason ? because(one.data, 'start') : one.data}; })};
        if (method === 'home.folder') {
            if (SAMPLE.rows['recent ' + args.id]) return turn('recent', args.id, 'folder');
            var folder = items[place(items, args.id)], last = now['home.row recent'];
            if (!folder || !last) return {error: {code: 'invalid', message: 'no such folder'}};
            return {messages: [keep('home.row', Object.assign({}, last.data, {reason: 'folder', title: folder.name + ' · 继续观看', library: {id: folder.id, name: folder.name, kind: folder.kind, type: folder.type}}))]};
        }
        if (method === 'home.summary') {
            if (!SAMPLE.rows['keep ' + args.value]) return {error: {code: 'invalid', message: 'no such row'}};
            var prefs = keep('home.prefs', Object.assign({}, now['home.prefs'].data, {summary: args.value})), row = turn('keep', args.value, 'summary');
            row.messages.unshift(prefs);
            return row;
        }
        if (method === 'home.move') {
            var from = place(items, args.id), to = place(items, args.to);
            if (from < 0 || to < 0) return {error: {code: 'invalid', message: 'no such folder'}};
            items.splice(to, 0, items.splice(from, 1)[0]);
            return folders(items);
        }
        if (method === 'home.layout') {
            if (!args.items.some(function (one) { return one.visible; })) return {error: {code: 'invalid', message: '首页至少保留一个媒体夹。'}};
            var named = args.items.map(function (one) { return Object.assign({}, items[place(items, one.id)], {visible: one.visible}); });
            return folders(named.concat(items.filter(function (one) { return place(named, one.id) < 0; })));
        }
        if (method === 'home.retry') {
            var known = now['home.status'].data, wait = Object.assign({}, known, {state: 'loading', text: '正在载入作品…', retry: false});
            return {messages: [{topic: 'home.status', data: wait}, {topic: 'home.status', data: known, after: 900}]};
        }
        if (method === 'home.refresh') {
            // As if something had been watched elsewhere: the last work comes to the front.
            var recent = now['home.row recent'];
            if (!recent || recent.data.ids.length < 2) return {};
            var ids = recent.data.ids.slice(), told; ids.unshift(ids.pop());
            told = keep('home.row', Object.assign({}, recent.data, {reason: 'data', ids: ids}));
            return {messages: [{topic: 'home.row', data: Object.assign({}, told.data, {cards: []}), after: 300}]};
        }
        // Emby's own menu: for a work, and what it keeps behind the picture of the user.
        if (method === 'menu') return {item: null, commands: (args.context === 'bar' ? [['dashboard', '管理服务器'], ['signout', '退出登录']]
            : [['resume', '继续播放'], ['playfrombeginning', '从头播放'], ['markplayed', '标记为已看', true], ['favorite', '收藏'], ['refresh', '刷新元数据'], ['delete', '删除']]).map(function (one) { return {id: one[0], name: one[1], icon: '', divider: !!one[2]}; })};
        if (method === 'menuRun') return {command: args.command, updated: false};
        return method === 'home.play' ? {accepted: true} : {opened: true};
    };
}

// ---- making -------------------------------------------------------------------------
async function make(folder, {data, today, gate, waits, covers}) {
    const home = open({data: {picture: (id, {type}) => covers?.(id, type) || 'sample:' + type + '/' + id, ...data}, today: today ? schedule(today) : null});
    home.api.gate = gate;
    const started = home.model.start({});
    if (!waits) await started;
    await home.settle(60);
    if (today && !gate) { home.model.loadToday(home.model.generation); await home.settle(20); }
    const all = async () => { home.take(); await home.call('home.start', {}); return home.take(); };
    const start = await all(), rows = {}, one = async row => (await all()).find(({topic, data: said}) => topic === 'home.row' && said.row === row)?.data;
    if (!gate) {
        for (const library of home.model.libraries) { await home.call('home.folder', {id: library.Id}); await home.settle(data.settle || 40); rows['recent ' + library.Id] = await one('recent'); }
        for (const value of ['favorites', 'continue']) { await home.call('home.summary', {value}); await home.settle(data.settle || 40); rows['keep ' + value] = await one('keep'); }
    }
    home.model.stop();
    fs.mkdirSync(folder, {recursive: true});
    const list = messages => '[\n' + messages.map(message => JSON.stringify(message)).join(',\n') + '\n]\n';
    fs.writeFileSync(path.join(folder, 'start.json'), list(start));
    fs.writeFileSync(path.join(folder, 'answers.js'), '// Written by tests/fixtures/native-pages/home/make.cjs; what it may return is said there.\nvar answer = (' + logic.toString().replace(/^    /gm, '  ').replace(/\r/g, '')
        + ')({"start": ' + list(start).trimEnd() + ',\n"rows": {\n' + Object.entries(rows).map(([name, row]) => JSON.stringify(name) + ': ' + JSON.stringify(row)).join(',\n') + '\n}});\n');
    return {start, rows};
}

// ---- from a snapshot of a real library --------------------------------------------------
// Where a film was stopped is not in the snapshot: the places here are made up.
function snapshot(folder, works = 24) {
    const read = name => JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8')), {libraries} = read('library.json'), known = read('anime-works.json'), week = read('anime-schedule.json').items;
    const data = {views: [], works: {}, counts: {}, resume: [], favorites: [], settle: 150}, covers = new Map(), byTmdb = new Map(), all = new Map();
    const cover = subject => { const file = path.resolve(folder, 'covers', subject + '.jpg'); return subject && fs.existsSync(file) ? 'file:///' + file.replaceAll('\\', '/') : ''; };
    const item = (one, film) => {
        const episodes = (one.seasons || []).flatMap(season => season.eps.map(([number, , at, played, name]) => ({season: season.i, number, at, played: !!played, name})));
        const newest = episodes.reduce((best, next) => !best || next.at > best.at ? next : best, null), played = episodes.filter(next => next.played).length;
        if (!film) data.counts[one.id] = [played, episodes.length];
        const result = {Id: one.id, Name: one.n, Type: film ? 'Movie' : 'Series', ProductionYear: one.y, DateCreated: one.dc, Overview: one.ov, CommunityRating: one.r || undefined, ImageTags: one.img ? {Primary: one.img} : {},
            BackdropImageTags: one.bd ? [one.bd] : [], RunTimeTicks: film ? (one.min || 90) * 6e8 : undefined, UserData: {Played: !!one.ud?.played && !one.ud.unplayed, IsFavorite: !!one.ud?.fav}, latest: newest || undefined};
        const subjects = film ? [known.movie[one.tmdb]?.subject] : Object.values(known.tv[one.tmdb]?.seasons || {}).flat().map(part => part.subject), picture = subjects.map(cover).find(Boolean);
        if (picture) covers.set(one.id, picture);
        if (one.tmdb) byTmdb.set((film ? 'movie' : 'tv') + one.tmdb, one);
        all.set(one.id, result);
        return result;
    };
    for (const view of libraries) {
        const list = (view.series || view.movies || []).map(one => item(one, !!view.movies)), at = one => one.latest?.at || one.DateCreated || '';
        data.views.push({Id: view.id, Name: view.name, CollectionType: view.type, Type: 'CollectionFolder'});
        data.works[view.id] = list.sort((a, b) => at(b).localeCompare(at(a))).slice(0, works);
        data.favorites.push(...list.filter(one => one.UserData.IsFavorite).slice(0, 8));
        for (const next of (view.nextUp || []).slice(0, view.type === 'tvshows' && data.resume.length ? 2 : 7)) {
            const series = all.get(next.sid), place = [.45, .08, .93, .3, .62][data.resume.length % 5];
            if (series) data.resume.push(stopped(series, place, data.resume.length, {Id: next.id, Name: next.n, ParentIndexNumber: next.s, IndexNumber: next.e}));
        }
    }
    const date = '2026-12-23', today = week.flatMap(show => {
        const number = show.episodes.find(one => one.airdate === date)?.sort;
        if (!number) return [];
        const one = show.tmdb && byTmdb.get(show.tmdb.type + show.tmdb.id), at = new Date(new Date(show.broadcast.start).getTime() + 8 * 3600000), hour = at.getUTCHours(), late = hour < 5, minute = String(at.getUTCMinutes()).padStart(2, '0');
        return [{title: one?.n || show.nameCn || show.name, time: (late ? hour + 24 : String(hour).padStart(2, '0')) + ':' + minute, timeTitle: late ? '次日 0' + hour + ':' + minute : '', number, state: one ? ['wait', '这周的还没入库'] : ['', '今天播出'],
            card: one ? {id: one.id, name: one.n, kind: show.tmdb.type === 'movie' ? 'movie' : 'series'} : null, season: {i: show.tmdb?.season || 0}, poster: one?.img ? {id: one.id, tag: one.img} : null, subjectId: show.subject}];
    }).sort((a, b) => a.time.localeCompare(b.time));
    return {data, today: today.length ? today : null, covers: (id, type) => type === 'Primary' ? covers.get(id) || '' : ''};
}

module.exports = {make, STATES};
if (require.main === module) (async () => {
    const [from, out] = process.argv.slice(2);
    if (!from) { for (const [name, state] of Object.entries(STATES)) await make(path.join(__dirname, name), state); process.exit(0); }
    if (!out || path.resolve(out).startsWith(path.resolve(__dirname, '../../../..') + path.sep)) throw new Error('name a folder outside the repository');
    await make(out, snapshot(from));
    process.exit(0);
})().catch(error => { console.error(error); process.exit(1); });
