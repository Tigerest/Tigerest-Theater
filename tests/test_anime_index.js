'use strict';

// The poster wall's index (native/animeIndex.js): what it keeps of Emby's
// items, how it merges them, the cards, the filters with their counts, the
// orders, the texts on a card and the weekly schedule. No client, no server:
// the library is the made-up one of apple/tools/anime_index_cases.cjs, which
// also writes the cases the Swift port is checked against.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const cases = require('../apple/tools/anime_index_cases.cjs');

const A = cases.load();
// Values made inside the script's context have that context's prototypes.
const plain = value => JSON.parse(JSON.stringify(value));
const same = (actual, expected, message) => assert.deepEqual(plain(actual), plain(expected), message);
const shanghai = A.zoneTime(cases.ZONE);
const data = cases.fixture();
const clock = A.clockAt(data.now, shanghai);
const libraryOf = (at, more = {}) => A.assemble(data.libraries[at].view, {...cases.rowsOf(A, data.libraries[at].items), ...more});
const anime = A.build(libraryOf(0), data.works, clock), embyOnly = A.build(libraryOf(0), null, clock);
const films = A.build(libraryOf(1), data.works, clock), live = A.build(libraryOf(2), data.works, clock);
const card = (index, name) => index.cards.find(one => one.name === name);
const names = list => plain(list.map(entry => entry.card.name));
const found = (index, selection, allowed = null) => A.query(index, selection, allowed).list;
const shown = (index, name, selection = {}) => plain(A.view(found(index, selection).find(entry => entry.card.name === name), {enriched: index.enriched, selection, complete: index.complete}));

// One show with one season, for the rules that turn on a single day.
// An episode is [number, air day, minute added, watched, minute last watched, last number it covers].
const tiny = (episodes, {series = {}, works = null, at = clock, seasons} = {}) => A.build({id: 'L', name: '', type: 'tvshows', complete: true, series: [{id: '1', n: '剧', o: '', s: '剧', y: 2026, p: '', r: 0,
    tmdb: '', dc: '2026-01-01T00:00', img: '', bd: '', ud: null, ...series, seasons: seasons || [{i: 1, id: 's1', p: '', img: '', eps: episodes}]}]}, works, at);

test('an air date is the day meant, however the server wrote it', () => {
    assert.equal(A.day('2026-01-09T00:00:00.0000000Z'), '2026-01-09');
    assert.equal(A.day('2026-01-08T16:00:00.0000000Z'), '2026-01-09', 'the server\'s own midnight, eight hours east');
    assert.equal(A.day('2025-12-31T16:00:00.0000000Z'), '2026-01-01');
    assert.equal(A.day(''), '');
    assert.equal(A.day(undefined), '');
    assert.equal(A.day('soon'), '');
    assert.equal(A.minute('2026-01-08T16:32:11.1230000Z'), '2026-01-08T16:32');
    assert.equal(A.daysBetween('2024-03-01', '2024-02-28'), 2);
    const row = plain(A.rows.episode({Id: 7, SeriesId: 3, SeasonId: 5, ParentIndexNumber: 2, IndexNumber: 4, IndexNumberEnd: 5, PremiereDate: '2026-01-08T16:00:00.0000000Z', DateCreated: '2026-01-10T01:02:03.0000000Z',
        UserData: {Played: true, LastPlayedDate: '2026-01-11T09:08:07.0000000Z'}}));
    same(row, {id: '7', sid: '3', sn: '', season: '5', si: 2, v: [4, '2026-01-09', '2026-01-10T01:02', 1, '2026-01-11T09:08', 5]});
    same(plain(A.rows.episode({Id: 8, UserData: {}})).v, [-1, '', '', 0, '', 0], 'an episode Emby gave no number');
    const series = plain(A.rows.series({Id: 1, Name: '剧', ProviderIds: {Tmdb: 42, Tvdb: 9}, UserData: {Played: false, UnplayedItemCount: 3, IsFavorite: true}, ImageTags: {Primary: 'p'}, BackdropImageTags: ['b']}));
    same([series.tmdb, series.ud, series.img, series.bd], ['42', {played: 0, unplayed: 3, fav: 1, last: ''}, 'p', 'b']);
});

test('a show that starts in the last days of a quarter belongs to the next', () => {
    const key = day => A.quarterOf(day).key;
    same(['2026-03-19', '2026-03-20', '2026-06-20', '2026-09-19', '2026-12-19', '2026-12-20'].map(key), ['2026-01', '2026-04', '2026-07', '2026-07', '2026-10', '2027-01']);
    assert.equal(A.quarterOf('2026-12-25').label, '2027 冬');
    assert.equal(A.quarterOf('2026-10-05').label, '2026 秋');
});

test('a late-night broadcast belongs to the evening before', () => {
    same(plain(A.slotOf('2026-10-03T16:30:00Z', shanghai)), {weekday: 6, minutes: 1470, time: '00:30', label: '24:30', late: true}, 'Sunday 00:30 is Saturday 24:30');
    same(plain(A.slotOf('2026-10-07T20:59:00Z', shanghai)), {weekday: 3, minutes: 1739, time: '04:59', label: '28:59', late: true});
    same(plain(A.slotOf('2026-10-07T21:00:00Z', shanghai)), {weekday: 4, minutes: 300, time: '05:00', label: '05:00', late: false}, 'the day starts at five');
    assert.equal(A.slotOf('', shanghai), null);
    assert.equal(A.slotOf('whenever', shanghai), null);
    // Where clocks change, a broadcast fixed in Japan moves by an hour: this week's time is the one to show.
    const pacific = A.zoneTime(cases.OTHER_ZONE);
    assert.equal(A.slotOf('2026-10-07T14:00:00Z', pacific).time, '07:00');
    assert.equal(A.slotOf('2026-10-07T14:00:00Z', pacific, data.now).time, '06:00');
    assert.equal(A.slotOf('2026-10-07T14:00:00Z', shanghai, data.now).time, '22:00');
});

