#!/usr/bin/env node
'use strict';

// Writes the samples the preview of the native pages shows the poster wall from:
//
//   start.json   [{topic, data}, ...], what the library sends when it is opened
//   answers.js   the real rules (native/animeIndex.js, librarySearch.js, wallModel.js) around the same library, in
//                a form Qt's script engine reads: plain ES2016, no page, no timers. After evaluating it:
//                  answer(method, args) -> the answer, with messages: [{topic, data}, ...], what the page
//                would have sent; a failure is {error: {code, message}} (the form of the other pages' samples).
//                It goes on from start.json (which is also in startMessages). For the preview alone:
//                  preview.open {page: 'wall'|'schedule', back, stage}   from the start
//                  preview.stage {name: full|part|broken|plain|empty|loading|failed}
//                  preview.pause {} · preview.resume {} · preview.reveal {id} · preview.later {hours}
//                Pictures have addresses like sample:poster/<id>/<tag>/<width> and sample:poster/subject-<id>.
//   films/       the same for a library of films
//
//   node tests/fixtures/native-pages/wall/make.cjs            the made-up library, into this folder
//   node tests/fixtures/native-pages/wall/make.cjs --check    are the files up to date (tests/test_wall_model.js asks)
//   node tests/fixtures/native-pages/wall/make.cjs --library=library.json --works=anime-works.json --schedule=anime-schedule.json --covers=folder --out=folder
//                                                             a real library's; never into the repository
//
// Run it again after a change in one of the three scripts, in world.js or in the made-up library of
// apple/tools/anime_index_cases.cjs.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '../../../..');
const cases = require(path.join(root, 'apple/tools/anime_index_cases.cjs'));
const read = file => fs.readFileSync(path.join(root, file), 'utf8').replace(/\r\n/g, '\n');
const TEMPLATE = 'sample:poster/{id}/{tag}/{width}';

// ---- the scripts, for Qt's engine -------------------------------------------------

