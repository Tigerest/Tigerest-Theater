'use strict';

// Writes sort-directions.json beside this file: every order of the poster wall
// in both directions, as native/animeIndex.js gives them. The scripts, the
// Kotlin and the Swift port run the same file. Its form is the one of
// apple/tools/anime_index_cases.cjs (libraries as rows, works as the backend
// answers, indexes, queries), so a port reads it with what it has:
//
//   libraries  [{view, lists: {series, seasons, episodes, movies, strayTmdb}}, …]
//   works      {tv, movie, subjects, names}
//   indexes    [{library: place in libraries, works: with or without the backend's data, zone}, …]
//   queries    [{index: place in indexes, selection: {filter: [option, …]},
//                sorts: {order: {own: 'asc' | 'desc', asc: […], desc: […]}}}, …]
//
// own is the direction the order stands in when none is asked for. asc and desc
// hold the ids of the works from first to last; by 开播时间 each is
// [id, the day it goes by, its heading]. Names here begin with different letters
// in pinyin, so 片名 gives one order in any Chinese collation.
//
// What the cases hold down, both ways: works without the value come last, with
// scores of too few votes just before them, and equal ones go by sort name and
// then by id (compared as text), ascending.
//
//   node tests/fixtures/anime-index/make.cjs           writes the file
//   node tests/fixtures/anime-index/make.cjs --check   only says whether it is current
const fs = require('node:fs');
const path = require('node:path');
const {load} = require('../../../apple/tools/anime_index_cases.cjs');

const FILE = path.join(__dirname, 'sort-directions.json');
const ZONE = 'Asia/Shanghai', NOW = Date.parse('2026-12-10T12:00:00Z');
const plain = value => JSON.parse(JSON.stringify(value));

const works = {tv: {}, movie: {}, subjects: {}, names: {}};
let subjects = 700;
function subject(name, {date = '', eps = 12, score = 0, rank = 0, votes = 0, collects = 0}) {
    const id = String(++subjects);
    works.subjects[id] = {name: name + ' JP', nameCn: name, platform: 'TV', date, eps, score, rank, votes, collects, tags: [], source: '', studios: [], directors: [], aliases: [], summary: ''};
    return id;
}

// ---- films: one value to a work, so each order's cases stand side by side ----
// [id, name, sort name, first day, year, TMDB rating, minute added, minute last watched, what Bangumi has: [score, votes, rank, collects] or null]
const FILMS = [
    ['310', '安静的海', '', '2024-03-02', 2024, 7.1, '2026-01-05T10:00', '2026-02-01T20:00', [7.4, 900, 1200, 3000]],
    ['311', '白塔', '', '2019-11-15', 2019, 6.4, '2026-03-05T10:00', '', [8.1, 2000, 210, 9000]],
    ['312', '冬天的信', '', '', 2019, 6.4, '2025-12-24T08:30', '2026-05-05T19:00', [6.2, 50, 4100, 800]],       // a year and no day; just enough votes
    ['313', '风车', '', '2024-03-02', 2024, 8.8, '2026-01-05T10:00', '2026-02-01T20:00', [7.4, 900, 1200, 3000]],  // all of it the same as 安静的海
    ['314', '孤岛', '', '2021-07-09', 2021, 0, '2026-04-01T00:00', '', [9.6, 49, 0, 40]],                       // too few votes, and the highest score of all
    ['315', '蓝色车站', '', '2001-05-20', 2001, 5.5, '', '', [2.1, 3, 0, 40]],                                  // too few votes, and the lowest; no day it was added
    ['316', '木马', '', '', 0, 0, '2026-02-02T02:02', '2025-01-01T01:01', [0, 0, 0, 0]],                        // Bangumi knows it and nobody voted
    ['317', '牛奶糖', '', '2026-12-09', 2026, 7.1, '2026-02-02T02:02', '', null],                               // Bangumi does not know it
    // The same sort name twice, and ids whose order as text is not their order as numbers.
    ['99', '日出', '日出', '2010-10-10', 2010, 7.0, '2026-06-06T06:06', '2026-06-07T06:06', [7.0, 100, 3000, 500]],
    ['100', '日出 导演剪辑版', '日出', '2010-10-10', 2010, 7.0, '2026-06-06T06:06', '2026-06-07T06:06', [7.0, 100, 3000, 500]],
    ['318', '天台', '彩色天台', '2010-10-10', 2010, 7.0, '2026-06-06T06:06', '2026-06-07T06:06', [7.0, 100, 3000, 500]],   // the sort name counts, not the name
    ['319', '', '', '1999-01-01', 1999, 3.3, '2020-01-01T00:00', '2020-01-02T00:00', null],                     // no name at all
];
const films = {series: [], seasons: [], episodes: [], strayTmdb: {}, movies: FILMS.map(([id, n, s, p, y, r, dc, last, bangumi]) => {
    if (bangumi) { const [score, votes, rank, collects] = bangumi; works.movie['m' + id] = {subject: subject(n, {date: p, eps: 1, score, votes, rank, collects}), match: 'high'}; }
    return {id, n, o: '', s: s || n, y, p, r, tmdb: 'm' + id, dc, img: '', bd: '', ud: {played: last ? 1 : 0, unplayed: null, fav: 0, last}, min: 90, g: [], studios: [], directors: []};
})};