test('one show kept as several Series items is one card, and an episode in two folders counts once', () => {
    const {view, items} = data.libraries[0], lists = cases.rowsOf(A, items), library = A.assemble(view, lists);
    same(plain(A.strays(lists)), ['1920', '1921', '1922'], 'the ids to ask the TMDB id of');
    const sword = library.series.find(one => one.n === '剑岛'), mirror = library.series.find(one => one.n === '镜之城');
    same(plain(library.hidden), {1920: sword.id, 1921: mirror.id}, 'by TMDB id, then by name');
    assert.equal(library.unfiled, 3, 'episodes of an item that matches nothing are left out');
    same(sword.seasons.map(season => [season.i, season.eps.length]), [[1, 12], [2, 12]]);
    same(sword.seasons[0].eps.filter(episode => episode[3]).map(episode => episode[0]), [1, 2, 3, 4, 5, 6], 'watched in either folder');
    assert.equal(sword.seasons[0].eps[0][2], '2023-01-01T15:20', 'in the library since the earlier copy');
    assert.equal(sword.seasons[0].eps[4][4], '2026-10-02T13:05', 'last watched: the later of the two');
    assert.equal(sword.seasons[0].img, 'tag' + sword.seasons[0].id, 'the season\'s picture comes from a copy that has one');
    same(mirror.seasons[0].eps.map(episode => episode[0]), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], 'two halves of a season in two folders');
    // The same lists in another order.
    const turned = A.assemble(view, {...lists, series: [...lists.series].reverse(), seasons: [...lists.seasons].reverse(), episodes: [...lists.episodes].reverse()});
    same(plain(turned), plain(library));
    // The same episode number with two air dates keeps the earlier.
    const twice = A.assemble({id: 'L', name: '', type: 'tvshows'}, {series: [{id: '1', n: '剧', tmdb: ''}], seasons: [{id: 's', sid: '1', sn: '剧', i: 1, p: '', img: ''}],
        episodes: [{id: 'a', sid: '1', sn: '剧', season: 's', si: 1, v: [1, '2012-04-08', '2026-01-02T00:00', 0, '', 0]}, {id: 'b', sid: '1', sn: '剧', season: 's', si: 1, v: [1, '2011-10-02', '2026-01-03T00:00', 1, '', 2]}]});
    same(plain(twice.series[0].seasons[0].eps), [[1, '2011-10-02', '2026-01-02T00:00', 1, '', 2]]);
});

test('what is counted for a season', () => {
    const season = name => card(anime, name).seasons[0];
    same([season('夜之梦').count, season('夜之梦').files, season('夜之梦').maxIndex], [50, 49, 50], 'a file of two episodes counts as two');
    same([season('花雨').count, season('花雨').eps.length], [5, 7], 'files without a number are kept but not counted');
    same([season('城与歌').count, season('城与歌').expected, season('城与歌').missing], [9, 12, 3]);
    assert.equal(season('海猫亭').missing, 0);
    assert.equal(season('星海旅团').missing, 0, 'a season on air is not short of episodes');
    assert.equal(season('岛之雨').count, 12, 'a season with no Season item is made from its episodes');
    same([card(anime, '机梦').seasons.length, card(anime, '机梦').specials], [0, 3], 'specials alone still make a card');
    same([card(anime, '风花雪月').seasons.length, card(anime, '风花雪月').specials, card(anime, '风花雪月').count], [3, 2, 37]);
    same(plain(season('星之旅人').quarters.map(quarter => quarter.label)), ['2025 冬', '2025 夏'], 'one season in two cours sits in two quarters');
    same(plain(card(anime, '夜之梦').next), {s: 1, e: 31, started: true}, 'the first episode not watched after the last that was');
    assert.equal(card(anime, '海猫亭').next, null);
});

test('when a season is on air', () => {
    const state = (index, name) => { const season = card(index, name).latest; return season.upcoming ? 'upcoming' : season.airing ? 'airing' : 'over'; };
    assert.equal(state(anime, '星海旅团'), 'airing');
    assert.equal(state(anime, '雪歌'), 'airing', 'by Emby\'s dates alone: an episode aired within three weeks');
    assert.equal(card(anime, '雪歌').latest.weekday, 5, 'the weekday its last three episodes share');
    assert.equal(card(anime, '森之剑').latest.weekday, null, 'no fixed weekday');
    assert.equal(state(anime, '光之机关'), 'upcoming');
    assert.equal(state(anime, '羽之歌'), 'airing', 'began this summer with no end date');
    assert.equal(state(anime, '光雪'), 'over', 'began over 200 days ago with no end date');
    assert.equal(state(anime, '旅猫'), 'over', 'Bangumi\'s end date has passed');
    assert.equal(state(embyOnly, '旅猫'), 'airing', 'Emby alone cannot know it ended');
    assert.equal(state(anime, '歌岛'), 'over', 'every episode is in');
    assert.equal(state(anime, '森之剑'), 'over', 'a low match is no match');
    assert.equal(card(anime, '森之剑').matched, false);
    same([card(anime, '夜风咖啡馆').latest.weekday, card(anime, '夜风咖啡馆').latest.time, card(anime, '夜风咖啡馆').latest.clock], [6, '24:30', '00:30']);
    // The three-week window, to the day.
    const aired = day => tiny([[1, A.day(day + 'T00:00:00Z'), '', 0, '', 0]]).cards[0].airing;
    same([aired('2026-11-18'), aired('2026-11-17')], [true, false]);
});