function swap(text, from, to) {
    const parts = text.split(from);
    if (parts.length < 2) throw new Error('make.cjs no longer fits the scripts: ' + from);
    return parts.join(to);
}
// {...a, b: 1} becomes Object.assign({}, a, {b: 1}).
function spreads(text) {
    // The brace a spread stands in; -1 for a list or a call.
    const brace = spread => { let depth = 0; for (let at = spread - 1; at >= 0; at--) { if ('}])'.includes(text[at])) depth++; else if ('{[('.includes(text[at]) && !depth--) return text[at] === '{' ? at : -1; } return -1; };
    for (let from = 0;;) {
        const spread = text.slice(from).search(/(?<=[{,]\s*)\.\.\./) + from;
        if (spread < from) return text;
        const at = brace(spread);
        if (at < 0) { from = spread + 3; continue; }
        from = at;
        let depth = 0, end = at, quote = '';
        const parts = [];
        let part = at + 1;
        for (; end < text.length; end++) {
            const char = text[end];
            if (quote) { if (char === '\\') end++; else if (char === quote) quote = ''; continue; }
            if (char === '\'' || char === '"' || char === '`') { quote = char; continue; }
            if ('{[('.includes(char)) depth++;
            else if ('}])'.includes(char)) { if (!--depth) break; }
            else if (char === ',' && depth === 1) { parts.push(text.slice(part, end)); part = end + 1; }
        }
        parts.push(text.slice(part, end));
        const groups = [];
        for (const one of parts.map(one => one.trim()).filter(Boolean)) {
            if (one.startsWith('...')) groups.push('(' + one.slice(3) + ')');
            else if (groups.length && groups[groups.length - 1].startsWith('{')) groups[groups.length - 1] = groups[groups.length - 1].slice(0, -1) + ', ' + one + '}';
            else groups.push('{' + one + '}');
        }
        text = text.slice(0, at) + 'Object.assign({}, ' + groups.join(', ') + ')' + text.slice(end + 1);
    }
}
function plainer(text) {
    text = spreads(text).replace(/catch \{/g, 'catch (error) {');
    // a ||= b, where a has no effect of its own when read twice.
    text = text.replace(/([\w.$]+(?:\[[^\[\]]*\])*)(\)?) (\|\||\?\?)= /g, (all, name, close, sign) => close ? all : `${name} = ${name} ${sign} `);
    return text;
}
function scripts() {
    let index = read('native/animeIndex.js'), search = read('native/librarySearch.js');
    // The parts that read, keep and ask are not needed, and are not in this engine's language.
    const reading = index.indexOf('    // ---- reading and keeping'), exported = index.lastIndexOf('    window.TigerestAnimeIndex = {');
    index = plainer(index.slice(0, reading) + swap(index.slice(exported).split('};')[0], /\bAnimeStore,\s*/, '') + '};\n})();\n');
    index = swap(index, 'typeof Intl !== \'undefined\' ? new Intl.Collator(\'zh-CN\')', 'true ? {compare: (a, b) => a.localeCompare(b)}');
    const keeping = search.indexOf('    // The list is kept in IndexedDB'), tail = search.lastIndexOf('    window.TigerestLibrarySearch = {');
    search = search.slice(0, keeping) + '    window.TigerestLibrarySearch = {fold, TitleIndex, searchTables};\n})();\n';
    if (keeping < 0 || tail < 0) throw new Error('make.cjs no longer fits librarySearch.js');
    search = swap(search, '(readings[slot] ||= [])', '(readings[slot] = readings[slot] || [])');
    // This engine knows no \p: what is neither a letter nor a number, near enough.
    search = plainer(swap(search, '/[^\\p{L}\\p{N}\\p{M}]+/gu', '/[\\u0000-\\u002f\\u003a-\\u0040\\u005b-\\u0060\\u007b-\\u00a9\\u00ab-\\u00b4\\u00b6-\\u00b9\\u00bb-\\u00bf\\u00d7\\u00f7\\u2000-\\u2bff\\u2e00-\\u3004\\u3008-\\u3020\\u3030\\u303d-\\u303f\\u30a0\\u30fb\\ufe10-\\ufe1f\\ufe30-\\ufe6f\\uff00-\\uff0f\\uff1a-\\uff20\\uff3b-\\uff40\\uff5b-\\uff65]+/g'));
    const polyfills = `var window = (function () { return this; })();
if (typeof console === 'undefined') window.console = {log() {}, info() {}, warn() {}, error() {}};
if (!Object.fromEntries) Object.fromEntries = pairs => { const out = {}; for (const [key, value] of pairs) out[key] = value; return out; };
for (const [name, make] of [['flatMap', function (fn) { return [].concat(...this.map(fn)); }], ['flat', function () { return [].concat(...this); }], ['at', function (at) { return this[at < 0 ? this.length + at : at]; }]])
    if (!Array.prototype[name]) Object.defineProperty(Array.prototype, name, {value: make, configurable: true, writable: true});
// Its sort does not keep the order of equals.
(function (sort) {
    const usual = (a, b) => { const x = String(a), y = String(b); return x < y ? -1 : x > y ? 1 : 0; };
    Array.prototype.sort = function (by) {
        const rows = this.map((value, at) => [value, at]), order = by || usual;
        sort.call(rows, (a, b) => order(a[0], b[0]) || a[1] - b[1]).forEach((row, at) => { this[at] = row[0]; });
        return this;
    };
})(Array.prototype.sort);
(function (numbers) {
    if (!numbers.sort) Object.defineProperty(numbers, 'sort', {configurable: true, writable: true, value: function (by) { this.set(Array.from(this).sort(by || ((a, b) => a - b))); return this; }});
})(Object.getPrototypeOf(Float64Array.prototype));
`;
    // In strict code this engine takes `entry => (entry.x = f())` for a tail call and forgets the assignment.
    return [polyfills, read('native/librarySearchData.js'), search, index, read('native/wallModel.js')].map(text => text.replace(/^\s*'use strict';\n/m, '')).concat(fs.readFileSync(path.join(__dirname, 'world.js'), 'utf8').replace(/\r\n/g, '\n'));
}

// ---- the made-up library ------------------------------------------------------------

const DAY = 86400e3, addDays = (day, count) => new Date(Date.parse(day + 'T00:00:00Z') + count * DAY).toISOString().slice(0, 10);
// name, original, first day, episodes, step in days, watched, score, votes, rank, tags, source, studio, director, summary
const MORE = [
    ['灯塔守夜人的漫长假期', '灯台守の長い休暇', '2026-10-04', 12, 7, 9, 8.4, 6100, 74, ['治愈', '日常', '海边'], '漫画', '灯火映画', '早川渡', '退休的灯塔看守答应替朋友照看一座已经停用的灯塔。三个月里，来来往往的船、鸟和旅客把他没说完的话一句句带走。'],
    ['转生成为边境小镇的面包师以后，每天都有龙来排队', '辺境の町のパン屋に転生したら毎日竜が並んでいる件', '2026-07-05', 13, 7, 13, 6.9, 3400, 2210, ['奇幻', '搞笑', '美食', '转生'], '轻小说', '麦穗动画', '三浦阳', '普通的上班族醒来时手里攥着一块发好的面团。小镇的炉子很旧，客人很大，胃口更大。'],
    ['第七航站楼', '第七ターミナル', '2025-04-12', 24, 7, 5, 8.0, 8900, 188, ['科幻', '悬疑', '群像'], '原创', '灯火映画', '九条朔', '所有飞往月面的航班都在同一天取消，滞留在第七航站楼的四十二个人开始互相打听对方的行李。'],
    ['弦上的夏天', '弦の上の夏', '2024-07-06', 12, 7, 12, 7.8, 5200, 402, ['音乐', '校园', '青春'], '漫画', '夏日工作室', '小林奏', '弓道部解散以后，四个人把弓弦换成了琴弦。'],
    ['深海图书馆', '深海図書館', '2023-01-08', 12, 7, 0, 7.6, 2700, 611, ['奇幻', '悬疑', '治愈'], '小说', '蓝洞制作', '九条朔', '一座沉在海底的图书馆，每本书只借给一个人，而且必须在上浮之前读完。'],
    ['铁轨尽头的猫站长', '線路の果ての猫駅長', '2022-04-03', 12, 7, 12, 7.3, 1900, 980, ['日常', '治愈', '动物'], '漫画', '麦穗动画', '早川渡', '没有乘客的终点站里，站长每天准时敲钟。'],
    ['机动都市 0083', '機動都市 0083', '1999-04-05', 43, 7, 43, 8.7, 12800, 21, ['机战', '科幻', '战争'], '原创', '重力社', '大岛重信', '城市本身就是机体，而驾驶员只有一名清洁工。'],
    ['云间邮差', '雲間の郵便屋', '2021-10-02', 11, 7, 11, 7.9, 4100, 355, ['奇幻', '冒险', '治愈'], '原创', '蓝洞制作', '小林奏', '信件从不丢失，只是有时会被风借去读一读。'],
    ['夜市三番街', '夜市三番街', '2026-04-08', 12, 7, 4, 7.1, 1500, 1540, ['美食', '日常', '群像'], '漫画', '夏日工作室', '三浦阳', '三番街的灯十点才亮，摊主们各有一段不肯讲的旧事。'],
    ['剑与旧地图', '剣と古地図', '2020-01-09', 24, 7, 24, 7.0, 3300, 1622, ['奇幻', '冒险', '战斗'], '游戏', '重力社', '大岛重信', '地图上被划掉的地名，每晚都会往前挪一点。'],
    ['剑与旧地图 失落篇', '剣と古地図 失われた篇', '2021-07-08', 12, 7, 2, 6.7, 2100, 2760, ['奇幻', '冒险', '战斗'], '游戏', '重力社', '大岛重信', '重新画一张地图，比找到宝藏更难。'],
    ['玻璃温室的侦探', '硝子温室の探偵', '2026-01-07', 12, 7, 12, 8.2, 7600, 120, ['悬疑', '推理', '校园'], '小说', '灯火映画', '九条朔', '她只在温室里破案，因为只有那里的植物不会说谎。'],
    ['五月雨乐队', '五月雨バンド', '2025-10-04', 12, 7, 12, 7.7, 5600, 470, ['音乐', '青春', '校园'], '原创', '夏日工作室', '小林奏', '雨季只有三周，她们决定在放晴之前写完一张专辑。'],
    ['折纸战线', '折り紙戦線', '2018-10-06', 25, 7, 8, 7.4, 6400, 820, ['战斗', '战争', '群像'], '漫画', '重力社', '大岛重信', '一张纸只能折七次，战争却可以折无数次。'],
    ['星期四的便利店', '木曜日のコンビニ', '2019-04-04', 12, 7, 0, 7.2, 1700, 1310, ['日常', '搞笑', '群像'], '漫画', '麦穗动画', '三浦阳', '只在星期四营业的便利店，货架上摆着别处买不到的一天。'],
    ['银杏坂的天文部', '銀杏坂天文部', '2017-01-07', 12, 7, 12, 7.5, 2900, 690, ['校园', '青春', '恋爱'], '漫画', '夏日工作室', '早川渡', '望远镜坏了，他们改用眼睛看。'],
    ['九号列车没有终点', '九号列車に終点はない', '2016-07-03', 13, 7, 13, 8.1, 8200, 160, ['悬疑', '奇幻', '群像'], '原创', '灯火映画', '九条朔', '每一站都有人下车，乘客却越来越多。'],
    ['小镇气象台', '町の気象台', '2015-04-05', 24, 7, 24, 7.6, 2400, 640, ['日常', '治愈'], '漫画', '蓝洞制作', '早川渡', '天气预报从来不准，但大家还是每天来听。'],
    ['黑白键旅馆', '黒鍵と白鍵の宿', '2013-10-05', 12, 7, 6, 7.0, 1300, 1890, ['音乐', '悬疑'], '小说', '蓝洞制作', '小林奏', '旅馆一共八十八间房，每晚都有一间走音。'],
    ['勇者退休后的税务问题', '勇者引退後の税務問題', '2026-10-09', 12, 7, 6, 6.8, 2600, 2450, ['搞笑', '奇幻', '职场'], '轻小说', '麦穗动画', '三浦阳', '打倒魔王的奖金要不要报税？财务官给了他一张三米长的表格。'],
    ['潮汐线', '潮汐線', '2026-10-11', 12, 7, 0, 7.4, 980, 1120, ['海边', '青春', '恋爱'], '原创', '夏日工作室', '小林奏', '潮水退去的六个小时，是两座岛之间唯一的路。'],
    ['月面农场物语', '月面農場物語', '2026-04-05', 24, 7, 24, 7.9, 4700, 333, ['科幻', '日常', '治愈'], '漫画', '蓝洞制作', '早川渡', '第一颗番茄成熟那天，整个基地都放了假。'],
    ['纸飞机信号塔', '紙飛行機の信号塔', '2012-01-10', 12, 7, 0, 6.5, 640, 3380, ['青春', '校园'], '原创', '重力社', '大岛重信', '塔顶的灯每闪一次，就有一架纸飞机起飞。'],
    ['雾城怪谈录', '霧の街怪談録', '2009-10-02', 26, 7, 11, 7.7, 5100, 455, ['悬疑', '奇幻'], '小说', '灯火映画', '九条朔', '雾散之前讲完的怪谈，都会变成真的。'],
    ['旧校舍漫才大会', '旧校舎漫才大会', '2011-07-07', 12, 7, 12, 7.3, 1800, 1010, ['搞笑', '校园'], '漫画', '麦穗动画', '三浦阳', '拆除前的最后一个暑假，观众只有一群鸽子。'],
    ['ORBIT：Re/Start', 'ORBIT:Re/Start', '2025-01-11', 12, 7, 0, 6.2, 760, 3900, ['科幻', '机战'], '游戏', '重力社', '大岛重信', '回到轨道的那一刻，所有的钟都慢了一秒。'],
];
function shows() {
    const A = cases.load(), data = cases.fixture(), view = data.libraries[0].view, rows = JSON.parse(JSON.stringify(cases.rowsOf(A, data.libraries[0].items)));
    const today = data.today, items = {series: [], seasons: [], episodes: [], movies: [], strayTmdb: {}};
    MORE.forEach(([name, original, first, count, step, watched, score, votes, rank, tags, source, studio, director, summary], at) => {
        const id = String(4000 + at), season = String(5000 + at), tmdb = String(9300 + at), subject = String(1500 + at), end = addDays(first, (count - 1) * step), added = first < '2025-01-01' ? '2025-0' + (at % 9 + 1) + '-15' : '';
        let last = '';
        for (let number = 1; number <= count; number++) {
            const day = addDays(first, (number - 1) * step);
            if (day > today) break;
            const seen = number <= watched, played = seen ? addDays(today, -Math.min(400, (watched - number) * 2 + at * 5)) + 'T13:05:09.0000000Z' : undefined;
            last = played || last;
            items.episodes.push({Id: id + '-' + number, SeriesId: id, SeriesName: name, SeasonId: season, ParentIndexNumber: 1, IndexNumber: number, PremiereDate: day + 'T00:00:00.0000000Z', DateCreated: (added || day) + 'T15:20:00.0000000Z', UserData: {Played: seen, LastPlayedDate: played}});
        }
        items.seasons.push({Id: season, SeriesId: id, SeriesName: name, IndexNumber: 1, PremiereDate: first + 'T00:00:00.0000000Z', ImageTags: {Primary: 'tag' + season}});
        items.series.push({Id: id, Name: name, OriginalTitle: original, SortName: name, ProductionYear: Number(first.slice(0, 4)), PremiereDate: first + 'T00:00:00.0000000Z', CommunityRating: score - .3, ProviderIds: {Tmdb: tmdb},
            DateCreated: (added || first) + 'T10:00:00.0000000Z', ImageTags: {Primary: 'tag' + id}, BackdropImageTags: [], UserData: {Played: watched >= count, IsFavorite: at % 9 === 0, LastPlayedDate: last || undefined}});
        data.works.subjects[subject] = {name: original, nameCn: name, platform: 'TV', date: first, eps: count, score, rank, votes, collects: votes * 3, tags, source, studios: [studio], directors: [director], aliases: [], summary,
            broadcast: {start: first + 'T14:00:00Z', period: 'P7D'}, ...(end < today ? {end: end + 'T14:30:00Z'} : {})};
        data.works.tv[tmdb] = {seasons: {1: [{subject, episodes: [1, count], airs: [first, end], match: 'high'}]}};
        if (first > '2026-09-20') data.schedule.items.push({subject, name: original, nameCn: name, broadcast: {start: first + 'T14:30:00Z', period: 'P7D'}, episodes: Array.from({length: count}, (unused, number) => ({sort: number + 1, airdate: addDays(first, number * 7)}))});
    });
    const more = cases.rowsOf(A, items);
    for (const name of ['series', 'seasons', 'episodes']) rows[name].push(...more[name]);
    return pack(A.assemble(view, rows), data);
}
function films() {
    const A = cases.load(), data = cases.fixture(), one = data.libraries[1];
    return pack(A.assemble(one.view, cases.rowsOf(A, one.items)), data);
}
function pack(library, data) {
    for (const item of data.schedule.items) if (item.image || !library.series?.length || !data.works.subjects[item.subject]) item.image = 'sample:poster/subject-' + item.subject;
    return JSON.parse(JSON.stringify({now: data.now, offset: 480, library, works: data.works, schedule: data.schedule, template: TEMPLATE}));
}
// A real library: what the demo of 2026-12-09 read of it.
function real(args) {
    const load = file => JSON.parse(fs.readFileSync(file, 'utf8')), all = load(args.library).libraries, library = all.filter(one => one.type === 'tvshows').sort((a, b) => b.series.length - a.series.length)[0];
    const works = load(args.works), schedule = load(args.schedule);
    for (const item of schedule.items) {
        const cover = args.covers && path.join(args.covers, item.subject + '.jpg');
        item.image = cover && fs.existsSync(cover) ? 'file:///' + cover.replace(/\\/g, '/') : '';
    }
    return {now: Date.parse(schedule.checkedAt || '2026-12-09T12:40:00Z'), offset: 480, library, works, schedule, template: TEMPLATE};
}

// ---- the files --------------------------------------------------------------------------

function files(data) {
    const text = '// Generated by tests/fixtures/native-pages/wall/make.cjs; do not edit by hand.\n' + scripts().join('\n') + '\nvar sampleWall = makeWall(' + JSON.stringify(data) + ');\nvar startMessages = sampleWall.start();\nfunction answer(method, args) { return sampleWall.answer(method, args || {}); }\n';
    const context = {};
    vm.createContext(context);
    vm.runInContext(text, context, {filename: 'answers.js'});
    const start = JSON.parse(JSON.stringify(context.startMessages));
    return {'start.json': '[\n' + start.map(one => JSON.stringify(one)).join(',\n') + '\n]\n', 'answers.js': text};
}
function everything() {
    const out = files(shows());
    for (const [name, text] of Object.entries(files(films()))) out['films/' + name] = text;
    return out;
}
module.exports = {everything, files, shows, films, real, scripts};

if (require.main === module) {
    const args = Object.fromEntries(process.argv.slice(2).map(arg => arg.replace(/^--/, '').split('='))), folder = args.out || __dirname;
    if (args.library && path.resolve(folder).toLowerCase().startsWith(path.resolve(root).toLowerCase())) throw new Error('a real library stays out of the repository: give --out');
    const made = args.library ? files(real(args)) : everything();
    for (const [name, text] of Object.entries(made)) {
        const file = path.join(folder, name);
        if ('check' in args) { if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') !== text) { console.error(name + ' is out of date: node tests/fixtures/native-pages/wall/make.cjs'); process.exitCode = 1; } continue; }
        fs.mkdirSync(path.dirname(file), {recursive: true});
        fs.writeFileSync(file, text);
        console.log(file + ': ' + Math.round(Buffer.byteLength(text) / 1024) + ' KB');
    }
}