// ---- shows: what a filter by season changes ----
// A card stands for the season that was asked for, and goes by that season's day, rank and score.
const shows = {series: [], seasons: [], episodes: [], movies: [], strayTmdb: {}};
const weekly = (first, at) => new Date(Date.parse(first + 'T00:00:00Z') + at * 7 * 86400e3).toISOString().slice(0, 10);
// seasons: [number, first day, episodes, minute added, minute last watched, what Bangumi has].
function show(id, n, seasons, more = {}) {
    shows.series.push({id, n, o: '', s: n, y: seasons.length ? Number(seasons[0][1].slice(0, 4)) || 0 : 0, p: seasons[0]?.[1] || '', r: 0, tmdb: 't' + id, dc: '2025-01-01T00:00', img: '', bd: '', ud: {played: 0, unplayed: null, fav: 0, last: ''}, e: '', ...more});
    for (const [i, first, count, added, last, bangumi] of seasons) {
        const season = id + 's' + i;
        shows.seasons.push({id: season, sid: id, sn: n, i, p: first, img: ''});
        for (let at = 0; at < count; at++) shows.episodes.push({id: season + 'e' + (at + 1), sid: id, sn: n, season, si: i, v: [at + 1, first ? weekly(first, at) : '', added, last ? 1 : 0, last, 0]});
        if (!bangumi) continue;
        const [score, votes, rank, collects] = bangumi;
        ((works.tv['t' + id] = works.tv['t' + id] || {seasons: {}}).seasons)[i] = [{subject: subject(n + ' ' + i, {date: first, eps: count, score, votes, rank, collects}), episodes: [1, count], match: 'high'}];
    }
}
show('410', '北方列车', [[1, '2024-01-06', 12, '2024-04-01T10:00', '2024-05-01T21:00', [6.8, 800, 2500, 2000]], [2, '2025-07-05', 12, '2025-10-01T10:00', '2025-11-01T21:00', [8.6, 1500, 60, 7000]]], {r: 7.7});
show('411', '夜航', [[1, '2024-01-06', 12, '2024-04-01T10:00', '', [7.7, 600, 700, 7000]]], {r: 7.7});
show('412', '大雾', [[1, '2024-03-25', 12, '2024-07-01T10:00', '2024-08-01T21:00', [7.7, 600, 700, 1500]], [2, '2026-10-07', 9, '2026-12-02T10:00', '', null]], {r: 6.1});       // late in March: the spring's
show('413', '二月', [[1, '2024-01-20', 12, '2024-04-20T10:00', '', [9.0, 12, 0, 90]]]);                                                                                          // too few votes
show('414', '飞鸟', [[1, '', 3, '2026-08-08T10:00', '2026-08-09T21:00', null]], {r: 5.0, y: 2024, p: ''});                                                                        // no day anywhere
show('415', '高原', [[1, '', 1, '', '', null]], {y: 0, dc: '', p: ''});                                                                                                          // nothing at all