test('watched in part comes in three kinds', () => {
    const my = name => plain(card(anime, name).my);
    same(my('星海旅团'), ['following', 'new']);
    same(my('雨镜'), ['following', 'new'], 'not watched for weeks, but it is on air');
    same(my('星之旅人'), ['following'], 'over, watched within 90 days');
    same(my('城与歌'), ['shelved']);
    same(my('夜风咖啡馆'), ['unseen']);
    same(my('铁羽少女'), ['done', 'fav'], 'everything so far watched');
    same(my('猫与镜'), ['unseen', 'fav']);
    assert.ok(anime.cards.some(one => one.my.includes('new') && one.my.includes('shelved')), 'new episodes of a show that was put aside');
    // To the day: 90 days since it was watched, 14 since an episode arrived.
    const watchedOn = day => plain(tiny([[1, '2020-01-01', '2020-01-01T00:00', 1, day + 'T08:00', 0], [2, '2020-01-08', '2020-01-08T00:00', 0, '', 0]]).cards[0].my);
    same([watchedOn('2026-09-10'), watchedOn('2026-09-09')], [['following'], ['shelved']]);
    const arrivedOn = day => plain(tiny([[1, '2020-01-01', '2020-01-01T00:00', 1, '2020-02-01T08:00', 0], [2, '2020-01-08', day + 'T23:00', 0, '', 0]]).cards[0].my);
    same([arrivedOn('2026-11-25'), arrivedOn('2026-11-24')], [['new', 'shelved'], ['shelved']]);
    same(plain(films.cards.map(one => one.my.filter(state => state !== 'fav'))).every(states => states.length === 1 && ['done', 'unseen'].includes(states[0])), true, 'a film is watched or not');
});

test('choices in season-level groups must hold for one and the same season', () => {
    assert.equal(names(found(anime, {year: ['2024'], air: ['airing']})).includes('花城物语'), false, 'its 2024 season is over, its airing one is 2026\'s');
    const both = found(anime, {year: ['2026'], air: ['airing']}).find(entry => entry.card.name === '花城物语');
    assert.equal(both.season.i, 2, 'the season that passed is the one shown');
    assert.equal(found(anime, {year: ['2024']}).find(entry => entry.card.name === '花城物语').season.i, 1);
    assert.equal(found(anime, {my: ['following']}).find(entry => entry.card.name === '花城物语').season, null, 'no season-level choice: the card stands for the show');
    same(names(found(anime, {gap: ['gap']})).sort(), ['城与歌', '歌夜第2话'].sort());
    same(names(found(anime, {air: ['upcoming']})), ['光之机关']);
    same(names(found(anime, {weekday: ['6']})).sort(), ['夜风咖啡馆', '花城物语'].sort(), 'the weekday of what is on air');
    assert.equal(found(anime, {my: ['nothing'], nowhere: ['1']}).length, anime.cards.length, 'values and groups that do not exist choose nothing');
});

test('a year and a quarter hold for one and the same cour of a season', () => {
    const across = A.build(A.assemble(data.across.view, cases.rowsOf(A, data.across.items)), data.works, clock);
    const asked = (year, quarter) => names(found(across, {year: [year], quarter: [quarter]})).sort();
    same(across.cards.find(one => one.name === '远行的人').seasons[0].quarters.map(quarter => quarter.label), ['2023 秋', '2026 冬'], 'one season, two cours');
    same(asked('2026', '10'), ['年年秋天', '雨夜列车'], 'autumn 2023 and winter 2026 are no autumn 2026');
    same(asked('2026', '1'), ['山道赛车', '远行的人', '雪国'].sort());
    same(asked('2023', '10'), ['山道赛车', '远行的人', '雪国'].sort());
    same(asked('2024', '1'), []);
    assert.equal(A.presets(across).find(preset => preset.key === 'quarter').count, 2, 'nor are they new this quarter');
    // The number beside a year or a quarter is what choosing it leaves, whatever is chosen in the other.
    for (const selection of [{year: ['2026'], quarter: ['10']}, {year: ['2023', '2026'], quarter: ['1']}, {year: ['2024'], quarter: ['1']}, {year: ['2026']}, {quarter: ['1']}, {year: ['2026'], quarter: ['10'], air: ['finished']}]) {
        const {counts} = A.query(across, selection);
        for (const facet of across.facets) facet.options.forEach((option, at) => {
            const chosen = facet.all ? [...(selection[facet.key] || []), option.value] : [option.value];
            assert.equal(counts.get(facet.key)[at], found(across, {...selection, [facet.key]: chosen}).length, `${JSON.stringify(selection)} ${facet.key}=${option.value}`);
        });
    }
});

test('the years before 2000 are one option, in whatever year the wall is opened', () => {
    const options = at => plain(A.build(libraryOf(0), data.works, A.clockAt(Date.parse(at), shanghai)).facets.find(facet => facet.key === 'year').options.map(option => [option.value, option.label]));
    same(options('2026-12-09T12:40:00Z').slice(-5), [['2014-2018', '2014–2018'], ['2009-2013', '2009–2013'], ['2004-2008', '2004–2008'], ['2000-2003', '2000–2003'], ['older', '1999 以前']]);
    same(options('2027-03-01T12:00:00Z').slice(-2), [['2000-2004', '2000–2004'], ['older', '1999 以前']]);
    same(options('2028-03-01T12:00:00Z').slice(-2), [['2000-2000', '2000'], ['older', '1999 以前']]);
    // A season in two cours across that line shows the quarter of the option that was chosen.
    const season = {quarters: [{year: 1999, month: 10, key: '1999-10'}, {year: 2000, month: 1, key: '2000-1'}]};
    assert.equal(A.quarterShown(season, {year: ['older']}).year, 1999);
    assert.equal(A.quarterShown(season, {year: ['2000-2003']}).year, 2000);
    assert.equal(A.quarterShown({quarters: [{year: 2000, month: 1, key: '2000-1'}, {year: 2000, month: 4, key: '2000-4'}]}, {year: ['older']}).month, 1, 'neither is before 2000: the first');
});

test('tags must all hold, the other groups any of them', () => {
    const tagged = (...tags) => names(found(anime, {tag: tags}));
    same(tagged('奇幻', '战斗').sort(), anime.cards.filter(one => one.tags.includes('奇幻') && one.tags.includes('战斗')).map(one => one.name).sort());
    assert.ok(tagged('奇幻', '战斗').length < tagged('奇幻').length);
    same(names(found(anime, {studio: ['工房甲', '工房乙']})).sort(), anime.cards.filter(one => one.studios.includes('工房甲') || one.studios.includes('工房乙')).map(one => one.name).sort());
    same(names(found(anime, {score: ['8']})).sort(), anime.cards.filter(one => one.score >= 8 && one.votes >= 50).map(one => one.name).sort(), 'a score few voted on does not count');
    assert.equal(names(found(anime, {score: ['8']})).includes('梦之岛'), false);
    assert.equal(names(found(embyOnly, {score: ['7']})).includes('梦之岛'), true, 'without Bangumi the score is TMDB\'s');
});

test('the person can ask for any of the tags, or for all of a film\'s genres', () => {
    const tagged = (modes, ...tags) => names(A.query(anime, {tag: tags}, null, modes).list).sort();
    same(tagged({tag: 'any'}, '奇幻', '战斗'), anime.cards.filter(one => one.tags.includes('奇幻') || one.tags.includes('战斗')).map(one => one.name).sort());
    same(tagged({tag: 'all'}, '奇幻', '战斗'), tagged({}, '奇幻', '战斗'));
    const genres = A.build(libraryOf(1), null, clock), [a, b] = genres.facets.find(facet => facet.key === 'tag').options.map(option => option.value);
    same(names(A.query(genres, {tag: [a, b]}, null, {tag: 'all'}).list).sort(), genres.cards.filter(one => one.genres.includes(a) && one.genres.includes(b)).map(one => one.name).sort());
    // One tag at a time counts like "any": the number beside a tag is what choosing it instead would leave.
    const {counts} = A.query(anime, {tag: ['奇幻']}, null, {tag: 'any'}), facet = anime.facets.find(one => one.key === 'tag');
    facet.options.forEach((option, at) => assert.equal(counts.get('tag')[at], A.query(anime, {tag: [option.value]}).list.length, option.value));
});

test('the number beside an option is how many cards choosing it would leave', () => {
    const check = (index, selection, allowed = null) => {
        const {counts} = A.query(index, selection, allowed);
        for (const facet of index.facets) facet.options.forEach((option, at) => {
            // Tags add up; in every other group the option stands in for what was chosen there.
            const chosen = facet.all ? [...new Set([...(selection[facet.key] || []), option.value])] : [option.value];
            assert.equal(counts.get(facet.key)[at], A.query(index, {...selection, [facet.key]: chosen}, allowed).list.length, `${index.type} ${JSON.stringify(selection)} ${facet.key}=${option.value}`);
        });
    };
    const half = new Set(anime.cards.filter((one, at) => at % 2).map(one => one.id));
    for (const selection of [{}, {my: ['following']}, {year: ['2026']}, {year: ['2026'], quarter: ['10']}, {air: ['airing'], weekday: ['6']}, {tag: ['奇幻']}, {tag: ['奇幻', '战斗'], my: ['following', 'done']},
        {score: ['7'], length: ['one']}, {year: ['2025'], quarter: ['7'], tag: ['悬疑']}, {studio: ['工房甲'], air: ['finished'], gap: ['gap']}, {source: ['漫画'], director: ['监督一'], my: ['unseen']}]) {
        check(anime, selection);
        check(anime, selection, half);
    }
    for (const selection of [{}, {my: ['unseen']}, {year: ['2026'], air: ['airing']}, {score: ['7'], length: ['two', 'long']}]) check(embyOnly, selection);
    for (const selection of [{}, {my: ['done']}, {tag: [films.facets.find(facet => facet.key === 'tag').options[0].value], score: ['7']}, {year: ['2019', '2020']}]) check(films, selection);
    check(live, {my: ['shelved']});
});

test('a search narrows the list and the counts', () => {
    const hits = new Set([card(anime, '星海旅团').id, card(anime, '海猫亭').id, card(anime, '城与歌').id]);
    const result = A.query(anime, {my: ['following', 'done']}, hits);
    same(names(result.list).sort(), ['星海旅团', '海猫亭'].sort());
    const my = anime.facets.find(facet => facet.key === 'my');
    same(plain(Object.fromEntries(my.options.map((option, at) => [option.value, result.counts.get('my')[at]]))), {following: 1, new: 1, shelved: 1, unseen: 0, done: 1, fav: 0});
});