// ---- the answers ----
function make() {
    const A = load(), clock = A.clockAt(NOW, A.zoneTime(ZONE));
    const libraries = [{view: {id: '31', name: '电影', type: 'movies'}, lists: films}, {view: {id: '41', name: '番剧', type: 'tvshows'}, lists: shows}];
    const plans = [[0, true, [{}, {my: ['done']}]], [0, false, [{}]], [1, true, [{}, {year: ['2024']}, {year: ['2025']}, {year: ['2024'], quarter: ['1']}]], [1, false, [{}, {year: ['2024']}]]];
    const indexes = [], queries = [];
    plans.forEach(([library, backed, selections], number) => {
        const index = A.build(A.assemble(libraries[library].view, libraries[library].lists), backed ? works : null, clock);
        indexes.push({library, works: backed, zone: ZONE});
        for (const selection of selections) {
            const {list} = A.query(index, selection), sorts = {};
            for (const {value} of A.SORTS.filter(rule => !rule.enriched || index.enriched)) {
                const by = direction => A.sort(list.slice(), value, {enriched: index.enriched, selection, direction}).map(found => value === 'premiere' ? [found.card.id, found.premiere, A.groupOf(found.premiere)] : found.card.id);
                sorts[value] = {own: A.directionOf(value, ''), asc: by('asc'), desc: by('desc')};
            }
            queries.push({index: number, selection, sorts});
        }
    });
    return plain({version: 1, now: NOW, zone: ZONE, today: clock.today, libraries, works, indexes, queries});
}

// One work, and one order, to a line, so a change of a rule shows as the lines it changed.
function serialize(cases) {
    const lines = (value, pad) => Array.isArray(value) ? value.length ? '[\n' + value.map(one => pad + '  ' + JSON.stringify(one)).join(',\n') + '\n' + pad + ']' : '[]'
        : '{\n' + Object.entries(value).map(([key, one]) => pad + '  ' + JSON.stringify(key) + ': ' + JSON.stringify(one)).join(',\n') + '\n' + pad + '}';
    const row = pairs => '  {' + pairs.join(', ') + '}';
    const library = ({view, lists}) => row(['"view": ' + JSON.stringify(view), '"lists": {\n' + Object.entries(lists).map(([key, value]) => '    ' + JSON.stringify(key) + ': ' + (Array.isArray(value) ? lines(value, '    ') : JSON.stringify(value))).join(',\n') + '\n  }']);
    const query = ({index, selection, sorts}) => row(['"index": ' + index, '"selection": ' + JSON.stringify(selection), '"sorts": ' + lines(sorts, '  ')]);
    const {version, now, zone, today, libraries, works: known, indexes, queries} = cases;
    return '{\n' + ['"version": ' + version, '"now": ' + now, '"zone": ' + JSON.stringify(zone), '"today": ' + JSON.stringify(today), '"libraries": [\n' + libraries.map(library).join(',\n') + '\n]',
        '"works": {\n' + Object.entries(known).map(([key, value]) => '  ' + JSON.stringify(key) + ': ' + (Object.keys(value).length ? lines(value, '  ') : '{}')).join(',\n') + '\n}',
        '"indexes": ' + lines(indexes, ''), '"queries": [\n' + queries.map(query).join(',\n') + '\n]'].join(',\n') + '\n}\n';
}

module.exports = {make, serialize, FILE};

if (require.main === module) {
    const text = serialize(make());
    if (process.argv.includes('--check')) {
        const current = fs.existsSync(FILE) && fs.readFileSync(FILE, 'utf8').replace(/\r\n/g, '\n') === text;
        console.log(current ? 'sort-directions.json is current' : 'sort-directions.json: run node tests/fixtures/anime-index/make.cjs');
        process.exit(current ? 0 : 1);
    }
    fs.writeFileSync(FILE, text);
    console.log(`${FILE}: ${Math.round(text.length / 1024)} KB`);
}