test('orders leave no two cards equal', () => {
    const all = found(anime, {});
    const order = (value, selection = {}) => A.sort(all.slice(), value, {enriched: true, selection});
    const recent = order('recent');
    for (let at = 1; at < recent.length; at++) assert.ok(recent[at - 1].card.lastAdded >= recent[at].card.lastAdded);
    same(names(order('recent')), names(A.sort(all.slice().reverse(), 'recent', {enriched: true})), 'the same whatever order the list came in');
    const tied = recent.filter(entry => entry.card.lastAdded === '2023-04-01T15:20' || entry.card.lastAdded === '2022-08-08T15:30');
    assert.ok(tied.length >= 2);
    // By score: too few votes sorts under every counted score and over none at all.
    const scores = names(order('score')), low = scores.indexOf('梦之岛');
    assert.ok(low > scores.indexOf('花雨'), 'under the lowest counted score');
    assert.ok(low < scores.indexOf('雪歌'), 'over a show Bangumi does not know');
    assert.equal(names(A.sort(all.slice(), 'score', {enriched: false}))[0], '铁之森', 'without Bangumi, TMDB\'s rating');
    assert.equal(names(order('rank'))[0], '铁之森');
    assert.equal(names(order('played'))[0], '铁羽少女');
    same(names(order('no such order')), names(recent), 'an unknown order is the first one');
    // By start: a season in two cours is dated by the quarter that was asked for.
    const start = selection => { const entry = A.sort(found(anime, selection), 'premiere', {enriched: true, selection}).find(one => one.card.name === '星之旅人'); return [entry.premiere, A.groupOf(entry.premiere)]; };
    same(start({}), ['2025-01-08', '2025 冬']);
    same(start({year: ['2025'], quarter: ['7']}), ['2025-07-09', '2025 夏']);
    same([A.groupOf('2019'), A.groupOf('')], ['2019', '时间不明']);
    const premieres = A.sort(all.slice(), 'premiere', {enriched: true}).map(entry => entry.premiere);
    same(premieres, [...premieres].sort().reverse());
    same(plain(A.SORTS.map(rule => rule.value)), ['recent', 'premiere', 'rank', 'score', 'collects', 'played', 'added', 'name']);
});

// What each platform's port is held to as well.
test('every order in both directions', () => {
    const table = require('./fixtures/anime-index/make.cjs'), all = JSON.parse(fs.readFileSync(table.FILE, 'utf8'));
    assert.equal(fs.readFileSync(table.FILE, 'utf8').replace(/\r\n/g, '\n'), table.serialize(table.make()), 'a rule changed: run node tests/fixtures/anime-index/make.cjs and commit the file');
    const indexes = all.indexes.map(one => A.build(A.assemble(all.libraries[one.library].view, all.libraries[one.library].lists), one.works ? all.works : null, A.clockAt(all.now, A.zoneTime(one.zone))));
    for (const {index: at, selection, sorts} of all.queries) {
        const index = indexes[at], list = A.query(index, selection).list, by = (value, direction) => A.sort(list.slice().reverse(), value, {enriched: index.enriched, selection, direction});
        const value = {recent: 'lastAdded', played: 'lastPlayed', added: 'created', collects: 'collects', name: 'sortName'};
        for (const [order, {own, asc, desc}] of Object.entries(sorts)) {
            const said = entries => plain(entries.map(entry => order === 'premiere' ? [entry.card.id, entry.premiere, A.groupOf(entry.premiere)] : entry.card.id)), name = order + ' of index ' + at + ' ' + JSON.stringify(selection);
            same(said(by(order, 'asc')), asc, name + ' ascending');
            same(said(by(order, 'desc')), desc, name + ' descending');
            same(said(by(order, '')), own === 'desc' ? desc : asc, name + ' in its own direction');
            same(said(by(order, 'sideways')), own === 'desc' ? desc : asc, 'anything else is the order\'s own direction');
            // The works without the value are the same ones, in the same places, both ways.
            if (value[order]) { const without = by(order, 'asc').filter(entry => !entry.card[value[order]]).length; same(asc.slice(asc.length - without), desc.slice(desc.length - without), name); }
        }
    }
    const films = all.queries[0].sorts;
    same([films.score.asc.slice(-5), films.score.desc.slice(-5)], [['314', '315', '319', '316', '317'], ['314', '315', '319', '316', '317']], 'too few votes, whatever the score, then none at all');
    same([films.premiere.asc.at(-1)[2], films.premiere.desc.at(-1)[2]], ['时间不明', '时间不明'], 'its heading stands last both ways');
    same(A.SORTS.map(rule => A.directionOf(rule.value, '')), ['desc', 'desc', 'asc', 'desc', 'desc', 'desc', 'desc', 'asc']);
    same([A.directionOf('rank', 'desc'), A.directionOf('recent', 'asc'), A.directionOf('recent', 'x')], ['desc', 'asc', 'desc']);
});

test('what a card says', () => {
    same(shown(anime, '星海旅团'), {title: '星海旅团', score: {text: '7.8', tmdb: false, top: false}, ribbon: '更新至 09 / 12', kind: 'airing', unwatched: 2, fresh: true, progress: 7 / 9,
        meta: '2026 秋 · 周三 22:00', tags: '奇幻 · 战斗', done: false, poster: {id: card(anime, '星海旅团').id, tag: 'tag' + card(anime, '星海旅团').id}});
    assert.equal(shown(anime, '夜风咖啡馆').meta, '2026 秋 · 周六 24:30');
    same([shown(anime, '城与歌').ribbon, shown(anime, '城与歌').kind], ['片库 9 / 12 集', 'gap']);
    same([shown(anime, '风花雪月').ribbon, shown(anime, '风花雪月').meta], ['3 季 · 37 集', '2019–2023']);
    assert.equal(shown(anime, '花城物语').ribbon, '第 2 季 · 更新至 09 / 12', 'the airing season of a show with several');
    const first = shown(anime, '花城物语', {year: ['2024']});
    same([first.ribbon, first.meta, first.poster.id], ['第 1 季 · 全 12 集', '2024 春', card(anime, '花城物语').id], 'a season that was asked for is told as itself, under the poster of its show: the one Emby\'s library and the page the card opens show');
    assert.ok(card(anime, '花城物语').seasons[0].img && card(anime, '花城物语').seasons[0].id !== card(anime, '花城物语').id, 'that season has a poster of its own, which is not the one shown');
    const asked = found(anime, {year: ['2024']}).find(entry => entry.card.name === '花城物语'), bare = {...asked, card: {...asked.card, img: ''}};
    same(plain(A.view(bare, {enriched: true, selection: {year: ['2024']}, complete: true}).poster), {id: asked.season.id, tag: asked.season.img}, 'a show without a poster borrows the one of the season that was asked for');
    assert.equal(A.view({...bare, season: null}, {enriched: true, complete: true}).poster, null, 'and has none when no season was asked for');
    same([shown(anime, '光之机关').ribbon, shown(anime, '光之机关').kind], ['01/08 开播', 'soon']);
    same([shown(anime, '海猫亭').ribbon, shown(anime, '海猫亭').done, shown(anime, '海猫亭').unwatched], ['全 12 集', true, 0]);
    assert.equal(shown(anime, '梦之岛').score, null, 'a score few voted on is not shown');
    same(shown(embyOnly, '梦之岛').score, {text: '7.7', tmdb: true, top: false});
    same(shown(anime, '雪歌').score, {text: '6.2', tmdb: true, top: false}, 'a show Bangumi does not know keeps TMDB\'s');
    assert.equal(shown(anime, '铁羽少女').score.top, true);
    assert.equal(shown(anime, '雪歌').meta, '2026 秋 · 周五', 'a weekday without a time');
    assert.equal(shown(embyOnly, '星海旅团').tags, '');
    assert.equal(shown(embyOnly, '星海旅团').ribbon, '更新至 09');
    const film = films.cards[0];
    assert.equal(shown(films, film.name).meta, film.year + ' · ' + film.minutes + ' 分钟');
    // One decimal, a half rounded up, whatever the platform's own rounding.
    const rated = rating => plain(A.view({card: tiny([[1, '2020-01-01', '', 0, '', 0]], {series: {r: rating}}).cards[0], season: null})).score.text;
    same([rated(6.35), rated(7.25), rated(7.249), rated(8)], ['6.4', '7.3', '7.2', '8.0']);
});

test('the weekly schedule', () => {
    const model = options => A.schedule(anime, data.schedule, options);
    const line = item => [item.time, item.title, item.number, plain(item.state), item.mine];
    const everything = model({all: true});
    same(plain(everything.week.map(day => [day.weekday, day.day, day.today, day.past])), [[1, '2026-12-07', false, true], [2, '2026-12-08', false, true], [3, '2026-12-09', true, false],
        [4, '2026-12-10', false, false], [5, '2026-12-11', false, false], [6, '2026-12-12', false, false], [0, '2026-12-13', false, false]]);
    const [monday, , wednesday, thursday, friday, saturday] = everything.week;
    same(monday.items.map(line), [['21:00', '铁羽少女', 10, ['in', '已入库 · 看过了'], false]]);
    same(wednesday.items.map(line), [['22:00', '星海旅团', 10, ['wait', '今天 22:00 播出'], true], ['23:30', '未入库甲', 10, ['', '片库里没有'], false]]);
    same(thursday.items.map(line), [['20:00', '停播庚', 0, ['', '这周停播'], false], ['23:00', '雨镜', 10, ['', '还没播出'], true]]);
    same(line(friday.items[0]), ['25:00', '未入库乙', 10, ['', '片库里没有'], false]);
    same(line(saturday.items[1]), ['24:30', '夜风咖啡馆', 11, ['', '还没播出'], false], 'Bangumi dates a late-night episode by either of its two days');
    assert.equal(saturday.items[1].timeTitle, '次日 00:30');
    same(plain(everything.totals), {all: 10, library: 6, mine: 3});
    same(plain([everything.finished, everything.later]), [['旅猫', '歌岛', '已播完丁'], ['未开播戊 12/25']]);
    same(plain(everything.all.map(entry => entry.at)), everything.all.map((entry, at) => at));
    // The same works as entries: what finished last and what begins first in front, and how far one is with them.
    const beside = one => plain(one.map(entry => [entry.title, entry.time, entry.state, entry.card?.id || entry.image, entry.mine]));
    same(beside(everything.beside.finished), [['歌岛', '12/6 播完', ['in', '已入库'], '1024', false], ['旅猫', '12/5 播完', ['wait', '还有 4 集没看'], '1023', true],
        ['已播完丁', '11/19 播完', ['', '片库里没有'], everything.beside.finished[2].image, false]]);
    same(beside(everything.beside.later), [['未开播戊', '12/25 开播', ['', '片库里没有'], everything.beside.later[0].image, false]]);
    same(plain(everything.all.slice(everything.entries.length)), plain([...everything.beside.finished, ...everything.beside.later]));
    // By default only what the library has; "mine" only what is followed.
    const library = model({});
    assert.equal(library.entries.length, 6);
    assert.ok(library.entries.every(entry => entry.card));
    same(plain(library.totals), {all: 10, library: 6, mine: 3}, 'the totals count the whole quarter either way');
    same(plain(library.finished), ['旅猫', '歌岛']);
    same(names(model({mine: true}).entries).sort(), ['星海旅团', '花城物语', '雨镜'].sort());
    same(plain(model({mine: true}).finished), ['旅猫'], 'followed, and over for this quarter');
    same(names(model({mine: true}).beside.finished), ['旅猫']);
    // A season in two parts is one work: while it goes on, or more of it is to come, it has not finished.
    const split = (airdate, ...parts) => {
        const owner = anime.cards.find(card => card.name === '旅猫').seasons[0], [match] = owner.matches, index = Object.assign(Object.create(Object.getPrototypeOf(anime)), anime);
        index.cards = anime.cards.map(card => card.name !== '旅猫' ? card : Object.assign({}, card, {seasons: [Object.assign({}, owner, {matches: [match, ...parts.map(part => Object.assign({}, match, {id: part}))]})]}));
        const first = data.schedule.items.find(item => String(item.subject) === match.id);
        return A.schedule(index, {quarter: data.schedule.quarter, items: [...data.schedule.items, ...parts.map(part => Object.assign({}, first, {subject: part, episodes: [{sort: 1, airdate}]}))]}, {});
    };
    const count = week => ['finished', 'later'].map(kind => names(week.beside[kind]).filter(name => name === '旅猫').length).concat(names(week.entries).filter(name => name === '旅猫').length);
    same([count(split('2026-11-20', 'p2')), count(split('2027-01-06', 'p2')), count(split('2027-01-06', 'p2', 'p3'))], [[1, 0, 0], [0, 1, 0], [0, 1, 0]]);
    assert.equal(library.entries.find(entry => entry.title === '歌岛'), undefined);
    // An hour and a half later tonight's episode has gone out and is not in the library yet.
    const later = A.schedule(A.build(libraryOf(0), data.works, A.clockAt(data.now + 110 * 60e3, shanghai)), data.schedule, {});
    same(plain(later.entries.find(entry => entry.title === '星海旅团').state), ['wait', '已播出 · 等待入库']);
    // The day runs from five to five.
    const todayAt = iso => A.schedule(A.build(libraryOf(0), null, A.clockAt(Date.parse(iso), shanghai)), null, {}).week.find(day => day.today).day;
    same([todayAt('2026-12-09T20:59:00Z'), todayAt('2026-12-09T21:00:00Z')], ['2026-12-09', '2026-12-10']);
    // With Emby alone: what is on air in the library, on the weekday its episodes share, without a time.
    const plainWeek = A.schedule(embyOnly, null, {all: true});
    assert.equal(plainWeek.enriched, false);
    same(plainWeek.week[2].items.map(line), [['', '星海旅团', 0, ['wait', '这周的还没入库'], true]]);
    same(plainWeek.week[0].items.map(line), [['', '铁羽少女', 10, ['in', '已入库 · 看过了'], false]]);
    same(plainWeek.week[4].items.map(line), [['', '雪歌', 0, ['', '更新至第 9 集'], false]]);
    same(plainWeek.totals, {all: 9, library: 9, mine: 4}, 'with nothing to say it ended, the finale of last week still counts as on air');
    // Elsewhere the same broadcasts fall on other days and hours.
    const abroad = A.schedule(A.build(libraryOf(0), data.works, A.clockAt(data.now, A.zoneTime(cases.OTHER_ZONE))), data.schedule, {all: true});
    same([abroad.week.find(day => day.today).day, line(abroad.week[0].items[1])], ['2026-12-08', ['27:30', '梦之岛', 10, ['in', '已入库'], false]]);
});

test('a library the backend hardly knows is shown from Emby alone', () => {
    same([anime.enriched, embyOnly.enriched, live.enriched, films.enriched], [true, false, false, true]);
    const keys = index => plain(index.facets.map(facet => facet.key));
    same(keys(anime), ['my', 'air', 'year', 'quarter', 'weekday', 'tag', 'source', 'studio', 'director', 'score', 'length', 'gap']);
    same(keys(live), ['my', 'air', 'year', 'quarter', 'weekday', 'score', 'length']);
    same(keys(embyOnly), keys(live));
    same(keys(films), ['my', 'year', 'tag', 'source', 'studio', 'director', 'score']);
    same(keys(A.build(libraryOf(1), null, clock)), ['my', 'year', 'tag', 'studio', 'director', 'score'], 'films from Emby alone are filtered by Emby\'s genres');
    assert.equal(anime.facets.find(facet => facet.key === 'score').label, '评分');
    assert.equal(live.facets.find(facet => facet.key === 'score').label, '评分（TMDB）');
    same(plain(anime.facets.find(facet => facet.key === 'year').options.map(option => option.label)),
        ['2026', '2025', '2024', '2023', '2022', '2021', '2020', '2019', '2014–2018', '2009–2013', '2004–2008', '2000–2003', '1999 以前']);
    same(plain(anime.facets.find(facet => facet.key === 'air').options.map(option => option.value)), ['airing', 'finished', 'upcoming']);
    same(plain(live.facets.find(facet => facet.key === 'air').options.map(option => option.value)), ['airing', 'finished'], 'no "upcoming" where nothing is');
    // A film the backend does not know keeps Emby's studios and directors; one it knows takes Bangumi's when it has them.
    const unknown = films.cards.find(one => !one.matched), raw = data.libraries[1].items.movies.find(item => String(item.Id) === unknown.id);
    same(plain([unknown.studios, unknown.directors]), [raw.Studios.map(studio => studio.Name), raw.People.filter(person => person.Type === 'Director').map(person => person.Name)]);
    assert.ok(films.cards.some(one => one.matched && one.tags.length === 3));
    same(plain(anime.names), data.works.names);
});

test('the shortcuts count what they would show', () => {
    const presets = A.presets(anime);
    same(plain(presets.map(preset => [preset.key, preset.label, preset.count])), [['new', '追番更新', 5], ['quarter', '本季新番', 9], ['following', '在追', 9], ['partly', '没看完的', 13],
        ['unseen', '没看过的高分', 5], ['added', '最近入库', undefined], ['random', '随机一部', undefined]].map(row => plain(row)));
    for (const preset of presets.filter(one => one.count !== undefined)) assert.equal(found(anime, preset.selection).length, preset.count);
    same(plain(presets[1].selection), {year: ['2026'], quarter: ['10']}, 'this quarter, by the calendar');
    same(plain(A.presets(films).map(preset => preset.key)), ['unseen', 'added', 'random']);
});

test('while the episodes are still being read, nothing counted from them is shown', () => {
    const since = new Date(data.now - 120 * 86400e3).toISOString().slice(0, 10), rows = cases.rowsOf(A, data.libraries[0].items);
    const early = A.build(A.assemble(data.libraries[0].view, {...rows, episodes: rows.episodes.filter(row => row.v[1] >= since), complete: false}), data.works, clock);
    same([early.complete, anime.complete], [false, true]);
    assert.equal(early.cards.length, anime.cards.length - 2, 'every show with a Season item is there');
    same(plain(early.facets.map(facet => facet.key)), ['my', 'air', 'year', 'quarter', 'weekday', 'tag', 'source', 'studio', 'director', 'score']);
    const view = (name, selection = {}) => shown(early, name, selection);
    same([view('星海旅团').ribbon, view('星海旅团').meta, view('星海旅团').unwatched, view('星海旅团').progress], ['更新至 09 / 12', '2026 秋 · 周三 22:00', 0, 0], 'what is on air is known from the start');
    same([view('城与歌').ribbon, view('城与歌').kind, view('城与歌').meta], ['', '', '2026 春'], 'no count of episodes, no gap');
    same([view('风花雪月').ribbon, view('风花雪月').meta], ['3 季', '2019–2023']);
    assert.equal(view('花城物语', {year: ['2024']}).ribbon, '第 1 季');
    same(plain(card(early, '海猫亭').my), ['done'], 'watched to the end is known from the series itself');
    same(plain(card(early, '星海旅团').my), [], 'how far the rest were watched is not known yet');
    same(plain(card(early, '铁羽少女').my), ['done', 'fav']);
    assert.equal(view('海猫亭').done, true);
    assert.equal(card(early, '城与歌').latest.missing, 0);
    assert.equal(card(early, '夜之梦').next, null);
    same(names(A.sort(found(early, {}), 'recent', {enriched: true})).slice(0, 6), names(A.sort(found(anime, {}), 'recent', {enriched: true})).filter(name => card(early, name)).slice(0, 6),
        'the newest additions are in place already: Emby tells when each show last got a file');
    same(names(found(early, {year: ['2025'], quarter: ['7']})), ['星之旅人'], 'quarters come from the seasons\' own dates');
});

test('the library\'s own air dates have the last word on which subjects a season is', () => {
    const all = cases.partCases(A);
    assert.equal(all.length, 18);
    for (const one of all) same(one.seasons.map(([number, parts]) => [number, parts.map(found => found[1]).filter(Boolean)]), one.expect, one.name);
    // Two cours in one season are two parts, each with its own first day; a season nothing stands at is shown from Emby alone.
    const parts = name => plain(all.find(one => one.name.startsWith(name)).seasons);
    same(parts('two cours in one season'), [[1, [['2026-01-08', '801'], ['2026-07-09', '802']]]]);
    same(parts('three weeks apart'), [[1, [['2026-01-28', '801']]], [2, [['2026-08-10', '']]]]);
    // The made-up library's answers carry the start days too, and every one of them stands.
    const dated = Object.values(data.works.tv).flatMap(show => Object.values(show.seasons).flat()).filter(match => match.airs);
    assert.ok(dated.length > 20);
    same(anime.cards.flatMap(one => one.seasons.flatMap(season => season.matches.map(match => match.id))).sort(),
        A.build(libraryOf(0, {complete: false}), data.works, clock).cards.flatMap(one => one.seasons.flatMap(season => season.matches.map(match => match.id))).sort(), 'the same subjects as when the layout is taken as it is');
});

test('the cases for the Swift port are the ones this script gives now', () => {
    assert.ok(fs.existsSync(cases.FILE), 'run: node apple/tools/anime_index_cases.cjs');
    same(JSON.parse(fs.readFileSync(cases.FILE, 'utf8')), cases.make(), 'a rule changed: run node apple/tools/anime_index_cases.cjs and commit the file');
});
